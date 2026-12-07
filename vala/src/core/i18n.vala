//! The runtime catalog lookup — the Vala port of `src/core/i18n.rs`.
//!
//! `core` owns the keys and the English text: `locales/en.vala` is the msgid
//! table, and `t` looks those msgids up in an installed translator. The lookup
//! itself is a pair of delegates installed by the platform layer, so this
//! module stays pure Vala — no locale, no files, no libc — and a headless
//! `meson test` gets English without a `.mo` in sight.
//!
//! A missing translation falls back to the English msgid, so completeness is a
//! test, not a compiler error, and the `.po` header's plural rule — not a
//! hand-written match — decides which form a count takes.
//!
//! Date formatting stays out of this module: GLib's locale-aware formatter is
//! the only implementation that knows the user's month names. The platform/UI
//! layer formats dates; this module formats counts.

namespace PuzzleTimer.Core {

    /// One catalog value: plain text, or a plural pair.
    ///
    /// `one` is the English msgid for ngettext and `other` its msgid_plural; a
    /// catalog with more than two forms answers both from the same entry.
    public class Message : GLib.Object {
        public bool is_plural;
        public string? one;
        public string other;

        private Message () {
            other = "";
        }

        public static Message text (string value) {
            var message = new Message ();
            message.other = value;
            return message;
        }

        public static Message plural (string? one, string other) {
            var message = new Message ();
            message.is_plural = true;
            message.one = one;
            message.other = other;
            return message;
        }
    }

    /// Every key the catalogs must provide.
    public enum MessageKey {
        AppName,
        AppAboutComments,
        AppAboutBuiltWith,
        CommonCancel,
        CommonCreate,
        CommonDelete,
        CommonRename,
        CommonSave,
        CommonUndo,
        MenuMain,
        MenuStatistics,
        MenuFullscreen,
        MenuExitFullscreen,
        MenuPreferences,
        MenuShortcuts,
        MenuQuit,
        MenuCancelInspection,
        MenuShowList,
        MenuAbout,
        MenuImportData,
        MenuExportData,
        TimerHintIdle,
        TimerHintHolding,
        TimerHintReady,
        TimerHintInspectionReady,
        TimerHintInspecting,
        TimerHintRunning,
        ScrambleGenerating,
        ScrambleDiagram,
        ScrambleClickToExpand,
        ScrambleNew,
        ScrambleCopy,
        ScrambleCopied,
        ScrambleImage,
        ScrambleType,
        ScrambleChooseType,
        ScrambleOptions,
        ScrambleCategory,
        ScrambleSlow,
        ScrambleSlowHint,
        ScrambleFast,
        ScrambleMoves,
        ScrambleScrambles,
        ScrambleCubes,
        ScrambleFailed,
        TransferImportTitle,
        TransferImportAccept,
        TransferExportTitle,
        TransferFilter,
        TransferExportAccept,
        TransferImportSessions,
        TransferImportSolves,
        TransferImportDone,
        TransferImportWarnings,
        TransferImportFailed,
        TransferExportDone,
        TransferExportFailed,
        PrefsTitle,
        PrefsTimerTitle,
        PrefsTimerGroup,
        PrefsInspection,
        PrefsInspectionSubtitle,
        PrefsCues,
        PrefsCuesSubtitle,
        PrefsHold,
        PrefsHoldSubtitle,
        PrefsMouse,
        PrefsMouseSubtitle,
        PrefsAppearanceTitle,
        PrefsSchemeGroup,
        PrefsTheme,
        PrefsThemeSystem,
        PrefsThemeLight,
        PrefsThemeDark,
        PrefsSizesGroup,
        PrefsSizesDescription,
        PrefsSizeTimer,
        PrefsSizeTimerSubtitle,
        PrefsSizeScramble,
        PrefsSizeScrambleSubtitle,
        PrefsSizeDiagram,
        PrefsSizeDiagramSubtitle,
        PrefsPageScramble,
        PrefsPreScrambleGroup,
        PrefsPreScrambleDescription,
        PrefsPreScrambleRow,
        PrefsImageGroup,
        PrefsImageDescription,
        PrefsImageRow,
        PrefsLanguageGroup,
        PrefsLanguageRow,
        PrefsLanguageSystem,
        PrefsLanguageEnglish,
        PrefsLanguageChinese,
        PrefsLanguageRestart,
        SessionTooltip,
        SessionNewTooltip,
        SessionNew,
        SessionNewDescription,
        SessionName,
        SessionRename,
        SessionDeleteTitle,
        SessionDeleteEmpty,
        SessionDeleteBody,
        SessionRenameMenu,
        SessionDeleteMenu,
        SessionErrorName,
        SessionErrorLong,
        SessionErrorTaken,
        SessionManagerTitle,
        SessionManagerTooltip,
        SessionManagerCurrent,
        SessionManagerRename,
        SessionManagerDelete,
        SessionManagerReorder,
        ListTime,
        ListScramble,
        ListDate,
        ListEmptyTitle,
        ListEmptyBody,
        ListEditTooltip,
        ListEdit,
        ListDeleteTooltip,
        ListCopyScramble,
        ListCopyDate,
        ListPenalty,
        ListPenaltyOk,
        ListPenaltyPlus2,
        ListPenaltyDnf,
        ListComment,
        ListEditTitle,
        ListSelected,
        StatsTitle,
        StatsSingle,
        StatsMo3,
        StatsAo5,
        StatsAo12,
        StatsAny,
        StatsCurrent,
        StatsBest,
        StatsTarget,
        StatsEmpty,
        StatsMean,
        StatsSolves,
        StatsCounted,
        StatsDnf,
        StatsAo50,
        StatsAo100,
        StatsAo1000,
        StatsSpread,
        StatsWorst,
        StatsRange,
        StatsSigma,
        StatsTotalTime,
        StatsTabSummary,
        StatsTabCharts,
        StatsRecordsGroup,
        StatsRecordsDescription,
        StatsRecordsNone,
        StatsRecordsCurrent,
        StatsRecordsSetDate,
        StatsRecordsSetSolve,
        StatsRecordsHeldDays,
        StatsRecordsHeldSameDay,
        StatsRecordsOlder,
        StatsRecordsHeldSolves,
        StatsActivityTotalSolves,
        StatsActivityToday,
        StatsActivityLast7,
        StatsActivityLast30,
        StatsActivityActiveCount,
        StatsActivityCurrentStreak,
        StatsActivityLongestStreak,
        StatsActivityDays,
        StatsActivityActiveDays,
        StatsActivityPerDay,
        StatsActivityBestDay,
        StatsActivityUndated,
        StatsChartsDistribution,
        StatsChartsTrend,
        StatsActivityOverview,
        StatsActivityRecent,
        StatsActivityLess,
        StatsActivityMore,
        StatsActivityNoSolves,
        ShortcutsTitle,
        ShortcutsGroupTimer,
        ShortcutsGroupScramble,
        ShortcutsGroupList,
        ShortcutsGroupSessions,
        ShortcutsGroupGeneral,
        ShortcutsGroupData,
        ShortcutsStartStop,
        ShortcutsCancelInspection,
        ShortcutsCopyScramble,
        ShortcutsSidebar,
        ShortcutsHideDrawer,
        ShortcutsDeleteSolves,
        ShortcutsClearPenalty,
        ShortcutsPlus2,
        ShortcutsDnf,
        ShortcutsEditSolve,
        ShortcutsSessionMenu,
        ShortcutsSessionManager,
        ShortcutsNewSession,
        ShortcutsRenameSession,
        ShortcutsDeleteSession,
        ShortcutsStatistics,
        ShortcutsKeyboard,
        ShortcutsPreferences,
        ShortcutsFullscreen,
        ShortcutsQuit,
        ShortcutsImportData,
        ShortcutsExportData,
        ToastSolvesDeleted,
        ToastSessionFileUnreadable,
        ToastSessionListUnreadable,
        ToastSettingsUnreadable,
    }

    /// Every key, in declaration order: what the template generator and the
    /// catalog tests walk.
    public const MessageKey[] ALL_MESSAGE_KEYS = {
            MessageKey.AppName,
            MessageKey.AppAboutComments,
            MessageKey.AppAboutBuiltWith,
            MessageKey.CommonCancel,
            MessageKey.CommonCreate,
            MessageKey.CommonDelete,
            MessageKey.CommonRename,
            MessageKey.CommonSave,
            MessageKey.CommonUndo,
            MessageKey.MenuMain,
            MessageKey.MenuStatistics,
            MessageKey.MenuFullscreen,
            MessageKey.MenuExitFullscreen,
            MessageKey.MenuPreferences,
            MessageKey.MenuShortcuts,
            MessageKey.MenuQuit,
            MessageKey.MenuCancelInspection,
            MessageKey.MenuShowList,
            MessageKey.MenuAbout,
            MessageKey.MenuImportData,
            MessageKey.MenuExportData,
            MessageKey.TimerHintIdle,
            MessageKey.TimerHintHolding,
            MessageKey.TimerHintReady,
            MessageKey.TimerHintInspectionReady,
            MessageKey.TimerHintInspecting,
            MessageKey.TimerHintRunning,
            MessageKey.ScrambleGenerating,
            MessageKey.ScrambleDiagram,
            MessageKey.ScrambleClickToExpand,
            MessageKey.ScrambleNew,
            MessageKey.ScrambleCopy,
            MessageKey.ScrambleCopied,
            MessageKey.ScrambleImage,
            MessageKey.ScrambleType,
            MessageKey.ScrambleChooseType,
            MessageKey.ScrambleOptions,
            MessageKey.ScrambleCategory,
            MessageKey.ScrambleSlow,
            MessageKey.ScrambleSlowHint,
            MessageKey.ScrambleFast,
            MessageKey.ScrambleMoves,
            MessageKey.ScrambleScrambles,
            MessageKey.ScrambleCubes,
            MessageKey.ScrambleFailed,
            MessageKey.TransferImportTitle,
            MessageKey.TransferImportAccept,
            MessageKey.TransferExportTitle,
            MessageKey.TransferFilter,
            MessageKey.TransferExportAccept,
            MessageKey.TransferImportSessions,
            MessageKey.TransferImportSolves,
            MessageKey.TransferImportDone,
            MessageKey.TransferImportWarnings,
            MessageKey.TransferImportFailed,
            MessageKey.TransferExportDone,
            MessageKey.TransferExportFailed,
            MessageKey.PrefsTitle,
            MessageKey.PrefsTimerTitle,
            MessageKey.PrefsTimerGroup,
            MessageKey.PrefsInspection,
            MessageKey.PrefsInspectionSubtitle,
            MessageKey.PrefsCues,
            MessageKey.PrefsCuesSubtitle,
            MessageKey.PrefsHold,
            MessageKey.PrefsHoldSubtitle,
            MessageKey.PrefsMouse,
            MessageKey.PrefsMouseSubtitle,
            MessageKey.PrefsAppearanceTitle,
            MessageKey.PrefsSchemeGroup,
            MessageKey.PrefsTheme,
            MessageKey.PrefsThemeSystem,
            MessageKey.PrefsThemeLight,
            MessageKey.PrefsThemeDark,
            MessageKey.PrefsSizesGroup,
            MessageKey.PrefsSizesDescription,
            MessageKey.PrefsSizeTimer,
            MessageKey.PrefsSizeTimerSubtitle,
            MessageKey.PrefsSizeScramble,
            MessageKey.PrefsSizeScrambleSubtitle,
            MessageKey.PrefsSizeDiagram,
            MessageKey.PrefsSizeDiagramSubtitle,
            MessageKey.PrefsPageScramble,
            MessageKey.PrefsPreScrambleGroup,
            MessageKey.PrefsPreScrambleDescription,
            MessageKey.PrefsPreScrambleRow,
            MessageKey.PrefsImageGroup,
            MessageKey.PrefsImageDescription,
            MessageKey.PrefsImageRow,
            MessageKey.PrefsLanguageGroup,
            MessageKey.PrefsLanguageRow,
            MessageKey.PrefsLanguageSystem,
            MessageKey.PrefsLanguageEnglish,
            MessageKey.PrefsLanguageChinese,
            MessageKey.PrefsLanguageRestart,
            MessageKey.SessionTooltip,
            MessageKey.SessionNewTooltip,
            MessageKey.SessionNew,
            MessageKey.SessionNewDescription,
            MessageKey.SessionName,
            MessageKey.SessionRename,
            MessageKey.SessionDeleteTitle,
            MessageKey.SessionDeleteEmpty,
            MessageKey.SessionDeleteBody,
            MessageKey.SessionRenameMenu,
            MessageKey.SessionDeleteMenu,
            MessageKey.SessionErrorName,
            MessageKey.SessionErrorLong,
            MessageKey.SessionErrorTaken,
            MessageKey.SessionManagerTitle,
            MessageKey.SessionManagerTooltip,
            MessageKey.SessionManagerCurrent,
            MessageKey.SessionManagerRename,
            MessageKey.SessionManagerDelete,
            MessageKey.SessionManagerReorder,
            MessageKey.ListTime,
            MessageKey.ListScramble,
            MessageKey.ListDate,
            MessageKey.ListEmptyTitle,
            MessageKey.ListEmptyBody,
            MessageKey.ListEditTooltip,
            MessageKey.ListEdit,
            MessageKey.ListDeleteTooltip,
            MessageKey.ListCopyScramble,
            MessageKey.ListCopyDate,
            MessageKey.ListPenalty,
            MessageKey.ListPenaltyOk,
            MessageKey.ListPenaltyPlus2,
            MessageKey.ListPenaltyDnf,
            MessageKey.ListComment,
            MessageKey.ListEditTitle,
            MessageKey.ListSelected,
            MessageKey.StatsTitle,
            MessageKey.StatsSingle,
            MessageKey.StatsMo3,
            MessageKey.StatsAo5,
            MessageKey.StatsAo12,
            MessageKey.StatsAny,
            MessageKey.StatsCurrent,
            MessageKey.StatsBest,
            MessageKey.StatsTarget,
            MessageKey.StatsEmpty,
            MessageKey.StatsMean,
            MessageKey.StatsSolves,
            MessageKey.StatsCounted,
            MessageKey.StatsDnf,
            MessageKey.StatsAo50,
            MessageKey.StatsAo100,
            MessageKey.StatsAo1000,
            MessageKey.StatsSpread,
            MessageKey.StatsWorst,
            MessageKey.StatsRange,
            MessageKey.StatsSigma,
            MessageKey.StatsTotalTime,
            MessageKey.StatsTabSummary,
            MessageKey.StatsTabCharts,
            MessageKey.StatsRecordsGroup,
            MessageKey.StatsRecordsDescription,
            MessageKey.StatsRecordsNone,
            MessageKey.StatsRecordsCurrent,
            MessageKey.StatsRecordsSetDate,
            MessageKey.StatsRecordsSetSolve,
            MessageKey.StatsRecordsHeldDays,
            MessageKey.StatsRecordsHeldSameDay,
            MessageKey.StatsRecordsOlder,
            MessageKey.StatsRecordsHeldSolves,
            MessageKey.StatsActivityTotalSolves,
            MessageKey.StatsActivityToday,
            MessageKey.StatsActivityLast7,
            MessageKey.StatsActivityLast30,
            MessageKey.StatsActivityActiveCount,
            MessageKey.StatsActivityCurrentStreak,
            MessageKey.StatsActivityLongestStreak,
            MessageKey.StatsActivityDays,
            MessageKey.StatsActivityActiveDays,
            MessageKey.StatsActivityPerDay,
            MessageKey.StatsActivityBestDay,
            MessageKey.StatsActivityUndated,
            MessageKey.StatsChartsDistribution,
            MessageKey.StatsChartsTrend,
            MessageKey.StatsActivityOverview,
            MessageKey.StatsActivityRecent,
            MessageKey.StatsActivityLess,
            MessageKey.StatsActivityMore,
            MessageKey.StatsActivityNoSolves,
            MessageKey.ShortcutsTitle,
            MessageKey.ShortcutsGroupTimer,
            MessageKey.ShortcutsGroupScramble,
            MessageKey.ShortcutsGroupList,
            MessageKey.ShortcutsGroupSessions,
            MessageKey.ShortcutsGroupGeneral,
            MessageKey.ShortcutsGroupData,
            MessageKey.ShortcutsStartStop,
            MessageKey.ShortcutsCancelInspection,
            MessageKey.ShortcutsCopyScramble,
            MessageKey.ShortcutsSidebar,
            MessageKey.ShortcutsHideDrawer,
            MessageKey.ShortcutsDeleteSolves,
            MessageKey.ShortcutsClearPenalty,
            MessageKey.ShortcutsPlus2,
            MessageKey.ShortcutsDnf,
            MessageKey.ShortcutsEditSolve,
            MessageKey.ShortcutsSessionMenu,
            MessageKey.ShortcutsSessionManager,
            MessageKey.ShortcutsNewSession,
            MessageKey.ShortcutsRenameSession,
            MessageKey.ShortcutsDeleteSession,
            MessageKey.ShortcutsStatistics,
            MessageKey.ShortcutsKeyboard,
            MessageKey.ShortcutsPreferences,
            MessageKey.ShortcutsFullscreen,
            MessageKey.ShortcutsQuit,
            MessageKey.ShortcutsImportData,
            MessageKey.ShortcutsExportData,
            MessageKey.ToastSolvesDeleted,
            MessageKey.ToastSessionFileUnreadable,
            MessageKey.ToastSessionListUnreadable,
            MessageKey.ToastSettingsUnreadable,
    };

    /// The `language` preference: `system` follows the environment, which is
    /// also what a fresh install starts on.
    public enum Language {
        SYSTEM,
        EN,
        ZH_CN,
    }

    /// Every value selectable in Preferences / hand-editable in `prefs.json`.
    public const Language[] LANGUAGES = {
        Language.SYSTEM, Language.EN, Language.ZH_CN,
    };

    public string language_tag (Language language) {
        switch (language) {
        case Language.SYSTEM:
            return "system";
        case Language.EN:
            return "en";
        default:
            return "zh-CN";
        }
    }

    /// The preference value for a tag, or null when it is not one we carry.
    public Language? language_parse (string tag) {
        foreach (var language in LANGUAGES) {
            if (language_tag (language) == tag) {
                return language;
            }
        }
        return null;
    }

    /// The gettext locale this preference asks for, or null for `system`, which
    /// leaves `LANGUAGE` to the session and its desktop settings.
    public string? language_gettext_locale (Language language) {
        switch (language) {
        case Language.SYSTEM:
            return null;
        case Language.EN:
            return "en";
        default:
            return "zh_CN";
        }
    }

    /// A catalog lookup: the English msgid in, the user's language out.
    public delegate string TextLookup (string msgid);
    public delegate string PluralLookup (string one, string other,
                                         uint64 count);

    public class Translator : GLib.Object {
        public TextLookup text_lookup;
        public PluralLookup plural_lookup;

        public Translator (TextLookup text_lookup, PluralLookup plural_lookup) {
            this.text_lookup = text_lookup;
            this.plural_lookup = plural_lookup;
        }
    }

    private Translator? installed_translator = null;

    /// Install the catalog. Called once by the platform layer; until then — and
    /// in tests — the English msgid is the answer, which is also gettext's own
    /// fallback.
    public void install_translator (Translator translator) {
        if (installed_translator == null) {
            installed_translator = translator;
        }
    }

    private string translate_text (string msgid) {
        if (installed_translator == null) {
            return msgid;
        }
        return installed_translator.text_lookup (msgid);
    }

    private string translate_plural (string one, string other, uint64 count) {
        if (installed_translator == null) {
            return count == 1 ? one : other;
        }
        return installed_translator.plural_lookup (one, other, count);
    }

    /// A value substituted into a `{name}` placeholder.
    public class Param : GLib.Object {
        public string? text_value;
        public double? number_value;

        private Param () {
        }

        public static Param text (string value) {
            var param = new Param ();
            param.text_value = value;
            return param;
        }

        public static Param number (double value) {
            var param = new Param ();
            param.number_value = value;
            return param;
        }
    }

    private string number_text (double value) {
        if (value.is_finite () && value == Math.floor (value)
            && Math.fabs (value) < 9007199254740992.0) {
            return "%.0f".printf (value);
        }
        return "%g".printf (value);
    }

    /// Format a count with the catalog's digit grouping.
    public string format_count (double value) {
        var negative = value < 0.0;
        var text = number_text (Math.fabs (value));
        var dot = text.index_of (".");
        var whole = dot < 0 ? text : text.substring (0, dot);
        var fraction = dot < 0 ? null : text.substring (dot + 1);
        var grouped = new GLib.StringBuilder ();
        for (int i = 0; i < whole.length; i++) {
            if (i > 0 && (whole.length - i) % 3 == 0) {
                grouped.append_c (',');
            }
            grouped.append_c (whole[i]);
        }
        if (fraction != null) {
            grouped.append_c ('.');
            grouped.append (fraction);
        }
        return negative ? "-" + grouped.str : grouped.str;
    }

    private string interpolate (string text,
                                GLib.HashTable<string, Param>? params) {
        var result = new GLib.StringBuilder ();
        int start = 0;
        while (true) {
            var open = text.index_of ("{", start);
            if (open < 0) {
                result.append (text.substring (start));
                break;
            }
            result.append (text.substring (start, open - start));
            var close = text.index_of ("}", open + 1);
            if (close < 0) {
                result.append (text.substring (open));
                break;
            }
            var name = text.substring (open + 1, close - open - 1);
            var param = params == null ? null : params.lookup (name);
            if (param == null) {
                result.append_c ('{');
                result.append (name);
                result.append_c ('}');
            } else if (param.text_value != null) {
                result.append (param.text_value);
            } else if (param.number_value != null) {
                result.append (format_count (param.number_value));
            }
            start = close + 1;
        }
        return result.str;
    }

    /// Translate one key. A plural value asks the catalog which form the
    /// `count` param selects; a key the catalog does not carry stays English,
    /// so a stale catalog can never blank a control.
    public string t (MessageKey key, GLib.HashTable<string, Param>? params = null) {
        var message = PuzzleTimer.Locales.En.message (key);
        double count = 0.0;
        if (params != null && params.contains ("count")) {
            var param = params.lookup ("count");
            if (param.number_value != null) {
                count = param.number_value;
            }
        }
        string text;
        if (!message.is_plural) {
            text = translate_text (message.other);
        } else if (message.one != null) {
            var safe_count = count < 0.0 ? 0 : (uint64) count;
            text = translate_plural (message.one, message.other, safe_count);
        } else {
            text = translate_text (message.other);
        }
        return interpolate (text, params);
    }

    /// `t` without placeholders.
    public string t0 (MessageKey key) {
        return t (key, null);
    }

    /// A scramble category by the catalogue's own name. The catalogue keeps its
    /// English names (they are stable identifiers, not display text); the
    /// picker and the header show the translated form, and an unknown name
    /// passes through, which is gettext's own answer for a msgid it does not
    /// carry.
    public string t_group (string name) {
        return translate_text (name);
    }

    /// A picker section title (`WCA`, `Other`, …); unknown names pass through.
    public string t_section (string name) {
        return translate_text (name);
    }
}
