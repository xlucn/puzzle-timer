// One JSC context, owned by the scramble worker thread (invariant 4).
//
// This mirrors `src/scramble/jsc.rs`: the shim and the vendored bundle are
// evaluated once, the module is seeded once, and every scramble re-sets the
// `preScr` global before asking for text and (optionally) the SVG. `getImage`
// advances the shared RNG stream, so it is called only when the caller asks
// for it, in the same round trip as `getScramble`.

using PuzzleTimer.Core;

namespace PuzzleTimer {

    public class ScrambleJob : GLib.Object {
        public uint64 seq { get; construct; }
        public string type_id { get; construct; }
        public uint length { get; construct; }
        public string pre_scramble { get; construct; }
        public bool with_image { get; construct; }
        /// csTimer's "fast" option: swap a slow solver for its random-move
        /// stand-in. The type the feed knows stays the real one, so a result
        /// is still matched to the right request.
        public bool fast = false;

        public ScrambleJob (uint64 seq, string type_id, uint length,
                            string pre_scramble, bool with_image,
                            bool fast = false) {
            Object (seq: seq, type_id: type_id, length: length,
                    pre_scramble: pre_scramble, with_image: with_image);
            this.fast = fast;
        }
    }

    public class ScrambleAnswer : GLib.Object {
        public uint64 seq { get; set; default = 0; }
        public string type_id { get; set; default = ""; }
        public string? scramble { get; set; default = null; }
        public string? image { get; set; default = null; }
        public string? error { get; set; default = null; }
    }

    /** The module's three host calls, typed at the Vala boundary. */
    public class JscEngine : GLib.Object {
        private JSC.Context? context = null;
        private JSC.Value? set_seed = null;
        private JSC.Value? get_scramble = null;
        private JSC.Value? get_image = null;

        public string? error { get; private set; default = null; }

        public bool boot (string shim, string bundle, string seed) {
            var ctx = new JSC.Context ();
            context = ctx;

            if (!evaluate (ctx, "shim", shim)) {
                return false;
            }
            if (!evaluate (ctx, "bundle", bundle)) {
                return false;
            }

            var module = ctx.get_value ("module");
            if (module == null || !module.is_object ()) {
                error = "module is not an object";
                return false;
            }
            var exports = module.object_get_property ("exports");
            if (exports == null || !exports.is_object ()) {
                error = "module.exports is not an object";
                return false;
            }
            set_seed = exports.object_get_property ("setSeed");
            get_scramble = exports.object_get_property ("getScramble");
            get_image = exports.object_get_property ("getImage");
            if (set_seed == null || !set_seed.is_function ()
                || get_scramble == null || !get_scramble.is_function ()
                || get_image == null || !get_image.is_function ()) {
                error = "module.exports lacks setSeed/getScramble/getImage";
                return false;
            }

            JSC.Value[] args = { new JSC.Value.string (ctx, seed) };
            set_seed.function_callv (args);
            return true;
        }

        public ScrambleAnswer generate (ScrambleJob job) {
            var answer = new ScrambleAnswer () {
                seq = job.seq, type_id = job.type_id,
            };
            var ctx = context;
            var get_scr = get_scramble;
            if (ctx == null || get_scr == null) {
                answer.error = "engine is not booted";
                return answer;
            }

            // Always set it: an empty string must clear the previous setup.
            ctx.set_value ("preScr", new JSC.Value.string (ctx, job.pre_scramble));

            // The feed's type stays the real one; only the generator changes.
            var generator = job.fast
                ? (fast_scramble_type (job.type_id) ?? job.type_id)
                : job.type_id;

            JSC.Value[] args = {
                new JSC.Value.string (ctx, generator),
                new JSC.Value.number (ctx, job.length),
            };
            var text = get_scr.function_callv (args);
            if (text == null || !text.is_string ()) {
                answer.error = describe (ctx, "getScramble");
                if (text == null) {
                    ctx.clear_exception ();
                }
                return answer;
            }
            answer.scramble = text.to_string ();

            if (job.with_image) {
                var get_img = get_image;
                if (get_img == null) {
                    answer.error = "engine is not booted";
                    return answer;
                }
                JSC.Value[] image_args = {
                    text, new JSC.Value.string (ctx, generator),
                };
                var image = get_img.function_callv (image_args);
                if (image == null) {
                    answer.error = describe (ctx, "getImage");
                    ctx.clear_exception ();
                    return answer;
                }
                // 29 types answer `false` (or undefined): no drawing rule.
                if (image.is_string ()) {
                    answer.image = image.to_string ();
                }
            }
            return answer;
        }

        private bool evaluate (JSC.Context ctx, string what, string code) {
            JSC.Value? result = ctx.evaluate (code, code.length);
            if (result == null) {
                error = describe (ctx, what);
                return false;
            }
            return true;
        }

        private static string describe (JSC.Context ctx, string what) {
            var exception = ctx.get_exception ();
            return "[%s] %s".printf (what,
                exception != null ? exception.report () : "<no exception>");
        }
    }
}
