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

    // Hold the app until we know whether AI is on: with AI off it quits without ever showing a window
    protected override void activate () {
        if (answered) {
            if (ai_on) show_window ();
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
            }
            release ();
            if (!ai_on) quit ();
        });
    }

    private void begin_session () {
    }

    private void show_window () {
        if (window == null) window = new MainWindow (this);
        window.present ();
    }

}
