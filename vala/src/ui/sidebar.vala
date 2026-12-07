// The sidebar's header: which session is on show, and how to change it.
//
// One widget does both jobs: a `Gtk.MenuButton` whose label is the *current*
// session's name — the sidebar header's title — with a `Gio.Menu` underneath
// that lists every session as a radio item, followed by a second section
// holding Rename / Delete. The menu items are stateful actions, so GTK checks
// the active session itself. New is the header's own `+` button, which drives
// the same action.
//
// The dialogs live with the window; this widget only calls back. A caller that
// has no dialogs yet (the V4 shell) passes no management callbacks, and the
// menu is then the session list alone — no dead rows or buttons.

using PuzzleTimer.Core;

namespace PuzzleTimer {

    /// Longest session name shown in the sidebar title before it ellipsizes.
    private const int SIDEBAR_NAME_CHARS = 20;

    public delegate void SessionSwitch (string id);
    public delegate void SessionAction ();

    public class SessionMenu : GLib.Object {
        public Gtk.MenuButton session_button;
        public Gtk.Button new_button;
        public Gtk.Button manager_button;
        private Gtk.Label label;
        private GLib.SimpleAction switch_action;
        private GLib.SimpleAction? delete_action = null;
        private bool has_management = false;

        public SessionMenu (Gtk.Application application,
                            owned SessionSwitch on_switch,
                            SessionAction? on_new = null,
                            SessionAction? on_rename = null,
                            SessionAction? on_delete = null,
                            SessionAction? on_manage = null) {
            // The current session's name *is* the label: an icon would say "a
            // menu is here" but not "you are solving in Meet weekly". It is the
            // sidebar header's title, so it stays compact and ellipsizes at 20
            // characters instead of crowding the arrow.
            label = new Gtk.Label ("") {
                ellipsize = Pango.EllipsizeMode.END,
                max_width_chars = SIDEBAR_NAME_CHARS,
                hexpand = true,
                xalign = 0.0f,
            };

            switch_action = new GLib.SimpleAction.stateful (
                "session-switch", GLib.VariantType.STRING,
                new GLib.Variant.string ("")
            );
            switch_action.activate.connect ((parameter) => {
                if (parameter != null) {
                    on_switch (parameter.get_string ());
                }
            });
            application.add_action (switch_action);

            session_button = new Gtk.MenuButton () {
                child = label,
                // The child is custom, so the dropdown arrow has to be asked
                // for.
                always_show_arrow = true,
                tooltip_text = t0 (MessageKey.SessionTooltip),
                css_classes = { "flat" },
                hexpand = true,
            };

            if (on_new != null) {
                var callback = (!) on_new;
                var action = new GLib.SimpleAction ("session-new", null);
                action.activate.connect (() => callback ());
                application.add_action (action);
                new_button = new Gtk.Button () {
                    icon_name = "list-add-symbolic",
                    tooltip_text = t0 (MessageKey.SessionNewTooltip),
                    css_classes = { "flat" },
                    action_name = "app.session-new",
                };
            } else {
                new_button = new Gtk.Button () { visible = false };
            }

            // Rename and Delete act on the active session, so they need no
            // parameter; applying the action from the menu is the whole path.
            if (on_rename != null) {
                var callback = (!) on_rename;
                var action = new GLib.SimpleAction ("session-rename", null);
                action.activate.connect (() => callback ());
                application.add_action (action);
                has_management = true;
            }
            if (on_delete != null) {
                var callback = (!) on_delete;
                delete_action = new GLib.SimpleAction ("session-delete", null);
                delete_action.activate.connect (() => callback ());
                application.add_action (delete_action);
                has_management = true;
            }

            if (on_manage != null) {
                var callback = (!) on_manage;
                manager_button = new Gtk.Button () {
                    icon_name = "view-list-symbolic",
                    tooltip_text = t0 (MessageKey.SessionManagerTooltip),
                    css_classes = { "flat" },
                };
                manager_button.clicked.connect (() => callback ());
            } else {
                manager_button = new Gtk.Button () { visible = false };
            }
        }

        /// One idempotent pass: label, menu, radio state and availability.
        public void rebuild (SessionEntry[] entries, string active_id) {
            var active = active_id;
            foreach (var entry in entries) {
                if (entry.id == active_id) {
                    active = entry.name;
                    break;
                }
            }
            label.label = active;

            // Two sections, so GTK draws the separator between the list and the
            // commands without any custom row machinery.
            var sessions = new GLib.Menu ();
            foreach (var entry in entries) {
                var item = new GLib.MenuItem (entry.name, null);
                // The target is the session id; the action is stateful, so both
                // the radio check and the switch read the same string.
                item.set_action_and_target_value (
                    "app.session-switch", new GLib.Variant.string (entry.id)
                );
                sessions.append_item (item);
            }

            var menu = new GLib.Menu ();
            menu.append_section (null, sessions);
            if (has_management) {
                var management = new GLib.Menu ();
                management.append (
                    t0 (MessageKey.SessionRenameMenu), "app.session-rename"
                );
                management.append (
                    t0 (MessageKey.SessionDeleteMenu), "app.session-delete"
                );
                menu.append_section (null, management);
            }
            session_button.menu_model = menu;

            switch_action.set_state (new GLib.Variant.string (active_id));
            // The library refuses to empty itself — mirror that rather than
            // letting a dead Delete item sit in the menu.
            if (delete_action != null) {
                delete_action.set_enabled (entries.length > 1);
            }
        }
    }
}
