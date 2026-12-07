// The scramble type chooser: one dialog, two doors.
//
// The dialog is the only place a type is *chosen*, and an
// `Adw.NavigationSplitView` used the way the widget is meant to be used: two
// `Adw.NavigationPage`s — the category sidebar and the types — each with its
// own toolbar and header. Collapsed, the split view supplies its own back
// button and the sidebar becomes a boxed-lists page, so neither is built here.
//
// The type list holds only the browsed category's rows and is refilled by one
// render path keyed on the browsed group: 206 rows rebuilt per category is
// cheaper than a filter that crosses every row on each keystroke, and there is
// no search entry — the two-level browse covers the catalogue.
//
// The 206 type names stay English (they are proper nouns in the cubing
// community); the 44 category names and the four higher classes are
// translated, so the menu reads in the user's language.

using PuzzleTimer.Core;

namespace PuzzleTimer {

    /// What the picker does with the chosen id.
    public delegate void TypePick (string id);

    /// The group a type belongs to.
    private int group_index (ScrambleGroup[] groups, string id) {
        for (uint i = 0; i < groups.length; i++) {
            foreach (var choice in groups[i].choices) {
                if (choice.id == id) {
                    return (int) i;
                }
            }
        }
        return -1;
    }

    /// Keep `row` inside the type list's viewport.
    ///
    /// The list's margins are part of the scrolled content — the adjustment's
    /// `upper` counts them — while a row's bounds are relative to the list's
    /// border box, so the top margin is added back. Nothing moves when the row
    /// is already fully visible; otherwise it is revealed with as little
    /// scrolling as possible. False while the list has no usable allocation,
    /// so the caller can wait for the next frame.
    private bool reveal_row (Gtk.ScrolledWindow scroller, Gtk.ListBox list,
                             Gtk.ListBoxRow row) {
        var adjustment = scroller.vadjustment;
        var page = adjustment.page_size;
        if (page <= 0.0) {
            return false;
        }
        Graphene.Rect bounds;
        if (!row.compute_bounds (list, out bounds)) {
            return false;
        }
        var top = (double) list.margin_top + bounds.origin.y;
        var bottom = top + bounds.size.height;
        var value = adjustment.value;
        double target;
        if (bottom > value + page) {
            target = bottom - page;
        } else if (top < value) {
            target = top;
        } else {
            // The row is already on screen; opening the picker must not jump.
            return true;
        }
        var lower = adjustment.lower;
        var upper = Math.fmax (adjustment.upper - page, lower);
        adjustment.value = Math.fmin (Math.fmax (target, lower), upper);
        return true;
    }

    /// Reveal `row` once it has an allocation.
    ///
    /// A row is measured after the frame that maps it, and on a narrow window
    /// the type page is not mapped until a category is activated, so a row
    /// waits for its `map` and then for the first frame that gives it a
    /// height. A row that is already mapped arms the next frame immediately.
    private void arm_reveal (Gtk.ScrolledWindow scroller, Gtk.ListBox list,
                             Gtk.ListBoxRow row) {
        row.add_tick_callback ((widget, clock) => {
            if (widget.get_height () == 0
                || !reveal_row (scroller, list, (Gtk.ListBoxRow) widget)) {
                return true;
            }
            return false;
        });
    }

    private void reveal_when_laid_out (Gtk.ScrolledWindow scroller,
                                       Gtk.ListBox list, Gtk.ListBoxRow row) {
        if (row.get_mapped ()) {
            arm_reveal (scroller, list, row);
        }
        row.map.connect (() => arm_reveal (scroller, list, row));
    }

    /// The dialog as an object: the rows are rebuilt by one method, and the
    /// sidebar and list have to keep talking to each other.
    private class TypePicker : GLib.Object {
        internal Adw.Dialog dialog;
        private Adw.Sidebar sidebar;
        private Gtk.ListBox type_list;
        private Gtk.ScrolledWindow type_scroller;
        private Adw.NavigationPage type_page;
        private Adw.NavigationSplitView split;
        private ScrambleGroup[] groups;
        private uint browse;
        private string current_id;
        private TypePick on_pick;
        /// Dialogs whose picker is still alive; each holds one reference, so
        /// closing the dialog is what frees the object (its signal closures
        /// would otherwise keep it forever).
        internal static GLib.List<TypePicker> open_pickers = null;

        public TypePicker (Gtk.Widget parent, string current,
                           TypePick on_pick) {
            this.on_pick = on_pick;
            current_id = current;
            groups = scramble_groups ();

            // A default size, not a managed one: the dialog clamps itself to
            // the parent and the breakpoint below collapses the split when the
            // allocated width is too narrow.
            dialog = new Adw.Dialog () {
                title = t0 (MessageKey.ScrambleChooseType),
                content_width = 720,
                content_height = 480,
                // A dialog with a breakpoint has no implicit minimum size;
                // without this the one-column sheet could collapse to nothing.
                width_request = 300,
                height_request = 240,
            };

            // ---- categories (sidebar) --------------------------------------
            // Adw.Sidebar owns the whole look (both modes scroll internally),
            // so no scroller or CSS class of ours. One section per csTimer
            // higher class: titles and separators are the widget's own. Item
            // indices are flat across sections, so the browsed group index is
            // also the sidebar item index.
            sidebar = new Adw.Sidebar ();
            foreach (var section in scramble_sections ()) {
                var item_section = new Adw.SidebarSection () {
                    title = t_section (section.name),
                };
                foreach (var group in section.groups) {
                    item_section.append (
                        new Adw.SidebarItem (t_group (group.name))
                    );
                }
                sidebar.append (item_section);
            }

            // ---- types (content) -------------------------------------------
            type_list = new Gtk.ListBox () {
                selection_mode = Gtk.SelectionMode.SINGLE,
                activate_on_single_click = true,
                // The card frame floats inside the content pane: boxed-list
                // draws it, and these margins give it breathing room.
                margin_top = 12,
                margin_bottom = 12,
                margin_start = 12,
                margin_end = 12,
                css_classes = { "boxed-list" },
            };
            type_scroller = new Gtk.ScrolledWindow () {
                child = type_list,
                hexpand = true,
                vexpand = true,
                hscrollbar_policy = Gtk.PolicyType.NEVER,
                min_content_width = 180,
                min_content_height = 180,
            };

            // ---- pages / split view ----------------------------------------
            var sidebar_header = new Adw.HeaderBar () {
                show_back_button = false,
                show_start_title_buttons = false,
                show_end_title_buttons = false,
            };
            var sidebar_toolbar = new Adw.ToolbarView ();
            sidebar_toolbar.add_top_bar (sidebar_header);
            sidebar_toolbar.content = sidebar;

            var content_header = new Adw.HeaderBar ();
            var content_toolbar = new Adw.ToolbarView ();
            content_toolbar.add_top_bar (content_header);
            content_toolbar.content = type_scroller;

            var category_page = new Adw.NavigationPage (
                sidebar_toolbar, t0 (MessageKey.ScrambleCategory)
            );
            type_page = new Adw.NavigationPage (
                content_toolbar, t0 (MessageKey.ScrambleChooseType)
            );

            split = new Adw.NavigationSplitView () {
                sidebar = category_page,
                content = type_page,
                sidebar_position = Gtk.PackType.START,
                sidebar_width_fraction = 0.4,
                min_sidebar_width = 220.0,
                max_sidebar_width = SIDEBAR_MAX_PX,
                sidebar_width_unit = Adw.LengthUnit.PX,
                show_content = true,
                hexpand = true,
                vexpand = true,
            };

            // The documented Adw.Sidebar pattern: the sidebar pane is a
            // sidebar while expanded and a boxed-lists page once collapsed.
            var collapse = new Adw.Breakpoint (
                new Adw.BreakpointCondition.length (
                    Adw.BreakpointConditionLengthType.MAX_WIDTH,
                    SELECTOR_ROW_MAX, Adw.LengthUnit.PX
                )
            );
            collapse.apply.connect (() => {
                split.collapsed = true;
                sidebar.mode = Adw.SidebarMode.PAGE;
            });
            collapse.unapply.connect (() => {
                split.collapsed = false;
                sidebar.mode = Adw.SidebarMode.SIDEBAR;
            });
            dialog.add_breakpoint (collapse);

            // The browsed category may differ from the live type. An id this
            // catalogue does not have (a hand-edited session index) browses
            // the first category.
            var found = group_index (groups, current);
            browse = found < 0 ? 0 : (uint) found;

            // ---- activation -------------------------------------------------
            // No check mark to move: the dialog closes here, and the next open
            // rebuilds the rows and stamps the mark from the live id.
            type_list.row_activated.connect ((row) => {
                var index = row.get_index ();
                if (index >= groups[browse].choices.length) {
                    return;
                }
                var id = groups[browse].choices[index].id;
                var changed = id != current_id;
                current_id = id;
                if (changed) {
                    on_pick (id);
                }
                dialog.close ();
            });

            // Documented Adw.Sidebar pattern: activation shows the content
            // pane.
            sidebar.activated.connect ((index) => {
                if (index == uint.MAX) {
                    return;
                }
                // notify::selected fired first in the two-pane layout; the
                // guard makes the second call a no-op.
                if (browse != index) {
                    browse = index;
                    render ();
                }
                // No grab_focus: GTK reassigns focus when the sidebar hides,
                // and a programmatic grab paints a focus ring without keyboard
                // intent.
                split.show_content = true;
            });
            // Arrow-browsing in the two-pane layout updates the right pane
            // live; collapsed, selection is only a cursor and activation
            // commits.
            sidebar.notify["selected"].connect (() => {
                if (split.collapsed) {
                    return;
                }
                var selected = sidebar.selected;
                if (selected == uint.MAX || selected == browse) {
                    return;
                }
                browse = selected;
                render ();
            });

            render ();
            // Sidebar items are appended in group order, so the group index is
            // the item index; the guard above makes this assignment
            // render-free.
            sidebar.selected = browse;

            dialog.child = split;
            dialog.present (parent);
        }

        private void render () {
            // Advance from the top on every removal: removing the same wrapper
            // twice warns "non-child" and would never terminate.
            var old = type_list.get_row_at_index (0);
            while (old != null) {
                type_list.remove (old);
                old = type_list.get_row_at_index (0);
            }

            var group = groups[browse];
            type_page.title = t_group (group.name);

            Gtk.ListBoxRow? first = null;
            Gtk.ListBoxRow? live = null;
            foreach (var choice in group.choices) {
                // Just the type name: the category is the selected row on the
                // left and the content page's title, so repeating it is noise.
                // Build with no text first: `Adw.ActionRow` parses its title as
                // markup by default, and a name like "LSE <M, U>" is not
                // markup. Turn that off before the text is set.
                var row = new Adw.ActionRow () { activatable = true };
                row.use_markup = false;
                row.title = choice.label;
                if (choice.id == current_id) {
                    row.add_suffix (new Gtk.Image.from_icon_name (
                        "object-select-symbolic"
                    ) {
                        valign = Gtk.Align.CENTER,
                    });
                    live = row;
                }
                type_list.append (row);
                if (first == null) {
                    first = row;
                }
            }
            // The live type is preselected; a category without it falls back
            // to the first row, so the list never opens unselected. Reveal that
            // row once the page has been laid out, so opening a picker whose
            // type is far down the category does not start at the top.
            var target = live ?? first;
            if (target != null) {
                type_list.select_row (target);
                reveal_when_laid_out (type_scroller, type_list, target);
            } else {
                type_list.unselect_all ();
            }
        }
    }

    /// Open the picker on `parent`, showing `current`'s category; `on_pick`
    /// receives the chosen type id. Picking the type already in force
    /// announces nothing, exactly like the session switch that may have set
    /// it.
    public void open_type_picker (Gtk.Widget parent, string current,
                                  TypePick on_pick) {
        var picker = new TypePicker (parent, current, on_pick);
        picker.ref ();
        TypePicker.open_pickers.append (picker);
        picker.dialog.closed.connect (() => {
            TypePicker.open_pickers.remove (picker);
            picker.unref ();
        });
    }
}
