//! The preferences dialog.
//!
//! Every row writes the changed field straight back through `AppState`, which
//! validates and persists it, and then applies what the running window can
//! apply. A language change cannot reach widgets that were built with `t()`,
//! so it is saved and announced as taking effect on the next start.

use std::cell::{Cell, RefCell};
use std::rc::Rc;

use gtk4 as gtk;
use gtk4::prelude::*;
use libadwaita as adw;
use libadwaita::prelude::*;

use crate::core::i18n::{LANGUAGES, Language, MessageKey, t0};
use crate::core::preferences::{
    ColorScheme, DEFAULT_HOLD_THRESHOLD_MS, HOLD_THRESHOLD_STEP_MS, MAX_HOLD_THRESHOLD_MS,
    MAX_PRE_SCRAMBLE_LENGTH, MAX_SIZE_SCALE, MIN_DIAGRAM_SCALE, MIN_HOLD_THRESHOLD_MS,
    MIN_SIZE_SCALE, SIZE_SCALE_STEP,
};
use crate::platform::stackmat::input_sources;

use super::App;

fn page(title: MessageKey, icon: &str) -> adw::PreferencesPage {
    adw::PreferencesPage::builder()
        .title(t0(title))
        .icon_name(icon)
        .build()
}

fn spin(
    title: MessageKey,
    subtitle: Option<MessageKey>,
    lower: f64,
    upper: f64,
    step: f64,
    digits: u32,
    value: f64,
) -> adw::SpinRow {
    let adjustment = gtk::Adjustment::new(value, lower, upper, step, step * 10.0, 0.0);
    let row = adw::SpinRow::new(Some(&adjustment), step, digits);
    row.set_title(&t0(title));
    if let Some(subtitle) = subtitle {
        row.set_subtitle(&t0(subtitle));
    }
    row
}

fn scheme_index(scheme: ColorScheme) -> u32 {
    match scheme {
        ColorScheme::System => 0,
        ColorScheme::Light => 1,
        ColorScheme::Dark => 2,
    }
}

fn scheme_from_index(index: u32) -> ColorScheme {
    match index {
        1 => ColorScheme::Light,
        2 => ColorScheme::Dark,
        _ => ColorScheme::System,
    }
}

fn language_index(language: Language) -> u32 {
    LANGUAGES
        .iter()
        .position(|each| *each == language)
        .unwrap_or(0) as u32
}

pub fn open(parent: &impl IsA<gtk::Widget>, app: &App) {
    let prefs = app.preferences.borrow().clone();
    let dialog = adw::PreferencesDialog::builder()
        .title(t0(MessageKey::PrefsTitle))
        // Three short pages: search would only add a field nobody needs.
        .search_enabled(false)
        .build();

    // ---- timer -------------------------------------------------------------
    let timer_page = page(
        MessageKey::PrefsTimerTitle,
        "preferences-system-time-symbolic",
    );
    let timer_group = adw::PreferencesGroup::builder()
        .title(t0(MessageKey::PrefsTimerGroup))
        .build();

    let inspection = adw::SwitchRow::builder()
        .title(t0(MessageKey::PrefsInspection))
        .subtitle(t0(MessageKey::PrefsInspectionSubtitle))
        .active(prefs.inspection)
        .build();
    {
        let app = app.slot.clone();
        inspection.connect_active_notify(move |row| {
            if let Some(app) = app.borrow().clone() {
                {
                    let mut prefs = app.preferences.borrow_mut();
                    prefs.inspection = row.is_active();
                }
                let prefs = app.preferences.borrow().clone();
                app.state.set_preferences(prefs.clone());
                app.set_inspection(prefs.inspection);
            }
        });
    }

    let cues = adw::SwitchRow::builder()
        .title(t0(MessageKey::PrefsCues))
        .subtitle(t0(MessageKey::PrefsCuesSubtitle))
        .active(prefs.inspection_sound)
        .build();
    {
        let app = app.slot.clone();
        cues.connect_active_notify(move |row| {
            if let Some(app) = app.borrow().clone() {
                {
                    let mut prefs = app.preferences.borrow_mut();
                    prefs.inspection_sound = row.is_active();
                }
                let prefs = app.preferences.borrow().clone();
                app.state.set_preferences(prefs);
            }
        });
    }

    // Stored in milliseconds — the timer's unit — but shown in seconds. The
    // adjustment carries the conversion so the step stays 0.05 s.
    let hold = spin(
        MessageKey::PrefsHold,
        Some(MessageKey::PrefsHoldSubtitle),
        MIN_HOLD_THRESHOLD_MS / 1000.0,
        MAX_HOLD_THRESHOLD_MS / 1000.0,
        HOLD_THRESHOLD_STEP_MS / 1000.0,
        2,
        prefs.hold_threshold_ms / 1000.0,
    );
    let hold_reset = gtk::Button::builder()
        .icon_name("edit-undo-symbolic")
        .tooltip_text(t0(MessageKey::PrefsHoldResetTooltip))
        .valign(gtk::Align::Center)
        .css_classes(["flat"])
        .build();
    hold_reset.update_property(&[gtk::accessible::Property::Label(&t0(
        MessageKey::PrefsHoldReset,
    ))]);
    hold_reset.set_sensitive(((prefs.hold_threshold_ms - DEFAULT_HOLD_THRESHOLD_MS).abs()) >= 0.5);
    hold.add_suffix(&hold_reset);
    {
        let app = app.slot.clone();
        let reset = hold_reset.downgrade();
        hold.connect_value_notify(move |row| {
            if let Some(reset) = reset.upgrade() {
                reset.set_sensitive(
                    ((row.value() * 1000.0).round() - DEFAULT_HOLD_THRESHOLD_MS).abs() >= 0.5,
                );
            }
            if let Some(app) = app.borrow().clone() {
                {
                    let mut prefs = app.preferences.borrow_mut();
                    prefs.hold_threshold_ms = (row.value() * 1000.0).round();
                }
                let prefs = app.preferences.borrow().clone();
                app.state.set_preferences(prefs.clone());
                app.timer
                    .borrow_mut()
                    .set_hold_threshold(prefs.hold_threshold_ms);
            }
        });
    }
    {
        let hold = hold.downgrade();
        hold_reset.connect_clicked(move |_| {
            if let Some(hold) = hold.upgrade() {
                hold.set_value(DEFAULT_HOLD_THRESHOLD_MS / 1000.0);
            }
        });
    }

    let mouse = adw::SwitchRow::builder()
        .title(t0(MessageKey::PrefsMouse))
        .subtitle(t0(MessageKey::PrefsMouseSubtitle))
        .active(prefs.mouse_start)
        .build();
    {
        let app = app.slot.clone();
        mouse.connect_active_notify(move |row| {
            if let Some(app) = app.borrow().clone() {
                {
                    let mut prefs = app.preferences.borrow_mut();
                    prefs.mouse_start = row.is_active();
                }
                let prefs = app.preferences.borrow().clone();
                app.state.set_preferences(prefs);
            }
        });
    }

    timer_group.add(&inspection);
    timer_group.add(&cues);
    timer_group.add(&hold);
    timer_group.add(&mouse);
    timer_page.add(&timer_group);

    // ---- external timer ----------------------------------------------------
    let stackmat_group = adw::PreferencesGroup::builder()
        .title(t0(MessageKey::PrefsStackmatGroup))
        .description(t0(MessageKey::PrefsStackmatDescription))
        .build();
    let stackmat = adw::SwitchRow::builder()
        .title(t0(MessageKey::PrefsStackmat))
        .subtitle(t0(MessageKey::PrefsStackmatSubtitle))
        .active(prefs.stackmat_input)
        .build();

    // Start with the default and the saved device so the dialog opens without
    // waiting for `pactl`; the full source list is filled in off the main
    // thread below.
    let source_names = Rc::new(RefCell::new(vec![String::new()]));
    let source_labels = Rc::new(RefCell::new(vec![t0(
        MessageKey::PrefsStackmatDeviceDefault,
    )]));
    if !prefs.stackmat_device.is_empty() {
        source_names
            .borrow_mut()
            .push(prefs.stackmat_device.clone());
        source_labels
            .borrow_mut()
            .push(prefs.stackmat_device.clone());
    }
    let selected_source = source_names
        .borrow()
        .iter()
        .position(|name| name == &prefs.stackmat_device)
        .unwrap_or(0) as u32;
    let labels: Vec<String> = source_labels.borrow().clone();
    let label_refs: Vec<&str> = labels.iter().map(String::as_str).collect();
    let source_model = gtk::StringList::new(&label_refs);
    // AdwComboRow's default factory caps labels at 20 characters, truncating
    // long input-source names even when the row has room for them. A custom
    // ellipsizing label uses all the room the row can spare and only shortens
    // the text when the dialog is too narrow.
    let source_factory = gtk::SignalListItemFactory::new();
    source_factory.connect_setup(|_, item| {
        let Some(item) = item.downcast_ref::<gtk::ListItem>() else {
            return;
        };
        let label = gtk::Label::builder()
            .xalign(0.0)
            .ellipsize(gtk::pango::EllipsizeMode::End)
            .build();
        item.set_child(Some(&label));
    });
    source_factory.connect_bind(|_, item| {
        let Some(item) = item.downcast_ref::<gtk::ListItem>() else {
            return;
        };
        let Some(label) = item.child().and_downcast::<gtk::Label>() else {
            return;
        };
        let Some(source) = item.item().and_downcast::<gtk::StringObject>() else {
            return;
        };
        label.set_label(&source.string());
    });
    source_factory.connect_teardown(|_, item| {
        if let Some(item) = item.downcast_ref::<gtk::ListItem>() {
            item.set_child(gtk::Widget::NONE);
        }
    });
    let stackmat_device = adw::ComboRow::builder()
        .title(t0(MessageKey::PrefsStackmatDevice))
        .subtitle(t0(MessageKey::PrefsStackmatDeviceSubtitle))
        .sensitive(prefs.stackmat_input)
        .build();
    stackmat_device.set_factory(Some(&source_factory));
    stackmat_device.set_model(Some(&source_model));
    stackmat_device.set_selected(selected_source);
    {
        let app = app.slot.clone();
        let stackmat_device = stackmat_device.clone();
        stackmat.connect_active_notify(move |row| {
            let active = row.is_active();
            stackmat_device.set_sensitive(active);
            if let Some(app) = app.borrow().clone() {
                if app.preferences.borrow().stackmat_input != active {
                    app.preferences.borrow_mut().stackmat_input = active;
                    let prefs = app.preferences.borrow().clone();
                    app.state.set_preferences(prefs);
                    app.restart_timer_input();
                }
            }
        });
    }
    let updating_sources = Rc::new(Cell::new(false));
    {
        let app = app.slot.clone();
        let source_names = Rc::clone(&source_names);
        let updating_sources = Rc::clone(&updating_sources);
        stackmat_device.connect_selected_notify(move |row| {
            if updating_sources.get() {
                return;
            }
            let Some(name) = source_names.borrow().get(row.selected() as usize).cloned() else {
                return;
            };
            if let Some(app) = app.borrow().clone() {
                if app.preferences.borrow().stackmat_device != name {
                    app.preferences.borrow_mut().stackmat_device = name;
                    let prefs = app.preferences.borrow().clone();
                    app.state.set_preferences(prefs.clone());
                    if prefs.stackmat_input {
                        app.restart_timer_input();
                    }
                }
            }
        });
    }
    {
        let (sender, receiver) = async_channel::bounded(1);
        if let Err(error) = std::thread::Builder::new()
            .name("audio-sources".into())
            .spawn(move || {
                let _ = sender.send_blocking(input_sources());
            })
        {
            eprintln!("[stackmat] could not list audio sources: {error}");
        } else {
            let row = stackmat_device.downgrade();
            let model = source_model.clone();
            let source_names = Rc::clone(&source_names);
            let source_labels = Rc::clone(&source_labels);
            let updating_sources = Rc::clone(&updating_sources);
            glib::spawn_future_local(async move {
                let Ok(available) = receiver.recv().await else {
                    return;
                };
                let Some(row) = row.upgrade() else {
                    return;
                };
                let current = row.selected() as usize;
                let current_name = source_names
                    .borrow()
                    .get(current)
                    .cloned()
                    .unwrap_or_default();
                let mut new_names = vec![String::new()];
                let mut new_labels = vec![t0(MessageKey::PrefsStackmatDeviceDefault)];
                for source in available {
                    if new_names.iter().any(|name| name == &source.name) {
                        continue;
                    }
                    new_names.push(source.name);
                    new_labels.push(source.description);
                }
                if !current_name.is_empty() && !new_names.contains(&current_name) {
                    new_names.push(current_name.clone());
                    new_labels.push(current_name.clone());
                }
                let selected = new_names
                    .iter()
                    .position(|name| name == &current_name)
                    .unwrap_or(0) as u32;
                updating_sources.set(true);
                let labels: Vec<&str> = new_labels.iter().map(String::as_str).collect();
                model.splice(0, model.n_items(), &labels);
                row.set_selected(selected);
                updating_sources.set(false);
                *source_names.borrow_mut() = new_names;
                *source_labels.borrow_mut() = new_labels;
            });
        }
    }
    stackmat_group.add(&stackmat);
    stackmat_group.add(&stackmat_device);
    timer_page.add(&stackmat_group);
    dialog.add(&timer_page);

    // ---- appearance --------------------------------------------------------
    let appearance_page = page(
        MessageKey::PrefsAppearanceTitle,
        "preferences-desktop-appearance-symbolic",
    );

    // ---- language ----------------------------------------------------------
    // It leads the page rather than getting one of its own: language is the
    // setting people look for first. The reminder is a toast on *this* dialog
    // — a toast behind it would be unseen.
    let language_group = adw::PreferencesGroup::builder()
        .title(t0(MessageKey::PrefsLanguageGroup))
        .description(t0(MessageKey::PrefsLanguageRestart))
        .build();
    let language = adw::ComboRow::builder()
        .title(t0(MessageKey::PrefsLanguageRow))
        .model(&gtk::StringList::new(&[
            &t0(MessageKey::PrefsLanguageSystem),
            &t0(MessageKey::PrefsLanguageEnglish),
            &t0(MessageKey::PrefsLanguageChinese),
        ]))
        .selected(language_index(prefs.language))
        .build();
    {
        let app = app.slot.clone();
        let dialog = dialog.downgrade();
        language.connect_selected_notify(move |row| {
            if let Some(app) = app.borrow().clone() {
                let language = LANGUAGES
                    .get(row.selected() as usize)
                    .copied()
                    .unwrap_or(Language::System);
                let unchanged = app.preferences.borrow().language == language;
                if unchanged {
                    return;
                }
                app.preferences.borrow_mut().language = language;
                let prefs = app.preferences.borrow().clone();
                app.state.set_preferences(prefs);
                if let Some(dialog) = dialog.upgrade() {
                    dialog.add_toast(adw::Toast::new(&t0(MessageKey::PrefsLanguageRestart)));
                }
            }
        });
    }
    language_group.add(&language);
    appearance_page.add(&language_group);

    let scheme_group = adw::PreferencesGroup::builder()
        .title(t0(MessageKey::PrefsSchemeGroup))
        .build();
    let scheme = adw::ComboRow::builder()
        .title(t0(MessageKey::PrefsTheme))
        .model(&gtk::StringList::new(&[
            &t0(MessageKey::PrefsThemeSystem),
            &t0(MessageKey::PrefsThemeLight),
            &t0(MessageKey::PrefsThemeDark),
        ]))
        .selected(scheme_index(prefs.color_scheme))
        .build();
    {
        let app = app.slot.clone();
        scheme.connect_selected_notify(move |row| {
            if let Some(app) = app.borrow().clone() {
                {
                    let mut prefs = app.preferences.borrow_mut();
                    prefs.color_scheme = scheme_from_index(row.selected());
                }
                let prefs = app.preferences.borrow().clone();
                app.state.set_preferences(prefs.clone());
                super::apply_color_scheme(prefs.color_scheme);
            }
        });
    }
    scheme_group.add(&scheme);
    appearance_page.add(&scheme_group);

    let sizes_group = adw::PreferencesGroup::builder()
        .title(t0(MessageKey::PrefsSizesGroup))
        .description(t0(MessageKey::PrefsSizesDescription))
        .build();
    let timer_scale = spin(
        MessageKey::PrefsSizeTimer,
        Some(MessageKey::PrefsSizeTimerSubtitle),
        MIN_SIZE_SCALE,
        MAX_SIZE_SCALE,
        SIZE_SCALE_STEP,
        2,
        prefs.timer_scale,
    );
    let scramble_scale = spin(
        MessageKey::PrefsSizeScramble,
        Some(MessageKey::PrefsSizeScrambleSubtitle),
        MIN_SIZE_SCALE,
        MAX_SIZE_SCALE,
        SIZE_SCALE_STEP,
        2,
        prefs.scramble_scale,
    );
    let diagram_scale = spin(
        MessageKey::PrefsSizeDiagram,
        Some(MessageKey::PrefsSizeDiagramSubtitle),
        MIN_DIAGRAM_SCALE,
        MAX_SIZE_SCALE,
        SIZE_SCALE_STEP,
        2,
        prefs.diagram_scale,
    );
    for (row, field) in [
        (&timer_scale, 0u8),
        (&scramble_scale, 1),
        (&diagram_scale, 2),
    ] {
        let app = app.slot.clone();
        row.connect_value_notify(move |row| {
            if let Some(app) = app.borrow().clone() {
                {
                    let mut prefs = app.preferences.borrow_mut();
                    let value = row.value();
                    match field {
                        0 => prefs.timer_scale = value,
                        1 => prefs.scramble_scale = value,
                        _ => prefs.diagram_scale = value,
                    }
                }
                let prefs = app.preferences.borrow().clone();
                app.state.set_preferences(prefs);
                app.layout_now();
            }
        });
    }
    sizes_group.add(&timer_scale);
    sizes_group.add(&scramble_scale);
    sizes_group.add(&diagram_scale);
    appearance_page.add(&sizes_group);
    dialog.add(&appearance_page);

    // ---- scramble ----------------------------------------------------------
    let scramble_page = page(MessageKey::PrefsPageScramble, "image-x-generic-symbolic");
    let pre_scramble_group = adw::PreferencesGroup::builder()
        .title(t0(MessageKey::PrefsPreScrambleGroup))
        .description(t0(MessageKey::PrefsPreScrambleDescription))
        .build();
    let pre_scramble = adw::EntryRow::builder()
        .title(t0(MessageKey::PrefsPreScrambleRow))
        .text(prefs.pre_scramble.clone())
        .show_apply_button(true)
        .build();
    pre_scramble.set_max_length(MAX_PRE_SCRAMBLE_LENGTH as i32);
    // Committed on Enter, on the apply button (the touch path) or when the
    // dialog closes — not per keystroke, which would regenerate the scramble
    // for every letter typed.
    let commit_pre_scramble: Rc<dyn Fn()> = {
        let slot = app.slot.clone();
        let pre_scramble = pre_scramble.downgrade();
        Rc::new(move || {
            let Some(app) = slot.borrow().clone() else {
                return;
            };
            let Some(pre_scramble) = pre_scramble.upgrade() else {
                return;
            };
            let text = pre_scramble.text().trim().to_string();
            // The row shows what was stored, not the stray spaces around it.
            pre_scramble.set_text(&text);
            if app.preferences.borrow().pre_scramble == text {
                return;
            }
            app.preferences.borrow_mut().pre_scramble = text;
            let prefs = app.preferences.borrow().clone();
            app.state.set_preferences(prefs);
            app.refresh_scramble();
        })
    };
    {
        let commit = Rc::clone(&commit_pre_scramble);
        pre_scramble.connect_apply(move |_| commit());
    }
    {
        let commit = Rc::clone(&commit_pre_scramble);
        pre_scramble.connect_entry_activated(move |_| commit());
    }
    {
        let commit = Rc::clone(&commit_pre_scramble);
        dialog.connect_closed(move |_| commit());
    }
    pre_scramble_group.add(&pre_scramble);

    let image_group = adw::PreferencesGroup::builder()
        .title(t0(MessageKey::PrefsImageGroup))
        .description(t0(MessageKey::PrefsImageDescription))
        .build();
    let image = adw::SwitchRow::builder()
        .title(t0(MessageKey::PrefsImageRow))
        .active(prefs.scramble_image)
        .build();
    {
        let app = app.slot.clone();
        image.connect_active_notify(move |row| {
            if let Some(app) = app.borrow().clone() {
                if app.preferences.borrow().scramble_image != row.is_active() {
                    app.set_scramble_image(row.is_active());
                }
            }
        });
    }
    image_group.add(&image);
    scramble_page.add(&pre_scramble_group);
    scramble_page.add(&image_group);
    dialog.add(&scramble_page);

    dialog.present(Some(parent));
}
