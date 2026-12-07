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

app = executable('puzzle-timer-vala',
  sources, core_sources, version_vala, resources,
  dependencies: [gtk_dep, adw_dep, jsc_dep, json_dep, m_dep],
  install: true,
)

test('v0 scramble round trip',
  app,
  args: ['--check'],
  timeout: 60,
)
