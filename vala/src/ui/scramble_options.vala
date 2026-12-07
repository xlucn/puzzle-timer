// The scramble type's options: how the chosen scrambler runs.
//
// Two options with the same split as the legacy app: a per-type length (the
// number passed to `getScramble`, meaning moves, scrambles or cubes — the
// catalogue owns the default) and csTimer's "fast" switch for the types that
// have a random-move stand-in. Neither is persisted: a type change resets
// both, which is what the original does.

using PuzzleTimer.Core;

namespace PuzzleTimer {

    /// csTimer's length input allows three digits; the same ceiling here.
    private const double MAX_LENGTH = 999.0;

    public delegate void LengthChosen (uint length);
    public delegate void FastChosen (bool fast);

    public class ScrambleOptions : GLib.Object {
        public Gtk.Popover popover;
        private Adw.SpinRow length;
        private Adw.SwitchRow fast;
        private bool syncing = false;

        public ScrambleOptions (owned LengthChosen on_length,
                                owned FastChosen on_fast) {
            var adjustment = new Gtk.Adjustment (
                1.0, 1.0, MAX_LENGTH, 1.0, 0.0, 0.0
            );
            length = new Adw.SpinRow (adjustment, 1.0, 0) {
                numeric = true,
            };
            fast = new Adw.SwitchRow () {
                title = t0 (MessageKey.ScrambleFast),
            };

            var list = new Gtk.ListBox () {
                selection_mode = Gtk.SelectionMode.NONE,
                css_classes = { "boxed-list" },
                width_request = 260,
            };
            list.append (length);
            list.append (fast);

            popover = new Gtk.Popover ();
            popover.child = list;

            length.adjustment.value_changed.connect (() => {
                if (syncing) {
                    return;
                }
                on_length ((uint) Math.fmax (1.0, Math.round (length.value)));
            });
            fast.notify["active"].connect (() => {
                if (syncing) {
                    return;
                }
                on_fast (fast.active);
            });
        }

        private static MessageKey length_title (ScrambleLengthKind kind) {
            switch (kind) {
            case ScrambleLengthKind.MOVES:
                return MessageKey.ScrambleMoves;
            case ScrambleLengthKind.SCRAMBLES:
                return MessageKey.ScrambleScrambles;
            default:
                return MessageKey.ScrambleCubes;
            }
        }

        /// Show the values that belong to `type_id` without pretending they
        /// were edits, and hide the fast switch where there is no stand-in.
        public void sync (string type_id, uint current_length, bool fast_enabled) {
            syncing = true;
            length.title = t0 (length_title (scramble_length_kind (type_id)));
            length.value = (double) (current_length < 1 ? 1 : current_length);
            fast.visible = fast_scramble_type (type_id) != null;
            fast.active = fast_enabled;
            syncing = false;
        }
    }
}
