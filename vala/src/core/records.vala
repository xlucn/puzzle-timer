//! The improvement history behind each personal best — the Vala port of
//! `src/core/records.rs`.
//!
//! `pb_history` walks the session once and keeps the solves that *strictly*
//! improved the record. A window can improve without a new fastest single (a
//! steady run of 12s beats an 11.5s single-adjacent ao5), so Single and ao5
//! have different histories from the same list of solves.
//!
//! A DNF is ∞: it can never improve a finite record and it can never *be* one,
//! so an all-DNF session has an empty history rather than a meaningless first
//! entry. Ties do not count — "equal to my PB" is not a new PB.
//!
//! The date is the moment the solve *completed* the record: for a window that
//! is the last solve of the window, because that is when the average became
//! real. Imported solves may have no date (`created_at_ms` 0); the UI then
//! falls back to solve numbers, which are always present.

namespace PuzzleTimer.Core {

    public class PbRecord : GLib.Object {
        /// The effective time or average that was the new best, in ms.
        public double value;
        /// When the solve that completed it finished; 0 when the date is
        /// unknown.
        public double set_at_ms;
        /// When the next improvement finished, or null while this record still
        /// stands. May be 0 when that solve has no date.
        public double? held_until_ms;
        /// The solve that completed the record (the window's last solve).
        public uint64 solve_id;
        /// Chronological index of that solve, 0-based.
        public uint index;

        public PbRecord (double value, double set_at_ms, double? held_until_ms,
                         uint64 solve_id, uint index) {
            this.value = value;
            this.set_at_ms = set_at_ms;
            this.held_until_ms = held_until_ms;
            this.solve_id = solve_id;
            this.index = index;
        }
    }

    /// Every strict improvement of `kind`, oldest first. `SINGLE` records use
    /// the solve's own time; every other kind uses the completed window ending
    /// at that solve.
    public PbRecord[] pb_history (Solve[] solves, StatKind kind) {
        var values = window_at_each (effective_times (solves), kind);
        PbRecord[] records = {};

        for (uint index = 0; index < values.length; index++) {
            var value = values[index];
            // NaN is an incomplete window; ∞ is a DNF — neither can set a
            // record.
            if (value.is_nan () || !value.is_finite ()) {
                continue;
            }

            if (records.length > 0) {
                var previous = records[records.length - 1];
                if (value >= previous.value) {
                    continue;
                }
                previous.held_until_ms = solves[index].created_at_ms;
            }

            records += new PbRecord (value, solves[index].created_at_ms, null,
                                     solves[index].id, index);
        }

        return records;
    }

    /// Number of solves that elapsed before the record was broken, or between
    /// the record and the newest solve while it still stands. A useful "held
    /// for" figure when dates are unavailable; 0 means the record was set on
    /// the latest solve.
    public int64 held_solves (PbRecord record, uint total, PbRecord? next) {
        int64 end = next != null ? (int64) next.index : (int64) total - 1;
        if (end < 0) {
            end = 0;
        }
        return end - (int64) record.index;
    }

    /// Whole local calendar days between setting and breaking a record, or null
    /// when either date is unknown. A same-day improvement reads as 0, which
    /// the UI presents as "same day" rather than "0 days".
    public int64? held_days (PbRecord record) {
        if (record.held_until_ms == null) {
            return null;
        }
        var held_until = record.held_until_ms;
        if (record.set_at_ms <= 0.0 || held_until <= 0.0) {
            return null;
        }
        var start = day_start (record.set_at_ms);
        var end = day_start (held_until);
        var days = Math.round ((end - start) / 86400000.0);
        return (int64) Math.fmax (days, 0.0);
    }
}
