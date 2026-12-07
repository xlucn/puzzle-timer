//! The adaptive-layout rules, as pure functions — the Vala port of
//! `src/core/layout.rs`.
//!
//! The *app area* measures itself — `window.content()`, the
//! `Adw.BreakpointBin` child that libadwaita's Adaptive Preview also shrinks,
//! driven by `Gdk.Surface::layout` plus the frame clock's after-paint pass in
//! `src/ui/` — and hands the numbers to this module; what the UI has to do
//! about them is decided here, where it can be unit tested. Nothing outside
//! this file may hold a threshold, so the breakpoints and the decisions they
//! select cannot drift apart.
//!
//! One job: `layout_for` turns that rectangle into everything the UI does for
//! it — the sidebar as a drawer or side by side, the scramble selectors in the
//! header or in their own row, the readout / scramble / diagram sizes, and
//! where the diagram sits.
//!
//! Units are **logical px** everywhere: GTK lays out in logical px and the
//! compositor scales them up, so these numbers match `setDefaultSize`,
//! `minSidebarWidth`, and the sizes the widgets report.

namespace PuzzleTimer.Core {

    /// Every size threshold the layout reacts to, in logical px, in one place.
    ///
    /// **These are layout thresholds only.** The presentation sizes — the
    /// readout, the scramble slot, the diagram — are continuous functions of
    /// the window. The structural decisions are the selectors moving to their
    /// own row, the sidebar becoming a drawer, and the timer/diagram
    /// arrangement selected by fit.
    ///
    /// Those two bands are **mutually exclusive on purpose**. libadwaita keeps a
    /// single current breakpoint ("if multiple breakpoints can be used for the
    /// current size, the last one is always picked"), so overlapping conditions
    /// would starve each other and a resize could leave a decision unapplied.
    /// Disjoint bands mean every crossing of a boundary changes the current
    /// breakpoint, i.e. always fires apply/unapply.
    public const double SELECTOR_ROW_MAX = 540.0;
    /// 541–800 → the sidebar becomes an overlay drawer.
    public const double DRAWER_MAX = 800.0;
    /// `minSidebarWidth` — the sidebar's share of a side-by-side window, which
    /// is what the header does *not* have.
    public const double SIDEBAR_MIN = 240.0;
    /// The window refuses to be dragged narrower than this (and shorter than
    /// `MIN_HEIGHT`): below either, the layout could not stay deliberate.
    ///
    /// **360×294 is the GNOME HIG's smallest phone-form-factor window.** The
    /// height is 294 rather than a square 360 because that is the height a
    /// phone in landscape gives an app.
    public const double MIN_WIDTH = 360.0;
    public const double MIN_HEIGHT = 294.0;

    /// `maxSidebarWidth` — the sidebar's cap, in logical px. A cap, not a
    /// threshold: it holds at every width, so it is a constant rather than a
    /// band, and both the window's sidebar and the type picker's use it.
    public const double SIDEBAR_MAX_PX = 320.0;

    /// How far the timer's start target is inset from the window edges, in
    /// logical px. libadwaita's drawer swipe strip is 32 px wide, so this
    /// leaves its outer half to the swipe and gives the inner half to the
    /// timer: a press inside the card claims the sequence, and a drawer swipe
    /// can only start in the strip outside it. A 32 px inset would hand the
    /// whole strip to the drawer.
    public const double START_AREA_INSET_PX = 16.0;

    /// Scramble panel margins, included when reserving its vertical slot.
    public const double SCRAMBLE_PANEL_MARGIN_TOP_PX = 8.0;
    public const double SCRAMBLE_PANEL_MARGIN_BOTTOM_PX = 4.0;

    /// How the timer and scramble diagram share the area below the scramble
    /// text.
    public enum DiagramPlacement {
        COLUMNS,
        ROWS,
        NONE,
    }

    // The readout's size, in logical px, before the user's scale:
    //
    //   size = base × (width / at) ^ growth, clamped by the window's height and
    //          then into [min, max]
    //
    // `96 at 900` keeps the size the default window has always had. `growth
    // 0.55` makes 4× the width give ~2.2× the size, so a 4K window gets a
    // readout that fills it without the blow-up of a linear rule. The height
    // term is what keeps a short window from asking for a readout it cannot
    // show — no second threshold needed.
    private const double READOUT_BASE = 96.0;
    private const double READOUT_AT = 900.0;
    private const double READOUT_GROWTH = 0.55;
    /// Never more than this share of the window's height.
    private const double READOUT_OF_HEIGHT = 0.22;
    private const double READOUT_MIN = 72.0;
    private const double READOUT_MAX = 224.0;

    /// The scramble text's size at the default window, in logical px.
    public const double SCRAMBLE_PX = 18.0;

    // The scramble text is a share of the readout, so one curve sizes both:
    // 18 px where the readout is 96, and proportionally above that. Below 96
    // the share alone would take it to 13.5 px on a phone, so it is floored at
    // 18 px.
    private const double SCRAMBLE_OF_READOUT = SCRAMBLE_PX / READOUT_BASE;
    private const double SCRAMBLE_MIN = SCRAMBLE_PX;

    /// The scramble text's *request* cap, in characters: it bounds the label's
    /// natural width so a 3000-character relay cannot drag the window wider
    /// than the screen. The user's text scale divides it.
    private const double SCRAMBLE_CHARS = 60.0;

    /// How much of the window's height the scramble slot may take.
    private const double SCRAMBLE_SLOT_OF_HEIGHT = 0.25;
    private const double SCRAMBLE_SLOT_MIN = 90.0;
    private const double SCRAMBLE_SLOT_MAX = 240.0;

    // The diagram's box, in logical px. Both dimensions follow the window's
    // linear size — √(width × height), so a portrait and a landscape window of
    // the same area get the same picture — and neither is capped. The height is
    // a share of that size; the width is the height times the widest diagram
    // shape (csTimer's widest canvas is ~2.1:1).
    /// Share of the window's linear size (√area), never below `min`.
    private const double DIAGRAM_OF_SIZE = 0.2;
    /// The widest diagram the box must fit without clipping the picture.
    private const double DIAGRAM_ASPECT = 2.1;
    private const double DIAGRAM_MIN = 90.0;
    /// Height share that only binds on windows more than 2.25:1.
    private const double DIAGRAM_MAX_OF_HEIGHT = 0.45;
    /// The readout's own width in em — four digits at the tabular figures'
    /// advance (`0.00`) — which the picture may not take from it beside the
    /// timer.
    private const double DIAGRAM_READOUT_RESERVE_EM = 2.5;
    /// The box's own end margin, which its size request does not carry.
    private const double DIAGRAM_BOX_INSET = 16.0;
    /// Room for the panel's own margins when it may use the content width.
    private const double DIAGRAM_STACKED_INSET = 48.0;

    /// The user's three size multipliers. Each one scales an output of this
    /// module and nothing else: the curve decides *what size* a window gets,
    /// the preference decides how much of it.
    public class SizeScales : GLib.Object {
        public double timer;
        public double scramble;
        public double diagram;

        public SizeScales (double timer = 1.0, double scramble = 1.0,
                           double diagram = 1.0) {
            this.timer = timer;
            this.scramble = scramble;
            this.diagram = diagram;
        }
    }

    /// The curve's own sizes, untouched — the default for every caller.
    public SizeScales unit_scales () {
        return new SizeScales (1.0, 1.0, 1.0);
    }

    /// Gap between the timer and diagram when they occupy two rows.
    public const double DIAGRAM_GRID_SPACING_PX = 8.0;
    /// The panel's top and bottom margins, included when reserving its slot.
    private const double SCRAMBLE_PANEL_MARGINS_PX =
        SCRAMBLE_PANEL_MARGIN_TOP_PX + SCRAMBLE_PANEL_MARGIN_BOTTOM_PX;
    /// Estimate the timer's line-height plus hint and averages rows before the
    /// user scales; placement must not change with a size preference.
    private const double TIMER_LINE_HEIGHT_FACTOR = 1.15;
    private const double TIMER_AUXILIARY_HEIGHT_PX = 36.0;

    /// The content area between the toolbar bars, in logical px.
    public class ContentSize : GLib.Object {
        public double width;
        public double height;
        /// Width the docked sidebar takes from the window. Zero while the
        /// sidebar overlays the content, is hidden, or has not allocated yet.
        public double sidebar_width;

        public ContentSize (double width, double height) {
            this.width = width;
            this.height = height;
            this.sidebar_width = 0.0;
        }

        public ContentSize.with_sidebar (double width, double height,
                                         double sidebar_width) {
            this.width = width;
            this.height = height;
            this.sidebar_width = sidebar_width;
        }
    }

    /// Everything the UI does for a window size, decided in one call. Sizes are
    /// logical px; the UI rounds to `int` where a widget needs one.
    public class LayoutPlan : GLib.Object {
        /// Sidebar overlays the content instead of sharing the width with it.
        public bool drawer;
        /// The scramble selectors are packed into a second row under the
        /// header — at `SELECTOR_ROW_MAX` and below, and for no other reason.
        public bool selector_row;
        /// The readout's font size: the curve, then the user's scale.
        public double timer_px;
        /// `maxWidthChars` for the scramble text — its *request* cap, in chars.
        public int64 scramble_chars;
        /// The scramble text's font size: the base, then the user's scale.
        public double scramble_px;
        /// `maxContentHeight` of the scramble slot.
        public double scramble_max_height;
        /// Where the diagram sits, or `NONE` when this window has no room for
        /// it.
        public DiagramPlacement diagram_placement;
        /// The diagram box's cap: the box is pinned to this and the picture fits
        /// inside it. Zero means the window has no corner for it.
        public double diagram_max_width;
        public double diagram_max_height;

        public LayoutPlan () {
            diagram_placement = DiagramPlacement.NONE;
        }
    }

    /// Non-finite measurements must not decide a layout.
    private double sane (double value) {
        return value.is_finite () ? Math.fmax (value, 0.0) : 0.0;
    }

    /// A size that cannot mean anything (a bad scale) is "unchanged".
    private double multiplier (double value) {
        return value.is_finite () && value > 0.0 ? value : 1.0;
    }

    /// Keep a computed size inside a designed range.
    private double within (double value, double min, double max) {
        return value.clamp (min, max);
    }

    /// The readout's size for a window, before the user's scale: the curve,
    /// clamped by the height and the hard floor. Width grows it, height caps
    /// it, and the floor wins at the small end.
    private double readout_px (double width, double height) {
        var by_width = READOUT_BASE * Math.pow (width / READOUT_AT, READOUT_GROWTH);
        return Math.fmin (by_width, height * READOUT_OF_HEIGHT)
            .clamp (READOUT_MIN, READOUT_MAX);
    }

    /// The scramble text's size for a readout, before the user's scale: a share
    /// of the readout, floored at the size it had before the curve so a phone
    /// does not get 13.5 px.
    private double scramble_px (double readout) {
        return Math.fmax (readout * SCRAMBLE_OF_READOUT, SCRAMBLE_MIN);
    }

    /// The diagram's box for a window, before the user's scale: the height
    /// follows the window's linear size — √(width × height) — so a portrait
    /// and a landscape window of the same area get the same picture, and only
    /// a window far wider than it is tall (past 2.25:1) is clamped by its
    /// height. The width is the height times the widest shape the box must fit.
    private void diagram_box (double width, double height,
                              out double box_width, out double box_height) {
        box_height = Math.fmax (Math.sqrt (width * height) * DIAGRAM_OF_SIZE,
                                DIAGRAM_MIN)
            .clamp (0.0, height * DIAGRAM_MAX_OF_HEIGHT);
        box_width = box_height * DIAGRAM_ASPECT;
    }

    /// The layout for a window size (logical px), with the measured content
    /// area when it is available and the user's size multipliers on top. Called
    /// on every resize and from every breakpoint handler, so it must stay cheap
    /// and total: same inputs, same output, no matter which one asked.
    ///
    /// Three things here are structural: the sidebar's drawer/side-by-side
    /// state, the selectors' row, and whether the timer/diagram use rows,
    /// columns, or no diagram. All sizes follow continuous curves. User scales
    /// never affect the placement decision.
    public LayoutPlan layout_for (double width, double height,
                                  ContentSize? main_content,
                                  SizeScales sizes) {
        var w = sane (width);
        var h = sane (height);
        var measured_width = sane (main_content == null ? 0.0 : main_content.width);
        var measured_height = sane (main_content == null ? 0.0 : main_content.height);
        var has_content = measured_width > 0.0 && measured_height > 0.0;
        var sidebar_docked =
            sane (main_content == null ? 0.0 : main_content.sidebar_width) > 0.0;
        // Hidden, the content spans the window, so use the window width: the
        // measured one still carries the shrunken width of a sidebar that is
        // collapsing. Docked, the measured width is the real content width.
        var content_width = sidebar_docked && has_content ? measured_width : w;
        var content_height = has_content ? measured_height : h;

        var timer_scale = multiplier (sizes.timer);
        var scramble_scale = multiplier (sizes.scramble);
        var diagram_scale = multiplier (sizes.diagram);

        var readout = readout_px (w, h);
        var timer_px = Math.round (readout * timer_scale);
        double diagram_box_width;
        double diagram_box_height;
        diagram_box (w, h, out diagram_box_width, out diagram_box_height);
        var scramble_slot_height = within (
            h * SCRAMBLE_SLOT_OF_HEIGHT, SCRAMBLE_SLOT_MIN, SCRAMBLE_SLOT_MAX
        );

        // Placement depends on the base curves, not the user's scale
        // preferences: rows get first choice if the timer, slot and diagram fit
        // below the scramble; columns are the fallback if the diagram has
        // enough width and the timer and picture fit in the remaining height;
        // otherwise shed it.
        var timer_height =
            readout * TIMER_LINE_HEIGHT_FACTOR + TIMER_AUXILIARY_HEIGHT_PX;
        var lower_height =
            content_height - scramble_slot_height - SCRAMBLE_PANEL_MARGINS_PX;
        var rows_room = content_width - DIAGRAM_STACKED_INSET;
        var columns_room = (w > DRAWER_MAX ? w - SIDEBAR_MIN : w)
            - readout * DIAGRAM_READOUT_RESERVE_EM - DIAGRAM_BOX_INSET;
        var minimum_diagram_width = DIAGRAM_MIN * DIAGRAM_ASPECT;
        var rows_fit = rows_room >= minimum_diagram_width
            && lower_height >= timer_height + DIAGRAM_GRID_SPACING_PX
                + diagram_box_height;
        var columns_fit = columns_room >= minimum_diagram_width
            && lower_height >= Math.fmax (timer_height, diagram_box_height);
        DiagramPlacement diagram_placement;
        if (rows_fit) {
            diagram_placement = DiagramPlacement.ROWS;
        } else if (columns_fit) {
            diagram_placement = DiagramPlacement.COLUMNS;
        } else {
            diagram_placement = DiagramPlacement.NONE;
        }

        // The box only takes room nothing else claims: beside the timer it
        // leaves the readout its own width, the split view's room for a docked
        // sidebar and its own end margin; stacked it stays inside the
        // content's margins.
        var wide_room = (w > DRAWER_MAX ? w - SIDEBAR_MIN : w)
            - timer_px * DIAGRAM_READOUT_RESERVE_EM - DIAGRAM_BOX_INSET;
        double diagram_room;
        switch (diagram_placement) {
        case DiagramPlacement.COLUMNS:
            diagram_room = wide_room;
            break;
        case DiagramPlacement.ROWS:
            diagram_room = content_width - DIAGRAM_STACKED_INSET;
            break;
        default:
            diagram_room = 0.0;
            break;
        }
        var diagram_height = Math.round (diagram_box_height * diagram_scale);
        var diagram_width = diagram_placement == DiagramPlacement.NONE
            ? 0.0
            : Math.round (
                Math.fmin (diagram_box_width, Math.fmax (diagram_room, 1.0))
                * diagram_scale
            );

        // One curve, two readouts.
        var scramble_size = scramble_px (readout);

        var plan = new LayoutPlan ();
        // The width band is the whole rule: at ≤540 the window is too narrow
        // for two controls side by side, and the row gives the labels their
        // own space.
        plan.drawer = w <= DRAWER_MAX;
        plan.selector_row = w <= SELECTOR_ROW_MAX;
        plan.timer_px = timer_px;
        // A bigger font fits fewer characters in the same width; the slot's
        // cap grows because the same lines are taller.
        plan.scramble_chars = (int64) Math.fmax (
            Math.round (SCRAMBLE_CHARS / scramble_scale), 1.0
        );
        plan.scramble_px =
            Math.round (scramble_size * scramble_scale * 100.0) / 100.0;
        plan.scramble_max_height =
            Math.round (scramble_slot_height * scramble_scale);
        plan.diagram_placement = diagram_placement;
        plan.diagram_max_width =
            diagram_placement == DiagramPlacement.NONE ? 0.0 : diagram_width;
        plan.diagram_max_height =
            diagram_placement == DiagramPlacement.NONE ? 0.0 : diagram_height;
        return plan;
    }
}
