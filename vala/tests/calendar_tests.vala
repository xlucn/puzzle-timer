namespace PuzzleTimer.Tests {

    private const double HOUR = 3600000.0;

    private double midnight_ms (int year, int month, int day) {
        var dt = new GLib.DateTime (
            new GLib.TimeZone.local (), year, month, day, 0, 0, 0.0
        );
        return (double) dt.to_unix () * 1000.0;
    }

    private double local_hour (int year, int month, int day, int hour) {
        return midnight_ms (year, month, day) + (double) hour * HOUR;
    }

    public static void add_calendar_tests () {
        GLib.Test.add_func ("/calendar/day_start", () => {
            var late = local_hour (2026, 11, 8, 23);
            GLib.assert_cmpfloat (
                PuzzleTimer.Core.day_start (late),
                GLib.CompareOperator.EQ, local_hour (2026, 11, 8, 0)
            );
            GLib.assert_cmpstr (
                PuzzleTimer.Core.day_key (late),
                GLib.CompareOperator.EQ, "2026-11-08"
            );
        });

        GLib.Test.add_func ("/calendar/shift_days", () => {
            GLib.assert_cmpfloat (
                PuzzleTimer.Core.shift_days (local_hour (2026, 11, 8, 0), 1),
                GLib.CompareOperator.EQ, local_hour (2026, 11, 9, 0)
            );
            GLib.assert_cmpfloat (
                PuzzleTimer.Core.shift_days (local_hour (2026, 11, 8, 0), -8),
                GLib.CompareOperator.EQ, local_hour (2026, 10, 31, 0)
            );
        });

        GLib.Test.add_func ("/calendar/weekday", () => {
            // 8 November 2026 is a Sunday.
            GLib.assert_cmpuint (
                PuzzleTimer.Core.weekday (local_hour (2026, 11, 8, 12)),
                GLib.CompareOperator.EQ, 0
            );
            GLib.assert_cmpuint (
                PuzzleTimer.Core.weekday (local_hour (2026, 11, 9, 12)),
                GLib.CompareOperator.EQ, 1
            );
        });
    }
}
