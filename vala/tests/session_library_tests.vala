namespace PuzzleTimer.Tests {

    using PuzzleTimer.Core;

    private SessionEntry lib_entry (string id, string name) {
        return new SessionEntry (id, name);
    }

    private SessionLibrary one_lib (string name) {
        return new SessionLibrary ({ lib_entry ("default", name) }, null);
    }

    private SessionLibrary three_lib () {
        return new SessionLibrary (
            { lib_entry ("a", "A"), lib_entry ("b", "B"), lib_entry ("c", "C") },
            "b"
        );
    }

    private GLib.GenericArray<LibraryChange> collect_lib (SessionLibrary library) {
        var seen = new GLib.GenericArray<LibraryChange> ();
        library.changed.connect ((change) => { seen.add (change); });
        return seen;
    }

    private string[] lib_ids (SessionLibrary library) {
        string[] ids = {};
        foreach (var entry in library.entries ()) {
            ids += entry.id;
        }
        return ids;
    }

    private void assert_lib_ids (SessionLibrary library, string[] expected) {
        var actual = lib_ids (library);
        GLib.assert_cmpuint (actual.length, GLib.CompareOperator.EQ, expected.length);
        for (uint i = 0; i < expected.length; i++) {
            GLib.assert_cmpstr (actual[i], GLib.CompareOperator.EQ, expected[i]);
        }
    }

    public static void add_session_library_tests () {
        GLib.Test.add_func ("/library/never_comes_up_empty", () => {
            var library = new SessionLibrary ();
            GLib.assert_cmpuint (library.length, GLib.CompareOperator.EQ, 1);
            var entry = library.entries ()[0];
            GLib.assert_cmpstr (entry.id, GLib.CompareOperator.EQ, "default");
            GLib.assert_cmpstr (entry.name, GLib.CompareOperator.EQ, "Default");
            GLib.assert_cmpstr (library.active_id, GLib.CompareOperator.EQ,
                                "default");
        });

        GLib.Test.add_func ("/library/honours_index", () => {
            var library = new SessionLibrary (
                { lib_entry ("default", "Default"),
                  lib_entry ("meet-weekly", "Meet weekly") },
                "meet-weekly"
            );
            GLib.assert_cmpstr (library.active_id, GLib.CompareOperator.EQ,
                                "meet-weekly");
            GLib.assert_cmpuint (library.length, GLib.CompareOperator.EQ, 2);
        });

        GLib.Test.add_func ("/library/falls_back_to_first_entry", () => {
            var library = new SessionLibrary ({ lib_entry ("default", "Default") },
                                              "deleted");
            GLib.assert_cmpstr (library.active_id, GLib.CompareOperator.EQ,
                                "default");
            var fresh = new SessionLibrary (null, "anything");
            GLib.assert_cmpstr (fresh.active_id, GLib.CompareOperator.EQ, "default");
        });

        GLib.Test.add_func ("/library/stores_a_scramble_type_once", () => {
            var library = one_lib ("Default");
            var seen = collect_lib (library);

            GLib.assert_true (library.set_scramble_type ("default", "444wca"));
            var entry = library.find ("default");
            GLib.assert_true (entry != null);
            GLib.assert_cmpstr (entry.scramble_type, GLib.CompareOperator.EQ,
                                "444wca");
            GLib.assert_cmpuint (seen.length, GLib.CompareOperator.EQ, 1);
            GLib.assert_true (seen[0].kind == LibraryChange.Kind.RETYPED);
            GLib.assert_true (seen[0].entry != null);
            GLib.assert_cmpstr (seen[0].entry.id, GLib.CompareOperator.EQ, "default");
            GLib.assert_cmpstr (seen[0].entry.name, GLib.CompareOperator.EQ,
                                "Default");
            GLib.assert_cmpstr (seen[0].entry.scramble_type,
                                GLib.CompareOperator.EQ, "444wca");

            GLib.assert_true (!library.set_scramble_type ("default", "444wca"));
            GLib.assert_true (!library.set_scramble_type ("gone", "333"));
            GLib.assert_cmpuint (seen.length, GLib.CompareOperator.EQ, 1);
        });

        GLib.Test.add_func ("/library/leaves_a_session_without_a_type", () => {
            var library = one_lib ("Default");
            var entry = library.find ("default");
            GLib.assert_true (entry != null);
            GLib.assert_true (entry.scramble_type == null);
            GLib.assert_cmpuint (library.length, GLib.CompareOperator.EQ, 1);
            GLib.assert_cmpstr (library.entries ()[0].name,
                                GLib.CompareOperator.EQ, "Default");
        });

        GLib.Test.add_func ("/library/new_session_inherits_the_type", () => {
            var library = one_lib ("Default");
            library.set_scramble_type ("default", "444wca");
            var created = library.create ("4x4 practice", null, true);
            GLib.assert_true (created != null);
            GLib.assert_cmpstr (created.scramble_type, GLib.CompareOperator.EQ,
                                "444wca");

            var fresh = new SessionLibrary ({ lib_entry ("a", "A") }, "a");
            var typeless = fresh.create ("B", null, true);
            GLib.assert_true (typeless != null);
            GLib.assert_true (typeless.scramble_type == null);
        });

        GLib.Test.add_func ("/library/adds_a_session_and_announces_both", () => {
            var library = one_lib ("Default");
            var seen = collect_lib (library);

            var created = library.create ("  Meet weekly  ", null, true);
            GLib.assert_true (created != null);
            GLib.assert_cmpstr (created.id, GLib.CompareOperator.EQ, "meet-weekly");
            GLib.assert_cmpstr (created.name, GLib.CompareOperator.EQ, "Meet weekly");
            GLib.assert_cmpstr (library.active_id, GLib.CompareOperator.EQ,
                                "meet-weekly");
            GLib.assert_cmpuint (seen.length, GLib.CompareOperator.EQ, 2);
            GLib.assert_true (seen[0].kind == LibraryChange.Kind.CREATED);
            GLib.assert_true (seen[0].entry != null);
            GLib.assert_cmpstr (seen[0].entry.id, GLib.CompareOperator.EQ,
                                "meet-weekly");
            GLib.assert_true (seen[1].kind == LibraryChange.Kind.SWITCHED);
            GLib.assert_cmpstr (seen[1].id, GLib.CompareOperator.EQ, "meet-weekly");
            GLib.assert_cmpstr (seen[1].previous_id, GLib.CompareOperator.EQ,
                                "default");
        });

        GLib.Test.add_func ("/library/runs_the_hook_before_any_listener", () => {
            var library = one_lib ("Default");
            var seen = collect_lib (library);
            bool hook_saw_entry = false;

            var created = library.create ("Imported", (entry) => {
                GLib.assert_cmpuint (seen.length, GLib.CompareOperator.EQ, 0);
                GLib.assert_cmpstr (entry.id, GLib.CompareOperator.EQ, "imported");
                hook_saw_entry = true;
            }, true);

            GLib.assert_true (hook_saw_entry);
            GLib.assert_true (created != null);
            GLib.assert_cmpstr (created.id, GLib.CompareOperator.EQ, "imported");
            GLib.assert_cmpuint (seen.length, GLib.CompareOperator.EQ, 2);
        });

        GLib.Test.add_func ("/library/can_create_without_switching", () => {
            var library = one_lib ("Default");
            var seen = collect_lib (library);

            var created = library.create ("Side", null, false);
            GLib.assert_true (created != null);
            GLib.assert_cmpstr (library.active_id, GLib.CompareOperator.EQ,
                                "default");
            GLib.assert_cmpuint (seen.length, GLib.CompareOperator.EQ, 1);
            GLib.assert_true (seen[0].kind == LibraryChange.Kind.CREATED);
        });

        GLib.Test.add_func ("/library/derives_id_folding_accents", () => {
            var library = one_lib ("Default");
            var created = library.create ("Café practice", null, true);
            GLib.assert_true (created != null);
            GLib.assert_cmpstr (created.id, GLib.CompareOperator.EQ,
                                "cafe-practice");
        });

        GLib.Test.add_func ("/library/falls_back_for_non_latin_names", () => {
            var library = one_lib ("Default");
            var first = library.create ("三盲", null, true);
            GLib.assert_true (first != null);
            GLib.assert_cmpstr (first.id, GLib.CompareOperator.EQ, "session");
            var second = library.create ("練習", null, true);
            GLib.assert_true (second != null);
            GLib.assert_cmpstr (second.id, GLib.CompareOperator.EQ, "session-2");
        });

        GLib.Test.add_func ("/library/suffixes_a_colliding_id", () => {
            var library = one_lib ("Default");
            library.create ("Meet weekly", null, true);
            library.create ("Meet Weekly!", null, true);
            assert_lib_ids (library, { "default", "meet-weekly", "meet-weekly-2" });
        });

        GLib.Test.add_func ("/library/refuses_names_the_dialog_blocks", () => {
            var library = one_lib ("Default");
            var seen = collect_lib (library);
            var long = string.nfill (MAX_NAME_LENGTH + 1, 'x');

            GLib.assert_true (library.create ("   ", null, true) == null);
            GLib.assert_true (library.create (long, null, true) == null);
            GLib.assert_true (library.create ("default", null, true) == null);
            GLib.assert_true (library.create ("DEFAULT ", null, true) == null);
            GLib.assert_cmpuint (library.length, GLib.CompareOperator.EQ, 1);
            GLib.assert_cmpuint (seen.length, GLib.CompareOperator.EQ, 0);
        });

        GLib.Test.add_func ("/library/reports_name_errors", () => {
            var library = new SessionLibrary ({ lib_entry ("default", "Meet weekly") },
                                              null);
            var long = string.nfill (MAX_NAME_LENGTH + 1, 'x');
            GLib.assert_true (library.name_error ("  ", null) == NameError.EMPTY);
            GLib.assert_true (library.name_error (long, null) == NameError.LONG);
            GLib.assert_true (library.name_error ("meet WEEKLY", null)
                              == NameError.DUPLICATE);
            GLib.assert_true (library.name_error ("Something else", null) == null);
        });

        GLib.Test.add_func ("/library/keeps_own_name_when_renaming", () => {
            var library = new SessionLibrary ({ lib_entry ("default", "Meet weekly") },
                                              null);
            GLib.assert_true (library.name_error ("Meet weekly", "default") == null);
            GLib.assert_true (library.name_error ("Meet weekly", "other")
                              == NameError.DUPLICATE);
        });

        GLib.Test.add_func ("/library/renames_and_keeps_the_id", () => {
            var library = one_lib ("Default");
            var seen = collect_lib (library);

            GLib.assert_true (library.rename ("default", "  Practice  "));
            GLib.assert_cmpuint (library.length, GLib.CompareOperator.EQ, 1);
            var entry = library.entries ()[0];
            GLib.assert_cmpstr (entry.id, GLib.CompareOperator.EQ, "default");
            GLib.assert_cmpstr (entry.name, GLib.CompareOperator.EQ, "Practice");
            GLib.assert_cmpuint (seen.length, GLib.CompareOperator.EQ, 1);
            GLib.assert_true (seen[0].kind == LibraryChange.Kind.RENAMED);
            GLib.assert_true (seen[0].entry != null);
            GLib.assert_cmpstr (seen[0].entry.name, GLib.CompareOperator.EQ,
                                "Practice");
            GLib.assert_cmpstr (library.active_id, GLib.CompareOperator.EQ,
                                "default");
        });

        GLib.Test.add_func ("/library/does_not_share_the_callers_entry", () => {
            SessionEntry[] source = { lib_entry ("default", "Default") };
            var library = new SessionLibrary (source, null);
            library.rename ("default", "Renamed");
            GLib.assert_cmpstr (source[0].name, GLib.CompareOperator.EQ, "Default");
            GLib.assert_cmpstr (library.active ().name, GLib.CompareOperator.EQ,
                                "Renamed");
        });

        GLib.Test.add_func ("/library/refuses_bad_renames", () => {
            var library = new SessionLibrary (
                { lib_entry ("default", "Default"), lib_entry ("b", "Practice") },
                null
            );
            GLib.assert_true (!library.rename ("b", "default"));
            GLib.assert_true (!library.rename ("b", "   "));
            GLib.assert_true (!library.rename ("nope", "Fine"));
            assert_lib_ids (library, { "default", "b" });
            GLib.assert_cmpstr (library.entries ()[1].name,
                                GLib.CompareOperator.EQ, "Practice");
        });

        GLib.Test.add_func ("/library/accepts_own_name_rename", () => {
            var library = new SessionLibrary ({ lib_entry ("default", "Default") },
                                              null);
            GLib.assert_true (library.rename ("default", "Default "));
            GLib.assert_cmpstr (library.active ().name, GLib.CompareOperator.EQ,
                                "Default");
        });

        GLib.Test.add_func ("/library/refuses_last_delete", () => {
            var library = one_lib ("Default");
            var seen = collect_lib (library);
            GLib.assert_true (!library.remove ("default"));
            GLib.assert_cmpuint (library.length, GLib.CompareOperator.EQ, 1);
            GLib.assert_cmpuint (seen.length, GLib.CompareOperator.EQ, 0);
        });

        GLib.Test.add_func ("/library/refuses_unknown_delete", () => {
            GLib.assert_true (!one_lib ("Default").remove ("nope"));
        });

        GLib.Test.add_func ("/library/moves_active_to_next", () => {
            var library = three_lib ();
            var seen = collect_lib (library);

            GLib.assert_true (library.remove ("b"));
            GLib.assert_cmpstr (library.active_id, GLib.CompareOperator.EQ, "c");
            GLib.assert_cmpuint (seen.length, GLib.CompareOperator.EQ, 2);
            GLib.assert_true (seen[0].kind == LibraryChange.Kind.DELETED);
            GLib.assert_true (seen[1].kind == LibraryChange.Kind.SWITCHED);
            GLib.assert_cmpstr (seen[1].id, GLib.CompareOperator.EQ, "c");
            GLib.assert_cmpstr (seen[1].previous_id, GLib.CompareOperator.EQ, "b");
        });

        GLib.Test.add_func ("/library/falls_back_when_active_was_last", () => {
            var library = new SessionLibrary (
                { lib_entry ("a", "A"), lib_entry ("b", "B") }, "b"
            );
            library.remove ("b");
            GLib.assert_cmpstr (library.active_id, GLib.CompareOperator.EQ, "a");
        });

        GLib.Test.add_func ("/library/leaves_active_alone_on_other_delete", () => {
            var library = new SessionLibrary (
                { lib_entry ("a", "A"), lib_entry ("b", "B") }, "a"
            );
            var seen = collect_lib (library);
            library.remove ("b");
            GLib.assert_cmpstr (library.active_id, GLib.CompareOperator.EQ, "a");
            GLib.assert_cmpuint (seen.length, GLib.CompareOperator.EQ, 1);
            GLib.assert_true (seen[0].kind == LibraryChange.Kind.DELETED);
        });

        GLib.Test.add_func ("/library/switches_and_announces", () => {
            var library = new SessionLibrary (
                { lib_entry ("a", "A"), lib_entry ("b", "B") }, null
            );
            var seen = collect_lib (library);

            GLib.assert_true (library.switch_to ("b"));
            GLib.assert_cmpuint (seen.length, GLib.CompareOperator.EQ, 1);
            GLib.assert_true (seen[0].kind == LibraryChange.Kind.SWITCHED);
            GLib.assert_cmpstr (seen[0].id, GLib.CompareOperator.EQ, "b");
            GLib.assert_cmpstr (seen[0].previous_id, GLib.CompareOperator.EQ, "a");
        });

        GLib.Test.add_func ("/library/no_op_switch", () => {
            var library = one_lib ("Default");
            var seen = collect_lib (library);
            GLib.assert_true (!library.switch_to ("nope"));
            GLib.assert_true (!library.switch_to ("default"));
            GLib.assert_cmpstr (library.active_id, GLib.CompareOperator.EQ,
                                "default");
            GLib.assert_cmpuint (seen.length, GLib.CompareOperator.EQ, 0);
        });

        GLib.Test.add_func ("/library/stops_after_unsubscribe", () => {
            var library = new SessionLibrary (
                { lib_entry ("a", "A"), lib_entry ("b", "B") }, null
            );
            int count = 0;
            ulong id = library.changed.connect (() => { count++; });
            GLib.SignalHandler.disconnect (library, id);
            library.switch_to ("b");
            GLib.assert_cmpint (count, GLib.CompareOperator.EQ, 0);
        });

        GLib.Test.add_func ("/library/moves_front_end_and_middle", () => {
            var library = three_lib ();
            GLib.assert_true (library.move_entry ("c", 0));
            assert_lib_ids (library, { "c", "a", "b" });
            GLib.assert_true (library.move_entry ("c", 2));
            assert_lib_ids (library, { "a", "b", "c" });
            GLib.assert_true (library.move_entry ("c", 1));
            assert_lib_ids (library, { "a", "c", "b" });
        });

        GLib.Test.add_func ("/library/reorder_keeps_active_and_announces_once", () => {
            var library = three_lib ();
            var seen = collect_lib (library);
            library.move_entry ("a", 2);
            GLib.assert_cmpstr (library.active_id, GLib.CompareOperator.EQ, "b");
            GLib.assert_cmpuint (seen.length, GLib.CompareOperator.EQ, 1);
            GLib.assert_true (seen[0].kind == LibraryChange.Kind.REORDERED);
        });

        GLib.Test.add_func ("/library/clamps_the_destination", () => {
            var library = three_lib ();
            GLib.assert_true (library.move_entry ("a", 99));
            assert_lib_ids (library, { "b", "c", "a" });
            GLib.assert_true (library.move_entry ("a", -5));
            assert_lib_ids (library, { "a", "b", "c" });
        });

        GLib.Test.add_func ("/library/no_op_moves", () => {
            var library = three_lib ();
            var seen = collect_lib (library);
            GLib.assert_true (!library.move_entry ("nope", 0));
            GLib.assert_true (!library.move_entry ("b", 1));
            GLib.assert_cmpuint (seen.length, GLib.CompareOperator.EQ, 0);

            var single = one_lib ("Default");
            GLib.assert_true (!single.move_entry ("default", 0));
        });
    }
}
