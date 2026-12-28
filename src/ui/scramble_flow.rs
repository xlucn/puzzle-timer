use super::*;

/// How many scrambles keep their diagram. Only the current and the warm one
/// can be on screen, and v0.3.0 bounded the same cache at 16.
const IMAGE_CACHE_LEN: usize = 16;

impl App {
    pub(super) fn dispatch(&self, request: Option<ScrambleRequest>) {
        let Some(request) = request else {
            return;
        };
        let prefs = self.preferences.borrow();
        let submitted = self.worker.borrow().submit_latest(Job {
            seq: request.seq,
            type_id: request.type_id.clone(),
            length: request.length,
            pre_scramble: prefs.pre_scramble.clone(),
            // Always fetch the diagram, as v0.3.0 did: the preference only
            // gates its display, so the header toggle can show it without a
            // fresh scramble to draw.
            with_image: true,
            fast: self.fast_scramble.get(),
        });
        if !submitted {
            self.feed.borrow_mut().settle(
                request.seq,
                &request.type_id,
                Err("the scramble worker has stopped".into()),
            );
        }
    }

    pub(super) fn render_feed(&self) {
        let state = self.feed.borrow().state();
        // The diagram is always cached; the preference only decides whether
        // it is drawn, so toggling it never needs a new scramble.
        let image = if self.preferences.borrow().scramble_image {
            state.scramble.as_ref().and_then(|text| {
                self.images
                    .borrow()
                    .iter()
                    .find(|(cached, _)| cached == text)
                    .map(|(_, image)| image.clone())
            })
        } else {
            None
        };
        self.panel.render(
            state.scramble.as_deref(),
            state.error.as_deref(),
            image.as_deref(),
        );
    }

    pub(super) fn settle(&self, answer: JobResult) {
        let JobResult {
            seq,
            type_id,
            result,
        } = answer;
        let clean = crate::core::scramble_feed::clean_scramble;
        let text = result.as_ref().map(|payload| clean(&payload.scramble));
        if let Ok(payload) = &result {
            if let Some(image) = &payload.image {
                let scramble = clean(&payload.scramble);
                if !scramble.is_empty() {
                    self.remember_image(&scramble, image);
                }
            }
        }
        let warm =
            self.feed
                .borrow_mut()
                .settle(seq, &type_id, text.map_err(|error| error.clone()));
        self.render_feed();
        self.dispatch(warm);
    }

    /// Keep a scramble's diagram, newest first. A session can hold thousands
    /// of solves and every scramble now arrives with its SVG, so the cache has
    /// to shed the ones that can no longer be on screen.
    fn remember_image(&self, scramble: &str, image: &str) {
        let mut images = self.images.borrow_mut();
        if let Some(position) = images.iter().position(|(text, _)| text == scramble) {
            images.remove(position);
        }
        images.push_front((scramble.to_string(), image.to_string()));
        images.truncate(IMAGE_CACHE_LEN);
    }

    pub(super) fn start_scramble(&self) {
        let request = self.feed.borrow_mut().start();
        self.dispatch(request);
        self.render_feed();
    }

    pub(super) fn refresh_scramble(&self) {
        let request = self.feed.borrow_mut().refresh();
        self.dispatch(request);
        self.render_feed();
    }

    pub(super) fn set_scramble_image(&self, enabled: bool) {
        {
            let mut prefs = self.preferences.borrow_mut();
            prefs.scramble_image = enabled;
        }
        self.state
            .set_preferences(self.preferences.borrow().clone());
        // A preference change in the dialog has to move the header button
        // with it; the notify handler above ignores the equal value it
        // already sees in `preferences`, so this cannot loop.
        self.image_toggle.set_active(enabled);
        // Show or hide the diagram for the scramble already on screen; the
        // toggle is not a request for a different scramble.
        self.render_feed();
    }

    pub(super) fn set_type(&self, type_id: &str) {
        if *self.scramble_type.borrow() == type_id {
            return;
        }
        *self.scramble_type.borrow_mut() = type_id.to_string();
        // The fast switch is per selection, like the length: a new type gets
        // its own generator rather than inheriting a stand-in.
        self.fast_scramble.set(false);
        // The length lands before the title pass, which mirrors both values
        // into the options popover: it has to see the new type's defaults.
        let length = scramble_length(type_id);
        self.scramble_length.set(length);
        self.update_type_title();
        let request = self.feed.borrow_mut().set_type(type_id, length);
        self.dispatch(request);
        self.render_feed();
    }

    pub(super) fn pick_type(&self, type_id: &str) {
        if *self.scramble_type.borrow() == type_id {
            return;
        }
        let active_id = self.state.active_id();
        self.state
            .with_library(|library| library.set_scramble_type(&active_id, type_id));
        self.state.save_library_index();
        self.set_type(type_id);
    }

    pub(super) fn update_type_title(&self) {
        let (category, name) = scramble_type_title(&self.scramble_type.borrow());
        // Category over name, the two levels csTimer's own menu shows.
        self.type_title.set_title(&t_group(&category));
        self.type_title.set_subtitle(&name);
        // A fixed-length type has no options: detaching the popover is how
        // `Adw.SplitButton` greys only the arrow and leaves the picker live.
        if scramble_length(&self.scramble_type.borrow()) > 0 {
            self.type_control.set_popover(Some(&self.options.popover));
        } else {
            self.options.popover.popdown();
            self.type_control.set_popover(None::<&gtk::Popover>);
        }
        self.sync_scramble_options();
    }

    pub(super) fn sync_scramble_options(&self) {
        self.options.sync(
            &self.scramble_type.borrow(),
            self.scramble_length.get(),
            self.fast_scramble.get(),
        );
    }

    pub(super) fn set_scramble_length(&self, length: u32) {
        self.scramble_length.set(length);
        let request = self.feed.borrow_mut().set_length(length);
        self.dispatch(request);
        self.render_feed();
    }

    pub(super) fn set_fast_scramble(&self, fast: bool) {
        if fast == self.fast_scramble.get() {
            return;
        }
        self.fast_scramble.set(fast);
        self.refresh_scramble();
    }

    pub(super) fn copy_scramble(&self) {
        let state = self.feed.borrow().state();
        if let Some(text) = state.scramble {
            self.window.clipboard().set_text(&text);
            self.toast_overlay
                .add_toast(adw::Toast::new(&t0(MessageKey::ScrambleCopied)));
        }
    }
}
