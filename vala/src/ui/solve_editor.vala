// The solve editor: penalty and comment together.
//
// One dialog, because a solve's grade and its note are the same act of
// annotating history — the list opens it from its Edit button, a double-click
// or Ctrl+E.
//
// The display rows come first and the controls below: what you read sits
// above what you change. The time at the end of its row follows the penalty,
// so the number always matches the choice, and DNF keeps the solved time in
// view as `DNF(12.34)`.

using PuzzleTimer.Core;

namespace PuzzleTimer {

    /// Above this length the scramble collapses into an expander row: one
    /// ellipsized line until asked, so a relay's thousand characters cost a
    /// click rather than a screen. The same 200 as v0.3.0, which measured it:
    /// 555wca tops out at 198 characters — the tall row that still reads fine
    /// in the 480 px dialog — while 666wca starts at 269.
    private const uint EXPAND_SCRAMBLE_ABOVE = 200;

    /// What the editor hands back: the chosen grade (`null` = OK) and the
    /// trimmed comment (`null` when empty).
    public delegate void SolveSave (Penalty? penalty, string? comment);

    private Gtk.Button copy_button (string text, MessageKey tooltip) {
        var button = new Gtk.Button.from_icon_name ("edit-copy-symbolic") {
            tooltip_text = t0 (tooltip),
            valign = Gtk.Align.CENTER,
            css_classes = { "flat" },
        };
        button.clicked.connect (() => {
            button.get_clipboard ().set_text (text);
        });
        return button;
    }

    private Adw.ActionRow property_row (string title, string subtitle) {
        var row = new Adw.ActionRow () {
            title = title,
            subtitle = subtitle,
            css_classes = { "property" },
        };
        // Subtitles here can carry a user's scramble; markup is never wanted.
        row.use_markup = false;
        return row;
    }

    private string time_text (double time_ms, Penalty? penalty) {
        if (penalty == Penalty.DNF) {
            return "DNF(%s)".printf (format_solve (time_ms, null));
        }
        return format_solve (time_ms, penalty);
    }

    private string penalty_name (int index) {
        switch (index) {
        case 1:
            return "plus2";
        case 2:
            return "dnf";
        default:
            return "ok";
        }
    }

    private Penalty? penalty_of (string? name) {
        switch (name) {
        case "plus2":
            return Penalty.PLUS2;
        case "dnf":
            return Penalty.DNF;
        default:
            return null;
        }
    }

    /// Open the editor on `solve`.
    public void open_solve_editor (Gtk.Widget parent, Solve solve, uint number,
                                   owned SolveSave on_save) {
        var params = new GLib.HashTable<string, Param> (
            GLib.str_hash, GLib.str_equal
        );
        params.insert ("number", Param.number (number));
        // `Adw.ActionRow:title` parses markup, and the title is the only place
        // a number lands; `t` output is markup-free, but the title is set
        // through the constructor below, so switch markup off first.
        var dialog = new Adw.Dialog () {
            title = t (MessageKey.ListEditTitle, params),
            content_width = 480,
        };

        // Both title-button sides are off: that is how a dialog does away with
        // its own close button, leaving Cancel and Save as the only ways out.
        var header = new Adw.HeaderBar () {
            show_start_title_buttons = false,
            show_end_title_buttons = false,
        };
        var cancel = new Gtk.Button.with_label (t0 (MessageKey.CommonCancel));
        var save = new Gtk.Button.with_label (t0 (MessageKey.CommonSave)) {
            css_classes = { "suggested-action", "text-button" },
        };
        header.pack_start (cancel);
        header.pack_end (save);

        var rows = new Gtk.ListBox () {
            selection_mode = Gtk.SelectionMode.NONE,
            css_classes = { "boxed-list" },
        };

        // ---- time: display, updated by the toggles ------------------------
        var time_label = new Gtk.Label (
            time_text (solve.time_ms, solve.penalty)
        ) {
            css_classes = { "title-2", "numeric" },
            valign = Gtk.Align.CENTER,
        };
        var time_row = new Adw.ActionRow () {
            title = t0 (MessageKey.ListTime),
        };
        time_row.add_suffix (time_label);
        rows.append (time_row);

        // ---- date and scramble: display-only history ----------------------
        var date_text = format_full_timestamp (solve.created_at_ms);
        var date_row = property_row (t0 (MessageKey.ListDate), date_text);
        date_row.add_suffix (copy_button (date_text, MessageKey.ListCopyDate));
        rows.append (date_row);

        if (solve.scramble != "") {
            rows.append (scramble_row (solve));
        }

        // ---- penalty: all three choices visible at a glance ---------------
        var group = new Adw.ToggleGroup () {
            valign = Gtk.Align.CENTER,
        };
        MessageKey[] keys = {
            MessageKey.ListPenaltyOk,
            MessageKey.ListPenaltyPlus2,
            MessageKey.ListPenaltyDnf,
        };
        for (int i = 0; i < keys.length; i++) {
            // A toggle is addressed by name, so the save path survives the
            // three being reordered by a future translation. The catalogs
            // carry the mnemonics (Alt+O / Alt+2 / Alt+D), so the labels keep
            // their underscores.
            var toggle = new Adw.Toggle () {
                label = t0 (keys[i]),
                name = penalty_name (i),
                use_underline = true,
            };
            group.add (toggle);
        }
        var grade = 0;
        if (solve.penalty == Penalty.PLUS2) {
            grade = 1;
        } else if (solve.penalty == Penalty.DNF) {
            grade = 2;
        }
        group.active_name = penalty_name (grade);
        var penalty_row = new Adw.ActionRow () {
            title = t0 (MessageKey.ListPenalty),
        };
        penalty_row.add_suffix (group);
        rows.append (penalty_row);

        group.notify["active-name"].connect (() => {
            time_label.label = time_text (
                solve.time_ms, penalty_of (group.active_name)
            );
        });

        // ---- comment -------------------------------------------------------
        // Enter in the comment must not save and close: only Save does that.
        var comment = new Adw.EntryRow () {
            title = t0 (MessageKey.ListComment),
            text = solve.comment ?? "",
        };
        comment.max_length = (int) MAX_COMMENT_LENGTH;
        rows.append (comment);

        var content = new Gtk.Box (Gtk.Orientation.VERTICAL, 0) {
            margin_top = 6,
            margin_bottom = 12,
            margin_start = 12,
            margin_end = 12,
        };
        content.append (rows);

        var scroller = new Gtk.ScrolledWindow () {
            child = content,
            hscrollbar_policy = Gtk.PolicyType.NEVER,
            propagate_natural_height = true,
            vexpand = true,
        };

        var toolbar = new Adw.ToolbarView ();
        toolbar.add_top_bar (header);
        toolbar.content = scroller;
        dialog.child = toolbar;

        cancel.clicked.connect (() => dialog.close ());
        save.clicked.connect (() => {
            var penalty = penalty_of (group.active_name);
            var text = comment.text.strip ();
            on_save (penalty, text == "" ? null : text);
            dialog.close ();
        });

        // Focus opens on Save: Cancel takes the start slot, and Return landing
        // there would throw the edit away. The comment line is still reachable
        // with Tab or its mnemonic, and Return resolves to Save from anywhere
        // outside it — the entry itself keeps Enter.
        dialog.default_widget = save;
        dialog.focus_widget = save;
        dialog.present (parent);
    }

    /// The scramble row, which is an expander when the sequence would push the
    /// dialog past a screen.
    private Adw.PreferencesRow scramble_row (Solve solve) {
        if (solve.scramble.length <= EXPAND_SCRAMBLE_ABOVE) {
            var row = property_row (t0 (MessageKey.ListScramble),
                                    solve.scramble);
            row.add_suffix (
                copy_button (solve.scramble, MessageKey.ListCopyScramble)
            );
            return row;
        }

        var row = new Adw.ExpanderRow () {
            title = t0 (MessageKey.ListScramble),
            subtitle = solve.scramble,
            subtitle_lines = 1,
        };
        row.use_markup = false;
        row.add_suffix (
            copy_button (solve.scramble, MessageKey.ListCopyScramble)
        );
        // No scroller of its own: the form scrolls as one, so a long scramble
        // costs scroll rather than structure.
        var full = new Gtk.Label (solve.scramble) {
            wrap = true,
            xalign = 0.0f,
            margin_top = 6,
            margin_bottom = 6,
            margin_start = 12,
            margin_end = 12,
        };
        var line = new Gtk.ListBoxRow () {
            child = full,
            selectable = false,
            activatable = false,
        };
        row.add_row (line);
        return row;
    }
}
