namespace PuzzleTimer.Tests {

    using PuzzleTimer.Core;

    private LayoutPlan layout_plan (double width, double height) {
        return layout_for (width, height, null, unit_scales ());
    }

    private SizeScales layout_scales (double timer, double scramble,
                                      double diagram) {
        return new SizeScales (timer, scramble, diagram);
    }

    private double layout_timer_at (double w, double h) {
        return layout_plan (w, h).timer_px;
    }

    private double layout_scramble_at (double w, double h) {
        return layout_plan (w, h).scramble_px;
    }

    private double layout_slot_at (double w, double h) {
        return layout_plan (w, h).scramble_max_height;
    }

    private void assert_placement (LayoutPlan plan, DiagramPlacement expected,
                                   string where) {
        if (plan.diagram_placement != expected) {
            GLib.error ("diagram placement mismatch at %s", where);
        }
    }

    public static void add_layout_tests () {
        GLib.Test.add_func ("/layout/drawer_only_while_the_header_would_starve", () => {
            GLib.assert_true (layout_plan (DRAWER_MAX, 540.0).drawer);
            GLib.assert_true (!layout_plan (DRAWER_MAX + 1.0, 540.0).drawer);
            GLib.assert_true (!layout_plan (900.0, 540.0).drawer);
        });

        GLib.Test.add_func ("/layout/selectors_stay_in_the_header_until_small", () => {
            GLib.assert_true (layout_plan (SELECTOR_ROW_MAX, 540.0).selector_row);
            GLib.assert_true (!layout_plan (SELECTOR_ROW_MAX + 1.0, 540.0).selector_row);
            GLib.assert_true (layout_plan (400.0, 540.0).selector_row);
            GLib.assert_true (layout_plan (400.0, 540.0).drawer);
        });

        GLib.Test.add_func ("/layout/is_total_for_impossible_measurements", () => {
            GLib.assert_true (layout_plan (double.NAN, double.INFINITY).drawer);
            GLib.assert_cmpfloat (layout_plan (-50.0, -50.0).timer_px,
                                  GLib.CompareOperator.EQ, 72.0);
            GLib.assert_cmpfloat (layout_plan (0.0, 0.0).scramble_max_height,
                                  GLib.CompareOperator.EQ, 90.0);
        });

        GLib.Test.add_func ("/layout/readout_keeps_its_floor", () => {
            GLib.assert_cmpfloat (layout_plan (360.0, 294.0).timer_px,
                                  GLib.CompareOperator.EQ, 72.0);
            GLib.assert_cmpfloat (layout_plan (480.0, 700.0).timer_px,
                                  GLib.CompareOperator.EQ, 72.0);
            GLib.assert_cmpfloat (layout_plan (1600.0, 294.0).timer_px,
                                  GLib.CompareOperator.EQ, 72.0);
        });

        GLib.Test.add_func ("/layout/readout_keeps_the_default_96", () => {
            GLib.assert_cmpfloat (layout_plan (900.0, 540.0).timer_px,
                                  GLib.CompareOperator.EQ, 96.0);
        });

        GLib.Test.add_func ("/layout/readout_grows_then_caps", () => {
            GLib.assert_true (layout_timer_at (1200.0, 1200.0)
                              > layout_timer_at (900.0, 1200.0));
            GLib.assert_true (layout_timer_at (1600.0, 1200.0)
                              > layout_timer_at (1200.0, 1200.0));
            GLib.assert_true (layout_timer_at (2560.0, 1200.0)
                              > layout_timer_at (1600.0, 1200.0));
            GLib.assert_cmpfloat (layout_plan (5000.0, 2000.0).timer_px,
                                  GLib.CompareOperator.EQ, 224.0);
        });

        GLib.Test.add_func ("/layout/readout_is_monotone", () => {
            var w = 360.0;
            while (w < 3840.0) {
                GLib.assert_true (
                    layout_plan (w + 1.0, 900.0).timer_px
                    >= layout_plan (w, 900.0).timer_px
                );
                w += 7.0;
            }
        });

        GLib.Test.add_func ("/layout/height_cap_wins_on_a_short_window", () => {
            GLib.assert_cmpfloat (layout_plan (1600.0, 400.0).timer_px,
                                  GLib.CompareOperator.EQ,
                                  Math.round (400.0 * 0.22));
            GLib.assert_true (layout_plan (1600.0, 400.0).timer_px
                              < layout_plan (1600.0, 900.0).timer_px);
        });

        GLib.Test.add_func ("/layout/scramble_text_has_a_floor", () => {
            GLib.assert_cmpfloat (layout_plan (900.0, 540.0).scramble_px,
                                  GLib.CompareOperator.EQ, 18.0);
            GLib.assert_cmpfloat (layout_plan (360.0, 294.0).scramble_px,
                                  GLib.CompareOperator.EQ, 18.0);
            GLib.assert_cmpfloat (layout_plan (1600.0, 400.0).scramble_px,
                                  GLib.CompareOperator.EQ, 18.0);
            foreach (var w in new double[] { 400.0, 540.0, 700.0, 860.0 }) {
                GLib.assert_cmpfloat (layout_plan (w, 900.0).scramble_px,
                                      GLib.CompareOperator.EQ, 18.0);
            }
            GLib.assert_true (layout_scramble_at (1600.0, 900.0)
                              > layout_scramble_at (900.0, 900.0));
            GLib.assert_true (layout_scramble_at (2560.0, 900.0)
                              > layout_scramble_at (1600.0, 900.0));
            var huge = layout_plan (3840.0, 2160.0);
            GLib.assert_true (
                (huge.scramble_px - huge.timer_px * (18.0 / 96.0)).abs () < 0.5
            );
        });

        GLib.Test.add_func ("/layout/scramble_slot_share_is_clamped", () => {
            GLib.assert_cmpfloat (layout_plan (900.0, 294.0).scramble_max_height,
                                  GLib.CompareOperator.EQ, 90.0);
            GLib.assert_cmpfloat (layout_plan (900.0, 540.0).scramble_max_height,
                                  GLib.CompareOperator.EQ,
                                  Math.round (540.0 * 0.25));
            GLib.assert_cmpfloat (layout_plan (900.0, 1440.0).scramble_max_height,
                                  GLib.CompareOperator.EQ, 240.0);
            GLib.assert_cmpint ((int) layout_plan (900.0, 900.0).scramble_chars,
                                GLib.CompareOperator.EQ, 60);
        });

        GLib.Test.add_func ("/layout/diagram_scales_and_hides", () => {
            GLib.assert_cmpfloat (layout_plan (900.0, 540.0).diagram_max_height,
                                  GLib.CompareOperator.EQ, 139.0);
            GLib.assert_cmpfloat (layout_plan (900.0, 540.0).diagram_max_width,
                                  GLib.CompareOperator.EQ, 293.0);
            GLib.assert_cmpfloat (layout_plan (1600.0, 900.0).diagram_max_height,
                                  GLib.CompareOperator.EQ, 240.0);
            GLib.assert_cmpfloat (layout_plan (1600.0, 900.0).diagram_max_width,
                                  GLib.CompareOperator.EQ, 504.0);
            GLib.assert_cmpfloat (layout_plan (360.0, 700.0).diagram_max_width,
                                  GLib.CompareOperator.EQ, 211.0);
            GLib.assert_cmpfloat (layout_plan (360.0, 700.0).diagram_max_height,
                                  GLib.CompareOperator.EQ, 100.0);
            assert_placement (layout_plan (360.0, 294.0), DiagramPlacement.NONE,
                              "360x294");
            GLib.assert_cmpfloat (layout_plan (360.0, 294.0).diagram_max_width,
                                  GLib.CompareOperator.EQ, 0.0);
        });

        GLib.Test.add_func ("/layout/rows_when_the_stack_fits", () => {
            double[,] sizes = { { 360.0, 700.0 }, { 900.0, 540.0 },
                                { 1600.0, 900.0 } };
            for (int i = 0; i < 3; i++) {
                assert_placement (layout_plan (sizes[i, 0], sizes[i, 1]),
                                  DiagramPlacement.ROWS, "stack");
            }
        });

        GLib.Test.add_func ("/layout/columns_when_rows_do_not_fit", () => {
            assert_placement (layout_plan (900.0, 294.0),
                              DiagramPlacement.COLUMNS, "900x294");
        });

        GLib.Test.add_func ("/layout/hides_the_diagram_when_neither_fits", () => {
            var plan = layout_for (360.0, 294.0,
                                   new ContentSize (312.0, 230.0),
                                   unit_scales ());
            assert_placement (plan, DiagramPlacement.NONE, "small");
            GLib.assert_cmpfloat (plan.diagram_max_width,
                                  GLib.CompareOperator.EQ, 0.0);
            GLib.assert_cmpfloat (plan.diagram_max_height,
                                  GLib.CompareOperator.EQ, 0.0);

            var too_short = layout_for (900.0, 294.0,
                                        new ContentSize (900.0, 200.0),
                                        unit_scales ());
            assert_placement (too_short, DiagramPlacement.NONE, "too short");
            GLib.assert_cmpfloat (too_short.diagram_max_width,
                                  GLib.CompareOperator.EQ, 0.0);
            GLib.assert_cmpfloat (too_short.diagram_max_height,
                                  GLib.CompareOperator.EQ, 0.0);
        });

        GLib.Test.add_func ("/layout/measures_the_height_below_the_slot", () => {
            var columns = layout_for (1200.0, 500.0,
                                      new ContentSize (1100.0, 350.0),
                                      unit_scales ());
            var rows = layout_for (1200.0, 500.0,
                                   new ContentSize (1100.0, 480.0),
                                   unit_scales ());
            assert_placement (columns, DiagramPlacement.COLUMNS, "columns");
            assert_placement (rows, DiagramPlacement.ROWS, "rows");
        });

        GLib.Test.add_func ("/layout/uses_window_height_until_measured", () => {
            assert_placement (layout_plan (900.0, 294.0),
                              DiagramPlacement.COLUMNS, "short");
            assert_placement (layout_plan (900.0, 700.0),
                              DiagramPlacement.ROWS, "tall");
            assert_placement (
                layout_for (900.0, 700.0, new ContentSize (900.0, 294.0),
                            unit_scales ()),
                DiagramPlacement.NONE, "measured short"
            );
        });

        GLib.Test.add_func ("/layout/box_scales_with_the_window", () => {
            GLib.assert_cmpfloat (layout_plan (640.0, 360.0).diagram_max_width,
                                  GLib.CompareOperator.EQ, 202.0);
            GLib.assert_cmpfloat (layout_plan (640.0, 360.0).diagram_max_height,
                                  GLib.CompareOperator.EQ, 96.0);
            GLib.assert_cmpfloat (layout_plan (800.0, 540.0).diagram_max_height,
                                  GLib.CompareOperator.EQ, 131.0);
            GLib.assert_cmpfloat (layout_plan (800.0, 540.0).diagram_max_width,
                                  GLib.CompareOperator.EQ, 276.0);
            GLib.assert_cmpfloat (layout_plan (1600.0, 500.0).diagram_max_width,
                                  GLib.CompareOperator.EQ, 376.0);
            GLib.assert_cmpfloat (layout_plan (1600.0, 500.0).diagram_max_height,
                                  GLib.CompareOperator.EQ, 179.0);
            GLib.assert_cmpfloat (layout_plan (360.0, 700.0).diagram_max_width,
                                  GLib.CompareOperator.EQ, 211.0);
            GLib.assert_cmpfloat (layout_plan (1600.0, 900.0).diagram_max_width,
                                  GLib.CompareOperator.EQ, 504.0);
        });

        GLib.Test.add_func ("/layout/rotating_keeps_the_box", () => {
            var landscape = layout_plan (640.0, 360.0);
            var portrait = layout_plan (360.0, 640.0);
            GLib.assert_cmpfloat (landscape.diagram_max_height,
                                  GLib.CompareOperator.EQ, 96.0);
            GLib.assert_cmpfloat (portrait.diagram_max_height,
                                  GLib.CompareOperator.EQ, 96.0);
            GLib.assert_cmpfloat (landscape.diagram_max_width,
                                  GLib.CompareOperator.EQ,
                                  portrait.diagram_max_width);
            GLib.assert_cmpfloat (layout_plan (1600.0, 900.0).diagram_max_height,
                                  GLib.CompareOperator.EQ,
                                  layout_plan (900.0, 1600.0).diagram_max_height);
            var medium = layout_plan (755.0, 700.0);
            var wider = layout_plan (1000.0, 700.0);
            assert_placement (medium, DiagramPlacement.ROWS, "medium");
            assert_placement (wider, DiagramPlacement.ROWS, "wider");
            GLib.assert_true (wider.diagram_max_height >= medium.diagram_max_height);
            GLib.assert_true (layout_plan (900.0, 700.0).diagram_max_height
                              > layout_plan (900.0, 540.0).diagram_max_height);
            GLib.assert_true (layout_plan (900.0, 700.0).diagram_max_width
                              > layout_plan (900.0, 540.0).diagram_max_width);
        });

        GLib.Test.add_func ("/layout/height_holds_a_very_wide_window", () => {
            var short = layout_plan (1920.0, 360.0);
            assert_placement (short, DiagramPlacement.COLUMNS, "short");
            GLib.assert_cmpfloat (short.diagram_max_height,
                                  GLib.CompareOperator.EQ,
                                  Math.round (360.0 * 0.45));
            GLib.assert_cmpfloat (layout_plan (640.0, 360.0).diagram_max_height,
                                  GLib.CompareOperator.EQ, 96.0);
        });

        GLib.Test.add_func ("/layout/keeps_growing_on_a_huge_window", () => {
            var big = layout_plan (3840.0, 2160.0);
            assert_placement (big, DiagramPlacement.ROWS, "big");
            GLib.assert_cmpfloat (big.diagram_max_height,
                                  GLib.CompareOperator.EQ, 576.0);
            GLib.assert_cmpfloat (big.diagram_max_width,
                                  GLib.CompareOperator.EQ, 1210.0);
        });

        GLib.Test.add_func ("/layout/rows_width_clamps_to_content", () => {
            var rows = layout_plan (800.0, 1280.0);
            assert_placement (rows, DiagramPlacement.ROWS, "rows");
            GLib.assert_cmpfloat (rows.diagram_max_height,
                                  GLib.CompareOperator.EQ, 202.0);
            GLib.assert_cmpfloat (rows.diagram_max_width,
                                  GLib.CompareOperator.EQ, 425.0);
            GLib.assert_cmpfloat (layout_plan (360.0, 1600.0).diagram_max_width,
                                  GLib.CompareOperator.EQ, 360.0 - 48.0);
        });

        GLib.Test.add_func ("/layout/leaves_readout_and_sidebar_their_room", () => {
            var plan = layout_for (890.0, 530.0,
                                   new ContentSize (680.0, 484.0),
                                   unit_scales ());
            assert_placement (plan, DiagramPlacement.ROWS, "rows");
            GLib.assert_cmpfloat (plan.timer_px, GLib.CompareOperator.EQ, 95.0);
            GLib.assert_cmpfloat (plan.diagram_max_height,
                                  GLib.CompareOperator.EQ, 137.0);
            GLib.assert_cmpfloat (plan.diagram_max_width,
                                  GLib.CompareOperator.EQ, 288.0);
            GLib.assert_cmpfloat (
                layout_for (1280.0, 800.0, new ContentSize (953.0, 744.0),
                            unit_scales ()).diagram_max_width,
                GLib.CompareOperator.EQ, 425.0
            );
        });

        GLib.Test.add_func ("/layout/rows_clamp_to_measured_content_width", () => {
            var narrow = layout_for (
                800.0, 1280.0,
                new ContentSize.with_sidebar (300.0, 1200.0, 240.0),
                unit_scales ()
            );
            var wide = layout_for (
                800.0, 1280.0,
                new ContentSize.with_sidebar (600.0, 1200.0, 0.0),
                unit_scales ()
            );
            assert_placement (narrow, DiagramPlacement.ROWS, "narrow");
            assert_placement (wide, DiagramPlacement.ROWS, "wide");
            GLib.assert_cmpfloat (narrow.diagram_max_width,
                                  GLib.CompareOperator.EQ, 252.0);
            GLib.assert_cmpfloat (wide.diagram_max_width,
                                  GLib.CompareOperator.EQ, 425.0);
        });

        GLib.Test.add_func ("/layout/user_scales_do_not_move_the_diagram", () => {
            var stem = layout_plan (1200.0, 300.0);
            var scaled = layout_for (1200.0, 300.0, null,
                                     layout_scales (1.5, 1.5, 1.5));
            assert_placement (stem, DiagramPlacement.COLUMNS, "stem");
            assert_placement (scaled, stem.diagram_placement, "scaled");
        });

        GLib.Test.add_func ("/layout/selector_row_follows_the_width_band", () => {
            GLib.assert_true (layout_plan (SELECTOR_ROW_MAX, 540.0).selector_row);
            GLib.assert_true (!layout_plan (SELECTOR_ROW_MAX + 1.0, 540.0).selector_row);
            GLib.assert_true (!layout_plan (DRAWER_MAX, 540.0).selector_row);
            GLib.assert_true (!layout_plan (DRAWER_MAX + 1.0, 540.0).selector_row);
            GLib.assert_true (!layout_plan (3000.0, 540.0).selector_row);
            GLib.assert_true (!layout_plan (900.0, 540.0).selector_row);
        });

        GLib.Test.add_func ("/layout/never_jumps_at_a_band_edge", () => {
            foreach (var edge in new double[] { 480.0, 1200.0, 1600.0 }) {
                var below = layout_plan (edge - 1.0, 900.0);
                var above = layout_plan (edge, 900.0);
                GLib.assert_true (
                    (above.timer_px - below.timer_px).abs () <= 1.0
                );
                GLib.assert_true (
                    (above.diagram_max_width - below.diagram_max_width).abs () <= 2.0
                );
            }
        });

        GLib.Test.add_func ("/layout/scramble_slot_trim_is_smooth", () => {
            GLib.assert_true (layout_slot_at (900.0, 581.0)
                              - layout_slot_at (900.0, 580.0) <= 1.0);
            GLib.assert_true (layout_slot_at (900.0, 780.0)
                              > layout_slot_at (900.0, 580.0));
        });

        GLib.Test.add_func ("/layout/short_window_shrinks_the_readout", () => {
            GLib.assert_true (layout_timer_at (1400.0, 480.0)
                              - layout_timer_at (1400.0, 479.0) <= 1.0);
            GLib.assert_true (layout_timer_at (1400.0, 400.0)
                              < layout_timer_at (1400.0, 700.0));
        });

        GLib.Test.add_func ("/layout/user_scales_change_nothing_at_one", () => {
            var a = layout_for (900.0, 900.0, null, layout_scales (1.0, 1.0, 1.0));
            var b = layout_plan (900.0, 900.0);
            GLib.assert_cmpfloat (a.timer_px, GLib.CompareOperator.EQ, b.timer_px);
            GLib.assert_cmpfloat (a.scramble_px, GLib.CompareOperator.EQ, b.scramble_px);
            GLib.assert_cmpfloat (a.diagram_max_width, GLib.CompareOperator.EQ,
                                  b.diagram_max_width);
        });

        GLib.Test.add_func ("/layout/scales_the_readout_on_top_of_the_curve", () => {
            var curve = layout_plan (900.0, 900.0).timer_px;
            GLib.assert_cmpfloat (
                layout_for (900.0, 900.0, null, layout_scales (1.5, 1.0, 1.0)).timer_px,
                GLib.CompareOperator.EQ, Math.round (curve * 1.5)
            );
            GLib.assert_cmpfloat (
                layout_for (360.0, 294.0, null, layout_scales (0.75, 1.0, 1.0)).timer_px,
                GLib.CompareOperator.EQ, 54.0
            );
            GLib.assert_cmpfloat (
                layout_for (5000.0, 2000.0, null, layout_scales (1.5, 1.0, 1.0)).timer_px,
                GLib.CompareOperator.EQ, 336.0
            );
        });

        GLib.Test.add_func ("/layout/scramble_scale_fits_fewer_chars", () => {
            var stem = layout_plan (900.0, 900.0).scramble_chars;
            var big = layout_for (900.0, 900.0, null, layout_scales (1.0, 1.5, 1.0));
            GLib.assert_cmpfloat (big.scramble_px, GLib.CompareOperator.EQ,
                                  18.0 * 1.5);
            GLib.assert_cmpint ((int) big.scramble_chars, GLib.CompareOperator.EQ,
                                (int) Math.round (stem / 1.5));
            GLib.assert_cmpfloat (big.scramble_max_height,
                                  GLib.CompareOperator.EQ,
                                  Math.round (225.0 * 1.5));
            var small = layout_for (900.0, 900.0, null, layout_scales (1.0, 0.75, 1.0));
            GLib.assert_cmpint ((int) small.scramble_chars, GLib.CompareOperator.EQ,
                                (int) Math.round (stem / 0.75));
        });

        GLib.Test.add_func ("/layout/scales_the_diagram_box", () => {
            var wide = layout_plan (640.0, 360.0);
            var half = layout_for (640.0, 360.0, null,
                                   layout_scales (1.0, 1.0, 0.5));
            GLib.assert_true (
                (half.diagram_max_width - wide.diagram_max_width * 0.5).abs () <= 1.0
            );
            GLib.assert_cmpfloat (
                layout_for (640.0, 360.0, null, layout_scales (1.0, 1.0, 1.5)).diagram_max_height,
                GLib.CompareOperator.EQ,
                Math.round (wide.diagram_max_height * 1.5)
            );
            var shed = layout_for (360.0, 294.0, null,
                                   layout_scales (1.0, 1.0, 1.5));
            GLib.assert_cmpfloat (shed.diagram_max_width,
                                  GLib.CompareOperator.EQ, 0.0);
            GLib.assert_cmpfloat (shed.diagram_max_height,
                                  GLib.CompareOperator.EQ, 0.0);
        });

        GLib.Test.add_func ("/layout/layout_decisions_stay_with_the_window", () => {
            var zoomed = layout_for (400.0, 700.0, null,
                                     layout_scales (1.5, 1.5, 1.5));
            GLib.assert_true (zoomed.drawer);
            GLib.assert_true (zoomed.selector_row);
            assert_placement (zoomed, DiagramPlacement.ROWS, "zoomed");
            var small = layout_for (1600.0, 900.0, null,
                                    layout_scales (0.75, 0.75, 0.75));
            GLib.assert_true (!small.drawer);
            assert_placement (small, DiagramPlacement.ROWS, "small");
        });

        GLib.Test.add_func ("/layout/bad_scales_mean_unchanged", () => {
            var stem = layout_plan (900.0, 900.0);
            foreach (var bad in new double[] { 0.0, -1.0, double.NAN,
                                               double.INFINITY }) {
                var plan = layout_for (900.0, 900.0, null,
                                       layout_scales (bad, bad, bad));
                GLib.assert_cmpfloat (plan.timer_px, GLib.CompareOperator.EQ,
                                      stem.timer_px);
                GLib.assert_cmpfloat (plan.scramble_px, GLib.CompareOperator.EQ,
                                      18.0);
                GLib.assert_cmpfloat (plan.diagram_max_width,
                                      GLib.CompareOperator.EQ,
                                      stem.diagram_max_width);
            }
        });

        GLib.Test.add_func ("/layout/window_floor_is_the_hig_phone_minimum", () => {
            GLib.assert_cmpfloat (MIN_WIDTH, GLib.CompareOperator.EQ, 360.0);
            GLib.assert_cmpfloat (MIN_HEIGHT, GLib.CompareOperator.EQ, 294.0);
        });

        GLib.Test.add_func ("/layout/selects_a_deliberate_layout_at_the_floor", () => {
            var plan = layout_plan (MIN_WIDTH, MIN_HEIGHT);
            GLib.assert_true (plan.drawer);
            GLib.assert_true (plan.selector_row);
            GLib.assert_cmpfloat (plan.timer_px, GLib.CompareOperator.EQ, 72.0);
            GLib.assert_cmpfloat (plan.scramble_max_height,
                                  GLib.CompareOperator.EQ, 90.0);
        });

        GLib.Test.add_func ("/layout/start_target_stays_inside_the_swipe_strip", () => {
            GLib.assert_cmpfloat (START_AREA_INSET_PX,
                                  GLib.CompareOperator.EQ, 16.0);
            GLib.assert_true (START_AREA_INSET_PX < 32.0);
        });
    }
}
