/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Oculus Desktop
 */

// This app is made entirely of AI. Whether AI is on is one global per-user setting (com.oculusdesktop.ai, key "enabled").
// When it is off the app quits at once, without a window, so nothing shows that it exists. A native install reads the
// setting directly; a Flatpak asks the model service. An answer that does not come in time counts as off.
namespace Atelier.AiCheck {
    public async bool is_on () {
        var source = SettingsSchemaSource.get_default ();
        if (Environment.get_variable ("OCULUS_MODELS_SOCKET") == null && source != null
            && source.lookup ("com.oculusdesktop.ai", true) != null) {
            return new Settings ("com.oculusdesktop.ai").get_boolean ("enabled");
        }
        var cancel = new Cancellable ();
        var timed_out = false;
        var timer = Timeout.add_seconds (8, () => {
            timed_out = true;
            cancel.cancel ();
            return Source.REMOVE;
        });
        var enabled = yield new Marble.ModelsClient ().is_enabled (cancel);
        if (!timed_out) Source.remove (timer);
        return enabled && !timed_out;
    }
}
