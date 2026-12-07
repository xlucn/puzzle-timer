namespace PuzzleTimer.Tests {

    using PuzzleTimer.Core;

    private const double TIMER_T0 = 1000.0;

    private class RecordedSolve : GLib.Object {
        public double ms;
        public Penalty? penalty;

        public RecordedSolve (double ms, Penalty? penalty) {
            this.ms = ms;
            this.penalty = penalty;
        }
    }

    private PuzzleTimer.Core.Timer no_inspection_timer () {
        return new PuzzleTimer.Core.Timer.with_config (new TimerConfig (300.0, "space", false));
    }

    private double start_inspection (PuzzleTimer.Core.Timer timer, double at) {
        timer.key_down ("space", at);
        timer.key_up ("space", at + 400.0);
        GLib.assert_true (timer.get_state () == TimerState.INSPECTING);
        return at + 400.0;
    }

    private double timer_result (PuzzleTimer.Core.Timer timer) {
        var result = timer.last_result_ms ();
        GLib.assert_true (result != null);
        return (!) result;
    }

    private void assert_timer_snapshot (TimerSnapshot snap, TimerState state,
                                        double elapsed_ms, double hold_progress,
                                        double inspection_ms, Penalty? penalty,
                                        string where) {
        if (snap.state != state) {
            GLib.error ("state mismatch at %s", where);
        }
        if (Math.fabs (snap.elapsed_ms - elapsed_ms) > 1e-9) {
            GLib.error ("elapsed mismatch at %s: %f", where, snap.elapsed_ms);
        }
        if (Math.fabs (snap.hold_progress - hold_progress) > 1e-9) {
            GLib.error ("hold progress mismatch at %s: %f", where,
                        snap.hold_progress);
        }
        if (Math.fabs (snap.inspection_ms - inspection_ms) > 1e-9) {
            GLib.error ("inspection mismatch at %s: %f", where,
                        snap.inspection_ms);
        }
        if (snap.penalty != penalty) {
            GLib.error ("penalty mismatch at %s", where);
        }
    }

    private void check_inspection_grade (double elapsed, Penalty? expected) {
        var timer = new PuzzleTimer.Core.Timer ();
        var solved = new GLib.GenericArray<RecordedSolve> ();
        timer.on_solved ((ms, penalty) => {
            solved.add (new RecordedSolve (ms, penalty));
        });
        var t0 = start_inspection (timer, TIMER_T0);
        var release_at = t0 + elapsed;

        timer.key_down ("space", release_at - 350.0);
        timer.key_up ("space", release_at);
        GLib.assert_true (timer.get_state () == TimerState.RUNNING);
        GLib.assert_true (timer.snapshot (release_at).penalty == expected);

        timer.key_down ("q", release_at + 2000.0);
        GLib.assert_true (solved.length == 1);
        GLib.assert_cmpfloat (solved[0].ms, GLib.CompareOperator.EQ, 2000.0);
        GLib.assert_true (solved[0].penalty == expected);
    }

    public static void add_timer_tests () {
        GLib.Test.add_func ("/timer/starts_idle_with_no_result", () => {
            var timer = new PuzzleTimer.Core.Timer ();
            GLib.assert_true (timer.get_state () == TimerState.IDLE);
            GLib.assert_true (timer.last_result_ms () == null);
            assert_timer_snapshot (timer.snapshot (TIMER_T0), TimerState.IDLE,
                                   0.0, 0.0, 0.0, null, "idle");
        });

        GLib.Test.add_func ("/timer/full_hold_ready_release_stop_cycle", () => {
            var timer = no_inspection_timer ();
            var solved = new GLib.GenericArray<RecordedSolve> ();
            timer.on_solved ((ms, penalty) => {
                solved.add (new RecordedSolve (ms, penalty));
            });

            timer.key_down ("space", TIMER_T0);
            GLib.assert_true (timer.get_state () == TimerState.HOLDING);
            GLib.assert_cmpfloat (timer.snapshot (TIMER_T0).elapsed_ms,
                                  GLib.CompareOperator.EQ, 0.0);

            timer.update (TIMER_T0 + 150.0);
            GLib.assert_true (timer.get_state () == TimerState.HOLDING);
            GLib.assert_true (
                Math.fabs (timer.snapshot (TIMER_T0 + 150.0).hold_progress
                           - 0.5) < 1e-9
            );

            timer.update (TIMER_T0 + 300.0);
            GLib.assert_true (timer.get_state () == TimerState.READY);
            GLib.assert_cmpfloat (
                timer.snapshot (TIMER_T0 + 300.0).hold_progress,
                GLib.CompareOperator.EQ, 1.0
            );

            timer.key_up ("space", TIMER_T0 + 320.0);
            GLib.assert_true (timer.get_state () == TimerState.RUNNING);

            timer.update (TIMER_T0 + 1320.0);
            GLib.assert_cmpfloat (timer.snapshot (TIMER_T0 + 1320.0).elapsed_ms,
                                  GLib.CompareOperator.EQ, 1000.0);

            timer.key_down ("x", TIMER_T0 + 2320.0);
            GLib.assert_true (timer.get_state () == TimerState.STOPPED);
            GLib.assert_cmpfloat (timer_result (timer),
                                  GLib.CompareOperator.EQ, 2000.0);
            GLib.assert_true (solved.length == 1);
            GLib.assert_cmpfloat (solved[0].ms, GLib.CompareOperator.EQ,
                                  2000.0);
            GLib.assert_true (solved[0].penalty == null);
            GLib.assert_cmpfloat (timer.snapshot (TIMER_T0 + 2320.0).elapsed_ms,
                                  GLib.CompareOperator.EQ, 2000.0);
        });

        GLib.Test.add_func ("/timer/releases_before_the_threshold_cancel_the_hold",
                            () => {
            var timer = no_inspection_timer ();
            var solved = new GLib.GenericArray<RecordedSolve> ();
            timer.on_solved ((ms, penalty) => {
                solved.add (new RecordedSolve (ms, penalty));
            });

            timer.key_down ("space", TIMER_T0);
            timer.key_up ("space", TIMER_T0 + 100.0);

            GLib.assert_true (timer.get_state () == TimerState.IDLE);
            GLib.assert_cmpfloat (timer.snapshot (TIMER_T0 + 100.0).elapsed_ms,
                                  GLib.CompareOperator.EQ, 0.0);
            GLib.assert_true (solved.length == 0);
        });

        GLib.Test.add_func (
            "/timer/releases_just_after_the_threshold_start_without_a_tick",
            () => {
                var timer = no_inspection_timer ();
                timer.key_down ("space", TIMER_T0);
                timer.key_up ("space", TIMER_T0 + 450.0);
                GLib.assert_true (timer.get_state () == TimerState.RUNNING);
                GLib.assert_cmpfloat (
                    timer.snapshot (TIMER_T0 + 450.0).elapsed_ms,
                    GLib.CompareOperator.EQ, 0.0
                );
            }
        );

        GLib.Test.add_func ("/timer/update_moves_holding_to_ready_at_the_threshold",
                            () => {
            var timer = no_inspection_timer ();
            timer.key_down ("space", TIMER_T0);
            timer.update (TIMER_T0 + 299.0);
            GLib.assert_true (timer.get_state () == TimerState.HOLDING);
            timer.update (TIMER_T0 + 301.0);
            GLib.assert_true (timer.get_state () == TimerState.READY);
        });

        GLib.Test.add_func ("/timer/auto_repeat_does_not_restart_the_hold", () => {
            var timer = no_inspection_timer ();
            timer.key_down ("space", TIMER_T0);
            timer.key_down ("space", TIMER_T0 + 50.0);
            timer.key_down ("space", TIMER_T0 + 100.0);
            GLib.assert_true (
                Math.fabs (timer.snapshot (TIMER_T0 + 100.0).hold_progress
                           - 100.0 / 300.0) < 1e-9
            );

            timer.update (TIMER_T0 + 300.0);
            GLib.assert_true (timer.get_state () == TimerState.READY);
        });

        GLib.Test.add_func ("/timer/auto_repeat_does_not_stop_a_run_twice", () => {
            var timer = no_inspection_timer ();
            var solved = new GLib.GenericArray<RecordedSolve> ();
            timer.on_solved ((ms, penalty) => {
                solved.add (new RecordedSolve (ms, penalty));
            });

            timer.key_down ("space", TIMER_T0);
            timer.update (TIMER_T0 + 300.0);
            timer.key_up ("space", TIMER_T0 + 320.0);
            GLib.assert_true (timer.get_state () == TimerState.RUNNING);

            timer.key_down ("x", TIMER_T0 + 1320.0);
            timer.key_down ("x", TIMER_T0 + 1350.0);
            timer.key_down ("x", TIMER_T0 + 1380.0);
            GLib.assert_true (timer.get_state () == TimerState.STOPPED);
            GLib.assert_true (solved.length == 1);
            GLib.assert_cmpfloat (timer_result (timer),
                                  GLib.CompareOperator.EQ, 1000.0);
        });

        GLib.Test.add_func ("/timer/a_fresh_press_of_the_same_key_arms_again",
                            () => {
            var timer = no_inspection_timer ();
            timer.key_down ("space", TIMER_T0);
            timer.key_up ("space", TIMER_T0 + 350.0);
            timer.key_down ("space", TIMER_T0 + 900.0);
            GLib.assert_true (timer.get_state () == TimerState.STOPPED);

            timer.key_up ("space", TIMER_T0 + 950.0);
            timer.key_down ("space", TIMER_T0 + 1000.0);
            GLib.assert_true (timer.get_state () == TimerState.HOLDING);
        });

        GLib.Test.add_func ("/timer/only_the_start_key_arms_the_timer", () => {
            var timer = no_inspection_timer ();
            timer.key_down ("a", TIMER_T0);
            GLib.assert_true (timer.get_state () == TimerState.IDLE);
            timer.key_down ("Control_L", TIMER_T0);
            GLib.assert_true (timer.get_state () == TimerState.IDLE);
        });

        GLib.Test.add_func ("/timer/any_fresh_key_stops_a_running_solve", () => {
            var timer = no_inspection_timer ();
            timer.key_down ("space", TIMER_T0);
            timer.update (TIMER_T0 + 300.0);
            timer.key_up ("space", TIMER_T0 + 320.0);

            timer.key_down ("Escape", TIMER_T0 + 520.0);
            GLib.assert_true (timer.get_state () == TimerState.STOPPED);
            GLib.assert_cmpfloat (timer_result (timer),
                                  GLib.CompareOperator.EQ, 200.0);
        });

        GLib.Test.add_func (
            "/timer/arming_ignores_other_keys_and_their_releases", () => {
                var timer = no_inspection_timer ();
                timer.key_down ("space", TIMER_T0);
                timer.key_down ("a", TIMER_T0 + 50.0);
                GLib.assert_true (timer.get_state () == TimerState.HOLDING);
                timer.key_up ("a", TIMER_T0 + 60.0);
                GLib.assert_true (timer.get_state () == TimerState.HOLDING);
                timer.update (TIMER_T0 + 300.0);
                GLib.assert_true (timer.get_state () == TimerState.READY);
            }
        );

        GLib.Test.add_func ("/timer/a_release_without_a_press_does_nothing", () => {
            var timer = no_inspection_timer ();
            timer.key_up ("space", TIMER_T0 + 10.0);
            GLib.assert_true (timer.get_state () == TimerState.IDLE);
        });

        GLib.Test.add_func (
            "/timer/keeps_the_previous_result_visible_while_arming", () => {
                var timer = no_inspection_timer ();
                timer.key_down ("space", TIMER_T0);
                timer.update (TIMER_T0 + 300.0);
                timer.key_up ("space", TIMER_T0 + 320.0);
                timer.key_down ("x", TIMER_T0 + 2320.0);
                GLib.assert_cmpfloat (timer_result (timer),
                                      GLib.CompareOperator.EQ, 2000.0);

                timer.key_up ("x", TIMER_T0 + 2400.0);
                timer.key_down ("space", TIMER_T0 + 2500.0);
                GLib.assert_true (timer.get_state () == TimerState.HOLDING);
                GLib.assert_cmpfloat (
                    timer.snapshot (TIMER_T0 + 2500.0).elapsed_ms,
                    GLib.CompareOperator.EQ, 2000.0
                );
            }
        );

        GLib.Test.add_func ("/timer/reports_each_solve_exactly_once", () => {
            var timer = no_inspection_timer ();
            var solved = new GLib.GenericArray<RecordedSolve> ();
            timer.on_solved ((ms, penalty) => {
                solved.add (new RecordedSolve (ms, penalty));
            });

            timer.key_down ("space", 0.0);
            timer.update (300.0);
            timer.key_up ("space", 320.0);
            timer.key_down ("x", 1320.0);
            GLib.assert_true (solved.length == 1);

            timer.key_up ("space", 1400.0);
            timer.key_down ("space", 1500.0);
            timer.update (1800.0);
            timer.key_up ("space", 1820.0);
            timer.key_down ("y", 2820.0);
            GLib.assert_true (solved.length == 2);
            GLib.assert_cmpfloat (solved[1].ms, GLib.CompareOperator.EQ,
                                  1000.0);
            GLib.assert_true (solved[1].penalty == null);
        });

        GLib.Test.add_func (
            "/timer/emits_on_transitions_but_not_on_idle_updates", () => {
                var timer = no_inspection_timer ();
                var seen = new GLib.GenericArray<TimerSnapshot> ();
                timer.subscribe ((snapshot) => {
                    seen.add (snapshot);
                });

                timer.update (TIMER_T0);
                GLib.assert_true (seen.length == 0);

                timer.key_down ("space", TIMER_T0);
                GLib.assert_true (seen.length == 1);
                GLib.assert_true (seen[0].state == TimerState.HOLDING);

                timer.update (TIMER_T0 + 100.0);
                GLib.assert_true (seen.length == 2);
            }
        );

        GLib.Test.add_func ("/timer/unsubscribes_cleanly", () => {
            var timer = new PuzzleTimer.Core.Timer ();
            int count = 0;
            var id = timer.subscribe ((snapshot) => {
                count++;
            });

            timer.key_down ("space", TIMER_T0);
            GLib.assert_cmpint (count, GLib.CompareOperator.EQ, 1);
            var before = count;

            timer.unsubscribe (id);
            timer.key_down ("a", TIMER_T0 + 10.0);
            GLib.assert_cmpint (count, GLib.CompareOperator.EQ, before);
        });

        GLib.Test.add_func ("/timer/reset_clears_the_result_and_held_keys", () => {
            var timer = no_inspection_timer ();
            timer.key_down ("space", TIMER_T0);
            timer.update (TIMER_T0 + 300.0);
            timer.key_up ("space", TIMER_T0 + 320.0);
            timer.key_down ("x", TIMER_T0 + 1320.0);
            GLib.assert_cmpfloat (timer_result (timer),
                                  GLib.CompareOperator.EQ, 1000.0);

            timer.reset (TIMER_T0 + 2000.0);
            GLib.assert_true (timer.get_state () == TimerState.IDLE);
            GLib.assert_true (timer.last_result_ms () == null);
            GLib.assert_cmpfloat (
                timer.snapshot (TIMER_T0 + 2000.0).elapsed_ms,
                GLib.CompareOperator.EQ, 0.0
            );

            timer.key_up ("space", TIMER_T0 + 2100.0);
            GLib.assert_true (timer.get_state () == TimerState.IDLE);
        });

        GLib.Test.add_func ("/timer/the_first_release_begins_an_inspection", () => {
            var timer = new PuzzleTimer.Core.Timer ();
            var t0 = start_inspection (timer, TIMER_T0);
            GLib.assert_cmpfloat (timer.snapshot (t0).inspection_ms,
                                  GLib.CompareOperator.EQ, 0.0);
            GLib.assert_cmpfloat (
                timer.snapshot (t0 + 2500.0).inspection_ms,
                GLib.CompareOperator.EQ, 2500.0
            );
            GLib.assert_true (timer.snapshot (t0 + 2500.0).penalty == null);
        });

        GLib.Test.add_func (
            "/timer/the_countdown_stays_live_while_the_solve_is_armed", () => {
                var timer = new PuzzleTimer.Core.Timer ();
                var t0 = start_inspection (timer, TIMER_T0);
                timer.key_down ("space", t0 + 1000.0);
                GLib.assert_true (timer.get_state () == TimerState.HOLDING);

                double[] seen = {};
                timer.subscribe ((snapshot) => {
                    seen += snapshot.inspection_ms;
                });
                timer.update (t0 + 1100.0);
                GLib.assert_cmpfloat (seen[seen.length - 1],
                                      GLib.CompareOperator.EQ, 1100.0);

                timer.update (t0 + 1400.0);
                GLib.assert_true (timer.get_state () == TimerState.READY);
                GLib.assert_cmpfloat (seen[seen.length - 1],
                                      GLib.CompareOperator.EQ, 1400.0);

                timer.update (t0 + 2000.0);
                GLib.assert_cmpfloat (seen[seen.length - 1],
                                      GLib.CompareOperator.EQ, 2000.0);
            }
        );

        GLib.Test.add_func (
            "/timer/a_tap_starts_the_inspection_without_the_hold_threshold",
            () => {
                var timer = new PuzzleTimer.Core.Timer ();
                timer.key_down ("space", TIMER_T0);
                GLib.assert_true (
                    timer.get_state () == TimerState.INSPECTION_READY
                );
                GLib.assert_cmpfloat (timer.snapshot (TIMER_T0).hold_progress,
                                      GLib.CompareOperator.EQ, 1.0);

                timer.key_up ("space", TIMER_T0 + 50.0);
                GLib.assert_true (timer.get_state () == TimerState.INSPECTING);
                GLib.assert_cmpfloat (
                    timer.snapshot (TIMER_T0 + 50.0).inspection_ms,
                    GLib.CompareOperator.EQ, 0.0
                );
            }
        );

        GLib.Test.add_func ("/timer/a_long_press_stays_inspection_ready", () => {
            var timer = new PuzzleTimer.Core.Timer ();
            timer.key_down ("space", TIMER_T0);
            timer.update (TIMER_T0 + 5000.0);
            GLib.assert_true (
                timer.get_state () == TimerState.INSPECTION_READY
            );
            timer.key_up ("space", TIMER_T0 + 5050.0);
            GLib.assert_true (timer.get_state () == TimerState.INSPECTING);
        });

        GLib.Test.add_func (
            "/timer/the_release_that_stopped_a_solve_does_not_inspect", () => {
                var timer = new PuzzleTimer.Core.Timer ();
                var t0 = start_inspection (timer, TIMER_T0);

                timer.key_down ("space", t0 + 1000.0);
                timer.key_up ("space", t0 + 1400.0);
                timer.key_down ("space", t0 + 2000.0);
                GLib.assert_true (timer.get_state () == TimerState.STOPPED);

                timer.key_up ("space", t0 + 2050.0);
                GLib.assert_true (timer.get_state () == TimerState.STOPPED);
            }
        );

        GLib.Test.add_func (
            "/timer/escape_cancels_the_inspection_and_the_next_hold_starts_from_zero",
            () => {
                var timer = new PuzzleTimer.Core.Timer ();
                var t0 = start_inspection (timer, TIMER_T0);

                timer.key_down ("q", t0 + 1000.0);
                GLib.assert_true (timer.get_state () == TimerState.INSPECTING);

                timer.key_down ("escape", t0 + 9000.0);
                GLib.assert_true (timer.get_state () == TimerState.IDLE);
                GLib.assert_cmpfloat (
                    timer.snapshot (t0 + 9000.0).inspection_ms,
                    GLib.CompareOperator.EQ, 0.0
                );

                var t1 = start_inspection (timer, t0 + 10000.0);
                GLib.assert_cmpfloat (timer.snapshot (t1).inspection_ms,
                                      GLib.CompareOperator.EQ, 0.0);
            }
        );

        GLib.Test.add_func ("/timer/fires_the_8s_and_12s_cues_once_each_in_order",
                            () => {
            var timer = new PuzzleTimer.Core.Timer ();
            var cues = new GLib.GenericArray<InspectionCue> ();
            timer.on_cue ((cue) => {
                cues.add (cue);
            });
            var t0 = start_inspection (timer, TIMER_T0);

            timer.update (t0 + 7999.0);
            GLib.assert_true (cues.length == 0);
            timer.update (t0 + 8000.0);
            GLib.assert_true (cues.length == 1);
            GLib.assert_true (cues[0] == InspectionCue.CUE8S);
            timer.update (t0 + 11999.0);
            GLib.assert_true (cues.length == 1);
            timer.update (t0 + 12000.0);
            GLib.assert_true (cues.length == 2);
            GLib.assert_true (cues[1] == InspectionCue.CUE12S);
            timer.update (t0 + 40000.0);
            GLib.assert_true (cues.length == 2);
        });

        GLib.Test.add_func ("/timer/a_jump_past_both_thresholds_fires_both_cues",
                            () => {
            var timer = new PuzzleTimer.Core.Timer ();
            var cues = new GLib.GenericArray<InspectionCue> ();
            timer.on_cue ((cue) => {
                cues.add (cue);
            });
            var t0 = start_inspection (timer, TIMER_T0);

            timer.update (t0 + 13000.0);
            GLib.assert_true (cues.length == 2);
            GLib.assert_true (cues[0] == InspectionCue.CUE8S);
            GLib.assert_true (cues[1] == InspectionCue.CUE12S);
        });

        GLib.Test.add_func ("/timer/an_early_release_cancels_the_pending_cues",
                            () => {
            var timer = new PuzzleTimer.Core.Timer ();
            var cues = new GLib.GenericArray<InspectionCue> ();
            timer.on_cue ((cue) => {
                cues.add (cue);
            });
            var t0 = start_inspection (timer, TIMER_T0);

            timer.update (t0 + 4000.0);
            timer.key_down ("space", t0 + 5000.0);
            timer.key_up ("space", t0 + 5400.0);
            GLib.assert_true (timer.get_state () == TimerState.RUNNING);

            timer.update (t0 + 8000.0);
            timer.update (t0 + 12500.0);
            timer.update (t0 + 40000.0);
            GLib.assert_true (cues.length == 0);
            GLib.assert_cmpfloat (
                timer.snapshot (t0 + 40000.0).inspection_ms,
                GLib.CompareOperator.EQ, 0.0
            );
        });

        GLib.Test.add_func ("/timer/cancels_only_the_cue_that_has_not_rung", () => {
            var timer = new PuzzleTimer.Core.Timer ();
            var cues = new GLib.GenericArray<InspectionCue> ();
            timer.on_cue ((cue) => {
                cues.add (cue);
            });
            var t0 = start_inspection (timer, TIMER_T0);

            timer.update (t0 + 8500.0);
            GLib.assert_true (cues.length == 1);
            GLib.assert_true (cues[0] == InspectionCue.CUE8S);

            timer.key_down ("space", t0 + 9000.0);
            timer.key_up ("space", t0 + 9400.0);
            GLib.assert_true (timer.get_state () == TimerState.RUNNING);

            timer.update (t0 + 12000.0);
            timer.update (t0 + 30000.0);
            GLib.assert_true (cues.length == 1);
            GLib.assert_true (cues[0] == InspectionCue.CUE8S);
        });

        GLib.Test.add_func (
            "/timer/grades_a_run_by_the_inspection_age_at_start", () => {
                check_inspection_grade (14999.0, null);
                check_inspection_grade (15000.0, Penalty.PLUS2);
                check_inspection_grade (16999.0, Penalty.PLUS2);
                check_inspection_grade (17000.0, Penalty.DNF);
            }
        );

        GLib.Test.add_func (
            "/timer/the_stopped_readout_keeps_the_grade_until_the_next_hold",
            () => {
                var timer = new PuzzleTimer.Core.Timer ();
                var t0 = start_inspection (timer, TIMER_T0);
                var release_at = t0 + 15000.0;
                timer.key_down ("space", release_at - 350.0);
                timer.key_up ("space", release_at);
                timer.key_down ("q", release_at + 1500.0);

                GLib.assert_true (timer.get_state () == TimerState.STOPPED);
                GLib.assert_true (
                    timer.snapshot (release_at + 1500.0).penalty
                    == Penalty.PLUS2
                );

                timer.key_down ("space", release_at + 2000.0);
                GLib.assert_true (
                    timer.snapshot (release_at + 2000.0).penalty == null
                );

                timer.reset (release_at + 3000.0);
                assert_timer_snapshot (timer.snapshot (release_at + 3000.0),
                                       TimerState.IDLE, 0.0, 0.0, 0.0, null,
                                       "reset");
            }
        );

        GLib.Test.add_func (
            "/timer/an_early_release_during_the_inspection_hold_returns_to_the_countdown",
            () => {
                var timer = new PuzzleTimer.Core.Timer ();
                var t0 = start_inspection (timer, TIMER_T0);

                timer.key_down ("space", t0 + 5000.0);
                timer.key_up ("space", t0 + 5100.0);
                GLib.assert_true (timer.get_state () == TimerState.INSPECTING);
                GLib.assert_cmpfloat (
                    timer.snapshot (t0 + 5100.0).inspection_ms,
                    GLib.CompareOperator.EQ, 5100.0
                );
            }
        );

        GLib.Test.add_func (
            "/timer/cancel_press_abandons_a_hold_without_inspecting", () => {
                var timer = new PuzzleTimer.Core.Timer ();
                timer.key_down ("space", TIMER_T0);
                GLib.assert_true (
                    timer.get_state () == TimerState.INSPECTION_READY
                );

                timer.cancel_press ("space", TIMER_T0 + 50.0);
                GLib.assert_true (timer.get_state () == TimerState.IDLE);
                timer.key_up ("space", TIMER_T0 + 60.0);
                GLib.assert_true (timer.get_state () == TimerState.IDLE);
            }
        );

        GLib.Test.add_func (
            "/timer/cancel_press_during_an_inspection_hold_returns_to_the_countdown",
            () => {
                var timer = new PuzzleTimer.Core.Timer ();
                var t0 = start_inspection (timer, TIMER_T0);

                timer.key_down ("space", t0 + 1000.0);
                timer.cancel_press ("space", t0 + 1100.0);
                GLib.assert_true (timer.get_state () == TimerState.INSPECTING);
                GLib.assert_cmpfloat (
                    timer.snapshot (t0 + 1100.0).inspection_ms,
                    GLib.CompareOperator.EQ, 1100.0
                );
            }
        );

        GLib.Test.add_func ("/timer/inspection_off_starts_the_run_directly",
                            () => {
            var timer = new PuzzleTimer.Core.Timer.with_config (
                new TimerConfig (300.0, "space", false)
            );
            GLib.assert_true (!timer.inspection_enabled ());

            timer.key_down ("space", TIMER_T0);
            timer.key_up ("space", TIMER_T0 + 400.0);
            GLib.assert_true (timer.get_state () == TimerState.RUNNING);
            GLib.assert_cmpfloat (
                timer.snapshot (TIMER_T0 + 400.0).inspection_ms,
                GLib.CompareOperator.EQ, 0.0
            );
            GLib.assert_true (
                timer.snapshot (TIMER_T0 + 400.0).penalty == null
            );
        });

        GLib.Test.add_func (
            "/timer/toggling_off_mid_countdown_cancels_it_and_mid_hold_drops_the_grade",
            () => {
                var timer = new PuzzleTimer.Core.Timer ();
                var t0 = start_inspection (timer, TIMER_T0);

                timer.set_inspection (false, t0 + 5000.0);
                GLib.assert_true (timer.get_state () == TimerState.IDLE);
                GLib.assert_cmpfloat (
                    timer.snapshot (t0 + 5000.0).inspection_ms,
                    GLib.CompareOperator.EQ, 0.0
                );

                timer.set_inspection (true, t0 + 6000.0);
                var t1 = start_inspection (timer, t0 + 7000.0);

                timer.key_down ("space", t1 + 1000.0);
                timer.set_inspection (false, t1 + 1100.0);
                GLib.assert_true (timer.get_state () == TimerState.HOLDING);
                timer.key_up ("space", t1 + 1500.0);
                GLib.assert_true (timer.get_state () == TimerState.RUNNING);
                GLib.assert_true (
                    timer.snapshot (t1 + 1500.0).penalty == null
                );
            }
        );

        GLib.Test.add_func (
            "/timer/toggling_off_mid_hold_and_releasing_early_returns_to_idle",
            () => {
                var timer = new PuzzleTimer.Core.Timer ();
                var t0 = start_inspection (timer, TIMER_T0);

                timer.key_down ("space", t0 + 1000.0);
                timer.set_inspection (false, t0 + 1100.0);
                timer.key_up ("space", t0 + 1200.0);

                GLib.assert_true (timer.get_state () == TimerState.IDLE);
                GLib.assert_cmpfloat (
                    timer.snapshot (t0 + 1200.0).inspection_ms,
                    GLib.CompareOperator.EQ, 0.0
                );
            }
        );

        GLib.Test.add_func (
            "/timer/turning_inspection_off_while_inspection_ready_cancels_it",
            () => {
                var timer = new PuzzleTimer.Core.Timer ();
                timer.key_down ("space", TIMER_T0);
                GLib.assert_true (
                    timer.get_state () == TimerState.INSPECTION_READY
                );

                timer.set_inspection (false, TIMER_T0 + 50.0);
                GLib.assert_true (timer.get_state () == TimerState.IDLE);
                timer.key_up ("space", TIMER_T0 + 60.0);
                GLib.assert_true (timer.get_state () == TimerState.IDLE);
            }
        );

        GLib.Test.add_func ("/timer/a_new_threshold_applies_to_the_next_hold",
                            () => {
            var timer = no_inspection_timer ();
            timer.set_hold_threshold (50.0);

            timer.key_down ("space", TIMER_T0);
            timer.update (TIMER_T0 + 60.0);
            GLib.assert_true (timer.get_state () == TimerState.READY);
        });

        GLib.Test.add_func ("/timer/out_of_range_thresholds_are_clamped", () => {
            var timer = no_inspection_timer ();
            timer.set_hold_threshold (99999.0);
            timer.key_down ("space", TIMER_T0);
            timer.update (TIMER_T0 + 2001.0);
            GLib.assert_true (timer.get_state () == TimerState.READY);

            var timer2 = no_inspection_timer ();
            timer2.set_hold_threshold (-50.0);
            timer2.key_down ("space", TIMER_T0);
            timer2.update (TIMER_T0);
            GLib.assert_true (timer2.get_state () == TimerState.READY);
        });

        GLib.Test.add_func (
            "/timer/an_unusable_threshold_falls_back_to_the_default", () => {
                var timer = no_inspection_timer ();
                timer.set_hold_threshold (double.NAN);

                timer.key_down ("space", TIMER_T0);
                timer.update (TIMER_T0 + 250.0);
                GLib.assert_true (timer.get_state () == TimerState.HOLDING);
                timer.update (TIMER_T0 + 300.0);
                GLib.assert_true (timer.get_state () == TimerState.READY);
            }
        );
    }
}
