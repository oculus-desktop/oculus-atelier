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

    protected override void activate () {
        if (window == null) window = new MainWindow (this);
        window.present ();
    }
}
