// The csTimer import and export behind two file pickers — the Vala port of
// `src/ui/data_flow.rs`.
//
// The window owns one of these, because the dialogs need a parent and the
// result has to reach the same "the active session changed" and toast paths
// the rest of the window uses. The parsing, the library mutation and the
// bytes all live in `core` and `platform`; this file only picks the file and
// reports what happened.

using PuzzleTimer.Core;
using PuzzleTimer.Platform;

namespace PuzzleTimer {

    /// A toast the window should show.
    public delegate void DataFlowToast (string message);
    /// The library and the active session changed; the window rebuilds.
    public delegate void DataFlowChanged ();

    public class DataFlow : GLib.Object {
        private Gtk.Window parent;
        private AppState state;
        private DataFlowToast on_toast;
        private DataFlowChanged on_imported;

        public DataFlow (Gtk.Window parent, AppState state,
                         DataFlowToast on_toast,
                         DataFlowChanged on_imported) {
            this.parent = parent;
            this.state = state;
            this.on_toast = on_toast;
            this.on_imported = on_imported;
        }

        public void import_data () {
            var dialog = new Gtk.FileDialog () {
                title = t0 (MessageKey.TransferImportTitle),
            };
            dialog.open.begin (parent, null, (obj, res) => {
                GLib.File? file = null;
                try {
                    file = dialog.open.end (res);
                } catch (GLib.Error error) {
                    // A cancelled pick is not an error worth a toast.
                    return;
                }
                var path = file.get_path ();
                if (path == null) {
                    return;
                }
                string? read_error = null;
                var text = read_text ((!) path, out read_error);
                if (text == null) {
                    stderr.printf ("[import] %s: %s\n", path, read_error);
                    on_toast (t0 (MessageKey.TransferImportFailed));
                    return;
                }
                apply_import ((!) text);
            });
        }

        /// Take the file's text as far as the library and the session cache.
        /// Per-session problems are warnings on stderr, never a partial toast.
        public void apply_import (string text) {
            CsTimerFormatError? error = null;
            var parsed = parse_cs_timer_data (text, out error);
            if (parsed == null) {
                stderr.printf ("[import] %s\n", error.message ());
                on_toast (t0 (MessageKey.TransferImportFailed));
                return;
            }
            foreach (var warning in parsed.warnings) {
                stderr.printf ("[import] %s\n", warning);
            }

            var summary = import_into_library (
                state.library, parsed.sessions,
                (entry, solves) => state.seed_session (entry.id, solves)
            );
            if (summary.session_count == 0) {
                on_toast (t0 (MessageKey.TransferImportFailed));
                return;
            }

            state.save_index ();
            on_imported ();
            state.flush ();

            var sessions = plural (
                MessageKey.TransferImportSessions, summary.session_count
            );
            var solves = plural (
                MessageKey.TransferImportSolves, summary.solve_count
            );
            var params = new GLib.HashTable<string, Param> (
                GLib.str_hash, GLib.str_equal
            );
            params.insert ("sessions", Param.text (sessions));
            params.insert ("solves", Param.text (solves));
            on_toast (t (MessageKey.TransferImportDone, params));
        }

        public void export_data () {
            var dialog = new Gtk.FileDialog () {
                title = t0 (MessageKey.TransferExportTitle),
                initial_name = "puzzle-timer.json",
            };
            dialog.save.begin (parent, null, (obj, res) => {
                GLib.File? file = null;
                try {
                    file = dialog.save.end (res);
                } catch (GLib.Error error) {
                    return;
                }
                var path = file.get_path ();
                if (path == null) {
                    return;
                }
                write_export ((!) path);
            });
        }

        /// Every session in library order, exported as one csTimer document.
        public void write_export (string path) {
            ExportSession[] exports = {};
            foreach (var entry in state.library.entries ()) {
                exports += new ExportSession (
                    entry.name, entry.scramble_type,
                    state.session (entry.id).solves ()
                );
            }
            var data = format_cs_timer_data (exports);

            string? error = null;
            if (!write_text (path, data, out error)) {
                stderr.printf ("[export] %s: %s\n", path, error);
                on_toast (t0 (MessageKey.TransferExportFailed));
                return;
            }
            var name = GLib.Path.get_basename (path);
            var params = new GLib.HashTable<string, Param> (
                GLib.str_hash, GLib.str_equal
            );
            params.insert ("name", Param.text (name));
            on_toast (t (MessageKey.TransferExportDone, params));
        }

        private static string plural (MessageKey key, uint count) {
            var params = new GLib.HashTable<string, Param> (
                GLib.str_hash, GLib.str_equal
            );
            params.insert ("count", Param.number ((double) count));
            return t (key, params);
        }
    }
}
