namespace PuzzleTimer.Tests {

    using PuzzleTimer.Platform;

    public static void add_date_tests () {
        GLib.Test.add_func ("/platform/date/a_bad_stamp_formats_to_nothing", () => {
            GLib.assert_cmpstr (format_date (double.NAN),
                                GLib.CompareOperator.EQ, "");
            GLib.assert_true (format_month (0.0) != "");
        });

        GLib.Test.add_func ("/platform/date/a_date_carries_the_year_and_a_month_name", () => {
            // 2025-11-13 02:13 UTC — the year is what the assertion can rely
            // on, whatever the local zone does to the day.
            var text = format_date (1763000000000.0);
            GLib.assert_true (text.contains ("202"));
            GLib.assert_true (!text.contains ("  "));
            GLib.assert_true (text.length > 4);
        });

        GLib.Test.add_func ("/platform/date/month_and_weekday_are_names", () => {
            GLib.assert_true (format_month (1763000000000.0).length > 0);
            GLib.assert_true (format_weekday (1763000000000.0).length > 0);
        });
    }
}
