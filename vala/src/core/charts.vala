//! Data for the Statistics charts: a time histogram and a trend — the Vala
//! port of `src/core/charts.rs`.
//!
//! The rules are csTimer's `distribution.js` and `trend.js` — the math, not the
//! DOM. The bin width is one tenth of the finite time range, rounded up to
//! csTimer's own step ladder (100 ms … 100 s); the trend axis snaps outward to
//! whole steps. DNFs are gaps, never points at infinity: they stay out of the
//! bins and out of every line.
//!
//! Times are effective milliseconds, so +2 and DNF already happened before this
//! module sees them.

namespace PuzzleTimer.Core {

    /// csTimer's automatic precision ladder, in milliseconds.
    private const double[] CHART_STEPS = {
        100.0, 200.0, 500.0, 1000.0, 2000.0, 5000.0, 10000.0, 20000.0,
        50000.0, 100000.0,
    };

    /// Roughly ten bins across the range, snapped to the ladder — csTimer's
    /// `getBestDiff()` with automatic precision. A range of one solve still
    /// gets the 100 ms floor rather than a zero-width bin.
    private double choose_step (double range_ms) {
        var target = range_ms / 10.0;
        foreach (var step in CHART_STEPS) {
            if (target < step) {
                return step;
            }
        }
        return CHART_STEPS[CHART_STEPS.length - 1];
    }

    public class HistogramBin : GLib.Object {
        /// Inclusive lower bound, ms.
        public double start_ms;
        /// Exclusive upper bound (except conceptually the final bin), ms.
        public double end_ms;
        public uint count;
        /// Finite solves in this bin and every earlier one.
        public uint cumulative;

        public HistogramBin (double start_ms, double end_ms, uint count,
                             uint cumulative) {
            this.start_ms = start_ms;
            this.end_ms = end_ms;
            this.count = count;
            this.cumulative = cumulative;
        }
    }

    public class Histogram : GLib.Object {
        public HistogramBin[] bins;
        public double step_ms;
        /// Finite solves represented by the bins.
        public uint total;
        public uint dnf_count;

        public Histogram (HistogramBin[] bins, double step_ms, uint total,
                          uint dnf_count) {
            this.bins = bins;
            this.step_ms = step_ms;
            this.total = total;
            this.dnf_count = dnf_count;
        }
    }

    /// Count finite times into equal bins. The bins run from the bin containing
    /// the best time to the bin containing the worst, including empty bins in
    /// between so a gap in the distribution is visible. Null when the session
    /// has no finite solve at all.
    public Histogram? histogram (double[] times) {
        var best = double.INFINITY;
        var worst = -double.INFINITY;
        uint total = 0;
        uint dnf_count = 0;

        foreach (var time in times) {
            if (!time.is_finite ()) {
                dnf_count++;
                continue;
            }
            total++;
            if (time < best) {
                best = time;
            }
            if (time > worst) {
                worst = time;
            }
        }
        if (total == 0) {
            return null;
        }

        var step_ms = choose_step (worst - best);
        var first = (int64) Math.floor (best / step_ms);
        var last = (int64) Math.floor (worst / step_ms);

        HistogramBin[] bins = {};
        uint cumulative = 0;
        for (int64 index = first; index <= last; index++) {
            uint count = 0;
            foreach (var time in times) {
                if (time.is_finite () && (int64) Math.floor (time / step_ms) == index) {
                    count++;
                }
            }
            cumulative += count;
            bins += new HistogramBin ((double) index * step_ms,
                                      (double) (index + 1) * step_ms,
                                      count, cumulative);
        }
        return new Histogram (bins, step_ms, total, dnf_count);
    }

    /// A point in chart space: `x` and `y` are both 0 (left/bottom) to 1.
    public struct TrendPoint {
        public double x;
        public double y;
    }

    public class TrendSeries : GLib.Object {
        public StatKind kind;
        public TrendPoint[] points;

        public TrendSeries (StatKind kind, TrendPoint[] points) {
            this.kind = kind;
            this.points = points;
        }
    }

    public struct TrendTick {
        public double value_ms;
        /// Vertical position, 0 at the bottom of the plot and 1 at the top.
        public double y;
    }

    public class Trend : GLib.Object {
        /// Single, ao5, ao12 — in that draw order.
        public TrendSeries[] series;
        public TrendTick[] ticks;
        public double plot_min_ms;
        public double plot_max_ms;
        public double step_ms;
        /// All solves, DNFs included (the x axis counts them).
        public uint count;
        public uint dnf_count;

        public Trend (TrendSeries[] series, TrendTick[] ticks, double plot_min_ms,
                      double plot_max_ms, double step_ms, uint count,
                      uint dnf_count) {
            this.series = series;
            this.ticks = ticks;
            this.plot_min_ms = plot_min_ms;
            this.plot_max_ms = plot_max_ms;
            this.step_ms = step_ms;
            this.count = count;
            this.dnf_count = dnf_count;
        }
    }

    /// The trend chart's series and value axis. X is solve order: 0 is the
    /// oldest solve and 1 the newest, so a DNF leaves a horizontal gap rather
    /// than a spike. The ao5/ao12 points sit at the *last* solve of their
    /// window, the same x the solve list gives that average.
    public Trend? trend (double[] times) {
        var best = double.INFINITY;
        var worst = -double.INFINITY;
        uint count = 0;
        uint dnf_count = 0;

        foreach (var time in times) {
            if (!time.is_finite ()) {
                dnf_count++;
                continue;
            }
            count++;
            if (time < best) {
                best = time;
            }
            if (time > worst) {
                worst = time;
            }
        }
        if (count == 0) {
            return null;
        }

        var step_ms = choose_step (worst - best);
        var plot_min_ms = Math.floor (best / step_ms) * step_ms;
        var plot_max_ms = Math.ceil (worst / step_ms) * step_ms;
        if (plot_max_ms == plot_min_ms) {
            plot_max_ms = plot_min_ms + step_ms;
        }
        var height_ms = plot_max_ms - plot_min_ms;

        var total = times.length;
        double x_at (uint index) {
            return total <= 1 ? 0.5 : (double) index / (double) (total - 1);
        }
        double y_at (double value) {
            var y = (value - plot_min_ms) / height_ms;
            return y < 0.0 ? 0.0 : (y > 1.0 ? 1.0 : y);
        }

        TrendPoint[] raw = {};
        for (uint index = 0; index < times.length; index++) {
            if (times[index].is_finite ()) {
                raw += TrendPoint () { x = x_at (index), y = y_at (times[index]) };
            }
        }

        TrendSeries[] series = { new TrendSeries (StatKind.SINGLE, raw) };
        foreach (var kind in new StatKind[] { StatKind.AO5, StatKind.AO12 }) {
            var values = window_at_each (times, kind);
            TrendPoint[] points = {};
            for (uint index = 0; index < values.length; index++) {
                if (values[index].is_finite ()) {
                    points += TrendPoint () {
                        x = x_at (index), y = y_at (values[index]),
                    };
                }
            }
            series += new TrendSeries (kind, points);
        }

        TrendTick[] ticks = {};
        var value_ms = plot_min_ms;
        while (value_ms <= plot_max_ms) {
            ticks += TrendTick () {
                value_ms = value_ms,
                y = (value_ms - plot_min_ms) / height_ms,
            };
            value_ms += step_ms;
        }
        return new Trend (series, ticks, plot_min_ms, plot_max_ms, step_ms,
                          count, dnf_count);
    }
}
