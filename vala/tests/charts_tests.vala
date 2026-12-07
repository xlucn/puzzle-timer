namespace PuzzleTimer.Tests {

    using PuzzleTimer.Core;

    private const double CHART_INF = double.INFINITY;

    private void assert_point (TrendPoint point, double x, double y) {
        GLib.assert_cmpfloat (point.x, GLib.CompareOperator.EQ, x);
        GLib.assert_cmpfloat (point.y, GLib.CompareOperator.EQ, y);
    }

    public static void add_charts_tests () {
        GLib.Test.add_func ("/charts/bins_finite_times_on_step_ladder", () => {
            // best 1000, worst 3900 → range 2900 → 290 ms target → 500 ms step.
            var chart = histogram ({ 1000.0, 1100.0, 3900.0 });
            GLib.assert_true (chart != null);
            GLib.assert_cmpfloat (chart.step_ms, GLib.CompareOperator.EQ, 500.0);
            GLib.assert_cmpuint (chart.bins.length, GLib.CompareOperator.EQ, 6);
            double[] starts = { 1000.0, 1500.0, 2000.0, 2500.0, 3000.0, 3500.0 };
            uint[] counts = { 2, 0, 0, 0, 0, 1 };
            uint[] cumulative = { 2, 2, 2, 2, 2, 3 };
            for (uint i = 0; i < 6; i++) {
                GLib.assert_cmpfloat (chart.bins[i].start_ms,
                                      GLib.CompareOperator.EQ, starts[i]);
                GLib.assert_cmpuint (chart.bins[i].count,
                                     GLib.CompareOperator.EQ, counts[i]);
                GLib.assert_cmpuint (chart.bins[i].cumulative,
                                     GLib.CompareOperator.EQ, cumulative[i]);
            }
            GLib.assert_cmpuint (chart.total, GLib.CompareOperator.EQ, 3);
            GLib.assert_cmpuint (chart.dnf_count, GLib.CompareOperator.EQ, 0);
        });

        GLib.Test.add_func ("/charts/keeps_dnfs_out_of_the_bins", () => {
            var chart = histogram ({ 1000.0, CHART_INF, CHART_INF });
            GLib.assert_true (chart != null);
            GLib.assert_cmpuint (chart.bins.length, GLib.CompareOperator.EQ, 1);
            GLib.assert_cmpfloat (chart.bins[0].start_ms, GLib.CompareOperator.EQ, 1000.0);
            GLib.assert_cmpfloat (chart.bins[0].end_ms, GLib.CompareOperator.EQ, 1100.0);
            GLib.assert_cmpuint (chart.bins[0].count, GLib.CompareOperator.EQ, 1);
            GLib.assert_cmpuint (chart.bins[0].cumulative, GLib.CompareOperator.EQ, 1);
            GLib.assert_cmpuint (chart.total, GLib.CompareOperator.EQ, 1);
            GLib.assert_cmpuint (chart.dnf_count, GLib.CompareOperator.EQ, 2);
        });

        GLib.Test.add_func ("/charts/none_when_every_solve_is_a_dnf", () => {
            GLib.assert_true (histogram ({ CHART_INF, CHART_INF }) == null);
            GLib.assert_true (histogram ({}) == null);
        });

        GLib.Test.add_func ("/charts/falls_back_to_100_ms_floor", () => {
            var chart = histogram ({ 12340.0 });
            GLib.assert_true (chart != null);
            GLib.assert_cmpfloat (chart.step_ms, GLib.CompareOperator.EQ, 100.0);
            GLib.assert_cmpuint (chart.bins.length, GLib.CompareOperator.EQ, 1);
            GLib.assert_cmpuint (chart.bins[0].count, GLib.CompareOperator.EQ, 1);
        });

        GLib.Test.add_func ("/charts/caps_a_wide_range_at_100_s", () => {
            var chart = histogram ({ 0.0, 5000000.0 });
            GLib.assert_true (chart != null);
            GLib.assert_cmpfloat (chart.step_ms, GLib.CompareOperator.EQ, 100000.0);
            GLib.assert_cmpuint (chart.bins.length, GLib.CompareOperator.EQ, 51);
        });

        GLib.Test.add_func ("/charts/trend_normalizes_singles", () => {
            var chart = trend ({ 1000.0, 1500.0, 2000.0, 2500.0, 3000.0, 3500.0 });
            GLib.assert_true (chart != null);
            GLib.assert_cmpfloat (chart.step_ms, GLib.CompareOperator.EQ, 500.0);
            GLib.assert_cmpfloat (chart.plot_min_ms, GLib.CompareOperator.EQ, 1000.0);
            GLib.assert_cmpfloat (chart.plot_max_ms, GLib.CompareOperator.EQ, 3500.0);
            GLib.assert_cmpuint (chart.ticks.length, GLib.CompareOperator.EQ, 6);
            double[] tick_values = { 1000.0, 1500.0, 2000.0, 2500.0, 3000.0, 3500.0 };
            for (uint i = 0; i < 6; i++) {
                GLib.assert_cmpfloat (chart.ticks[i].value_ms,
                                      GLib.CompareOperator.EQ, tick_values[i]);
            }

            GLib.assert_true (chart.series[0].kind == StatKind.SINGLE);
            GLib.assert_cmpuint (chart.series[0].points.length,
                                 GLib.CompareOperator.EQ, 6);
            for (uint i = 0; i < 6; i++) {
                var expected = (double) i / 5.0;
                assert_point (chart.series[0].points[i], expected, expected);
            }

            GLib.assert_true (chart.series[1].kind == StatKind.AO5);
            GLib.assert_cmpuint (chart.series[1].points.length,
                                 GLib.CompareOperator.EQ, 2);
            assert_point (chart.series[1].points[0], 0.8, 0.4);
            assert_point (chart.series[1].points[1], 1.0, 0.6);
            GLib.assert_cmpuint (chart.series[2].points.length,
                                 GLib.CompareOperator.EQ, 0);
        });

        GLib.Test.add_func ("/charts/trend_leaves_dnfs_as_gaps", () => {
            var chart = trend ({ 1000.0, CHART_INF, 3000.0 });
            GLib.assert_true (chart != null);
            GLib.assert_cmpuint (chart.series[0].points.length,
                                 GLib.CompareOperator.EQ, 2);
            assert_point (chart.series[0].points[0], 0.0, 0.0);
            assert_point (chart.series[0].points[1], 1.0, 1.0);
            GLib.assert_cmpuint (chart.dnf_count, GLib.CompareOperator.EQ, 1);
        });

        GLib.Test.add_func ("/charts/trend_plots_one_solve_in_the_middle", () => {
            var chart = trend ({ 12340.0 });
            GLib.assert_true (chart != null);
            GLib.assert_cmpuint (chart.series[0].points.length,
                                 GLib.CompareOperator.EQ, 1);
            assert_point (chart.series[0].points[0], 0.5, 0.4);
            GLib.assert_cmpfloat (chart.plot_min_ms, GLib.CompareOperator.EQ, 12300.0);
            GLib.assert_cmpfloat (chart.plot_max_ms, GLib.CompareOperator.EQ, 12400.0);
        });

        GLib.Test.add_func ("/charts/trend_none_when_every_solve_is_a_dnf", () => {
            GLib.assert_true (trend ({ CHART_INF }) == null);
        });
    }
}
