//! Session statistics: window averages, bests, mean, PB target — the Vala
//! port of `src/core/stats.rs`.
//!
//! Pure code: no GTK, no IO, no clock. The rules are csTimer's `timestat.js`:
//! DNF as ∞ so it sorts last and poisons an average only when it survives
//! trimming (WCA 9f8–9f9), trim [1,1] for every aoN, no trim for mo3 (any DNF
//! → DNF, WCA 9f10), session mean over non-DNF solves only.
//!
//! Units: everything is *effective* milliseconds — the caller maps solves
//! through `effective_ms` first, so +2 and DNF are already folded in and DNF
//! is `double.INFINITY`.

namespace PuzzleTimer.Core {

    private delegate double MeanWith (double x);

    /// The averages we show. `SINGLE` is a "window" of size 1 for the dialog.
    public enum StatKind {
        SINGLE,
        MO3,
        AO5,
        AO12,
        AO50,
        AO100,
        AO1000;

        /// Position of the kind in `stat_kinds`; also its array index in
        /// `SessionStats`.
        public uint index () {
            switch (this) {
            case SINGLE:
                return 0;
            case MO3:
                return 1;
            case AO5:
                return 2;
            case AO12:
                return 3;
            case AO50:
                return 4;
            case AO100:
                return 5;
            default:
                return 6;
            }
        }

        /// The stable id used by persistent preferences and the UI.
        public string id () {
            switch (this) {
            case SINGLE:
                return "single";
            case MO3:
                return "mo3";
            case AO5:
                return "ao5";
            case AO12:
                return "ao12";
            case AO50:
                return "ao50";
            case AO100:
                return "ao100";
            default:
                return "ao1000";
            }
        }

        public static StatKind? from_id (string? text) {
            switch (text) {
            case "single":
                return SINGLE;
            case "mo3":
                return MO3;
            case "ao5":
                return AO5;
            case "ao12":
                return AO12;
            case "ao50":
                return AO50;
            case "ao100":
                return AO100;
            case "ao1000":
                return AO1000;
            default:
                return null;
            }
        }
    }

    /// Every kind, shortest window first — the dialog's row order.
    public StatKind[] stat_kinds () {
        return { StatKind.SINGLE, StatKind.MO3, StatKind.AO5, StatKind.AO12,
                 StatKind.AO50, StatKind.AO100, StatKind.AO1000 };
    }

    public const uint STAT_COUNT = 7;

    public struct WindowSpec {
        /// Solves in the window.
        public uint size;
        /// Best and worst dropped from each end (WCA 9f8: [1,1] for every aoN).
        public uint trim_l;
        public uint trim_r;
    }

    public WindowSpec window_spec (StatKind kind) {
        switch (kind) {
        case StatKind.SINGLE:
            return WindowSpec () { size = 1, trim_l = 0, trim_r = 0 };
        case StatKind.MO3:
            // mo3 is the plain mean of three: no trimming, so any DNF poisons it.
            return WindowSpec () { size = 3, trim_l = 0, trim_r = 0 };
        case StatKind.AO5:
            return WindowSpec () { size = 5, trim_l = 1, trim_r = 1 };
        case StatKind.AO12:
            return WindowSpec () { size = 12, trim_l = 1, trim_r = 1 };
        case StatKind.AO50:
            return WindowSpec () { size = 50, trim_l = 1, trim_r = 1 };
        case StatKind.AO100:
            return WindowSpec () { size = 100, trim_l = 1, trim_r = 1 };
        default:
            return WindowSpec () { size = 1000, trim_l = 1, trim_r = 1 };
        }
    }

    /// The scored times of a session, in order — the input to everything below.
    public double[] effective_times (Solve[] solves) {
        double[] times = {};
        foreach (var solve in solves) {
            times += effective_ms (solve.time_ms, solve.penalty);
        }
        return times;
    }

    /// Copy and sort ascending. DNFs are ∞ and land at the right end; the
    /// windows are at most 1000 solves, so an insertion sort is plenty.
    private double[] sorted_copy (double[] values) {
        var sorted = values.copy ();
        for (uint i = 1; i < sorted.length; i++) {
            var value = sorted[i];
            int j = (int) i - 1;
            while (j >= 0 && sorted[j] > value) {
                sorted[j + 1] = sorted[j];
                j--;
            }
            sorted[j + 1] = value;
        }
        return sorted;
    }

    /// Mean of `values` after dropping `trim_l` smallest and `trim_r` largest.
    ///
    /// Sorted ascending, ∞ lands at the right end, so "did a DNF survive
    /// trimming" is exactly "is an ∞ inside the kept span". Returns NaN only
    /// when the kept span is empty (our specs never do that).
    public double mean_window (double[] values, uint trim_l, uint trim_r) {
        if (values.length == 0) {
            return double.NAN;
        }
        var sorted = sorted_copy (values);
        uint end = sorted.length > trim_r ? sorted.length - trim_r : 0;
        uint start = trim_l < end ? trim_l : end;
        if (start >= end) {
            return double.NAN;
        }
        double sum = 0.0;
        for (uint i = start; i < end; i++) {
            if (!sorted[i].is_finite ()) {
                return double.INFINITY;
            }
            sum += sorted[i];
        }
        return sum / (double) (end - start);
    }

    /// The current value of a window — the last `size` solves (what the strip
    /// under the timer shows). NaN while the session is too short.
    public double current_window (double[] times, StatKind kind) {
        var spec = window_spec (kind);
        if (kind == StatKind.SINGLE) {
            return times.length == 0 ? double.NAN : times[times.length - 1];
        }
        if (times.length < spec.size) {
            return double.NAN;
        }
        var tail = times[times.length - spec.size : times.length];
        return mean_window (tail, spec.trim_l, spec.trim_r);
    }

    /// Index of the first element ≥ `value` (Infinity sorts last).
    private uint lower_bound (double[] values, double value) {
        uint low = 0;
        uint high = values.length;
        while (low < high) {
            uint mid = (low + high) / 2;
            if (values[mid] < value) {
                low = mid + 1;
            } else {
                high = mid;
            }
        }
        return low;
    }

    // Vala 0.56 does not reallocate on `array.length = n` (only `+=` grows),
    // so a resize is an explicit copy into a `new` array.
    private void array_insert (ref double[] values, int index, double value) {
        int old_length = values.length;
        var grown = new double[old_length + 1];
        for (int i = 0; i < index; i++) {
            grown[i] = values[i];
        }
        grown[index] = value;
        for (int i = index; i < old_length; i++) {
            grown[i + 1] = values[i];
        }
        values = grown;
    }

    private void array_remove_at (ref double[] values, int index) {
        int old_length = values.length;
        var shrunk = new double[old_length - 1];
        for (int i = 0; i < index; i++) {
            shrunk[i] = values[i];
        }
        for (int i = index + 1; i < old_length; i++) {
            shrunk[i - 1] = values[i];
        }
        values = shrunk;
    }

    /// A sliding window kept in ascending order, with its trimmed mean
    /// readable in O(1) from the running sums.
    private class SortedWindow : GLib.Object {
        public double[] values = {};
        private double finite_sum = 0.0;
        private uint infinity_count = 0;
        private uint trim_l;
        private uint trim_r;

        public SortedWindow (uint trim_l, uint trim_r) {
            this.trim_l = trim_l;
            this.trim_r = trim_r;
        }

        public void add (double value) {
            var index = lower_bound (values, value);
            array_insert (ref values, (int) index, value);
            if (value.is_finite ()) {
                finite_sum += value;
            } else {
                infinity_count++;
            }
        }

        public void remove (double value) {
            var index = lower_bound (values, value);
            if (index >= values.length) {
                return;
            }
            array_remove_at (ref values, (int) index);
            if (value.is_finite ()) {
                finite_sum -= value;
            } else {
                infinity_count--;
            }
        }

        public double mean () {
            int64 kept = (int64) values.length - (int64) trim_l - (int64) trim_r;
            if (kept <= 0) {
                return double.NAN;
            }
            if (infinity_count > trim_r) {
                return double.INFINITY;
            }
            double sum = finite_sum;
            for (uint i = 0; i < trim_l; i++) {
                if (values[i].is_finite ()) {
                    sum -= values[i];
                }
            }
            for (uint i = values.length - trim_r; i < values.length; i++) {
                if (values[i].is_finite ()) {
                    sum -= values[i];
                }
            }
            return sum / (double) kept;
        }
    }

    /// The value of `kind` **as of each solve**: `out[i]` is the window
    /// *ending* at `times[i]`. NaN until the window has filled.
    public double[] window_at_each (double[] times, StatKind kind) {
        var spec = window_spec (kind);
        if (kind == StatKind.SINGLE) {
            return times.copy ();
        }
        var out = new double[times.length];
        for (uint i = 0; i < out.length; i++) {
            out[i] = double.NAN;
        }
        if (times.length < spec.size) {
            return out;
        }

        var window = new SortedWindow (spec.trim_l, spec.trim_r);
        for (uint end = 0; end < times.length; end++) {
            window.add (times[end]);
            if (end >= spec.size) {
                window.remove (times[end - spec.size]);
            }
            if (end + 1 >= spec.size) {
                out[end] = window.mean ();
            }
        }
        return out;
    }

    /// The best (smallest) completed window, with the index of its last solve.
    public class BestWindow : GLib.Object {
        // Plain fields, not properties: a window value can be ∞ and GObject
        // rejects a non-finite gdouble for a construct property.
        public double value;
        public uint end_index;

        public BestWindow (double value, uint end_index) {
            this.value = value;
            this.end_index = end_index;
        }
    }

    /// A single's first solve is "the best so far" even when it is a DNF.
    public BestWindow? best_window (double[] times, StatKind kind) {
        double best = double.INFINITY;
        BestWindow? found = null;
        var values = window_at_each (times, kind);
        for (uint index = 0; index < values.length; index++) {
            var value = values[index];
            if (value.is_nan ()) {
                continue;
            }
            if (found == null || value < best) {
                best = value;
                found = new BestWindow (best, index);
            }
        }
        return found;
    }

    /// Best single (finite) time, or null when there is no finite solve.
    public double? best_single (double[] times) {
        double best = double.INFINITY;
        foreach (var value in times) {
            if (value < best) {
                best = value;
            }
        }
        if (!best.is_finite ()) {
            return null;
        }
        return best;
    }

    public struct SessionMean {
        /// Mean of the non-DNF solves; NaN when every solve is a DNF (or none).
        public double mean;
        public uint dnf_count;
        /// Solves that count towards the mean (total minus DNFs).
        public uint count;
    }

    /// The session mean: non-DNF effective times ÷ their count, plus how many
    /// DNFs there are.
    public SessionMean session_mean (double[] times) {
        double sum = 0.0;
        uint count = 0;
        uint dnf_count = 0;
        foreach (var value in times) {
            if (value.is_finite ()) {
                sum += value;
                count++;
            } else {
                dnf_count++;
            }
        }
        return SessionMean () {
            mean = count > 0 ? sum / (double) count : double.NAN,
            dnf_count = dnf_count,
            count = count,
        };
    }

    /// Spread and consistency over the *finite* effective times.
    public struct Spread {
        /// Fastest finite effective time; null when every solve is a DNF.
        public double? best;
        /// Slowest finite effective time; null likewise.
        public double? worst;
        /// worst − best, for one number that says how wide the range is.
        public double? range;
        /// Population standard deviation over the finite times; NaN if none.
        public double sigma;
        public uint count;
    }

    public Spread spread (double[] times) {
        double best = double.INFINITY;
        double worst = -double.INFINITY;
        uint count = 0;
        double sum = 0.0;
        foreach (var value in times) {
            if (!value.is_finite ()) {
                continue;
            }
            count++;
            sum += value;
            if (value < best) {
                best = value;
            }
            if (value > worst) {
                worst = value;
            }
        }
        if (count == 0) {
            return Spread () {
                best = null, worst = null, range = null,
                sigma = double.NAN, count = 0,
            };
        }
        var mean = sum / (double) count;
        double squares = 0.0;
        foreach (var value in times) {
            if (value.is_finite ()) {
                squares += (value - mean) * (value - mean);
            }
        }
        return Spread () {
            best = best,
            worst = worst,
            range = worst - best,
            sigma = Math.sqrt (squares / (double) count),
            count = count,
        };
    }

    /// What the next solve must score to break a record.
    public class PbTarget : GLib.Object {
        public enum Kind {
            VALUE,
            ALWAYS,
            NEVER,
            NONE,
        }

        public Kind kind;
        public double value;

        public PbTarget (Kind kind, double value = 0.0) {
            this.kind = kind;
            this.value = value;
        }

        public static PbTarget none () {
            return new PbTarget (Kind.NONE);
        }

        public static PbTarget always () {
            return new PbTarget (Kind.ALWAYS);
        }

        public static PbTarget never () {
            return new PbTarget (Kind.NEVER);
        }

        public static PbTarget from_value (double ms) {
            return new PbTarget (Kind.VALUE, ms);
        }
    }

    /// Smallest multiple of 10 that is ≥ `value` (clamped at 0).
    private double ceil10 (double value) {
        var rounded = Math.ceil (value / 10.0) * 10.0;
        return rounded > 0.0 ? rounded : 0.0;
    }

    public PbTarget pb_target (double[] times, StatKind kind) {
        var spec = window_spec (kind);
        var best = best_window (times, kind);
        if (best == null) {
            return PbTarget.none ();
        }

        if (kind == StatKind.SINGLE) {
            if (!best.value.is_finite ()) {
                return PbTarget.always (); // every solve so far is a DNF
            }
            if (best.value <= 0.0) {
                return PbTarget.never ();
            }
            return PbTarget.from_value (best.value - 10.0);
        }

        // The window the next solve will complete: the current last `size - 1`
        // solves (the oldest of today's last window drops out).
        uint kept_start = times.length > spec.size - 1
            ? times.length - (spec.size - 1)
            : 0;
        var kept = times[kept_start : times.length];
        MeanWith mean_with = (x) => {
            double[] values = kept.copy ();
            values += x;
            return mean_window (values, spec.trim_l, spec.trim_r);
        };

        if (!best.value.is_finite ()) {
            return mean_with (0.0).is_finite ()
                ? PbTarget.always ()
                : PbTarget.never ();
        }

        if (mean_with (double.INFINITY) < best.value) {
            return PbTarget.always ();
        }
        if (mean_with (0.0) >= best.value) {
            return PbTarget.never ();
        }

        double kept_max = 0.0;
        foreach (var value in kept) {
            if (value.is_finite () && value > kept_max) {
                kept_max = value;
            }
        }
        var neff = (double) (spec.size - spec.trim_l - spec.trim_r);
        var hi_a = ceil10 (kept_max + 10.0);
        var hi_b = ceil10 (neff * best.value + 10.0);
        var hi = hi_a > hi_b ? hi_a : hi_b;

        int64 low_ticks = 0; // P(low_ticks * 10) is known true
        int64 high_ticks = (int64) Math.floor (hi / 10.0 + 0.5);
        while (low_ticks + 1 < high_ticks) {
            var mid_ticks = low_ticks + (high_ticks - low_ticks) / 2;
            if (mean_with ((double) mid_ticks * 10.0) < best.value) {
                low_ticks = mid_ticks;
            } else {
                high_ticks = mid_ticks;
            }
        }
        var answer = mean_with ((double) high_ticks * 10.0) < best.value
            ? high_ticks
            : low_ticks;
        return PbTarget.from_value ((double) answer * 10.0);
    }

    /// Everything the Statistics dialog and the strip need, in one pass.
    public class SessionStats : GLib.Object {
        public double[] times;
        /// Current value per kind; NaN while incomplete. Index by `index()`.
        public double[] current;
        /// Best value per kind and the solve it ends at.
        public BestWindow?[] best;
        public PbTarget[] target;
        public SessionMean mean;
        public double? best_single_ms;
        public Spread spread;
        /// Sum of the measured times of every solve, DNFs included.
        public double total_ms;

        public SessionStats (double[] times, double[] current, BestWindow?[] best,
                             PbTarget[] target, SessionMean mean,
                             double? best_single_ms, Spread spread,
                             double total_ms) {
            this.times = times;
            this.current = current;
            this.best = best;
            this.target = target;
            this.mean = mean;
            this.best_single_ms = best_single_ms;
            this.spread = spread;
            this.total_ms = total_ms;
        }

        public double current_for (StatKind kind) {
            return current[kind.index ()];
        }

        public BestWindow? best_for (StatKind kind) {
            return best[kind.index ()];
        }

        public PbTarget target_for (StatKind kind) {
            return target[kind.index ()];
        }
    }

    public SessionStats session_stats (Solve[] solves) {
        var times = effective_times (solves);
        var current = new double[(int) STAT_COUNT];
        BestWindow?[] best = new BestWindow?[STAT_COUNT];
        PbTarget[] target = new PbTarget[STAT_COUNT];
        foreach (var kind in stat_kinds ()) {
            var index = kind.index ();
            current[index] = current_window (times, kind);
            best[index] = best_window (times, kind);
            target[index] = pb_target (times, kind);
        }
        double total_ms = 0.0;
        foreach (var solve in solves) {
            if (solve.time_ms.is_finite ()) {
                total_ms += solve.time_ms;
            }
        }
        return new SessionStats (times, current, best, target,
                                 session_mean (times), best_single (times),
                                 spread (times), total_ms);
    }
}
