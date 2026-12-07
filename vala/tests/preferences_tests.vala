namespace PuzzleTimer.Tests {

    using PuzzleTimer.Core;

    private Json.Node? prefs_node (string text) {
        var parser = new Json.Parser ();
        try {
            parser.load_from_data (text);
        } catch (GLib.Error error) {
            return null;
        }
        return parser.get_root ();
    }

    private Preferences normalize_prefs (string text) {
        return normalize_preferences (prefs_node (text));
    }

    private void assert_prefs_equal (Preferences actual, Preferences expected) {
        GLib.assert_cmpfloat (actual.hold_threshold_ms,
                              GLib.CompareOperator.EQ,
                              expected.hold_threshold_ms);
        GLib.assert_true (actual.inspection == expected.inspection);
        GLib.assert_true (actual.inspection_sound == expected.inspection_sound);
        GLib.assert_true (actual.scramble_image == expected.scramble_image);
        GLib.assert_cmpstr (actual.pre_scramble, GLib.CompareOperator.EQ,
                            expected.pre_scramble);
        GLib.assert_true (actual.mouse_start == expected.mouse_start);
        GLib.assert_true (actual.color_scheme == expected.color_scheme);
        GLib.assert_true (actual.language == expected.language);
        GLib.assert_cmpfloat (actual.timer_scale, GLib.CompareOperator.EQ,
                              expected.timer_scale);
        GLib.assert_cmpfloat (actual.scramble_scale, GLib.CompareOperator.EQ,
                              expected.scramble_scale);
        GLib.assert_cmpfloat (actual.diagram_scale, GLib.CompareOperator.EQ,
                              expected.diagram_scale);
    }

    public static void add_preferences_tests () {
        GLib.Test.add_func ("/preferences/mouse_control_off_by_default", () => {
            GLib.assert_true (!new Preferences ().mouse_start);
        });

        GLib.Test.add_func ("/preferences/defaults_for_a_missing_file", () => {
            var defaults = new Preferences ();
            assert_prefs_equal (normalize_preferences (null), defaults);
            assert_prefs_equal (normalize_prefs ("null"), defaults);
            assert_prefs_equal (normalize_prefs ("\"settings\""), defaults);
            assert_prefs_equal (normalize_prefs ("42"), defaults);
        });

        GLib.Test.add_func ("/preferences/keeps_every_good_value", () => {
            var prefs = normalize_prefs (
                "{\"holdThresholdMs\": 550, \"inspection\": false, " +
                "\"inspectionSound\": false, \"scrambleImage\": false, " +
                "\"preScramble\": \"y\", \"mouseStart\": true, " +
                "\"colorScheme\": \"dark\", \"language\": \"zh-CN\", " +
                "\"timerScale\": 1.25, \"scrambleScale\": 0.9, " +
                "\"diagramScale\": 0.5}"
            );
            GLib.assert_cmpfloat (prefs.hold_threshold_ms,
                                  GLib.CompareOperator.EQ, 550.0);
            GLib.assert_true (!prefs.inspection);
            GLib.assert_true (!prefs.inspection_sound);
            GLib.assert_true (!prefs.scramble_image);
            GLib.assert_cmpstr (prefs.pre_scramble, GLib.CompareOperator.EQ, "y");
            GLib.assert_true (prefs.mouse_start);
            GLib.assert_true (prefs.color_scheme == ColorScheme.DARK);
            GLib.assert_true (prefs.language == Language.ZH_CN);
            GLib.assert_cmpfloat (prefs.timer_scale, GLib.CompareOperator.EQ,
                                  1.25);
            GLib.assert_cmpfloat (prefs.scramble_scale, GLib.CompareOperator.EQ,
                                  0.9);
            GLib.assert_cmpfloat (prefs.diagram_scale, GLib.CompareOperator.EQ,
                                  0.5);
        });

        GLib.Test.add_func ("/preferences/clamps_the_hold_threshold", () => {
            GLib.assert_cmpfloat (
                normalize_prefs ("{\"holdThresholdMs\": -100}").hold_threshold_ms,
                GLib.CompareOperator.EQ, MIN_HOLD_THRESHOLD_MS
            );
            GLib.assert_cmpfloat (
                normalize_prefs ("{\"holdThresholdMs\": 99999}").hold_threshold_ms,
                GLib.CompareOperator.EQ, MAX_HOLD_THRESHOLD_MS
            );
            GLib.assert_cmpfloat (
                normalize_prefs ("{\"holdThresholdMs\": 1234.4}").hold_threshold_ms,
                GLib.CompareOperator.EQ, 1234.0
            );
        });

        GLib.Test.add_func ("/preferences/keeps_and_trims_the_pre_scramble", () => {
            GLib.assert_cmpstr (new Preferences ().pre_scramble,
                                GLib.CompareOperator.EQ, "");
            GLib.assert_cmpstr (
                normalize_prefs ("{\"preScramble\": \"  z2 \"}").pre_scramble,
                GLib.CompareOperator.EQ, "z2"
            );
            GLib.assert_cmpstr (
                normalize_prefs ("{\"preScramble\": 42}").pre_scramble,
                GLib.CompareOperator.EQ, ""
            );
        });

        GLib.Test.add_func ("/preferences/falls_back_per_field", () => {
            var prefs = normalize_prefs (
                "{\"holdThresholdMs\": \"soon\", \"inspection\": \"yes\", " +
                "\"inspectionSound\": false, \"scrambleImage\": 0, " +
                "\"mouseStart\": \"yes\", \"colorScheme\": \"neon\"}"
            );
            var expected = new Preferences ();
            expected.inspection_sound = false;
            assert_prefs_equal (prefs, expected);
        });

        GLib.Test.add_func ("/preferences/defaults_language_and_rejects_unknown", () => {
            GLib.assert_true (new Preferences ().language == Language.SYSTEM);
            GLib.assert_true (normalize_prefs ("{}").language == Language.SYSTEM);
            GLib.assert_true (normalize_prefs ("{\"language\": \"zh-CN\"}").language
                              == Language.ZH_CN);
            GLib.assert_true (normalize_prefs ("{\"language\": \"en\"}").language
                              == Language.EN);
            GLib.assert_true (normalize_prefs ("{\"language\": \"fr\"}").language
                              == Language.SYSTEM);
            GLib.assert_true (normalize_prefs ("{\"language\": 42}").language
                              == Language.SYSTEM);
        });

        GLib.Test.add_func ("/preferences/unknown_colour_scheme_keeps_the_rest", () => {
            var prefs = normalize_prefs (
                "{\"colorScheme\": \"sepia\", \"inspection\": false}"
            );
            GLib.assert_true (prefs.color_scheme == ColorScheme.SYSTEM);
            GLib.assert_true (!prefs.inspection);
        });

        GLib.Test.add_func ("/preferences/clamps_each_size_scale", () => {
            GLib.assert_cmpfloat (normalize_prefs ("{\"timerScale\": 9}").timer_scale,
                                  GLib.CompareOperator.EQ, MAX_SIZE_SCALE);
            GLib.assert_cmpfloat (normalize_prefs ("{\"timerScale\": 0.1}").timer_scale,
                                  GLib.CompareOperator.EQ, MIN_SIZE_SCALE);
            GLib.assert_cmpfloat (
                normalize_prefs ("{\"scrambleScale\": 9}").scramble_scale,
                GLib.CompareOperator.EQ, MAX_SIZE_SCALE
            );
            GLib.assert_cmpfloat (
                normalize_prefs ("{\"scrambleScale\": 0.1}").scramble_scale,
                GLib.CompareOperator.EQ, MIN_SIZE_SCALE
            );
            GLib.assert_cmpfloat (
                normalize_prefs ("{\"diagramScale\": 0.1}").diagram_scale,
                GLib.CompareOperator.EQ, MIN_DIAGRAM_SCALE
            );
            GLib.assert_cmpfloat (
                normalize_prefs ("{\"diagramScale\": 9}").diagram_scale,
                GLib.CompareOperator.EQ, MAX_SIZE_SCALE
            );
        });

        GLib.Test.add_func ("/preferences/unchanged_scale_when_not_a_number", () => {
            foreach (var value in new string[] { "\"big\"", "null" }) {
                var template = "{\"timerScale\": %s, \"scrambleScale\": %s, "
                    + "\"diagramScale\": %s}";
                var prefs = normalize_prefs (
                    template.printf (value, value, value)
                );
                GLib.assert_cmpfloat (prefs.timer_scale,
                                      GLib.CompareOperator.EQ, 1.0);
                GLib.assert_cmpfloat (prefs.scramble_scale,
                                      GLib.CompareOperator.EQ, 1.0);
                GLib.assert_cmpfloat (prefs.diagram_scale,
                                      GLib.CompareOperator.EQ, 1.0);
            }
        });

        GLib.Test.add_func ("/preferences/writes_a_whole_millisecond_threshold", () => {
            var text = format_preferences (new Preferences ());
            GLib.assert_true (text.contains ("\"holdThresholdMs\":300"));
            GLib.assert_true (text.contains ("\"language\":\"system\""));
            GLib.assert_true (text.contains ("\"colorScheme\":\"system\""));

            // The three multipliers are whole at 1, and v0.3.0 wrote them as 1.
            var value = prefs_node (text);
            GLib.assert_true (value != null);
            var data = value.get_object ();
            foreach (var key in new string[] { "timerScale", "scrambleScale",
                                               "diagramScale" }) {
                var node = data.get_member (key);
                GLib.assert_true (node != null);
                GLib.assert_cmpint ((int) node.get_int (),
                                    GLib.CompareOperator.EQ, 1);
            }
        });
    }
}
