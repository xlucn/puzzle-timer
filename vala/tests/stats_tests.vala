namespace PuzzleTimer.Tests {

    using PuzzleTimer.Core;

    private class Seed : GLib.Object {
        public double[] times;
        public Seed (double[] times) { this.times = times; }
    }

    private const double INF = double.INFINITY;

    private Solve stat_solve (double time_ms, Penalty? penalty) {
        return new Solve () {
            id = 1,
            time_ms = time_ms,
            scramble_type = "333",
            penalty = penalty,
        };
    }

    private void assert_ms (double actual, double expected) {
        if (expected.is_nan ()) {
            GLib.assert_true (actual.is_nan ());
            return;
        }
        if (!expected.is_finite ()) {
            GLib.assert_true (!actual.is_finite () && actual > 0.0);
            return;
        }
        GLib.assert_cmpfloat (actual, GLib.CompareOperator.EQ, expected);
    }

    private void assert_best (BestWindow? actual, double value, uint end_index) {
        if (actual == null) {
            GLib.assert_true (false);
            return;
        }
        assert_ms (actual.value, value);
        GLib.assert_cmpuint (actual.end_index, GLib.CompareOperator.EQ, end_index);
    }

    private void assert_target (PbTarget target, PbTarget.Kind kind, double value = 0.0) {
        GLib.assert_true (target.kind == kind);
        if (kind == PbTarget.Kind.VALUE) {
            assert_ms (target.value, value);
        }
    }

    public static void add_stats_tests () {
        GLib.Test.add_func ("/stats/ao5_trims", () => {
            // sorted: 9.80, 10.00, 10.20, 10.40, 12.00 → drop 9.80 and 12.00
            assert_ms (
                mean_window ({ 10400.0, 12000.0, 10000.0, 9800.0, 10200.0 }, 1, 1),
                (10000.0 + 10200.0 + 10400.0) / 3.0
            );
        });

        GLib.Test.add_func ("/stats/mo3_keeps_all", () => {
            assert_ms (mean_window ({ 10000.0, 11000.0, 13000.0 }, 0, 0),
                       34000.0 / 3.0);
        });

        GLib.Test.add_func ("/stats/trims_one_dnf", () => {
            assert_ms (mean_window ({ 10000.0, 10200.0, 10400.0, 12000.0, INF }, 1, 1),
                       (10200.0 + 10400.0 + 12000.0) / 3.0);
        });

        GLib.Test.add_func ("/stats/two_dnfs_poison_ao5", () => {
            assert_ms (mean_window ({ 10000.0, 10400.0, INF, INF, 12000.0 }, 1, 1), INF);
        });

        GLib.Test.add_func ("/stats/one_dnf_poisons_untrimmed", () => {
            assert_ms (mean_window ({ 10000.0, 11000.0, INF }, 0, 0), INF);
        });

        GLib.Test.add_func ("/stats/empty_window_nan", () => {
            GLib.assert_true (mean_window ({}, 1, 1).is_nan ());
        });

        GLib.Test.add_func ("/stats/effective_times", () => {
            var times = effective_times ({
                stat_solve (12345.0, null),
                stat_solve (12345.0, Penalty.PLUS2),
                stat_solve (12345.0, Penalty.DNF),
            });
            GLib.assert_cmpuint (times.length, GLib.CompareOperator.EQ, 3);
            assert_ms (times[0], 12340.0);
            assert_ms (times[1], 14340.0);
            assert_ms (times[2], INF);
        });

        GLib.Test.add_func ("/stats/current_waits_for_fill", () => {
            double[] five = { 10000.0, 10200.0, 10400.0, 10600.0, 10800.0 };
            GLib.assert_true (current_window (five[0:4], StatKind.AO5).is_nan ());
            assert_ms (current_window (five, StatKind.AO5),
                       (10200.0 + 10400.0 + 10600.0) / 3.0);
        });

        GLib.Test.add_func ("/stats/current_last_twelve", () => {
            double[] times = {};
            for (uint i = 0; i < 13; i++) {
                times += 10000.0 + (double) i * 100.0;
            }
            double kept = 0.0;
            for (uint i = 0; i < 10; i++) {
                kept += 10200.0 + (double) i * 100.0;
            }
            assert_ms (current_window (times, StatKind.AO12), kept / 10.0);
        });

        GLib.Test.add_func ("/stats/current_single", () => {
            assert_ms (current_window ({ 9000.0, 11000.0 }, StatKind.SINGLE), 11000.0);
            GLib.assert_true (current_window ({}, StatKind.SINGLE).is_nan ());
        });

        GLib.Test.add_func ("/stats/window_at_each_waits", () => {
            double[] times = { 10000.0, 10200.0, 10400.0, 10600.0, 10800.0 };
            var ao5 = window_at_each (times, StatKind.AO5);
            GLib.assert_cmpuint (ao5.length, GLib.CompareOperator.EQ, 5);
            for (uint i = 0; i < 4; i++) {
                GLib.assert_true (ao5[i].is_nan ());
            }
            assert_ms (ao5[4], (10200.0 + 10400.0 + 10600.0) / 3.0);
        });

        GLib.Test.add_func ("/stats/window_at_each_matches_prefix", () => {
            double[] times = {
                10000.0, 10200.0, 10400.0, 10600.0, 10800.0, INF,
                11200.0, 11400.0, 11600.0, 11800.0,
            };
            foreach (var kind in new StatKind[] { StatKind.AO5, StatKind.AO12 }) {
                var per_solve = window_at_each (times, kind);
                GLib.assert_cmpuint (per_solve.length, GLib.CompareOperator.EQ,
                                     times.length);
                for (uint index = 0; index < per_solve.length; index++) {
                    var prefix = current_window (times[0:index + 1], kind);
                    if (prefix.is_nan ()) {
                        GLib.assert_true (per_solve[index].is_nan ());
                    } else {
                        assert_ms (per_solve[index], prefix);
                    }
                }
            }
        });

        GLib.Test.add_func ("/stats/window_at_each_poisons_rows", () => {
            double[] times = {};
            for (uint i = 0; i < 13; i++) {
                times += 10000.0 + (double) i * 100.0;
            }
            var ao12 = window_at_each (times, StatKind.AO12);
            for (uint i = 0; i < 11; i++) {
                GLib.assert_true (ao12[i].is_nan ());
            }
            assert_ms (ao12[12], current_window (times, StatKind.AO12));

            double[] dnfed = { 10000.0, 10200.0, INF, INF, 10400.0 };
            var ao5 = window_at_each (dnfed, StatKind.AO5);
            assert_ms (ao5[4], INF);
            GLib.assert_true (ao5[1].is_nan ());
        });

        GLib.Test.add_func ("/stats/window_at_each_empty", () => {
            GLib.assert_cmpuint (window_at_each ({}, StatKind.AO5).length,
                                 GLib.CompareOperator.EQ, 0);
            var single = window_at_each ({ 9000.0, 11000.0 }, StatKind.SINGLE);
            GLib.assert_cmpuint (single.length, GLib.CompareOperator.EQ, 2);
            assert_ms (single[0], 9000.0);
            assert_ms (single[1], 11000.0);
        });

        GLib.Test.add_func ("/stats/best_window_smallest", () => {
            double[] times = {
                12000.0, 12000.0, 12000.0, 12000.0, 10000.0,
                10000.0, 10000.0, 10000.0, 10000.0,
            };
            assert_best (best_window (times, StatKind.AO5), 10000.0, 7);
        });

        GLib.Test.add_func ("/stats/best_window_ignores_dnf", () => {
            assert_best (best_window ({ INF, INF, 10000.0, 10200.0, 10400.0 },
                                      StatKind.AO5), INF, 4);
            double[] with_finite = {
                INF, 10000.0, 10200.0, 10400.0, 12000.0, 12200.0, 12400.0,
            };
            assert_best (best_window (with_finite, StatKind.AO5),
                         (10200.0 + 10400.0 + 12000.0) / 3.0, 4);
        });

        GLib.Test.add_func ("/stats/best_window_none", () => {
            GLib.assert_true (best_window ({ 10000.0, 10200.0 }, StatKind.AO5) == null);
            GLib.assert_true (best_window ({}, StatKind.SINGLE) == null);
        });

        GLib.Test.add_func ("/stats/best_window_single", () => {
            assert_best (best_window ({ 12000.0, 9800.0, INF }, StatKind.SINGLE),
                         9800.0, 1);
            assert_best (best_window ({ INF, INF }, StatKind.SINGLE), INF, 0);
        });

        GLib.Test.add_func ("/stats/best_single", () => {
            var best = best_single ({ 12000.0, 9800.0, INF });
            GLib.assert_true (best != null);
            assert_ms (best, 9800.0);
            GLib.assert_true (best_single ({ INF }) == null);
            GLib.assert_true (best_single ({}) == null);
        });

        GLib.Test.add_func ("/stats/session_mean", () => {
            var mean = session_mean ({ 10000.0, 12000.0, INF });
            assert_ms (mean.mean, 11000.0);
            GLib.assert_cmpuint (mean.dnf_count, GLib.CompareOperator.EQ, 1);
            GLib.assert_cmpuint (mean.count, GLib.CompareOperator.EQ, 2);
        });

        GLib.Test.add_func ("/stats/all_dnf_mean", () => {
            var mean = session_mean ({ INF, INF });
            GLib.assert_true (mean.mean.is_nan ());
            GLib.assert_cmpuint (mean.dnf_count, GLib.CompareOperator.EQ, 2);
            GLib.assert_cmpuint (mean.count, GLib.CompareOperator.EQ, 0);
        });

        GLib.Test.add_func ("/stats/empty_mean", () => {
            var mean = session_mean ({});
            GLib.assert_true (mean.mean.is_nan ());
            GLib.assert_cmpuint (mean.dnf_count, GLib.CompareOperator.EQ, 0);
            GLib.assert_cmpuint (mean.count, GLib.CompareOperator.EQ, 0);
        });

        GLib.Test.add_func ("/stats/pb_target_none", () => {
            assert_target (pb_target ({}, StatKind.AO5), PbTarget.Kind.NONE);
            assert_target (pb_target ({ 10000.0 }, StatKind.SINGLE),
                           PbTarget.Kind.VALUE, 9990.0);
            assert_target (pb_target ({ 10000.0, 10000.0 }, StatKind.MO3),
                           PbTarget.Kind.NONE);
            assert_target (pb_target ({ 10000.0 }, StatKind.AO5),
                           PbTarget.Kind.NONE);
        });

        GLib.Test.add_func ("/stats/pb_target_single", () => {
            assert_target (pb_target ({ 12340.0, 9800.0 }, StatKind.SINGLE),
                           PbTarget.Kind.VALUE, 9790.0);
            assert_target (pb_target ({ 0.0 }, StatKind.SINGLE), PbTarget.Kind.NEVER);
            assert_target (pb_target ({ INF, INF }, StatKind.SINGLE),
                           PbTarget.Kind.ALWAYS);
        });

        GLib.Test.add_func ("/stats/pb_target_mo3", () => {
            assert_target (pb_target ({ 10000.0, 10000.0, 10000.0 }, StatKind.MO3),
                           PbTarget.Kind.VALUE, 9990.0);
        });

        GLib.Test.add_func ("/stats/pb_target_mo3_dnf", () => {
            assert_target (pb_target ({ 10000.0, 10000.0, INF }, StatKind.MO3),
                           PbTarget.Kind.NEVER);
        });

        GLib.Test.add_func ("/stats/pb_target_ao5", () => {
            double[] times = { 10400.0, 10000.0, 10100.0, 10200.0, 10300.0 };
            assert_target (pb_target (times, StatKind.AO5), PbTarget.Kind.VALUE, 10290.0);
        });

        GLib.Test.add_func ("/stats/pb_target_never", () => {
            assert_target (pb_target ({ 10000.0, 10000.0, 10000.0, 10000.0, 10000.0 },
                                      StatKind.AO5), PbTarget.Kind.NEVER);
        });

        GLib.Test.add_func ("/stats/pb_target_always", () => {
            assert_target (pb_target ({ INF, INF, 10000.0, 10000.0, 10000.0 },
                                      StatKind.AO5), PbTarget.Kind.ALWAYS);
        });

        GLib.Test.add_func ("/stats/pb_target_ao12", () => {
            double[] times = { 10400.0, 10000.0, 10100.0, 10200.0, 10300.0 };
            for (uint i = 0; i < 7; i++) {
                times += 10000.0;
            }
            assert_ms (current_window (times, StatKind.AO12), 10060.0);
            assert_target (pb_target (times, StatKind.AO12), PbTarget.Kind.VALUE, 10290.0);
        });

        GLib.Test.add_func ("/stats/pb_target_boundary", () => {
            Seed[] seeds = {
                new Seed ({ 10400.0, 10000.0, 10100.0, 10200.0, 10300.0 }),
                new Seed ({ 12000.0, 12000.0, 12000.0, 12000.0, 10000.0, 10000.0,
                            10000.0, 10000.0, 10000.0 }),
                new Seed ({ 15000.0, 9000.0, 9100.0, 9200.0, 9300.0, 9400.0,
                            30000.0, 10500.0 }),
                new Seed ({ 10000.0, 10100.0, 10200.0, 10300.0, 10400.0, 10500.0,
                            10600.0, 10700.0, 10800.0, 10900.0, 11000.0, 11100.0 }),
                new Seed ({ 20000.0, 20000.0, 20000.0, 8000.0, 8100.0, 8200.0,
                            8300.0 }),
                new Seed ({ 9990.0, 10010.0, 10000.0, 10000.0, 10000.0, 10000.0,
                            10000.0, 10000.0 }),
            };
            foreach (var seed in seeds) {
                var times = seed.times;
                foreach (var kind in new StatKind[] { StatKind.MO3, StatKind.AO5,
                                                      StatKind.AO12 }) {
                    var target = pb_target (times, kind);
                    if (target.kind != PbTarget.Kind.VALUE) {
                        continue;
                    }
                    var best = best_window (times, kind);
                    if (best == null) {
                        GLib.assert_true (false);
                        continue;
                    }
                    var spec = window_spec (kind);
                    var kept = times[times.length - (spec.size - 1) : times.length];
                    var ms = target.value;
                    var with_ms = kept.copy ();
                    with_ms += ms;
                    GLib.assert_true (mean_window (with_ms, spec.trim_l, spec.trim_r) < best.value);
                    var over = kept.copy ();
                    over += ms + 10.0;
                    GLib.assert_true (mean_window (over, spec.trim_l, spec.trim_r) >= best.value);
                    assert_ms (Math.floor (ms / 10.0) * 10.0, ms);
                }
            }
        });

        GLib.Test.add_func ("/stats/session_stats", () => {
            double[] values = { 10000.0, 12000.0, 9000.0, 11000.0, 13000.0 };
            Solve[] solves = {};
            for (uint i = 0; i < values.length; i++) {
                Penalty? penalty = null;
                if (i == 1) {
                    penalty = Penalty.DNF;
                }
                var solve = stat_solve (values[i], penalty);
                solve.id = i + 1;
                solves += solve;
            }
            var stats = session_stats (solves);

            assert_ms (stats.times[0], 10000.0);
            assert_ms (stats.times[1], INF);
            var single = stats.best_single_ms;
            GLib.assert_true (single != null);
            assert_ms (single, 9000.0);
            assert_ms (stats.current_for (StatKind.AO5),
                       (10000.0 + 11000.0 + 13000.0) / 3.0);
            assert_ms (stats.current_for (StatKind.MO3),
                       (9000.0 + 11000.0 + 13000.0) / 3.0);
            assert_ms (stats.mean.mean,
                       (10000.0 + 9000.0 + 11000.0 + 13000.0) / 4.0);
            GLib.assert_cmpuint (stats.mean.dnf_count, GLib.CompareOperator.EQ, 1);
            GLib.assert_cmpuint (stats.mean.count, GLib.CompareOperator.EQ, 4);
            GLib.assert_true (stats.best_for (StatKind.AO5) != null);
            assert_target (stats.target_for (StatKind.SINGLE),
                           PbTarget.Kind.VALUE, 8990.0);
        });

        GLib.Test.add_func ("/stats/session_stats_long", () => {
            Solve[] solves = {};
            for (uint i = 0; i < 1001; i++) {
                var solve = stat_solve (10000.0 + (double) i * 10.0, null);
                solve.id = i + 1;
                solves += solve;
            }
            var stats = session_stats (solves);
            foreach (var kind in stat_kinds ()) {
                GLib.assert_cmpuint (kind.index (), GLib.CompareOperator.EQ,
                                     kind.index ());
            }
            assert_ms (stats.current_for (StatKind.AO1000), (10020.0 + 19990.0) / 2.0);
            GLib.assert_true (stats.best_for (StatKind.AO1000) != null);
            var best = stats.spread.best;
            var worst = stats.spread.worst;
            GLib.assert_true (best != null && worst != null);
            assert_ms (best, 10000.0);
            assert_ms (worst, 20000.0);
            GLib.assert_cmpuint (stats.spread.count, GLib.CompareOperator.EQ, 1001);
            double total = 0.0;
            foreach (var solve in solves) {
                total += solve.time_ms;
            }
            assert_ms (stats.total_ms, total);
        });

        GLib.Test.add_func ("/stats/long_window_trim", () => {
            var spec50 = window_spec (StatKind.AO50);
            GLib.assert_cmpuint (spec50.size, GLib.CompareOperator.EQ, 50);
            GLib.assert_cmpuint (spec50.trim_l, GLib.CompareOperator.EQ, 1);
            var spec1000 = window_spec (StatKind.AO1000);
            GLib.assert_cmpuint (spec1000.size, GLib.CompareOperator.EQ, 1000);
            GLib.assert_cmpuint (spec1000.trim_r, GLib.CompareOperator.EQ, 1);
        });

        GLib.Test.add_func ("/stats/one_dnf_ao50", () => {
            double[] one_dnf = {};
            for (uint i = 0; i < 50; i++) {
                one_dnf += 10000.0 + (double) i * 10.0;
            }
            one_dnf[7] = INF;
            var sorted = one_dnf.copy ();
            // sort ascending with a plain insertion sort
            for (uint i = 1; i < sorted.length; i++) {
                var value = sorted[i];
                int j = (int) i - 1;
                while (j >= 0 && sorted[j] > value) {
                    sorted[j + 1] = sorted[j];
                    j--;
                }
                sorted[j + 1] = value;
            }
            double sum = 0.0;
            for (uint i = 1; i + 1 < sorted.length; i++) {
                sum += sorted[i];
            }
            assert_ms (current_window (one_dnf, StatKind.AO50),
                       sum / (double) (sorted.length - 2));

            double[] two_dnfs = one_dnf[0:49];
            two_dnfs += INF;
            assert_ms (current_window (two_dnfs, StatKind.AO50), INF);
        });

        GLib.Test.add_func ("/stats/long_windows_prefix", () => {
            double[] times = {};
            for (uint i = 0; i < 160; i++) {
                if (i % 17 == 5) {
                    times += INF;
                } else {
                    times += 9000.0 + (double) ((i * 137) % 4000);
                }
            }
            foreach (var kind in new StatKind[] { StatKind.AO50, StatKind.AO100 }) {
                var per_solve = window_at_each (times, kind);
                for (uint index = 0; index < per_solve.length; index++) {
                    var prefix = current_window (times[0:index + 1], kind);
                    if (prefix.is_nan ()) {
                        GLib.assert_true (per_solve[index].is_nan ());
                    } else {
                        assert_ms (per_solve[index], prefix);
                    }
                }
            }
        });

        GLib.Test.add_func ("/stats/best_window_reference", () => {
            uint64 seed = 12345;
            double[] times = {};
            for (uint i = 0; i < 260; i++) {
                seed = (seed * 1103515245 + 12345) % 2147483648;
                var value = 8000.0 + Math.floor ((double) seed / 2147483648.0 * 8000.0);
                seed = (seed * 1103515245 + 12345) % 2147483648;
                if ((double) seed / 2147483648.0 < 0.08) {
                    times += INF;
                } else {
                    times += Math.floor (value / 10.0) * 10.0;
                }
            }
            foreach (var kind in stat_kinds ()) {
                var spec = window_spec (kind);
                BestWindow? reference = null;
                for (uint end = 0; end < times.length; end++) {
                    if (kind != StatKind.SINGLE && end + 1 < spec.size) {
                        continue;
                    }
                    var value = kind == StatKind.SINGLE
                        ? times[end]
                        : mean_window (times[end + 1 - spec.size : end + 1],
                                       spec.trim_l, spec.trim_r);
                    if (reference == null || value < reference.value) {
                        reference = new BestWindow (value, end);
                    }
                }
                var actual = best_window (times, kind);
                if (reference == null) {
                    GLib.assert_true (actual == null);
                } else {
                    assert_best (actual, reference.value, reference.end_index);
                }
            }
        });

        GLib.Test.add_func ("/stats/spread", () => {
            var result = spread ({ 10000.0, 12000.0, 14000.0, INF });
            var best = result.best;
            var worst = result.worst;
            var range = result.range;
            GLib.assert_true (best != null && worst != null && range != null);
            assert_ms (best, 10000.0);
            assert_ms (worst, 14000.0);
            assert_ms (range, 4000.0);
            assert_ms (result.sigma, Math.sqrt (8000000.0 / 3.0));
            GLib.assert_cmpuint (result.count, GLib.CompareOperator.EQ, 3);
        });

        GLib.Test.add_func ("/stats/spread_all_dnf", () => {
            var result = spread ({ INF, INF });
            GLib.assert_true (result.best == null);
            GLib.assert_true (result.worst == null);
            GLib.assert_true (result.range == null);
            GLib.assert_true (result.sigma.is_nan ());
            GLib.assert_cmpuint (result.count, GLib.CompareOperator.EQ, 0);
            GLib.assert_true (spread ({}).sigma.is_nan ());
        });

        GLib.Test.add_func ("/stats/spread_zero_width", () => {
            var result = spread ({ 12000.0, 12000.0 });
            var best = result.best;
            var range = result.range;
            GLib.assert_true (best != null && range != null);
            assert_ms (best, 12000.0);
            assert_ms (range, 0.0);
            assert_ms (result.sigma, 0.0);
            GLib.assert_cmpuint (result.count, GLib.CompareOperator.EQ, 2);
        });
    }
}
