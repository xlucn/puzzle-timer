// Compiled-in resources: the shim and the vendored scramble bundle.

namespace PuzzleTimer {

    public static string load_resource (string path) {
        try {
            var bytes = GLib.resources_lookup_data (path, GLib.ResourceLookupFlags.NONE);
            return (string) bytes.get_data ();
        } catch (GLib.Error e) {
            critical ("cannot load %s: %s", path, e.message);
            return "";
        }
    }

    public const string SHIM_PATH = "/io/github/xlucn/PuzzleTimer/scramble/shim.js";
    public const string BUNDLE_PATH = "/io/github/xlucn/PuzzleTimer/scramble/cstimer_module.js";
    public const string STYLE_PATH = "/io/github/xlucn/PuzzleTimer/style.css";
}
