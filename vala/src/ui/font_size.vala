// A font size the user can change, expressed in GTK4 CSS.
//
// GTK4 CSS has no custom properties, so a size that comes from a preference
// cannot be a style class baked into a sheet at import time. The next cheapest
// thing is one tiny inline sheet per selector that owns a dynamic size, swapped
// when the number changes: the new sheet is installed before the old one is
// removed, so no frame is ever painted at a size nobody asked for.

namespace PuzzleTimer {

    public class FontSize : GLib.Object {
        private string selector;
        private Gtk.CssProvider? provider = null;
        /// Current size in hundredths of a px, so the comparison is integral.
        private int64 current = -1;

        public FontSize (string selector) {
            this.selector = selector;
        }

        /// Set `selector`'s font size in px. The same size is a no-op, so it is
        /// safe to call from every layout pass.
        public void apply (double px) {
            if (!px.is_finite () || px <= 0.0) {
                return;
            }
            var hundredths = (int64) Math.round (px * 100.0);
            if (hundredths == current) {
                return;
            }
            current = hundredths;

            var display = Gdk.Display.get_default ();
            if (display == null) {
                return;
            }
            var next = new Gtk.CssProvider ();
            next.load_from_string ("%s { font-size: %.2fpx; }".printf (
                selector, (double) hundredths / 100.0
            ));
            Gtk.StyleContext.add_provider_for_display (
                display, next, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION
            );

            // Install first, then drop the previous sheet: never a blank frame.
            var previous = provider;
            provider = next;
            if (previous != null) {
                Gtk.StyleContext.remove_provider_for_display (display, previous);
            }
        }
    }
}
