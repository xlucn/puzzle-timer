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

        protected override void startup () {
            base.startup ();

            // The stylesheet is compiled into the binary; installing it at
            // startup means every window, including one opened later, paints
            // with it.
            var provider = new Gtk.CssProvider ();
            provider.load_from_string (load_resource (STYLE_PATH));
            var display = Gdk.Display.get_default ();
            if (display != null) {
                Gtk.StyleContext.add_provider_for_display (
                    display, provider, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION
                );
            }
        }

        protected override void activate () {
            var window = new Window (this);
            window.present ();
        }
    }
}
