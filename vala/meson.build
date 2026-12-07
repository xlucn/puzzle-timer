# The Vala comparison tree (M19). It is a measurement branch, not a
# release candidate: `main` stays Rust. See PLAN.md §6 M19.
#
# Build:   meson setup vala/builddir vala
#          meson compile -C vala/builddir
# Test:    meson test -C vala/builddir
# Run:     vala/builddir/src/puzzle-timer-vala
# Headless: vala/builddir/src/puzzle-timer-vala --check

project('puzzle-timer-vala', 'vala', 'c',
  version: '0.4.0',
  license: 'GPL-3.0-or-later',
  meson_version: '>= 1.0',
)

fs = import('fs')
gnome = import('gnome')
cc = meson.get_compiler('c')
m_dep = cc.find_library('m', required: false)

gtk_dep = dependency('gtk4', version: '>= 4.22')
adw_dep = dependency('libadwaita-1', version: '>= 1.9')
jsc_dep = dependency('javascriptcoregtk-6.0')
glib_dep = dependency('glib-2.0', version: '>= 2.74')
gobject_dep = dependency('gobject-2.0', version: '>= 2.74')
json_dep = dependency('json-glib-1.0', version: '>= 1.6')

# Invariant 8 stays Rust-side; the comparison tree takes its version from
# here so the About dialog has one number to read.
version_conf = configuration_data()
version_conf.set('VERSION', meson.project_version())
version_vala = configure_file(
  input: 'src/version.vala.in',
  output: 'version.vala',
  configuration: version_conf,
)

subdir('src')
subdir('tests')
