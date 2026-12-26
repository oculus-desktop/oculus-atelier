/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Oculus Desktop
 */

// The app against a stand-in model service: HTTP on a private socket and com.oculusdesktop.Models1 on the test's own
// session bus. Pictures and everything else go into a temporary directory.

using Atelier;

[CCode (cname = "g_assert_cmpint", cheader_filename = "glib.h")]
extern void assert_cmpint64 (int64 n1, CompareOperator cmp, int64 n2);

// What the stand-in service does next
bool ai_enabled;
uint generate_status;
bool generate_hangs;
bool model_installed;
string install_state;
string last_route;
Json.Object last_request;
string[] bus_calls;

Gtk.Application app;
string root_dir;
// Where the service listens, and what a case is given
string socket;
string case_dir;
MainWindow window;

[DBus (name = "com.oculusdesktop.Models1")]
public class FakeModels : Object {
    public string get_catalog () throws Error {
        return "{\"models\":[{\"id\":\"flux2-klein-4b\",\"download_bytes\":4000000000}," +
               "{\"id\":\"wan-2.2-ti2v-5b\",\"download_bytes\":9000000000}]}";
    }

    public void start_install (string id) throws Error {
        bus_calls += "start " + id;
        install_state = "downloading";
    }

    public void cancel_install (string id) throws Error {
        bus_calls += "cancel " + id;
        install_state = "";
    }
}

Bytes picture_bytes () {
    var pixels = new uint8[16 * 16 * 3];
    return new Gdk.MemoryTexture (16, 16, Gdk.MemoryFormat.R8G8B8, new Bytes (pixels), 16 * 3).save_to_png_bytes ();
}

void reply (Soup.ServerMessage msg, uint status, string body) {
    msg.set_status (status, null);
    msg.set_response ("application/json", Soup.MemoryUse.COPY, body.data);
}

void handle (Soup.Server server, Soup.ServerMessage msg, string path, HashTable<string, string>? query) {
    if (path == "/oculus/v1/status") {
        reply (msg, 200, "{\"enabled\":%s}".printf (ai_enabled.to_string ()));
    } else if (path == "/oculus/v1/installs") {
        reply (msg, 200, install_state == "" ? "{\"installs\":[]}" :
            "{\"installs\":[{\"id\":\"flux2-klein-4b\",\"state\":\"%s\",\"done\":1000000,\"total\":4000000}]}".printf (install_state));
    } else if (path == "/v1/models") {
        reply (msg, 200, model_installed ? "{\"data\":[{\"id\":\"flux2-klein-4b\"}]}" : "{\"data\":[]}");
    } else if (path.has_suffix ("/generate")) {
        last_route = path;
        var parser = new Json.Parser ();
        try {
            parser.load_from_data ((string) msg.get_request_body ().flatten ().get_data (), (ssize_t) msg.get_request_body ().length);
        } catch (Error e) {
            error (e.message);
        }
        last_request = parser.get_root ().get_object ();
        if (generate_hangs) {
            msg.pause ();
        } else if (generate_status != 200) {
            reply (msg, generate_status, "{\"error\":{\"message\":\"out of memory\"}}");
        } else {
            msg.set_status (200, null);
            var data = path.contains ("videos") ? new Bytes ("webm".data) : picture_bytes ();
            msg.set_response ("application/octet-stream", Soup.MemoryUse.COPY, data.get_data ());
        }
    } else {
        msg.set_status (404, null);
    }
}

void reset () {
    ai_enabled = true;
    generate_status = 200;
    generate_hangs = false;
    model_installed = false;
    install_state = "";
    last_route = "";
    last_request = null;
    bus_calls = {};
}

void spin_until (owned SourceFunc done) {
    var deadline = get_monotonic_time () + 20 * TimeSpan.SECOND;
    while (!done ()) {
        assert_cmpint64 (get_monotonic_time (), CompareOperator.LT, deadline);
        MainContext.default ().iteration (false);
        Thread.usleep (1000);
    }
}

Gtk.Widget[] find (Gtk.Widget from, Type type) {
    Gtk.Widget[] found = {};
    if (from.get_type ().is_a (type)) {
        found += from;
    }
    for (var child = from.get_first_child (); child != null; child = child.get_next_sibling ()) {
        foreach (var widget in find (child, type)) {
            found += widget;
        }
    }
    return found;
}

Gtk.Button button (Gtk.Widget from, string text) {
    foreach (var widget in find (from, typeof (Gtk.Button))) {
        var b = (Gtk.Button) widget;
        if (b.label == text || b.tooltip_text == text) {
            return b;
        }
    }
    error ("No button %s", text);
}

bool has_label (Gtk.Widget from, string text) {
    foreach (var widget in find (from, typeof (Gtk.Label))) {
        if (((Gtk.Label) widget).label == text && widget.get_mapped ()) {
            return true;
        }
    }
    return false;
}

uint count_files (string suffix) {
    uint n = 0;
    try {
        var dir = Dir.open (Environment.get_variable ("ATELIER_DIR"));
        unowned string? name;
        while ((name = dir.read_name ()) != null) {
            if (name.has_suffix (suffix)) n++;
        }
    } catch (FileError e) {
        error (e.message);
    }
    return n;
}

// Each case starts with the service as at first and a picture folder of its own
void set_up (void* fixture) {
    reset ();
    try {
        case_dir = DirUtils.make_tmp ("atelier-case-XXXXXX");
    } catch (FileError e) {
        error (e.message);
    }
    Environment.set_variable ("ATELIER_DIR", Path.build_filename (case_dir, "pictures"), true);
    Environment.set_variable ("OCULUS_MODELS_SOCKET", socket, true);
}

// The same, with the window open
void set_up_window (void* fixture) {
    set_up (fixture);
    window = new MainWindow (app);
    window.present ();
}

void remove_tree (string path) {
    try {
        Process.spawn_command_line_sync ("rm -rf " + Shell.quote (path));
    } catch (SpawnError e) {
        warning (e.message);
    }
}

void tear_down (void* fixture) {
    var toplevels = Gtk.Window.list_toplevels ();
    foreach (unowned var toplevel in toplevels) {
        ((Gtk.Window) toplevel).destroy ();
    }
    window = null;
    remove_tree (case_dir);
}

void test_gallery () {
    var gallery = new Gallery ();
    var changes = 0;
    gallery.changed.connect (() => changes++);
    assert_cmpint (gallery.list ().length, CompareOperator.EQ, 0);
    try {
        var first = gallery.save (picture_bytes (), "a fox");
        var second = gallery.save (picture_bytes (), "a hen \"quoted\"");
        assert_cmpstr (first.file.get_path (), CompareOperator.NE, second.file.get_path ());
        gallery.save_video (new Bytes ("webm".data), "a clip");
        // Videos are kept but not listed
        var listed = gallery.list ();
        assert_cmpint (listed.length, CompareOperator.EQ, 2);
        assert_cmpuint (count_files (".webm"), CompareOperator.EQ, 1);
        // The prompt comes back from the file beside the picture
        var again = new Gallery ().list ();
        var prompts = again[0].prompt + "|" + again[1].prompt;
        assert_true ("a fox" in prompts && "a hen \"quoted\"" in prompts);
        gallery.remove (first);
        assert_false (first.file.query_exists ());
        assert_false (FileUtils.test (first.file.get_path () + ".json", FileTest.EXISTS));
        assert_cmpint (gallery.list ().length, CompareOperator.EQ, 1);
        assert_cmpint (changes, CompareOperator.EQ, 3);
    } catch (Error e) {
        error (e.message);
    }
}

async void check_requests () {
    var api = new ModelsApi ();
    try {
        yield api.generate ("a fox", 512, 768, 7, null, new Bytes ("start".data), 3.0);
        assert_cmpstr (last_route, CompareOperator.EQ, "/oculus/v1/images/generate");
        assert_cmpint ((int) last_request.get_int_member ("height"), CompareOperator.EQ, 768);
        assert_cmpint ((int) last_request.get_int_member ("seed"), CompareOperator.EQ, 7);
        assert_cmpstr (last_request.get_string_member ("init_image"), CompareOperator.EQ, Base64.encode ("start".data));
        assert_true (last_request.get_double_member ("strength") == 1.0);

        var video = yield api.generate_video ("a fox", 640, 384, 33, 16, -1, null);
        assert_cmpuint ((uint) video.get_size (), CompareOperator.EQ, 4);
        assert_cmpint ((int) last_request.get_int_member ("video_frames"), CompareOperator.EQ, 33);
        assert_false (last_request.has_member ("seed"));
    } catch (Error e) {
        error (e.message);
    }

    foreach (var status in new uint[] { 404, 409, 500 }) {
        generate_status = status;
        try {
            yield api.generate ("a fox", 512, 512, -1, null);
            assert_not_reached ();
        } catch (ApiError.NO_MODEL e) {
            assert_cmpuint (status, CompareOperator.EQ, 404);
        } catch (ApiError.INSTALLING e) {
            assert_cmpuint (status, CompareOperator.EQ, 409);
        } catch (ApiError.FAILED e) {
            assert_cmpuint (status, CompareOperator.EQ, 500);
            assert_cmpstr (e.message, CompareOperator.EQ, "The picture could not be made: out of memory");
        } catch (Error e) {
            error (e.message);
        }
    }

    Environment.set_variable ("OCULUS_MODELS_SOCKET", socket + ".nobody", true);
    try {
        yield new ModelsApi ().generate ("a fox", 512, 512, -1, null);
        assert_not_reached ();
    } catch (ApiError.NO_SERVICE e) {
        assert_true ("not running" in e.message);
    } catch (Error e) {
        error (e.message);
    }
    Environment.set_variable ("OCULUS_MODELS_SOCKET", socket, true);

    assert_true (yield AiCheck.is_on ());
    ai_enabled = false;
    assert_false (yield AiCheck.is_on ());

    var installer = new Installer ();
    yield installer.read_size ();
    assert_true (installer.download_gb == 4.0);
    installer.model_id = Installer.VIDEO_MODEL;
    yield installer.read_size ();
    assert_true (installer.download_gb == 9.0);
    assert_true (installer.watch == installer.video_watch);
}

void test_service () {
    var done = false;
    check_requests.begin (() => done = true);
    spin_until (() => done);
}

void type_prompt (MainWindow window, string text) {
    ((Gtk.TextView) find (window, typeof (Gtk.TextView))[0]).buffer.text = text;
}

void test_making () {
    var make = button (window, "Make Picture");
    assert_false (make.sensitive);
    type_prompt (window, "   ");
    assert_false (make.sensitive);
    type_prompt (window, "  a red fox  ");
    assert_true (make.sensitive);

    ((Gtk.DropDown) find (window, typeof (Gtk.DropDown))[0]).selected = 1;
    make.clicked ();
    assert_false (make.sensitive);
    spin_until (() => make.sensitive);
    assert_cmpstr (last_request.get_string_member ("prompt"), CompareOperator.EQ, "a red fox");
    assert_cmpint ((int) last_request.get_int_member ("width"), CompareOperator.EQ, 1216);
    assert_false (last_request.has_member ("init_image"));
    assert_cmpuint (count_files (".png"), CompareOperator.EQ, 1);
    assert_true (has_label (window, "a red fox"));

    // Starting from the picture on show sends it along
    button (window, "Make a new picture starting from this one").clicked ();
    make.clicked ();
    spin_until (() => make.sensitive);
    assert_true (last_request.has_member ("init_image"));
    assert_cmpuint (count_files (".png"), CompareOperator.EQ, 2);
    button (window, "Start from nothing again").clicked ();

    type_prompt (window, "");
    button (window, "Use this description again").clicked ();
    assert_cmpstr (((Gtk.TextView) find (window, typeof (Gtk.TextView))[0]).buffer.text, CompareOperator.EQ, "a red fox");

    // A failure is said, and nothing is saved
    generate_status = 500;
    make.clicked ();
    spin_until (() => make.sensitive);
    assert_true (has_label (window, "The picture could not be made: out of memory"));

    // Stop gives up on a picture that is taking too long
    generate_status = 200;
    generate_hangs = true;
    last_route = "";
    make.clicked ();
    spin_until (() => last_route != "");
    button (window, "Stop").clicked ();
    spin_until (() => make.sensitive);
    assert_true (has_label (window, "Stopped."));
    assert_cmpuint (count_files (".png"), CompareOperator.EQ, 2);
    generate_hangs = false;

    // A clip: the shape scaled to 640 on the long side, four seconds at 16 frames a second
    ((Gtk.DropDown) find (window, typeof (Gtk.DropDown))[1]).selected = 1;
    button (window, "Make Video").clicked ();
    spin_until (() => make.sensitive);
    assert_cmpstr (last_route, CompareOperator.EQ, "/oculus/v1/videos/generate");
    assert_cmpint ((int) last_request.get_int_member ("width"), CompareOperator.EQ, 640);
    assert_cmpint ((int) last_request.get_int_member ("video_frames"), CompareOperator.EQ, 65);
    assert_cmpuint (count_files (".webm"), CompareOperator.EQ, 1);
}

void test_trash () {
    type_prompt (window, "a hen");
    button (window, "Make Picture").clicked ();
    spin_until (() => count_files (".png") == 1 && button (window, "Make Picture").sensitive);
    button (window, "Copy the picture").clicked ();
    assert_true (window.get_clipboard ().formats.contain_gtype (typeof (Gdk.Texture)));
    button (window, "Move to Trash").clicked ();
    assert_cmpuint (count_files (".png"), CompareOperator.EQ, 0);
    assert_cmpuint (count_files (".json"), CompareOperator.EQ, 0);
    assert_false (has_label (window, "a hen"));
}

// No image model: the window offers it, follows the download, and then makes the picture that was asked for
void test_install () {
    generate_status = 404;
    type_prompt (window, "a boat");
    button (window, "Make Picture").clicked ();
    spin_until (() => has_label (window, "Install Image Model (4 GB)"));
    assert_true (has_label (window, "Get the Image Model"));

    Gtk.Button? install = null;
    foreach (var widget in find (window, typeof (Gtk.Button))) {
        foreach (var label in find (widget, typeof (Gtk.Label))) {
            if (((Gtk.Label) label).label == "Install Image Model (4 GB)") install = (Gtk.Button) widget;
        }
    }
    install.clicked ();
    var view = find (window, typeof (Marble.InstallView))[0];
    spin_until (() => bus_calls.length == 1 && view.get_mapped ());
    assert_cmpstr (bus_calls[0], CompareOperator.EQ, "start flux2-klein-4b");

    generate_status = 200;
    install_state = "done";
    spin_until (() => count_files (".png") == 1);
    assert_cmpstr (last_request.get_string_member ("prompt"), CompareOperator.EQ, "a boat");
    spin_until (() => has_label (window, "a boat"));
}

// Someone else is already installing the model: follow that install instead of offering one
void test_already_installing () {
    generate_status = 409;
    install_state = "downloading";
    type_prompt (window, "a kite");
    button (window, "Make Picture").clicked ();
    var view = find (window, typeof (Marble.InstallView))[0];
    spin_until (() => view.get_mapped ());
    assert_cmpint (bus_calls.length, CompareOperator.EQ, 0);
    generate_status = 200;
    install_state = "done";
    spin_until (() => count_files (".png") == 1);
}

// The window asks where the service is when it is made, so this one is made here
void test_no_service () {
    Environment.set_variable ("OCULUS_MODELS_SOCKET", socket + ".nobody", true);
    window = new MainWindow (app);
    window.present ();
    type_prompt (window, "a boat");
    button (window, "Make Picture").clicked ();
    spin_until (() => has_label (window, "Turn on AI"));
}

// With AI off, starting the app shows only the dialog that says so
void test_ai_off () {
    ai_enabled = false;
    var off = new Atelier.Application ();
    try {
        off.register ();
    } catch (Error e) {
        error (e.message);
    }
    off.activate ();
    spin_until (() => off.get_windows ().length () > 0);
    assert_cmpuint (off.get_windows ().length (), CompareOperator.EQ, 1);
    var dialog = off.get_windows ().data as AiOffDialog;
    assert_nonnull (dialog);
    assert_cmpstr (dialog.primary_text, CompareOperator.EQ, "AI is turned off");
    // Starting it again brings up the same dialog
    off.activate ();
    assert_cmpuint (off.get_windows ().length (), CompareOperator.EQ, 1);
    dialog.response (Gtk.ResponseType.CLOSE);
    assert_cmpuint (off.get_windows ().length (), CompareOperator.EQ, 0);
}

int main (string[] args) {
    try {
        root_dir = DirUtils.make_tmp ("atelier-test-XXXXXX");
    } catch (FileError e) {
        error (e.message);
    }
    Environment.set_variable ("HOME", root_dir, true);
    Environment.set_variable ("XDG_DATA_HOME", Path.build_filename (root_dir, "share"), true);
    socket = Path.build_filename (root_dir, "api.sock");
    Environment.set_variable ("OCULUS_MODELS_SOCKET", socket, true);
    if (Environment.find_program_in_path ("dbus-daemon") == null) {
        return 77;
    }
    // A session bus of the test's own, up before GTK. It forgets the display, so keep that
    var x11 = Environment.get_variable ("DISPLAY");
    var wayland = Environment.get_variable ("WAYLAND_DISPLAY");
    var test_bus = new TestDBus (TestDBusFlags.NONE);
    test_bus.add_service_dir ("/usr/share/dbus-1/services"); // as any session bus has
    test_bus.up ();
    if (x11 != null) {
        Environment.set_variable ("DISPLAY", x11, true);
    }
    if (wayland != null) {
        Environment.set_variable ("WAYLAND_DISPLAY", wayland, true);
    }

    Test.init (ref args);
    Log.set_always_fatal (LogLevelFlags.LEVEL_ERROR | LogLevelFlags.LEVEL_CRITICAL);
    if (!Gtk.init_check ()) {
        test_bus.stop ();
        remove_tree (root_dir);
        return 77;
    }
    Granite.init ();

    var server = (Soup.Server) Object.new (typeof (Soup.Server), null);
    server.add_handler (null, handle);
    var fake = new FakeModels ();
    var owned_name = false;
    try {
        server.listen (new UnixSocketAddress (socket), 0);
        var bus = Bus.get_sync (BusType.SESSION);
        bus.register_object ("/com/oculusdesktop/Models1", fake);
        Bus.own_name_on_connection (bus, "com.oculusdesktop.Models1", BusNameOwnerFlags.NONE, () => owned_name = true);
        app = new Gtk.Application ("com.oculusdesktop.AtelierTest", ApplicationFlags.NON_UNIQUE);
        app.register ();
    } catch (Error e) {
        error (e.message);
    }
    spin_until (() => owned_name);

    var suite = new TestSuite ("atelier");
    suite.add (new TestCase ("gallery", set_up, (fixture) => test_gallery (), tear_down));
    suite.add (new TestCase ("service", set_up, (fixture) => test_service (), tear_down));
    suite.add (new TestCase ("no-service", set_up, (fixture) => test_no_service (), tear_down));
    suite.add (new TestCase ("ai-off", set_up, (fixture) => test_ai_off (), tear_down));
    TestSuite.get_root ().add_suite ((owned) suite);
    var windows = new TestSuite ("window");
    windows.add (new TestCase ("making", set_up_window, (fixture) => test_making (), tear_down));
    windows.add (new TestCase ("trash", set_up_window, (fixture) => test_trash (), tear_down));
    windows.add (new TestCase ("install", set_up_window, (fixture) => test_install (), tear_down));
    windows.add (new TestCase ("already-installing", set_up_window, (fixture) => test_already_installing (),
                               tear_down));
    TestSuite.get_root ().add_suite ((owned) windows);
    var result = Test.run ();

    // The private bus goes away with the test: that must not end it first
    try {
        Bus.get_sync (BusType.SESSION).exit_on_close = false;
    } catch (IOError e) {
        error (e.message);
    }
    server.disconnect ();
    test_bus.stop ();
    remove_tree (root_dir);
    return result;
}
