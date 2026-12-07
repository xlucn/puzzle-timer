namespace PuzzleTimer.Tests {

    using PuzzleTimer.Core;

    private Solve record_solve (uint64 id, double time_ms, double created_at_ms) {
        return new Solve () {
            id = id,
            time_ms = time_ms,
            scramble_type = "333",
            created_at_ms = created_at_ms,
        };
    }

    private double local_ms (int year, int month, int day, int hour) {
        var zone = new GLib.TimeZone.local ();
        var dt = new GLib.DateTime (zone, year, month, day, hour, 0, 0.0);
        return (double) dt.to_unix () * 1000.0;
    }

    private void assert_index (PbRecord record, uint expected) {
        GLib.assert_cmpuint (record.index, GLib.CompareOperator.EQ, expected);
    }

    private void assert_solve_id (PbRecord record, uint64 expected) {
        GLib.assert_cmpuint ((uint) record.solve_id, GLib.CompareOperator.EQ,
                             (uint) expected);
    }

    private void assert_i64 (int64 actual, int64 expected) {
        GLib.assert_cmpint ((int) actual, GLib.CompareOperator.EQ, (int) expected);
    }

    public static void add_records_tests () {
        GLib.Test.add_func ("/records/keeps_only_strict_single_improvements", () => {
            Solve[] solves = {
                record_solve (1, 12000.0, 1000.0),
                record_solve (2, 14000.0, 2000.0), // slower: no record
                record_solve (3, 11000.0, 3000.0), // record
                record_solve (4, 11000.0, 4000.0), // tie: no record
                record_solve (5, 10000.0, 5000.0), // record
            };
            var history = pb_history (solves, StatKind.SINGLE);
            GLib.assert_cmpuint (history.length, GLib.CompareOperator.EQ, 3);

            GLib.assert_cmpfloat (history[0].value, GLib.CompareOperator.EQ, 12000.0);
            GLib.assert_cmpfloat (history[0].set_at_ms, GLib.CompareOperator.EQ, 1000.0);
            GLib.assert_true (history[0].held_until_ms != null);
            GLib.assert_cmpfloat (history[0].held_until_ms, GLib.CompareOperator.EQ, 3000.0);
            assert_solve_id (history[0], 1);
            assert_index (history[0], 0);

            GLib.assert_cmpfloat (history[1].value, GLib.CompareOperator.EQ, 11000.0);
            GLib.assert_cmpfloat (history[1].set_at_ms, GLib.CompareOperator.EQ, 3000.0);
            GLib.assert_true (history[1].held_until_ms != null);
            GLib.assert_cmpfloat (history[1].held_until_ms, GLib.CompareOperator.EQ, 5000.0);
            assert_solve_id (history[1], 3);
            assert_index (history[1], 2);

            GLib.assert_cmpfloat (history[2].value, GLib.CompareOperator.EQ, 10000.0);
            GLib.assert_cmpfloat (history[2].set_at_ms, GLib.CompareOperator.EQ, 5000.0);
            GLib.assert_true (history[2].held_until_ms == null);
            assert_solve_id (history[2], 5);
            assert_index (history[2], 4);
        });

        GLib.Test.add_func ("/records/lets_an_average_improve_without_a_new_fastest_single", () => {
            // The single is set on solve 1 and never beaten; the ao5 improves
            // later as the *other* four solves catch up.
            double[] times = {
                9000.0, 20000.0, 20000.0, 20000.0, 20000.0, 10000.0, 10000.0,
                10000.0, 10000.0,
            };
            Solve[] solves = {};
            for (uint i = 0; i < times.length; i++) {
                solves += record_solve (i + 1, times[i], ((double) i + 1.0) * 1000.0);
            }

            GLib.assert_cmpuint (pb_history (solves, StatKind.SINGLE).length,
                                 GLib.CompareOperator.EQ, 1);
            var ao5 = pb_history (solves, StatKind.AO5);
            GLib.assert_true (ao5.length > 1);
            // The first record is the first completed window (index 4)…
            assert_index (ao5[0], 4);
            // …and the last one is the latest completed window, still standing.
            assert_index (ao5[ao5.length - 1], 8);
            GLib.assert_true (ao5[ao5.length - 1].held_until_ms == null);
            // Each old record's `held_until` is the next record's `set_at`.
            for (uint i = 0; i + 1 < ao5.length; i++) {
                GLib.assert_true (ao5[i].held_until_ms != null);
                GLib.assert_cmpfloat (ao5[i].held_until_ms, GLib.CompareOperator.EQ,
                                      ao5[i + 1].set_at_ms);
                GLib.assert_true (ao5[i].value > ao5[i + 1].value);
            }
        });

        GLib.Test.add_func ("/records/never_lets_a_dnf_be_a_record", () => {
            Solve[] solves = {
                record_solve (1, 12000.0, 0.0),
                record_solve (2, 10000.0, 0.0),
            };
            solves[0].penalty = Penalty.DNF;
            solves[1].penalty = Penalty.DNF;
            GLib.assert_cmpuint (pb_history (solves, StatKind.SINGLE).length,
                                 GLib.CompareOperator.EQ, 0);
            GLib.assert_cmpuint (pb_history (solves, StatKind.AO5).length,
                                 GLib.CompareOperator.EQ, 0);
        });

        GLib.Test.add_func ("/records/skips_dnfs_in_a_window_history", () => {
            // ao5 windows: [12,12,12,12,DNF] = 12.00 (DNF trimmed), then
            // [12,12,12,DNF,11] = 12.00 (tie), then [12,12,DNF,11,11] = 11.67,
            // then [12,DNF,11,11,11] = 11.33.
            Solve[] solves = {};
            for (uint id = 1; id <= 8; id++) {
                var time_ms = id <= 5 ? 12000.0 : 11000.0;
                solves += record_solve (id, time_ms, (double) id * 1000.0);
            }
            solves[4].penalty = Penalty.DNF;

            var history = pb_history (solves, StatKind.AO5);
            GLib.assert_cmpuint (history.length, GLib.CompareOperator.EQ, 3);
            assert_index (history[0], 4);
            assert_index (history[1], 6);
            assert_index (history[2], 7);
            GLib.assert_cmpfloat (history[0].value, GLib.CompareOperator.EQ, 12000.0);
            GLib.assert_true (Math.fabs (history[1].value - 35000.0 / 3.0) < 1e-5);
            GLib.assert_true (Math.fabs (history[2].value - 34000.0 / 3.0) < 1e-5);
        });

        GLib.Test.add_func ("/records/keeps_zero_dates_as_unknown", () => {
            Solve[] solves = {
                record_solve (1, 12000.0, 0.0),
                record_solve (2, 11000.0, 0.0),
            };
            var history = pb_history (solves, StatKind.SINGLE);
            GLib.assert_cmpfloat (history[0].set_at_ms, GLib.CompareOperator.EQ, 0.0);
            GLib.assert_true (history[0].held_until_ms != null);
            GLib.assert_cmpfloat (history[0].held_until_ms, GLib.CompareOperator.EQ, 0.0);
            GLib.assert_cmpfloat (history[1].set_at_ms, GLib.CompareOperator.EQ, 0.0);
            GLib.assert_true (held_days (history[0]) == null);
        });

        GLib.Test.add_func ("/records/counts_the_solves_between", () => {
            Solve[] solves = {
                record_solve (1, 12000.0, 1000.0),
                record_solve (2, 11000.0, 2000.0),
                record_solve (3, 10000.0, 3000.0),
            };
            var history = pb_history (solves, StatKind.SINGLE);
            assert_i64 (held_solves (history[0], 3, history[1]), 1);
            assert_i64 (held_solves (history[1], 3, history[2]), 1);
            assert_i64 (held_solves (history[2], 3, null), 0);
        });

        GLib.Test.add_func ("/records/measures_whole_calendar_days", () => {
            var record = new PbRecord (10000.0, local_ms (2026, 3, 14, 18),
                                       local_ms (2026, 3, 16, 9), 1, 0);
            var days = held_days (record);
            GLib.assert_true (days != null);
            assert_i64 (days, 2);
            // Same day: 0, which the UI words as "same day".
            record.held_until_ms = local_ms (2026, 3, 14, 23);
            days = held_days (record);
            GLib.assert_true (days != null);
            assert_i64 (days, 0);
            // Still standing / unknown: no day figure.
            record.held_until_ms = null;
            GLib.assert_true (held_days (record) == null);
        });

        GLib.Test.add_func ("/records/incomplete_window_never_sets_a_record", () => {
            Solve[] solves = { record_solve (1, double.INFINITY, 1000.0) };
            GLib.assert_cmpuint (pb_history (solves, StatKind.AO5).length,
                                 GLib.CompareOperator.EQ, 0);
        });
    }
}
