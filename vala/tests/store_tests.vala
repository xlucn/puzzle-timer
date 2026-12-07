namespace PuzzleTimer.Tests {

    using PuzzleTimer.Core;
    using PuzzleTimer.Platform;

    private class StoreHome : GLib.Object {
        public string path;

        public StoreHome () {
            try {
                path = GLib.DirUtils.make_tmp ("puzzle-timer-store-XXXXXX");
            } catch (GLib.FileError error) {
                path = "";
            }
        }

        public void remove () {
            remove_store_tree (path);
        }
    }

    private void remove_store_tree (string path) {
        try {
            var dir = GLib.Dir.open (path, 0);
            while (true) {
                var name = dir.read_name ();
                if (name == null) {
                    break;
                }
                var child = GLib.Path.build_filename (path, name);
                if (GLib.FileUtils.test (child, GLib.FileTest.IS_DIR)) {
                    remove_store_tree (child);
                } else {
                    GLib.FileUtils.remove (child);
                }
            }
        } catch (GLib.FileError error) {
        }
        GLib.DirUtils.remove (path);
    }

    private Solve store_solve (uint64 id) {
        var solve = new Solve ();
        solve.id = id;
        solve.time_ms = 1000.0 * (double) id;
        solve.scramble = "R U R' U'";
        solve.scramble_type = "333";
        solve.created_at_ms = 1700000000000.0 + (double) id;
        return solve;
    }

    private void store_write (Store store, string name, string contents) {
        GLib.DirUtils.create_with_parents (store.sessions_dir (), 0755);
        GLib.FileUtils.set_contents (
            GLib.Path.build_filename (store.sessions_dir (), name), contents
        );
    }

    private string[] store_files (Store store) {
        string[] files = {};
        try {
            var dir = GLib.Dir.open (store.sessions_dir (), 0);
            while (true) {
                var name = dir.read_name ();
                if (name == null) {
                    break;
                }
                files += name;
            }
        } catch (GLib.FileError error) {
        }
        return files;
    }

    private string[] store_app_files (Store store) {
        string[] files = {};
        var directory = GLib.Path.get_dirname (store.preferences_path ());
        try {
            var dir = GLib.Dir.open (directory, 0);
            while (true) {
                var name = dir.read_name ();
                if (name == null) {
                    break;
                }
                files += name;
            }
        } catch (GLib.FileError error) {
        }
        return files;
    }

    private bool store_has (string[] files, string name) {
        foreach (var file in files) {
            if (file == name) {
                return true;
            }
        }
        return false;
    }

    private bool store_has_prefix (string[] files, string prefix) {
        foreach (var file in files) {
            if (file.has_prefix (prefix)) {
                return true;
            }
        }
        return false;
    }

    private string store_read (string path) {
        string contents;
        try {
            GLib.FileUtils.get_contents (path, out contents);
        } catch (GLib.FileError error) {
            return "";
        }
        return contents;
    }

    private uint64[] store_solve_ids (Solve[] solves) {
        uint64[] ids = {};
        foreach (var solve in solves) {
            ids += solve.id;
        }
        return ids;
    }

    private void assert_store_ids (Solve[] solves, uint64[] expected) {
        var actual = store_solve_ids (solves);
        GLib.assert_cmpuint (actual.length, GLib.CompareOperator.EQ,
                             expected.length);
        for (uint i = 0; i < expected.length; i++) {
            GLib.assert_true (actual[i] == expected[i]);
        }
    }

    private void assert_store_sessions (SessionEntry[] sessions,
                                        string[] ids, string[] names) {
        GLib.assert_cmpuint (sessions.length, GLib.CompareOperator.EQ,
                             ids.length);
        for (uint i = 0; i < ids.length; i++) {
            GLib.assert_cmpstr (sessions[i].id, GLib.CompareOperator.EQ,
                                ids[i]);
            GLib.assert_cmpstr (sessions[i].name, GLib.CompareOperator.EQ,
                                names[i]);
        }
    }

    public static void add_store_tests () {
        GLib.Test.add_func ("/store/adopts_an_index_less_default_json_as_the_default_session", () => {
            var home = new StoreHome ();
            var store = new Store.with_data_home (home.path);
            store_write (store, "default.json",
                "{\n  \"version\": 1,\n  \"solves\": [" +
                store_solve_json (1) + ", " + store_solve_json (2) + "]\n}\n");

            var index = store.load_index ();
            GLib.assert_true (index.notice == null);
            assert_store_sessions (index.sessions, { "default" }, { "Default" });
            GLib.assert_cmpstr (index.active_id, GLib.CompareOperator.EQ,
                                "default");

            var loaded = store.load_session ("default");
            GLib.assert_true (loaded.notice == null);
            assert_store_ids (loaded.solves, { 1, 2 });
            home.remove ();
        });

        GLib.Test.add_func ("/store/finds_every_session_file_when_the_index_is_missing", () => {
            var home = new StoreHome ();
            var store = new Store.with_data_home (home.path);
            store_write (store, "default.json",
                         "{\"version\": 1, \"solves\": []}");
            store_write (store, "meet-weekly.json",
                "{\"version\": 1, \"solves\": [" + store_solve_json (1) + "]}");

            var index = store.load_index ();
            assert_store_sessions (index.sessions,
                                   { "default", "meet-weekly" },
                                   { "Default", "Meet weekly" });
            GLib.assert_cmpstr (index.active_id, GLib.CompareOperator.EQ,
                                "default");
            // Rebuilt from the files, so the caller has to write it back once.
            GLib.assert_true (index.rebuilt);
            home.remove ();
        });

        GLib.Test.add_func ("/store/a_readable_index_is_not_rebuilt", () => {
            var home = new StoreHome ();
            var store = new Store.with_data_home (home.path);
            store.save_index (
                { new SessionEntry ("default", "Default"),
                  new SessionEntry ("meet-weekly", "Meet weekly") },
                "meet-weekly"
            );
            GLib.assert_true (!store.load_index ().rebuilt);
            home.remove ();
        });

        GLib.Test.add_func ("/store/starts_from_nothing_on_a_fresh_install", () => {
            var home = new StoreHome ();
            var store = new Store.with_data_home (home.path);
            var index = store.load_index ();
            GLib.assert_cmpuint (index.sessions.length,
                                 GLib.CompareOperator.EQ, 0);
            GLib.assert_true (index.active_id == null);
            GLib.assert_true (index.notice == null);
            home.remove ();
        });

        GLib.Test.add_func ("/store/round_trips_sessions_names_and_the_active_id", () => {
            var home = new StoreHome ();
            var store = new Store.with_data_home (home.path);
            store.save_index (
                { new SessionEntry ("default", "Default"),
                  new SessionEntry ("meet-weekly", "Meet weekly") },
                "meet-weekly"
            );

            var index = store.load_index ();
            GLib.assert_true (index.notice == null);
            assert_store_sessions (index.sessions,
                                   { "default", "meet-weekly" },
                                   { "Default", "Meet weekly" });
            GLib.assert_cmpstr (index.active_id, GLib.CompareOperator.EQ,
                                "meet-weekly");
            home.remove ();
        });

        GLib.Test.add_func ("/store/falls_back_to_the_first_session_when_the_stored_active_id_is_unknown", () => {
            var home = new StoreHome ();
            var store = new Store.with_data_home (home.path);
            store.save_index ({ new SessionEntry ("default", "Default") },
                              "gone");
            GLib.assert_cmpstr (store.load_index ().active_id,
                                GLib.CompareOperator.EQ, "default");
            home.remove ();
        });

        GLib.Test.add_func ("/store/writes_the_index_document_like_serde_json", () => {
            var home = new StoreHome ();
            var store = new Store.with_data_home (home.path);
            store.save_index ({ new SessionEntry ("default", "Default") },
                              "default");
            GLib.assert_cmpstr (store_read (store.index_path ()),
                GLib.CompareOperator.EQ,
                "{\n" +
                "  \"version\": 1,\n" +
                "  \"active\": \"default\",\n" +
                "  \"sessions\": [\n" +
                "    {\n" +
                "      \"id\": \"default\",\n" +
                "      \"name\": \"Default\"\n" +
                "    }\n" +
                "  ]\n" +
                "}\n");
            home.remove ();
        });

        GLib.Test.add_func ("/store/writes_the_session_document_like_serde_json", () => {
            var home = new StoreHome ();
            var store = new Store.with_data_home (home.path);
            store.schedule_save ("default", { store_solve (1) });
            store.flush ();
            GLib.assert_cmpstr (
                store_read ((!) store.session_file_path ("default")),
                GLib.CompareOperator.EQ,
                "{\n" +
                "  \"version\": 1,\n" +
                "  \"solves\": [\n" +
                "    {\n" +
                "      \"id\": 1,\n" +
                "      \"timeMs\": 1000,\n" +
                "      \"scramble\": \"R U R' U'\",\n" +
                "      \"scrambleType\": \"333\",\n" +
                "      \"createdAtMs\": 1700000000001\n" +
                "    }\n" +
                "  ]\n" +
                "}\n");
            // Whole timestamps read like JavaScript's, not `1700000000001.0`.
            GLib.assert_true (!store_read (
                (!) store.session_file_path ("default")
            ).contains (".0"));
            home.remove ();
        });

        GLib.Test.add_func ("/store/writes_a_fractional_time_with_the_shortest_decimal", () => {
            var home = new StoreHome ();
            var store = new Store.with_data_home (home.path);
            var solve = store_solve (1);
            solve.time_ms = 1216.402;
            store.schedule_save ("default", { solve });
            store.flush ();
            GLib.assert_true (store_read (
                (!) store.session_file_path ("default")
            ).contains ("\"timeMs\": 1216.402,"));
            home.remove ();
        });

        GLib.Test.add_func ("/store/writes_the_preferences_document_like_serde_json", () => {
            var home = new StoreHome ();
            var store = new Store.with_data_home (home.path);
            store.save_preferences (new Preferences ());
            GLib.assert_cmpstr (store_read (store.preferences_path ()),
                GLib.CompareOperator.EQ,
                "{\n" +
                "  \"version\": 1,\n" +
                "  \"holdThresholdMs\": 300,\n" +
                "  \"inspection\": true,\n" +
                "  \"inspectionSound\": false,\n" +
                "  \"scrambleImage\": true,\n" +
                "  \"preScramble\": \"\",\n" +
                "  \"mouseStart\": false,\n" +
                "  \"colorScheme\": \"system\",\n" +
                "  \"language\": \"system\",\n" +
                "  \"timerScale\": 1,\n" +
                "  \"scrambleScale\": 1,\n" +
                "  \"diagramScale\": 1\n" +
                "}\n");
            home.remove ();
        });

        GLib.Test.add_func ("/store/round_trips_each_session_scramble_type_dropping_bad_values", () => {
            var home = new StoreHome ();
            var store = new Store.with_data_home (home.path);
            store.save_index (
                { new SessionEntry ("default", "Default"),
                  new SessionEntry ("four", "4x4 practice", "444wca") },
                "four"
            );

            var index = store.load_index ();
            GLib.assert_cmpuint (index.sessions.length,
                                 GLib.CompareOperator.EQ, 2);
            GLib.assert_cmpstr (index.sessions[1].scramble_type,
                                GLib.CompareOperator.EQ, "444wca");

            // The index is hand-editable: a non-string or empty type must not
            // reach the dropdowns, while the entry itself stays listed.
            store_write (store, "_index.json",
                "{\"version\": 1, \"active\": \"default\", \"sessions\": [" +
                "{\"id\": \"default\", \"name\": \"Default\"}, " +
                "{\"id\": \"weird\", \"name\": \"Weird\", \"scrambleType\": 42}, " +
                "{\"id\": \"blank\", \"name\": \"Blank\", \"scrambleType\": \"\"}]}"
            );
            index = store.load_index ();
            assert_store_sessions (index.sessions,
                                   { "default", "weird", "blank" },
                                   { "Default", "Weird", "Blank" });
            GLib.assert_true (index.sessions[1].scramble_type == null);
            GLib.assert_true (index.sessions[2].scramble_type == null);
            home.remove ();
        });

        GLib.Test.add_func ("/store/skips_unreadable_index_entries_and_says_so", () => {
            var home = new StoreHome ();
            var store = new Store.with_data_home (home.path);
            store_write (store, "_index.json",
                "{\"version\": 1, \"active\": \"../escape\", \"sessions\": [" +
                "{\"id\": \"default\", \"name\": \"Default\"}, " +
                "{\"id\": \"../../etc/passwd\", \"name\": \"Nope\"}, " +
                "{\"id\": \"empty\", \"name\": \"   \"}, " +
                "{\"id\": \"ok\", \"name\": \"Fine\"}]}"
            );

            var index = store.load_index ();
            assert_store_sessions (index.sessions,
                                   { "default", "ok" },
                                   { "Default", "Fine" });
            // The bad active id fell back.
            GLib.assert_cmpstr (index.active_id, GLib.CompareOperator.EQ,
                                "default");
            GLib.assert_true (index.notice != null);
            GLib.assert_true (((!) index.notice).contains (
                "skipped 2 unreadable session(s)"
            ));
            home.remove ();
        });

        GLib.Test.add_func ("/store/quarantines_an_unparseable_index_and_rebuilds_from_the_files", () => {
            var home = new StoreHome ();
            var store = new Store.with_data_home (home.path);
            store_write (store, "default.json",
                "{\"version\": 1, \"solves\": [" + store_solve_json (1) + "]}");
            store_write (store, "_index.json", "{ not json");

            var index = store.load_index ();
            GLib.assert_true (index.notice != null);
            GLib.assert_true (((!) index.notice).contains ("moved to"));
            assert_store_sessions (index.sessions, { "default" }, { "Default" });
            GLib.assert_cmpstr (index.active_id, GLib.CompareOperator.EQ,
                                "default");
            var files = store_files (store);
            GLib.assert_true (store_has_prefix (files, "_index.json.corrupt-"));
            // Solves untouched.
            GLib.assert_true (store_has (files, "default.json"));
            home.remove ();
        });

        GLib.Test.add_func ("/store/quarantines_an_index_of_the_wrong_version", () => {
            var home = new StoreHome ();
            var store = new Store.with_data_home (home.path);
            store_write (store, "_index.json",
                "{\"version\": 99, \"active\": \"a\", \"sessions\": [{\"id\": \"a\", \"name\": \"A\"}]}");

            var index = store.load_index ();
            GLib.assert_true (index.notice != null);
            GLib.assert_true (((!) index.notice).contains (
                "unrecognised format"
            ));
            GLib.assert_cmpuint (index.sessions.length,
                                 GLib.CompareOperator.EQ, 0);
            GLib.assert_true (store_has_prefix (store_files (store),
                                                "_index.json.corrupt-"));
            home.remove ();
        });

        GLib.Test.add_func ("/store/writes_atomically_and_reads_back_what_it_wrote", () => {
            var home = new StoreHome ();
            var store = new Store.with_data_home (home.path);
            store.schedule_save ("practice", { store_solve (1),
                                               store_solve (2) });
            store.flush ();

            assert_store_ids (store.load_session ("practice").solves,
                              { 1, 2 });
            var files = store_files (store);
            GLib.assert_true (store_has (files, "practice.json"));
            // Renamed, not left behind.
            GLib.assert_true (!store_has (files, "practice.json.tmp"));
            home.remove ();
        });

        GLib.Test.add_func ("/store/keeps_queued_writes_apart_per_session", () => {
            var home = new StoreHome ();
            var store = new Store.with_data_home (home.path);
            store.schedule_save ("alpha", { store_solve (1) });
            store.schedule_save ("beta", { store_solve (1), store_solve (2) });
            store.flush ();

            GLib.assert_cmpuint (store.load_session ("alpha").solves.length,
                                 GLib.CompareOperator.EQ, 1);
            GLib.assert_cmpuint (store.load_session ("beta").solves.length,
                                 GLib.CompareOperator.EQ, 2);
            home.remove ();
        });

        GLib.Test.add_func ("/store/reports_an_unparseable_session_file", () => {
            var home = new StoreHome ();
            var store = new Store.with_data_home (home.path);
            store_write (store, "broken.json", "nonsense");

            var loaded = store.load_session ("broken");
            GLib.assert_cmpuint (loaded.solves.length,
                                 GLib.CompareOperator.EQ, 0);
            GLib.assert_true (loaded.notice != null);
            var notice = (!) loaded.notice;
            GLib.assert_true (notice.contains ("not valid JSON"));
            GLib.assert_true (notice.contains ("moved to"));
            GLib.assert_true (store_has_prefix (store_files (store),
                                                "broken.json.corrupt-"));
            home.remove ();
        });

        GLib.Test.add_func ("/store/treats_a_missing_file_as_an_empty_session", () => {
            var home = new StoreHome ();
            var store = new Store.with_data_home (home.path);
            var loaded = store.load_session ("brand-new");
            GLib.assert_cmpuint (loaded.solves.length,
                                 GLib.CompareOperator.EQ, 0);
            GLib.assert_true (loaded.notice == null);
            home.remove ();
        });

        GLib.Test.add_func ("/store/refuses_to_build_a_path_from_a_malformed_id", () => {
            var home = new StoreHome ();
            var store = new Store.with_data_home (home.path);
            GLib.assert_true (store.session_file_path ("../escape") == null);
            GLib.assert_true (store.session_file_path ("UPPER") == null);
            GLib.assert_true (store.session_file_path ("") == null);
            home.remove ();
        });

        GLib.Test.add_func ("/store/names_a_session_file_only_after_its_id", () => {
            var home = new StoreHome ();
            var store = new Store.with_data_home (home.path);
            store.schedule_save ("meet-weekly", { store_solve (1) });
            store.flush ();
            var files = store_files (store);
            GLib.assert_true (store_has (files, "meet-weekly.json"));
            GLib.assert_true (!store_has (files, "Meet weekly.json"));
            home.remove ();
        });

        GLib.Test.add_func ("/store/round_trips_a_solve_with_a_penalty_and_a_comment", () => {
            var home = new StoreHome ();
            var store = new Store.with_data_home (home.path);
            var first = store_solve (1);
            first.penalty = Penalty.PLUS2;
            first.comment = "lockup";
            var second = store_solve (2);
            second.penalty = Penalty.DNF;
            store.schedule_save ("practice",
                                 { first, second, store_solve (3) });
            store.flush ();

            var loaded = store.load_session ("practice");
            GLib.assert_true (loaded.notice == null);
            GLib.assert_cmpuint (loaded.solves.length,
                                 GLib.CompareOperator.EQ, 3);
            GLib.assert_true (loaded.solves[0].penalty == Penalty.PLUS2);
            GLib.assert_cmpstr (loaded.solves[0].comment,
                                GLib.CompareOperator.EQ, "lockup");
            GLib.assert_true (loaded.solves[1].penalty == Penalty.DNF);
            GLib.assert_true (loaded.solves[1].comment == null);
            GLib.assert_true (loaded.solves[2].penalty == null);
            home.remove ();
        });

        GLib.Test.add_func ("/store/still_loads_a_file_written_before_penalties_existed", () => {
            var home = new StoreHome ();
            var store = new Store.with_data_home (home.path);
            store_write (store, "default.json",
                "{\"version\": 1, \"solves\": [" + store_solve_json (1) + "]}");
            var loaded = store.load_session ("default");
            GLib.assert_true (loaded.notice == null);
            assert_store_ids (loaded.solves, { 1 });
            home.remove ();
        });

        GLib.Test.add_func ("/store/skips_a_solve_whose_penalty_is_not_plus2_or_dnf", () => {
            var home = new StoreHome ();
            var store = new Store.with_data_home (home.path);
            store_write (store, "practice.json",
                "{\"version\": 1, \"solves\": [" +
                store_solve_json (1) + ", " +
                "{\"id\": 2, \"timeMs\": 2000, \"scramble\": \"x\", \"scrambleType\": \"333\", \"createdAtMs\": 1, \"penalty\": \"plus5\"}, " +
                "{\"id\": 3, \"timeMs\": 3000, \"scramble\": \"x\", \"scrambleType\": \"333\", \"createdAtMs\": 1, \"penalty\": 7}]}"
            );

            var loaded = store.load_session ("practice");
            assert_store_ids (loaded.solves, { 1 });
            GLib.assert_true (loaded.notice != null);
            GLib.assert_true (((!) loaded.notice).contains (
                "skipped 2 unreadable solve"
            ));
            home.remove ();
        });

        GLib.Test.add_func ("/store/skips_a_malformed_or_absurdly_long_comment", () => {
            var home = new StoreHome ();
            var store = new Store.with_data_home (home.path);
            var long = string.nfill (MAX_COMMENT_LENGTH + 1, 'x');
            store_write (store, "practice.json",
                "{\"version\": 1, \"solves\": [" +
                store_solve_json (1) + ", " +
                "{\"id\": 2, \"timeMs\": 2000, \"scramble\": \"x\", \"scrambleType\": \"333\", \"createdAtMs\": 1, \"comment\": 42}, " +
                "{\"id\": 3, \"timeMs\": 3000, \"scramble\": \"x\", \"scrambleType\": \"333\", \"createdAtMs\": 1, \"comment\": \"" + long + "\"}]}"
            );

            var loaded = store.load_session ("practice");
            assert_store_ids (loaded.solves, { 1 });
            GLib.assert_true (loaded.notice != null);
            GLib.assert_true (((!) loaded.notice).contains (
                "skipped 2 unreadable solve"
            ));
            home.remove ();
        });

        GLib.Test.add_func ("/store/accepts_a_comment_right_up_to_the_shared_limit", () => {
            var home = new StoreHome ();
            var store = new Store.with_data_home (home.path);
            var solve = store_solve (1);
            solve.comment = string.nfill (MAX_COMMENT_LENGTH, 'x');
            store.schedule_save ("practice", { solve });
            store.flush ();
            GLib.assert_true (store.load_session ("practice").notice == null);
            home.remove ();
        });

        GLib.Test.add_func ("/store/deleting_a_session_removes_the_file_and_the_queued_write", () => {
            var home = new StoreHome ();
            var store = new Store.with_data_home (home.path);
            store.schedule_save ("gone", { store_solve (1) });
            store.flush ();
            store.schedule_save ("gone", { store_solve (1), store_solve (2) });
            GLib.assert_true (store_has (store_files (store), "gone.json"));

            store.delete_session_file ("gone");
            GLib.assert_true (!store_has (store_files (store), "gone.json"));
            // The queued write must not resurrect it.
            store.flush ();
            GLib.assert_true (!store_has (store_files (store), "gone.json"));
            var loaded = store.load_session ("gone");
            GLib.assert_cmpuint (loaded.solves.length,
                                 GLib.CompareOperator.EQ, 0);
            GLib.assert_true (loaded.notice == null);
            home.remove ();
        });

        GLib.Test.add_func ("/store/is_happy_to_delete_a_session_that_never_had_a_file", () => {
            var home = new StoreHome ();
            var store = new Store.with_data_home (home.path);
            store.delete_session_file ("never-existed");
            home.remove ();
        });

        GLib.Test.add_func ("/store/preferences_start_from_the_defaults_when_no_file_exists", () => {
            var home = new StoreHome ();
            var store = new Store.with_data_home (home.path);
            var loaded = store.load_preferences ();
            GLib.assert_true (loaded.notice == null);
            GLib.assert_cmpint ((int) loaded.preferences.hold_threshold_ms,
                                GLib.CompareOperator.EQ, 300);
            GLib.assert_true (loaded.preferences.inspection);
            GLib.assert_true (loaded.preferences.color_scheme
                              == ColorScheme.SYSTEM);
            home.remove ();
        });

        GLib.Test.add_func ("/store/round_trips_every_setting_through_prefs_json", () => {
            var home = new StoreHome ();
            var store = new Store.with_data_home (home.path);
            var preferences = new Preferences ();
            preferences.hold_threshold_ms = 550.0;
            preferences.inspection = false;
            preferences.inspection_sound = false;
            preferences.scramble_image = false;
            preferences.pre_scramble = "y";
            preferences.mouse_start = true;
            preferences.color_scheme = ColorScheme.DARK;
            preferences.language = Language.ZH_CN;
            preferences.timer_scale = 1.25;
            preferences.scramble_scale = 0.9;
            preferences.diagram_scale = 0.5;

            store.save_preferences (preferences);
            var loaded = store.load_preferences ();
            GLib.assert_true (loaded.notice == null);
            GLib.assert_cmpfloat (loaded.preferences.hold_threshold_ms,
                                  GLib.CompareOperator.EQ, 550.0);
            GLib.assert_true (!loaded.preferences.inspection);
            GLib.assert_true (!loaded.preferences.inspection_sound);
            GLib.assert_true (!loaded.preferences.scramble_image);
            GLib.assert_cmpstr (loaded.preferences.pre_scramble,
                                GLib.CompareOperator.EQ, "y");
            GLib.assert_true (loaded.preferences.mouse_start);
            GLib.assert_true (loaded.preferences.color_scheme
                              == ColorScheme.DARK);
            GLib.assert_true (loaded.preferences.language == Language.ZH_CN);
            GLib.assert_cmpfloat (loaded.preferences.timer_scale,
                                  GLib.CompareOperator.EQ, 1.25);
            GLib.assert_cmpfloat (loaded.preferences.scramble_scale,
                                  GLib.CompareOperator.EQ, 0.9);
            GLib.assert_cmpfloat (loaded.preferences.diagram_scale,
                                  GLib.CompareOperator.EQ, 0.5);

            var raw = store_read (store.preferences_path ());
            GLib.assert_true (raw.contains ("\"version\": 1"));
            // Atomic, like everything else: no `.tmp` is left behind.
            foreach (var name in store_app_files (store)) {
                GLib.assert_true (!name.has_suffix (".tmp"));
            }
            home.remove ();
        });

        GLib.Test.add_func ("/store/quarantines_an_unparseable_preferences_file", () => {
            var home = new StoreHome ();
            var store = new Store.with_data_home (home.path);
            GLib.DirUtils.create_with_parents (
                GLib.Path.get_dirname (store.preferences_path ()), 0755
            );
            GLib.FileUtils.set_contents (store.preferences_path (),
                                         "{ not json");

            var loaded = store.load_preferences ();
            GLib.assert_cmpint ((int) loaded.preferences.hold_threshold_ms,
                                GLib.CompareOperator.EQ, 300);
            GLib.assert_true (loaded.notice != null);
            var notice = (!) loaded.notice;
            GLib.assert_true (notice.contains ("not valid JSON"));
            GLib.assert_true (notice.contains ("moved to"));
            GLib.assert_true (store_has_prefix (store_app_files (store),
                                                "prefs.json.corrupt-"));
            home.remove ();
        });

        GLib.Test.add_func ("/store/quarantines_a_preferences_file_of_the_wrong_version", () => {
            var home = new StoreHome ();
            var store = new Store.with_data_home (home.path);
            GLib.DirUtils.create_with_parents (
                GLib.Path.get_dirname (store.preferences_path ()), 0755
            );
            GLib.FileUtils.set_contents (store.preferences_path (),
                "{\"version\": 99, \"inspection\": false}");

            var loaded = store.load_preferences ();
            GLib.assert_true (loaded.preferences.inspection);
            GLib.assert_true (loaded.notice != null);
            GLib.assert_true (((!) loaded.notice).contains (
                "unrecognised format"
            ));
            home.remove ();
        });

        GLib.Test.add_func ("/store/validates_preference_fields_individually", () => {
            var home = new StoreHome ();
            var store = new Store.with_data_home (home.path);
            GLib.DirUtils.create_with_parents (
                GLib.Path.get_dirname (store.preferences_path ()), 0755
            );
            GLib.FileUtils.set_contents (store.preferences_path (),
                "{\"version\": 1, \"holdThresholdMs\": 99999, \"colorScheme\": \"neon\", \"inspection\": false}");

            var loaded = store.load_preferences ();
            GLib.assert_true (loaded.notice == null);
            GLib.assert_cmpfloat (loaded.preferences.hold_threshold_ms,
                                  GLib.CompareOperator.EQ,
                                  MAX_HOLD_THRESHOLD_MS);
            GLib.assert_true (loaded.preferences.color_scheme
                              == ColorScheme.SYSTEM);
            GLib.assert_true (!loaded.preferences.inspection);
            home.remove ();
        });

        GLib.Test.add_func ("/store/default_store_reads_xdg_data_home", () => {
            var previous = GLib.Environment.get_variable ("XDG_DATA_HOME");
            GLib.Environment.set_variable ("XDG_DATA_HOME",
                                           "/tmp/puzzle-timer-xdg", true);
            var store = new Store ();
            GLib.assert_cmpstr (store.data_home (), GLib.CompareOperator.EQ,
                                "/tmp/puzzle-timer-xdg");
            if (previous == null) {
                GLib.Environment.unset_variable ("XDG_DATA_HOME");
            } else {
                GLib.Environment.set_variable ("XDG_DATA_HOME",
                                               (!) previous, true);
            }
        });
    }

    private string store_solve_json (uint64 id) {
        return "{\"id\": %s, \"timeMs\": %s, \"scramble\": \"R U R' U'\", \"scrambleType\": \"333\", \"createdAtMs\": %s}".printf (
            id.to_string (),
            (1000 * id).to_string (),
            (1700000000000 + id).to_string ()
        );
    }
}
