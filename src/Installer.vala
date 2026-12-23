/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Oculus Desktop
 */

[DBus (name = "com.oculusdesktop.Models1")]
private interface Atelier.ModelsBus : Object {
    public abstract async void install (string id) throws DBusError, IOError;
    public abstract async string get_catalog () throws DBusError, IOError;
}

// Installs the image (or video) model through the model service, the same call AI Settings makes. The service downloads it
// (several GiB), checks it and keeps it; Atelier only asks and waits.
public class Atelier.Installer : Object {
    public const string IMAGE_MODEL = "flux2-klein-4b";
    public const string VIDEO_MODEL = "wan-2.2-ti2v-5b";

    // The model to install and to show the size of: the image model, or the video one
    public string model_id { get; set; default = IMAGE_MODEL; }

    public bool busy { get; private set; default = false; }
    public double download_gib { get; private set; default = 0; }
    public signal void finished (string? error);

    public async void install () {
        if (busy) return;
        busy = true;
        string? failure = null;
        try {
            ModelsBus bus = yield Bus.get_proxy<ModelsBus> (BusType.SESSION, "com.oculusdesktop.Models1",
                                                            "/com/oculusdesktop/Models1");
            yield bus.install (model_id);
        } catch (Error e) {
            failure = e.message;
        }
        busy = false;
        finished (failure);
    }

    // The size to show on the button, from the service's catalog
    public async void read_size () {
        try {
            ModelsBus bus = yield Bus.get_proxy<ModelsBus> (BusType.SESSION, "com.oculusdesktop.Models1",
                                                            "/com/oculusdesktop/Models1");
            var parser = new Json.Parser ();
            parser.load_from_data (yield bus.get_catalog ());
            var root = parser.get_root ();
            Json.Array models = root.get_node_type () == Json.NodeType.ARRAY
                ? root.get_array () : root.get_object ().get_array_member ("models");
            foreach (var n in models.get_elements ()) {
                var o = n.get_object ();
                if (o.get_string_member ("id") == model_id) download_gib = o.get_double_member ("download_gib");
            }
        } catch (Error e) {
            debug ("No catalog: %s", e.message);
        }
    }
}
