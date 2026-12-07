//! Dates that are not times — the Vala port of `src/platform/date.rs`.
//!
//! `core` formats times and relative stamps; a calendar date belongs to the
//! platform, because only the system's formatter knows the user's month and
//! weekday names. `GLib.DateTime` wraps it (`g_date_time_format`), which is
//! what GTK itself uses.
//!
//! This follows the process locale (GTK sets it from the environment), not the
//! app's language preference: a Chinese preference on an English desktop shows
//! English month names.

namespace PuzzleTimer.Platform {

    /// `12 Nov 2026` — the short month form, for the places with room.
    public string format_date (double epoch_ms) {
        return format_with (epoch_ms, "%e %b %Y");
    }

    /// `Nov` — one month name, for the heat map's column labels.
    public string format_month (double epoch_ms) {
        return format_with (epoch_ms, "%b");
    }

    /// `Mon` — one weekday name, for the heat map's rail.
    public string format_weekday (double epoch_ms) {
        return format_with (epoch_ms, "%a");
    }

    private string format_with (double epoch_ms, string format) {
        if (!epoch_ms.is_finite ()) {
            return "";
        }
        var stamp = new GLib.DateTime.from_unix_local (
            (int64) Math.floor (epoch_ms / 1000.0)
        );
        // `%e` pads the day with a space; a squeezed repeat closes the double
        // gap without collapsing a deliberate one in the month name.
        return stamp.format (format).replace ("  ", " ").strip ();
    }
}
