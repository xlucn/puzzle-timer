// The comparison app's `Adw.Application`.
//
// The application id carries a `.Vala` suffix on purpose: the Rust app keeps
// `io.github.xlucn.PuzzleTimer`, and the two must be able to run side by side
// without claiming each other's D-Bus name.

namespace PuzzleTimer {

    public class Application : Adw.Application {
        public Application () {
            Object (
                application_id: "io.github.xlucn.PuzzleTimer.Vala",
                flags: GLib.ApplicationFlags.DEFAULT_FLAGS
            );
        }

        protected override void activate () {
            var window = new Window (this);
            window.present ();
        }
    }
}
