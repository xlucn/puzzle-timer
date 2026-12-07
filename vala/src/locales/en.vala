//! English catalog: the source of truth for every user-visible string — the
//! Vala port of `src/locales/en.rs`.
//!
//! A value is either plain text or a plural (`one`/`other`) whose form comes
//! from the caller's `count` param (`core/i18n.vala`). Placeholders are
//! `{name}` and are filled by `t(key, params)`.
//!
//! This table is also the gettext msgid table; two keys with the same English
//! therefore share one translation — gettext identifies a message by its text,
//! not by our key.
//!
//! Everything here is written for the user; timestamps stay numeric and are
//! built in `core/time.vala`, not translated. The 206 scramble type names stay
//! English on purpose; the 44 category names are msgids too, translated in the
//! same catalogs.

namespace PuzzleTimer.Locales.En {

    using PuzzleTimer.Core;

    /// The English value for `key`.
    public Message message (MessageKey key) {
        switch (key) {
            case MessageKey.AppName:
                return Message.text ("Puzzle Timer");
            case MessageKey.AppAboutComments:
                return Message.text ("A native GTK4 speedcubing timer, inspired by csTimer by Shuang Chen.\nScrambles are provided by the cstimer_module package, part of the csTimer project (GPL-3.0).\nWritten with the assistance of AI/LLM tools.");
            case MessageKey.AppAboutBuiltWith:
                return Message.text ("Built with");
            case MessageKey.CommonCancel:
                return Message.text ("Cancel");
            case MessageKey.CommonCreate:
                return Message.text ("Create");
            case MessageKey.CommonDelete:
                return Message.text ("Delete");
            case MessageKey.CommonRename:
                return Message.text ("Rename");
            case MessageKey.CommonSave:
                return Message.text ("Save");
            case MessageKey.CommonUndo:
                return Message.text ("Undo");
            case MessageKey.MenuMain:
                return Message.text ("Main menu");
            case MessageKey.MenuStatistics:
                return Message.text ("Statistics");
            case MessageKey.MenuFullscreen:
                return Message.text ("Fullscreen");
            case MessageKey.MenuExitFullscreen:
                return Message.text ("Exit Fullscreen");
            case MessageKey.MenuPreferences:
                return Message.text ("Preferences");
            case MessageKey.MenuShortcuts:
                return Message.text ("Keyboard Shortcuts");
            case MessageKey.MenuQuit:
                return Message.text ("Quit");
            case MessageKey.MenuCancelInspection:
                return Message.text ("Cancel the inspection (Esc)");
            case MessageKey.MenuShowList:
                return Message.text ("Show solve list");
            case MessageKey.MenuAbout:
                return Message.text ("About {name}");
            case MessageKey.MenuImportData:
                return Message.text ("Import from csTimer…");
            case MessageKey.MenuExportData:
                return Message.text ("Export to csTimer…");
            case MessageKey.TimerHintIdle:
                return Message.text ("Hold Space or touch to start");
            case MessageKey.TimerHintHolding:
                return Message.text ("Keep holding…");
            case MessageKey.TimerHintReady:
                return Message.text ("Release to start");
            case MessageKey.TimerHintInspectionReady:
                return Message.text ("Release to inspect");
            case MessageKey.TimerHintInspecting:
                return Message.text ("Inspection — Space starts, Esc cancels");
            case MessageKey.TimerHintRunning:
                return Message.text ("Press any key or tap to stop");
            case MessageKey.ScrambleGenerating:
                return Message.text ("Generating scramble…");
            case MessageKey.ScrambleDiagram:
                return Message.text ("Scramble diagram");
            case MessageKey.ScrambleClickToExpand:
                return Message.text ("Scroll to show. Click or tap to expand");
            case MessageKey.ScrambleNew:
                return Message.text ("New scramble");
            case MessageKey.ScrambleCopy:
                return Message.text ("Copy the scramble (Ctrl+C)");
            case MessageKey.ScrambleCopied:
                return Message.text ("Scramble copied");
            case MessageKey.ScrambleImage:
                return Message.text ("Show the scramble image");
            case MessageKey.ScrambleType:
                return Message.text ("Scramble type");
            case MessageKey.ScrambleChooseType:
                return Message.text ("Choose the scramble type");
            case MessageKey.ScrambleOptions:
                return Message.text ("Scramble options");
            case MessageKey.ScrambleCategory:
                return Message.text ("Category");
            case MessageKey.ScrambleSlow:
                return Message.text ("(slow)");
            case MessageKey.ScrambleSlowHint:
                return Message.text ("The first scramble of this type can take a few seconds");
            case MessageKey.ScrambleFast:
                return Message.text ("Fast scramble");
            case MessageKey.ScrambleMoves:
                return Message.text ("Moves");
            case MessageKey.ScrambleScrambles:
                return Message.text ("Number of scrambles");
            case MessageKey.ScrambleCubes:
                return Message.text ("Number of cubes");
            case MessageKey.ScrambleFailed:
                return Message.text ("Scramble failed: {reason}");
            case MessageKey.TransferImportTitle:
                return Message.text ("Import from csTimer");
            case MessageKey.TransferImportAccept:
                return Message.text ("Import");
            case MessageKey.TransferExportTitle:
                return Message.text ("Export to csTimer");
            case MessageKey.TransferFilter:
                return Message.text ("csTimer data");
            case MessageKey.TransferExportAccept:
                return Message.text ("Export");
            case MessageKey.TransferImportSessions:
                return Message.plural ("{count} session", "{count} sessions");
            case MessageKey.TransferImportSolves:
                return Message.plural ("{count} solve", "{count} solves");
            case MessageKey.TransferImportDone:
                return Message.text ("Imported {sessions}, {solves}.");
            case MessageKey.TransferImportWarnings:
                return Message.plural ("{count} warning — see the log", "{count} warnings — see the log");
            case MessageKey.TransferImportFailed:
                return Message.text ("Import failed");
            case MessageKey.TransferExportDone:
                return Message.text ("Exported to {name}");
            case MessageKey.TransferExportFailed:
                return Message.text ("Export failed");
            case MessageKey.PrefsTitle:
                return Message.text ("Preferences");
            case MessageKey.PrefsTimerTitle:
                return Message.text ("Timer");
            case MessageKey.PrefsTimerGroup:
                return Message.text ("Starting a solve");
            case MessageKey.PrefsInspection:
                return Message.text ("WCA inspection");
            case MessageKey.PrefsInspectionSubtitle:
                return Message.text ("Show a 15-second count down before the solve starts");
            case MessageKey.PrefsCues:
                return Message.text ("Inspection sound cues");
            case MessageKey.PrefsCuesSubtitle:
                return Message.text ("If enabled, first beep at 8 s, second at 12 s");
            case MessageKey.PrefsHold:
                return Message.text ("Hold time");
            case MessageKey.PrefsHoldSubtitle:
                return Message.text ("How long Space must be held to start the timer");
            case MessageKey.PrefsMouse:
                return Message.text ("Mouse control");
            case MessageKey.PrefsMouseSubtitle:
                return Message.text ("Control the timer with the mouse");
            case MessageKey.PrefsAppearanceTitle:
                return Message.text ("Appearance");
            case MessageKey.PrefsSchemeGroup:
                return Message.text ("Colour scheme");
            case MessageKey.PrefsTheme:
                return Message.text ("Theme");
            case MessageKey.PrefsThemeSystem:
                return Message.text ("Follow system");
            case MessageKey.PrefsThemeLight:
                return Message.text ("Light");
            case MessageKey.PrefsThemeDark:
                return Message.text ("Dark");
            case MessageKey.PrefsSizesGroup:
                return Message.text ("Sizes");
            case MessageKey.PrefsSizesDescription:
                return Message.text ("Scale the timer, the scramble text and the image.");
            case MessageKey.PrefsSizeTimer:
                return Message.text ("Timer");
            case MessageKey.PrefsSizeTimerSubtitle:
                return Message.text ("Size of the timer digits");
            case MessageKey.PrefsSizeScramble:
                return Message.text ("Scramble text");
            case MessageKey.PrefsSizeScrambleSubtitle:
                return Message.text ("Size of the scramble above the timer");
            case MessageKey.PrefsSizeDiagram:
                return Message.text ("Scramble image");
            case MessageKey.PrefsSizeDiagramSubtitle:
                return Message.text ("Size of the scramble picture");
            case MessageKey.PrefsPageScramble:
                return Message.text ("Scramble");
            case MessageKey.PrefsPreScrambleGroup:
                return Message.text ("Pre-scramble");
            case MessageKey.PrefsPreScrambleDescription:
                return Message.text ("Moves applied to the scramble diagram, e.g. y or z2.");
            case MessageKey.PrefsPreScrambleRow:
                return Message.text ("Moves");
            case MessageKey.PrefsImageGroup:
                return Message.text ("Image");
            case MessageKey.PrefsImageDescription:
                return Message.text ("Show the picture of the scramble.");
            case MessageKey.PrefsImageRow:
                return Message.text ("Show the scramble image");
            case MessageKey.PrefsLanguageGroup:
                return Message.text ("Language");
            case MessageKey.PrefsLanguageRow:
                return Message.text ("Language");
            case MessageKey.PrefsLanguageSystem:
                return Message.text ("Follow system");
            case MessageKey.PrefsLanguageEnglish:
                return Message.text ("English");
            case MessageKey.PrefsLanguageChinese:
                return Message.text ("中文");
            case MessageKey.PrefsLanguageRestart:
                return Message.text ("Restart to apply the language");
            case MessageKey.SessionTooltip:
                return Message.text ("Session");
            case MessageKey.SessionNewTooltip:
                return Message.text ("New session (Ctrl+N)");
            case MessageKey.SessionNew:
                return Message.text ("New session");
            case MessageKey.SessionNewDescription:
                return Message.text ("Each session keeps its own list of solves.");
            case MessageKey.SessionName:
                return Message.text ("Session name");
            case MessageKey.SessionRename:
                return Message.text ("Rename session");
            case MessageKey.SessionDeleteTitle:
                return Message.text ("Delete “{name}”?");
            case MessageKey.SessionDeleteEmpty:
                return Message.text ("This cannot be undone.");
            case MessageKey.SessionDeleteBody:
                return Message.plural ("{count} solve will be removed. This cannot be undone.", "{count} solves will be removed. This cannot be undone.");
            case MessageKey.SessionRenameMenu:
                return Message.text ("Rename…");
            case MessageKey.SessionDeleteMenu:
                return Message.text ("Delete…");
            case MessageKey.SessionErrorName:
                return Message.text ("A session needs a name.");
            case MessageKey.SessionErrorLong:
                return Message.text ("Names are up to {count} characters.");
            case MessageKey.SessionErrorTaken:
                return Message.text ("A session with that name already exists.");
            case MessageKey.SessionManagerTitle:
                return Message.text ("Sessions");
            case MessageKey.SessionManagerTooltip:
                return Message.text ("Manage sessions");
            case MessageKey.SessionManagerCurrent:
                return Message.text ("Current session");
            case MessageKey.SessionManagerRename:
                return Message.text ("Rename session");
            case MessageKey.SessionManagerDelete:
                return Message.text ("Delete session");
            case MessageKey.SessionManagerReorder:
                return Message.text ("Drag to reorder");
            case MessageKey.ListTime:
                return Message.text ("Time");
            case MessageKey.ListScramble:
                return Message.text ("Scramble");
            case MessageKey.ListDate:
                return Message.text ("Date");
            case MessageKey.ListEmptyTitle:
                return Message.text ("No solves yet");
            case MessageKey.ListEmptyBody:
                return Message.text ("Finish a solve and it will appear here.");
            case MessageKey.ListEditTooltip:
                return Message.text ("Edit the selected solve — penalty and comment (Ctrl+E)");
            case MessageKey.ListEdit:
                return Message.text ("Edit");
            case MessageKey.ListDeleteTooltip:
                return Message.text ("Delete the selected solve(s) (Delete)");
            case MessageKey.ListCopyScramble:
                return Message.text ("Copy the scramble");
            case MessageKey.ListCopyDate:
                return Message.text ("Copy the date");
            case MessageKey.ListPenalty:
                return Message.text ("Penalty");
            case MessageKey.ListPenaltyOk:
                return Message.text ("_OK");
            case MessageKey.ListPenaltyPlus2:
                return Message.text ("+_2");
            case MessageKey.ListPenaltyDnf:
                return Message.text ("_DNF");
            case MessageKey.ListComment:
                return Message.text ("Comment");
            case MessageKey.ListEditTitle:
                return Message.text ("Edit solve #{number}");
            case MessageKey.ListSelected:
                return Message.plural ("{count} selected", "{count} selected");
            case MessageKey.StatsTitle:
                return Message.text ("Statistics");
            case MessageKey.StatsSingle:
                return Message.text ("Single");
            case MessageKey.StatsMo3:
                return Message.text ("mo3");
            case MessageKey.StatsAo5:
                return Message.text ("ao5");
            case MessageKey.StatsAo12:
                return Message.text ("ao12");
            case MessageKey.StatsAny:
                return Message.text ("Any");
            case MessageKey.StatsCurrent:
                return Message.text ("Current");
            case MessageKey.StatsBest:
                return Message.text ("Best");
            case MessageKey.StatsTarget:
                return Message.text ("Target");
            case MessageKey.StatsEmpty:
                return Message.text ("No solves yet");
            case MessageKey.StatsMean:
                return Message.text ("Session mean");
            case MessageKey.StatsSolves:
                return Message.plural ("{count} solve", "{count} solves");
            case MessageKey.StatsCounted:
                return Message.text ("{count} of {total} counted");
            case MessageKey.StatsDnf:
                return Message.plural ("{count} DNF", "{count} DNFs");
            case MessageKey.StatsAo50:
                return Message.text ("ao50");
            case MessageKey.StatsAo100:
                return Message.text ("ao100");
            case MessageKey.StatsAo1000:
                return Message.text ("ao1000");
            case MessageKey.StatsSpread:
                return Message.text ("Spread");
            case MessageKey.StatsWorst:
                return Message.text ("Worst");
            case MessageKey.StatsRange:
                return Message.text ("Range");
            case MessageKey.StatsSigma:
                return Message.text ("σ");
            case MessageKey.StatsTotalTime:
                return Message.text ("Total time");
            case MessageKey.StatsTabSummary:
                return Message.text ("Summary");
            case MessageKey.StatsTabCharts:
                return Message.text ("Charts");
            case MessageKey.StatsRecordsGroup:
                return Message.text ("Personal bests");
            case MessageKey.StatsRecordsDescription:
                return Message.text ("Only improvements count. Each row shows when it was set and how long it stood.");
            case MessageKey.StatsRecordsNone:
                return Message.text ("No record yet");
            case MessageKey.StatsRecordsCurrent:
                return Message.text ("still standing");
            case MessageKey.StatsRecordsSetDate:
                return Message.text ("Set {date}");
            case MessageKey.StatsRecordsSetSolve:
                return Message.text ("Set at #{number}");
            case MessageKey.StatsRecordsHeldDays:
                return Message.plural ("held {count} day", "held {count} days");
            case MessageKey.StatsRecordsHeldSameDay:
                return Message.text ("broken the same day");
            case MessageKey.StatsRecordsOlder:
                return Message.plural ("{count} older improvement not shown", "{count} older improvements not shown");
            case MessageKey.StatsRecordsHeldSolves:
                return Message.plural ("held {count} solve", "held {count} solves");
            case MessageKey.StatsActivityTotalSolves:
                return Message.text ("Solves");
            case MessageKey.StatsActivityToday:
                return Message.text ("Today");
            case MessageKey.StatsActivityLast7:
                return Message.text ("Last 7 days");
            case MessageKey.StatsActivityLast30:
                return Message.text ("Last 30 days");
            case MessageKey.StatsActivityActiveCount:
                return Message.plural ("{count} active day", "{count} active days");
            case MessageKey.StatsActivityCurrentStreak:
                return Message.text ("Current streak");
            case MessageKey.StatsActivityLongestStreak:
                return Message.text ("Longest streak");
            case MessageKey.StatsActivityDays:
                return Message.plural ("{count} day", "{count} days");
            case MessageKey.StatsActivityActiveDays:
                return Message.text ("Active days");
            case MessageKey.StatsActivityPerDay:
                return Message.text ("Solves per active day");
            case MessageKey.StatsActivityBestDay:
                return Message.text ("Best day");
            case MessageKey.StatsActivityUndated:
                return Message.text ("Solves without a date");
            case MessageKey.StatsChartsDistribution:
                return Message.text ("Time distribution");
            case MessageKey.StatsChartsTrend:
                return Message.text ("Time trend");
            case MessageKey.StatsActivityOverview:
                return Message.text ("Overview");
            case MessageKey.StatsActivityRecent:
                return Message.text ("Recent days");
            case MessageKey.StatsActivityLess:
                return Message.text ("Less");
            case MessageKey.StatsActivityMore:
                return Message.text ("More");
            case MessageKey.StatsActivityNoSolves:
                return Message.text ("No solves");
            case MessageKey.ShortcutsTitle:
                return Message.text ("Keyboard Shortcuts");
            case MessageKey.ShortcutsGroupTimer:
                return Message.text ("Timer");
            case MessageKey.ShortcutsGroupScramble:
                return Message.text ("Scramble");
            case MessageKey.ShortcutsGroupList:
                return Message.text ("Solve list");
            case MessageKey.ShortcutsGroupSessions:
                return Message.text ("Sessions");
            case MessageKey.ShortcutsGroupGeneral:
                return Message.text ("General");
            case MessageKey.ShortcutsGroupData:
                return Message.text ("Data");
            case MessageKey.ShortcutsStartStop:
                return Message.text ("Start and stop the timer");
            case MessageKey.ShortcutsCancelInspection:
                return Message.text ("Cancel the inspection countdown");
            case MessageKey.ShortcutsCopyScramble:
                return Message.text ("Copy the scramble");
            case MessageKey.ShortcutsSidebar:
                return Message.text ("Show or hide the sidebar");
            case MessageKey.ShortcutsHideDrawer:
                return Message.text ("Hide the drawer");
            case MessageKey.ShortcutsDeleteSolves:
                return Message.text ("Delete the selected solves");
            case MessageKey.ShortcutsClearPenalty:
                return Message.text ("Clear the penalty of the newest solve");
            case MessageKey.ShortcutsPlus2:
                return Message.text ("Give the newest solve +2");
            case MessageKey.ShortcutsDnf:
                return Message.text ("Mark the newest solve DNF");
            case MessageKey.ShortcutsEditSolve:
                return Message.text ("Edit the selected (or newest) solve");
            case MessageKey.ShortcutsSessionMenu:
                return Message.text ("Open the session menu");
            case MessageKey.ShortcutsSessionManager:
                return Message.text ("Session manager");
            case MessageKey.ShortcutsNewSession:
                return Message.text ("New session");
            case MessageKey.ShortcutsRenameSession:
                return Message.text ("Rename the active session");
            case MessageKey.ShortcutsDeleteSession:
                return Message.text ("Delete the active session");
            case MessageKey.ShortcutsStatistics:
                return Message.text ("Open the statistics dialog");
            case MessageKey.ShortcutsKeyboard:
                return Message.text ("Open the keyboard reference");
            case MessageKey.ShortcutsPreferences:
                return Message.text ("Open preferences");
            case MessageKey.ShortcutsFullscreen:
                return Message.text ("Toggle fullscreen");
            case MessageKey.ShortcutsQuit:
                return Message.text ("Quit");
            case MessageKey.ShortcutsImportData:
                return Message.text ("Import from csTimer");
            case MessageKey.ShortcutsExportData:
                return Message.text ("Export to csTimer");
            case MessageKey.ToastSolvesDeleted:
                return Message.plural ("Solve deleted", "{count} solves deleted");
            case MessageKey.ToastSessionFileUnreadable:
                return Message.text ("Session file could not be read");
            case MessageKey.ToastSessionListUnreadable:
                return Message.text ("Session list could not be read");
            case MessageKey.ToastSettingsUnreadable:
                return Message.text ("Settings could not be read — defaults are in use");
        }
        // Vala cannot see that the switch is exhaustive; every key is covered
        // and the catalog test proves it.
        return Message.text ("");
    }
}
