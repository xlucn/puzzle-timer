// The comparison app's window: a scramble readout wired to the worker.
//
// V0 is the toolchain proof, not the port. It exists to show that a Vala
// binary can own an `Adw.ApplicationWindow`, create a JSC context on a worker
// thread, and round-trip a scramble through the main loop. The real shell
// (header, sidebar, solve list, diagram) is V4/V5 in PLAN.md.

namespace PuzzleTimer {

    public class Window : Adw.ApplicationWindow {
        private Gtk.Label scramble_label;
        private Gtk.Label status_label;
        private Gtk.Button next_button;
        private ScrambleWorker worker;
        private uint64 seq = 0;

        public Window (Gtk.Application app) {
            Object (application: app);

            title = "Puzzle Timer — Vala comparison";
            default_width = 720;
            default_height = 480;

            scramble_label = new Gtk.Label ("…") {
                wrap = true,
                justify = Gtk.Justification.CENTER,
                selectable = true,
            };
            scramble_label.add_css_class ("title-1");
            scramble_label.add_css_class ("monospace");

            status_label = new Gtk.Label ("starting the scramble engine…") {
                wrap = true,
                justify = Gtk.Justification.CENTER,
            };
            status_label.add_css_class ("dim-label");

            next_button = new Gtk.Button.with_label ("New scramble");
            next_button.add_css_class ("pill");
            next_button.add_css_class ("suggested-action");
            next_button.sensitive = false;
            next_button.clicked.connect (request_scramble);

            var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 18) {
                valign = Gtk.Align.CENTER,
                halign = Gtk.Align.CENTER,
                margin_start = 24,
                margin_end = 24,
                margin_top = 24,
                margin_bottom = 24,
            };
            box.append (scramble_label);
            box.append (status_label);
            box.append (next_button);

            var toolbar = new Adw.ToolbarView ();
            toolbar.add_top_bar (new Adw.HeaderBar ());
            toolbar.set_content (box);

            content = toolbar;

            var shim = load_resource (SHIM_PATH);
            var bundle = load_resource (BUNDLE_PATH);
            worker = new ScrambleWorker (shim, bundle, "42");
            worker.answered.connect (on_answered);
            worker.start ();

            close_request.connect (() => {
                worker.shutdown ();
                return false;
            });

            request_scramble ();
        }

        private void request_scramble () {
            seq++;
            next_button.sensitive = false;
            status_label.label = "scrambling…";
            worker.submit (new ScrambleJob (seq, "333", 20, "", true));
        }

        private void on_answered (ScrambleAnswer answer) {
            if (answer.seq != seq) {
                return;
            }
            next_button.sensitive = true;
            if (answer.error != null) {
                scramble_label.label = "—";
                status_label.label = answer.error;
                return;
            }
            scramble_label.label = answer.scramble ?? "—";
            status_label.label = answer.image != null
                ? "3x3, seeded, diagram in the same round trip"
                : "3x3, seeded, no diagram";
        }
    }
}
