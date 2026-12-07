// The ao5/ao12 strip under the timer readout.
//
// Values are the *current* window averages, computed on the effective
// (penalised) times, so a +2 or DNF in the last five solves shows up here
// immediately. An incomplete window — fewer solves than the average needs — is
// an em dash, never a partial average: a 3-solve "ao5" would lie about what it
// is.

using PuzzleTimer.Core;

namespace PuzzleTimer {

    public class StatsStrip : GLib.Object {
        public Gtk.Box widget;
        private Gtk.Label ao5;
        private Gtk.Label ao12;

        public StatsStrip () {
            var row5 = cell ("ao5", out ao5);
            var row12 = cell ("ao12", out ao12);

            widget = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 28) {
                halign = Gtk.Align.CENTER,
            };
            widget.append (row5);
            widget.append (row12);
        }

        private Gtk.Box cell (string kind, out Gtk.Label value) {
            var label = new Gtk.Label (kind) {
                css_classes = { "caption", "dim-label" },
            };
            value = new Gtk.Label ("") {
                css_classes = { "stats-value", "numeric" },
            };
            var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6);
            row.append (label);
            row.append (value);
            return row;
        }

        private static void paint (Gtk.Label target, double average) {
            if (average.is_nan ()) {
                target.label = "—";
                target.css_classes = { "stats-value", "incomplete" };
            } else {
                target.label = format_average (average);
                target.css_classes = { "stats-value", "numeric" };
            }
        }

        /// Recompute both cells from the session's solves.
        public void refresh (Solve[] solves) {
            var times = effective_times (solves);
            paint (ao5, current_window (times, StatKind.AO5));
            paint (ao12, current_window (times, StatKind.AO12));
        }
    }
}
