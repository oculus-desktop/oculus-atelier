/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Oculus Desktop
 */

public class Atelier.MainWindow : Gtk.ApplicationWindow {
    private ModelsApi api = new ModelsApi ();
    private Gallery gallery = new Gallery ();
    private Installer installer = new Installer ();

    private Gtk.Stack stack;
    private Gtk.TextView prompt;
    private Gtk.DropDown shape;
    private Gtk.Box start_row;
    private Gtk.Label start_label;
    private Gtk.Scale strength;
    private Bytes? start_picture = null;
    private Gtk.Button generate_button;
    private Gtk.Button cancel_button;
    private Gtk.Picture shown;
    private Gtk.Video player;
    private Gtk.Stack shown_stack;
    private Gtk.Button make_video_button;
    private Gtk.DropDown length;
    private bool video_mode = false;
    private Gtk.Button copy_button;
    private Gtk.Button start_button;
    private Gtk.Label caption;
    private Gtk.Label status;
    private Gtk.Spinner spinner;
    private Gtk.Box actions;
    private Gtk.Box strip;
    private Granite.Placeholder placeholder;
    private Gtk.Button placeholder_button;
    private Marble.InstallView image_install_view;
    private Marble.InstallView video_install_view;
    private bool looking_for_install = false;
    private Granite.Toast toast;
    private Picture? current = null;
    private Cancellable? cancel = null;
    private bool no_model = false;

    // Width and height for each shape; sizes a laptop GPU can manage
    private const int[,] SHAPES = { { 1024, 1024 }, { 1216, 832 }, { 832, 1216 }, { 768, 768 }, { 512, 512 } };

    public MainWindow (Gtk.Application application) {
        Object (application: application, title: _("Atelier"), default_width: 900, default_height: 720);
        build ();
        gallery.changed.connect (fill_strip);
        fill_strip ();
        installer.image_watch.changed.connect (refresh_placeholder);
        installer.video_watch.changed.connect (refresh_placeholder);
        installer.image_watch.finished.connect (on_install_finished);
        installer.video_watch.finished.connect (on_install_finished);
        installer.read_size.begin ();

        var pictures = gallery.list ();
        if (pictures.length > 0) show_picture (pictures[0]);

        // For checking the window off-screen: ATELIER_SCREENSHOT=<file>[,<seconds>[,<prompt>]] saves the window and quits.
        // With a prompt it makes that picture first.
        var shot = Environment.get_variable ("ATELIER_SCREENSHOT");
        if (shot != null) {
            var parts = shot.split (",", 3);
            // ATELIER_START=<picture> starts the picture from that file
            var start_file = Environment.get_variable ("ATELIER_START");
            if (start_file != null) {
                try {
                    uint8[] data;
                    File.new_for_path (start_file).load_contents (null, out data, null);
                    set_start_picture (new Bytes (data), Path.get_basename (start_file));
                } catch (Error e) {
                    warning ("%s", e.message);
                }
            }
            if (parts.length > 2) {
                prompt.buffer.text = parts[2];
                if (Environment.get_variable ("ATELIER_VIDEO") != null) generate_video (); else generate ();
            }
            Timeout.add_seconds (parts.length > 1 ? (uint) int.parse (parts[1]) : 4, () => {
                save_screenshot (parts[0]);
                return Source.REMOVE;
            });
        }
    }

    private void save_screenshot (string path) {
        var paintable = new Gtk.WidgetPaintable (this);
        var snapshot = new Gtk.Snapshot ();
        paintable.snapshot (snapshot, get_width (), get_height ());
        var node = snapshot.free_to_node ();
        var texture = get_native ().get_renderer ().render_texture (node, null);
        texture.save_to_png (path);
        print ("saved %s\n", path);
        application.quit ();
    }

    private void build () {
        var header = new Gtk.HeaderBar ();
        header.add_css_class (Granite.STYLE_CLASS_FLAT);
        set_titlebar (header);

        prompt = new Gtk.TextView () {
            wrap_mode = WORD_CHAR,
            top_margin = 8,
            bottom_margin = 8,
            left_margin = 8,
            right_margin = 8,
            accepts_tab = false
        };
        var prompt_scroll = new Gtk.ScrolledWindow () {
            child = prompt,
            min_content_height = 64,
            max_content_height = 120,
            has_frame = true,
            hexpand = true
        };
        // The hint under an empty prompt
        var hint = new Gtk.Label (_("Describe a picture…")) {
            halign = START,
            valign = START,
            margin_start = 12,
            margin_top = 8,
            can_target = false
        };
        hint.add_css_class (Granite.CssClass.DIM);
        prompt.buffer.changed.connect (() => {
            hint.visible = prompt.buffer.text == "";
            update_buttons ();
        });
        var prompt_overlay = new Gtk.Overlay () { child = prompt_scroll, hexpand = true };
        prompt_overlay.add_overlay (hint);

        shape = new Gtk.DropDown.from_strings ({
            _("Square"), _("Landscape"), _("Portrait"), _("Small square"), _("Draft")
        });
        shape.tooltip_text = _("Shape and size. Smaller pictures are faster.");

        generate_button = new Gtk.Button.with_label (_("Make Picture"));
        generate_button.add_css_class (Granite.CssClass.SUGGESTED);
        generate_button.clicked.connect (generate);
        cancel_button = new Gtk.Button.with_label (_("Stop")) { visible = false };
        cancel_button.clicked.connect (() => {
            if (cancel != null) cancel.cancel ();
        });

        var open_button = new Gtk.Button.from_icon_name ("document-open-symbolic") {
            tooltip_text = _("Start from a picture on this computer")
        };
        open_button.clicked.connect (choose_start_picture);
        var shape_row = new Gtk.Box (HORIZONTAL, 6);
        shape.hexpand = true;
        shape_row.append (shape);
        shape_row.append (open_button);

        make_video_button = new Gtk.Button.with_label (_("Make Video"));
        make_video_button.tooltip_text = _("A short clip from the description. It takes much longer than a picture.");
        make_video_button.clicked.connect (generate_video);
        length = new Gtk.DropDown.from_strings ({ _("2 seconds"), _("4 seconds"), _("6 seconds") });
        length.tooltip_text = _("How long the clip is");
        var video_row = new Gtk.Box (HORIZONTAL, 6);
        make_video_button.hexpand = true;
        video_row.append (make_video_button);
        video_row.append (length);

        var buttons = new Gtk.Box (VERTICAL, 6) { valign = START };
        buttons.append (shape_row);
        buttons.append (generate_button);
        buttons.append (video_row);
        buttons.append (cancel_button);

        var input = new Gtk.Box (HORIZONTAL, 12) { margin_start = 18, margin_end = 18, margin_top = 12 };
        input.append (prompt_overlay);
        input.append (buttons);

        // Shown while the next picture starts from another one
        start_label = new Gtk.Label ("") { xalign = 0, ellipsize = END };
        strength = new Gtk.Scale.with_range (HORIZONTAL, 0.2, 0.95, 0.05) {
            hexpand = true, draw_value = false, width_request = 180,
            tooltip_text = _("How far the new picture may move away from the one it starts from")
        };
        strength.set_value (0.4);
        strength.add_mark (0.2, BOTTOM, _("Stay close"));
        strength.add_mark (0.95, BOTTOM, _("Change more"));
        var clear_start = new Gtk.Button.from_icon_name ("window-close-symbolic") {
            tooltip_text = _("Start from nothing again"), valign = CENTER
        };
        clear_start.add_css_class ("flat");
        clear_start.clicked.connect (() => set_start_picture (null, ""));
        start_row = new Gtk.Box (HORIZONTAL, 12) { margin_start = 18, margin_end = 18, margin_top = 6, visible = false };
        start_row.append (start_label);
        start_row.append (strength);
        start_row.append (clear_start);

        // The picture
        shown = new Gtk.Picture () { can_shrink = true, content_fit = CONTAIN, vexpand = true, hexpand = true, margin_top = 12 };
        spinner = new Gtk.Spinner () { halign = CENTER, valign = CENTER, width_request = 48, height_request = 48 };
        player = new Gtk.Video () { loop = true, autoplay = true, vexpand = true, hexpand = true, margin_top = 12 };
        shown_stack = new Gtk.Stack ();
        shown_stack.add_named (shown, "picture");
        shown_stack.add_named (player, "video");
        var picture_overlay = new Gtk.Overlay () { child = shown_stack, vexpand = true };
        picture_overlay.add_overlay (spinner);

        status = new Gtk.Label ("") { wrap = true, justify = CENTER, visible = false };
        caption = new Gtk.Label ("") { wrap = true, lines = 2, ellipsize = END, max_width_chars = 80, justify = CENTER };
        caption.add_css_class (Granite.CssClass.DIM);

        actions = new Gtk.Box (HORIZONTAL, 6) { halign = CENTER, visible = false };
        copy_button = new Gtk.Button.from_icon_name ("edit-copy-symbolic") { tooltip_text = _("Copy the picture") };
        copy_button.clicked.connect (copy_picture);
        var folder_button = new Gtk.Button.from_icon_name ("folder-symbolic") { tooltip_text = _("Show in folder") };
        folder_button.clicked.connect (() => {
            if (current != null) new Gtk.FileLauncher (current.file).open_containing_folder.begin (this, null);
        });
        var reuse_button = new Gtk.Button.from_icon_name ("view-refresh-symbolic") { tooltip_text = _("Use this description again") };
        reuse_button.clicked.connect (() => {
            if (current != null) prompt.buffer.text = current.prompt;
        });
        var delete_button = new Gtk.Button.from_icon_name ("edit-delete-symbolic") { tooltip_text = _("Move to Trash") };
        delete_button.clicked.connect (trash_picture);
        start_button = new Gtk.Button.from_icon_name ("insert-image-symbolic") {
            tooltip_text = _("Make a new picture starting from this one")
        };
        start_button.clicked.connect (() => {
            if (current == null) return;
            try {
                uint8[] data;
                current.file.load_contents (null, out data, null);
                set_start_picture (new Bytes (data), current.file.get_basename ());
            } catch (Error e) {
                status.label = e.message;
                status.visible = true;
            }
        });
        foreach (var b in new Gtk.Button[] { copy_button, start_button, folder_button, reuse_button, delete_button }) actions.append (b);

        strip = new Gtk.Box (HORIZONTAL, 6);
        var strip_scroll = new Gtk.ScrolledWindow () {
            child = strip,
            vscrollbar_policy = NEVER,
            height_request = 100,
            margin_start = 18,
            margin_end = 18,
            margin_bottom = 12
        };

        var studio = new Gtk.Box (VERTICAL, 6);
        studio.append (input);
        studio.append (start_row);
        studio.append (picture_overlay);
        studio.append (status);
        studio.append (caption);
        studio.append (actions);
        studio.append (strip_scroll);

        // When the service or the model is missing
        placeholder = new Granite.Placeholder ("") { vexpand = true };
        placeholder_button = placeholder.append_button (new ThemedIcon ("preferences-system"), _("Open AI Settings"), "");
        placeholder_button.clicked.connect (on_placeholder_button);
        // The download the service is making, in every state of it: the same card in every app that needs a model
        image_install_view = new Marble.InstallView (installer.image_watch) { visible = false, vexpand = true };
        video_install_view = new Marble.InstallView (installer.video_watch) { visible = false, vexpand = true };
        var placeholder_box = new Gtk.Box (VERTICAL, 0);
        placeholder_box.append (placeholder);
        placeholder_box.append (image_install_view);
        placeholder_box.append (video_install_view);

        stack = new Gtk.Stack ();
        stack.add_named (studio, "studio");
        stack.add_named (placeholder_box, "placeholder");
        toast = new Granite.Toast ("");
        var overlay = new Gtk.Overlay () { child = stack };
        overlay.add_overlay (toast);
        child = overlay;

        var generate_action = new SimpleAction ("generate", null);
        generate_action.activate.connect (generate);
        add_action (generate_action);
        update_buttons ();
    }

    private void update_buttons () {
        generate_button.sensitive = cancel == null && prompt.buffer.text.strip () != "";
        make_video_button.sensitive = generate_button.sensitive;
    }

    private void generate () {
        var text = prompt.buffer.text.strip ();
        if (text == "" || cancel != null) return;
        cancel = new Cancellable ();
        spinner.start ();
        status.label = _("Making your picture… the first one takes longer while the model loads.");
        status.visible = true;
        cancel_button.visible = true;
        update_buttons ();
        var i = (int) shape.selected;
        run.begin (text, SHAPES[i, 0], SHAPES[i, 1], cancel, start_picture, strength.get_value ());
    }

    // Video sizes: the picture shapes scaled down so the long side is 640 (the model works in multiples of 32)
    private void video_size (int index, out int width, out int height) {
        double scale = 640.0 / double.max (SHAPES[index, 0], SHAPES[index, 1]);
        width = ((int) (SHAPES[index, 0] * scale) / 32) * 32;
        height = ((int) (SHAPES[index, 1] * scale) / 32) * 32;
    }

    private void generate_video () {
        var text = prompt.buffer.text.strip ();
        if (text == "" || cancel != null) return;
        cancel = new Cancellable ();
        spinner.start ();
        status.label = _("Making your video… this takes several minutes, and longer the first time while the model loads.");
        status.visible = true;
        cancel_button.visible = true;
        update_buttons ();
        int w, h;
        video_size ((int) shape.selected, out w, out h);
        var seconds = 2 * ((int) length.selected + 1);
        run_video.begin (text, w, h, seconds * 16 + 1, 16, cancel);
    }

    private async void run_video (string text, int width, int height, int frames, int fps, Cancellable token) {
        try {
            var webm = yield api.generate_video (text, width, height, frames, fps, -1, token);
            var p = gallery.save_video (webm, text);
            show_video (p);
            status.visible = false;
            stack.visible_child_name = "studio";
            no_model = false;
        } catch (IOError.CANCELLED e) {
            status.label = _("Stopped.");
        } catch (ApiError.NO_MODEL e) {
            no_model = true;
            video_mode = true;
            installer.model_id = Installer.VIDEO_MODEL;
            installer.read_size.begin ();
            show_placeholder (State.NO_MODEL);
        } catch (ApiError.INSTALLING e) {
            installing (true);
        } catch (ApiError.NO_SERVICE e) {
            show_placeholder (State.NO_SERVICE);
        } catch (Error e) {
            status.label = e.message;
        }
        spinner.stop ();
        cancel_button.visible = false;
        cancel = null;
        update_buttons ();
    }

    private void show_video (Picture p) {
        current = p;
        player.set_file (p.file);
        shown_stack.visible_child_name = "video";
        caption.label = p.prompt;
        actions.visible = true;
        copy_button.visible = false;
        start_button.visible = false;
    }

    private void set_start_picture (Bytes? data, string name) {
        start_picture = data;
        start_row.visible = data != null;
        start_label.label = data != null ? _("Starting from %s").printf (name) : "";
    }

    private void choose_start_picture () {
        var filter = new Gtk.FileFilter ();
        filter.name = _("Pictures");
        filter.add_mime_type ("image/png");
        filter.add_mime_type ("image/jpeg");
        filter.add_mime_type ("image/webp");
        var filters = new ListStore (typeof (Gtk.FileFilter));
        filters.append (filter);
        var dialog = new Gtk.FileDialog () { title = _("Start from a Picture"), filters = filters, default_filter = filter };
        dialog.open.begin (this, null, (obj, res) => {
            try {
                var file = dialog.open.end (res);
                var info = file.query_info ("standard::size", NONE);
                if (info.get_size () > 32 * 1024 * 1024) {
                    status.label = _("That picture is too large to start from. Pictures up to 32 MB work.");
                    status.visible = true;
                    return;
                }
                uint8[] data;
                file.load_contents (null, out data, null);
                set_start_picture (new Bytes (data), file.get_basename ());
            } catch (Error e) {
                if (!(e is Gtk.DialogError.DISMISSED)) {
                    status.label = e.message;
                    status.visible = true;
                }
            }
        });
    }

    private async void run (string text, int width, int height, Cancellable token, Bytes? start, double how_far) {
        try {
            var png = yield api.generate (text, width, height, -1, token, start, how_far);
            var p = gallery.save (png, text);
            show_picture (p);
            status.visible = false;
            stack.visible_child_name = "studio";
            no_model = false;
        } catch (IOError.CANCELLED e) {
            status.label = _("Stopped.");
        } catch (ApiError.NO_MODEL e) {
            no_model = true;
            video_mode = false;
            installer.model_id = Installer.IMAGE_MODEL;
            installer.read_size.begin ();
            show_placeholder (State.NO_MODEL);
        } catch (ApiError.INSTALLING e) {
            installing (false);
        } catch (ApiError.NO_SERVICE e) {
            show_placeholder (State.NO_SERVICE);
        } catch (Error e) {
            status.label = e.message;
        }
        spinner.stop ();
        cancel_button.visible = false;
        cancel = null;
        update_buttons ();
    }

    // The model is being installed (by another app, or by AI Settings, or by an install here that was left behind): follow it
    private void installing (bool video) {
        no_model = true;
        video_mode = video;
        installer.model_id = video ? Installer.VIDEO_MODEL : Installer.IMAGE_MODEL;
        installer.read_size.begin ();
        show_placeholder (State.NO_MODEL);
        if (looking_for_install || installer.busy) return;
        looking_for_install = true;
        var watch = installer.watch;
        watch.attach.begin ((obj, res) => {
            var found = watch.attach.end (res);
            looking_for_install = false;
            if (!found && !installer.busy) {
                // It ended between the answer and the look: the model is there now, so make the picture again
                on_install_finished (true, "");
            }
        });
    }

    private enum State { NO_MODEL, NO_SERVICE }

    private void show_placeholder (State state) {
        var failed = installer.watch.status != null && installer.watch.status.state == "failed";
        if (state == State.NO_MODEL && (installer.busy || failed)) {
            placeholder.visible = false;
            image_install_view.visible = !video_mode;
            video_install_view.visible = video_mode;
            stack.visible_child_name = "placeholder";
            return;
        }
        placeholder.visible = true;
        image_install_view.visible = false;
        video_install_view.visible = false;
        placeholder.title = state == State.NO_MODEL ? (video_mode ? _("Get the Video Model") : _("Get the Image Model")) : _("Turn on AI");
        placeholder.description = state == State.NO_MODEL
            ? (video_mode
                ? _("Atelier makes videos with a model that runs on this computer. Install it here, or manage models in AI Settings.")
                : _("Atelier makes pictures with a model that runs on this computer. Install it here, or manage models in AI Settings."))
            : _("Atelier makes pictures with the model service, which is not running. Open AI Settings to check it.");
        var label = state == State.NO_MODEL
            ? (video_mode
                ? (installer.download_gb > 0 ? _("Install Video Model (%.0f GB)").printf (installer.download_gb) : _("Install Video Model"))
                : (installer.download_gb > 0 ? _("Install Image Model (%.0f GB)").printf (installer.download_gb) : _("Install Image Model")))
            : _("Open AI Settings");
        placeholder_button.child = new Gtk.Label (label);
        stack.visible_child_name = "placeholder";
    }

    // Progress, a failure or a cancel changes what the placeholder shows
    private void refresh_placeholder () {
        if (no_model && stack.visible_child_name == "placeholder") show_placeholder (State.NO_MODEL);
    }

    private void on_placeholder_button () {
        if (no_model) {
            installer.watch.start.begin ();
            show_placeholder (State.NO_MODEL);
        } else {
            try {
                AppInfo.launch_default_for_uri ("settings://system/ai", null);
            } catch (Error e) {
                warning ("Could not open the AI settings: %s", e.message);
            }
        }
    }

    // The install is over. Installed: the picture (or video) is made. Failed: the card says why and offers another try.
    // Cancelled: the button comes back.
    private void on_install_finished (bool installed, string error) {
        if (installed) {
            stack.visible_child_name = "studio";
            no_model = false;
            if (video_mode) generate_video (); else generate ();
        } else {
            show_placeholder (State.NO_MODEL);
        }
    }

    private void show_picture (Picture p) {
        current = p;
        player.set_file (null);
        shown_stack.visible_child_name = "picture";
        copy_button.visible = true;
        start_button.visible = true;
        try {
            shown.paintable = Gdk.Texture.from_file (p.file);
        } catch (Error e) {
            warning ("Could not show %s: %s", p.file.get_path (), e.message);
        }
        caption.label = p.prompt;
        actions.visible = true;
    }

    private void fill_strip () {
        Gtk.Widget? c;
        while ((c = strip.get_first_child ()) != null) strip.remove (c);
        foreach (var p in gallery.list ()) {
            Gdk.Texture texture;
            try {
                texture = Gdk.Texture.from_file (p.file);
            } catch (Error e) {
                continue;
            }
            var thumb = new Gtk.Picture.for_paintable (texture) { can_shrink = true, content_fit = COVER, width_request = 80, height_request = 80 };
            var button = new Gtk.Button () { child = thumb, tooltip_text = p.prompt };
            button.add_css_class ("flat");
            var picture = p;
            button.clicked.connect (() => show_picture (picture));
            strip.append (button);
        }
    }

    private void copy_picture () {
        if (current == null) return;
        try {
            get_clipboard ().set_texture (Gdk.Texture.from_file (current.file));
            toast.title = _("Copied");
            toast.send_notification ();
        } catch (Error e) {
            warning ("Could not copy: %s", e.message);
        }
    }

    private void trash_picture () {
        if (current == null) return;
        try {
            gallery.remove (current);
            current = null;
            shown.paintable = null;
            caption.label = "";
            actions.visible = false;
            var rest = gallery.list ();
            if (rest.length > 0) show_picture (rest[0]);
        } catch (Error e) {
            toast.title = _("Could not move it to Trash");
            toast.send_notification ();
        }
    }
}
