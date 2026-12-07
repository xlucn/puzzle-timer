// The big timer readout, its hint line and the averages strip.

using PuzzleTimer.Core;

namespace PuzzleTimer {

    public class TimerView : GLib.Object {
        public Gtk.Box widget;
        private Gtk.Label label;
        private Gtk.Label hint;
        private StatsStrip strip;
        private FontSize font;
        private bool chrome_visible = true;

        public TimerView (StatsStrip strip) {
            this.strip = strip;

            label = new Gtk.Label ("0.00") {
                css_classes = { "timer-display", "numeric", "state-idle" },
            };
            hint = new Gtk.Label (t0 (MessageKey.TimerHintIdle)) {
                css_classes = { "dim-label" },
            };

            widget = new Gtk.Box (Gtk.Orientation.VERTICAL, 2) {
                halign = Gtk.Align.CENTER,
                valign = Gtk.Align.CENTER,
                hexpand = true,
                vexpand = true,
            };
            widget.append (label);
            widget.append (hint);
            widget.append (strip.widget);

            font = new FontSize (".timer-display");
        }

        /// Hide the hint and the averages for the distraction-free timer view;
        /// the readout stays, and its font size is untouched.
        public void set_chrome_visible (bool visible) {
            if (visible == chrome_visible) {
                return;
            }
            chrome_visible = visible;
            hint.visible = visible;
            strip.widget.visible = visible;
        }

        /// The readout's font size follows the layout curve and the user's
        /// scale.
        public void set_font_size (double px) {
            font.apply (px);
        }

        private static MessageKey hint_for (TimerState state) {
            switch (state) {
            case TimerState.IDLE:
                return MessageKey.TimerHintIdle;
            case TimerState.HOLDING:
                return MessageKey.TimerHintHolding;
            case TimerState.READY:
                return MessageKey.TimerHintReady;
            case TimerState.INSPECTION_READY:
                return MessageKey.TimerHintInspectionReady;
            case TimerState.INSPECTING:
                return MessageKey.TimerHintInspecting;
            case TimerState.RUNNING:
                return MessageKey.TimerHintRunning;
            default:
                return MessageKey.TimerHintIdle;
            }
        }

        private static string state_class (TimerState state) {
            switch (state) {
            case TimerState.IDLE:
                return "state-idle";
            case TimerState.HOLDING:
                return "state-holding";
            case TimerState.READY:
                return "state-ready";
            case TimerState.INSPECTION_READY:
                return "state-inspection-ready";
            case TimerState.INSPECTING:
                return "state-inspecting";
            case TimerState.RUNNING:
                return "state-running";
            default:
                return "state-stopped";
            }
        }

        /// Redraw for a new snapshot. The inspection countdown stays up through
        /// the hold that starts the run; a stopped solve shows its graded
        /// result, so the readout always matches what the list records.
        public void render (TimerSnapshot snapshot) {
            var in_inspection = snapshot.state == TimerState.INSPECTING
                || (snapshot.inspection_ms > 0.0
                    && (snapshot.state == TimerState.HOLDING
                        || snapshot.state == TimerState.READY));

            string text;
            if (in_inspection) {
                text = format_inspection (snapshot.inspection_ms);
            } else if (snapshot.state == TimerState.STOPPED
                       && snapshot.penalty != null) {
                text = format_solve (snapshot.elapsed_ms, snapshot.penalty);
            } else {
                text = format_time (snapshot.elapsed_ms, false);
            }

            label.label = text;
            string[] classes = { "timer-display", "numeric" };
            classes += state_class (snapshot.state);
            if (in_inspection && snapshot.inspection_ms >= INSPECTION_DNF_MS) {
                classes += "expired";
            }
            label.css_classes = classes;
            hint.label = t0 (hint_for (snapshot.state));
        }
    }
}
