// The statistics dialog: averages and records, then the charts.
//
// Everything on the page comes from `core` — `session_stats`, `activity`,
// `pb_history`, `histogram`, `trend` — so the dialog only decides how the
// numbers are arranged. Times are core-formatted; dates go through the
// platform formatter, which is where the month names live.
//
// The tab strip sits in the header while there is room and moves to a bottom
// bar with the dialog's own title above it when the dialog is squeezed.

using PuzzleTimer.Core;
using PuzzleTimer.Platform;

namespace PuzzleTimer {

    private const string DASH = "—";

    /// A quarter of weeks fits the dialog without horizontal scrolling.
    private const uint HEATMAP_WEEKS = 13;

    /// A history is a list of rows built lazily on the first expand and capped:
    /// a beginner can set a PB on every one of thousands of solves, and
    /// building all of those rows in a dialog would be the same mistake as
    /// putting the solve list in a `ListBox`.
    private const uint HISTORY_LIMIT = 250;

    private uint history_start (uint len) {
        return len > HISTORY_LIMIT ? len - HISTORY_LIMIT : 0;
    }

    private string kind_label (StatKind kind) {
        switch (kind) {
        case StatKind.SINGLE:
            return t0 (MessageKey.StatsSingle);
        case StatKind.MO3:
            return t0 (MessageKey.StatsMo3);
        case StatKind.AO5:
            return t0 (MessageKey.StatsAo5);
        case StatKind.AO12:
            return t0 (MessageKey.StatsAo12);
        case StatKind.AO50:
            return t0 (MessageKey.StatsAo50);
        case StatKind.AO100:
            return t0 (MessageKey.StatsAo100);
        default:
            return t0 (MessageKey.StatsAo1000);
        }
    }

    private string target_text (PbTarget target) {
        switch (target.kind) {
        case PbTarget.Kind.VALUE:
            return format_time (target.value, false);
        case PbTarget.Kind.ALWAYS:
            return t0 (MessageKey.StatsAny);
        default:
            return DASH;
        }
    }

    private string average_or_dash (double value) {
        return value.is_nan () ? DASH : format_average (value);
    }

    private string plural (MessageKey key, uint count) {
        var params = new GLib.HashTable<string, Param> (
            GLib.str_hash, GLib.str_equal
        );
        params.insert ("count", Param.number ((double) count));
        return t (key, params);
    }

    /// `Set 14 Mar 2025` / `Set at #143`, plus how long the record was held.
    private string record_status (PbRecord record, PbRecord? next,
                                  uint total) {
        string set;
        if (record.set_at_ms > 0.0) {
            var params = new GLib.HashTable<string, Param> (
                GLib.str_hash, GLib.str_equal
            );
            params.insert ("date", Param.text (format_date (record.set_at_ms)));
            set = t (MessageKey.StatsRecordsSetDate, params);
        } else {
            var params = new GLib.HashTable<string, Param> (
                GLib.str_hash, GLib.str_equal
            );
            params.insert (
                "number", Param.number ((double) record.index + 1.0)
            );
            set = t (MessageKey.StatsRecordsSetSolve, params);
        }

        if (next == null) {
            return "%s · %s".printf (
                set, t0 (MessageKey.StatsRecordsCurrent)
            );
        }

        string held;
        var days = held_days (record);
        if (days == null) {
            var params = new GLib.HashTable<string, Param> (
                GLib.str_hash, GLib.str_equal
            );
            params.insert (
                "count",
                Param.number ((double) held_solves (record, total, next))
            );
            held = t (MessageKey.StatsRecordsHeldSolves, params);
        } else if (days == 0) {
            held = t0 (MessageKey.StatsRecordsHeldSameDay);
        } else {
            var params = new GLib.HashTable<string, Param> (
                GLib.str_hash, GLib.str_equal
            );
            params.insert ("count", Param.number ((double) ((!) days)));
            held = t (MessageKey.StatsRecordsHeldDays, params);
        }
        return "%s · %s".printf (set, held);
    }

    private Adw.ActionRow row (string title, string value) {
        var action = new Adw.ActionRow () { activatable = false };
        // Markup is off before the text: the title can carry `<`.
        action.use_markup = false;
        action.title = title;
        var suffix = new Gtk.Label (value);
        if (value == DASH) {
            suffix.add_css_class ("dim-label");
        } else {
            suffix.add_css_class ("numeric");
        }
        action.add_suffix (suffix);
        return action;
    }

    // ---- summary ---------------------------------------------------------

    /// One label row and its three values. A `StringList` carries the labels
    /// and each cell reads its value by position, so no custom GObject subtype
    /// is needed.
    private class SummaryRow : GLib.Object {
        public string label;
        public string current;
        public string best;
        public string target;

        public SummaryRow (string label, string current, string best,
                           string target) {
            this.label = label;
            this.current = current;
            this.best = best;
            this.target = target;
        }
    }

    /// The row array lives on an object so every column's factory holds a
    /// reference to it: a captured bare array would be freed with the function
    /// that built it, leaving the first bind to read a dead element.
    private class SummaryData : GLib.Object {
        public SummaryRow[] rows;
    }

    /// A column whose cells read one field of the shared row array. `index`
    /// -1 is the label column; the three value columns share the rest of the
    /// width.
    private Gtk.ColumnViewColumn summary_column (string title,
                                                 SummaryData data,
                                                 int index) {
        var factory = new Gtk.SignalListItemFactory ();
        factory.setup.connect ((item) => {
            var list_item = (Gtk.ListItem) item;
            var label = new Gtk.Label ("") {
                xalign = 0.0f,
                hexpand = true,
            };
            if (index < 0) {
                // Event names are the one unbounded text in the table, and
                // an un-ellipsized label's minimum is its full width: that
                // minimum is what the ColumnView sums over its columns and
                // the dialog floors on. Ellipsizing drops the kind column's
                // floor to a few characters and lets long names ride the
                // expand room instead.
                label.ellipsize = Pango.EllipsizeMode.END;
            }
            list_item.child = label;
        });
        factory.bind.connect ((item) => {
            var list_item = (Gtk.ListItem) item;
            var label = (Gtk.Label) list_item.child;
            var position = list_item.position;
            if (position >= data.rows.length) {
                return;
            }
            var entry = data.rows[position];
            string text;
            switch (index) {
            case 0:
                text = entry.current;
                break;
            case 1:
                text = entry.best;
                break;
            case 2:
                text = entry.target;
                break;
            default:
                text = entry.label;
                break;
            }
            label.label = text;
            label.css_classes = {};
            if (index < 0 || text == "") {
                return;
            }
            label.add_css_class ("stats-cell");
            label.add_css_class (text == DASH ? "incomplete" : "numeric");
        });
        factory.teardown.connect ((item) => {
            ((Gtk.ListItem) item).child = null;
        });

        return new Gtk.ColumnViewColumn (title, factory) {
            resizable = false,
            expand = index >= 0,
        };
    }

    private Adw.PreferencesGroup averages_group (SessionStats stats,
                                                 Solve[] solves) {
        var total = solves.length;
        SummaryRow[] rows = {};
        foreach (var kind in stat_kinds ()) {
            string current;
            if (kind == StatKind.SINGLE) {
                current = total == 0
                    ? DASH
                    : format_solve (solves[total - 1].time_ms,
                                    solves[total - 1].penalty);
            } else {
                current = average_or_dash (stats.current_for (kind));
            }
            var best = stats.best_for (kind);
            rows += new SummaryRow (
                kind_label (kind), current,
                best == null ? DASH : format_average (best.value),
                target_text (stats.target_for (kind))
            );
        }
        rows += new SummaryRow (
            t0 (MessageKey.StatsMean),
            total == 0 ? DASH : format_average (stats.mean.mean),
            "", ""
        );

        var data = new SummaryData () { rows = rows };
        var model = new Gtk.StringList (null);
        foreach (var entry in rows) {
            model.append (entry.label);
        }
        var view = new Gtk.ColumnView (new Gtk.NoSelection (model));
        view.show_row_separators = true;
        view.hexpand = true;
        view.vexpand = false;
        view.valign = Gtk.Align.START;

        view.append_column (summary_column ("", data, -1));
        view.append_column (summary_column (
            t0 (MessageKey.StatsCurrent), data, 0
        ));
        view.append_column (summary_column (
            t0 (MessageKey.StatsBest), data, 1
        ));
        view.append_column (summary_column (
            t0 (MessageKey.StatsTarget), data, 2
        ));

        string caption;
        if (total == 0) {
            caption = t0 (MessageKey.StatsEmpty);
        } else if (stats.mean.dnf_count == 0) {
            caption = plural (MessageKey.StatsSolves, total);
        } else {
            var params = new GLib.HashTable<string, Param> (
                GLib.str_hash, GLib.str_equal
            );
            params.insert ("count", Param.number ((double) stats.mean.count));
            params.insert ("total", Param.number ((double) total));
            caption = "%s · %s".printf (
                t (MessageKey.StatsCounted, params),
                plural (MessageKey.StatsDnf, stats.mean.dnf_count)
            );
        }

        var table = new Gtk.Box (Gtk.Orientation.VERTICAL, 6) {
            margin_start = 12,
            margin_end = 12,
            margin_top = 12,
            margin_bottom = 12,
        };
        table.append (view);
        var note = new Gtk.Label (caption) {
            xalign = 0.0f,
            css_classes = { "caption", "dim-label" },
        };
        table.append (note);

        var wrapper = new Gtk.ListBoxRow () {
            child = table,
            selectable = false,
            activatable = false,
        };
        var group = new Adw.PreferencesGroup () {
            title = t0 (MessageKey.StatsTabSummary),
        };
        group.add (wrapper);
        return group;
    }

    /// The label/value overview rows, a card of their own on the Summary tab.
    private Adw.PreferencesGroup overview_group (SessionStats stats,
                                                 Activity days, uint total) {
        var group = new Adw.PreferencesGroup () {
            title = t0 (MessageKey.StatsActivityOverview),
        };

        group.add (row (
            t0 (MessageKey.StatsActivityTotalSolves),
            "%u".printf (days.total_solves)
        ));
        group.add (row (
            t0 (MessageKey.StatsTotalTime),
            total == 0 ? DASH : format_time (stats.total_ms, false)
        ));
        group.add (row (
            t0 (MessageKey.StatsActivityToday),
            "%s · %s".printf (
                plural (MessageKey.StatsSolves, days.today.count),
                format_time (days.today.total_ms, false)
            )
        ));
        group.add (row (
            t0 (MessageKey.StatsActivityLast7),
            "%s · %s".printf (
                plural (MessageKey.StatsSolves, days.last7.solves),
                plural (MessageKey.StatsActivityActiveCount,
                        days.last7.active_days)
            )
        ));
        group.add (row (
            t0 (MessageKey.StatsActivityLast30),
            "%s · %s".printf (
                plural (MessageKey.StatsSolves, days.last30.solves),
                plural (MessageKey.StatsActivityActiveCount,
                        days.last30.active_days)
            )
        ));
        group.add (row (
            t0 (MessageKey.StatsActivityCurrentStreak),
            plural (MessageKey.StatsActivityDays, days.current_streak)
        ));
        group.add (row (
            t0 (MessageKey.StatsActivityLongestStreak),
            plural (MessageKey.StatsActivityDays, days.longest_streak)
        ));
        group.add (row (
            t0 (MessageKey.StatsActivityActiveDays),
            "%u".printf (days.active_days)
        ));
        group.add (row (
            t0 (MessageKey.StatsActivityPerDay),
            "%.1f".printf (Math.round (days.per_active_day * 10.0) / 10.0)
        ));
        group.add (row (
            t0 (MessageKey.StatsActivityBestDay),
            days.best_day == null
                ? DASH
                : "%s · %s".printf (
                    plural (MessageKey.StatsSolves,
                            ((!) days.best_day).count),
                    format_date (((!) days.best_day).start_ms)
                )
        ));
        if (days.undated > 0) {
            group.add (row (
                t0 (MessageKey.StatsActivityUndated),
                "%u".printf (days.undated)
            ));
        }
        return group;
    }

    /// The history rows are built on the first expand, then left alone: a
    /// history can be thousands of rows long.
    private void connect_history (Adw.ExpanderRow action, PbRecord[] history,
                                  uint total) {
        bool populated = false;
        action.notify["expanded"].connect (() => {
            if (populated || !action.expanded) {
                return;
            }
            populated = true;
            var first = history_start (history.length);
            // Newest first: the current PB leads the list.
            for (int index = (int) history.length - 1;
                 index >= (int) first; index--) {
                var record = history[index];
                PbRecord? next = index + 1 < (int) history.length
                    ? history[index + 1] : null;
                var entry = new Adw.ActionRow () { activatable = false };
                entry.use_markup = false;
                entry.title = format_average (record.value);
                entry.subtitle = record_status (record, next, total);
                var rank = new Gtk.Label ("#%u".printf (record.index + 1));
                rank.add_css_class ("numeric");
                rank.add_css_class ("dim-label");
                entry.add_suffix (rank);
                action.add_row (entry);
            }
            if (first > 0) {
                var older = new Adw.ActionRow () { activatable = false };
                // Markup is off before the text: the caption is translated.
                older.use_markup = false;
                older.title = plural (MessageKey.StatsRecordsOlder, first);
                older.add_css_class ("dim-label");
                action.add_row (older);
            }
        });
    }

    private Adw.PreferencesGroup records_group (Solve[] solves) {
        var total = solves.length;
        var group = new Adw.PreferencesGroup () {
            title = t0 (MessageKey.StatsRecordsGroup),
            description = t0 (MessageKey.StatsRecordsDescription),
        };

        foreach (var kind in stat_kinds ()) {
            var history = pb_history (solves, kind);
            var current = history.length > 0
                ? history[history.length - 1] : null;

            var action = new Adw.ExpanderRow ();
            action.use_markup = false;
            action.title = kind_label (kind);
            action.subtitle = current == null
                ? t0 (MessageKey.StatsRecordsNone)
                : record_status (current, null, total);
            action.enable_expansion = history.length > 1;
            var value = new Gtk.Label (
                current == null ? DASH : format_average (current.value)
            );
            value.add_css_class (current == null ? "dim-label" : "numeric");
            action.add_suffix (value);

            if (history.length > 1) {
                connect_history (action, history, total);
            }
            group.add (action);
        }
        return group;
    }

    // ---- charts ----------------------------------------------------------

    private Adw.PreferencesGroup chart_section (MessageKey title,
                                                Gtk.Widget chart) {
        var body = new Gtk.Box (Gtk.Orientation.VERTICAL, 0) {
            margin_start = 12,
            margin_end = 12,
            margin_top = 12,
            margin_bottom = 12,
        };
        body.append (chart);
        var chart_row = new Gtk.ListBoxRow () {
            child = body,
            selectable = false,
            activatable = false,
        };
        var group = new Adw.PreferencesGroup () { title = t0 (title) };
        group.add (chart_row);
        return group;
    }

    /// The calendar heat map, or null when no solve carries a date.
    private Adw.PreferencesGroup? heatmap_section (Activity days,
                                                   double now) {
        if (days.days.length == 0) {
            return null;
        }

        // An empty session has no quarter to show; once there is any dated
        // activity, the empty days become the gaps that make a streak legible.
        var map = heatmap (days, now, HEATMAP_WEEKS);
        var grid = new Gtk.Grid () {
            column_spacing = 3,
            row_spacing = 3,
            hexpand = true,
        };

        // Row 0 carries month names, rows 1..7 the Monday-first weekday labels
        // on the left and one cell per day. A month label spans every week of
        // its month: a one-column label is wider than a floor-sized cell and
        // would stretch that column.
        uint[] month_starts = {};
        int previous_month = -1;
        for (uint column = 0; column < map.weeks.length; column++) {
            var month = (int) civil_time (
                (double) map.weeks[column].cells[0].start_ms
            ).month;
            if (column == 0 || month != previous_month) {
                month_starts += column;
            }
            previous_month = month;
        }
        for (uint index = 0; index < month_starts.length; index++) {
            var start = month_starts[index];
            var end = index + 1 < month_starts.length
                ? month_starts[index + 1] : map.weeks.length;
            var span = end - start;
            // A one-week tail cannot absorb the label without widening its
            // cell.
            if (span < 2) {
                continue;
            }
            grid.attach (
                new Gtk.Label (format_month (
                    (double) map.weeks[start].cells[0].start_ms
                )) {
                    xalign = 0.0f,
                    css_classes = { "caption", "dim-label" },
                },
                (int) start + 1, 0, (int) span, 1
            );
        }

        Gtk.Widget[] cells = {};
        for (uint column = 0; column < map.weeks.length; column++) {
            for (uint day = 0; day < 7; day++) {
                var cell = map.weeks[column].cells[day];
                var level = cell.in_range ? cell.level : 0;
                var square = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0) {
                    hexpand = true,
                    vexpand = true,
                    halign = Gtk.Align.FILL,
                    valign = Gtk.Align.FILL,
                };
                square.add_css_class ("heatmap-cell");
                square.add_css_class ("level-%u".printf (level));
                if (!cell.in_range) {
                    square.add_css_class ("future");
                } else {
                    var date = format_date ((double) cell.start_ms);
                    square.tooltip_text = cell.count == 0
                        ? "%s · %s".printf (
                            date, t0 (MessageKey.StatsActivityNoSolves)
                        )
                        : "%s · %s".printf (
                            date, plural (MessageKey.StatsSolves, cell.count)
                        );
                }
                cells += square;
                grid.attach (square, (int) column + 1, (int) day + 1, 1, 1);
            }
        }

        uint[] weekdays = { 0, 2, 4 };
        foreach (var day in weekdays) {
            grid.attach (
                new Gtk.Label (format_weekday (
                    (double) map.weeks[0].cells[day].start_ms
                )) {
                    xalign = 1.0f,
                    margin_end = 3,
                    css_classes = { "caption", "dim-label" },
                },
                0, (int) day + 1, 1, 1
            );
        }

        // A day cell grows into the width it is given instead of leaving the
        // extra space between columns. The page width the grid lives in comes
        // from the tab's horizontal adjustment: it is the only reliable
        // resize signal. `Gtk.Widget` has no `width` property to notify on,
        // and the grid's own allocation freezes the moment its minimum
        // exceeds the page.
        var connected = false;
        var pending = false;
        grid.map.connect (() => {
            var scroller = grid.get_ancestor (typeof (Gtk.ScrolledWindow))
                as Gtk.ScrolledWindow;
            if (scroller == null) {
                return;
            }
            if (!connected) {
                connected = true;
                scroller.get_hadjustment ().changed.connect (() => {
                    // The adjustment changes while the viewport allocates its
                    // child; a size request set in that pass does not schedule
                    // a new layout, so the viewport would keep the old, wider
                    // allocation and its scrollbar. Defer to idle and coalesce
                    // the burst a resize produces.
                    if (pending) {
                        return;
                    }
                    pending = true;
                    Idle.add (() => {
                        pending = false;
                        fit_cells (
                            grid,
                            (int) scroller.get_hadjustment ().page_size,
                            cells
                        );
                        return Source.REMOVE;
                    });
                });
            }
            fit_cells (grid, (int) scroller.get_hadjustment ().page_size, cells);
        });

        var legend = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 4) {
            halign = Gtk.Align.CENTER,
            margin_top = 8,
        };
        legend.append (new Gtk.Label (t0 (MessageKey.StatsActivityLess)) {
            css_classes = { "caption", "dim-label" },
        });
        for (uint level = 0; level <= 4; level++) {
            var swap = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0) {
                width_request = 11,
                height_request = 11,
                valign = Gtk.Align.CENTER,
            };
            swap.add_css_class ("heatmap-cell");
            swap.add_css_class ("level-%u".printf (level));
            legend.append (swap);
        }
        legend.append (new Gtk.Label (t0 (MessageKey.StatsActivityMore)) {
            css_classes = { "caption", "dim-label" },
        });

        var body = new Gtk.Box (Gtk.Orientation.VERTICAL, 0) {
            hexpand = true,
            margin_start = 12,
            margin_end = 12,
            margin_top = 12,
            margin_bottom = 12,
        };
        body.append (grid);
        body.append (legend);

        var heat_row = new Gtk.ListBoxRow () {
            child = body,
            selectable = false,
            activatable = false,
        };
        var group = new Adw.PreferencesGroup () {
            title = t0 (MessageKey.StatsActivityRecent),
        };
        group.add (heat_row);
        return group;
    }

    private void fit_cells (Gtk.Grid grid, int page_width,
                            Gtk.Widget[] cells) {
        if (page_width <= 0) {
            return;
        }
        var label = grid.get_child_at (0, 1);
        var label_width = label == null ? 30 : label.get_width ();
        var gaps = (int) HEATMAP_WEEKS * 3;
        // The subtraction is everything fixed between the page and the grid:
        // the card's border/padding (4 px), the body's 12 px margins on each
        // side and the charts box's 12 px margins on each side. The extra 8 px
        // absorbs a two-column month label that outgrows two floor-sized
        // cells in some locale; the cells themselves stretch into whatever is
        // left over, so only a minimum can overflow.
        const int OVERHEAD = 4 + 24 + 24;
        const int MONTH_SLACK = 8;
        var size = (page_width - label_width - gaps - OVERHEAD - MONTH_SLACK)
            / (int) HEATMAP_WEEKS;
        if (size < 8) {
            size = 8;
        }
        foreach (var cell in cells) {
            cell.set_size_request (size, size);
        }
    }

    // ---- dialog ----------------------------------------------------------

    private Gtk.ScrolledWindow scroll (Gtk.Widget child) {
        return new Gtk.ScrolledWindow () {
            vexpand = true,
            hexpand = true,
            // AUTOMATIC, not NEVER: a `Never` policy propagates the child's
            // minimum width, and the tab content's minimum is
            // data-dependent — the chart y-rail floors on its widest tick
            // and the heatmap on its fixed grid. Propagated, that floors
            // the whole `AdwToolbarView` above the dialog's width
            // ("exceeds AdwDialog width" warning at a narrow window); not
            // propagated, the rare overflow scrolls inside the tab instead
            // of widening the dialog.
            hscrollbar_policy = Gtk.PolicyType.AUTOMATIC,
            vscrollbar_policy = Gtk.PolicyType.AUTOMATIC,
            child = child,
        };
    }

    public class StatisticsDialog : GLib.Object {
        public signal void closed ();

        private Adw.Dialog dialog;

        public StatisticsDialog (Gtk.Widget parent, Solve[] solves) {
            var now = (double) GLib.get_real_time () / 1000.0;
            var stats = session_stats (solves);
            var days = activity (solves, now);

            var summary = new Gtk.Box (Gtk.Orientation.VERTICAL, 18) {
                margin_start = 24,
                margin_end = 24,
                margin_bottom = 18,
            };
            summary.append (averages_group (stats, solves));
            summary.append (overview_group (stats, days, solves.length));
            summary.append (records_group (solves));

            var charts = new Gtk.Box (Gtk.Orientation.VERTICAL, 18) {
                margin_start = 12,
                margin_end = 12,
                margin_top = 12,
                margin_bottom = 18,
            };
            var distribution = histogram (stats.times);
            var trend_data = trend (stats.times);
            if (distribution != null) {
                charts.append (chart_section (
                    MessageKey.StatsChartsDistribution,
                    histogram_chart ((!) distribution)
                ));
            }
            if (trend_data != null) {
                charts.append (chart_section (
                    MessageKey.StatsChartsTrend,
                    trend_chart ((!) trend_data)
                ));
            }
            var recent = heatmap_section (days, now);
            if (recent != null) {
                charts.append ((!) recent);
            }
            if (distribution == null && trend_data == null && recent == null) {
                charts.append (new Gtk.Label (t0 (MessageKey.StatsEmpty)) {
                    css_classes = { "dim-label" },
                    margin_top = 24,
                });
            }

            var stack = new Adw.ViewStack ();
            stack.add_titled_with_icon (
                scroll (summary), "summary",
                t0 (MessageKey.StatsTabSummary), "view-list-ordered-symbolic"
            );
            stack.add_titled_with_icon (
                scroll (charts), "charts",
                t0 (MessageKey.StatsTabCharts), "decrease-symbolic"
            );

            // The documented ViewSwitcher pairing: the tabs live in the header
            // while there is room, and the breakpoint swaps them for a bottom
            // bar rather than squeezing the header strip. Both point at the
            // same stack.
            var switcher = new Adw.ViewSwitcher () {
                stack = stack,
                policy = Adw.ViewSwitcherPolicy.WIDE,
            };
            var switcher_bar = new Adw.ViewSwitcherBar () {
                stack = stack,
                reveal = false,
            };
            var narrow_title = new Adw.WindowTitle (
                t0 (MessageKey.StatsTitle), ""
            );
            var header = new Adw.HeaderBar () {
                title_widget = switcher,
                show_title = true,
            };

            var toolbar = new Adw.ToolbarView ();
            toolbar.add_top_bar (header);
            toolbar.add_bottom_bar (switcher_bar);
            toolbar.content = stack;

            // Adaptive width: a fixed content width, not follows-content-size —
            // with the latter the dialog width always equals the content, so a
            // width breakpoint could never tell a roomy window from a squeezed
            // one.
            dialog = new Adw.Dialog () {
                title = t0 (MessageKey.StatsTitle),
                content_width = 480,
                content_height = 560,
                width_request = 280,
                height_request = 240,
                child = toolbar,
            };

            var squeeze = new Adw.Breakpoint (
                new Adw.BreakpointCondition.length (
                    Adw.BreakpointConditionLengthType.MAX_WIDTH, 450.0,
                    Adw.LengthUnit.PX
                )
            );
            squeeze.apply.connect (() => {
                // The documented setter is `title-widget = NULL`; a real title
                // widget stands in, so the narrow header is not an empty bar
                // above the bottom switcher.
                header.title_widget = narrow_title;
                switcher_bar.reveal = true;
                summary.margin_start = 12;
                summary.margin_end = 12;
            });
            squeeze.unapply.connect (() => {
                header.title_widget = switcher;
                switcher_bar.reveal = false;
                summary.margin_start = 24;
                summary.margin_end = 24;
            });
            dialog.add_breakpoint (squeeze);

            dialog.closed.connect (() => closed ());
            dialog.present (parent);
        }
    }
}
