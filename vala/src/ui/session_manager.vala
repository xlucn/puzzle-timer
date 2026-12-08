// The session manager: switch, rename, reorder and delete the sessions.
//
// Reordering is a drag from the row's handle. The handle starts the drag
// rather than the row, so a plain click still activates the session and the
// list keeps scrolling under the text on a touch screen. Dropping on the top
// half of a row inserts before it, the bottom half after it.
//
// The rows are rebuilt from one render pass after every library change, so a
// switch moves the check mark and a rename changes the text without the dialog
// tracking either.

using PuzzleTimer.Core;

namespace PuzzleTimer {

    /// The row a dragged session will land on. A tint rather than a border:
    /// the row's own card keeps its shape while the pointer moves down the
    /// list.
    private const string DROP_TARGET_CLASS = "session-drop-target";

    public delegate void ManagerSwitch (string id);
    public delegate void ManagerRename (string id, string name);
    public delegate void ManagerDelete (string id, string name,
                                        uint solve_count);
    public delegate void ManagerMove (string id, int to_index);
    public delegate void ManagerNew ();

    public class SessionManager : GLib.Object {
        public signal void closed ();

        internal Adw.Dialog dialog;
        private AppState state;
        private Adw.PreferencesGroup group;
        private Gtk.Widget[] rows = {};
        private bool queued = false;
        private bool alive = true;
        private ulong changed_handler;
        private ManagerSwitch on_switch;
        private ManagerNew on_new;
        private ManagerRename on_rename;
        private ManagerDelete on_delete;
        private ManagerMove on_move;

        public SessionManager (Gtk.Widget parent, AppState state,
                               ManagerSwitch on_switch,
                               ManagerNew on_new,
                               ManagerRename on_rename,
                               ManagerDelete on_delete,
                               ManagerMove on_move) {
            this.state = state;
            this.on_switch = on_switch;
            this.on_new = on_new;
            this.on_rename = on_rename;
            this.on_delete = on_delete;
            this.on_move = on_move;

            dialog = new Adw.Dialog () {
                title = t0 (MessageKey.SessionManagerTitle),
                content_width = 420,
                content_height = 480,
                width_request = 300,
                height_request = 220,
            };

            var header = new Adw.HeaderBar ();
            header.title_widget = new Adw.WindowTitle (
                t0 (MessageKey.SessionManagerTitle), ""
            );

            var page = new Adw.PreferencesPage ();
            group = new Adw.PreferencesGroup ();
            page.add (group);

            var new_button = new Gtk.Button.from_icon_name (
                "list-add-symbolic"
            ) {
                tooltip_text = t0 (MessageKey.SessionNewTooltip),
                css_classes = { "flat" },
            };
            new_button.clicked.connect (() => on_new ());
            header.pack_start (new_button);

            var toolbar = new Adw.ToolbarView ();
            toolbar.add_top_bar (header);
            toolbar.content = page;
            dialog.child = toolbar;

            render ();

            // Every library change rebuilds the rows, coalesced into one idle
            // pass: a change made while a row is handling a click must not
            // rebuild that row underneath it. Switching lands here too, so the
            // check mark follows.
            changed_handler = state.library.changed.connect (() => schedule ());

            dialog.closed.connect (() => {
                alive = false;
                state.library.disconnect (changed_handler);
                closed ();
            });

            dialog.present (parent);
        }

        public void close () {
            dialog.close ();
        }

        private void schedule () {
            if (!alive || queued) {
                return;
            }
            queued = true;
            GLib.Idle.add (() => {
                queued = false;
                if (alive) {
                    render ();
                }
                return false;
            });
        }

        private void render () {
            foreach (var row in rows) {
                group.remove (row);
            }
            rows = {};

            var entries = state.library.entries ();
            var active = state.active_id;
            var can_delete = entries.length > 1;
            uint index = 0;
            foreach (var entry in entries) {
                var count = state.session (entry.id).solves ().length;
                var type_label = scramble_type_label (
                    entry.scramble_type ?? SCRAMBLE_DEFAULT_TYPE
                );
                var params = new GLib.HashTable<string, Param> (
                    GLib.str_hash, GLib.str_equal
                );
                params.insert ("count", Param.number (count));

                // Markup is off before the text: `Adw.ActionRow` parses its
                // title and subtitle by default, and both the session name and
                // the type label can contain `<`.
                var row = new Adw.ActionRow () { activatable = true };
                row.use_markup = false;
                row.title = entry.name;
                row.subtitle = "%s · %s".printf (
                    t (MessageKey.StatsSolves, params), type_label
                );
                row.activated.connect (() => on_switch (entry.id));

                // The handle, not the row, starts the drag.
                var handle = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0) {
                    width_request = 22,
                    height_request = 22,
                    valign = Gtk.Align.CENTER,
                    tooltip_text = t0 (MessageKey.SessionManagerReorder),
                    css_classes = { "dim-label" },
                };
                handle.append (new Gtk.Image.from_icon_name (
                    "session-drag-handle-symbolic"
                ));
                var drag = new Gtk.DragSource () {
                    actions = Gdk.DragAction.MOVE,
                };
                drag.prepare.connect ((x, y) => {
                    GLib.Value value = entry.id;
                    return new Gdk.ContentProvider.for_value (value);
                });
                handle.add_controller (drag);
                row.add_prefix (handle);

                var target = new Gtk.DropTarget (
                    typeof (string), Gdk.DragAction.MOVE
                );
                // A fresh copy per row: a captured loop variable would be
                // shared by every drop handler.
                var position = index;
                target.enter.connect ((x, y) => {
                    row.add_css_class (DROP_TARGET_CLASS);
                    return Gdk.DragAction.MOVE;
                });
                target.leave.connect (() => {
                    row.remove_css_class (DROP_TARGET_CLASS);
                });
                target.drop.connect ((value, x, y) => {
                    row.remove_css_class (DROP_TARGET_CLASS);
                    var dragged = value.get_string ();
                    if (dragged == null || dragged == entry.id) {
                        return false;
                    }
                    var all_entries = state.library.entries ();
                    uint from = uint.MAX;
                    for (uint i = 0; i < all_entries.length; i++) {
                        if (all_entries[i].id == dragged) {
                            from = i;
                            break;
                        }
                    }
                    if (from == uint.MAX) {
                        return false;
                    }
                    // Dropping on the top half inserts before the row, the
                    // bottom half after it; the source index is one clamp
                    // away.
                    var after = y >= (double) row.get_height () / 2.0;
                    var to = (int) position + (after ? 1 : 0);
                    if ((int) from < to) {
                        to -= 1;
                    }
                    on_move (dragged, to);
                    render ();
                    return true;
                });
                row.add_controller (target);

                if (entry.id == active) {
                    row.add_suffix (new Gtk.Image.from_icon_name (
                        "object-select-symbolic"
                    ) {
                        tooltip_text = t0 (MessageKey.SessionManagerCurrent),
                        css_classes = { "accent" },
                        valign = Gtk.Align.CENTER,
                    });
                }

                var rename = new Gtk.Button.from_icon_name (
                    "document-edit-symbolic"
                ) {
                    tooltip_text = t0 (MessageKey.SessionManagerRename),
                    css_classes = { "flat" },
                    valign = Gtk.Align.CENTER,
                };
                rename.clicked.connect (() => on_rename (entry.id, entry.name));
                row.add_suffix (rename);

                var remove = new Gtk.Button.from_icon_name (
                    "user-trash-symbolic"
                ) {
                    tooltip_text = t0 (MessageKey.SessionManagerDelete),
                    css_classes = { "flat" },
                    valign = Gtk.Align.CENTER,
                    sensitive = can_delete,
                };
                remove.clicked.connect (() => {
                    on_delete (entry.id, entry.name, count);
                });
                row.add_suffix (remove);

                group.add (row);
                rows += row;
                index++;
            }
        }
    }
}
