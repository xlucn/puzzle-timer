//! CSPRNG helpers — the Vala port of `src/platform/random.rs`.
//!
//! The OS entropy source lives in `src/platform/`, never in `core`. On Linux
//! `/dev/urandom` is the source; a tree that needs Windows would have to read
//! `BCryptGenRandom` through a small `CCode` binding instead.

namespace PuzzleTimer.Platform {

    /// A 64-hex-character seed from the CSPRNG, handed to `cstimer_module`'s
    /// `setSeed()` when the scramble context starts.
    ///
    /// Seeding deliberately (rather than letting the module decide) keeps the
    /// source of randomness explicit: the OS guarantees entropy here, whereas
    /// `cstimer_module` falls back to the wall clock when no CSPRNG is visible,
    /// which would make scrambles predictable.
    public string random_seed () {
        var bytes = new uint8[32];
        var stream = GLib.FileStream.open ("/dev/urandom", "rb");
        if (stream == null
            || stream.read (bytes) != bytes.length) {
            GLib.error ("the OS entropy source is unavailable");
        }
        // The compact FileStream closes itself when it goes out of scope.

        var seed = new GLib.StringBuilder ();
        foreach (var byte in bytes) {
            seed.append_printf ("%02x", byte);
        }
        return seed.str;
    }
}
