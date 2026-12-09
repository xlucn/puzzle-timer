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
i18n = import('i18n')
cc = meson.get_compiler('c')
m_dep = cc.find_library('m', required: false)

# `GLib.dgettext()` and `GLib.Intl.bindtextdomain()` come from gi18n-lib.h,
# which refuses to compile without the text domain.
add_project_arguments('-DGETTEXT_PACKAGE="puzzle-timer"', language: 'c')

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

# The catalogs install beside the app's data, like the Rust tree's, rather
# than in `$datadir/locale`: a Flatpak splits that directory into a
# language-filtered extension, which would take the app's only translation
# with it. `src/locale.vala.in` bakes both the build-tree and installed
# directories; `platform/i18n.vala` picks the one that exists.
catalogdir = get_option('prefix') / get_option('datadir') / 'puzzle-timer' / 'locale'
locale_conf = configuration_data()
locale_conf.set('BUILD_LOCALE_DIR', meson.project_build_root() / 'po')
locale_conf.set('INSTALL_LOCALE_DIR', catalogdir)
locale_vala = configure_file(
  input: 'src/locale.vala.in',
  output: 'locale.vala',
  configuration: locale_conf,
)

# The catalog tests read the checkout's `.po` files as data, so the paths are
# generated rather than guessed from the build directory.
po_paths_conf = configuration_data()
po_paths_conf.set('ROOT_PO_DIR', fs.parent(meson.project_source_root()) / 'po')
po_paths_conf.set('VALA_PO_DIR', meson.project_source_root() / 'po')
po_paths_vala = configure_file(
  input: 'tests/po_paths.vala.in',
  output: 'po_paths.vala',
  configuration: po_paths_conf,
)

# The changelog is embedded: the About dialog parses its release notes and a
# packaged binary should not depend on a data file for that.
embed_text = find_program('tools/embed_text.py')
changelog_vala = custom_target(
  'changelog-vala',
  input: fs.parent(meson.project_source_root()) / 'CHANGELOG.md',
  output: 'changelog.vala',
  command: [embed_text, '@INPUT@', 'CHANGELOG', '@OUTPUT@'],
)

subdir('po')
subdir('data')
subdir('src')
subdir('tests')
