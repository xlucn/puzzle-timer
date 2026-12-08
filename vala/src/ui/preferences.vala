// The preferences dialog.
//
// Every row writes the changed field straight back through `AppState`, which
// persists it, and then applies what the running window can apply. A language
// change cannot reach widgets that were built with `t()`, so it is saved and
// announced as taking effect on the next start.

using PuzzleTimer.Core;

namespace PuzzleTimer {

    /// A boolean the running window has to apply to a live object.
    public delegate void PreferenceToggle (bool enabled);
    /// The hold threshold, in milliseconds — the timer's own unit.
    public delegate void PreferenceHold (double milliseconds);
    public delegate void PreferenceScheme (ColorScheme scheme);
    /// A change whose only effect is redrawing something.
    public delegate void PreferenceStep ();

    public class PreferencesDialog : GLib.Object {
        public signal void closed ();

        private Adw.PreferencesDialog dialog;
        private Preferences preferences;
        private AppState state;
        private PreferenceToggle on_inspection;
        private PreferenceHold on_hold;
        private PreferenceScheme on_scheme;
        private PreferenceStep on_layout;
        private PreferenceStep on_scramble;
        private PreferenceToggle on_image;
        private Adw.EntryRow? pre_scramble_row = null;

        public PreferencesDialog (Gtk.Widget parent, Preferences preferences,
                                  AppState state,
                                  PreferenceToggle on_inspection,
                                  PreferenceHold on_hold,
                                  PreferenceScheme on_scheme,
                                  PreferenceStep on_layout,
                                  PreferenceStep on_scramble,
                                  PreferenceToggle on_image) {
            this.preferences = preferences;
            this.state = state;
            this.on_inspection = on_inspection;
            this.on_hold = on_hold;
            this.on_scheme = on_scheme;
            this.on_layout = on_layout;
            this.on_scramble = on_scramble;
            this.on_image = on_image;

            dialog = new Adw.PreferencesDialog () {
                title = t0 (MessageKey.PrefsTitle),
                // Three short pages: search would only add a field nobody
                // needs.
                search_enabled = false,
            };

            build_timer_page ();
            build_appearance_page ();
            build_scramble_page ();

            dialog.closed.connect (() => closed ());
            dialog.present (parent);
        }

        /// Write the object the dialog and the window share. Field validation
        /// happened on load or in the widget; this is the one write path.
        private void save () {
            state.apply_preferences (preferences);
        }

        private static Adw.PreferencesPage page (MessageKey title,
                                                  string icon) {
            var page = new Adw.PreferencesPage () {
                title = t0 (title),
                icon_name = icon,
            };
            return page;
        }

        private static Adw.SpinRow spin (MessageKey title, MessageKey? subtitle,
                                         double lower, double upper,
                                         double step, uint digits,
                                         double value) {
            var adjustment = new Gtk.Adjustment (
                value, lower, upper, step, step * 10.0, 0.0
            );
            var row = new Adw.SpinRow (adjustment, step, digits) {
                title = t0 (title),
            };
            if (subtitle != null) {
                row.subtitle = t0 ((!) subtitle);
            }
            return row;
        }

        private static Adw.SwitchRow toggle (MessageKey title, MessageKey? subtitle,
                                             bool active) {
            var row = new Adw.SwitchRow () {
                title = t0 (title),
                active = active,
            };
            if (subtitle != null) {
                row.subtitle = t0 ((!) subtitle);
            }
            return row;
        }

        private static uint language_index (Language language) {
            for (uint i = 0; i < LANGUAGES.length; i++) {
                if (LANGUAGES[i] == language) {
                    return i;
                }
            }
            return 0;
        }

        // ---- timer -------------------------------------------------------

        private void build_timer_page () {
            var timer_page = page (
                MessageKey.PrefsTimerTitle, "preferences-system-time-symbolic"
            );
            var group = new Adw.PreferencesGroup () {
                title = t0 (MessageKey.PrefsTimerGroup),
            };

            var inspection = toggle (
                MessageKey.PrefsInspection, MessageKey.PrefsInspectionSubtitle,
                preferences.inspection
            );
            inspection.notify["active"].connect (() => {
                preferences.inspection = inspection.active;
                save ();
                on_inspection (inspection.active);
            });

            var cues = toggle (
                MessageKey.PrefsCues, MessageKey.PrefsCuesSubtitle,
                preferences.inspection_sound
            );
            cues.notify["active"].connect (() => {
                preferences.inspection_sound = cues.active;
                save ();
            });

            // Stored in milliseconds — the timer's unit — but shown in
            // seconds: "0.30 s" is how csTimer's own "time of keeping space
            // down" reads, and what a cuber expects. The adjustment carries
            // the conversion so the step stays 0.05 s.
            var hold = spin (
                MessageKey.PrefsHold, MessageKey.PrefsHoldSubtitle,
                MIN_HOLD_THRESHOLD_MS / 1000.0,
                MAX_HOLD_THRESHOLD_MS / 1000.0,
                HOLD_THRESHOLD_STEP_MS / 1000.0, 2,
                preferences.hold_threshold_ms / 1000.0
            );
            hold.notify["value"].connect (() => {
                preferences.hold_threshold_ms =
                    Math.round (hold.value * 1000.0);
                save ();
                on_hold (preferences.hold_threshold_ms);
            });

            var mouse = toggle (
                MessageKey.PrefsMouse, MessageKey.PrefsMouseSubtitle,
                preferences.mouse_start
            );
            mouse.notify["active"].connect (() => {
                preferences.mouse_start = mouse.active;
                save ();
            });

            group.add (inspection);
            group.add (cues);
            group.add (hold);
            group.add (mouse);
            timer_page.add (group);
            dialog.add (timer_page);
        }

        // ---- appearance --------------------------------------------------

        private void build_appearance_page () {
            var appearance_page = page (
                MessageKey.PrefsAppearanceTitle,
                "preferences-desktop-appearance-symbolic"
            );

            // Language leads the page rather than getting one of its own:
            // language is the setting people look for first. The reminder is
            // a toast on *this* dialog — one behind it would be unseen.
            var language_group = new Adw.PreferencesGroup () {
                title = t0 (MessageKey.PrefsLanguageGroup),
                description = t0 (MessageKey.PrefsLanguageRestart),
            };
            var language_model = new Gtk.StringList (null);
            language_model.append (t0 (MessageKey.PrefsLanguageSystem));
            language_model.append (t0 (MessageKey.PrefsLanguageEnglish));
            language_model.append (t0 (MessageKey.PrefsLanguageChinese));
            var language = new Adw.ComboRow () {
                title = t0 (MessageKey.PrefsLanguageRow),
                model = language_model,
                selected = language_index (preferences.language),
            };
            language.notify["selected"].connect (() => {
                var index = language.selected;
                var next = index < LANGUAGES.length
                    ? LANGUAGES[index] : preferences.language;
                if (next == preferences.language) {
                    return;
                }
                preferences.language = next;
                save ();
                dialog.add_toast (
                    new Adw.Toast (t0 (MessageKey.PrefsLanguageRestart))
                );
            });
            language_group.add (language);
            appearance_page.add (language_group);

            var scheme_group = new Adw.PreferencesGroup () {
                title = t0 (MessageKey.PrefsSchemeGroup),
            };
            var scheme_model = new Gtk.StringList (null);
            scheme_model.append (t0 (MessageKey.PrefsThemeSystem));
            scheme_model.append (t0 (MessageKey.PrefsThemeLight));
            scheme_model.append (t0 (MessageKey.PrefsThemeDark));
            var scheme = new Adw.ComboRow () {
                title = t0 (MessageKey.PrefsTheme),
                model = scheme_model,
                selected = scheme_index (preferences.color_scheme),
            };
            scheme.notify["selected"].connect (() => {
                preferences.color_scheme = scheme_from_index (scheme.selected);
                save ();
                on_scheme (preferences.color_scheme);
            });
            scheme_group.add (scheme);
            appearance_page.add (scheme_group);

            var sizes_group = new Adw.PreferencesGroup () {
                title = t0 (MessageKey.PrefsSizesGroup),
                description = t0 (MessageKey.PrefsSizesDescription),
            };
            var timer_scale = spin (
                MessageKey.PrefsSizeTimer,
                MessageKey.PrefsSizeTimerSubtitle,
                MIN_SIZE_SCALE, MAX_SIZE_SCALE, SIZE_SCALE_STEP, 2,
                preferences.timer_scale
            );
            connect_scale (timer_scale, 0);
            var scramble_scale = spin (
                MessageKey.PrefsSizeScramble,
                MessageKey.PrefsSizeScrambleSubtitle,
                MIN_SIZE_SCALE, MAX_SIZE_SCALE, SIZE_SCALE_STEP, 2,
                preferences.scramble_scale
            );
            connect_scale (scramble_scale, 1);
            var diagram_scale = spin (
                MessageKey.PrefsSizeDiagram,
                MessageKey.PrefsSizeDiagramSubtitle,
                MIN_DIAGRAM_SCALE, MAX_SIZE_SCALE, SIZE_SCALE_STEP, 2,
                preferences.diagram_scale
            );
            connect_scale (diagram_scale, 2);
            sizes_group.add (timer_scale);
            sizes_group.add (scramble_scale);
            sizes_group.add (diagram_scale);
            appearance_page.add (sizes_group);
            dialog.add (appearance_page);
        }

        /// The three rows differ only in the field they write; a method
        /// parameter is copied per call, so the closure cannot see the next
        /// row's index.
        private void connect_scale (Adw.SpinRow row, int field) {
            row.notify["value"].connect (() => {
                switch (field) {
                case 0:
                    preferences.timer_scale = row.value;
                    break;
                case 1:
                    preferences.scramble_scale = row.value;
                    break;
                default:
                    preferences.diagram_scale = row.value;
                    break;
                }
                save ();
                on_layout ();
            });
        }

        private static uint scheme_index (ColorScheme scheme) {
            switch (scheme) {
            case ColorScheme.LIGHT:
                return 1;
            case ColorScheme.DARK:
                return 2;
            default:
                return 0;
            }
        }

        private static ColorScheme scheme_from_index (uint index) {
            switch (index) {
            case 1:
                return ColorScheme.LIGHT;
            case 2:
                return ColorScheme.DARK;
            default:
                return ColorScheme.SYSTEM;
            }
        }

        // ---- scramble ----------------------------------------------------

        /// Apply the pre-scramble. Kept on the dialog rather than in a local
        /// delegate: Vala does not ref a copied delegate, and this one is
        /// connected to two signals.
        private void commit_pre_scramble () {
            var row = pre_scramble_row;
            if (row == null) {
                return;
            }
            var text = row.text.strip ();
            // The row shows what was stored, not the stray spaces around it.
            row.text = text;
            if (preferences.pre_scramble == text) {
                return;
            }
            preferences.pre_scramble = text;
            save ();
            on_scramble ();
        }

        private void build_scramble_page () {
            var scramble_page = page (
                MessageKey.PrefsPageScramble, "image-x-generic-symbolic"
            );
            var pre_scramble_group = new Adw.PreferencesGroup () {
                title = t0 (MessageKey.PrefsPreScrambleGroup),
                description = t0 (MessageKey.PrefsPreScrambleDescription),
            };
            var pre_scramble = new Adw.EntryRow () {
                title = t0 (MessageKey.PrefsPreScrambleRow),
                text = preferences.pre_scramble,
                show_apply_button = true,
            };
            // Committed on Enter, on the apply button (the touch path) or
            // when the dialog closes — not per keystroke, which would
            // regenerate the scramble for every letter typed.
            pre_scramble_row = pre_scramble;
            pre_scramble.apply.connect (() => commit_pre_scramble ());
            dialog.closed.connect (() => commit_pre_scramble ());
            pre_scramble_group.add (pre_scramble);

            var image_group = new Adw.PreferencesGroup () {
                title = t0 (MessageKey.PrefsImageGroup),
                description = t0 (MessageKey.PrefsImageDescription),
            };
            var image = toggle (MessageKey.PrefsImageRow, null,
                                preferences.scramble_image);
            image.notify["active"].connect (() => {
                if (preferences.scramble_image != image.active) {
                    on_image (image.active);
                }
            });
            image_group.add (image);
            scramble_page.add (pre_scramble_group);
            scramble_page.add (image_group);
            dialog.add (scramble_page);
        }
    }
}
