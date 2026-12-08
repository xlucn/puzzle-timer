// The keyboard reference.
//
// An `Adw.ShortcutsDialog` listing the app's bindings, grouped by area. Keep
// it in sync with the accelerators in `install_actions` and the timer/delete
// keys in `key_down` — an accelerator the dialog does not list is a binding
// nobody can discover.
//
// Accelerators are GTK's parseable form, which `Adw.ShortcutLabel` renders
// itself (e.g. `<Control>s` as "Ctrl+S"). GTK's key names are case-sensitive
// gdk keyval names — `space`, not `Space`, and `<Control>question` for `?` —
// and an unparsable accelerator silently renders as an empty chip.

using PuzzleTimer.Core;

namespace PuzzleTimer {

    private void shortcut_section (Adw.ShortcutsDialog dialog,
                                   MessageKey title,
                                   MessageKey[] descriptions,
                                   string[] accelerators) {
        var group = new Adw.ShortcutsSection (t0 (title));
        for (uint i = 0; i < descriptions.length; i++) {
            group.add (new Adw.ShortcutsItem (
                t0 (descriptions[i]), accelerators[i]
            ));
        }
        dialog.add (group);
    }

    public void open_shortcuts (Gtk.Widget parent) {
        var dialog = new Adw.ShortcutsDialog () {
            title = t0 (MessageKey.ShortcutsTitle),
        };

        shortcut_section (
            dialog, MessageKey.ShortcutsGroupTimer,
            { MessageKey.ShortcutsStartStop,
              MessageKey.ShortcutsCancelInspection },
            { "space", "Escape" }
        );
        // The scramble is display-only, so this is how the text gets out —
        // beside refresh in the header, or here.
        shortcut_section (
            dialog, MessageKey.ShortcutsGroupScramble,
            { MessageKey.ShortcutsCopyScramble },
            { "<Control>c" }
        );
        // In a narrow window the list is a drawer over the content; Ctrl+B is
        // the way in and out at any size, and Escape is the drawer's way out
        // after anything else that wanted the key has had it.
        shortcut_section (
            dialog, MessageKey.ShortcutsGroupList,
            { MessageKey.ShortcutsSidebar,
              MessageKey.ShortcutsHideDrawer,
              MessageKey.ShortcutsDeleteSolves,
              MessageKey.ShortcutsClearPenalty,
              MessageKey.ShortcutsPlus2,
              MessageKey.ShortcutsDnf,
              MessageKey.ShortcutsEditSolve },
            { "<Control>b", "Escape", "Delete",
              "<Control>1", "<Control>2", "<Control>3", "<Control>e" }
        );
        shortcut_section (
            dialog, MessageKey.ShortcutsGroupSessions,
            { MessageKey.ShortcutsSessionMenu,
              MessageKey.ShortcutsSessionManager,
              MessageKey.ShortcutsNewSession,
              MessageKey.ShortcutsRenameSession,
              MessageKey.ShortcutsDeleteSession },
            { "<Control>s", "<Control>m", "<Control>n",
              "F2", "<Control>Delete" }
        );
        shortcut_section (
            dialog, MessageKey.StatsTitle,
            { MessageKey.ShortcutsStatistics },
            { "<Control>t" }
        );
        shortcut_section (
            dialog, MessageKey.ShortcutsGroupData,
            { MessageKey.ShortcutsImportData,
              MessageKey.ShortcutsExportData },
            { "<Control>o", "<Control><Shift>s" }
        );
        shortcut_section (
            dialog, MessageKey.ShortcutsGroupGeneral,
            { MessageKey.ShortcutsKeyboard,
              MessageKey.ShortcutsPreferences,
              MessageKey.ShortcutsFullscreen,
              MessageKey.ShortcutsQuit },
            { "<Control>question", "<Control>comma", "F11", "<Control>q" }
        );

        dialog.present (parent);
    }
}
