// The sidebar's solve list.
//
// `Gtk.ColumnView`, not `Gtk.ListBox`: a session can hold thousands of solves
// and ColumnView only builds the rows on screen.
//
// The model is a `Gtk.StringList` of solve *ids*, newest first; cells read
// their precomputed text in `bind`, so rows key on stable identity and a
// delete (with its undo) can never point at the wrong solve. Every change
// rebuilds the id list in one `splice()` — one code path for add, delete and
// restore. A session switch re-points the rows and rebuilds wholesale, because
// ids are only unique within one session.

using PuzzleTimer.Core;

namespace PuzzleTimer {

    /// One solve as the row paints it: everything the columns need, computed
    /// once per rebuild instead of once per bind.
    private class ListRow : GLib.Object {
        public uint64 id;
        public uint number;
        public string time_text;
        public string ao5_text;
        public string ao12_text;
        public Solve solve;
    }

    /// What a footer button does with the selected rows.
    public delegate void SolvesAction (Solve[] solves);

    private delegate string RowText (ListRow row);

    public class TimesList : GLib.Object {
        public Adw.ToolbarView widget;

        private Gtk.StringList model;
        private Gtk.MultiSelection selection;
        private GLib.GenericArray<ListRow> rows;
        private Gtk.ActionBar action_bar;
        private Gtk.Box footer_row;
        private Gtk.Label footer_info;
        private Gtk.Button edit_button;
        private Gtk.Button delete_button;
        private Gtk.ScrolledWindow scroller;
        private Adw.StatusPage empty;

        public TimesList (Gtk.Widget session_control, Gtk.Widget new_control,
                          Gtk.Widget manager_control,
                          owned SolvesAction on_delete,
                          owned SolvesAction on_edit) {
            rows = new GLib.GenericArray<ListRow> ();

            model = new Gtk.StringList (null);
            selection = new Gtk.MultiSelection (model);
            var view = new Gtk.ColumnView (selection) {
                show_row_separators = true,
            };

            var number_column = column (
                "#", "caption dim-label numeric",
                (row) => row.number.to_string ()
            );
            var time_column = column (
                t0 (MessageKey.ListTime), "numeric",
                (row) => row.time_text
            );
            var ao5_column = column (
                "ao5", "dim-label numeric",
                (row) => row.ao5_text
            );
            var ao12_column = column (
                "ao12", "dim-label numeric",
                (row) => row.ao12_text
            );
            time_column.expand = true;
            ao5_column.expand = true;
            ao12_column.expand = true;
            view.append_column (number_column);
            view.append_column (time_column);
            view.append_column (ao5_column);
            view.append_column (ao12_column);

            scroller = new Gtk.ScrolledWindow () {
                child = view,
                hexpand = true,
                vexpand = true,
                hscrollbar_policy = Gtk.PolicyType.NEVER,
            };

            empty = new Adw.StatusPage () {
                icon_name = "view-list-symbolic",
                title = t0 (MessageKey.ListEmptyTitle),
                description = t0 (MessageKey.ListEmptyBody),
                vexpand = true,
            };

            // Both live in the body and take turns being visible: a `Gtk.Stack`
            // would measure them together and make the empty page's height part
            // of the list's minimum.
            empty.visible = true;
            scroller.visible = false;
            var body = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
            body.append (scroller);
            body.append (empty);

            // ---- selection footer ------------------------------------------
            // `Gtk.ActionBar`'s `revealed` collapses it to nothing, so the bar
            // costs list height only while a row is selected. Two buttons, not
            // a battery — grading lives in the one edit dialog behind Edit.
            // Edit goes insensitive over a multi-selection rather than hiding:
            // one record, one dialog, and the row must not shift under the
            // pointer.
            footer_info = new Gtk.Label ("") {
                xalign = 0.0f,
                hexpand = true,
                // Context, not data: shrink it with an ellipsis rather than
                // squeeze the buttons when the sidebar is narrow.
                ellipsize = Pango.EllipsizeMode.END,
                css_classes = { "dim-label" },
            };
            edit_button = new Gtk.Button () {
                tooltip_text = t0 (MessageKey.ListEditTooltip),
            };
            var edit_content = new Adw.ButtonContent () {
                icon_name = "document-edit-symbolic",
                label = t0 (MessageKey.ListEdit),
            };
            edit_button.child = edit_content;
            delete_button = new Gtk.Button.from_icon_name (
                "user-trash-symbolic"
            );
            delete_button.tooltip_text = t0 (MessageKey.ListDeleteTooltip);

            footer_row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6) {
                hexpand = true,
            };
            footer_row.append (footer_info);
            footer_row.append (edit_button);
            footer_row.append (delete_button);

            action_bar = new Gtk.ActionBar () { revealed = false };
            action_bar.set_center_widget (footer_row);

            var header = new Adw.HeaderBar () { show_title = true };
            header.pack_start (new_control);
            header.title_widget = session_control;
            header.pack_end (manager_control);

            // The `sidebar` class moves to this root: libadwaita's own pane
            // rules match descendants, so the header stays flat and the list
            // keeps them.
            widget = new Adw.ToolbarView () { css_classes = { "sidebar" } };
            widget.add_top_bar (header);
            widget.add_bottom_bar (action_bar);
            widget.content = body;

            // ---- selection → footer ----------------------------------------
            selection.selection_changed.connect ((position, n_items) => {
                sync_footer ();
            });

            delete_button.clicked.connect (() => {
                var solves = selected_solves ();
                if (solves.length > 0) {
                    on_delete (solves);
                }
            });
            edit_button.clicked.connect (() => {
                var solves = selected_solves ();
                if (solves.length == 1) {
                    on_edit (solves);
                }
            });
            // A double-click (or Enter) on a row edits that solve — the same
            // dialog as the footer's Edit button.
            view.activate.connect ((position) => {
                var solves = selected_from_position (position);
                if (solves.length == 1) {
                    on_edit (solves);
                }
            });
        }

        /// Replace the rows with `solves` (oldest first).
        public void rebuild (Solve[] solves) {
            build_rows (solves);

            string[] ids = {};
            for (uint i = 0; i < rows.length; i++) {
                ids += rows[i].id.to_string ();
            }
            model.splice (0, model.get_n_items (), ids);

            var has_rows = ids.length > 0;
            scroller.visible = has_rows;
            empty.visible = !has_rows;
            sync_footer ();
        }

        /// The solves behind the selected rows, oldest first, so the caller can
        /// delete them in one undoable batch.
        public Solve[] selected_solves () {
            var selected = selection.get_selection ();
            Solve[] solves = {};
            for (uint i = 0; i < rows.length; i++) {
                if (selected.contains (i)) {
                    solves += rows[i].solve;
                }
            }
            // Rows are newest first; the caller wants history order. Ids climb
            // with time, so sorting by id is sorting by age.
            sort_by_id (solves);
            return solves;
        }

        private Solve[] selected_from_position (uint position) {
            Solve[] solves = {};
            if (position < rows.length) {
                solves += rows[position].solve;
            }
            return solves;
        }

        /// Reflect the current selection in the footer toolbar.
        private void sync_footer () {
            var solves = selected_solves ();
            var has_selection = solves.length > 0;
            action_bar.revealed = has_selection;
            // While collapsed the bar's buttons must not take keyboard focus.
            footer_row.sensitive = has_selection;
            // One edit dialog, one record; a child's sensitivity only ever
            // restricts its parents', so set it after the row's flag.
            edit_button.sensitive = solves.length == 1;
            if (!has_selection) {
                return;
            }

            string text;
            if (solves.length == 1) {
                uint number = 0;
                for (uint i = 0; i < rows.length; i++) {
                    if (rows[i].id == solves[0].id) {
                        number = rows[i].number;
                        break;
                    }
                }
                text = "#%u  ·  %s".printf (
                    number, format_solve (solves[0].time_ms, solves[0].penalty)
                );
            } else {
                var params = new GLib.HashTable<string, Param> (
                    GLib.str_hash, GLib.str_equal
                );
                params.insert ("count", Param.number (solves.length));
                text = t (MessageKey.ListSelected, params);
            }
            footer_info.label = text;
        }

        private void build_rows (Solve[] solves) {
            rows.remove_range (0, rows.length);

            var times = effective_times (solves);
            var ao5 = window_at_each (times, StatKind.AO5);
            var ao12 = window_at_each (times, StatKind.AO12);

            // Newest first — the order of the model.
            for (uint index = solves.length; index > 0; index--) {
                var solve = solves[index - 1];
                var row = new ListRow () {
                    id = solve.id,
                    number = index,
                    time_text = format_solve (solve.time_ms, solve.penalty),
                    ao5_text = average_text (ao5[index - 1]),
                    ao12_text = average_text (ao12[index - 1]),
                    solve = solve,
                };
                rows.add (row);
            }
        }

        private static void sort_by_id (Solve[] solves) {
            // Insertion sort: a selection is a handful of rows, and this keeps
            // the array in place rather than building a second list.
            for (uint i = 1; i < solves.length; i++) {
                var solve = solves[i];
                uint j = i;
                while (j > 0 && solves[j - 1].id > solve.id) {
                    solves[j] = solves[j - 1];
                    j--;
                }
                solves[j] = solve;
            }
        }

        private static string average_text (double value) {
            return value.is_nan () ? "—" : format_average (value);
        }

        /// One column whose cells are one label each, bound from the row text.
        ///
        /// The classes are applied once in `setup`, not in `bind`: they never
        /// change, and a cell cannot move between columns. `classes` is
        /// space-separated because GTK wants a null-terminated `char**` for
        /// `css-classes`, which a captured Vala array is not.
        private Gtk.ColumnViewColumn column (string title, string classes,
                                             owned RowText text) {
            var factory = new Gtk.SignalListItemFactory ();
            factory.setup.connect ((object) => {
                var cell = object as Gtk.ColumnViewCell;
                if (cell == null) {
                    return;
                }
                var label = new Gtk.Label ("") {
                    xalign = 0.0f,
                    hexpand = true,
                };
                foreach (var name in classes.split (" ")) {
                    label.add_css_class (name);
                }
                cell.child = label;
            });
            factory.bind.connect ((object) => {
                var cell = object as Gtk.ColumnViewCell;
                if (cell == null) {
                    return;
                }
                var label = cell.child as Gtk.Label;
                var position = cell.position;
                if (label == null || position == Gtk.INVALID_LIST_POSITION
                    || position >= rows.length) {
                    return;
                }
                label.label = text (rows[position]);
            });
            factory.teardown.connect ((object) => {
                var cell = object as Gtk.ColumnViewCell;
                if (cell != null) {
                    cell.child = null;
                }
            });

            var view_column = new Gtk.ColumnViewColumn (title, factory);
            view_column.resizable = false;
            return view_column;
        }
    }
}
