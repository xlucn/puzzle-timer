//! The user's settings — the Vala port of `src/core/preferences.rs`.
//!
//! Pure Vala: this module owns the *shape*, the defaults and the validation of
//! what comes off disk; where it is stored is the platform layer and how it is
//! shown is the UI. Everything that reads a setting reads it from the
//! `Preferences` handed back at startup or by the dialog's change callback, so
//! the values can never drift apart between the UI and the timer.
//!
//! The file on disk is hand-editable (like the session index), so every field
//! is validated individually: a bad value falls back to its default rather
//! than taking the whole file down — one wrong number must not cost the user
//! their settings.

namespace PuzzleTimer.Core {

    /// Light/dark theming: `system` follows the desktop.
    public enum ColorScheme {
        SYSTEM,
        LIGHT,
        DARK,
    }

    public string color_scheme_tag (ColorScheme scheme) {
        switch (scheme) {
        case ColorScheme.LIGHT:
            return "light";
        case ColorScheme.DARK:
            return "dark";
        default:
            return "system";
        }
    }

    public class Preferences : GLib.Object {
        /// How long the start key must be held before the timer arms — csTimer's
        /// "time of keeping space down", in milliseconds so the timer can use
        /// it directly (the dialog shows seconds).
        public double hold_threshold_ms;
        /// WCA inspection: the 15 s countdown before the solve starts.
        public bool inspection;
        /// The inspection's 8 s / 12 s acoustic cues.
        public bool inspection_sound;
        /// Show a picture of the scramble when its type has one.
        public bool scramble_image;
        /// csTimer's pre-scramble for the diagram (the module's `preScr`
        /// global): a setup the diagram is drawn from, e.g. `y`. Empty for
        /// none.
        public string pre_scramble;
        /// Whether a mouse press can start and stop the timer; touch and keys
        /// always can.
        public bool mouse_start;
        /// Light/dark theming; `system` follows the desktop.
        public ColorScheme color_scheme;
        /// UI language: `system` follows the desktop, anything else is a
        /// catalog tag resolved once at startup.
        public Language language;
        /// Multiplier on the timer readout's size (`core/layout.vala`).
        public double timer_scale;
        /// Multiplier on the scramble text: bigger text, fewer characters per
        /// line.
        public double scramble_scale;
        /// Multiplier on the scramble diagram's box.
        public double diagram_scale;

        public Preferences () {
            hold_threshold_ms = 300.0;
            inspection = true;
            inspection_sound = false;
            scramble_image = true;
            pre_scramble = "";
            mouse_start = false;
            color_scheme = ColorScheme.SYSTEM;
            language = Language.SYSTEM;
            timer_scale = 1.0;
            scramble_scale = 1.0;
            diagram_scale = 1.0;
        }
    }

    /// Bumped only when the preferences file's shape changes incompatibly.
    public const uint PREFERENCES_FILE_VERSION = 1;

    /// The range the hold threshold is clamped to, in milliseconds.
    public const double MIN_HOLD_THRESHOLD_MS = 0.0;
    public const double MAX_HOLD_THRESHOLD_MS = 2000.0;
    /// Spin-row step in the dialog, in milliseconds (0.05 s).
    public const double HOLD_THRESHOLD_STEP_MS = 50.0;

    /// The range the three size multipliers are clamped to. The lowest value
    /// keeps a slider from making anything unreadable; 1 is the layout's own
    /// size.
    public const double MIN_SIZE_SCALE = 0.75;
    public const double MAX_SIZE_SCALE = 1.5;
    /// The picture may go smaller than the text before it stops being a
    /// diagram.
    public const double MIN_DIAGRAM_SCALE = 0.5;
    /// Spin-row step for every size multiplier.
    public const double SIZE_SCALE_STEP = 0.05;

    /// A JSON number as a double, whichever numeric type the parser chose.
    private double? preference_number (Json.Node? node) {
        if (node == null) {
            return null;
        }
        var value_type = node.get_value_type ();
        if (value_type == typeof (int64)) {
            return (double) node.get_int ();
        }
        if (value_type == typeof (double)) {
            return node.get_double ();
        }
        return null;
    }

    /// A finite number from the file, or null when it is missing or unusable.
    private double? stored_number (Json.Object raw, string key) {
        var value = preference_number (raw.get_member (key));
        return value != null && value.is_finite () ? value : null;
    }

    private bool stored_flag (Json.Object raw, string key, bool fallback) {
        var node = raw.get_member (key);
        if (node == null || node.get_node_type () != Json.NodeType.VALUE
            || node.get_value_type () != typeof (bool)) {
            return fallback;
        }
        return node.get_value ().get_boolean ();
    }

    /// Coerce whatever came off disk (or out of the dialog) into usable
    /// preferences. Unknown shapes and individually bad fields fall back to
    /// their defaults — the file is hand-editable and losing everything over
    /// one bad value would be worse than ignoring it.
    public Preferences normalize_preferences (Json.Node? value) {
        var defaults = new Preferences ();
        if (value == null || value.get_node_type () != Json.NodeType.OBJECT) {
            return defaults;
        }
        var raw = value.get_object ();

        var hold = stored_number (raw, "holdThresholdMs");
        var hold_threshold_ms = hold == null
            ? defaults.hold_threshold_ms
            : Math.round (hold).clamp (MIN_HOLD_THRESHOLD_MS,
                                       MAX_HOLD_THRESHOLD_MS);

        var scheme_node = raw.get_member ("colorScheme");
        var scheme_text = scheme_node == null ? null : scheme_node.get_string ();
        var color_scheme = defaults.color_scheme;
        if (scheme_text == "light") {
            color_scheme = ColorScheme.LIGHT;
        } else if (scheme_text == "dark") {
            color_scheme = ColorScheme.DARK;
        } else if (scheme_text == "system") {
            color_scheme = ColorScheme.SYSTEM;
        }

        var pre_node = raw.get_member ("preScramble");
        var pre_text = pre_node == null ? null : pre_node.get_string ();
        var pre_scramble = pre_text == null
            ? defaults.pre_scramble
            : pre_text.strip ();

        var language_node = raw.get_member ("language");
        var language_text = language_node == null
            ? null
            : language_node.get_string ();
        var language = defaults.language;
        if (language_text != null) {
            var parsed = language_parse (language_text);
            if (parsed != null) {
                language = parsed;
            }
        }

        // Non-finite scales fall back to "unchanged"; everything else is
        // clamped, so a zero or negative hand-edit lands on the minimum rather
        // than hiding the thing it sizes.
        var timer_scale = stored_number (raw, "timerScale");
        var scramble_scale = stored_number (raw, "scrambleScale");
        var diagram_scale = stored_number (raw, "diagramScale");

        var preferences = new Preferences ();
        preferences.hold_threshold_ms = hold_threshold_ms;
        preferences.inspection = stored_flag (raw, "inspection",
                                              defaults.inspection);
        preferences.inspection_sound = stored_flag (
            raw, "inspectionSound", defaults.inspection_sound
        );
        preferences.scramble_image = stored_flag (
            raw, "scrambleImage", defaults.scramble_image
        );
        preferences.pre_scramble = pre_scramble;
        preferences.mouse_start = stored_flag (raw, "mouseStart",
                                               defaults.mouse_start);
        preferences.color_scheme = color_scheme;
        preferences.language = language;
        preferences.timer_scale = timer_scale == null
            ? 1.0
            : timer_scale.clamp (MIN_SIZE_SCALE, MAX_SIZE_SCALE);
        preferences.scramble_scale = scramble_scale == null
            ? 1.0
            : scramble_scale.clamp (MIN_SIZE_SCALE, MAX_SIZE_SCALE);
        preferences.diagram_scale = diagram_scale == null
            ? 1.0
            : diagram_scale.clamp (MIN_DIAGRAM_SCALE, MAX_SIZE_SCALE);
        return preferences;
    }

    /// A JSON number the way JavaScript's `JSON.stringify` writes it: whole
    /// numbers as integers, the rest as doubles.
    private void add_preference_number (Json.Builder builder, double value) {
        if (value.is_finite () && value == Math.floor (value)
            && Math.fabs (value) < 9007199254740992.0) {
            builder.add_int_value ((int64) value);
        } else {
            builder.add_double_value (value);
        }
    }

    /// Append the preference fields to an open JSON object, in the order the
    /// file carries them. The store adds `version` in front; keeping the list
    /// here means the dialog, the file and the tests share one order.
    public void build_preferences (Json.Builder builder,
                                   Preferences preferences) {
        builder.set_member_name ("holdThresholdMs");
        add_preference_number (builder, preferences.hold_threshold_ms);
        builder.set_member_name ("inspection");
        builder.add_boolean_value (preferences.inspection);
        builder.set_member_name ("inspectionSound");
        builder.add_boolean_value (preferences.inspection_sound);
        builder.set_member_name ("scrambleImage");
        builder.add_boolean_value (preferences.scramble_image);
        builder.set_member_name ("preScramble");
        builder.add_string_value (preferences.pre_scramble);
        builder.set_member_name ("mouseStart");
        builder.add_boolean_value (preferences.mouse_start);
        builder.set_member_name ("colorScheme");
        builder.add_string_value (color_scheme_tag (preferences.color_scheme));
        builder.set_member_name ("language");
        builder.add_string_value (language_tag (preferences.language));
        builder.set_member_name ("timerScale");
        add_preference_number (builder, preferences.timer_scale);
        builder.set_member_name ("scrambleScale");
        add_preference_number (builder, preferences.scramble_scale);
        builder.set_member_name ("diagramScale");
        add_preference_number (builder, preferences.diagram_scale);
    }

    /// Serialise preferences for `prefs.json`, whole numbers as integers so
    /// v0.3.0's `"timerScale": 1` keeps its shape.
    public string format_preferences (Preferences preferences) {
        var builder = new Json.Builder ();
        builder.begin_object ();
        build_preferences (builder, preferences);
        builder.end_object ();
        var generator = new Json.Generator ();
        generator.set_root (builder.get_root ());
        return generator.to_data (null);
    }
}
