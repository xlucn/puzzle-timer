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

app = executable('puzzle-timer-vala',
  sources, version_vala, resources,
  dependencies: [gtk_dep, adw_dep, jsc_dep],
  install: true,
)

test('v0 scramble round trip',
  app,
  args: ['--check'],
  timeout: 60,
)
