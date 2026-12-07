namespace PuzzleTimer.Tests {

    using PuzzleTimer.Core;

    private void add_row (Json.Builder builder, int64 penalty, int64 time_ms,
                          string scramble, string comment, int64 date) {
        builder.begin_array ();
        builder.begin_array ();
        builder.add_int_value (penalty);
        builder.add_int_value (time_ms);
        builder.end_array ();
        builder.add_string_value (scramble);
        builder.add_string_value (comment);
        builder.add_int_value (date);
        builder.end_array ();
    }

    private void add_split_row (Json.Builder builder, int64 penalty,
                                int64 time_ms, int64 first, int64 second,
                                string scramble, string comment, int64 date) {
        builder.begin_array ();
        builder.begin_array ();
        builder.add_int_value (penalty);
        builder.add_int_value (time_ms);
        builder.add_int_value (first);
        builder.add_int_value (second);
        builder.end_array ();
        builder.add_string_value (scramble);
        builder.add_string_value (comment);
        builder.add_int_value (date);
        builder.end_array ();
    }

    private void add_session_meta (Json.Builder builder, string key, string name,
                                   string scramble_type, int64 rank) {
        builder.set_member_name (key);
        builder.begin_object ();
        builder.set_member_name ("name");
        builder.add_string_value (name);
        builder.set_member_name ("opt");
        builder.begin_object ();
        builder.set_member_name ("scrType");
        builder.add_string_value (scramble_type);
        builder.end_object ();
        builder.set_member_name ("rank");
        builder.add_int_value (rank);
        builder.end_object ();
    }

    private string sample_file () {
        var builder = new Json.Builder ();
        builder.begin_object ();
        builder.set_member_name ("session1");
        builder.begin_array ();
        add_row (builder, 0, 12345, "R U R'", "", 1700000000);
        add_row (builder, 2000, 10000, "F2 D", "first try", 1700000100);
        add_row (builder, -1, 5000, "", "", 1700000200);
        add_split_row (builder, 0, 9000, 3000, 6000, "D", "", 1700000300);
        builder.end_array ();
        builder.set_member_name ("session2");
        builder.begin_array ();
        builder.end_array ();

        var meta = new Json.Builder ();
        meta.begin_object ();
        add_session_meta (meta, "1", "  Weekly  ", "333", 2);
        add_session_meta (meta, "2", "4x4", "444wca", 1);
        meta.end_object ();
        var generator = new Json.Generator ();
        generator.set_root (meta.get_root ());

        builder.set_member_name ("properties");
        builder.begin_object ();
        builder.set_member_name ("sessionN");
        builder.add_int_value (2);
        builder.set_member_name ("sessionData");
        builder.add_string_value (generator.to_data (null));
        builder.end_object ();
        builder.end_object ();

        var root = new Json.Generator ();
        root.set_root (builder.get_root ());
        return root.to_data (null);
    }

    private CsTimerImport parse_ok (string text) {
        CsTimerFormatError? error;
        var parsed = parse_cs_timer_data (text, out error);
        GLib.assert_true (error == null);
        GLib.assert_true (parsed != null);
        return parsed;
    }

    private CsTimerFormatError? parse_error (string text) {
        CsTimerFormatError? error;
        var parsed = parse_cs_timer_data (text, out error);
        GLib.assert_true (parsed == null);
        return error;
    }

    private Json.Object root_object (string text) {
        var parser = new Json.Parser ();
        try {
            parser.load_from_data (text);
        } catch (GLib.Error error) {
            GLib.assert_not_reached ();
        }
        return parser.get_root ().get_object ();
    }

    private int member_int (Json.Object object, string name) {
        return (int) object.get_member (name).get_int ();
    }

    private string member_string (Json.Object object, string name) {
        return object.get_member (name).get_string ();
    }

    private Json.Object member_object (Json.Object object, string name) {
        return object.get_member (name).get_object ();
    }

    private Json.Array member_array (Json.Object object, string name) {
        return object.get_member (name).get_array ();
    }

    private Solve export_solve (uint64 id, double time_ms, Penalty? penalty,
                                string? comment, double created_at_ms) {
        return new Solve () {
            id = id,
            time_ms = time_ms,
            scramble = "R U R'",
            scramble_type = "333",
            created_at_ms = created_at_ms,
            penalty = penalty,
            comment = comment,
        };
    }

    public static void add_cs_timer_format_tests () {
        GLib.Test.add_func ("/cs_timer/maps_penalties_and_ranks", () => {
            var parsed = parse_ok (sample_file ());
            GLib.assert_cmpuint (parsed.sessions.length, GLib.CompareOperator.EQ, 2);

            GLib.assert_cmpstr (parsed.sessions[0].name, GLib.CompareOperator.EQ,
                                "4x4");
            GLib.assert_cmpstr (parsed.sessions[1].name, GLib.CompareOperator.EQ,
                                "Weekly");
            GLib.assert_cmpfloat (parsed.sessions[0].rank, GLib.CompareOperator.EQ,
                                  1.0);
            GLib.assert_cmpfloat (parsed.sessions[1].rank, GLib.CompareOperator.EQ,
                                  2.0);
            GLib.assert_cmpstr (parsed.sessions[0].scramble_type,
                                GLib.CompareOperator.EQ, "444wca");
            GLib.assert_cmpstr (parsed.sessions[1].scramble_type,
                                GLib.CompareOperator.EQ, "333");
            GLib.assert_cmpuint (parsed.sessions[0].solves.length,
                                 GLib.CompareOperator.EQ, 0);

            var weekly = parsed.sessions[1].solves;
            GLib.assert_cmpuint (weekly.length, GLib.CompareOperator.EQ, 4);
            GLib.assert_cmpfloat (weekly[0].time_ms, GLib.CompareOperator.EQ,
                                  12345.0);
            GLib.assert_cmpstr (weekly[0].scramble, GLib.CompareOperator.EQ,
                                "R U R'");
            GLib.assert_cmpfloat (weekly[0].created_at_ms,
                                  GLib.CompareOperator.EQ, 1700000000000.0);
            GLib.assert_true (weekly[1].penalty == Penalty.PLUS2);
            GLib.assert_cmpstr (weekly[1].comment, GLib.CompareOperator.EQ,
                                "first try");
            GLib.assert_true (weekly[2].penalty == Penalty.DNF);
            GLib.assert_cmpfloat (weekly[3].time_ms, GLib.CompareOperator.EQ,
                                  9000.0);
            GLib.assert_true (
                string.joinv ("\n", parsed.warnings).contains ("dropped 2 phase split")
            );
        });

        GLib.Test.add_func ("/cs_timer/keeps_file_usable_without_metadata", () => {
            var parsed = parse_ok (
                "{\"session1\": [[[0, 1000], \"U\", \"\", 1700000000]]}"
            );
            GLib.assert_cmpuint (parsed.sessions.length, GLib.CompareOperator.EQ, 1);
            GLib.assert_cmpstr (parsed.sessions[0].name, GLib.CompareOperator.EQ,
                                "Session 1");
            GLib.assert_cmpstr (parsed.sessions[0].scramble_type,
                                GLib.CompareOperator.EQ, SCRAMBLE_DEFAULT_TYPE);
            GLib.assert_cmpfloat (parsed.sessions[0].rank, GLib.CompareOperator.EQ,
                                  1.0);
            GLib.assert_true (
                string.joinv ("\n", parsed.warnings).contains ("properties is missing")
            );
        });

        GLib.Test.add_func ("/cs_timer/unknown_type_falls_back", () => {
            var meta = new Json.Builder ();
            meta.begin_object ();
            add_session_meta (meta, "1", "Odd", "no-such", 1);
            meta.end_object ();
            var generator = new Json.Generator ();
            generator.set_root (meta.get_root ());

            var builder = new Json.Builder ();
            builder.begin_object ();
            builder.set_member_name ("session1");
            builder.begin_array ();
            builder.end_array ();
            builder.set_member_name ("properties");
            builder.begin_object ();
            builder.set_member_name ("sessionN");
            builder.add_int_value (1);
            builder.set_member_name ("sessionData");
            builder.add_string_value (generator.to_data (null));
            builder.end_object ();
            builder.end_object ();
            var root = new Json.Generator ();
            root.set_root (builder.get_root ());

            var parsed = parse_ok (root.to_data (null));
            GLib.assert_cmpstr (parsed.sessions[0].scramble_type,
                                GLib.CompareOperator.EQ, SCRAMBLE_DEFAULT_TYPE);
            GLib.assert_true (
                string.joinv ("\n", parsed.warnings).contains ("unknown scramble type")
            );
        });

        GLib.Test.add_func ("/cs_timer/skips_malformed_rows", () => {
            var long_comment = string.nfill (MAX_COMMENT_LENGTH + 25, 'x');
            var long_name = string.nfill (MAX_NAME_LENGTH + 25, 'n');

            var meta = new Json.Builder ();
            meta.begin_object ();
            add_session_meta (meta, "1", long_name, "333", 1);
            meta.end_object ();
            var meta_generator = new Json.Generator ();
            meta_generator.set_root (meta.get_root ());

            var builder = new Json.Builder ();
            builder.begin_object ();
            builder.set_member_name ("session1");
            builder.begin_array ();
            add_row (builder, 0, 1000, "U", long_comment, 1700000000);
            builder.add_string_value ("not a row");
            builder.begin_array ();
            builder.begin_array ();
            builder.add_int_value (0);
            builder.add_string_value ("soon");
            builder.end_array ();
            builder.add_string_value ("U");
            builder.add_string_value ("");
            builder.add_int_value (1700000100);
            builder.end_array ();
            builder.begin_array ();
            builder.begin_array ();
            builder.add_int_value (0);
            builder.add_int_value (2000);
            builder.end_array ();
            builder.add_string_value ("U");
            builder.add_string_value ("");
            builder.add_string_value ("yesterday");
            builder.end_array ();
            builder.end_array ();
            builder.set_member_name ("properties");
            builder.begin_object ();
            builder.set_member_name ("sessionN");
            builder.add_int_value (1);
            builder.set_member_name ("sessionData");
            builder.add_string_value (meta_generator.to_data (null));
            builder.end_object ();
            builder.end_object ();
            var root = new Json.Generator ();
            root.set_root (builder.get_root ());

            var parsed = parse_ok (root.to_data (null));
            GLib.assert_cmpuint (parsed.sessions[0].name.char_count (),
                                 GLib.CompareOperator.EQ, MAX_NAME_LENGTH);
            GLib.assert_cmpuint (parsed.sessions[0].solves.length,
                                 GLib.CompareOperator.EQ, 1);
            var comment = parsed.sessions[0].solves[0].comment;
            GLib.assert_true (comment != null);
            GLib.assert_cmpuint (comment.char_count (), GLib.CompareOperator.EQ,
                                 MAX_COMMENT_LENGTH);
            GLib.assert_true (
                string.joinv ("\n", parsed.warnings).contains ("skipped 3 malformed solve")
            );
        });

        GLib.Test.add_func ("/cs_timer/numeric_name_and_no_session_n", () => {
            var meta = new Json.Builder ();
            meta.begin_object ();
            meta.set_member_name ("1");
            meta.begin_object ();
            meta.set_member_name ("name");
            meta.add_int_value (9);
            meta.set_member_name ("opt");
            meta.begin_object ();
            meta.set_member_name ("scrType");
            meta.add_string_value ("333");
            meta.end_object ();
            meta.end_object ();
            meta.end_object ();
            var meta_generator = new Json.Generator ();
            meta_generator.set_root (meta.get_root ());

            var builder = new Json.Builder ();
            builder.begin_object ();
            builder.set_member_name ("session1");
            builder.begin_array ();
            builder.end_array ();
            builder.set_member_name ("properties");
            builder.begin_object ();
            builder.set_member_name ("sessionData");
            builder.add_string_value (meta_generator.to_data (null));
            builder.end_object ();
            builder.end_object ();
            var root = new Json.Generator ();
            root.set_root (builder.get_root ());

            var parsed = parse_ok (root.to_data (null));
            GLib.assert_cmpstr (parsed.sessions[0].name, GLib.CompareOperator.EQ, "9");
            GLib.assert_cmpuint (parsed.warnings.length, GLib.CompareOperator.EQ, 0);
        });

        GLib.Test.add_func ("/cs_timer/keeps_rows_without_a_date", () => {
            var parsed = parse_ok (
                "{\"session1\": [" +
                "[[0, 1000], \"U\", \"\"]," +
                "[[0, 2000], \"D\", \"note\"]," +
                "[[0, 3000], \"F\", \"\", 1700000000]]}"
            );
            var solves = parsed.sessions[0].solves;
            GLib.assert_cmpuint (solves.length, GLib.CompareOperator.EQ, 3);
            GLib.assert_cmpfloat (solves[0].created_at_ms,
                                  GLib.CompareOperator.EQ, 0.0);
            GLib.assert_cmpfloat (solves[1].created_at_ms,
                                  GLib.CompareOperator.EQ, 0.0);
            GLib.assert_cmpfloat (solves[2].created_at_ms,
                                  GLib.CompareOperator.EQ, 1700000000000.0);
            GLib.assert_cmpstr (solves[1].comment, GLib.CompareOperator.EQ, "note");
            GLib.assert_true (
                !string.joinv ("\n", parsed.warnings).contains ("malformed")
            );
        });

        GLib.Test.add_func ("/cs_timer/accepts_utf8_bom", () => {
            var parsed = parse_ok (
                "\uFEFF{\"session1\": [[[0, 1000], \"U\", \"\", 1700000000]]}"
            );
            GLib.assert_cmpuint (parsed.sessions.length, GLib.CompareOperator.EQ, 1);
        });

        GLib.Test.add_func ("/cs_timer/reads_keys_not_session_n", () => {
            var parsed = parse_ok (
                "{\"session1\": [], \"properties\": {" +
                "\"sessionN\": 1000000000, \"sessionData\": \"{}\"}}"
            );
            GLib.assert_cmpuint (parsed.sessions.length, GLib.CompareOperator.EQ, 1);
            GLib.assert_true (
                string.joinv ("\n", parsed.warnings).contains ("only 1 session list")
            );
        });

        GLib.Test.add_func ("/cs_timer/unknown_penalty_warns", () => {
            var parsed = parse_ok (
                "{\"session1\": [[[999, 1500], \"U\", \"\", 1700000000]]}"
            );
            GLib.assert_cmpuint (parsed.sessions[0].solves.length,
                                 GLib.CompareOperator.EQ, 1);
            GLib.assert_true (parsed.sessions[0].solves[0].penalty == null);
            GLib.assert_true (
                string.joinv ("\n", parsed.warnings).contains ("unknown penalty")
            );
        });

        GLib.Test.add_func ("/cs_timer/throws_only_on_non_cs_timer", () => {
            GLib.assert_true (parse_error ("not json")
                              == CsTimerFormatError.NOT_JSON);
            GLib.assert_true (parse_error ("[]") == CsTimerFormatError.NOT_OBJECT);
            GLib.assert_true (parse_error ("{}") == CsTimerFormatError.NO_SESSIONS);
        });

        GLib.Test.add_func ("/cs_timer/writes_rows_and_properties", () => {
            Solve[] weekly = {
                export_solve (1, 12345.0, null, null, 1700000000000.0),
                export_solve (2, 9000.0, Penalty.PLUS2, "note", 1700000100500.0),
                export_solve (3, 5000.0, Penalty.DNF, null, 1700000200000.0),
            };
            ExportSession[] sessions = {
                new ExportSession ("Weekly", "333", weekly),
                new ExportSession ("4x4", "444wca", {}),
            };
            var data = root_object (format_cs_timer_data (sessions));

            var properties = member_object (data, "properties");
            GLib.assert_cmpint (member_int (properties, "sessionN"),
                                GLib.CompareOperator.EQ, 2);
            var meta = root_object (member_string (properties, "sessionData"));
            var first = member_object (meta, "1");
            GLib.assert_cmpstr (member_string (first, "name"),
                                GLib.CompareOperator.EQ, "Weekly");
            GLib.assert_cmpint (member_int (first, "rank"),
                                GLib.CompareOperator.EQ, 1);
            var opt = member_object (first, "opt");
            GLib.assert_cmpstr (member_string (opt, "scrType"),
                                GLib.CompareOperator.EQ, "333");
            var second = member_object (meta, "2");
            GLib.assert_cmpstr (member_string (second, "name"),
                                GLib.CompareOperator.EQ, "4x4");
            var second_opt = member_object (second, "opt");
            GLib.assert_cmpstr (member_string (second_opt, "scrType"),
                                GLib.CompareOperator.EQ, "444wca");

            var rows = member_array (data, "session1");
            GLib.assert_cmpuint (rows.get_length (), GLib.CompareOperator.EQ, 3);
            var row0 = rows.get_element (0).get_array ();
            var values0 = row0.get_element (0).get_array ();
            GLib.assert_cmpint ((int) values0.get_element (0).get_int (),
                                GLib.CompareOperator.EQ, 0);
            GLib.assert_cmpint ((int) values0.get_element (1).get_int (),
                                GLib.CompareOperator.EQ, 12345);
            GLib.assert_cmpstr (row0.get_element (1).get_string (),
                                GLib.CompareOperator.EQ, "R U R'");
            GLib.assert_cmpstr (row0.get_element (2).get_string (),
                                GLib.CompareOperator.EQ, "");
            GLib.assert_cmpint ((int) row0.get_element (3).get_int (),
                                GLib.CompareOperator.EQ, 1700000000);

            var row1 = rows.get_element (1).get_array ();
            var values1 = row1.get_element (0).get_array ();
            GLib.assert_cmpint ((int) values1.get_element (0).get_int (),
                                GLib.CompareOperator.EQ, 2000);
            GLib.assert_cmpint ((int) values1.get_element (1).get_int (),
                                GLib.CompareOperator.EQ, 9000);
            GLib.assert_cmpstr (row1.get_element (2).get_string (),
                                GLib.CompareOperator.EQ, "note");
            GLib.assert_cmpint ((int) row1.get_element (3).get_int (),
                                GLib.CompareOperator.EQ, 1700000100);

            GLib.assert_cmpuint (member_array (data, "session2").get_length (),
                                 GLib.CompareOperator.EQ, 0);
        });

        GLib.Test.add_func ("/cs_timer/round_trips", () => {
            Solve[] weekly = {
                export_solve (1, 12345.0, null, null, 1700000000000.0),
                export_solve (2, 9000.0, Penalty.PLUS2, "note", 1700000100500.0),
                export_solve (3, 5000.0, Penalty.DNF, null, 1700000200000.0),
            };
            ExportSession[] sessions = {
                new ExportSession ("Weekly", "333", weekly),
                new ExportSession ("4x4", "444wca", {}),
            };
            var parsed = parse_ok (format_cs_timer_data (sessions));
            GLib.assert_cmpuint (parsed.warnings.length, GLib.CompareOperator.EQ, 0);
            GLib.assert_cmpuint (parsed.sessions.length, GLib.CompareOperator.EQ, 2);
            GLib.assert_cmpstr (parsed.sessions[0].name, GLib.CompareOperator.EQ,
                                "Weekly");
            GLib.assert_cmpstr (parsed.sessions[0].scramble_type,
                                GLib.CompareOperator.EQ, "333");

            var solves = parsed.sessions[0].solves;
            GLib.assert_cmpuint (solves.length, GLib.CompareOperator.EQ, 3);
            GLib.assert_cmpfloat (solves[0].time_ms, GLib.CompareOperator.EQ,
                                  12345.0);
            GLib.assert_cmpstr (solves[0].scramble, GLib.CompareOperator.EQ,
                                "R U R'");
            GLib.assert_true (solves[0].comment == null);
            GLib.assert_cmpfloat (solves[0].created_at_ms,
                                  GLib.CompareOperator.EQ, 1700000000000.0);
            GLib.assert_true (solves[0].penalty == null);
            GLib.assert_cmpfloat (solves[1].time_ms, GLib.CompareOperator.EQ,
                                  9000.0);
            GLib.assert_cmpstr (solves[1].comment, GLib.CompareOperator.EQ, "note");
            GLib.assert_cmpfloat (solves[1].created_at_ms,
                                  GLib.CompareOperator.EQ, 1700000100000.0);
            GLib.assert_true (solves[1].penalty == Penalty.PLUS2);
            GLib.assert_cmpfloat (solves[2].time_ms, GLib.CompareOperator.EQ,
                                  5000.0);
            GLib.assert_true (solves[2].penalty == Penalty.DNF);
        });

        GLib.Test.add_func ("/cs_timer/derives_type_from_newest_solve", () => {
            Solve[] solves = {
                export_solve (1, 1000.0, null, null, 1700000000000.0),
                export_solve (2, 1000.0, null, null, 1700000100000.0),
            };
            solves[0].scramble_type = "333";
            solves[1].scramble_type = "444m";
            ExportSession[] sessions = {
                new ExportSession ("", null, solves),
            };
            var data = root_object (format_cs_timer_data (sessions));
            var properties = member_object (data, "properties");
            var meta = root_object (member_string (properties, "sessionData"));
            var first = member_object (meta, "1");
            GLib.assert_cmpstr (member_string (first, "name"),
                                GLib.CompareOperator.EQ, "Session 1");
            var opt = member_object (first, "opt");
            GLib.assert_cmpstr (member_string (opt, "scrType"),
                                GLib.CompareOperator.EQ, "444m");
        });

        GLib.Test.add_func ("/cs_timer/ignores_unknown_export_type", () => {
            Solve[] solves = {
                export_solve (1, 1000.0, null, null, 1700000000000.0),
            };
            ExportSession[] sessions = {
                new ExportSession ("Odd", "no-such", solves),
                new ExportSession ("Empty", "no-such", {}),
            };
            var data = root_object (format_cs_timer_data (sessions));
            var properties = member_object (data, "properties");
            var meta = root_object (member_string (properties, "sessionData"));
            var first = member_object (meta, "1");
            var first_opt = member_object (first, "opt");
            GLib.assert_cmpstr (member_string (first_opt, "scrType"),
                                GLib.CompareOperator.EQ, "333");
            var second = member_object (meta, "2");
            var second_opt = member_object (second, "opt");
            GLib.assert_cmpstr (member_string (second_opt, "scrType"),
                                GLib.CompareOperator.EQ, SCRAMBLE_DEFAULT_TYPE);
        });
    }
}
