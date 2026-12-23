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
    private Gtk.Button generate_button;
    private Gtk.Button cancel_button;
    private Gtk.Picture shown;
    private Gtk.Label caption;
    private Gtk.Label status;
    private Gtk.Spinner spinner;
    private Gtk.Box actions;
    private Gtk.Box strip;
    private Granite.Placeholder placeholder;
    private Gtk.Button placeholder_button;
    private Gtk.ProgressBar install_progress;
    private Granite.Toast toast;
    private Picture? current = null;
    private Cancellable? cancel = null;
    private uint pulse_source = 0;
    private bool no_model = false;

    // Width and height for each shape; sizes a laptop GPU can manage
    private const int[,] SHAPES = { { 1024, 1024 }, { 1216, 832 }, { 832, 1216 }, { 768, 768 }, { 512, 512 } };

    public MainWindow (Gtk.Application application) {
        Object (application: application, title: _("Atelier"), default_width: 900, default_height: 720);
        build ();
        gallery.changed.connect (fill_strip);
        fill_strip ();
        installer.finished.connect (on_install_finished);
        installer.read_size.begin ();

        var pictures = gallery.list ();
        if (pictures.length > 0) show_picture (pictures[0]);

        // For checking the window off-screen: ATELIER_SCREENSHOT=<file>[,<seconds>[,<prompt>]] saves the window and quits.
        // With a prompt it makes that picture first.
        var shot = Environment.get_variable ("ATELIER_SCREENSHOT");
        if (shot != null) {
            var parts = shot.split (",", 3);
            if (parts.length > 2) {
                prompt.buffer.text = parts[2];
                generate ();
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

        var buttons = new Gtk.Box (VERTICAL, 6) { valign = START };
        buttons.append (shape);
        buttons.append (generate_button);
        buttons.append (cancel_button);

        var input = new Gtk.Box (HORIZONTAL, 12) { margin_start = 18, margin_end = 18, margin_top = 12 };
        input.append (prompt_overlay);
        input.append (buttons);

        // The picture
        shown = new Gtk.Picture () { can_shrink = true, content_fit = CONTAIN, vexpand = true, hexpand = true, margin_top = 12 };
        spinner = new Gtk.Spinner () { halign = CENTER, valign = CENTER, width_request = 48, height_request = 48 };
        var picture_overlay = new Gtk.Overlay () { child = shown, vexpand = true };
        picture_overlay.add_overlay (spinner);

        status = new Gtk.Label ("") { wrap = true, justify = CENTER, visible = false };
        caption = new Gtk.Label ("") { wrap = true, lines = 2, ellipsize = END, max_width_chars = 80, justify = CENTER };
        caption.add_css_class (Granite.CssClass.DIM);

        actions = new Gtk.Box (HORIZONTAL, 6) { halign = CENTER, visible = false };
        var copy_button = new Gtk.Button.from_icon_name ("edit-copy-symbolic") { tooltip_text = _("Copy the picture") };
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
        foreach (var b in new Gtk.Button[] { copy_button, folder_button, reuse_button, delete_button }) actions.append (b);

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
        studio.append (picture_overlay);
        studio.append (status);
        studio.append (caption);
        studio.append (actions);
        studio.append (strip_scroll);

        // When the service or the model is missing
        placeholder = new Granite.Placeholder ("") { vexpand = true };
        placeholder_button = placeholder.append_button (new ThemedIcon ("preferences-system"), _("Open AI Settings"), "");
        placeholder_button.clicked.connect (on_placeholder_button);
        install_progress = new Gtk.ProgressBar () { visible = false, margin_start = 50, margin_end = 50, margin_top = 12 };
        var placeholder_box = new Gtk.Box (VERTICAL, 0);
        placeholder_box.append (placeholder);
        placeholder_box.append (install_progress);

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
        run.begin (text, SHAPES[i, 0], SHAPES[i, 1], cancel);
    }

    private async void run (string text, int width, int height, Cancellable token) {
        try {
            var png = yield api.generate (text, width, height, -1, token);
            var p = gallery.save (png, text);
            show_picture (p);
            status.visible = false;
            stack.visible_child_name = "studio";
            no_model = false;
        } catch (IOError.CANCELLED e) {
            status.label = _("Stopped.");
        } catch (ApiError.NO_MODEL e) {
            no_model = true;
            show_placeholder (State.NO_MODEL);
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

    private enum State { NO_MODEL, NO_SERVICE }

    private void show_placeholder (State state) {
        if (installer.busy) return;
        placeholder.title = state == State.NO_MODEL ? _("Get the Image Model") : _("Turn on AI");
        placeholder.description = state == State.NO_MODEL
            ? _("Atelier makes pictures with a model that runs on this computer. Install it here, or manage models in Settings, AI.")
            : _("Atelier makes pictures with the model service, which is not running. Open Settings, AI to check it.");
        var label = state == State.NO_MODEL
            ? (installer.download_gib > 0 ? _("Install Image Model (%.0f GB)").printf (installer.download_gib * 1.073741824) : _("Install Image Model"))
            : _("Open AI Settings");
        placeholder_button.child = new Gtk.Label (label);
        stack.visible_child_name = "placeholder";
    }

    private void on_placeholder_button () {
        if (no_model) {
            placeholder_button.sensitive = false;
            placeholder.description = _("Downloading the image model. This is a large download and it can take a while.");
            install_progress.visible = true;
            pulse_source = Timeout.add (150, () => {
                install_progress.pulse ();
                return Source.CONTINUE;
            });
            installer.install.begin ();
        } else {
            try {
                AppInfo.launch_default_for_uri ("settings://system/ai", null);
            } catch (Error e) {
                warning ("Could not open the AI settings: %s", e.message);
            }
        }
    }

    private void on_install_finished (string? error) {
        if (pulse_source != 0) {
            Source.remove (pulse_source);
            pulse_source = 0;
        }
        install_progress.visible = false;
        placeholder_button.sensitive = true;
        if (error == null) {
            stack.visible_child_name = "studio";
            no_model = false;
            generate ();
        } else {
            placeholder.description = _("The image model could not be installed: %s").printf (error);
        }
    }

    private void show_picture (Picture p) {
        current = p;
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
