# Installed and saved files

Puzzle Timer installs one binary and its desktop integration files. Your solves
and preferences live in a separate per-user data directory, so uninstalling or
upgrading the app does not remove them.

## Installed files

### Linux

With `meson install` (or a distribution package), the default `--prefix=/usr`
installs:

- `$prefix/bin/puzzle-timer` — the application.
- `$prefix/share/applications/io.github.xlucn.PuzzleTimer.desktop` — the
  launcher entry.
- `$prefix/share/metainfo/io.github.xlucn.PuzzleTimer.metainfo.xml` — the
  AppStream metadata that software centres read.
- `$prefix/share/icons/hicolor/` — the application icons and the symbolic
  action icons used by the interface.
- `$prefix/share/puzzle-timer/locale/<language>/LC_MESSAGES/puzzle-timer.mo` —
  compiled translations for each language in `po/LINGUAS` (currently Chinese).
  English strings are built into the binary.

Meson's post-install step refreshes the shared icon cache and desktop database.
The Debian and Alpine packages install the same tree under `/usr`. A Flatpak
installs it under `/app` inside its sandbox.

With the default user prefix (`--prefix=~/.local`), the paths are under
`~/.local`. `ninja -C builddir uninstall` removes the installed files recorded
by that build directory; it leaves your data and the shared caches alone.

### macOS

The DMG contains `Puzzle Timer.app`:

- `Contents/MacOS/puzzle-timer` — the application.
- `Contents/Frameworks/*.dylib` — the bundled GTK, GLib, libadwaita and other
  libraries the app needs.
- `Contents/Resources/AppIcon.icns` — the Dock and Finder icon.
- `Contents/Resources/locale/` — the app's compiled translations.
- `Contents/Resources/share/` — bundled GTK data: icons, GSettings schemas,
  libadwaita resources, Chinese GTK catalogs and emoji data.
- `Contents/Info.plist` — the bundle metadata.

Drag the app to Applications to install it, or run it from the mounted DMG.
It does not write to `/Applications` itself.

### Windows

The installer is per-user. By default it installs to:

- `%LOCALAPPDATA%\Programs\PuzzleTimer` — the standard V8 installer.
- `%LOCALAPPDATA%\Programs\PuzzleTimerLite` — the lite Chakra installer.

The chosen folder contains:

- `Puzzle Timer.exe` — the small launcher that sets up the GTK runtime and
  starts the app.
- `bin\puzzle-timer.exe` — the application.
- `bin\*.dll` — the GTK, GLib, libadwaita and other runtime libraries the app
  loads, plus the app's compiled catalogs under
  `bin\locale\zh_CN\LC_MESSAGES\puzzle-timer.mo`.
- `share\` — GTK schemas, icons, libadwaita resources, Chinese GTK catalogs
  and emoji data.

The installer creates a Start Menu shortcut, and if selected a desktop
shortcut, plus the uninstaller files (`unins000.exe` and its data file) in the
install directory. Both installers use a per-user installation, so running
them does not need administrator privileges unless you choose a protected
folder.

The installer registers the app in Windows' installed-programs list, normally
under `HKCU\Software\Microsoft\Windows\CurrentVersion\Uninstall\{GUID}_is1`
(or under `HKLM` if installed for all users), so Settings → Apps can remove
it. Uninstalling removes the installed files and shortcuts, but leaves the
data directory below. The app itself does not write registry entries.

macOS has no registry. The app bundle is self-contained, and uninstalling it
means dragging `Puzzle Timer.app` to the Trash. macOS may keep its usual
LaunchServices and quarantine metadata for downloaded apps; the app itself
writes only its data and temporary beep files.

## Saved data

Puzzle Timer writes to two kinds of locations:

- A persistent **data directory** for preferences and solves. Atomic saves
  briefly create temporary sibling files there.
- **Temporary folders** outside it for the inspection beep cache. These
  contain no user data and are safe to delete while the app is closed.

### Data files

| Platform | Data directory |
| --- | --- |
| Linux | `${XDG_DATA_HOME:-~/.local/share}/puzzle-timer` |
| Flatpak | `~/.var/app/io.github.xlucn.PuzzleTimer/data/puzzle-timer` |
| macOS | `~/Library/Application Support/puzzle-timer` |
| Windows | `%LOCALAPPDATA%\puzzle-timer` |

If `XDG_DATA_HOME` is set to an absolute path, it takes precedence on every
platform. A relative `XDG_DATA_HOME` is ignored, as the XDG specification
requires.

The directory contains:

```text
puzzle-timer/
├── prefs.json
└── sessions/
    ├── _index.json
    ├── default.json
    └── <session-id>.json
```

- **`prefs.json`** — app settings. It includes the hold time, inspection and
  sound switches, mouse and external-timer settings, the selected audio input
  source, pre-scramble, colour scheme, language and the three size scales.
  Invalid fields fall back to their defaults without discarding the rest of
  the file.
- **`sessions/_index.json`** — the session list, their order, and which session
  is active. Each entry has a stable file id, its display name and optionally
  its scramble type. Renaming a session only changes the name here; its file
  keeps the same id. If the index is missing or unreadable, the app rebuilds
  it from the session files on disk.
- **`sessions/<session-id>.json`** — one session's solves, oldest first. Each
  solve stores its time, scramble, scramble type and timestamp, plus the
  optional penalty (`plus2` or `dnf`) and comment. Deleting a session deletes
  its file.

The app saves after a short delay while solving; that queued write is flushed
when the app closes.

#### Recovery files

Recovery copies stay in the same data directory, beside the file they belong
to.

- A file that cannot be parsed is moved aside instead of being overwritten. Its
  name gains a `.corrupt-<timestamp>` suffix, for example
  `prefs.json.corrupt-1700000000000`,
  `sessions/_index.json.corrupt-1700000000000` or
  `sessions/<session-id>.json.corrupt-1700000000000-2`. Keep these files if
  you want to recover data manually; the app does not load them.
- If only some solves in a session are unreadable, the readable solves still
  load and the original session file is copied to a `.corrupt-<timestamp>`
  sidecar before the next save.

### Temporary files

The inspection beeps are cached as `puzzle-timer-beep-1.wav` and
`puzzle-timer-beep-2.wav`:

| Platform | Beep cache |
| --- | --- |
| Linux/Flatpak | `$XDG_RUNTIME_DIR/puzzle-timer-beeps`, falling back to `$TMPDIR/puzzle-timer-<uid>-beeps` or `/tmp/puzzle-timer-<uid>-beeps` |
| macOS | `$TMPDIR/puzzle-timer-<uid>-beeps` (normally under `/var/folders/.../T/`) |
| Windows | `%TEMP%\puzzle-timer-beeps` |

The cache is regenerated when missing and contains no user data. While writing
a WAV the app creates a temporary `puzzle-timer-beep-<pulses>.<pid>.tmp` there.

Atomic saves also create a temporary `<file>.<pid>.<counter>.tmp` beside the
target inside the data directory, then rename it over the target. A successful
write leaves none behind; a leftover after a crash is safe to remove.

To start fresh, close the app and remove the `puzzle-timer` data directory
above. That deletes all sessions, solves and settings.
