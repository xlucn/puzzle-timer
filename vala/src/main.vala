// Entry point. `--check` is the headless V0 proof (and the Meson test): it
// never initialises GTK, so it runs without a display.

namespace PuzzleTimer {

    /// Run `jobs` on one worker seeded with `seed` and return every answer in
    /// arrival order, or null on timeout.
    private static ScrambleAnswer[]? run_jobs (string seed, ScrambleJob[] jobs) {
        var worker = new ScrambleWorker (
            load_resource (SHIM_PATH),
            load_resource (BUNDLE_PATH),
            seed
        );
        var loop = new GLib.MainLoop ();
        ScrambleAnswer[] results = {};
        bool timed_out = false;

        worker.answered.connect ((answer) => {
            results += answer;
            if (results.length >= jobs.length) {
                loop.quit ();
            }
        });
        worker.start ();
        foreach (var job in jobs) {
            worker.submit (job);
        }

        uint timeout_id = GLib.Timeout.add_seconds (60, () => {
            timed_out = true;
            loop.quit ();
            return false;
        });
        loop.run ();
        if (!timed_out) {
            GLib.Source.remove (timeout_id);
        }
        worker.shutdown ();

        return timed_out ? null : results;
    }

    /// Two fresh engines with the same seed must agree, and one worker must
    /// keep answering after the first job.
    public static int check () {
        var first_job = new ScrambleJob (1, "333", 20, "", true);
        var run_a = run_jobs ("42", { first_job });
        var run_b = run_jobs ("42", { first_job });
        if (run_a == null || run_b == null || run_a.length != 1 || run_b.length != 1) {
            stderr.printf ("check: the worker did not answer in time\n");
            return 1;
        }
        var a = run_a[0];
        var b = run_b[0];
        if (a.error != null || b.error != null) {
            stderr.printf ("check: %s\n", a.error ?? b.error);
            return 1;
        }
        if (a.scramble == null || a.scramble.strip () == "") {
            stderr.printf ("check: the 3x3 scramble is empty\n");
            return 1;
        }
        if (a.image == null || !a.image.has_prefix ("<")) {
            stderr.printf ("check: the 3x3 diagram is missing\n");
            return 1;
        }
        if (a.scramble != b.scramble) {
            stderr.printf ("check: seed parity differs:\n  %s\n  %s\n",
                           a.scramble, b.scramble);
            return 1;
        }

        var queue = run_jobs ("42", {
            new ScrambleJob (1, "333", 20, "", false),
            new ScrambleJob (2, "222so", 0, "", false),
        });
        if (queue == null || queue.length != 2) {
            stderr.printf ("check: the worker dropped a queued job\n");
            return 1;
        }
        if (queue[0].seq != 1 || queue[1].seq != 2 || queue[1].type_id != "222so") {
            stderr.printf ("check: answers arrived out of order\n");
            return 1;
        }
        if (queue[1].scramble == null || queue[1].scramble.strip () == "") {
            stderr.printf ("check: the 2x2 scramble is empty\n");
            return 1;
        }

        stdout.printf ("ok: %s\n", a.scramble);
        stdout.printf ("    seed parity identical, diagram %zu bytes, queued jobs in order\n",
                       a.image.length);
        return 0;
    }
}

int main (string[] args) {
    if (args.length > 1 && args[1] == "--check") {
        return PuzzleTimer.check ();
    }
    return new PuzzleTimer.Application ().run (args);
}
