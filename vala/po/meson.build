# The catalogs are shared with the Rust tree: `LINGUAS` and each `<lang>.po`
# are symlinks to the repo-root `po/`, so a translation fix lands in one place.
# A new language needs the `LINGUAS` entry in the root plus a symlink here.
#
# The i18n module compiles each `.po` into
# `vala/builddir/po/<lang>/LC_MESSAGES/puzzle-timer.mo`, which is exactly the
# layout `bindtextdomain()` expects, and installs the same file under
# `$datadir/puzzle-timer/locale` — the directory the Rust app uses too.

i18n.gettext('puzzle-timer',
  install_dir: catalogdir,
)
