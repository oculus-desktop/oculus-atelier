/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Oculus Desktop
 */

public class Atelier.Picture : Object {
    public File file;
    public string prompt;
}

// The pictures, kept in ~/Pictures/Atelier. Each is a PNG with a small .json beside it holding the prompt, so the
// folder stays ordinary files the person can use with any other app.
public class Atelier.Gallery : Object {
    public signal void changed ();

    public File dir { get; private set; }

    public Gallery () {
        var override_dir = Environment.get_variable ("ATELIER_DIR");
        var pictures = Environment.get_user_special_dir (UserDirectory.PICTURES) ?? Path.build_filename (Environment.get_home_dir (), "Pictures");
        dir = File.new_for_path (override_dir != null && override_dir != "" ? override_dir : Path.build_filename (pictures, "Atelier"));
        DirUtils.create_with_parents (dir.get_path (), 0755);
    }

    public Picture save (Bytes png, string prompt) throws Error {
        var name = new DateTime.now_local ().format ("%Y-%m-%d %H.%M.%S");
        var file = dir.get_child (name + ".png");
        int n = 2;
        while (file.query_exists ()) file = dir.get_child ("%s (%d).png".printf (name, n++));
        file.replace_contents (png.get_data (), null, false, FileCreateFlags.NONE, null);
        var side = dir.get_child (file.get_basename () + ".json");
        var b = new Json.Builder ();
        b.begin_object ().set_member_name ("prompt").add_string_value (prompt).end_object ();
        var gen = new Json.Generator ();
        gen.root = b.get_root ();
        side.replace_contents (gen.to_data (null).data, null, false, FileCreateFlags.NONE, null);
        var p = new Picture ();
        p.file = file;
        p.prompt = prompt;
        changed ();
        return p;
    }

    // A video (WebM) sits beside the pictures with the same kind of .json; it is not listed in the strip
    public Picture save_video (Bytes webm, string prompt) throws Error {
        var name = new DateTime.now_local ().format ("%Y-%m-%d %H.%M.%S");
        var file = dir.get_child (name + ".webm");
        int n = 2;
        while (file.query_exists ()) file = dir.get_child ("%s (%d).webm".printf (name, n++));
        file.replace_contents (webm.get_data (), null, false, FileCreateFlags.NONE, null);
        var side = dir.get_child (file.get_basename () + ".json");
        var b = new Json.Builder ();
        b.begin_object ().set_member_name ("prompt").add_string_value (prompt).end_object ();
        var gen = new Json.Generator ();
        gen.root = b.get_root ();
        side.replace_contents (gen.to_data (null).data, null, false, FileCreateFlags.NONE, null);
        var p = new Picture ();
        p.file = file;
        p.prompt = prompt;
        return p;
    }

    // Newest first
    public Picture[] list () {
        var names = new GenericArray<string> ();
        try {
            var e = dir.enumerate_children ("standard::name", FileQueryInfoFlags.NONE);
            FileInfo info;
            while ((info = e.next_file ()) != null) {
                if (info.get_name ().has_suffix (".png")) names.add (info.get_name ());
            }
        } catch (Error err) {
            debug ("No pictures: %s", err.message);
        }
        names.sort ((a, b) => strcmp (b, a));
        Picture[] result = {};
        foreach (var name in names.data) {
            var p = new Picture ();
            p.file = dir.get_child (name);
            p.prompt = read_prompt (name);
            result += p;
        }
        return result;
    }

    private string read_prompt (string png_name) {
        try {
            uint8[] data;
            dir.get_child (png_name + ".json").load_contents (null, out data, null);
            var parser = new Json.Parser ();
            parser.load_from_data ((string) data);
            return parser.get_root ().get_object ().get_string_member ("prompt");
        } catch (Error e) {
            return "";
        }
    }

    public void remove (Picture p) throws Error {
        p.file.trash ();
        var side = dir.get_child (p.file.get_basename () + ".json");
        if (side.query_exists ()) side.delete ();
        changed ();
    }
}
