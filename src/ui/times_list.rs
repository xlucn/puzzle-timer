//! The sidebar's solve list.
//!
//! `Gtk.ColumnView`, not `Gtk.ListBox` (invariant: a session can hold thousands
//! of solves, and ColumnView only builds the rows on screen).
//!
//! The model is a `Gtk.StringList` of solve *ids*, newest first; cells read
//! their precomputed text in `bind`, so rows key on stable identity and a
//! delete (and its undo) can never point at the wrong solve. Appending a solve
//! and editing penalties update only the rows they can affect; structural
//! changes (delete/restore/session switch) rebuild the id list in one
//! `splice()`. A session switch re-points the rows and rebuilds wholesale (ids
//! are only unique within one session).

use std::cell::RefCell;
use std::collections::{HashMap, VecDeque};
use std::rc::Rc;

use gtk4 as gtk;
use gtk4::gio::prelude::ListModelExt;
use gtk4::prelude::*;
use libadwaita as adw;

use crate::core::i18n::{MessageKey, Param, t, t0};
use crate::core::session::Solve;
use crate::core::stats::{StatKind, effective_times, mean_window, window_at_each, window_spec};
use crate::core::time::{format_average, format_solve};

/// One solve as the row paints it: everything the columns and the tooltips
/// need, computed once per change instead of once per bind.
struct Row {
    id: u64,
    number: String,
    time: String,
    ao5: String,
    ao12: String,
}

#[derive(Default)]
struct Rows {
    /// Newest first — the order of the model.
    entries: VecDeque<Row>,
    /// Solve id → chronological index, so a penalty edit does not scan every
    /// solve just to find the rows whose windows changed.
    positions: HashMap<u64, usize>,
}

fn average_text(value: f64) -> String {
    if value.is_nan() {
        "—".to_string()
    } else {
        format_average(value)
    }
}

/// The ao5/ao12 text for the solve at chronological `end`.
fn average_at(solves: &[Solve], end: usize, kind: StatKind) -> String {
    let spec = window_spec(kind);
    if end + 1 < spec.size {
        return "—".to_string();
    }
    let times = effective_times(&solves[end + 1 - spec.size..=end]);
    average_text(mean_window(&times, spec.trim_l, spec.trim_r))
}

impl Rows {
    fn rebuild(&mut self, solves: &[Solve]) {
        let times = effective_times(solves);
        let ao5 = window_at_each(&times, StatKind::Ao5);
        let ao12 = window_at_each(&times, StatKind::Ao12);
        self.entries = solves
            .iter()
            .enumerate()
            .rev()
            .map(|(index, solve)| Row {
                id: solve.id,
                number: (index + 1).to_string(),
                time: format_solve(solve.time_ms, solve.penalty),
                ao5: average_text(ao5[index]),
                ao12: average_text(ao12[index]),
            })
            .collect();
        self.positions = solves
            .iter()
            .enumerate()
            .map(|(index, solve)| (solve.id, index))
            .collect();
    }

    /// Add the newest solve, which sits at chronological `solves.len() - 1`.
    /// Only its own row exists anew; earlier rows and their averages are
    /// untouched by adding a solve after them.
    fn append(&mut self, solves: &[Solve]) {
        let Some((index, solve)) = solves.iter().enumerate().next_back() else {
            return;
        };
        self.entries.push_front(Row {
            id: solve.id,
            number: (index + 1).to_string(),
            time: format_solve(solve.time_ms, solve.penalty),
            ao5: average_at(solves, index, StatKind::Ao5),
            ao12: average_at(solves, index, StatKind::Ao12),
        });
        self.positions.insert(solve.id, index);
    }

    /// Recompute the rows whose time or averages can have changed when the
    /// penalties of `ids` changed. Returns the affected model positions
    /// (newest-first order), sorted ascending.
    fn update_penalties(&mut self, solves: &[Solve], ids: &[u64]) -> Vec<usize> {
        if ids.is_empty() || solves.is_empty() {
            return Vec::new();
        }
        // A penalty changes the solve's own row and every window ending at
        // the next `ao12_size - 1` solves (ao5 is shorter, so included).
        let reach = window_spec(StatKind::Ao12).size.saturating_sub(1);
        let last = solves.len() - 1;
        let mut affected = Vec::with_capacity(ids.len() * (reach + 1));
        for id in ids {
            let Some(&index) = self.positions.get(id) else {
                continue;
            };
            let end = (index + reach).min(last);
            affected.extend(index..=end);
        }
        if affected.is_empty() {
            return Vec::new();
        }
        affected.sort_unstable();
        affected.dedup();

        let mut model_positions = Vec::with_capacity(affected.len());
        for index in affected {
            let Some(solve) = solves.get(index) else {
                continue;
            };
            let model_position = last - index;
            let Some(row) = self.entries.get_mut(model_position) else {
                continue;
            };
            row.time = format_solve(solve.time_ms, solve.penalty);
            row.ao5 = average_at(solves, index, StatKind::Ao5);
            row.ao12 = average_at(solves, index, StatKind::Ao12);
            model_positions.push(model_position);
        }
        model_positions.sort_unstable();
        model_positions
    }

    fn at(&self, position: usize) -> Option<&Row> {
        self.entries.get(position)
    }
}

fn column(
    title: &str,
    rows: &Rc<RefCell<Rows>>,
    classes: &'static [&'static str],
    text: fn(&Row) -> &str,
) -> gtk::ColumnViewColumn {
    let factory = gtk::SignalListItemFactory::new();

    factory.connect_setup(move |_, object| {
        let Some(cell) = object.downcast_ref::<gtk::ColumnViewCell>() else {
            return;
        };
        cell.set_child(Some(
            &gtk::Label::builder()
                .xalign(0.0)
                .hexpand(true)
                .css_classes(classes)
                .build(),
        ));
    });

    let bind_rows = Rc::clone(rows);
    factory.connect_bind(move |_, object| {
        let Some(cell) = object.downcast_ref::<gtk::ColumnViewCell>() else {
            return;
        };
        let Some(label) = cell
            .child()
            .and_then(|child| child.downcast::<gtk::Label>().ok())
        else {
            return;
        };
        let position = cell.position();
        if position == gtk::INVALID_LIST_POSITION {
            return;
        }
        let rows = bind_rows.borrow();
        let Some(row) = rows.at(position as usize) else {
            return;
        };
        label.set_label(text(row));
    });

    factory.connect_teardown(move |_, object| {
        if let Some(cell) = object.downcast_ref::<gtk::ColumnViewCell>() {
            cell.set_child(gtk::Widget::NONE);
        }
    });

    let view_column = gtk::ColumnViewColumn::new(Some(title), Some(factory));
    view_column.set_resizable(false);
    view_column
}

pub struct TimesList {
    pub widget: adw::ToolbarView,
    /// Header controls, owned by the sidebar builder but packed here.
    model: gtk::StringList,
    selection: gtk::MultiSelection,
    rows: Rc<RefCell<Rows>>,
    action_bar: gtk::ActionBar,
    footer_row: gtk::Box,
    footer_info: gtk::Label,
    edit_button: gtk::Button,
    scroller: gtk::ScrolledWindow,
    empty: adw::StatusPage,
}

impl TimesList {
    pub fn new(
        session_control: &impl IsA<gtk::Widget>,
        new_control: &impl IsA<gtk::Widget>,
        manager_control: &impl IsA<gtk::Widget>,
        on_delete: impl Fn(Vec<u64>) + 'static,
        on_edit: impl Fn(Vec<u64>) + 'static,
    ) -> Rc<Self> {
        let rows: Rc<RefCell<Rows>> = Rc::default();
        let on_delete: Rc<dyn Fn(Vec<u64>)> = Rc::new(on_delete);
        let on_edit: Rc<dyn Fn(Vec<u64>)> = Rc::new(on_edit);

        let model = gtk::StringList::new(&[]);
        let selection = gtk::MultiSelection::new(Some(model.clone()));
        let view = gtk::ColumnView::new(Some(selection.clone()));
        view.set_show_row_separators(true);

        let number_column = column("#", &rows, &["caption", "dim-label", "numeric"], |row| {
            row.number.as_str()
        });
        let time_column = column("time", &rows, &["numeric"], |row| row.time.as_str());
        time_column.set_title(Some(&t0(MessageKey::ListTime)));
        let ao5_column = column("ao5", &rows, &["dim-label", "numeric"], |row| {
            row.ao5.as_str()
        });
        let ao12_column = column("ao12", &rows, &["dim-label", "numeric"], |row| {
            row.ao12.as_str()
        });
        for expand in [&time_column, &ao5_column, &ao12_column] {
            expand.set_expand(true);
        }
        view.append_column(&number_column);
        view.append_column(&time_column);
        view.append_column(&ao5_column);
        view.append_column(&ao12_column);

        let scroller = gtk::ScrolledWindow::builder()
            .child(&view)
            .hexpand(true)
            .vexpand(true)
            .hscrollbar_policy(gtk::PolicyType::Never)
            .build();

        let empty = adw::StatusPage::builder()
            .icon_name("view-list-symbolic")
            .title(t0(MessageKey::ListEmptyTitle))
            .description(t0(MessageKey::ListEmptyBody))
            .vexpand(true)
            .build();

        // Both live in the body and take turns being visible: a `Gtk.Stack`
        // would measure them together and make the empty page's height part of
        // the list's minimum.
        empty.set_visible(true);
        scroller.set_visible(false);
        let body = gtk::Box::new(gtk::Orientation::Vertical, 0);
        body.append(&scroller);
        body.append(&empty);

        // ---- selection footer: the actions available on the selected row ------
        // `Gtk.ActionBar`'s `revealed` collapses it to nothing, so the bar
        // costs list height only while a row is selected. Two buttons, not a
        // battery — grading lives in the one edit dialog behind Edit. Edit goes
        // insensitive over a multi-selection rather than hiding: one record,
        // one dialog, and the row must not shift under the pointer.
        let footer_info = gtk::Label::builder()
            .xalign(0.0)
            .hexpand(true)
            .css_classes(["dim-label"])
            // Context, not data: shrink it with an ellipsis rather than
            // squeeze the buttons when the sidebar is narrow.
            .ellipsize(gtk::pango::EllipsizeMode::End)
            .build();
        let edit_button = gtk::Button::builder()
            .tooltip_text(t0(MessageKey::ListEditTooltip))
            .build();
        edit_button.set_child(Some(
            &adw::ButtonContent::builder()
                .icon_name("document-edit-symbolic")
                .label(t0(MessageKey::ListEdit))
                .build(),
        ));
        let delete_button = gtk::Button::builder()
            // Icon-only: the trash is unambiguous, and the label's width is
            // what lets the info label show `#12 · 3.35+` in full.
            .icon_name("user-trash-symbolic")
            .tooltip_text(t0(MessageKey::ListDeleteTooltip))
            .build();

        let footer_row = gtk::Box::builder()
            .orientation(gtk::Orientation::Horizontal)
            .spacing(6)
            .hexpand(true)
            .build();
        footer_row.append(&footer_info);
        footer_row.append(&edit_button);
        footer_row.append(&delete_button);

        let action_bar = gtk::ActionBar::builder().revealed(false).build();
        action_bar.set_center_widget(Some(&footer_row));

        let header = adw::HeaderBar::builder().show_title(true).build();
        header.pack_start(new_control);
        header.set_title_widget(Some(session_control));
        header.pack_end(manager_control);

        // The `sidebar` class moves to this root: libadwaita's own pane rules
        // match descendants, so the header stays flat and the list keeps them.
        let widget = adw::ToolbarView::builder().css_classes(["sidebar"]).build();
        widget.add_top_bar(&header);
        widget.add_bottom_bar(&action_bar);
        widget.set_content(Some(&body));

        let list = Rc::new(Self {
            widget,
            model,
            selection,
            rows,
            action_bar,
            footer_row,
            footer_info,
            edit_button: edit_button.clone(),
            scroller,
            empty,
        });

        // ---- selection → footer ----------------------------------------------
        {
            let list = Rc::clone(&list);
            let selection = list.selection.clone();
            selection.connect_selection_changed(move |_, _, _| list.sync_footer());
        }

        // ---- footer buttons ---------------------------------------------------
        {
            let list = Rc::clone(&list);
            let on_delete = Rc::clone(&on_delete);
            delete_button.connect_clicked(move |_| {
                let ids = list.selected_ids();
                if !ids.is_empty() {
                    on_delete(ids);
                }
            });
        }
        {
            let list = Rc::clone(&list);
            let on_edit = Rc::clone(&on_edit);
            edit_button.connect_clicked(move |_| {
                let ids = list.selected_ids();
                if ids.len() == 1 {
                    on_edit(ids);
                }
            });
        }
        // A double-click (or Enter) on a row edits that solve — the same
        // dialog as the footer's Edit button.
        {
            let list = Rc::clone(&list);
            let on_edit = Rc::clone(&on_edit);
            view.connect_activate(move |_, position| {
                let ids: Vec<u64> = list
                    .rows
                    .borrow()
                    .at(position as usize)
                    .map(|row| vec![row.id])
                    .unwrap_or_default();
                if ids.len() == 1 {
                    on_edit(ids);
                }
            });
        }

        list
    }

    /// Replace the rows with `solves` (oldest first).
    pub fn rebuild(&self, solves: &[Solve]) {
        self.rows.borrow_mut().rebuild(solves);

        let ids: Vec<String> = self
            .rows
            .borrow()
            .entries
            .iter()
            .map(|row| row.id.to_string())
            .collect();
        let refs: Vec<&str> = ids.iter().map(String::as_str).collect();
        self.model.splice(0, self.model.n_items(), &refs);

        let has_rows = !refs.is_empty();
        self.scroller.set_visible(has_rows);
        self.empty.set_visible(!has_rows);
        self.sync_footer();
    }

    /// Add the solve just appended to `solves` without rebuilding the list.
    pub fn append(&self, solves: &[Solve]) {
        let Some(solve) = solves.last() else {
            return;
        };
        self.rows.borrow_mut().append(solves);
        let id = solve.id.to_string();
        self.model.splice(0, 0, &[id.as_str()]);
        // Prepending to the model keeps the old first row in view; the latest
        // solve belongs at the top.
        self.scroller.vadjustment().set_value(0.0);
        if !self.scroller.is_visible() {
            self.scroller.set_visible(true);
            self.empty.set_visible(false);
        }
        self.sync_footer();
    }

    /// Apply changed penalties to `solves`, refreshing only the rows whose
    /// time or averages depend on the affected solves.
    pub fn update_penalties(&self, solves: &[Solve], ids: &[u64]) {
        let positions = self.rows.borrow_mut().update_penalties(solves, ids);
        let mut positions = positions.into_iter().peekable();
        while let Some(start) = positions.next() {
            let mut end = start;
            while positions.peek() == Some(&(end + 1)) {
                end += 1;
                positions.next();
            }
            let count = (end - start + 1) as u32;
            self.model.items_changed(start as u32, count, count);
        }
        self.sync_footer();
    }

    /// The ids behind the selected rows, oldest first, so the caller can
    /// fetch and delete them in one undoable batch.
    pub fn selected_ids(&self) -> Vec<u64> {
        let selected = self.selection.selection();
        let rows = self.rows.borrow();
        // Rows are newest first; walk them backwards for oldest-first order.
        rows.entries
            .iter()
            .enumerate()
            .rev()
            .filter(|(position, _)| selected.contains(*position as u32))
            .map(|(_, row)| row.id)
            .collect()
    }

    /// Reflect the current selection in the footer toolbar.
    fn sync_footer(&self) {
        let selected = self.selection.selection();
        let rows = self.rows.borrow();
        let selected_rows: Vec<&Row> = rows
            .entries
            .iter()
            .enumerate()
            .rev()
            .filter(|(position, _)| selected.contains(*position as u32))
            .map(|(_, row)| row)
            .collect();
        let count = selected_rows.len();
        let has_selection = count > 0;
        self.action_bar.set_revealed(has_selection);
        // While collapsed the bar's buttons must not take keyboard focus.
        self.footer_row.set_sensitive(has_selection);
        // One edit dialog, one record; a child's sensitivity only ever
        // restricts its parents', so set it after the row's flag.
        self.edit_button.set_sensitive(count == 1);
        if !has_selection {
            return;
        }
        let text = if let [row] = selected_rows.as_slice() {
            format!("#{}  ·  {}", row.number, row.time)
        } else {
            t(
                MessageKey::ListSelected,
                &[("count", Param::Number(count as f64))],
            )
        };
        self.footer_info.set_label(&text);
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::core::time::Penalty;

    fn solve(id: u64, time_ms: f64, penalty: Option<Penalty>) -> Solve {
        Solve {
            id,
            time_ms,
            scramble: "R U".into(),
            scramble_type: "333".into(),
            created_at_ms: 1_700_000_000_000.0 + id as f64,
            penalty,
            comment: None,
        }
    }

    #[test]
    fn incremental_append_and_penalty_match_a_full_rebuild() {
        let mut solves: Vec<Solve> = (1..=20)
            .map(|id| solve(id, 9_000.0 + id as f64 * 137.0, None))
            .collect();
        let mut rows = Rows::default();
        rows.rebuild(&solves[..12]);

        for id in 13..=20 {
            rows.append(&solves[..id as usize]);
        }
        let mut expected = Rows::default();
        expected.rebuild(&solves);
        let actual: Vec<_> = rows
            .entries
            .iter()
            .map(|r| (&r.id, &r.number, &r.time, &r.ao5, &r.ao12))
            .collect();
        let wanted: Vec<_> = expected
            .entries
            .iter()
            .map(|r| (&r.id, &r.number, &r.time, &r.ao5, &r.ao12))
            .collect();
        assert_eq!(actual, wanted);

        let first = solves[4].id;
        let last = solves[14].id;
        solves[4].penalty = Some(Penalty::Plus2);
        solves[14].penalty = Some(Penalty::Dnf);
        let touched = rows.update_penalties(&solves, &[first, last]);
        expected.rebuild(&solves);
        let actual: Vec<_> = rows
            .entries
            .iter()
            .map(|r| (&r.id, &r.number, &r.time, &r.ao5, &r.ao12))
            .collect();
        let wanted: Vec<_> = expected
            .entries
            .iter()
            .map(|r| (&r.id, &r.number, &r.time, &r.ao5, &r.ao12))
            .collect();
        assert_eq!(actual, wanted);
        assert!(touched.contains(&(solves.len() - 1 - 4)));
        assert!(touched.contains(&(solves.len() - 1 - 10)));
    }
}
