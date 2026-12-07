//! Solves grouped by local calendar day — the Vala port of
//! `src/core/activity.rs`.
//!
//! Day boundaries come from `calendar`, so a solve at 23:59 and one at 00:01
//! fall into different days in the user's own time zone — which is what "I
//! practised yesterday" means — without a UTC convention the UI would have to
//! explain.
//!
//! Imported solves can have no date (`created_at_ms` 0); they are counted in
//! `undated` and kept out of the buckets rather than landing on 1 January 1970,
//! which would invent a 56-year streak.
//!
//! A streak is calendar days, not 24-hour spans: DST days are 23 or 25 hours
//! long, so consecutive-day tests step with `shift_days`, never with a
//! constant.

namespace PuzzleTimer.Core {

    public class DayBucket : GLib.Object {
        /// `YYYY-MM-DD` in local time; also the sort key.
        public string key;
        /// Local midnight of the day, epoch ms.
        public double start_ms;
        public uint count;
        /// Sum of the measured times, DNF solves included.
        public double total_ms;

        public DayBucket (string key, double start_ms, uint count, double total_ms) {
            this.key = key;
            this.start_ms = start_ms;
            this.count = count;
            this.total_ms = total_ms;
        }
    }

    public struct Rolling {
        public uint solves;
        public uint active_days;
    }

    public class Activity : GLib.Object {
        /// Every day with at least one dated solve, oldest first.
        public DayBucket[] days;
        /// Today's bucket, zero-filled when nothing was recorded today.
        public DayBucket today;
        public Rolling last7;
        public Rolling last30;
        /// Dated solves only; this is `days.length`.
        public uint active_days;
        /// Dated solves ÷ active days; 0 when there are none.
        public double per_active_day;
        /// Consecutive active days ending today or yesterday; 0 otherwise.
        public uint current_streak;
        public uint longest_streak;
        /// The day with the most solves (the oldest one on a tie), or null.
        public DayBucket? best_day;
        /// Solves with no usable date; they are in no bucket.
        public uint undated;
        public uint total_solves;

        public Activity (DayBucket[] days, DayBucket today, Rolling last7,
                         Rolling last30, uint active_days,
                         double per_active_day, uint current_streak,
                         uint longest_streak, DayBucket? best_day, uint undated,
                         uint total_solves) {
            this.days = days;
            this.today = today;
            this.last7 = last7;
            this.last30 = last30;
            this.active_days = active_days;
            this.per_active_day = per_active_day;
            this.current_streak = current_streak;
            this.longest_streak = longest_streak;
            this.best_day = best_day;
            this.undated = undated;
            this.total_solves = total_solves;
        }
    }

    private DayBucket empty_day (double start_ms) {
        return new DayBucket (day_key (start_ms), start_ms, 0, 0.0);
    }

    private DayBucket? bucket_at (GLib.GenericArray<DayBucket> days,
                                  double start_ms) {
        for (uint i = 0; i < days.length; i++) {
            if (days[i].start_ms == start_ms) {
                return days[i];
            }
        }
        return null;
    }

    /// The window `[today - (days - 1), today]`, solved counts and active days.
    private Rolling rolling (DayBucket[] days, double today_start, int span) {
        var from = shift_days (today_start, -(span - 1));
        uint solves = 0;
        uint active_days = 0;
        foreach (var day in days) {
            if (day.start_ms < from) {
                continue;
            }
            solves += day.count;
            active_days++;
        }
        return Rolling () { solves = solves, active_days = active_days };
    }

    /// Bucket `solves` into local days and derive the figures the Summary tab
    /// shows. `now` is passed in so "today", the streaks and the rolling
    /// windows are testable without depending on the machine's clock.
    public Activity activity (Solve[] solves, double now) {
        var days = new GLib.GenericArray<DayBucket> ();
        uint undated = 0;

        foreach (var solve in solves) {
            if (!solve.created_at_ms.is_finite () || solve.created_at_ms <= 0.0) {
                undated++;
                continue;
            }
            var start_ms = day_start (solve.created_at_ms);
            var bucket = bucket_at (days, start_ms);
            if (bucket == null) {
                bucket = empty_day (start_ms);
                days.add (bucket);
            }
            bucket.count++;
            if (solve.time_ms.is_finite ()) {
                bucket.total_ms += solve.time_ms;
            }
        }

        // The map is ordered oldest-first, which every figure below assumes.
        days.sort ((a, b) => {
            if (a.start_ms < b.start_ms) {
                return -1;
            }
            return a.start_ms > b.start_ms ? 1 : 0;
        });
        DayBucket[] ordered = {};
        for (uint i = 0; i < days.length; i++) {
            ordered += days[i];
        }

        var today_start = day_start (now);
        var today = bucket_at (days, today_start);
        if (today == null) {
            today = empty_day (today_start);
        }

        uint longest_streak = 0;
        uint run = 0;
        DayBucket? best_day = null;
        for (uint index = 0; index < ordered.length; index++) {
            if (index > 0
                && shift_days (ordered[index - 1].start_ms, 1) == ordered[index].start_ms) {
                run++;
            } else {
                run = 1;
            }
            if (run > longest_streak) {
                longest_streak = run;
            }
            // Strict `>` keeps the oldest day on a tie: the first time the
            // record was reached is the more interesting one.
            if (best_day == null) {
                best_day = ordered[index];
            } else if (ordered[index].count > best_day.count) {
                best_day = ordered[index];
            }
        }

        // A streak is still "current" when yesterday was active and today has
        // not been recorded yet; it breaks only once a whole day has passed.
        var cursor = bucket_at (days, today_start) != null
            ? today_start
            : shift_days (today_start, -1);
        uint current_streak = 0;
        while (bucket_at (days, cursor) != null) {
            current_streak++;
            cursor = shift_days (cursor, -1);
        }

        uint dated_solves = 0;
        foreach (var day in ordered) {
            dated_solves += day.count;
        }
        return new Activity (
            ordered, today,
            rolling (ordered, today_start, 7),
            rolling (ordered, today_start, 30),
            ordered.length,
            ordered.length == 0 ? 0.0 : (double) dated_solves / (double) ordered.length,
            current_streak, longest_streak, best_day, undated, solves.length
        );
    }

    public struct HeatmapCell {
        /// Local midnight of the day.
        public int64 start_ms;
        public string key;
        public uint count;
        /// 0 (empty) to 4 (the busiest day in this map).
        public uint level;
        /// False for days after today in the current week.
        public bool in_range;
    }

    /// One column of the heatmap: Monday..Sunday.
    public class HeatmapWeek : GLib.Object {
        public HeatmapCell[] cells;

        public HeatmapWeek (HeatmapCell[] cells) {
            this.cells = cells;
        }
    }

    public class Heatmap : GLib.Object {
        /// Oldest week first; each week is Monday..Sunday.
        public HeatmapWeek[] weeks;
        /// The largest daily count inside the map; 0 when there is no data.
        public uint max_count;
        /// Local midnight of the first cell, always a Monday.
        public int64 start_ms;

        public Heatmap (HeatmapWeek[] weeks, uint max_count, int64 start_ms) {
            this.weeks = weeks;
            this.max_count = max_count;
            this.start_ms = start_ms;
        }
    }

    private uint count_at (DayBucket[] days, double start_ms) {
        foreach (var day in days) {
            if (day.start_ms == start_ms) {
                return day.count;
            }
        }
        return 0;
    }

    /// A calendar heatmap for the last `weeks` weeks, aligned to Monday and
    /// ending with the current week. Days after today are `in_range: false` so
    /// the UI can leave them blank instead of drawing a misleading zero. `now`
    /// must be the same instant passed to `activity`.
    ///
    /// The levels are scaled against the busiest day **inside** the map, so an
    /// ancient 500-solve day cannot flatten the recent colours.
    public Heatmap heatmap (Activity stats, double now, uint weeks) {
        var columns = weeks > 0 ? weeks : 1;

        var today_start = day_start (now);
        // The grid is Monday-first; `weekday` is Sunday-first, so Sunday (0)
        // maps to 6 days into the week.
        var weekday_index = (weekday (today_start) + 6) % 7;
        var first_monday = shift_days (
            today_start,
            -(((int) (columns - 1) * 7) + (int) weekday_index)
        );

        uint max_count = 0;
        for (uint column = 0; column < columns; column++) {
            for (uint day = 0; day < 7; day++) {
                var start_ms = shift_days (first_monday, (int) (column * 7 + day));
                if (start_ms > today_start) {
                    continue;
                }
                var count = count_at (stats.days, start_ms);
                if (count > max_count) {
                    max_count = count;
                }
            }
        }

        HeatmapWeek[] result = {};
        for (uint column = 0; column < columns; column++) {
            HeatmapCell[] week = {};
            for (uint day = 0; day < 7; day++) {
                var start_ms = shift_days (first_monday, (int) (column * 7 + day));
                var in_range = start_ms <= today_start;
                var count = count_at (stats.days, start_ms);
                uint level = 0;
                if (in_range && count > 0 && max_count > 0) {
                    var scaled = Math.ceil ((double) count / (double) max_count * 4.0);
                    if (scaled < 1.0) {
                        scaled = 1.0;
                    } else if (scaled > 4.0) {
                        scaled = 4.0;
                    }
                    level = (uint) scaled;
                }
                week += HeatmapCell () {
                    start_ms = (int64) start_ms,
                    key = day_key (start_ms),
                    count = count,
                    level = level,
                    in_range = in_range,
                };
            }
            result += new HeatmapWeek (week);
        }
        return new Heatmap (result, max_count, (int64) first_monday);
    }
}
