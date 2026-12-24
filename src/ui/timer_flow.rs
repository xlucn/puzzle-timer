use super::*;

/// The timer sends about ten packets a second while it is powered on; three
/// seconds of silence means the timer is off, unplugged or on another source.
const TIMER_SIGNAL_TIMEOUT_MS: f64 = 3_000.0;

impl App {
    pub(super) fn on_solved(&self, elapsed_ms: f64, penalty: Option<crate::core::time::Penalty>) {
        let scramble = self.feed.borrow().state().scramble.unwrap_or_default();
        let active_id = self.state.active_id();
        let session = self.state.session(&active_id);
        session.borrow_mut().add(NewSolve {
            time_ms: elapsed_ms,
            scramble,
            scramble_type: self.scramble_type.borrow().clone(),
            created_at_ms: wall_now_ms(),
            penalty,
            comment: None,
        });

        let request = self.feed.borrow_mut().advance();
        self.dispatch(request);
        self.render_feed();
        self.refresh_solves();
    }

    pub(super) fn tick(&self) {
        let now = now_ms();
        self.timer.borrow_mut().update(now);
        self.render_frame();
    }

    /// What one frame shows: the readout, and whether the chrome hides.
    pub(super) fn render_frame(&self) {
        let snapshot = self.timer.borrow().snapshot(now_ms());
        self.timer_view.render(&snapshot);
        self.apply_timer_focus(&snapshot);
    }

    /// The 16 ms frame only runs while it has something to animate: a hold in
    /// progress, an inspection counting down, or a solve being timed. Every
    /// other state is static — a cleared readout, an armed timer waiting for
    /// the release — and does not need a frame.
    pub(super) fn needs_tick(&self) -> bool {
        let snapshot = self.timer.borrow().snapshot(now_ms());
        matches!(
            snapshot.state,
            TimerState::Holding | TimerState::Inspecting | TimerState::Running
        ) || (snapshot.state == TimerState::Ready && snapshot.inspection_ms > 0.0)
    }

    /// Repaint once and keep the frame running only while it is needed.
    pub(super) fn ensure_ticking(&self) {
        self.render_frame();
        if self.tick_source.borrow().is_some() || !self.needs_tick() {
            return;
        }
        let slot = self.slot.clone();
        let id = glib::timeout_add_local(std::time::Duration::from_millis(TICK_MS), move || {
            let Some(app) = slot.borrow().clone() else {
                return glib::ControlFlow::Break;
            };
            app.tick();
            if app.needs_tick() {
                glib::ControlFlow::Continue
            } else {
                *app.tick_source.borrow_mut() = None;
                glib::ControlFlow::Break
            }
        });
        *self.tick_source.borrow_mut() = Some(id);
    }

    /// Arming, inspection and solving are the timer's own view: hide the
    /// scramble, its diagram, the hint/averages, the selector bar and the
    /// solve list, and grey out the list and diagram toggles. The header
    /// stays — it carries Cancel and the app's controls — and everything
    /// returns when the timer is idle or stopped.
    pub(super) fn apply_timer_focus(&self, snapshot: &TimerSnapshot) {
        let focused = !matches!(snapshot.state, TimerState::Idle | TimerState::Stopped);
        self.cancel_inspection
            .set_visible(snapshot.state == TimerState::Inspecting);
        // The timer owns the view: an expanded scramble would otherwise leave
        // the content area blank when the panel hides for arming.
        if focused {
            self.set_scramble_expanded(false);
        }
        if focused == self.chrome_hidden.get() {
            return;
        }
        self.chrome_hidden.set(focused);
        self.panel.set_chrome_visible(!focused);
        self.timer_view.set_chrome_visible(!focused);
        // The diagram is hidden, so its toggle would only turn on a picture
        // nobody can see.
        self.image_toggle.set_sensitive(!focused);
        self.apply_sidebar_focus(focused);
        self.sync_bottom_bar();
        self.sync_start_area();
    }

    pub(super) fn key_down(&self, id: &str) {
        self.timer.borrow_mut().key_down(id, now_ms());
        if id == "escape" {
            let inspecting = self.timer.borrow().snapshot(now_ms()).state == TimerState::Inspecting;
            if !inspecting && self.split.is_collapsed() {
                self.split.set_show_sidebar(false);
            }
        }
        self.ensure_ticking();
    }

    pub(super) fn key_up(&self, id: &str) {
        self.timer.borrow_mut().key_up(id, now_ms());
        self.ensure_ticking();
    }

    /// The inspection toggle, from Preferences: the countdown may be running,
    /// so this repaints and starts or stops the frame with it.
    pub(super) fn set_inspection(&self, enabled: bool) {
        self.timer.borrow_mut().set_inspection(enabled, now_ms());
        self.ensure_ticking();
    }

    /// Apply the external-timer preference: switch the timer between its own
    /// keyboard/mouse controls and the decoded Stackmat stream, and replace
    /// any running capture with one for the currently selected audio source.
    pub(super) fn restart_timer_input(&self) {
        let prefs = self.preferences.borrow().clone();
        // Stay on the local keyboard/mouse timer until a Stackmat packet is
        // actually decoded; a missing timer or a failed capture must not lock
        // the user out of starting a solve.
        self.timer.borrow_mut().set_external_mode(false, now_ms());
        self.timer_view.set_external_mode(false);
        self.timer_view.set_no_signal(false);
        self.timer_input_last_packet.set(None);
        self.timer_input_no_signal.set(false);
        self.ensure_ticking();

        // Retire the old stream before starting a new one. Its pending event
        // stream is tied to the previous epoch and stops when it wakes.
        let epoch = self.retire_timer_input();

        if !prefs.stackmat_input {
            return;
        }

        // Starting a recorder can sleep briefly while probing fallback
        // backends; do it off the UI thread and install the result if this
        // epoch is still current.
        let device = prefs.stackmat_device.clone();
        let (sender, receiver) = async_channel::bounded(1);
        if let Err(error) = std::thread::Builder::new()
            .name("timer-input-start".into())
            .spawn(move || {
                let _ = sender.send_blocking(StackmatCapture::start(&device));
            })
        {
            eprintln!("[stackmat] could not start the capture thread: {error}");
            self.toast_timer_input_failed();
            return;
        }
        let slot = self.slot.clone();
        glib::spawn_future_local(async move {
            let Ok(result) = receiver.recv().await else {
                return;
            };
            let Some(app) = slot.borrow().clone() else {
                return;
            };
            if app.timer_input_epoch.get() != epoch {
                return; // dropping `result` stops a superseded capture
            }
            app.install_timer_input(epoch, result);
        });
    }

    /// Drop the active capture and invalidate any start still in flight, so
    /// closing the window kills the recorder subprocess instead of orphaning
    /// it after the app exits.
    pub(super) fn stop_timer_input(&self) {
        let _ = self.retire_timer_input();
    }

    fn retire_timer_input(&self) -> u64 {
        let epoch = self.timer_input_epoch.get().wrapping_add(1);
        self.timer_input_epoch.set(epoch);
        *self.timer_input.borrow_mut() = None;
        epoch
    }

    fn install_timer_input(&self, epoch: u64, result: Result<StackmatCapture, String>) {
        match result {
            Ok(capture) => {
                let events = capture.events();
                *self.timer_input.borrow_mut() = Some(capture);
                // Give a fresh capture the same three-second grace period as a
                // later packet gap, rather than declaring silence on its first
                // 250 ms check before the timer's first packet has arrived.
                self.timer_input_last_packet.set(Some(now_ms()));
                let slot = self.slot.clone();
                glib::spawn_future_local(async move {
                    while let Ok(event) = events.recv().await {
                        let Some(app) = slot.borrow().clone() else {
                            break;
                        };
                        if app.timer_input_epoch.get() != epoch {
                            break;
                        }
                        app.on_timer_input_event(epoch, event);
                    }
                });

                let timeout_slot = self.slot.clone();
                glib::timeout_add_local(std::time::Duration::from_millis(250), move || {
                    let Some(app) = timeout_slot.borrow().clone() else {
                        return glib::ControlFlow::Break;
                    };
                    if app.timer_input_epoch.get() != epoch || app.timer_input.borrow().is_none() {
                        return glib::ControlFlow::Break;
                    }
                    let silent = app
                        .timer_input_last_packet
                        .get()
                        .is_none_or(|at| now_ms() - at >= TIMER_SIGNAL_TIMEOUT_MS);
                    if silent != app.timer_input_no_signal.get() {
                        if silent {
                            app.fall_back_to_local_timer(now_ms());
                            app.toast_timer_no_signal();
                        }
                        app.timer_input_no_signal.set(silent);
                        app.timer_view.set_no_signal(silent);
                        app.render_frame();
                    }
                    glib::ControlFlow::Continue
                });
            }
            Err(detail) => {
                eprintln!("[stackmat] {detail}");
                self.timer_input_last_packet.set(None);
                self.timer_input_no_signal.set(false);
                self.timer_view.set_no_signal(false);
                self.ensure_ticking();
                self.toast_timer_input_failed();
            }
        }
    }

    /// Leave external mode for the local timer, abandoning a running external
    /// solve while keeping any held result visible.
    fn fall_back_to_local_timer(&self, now: f64) -> bool {
        let was_external = self.timer.borrow_mut().fall_back_to_local(now);
        if was_external {
            self.timer_view.set_external_mode(false);
        }
        was_external
    }

    fn on_timer_input_event(&self, epoch: u64, event: StackmatEvent) {
        if self.timer_input_epoch.get() != epoch {
            return;
        }
        match event {
            StackmatEvent::Packet(packet) => {
                let now = now_ms();
                self.timer_input_last_packet.set(Some(now));
                if self.timer_input_no_signal.replace(false) {
                    self.timer_view.set_no_signal(false);
                }
                let should_engage = {
                    let timer = self.timer.borrow();
                    self.preferences.borrow().stackmat_input
                        && !timer.external_mode()
                        && matches!(timer.state(), TimerState::Idle | TimerState::Stopped)
                };
                if should_engage {
                    self.timer.borrow_mut().set_external_mode(true, now);
                    self.timer_view.set_external_mode(true);
                }
                self.timer.borrow_mut().external_packet(packet, now);
                self.ensure_ticking();
            }
            StackmatEvent::Error(detail) => {
                eprintln!("[stackmat] {detail}");
                let now = now_ms();
                self.fall_back_to_local_timer(now);
                self.timer_input_last_packet.set(None);
                self.timer_input_no_signal.set(false);
                self.timer_view.set_no_signal(false);
                *self.timer_input.borrow_mut() = None;
                self.ensure_ticking();
                self.toast_timer_input_failed();
            }
        }
    }

    fn toast_timer_input_failed(&self) {
        let toast = adw::Toast::builder()
            .title(t0(MessageKey::ToastTimerInputFailed))
            .timeout(10)
            .build();
        self.toast_overlay.add_toast(toast);
    }

    fn toast_timer_no_signal(&self) {
        let toast = adw::Toast::builder()
            .title(t0(MessageKey::TimerHintExternalNoSignal))
            .timeout(10)
            .build();
        self.toast_overlay.add_toast(toast);
    }

    /// A press on the start target. Touch always starts the timer; the mouse
    /// is opt-in so a stray click cannot arm a solve. Returns whether the
    /// press took effect, so the matching release can undo it even if the
    /// preference changed in between.
    pub(super) fn start_press(&self, touch: bool) -> bool {
        if touch || self.preferences.borrow().mouse_start {
            self.key_down(START_KEY);
            true
        } else {
            false
        }
    }

    pub(super) fn end_press(&self, _touch: bool) {
        self.key_up(START_KEY);
    }

    /// The pointer gesture was cancelled (a second finger, a grab change or
    /// the window losing the touch): abandon the hold without starting a run.
    pub(super) fn cancel_press(&self, _touch: bool) {
        self.timer.borrow_mut().cancel_press(START_KEY, now_ms());
        self.ensure_ticking();
    }
}
