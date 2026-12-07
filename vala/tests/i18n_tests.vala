namespace PuzzleTimer.Tests {

    using PuzzleTimer.Core;

    private GLib.HashTable<string, Param> i18n_params () {
        return new GLib.HashTable<string, Param> (GLib.str_hash, GLib.str_equal);
    }

    private string english_text (MessageKey key) {
        var message = PuzzleTimer.Locales.En.message (key);
        return message.other;
    }

    public static void add_i18n_tests () {
        GLib.Test.add_func ("/i18n/english_is_the_default_catalog", () => {
            GLib.assert_cmpstr (t0 (MessageKey.CommonCancel),
                                GLib.CompareOperator.EQ, "Cancel");

            var edit = i18n_params ();
            edit.insert ("number", Param.number (316.0));
            GLib.assert_cmpstr (t (MessageKey.ListEditTitle, edit),
                                GLib.CompareOperator.EQ, "Edit solve #316");

            var remove = i18n_params ();
            remove.insert ("name", Param.text ("Weekly"));
            GLib.assert_cmpstr (t (MessageKey.SessionDeleteTitle, remove),
                                GLib.CompareOperator.EQ, "Delete “Weekly”?");
        });

        GLib.Test.add_func ("/i18n/interpolates_named_params", () => {
            var counted = i18n_params ();
            counted.insert ("count", Param.number (4.0));
            counted.insert ("total", Param.number (7.0));
            GLib.assert_cmpstr (t (MessageKey.StatsCounted, counted),
                                GLib.CompareOperator.EQ, "4 of 7 counted");
            GLib.assert_cmpstr (t0 (MessageKey.ScrambleFailed),
                                GLib.CompareOperator.EQ,
                                "Scramble failed: {reason}");
        });

        GLib.Test.add_func ("/i18n/selects_plural_forms_from_the_count", () => {
            var one = i18n_params ();
            one.insert ("count", Param.number (1.0));
            var three = i18n_params ();
            three.insert ("count", Param.number (3.0));

            GLib.assert_cmpstr (t (MessageKey.ToastSolvesDeleted, one),
                                GLib.CompareOperator.EQ, "Solve deleted");
            GLib.assert_cmpstr (t (MessageKey.ToastSolvesDeleted, three),
                                GLib.CompareOperator.EQ, "3 solves deleted");
            GLib.assert_cmpstr (t (MessageKey.StatsSolves, one),
                                GLib.CompareOperator.EQ, "1 solve");
            GLib.assert_cmpstr (t (MessageKey.StatsSolves, three),
                                GLib.CompareOperator.EQ, "3 solves");
            // A plural key without a count is the plural form, and its
            // `{count}` placeholder stays unfilled — the caller always passes
            // one.
            GLib.assert_cmpstr (t0 (MessageKey.StatsDnf),
                                GLib.CompareOperator.EQ, "{count} DNFs");
        });

        GLib.Test.add_func ("/i18n/catalogue_names_pass_through", () => {
            GLib.assert_cmpstr (t_group ("Megaminx"), GLib.CompareOperator.EQ,
                                "Megaminx");
            GLib.assert_cmpstr (t_group ("Not a category"),
                                GLib.CompareOperator.EQ, "Not a category");
            GLib.assert_cmpstr (t_section ("Other"), GLib.CompareOperator.EQ,
                                "Other");
            GLib.assert_cmpstr (t_section ("Unknown"), GLib.CompareOperator.EQ,
                                "Unknown");
        });

        GLib.Test.add_func ("/i18n/formats_counts_with_grouping", () => {
            GLib.assert_cmpstr (format_count (1234.0), GLib.CompareOperator.EQ,
                                "1,234");
            GLib.assert_cmpstr (format_count (0.0), GLib.CompareOperator.EQ, "0");
            GLib.assert_cmpstr (format_count (1000000.0),
                                GLib.CompareOperator.EQ, "1,000,000");
            GLib.assert_cmpstr (format_count (-1234.0), GLib.CompareOperator.EQ,
                                "-1,234");
            GLib.assert_cmpstr (format_count (12.5), GLib.CompareOperator.EQ,
                                "12.5");
        });

        GLib.Test.add_func ("/i18n/every_key_has_english_text", () => {
            foreach (var key in ALL_MESSAGE_KEYS) {
                GLib.assert_true (english_text (key).strip () != "");
            }
        });

        GLib.Test.add_func ("/i18n/preference_tags_round_trip", () => {
            foreach (var language in LANGUAGES) {
                var parsed = language_parse (language_tag (language));
                GLib.assert_true (parsed != null);
                GLib.assert_true (parsed == language);
            }
            GLib.assert_true (language_parse ("zh-CN") == Language.ZH_CN);
            GLib.assert_true (language_parse ("fr-FR") == null);

            GLib.assert_true (language_gettext_locale (Language.SYSTEM) == null);
            GLib.assert_cmpstr (language_gettext_locale (Language.EN),
                                GLib.CompareOperator.EQ, "en");
            GLib.assert_cmpstr (language_gettext_locale (Language.ZH_CN),
                                GLib.CompareOperator.EQ, "zh_CN");
        });
    }
}
