//! Local calendar-day arithmetic — the Vala port of `src/core/calendar.rs`.
//!
//! The v0.3.0 app got its civil-time rules from JavaScript's `Date`, i.e. from
//! the C library's local-time conversion. `GLib.DateTime` wraps the same
//! platform conversion, so day boundaries, DST and field normalisation behave
//! as they did. Everything is epoch milliseconds; `0` is the import's "unknown
//! date" and is the caller's business, not this module's.

namespace PuzzleTimer.Core {

    /// Local civil time at an instant: the fields a date formatter needs.
    public struct CivilTime {
        public int year;
        /// 1-based.
        public uint month;
        public uint day;
        public uint hour;
        public uint minute;
        public uint second;
        /// 0 = Sunday, like JavaScript's `Date#getDay`.
        public uint weekday;
    }

    private GLib.TimeZone local_zone () {
        return new GLib.TimeZone.local ();
    }

    /// The local civil time at `epoch_ms`.
    public CivilTime civil_time (double epoch_ms) {
        // Seconds since the epoch, rounded down: a timestamp at 23:59:59.999
        // is still that day.
        var seconds = (int64) Math.floor (epoch_ms / 1000.0);
        var dt = new GLib.DateTime.from_unix_local (seconds);
        if (dt == null) {
            return CivilTime () {
                year = 1970, month = 1, day = 1, hour = 0, minute = 0,
                second = 0, weekday = 4,
            };
        }
        return CivilTime () {
            year = dt.get_year (),
            month = (uint) dt.get_month (),
            day = (uint) dt.get_day_of_month (),
            hour = (uint) dt.get_hour (),
            minute = (uint) dt.get_minute (),
            second = (uint) dt.get_second (),
            // GDateTime: 1 = Monday … 7 = Sunday. JavaScript: 0 = Sunday.
            weekday = (uint) (dt.get_day_of_week () % 7),
        };
    }

    /// Local midnight of the day `epoch_ms` falls in, in epoch milliseconds.
    public double day_start (double epoch_ms) {
        var civil = civil_time (epoch_ms);
        var dt = new GLib.DateTime (
            local_zone (), civil.year, (int) civil.month, (int) civil.day,
            0, 0, 0.0
        );
        if (dt == null) {
            return 0.0;
        }
        return (double) dt.to_unix () * 1000.0;
    }

    /// `YYYY-MM-DD` for the local day of `epoch_ms`; also the sort key.
    public string day_key (double epoch_ms) {
        var civil = civil_time (epoch_ms);
        return "%04d-%02u-%02u".printf (civil.year, civil.month, civil.day);
    }

    /// Local midnight `delta` days from `start_ms`, DST-safe: the calendar day
    /// is stepped, never a constant 24 hours.
    public double shift_days (double start_ms, int delta) {
        var civil = civil_time (start_ms);
        var dt = new GLib.DateTime (
            local_zone (), civil.year, (int) civil.month, (int) civil.day,
            0, 0, 0.0
        );
        if (dt == null) {
            return 0.0;
        }
        var shifted = dt.add_days (delta);
        if (shifted == null) {
            return 0.0;
        }
        return (double) shifted.to_unix () * 1000.0;
    }

    /// Weekday of the local day, 0 = Sunday (JavaScript's `Date#getDay`).
    public uint weekday (double epoch_ms) {
        return civil_time (epoch_ms).weekday;
    }
}
