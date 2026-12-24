/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Oculus Desktop
 */

public class Atelier.Application : Gtk.Application {
    public const string ID = "com.oculusdesktop.Atelier";

    private MainWindow? window = null;

    public Application () {
        Object (application_id: ID, flags: ApplicationFlags.DEFAULT_FLAGS);
    }

    protected override void startup () {
        base.startup ();
        Granite.init ();
        Gtk.Window.set_default_icon_name (ID);

        var quit_action = new SimpleAction ("quit", null);
        quit_action.activate.connect (quit);
        add_action (quit_action);
        set_accels_for_action ("app.quit", { "<Control>q" });
        set_accels_for_action ("window.close", { "<Control>w" });
        set_accels_for_action ("win.generate", { "<Control>Return" });
    }


    private bool checking = false;
    private bool answered = false;
    private bool ai_on = false;
    private AiOffDialog? off_dialog = null;

    // Hold the app until we know whether AI is on: with AI off it shows only a dialog that says so (no window of the app)
    protected override void activate () {
        if (answered) {
            if (ai_on) show_window ();
            else show_ai_off ();
            return;
        }
        if (checking) return;
        checking = true;
        hold ();
        AiCheck.is_on.begin ((obj, res) => {
            ai_on = AiCheck.is_on.end (res);
            answered = true;
            if (ai_on) {
                begin_session ();
                show_window ();
            } else {
                show_ai_off ();
            }
            release ();
        });
    }

    // The app stays alive while the dialog is open and ends when it closes
    private void show_ai_off () {
        if (off_dialog == null) {
            off_dialog = new AiOffDialog ();
            off_dialog.close_request.connect (() => {
                off_dialog = null;
                return false;
            });
            add_window (off_dialog);
        }
        off_dialog.present ();
    }

    private void begin_session () {
    }

    private void show_window () {
        if (window == null) window = new MainWindow (this);
        window.present ();
    }

}
