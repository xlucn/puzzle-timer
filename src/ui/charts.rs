//! The statistics dialog's two drawings.
//!
//! Cairo lines and rectangles only: text stays in `Gtk.Label`, as the legacy
//! app did. `core/charts` decides the numbers; this module maps them to
//! pixels, and both charts share one frame so the axis labels, grid lines and
//! padding cannot drift apart.

use std::cell::RefCell;
use std::rc::Rc;

use gtk4 as gtk;
use gtk4::prelude::*;

use crate::core::charts::{Histogram, Trend};
use crate::core::i18n::{MessageKey, format_count, t0};
use crate::core::stats::StatKind;
use crate::core::time::format_time;

const CHART_HEIGHT: i32 = 170;
const PADDING_TOP: f64 = 8.0;
const PADDING_BOTTOM: f64 = 8.0;
const PADDING_SIDE: f64 = 6.0;
const LABEL_HEIGHT: f64 = 14.0;
/// Breathing room after the widest value label.
const Y_AXIS_GAP: f64 = 3.0;
/// Minimum horizontal space between adjacent x-axis labels.
const X_LABEL_GAP: f64 = 8.0;

/// The line colours; the swatches use the matching CSS classes.
const SINGLE: (f64, f64, f64, f64) = (0.55, 0.55, 0.55, 0.9);
const AO5: (f64, f64, f64, f64) = (0.87, 0.12, 0.16, 1.0);
const AO12: (f64, f64, f64, f64) = (0.1, 0.45, 0.82, 1.0);
const BAR: (f64, f64, f64, f64) = (0.21, 0.52, 0.89, 0.8);
const GRID: (f64, f64, f64, f64) = (0.5, 0.5, 0.5, 0.18);
const AXIS_TICK: (f64, f64, f64, f64) = (0.5, 0.5, 0.5, 0.35);

fn set_source(cr: &gtk::cairo::Context, (red, green, blue, alpha): (f64, f64, f64, f64)) {
    cr.set_source_rgba(red, green, blue, alpha);
}

struct Plot {
    left: f64,
    top: f64,
    right: f64,
    bottom: f64,
}

struct YTick {
    label: String,
    /// 0 at the bottom, 1 at the top.
    y: f64,
}

/// X-axis labels: either a few fixed anchors, or every equal-width bin
/// endpoint, from which a uniform stride is chosen to fit the width.
enum XAxis {
    Fixed(Vec<(f64, String)>),
    Endpoints(Vec<String>),
}

struct XEntry {
    label: gtk::Label,
    width: f64,
    /// 0 at the left edge of the plot, 1 at the right edge.
    position: f64,
}

/// The uniform endpoint stride that fits `plot_width`. Fewer labels are shown
/// as the chart narrows, but their spacing stays the same. When several
/// strides fit the same number of labels, prefer one that lands on the last
/// endpoint as well.
fn endpoint_stride(endpoint_count: usize, plot_width: f64, label_width: f64) -> usize {
    let bins = endpoint_count.saturating_sub(1);
    if bins <= 1 {
        return 1;
    }
    // The first/last labels align to the plot edges while the others center
    // on their endpoints, so the edge gaps need half a label more room.
    let required = label_width * 1.5 + X_LABEL_GAP;
    let min_stride = (required * bins as f64 / plot_width.max(1.0))
        .ceil()
        .clamp(1.0, bins as f64) as usize;
    let label_count = |stride: usize| bins / stride + 1;
    let best_count = label_count(min_stride);
    for stride in min_stride..=bins {
        if bins % stride == 0 && label_count(stride) == best_count {
            return stride;
        }
    }
    min_stride
}

/// The trend's value labels: whole seconds when a grid step is a second or
/// more, otherwise one decimal. Axis labels are guides, not results, so this
/// drops centiseconds and shortens the rail without hiding the scale.
fn axis_time_label(ms: f64, step_ms: f64) -> String {
    if step_ms >= 1000.0 {
        let total = (ms / 1000.0).round() as i64;
        let minutes = total / 60;
        let seconds = total % 60;
        if minutes > 0 {
            format!("{minutes}:{seconds:02}")
        } else {
            total.to_string()
        }
    } else {
        let tenths = (ms / 100.0).round() / 10.0;
        let minutes = (tenths / 60.0).floor() as i64;
        let seconds = tenths - minutes as f64 * 60.0;
        if minutes > 0 {
            format!("{minutes}:{seconds:04.1}")
        } else {
            format!("{tenths:.1}")
        }
    }
}

/// One chart: an optional y-label rail on the left, a `DrawingArea` that takes
/// the remaining width, and x labels underneath. No y ticks means no rail and
/// no grid lines — the plot starts at the card's edge. Small marks below the
/// plot anchor each x label to its position.
fn chart_frame(
    name: &str,
    ticks: Vec<YTick>,
    x_axis: XAxis,
    draw: impl Fn(&gtk::cairo::Context, &Plot) + 'static,
) -> gtk::Widget {
    let plot_height = f64::from(CHART_HEIGHT) - PADDING_TOP - PADDING_BOTTOM;

    // The rail is only as wide as the widest value it holds: counts stay
    // narrow, times get the room their digits need. Measure before building
    // the row, because the x labels are inset by the same width.
    let mut widest = 0.0_f64;
    let mut y_labels = Vec::with_capacity(ticks.len());
    for tick in &ticks {
        let label = gtk::Label::builder()
            .label(&tick.label)
            .xalign(1.0)
            .css_classes(["caption", "dim-label"])
            .build();
        let (_, natural, _, _) = label.measure(gtk::Orientation::Horizontal, -1);
        widest = widest.max(f64::from(natural));
        y_labels.push((label, tick.y));
    }
    let axis_width = if y_labels.is_empty() {
        0.0
    } else {
        widest.ceil() + Y_AXIS_GAP
    };

    let mut axis: Option<gtk::Fixed> = None;
    if !y_labels.is_empty() {
        let fixed = gtk::Fixed::builder()
            .width_request(axis_width as i32)
            .height_request(CHART_HEIGHT)
            .valign(gtk::Align::Start)
            .build();
        for (label, y) in &y_labels {
            label.set_width_request(axis_width as i32);
            fixed.put(
                label,
                0.0,
                (PADDING_TOP + (1.0 - y) * plot_height - LABEL_HEIGHT / 2.0).round(),
            );
        }
        axis = Some(fixed);
    }

    let tick_positions: Rc<RefCell<Vec<f64>>> = Rc::new(RefCell::new(Vec::new()));
    let area = gtk::DrawingArea::builder()
        .name(name)
        .height_request(CHART_HEIGHT)
        .hexpand(true)
        .vexpand(false)
        .build();
    {
        let ticks: Vec<f64> = ticks.iter().map(|tick| tick.y).collect();
        let tick_positions = Rc::clone(&tick_positions);
        area.set_draw_func(move |_area, cr, width, height| {
            let plot = Plot {
                left: PADDING_SIDE,
                top: PADDING_TOP,
                right: f64::from(width).max(PADDING_SIDE + 1.0) - PADDING_SIDE,
                bottom: f64::from(height).max(PADDING_TOP + 1.0) - PADDING_BOTTOM,
            };
            let height_px = plot.bottom - plot.top;

            cr.set_line_width(1.0);
            set_source(cr, GRID);
            for y in &ticks {
                let pixel = plot.top + (1.0 - y) * height_px;
                cr.move_to(plot.left, pixel);
                cr.line_to(plot.right, pixel);
                let _ = cr.stroke();
            }
            draw(cr, &plot);

            cr.set_line_width(1.0);
            set_source(cr, AXIS_TICK);
            for x in tick_positions.borrow().iter() {
                let pixel = plot.left + x * (plot.right - plot.left);
                cr.move_to(pixel, plot.bottom);
                cr.line_to(pixel, plot.bottom + 4.0);
                let _ = cr.stroke();
            }
        });
    }

    let uniform = matches!(x_axis, XAxis::Endpoints(_));
    let candidates: Vec<(f64, String)> = match x_axis {
        XAxis::Fixed(labels) => labels,
        XAxis::Endpoints(labels) => {
            let bins = labels.len().saturating_sub(1).max(1);
            labels
                .into_iter()
                .enumerate()
                .map(|(index, text)| (index as f64 / bins as f64, text))
                .collect()
        }
    };
    let mut entries = Vec::with_capacity(candidates.len());
    let mut max_label_width = 0.0_f64;
    let mut label_height = 1;
    for (position, text) in candidates {
        let label = gtk::Label::builder()
            .label(&text)
            .xalign(0.0)
            .css_classes(["caption", "dim-label"])
            .build();
        let (_, natural_width, _, _) = label.measure(gtk::Orientation::Horizontal, -1);
        let (_, natural_height, _, _) = label.measure(gtk::Orientation::Vertical, -1);
        max_label_width = max_label_width.max(f64::from(natural_width));
        label_height = label_height.max(natural_height);
        entries.push(XEntry {
            label,
            width: f64::from(natural_width),
            position,
        });
    }

    // An overlay child does not affect the parent's size request, so the
    // labels cannot feed their current positions back into the frame width.
    // A blank spacer fixes the row height while the labels sit over the plot.
    let spacer = gtk::Box::new(gtk::Orientation::Horizontal, 0);
    spacer.set_hexpand(true);
    spacer.set_height_request(label_height);
    let x_labels = gtk::Overlay::builder()
        .name("chart-x-labels")
        .hexpand(true)
        .child(&spacer)
        .build();
    for entry in &entries {
        entry.label.set_halign(gtk::Align::Start);
        entry.label.set_valign(gtk::Align::Start);
        entry.label.set_visible(false);
        x_labels.add_overlay(&entry.label);
        x_labels.set_measure_overlay(&entry.label, false);
    }

    {
        let tick_positions = Rc::clone(&tick_positions);
        area.connect_resize(move |area, width, _height| {
            let plot_width = (f64::from(width) - 2.0 * PADDING_SIDE).max(1.0);
            let stride = if uniform {
                endpoint_stride(entries.len(), plot_width, max_label_width)
            } else {
                1
            };
            let mut visible_positions = Vec::new();
            for (index, entry) in entries.iter().enumerate() {
                let show = !uniform || index % stride == 0;
                entry.label.set_visible(show);
                if !show {
                    continue;
                }
                visible_positions.push(entry.position);
                let left = if entry.position <= 0.0 {
                    0.0
                } else if entry.position >= 1.0 {
                    (plot_width - entry.width).max(0.0)
                } else {
                    (entry.position * plot_width - entry.width / 2.0).max(0.0)
                };
                entry.label.set_margin_start(left.round() as i32);
            }
            *tick_positions.borrow_mut() = visible_positions;
            area.queue_draw();
        });
    }

    let row = gtk::Box::new(gtk::Orientation::Horizontal, 4);
    if let Some(axis) = &axis {
        row.append(axis);
    }
    row.append(&area);

    // The x labels belong to the plot, not to the whole row: inset them past
    // the y rail (when there is one) and the plot's own side padding so the
    // first endpoint sits under the first bar's edge.
    x_labels.set_margin_start(
        ((if axis.is_some() {
            axis_width + 4.0
        } else {
            0.0
        }) + PADDING_SIDE) as i32,
    );
    x_labels.set_margin_end(PADDING_SIDE as i32);

    let root = gtk::Box::new(gtk::Orientation::Vertical, 2);
    root.append(&row);
    root.append(&x_labels);
    root.upcast()
}

/// A small coloured line plus its label.
fn legend_item(label: MessageKey, swatch: &str) -> gtk::Box {
    let item = gtk::Box::new(gtk::Orientation::Horizontal, 5);
    item.append(
        &gtk::Box::builder()
            .width_request(14)
            .height_request(3)
            .valign(gtk::Align::Center)
            .css_classes(["chart-swatch", swatch])
            .build(),
    );
    item.append(
        &gtk::Label::builder()
            .label(t0(label))
            .css_classes(["caption", "dim-label"])
            .build(),
    );
    item
}

/// Time-distribution bars over solve time, with the solve-count axis on the
/// left. Heights are relative to the top count tick, which is the busiest bin
/// rounded up to a whole step.
pub fn histogram_chart(histogram: &Histogram) -> gtk::Widget {
    let max_count = histogram.plot_max_count as f64;
    let ticks: Vec<YTick> = histogram
        .ticks
        .iter()
        .map(|tick| YTick {
            label: format_count(tick.count as f64),
            y: tick.y,
        })
        .collect();

    let mut endpoints: Vec<String> = histogram
        .bins
        .iter()
        .map(|bin| format_time(bin.start_ms, false))
        .collect();
    endpoints.push(format_time(
        histogram.bins[histogram.bins.len() - 1].end_ms,
        false,
    ));

    let bins: Vec<(f64, usize)> = histogram
        .bins
        .iter()
        .map(|bin| (bin.start_ms, bin.count))
        .collect();

    chart_frame(
        "histogram-chart",
        ticks,
        XAxis::Endpoints(endpoints),
        move |cr, plot| {
            let width = plot.right - plot.left;
            let height = plot.bottom - plot.top;
            let slot = width / bins.len() as f64;
            let bar_width = (slot - 2.0).max(1.0);

            set_source(cr, BAR);
            for (index, (_, count)) in bins.iter().enumerate() {
                if *count == 0 {
                    continue;
                }
                let bar_height = (*count as f64 / max_count) * height;
                cr.rectangle(
                    plot.left + index as f64 * slot + 1.0,
                    plot.bottom - bar_height,
                    bar_width,
                    bar_height.max(1.0),
                );
            }
            let _ = cr.fill();
        },
    )
}

/// Single/ao5/ao12 lines over solve order, with the value axis on the left.
pub fn trend_chart(trend: &Trend) -> gtk::Widget {
    let ticks: Vec<YTick> = trend
        .ticks
        .iter()
        .map(|tick| YTick {
            label: axis_time_label(tick.value_ms, trend.step_ms),
            y: tick.y,
        })
        .collect();
    let x_labels = if trend.count == 1 {
        XAxis::Fixed(vec![(0.5, "1".to_string())])
    } else {
        XAxis::Fixed(vec![(0.0, "1".to_string()), (1.0, trend.count.to_string())])
    };

    type ChartSegments = Vec<Vec<(f64, f64)>>;
    let series: Vec<(StatKind, ChartSegments)> = trend
        .series
        .iter()
        .map(|series| {
            (
                series.kind,
                series
                    .segments
                    .iter()
                    .map(|segment| segment.iter().map(|point| (point.x, point.y)).collect())
                    .collect(),
            )
        })
        .collect();

    let root = gtk::Box::new(gtk::Orientation::Vertical, 6);
    root.append(&chart_frame(
        "trend-chart",
        ticks,
        x_labels,
        move |cr, plot| {
            let width = plot.right - plot.left;
            let height = plot.bottom - plot.top;
            let x_at = |x: f64| plot.left + x * width;
            let y_at = |y: f64| plot.top + (1.0 - y) * height;

            for (kind, segments) in &series {
                if segments.is_empty() {
                    continue;
                }
                let colour = match kind {
                    StatKind::Ao5 => AO5,
                    StatKind::Ao12 => AO12,
                    _ => SINGLE,
                };
                set_source(cr, colour);
                cr.set_line_width(if *kind == StatKind::Single { 1.5 } else { 2.0 });
                for points in segments {
                    if points.len() == 1 {
                        let (x, y) = points[0];
                        cr.arc(x_at(x), y_at(y), 2.0, 0.0, std::f64::consts::PI * 2.0);
                        let _ = cr.fill();
                        continue;
                    }
                    cr.move_to(x_at(points[0].0), y_at(points[0].1));
                    for (x, y) in &points[1..] {
                        cr.line_to(x_at(*x), y_at(*y));
                    }
                    let _ = cr.stroke();
                }
            }
        },
    ));

    let legend = gtk::Box::builder()
        .orientation(gtk::Orientation::Horizontal)
        .spacing(12)
        .halign(gtk::Align::Center)
        .build();
    legend.append(&legend_item(MessageKey::StatsSingle, "single"));
    legend.append(&legend_item(MessageKey::StatsAo5, "ao5"));
    legend.append(&legend_item(MessageKey::StatsAo12, "ao12"));
    root.append(&legend);
    root.upcast()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn endpoint_stride_is_uniform_and_grows_as_the_plot_narrows() {
        // 20 bins with 40 px labels need a 68 px gap, so 500 px picks every
        // third endpoint; 1400 px fits every endpoint.
        assert_eq!(endpoint_stride(21, 500.0, 40.0), 3);
        assert_eq!(endpoint_stride(21, 1400.0, 40.0), 1);
    }

    #[test]
    fn endpoint_stride_prefers_landing_on_the_last_endpoint_without_losing_labels() {
        // Over 12 bins, strides 5 and 6 both give 3 labels; 6 lands on the
        // last endpoint.
        assert_eq!(endpoint_stride(13, 200.0, 40.0), 6);
        // Too narrow for intermediate labels: still show both ends.
        assert_eq!(endpoint_stride(21, 80.0, 40.0), 20);
    }
}
