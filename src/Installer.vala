/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Oculus Desktop
 */

// Gets the image (or video) model through the model service, the same install AI Settings makes. The service downloads it
// (several GiB), checks it and keeps it, and goes on doing so whatever Atelier does; Atelier asks, then follows the install,
// and picks it up again when it finds one already running (started here earlier, or in AI Settings).
public class Atelier.Installer : Object {
    public const string IMAGE_MODEL = "flux2-klein-4b";
    public const string VIDEO_MODEL = "wan-2.2-ti2v-5b";

    public Marble.ModelsClient client { get; private set; default = new Marble.ModelsClient (); }
    public Marble.InstallWatch image_watch { get; private set; }
    public Marble.InstallWatch video_watch { get; private set; }

    // The model to install and to show the size of: the image model, or the video one
    public string model_id { get; set; default = IMAGE_MODEL; }
    public double download_gb { get; private set; default = 0; }

    public Installer () {
        image_watch = new Marble.InstallWatch (client, IMAGE_MODEL);
        image_watch.model_name = _("Image model");
        video_watch = new Marble.InstallWatch (client, VIDEO_MODEL);
        video_watch.model_name = _("Video model");
    }

    // The watch for the model that is wanted now
    public Marble.InstallWatch watch {
        get { return model_id == VIDEO_MODEL ? video_watch : image_watch; }
    }

    public bool busy {
        get { return watch.watching; }
    }

    // The size to show on the button, from the service's catalog
    public async void read_size () {
        try {
            var bytes = yield catalog_bytes (model_id);
            download_gb = bytes / 1e9;
        } catch (Error e) {
            debug ("No catalog: %s", e.message);
        }
    }

    private async int64 catalog_bytes (string id) throws Error {
        var bus = yield Bus.get (BusType.SESSION);
        var reply = yield bus.call ("com.oculusdesktop.Models1", "/com/oculusdesktop/Models1", "com.oculusdesktop.Models1",
                                    "GetCatalog", null, new VariantType ("(s)"), DBusCallFlags.NO_AUTO_START, 5000);
        string text;
        reply.get ("(s)", out text);
        var parser = new Json.Parser ();
        parser.load_from_data (text);
        var root = parser.get_root ();
        Json.Array models = root.get_node_type () == Json.NodeType.ARRAY
            ? root.get_array () : root.get_object ().get_array_member ("models");
        foreach (var n in models.get_elements ()) {
            var o = n.get_object ();
            if (o.get_string_member ("id") == id) return o.get_int_member ("download_bytes");
        }
        return 0;
    }
}
