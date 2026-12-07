//! Generate every one of the 206 catalogue scrambles through the JSC engine
//! and report the counts — the Vala counterpart of `src/bin/scramble_sweep.rs`.
//!
//! This is the health check for the engine boundary, matching the engine
//! probes' sweep contract. `--dump` prints only the `id<TAB>json-string` lines
//! the probes produce, so the Vala bridge can be hashed and compared with the
//! Node reference (RUST-PORT.md §2); the counts go to stderr. `--hash` prints
//! just the md5 and fails unless it is the reference value — that is what
//! `meson test` runs.
//!
//! The list is `core/scramble_types`, the table the app itself ships, so the
//! sweep cannot drift from the catalogue.

namespace PuzzleTimer {

    using PuzzleTimer.Core;

    /// md5 of the 206 `id<TAB>json-string` lines, seed 42, from RUST-PORT §2:
    /// every engine and the Node reference produce it byte for byte.
    public const string PARITY_MD5 = "7750f9e8e1eaf18540c43a8ec7f6d574";

    public static int sweep (string[] args) {
        bool dump = false;
        bool hash_only = false;
        foreach (var argument in args) {
            if (argument == "--dump") {
                dump = true;
            } else if (argument == "--hash") {
                hash_only = true;
            }
        }

        var engine = new JscEngine ();
        if (!engine.boot (load_resource (SHIM_PATH),
                          load_resource (BUNDLE_PATH), "42")) {
            stderr.printf ("FAIL boot: %s\n", engine.error ?? "unknown");
            return 1;
        }

        var types = all_scramble_types ();
        var lines = new GLib.StringBuilder ();
        uint ok = 0;
        uint empty = 0;
        uint images = 0;
        uint failures = 0;

        foreach (var scramble_type in types) {
            // `getImage` is asked for in the same round trip as the scramble,
            // so the shared RNG stream stays aligned with the reference.
            var job = new ScrambleJob (1, scramble_type.id,
                                       scramble_type.default_length, "", true);
            var answer = engine.generate (job);
            if (answer.error != null || answer.scramble == null) {
                failures++;
                stderr.printf ("FAIL %s: %s\n", scramble_type.id,
                               answer.error ?? "no scramble");
                continue;
            }
            if (answer.image != null) {
                images++;
            }
            if (answer.scramble.strip () == "") {
                empty++;
            } else {
                ok++;
            }
            lines.append (scramble_type.id);
            lines.append_c ('\t');
            lines.append (Platform.json_quote (answer.scramble));
            lines.append_c ('\n');
        }

        var text = lines.str;
        var digest = GLib.Checksum.compute_for_string (
            GLib.ChecksumType.MD5, text
        );
        var counts = "generated OK=%u empty=%u images=%u failures=%u total=%u".printf (
            ok, empty, images, failures, types.length
        );

        if (hash_only) {
            stdout.printf ("%s\n", digest);
            if (digest != PARITY_MD5) {
                stderr.printf (
                    "parity hash differs from the Node reference %s\n",
                    PARITY_MD5
                );
            }
        } else if (dump) {
            stdout.printf ("%s", text);
            stderr.printf ("%s\n", counts);
        } else {
            stdout.printf ("%s\n", counts);
        }

        var passed = ok == types.length && failures == 0 && empty == 0;
        if (dump || hash_only) {
            passed = passed && digest == PARITY_MD5;
        }
        return passed ? 0 : 1;
    }
}

int main (string[] args) {
    return PuzzleTimer.sweep (args);
}
