# Puzzle Timer

Puzzle Timer is a speed cubing timer, mainly targeting GNOME desktop and mobile platforms in Linux, built with GTK4 and libadwaita. Windows and MacOS builds also available, but not focused.
It depends on [csTimer](https://www.cstimer.net/)'s capability to generate scrambles for 200+ puzzle types. The UI is also inspired by csTimer, but designed to blend in with GNOME's design language.

This app is currently in early development, and the code is written with the help of AI agents. See the [AI disclosure](#ai-disclosure) section for details.

Since 0.4.0 the app is in Rust. There is a legacy Typescript version on the `legacy` branch and a Vala version only for purpose of comparison.

![Puzzle Timer's main window](docs/desktop-main-window.png)

## AI disclosure

Probably important to dress this issue at the beginning. After reading this, you may choose whether to use the app or not, at your own discretion.

The app started as a quick personal project to build a GNOME app with the help of csTimer's nodejs module. I don't want to start with learning GTK4 and libadwaita, or languages like nodejs, Rust, vala. So, I used AI coding agents to help me write the code.

The agents are given a set of design ideas and rules on startup. As the project progresses, I test the app and provide feedback to the agents. Most of the times, the feedback and suggestions are very specific, since I want the app to be developed exactly as I want. For example, sometimes the AI will tend to manually construct a widget, while there is already a well-designed libadwaita widget available. I will do some research and tell AI to use this or that widget instead. That's mainly due to the AI agents' limitations in understanding the UI design: what is good design, what is GNOME's design language, or even, how to properly use GTK4 and libadwaita.

So, in short, the app is not all written by AI automatically with just a few prompts. It's an app designed by me, who relies on AI's help to implement the design. Not only that, I am constantly learning and doing research, hoping to do more coding or optimization myself.

Here is what is done by me, at the current stage:
- The design of the app, including features and UI/UX.
- Instructing the AI agents to write the code, in OpenCode.
- Researching and testing the app, and providing feedback to the AI agents.
- All user-visible strings and documents, including this README.md.
- The app icon. That is completely hand-drawn, with Inkscape and love.

## Features

- **Adaptive layout**: Designed to fit portrait and landscape windows of desktop and mobile devices.
- **Timer**: Start and stop with keyboard, mouse or touch screen.
- **Stackmat**: Stackmat-compatible timers through audio input, ([setup guide](docs/external-timer.md)).
- **Inspection**: WCA compliant 15-second inspection.
- **Scrambles**: 200+ puzzle types supported by [csTimer](https://cstimer.net) (Thanks!),
  including WCA puzzles:
  - 2x2
  - 3x3
  - 4x4
  - 5x5
  - 6x6
  - 7x7
  - 3x3 Blindfolded
  - 3x3 Multi-Blindfolded
  - 4x4 Blindfolded
  - 5x5 Blindfolded
  - 3x3 Fewest Moves
  - 3x3 One-Handed
  - Megaminx
  - Pyraminx
  - Skewb
  - FTO
  - Square-1
- **Sessions**: create/rename/switch/delete, per-session scramble type.
- **Statistics**: averages, personal-bests, activities, etc.
- **Records**: `+2`/`DNF`, comments, scramble.
- **Migration**: import from and export to data files, mostly compatible with csTimer.

## Install

For where the app installs its files and where solves and settings are saved,
see [docs/files.md](./docs/files.md).

### Packages

#### Arch Linux

This app is available in the AUR as [`puzzle-timer-git`](https://aur.archlinux.org/packages/puzzle-timer-git):

```sh
yay -S puzzle-timer-git
```

#### Nightly builds

GitHub Actions publishes nightly builds for
- x86_64 Linux: Debian package and Flatpak
- aarch64 Linux: Alpine package
- macOS: app bundles for Apple Silicon and Intel Macs
- x86_64 Windows (MSVC): installers with two different JavaScript engines.

### Build from source

To build from source, you need a Rust toolchain, `pkg-config`, and the development packages for GTK 4.22, libadwaita 1.9 and JavaScriptCore 6:

- **Arch:** `sudo pacman -S rust gtk4 libadwaita webkitgtk-6.0 pkgconf gettext meson`
- **Fedora:** `sudo dnf install rust cargo gtk4-devel libadwaita-devel javascriptcoregtk6.0-devel pkgconf-pkg-config gettext meson`
- **Debian/Ubuntu:** `sudo apt install rustc cargo libgtk-4-dev libadwaita-1-dev libjavascriptcoregtk-6.0-dev pkg-config gettext meson`
- **Alpine:** `sudo apk add rust cargo gtk4.0-dev libadwaita-dev webkit2gtk-6.0-dev pkgconf gettext meson desktop-file-utils gtk-update-icon-cache`

Then clone or download this repo, build and install it:

```sh
meson setup build --buildtype=release --prefix=/usr
meson compile -C build
meson install -C build
```

A Flatpak can be built and installed locally from the manifest in
[`packaging/flatpak/`](./packaging/flatpak/); the steps are in
[BUILD.md](./BUILD.md#flatpak). It is not on Flathub yet.

## Screenshots

### Desktop

| | |
| :---: | :---: |
| <img src="docs/desktop-main-window.png" width="420" alt="Main window"><br>Main window | <img src="docs/desktop-type-chooser.png" width="420" alt="Scramble type chooser"><br>Scramble type chooser |
| <img src="docs/desktop-inspecting.png" width="420" alt="Inspecting"><br>Inspecting | <img src="docs/desktop-running.png" width="420" alt="Running"><br>Running |
| <img src="docs/desktop-statistics.png" width="420" alt="Statistics"><br>Statistics | <img src="docs/desktop-solve-editor.png" width="420" alt="Solve editor"><br>Solve editor |
| <img src="docs/desktop-preferences.png" width="420" alt="Preferences"><br>Preferences | <img src="docs/desktop-session-manager.png" width="420" alt="Session manager"><br>Session manager |

### Phone (portrait)

| | | |
| :---: | :---: | :---: |
| <img src="docs/phone-main-window.png" width="270" alt="Main window"><br>Main window | <img src="docs/phone-side-panel.png" width="270" alt="Side panel"><br>Side panel | <img src="docs/phone-type-chooser.png" width="270" alt="Scramble type chooser"><br>Scramble type chooser |
| <img src="docs/phone-statistics.png" width="270" alt="Statistics"><br>Statistics | <img src="docs/phone-solve-editor.png" width="270" alt="Solve editor"><br>Solve editor | <img src="docs/phone-preferences.png" width="270" alt="Preferences"><br>Preferences |

### Phone (landscape)

| | |
| :---: | :---: |
| <img src="docs/phone-horizontal-main-window.png" width="420" alt="Main window"><br>Main window | <img src="docs/phone-horizontal-type-chooser.png" width="420" alt="Scramble type chooser"><br>Scramble type chooser |

## Credits

- csTimer's scramble generation module, [cstimer_module](https://www.npmjs.com/package/cstimer_module).
- Icon inspiration from Reversi. "[Great Artists Steal](https://blogs.gnome.org/tbernard/2019/12/30/designing-an-icon-for-your-app/)". I am not an artist at all, but I did it nevertheless. Thanks!

## License

GPL-3.0-or-later, see [LICENSE](./LICENSE) for details.
