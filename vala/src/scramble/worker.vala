// The scramble worker: one thread owns the JSC context (invariant 4).
//
// The UI submits plain-data jobs and receives plain-data answers. A job that
// takes a second never blocks the main loop, and no JS is ever evaluated from
// the UI thread. Results travel through an `AsyncQueue` and a `GLib.Idle`
// source, the Vala counterpart of the Rust worker's channel + idle.

namespace PuzzleTimer {

    public class ScrambleWorker : GLib.Object {
        /** Emitted on the main thread for every finished job. */
        public signal void answered (ScrambleAnswer answer);

        private GLib.AsyncQueue<ScrambleJob> jobs = new GLib.AsyncQueue<ScrambleJob> ();
        private GLib.AsyncQueue<ScrambleAnswer> answers = new GLib.AsyncQueue<ScrambleAnswer> ();
        private GLib.Thread<void*>? thread = null;
        private string shim;
        private string bundle;
        private string seed;

        public ScrambleWorker (string shim, string bundle, string seed) {
            this.shim = shim;
            this.bundle = bundle;
            this.seed = seed;
        }

        public void start () {
            if (thread != null) {
                return;
            }
            thread = new GLib.Thread<void*> ("scramble", run);
        }

        public void submit (ScrambleJob job) {
            jobs.push (job);
        }

        /** Stop the thread and wait for the scramble in flight, if any. */
        public void shutdown () {
            if (thread == null) {
                return;
            }
            jobs.push (new ScrambleJob (0, "", 0, "", false));
            thread.join ();
            thread = null;
        }

        private void* run () {
            // Built here, never on the caller's thread: JSC contexts are
            // thread-bound.
            var engine = new JscEngine ();
            bool booted = engine.boot (shim, bundle, seed);
            if (!booted) {
                warning ("scramble engine failed to boot: %s", engine.error ?? "unknown");
            }

            while (true) {
                var job = jobs.pop ();
                if (job.seq == 0) {
                    break;
                }
                ScrambleAnswer answer;
                if (booted) {
                    answer = engine.generate (job);
                } else {
                    answer = new ScrambleAnswer () {
                        seq = job.seq,
                        type_id = job.type_id,
                        error = engine.error ?? "scramble engine failed to boot",
                    };
                }
                answers.push (answer);
                Idle.add (drain);
            }
            return null;
        }

        private bool drain () {
            ScrambleAnswer? answer;
            while ((answer = answers.try_pop ()) != null) {
                answered (answer);
            }
            return GLib.Source.REMOVE;
        }
    }
}
