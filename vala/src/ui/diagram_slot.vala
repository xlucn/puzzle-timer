// A spacer whose preferred size is not a minimum.
//
// `Gtk.Box` reports its size request as both the minimum and the natural size,
// so a diagram shaped by the layout curve would raise the window's minimum and
// force a scroll or a clipped picture at small sizes. The diagram is optional:
// the curve's size is what it *wants*, not what the window must give it. This
// widget reports the same number as its natural size only, so a grid can
// allocate less when the window is tight and the picture shrinks through
// `Gtk.Picture:can-shrink` instead of pushing the window wider.
//
// It draws nothing: the panel's `Gtk.Picture` is an overlay child on top.

namespace PuzzleTimer {

    public class DiagramSlot : Gtk.Widget {
        private int preferred_width = 0;
        private int preferred_height = 0;

        public DiagramSlot () {
        }

        public override void measure (Gtk.Orientation orientation, int for_size,
                                      out int minimum, out int natural,
                                      out int minimum_baseline,
                                      out int natural_baseline) {
            minimum = 0;
            natural = orientation == Gtk.Orientation.HORIZONTAL
                ? preferred_width
                : preferred_height;
            // No baseline: the slot does not carry text.
            minimum_baseline = -1;
            natural_baseline = -1;
        }

        public override void snapshot (Gtk.Snapshot snapshot) {
        }

        /// The space the diagram would like; the grid may give it less.
        public void set_preferred_size (double width, double height) {
            var next_width = (int) Math.round (Math.fmax (width, 0.0));
            var next_height = (int) Math.round (Math.fmax (height, 0.0));
            if (next_width == preferred_width && next_height == preferred_height) {
                return;
            }
            preferred_width = next_width;
            preferred_height = next_height;
            queue_resize ();
        }
    }
}
