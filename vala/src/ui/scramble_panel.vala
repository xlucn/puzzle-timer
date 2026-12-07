// The scramble above the timer, and its diagram.
//
// Three states, one slot:
//
//   scramble   → show it (wrapped); the diagram sits in the lower area
//   generating → the previous scramble stays as a dimmed ghost under a
//                spinner, so the timer holds still
//   error      → the reason, in the error colour, over the ghost
//
// The panel renders the picture but does not place it: the window owns the
// dock that puts it beside the timer or in its bottom-right cell.

using PuzzleTimer.Core;

namespace PuzzleTimer {

    private const int PANEL_SPACING = 6;

    /// "Not decided yet": every cap starts unset and the first layout pass
    /// fills it in before the window is presented.
    private const int UNSET = -1;

    /// How much taller than its viewport the text must be before the panel
    /// offers to expand it. Sub-pixel layout noise must not turn a fitting
    /// scramble into a click target.
    private const double OVERFLOW_EPSILON = 0.5;
    /// A modest readability boost when the scramble owns the whole content
    /// area.
    private const double EXPANDED_FONT_SCALE = 1.25;

    /// Whether the text is taller than the slot it was given.
    public bool scramble_overflows (double upper, double page_size) {
        return upper > page_size + OVERFLOW_EPSILON;
    }

    public bool scramble_hint_visible (bool content_overflows, bool expanded,
                                       bool at_bottom) {
        return content_overflows && !expanded && !at_bottom;
    }

    public bool scramble_at_scroll_bottom (double value, double upper,
                                           double page_size,
                                           double line_height) {
        return value + page_size
            >= upper - Math.fmax (line_height, 1.0) * 0.5;
    }

    public double scramble_font_px (double base_px, bool expanded) {
        return expanded ? base_px * EXPANDED_FONT_SCALE : base_px;
    }

    /// A declared size as `GdkPaintable` can report it. csTimer declares some
    /// images with a fractional size (4x4 is 526×392.667) while the intrinsic
    /// getters answer whole px, so accept floor/ceil/round.
    public bool scramble_plausible_size (int reported, double declared) {
        var value = (double) reported;
        return value == Math.floor (declared)
            || value == Math.ceil (declared)
            || value == Math.round (declared);
    }

    private static bool ascii_space (char ch) {
        return ch == ' ' || ch == '\t' || ch == '\n' || ch == '\r'
            || ch == '\f' || ch == '\v';
    }

    private static bool ascii_alnum (char ch) {
        return (ch >= 'a' && ch <= 'z') || (ch >= 'A' && ch <= 'Z')
            || (ch >= '0' && ch <= '9');
    }

    /// `font: 40px Arial` → `font-size:40px;font-family:Arial`. `Gtk.Svg`'s
    /// minimal CSS declines the shorthand and the label would render at the
    /// wrong size; expanding it is the whole difference.
    public string scramble_expand_font_shorthand (string svg) {
        const string NEEDLE = "font:";
        var out = new GLib.StringBuilder ();
        var rest = svg;
        while (true) {
            var start = rest.index_of (NEEDLE);
            if (start < 0) {
                out.append (rest);
                break;
            }
            out.append (rest.substring (0, start));
            var after = rest.substring (start + NEEDLE.length);
            string? expanded = null;
            string tail = after;

            var i = 0;
            while (i < after.length && ascii_space (after[i])) {
                i++;
            }
            var size_start = i;
            while (i < after.length
                   && ((after[i] >= '0' && after[i] <= '9')
                       || after[i] == '.')) {
                i++;
            }
            if (i > size_start
                && after.length >= i + 2
                && after[i] == 'p' && after[i + 1] == 'x') {
                var size = after.substring (size_start, i - size_start);
                i += 2;
                if (i < after.length && ascii_space (after[i])) {
                    while (i < after.length && ascii_space (after[i])) {
                        i++;
                    }
                    var family_start = i;
                    while (i < after.length
                           && (ascii_alnum (after[i]) || after[i] == '-'
                               || after[i] == '_')) {
                        i++;
                    }
                    if (i > family_start) {
                        var family = after.substring (
                            family_start, i - family_start
                        );
                        expanded = "font-size:%spx;font-family:%s".printf (
                            size, family
                        );
                        tail = after.substring (i);
                    }
                }
            }

            if (expanded != null) {
                out.append (expanded);
                rest = tail;
            } else {
                // Leave an unrecognised value alone, but move past the needle
                // so the scan makes progress.
                out.append (NEEDLE);
                rest = after;
            }
        }
        return out.str;
    }

    /// The numeric value of `name="…"` in an element's opening tag.
    private static double? svg_attr (string root, string name) {
        var needle = name + "=\"";
        var at = root.index_of (needle);
        if (at < 0) {
            return null;
        }
        var rest = root.substring (at + needle.length);
        var end = rest.index_of_char ('"');
        if (end < 0) {
            return null;
        }
        return double.parse (rest.substring (0, end));
    }

    /// csTimer's SVG quirks, rewritten on the way in: literal `undefined`
    /// colours and the `font:` shorthand its generator emits. A `viewBox` is
    /// added when it is missing so the content scales with the box it is drawn
    /// into.
    public bool scramble_rewrite_svg (string svg, out string rewritten,
                                      out double width, out double height) {
        rewritten = "";
        width = 0.0;
        height = 0.0;

        var root_end = svg.index_of_char ('>');
        if (root_end < 0) {
            return false;
        }
        var root = svg.substring (0, root_end + 1);
        if (!root.has_prefix ("<svg")) {
            return false;
        }
        var declared_width = svg_attr (root, "width");
        var declared_height = svg_attr (root, "height");
        if (declared_width == null || declared_height == null) {
            return false;
        }
        width = (!) declared_width;
        height = (!) declared_height;
        // NaN is csTimer's own answer for a type with no drawing rule.
        if (!width.is_finite () || !height.is_finite ()
            || width <= 0.0 || height <= 0.0) {
            return false;
        }

        var with_view_box = root;
        if (!root.contains ("viewBox=")) {
            with_view_box = "<svg%s viewBox=\"0 0 %s %s\">".printf (
                root.substring (4, root.length - 1 - 4),
                width.to_string (), height.to_string ()
            );
        }
        var text = with_view_box + svg.substring (root_end + 1);
        text = text.replace ("fill:undefined", "fill:#000000")
                   .replace ("stroke:undefined", "stroke:#ffdddd");
        rewritten = scramble_expand_font_shorthand (text);
        return true;
    }

    /// An SVG string → a `Gtk.Svg` paintable at the SVG's own size, or null
    /// when it cannot be parsed (a broken picture must not cost the scramble).
    private static Gtk.Svg? scramble_svg_paintable (string svg) {
        string rewritten;
        double width;
        double height;
        if (!scramble_rewrite_svg (svg, out rewritten, out width, out height)) {
            return null;
        }
        var bytes = new GLib.Bytes (
            (uint8[]) rewritten.data[0:rewritten.length]
        );
        var paintable = new Gtk.Svg ();
        // Any warning left after the rewrites above is new: report it once per
        // distinct message (an image repeats the same style on every label)
        // rather than failing the picture — a partial render still beats none.
        var warnings = new GLib.GenericArray<string> ();
        paintable.error.connect ((error) => {
            warnings.add (error.message);
        });
        paintable.load_from_bytes (bytes);
        if (warnings.length > 0) {
            var unique = new GLib.GenericArray<string> ();
            foreach (var warning in warnings) {
                var seen = false;
                foreach (var known in unique) {
                    if (known == warning) {
                        seen = true;
                        break;
                    }
                }
                if (!seen) {
                    unique.add (warning);
                }
            }
            var parts = new GLib.GenericArray<string> ();
            foreach (var warning in unique) {
                parts.add (warning);
            }
            var repeat = warnings.length > unique.length
                ? " (%u×)".printf (warnings.length)
                : "";
            stderr.printf ("[scramble] svg warnings: %s%s\n",
                           string.joinv ("; ", parts.data), repeat);
        }
        if (!scramble_plausible_size (paintable.get_intrinsic_width (), width)
            || !scramble_plausible_size (paintable.get_intrinsic_height (),
                                         height)) {
            return null;
        }
        return paintable;
    }

    public delegate void PanelToggle ();

    public class ScramblePanel : GLib.Object {
        public Gtk.Box widget;
        /// The diagram's box: the caller places it, the panel fills it.
        public Gtk.Overlay image;
        private Gtk.Label text;
        private Gtk.ScrolledWindow scroll;
        private Gtk.Overlay overlay;
        private Gtk.Button expand_hint;
        private Adw.Spinner spinner;
        private Gtk.Label status;
        private Gtk.Label warm_error;
        private Gtk.Box status_row;
        private Gtk.Picture picture;
        private DiagramSlot diagram_slot;
        private FontSize font;

        private string? last_text = null;
        private string? current_svg = null;
        private bool picture_ready = false;
        private double picture_aspect = 0.0;
        private double diagram_max_width = -1.0;
        private double diagram_max_height = -1.0;
        private double base_font_px = 0.0;
        /// The slot height the layout curve asked for, restored when collapsed.
        private int scroll_limit = UNSET;
        private bool chrome_visible = true;
        private bool spinning = false;
        /// The text is taller than its slot, so a click can show all of it.
        private bool expandable = false;
        /// The caller gave the text the whole content area.
        private bool expanded = false;
        /// The caller's toggle, run when the text is clicked.
        private PanelToggle? on_toggle = null;

        public ScramblePanel () {
            text = new Gtk.Label ("") {
                css_classes = { "scramble-text", "monospace" },
                visible = false,
                wrap = true,
                selectable = false,
                xalign = 0.5f,
                valign = Gtk.Align.CENTER,
                justify = Gtk.Justification.CENTER,
                max_width_chars = UNSET,
            };

            scroll = new Gtk.ScrolledWindow () {
                child = text,
                hscrollbar_policy = Gtk.PolicyType.NEVER,
                vscrollbar_policy = Gtk.PolicyType.EXTERNAL,
                propagate_natural_height = true,
                max_content_height = UNSET,
            };

            spinner = new Adw.Spinner ();
            spinner.visible = false;

            status = new Gtk.Label (t0 (MessageKey.ScrambleGenerating)) {
                css_classes = { "scramble-status", "caption", "dim-label" },
                wrap = true,
                max_width_chars = 60,
                visible = false,
            };

            status_row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8) {
                halign = Gtk.Align.CENTER,
                valign = Gtk.Align.CENTER,
                can_target = false,
                visible = false,
            };
            status_row.append (spinner);
            status_row.append (status);

            warm_error = new Gtk.Label ("") {
                css_classes = { "scramble-status", "caption", "error" },
                wrap = true,
                max_width_chars = 60,
                visible = false,
            };

            overlay = new Gtk.Overlay ();
            overlay.child = scroll;
            overlay.add_overlay (status_row);

            // The text hint is itself the touch-friendly, screen-reader labeled
            // control; it shares the bottom edge without claiming layout height.
            expand_hint = new Gtk.Button.with_label (
                t0 (MessageKey.ScrambleClickToExpand)
            );
            expand_hint.css_classes = { "caption", "scramble-expand-hint" };
            expand_hint.halign = Gtk.Align.END;
            expand_hint.valign = Gtk.Align.END;
            expand_hint.visible = false;
            overlay.add_overlay (expand_hint);

            widget = new Gtk.Box (Gtk.Orientation.VERTICAL, PANEL_SPACING) {
                margin_top = (int) SCRAMBLE_PANEL_MARGIN_TOP_PX,
                margin_bottom = (int) SCRAMBLE_PANEL_MARGIN_BOTTOM_PX,
                margin_start = 18,
                margin_end = 18,
            };
            widget.append (overlay);
            widget.append (warm_error);

            picture = new Gtk.Picture () {
                alternative_text = t0 (MessageKey.ScrambleDiagram),
                can_shrink = true,
                can_target = false,
                content_fit = Gtk.ContentFit.CONTAIN,
                halign = Gtk.Align.END,
                valign = Gtk.Align.END,
            };

            diagram_slot = new DiagramSlot ();
            image = new Gtk.Overlay ();
            image.child = diagram_slot;
            image.halign = Gtk.Align.END;
            image.valign = Gtk.Align.END;
            image.margin_end = 16;
            image.margin_bottom = 16;
            image.can_target = false;
            image.visible = false;
            image.add_overlay (picture);

            font = new FontSize (".scramble-text");

            // A click expands the text only when there is more of it than the
            // slot shows; the gesture sits on the scroller so it also works
            // when the label itself is shorter than the allocation.
            var click = new Gtk.GestureClick ();
            click.set_button (1);
            click.released.connect (() => activate_toggle ());
            scroll.add_controller (click);

            expand_hint.clicked.connect (() => activate_toggle ());

            // The adjustment knows when the label outgrows its viewport, both
            // after a new scramble and after the slot's cap changes.
            scroll.vadjustment.changed.connect (() => update_expandable ());
            scroll.vadjustment.value_changed.connect (() => update_expandable ());
        }

        /// The caller's toggle, run when the text is clicked while it has more
        /// content than the slot shows (or while expanded, to collapse it).
        public void connect_toggle (owned PanelToggle toggle) {
            on_toggle = (owned) toggle;
        }

        /// Give the text the whole content area, or return it to the layout
        /// curve's slot. The caller hides the timer and diagram meanwhile.
        public void set_expanded (bool next) {
            if (next == expanded) {
                return;
            }
            expanded = next;
            apply_font_size ();
            widget.vexpand = expanded;
            overlay.vexpand = expanded;
            scroll.vexpand = expanded;
            var height = expanded ? UNSET : scroll_limit;
            if (scroll.max_content_height != height) {
                scroll.max_content_height = height;
            }
            update_expandable ();
        }

        private void activate_toggle () {
            if (!expandable) {
                return;
            }
            if (on_toggle != null) {
                on_toggle ();
            }
        }

        /// Recompute whether the text has anything hidden. Expanded counts as
        /// expandable too, so the same click can put the timer back.
        private void update_expandable () {
            var adjustment = scroll.vadjustment;
            var content_overflows = scramble_overflows (
                adjustment.upper, adjustment.page_size
            );
            var next_expandable = expanded || content_overflows;

            int line_width;
            int line_height;
            text.create_pango_layout ("Mg").get_pixel_size (
                out line_width, out line_height
            );
            var show_hint = scramble_hint_visible (
                content_overflows, expanded,
                scramble_at_scroll_bottom (
                    adjustment.value, adjustment.upper,
                    adjustment.page_size, (double) line_height
                )
            );
            if (expand_hint.visible != show_hint) {
                expand_hint.visible = show_hint;
            }
            if (next_expandable == expandable) {
                return;
            }
            expandable = next_expandable;
            var cursor = expandable ? "pointer" : null;
            scroll.set_cursor_from_name (cursor);
            expand_hint.set_cursor_from_name (cursor);
        }

        /// Redraw for the feed state: the scramble on screen (or its ghost),
        /// the failure reason, and the SVG for that scramble when its type has
        /// one.
        public void render (string? scramble, string? error, string? svg) {
            var has_scramble = scramble != null;
            var generating = !has_scramble && error == null;

            if (scramble != null) {
                last_text = scramble;
                text.label = (!) scramble;
                text.css_classes = { "scramble-text", "monospace" };
            } else if (last_text != null) {
                text.css_classes = {
                    "scramble-text", "monospace", "pending"
                };
            }
            text.visible = last_text != null;

            status_row.visible = !has_scramble;
            set_spinning (generating);
            if (!has_scramble) {
                if (generating) {
                    status.label = t0 (MessageKey.ScrambleGenerating);
                    status.css_classes = {
                        "scramble-status", "caption", "dim-label"
                    };
                } else {
                    var params = new GLib.HashTable<string, Param> (
                        GLib.str_hash, GLib.str_equal
                    );
                    params.insert ("reason", Param.text (error ?? ""));
                    status.label = t (MessageKey.ScrambleFailed, params);
                    status.css_classes = {
                        "scramble-status", "caption", "error"
                    };
                }
            }

            // A warm failure reports under the scramble still on screen.
            var warm_failure = has_scramble ? error : null;
            warm_error.visible = warm_failure != null;
            if (warm_failure != null) {
                var params = new GLib.HashTable<string, Param> (
                    GLib.str_hash, GLib.str_equal
                );
                params.insert ("reason", Param.text ((!) warm_failure));
                warm_error.label = t (MessageKey.ScrambleFailed, params);
            }

            // The diagram follows the scramble on screen (or its ghost), so it
            // swaps in the same frame as the text.
            var next_svg = has_scramble ? svg : current_svg;
            if (current_svg != next_svg) {
                current_svg = next_svg;
                var paintable = next_svg == null
                    ? null
                    : scramble_svg_paintable ((!) next_svg);
                picture_ready = paintable != null;
                picture.paintable = paintable;
                var aspect = 0.0;
                if (paintable != null && paintable.get_intrinsic_height () > 0) {
                    aspect = (double) paintable.get_intrinsic_width ()
                        / (double) paintable.get_intrinsic_height ();
                }
                picture_aspect = aspect;
                apply_diagram_size ();
                update_diagram_visibility ();
            }
        }

        public void set_chrome_visible (bool visible) {
            if (visible == chrome_visible) {
                return;
            }
            chrome_visible = visible;
            widget.visible = visible;
            update_diagram_visibility ();
        }

        /// The scramble text's request cap and the slot's height cap, from the
        /// layout curve (already carrying the user's text scale).
        public void set_limits (int max_width_chars, double max_content_height) {
            // Compare-first like every other layout writer: the after-paint
            // pass calls this on every frame, and an unchanged value must not
            // queue a resize and keep the frame clock running.
            var height = (int) Math.round (max_content_height);
            scroll_limit = height;
            if (text.max_width_chars != max_width_chars) {
                text.max_width_chars = max_width_chars;
            }
            var applied = expanded ? UNSET : height;
            if (scroll.max_content_height != applied) {
                scroll.max_content_height = applied;
            }
        }

        /// The scramble text's font size — the curve times the user's scale.
        public void set_font_size (double px) {
            base_font_px = px;
            apply_font_size ();
        }

        private void apply_font_size () {
            font.apply (scramble_font_px (base_font_px, expanded));
        }

        /// The diagram box's cap for this window. Only the slot's preferred
        /// size moves: the paintable keeps the SVG's own size, and a tight
        /// window may give the slot less so the picture shrinks instead of
        /// widening the app.
        public void set_diagram_max (double width, double height) {
            if (Math.fabs (width - diagram_max_width) < double.EPSILON
                && Math.fabs (height - diagram_max_height) < double.EPSILON) {
                return;
            }
            diagram_max_width = width;
            diagram_max_height = height;
            apply_diagram_size ();
            update_diagram_visibility ();
        }

        private void set_spinning (bool on) {
            if (on == spinning) {
                return;
            }
            spinning = on;
            spinner.visible = on;
        }

        /// The slot is the box's only preferred size; trimming it to the
        /// picture's own aspect keeps a 4:3 diagram from reserving a 2:1
        /// column. The slot's minimum stays zero, so a tight window shrinks
        /// the picture rather than raising the window's minimum.
        private void apply_diagram_size () {
            var width = picture_aspect > 0.0
                ? Math.fmin (diagram_max_width, diagram_max_height * picture_aspect)
                : diagram_max_width;
            diagram_slot.set_preferred_size (
                Math.fmax (width, 0.0), Math.fmax (diagram_max_height, 0.0)
            );
        }

        private void update_diagram_visibility () {
            var has_room = diagram_max_width > 0.0 && diagram_max_height > 0.0;
            image.visible = chrome_visible && picture_ready && has_room;
        }
    }
}
