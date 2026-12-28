use super::*;

impl App {
    /// Resolve selected row ids against the active session, preserving the
    /// session's chronological order.
    fn active_solves_by_ids(&self, ids: &[u64]) -> Vec<Solve> {
        let session = self.state.active_session();
        let session = session.borrow();
        let wanted: std::collections::HashSet<u64> = ids.iter().copied().collect();
        session
            .solves()
            .iter()
            .filter(|solve| wanted.contains(&solve.id))
            .cloned()
            .collect()
    }

    pub(super) fn delete_solves_by_ids(&self, ids: &[u64]) {
        let session_id = self.state.active_id();
        let session = self.state.session(&session_id);
        let removed = session.borrow_mut().remove_many(ids);
        if removed.is_empty() {
            return;
        }
        self.refresh_solves();
        self.show_deleted_toast(session_id, removed);
    }

    pub(super) fn edit_solves_by_ids(&self, ids: &[u64]) {
        let solves = self.active_solves_by_ids(ids);
        if !solves.is_empty() {
            self.edit_solves(solves);
        }
    }

    pub(super) fn refresh_solves(&self) {
        let session = self.state.active_session();
        let session = session.borrow();
        self.times.rebuild(session.solves());
        self.strip.refresh(session.solves());
    }

    /// One solve was appended: update only its row and the averages strip.
    pub(super) fn refresh_appended_solve(&self) {
        let session = self.state.active_session();
        let session = session.borrow();
        self.times.append(session.solves());
        self.strip.refresh(session.solves());
    }

    /// Penalties changed on `ids`: recompute the affected rows and the strip.
    pub(super) fn refresh_penalty_change(&self, ids: &[u64]) {
        let session = self.state.active_session();
        let session = session.borrow();
        self.times.update_penalties(session.solves(), ids);
        self.strip.refresh(session.solves());
    }

    fn show_deleted_toast(&self, session_id: String, removed: Vec<RemovedSolve>) {
        let count = removed.len();
        let toast = adw::Toast::builder()
            .title(t(
                MessageKey::ToastSolvesDeleted,
                &[("count", Param::Number(count as f64))],
            ))
            .button_label(t0(MessageKey::CommonUndo))
            .build();
        let slot = self.slot.clone();
        toast.connect_button_clicked(move |toast| {
            toast.dismiss();
            with_app(&slot, |app| {
                app.restore_solves(&session_id, removed.clone());
            });
        });
        self.toast_overlay.add_toast(toast);
    }

    /// Restore a deleted batch to the session it came from, even if another
    /// session became active while the toast was visible. Restoring in reverse
    /// deletion order replays each recorded position exactly.
    pub(super) fn restore_solves(&self, session_id: &str, mut removed: Vec<RemovedSolve>) {
        if self
            .state
            .with_library(|library| library.find(session_id).is_none())
        {
            return; // the whole session was deleted while the toast was up
        }
        let session = self.state.session(session_id);
        removed.reverse();
        let restored = session.borrow_mut().restore_many(removed);
        if !restored.is_empty() && self.state.active_id() == session_id {
            self.refresh_solves();
        }
    }

    pub(super) fn delete_selected(&self) {
        if self.timer.borrow().state() == TimerState::Running {
            return;
        }
        let ids = self.times.selected_ids();
        if !ids.is_empty() {
            self.delete_solves_by_ids(&ids);
        }
    }

    pub(super) fn set_selected_penalty(&self, penalty: Option<crate::core::time::Penalty>) {
        if self.timer.borrow().state() == TimerState::Running {
            return;
        }
        let ids = self.times.selected_ids();
        if ids.is_empty() {
            return;
        }
        let changed = {
            let session = self.state.active_session();
            let mut session = session.borrow_mut();
            session.set_penalty_many(&ids, penalty)
        };
        if !changed.is_empty() {
            self.refresh_penalty_change(&changed);
        }
    }

    /// The selection when exactly one row is on it, else the newest solve: the
    /// dialog is one record wide, and the newest is the one being read.
    pub(super) fn edit_selected(&self) {
        if self.timer.borrow().state() == TimerState::Running {
            return;
        }
        let mut ids = self.times.selected_ids();
        if ids.len() != 1 {
            ids = self
                .state
                .active_session()
                .borrow()
                .solves()
                .last()
                .map(|solve| vec![solve.id])
                .unwrap_or_default();
        }
        if !ids.is_empty() {
            self.edit_solves_by_ids(&ids);
        }
    }

    pub(super) fn edit_solves(&self, solves: Vec<Solve>) {
        let Some(solve) = solves.first().cloned() else {
            return;
        };
        let session_id = self.state.active_id();
        let session = self.state.session(&session_id);
        let number = session
            .borrow()
            .index_of(solve.id)
            .map_or(0, |index| index + 1);
        solve_editor::open(&self.window, &solve, number, {
            let session = Rc::clone(&session);
            let slot = self.slot.clone();
            move |penalty, comment| {
                with_app(&slot, |app| {
                    // The dialog is modal-looking but a session can still be
                    // deleted through an accelerator while it is open; saving
                    // must not resurrect that session's file.
                    let edit = if app
                        .state
                        .with_library(|library| library.find(&session_id).is_some())
                    {
                        session
                            .borrow_mut()
                            .set_penalty_and_comment(solve.id, penalty, comment)
                    } else {
                        None
                    };
                    if edit.is_some_and(|edit| edit.penalty_changed)
                        && app.state.active_id() == session_id
                    {
                        app.refresh_penalty_change(&[solve.id]);
                    }
                });
            }
        });
    }
}
