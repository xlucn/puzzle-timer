namespace PuzzleTimer.Tests {

    using PuzzleTimer.Platform;

    private Json.Node sample_document () {
        var builder = new Json.Builder ();
        builder.begin_object ();
        builder.set_member_name ("a");
        builder.add_int_value (1);
        builder.set_member_name ("s");
        builder.add_string_value ("x\"y\nz");
        builder.set_member_name ("emptyArray");
        builder.begin_array ();
        builder.end_array ();
        builder.set_member_name ("emptyObject");
        builder.begin_object ();
        builder.end_object ();
        builder.set_member_name ("fraction");
        builder.add_double_value (0.1);
        builder.set_member_name ("whole");
        builder.add_int_value (1000);
        builder.set_member_name ("nothing");
        builder.add_null_value ();
        builder.set_member_name ("nested");
        builder.begin_array ();
        builder.begin_object ();
        builder.set_member_name ("deep");
        builder.add_boolean_value (true);
        builder.end_object ();
        builder.end_array ();
        builder.end_object ();
        return builder.get_root ();
    }

    public static void add_json_document_tests () {
        GLib.Test.add_func ("/platform/json_document/serde_pretty_layout", () => {
            var text = pretty_document (sample_document ());
            GLib.assert_cmpstr (text, GLib.CompareOperator.EQ,
                "{\n" +
                "  \"a\": 1,\n" +
                "  \"s\": \"x\\\"y\\nz\",\n" +
                "  \"emptyArray\": [],\n" +
                "  \"emptyObject\": {},\n" +
                "  \"fraction\": 0.1,\n" +
                "  \"whole\": 1000,\n" +
                "  \"nothing\": null,\n" +
                "  \"nested\": [\n" +
                "    {\n" +
                "      \"deep\": true\n" +
                "    }\n" +
                "  ]\n" +
                "}\n");
        });

        GLib.Test.add_func ("/platform/json_document/shortest_round_trip_numbers", () => {
            GLib.assert_cmpstr (format_double (1216.402), GLib.CompareOperator.EQ,
                                "1216.402");
            GLib.assert_cmpstr (format_double (1e300), GLib.CompareOperator.EQ,
                                "1e+300");
            GLib.assert_cmpstr (format_double (1e-7), GLib.CompareOperator.EQ,
                                "1e-7");
            GLib.assert_cmpstr (format_double (0.75), GLib.CompareOperator.EQ,
                                "0.75");
        });

        GLib.Test.add_func ("/platform/json_document/escapes_control_characters", () => {
            var builder = new Json.Builder ();
            builder.begin_array ();
            builder.add_string_value ("\t\b\f\r\u0001");
            builder.end_array ();
            var text = pretty_document (builder.get_root ());
            GLib.assert_true (text.contains ("\\t\\b\\f\\r\\u0001"));
        });

        GLib.Test.add_func ("/platform/json_document/quotes_one_string_like_serde_json", () => {
            // The sweep's parity dump is hashed as text, so the escaping has to
            // match serde_json exactly, not just parse back.
            GLib.assert_cmpstr (json_quote ("a\"b\\c\nd\te\u0001"),
                                GLib.CompareOperator.EQ,
                                "\"a\\\"b\\\\c\\nd\\te\\u0001\"");
            GLib.assert_cmpstr (json_quote ("R U R' U'"),
                                GLib.CompareOperator.EQ,
                                "\"R U R' U'\"");
        });
    }
}
