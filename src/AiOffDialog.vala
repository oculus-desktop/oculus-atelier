/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Oculus Desktop
 */

// Shown instead of the window when the app is started with AI turned off, so that starting it never ends in silence.
public class Atelier.AiOffDialog : Granite.MessageDialog {
    public AiOffDialog () {
        Object (
            primary_text: _("AI is turned off"),
            secondary_text: _("Atelier makes pictures and video with AI, so it can't start. You can turn AI on in AI Settings."),
            buttons: Gtk.ButtonsType.NONE
        );
    }

    construct {
        image_icon = new ThemedIcon ("dialog-information");
        add_button (_("Close"), Gtk.ResponseType.CLOSE);
        var settings_button = (Gtk.Button) add_button (_("Open AI Settings"), Gtk.ResponseType.ACCEPT);
        settings_button.add_css_class (Granite.CssClass.SUGGESTED);
        set_default_response (Gtk.ResponseType.ACCEPT);
        response.connect ((id) => {
            if (id == Gtk.ResponseType.ACCEPT) {
                try {
                    AppInfo.launch_default_for_uri ("settings://system/ai", null);
                } catch (Error e) {
                    warning ("Could not open AI Settings: %s", e.message);
                }
            }
            destroy ();
        });
    }
}
