# The launcher entry and icon for the comparison app. The entry's basename and
# the icon's name both carry the `.Vala` app id, because that is how a shell
# and a Flatpak pair a window with its launcher.

install_data(
  'io.github.xlucn.PuzzleTimer.Vala.desktop',
  install_dir: get_option('datadir') / 'applications',
)

install_subdir(
  'icons',
  install_dir: get_option('datadir'),
)
