/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Oculus Desktop
 */

public errordomain ApiError {
    NO_SERVICE,
    NO_MODEL,
    FAILED
}

// The desktop's model service, on a private socket in the run directory. It makes the picture; this only asks.
public class Atelier.ModelsApi : Object {
    private Soup.Session session;

    public ModelsApi () {
        var path = Environment.get_variable ("OCULUS_MODELS_SOCKET")
            ?? Path.build_filename (Environment.get_user_runtime_dir (), "oculus-models", "api.sock");
        // Pictures take a long time, the first one longer while the model loads
        session = (Soup.Session) Object.new (typeof (Soup.Session),
            "remote-connectable", new UnixSocketAddress (path),
            "timeout", 0u, "idle-timeout", 0u, null);
    }

    // Returns the picture (PNG)
    // With a start picture (any format the model's decoder reads), the new picture begins from it; strength (0 to 1) is how far
    // it may move away.
    public async Bytes generate (string prompt, int width, int height, int64 seed, Cancellable? cancel,
                                 Bytes? start = null, double strength = 0.6) throws Error {
        var b = new Json.Builder ();
        b.begin_object ();
        b.set_member_name ("prompt").add_string_value (prompt);
        b.set_member_name ("width").add_int_value (width);
        b.set_member_name ("height").add_int_value (height);
        if (seed >= 0) b.set_member_name ("seed").add_int_value (seed);
        if (start != null) {
            b.set_member_name ("init_image").add_string_value (Base64.encode (start.get_data ()));
            b.set_member_name ("strength").add_double_value (strength.clamp (0.0, 1.0));
        }
        b.end_object ();
        var gen = new Json.Generator ();
        gen.root = b.get_root ();

        var msg = new Soup.Message ("POST", "http://localhost/oculus/v1/images/generate");
        msg.set_request_body_from_bytes ("application/json", new Bytes (gen.to_data (null).data));
        Bytes reply;
        try {
            reply = yield session.send_and_read_async (msg, Priority.DEFAULT, cancel);
        } catch (IOError.CANCELLED e) {
            throw e;
        } catch (Error e) {
            throw new ApiError.NO_SERVICE ("The model service is not running: %s", e.message);
        }
        if (msg.status_code == 404) throw new ApiError.NO_MODEL ("No image model is installed.");
        if (msg.status_code != 200) {
            string why = "";
            try {
                var p = new Json.Parser ();
                p.load_from_data ((string) reply.get_data (), (ssize_t) reply.get_size ());
                why = ": " + p.get_root ().get_object ().get_object_member ("error").get_string_member ("message");
            } catch (Error e) {
                debug ("No reason in the reply: %s", e.message);
            }
            throw new ApiError.FAILED ("The picture could not be made%s", why);
        }
        return reply;
    }
}
