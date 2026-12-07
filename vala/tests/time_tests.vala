namespace PuzzleTimer.Tests {

    private double local (int year, int month, int day, int hour, int minute) {
        var dt = new GLib.DateTime (
            new GLib.TimeZone.local (), year, month, day, hour, minute, 0.0
        );
        return (double) dt.to_unix () * 1000.0;
    }

    public static void add_time_tests () {
        GLib.Test.add_func ("/time/effective", () => {
            GLib.assert_cmpfloat (
                PuzzleTimer.Core.effective_ms (12345.0, null),
                GLib.CompareOperator.EQ, 12340.0
            );
            GLib.assert_cmpfloat (
                PuzzleTimer.Core.effective_ms (12345.0, PuzzleTimer.Core.Penalty.PLUS2),
                GLib.CompareOperator.EQ, 14340.0
            );
            GLib.assert_true (
                !PuzzleTimer.Core.effective_ms (12345.0, PuzzleTimer.Core.Penalty.DNF)
                    .is_finite ()
            );
        });

        GLib.Test.add_func ("/time/solve", () => {
            GLib.assert_cmpstr (
                PuzzleTimer.Core.format_solve (12345.0, null),
                GLib.CompareOperator.EQ, "12.34"
            );
            GLib.assert_cmpstr (
                PuzzleTimer.Core.format_solve (12345.0, PuzzleTimer.Core.Penalty.PLUS2),
                GLib.CompareOperator.EQ, "14.34+"
            );
            GLib.assert_cmpstr (
                PuzzleTimer.Core.format_solve (12345.0, PuzzleTimer.Core.Penalty.DNF),
                GLib.CompareOperator.EQ, "DNF"
            );
        });

        GLib.Test.add_func ("/time/average", () => {
            GLib.assert_cmpstr (
                PuzzleTimer.Core.format_average (10866.0),
                GLib.CompareOperator.EQ, "10.87"
            );
            GLib.assert_cmpstr (
                PuzzleTimer.Core.format_average (10833.0),
                GLib.CompareOperator.EQ, "10.83"
            );
            GLib.assert_cmpstr (
                PuzzleTimer.Core.format_average (double.INFINITY),
                GLib.CompareOperator.EQ, "DNF"
            );
            GLib.assert_cmpstr (
                PuzzleTimer.Core.format_average (double.NAN),
                GLib.CompareOperator.EQ, "DNF"
            );
        });

        GLib.Test.add_func ("/time/truncate", () => {
            GLib.assert_cmpstr (PuzzleTimer.Core.format_time (0.0, false),
                                     GLib.CompareOperator.EQ, "0.00");
            GLib.assert_cmpstr (PuzzleTimer.Core.format_time (999.9, false),
                                     GLib.CompareOperator.EQ, "0.99");
            GLib.assert_cmpstr (PuzzleTimer.Core.format_time (12345.0, false),
                                     GLib.CompareOperator.EQ, "12.34");
            GLib.assert_cmpstr (PuzzleTimer.Core.format_time (62345.0, false),
                                     GLib.CompareOperator.EQ, "1:02.34");
            GLib.assert_cmpstr (PuzzleTimer.Core.format_time (62345.0, true),
                                     GLib.CompareOperator.EQ, "1:02.345");
            GLib.assert_cmpstr (PuzzleTimer.Core.format_time (-10.0, false),
                                     GLib.CompareOperator.EQ, "0.00");
        });

        GLib.Test.add_func ("/time/inspection", () => {
            GLib.assert_cmpstr (PuzzleTimer.Core.format_inspection (0.0),
                                     GLib.CompareOperator.EQ, "15");
            GLib.assert_cmpstr (PuzzleTimer.Core.format_inspection (14001.0),
                                     GLib.CompareOperator.EQ, "1");
            GLib.assert_cmpstr (PuzzleTimer.Core.format_inspection (15000.0),
                                     GLib.CompareOperator.EQ, "+2");
            GLib.assert_cmpstr (PuzzleTimer.Core.format_inspection (17000.0),
                                     GLib.CompareOperator.EQ, "DNF");
        });

        GLib.Test.add_func ("/time/today", () => {
            var now = local (2026, 11, 8, 20, 0);
            GLib.assert_cmpstr (
                PuzzleTimer.Core.format_timestamp (local (2026, 11, 8, 14, 32), now),
                GLib.CompareOperator.EQ, "14:32"
            );
        });

        GLib.Test.add_func ("/time/another_day", () => {
            var now = local (2026, 11, 8, 20, 0);
            GLib.assert_cmpstr (
                PuzzleTimer.Core.format_timestamp (local (2026, 9, 30, 14, 32), now),
                GLib.CompareOperator.EQ, "09-30 14:32"
            );
        });

        GLib.Test.add_func ("/time/another_year", () => {
            var now = local (2026, 11, 8, 20, 0);
            GLib.assert_cmpstr (
                PuzzleTimer.Core.format_timestamp (local (2025, 12, 31, 14, 32), now),
                GLib.CompareOperator.EQ, "2025-12-31 14:32"
            );
        });

        GLib.Test.add_func ("/time/unknown_date", () => {
            GLib.assert_cmpstr (PuzzleTimer.Core.format_timestamp (0.0, 0.0),
                                     GLib.CompareOperator.EQ, "");
            GLib.assert_cmpstr (PuzzleTimer.Core.format_timestamp (double.NAN, 0.0),
                                     GLib.CompareOperator.EQ, "");
            GLib.assert_cmpstr (PuzzleTimer.Core.format_full_timestamp (0.0),
                                     GLib.CompareOperator.EQ, "");
        });

        GLib.Test.add_func ("/time/full_stamp", () => {
            GLib.assert_cmpstr (
                PuzzleTimer.Core.format_full_timestamp (local (2026, 10, 1, 22, 49)),
                GLib.CompareOperator.EQ, "2026-10-01 22:49:00"
            );
        });
    }
}
