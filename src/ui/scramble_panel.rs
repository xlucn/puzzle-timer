//! The scramble above the timer, and its diagram.
//!
//! Three states, one slot:
//!
//! ```text
//!   scramble   → show it (wrapped); the diagram sits in the lower area
//!   generating → the previous scramble stays as a dimmed ghost under a
//!                spinner, so the timer holds still
//!   error      → the reason, in the error colour, over the ghost
//! ```
//!
//! The panel renders the picture but does not place it: `mod.rs` owns the dock
//! that puts it beside the timer or in its bottom-right cell.

use std::cell::{Cell, RefCell};
use std::rc::Rc;

use gtk4 as gtk;
use gtk4::prelude::*;
use libadwaita as adw;

use super::diagram_slot::DiagramSlot;
use super::font_size::FontSize;
use crate::core::i18n::{MessageKey, Param, t, t0};
use crate::core::layout::{SCRAMBLE_PANEL_MARGIN_BOTTOM_PX, SCRAMBLE_PANEL_MARGIN_TOP_PX};

const PANEL_SPACING: i32 = 6;

/// "Not decided yet": every cap starts unset and the first layout pass fills it
/// in before the window is presented.
const UNSET: i32 = -1;

/// How much taller than its viewport the text must be before the panel offers
/// to expand it. Sub-pixel layout noise must not turn a fitting scramble into
/// a click target.
const OVERFLOW_EPSILON: f64 = 0.5;
/// A modest readability boost when the scramble owns the whole content area.
const EXPANDED_FONT_SCALE: f64 = 1.25;

fn hint_visible(content_overflows: bool, expanded: bool, at_bottom: bool) -> bool {
    content_overflows && !expanded && !at_bottom
}

fn at_scroll_bottom(value: f64, upper: f64, page_size: f64, line_height: f64) -> bool {
    value + page_size >= upper - line_height.max(1.0) * 0.5
}

fn scramble_font_px(base: f64, expanded: bool) -> f64 {
    if expanded {
        base * EXPANDED_FONT_SCALE
    } else {
        base
    }
}

/// Whether the text is taller than the slot it was given.
fn overflows(upper: f64, page_size: f64) -> bool {
    upper > page_size + OVERFLOW_EPSILON
}

/// A declared size as `GdkPaintable` can report it. csTimer declares some
/// images with a fractional size (4x4 is 526×392.667) while the intrinsic
/// getters answer whole px, so accept floor/ceil/round.
fn plausible_size(reported: i32, declared: f64) -> bool {
    reported as f64 == declared.floor()
        || reported as f64 == declared.ceil()
        || reported as f64 == declared.round()
}

/// `font: 40px Arial` → `font-size:40px;font-family:Arial`. `Gtk.Svg`'s
/// minimal CSS declines the shorthand and the label would render at the wrong
/// size; expanding it is the whole difference.
fn expand_font_shorthand(svg: &str) -> String {
    const NEEDLE: &str = "font:";
    let mut out = String::with_capacity(svg.len());
    let mut rest = svg;
    while let Some(start) = rest.find(NEEDLE) {
        out.push_str(&rest[..start]);
        let after = &rest[start + NEEDLE.len()..];
        if let Some((expanded, tail)) = expand_font_value(after) {
            out.push_str(&expanded);
            rest = tail;
        } else {
            // Leave an unrecognised value alone, but move past the needle so
            // the scan makes progress.
            out.push_str(NEEDLE);
            rest = after;
        }
    }
    out.push_str(rest);
    out
}

/// `40px Arial` → (`font-size:40px;font-family:Arial`, the rest). `None` when
/// the value is not a size-and-family pair the shorthand can be expanded from.
fn expand_font_value(value: &str) -> Option<(String, &str)> {
    let trimmed = value.trim_start();
    let digits = trimmed
        .find(|c: char| !c.is_ascii_digit() && c != '.')
        .unwrap_or(trimmed.len());
    let size = &trimmed[..digits];
    if size.is_empty() {
        return None;
    }
    let after_size = trimmed[digits..].strip_prefix("px")?;
    // `\s+` in the original: the family is separated from the size.
    let separated = after_size.strip_prefix(char::is_whitespace)?;
    let family_start = separated.trim_start();
    let family_end = family_start
        .find(|c: char| !(c.is_alphanumeric() || c == '-' || c == '_'))
        .unwrap_or(family_start.len());
    let family = &family_start[..family_end];
    if family.is_empty() {
        return None;
    }
    Some((
        format!("font-size:{size}px;font-family:{family}"),
        &family_start[family_end..],
    ))
}

/// csTimer's SVG quirks, rewritten on the way in: literal `undefined` colours
/// and the `font:` shorthand its generator emits. A `viewBox` is added when it
/// is missing so the content scales with the box it is drawn into.
fn rewrite_svg(svg: &str) -> Option<(String, f64, f64)> {
    let root_end = svg.find('>')?;
    let root = &svg[..=root_end];
    if !root.starts_with("<svg") {
        return None;
    }
    let declared_width = attr(root, "width")?;
    let declared_height = attr(root, "height")?;
    // NaN is csTimer's own answer for a type with no drawing rule.
    if !(declared_width.is_finite() && declared_height.is_finite())
        || declared_width <= 0.0
        || declared_height <= 0.0
    {
        return None;
    }

    let mut with_view_box = root.to_string();
    if !root.contains("viewBox=") {
        with_view_box = format!(
            "<svg{} viewBox=\"0 0 {declared_width} {declared_height}\">",
            &root[4..root.len() - 1]
        );
    }
    let mut rewritten = format!("{with_view_box}{}", &svg[root_end + 1..]);
    rewritten = rewritten
        .replace("fill:undefined", "fill:#000000")
        .replace("stroke:undefined", "stroke:#ffdddd");
    Some((
        expand_font_shorthand(&rewritten),
        declared_width,
        declared_height,
    ))
}

/// The numeric value of `name="…"` in an element's opening tag.
fn attr(root: &str, name: &str) -> Option<f64> {
    let start = root.find(&format!("{name}=\""))? + name.len() + 2;
    let rest = &root[start..];
    let end = rest.find('"')?;
    rest[..end].parse().ok()
}

/// An SVG string → a `gtk::Svg` paintable at the SVG's own size, or `None`
/// when it cannot be parsed (a broken picture must not cost the scramble).
fn svg_paintable(svg: &str) -> Option<gtk::Svg> {
    let (rewritten, width, height) = rewrite_svg(svg)?;
    let bytes = glib::Bytes::from(rewritten.as_bytes());
    let paintable = gtk::Svg::new();
    // Any warning left after the rewrites above is new: report it once per
    // distinct message (an image repeats the same style on every label)
    // rather than failing the picture — a partial render still beats none.
    {
        let warnings = Rc::new(RefCell::new(Vec::<String>::new()));
        let sink = Rc::clone(&warnings);
        paintable
            .connect_error(move |_, error| sink.borrow_mut().push(error.message().to_string()));
        paintable.load_from_bytes(&bytes);
        let warnings = warnings.borrow();
        if !warnings.is_empty() {
            let mut unique: Vec<&String> = warnings.iter().collect::<Vec<_>>();
            unique.sort();
            unique.dedup();
            let repeat = if warnings.len() > unique.len() {
                format!(" ({}×)", warnings.len())
            } else {
                String::new()
            };
            let list: Vec<&str> = unique.iter().map(|warning| warning.as_str()).collect();
            eprintln!("[scramble] svg warnings: {}{repeat}", list.join("; "));
        }
    }
    if !plausible_size(paintable.intrinsic_width(), width)
        || !plausible_size(paintable.intrinsic_height(), height)
    {
        return None;
    }
    Some(paintable)
}

pub struct ScramblePanel {
    pub widget: gtk::Box,
    /// The diagram's box: the caller places it, the panel fills it.
    pub image: gtk::Overlay,
    text: gtk::Label,
    scroll: gtk::ScrolledWindow,
    overlay: gtk::Overlay,
    expand_hint: gtk::Button,
    spinner: adw::Spinner,
    status: gtk::Label,
    warm_error: gtk::Label,
    status_row: gtk::Box,
    picture: gtk::Picture,
    diagram_slot: DiagramSlot,
    font: FontSize,

    last_text: RefCell<Option<String>>,
    current_svg: RefCell<Option<String>>,
    picture_ready: Cell<bool>,
    picture_aspect: Cell<f64>,
    diagram_max_width: Cell<f64>,
    diagram_max_height: Cell<f64>,
    base_font_px: Cell<f64>,
    /// One line of the scramble font in pixels, measured once per font size:
    /// the scroll adjustment checks it on every scroll tick.
    line_height: Cell<f64>,
    /// The slot height the layout curve asked for, restored when collapsed.
    scroll_limit: Cell<i32>,
    chrome_visible: Cell<bool>,
    spinning: Cell<bool>,
    /// The text is taller than its slot, so a click can show all of it.
    expandable: Cell<bool>,
    /// The caller gave the text the whole content area.
    expanded: Cell<bool>,
    /// The caller's toggle, run when the text is clicked.
    on_toggle: RefCell<Option<Rc<dyn Fn()>>>,
}

impl ScramblePanel {
    pub fn new() -> Rc<Self> {
        let text = gtk::Label::builder()
            .css_classes(["scramble-text", "monospace"])
            .visible(false)
            .wrap(true)
            .selectable(false)
            .xalign(0.5)
            .valign(gtk::Align::Center)
            .justify(gtk::Justification::Center)
            .max_width_chars(UNSET)
            .build();

        let scroll = gtk::ScrolledWindow::builder()
            .child(&text)
            .hscrollbar_policy(gtk::PolicyType::Never)
            .vscrollbar_policy(gtk::PolicyType::External)
            .propagate_natural_height(true)
            .max_content_height(UNSET)
            .build();

        let spinner = adw::Spinner::new();
        spinner.set_visible(false);

        let status = gtk::Label::builder()
            .css_classes(["scramble-status", "caption", "dim-label"])
            .label(t0(MessageKey::ScrambleGenerating))
            .wrap(true)
            .max_width_chars(60)
            .visible(false)
            .build();

        let status_row = gtk::Box::builder()
            .orientation(gtk::Orientation::Horizontal)
            .spacing(8)
            .halign(gtk::Align::Center)
            .valign(gtk::Align::Center)
            .can_target(false)
            .visible(false)
            .build();
        status_row.append(&spinner);
        status_row.append(&status);

        let warm_error = gtk::Label::builder()
            .css_classes(["scramble-status", "caption", "error"])
            .wrap(true)
            .max_width_chars(60)
            .visible(false)
            .build();

        let overlay = gtk::Overlay::new();
        overlay.set_child(Some(&scroll));

        overlay.add_overlay(&status_row);

        // The text hint is itself the touch-friendly, screen-reader labeled
        // control; it shares the bottom edge without claiming layout height.
        let expand_hint = gtk::Button::builder()
            .label(t0(MessageKey::ScrambleClickToExpand))
            .css_classes(["caption", "scramble-expand-hint"])
            .halign(gtk::Align::End)
            .valign(gtk::Align::End)
            .visible(false)
            .build();
        overlay.add_overlay(&expand_hint);

        let widget = gtk::Box::builder()
            .orientation(gtk::Orientation::Vertical)
            .spacing(PANEL_SPACING)
            .margin_top(SCRAMBLE_PANEL_MARGIN_TOP_PX as i32)
            .margin_bottom(SCRAMBLE_PANEL_MARGIN_BOTTOM_PX as i32)
            .margin_start(18)
            .margin_end(18)
            .build();
        widget.append(&overlay);
        widget.append(&warm_error);

        let picture = gtk::Picture::builder()
            .alternative_text(t0(MessageKey::ScrambleDiagram))
            .can_shrink(true)
            .can_target(false)
            .content_fit(gtk::ContentFit::Contain)
            .halign(gtk::Align::End)
            .valign(gtk::Align::End)
            .build();

        let diagram_slot = DiagramSlot::new();
        let diagram_box = gtk::Overlay::builder()
            .child(&diagram_slot)
            .halign(gtk::Align::End)
            .valign(gtk::Align::End)
            .margin_end(16)
            .margin_bottom(16)
            .can_target(false)
            .visible(false)
            .build();
        diagram_box.add_overlay(&picture);

        Rc::new_cyclic(|weak: &std::rc::Weak<Self>| {
            // A click expands the text only when there is more of it than the
            // slot shows; the gesture sits on the scroller so it also works
            // when the label itself is shorter than the allocation.
            let click = gtk::GestureClick::new();
            click.set_button(1);
            {
                let weak = weak.clone();
                click.connect_released(move |_, _, _, _| {
                    if let Some(panel) = weak.upgrade() {
                        panel.activate_toggle();
                    }
                });
            }
            scroll.add_controller(click);

            {
                let weak = weak.clone();
                expand_hint.connect_clicked(move |_| {
                    if let Some(panel) = weak.upgrade() {
                        panel.activate_toggle();
                    }
                });
            }

            // The adjustment knows when the label outgrows its viewport, both
            // after a new scramble and after the slot's cap changes.
            {
                let weak = weak.clone();
                scroll.vadjustment().connect_changed(move |_| {
                    if let Some(panel) = weak.upgrade() {
                        panel.update_expandable();
                    }
                });
            }
            {
                let weak = weak.clone();
                scroll.vadjustment().connect_value_changed(move |_| {
                    if let Some(panel) = weak.upgrade() {
                        panel.update_expandable();
                    }
                });
            }

            Self {
                widget,
                image: diagram_box,
                text,
                scroll,
                overlay,
                expand_hint,
                spinner,
                status,
                warm_error,
                status_row,
                picture,
                diagram_slot,
                font: FontSize::new(".scramble-text"),
                last_text: RefCell::new(None),
                current_svg: RefCell::new(None),
                picture_ready: Cell::new(false),
                picture_aspect: Cell::new(0.0),
                diagram_max_width: Cell::new(-1.0),
                diagram_max_height: Cell::new(-1.0),
                base_font_px: Cell::new(0.0),
                line_height: Cell::new(0.0),
                scroll_limit: Cell::new(UNSET),
                chrome_visible: Cell::new(true),
                spinning: Cell::new(false),
                expandable: Cell::new(false),
                expanded: Cell::new(false),
                on_toggle: RefCell::new(None),
            }
        })
    }

    /// The caller's toggle, run when the text is clicked while it has more
    /// content than the slot shows (or while expanded, to collapse it).
    pub fn connect_toggle(&self, f: impl Fn() + 'static) {
        *self.on_toggle.borrow_mut() = Some(Rc::new(f));
    }

    /// Give the text the whole content area, or return it to the layout
    /// curve's slot. The caller hides the timer and diagram meanwhile.
    pub fn set_expanded(&self, expanded: bool) {
        if expanded == self.expanded.get() {
            return;
        }
        self.expanded.set(expanded);
        self.apply_font_size();
        self.widget.set_vexpand(expanded);
        self.overlay.set_vexpand(expanded);
        self.scroll.set_vexpand(expanded);
        let height = if expanded {
            UNSET
        } else {
            self.scroll_limit.get()
        };
        if self.scroll.max_content_height() != height {
            self.scroll.set_max_content_height(height);
        }
        self.update_expandable();
    }

    fn activate_toggle(&self) {
        if !self.expandable.get() {
            return;
        }
        if let Some(toggle) = self.on_toggle.borrow().as_ref() {
            toggle();
        }
    }

    fn line_height_px(&self) -> f64 {
        let cached = self.line_height.get();
        if cached > 0.0 {
            return cached;
        }
        let height = self.text.create_pango_layout(Some("Mg")).pixel_size().1 as f64;
        if height > 0.0 {
            self.line_height.set(height);
        }
        height
    }

    /// Recompute whether the text has anything hidden. Expanded counts as
    /// expandable too, so the same click can put the timer back.
    fn update_expandable(&self) {
        let adjustment = self.scroll.vadjustment();
        let content_overflows = overflows(adjustment.upper(), adjustment.page_size());
        let expandable = self.expanded.get() || content_overflows;
        let show_hint = hint_visible(
            content_overflows,
            self.expanded.get(),
            at_scroll_bottom(
                adjustment.value(),
                adjustment.upper(),
                adjustment.page_size(),
                self.line_height_px(),
            ),
        );
        if self.expand_hint.is_visible() != show_hint {
            self.expand_hint.set_visible(show_hint);
        }
        if expandable == self.expandable.get() {
            return;
        }
        self.expandable.set(expandable);
        let cursor = expandable.then_some("pointer");
        self.scroll.set_cursor_from_name(cursor);
        self.expand_hint.set_cursor_from_name(cursor);
    }

    /// Redraw for the feed state: the scramble on screen (or its ghost), the
    /// failure reason, and the SVG for that scramble when its type has one.
    pub fn render(&self, scramble: Option<&str>, error: Option<&str>, svg: Option<&str>) {
        let has_scramble = scramble.is_some();
        let generating = !has_scramble && error.is_none();

        if let Some(scramble) = scramble {
            if self.last_text.borrow().as_deref() != Some(scramble) {
                *self.last_text.borrow_mut() = Some(scramble.to_string());
                self.text.set_label(scramble);
            }
            self.text.set_css_classes(&["scramble-text", "monospace"]);
        } else if self.last_text.borrow().is_some() {
            self.text
                .set_css_classes(&["scramble-text", "monospace", "pending"]);
        }
        self.text.set_visible(self.last_text.borrow().is_some());

        self.status_row.set_visible(!has_scramble);
        self.set_spinning(generating);
        if !has_scramble {
            if generating {
                self.status.set_label(&t0(MessageKey::ScrambleGenerating));
                self.status
                    .set_css_classes(&["scramble-status", "caption", "dim-label"]);
            } else {
                self.status.set_label(&t(
                    MessageKey::ScrambleFailed,
                    &[("reason", Param::Text(error.unwrap_or("")))],
                ));
                self.status
                    .set_css_classes(&["scramble-status", "caption", "error"]);
            }
        }

        // A warm failure reports under the scramble still on screen.
        let warm_failure = if has_scramble { error } else { None };
        self.warm_error.set_visible(warm_failure.is_some());
        if let Some(reason) = warm_failure {
            self.warm_error.set_label(&t(
                MessageKey::ScrambleFailed,
                &[("reason", Param::Text(reason))],
            ));
        }

        // The diagram follows the scramble on screen (or its ghost), so it
        // swaps in the same frame as the text.
        // A missing scramble keeps the last diagram as its ghost; only a
        // real scramble (or the same scramble with a different/missing image)
        // replaces it.
        let svg_changed = has_scramble && self.current_svg.borrow().as_deref() != svg;
        if svg_changed {
            let svg = svg.map(str::to_string);
            *self.current_svg.borrow_mut() = svg.clone();
            let paintable = svg.as_deref().and_then(svg_paintable);
            self.picture_ready.set(paintable.is_some());
            match &paintable {
                Some(paintable) => self.picture.set_paintable(Some(paintable)),
                None => self.picture.set_paintable(None::<&gtk::Svg>),
            }
            let aspect = paintable
                .as_ref()
                .filter(|paintable| paintable.intrinsic_height() > 0)
                .map(|paintable| {
                    paintable.intrinsic_width() as f64 / paintable.intrinsic_height() as f64
                })
                .unwrap_or(0.0);
            self.picture_aspect.set(aspect);
            self.apply_diagram_size();
            self.update_diagram_visibility();
        }
    }

    pub fn set_chrome_visible(&self, visible: bool) {
        if visible == self.chrome_visible.get() {
            return;
        }
        self.chrome_visible.set(visible);
        self.widget.set_visible(visible);
        self.update_diagram_visibility();
    }

    /// The scramble text's request cap and the slot's height cap, from the
    /// layout curve (already carrying the user's text scale).
    pub fn set_limits(&self, max_width_chars: i32, max_content_height: f64) {
        // Compare-first like every other layout writer: the after-paint pass
        // calls this on every frame, and an unchanged value must not queue a
        // resize and keep the frame clock running.
        let height = max_content_height.round() as i32;
        self.scroll_limit.set(height);
        if self.text.max_width_chars() != max_width_chars {
            self.text.set_max_width_chars(max_width_chars);
        }
        let applied = if self.expanded.get() { UNSET } else { height };
        if self.scroll.max_content_height() != applied {
            self.scroll.set_max_content_height(applied);
        }
    }

    /// The scramble text's font size — the curve times the user's scale.
    pub fn set_font_size(&self, px: f64) {
        self.base_font_px.set(px);
        self.apply_font_size();
    }

    fn apply_font_size(&self) {
        let changed = self.font.set(scramble_font_px(
            self.base_font_px.get(),
            self.expanded.get(),
        ));
        if changed {
            self.line_height.set(0.0);
        }
    }

    /// The diagram box's cap for this window. Only the slot's preferred size
    /// moves: the paintable keeps the SVG's own size, and a tight window may
    /// give the slot less so the picture shrinks instead of widening the app.
    pub fn set_diagram_max(&self, width: f64, height: f64) {
        if (width - self.diagram_max_width.get()).abs() < f64::EPSILON
            && (height - self.diagram_max_height.get()).abs() < f64::EPSILON
        {
            return;
        }
        self.diagram_max_width.set(width);
        self.diagram_max_height.set(height);
        self.apply_diagram_size();
        self.update_diagram_visibility();
    }

    fn set_spinning(&self, on: bool) {
        if on == self.spinning.get() {
            return;
        }
        self.spinning.set(on);
        self.spinner.set_visible(on);
    }

    /// The slot is the box's only preferred size; trimming it to the picture's
    /// own aspect keeps a 4:3 diagram from reserving a 2:1 column. The slot's
    /// minimum stays zero, so a tight window shrinks the picture rather than
    /// raising the window's minimum.
    fn apply_diagram_size(&self) {
        let max_width = self.diagram_max_width.get();
        let max_height = self.diagram_max_height.get();
        let aspect = self.picture_aspect.get();
        let width = if aspect > 0.0 {
            max_width.min(max_height * aspect)
        } else {
            max_width
        };
        self.diagram_slot
            .set_preferred_size(width.max(0.0), max_height.max(0.0));
    }

    fn update_diagram_visibility(&self) {
        let has_room = self.diagram_max_width.get() > 0.0 && self.diagram_max_height.get() > 0.0;
        self.image
            .set_visible(self.chrome_visible.get() && self.picture_ready.get() && has_room);
    }
}

#[cfg(test)]
mod tests {
    use super::{
        at_scroll_bottom, expand_font_shorthand, hint_visible, overflows, rewrite_svg,
        scramble_font_px,
    };

    #[test]
    fn offers_expansion_only_when_the_text_has_hidden_lines() {
        assert!(!overflows(100.0, 100.0));
        assert!(!overflows(100.2, 100.0));
        assert!(overflows(101.0, 100.0));
    }

    #[test]
    fn expands_the_scramble_font_without_changing_its_base_size() {
        assert_eq!(scramble_font_px(18.0, false), 18.0);
        assert_eq!(scramble_font_px(18.0, true), 22.5);
    }

    #[test]
    fn hides_the_overlapping_hint_when_the_scroll_reaches_the_end() {
        assert!(hint_visible(true, false, false));
        assert!(!hint_visible(true, false, true));
        assert!(!hint_visible(false, false, false));
        assert!(!hint_visible(true, true, false));
        assert!(!at_scroll_bottom(0.0, 200.0, 100.0, 18.0));
        assert!(!at_scroll_bottom(90.0, 200.0, 100.0, 18.0));
        assert!(at_scroll_bottom(91.0, 200.0, 100.0, 18.0));
        assert!(at_scroll_bottom(100.0, 200.0, 100.0, 18.0));
    }

    #[test]
    fn expands_the_font_shorthand_cstimer_emits() {
        let svg =
            r#"<svg width="40" height="20"><text style="font: 40px Arial" x="0">R</text></svg>"#;
        let (rewritten, _, _) = rewrite_svg(svg).expect("a sized root");
        assert!(rewritten.contains("font-size:40px;font-family:Arial"));
        assert!(!rewritten.contains("font: 40px"));
    }

    #[test]
    fn leaves_other_font_rules_alone() {
        assert_eq!(
            expand_font_shorthand("font-size:12px;font-family:monospace"),
            "font-size:12px;font-family:monospace"
        );
        assert_eq!(expand_font_shorthand("font:"), "font:");
    }

    #[test]
    fn adds_a_viewbox_and_replaces_undefined_colours() {
        let svg = r#"<svg width="10" height="20"><rect fill="fill:undefined"/></svg>"#;
        let (rewritten, width, height) = rewrite_svg(svg).expect("a sized root");
        assert_eq!((width, height), (10.0, 20.0));
        assert!(rewritten.contains(r#"viewBox="0 0 10 20""#));
        assert!(rewritten.contains("fill:#000000"));
    }

    #[test]
    fn rejects_a_root_without_a_size() {
        assert!(rewrite_svg(r#"<svg width="NaN" height="NaN"></svg>"#).is_none());
        assert!(rewrite_svg(r#"<g></g>"#).is_none());
    }
}
