namespace PuzzleTimer.Tests {

    using PuzzleTimer.Core;

    private ImportedSolve import_solve (double time_ms, string scramble,
                                        string? comment, double created_at_ms,
                                        Penalty? penalty) {
        var solve = new ImportedSolve ();
        solve.time_ms = time_ms;
        solve.scramble = scramble;
        solve.comment = comment;
        solve.created_at_ms = created_at_ms;
        solve.penalty = penalty;
        return solve;
    }

    private ImportedSession import_session (string name, string scramble_type,
                                            ImportedSolve[] solves) {
        var session = new ImportedSession ();
        session.name = name;
        session.scramble_type = scramble_type;
        session.solves = solves;
        return session;
    }

    private ImportedSession imported_weekly () {
        return import_session ("Weekly", "333", {
            import_solve (12345.0, "R U R'", "note", 1700000000000.0,
                          Penalty.PLUS2),
        });
    }

    private string[] import_names (SessionLibrary library) {
        string[] names = {};
        foreach (var entry in library.entries ()) {
            names += entry.name;
        }
        return names;
    }

    private void assert_import_names (SessionLibrary library, string[] expected) {
        var names = import_names (library);
        GLib.assert_cmpuint (names.length, GLib.CompareOperator.EQ,
                             expected.length);
        for (uint i = 0; i < expected.length; i++) {
            GLib.assert_cmpstr (names[i], GLib.CompareOperator.EQ, expected[i]);
        }
    }

    public static void add_session_import_tests () {
        GLib.Test.add_func ("/import/creates_one_session_per_file_session", () => {
            var library = new SessionLibrary ();
            var seeds = new GLib.GenericArray<string> ();

            var summary = import_into_library (library, {
                imported_weekly (),
                import_session ("4x4", "444wca", {
                    import_solve (60000.0, "Uw", null, 1700000100000.0, null),
                    import_solve (61000.0, "Fw", null, 1700000200000.0, null),
                }),
            }, (entry, solves) => {
                seeds.add ("%s:%u".printf (entry.id, solves.length));
            });

            GLib.assert_cmpuint (summary.session_count, GLib.CompareOperator.EQ, 2);
            GLib.assert_cmpuint (summary.solve_count, GLib.CompareOperator.EQ, 3);
            GLib.assert_cmpstr (summary.first_id, GLib.CompareOperator.EQ,
                                "weekly");
            GLib.assert_cmpstr (library.active_id, GLib.CompareOperator.EQ,
                                "weekly");
            assert_import_names (library, { "Default", "Weekly", "4x4" });

            var weekly = library.find ("weekly");
            GLib.assert_true (weekly != null);
            GLib.assert_cmpstr (weekly.scramble_type, GLib.CompareOperator.EQ,
                                "333");
            var four = library.find ("4x4");
            GLib.assert_true (four != null);
            GLib.assert_cmpstr (four.scramble_type, GLib.CompareOperator.EQ,
                                "444wca");

            GLib.assert_cmpuint (seeds.length, GLib.CompareOperator.EQ, 2);
            GLib.assert_cmpstr (seeds[0], GLib.CompareOperator.EQ, "weekly:1");
            GLib.assert_cmpstr (seeds[1], GLib.CompareOperator.EQ, "4x4:2");
        });

        GLib.Test.add_func ("/import/seeds_before_the_library_announces", () => {
            var library = new SessionLibrary ();
            uint announced = 0;
            library.changed.connect (() => { announced++; });
            bool hooked = false;
            uint announced_at_hook = 99;

            import_into_library (library, { imported_weekly () }, (entry, solves) => {
                announced_at_hook = announced;
                hooked = true;
            });

            GLib.assert_true (hooked);
            GLib.assert_cmpuint (announced_at_hook, GLib.CompareOperator.EQ, 0);
            GLib.assert_true (announced > 0);
        });

        GLib.Test.add_func ("/import/switches_once_to_the_first_created", () => {
            var library = new SessionLibrary ();
            uint switches = 0;
            library.changed.connect ((change) => {
                if (change.kind == LibraryChange.Kind.SWITCHED) {
                    switches++;
                }
            });

            import_into_library (library, {
                imported_weekly (),
                import_session ("4x4", "444wca", {}),
            }, (entry, solves) => {});

            GLib.assert_cmpuint (switches, GLib.CompareOperator.EQ, 1);
            GLib.assert_cmpstr (library.active_id, GLib.CompareOperator.EQ,
                                "weekly");
        });

        GLib.Test.add_func ("/import/dedupes_and_caps_names", () => {
            var library = new SessionLibrary ({
                new SessionEntry ("default", "Weekly"),
            }, null);
            var long_name = string.nfill (MAX_NAME_LENGTH + 20, 'n');

            import_into_library (library, {
                imported_weekly (),
                imported_weekly (),
                import_session (long_name, "333", {}),
            }, (entry, solves) => {});

            var capped = string.nfill (MAX_NAME_LENGTH, 'n');
            assert_import_names (library,
                                 { "Weekly", "Weekly (2)", "Weekly (3)", capped });
        });

        GLib.Test.add_func ("/import/copies_parsed_solves", () => {
            var library = new SessionLibrary ();
            Solve[] seen = {};

            import_into_library (library, { imported_weekly () },
                                 (entry, solves) => {
                seen = solves;
            });

            GLib.assert_cmpuint (seen.length, GLib.CompareOperator.EQ, 1);
            GLib.assert_cmpuint ((uint) seen[0].id, GLib.CompareOperator.EQ, 1);
            GLib.assert_cmpfloat (seen[0].time_ms, GLib.CompareOperator.EQ,
                                  12345.0);
            GLib.assert_cmpstr (seen[0].scramble, GLib.CompareOperator.EQ,
                                "R U R'");
            GLib.assert_cmpstr (seen[0].scramble_type, GLib.CompareOperator.EQ,
                                "333");
            GLib.assert_cmpfloat (seen[0].created_at_ms, GLib.CompareOperator.EQ,
                                  1700000000000.0);
            GLib.assert_true (seen[0].penalty == Penalty.PLUS2);
            GLib.assert_cmpstr (seen[0].comment, GLib.CompareOperator.EQ, "note");
        });
    }
}
