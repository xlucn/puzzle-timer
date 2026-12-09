// The comparison app's window.
//
// This is the V4 shell: the same header, split view, timer, scramble panel and
// diagram as the Rust app, with the continuous layout curve applied from the
// surface's layout signal and the after-paint pass. The solve list, type
// picker and dialogs are V5 in PLAN.md; the controls that need them are left
// out or inert rather than half-wired.
//
// The flow methods are grouped the way the Rust `ui/` modules are: timer,
// scramble, session, layout, notices. Vala has no partial classes, so they all
// live here, but each block only touches its own widgets.

using PuzzleTimer.Core;
using PuzzleTimer.Platform;

namespace PuzzleTimer {

    /// ~60 fps is plenty for a centisecond readout, and costs almost nothing.
    private const uint TICK_MS = 16;

    /// Identity the core timer uses for the start key.
    private const string START_KEY = "space";

    /// Keys carrying these modifiers are left alone entirely, so application
    /// accelerators (Ctrl+Q, …) keep working.
    private static Gdk.ModifierType command_mask () {
        return Gdk.ModifierType.CONTROL_MASK
            | Gdk.ModifierType.ALT_MASK
            | Gdk.ModifierType.SUPER_MASK;
    }

    /// Map a GDK key to the key identity the core expects.
    private static string? key_id (uint keyval) {
        if (keyval == Gdk.Key.Shift_L || keyval == Gdk.Key.Shift_R
            || keyval == Gdk.Key.Control_L || keyval == Gdk.Key.Control_R
            || keyval == Gdk.Key.Alt_L || keyval == Gdk.Key.Alt_R
            || keyval == Gdk.Key.Super_L || keyval == Gdk.Key.Super_R
            || keyval == Gdk.Key.Meta_L || keyval == Gdk.Key.Meta_R
            || keyval == Gdk.Key.Hyper_L || keyval == Gdk.Key.Hyper_R
            || keyval == Gdk.Key.Caps_Lock
            || keyval == Gdk.Key.ISO_Level3_Shift
            || keyval == Gdk.Key.Mode_switch) {
            return null;
        }
        if (keyval == Gdk.Key.Escape) {
            return "escape";
        }
        if (keyval == Gdk.Key.space) {
            return START_KEY;
        }
        return keyval.to_string ();
    }

    /// Milliseconds on a monotonic clock — immune to wall-clock jumps.
    private static double now_ms () {
        return (double) GLib.get_monotonic_time () / 1000.0;
    }

    /// Milliseconds since the epoch — a solve's wall-clock stamp.
    private static double wall_now_ms () {
        return (double) GLib.get_real_time () / 1000.0;
    }

    private static void apply_color_scheme (ColorScheme scheme) {
        var manager = Adw.StyleManager.get_default ();
        switch (scheme) {
        case ColorScheme.DARK:
            manager.set_color_scheme (Adw.ColorScheme.FORCE_DARK);
            break;
        case ColorScheme.LIGHT:
            manager.set_color_scheme (Adw.ColorScheme.FORCE_LIGHT);
            break;
        default:
            manager.set_color_scheme (Adw.ColorScheme.DEFAULT);
            break;
        }
    }

    /// The fullscreen menu item reads as an action, not a state: it names what
    /// pressing it does.
    private static string fullscreen_menu_label (Gtk.Window window) {
        return window.is_fullscreen ()
            ? t0 (MessageKey.MenuExitFullscreen)
            : t0 (MessageKey.MenuFullscreen);
    }

    /// A touch screen or a pen always drives the timer; the mouse and a
    /// touchpad's buttons follow the `mouseStart` preference.
    private static bool is_touch (Gtk.GestureClick gesture) {
        var device = gesture.get_current_event_device ();
        if (device == null) {
            return false;
        }
        var source = device.get_source ();
        return source == Gdk.InputSource.TOUCHSCREEN
            || source == Gdk.InputSource.PEN;
    }

    public class Window : Adw.ApplicationWindow {
        private AppState state;
        private Preferences preferences;

        private Core.Timer timer;
        private TimerView timer_view;
        private StatsStrip strip;
        private SessionMenu sidebar;
        private TimesList times;
        private SessionManager? manager = null;
        private PreferencesDialog? preferences_dialog = null;
        private StatisticsDialog? statistics_dialog = null;
        private DataFlow data_flow;
        private ScramblePanel panel;

        private Adw.OverlaySplitView split;
        private Gtk.ToggleButton sidebar_toggle;
        private GLib.SimpleAction sidebar_action;
        private Adw.HeaderBar header;
        private Gtk.Box selector_bar;
        private Adw.ToolbarView toolbar;
        private Gtk.Overlay start_area;
        private Gtk.Box start_target;
        private Gtk.Button cancel_inspection;
        private Gtk.Box main_content;
        private Gtk.Grid lower_area;
        private Gtk.Box diagram_dock;
        private Adw.WindowTitle type_title;
        private Adw.SplitButton type_control;
        private ScrambleOptions options;
        private Gtk.ToggleButton image_toggle;
        private Gtk.Button refresh_button;
        private Gtk.Button copy_button;
        private Adw.ToastOverlay toast_overlay;

        private ScrambleFeed feed;
        private ScrambleWorker worker;
        /// The scrambles whose diagram we have, keyed by the scramble text.
        private GLib.HashTable<string, string> images;
        private string scramble_type;
        private uint current_length;
        private bool fast_scramble = false;
        private bool selectors_in_row = false;
        private DiagramPlacement placed_diagram;
        private bool has_placed_diagram = false;
        /// The width band the window's breakpoints last entered, as a clamp.
        private double layout_band_min = 0.0;
        private double layout_band_max = double.MAX;
        /// The scramble text took the content area from the timer and diagram.
        private bool scramble_expanded = false;
        /// The timer owns the view (arming through solving).
        private bool chrome_hidden = false;
        private bool sidebar_was_shown = true;
        private int start_area_inset = -1;
        /// The 16 ms frame while the readout has something to animate (0 when
        /// no frame is running).
        private uint tick_source = 0;

        public Window (Gtk.Application app) {
            Object (application: app);

            state = new AppState ();
            preferences = state.preferences;
            init_i18n (preferences.language);
            apply_color_scheme (preferences.color_scheme);

            title = t0 (MessageKey.AppName);
            default_width = 900;
            default_height = 540;
            width_request = (int) MIN_WIDTH;
            height_request = (int) MIN_HEIGHT;

            images = new GLib.HashTable<string, string> (
                GLib.str_hash, GLib.str_equal
            );

            // ---- timer, strip, scramble panel -----------------------------
            strip = new StatsStrip ();
            timer_view = new TimerView (strip);
            panel = new ScramblePanel ();

            timer = new Core.Timer.with_config (new Core.TimerConfig (
                preferences.hold_threshold_ms, START_KEY, preferences.inspection
            ));

            // ---- sidebar --------------------------------------------------
            sidebar = new SessionMenu (
                app, (id) => switch_session (id),
                () => new_session (),
                () => rename_active (),
                () => delete_active_session (),
                () => toggle_manager ()
            );

            // The list builds the whole pane, header included: it owns the
            // selection footer the header's controls sit above.
            times = new TimesList (
                sidebar.session_button, sidebar.new_button,
                sidebar.manager_button,
                (solves) => delete_solves (solves),
                (solves) => edit_solves (solves)
            );
            var sidebar_view = times.widget;
            // ---- content header -------------------------------------------
            header = new Adw.HeaderBar () { show_title = true };
            sidebar_toggle = new Gtk.ToggleButton () {
                icon_name = "sidebar-show-symbolic",
                tooltip_text = t0 (MessageKey.MenuShowList),
                active = true,
                css_classes = { "flat" },
            };
            header.pack_start (sidebar_toggle);

            type_title = new Adw.WindowTitle ("", "");
            options = new ScrambleOptions (
                (length) => set_scramble_length (length),
                (fast) => set_fast_scramble (fast)
            );
            options.popover.show.connect (() => sync_scramble_options ());

            refresh_button = new Gtk.Button () {
                icon_name = "view-refresh-symbolic",
                tooltip_text = t0 (MessageKey.ScrambleNew),
                css_classes = { "flat" },
            };
            copy_button = new Gtk.Button () {
                icon_name = "edit-copy-symbolic",
                tooltip_text = t0 (MessageKey.ScrambleCopy),
                css_classes = { "flat" },
            };

            // One `Adw.SplitButton`, two halves: the button opens the picker
            // (V5), the arrow opens the current type's options.
            type_control = new Adw.SplitButton () {
                icon_name = "view-grid-symbolic",
                tooltip_text = t0 (MessageKey.ScrambleChooseType),
                dropdown_tooltip = t0 (MessageKey.ScrambleOptions),
                popover = options.popover,
                css_classes = { "flat" },
            };
            // The main half of the split button opens the picker; the arrow
            // opens the current type's options.
            type_control.clicked.connect (() => {
                open_type_picker (this, scramble_type,
                                  (id) => pick_type (id));
            });
            header.set_title_widget (type_title);
            header.pack_start (refresh_button);
            header.pack_start (copy_button);
            header.pack_start (type_control);

            // Icon-only: the type name is the title, so this only says
            // "picture". It rides the header's end box beside Cancel and the
            // menu; `halign END` right-aligns it once the narrow layout moves
            // it into the bottom bar.
            image_toggle = new Gtk.ToggleButton () {
                icon_name = "image-x-generic-symbolic",
                tooltip_text = t0 (MessageKey.ScrambleImage),
                active = preferences.scramble_image,
                halign = Gtk.Align.END,
                css_classes = { "flat" },
            };

            // Escape's job with no keyboard: an inspection otherwise has no
            // visible way out. The button taps the same Escape key, so one
            // cancellation route exists for both, and it is only shown while
            // inspecting.
            cancel_inspection = new Gtk.Button.with_label (
                t0 (MessageKey.CommonCancel)
            );
            cancel_inspection.tooltip_text = t0 (MessageKey.MenuCancelInspection);
            cancel_inspection.css_classes = { "destructive-action" };
            cancel_inspection.visible = false;

            // The narrow layout's home for the scramble controls. Only
            // `reveal-bars` decides whether the bar is on screen, so it stays
            // visible here.
            selector_bar = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0) {
                css_classes = { "toolbar" },
            };

            // ---- lower area -----------------------------------------------
            lower_area = new Gtk.Grid () {
                hexpand = true,
                vexpand = true,
            };
            lower_area.attach (timer_view.widget, 0, 0, 1, 1);
            diagram_dock = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0) {
                halign = Gtk.Align.END,
                valign = Gtk.Align.END,
            };
            diagram_dock.append (panel.image);
            lower_area.attach (diagram_dock, 0, 1, 1, 1);

            // The timer's start target is an overlay child, so it never joins
            // the size request; it is inset from the edges to leave the
            // drawer's swipe strip.
            start_target = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0) {
                hexpand = true,
                vexpand = true,
                margin_top = (int) START_AREA_INSET_PX,
                margin_bottom = (int) START_AREA_INSET_PX,
                margin_start = (int) START_AREA_INSET_PX,
                margin_end = (int) START_AREA_INSET_PX,
            };
            start_area = new Gtk.Overlay () { child = lower_area };
            start_area.add_overlay (start_target);

            main_content = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
            main_content.append (panel.widget);
            main_content.append (start_area);

            toolbar = new Adw.ToolbarView () {
                top_bar_style = Adw.ToolbarStyle.FLAT,
                bottom_bar_style = Adw.ToolbarStyle.FLAT,
                reveal_bottom_bars = false,
            };
            toolbar.add_top_bar (header);
            toolbar.add_bottom_bar (selector_bar);
            toolbar.set_content (main_content);

            split = new Adw.OverlaySplitView () {
                content = toolbar,
                sidebar = sidebar_view,
                sidebar_position = Gtk.PackType.START,
                min_sidebar_width = SIDEBAR_MIN,
                max_sidebar_width = SIDEBAR_MAX_PX,
                sidebar_width_unit = Adw.LengthUnit.PX,
                show_sidebar = true,
            };

            split.bind_property (
                "show-sidebar", sidebar_toggle, "active",
                GLib.BindingFlags.BIDIRECTIONAL | GLib.BindingFlags.SYNC_CREATE
            );

            // Ctrl+B and the toggle are the same switch; the action is kept so
            // the timer's view can disable both at once.
            sidebar_action = new GLib.SimpleAction ("sidebar", null);
            sidebar_action.activate.connect (() => {
                split.show_sidebar = !split.show_sidebar;
            });
            app.add_action (sidebar_action);

            toast_overlay = new Adw.ToastOverlay ();
            toast_overlay.child = split;
            content = toast_overlay;

            // ---- app menu --------------------------------------------------
            var statistics_section = new GLib.Menu ();
            statistics_section.append (
                t0 (MessageKey.MenuStatistics), "app.statistics"
            );

            var data_section = new GLib.Menu ();
            data_section.append (
                t0 (MessageKey.MenuImportData), "app.import-data"
            );
            data_section.append (
                t0 (MessageKey.MenuExportData), "app.export-data"
            );

            var application_section = new GLib.Menu ();
            application_section.append (
                t0 (MessageKey.MenuPreferences), "app.preferences"
            );
            application_section.append (
                t0 (MessageKey.MenuShortcuts), "app.shortcuts"
            );
            var about_params = new GLib.HashTable<string, Param> (
                GLib.str_hash, GLib.str_equal
            );
            about_params.insert ("name", Param.text (t0 (MessageKey.AppName)));
            application_section.append (
                t (MessageKey.MenuAbout, about_params), "app.about"
            );

            var window_section = new GLib.Menu ();
            window_section.append (
                fullscreen_menu_label (this), "app.fullscreen"
            );
            window_section.append (t0 (MessageKey.MenuQuit), "app.quit");
            var menu = new GLib.Menu ();
            menu.append_section (null, statistics_section);
            menu.append_section (null, data_section);
            menu.append_section (null, application_section);
            menu.append_section (null, window_section);
            var menu_button = new Gtk.MenuButton () {
                icon_name = "open-menu-symbolic",
                tooltip_text = t0 (MessageKey.MenuMain),
                menu_model = menu,
                primary = true,
                css_classes = { "flat" },
            };
            // F11 toggles both ways, so leaving fullscreen never depends on
            // reaching this menu from the fullscreen view; the label follows
            // the window either way.
            notify["fullscreened"].connect (() => {
                window_section.remove (0);
                window_section.insert (
                    0, fullscreen_menu_label (this), "app.fullscreen"
                );
            });

            // `pack_end` prepends: the end box then reads image → Cancel → menu,
            // the menu at the header's edge next to the window controls.
            header.pack_end (menu_button);
            header.pack_end (cancel_inspection);
            header.pack_end (image_toggle);

            // ---- scramble feed and worker ---------------------------------
            scramble_type = SCRAMBLE_DEFAULT_TYPE;
            current_length = scramble_length (SCRAMBLE_DEFAULT_TYPE);
            feed = new ScrambleFeed (scramble_type, current_length);
            worker = new ScrambleWorker (
                load_resource (SHIM_PATH), load_resource (BUNDLE_PATH),
                random_seed ()
            );
            worker.answered.connect (on_answered);
            worker.start ();

            // ---- listeners -------------------------------------------------
            timer.on_solved ((ms, penalty) => on_solved (ms, penalty));
            timer.on_cue (play_inspection_cue);

            refresh_button.clicked.connect (() => refresh_scramble ());
            copy_button.clicked.connect (() => copy_scramble ());
            image_toggle.toggled.connect (() => {
                var enabled = image_toggle.active;
                if (preferences.scramble_image != enabled) {
                    set_scramble_image (enabled);
                }
            });
            panel.connect_toggle (() => toggle_scramble_expanded ());

            install_actions (app);
            install_keys ();

            // The header's Cancel is the same tap as Escape: one cancellation
            // route for the keyboard and for a touch screen. Both halves of
            // the key are fed so the timer's held-key set is left the way a
            // real release leaves it.
            cancel_inspection.clicked.connect (() => {
                key_down ("escape");
                key_up ("escape");
            });

            // ---- resize ----------------------------------------------------
            notify["default-width"].connect (() => layout_now ());
            // The toplevel has no surface until it is realized, so the first
            // layout hook can only be attached there — asking now (before
            // present) finds `None` and would leave the window laid out at
            // whatever the minimum gave until the user resized it.
            ((Gtk.Widget) this).realize.connect (() => {
                var surface = get_surface ();
                if (surface == null) {
                    return;
                }
                surface.layout.connect ((width, height) => layout_now ());
                // `layout` arrives before GTK has caught the allocations up,
                // so it can only re-apply the tier already in force. A
                // height-only resize raises no width band, and the Adaptive
                // Preview's emulated-screen switch raises no surface event at
                // all, so the post-allocation pass is where a real size change
                // lands. Every writer is compare-first, so an idle frame costs
                // one measurement.
                var clock = get_frame_clock ();
                if (clock != null) {
                    clock.after_paint.connect (() => layout_now ());
                }
            });

            // ---- layout bands ----------------------------------------------
            // These bands change no property: their job is to make the
            // window's `Adw.BreakpointBin` report a zero minimum, so the
            // Adaptive Preview can ask for a phone-sized rectangle without GTK
            // complaining that the docked sidebar's minimum does not fit. Each
            // band also re-runs the layout when it applies, so a width tier
            // takes effect on the allocation that changed it.
            add_layout_bands ();

            // ---- startup ---------------------------------------------------
            after_session_change ();
            start_scramble ();
            layout_now ();
            ensure_ticking ();
            toast_notices ();

            close_request.connect (() => {
                if (tick_source != 0) {
                    GLib.Source.remove (tick_source);
                    tick_source = 0;
                }
                state.flush ();
                worker.shutdown ();
                return false;
            });
        }

        // ---- timer -------------------------------------------------------

        private void on_solved (double elapsed_ms, Penalty? penalty) {
            var current = feed.state ();
            var session = state.active_session ();
            var next = new NewSolve () {
                time_ms = elapsed_ms,
                scramble = current.scramble ?? "",
                scramble_type = scramble_type,
                created_at_ms = wall_now_ms (),
                penalty = penalty,
            };
            session.add (next);

            var request = feed.advance ();
            dispatch (request);
            render_feed ();
            refresh_solves ();
        }

        private void tick () {
            timer.update (now_ms ());
            render_frame ();
        }

        /// What one frame shows: the readout, and whether the chrome hides.
        private void render_frame () {
            var snapshot = timer.snapshot (now_ms ());
            timer_view.render (snapshot);
            apply_timer_focus (snapshot);
        }

        /// The 16 ms frame only runs while it has something to animate: a hold
        /// in progress, an inspection counting down, or a solve being timed.
        /// Every other state is static — a cleared readout, an armed timer
        /// waiting for the release — and does not need a frame.
        private bool needs_tick () {
            var snapshot = timer.snapshot (now_ms ());
            return snapshot.state == TimerState.HOLDING
                || snapshot.state == TimerState.INSPECTING
                || snapshot.state == TimerState.RUNNING
                || (snapshot.state == TimerState.READY
                    && snapshot.inspection_ms > 0.0);
        }

        /// Repaint once and keep the frame running only while it is needed.
        private void ensure_ticking () {
            render_frame ();
            if (tick_source != 0 || !needs_tick ()) {
                return;
            }
            tick_source = GLib.Timeout.add (TICK_MS, () => {
                tick ();
                if (needs_tick ()) {
                    return true;
                }
                tick_source = 0;
                return false;
            });
        }

        /// Arming, inspection and solving are the timer's own view: hide the
        /// scramble, its diagram, the hint/averages, the selector bar and the
        /// solve list, and grey out the list and diagram toggles. The header
        /// stays — it carries Cancel and the app's controls — and everything
        /// returns when the timer is idle or stopped.
        private void apply_timer_focus (TimerSnapshot snapshot) {
            var focused = snapshot.state != TimerState.IDLE
                && snapshot.state != TimerState.STOPPED;
            cancel_inspection.visible = snapshot.state == TimerState.INSPECTING;
            // The timer owns the view: an expanded scramble would otherwise
            // leave the content area blank when the panel hides for arming.
            if (focused) {
                set_scramble_expanded (false);
            }
            if (focused == chrome_hidden) {
                return;
            }
            chrome_hidden = focused;
            panel.set_chrome_visible (!focused);
            timer_view.set_chrome_visible (!focused);
            // The diagram is hidden, so its toggle would only turn on a
            // picture nobody can see.
            image_toggle.sensitive = !focused;
            apply_sidebar_focus (focused);
            sync_bottom_bar ();
            sync_start_area ();
        }

        private void key_down (string id) {
            timer.key_down (id, now_ms ());
            if (id == "escape") {
                var inspecting = timer.snapshot (now_ms ()).state
                    == TimerState.INSPECTING;
                if (!inspecting && split.collapsed) {
                    split.show_sidebar = false;
                }
            }
            ensure_ticking ();
        }

        private void key_up (string id) {
            timer.key_up (id, now_ms ());
            ensure_ticking ();
        }

        /// A press on the start target. Touch always starts the timer; the
        /// mouse is opt-in so a stray click cannot arm a solve.
        private void start_press (bool touch) {
            if (touch || preferences.mouse_start) {
                key_down (START_KEY);
            }
        }

        private void end_press (bool touch) {
            if (touch || preferences.mouse_start) {
                key_up (START_KEY);
            }
        }

        // ---- scramble ----------------------------------------------------

        private void dispatch (ScrambleRequest? request) {
            if (request == null) {
                return;
            }
            worker.submit (new ScrambleJob (
                request.seq, request.type_id, request.length,
                preferences.pre_scramble, preferences.scramble_image,
                fast_scramble
            ));
        }

        private void render_feed () {
            var current = feed.state ();
            string? image = null;
            if (current.scramble != null) {
                image = images.lookup (current.scramble);
            }
            panel.render (current.scramble, current.error, image);
        }

        private void on_answered (ScrambleAnswer answer) {
            string? text = answer.error == null ? answer.scramble : null;
            if (answer.error == null && answer.scramble != null
                && answer.image != null) {
                images.insert (answer.scramble, answer.image);
            }
            var warm = feed.settle (
                answer.seq, answer.type_id, text, answer.error
            );
            render_feed ();
            dispatch (warm);
        }

        private void start_scramble () {
            var request = feed.start ();
            dispatch (request);
            render_feed ();
        }

        private void refresh_scramble () {
            var request = feed.refresh ();
            dispatch (request);
            render_feed ();
        }

        private void set_scramble_image (bool enabled) {
            preferences.scramble_image = enabled;
            state.apply_preferences (preferences);
            refresh_scramble ();
        }

        /// Toggle WCA inspection without restarting the timer: the core
        /// cancels a countdown that is already running, and a hold releases
        /// into an ungraded run.
        private void set_inspection (bool enabled) {
            timer.set_inspection (enabled, now_ms ());
            ensure_ticking ();
        }

        private void set_hold_threshold (double milliseconds) {
            timer.set_hold_threshold (milliseconds);
        }

        private void set_type (string type_id) {
            if (scramble_type == type_id) {
                return;
            }
            scramble_type = type_id;
            // The fast switch is per selection, like the length: a new type
            // gets its own generator rather than inheriting a stand-in.
            fast_scramble = false;
            // The length lands before the title pass, which mirrors both
            // values into the options popover: it has to see the new type's
            // defaults.
            current_length = scramble_length (type_id);
            update_type_title ();
            var request = feed.set_type (type_id, current_length);
            dispatch (request);
            render_feed ();
        }

        /// A type chosen in the picker belongs to the session: switching
        /// sessions restores it, and a restart keeps it.
        private void pick_type (string type_id) {
            if (scramble_type == type_id) {
                return;
            }
            state.library.set_scramble_type (state.active_id, type_id);
            state.save_index ();
            set_type (type_id);
        }

        private void update_type_title () {
            string category;
            string name;
            scramble_type_title (scramble_type, out category, out name);
            // Category over name, the two levels csTimer's own menu shows.
            type_title.title = t_group (category);
            type_title.subtitle = name;
            // A fixed-length type has no options: detaching the popover is how
            // `Adw.SplitButton` greys only the arrow and leaves the picker
            // live.
            if (scramble_length (scramble_type) > 0) {
                type_control.set_popover (options.popover);
            } else {
                options.popover.popdown ();
                type_control.set_popover (null);
            }
            sync_scramble_options ();
        }

        private void sync_scramble_options () {
            options.sync (scramble_type, current_length, fast_scramble);
        }

        private void set_scramble_length (uint length) {
            current_length = length;
            var request = feed.set_length (length);
            dispatch (request);
            render_feed ();
        }

        private void set_fast_scramble (bool fast) {
            if (fast == fast_scramble) {
                return;
            }
            fast_scramble = fast;
            refresh_scramble ();
        }

        private void copy_scramble () {
            var current = feed.state ();
            if (current.scramble == null) {
                return;
            }
            get_clipboard ().set_text ((!) current.scramble);
            toast_overlay.add_toast (new Adw.Toast (
                t0 (MessageKey.ScrambleCopied)
            ));
        }

        // ---- sessions ----------------------------------------------------

        private void after_session_change () {
            var entries = state.library.entries ();
            sidebar.rebuild (entries, state.active_id);
            refresh_solves ();

            var type = SCRAMBLE_DEFAULT_TYPE;
            foreach (var entry in entries) {
                if (entry.id == state.active_id && entry.scramble_type != null) {
                    type = (!) entry.scramble_type;
                }
            }
            // An id the catalogue does not have (a hand-edited index) leaves
            // the type in force alone, exactly like the silent picker
            // contract.
            if (is_scramble_type (type)) {
                set_type (type);
            }
            // `set_type` is a no-op when the type did not change, but the
            // header still has to name it on the first run and after a rename.
            update_type_title ();
        }

        private void switch_session (string id) {
            if (!state.library.switch_to (id)) {
                return;
            }
            state.save_index ();
            after_session_change ();
        }

        private void new_session () {
            NameValidator validate =
                (name) => state.library.name_error (name, null);
            prompt_session_name (
                this, t0 (MessageKey.SessionNew),
                t0 (MessageKey.CommonCreate),
                t0 (MessageKey.SessionNewDescription), "",
                validate, (name) => create_session (name)
            );
        }

        private void create_session (string name) {
            if (state.library.create (name, null, true) == null) {
                return;
            }
            state.save_index ();
            // A brand-new session has no file yet: the cache seeds it so the
            // list reads it immediately instead of an empty file on disk.
            after_session_change ();
        }

        private void rename_active () {
            var active = state.library.find (state.active_id);
            if (active == null) {
                return;
            }
            rename_session (active.id, active.name);
        }

        private void rename_session (string id, string current) {
            NameValidator validate =
                (name) => state.library.name_error (name, id);
            prompt_session_name (
                this, t0 (MessageKey.SessionRename),
                t0 (MessageKey.CommonRename), "", current,
                validate, (name) => apply_rename (id, name)
            );
        }

        private void apply_rename (string id, string name) {
            if (!state.library.rename (id, name)) {
                return;
            }
            state.save_index ();
            var entries = state.library.entries ();
            sidebar.rebuild (entries, state.active_id);
        }

        private void delete_active_session () {
            var entries = state.library.entries ();
            if (entries.length <= 1) {
                return;
            }
            SessionEntry? entry = null;
            foreach (var candidate in entries) {
                if (candidate.id == state.active_id) {
                    entry = candidate;
                    break;
                }
            }
            if (entry == null) {
                return;
            }
            var target = (!) entry;
            var solve_count = state.session (target.id).solves ().length;
            confirm_session_delete (
                this, target.name, solve_count,
                () => apply_delete_session (target.id)
            );
        }

        private void apply_delete_session (string id) {
            if (!state.library.remove (id)) {
                return;
            }
            state.forget_session (id);
            state.store.delete_session_file (id);
            state.save_index ();
            after_session_change ();
        }

        /// The manager button and Ctrl+M are one toggle: a second press
        /// closes the dialog rather than stacking another.
        private void toggle_manager () {
            if (manager != null) {
                manager.close ();
                return;
            }
            manager = new SessionManager (
                this, state,
                (id) => switch_session (id),
                () => new_session (),
                (id, name) => rename_session (id, name),
                (id, name, count) => confirm_delete_session (id, name, count),
                (id, to) => move_session (id, to)
            );
            manager.closed.connect (() => {
                manager = null;
            });
        }

        /// The preferences dialog. Rows apply as they change; the window is
        /// the one that can reach the timer, the layout and the scramble.
        private void open_preferences () {
            if (preferences_dialog != null) {
                return;
            }
            preferences_dialog = new PreferencesDialog (
                this, preferences, state,
                (enabled) => set_inspection (enabled),
                (milliseconds) => set_hold_threshold (milliseconds),
                (scheme) => apply_color_scheme (scheme),
                () => layout_now (),
                () => refresh_scramble (),
                (enabled) => set_scramble_image (enabled)
            );
            preferences_dialog.closed.connect (() => {
                preferences_dialog = null;
            });
        }

        /// The statistics dialog reads the active session once, at open: it is
        /// modal, so the solves cannot change underneath it.
        private void open_statistics () {
            if (statistics_dialog != null) {
                return;
            }
            statistics_dialog = new StatisticsDialog (
                this, state.active_session ().solves ()
            );
            statistics_dialog.closed.connect (() => {
                statistics_dialog = null;
            });
        }

        private void confirm_delete_session (string id, string name,
                                             uint solve_count) {
            confirm_session_delete (
                this, name, solve_count, () => apply_delete_session (id)
            );
        }

        /// Display order only: the active session stays active, and the header
        /// menu and the manager rows both follow.
        private void move_session (string id, int to_index) {
            if (!state.library.move_entry (id, to_index)) {
                return;
            }
            state.save_index ();
            sidebar.rebuild (state.library.entries (), state.active_id);
        }

        private void refresh_solves () {
            var solves = state.active_session ().solves ();
            times.rebuild (solves);
            strip.refresh (solves);
        }

        /// Remove the selected rows as one batch, and offer the undo that puts
        /// them back where they were. The toast outlives a session switch, so
        /// it closes over the removed records, not over the rows they came
        /// from.
        private void delete_solves (Solve[] solves) {
            var session = state.active_session ();
            RemovedSolve[] removed = {};
            foreach (var solve in solves) {
                var gone = session.remove (solve.id);
                if (gone != null) {
                    removed += (RemovedSolve) gone;
                }
            }
            if (removed.length == 0) {
                return;
            }
            refresh_solves ();

            var params = new GLib.HashTable<string, Param> (
                GLib.str_hash, GLib.str_equal
            );
            params.insert ("count", Param.number (removed.length));
            var toast = new Adw.Toast (t (MessageKey.ToastSolvesDeleted, params)) {
                button_label = t0 (MessageKey.CommonUndo),
            };
            toast.button_clicked.connect (() => {
                toast.dismiss ();
                restore_solves (removed);
            });
            toast_overlay.add_toast (toast);
        }

        private void restore_solves (RemovedSolve[] removed) {
            var session = state.active_session ();
            foreach (var gone in removed) {
                session.restore (gone);
            }
            refresh_solves ();
        }

        private bool timer_running () {
            return timer.snapshot (now_ms ()).state == TimerState.RUNNING;
        }

        private void delete_selected () {
            if (timer_running ()) {
                return;
            }
            var solves = times.selected_solves ();
            if (solves.length > 0) {
                delete_solves (solves);
            }
        }

        private void set_selected_penalty (Penalty? penalty) {
            if (timer_running ()) {
                return;
            }
            var solves = times.selected_solves ();
            if (solves.length == 0) {
                return;
            }
            var session = state.active_session ();
            foreach (var solve in solves) {
                session.set_penalty (solve.id, penalty);
            }
            refresh_solves ();
        }

        /// The selection when exactly one row is on it, else the newest solve:
        /// the dialog is one record wide, and the newest is the one being read.
        private void edit_selected () {
            if (timer_running ()) {
                return;
            }
            var solves = times.selected_solves ();
            if (solves.length != 1) {
                solves = {};
                var all = state.active_session ().solves ();
                if (all.length > 0) {
                    solves += all[all.length - 1];
                }
            }
            if (solves.length > 0) {
                edit_solves (solves);
            }
        }

        private void edit_solves (Solve[] solves) {
            if (solves.length == 0) {
                return;
            }
            var solve = solves[0];
            var index = state.active_session ().index_of (solve.id);
            var number = (index ?? 0) + 1;
            open_solve_editor (this, solve, number, (penalty, comment) => {
                var session = state.active_session ();
                session.set_penalty (solve.id, penalty);
                session.set_comment (solve.id, comment);
                refresh_solves ();
            });
        }

        // ---- layout ------------------------------------------------------

        private void layout_now () {
            layout_in_band (layout_band_min, layout_band_max);
        }

        /// `layout_now` with the width band that just applied. The band is
        /// stored first, so later passes in the same resize keep clamping the
        /// measured width even after the content's old, wider allocation comes
        /// back through a surface layout event.
        private void layout_in_band (double band_min, double band_max) {
            layout_band_min = band_min;
            layout_band_max = band_max;

            // The rectangle the app lives in is the window content's
            // allocation, not the `Gtk.Window`'s size. It is the whole app,
            // sidebar included — deliberately not the post-sidebar
            // `main_content`, or docking the sidebar would shrink the readout
            // and feed on its own decision.
            var area = get_content ();
            double width = area == null ? 0.0 : (double) area.get_width ();
            double height = area == null ? 0.0 : (double) area.get_height ();
            if (width <= 0.0 || height <= 0.0) {
                // Before the first allocation the size we *asked* for is the
                // size that frame is given, so it stands in: laying out at the
                // minimum would draw the timer small and jump once the window
                // is mapped.
                width = (double) default_width;
                height = (double) default_height;
            }
            if (width <= 0.0 || height <= 0.0) {
                return;
            }
            width = width.clamp (band_min, band_max);

            ContentSize? measured = null;
            var main_width = (double) main_content.get_width ();
            var main_height = (double) main_content.get_height ();
            if (main_width > 0.0 && main_height > 0.0) {
                var docked = width > DRAWER_MAX && split.show_sidebar;
                var gap = docked
                    ? Math.fmax ((double) split.get_width () - main_width, 0.0)
                    : 0.0;
                measured = new ContentSize.with_sidebar (
                    main_width, main_height, gap
                );
            }

            var sizes = new SizeScales (
                preferences.timer_scale,
                preferences.scramble_scale,
                preferences.diagram_scale
            );
            var plan = layout_for (width, height, measured, sizes);

            if (split.collapsed != plan.drawer) {
                split.collapsed = plan.drawer;
            }
            timer_view.set_font_size (plan.timer_px);
            panel.set_font_size (plan.scramble_px);
            panel.set_limits ((int) plan.scramble_chars,
                              plan.scramble_max_height);
            panel.set_diagram_max (plan.diagram_max_width,
                                   plan.diagram_max_height);
            place_selectors (plan.selector_row);
            apply_diagram_placement (plan.diagram_placement);
            sync_start_area ();
            // libadwaita re-shows a collapsed split view's sidebar when it
            // uncollapses; the distraction-free view still owns the screen.
            if (chrome_hidden && split.show_sidebar) {
                split.show_sidebar = false;
            }
        }

        private void toggle_scramble_expanded () {
            set_scramble_expanded (!scramble_expanded);
        }

        /// Give the scramble text the whole content area, or put the timer and
        /// the diagram back. The text only offers this while it has hidden
        /// lines; the caller decides that in `ScramblePanel`, which owns the
        /// scroll.
        private void set_scramble_expanded (bool expanded) {
            if (expanded == scramble_expanded) {
                return;
            }
            scramble_expanded = expanded;
            panel.set_expanded (expanded);
            start_area.visible = !expanded;
        }

        /// Move the scramble controls between the header and the bottom bar.
        /// All three travel together and the type title stays the header's
        /// title widget at every width, so no widget ever changes parents
        /// twice.
        private void place_selectors (bool in_row) {
            if (in_row == selectors_in_row) {
                return;
            }
            selectors_in_row = in_row;
            if (in_row) {
                refresh_button.unparent ();
                copy_button.unparent ();
                type_control.unparent ();
                selector_bar.append (refresh_button);
                selector_bar.append (copy_button);
                selector_bar.append (type_control);
                image_toggle.unparent ();
                // The bar's only expanding child, so the toggle sits right.
                image_toggle.hexpand = true;
                selector_bar.append (image_toggle);
            } else {
                image_toggle.unparent ();
                image_toggle.hexpand = false;
                // `pack_end` prepends: the toggle lands in front of Cancel and
                // the menu, the order the initial build gives it.
                header.pack_end (image_toggle);
                selector_bar.remove (refresh_button);
                selector_bar.remove (copy_button);
                selector_bar.remove (type_control);
                header.pack_start (refresh_button);
                header.pack_start (copy_button);
                header.pack_start (type_control);
            }
            sync_bottom_bar ();
        }

        /// The bottom bar is only on screen in the narrow layout, and never
        /// while the timer owns the view.
        private void sync_bottom_bar () {
            var reveal = selectors_in_row && !chrome_hidden;
            if (toolbar.reveal_bottom_bars != reveal) {
                toolbar.reveal_bottom_bars = reveal;
            }
        }

        /// Inset the start target by the drawer's swipe strip while the list
        /// is a drawer, so the gesture that opens it can never arm the timer.
        private void sync_start_area () {
            var inset = split.collapsed && !chrome_hidden
                ? (int) START_AREA_INSET_PX
                : 0;
            if (inset == start_area_inset) {
                return;
            }
            start_area_inset = inset;
            start_target.margin_start = inset;
            start_target.margin_end = inset;
            start_target.margin_top = inset;
            start_target.margin_bottom = inset;
            if (inset > 0) {
                start_target.add_css_class ("timer-start-area");
            } else {
                start_target.remove_css_class ("timer-start-area");
            }
        }

        /// The sidebar is part of the distraction-free view too: remember
        /// whether it was open, hide it, and grey out its toggle and Ctrl+B.
        private void apply_sidebar_focus (bool focused) {
            split.enable_show_gesture = !focused;
            if (focused) {
                sidebar_was_shown = split.show_sidebar;
                sidebar_toggle.sensitive = false;
                sidebar_action.set_enabled (false);
                split.show_sidebar = false;
            } else {
                split.show_sidebar = sidebar_was_shown;
                sidebar_toggle.sensitive = true;
                sidebar_action.set_enabled (true);
            }
        }

        private void apply_diagram_placement (DiagramPlacement placement) {
            if (has_placed_diagram && placed_diagram == placement) {
                return;
            }
            has_placed_diagram = true;
            placed_diagram = placement;

            // Only a child still in the grid may be removed from it: when the
            // diagram cannot fit, the dock is left unparented, and asking the
            // grid to remove it again trips gtk_grid_remove's assertion.
            var timer_parent = timer_view.widget.get_parent ();
            if (timer_parent == lower_area) {
                lower_area.remove (timer_view.widget);
            }
            var dock_parent = diagram_dock.get_parent ();
            if (dock_parent == lower_area) {
                lower_area.remove (diagram_dock);
            }

            lower_area.row_spacing = 0;
            if (placement == DiagramPlacement.COLUMNS) {
                lower_area.attach (timer_view.widget, 0, 0, 1, 1);
                lower_area.attach (diagram_dock, 1, 0, 1, 1);
            } else if (placement == DiagramPlacement.ROWS) {
                lower_area.row_spacing = (int) DIAGRAM_GRID_SPACING_PX;
                lower_area.attach (timer_view.widget, 0, 0, 1, 1);
                lower_area.attach (diagram_dock, 0, 1, 1, 1);
            } else {
                lower_area.attach (timer_view.widget, 0, 0, 1, 1);
            }
            diagram_dock.visible = placement != DiagramPlacement.NONE;
        }

        // ---- notices -----------------------------------------------------

        private void toast_notices () {
            state.set_notice_sink (toast_notice);
            foreach (var kind in state.take_notices ()) {
                toast_notice (kind);
            }
        }

        private void toast_notice (NoticeKind kind) {
            MessageKey key;
            switch (kind) {
            case NoticeKind.SESSION_LIST:
                key = MessageKey.ToastSessionListUnreadable;
                break;
            case NoticeKind.SESSION_FILE:
                key = MessageKey.ToastSessionFileUnreadable;
                break;
            default:
                key = MessageKey.ToastSettingsUnreadable;
                break;
            }
            var toast = new Adw.Toast (t0 (key)) { timeout = 10 };
            toast_overlay.add_toast (toast);
        }

        // ---- actions and input -------------------------------------------

        private void install_actions (Gtk.Application app) {
            var fullscreen_action = new GLib.SimpleAction ("fullscreen", null);
            fullscreen_action.activate.connect (() => {
                if (is_fullscreen ()) {
                    unfullscreen ();
                } else {
                    fullscreen ();
                }
            });
            app.add_action (fullscreen_action);

            var copy_action = new GLib.SimpleAction ("copy-scramble", null);
            copy_action.activate.connect (() => copy_scramble ());
            app.add_action (copy_action);

            var shortcuts_action = new GLib.SimpleAction ("shortcuts", null);
            shortcuts_action.activate.connect (() => open_shortcuts (this));
            app.add_action (shortcuts_action);

            var statistics_action = new GLib.SimpleAction (
                "statistics", null
            );
            statistics_action.activate.connect (() => open_statistics ());
            app.add_action (statistics_action);

            data_flow = new DataFlow (
                this, state,
                (message) => {
                    toast_overlay.add_toast (new Adw.Toast (message));
                },
                () => after_session_change ()
            );

            var import_data = new GLib.SimpleAction ("import-data", null);
            import_data.activate.connect (() => data_flow.import_data ());
            app.add_action (import_data);

            var export_data = new GLib.SimpleAction ("export-data", null);
            export_data.activate.connect (() => data_flow.export_data ());
            app.add_action (export_data);

            var preferences_action = new GLib.SimpleAction (
                "preferences", null
            );
            preferences_action.activate.connect (() => open_preferences ());
            app.add_action (preferences_action);

            var about_action = new GLib.SimpleAction ("about", null);
            about_action.activate.connect (() => open_about (this));
            app.add_action (about_action);

            var quit = new GLib.SimpleAction ("quit", null);
            quit.activate.connect (() => {
                state.flush ();
                app.quit ();
            });
            app.add_action (quit);

            // ---- solve grading and editing ---------------------------------
            // One action per grade: the list buttons, the Ctrl+1/2/3
            // accelerators and the editor's toggles all end in the same call.
            string[] grade_names = { "solve-ok", "solve-plus2", "solve-dnf" };
            Penalty?[] grades = { null, Penalty.PLUS2, Penalty.DNF };
            for (int i = 0; i < grade_names.length; i++) {
                var grade = grades[i];
                var action = new GLib.SimpleAction (grade_names[i], null);
                action.activate.connect (() => set_selected_penalty (grade));
                app.add_action (action);
            }

            var solve_edit = new GLib.SimpleAction ("solve-edit", null);
            solve_edit.activate.connect (() => edit_selected ());
            app.add_action (solve_edit);

            var solve_delete = new GLib.SimpleAction ("solve-delete", null);
            solve_delete.activate.connect (() => delete_selected ());
            app.add_action (solve_delete);

            // ---- sessions ---------------------------------------------------
            // `SessionMenu` installs `session-new`, `session-rename` and
            // `session-delete` with its own callbacks; the accelerators below
            // just name them, so a second registration would only replace the
            // first with an identical one.
            var session_manager = new GLib.SimpleAction (
                "session-manager", null
            );
            session_manager.activate.connect (() => toggle_manager ());
            app.add_action (session_manager);

            app.set_accels_for_action ("app.fullscreen", { "F11" });
            app.set_accels_for_action ("app.sidebar", { "<Control>b" });
            app.set_accels_for_action ("app.quit", { "<Control>q" });
            app.set_accels_for_action (
                "app.shortcuts", { "<Control>question" }
            );
            app.set_accels_for_action (
                "app.preferences", { "<Control>comma" }
            );
            app.set_accels_for_action ("app.statistics", { "<Control>t" });
            app.set_accels_for_action ("app.import-data", { "<Control>o" });
            app.set_accels_for_action (
                "app.export-data", { "<Control><Shift>s" }
            );
            app.set_accels_for_action (
                "app.copy-scramble", { "<Control>c" }
            );
            app.set_accels_for_action ("app.solve-ok", { "<Control>1" });
            app.set_accels_for_action ("app.solve-plus2", { "<Control>2" });
            app.set_accels_for_action ("app.solve-dnf", { "<Control>3" });
            app.set_accels_for_action ("app.solve-edit", { "<Control>e" });
            app.set_accels_for_action ("app.solve-delete", { "Delete" });
            app.set_accels_for_action ("app.session-new", { "<Control>n" });
            app.set_accels_for_action ("app.session-rename", { "F2" });
            app.set_accels_for_action (
                "app.session-delete", { "<Control>Delete" }
            );
            app.set_accels_for_action ("app.session-manager", { "<Control>m" });
        }

        private void install_keys () {
            var keys = new Gtk.EventControllerKey ();
            keys.propagation_phase = Gtk.PropagationPhase.CAPTURE;
            keys.key_pressed.connect ((keyval, keycode, modifiers) => {
                if ((modifiers & command_mask ()) != 0) {
                    return false;
                }
                var id = key_id (keyval);
                if (id == null) {
                    return false;
                }
                key_down (id);
                return true;
            });
            keys.key_released.connect ((keyval, keycode, modifiers) => {
                var id = key_id (keyval);
                if (id != null) {
                    key_up (id);
                }
            });
            ((Gtk.Widget) this).add_controller (keys);

            var gesture = new Gtk.GestureClick ();
            gesture.set_button (1);
            gesture.pressed.connect ((n_press, x, y) => {
                start_press (is_touch (gesture));
            });
            gesture.released.connect ((n_press, x, y) => {
                end_press (is_touch (gesture));
            });
            start_target.add_controller (gesture);
        }

        // ---- layout bands -------------------------------------------------

        private void add_layout_bands () {
            // 0..540, 541..800, 801..∞. The middle band is the only one that
            // needs both ends; the outer two are one condition each.
            double[] band_min = { 0.0, SELECTOR_ROW_MAX + 1.0, DRAWER_MAX + 1.0 };
            double[] band_max = { SELECTOR_ROW_MAX, DRAWER_MAX, double.MAX };
            for (int i = 0; i < 3; i++) {
                var min = band_min[i];
                var max = band_max[i];
                Adw.BreakpointCondition condition;
                if (i == 0) {
                    condition = new Adw.BreakpointCondition.length (
                        Adw.BreakpointConditionLengthType.MAX_WIDTH, max,
                        Adw.LengthUnit.PX
                    );
                } else if (i == 1) {
                    condition = new Adw.BreakpointCondition.and (
                        new Adw.BreakpointCondition.length (
                            Adw.BreakpointConditionLengthType.MIN_WIDTH, min,
                            Adw.LengthUnit.PX
                        ),
                        new Adw.BreakpointCondition.length (
                            Adw.BreakpointConditionLengthType.MAX_WIDTH, max,
                            Adw.LengthUnit.PX
                        )
                    );
                } else {
                    condition = new Adw.BreakpointCondition.length (
                        Adw.BreakpointConditionLengthType.MIN_WIDTH, min,
                        Adw.LengthUnit.PX
                    );
                }
                // `Adw.Breakpoint` takes ownership of the condition, so the
                // local has to be handed over rather than copied.
                var breakpoint = new Adw.Breakpoint ((owned) condition);
                breakpoint.apply.connect (() => layout_in_band (min, max));
                add_breakpoint (breakpoint);
            }
        }
    }
}
