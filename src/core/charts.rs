//! Data for the Statistics charts: a time histogram and a trend.
//!
//! The rules are ported from csTimer's GPL `distribution.js` and `trend.js` —
//! the math, not the DOM. The bin width is one tenth of the finite time range,
//! rounded up to csTimer's own step ladder (100 ms … 100 s); the trend axis
//! snaps outward to whole steps. DNFs are gaps, never points at infinity: they
//! stay out of the bins and out of every line.
//!
//! Times are effective milliseconds ([`crate::core::stats`]), so +2 and DNF
//! already happened before this module sees them.

use std::collections::HashMap;

use super::stats::{StatKind, window_at_each};

/// csTimer's automatic precision ladder, in milliseconds.
const STEPS: [f64; 10] = [
    100.0, 200.0, 500.0, 1_000.0, 2_000.0, 5_000.0, 10_000.0, 20_000.0, 50_000.0, 100_000.0,
];

/// Upper bound on the number of bins/ticks a chart may allocate. The normal
/// step ladder tops out at 100 s, which turns an absurd imported time into
/// millions of bins; beyond this range the step grows past the ladder instead.
const MAX_STEPS: usize = 256;

/// Roughly ten bins across the range, snapped to the ladder — csTimer's
/// `getBestDiff()` with automatic precision. A range of one solve still gets
/// the 100 ms floor rather than a zero-width bin. Extremely wide ranges grow
/// the step beyond the ladder so the chart stays bounded, and `magnitude_ms`
/// keeps the step wider than the floating-point resolution at that scale.
fn choose_step(range_ms: f64, magnitude_ms: f64) -> f64 {
    let range = if range_ms.is_finite() && range_ms >= 0.0 {
        range_ms
    } else {
        magnitude_ms.abs()
    };
    let target = range / 10.0;
    let mut step = STEPS[STEPS.len() - 1];
    for candidate in STEPS {
        if target < candidate {
            step = candidate;
            break;
        }
    }
    let budget = range / MAX_STEPS as f64;
    let resolution = magnitude_ms.abs() * f64::EPSILON * 16.0;
    let floor = if budget.is_finite() { budget } else { f64::MAX };
    let floor = if resolution.is_finite() {
        floor.max(resolution)
    } else {
        floor
    };
    while step < floor {
        let next = step * 2.0;
        if !next.is_finite() || next == step {
            return f64::MAX;
        }
        step = next;
    }
    if step.is_finite() && step > 0.0 {
        step
    } else {
        f64::MAX
    }
}

/// Snap to a whole step, clamping to a finite bound if the product would
/// overflow past `f64::MAX`.
fn snap(value: f64, step_ms: f64, upward: bool) -> f64 {
    let ratio = value / step_ms;
    if !ratio.is_finite() {
        return value;
    }
    let snapped = if upward { ratio.ceil() } else { ratio.floor() } * step_ms;
    if snapped.is_finite() {
        snapped
    } else if upward {
        f64::MAX
    } else {
        f64::MIN
    }
}

#[derive(Clone, Debug, PartialEq)]
pub struct HistogramBin {
    /// Inclusive lower bound, ms.
    pub start_ms: f64,
    /// Exclusive upper bound (except conceptually the final bin), ms.
    pub end_ms: f64,
    pub count: usize,
    /// Finite solves in this bin and every earlier one.
    pub cumulative: usize,
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct HistogramTick {
    pub count: usize,
    /// Vertical position, 0 at the bottom of the plot and 1 at the top.
    pub y: f64,
}

#[derive(Clone, Debug, PartialEq)]
pub struct Histogram {
    pub bins: Vec<HistogramBin>,
    pub step_ms: f64,
    /// Finite solves represented by the bins.
    pub total: usize,
    pub dnf_count: usize,
    /// Top of the count axis: the busiest bin rounded up to a whole tick.
    pub plot_max_count: usize,
    /// Count ticks, bottom to top.
    pub ticks: Vec<HistogramTick>,
}

/// A 1, 2 or 5 times a power of ten count-axis step giving roughly five
/// intervals from zero to `max_count`.
fn count_step(max_count: usize) -> usize {
    let max_count = max_count.max(1);
    let target = max_count.div_ceil(5);
    let mut magnitude = 1usize;
    loop {
        for factor in [1usize, 2, 5] {
            let Some(step) = magnitude.checked_mul(factor) else {
                return magnitude;
            };
            if step >= target {
                return step;
            }
        }
        let Some(next) = magnitude.checked_mul(10) else {
            return magnitude;
        };
        magnitude = next;
    }
}

/// The count axis and its ticks. The top tick is the busiest bin rounded up to
/// the step, so the bars never cross the highest grid line.
fn count_ticks(max_count: usize) -> (usize, Vec<HistogramTick>) {
    let max_count = max_count.max(1);
    let step = count_step(max_count);
    let intervals = max_count.div_ceil(step);
    let (plot_max_count, counts): (usize, Vec<usize>) = match step.checked_mul(intervals) {
        Some(axis_max) => (
            axis_max,
            (0..=intervals).map(|index| index * step).collect(),
        ),
        None => {
            // Only reachable near `usize::MAX`, where rounding the top up
            // would overflow: keep the real maximum as the last tick.
            let mut counts: Vec<usize> = (0..intervals).map(|index| index * step).collect();
            counts.push(max_count);
            (max_count, counts)
        }
    };
    let ticks = counts
        .into_iter()
        .map(|count| HistogramTick {
            count,
            y: count as f64 / plot_max_count as f64,
        })
        .collect();
    (plot_max_count, ticks)
}

/// Count finite times into equal bins. The bins run from the bin containing
/// the best time to the bin containing the worst, including empty bins in
/// between so a gap in the distribution is visible. `None` when the session
/// has no finite solve at all.
pub fn histogram(times: &[f64]) -> Option<Histogram> {
    let mut best = f64::INFINITY;
    let mut worst = f64::NEG_INFINITY;
    let mut total = 0;
    let mut dnf_count = 0;

    for &time in times {
        if !time.is_finite() {
            dnf_count += 1;
            continue;
        }
        total += 1;
        if time < best {
            best = time;
        }
        if time > worst {
            worst = time;
        }
    }
    if total == 0 {
        return None;
    }

    let step_ms = choose_step(worst - best, best.abs().max(worst.abs()));
    let first = (best / step_ms).floor();
    let last = (worst / step_ms).floor();
    let raw_bins = if last.is_finite() && first.is_finite() {
        (last - first).clamp(0.0, MAX_STEPS as f64 + 1.0)
    } else {
        0.0
    };
    let bin_count = raw_bins as usize + 1;
    let last_offset = (bin_count - 1) as i64;
    let mut counts: HashMap<i64, usize> = HashMap::new();
    for &time in times {
        if !time.is_finite() {
            continue;
        }
        let offset = ((time / step_ms).floor() - first) as i64;
        *counts.entry(offset.clamp(0, last_offset)).or_insert(0) += 1;
    }

    let mut bins = Vec::with_capacity(bin_count);
    let mut cumulative = 0;
    for offset in 0..bin_count {
        let index = first + offset as f64;
        let start_ms = index * step_ms;
        let count = counts.get(&(offset as i64)).copied().unwrap_or(0);
        cumulative += count;
        bins.push(HistogramBin {
            start_ms,
            end_ms: start_ms + step_ms,
            count,
            cumulative,
        });
    }
    let max_count = bins.iter().map(|bin| bin.count).max().unwrap_or(1);
    let (plot_max_count, ticks) = count_ticks(max_count);
    Some(Histogram {
        bins,
        step_ms,
        total,
        dnf_count,
        plot_max_count,
        ticks,
    })
}

/// A point in chart space: `x` and `y` are both 0 (left/bottom) to 1.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct TrendPoint {
    pub x: f64,
    pub y: f64,
}

#[derive(Clone, Debug, PartialEq)]
pub struct TrendSeries {
    pub kind: StatKind,
    /// Connected runs of finite points. A DNF (or an incomplete window) ends
    /// the current run, so the UI draws each run separately and leaves a gap
    /// instead of bridging across it.
    pub segments: Vec<Vec<TrendPoint>>,
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct TrendTick {
    pub value_ms: f64,
    /// Vertical position, 0 at the bottom of the plot and 1 at the top.
    pub y: f64,
}

#[derive(Clone, Debug, PartialEq)]
pub struct Trend {
    /// Single, ao5, ao12 — in that draw order.
    pub series: Vec<TrendSeries>,
    pub ticks: Vec<TrendTick>,
    pub plot_min_ms: f64,
    pub plot_max_ms: f64,
    pub step_ms: f64,
    /// All solves, DNFs included (the x axis counts them).
    pub count: usize,
    pub dnf_count: usize,
}

/// Split a series into connected runs at every non-finite value (a DNF or an
/// incomplete window). Empty runs are omitted.
fn trend_segments(
    values: impl IntoIterator<Item = f64>,
    x_at: impl Fn(usize) -> f64,
    y_at: impl Fn(f64) -> f64,
) -> Vec<Vec<TrendPoint>> {
    let mut segments = Vec::new();
    let mut current = Vec::new();
    for (index, value) in values.into_iter().enumerate() {
        if value.is_finite() {
            current.push(TrendPoint {
                x: x_at(index),
                y: y_at(value),
            });
        } else if !current.is_empty() {
            segments.push(std::mem::take(&mut current));
        }
    }
    if !current.is_empty() {
        segments.push(current);
    }
    segments
}

/// The trend chart's series and value axis. X is solve order: 0 is the
/// oldest solve and 1 the newest, so a DNF leaves a horizontal gap rather than
/// a spike. The ao5/ao12 points sit at the *last* solve of their window, the
/// same x the solve list gives that average.
pub fn trend(times: &[f64]) -> Option<Trend> {
    let ao5 = window_at_each(times, StatKind::Ao5);
    let ao12 = window_at_each(times, StatKind::Ao12);
    trend_from_values(times, &ao5, &ao12)
}

/// [`trend`] with the per-solve ao5 and ao12 windows already computed.
pub fn trend_from_values(times: &[f64], ao5: &[f64], ao12: &[f64]) -> Option<Trend> {
    let mut best = f64::INFINITY;
    let mut worst = f64::NEG_INFINITY;
    let mut count = 0;
    let mut dnf_count = 0;

    for &time in times {
        if !time.is_finite() {
            dnf_count += 1;
            continue;
        }
        count += 1;
        if time < best {
            best = time;
        }
        if time > worst {
            worst = time;
        }
    }
    if count == 0 {
        return None;
    }

    let step_ms = choose_step(worst - best, best.abs().max(worst.abs()));
    let mut plot_min_ms = snap(best, step_ms, false);
    let mut plot_max_ms = snap(worst, step_ms, true);
    if plot_max_ms <= plot_min_ms {
        let upper = plot_min_ms + step_ms;
        if upper.is_finite() && upper > plot_min_ms {
            plot_max_ms = upper;
        } else {
            let lower = plot_max_ms - step_ms;
            if lower.is_finite() && lower < plot_max_ms {
                plot_min_ms = lower;
            } else {
                plot_min_ms = best;
                plot_max_ms = worst;
                if plot_max_ms <= plot_min_ms {
                    let delta = (best.abs() * f64::EPSILON).max(f64::MIN_POSITIVE);
                    plot_min_ms = best;
                    plot_max_ms = best + delta;
                    if plot_max_ms.partial_cmp(&plot_min_ms) != Some(std::cmp::Ordering::Greater) {
                        plot_min_ms = best - delta;
                    }
                }
            }
        }
    }

    let raw_height = plot_max_ms - plot_min_ms;
    let scale = if raw_height.is_finite() && raw_height > 0.0 {
        1.0
    } else {
        plot_min_ms.abs().max(plot_max_ms.abs()).max(1.0)
    };
    let scaled_min = plot_min_ms / scale;
    let scaled_height = plot_max_ms / scale - scaled_min;

    let total = times.len();
    let x_at = |index: usize| -> f64 {
        if total <= 1 {
            0.5
        } else {
            index as f64 / (total - 1) as f64
        }
    };
    let y_at = |value: f64| -> f64 {
        if scaled_height > 0.0 && scaled_height.is_finite() {
            ((value / scale - scaled_min) / scaled_height).clamp(0.0, 1.0)
        } else {
            0.5
        }
    };

    let mut series = vec![TrendSeries {
        kind: StatKind::Single,
        segments: trend_segments(times.iter().copied(), x_at, y_at),
    }];
    for (kind, values) in [(StatKind::Ao5, ao5), (StatKind::Ao12, ao12)] {
        series.push(TrendSeries {
            kind,
            segments: trend_segments(values.iter().copied(), x_at, y_at),
        });
    }

    let span_steps = (plot_max_ms - plot_min_ms) / step_ms;
    let tick_count = if span_steps.is_finite() && span_steps >= 0.0 {
        (span_steps.floor() as usize)
            .saturating_add(1)
            .min(MAX_STEPS + 2)
    } else {
        MAX_STEPS + 2
    };
    let mut ticks = Vec::with_capacity(tick_count);
    for index in 0..tick_count {
        let value_ms = plot_min_ms + index as f64 * step_ms;
        if !value_ms.is_finite()
            || ticks
                .last()
                .is_some_and(|previous: &TrendTick| value_ms <= previous.value_ms)
        {
            break;
        }
        ticks.push(TrendTick {
            value_ms,
            y: y_at(value_ms),
        });
    }
    Some(Trend {
        series,
        ticks,
        plot_min_ms,
        plot_max_ms,
        step_ms,
        count,
        dnf_count,
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    const INF: f64 = f64::INFINITY;

    #[test]
    fn bins_finite_times_on_cstimer_step_ladder() {
        // best 1000, worst 3900 → range 2900 → 290 ms target → 500 ms step.
        let chart = histogram(&[1_000.0, 1_100.0, 3_900.0]).expect("finite solves");
        assert_eq!(chart.step_ms, 500.0);
        assert_eq!(chart.bins.len(), 6);
        let shape: Vec<(f64, usize, usize)> = chart
            .bins
            .iter()
            .map(|bin| (bin.start_ms, bin.count, bin.cumulative))
            .collect();
        assert_eq!(
            shape,
            vec![
                (1_000.0, 2, 2),
                (1_500.0, 0, 2),
                (2_000.0, 0, 2),
                (2_500.0, 0, 2),
                (3_000.0, 0, 2),
                (3_500.0, 1, 3),
            ]
        );
        assert_eq!(chart.total, 3);
        assert_eq!(chart.dnf_count, 0);
    }

    #[test]
    fn keeps_dnfs_out_of_the_bins_and_counts_them_separately() {
        let chart = histogram(&[1_000.0, INF, INF]).expect("one finite solve");
        assert_eq!(
            chart.bins,
            vec![HistogramBin {
                start_ms: 1_000.0,
                end_ms: 1_100.0,
                count: 1,
                cumulative: 1,
            }]
        );
        assert_eq!(chart.total, 1);
        assert_eq!(chart.dnf_count, 2);
    }

    #[test]
    fn histogram_has_a_nice_count_axis_from_zero_to_the_rounded_maximum() {
        // Seven solves in one bin → top rounds from 7 to 8 in steps of 2.
        let chart = histogram(&[1_000.0; 7]).expect("finite solves");
        assert_eq!(chart.plot_max_count, 8);
        let ticks: Vec<(usize, f64)> = chart
            .ticks
            .iter()
            .map(|tick| (tick.count, tick.y))
            .collect();
        assert_eq!(
            ticks,
            vec![(0, 0.0), (2, 0.25), (4, 0.5), (6, 0.75), (8, 1.0),]
        );
    }

    #[test]
    fn histogram_count_axis_survives_the_largest_count() {
        let (plot_max_count, ticks) = count_ticks(usize::MAX);
        assert_eq!(plot_max_count, usize::MAX);
        assert_eq!(ticks.first().expect("zero tick").count, 0);
        assert_eq!(ticks.last().expect("top tick").count, usize::MAX);
        assert_eq!(ticks.last().expect("top tick").y, 1.0);
    }

    #[test]
    fn returns_none_when_every_solve_is_a_dnf() {
        assert_eq!(histogram(&[INF, INF]), None);
        assert_eq!(histogram(&[]), None);
    }

    #[test]
    fn falls_back_to_the_100_ms_floor_for_a_single_time() {
        let chart = histogram(&[12_340.0]).expect("one finite solve");
        assert_eq!(chart.step_ms, 100.0);
        assert_eq!(chart.bins.len(), 1);
        assert_eq!(chart.bins[0].count, 1);
    }

    #[test]
    fn caps_a_very_wide_range_at_the_100_s_step() {
        let chart = histogram(&[0.0, 5_000_000.0]).expect("finite solves");
        assert_eq!(chart.step_ms, 100_000.0);
        assert_eq!(chart.bins.len(), 51);
    }

    #[test]
    fn bounds_the_bins_and_ticks_for_an_absurd_finite_range() {
        let huge = 86_400_000_000_000.0; // billions of days
        let chart = histogram(&[0.0, 1_000.0, huge]).expect("finite solves");
        assert!(chart.bins.len() <= MAX_STEPS + 2, "{}", chart.bins.len());
        assert_eq!(chart.bins.iter().map(|bin| bin.count).sum::<usize>(), 3);

        let view = trend(&[0.0, 1_000.0, huge]).expect("finite solves");
        assert!(view.ticks.len() <= MAX_STEPS + 2, "{}", view.ticks.len());
    }

    #[test]
    fn trend_normalizes_singles_and_places_ao5_at_the_window_end() {
        let chart =
            trend(&[1_000.0, 1_500.0, 2_000.0, 2_500.0, 3_000.0, 3_500.0]).expect("finite solves");
        assert_eq!(chart.step_ms, 500.0);
        assert_eq!(chart.plot_min_ms, 1_000.0);
        assert_eq!(chart.plot_max_ms, 3_500.0);
        let ticks: Vec<f64> = chart.ticks.iter().map(|tick| tick.value_ms).collect();
        assert_eq!(
            ticks,
            vec![1_000.0, 1_500.0, 2_000.0, 2_500.0, 3_000.0, 3_500.0]
        );
        assert_eq!(chart.series[0].kind, StatKind::Single);
        assert_eq!(
            chart.series[0].segments,
            vec![vec![
                TrendPoint { x: 0.0, y: 0.0 },
                TrendPoint { x: 0.2, y: 0.2 },
                TrendPoint { x: 0.4, y: 0.4 },
                TrendPoint { x: 0.6, y: 0.6 },
                TrendPoint { x: 0.8, y: 0.8 },
                TrendPoint { x: 1.0, y: 1.0 },
            ]]
        );
        assert_eq!(chart.series[1].kind, StatKind::Ao5);
        assert_eq!(
            chart.series[1].segments,
            vec![vec![
                TrendPoint { x: 0.8, y: 0.4 },
                TrendPoint { x: 1.0, y: 0.6 }
            ]]
        );
        assert!(chart.series[2].segments.is_empty());
    }

    #[test]
    fn trend_leaves_dnfs_as_gaps_in_the_single_line() {
        let chart = trend(&[1_000.0, INF, 3_000.0]).expect("finite solves");
        assert_eq!(
            chart.series[0].segments,
            vec![
                vec![TrendPoint { x: 0.0, y: 0.0 }],
                vec![TrendPoint { x: 1.0, y: 1.0 }],
            ]
        );
        assert_eq!(chart.dnf_count, 1);
    }

    #[test]
    fn trend_breaks_the_line_around_a_middle_dnf_and_ignores_edges() {
        let chart =
            trend(&[INF, 1_000.0, 2_000.0, INF, 3_000.0, 4_000.0, INF]).expect("finite solves");
        let segments = &chart.series[0].segments;
        assert_eq!(segments.len(), 2);
        assert_eq!(segments[0].len(), 2);
        assert_eq!(segments[1].len(), 2);
        // X still counts every solve, DNFs included.
        assert_eq!(segments[0][0].x, 1.0 / 6.0);
        assert_eq!(segments[0][1].x, 2.0 / 6.0);
        assert_eq!(segments[1][0].x, 4.0 / 6.0);
        assert_eq!(segments[1][1].x, 5.0 / 6.0);
        assert_eq!(chart.dnf_count, 3);
    }

    #[test]
    fn trend_breaks_the_average_line_at_a_dnf_window() {
        // A five-window with only one DNF trims it as the worst solve and stays
        // finite; the windows containing both DNFs are gaps, and the line
        // resumes once the older one leaves the window.
        let times = [
            10_000.0, 10_000.0, 10_000.0, 10_000.0, 10_000.0, INF, INF, 10_000.0, 10_000.0,
            10_000.0, 10_000.0, 10_000.0,
        ];
        let chart = trend(&times).expect("finite solves");
        let ao5 = &chart.series[1].segments;
        assert_eq!(ao5.len(), 2);
        assert_eq!(
            ao5[0].iter().map(|point| point.x).collect::<Vec<_>>(),
            vec![4.0 / 11.0, 5.0 / 11.0]
        );
        assert_eq!(
            ao5[1].iter().map(|point| point.x).collect::<Vec<_>>(),
            vec![10.0 / 11.0, 11.0 / 11.0]
        );
    }

    #[test]
    fn trend_plots_one_solve_in_the_middle_of_the_x_axis() {
        let chart = trend(&[12_340.0]).expect("one finite solve");
        assert_eq!(
            chart.series[0].segments,
            vec![vec![TrendPoint { x: 0.5, y: 0.4 }]]
        );
        assert_eq!(chart.plot_min_ms, 12_300.0);
        assert_eq!(chart.plot_max_ms, 12_400.0);
    }

    #[test]
    fn trend_from_values_matches_trend() {
        let times = [10_000.0, 12_000.0, 11_000.0, 13_000.0, 9_000.0, 14_000.0];
        let ao5 = window_at_each(&times, StatKind::Ao5);
        let ao12 = window_at_each(&times, StatKind::Ao12);
        assert_eq!(trend_from_values(&times, &ao5, &ao12), trend(&times));
    }

    #[test]
    fn trend_returns_none_when_every_solve_is_a_dnf() {
        assert_eq!(trend(&[INF]), None);
    }
}
