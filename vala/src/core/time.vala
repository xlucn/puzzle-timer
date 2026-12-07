//! Time formatting and penalty maths — the Vala port of `src/core/time.rs`.
//!
//! Pure code: no GTK, no IO. The truncation rules matter: a timer must never
//! display a time faster than the one measured, and WCA results are scored to
//! centiseconds.

namespace PuzzleTimer.Core {

    /// WCA +2 penalty, in milliseconds.
    public const double PLUS2_MS = 2000.0;

    /// A WCA penalty on a solve. No value means the solve is OK.
    public enum Penalty {
        PLUS2,
        DNF;

        public string to_json () {
            return this == PLUS2 ? "plus2" : "dnf";
        }

        public static Penalty? from_json (string? text) {
            switch (text) {
            case "plus2":
                return PLUS2;
            case "dnf":
                return DNF;
            default:
                return null;
            }
        }
    }

    /// The time a solve is *scored* at, in milliseconds.
    ///
    /// DNF is `double.INFINITY`, which sorts last and poisons an average only
    /// when it survives trimming — the same trick the TypeScript version used.
    public double effective_ms (double time_ms, Penalty? penalty) {
        if (penalty == Penalty.DNF) {
            return double.INFINITY;
        }
        if (penalty == Penalty.PLUS2) {
            return Math.floor ((time_ms + PLUS2_MS) / 10.0) * 10.0;
        }
        return Math.floor (time_ms / 10.0) * 10.0;
    }

    /// One solve as written in the list, the footer or the timer result.
    public string format_solve (double time_ms, Penalty? penalty) {
        if (penalty == Penalty.DNF) {
            return "DNF";
        }
        var scored = format_time (effective_ms (time_ms, penalty), false);
        return penalty == Penalty.PLUS2 ? scored + "+" : scored;
    }

    /// An average or mean: rounded to the nearest hundredth, because an average
    /// does not always land on a whole centisecond.
    public string format_average (double ms) {
        if (ms.is_nan ()) {
            return "DNF";
        }
        if (!ms.is_finite ()) {
            return ms > 0.0 ? "DNF" : "0.00";
        }
        // Rust's f64::round is half away from zero; averages are never negative.
        return format_time (Math.floor (ms / 10.0 + 0.5) * 10.0, false);
    }

    /// The timer display: truncated, never rounded up.
    public string format_time (double ms, bool use_ms) {
        if (!ms.is_finite () || ms < 0.0) {
            ms = 0.0;
        }

        uint units_per_second = use_ms ? 1000 : 100;
        double ms_per_unit = 1000.0 / (double) units_per_second;

        uint64 total_units = (uint64) Math.floor (ms / ms_per_unit);
        uint fraction = (uint) (total_units % units_per_second);
        uint64 total_seconds = total_units / units_per_second;
        uint seconds = (uint) (total_seconds % 60);
        uint64 minutes = total_seconds / 60;

        string fraction_str = use_ms
            ? "%03u".printf (fraction)
            : "%02u".printf (fraction);
        string seconds_str = "%02u".printf (seconds);

        if (minutes > 0) {
            return "%llu:%s.%s".printf (minutes, seconds_str, fraction_str);
        }
        return "%u.%s".printf (seconds, fraction_str);
    }

    /// Wall-clock stamp for the solve list:
    ///
    ///     same day    → "14:32"
    ///     earlier     → "09-30 14:32"
    ///     other year  → "2025-12-31 14:32"
    ///
    /// Local time, and the day is only spelled out when it is not today. `0`
    /// is the import's "unknown" (a csTimer row without a date), so it reads as
    /// no timestamp rather than as 1970.
    public string format_timestamp (double epoch_ms, double now) {
        if (!epoch_ms.is_finite () || epoch_ms <= 0.0) {
            return "";
        }
        var then = civil_time (epoch_ms);
        var today = civil_time (now);
        var clock = "%02u:%02u".printf (then.hour, then.minute);

        if (then.year == today.year && then.month == today.month && then.day == today.day) {
            return clock;
        }
        var date = "%02u-%02u".printf (then.month, then.day);
        if (then.year == today.year) {
            return "%s %s".printf (date, clock);
        }
        return "%04d-%s %s".printf (then.year, date, clock);
    }

    /// The complete wall-clock stamp for the edit dialog: year to second,
    /// always spelled out — `2026-10-01 22:49:58`. Local time, no "today"
    /// elision.
    public string format_full_timestamp (double epoch_ms) {
        if (!epoch_ms.is_finite () || epoch_ms <= 0.0) {
            return "";
        }
        var then = civil_time (epoch_ms);
        return "%04d-%02u-%02u %02u:%02u:%02u".printf (
            then.year, then.month, then.day, then.hour, then.minute, then.second
        );
    }

    /// WCA inspection readout: 15…1 seconds left, then `+2`, then `DNF`.
    public string format_inspection (double elapsed_ms) {
        if (elapsed_ms >= 17000.0) {
            return "DNF";
        }
        if (elapsed_ms >= 15000.0) {
            return "+2";
        }
        var remaining = Math.ceil ((15000.0 - (elapsed_ms > 0.0 ? elapsed_ms : 0.0)) / 1000.0);
        if (remaining.is_nan ()) {
            remaining = 15.0;
        }
        return "%.0f".printf (remaining > 15.0 ? 15.0 : remaining);
    }
}
