// The session dialogs: name a session, and confirm its deletion.

using PuzzleTimer.Core;

namespace PuzzleTimer {

    /// Decides whether a typed name may be accepted, and why not when it may
    /// not. The library's own rule, so the dialog cannot enable a value the
    /// library would refuse.
    public delegate NameError? NameValidator (string name);

    /// What the name dialog does with an accepted value.
    public delegate void SessionNameAccept (string name);

    /// A zero-argument step kept in a variable: `var` cannot infer a delegate,
    /// so the type has to be named.
    private delegate void SessionStep ();

    private string name_error_message (NameError error) {
        switch (error) {
        case NameError.EMPTY:
            return t0 (MessageKey.SessionErrorName);
        case NameError.LONG:
            var params = new GLib.HashTable<string, Param> (
                GLib.str_hash, GLib.str_equal
            );
            params.insert ("count", Param.number (MAX_NAME_LENGTH));
            return t (MessageKey.SessionErrorLong, params);
        default:
            return t0 (MessageKey.SessionErrorTaken);
        }
    }

    /// Ask for a session name; `validate` decides whether the typed value may
    /// be accepted, so the dialog and the library can never disagree. The body
    /// shows the dialog's own explanation until a validation message replaces
    /// it.
    public void prompt_session_name (Gtk.Widget parent, string heading,
                                     string accept_label, string body,
                                     string initial,
                                     owned NameValidator validate,
                                     owned SessionNameAccept on_accept) {
        var entry = new Gtk.Entry () {
            text = initial,
            placeholder_text = t0 (MessageKey.SessionName),
            // Enter submits: activates the dialog's default response instead
            // of needing a trip to the buttons.
            activates_default = true,
            max_length = (int) MAX_NAME_LENGTH,
        };

        var dialog = new Adw.AlertDialog (heading, body);
        dialog.extra_child = entry;
        dialog.add_response ("cancel", t0 (MessageKey.CommonCancel));
        dialog.add_response ("accept", accept_label);
        dialog.set_response_appearance ("accept",
                                        Adw.ResponseAppearance.SUGGESTED);
        dialog.default_response = "accept";
        dialog.close_response = "cancel";

        // Show why a name is unusable while it is typed.
        SessionStep sync = () => {
            var reason = validate (entry.text);
            if (reason == null) {
                dialog.set_response_enabled ("accept", true);
                dialog.body = body;
            } else {
                dialog.set_response_enabled ("accept", false);
                dialog.body = name_error_message ((!) reason);
            }
        };
        entry.changed.connect (() => sync ());
        // The starting value needs the same pass: a new session opens empty,
        // and accepting that would ask the library for a name it refuses.
        sync ();

        dialog.response.connect ((response) => {
            if (response == "accept") {
                on_accept (entry.text);
            }
        });

        dialog.present (parent);
        // The default response button claims focus on map, so the caret would
        // land on the button instead of in the entry. Take it back after GTK's
        // own focus pass, with the current name selected so typing replaces
        // it.
        SessionStep claim = () => {
            entry.grab_focus ();
            if (initial != "") {
                entry.select_region (0, -1);
            }
        };
        claim ();
        GLib.Idle.add (() => {
            claim ();
            return false;
        });
    }

    /// Confirm deleting a session; `on_accept` runs for the destructive
    /// response.
    public void confirm_session_delete (Gtk.Widget parent, string name,
                                        uint solve_count,
                                        owned SessionAction on_accept) {
        var params = new GLib.HashTable<string, Param> (
            GLib.str_hash, GLib.str_equal
        );
        params.insert ("name", Param.text (name));
        string body;
        if (solve_count == 0) {
            body = t0 (MessageKey.SessionDeleteEmpty);
        } else {
            var count = new GLib.HashTable<string, Param> (
                GLib.str_hash, GLib.str_equal
            );
            count.insert ("count", Param.number (solve_count));
            body = t (MessageKey.SessionDeleteBody, count);
        }
        var dialog = new Adw.AlertDialog (
            t (MessageKey.SessionDeleteTitle, params), body
        );
        dialog.add_response ("cancel", t0 (MessageKey.CommonCancel));
        dialog.add_response ("delete", t0 (MessageKey.CommonDelete));
        dialog.set_response_appearance ("delete",
                                        Adw.ResponseAppearance.DESTRUCTIVE);
        dialog.default_response = "cancel";
        dialog.close_response = "cancel";

        dialog.response.connect ((response) => {
            if (response == "delete") {
                on_accept ();
            }
            dialog.close ();
        });
        dialog.present (parent);
    }
}
