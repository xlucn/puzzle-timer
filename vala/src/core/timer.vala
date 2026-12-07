//! The timing state machine — the Vala port of `src/core/timer.rs`.
//!
//! Pure Vala: all time arrives as milliseconds from a monotonic clock, so
//! every transition is deterministic and testable. This mirrors the v0.3.0
//! `core/timer.ts`, including the auto-repeat dedup and WCA inspection:
//!
//! ```text
//! idle/stopped ──keydown(startKey)──▶ holding ──hold ≥ threshold──▶ ready
//!      ▲                               │                              │
//!      └──release too early────────────┘ (inspection off)            │
//!                                                                     │
//! ready ──release(startKey)──▶ running ──any keydown──▶ stopped
//! ```
//!
//! With inspection on, the first press is `inspection-ready` (no hold), its
//! release starts the countdown, and the hold/release dance happens again
//! inside it; the release that starts the run carries the age's grade.

namespace PuzzleTimer.Core {

    /// WCA inspection limits (ms of inspection elapsed).
    public const double INSPECTION_MS = 15000.0;
    public const double INSPECTION_DNF_MS = 17000.0;
    /// Acoustic signals: one sound at 8 s, two at 12 s.
    public const double INSPECTION_CUE_8S = 8000.0;
    public const double INSPECTION_CUE_12S = 12000.0;

    public enum TimerState {
        IDLE,
        HOLDING,
        READY,
        INSPECTION_READY,
        INSPECTING,
        RUNNING,
        STOPPED,
    }

    public class TimerConfig : GLib.Object {
        /// How long the start key must be held to arm a solve.
        public double hold_threshold_ms;
        /// Identity of the key that starts the timer.
        public string start_key;
        /// Initial state of the WCA inspection toggle.
        public bool inspection;

        public TimerConfig (double hold_threshold_ms = 300.0,
                            string start_key = "space",
                            bool inspection = true) {
            this.hold_threshold_ms = hold_threshold_ms;
            this.start_key = start_key;
            this.inspection = inspection;
        }
    }

    public class TimerSnapshot : GLib.Object {
        public TimerState state;
        /// Time currently displayed, in milliseconds.
        public double elapsed_ms;
        /// 0..1 through the hold threshold while holding; 1 when armed.
        public double hold_progress;
        /// Elapsed ms of the active inspection; 0 when none is running.
        public double inspection_ms;
        /// The grade the current run carries, kept while stopped.
        public Penalty? penalty;

        public TimerSnapshot (TimerState state, double elapsed_ms,
                              double hold_progress, double inspection_ms,
                              Penalty? penalty) {
            this.state = state;
            this.elapsed_ms = elapsed_ms;
            this.hold_progress = hold_progress;
            this.inspection_ms = inspection_ms;
            this.penalty = penalty;
        }
    }

    public enum InspectionCue {
        CUE8S,
        CUE12S,
    }

    public delegate void TimerSnapshotListener (TimerSnapshot snapshot);
    public delegate void TimerSolvedListener (double ms, Penalty? penalty);
    public delegate void TimerCueListener (InspectionCue cue);

    private class SnapshotSub : GLib.Object {
        public uint64 id;
        public TimerSnapshotListener listener;

        public SnapshotSub (uint64 id, TimerSnapshotListener listener) {
            this.id = id;
            this.listener = listener;
        }
    }

    private class SolvedSub : GLib.Object {
        public uint64 id;
        public TimerSolvedListener listener;

        public SolvedSub (uint64 id, TimerSolvedListener listener) {
            this.id = id;
            this.listener = listener;
        }
    }

    private class CueSub : GLib.Object {
        public uint64 id;
        public TimerCueListener listener;

        public CueSub (uint64 id, TimerCueListener listener) {
            this.id = id;
            this.listener = listener;
        }
    }

    public class Timer : GLib.Object {
        private TimerConfig config;
        private TimerState state;
        private GLib.HashTable<string, bool> pressed;
        private double hold_started_at;
        private double started_at;
        private double? result_ms;

        private bool inspection_on;
        private double inspection_started_at;
        private bool hold_from_inspection;
        private bool cue8_fired;
        private bool cue12_fired;
        private Penalty? pending_penalty;

        private GLib.GenericArray<SnapshotSub> snapshot_listeners =
            new GLib.GenericArray<SnapshotSub> ();
        private GLib.GenericArray<SolvedSub> solved_listeners =
            new GLib.GenericArray<SolvedSub> ();
        private GLib.GenericArray<CueSub> cue_listeners =
            new GLib.GenericArray<CueSub> ();
        private uint64 next_listener_id = 1;

        public Timer () {
            this.with_config (new TimerConfig ());
        }

        public Timer.with_config (TimerConfig config) {
            this.inspection_on = config.inspection;
            this.config = config;
            this.state = TimerState.IDLE;
            this.pressed = new GLib.HashTable<string, bool> (GLib.str_hash,
                                                            GLib.str_equal);
            this.hold_started_at = 0.0;
            this.started_at = 0.0;
            this.result_ms = null;
            this.inspection_started_at = 0.0;
            this.hold_from_inspection = false;
            this.cue8_fired = false;
            this.cue12_fired = false;
            this.pending_penalty = null;
        }

        public TimerState get_state () {
            return state;
        }

        /// The most recently completed solve, or null if there is none yet.
        public double? last_result_ms () {
            return result_ms;
        }

        public string start_key () {
            return config.start_key;
        }

        public bool inspection_enabled () {
            return inspection_on;
        }

        public uint64 subscribe (TimerSnapshotListener listener) {
            var id = take_id ();
            snapshot_listeners.add (new SnapshotSub (id, listener));
            return id;
        }

        public uint64 on_solved (TimerSolvedListener listener) {
            var id = take_id ();
            solved_listeners.add (new SolvedSub (id, listener));
            return id;
        }

        public uint64 on_cue (TimerCueListener listener) {
            var id = take_id ();
            cue_listeners.add (new CueSub (id, listener));
            return id;
        }

        public void unsubscribe (uint64 id) {
            for (uint i = 0; i < snapshot_listeners.length; i++) {
                if (snapshot_listeners[i].id == id) {
                    snapshot_listeners.remove_index (i);
                    break;
                }
            }
            for (uint i = 0; i < solved_listeners.length; i++) {
                if (solved_listeners[i].id == id) {
                    solved_listeners.remove_index (i);
                    break;
                }
            }
            for (uint i = 0; i < cue_listeners.length; i++) {
                if (cue_listeners[i].id == id) {
                    cue_listeners.remove_index (i);
                    break;
                }
            }
        }

        /// Live-update the hold threshold; clamped like the preferences field.
        public void set_hold_threshold (double ms) {
            config.hold_threshold_ms = ms.is_finite ()
                ? ms.clamp (MIN_HOLD_THRESHOLD_MS, MAX_HOLD_THRESHOLD_MS)
                : new TimerConfig ().hold_threshold_ms;
        }

        /// Toggle WCA inspection. Turning it off mid-countdown cancels it;
        /// during a hold it means the release starts an ungraded run.
        public void set_inspection (bool enabled, double now) {
            if (inspection_on == enabled) {
                return;
            }
            inspection_on = enabled;

            if (!enabled && state == TimerState.INSPECTION_READY) {
                transition (TimerState.IDLE, now);
                return;
            }

            if (!enabled && inspection_started_at > 0.0) {
                inspection_started_at = 0.0;
                cue8_fired = false;
                cue12_fired = false;
                if (state == TimerState.INSPECTING) {
                    transition (TimerState.IDLE, now);
                    return;
                }
            }
            emit (now);
        }

        public TimerSnapshot snapshot (double now) {
            return new TimerSnapshot (
                state, display_ms (now), progress (now),
                inspection_started_at > 0.0
                    ? Math.fmax (now - inspection_started_at, 0.0)
                    : 0.0,
                pending_penalty
            );
        }

        public void key_down (string key, double now) {
            // GTK does not report auto-repeat; dedup a key that is still held.
            if (pressed.contains (key)) {
                return;
            }
            pressed.insert (key, true);

            switch (state) {
            case TimerState.IDLE:
            case TimerState.STOPPED:
                if (key == config.start_key) {
                    if (inspection_on) {
                        pending_penalty = null;
                        hold_from_inspection = false;
                        transition (TimerState.INSPECTION_READY, now);
                    } else {
                        begin_hold (now);
                    }
                }
                break;
            case TimerState.INSPECTING:
                if (key == config.start_key) {
                    begin_hold (now);
                } else if (key == "escape") {
                    cancel_inspection (now);
                }
                break;
            case TimerState.RUNNING:
                stop (now);
                break;
            default:
                break;
            }
        }

        public void key_up (string key, double now) {
            if (!pressed.remove (key)) {
                return;
            }
            if (key != config.start_key) {
                return;
            }

            switch (state) {
            case TimerState.INSPECTION_READY:
                if (inspection_on) {
                    begin_inspection (now);
                } else {
                    transition (TimerState.IDLE, now);
                }
                break;
            case TimerState.READY:
                release (now);
                break;
            case TimerState.HOLDING:
                if (now - hold_started_at >= config.hold_threshold_ms) {
                    release (now);
                } else if (hold_from_inspection && inspection_on) {
                    // The countdown is still running; only the attempt is
                    // cancelled.
                    transition (TimerState.INSPECTING, now);
                } else if (inspection_on && inspection_started_at == 0.0) {
                    // Inspection starts on release, not on a completed hold.
                    begin_inspection (now);
                } else {
                    transition (TimerState.IDLE, now);
                }
                break;
            default:
                break;
            }
        }

        /// Abandon a press without treating it as a release.
        public void cancel_press (string key, double now) {
            if (!pressed.remove (key)) {
                return;
            }
            if (key != config.start_key) {
                return;
            }

            if (state == TimerState.INSPECTION_READY) {
                transition (TimerState.IDLE, now);
                return;
            }
            if (state != TimerState.HOLDING && state != TimerState.READY) {
                return;
            }

            var next = inspection_on && hold_from_inspection
                ? TimerState.INSPECTING
                : TimerState.IDLE;
            transition (next, now);
        }

        /// Drive time-based transitions and refresh the displayed value.
        public void update (double now) {
            if (inspection_started_at > 0.0) {
                fire_cues (now);
            }

            if (state == TimerState.HOLDING) {
                if (now - hold_started_at >= config.hold_threshold_ms) {
                    state = TimerState.READY;
                }
                emit (now);
            } else if (state == TimerState.RUNNING
                       || state == TimerState.INSPECTING
                       || (state == TimerState.READY
                           && inspection_started_at > 0.0)) {
                emit (now);
            }
        }

        /// Back to a clean idle state; clears the last result.
        public void reset (double now) {
            pressed.remove_all ();
            state = TimerState.IDLE;
            hold_started_at = 0.0;
            started_at = 0.0;
            result_ms = null;
            inspection_started_at = 0.0;
            hold_from_inspection = false;
            cue8_fired = false;
            cue12_fired = false;
            pending_penalty = null;
            emit (now);
        }

        private uint64 take_id () {
            var id = next_listener_id;
            next_listener_id++;
            return id;
        }

        private double display_ms (double now) {
            if (state == TimerState.RUNNING) {
                return Math.fmax (now - started_at, 0.0);
            }
            return result_ms ?? 0.0;
        }

        private double progress (double now) {
            if (state == TimerState.READY
                || state == TimerState.INSPECTION_READY) {
                return 1.0;
            }
            if (state != TimerState.HOLDING) {
                return 0.0;
            }
            var held = now - hold_started_at;
            if (held <= 0.0) {
                return 0.0;
            }
            return Math.fmin (held / config.hold_threshold_ms, 1.0);
        }

        private void begin_hold (double now) {
            hold_from_inspection = state == TimerState.INSPECTING;
            pending_penalty = null;
            hold_started_at = now;
            transition (TimerState.HOLDING, now);
        }

        /// The release moment: begin the inspection, or start the run.
        private void release (double now) {
            if (inspection_on && inspection_started_at == 0.0) {
                begin_inspection (now);
            } else {
                start (now);
            }
        }

        private void begin_inspection (double now) {
            inspection_started_at = now;
            hold_from_inspection = false;
            cue8_fired = false;
            cue12_fired = false;
            transition (TimerState.INSPECTING, now);
        }

        private void cancel_inspection (double now) {
            inspection_started_at = 0.0;
            hold_from_inspection = false;
            cue8_fired = false;
            cue12_fired = false;
            transition (TimerState.IDLE, now);
        }

        private void fire_cues (double now) {
            var elapsed = now - inspection_started_at;
            if (!cue8_fired && elapsed >= INSPECTION_CUE_8S) {
                cue8_fired = true;
                for (uint i = 0; i < cue_listeners.length; i++) {
                    cue_listeners[i].listener (InspectionCue.CUE8S);
                }
            }
            if (!cue12_fired && elapsed >= INSPECTION_CUE_12S) {
                cue12_fired = true;
                for (uint i = 0; i < cue_listeners.length; i++) {
                    cue_listeners[i].listener (InspectionCue.CUE12S);
                }
            }
        }

        private void start (double now) {
            if (inspection_started_at > 0.0) {
                var elapsed = now - inspection_started_at;
                if (elapsed >= INSPECTION_DNF_MS) {
                    pending_penalty = Penalty.DNF;
                } else if (elapsed >= INSPECTION_MS) {
                    pending_penalty = Penalty.PLUS2;
                } else {
                    pending_penalty = null;
                }
            }
            inspection_started_at = 0.0;
            hold_from_inspection = false;
            cue8_fired = false;
            cue12_fired = false;
            started_at = now;
            transition (TimerState.RUNNING, now);
        }

        private void stop (double now) {
            result_ms = Math.fmax (now - started_at, 0.0);
            inspection_started_at = 0.0;
            hold_from_inspection = false;
            cue8_fired = false;
            cue12_fired = false;
            transition (TimerState.STOPPED, now);

            var result = result_ms ?? 0.0;
            var penalty = pending_penalty;
            for (uint i = 0; i < solved_listeners.length; i++) {
                solved_listeners[i].listener (result, penalty);
            }
        }

        private void transition (TimerState next, double now) {
            state = next;
            emit (now);
        }

        private void emit (double now) {
            var current = snapshot (now);
            for (uint i = 0; i < snapshot_listeners.length; i++) {
                snapshot_listeners[i].listener (current);
            }
        }
    }
}
