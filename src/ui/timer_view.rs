//! The big timer readout, its hint line and the averages strip.

use std::cell::{Cell, RefCell};
use std::rc::Rc;

use gtk4 as gtk;
use gtk4::prelude::*;

use crate::core::i18n::{MessageKey, Param, t, t0};
use crate::core::time::{Penalty, format_inspection, format_solve, format_time};
use crate::core::timer::{INSPECTION_DNF_MS, TimerSnapshot, TimerState};

use super::font_size::FontSize;
use super::stats_strip::StatsStrip;

fn hint_for(state: TimerState) -> MessageKey {
    match state {
        TimerState::Idle => MessageKey::TimerHintIdle,
        TimerState::Holding => MessageKey::TimerHintHolding,
        TimerState::Ready => MessageKey::TimerHintReady,
        TimerState::InspectionReady => MessageKey::TimerHintInspectionReady,
        TimerState::Inspecting => MessageKey::TimerHintInspecting,
        TimerState::Running => MessageKey::TimerHintRunning,
        TimerState::Stopped => MessageKey::TimerHintIdle,
    }
}

fn state_class(state: TimerState) -> &'static str {
    match state {
        TimerState::Idle => "state-idle",
        TimerState::Holding => "state-holding",
        TimerState::Ready => "state-ready",
        TimerState::InspectionReady => "state-inspection-ready",
        TimerState::Inspecting => "state-inspecting",
        TimerState::Running => "state-running",
        TimerState::Stopped => "state-stopped",
    }
}

#[derive(Clone, Copy, PartialEq)]
struct LabelInputs {
    state: TimerState,
    elapsed_bits: u64,
    inspection_bits: u64,
    penalty: Option<Penalty>,
}

#[derive(Clone, Copy, PartialEq)]
struct HintInputs {
    state: TimerState,
    external: bool,
    unavailable: bool,
}

/// What the readout last painted. Rendering is called from every timer frame
/// and from each input event; unchanged text and classes must not re-apply
/// GTK properties.
struct RenderCache {
    label_inputs: Option<LabelInputs>,
    label_text: String,
    label_state: Option<TimerState>,
    label_expired: bool,
    hint_inputs: Option<HintInputs>,
    hint_text: String,
}

pub struct TimerView {
    pub widget: gtk::Box,
    label: gtk::Label,
    hint: gtk::Label,
    strip: Rc<StatsStrip>,
    font: FontSize,
    chrome_visible: Cell<bool>,
    external_input: Cell<bool>,
    unavailable: Cell<bool>,
    cache: RefCell<RenderCache>,
}

impl TimerView {
    pub fn new(strip: Rc<StatsStrip>) -> Rc<Self> {
        let label = gtk::Label::builder()
            .label("0.00")
            .css_classes(["timer-display", "numeric", "state-idle"])
            .build();

        let idle_hint = t0(MessageKey::TimerHintIdle);
        let hint = gtk::Label::builder()
            .label(&idle_hint)
            .css_classes(["dim-label"])
            .build();

        let widget = gtk::Box::builder()
            .orientation(gtk::Orientation::Vertical)
            .spacing(2)
            .halign(gtk::Align::Center)
            .valign(gtk::Align::Center)
            .hexpand(true)
            .vexpand(true)
            .build();
        widget.append(&label);
        widget.append(&hint);
        widget.append(&strip.widget);

        Rc::new(Self {
            widget,
            label,
            hint,
            strip,
            font: FontSize::new(".timer-display"),
            chrome_visible: Cell::new(true),
            external_input: Cell::new(false),
            unavailable: Cell::new(false),
            cache: RefCell::new(RenderCache {
                label_inputs: None,
                label_text: "0.00".into(),
                label_state: Some(TimerState::Idle),
                label_expired: false,
                hint_inputs: Some(HintInputs {
                    state: TimerState::Idle,
                    external: false,
                    unavailable: false,
                }),
                hint_text: idle_hint,
            }),
        })
    }

    /// The hint line follows the input source: an external Stackmat timer
    /// starts and stops the solve itself, so keyboard/touch wording is wrong.
    pub fn set_external_mode(&self, external: bool) {
        self.external_input.set(external);
    }

    /// Whether the configured external timer is currently unavailable.
    pub fn set_unavailable(&self, unavailable: bool) {
        self.unavailable.set(unavailable);
    }

    /// Hide the hint and the averages for the distraction-free timer view; the
    /// readout stays, and its font size is untouched.
    pub fn set_chrome_visible(&self, visible: bool) {
        if visible == self.chrome_visible.get() {
            return;
        }
        self.chrome_visible.set(visible);
        self.hint.set_visible(visible);
        self.strip.widget.set_visible(visible);
    }

    /// The readout's font size follows the layout curve and the user's scale.
    pub fn set_font_size(&self, px: f64) {
        self.font.set(px);
    }

    /// Redraw for a new snapshot. The inspection countdown stays up through the
    /// hold that starts the run; a stopped solve shows its graded result, so
    /// the readout always matches what the list records.
    pub fn render(&self, snapshot: &TimerSnapshot) {
        let mut cache = self.cache.borrow_mut();

        let label_inputs = LabelInputs {
            state: snapshot.state,
            elapsed_bits: snapshot.elapsed_ms.to_bits(),
            inspection_bits: snapshot.inspection_ms.to_bits(),
            penalty: snapshot.penalty,
        };
        if cache.label_inputs != Some(label_inputs) {
            cache.label_inputs = Some(label_inputs);
            let in_inspection = snapshot.state == TimerState::Inspecting
                || (snapshot.inspection_ms > 0.0
                    && matches!(snapshot.state, TimerState::Holding | TimerState::Ready));

            let text = if in_inspection {
                format_inspection(snapshot.inspection_ms)
            } else if snapshot.state == TimerState::Stopped && snapshot.penalty.is_some() {
                format_solve(snapshot.elapsed_ms, snapshot.penalty)
            } else {
                format_time(snapshot.elapsed_ms, false)
            };
            if cache.label_text != text {
                self.label.set_label(&text);
                cache.label_text = text;
            }

            let expired = in_inspection && snapshot.inspection_ms >= INSPECTION_DNF_MS;
            if cache.label_state != Some(snapshot.state) || cache.label_expired != expired {
                let mut classes = vec!["timer-display", "numeric", state_class(snapshot.state)];
                if expired {
                    classes.push("expired");
                }
                self.label.set_css_classes(&classes);
                cache.label_state = Some(snapshot.state);
                cache.label_expired = expired;
            }
        }

        let external = self.external_input.get();
        let unavailable = self.unavailable.get();
        let hint_inputs = HintInputs {
            state: snapshot.state,
            external,
            unavailable,
        };
        if cache.hint_inputs != Some(hint_inputs) {
            cache.hint_inputs = Some(hint_inputs);
            let hint = if external {
                if snapshot.state == TimerState::Running {
                    MessageKey::TimerHintExternalRunning
                } else {
                    MessageKey::TimerHintExternalIdle
                }
            } else {
                hint_for(snapshot.state)
            };
            let hint = t0(hint);
            let hint = if unavailable {
                t(
                    MessageKey::TimerHintUnavailable,
                    &[("hint", Param::Text(&hint))],
                )
            } else {
                hint
            };
            if cache.hint_text != hint {
                self.hint.set_label(&hint);
                cache.hint_text = hint;
            }
        }
    }
}
