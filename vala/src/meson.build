# The gresource references files from the repo root (the vendored bundle).
repo_root = fs.parent(meson.project_source_root())

resources = gnome.compile_resources(
  'puzzle-timer-vala',
  '../resources/puzzle-timer.gresource.xml',
  source_dir: repo_root,
  c_name: 'puzzle_timer_vala',
)

sources = files(
  'main.vala',
  'application.vala',
  'window.vala',
  'resources.vala',
  'scramble/engine.vala',
  'scramble/worker.vala',
  'ui/about.vala',
  'ui/charts.vala',
  'ui/data_flow.vala',
  'ui/diagram_slot.vala',
  'ui/font_size.vala',
  'ui/preferences.vala',
  'ui/scramble_options.vala',
  'ui/scramble_panel.vala',
  'ui/session_dialogs.vala',
  'ui/session_manager.vala',
  'ui/shortcuts.vala',
  'ui/sidebar.vala',
  'ui/solve_editor.vala',
  'ui/statistics.vala',
  'ui/state.vala',
  'ui/stats_strip.vala',
  'ui/timer_view.vala',
  'ui/times_list.vala',
  'ui/type_picker.vala',
)

# Pure Vala, no GTK: testable headlessly (invariant 1).
core_sources = files(
  'core/activity.vala',
  'core/calendar.vala',
  'core/charts.vala',
  'core/i18n.vala',
  'locales/en.vala',
  'core/cs_timer_format.vala',
  'core/session.vala',
  'core/session_import.vala',
  'core/session_library.vala',
  'core/layout.vala',
  'core/preferences.vala',
  'core/records.vala',
  'core/scramble_feed.vala',
  'core/scramble_types.vala',
  'core/stats.vala',
  'core/time.vala',
  'core/timer.vala',
)

# OS and IO (invariant 2). Still headlessly testable: no GTK here either.
platform_sources = files(
  'platform/audio.vala',
  'platform/date.vala',
  'platform/gettext.vala',
  'platform/json_document.vala',
  'platform/meta.vala',
  'platform/random.vala',
  'platform/store.vala',
  'platform/transfer.vala',
)

app = executable('puzzle-timer-vala',
  sources, core_sources, platform_sources,
  version_vala, locale_vala, changelog_vala, resources,
  dependencies: [gtk_dep, adw_dep, jsc_dep, json_dep, m_dep],
  install: true,
)

test('v0 scramble round trip',
  app,
  args: ['--check'],
  timeout: 60,
)

# The engine health check: every catalogue type through the same JSC bridge,
# with the md5 of the reference dump as the gate (RUST-PORT.md §2).
sweep = executable('scramble-sweep',
  'bin/scramble_sweep.vala',
  'resources.vala',
  'scramble/engine.vala',
  'core/scramble_types.vala',
  'platform/json_document.vala',
  resources,
  dependencies: [glib_dep, gobject_dep, jsc_dep, json_dep],
)

test('scramble sweep parity',
  sweep,
  args: ['--hash'],
  timeout: 180,
)
