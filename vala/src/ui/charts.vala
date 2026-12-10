// The statistics dialog's two drawings.
//
// Cairo lines and rectangles only: text stays in `Gtk.Label`, as the legacy
// app did. `core/charts` decides the numbers; this module maps them to pixels,
// and both charts share one frame so the axis labels, grid lines and padding
// cannot drift apart.

using PuzzleTimer.Core;
using PuzzleTimer.Platform;

namespace PuzzleTimer {

    private const int CHART_HEIGHT = 170;
    private const double PADDING_TOP = 8.0;
    private const double PADDING_BOTTOM = 8.0;
    private const double PADDING_SIDE = 6.0;
    private const double LABEL_HEIGHT = 14.0;
    /// Breathing room after the widest value label.
    private const double Y_AXIS_GAP = 3.0;

    /// The plot rectangle inside a `DrawingArea`, in drawing coordinates.
    private struct Plot {
        public double left;
        public double top;
        public double right;
        public double bottom;
    }

    private Plot plot_for (int width, int height) {
        return Plot () {
            left = PADDING_SIDE,
            top = PADDING_TOP,
            right = Math.fmax ((double) width, PADDING_SIDE + 1.0)
                - PADDING_SIDE,
            bottom = Math.fmax ((double) height, PADDING_TOP + 1.0)
                - PADDING_BOTTOM,
        };
    }

    private void set_source (Cairo.Context cr, double red, double green,
                             double blue, double alpha) {
        cr.set_source_rgba (red, green, blue, alpha);
    }

    /// The trend's value labels: whole seconds when a grid step is a second or
    /// more, otherwise one decimal. Axis labels are guides, not results, so
    /// this drops centiseconds and shortens the rail without hiding the scale.
    private string axis_time_label (double ms, double step_ms) {
        if (step_ms >= 1000.0) {
            var total = (int64) Math.round (ms / 1000.0);
            var minutes = total / 60;
            var seconds = total % 60;
            if (minutes > 0) {
                return "%d:%02d".printf ((int) minutes, (int) seconds);
            }
            return "%d".printf ((int) total);
        }
        var tenths = Math.round (ms / 100.0) / 10.0;
        var minutes = (int64) Math.floor (tenths / 60.0);
        var seconds = tenths - minutes * 60.0;
        if (minutes > 0) {
            return "%d:%04.1f".printf ((int) minutes, seconds);
        }
        return "%.1f".printf (tenths);
    }

    /// One chart: an optional y-label rail on the left, a `DrawingArea` that
    /// takes the remaining width, and a three-cell x-label row underneath. No
    /// ticks means no rail and no grid lines — the plot starts at the card's
    /// edge.
    ///
    /// The frame owns the drawing area and calls the chart's `draw` after the
    /// grid lines, so the numbers and the pixels share one padding rule.
    private delegate void ChartDraw (Cairo.Context cr, Plot plot);

    private Gtk.Widget chart_frame (string name, string[] tick_labels,
                                    double[] tick_ys, string[] x_labels,
                                    owned ChartDraw draw) {
        var plot_height = (double) CHART_HEIGHT - PADDING_TOP - PADDING_BOTTOM;

        // A Vala closure captures an *unowned* array by pointer, and the draw
        // callback runs long after this function returns, when the caller's
        // array is gone: the grid lines then read zeros. Copy it into a local
        // the closure owns.
        double[] ticks = {};
        foreach (var tick in tick_ys) {
            ticks += tick;
        }

        // The rail is only as wide as the widest value it holds: counts stay
        // narrow, times get the room their digits need. Measure before
        // building the row, because the x labels are inset by the same width.
        double widest = 0.0;
        Gtk.Label[] labels = {};
        for (uint index = 0; index < tick_labels.length; index++) {
            var label = new Gtk.Label (tick_labels[index]) {
                xalign = 1.0f,
                css_classes = { "caption", "dim-label" },
            };
            int minimum, natural, minimum_baseline, natural_baseline;
            label.measure (Gtk.Orientation.HORIZONTAL, -1,
                           out minimum, out natural,
                           out minimum_baseline, out natural_baseline);
            widest = Math.fmax (widest, (double) natural);
            labels += label;
        }
        var axis_width = labels.length == 0
            ? 0.0 : Math.ceil (widest) + Y_AXIS_GAP;

        Gtk.Fixed? axis = null;
        if (labels.length > 0) {
            var fixed = new Gtk.Fixed () {
                width_request = (int) axis_width,
                height_request = CHART_HEIGHT,
                valign = Gtk.Align.START,
            };
            for (uint index = 0; index < labels.length; index++) {
                labels[index].width_request = (int) axis_width;
                fixed.put (
                    labels[index], 0.0,
                    Math.round (PADDING_TOP
                                + (1.0 - tick_ys[index]) * plot_height
                                - LABEL_HEIGHT / 2.0)
                );
            }
            axis = fixed;
        }

        // The frame owns the drawing area so the grid lines and the chart share
        // one padding rule: ticks are drawn first, then the chart paints over
        // them.
        var area = new Gtk.DrawingArea () {
            name = name,
            height_request = CHART_HEIGHT,
            hexpand = true,
            vexpand = false,
        };
        area.set_draw_func ((widget, cr, width, height) => {
            var plot = plot_for (width, height);
            var height_px = plot.bottom - plot.top;

            cr.set_line_width (1.0);
            set_source (cr, 0.5, 0.5, 0.5, 0.18);
            foreach (var y in ticks) {
                var pixel = plot.top + (1.0 - y) * height_px;
                cr.move_to (plot.left, pixel);
                cr.line_to (plot.right, pixel);
                cr.stroke ();
            }
            draw (cr, plot);
        });

        var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 4);
        if (axis != null) {
            row.append ((!) axis);
        }
        row.append (area);

        // The x labels belong to the plot, not to the whole row: inset them
        // past the y rail (when there is one) and the plot's own side padding
        // so "first time" starts under the first bar or point.
        var x_row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0) {
            name = "chart-x-labels",
            hexpand = true,
            margin_start = (int) ((axis != null ? axis_width + 4.0 : 0.0)
                                  + PADDING_SIDE),
            margin_end = (int) PADDING_SIDE,
        };
        for (uint index = 0; index < x_labels.length; index++) {
            x_row.append (new Gtk.Label (x_labels[index]) {
                xalign = (float) index / (float) (x_labels.length - 1),
                hexpand = true,
                css_classes = { "caption", "dim-label" },
            });
        }

        var root = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
        root.append (row);
        root.append (x_row);
        return root;
    }

    /// A small coloured line plus its label.
    private Gtk.Box legend_item (MessageKey label, string swatch) {
        var item = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 5);
        item.append (new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0) {
            width_request = 14,
            height_request = 3,
            valign = Gtk.Align.CENTER,
            css_classes = { "chart-swatch", swatch },
        });
        item.append (new Gtk.Label (t0 (label)) {
            css_classes = { "caption", "dim-label" },
        });
        return item;
    }

    /// Time-distribution bars. Heights are relative to the busiest bin, so the
    /// y axis carries no labels: the shape is the point, and dropping the rail
    /// gives the bars the full card width.
    public Gtk.Widget histogram_chart (Histogram histogram) {
        uint max_count = 0;
        foreach (var bin in histogram.bins) {
            if (bin.count > max_count) {
                max_count = bin.count;
            }
        }
        var scale = (double) (max_count == 0 ? 1 : max_count);

        var middle = histogram.bins[(histogram.bins.length - 1) / 2];
        string[] x_labels = {
            format_time (histogram.bins[0].start_ms, false),
            histogram.bins.length > 1
                ? format_time (middle.start_ms, false) : "",
            format_time (
                histogram.bins[histogram.bins.length - 1].end_ms, false
            ),
        };

        // The draw callback reads the bins from the `Histogram` object it
        // captures, not from arrays built here: a Vala closure does not keep an
        // unowned array alive, and the callback runs after this function
        // returns.
        return chart_frame (
            "histogram-chart", {}, {}, x_labels,
            (cr, plot) => {
                var plot_width = plot.right - plot.left;
                var plot_height = plot.bottom - plot.top;
                var slot = plot_width / (double) histogram.bins.length;
                var bar_width = Math.fmax (slot - 2.0, 1.0);

                set_source (cr, 0.21, 0.52, 0.89, 0.8);
                for (uint index = 0; index < histogram.bins.length; index++) {
                    var count = histogram.bins[index].count;
                    if (count == 0) {
                        continue;
                    }
                    var bar_height = ((double) count / scale) * plot_height;
                    cr.rectangle (
                        plot.left + (double) index * slot + 1.0,
                        plot.bottom - bar_height,
                        bar_width,
                        Math.fmax (bar_height, 1.0)
                    );
                }
                cr.fill ();
            }
        );
    }

    /// Single/ao5/ao12 lines over solve order, with the value axis on the left.
    public Gtk.Widget trend_chart (Trend trend) {
        string[] tick_labels = {};
        double[] tick_ys = {};
        foreach (var tick in trend.ticks) {
            tick_labels += axis_time_label (tick.value_ms, trend.step_ms);
            tick_ys += tick.y;
        }

        string[] x_labels;
        if (trend.count == 1) {
            x_labels = { "", "1", "" };
        } else {
            x_labels = { "1", "", "%u".printf (trend.count) };
        }

        // Read the series from the `Trend` object inside the callback: Vala
        // closures do not extend the life of an unowned array, and `series`
        // would be freed with this function.
        var root = new Gtk.Box (Gtk.Orientation.VERTICAL, 6);
        root.append (chart_frame (
            "trend-chart", tick_labels, tick_ys, x_labels,
            (cr, plot) => {
                var plot_width = plot.right - plot.left;
                var plot_height = plot.bottom - plot.top;

                foreach (var line in trend.series) {
                    if (line.points.length == 0) {
                        continue;
                    }
                    switch (line.kind) {
                    case StatKind.AO5:
                        set_source (cr, 0.87, 0.12, 0.16, 1.0);
                        break;
                    case StatKind.AO12:
                        set_source (cr, 0.1, 0.45, 0.82, 1.0);
                        break;
                    default:
                        set_source (cr, 0.55, 0.55, 0.55, 0.9);
                        break;
                    }
                    cr.set_line_width (
                        line.kind == StatKind.SINGLE ? 1.5 : 2.0
                    );

                    var first = line.points[0];
                    if (line.points.length == 1) {
                        cr.arc (
                            plot.left + first.x * plot_width,
                            plot.top + (1.0 - first.y) * plot_height,
                            2.0, 0.0, Math.PI * 2.0
                        );
                        cr.fill ();
                        continue;
                    }
                    cr.move_to (plot.left + first.x * plot_width,
                                plot.top + (1.0 - first.y) * plot_height);
                    for (uint index = 1; index < line.points.length; index++) {
                        var point = line.points[index];
                        cr.line_to (
                            plot.left + point.x * plot_width,
                            plot.top + (1.0 - point.y) * plot_height
                        );
                    }
                    cr.stroke ();
                }
            }
        ));

        var legend = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 12) {
            halign = Gtk.Align.CENTER,
        };
        legend.append (legend_item (MessageKey.StatsSingle, "single"));
        legend.append (legend_item (MessageKey.StatsAo5, "ao5"));
        legend.append (legend_item (MessageKey.StatsAo12, "ao12"));
        root.append (legend);
        return root;
    }
}
