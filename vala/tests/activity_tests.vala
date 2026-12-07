namespace PuzzleTimer.Tests {

    using PuzzleTimer.Core;

    private Solve activity_solve (uint64 id, double created_at_ms) {
        return new Solve () {
            id = id,
            time_ms = 10000.0,
            scramble_type = "333",
            created_at_ms = created_at_ms,
        };
    }

    /// Local wall-clock time: local midnight plus whole hours.
    private double activity_local (int year, int month, int day, int hour) {
        var zone = new GLib.TimeZone.local ();
        var dt = new GLib.DateTime (zone, year, month, day, hour, 0, 0.0);
        return (double) dt.to_unix () * 1000.0;
    }

    /// 8 November 2026, a Sunday, at noon local time.
    private double activity_now () {
        return activity_local (2026, 11, 8, 12);
    }

    public static void add_activity_tests () {
        GLib.Test.add_func ("/activity/buckets_by_local_day", () => {
            Solve[] solves = {
                activity_solve (1, activity_local (2026, 11, 6, 23)),
                activity_solve (2, activity_local (2026, 11, 7, 0)),
                activity_solve (3, activity_local (2026, 11, 7, 18)),
                activity_solve (4, 0.0),
                activity_solve (5, double.NAN),
            };
            var stats = activity (solves, activity_now ());
            GLib.assert_cmpuint (stats.days.length, GLib.CompareOperator.EQ, 2);
            GLib.assert_cmpstr (stats.days[0].key, GLib.CompareOperator.EQ, "2026-11-06");
            GLib.assert_cmpuint (stats.days[0].count, GLib.CompareOperator.EQ, 1);
            GLib.assert_cmpstr (stats.days[1].key, GLib.CompareOperator.EQ, "2026-11-07");
            GLib.assert_cmpuint (stats.days[1].count, GLib.CompareOperator.EQ, 2);
            GLib.assert_cmpuint (stats.undated, GLib.CompareOperator.EQ, 2);
            GLib.assert_cmpuint (stats.total_solves, GLib.CompareOperator.EQ, 5);
            GLib.assert_cmpuint (stats.active_days, GLib.CompareOperator.EQ, 2);
            GLib.assert_cmpfloat (stats.per_active_day, GLib.CompareOperator.EQ, 1.5);
        });

        GLib.Test.add_func ("/activity/counts_today_and_rolling_windows", () => {
            Solve[] solves = {
                activity_solve (1, activity_local (2026, 10, 10, 12)), // outside both
                activity_solve (2, activity_local (2026, 11, 1, 12)),
                activity_solve (3, activity_local (2026, 11, 2, 12)),
                activity_solve (4, activity_local (2026, 11, 2, 12)),
                activity_solve (5, activity_local (2026, 11, 2, 12)),
                activity_solve (6, activity_local (2026, 11, 7, 12)),
                activity_solve (7, activity_local (2026, 11, 8, 12)),
            };
            var stats = activity (solves, activity_now ());
            GLib.assert_cmpstr (stats.today.key, GLib.CompareOperator.EQ, "2026-11-08");
            GLib.assert_cmpfloat (stats.today.start_ms, GLib.CompareOperator.EQ,
                                  activity_local (2026, 11, 8, 0));
            GLib.assert_cmpuint (stats.today.count, GLib.CompareOperator.EQ, 1);
            GLib.assert_cmpfloat (stats.today.total_ms, GLib.CompareOperator.EQ, 10000.0);

            GLib.assert_cmpuint (stats.last7.solves, GLib.CompareOperator.EQ, 5);
            GLib.assert_cmpuint (stats.last7.active_days, GLib.CompareOperator.EQ, 3);
            GLib.assert_cmpuint (stats.last30.solves, GLib.CompareOperator.EQ, 7);
            GLib.assert_cmpuint (stats.last30.active_days, GLib.CompareOperator.EQ, 5);

            GLib.assert_true (stats.best_day != null);
            GLib.assert_cmpstr (stats.best_day.key, GLib.CompareOperator.EQ, "2026-11-02");
            GLib.assert_cmpuint (stats.best_day.count, GLib.CompareOperator.EQ, 3);
        });

        GLib.Test.add_func ("/activity/keeps_a_streak_current_through_yesterday", () => {
            Solve[] through_today = {
                activity_solve (1, activity_local (2026, 11, 6, 12)),
                activity_solve (2, activity_local (2026, 11, 7, 12)),
                activity_solve (3, activity_local (2026, 11, 8, 12)),
            };
            GLib.assert_cmpuint (activity (through_today, activity_now ()).current_streak,
                                 GLib.CompareOperator.EQ, 3);

            Solve[] through_yesterday = {
                activity_solve (1, activity_local (2026, 11, 6, 12)),
                activity_solve (2, activity_local (2026, 11, 7, 12)),
            };
            GLib.assert_cmpuint (activity (through_yesterday, activity_now ()).current_streak,
                                 GLib.CompareOperator.EQ, 2);

            Solve[] stale = {
                activity_solve (1, activity_local (2026, 11, 5, 12)),
                activity_solve (2, activity_local (2026, 11, 6, 12)),
            };
            GLib.assert_cmpuint (activity (stale, activity_now ()).current_streak,
                                 GLib.CompareOperator.EQ, 0);
        });

        GLib.Test.add_func ("/activity/longest_streak_and_oldest_best_day", () => {
            Solve[] solves = {};
            uint[] day_counts = { 1, 1, 4, 1, 1 };
            int[] day_numbers = { 1, 2, 3, 10, 11 };
            for (uint i = 0; i < day_counts.length; i++) {
                for (uint n = 0; n < day_counts[i]; n++) {
                    solves += activity_solve (
                        (uint64) day_numbers[i] * 100 + n,
                        activity_local (2026, 10, day_numbers[i], 12)
                    );
                }
            }
            var stats = activity (solves, activity_now ());
            GLib.assert_cmpuint (stats.longest_streak, GLib.CompareOperator.EQ, 3);
            GLib.assert_cmpuint (stats.current_streak, GLib.CompareOperator.EQ, 0);
            GLib.assert_true (stats.best_day != null);
            GLib.assert_cmpstr (stats.best_day.key, GLib.CompareOperator.EQ, "2026-10-03");
            GLib.assert_cmpuint (stats.best_day.count, GLib.CompareOperator.EQ, 4);
        });

        GLib.Test.add_func ("/activity/all_zeroes_for_an_empty_session", () => {
            var stats = activity ({}, activity_now ());
            GLib.assert_cmpuint (stats.days.length, GLib.CompareOperator.EQ, 0);
            GLib.assert_cmpuint (stats.today.count, GLib.CompareOperator.EQ, 0);
            GLib.assert_cmpuint (stats.last7.solves, GLib.CompareOperator.EQ, 0);
            GLib.assert_cmpuint (stats.last7.active_days, GLib.CompareOperator.EQ, 0);
            GLib.assert_cmpuint (stats.active_days, GLib.CompareOperator.EQ, 0);
            GLib.assert_cmpfloat (stats.per_active_day, GLib.CompareOperator.EQ, 0.0);
            GLib.assert_cmpuint (stats.current_streak, GLib.CompareOperator.EQ, 0);
            GLib.assert_cmpuint (stats.longest_streak, GLib.CompareOperator.EQ, 0);
            GLib.assert_true (stats.best_day == null);
        });

        GLib.Test.add_func ("/activity/heatmap_fills_recent_days", () => {
            Solve[] solves = { activity_solve (1, activity_local (2026, 11, 6, 12)) };
            var stats = activity (solves, activity_now ());
            var map = heatmap (stats, activity_now (), 1);
            GLib.assert_cmpuint (map.weeks.length, GLib.CompareOperator.EQ, 1);
            GLib.assert_cmpuint (map.weeks[0].cells.length, GLib.CompareOperator.EQ, 7);
            string[] keys = {
                "2026-11-02", "2026-11-03", "2026-11-04", "2026-11-05",
                "2026-11-06", "2026-11-07", "2026-11-08",
            };
            uint[] counts = { 0, 0, 0, 0, 1, 0, 0 };
            for (uint i = 0; i < 7; i++) {
                GLib.assert_cmpstr (map.weeks[0].cells[i].key,
                                    GLib.CompareOperator.EQ, keys[i]);
                GLib.assert_cmpuint (map.weeks[0].cells[i].count,
                                     GLib.CompareOperator.EQ, counts[i]);
            }
            GLib.assert_cmpuint (map.weeks[0].cells[6].level, GLib.CompareOperator.EQ, 0);
            GLib.assert_true (map.weeks[0].cells[6].in_range);
            GLib.assert_cmpuint (map.max_count, GLib.CompareOperator.EQ, 1);
        });
    }
}
