# Puzzle Timer — project instructions

Native Linux cube timer (csTimer-like), built with GTK4 + libadwaita.

**`main` is the Rust port (M18, since 2026-11-10).** The v0.3.0
TypeScript/node-gtk app is frozen on branch `legacy`; its own `AGENTS.md`,
`DESIGN.md`, `BUILD.md`, npm commands and headless probes live there. This
file governs `main` only. Do not reintroduce Node or `node-gtk` on `main`.

Docs: **[PLAN.md](./PLAN.md)** (plan, decisions, measurements — it is large:
`grep -n '^## '` and read one section, never the whole file) ·
**[RUST-PORT.md](./RUST-PORT.md)** (engine evidence and the port surface) ·
**[CHANGELOG.md](./CHANGELOG.md)** · **[CONTRIBUTING.md](./CONTRIBUTING.md)**
(comment, prose and changelog policy; it applies to agents too) ·
`BUILD.md`, `DESIGN.md` and `README.md` were rewritten by hand at the 0.4.0
cutover and describe the Rust app; keep them in step by hand, not generated.

## Invariants (cited by number — keep the numbering stable)

1. **`src/core/` is pure Rust** — no `gtk4`, `libadwaita`, JSC, filesystem,
   network or threads. It stays testable headlessly with `cargo test`, and the
   UI can be rebuilt without touching the maths.
2. **OS and IO live in `src/platform/`** (store, random, audio, meta) and in
   `src/scramble/` (the JSC host). Nothing else opens a file or spawns a
   process.
3. **Only `src/ui/` touches `gtk4` / `libadwaita`.** Widgets talk to `core`
   through plain data and callbacks.
4. **A scramble never runs on the main thread**, and **one thread owns the
   JSC context** (JSC contexts are not `Send`/`Sync`). Results come back
   through a channel plus `glib::idle_add`/`MainContext`, never by evaluating
   JS from a second thread.
5. **Embed `cstimer_module`; never port it.** Vendor the 0.1.5 bundle and
   evaluate it in JavaScriptCore. Seed parity is a contract: the same seed and
   the same call order must produce the same 206 scrambles as the Node
   reference (RUST-PORT.md §2).
6. **Data compatibility is not optional.** The Rust app uses the same XDG
   paths, JSON schema, atomic-write, quarantine and undo rules as v0.3.0. A
   user upgrading from `0.3.0` must keep every solve.
7. **i18n is gettext over one English msgid table.** `src/locales/en.rs` is
   the source of truth and its values *are* the msgids; `po/*.po` translate
   them, `msgfmt` compiles them, and `tests/i18n_catalogs.rs` proves every key
   is translated with its placeholders intact. gettext falls back to the
   msgid, so a missing translation must fail a test, never reach the screen.
   No bare user-visible literals.
8. **One version, one place**: `Cargo.toml` via
   `env!("CARGO_PKG_VERSION")` (`platform::meta::CARGO_VERSION`). CI may stamp
   a nightly label over it with `PUZZLE_TIMER_VERSION`, which only
   `APP_VERSION` (the About dialog) shows; release notes stay the
   `CARGO_VERSION` section of `CHANGELOG.md`.
9. **Native adaptive widgets do the work — don't reimplement them.**
   `Adw.OverlaySplitView`, `Adw.Dialog`, `Adw.PreferencesDialog`,
   `Adw.ToastOverlay`, `Adw.StatusPage`, `Adw.ViewSwitcher` +
   `Adw.ViewSwitcherBar`, `Adw.Breakpoint`. Sizes are one continuous function
   of the window; only structure is tiered.
10. **M18 is parity work.** No new features until the port exits; a missing
    feature is a porting bug, not a redesign.

## Stack (decided — don't re-litigate unasked)

- **UI** `gtk4` 0.11.5, feature `v4_22`, plus `libadwaita` 0.9.2, feature
  `v1_9`. The crate import names in these versions are **`gtk4`** and
  **`libadwaita`** (not `gtk`/`adw`). `v1_10` is *not* a feature of
  libadwaita-rs 0.9.2; the app uses no 1.10-only accessor (`Adw.Sidebar` is
  1.9). The GTK feature is a build floor, not a used API: no 4.24-gated
  symbol appears in `src/`, and CI builds the Linux tarball on Ubuntu 26.04,
  whose GTK is 4.22. Windows CI uses gvsbuild's MSVC GTK/libadwaita runtime.
  Features are cumulative, so a newer system GTK is still fine.
- **Scramble engine** JavaScriptCore 6 (`javascriptcoregtk-6.0`), through the
  eight-function FFI proven in `tools/rust-embed/probe-jsc`. **JSC is the
  default for binary size**; **V8** (the `v8` crate) is the alternative when a
  self-contained engine is preferable to the system WebKit dependency. The
  `v8-engine` feature selects V8; Windows CI uses it because JavaScriptCoreGTK
  is unavailable there. `chakra-engine` is the Windows lite build: the same
  bundle on the in-box `chakra.dll`, with no engine bytes in the executable
  (RUST-PORT.md §11). All live behind `src/scramble/`'s `ScrambleEngine`;
  `core/` and `ui/` never see an engine. Linux packages depend on
  `webkitgtk-6.0` (`libjavascriptcoregtk-6.0`).
- **The lite build's slow types are marked in the chooser.**
  `scramble::first_use_pause` answers from a measured list and is only true
  under `chakra-engine`; the list is engine data, so it stays in
  `src/scramble/`, not `core/`.
- **Module** vendored `cstimer_module` 0.1.5 (`vendor/cstimer_module.js`),
  GPL-3.0, evaluated with the host shim in `src/scramble/`.
- **Core** pure Rust; `cargo test`.
- **Persistence/JSON** `serde_json`; **CSPRNG** `getrandom` or
  `/dev/urandom`.
- **Charts** `gtk4::DrawingArea` + `cairo`; no Cairo text (Pango/`Gtk.Label`).
- **Audio** spawn the same `pw-play` → `paplay` → gst → `aplay` fallback.
- **Licence** GPL-3.0-or-later — mandatory: csTimer and `cstimer_module` are
  GPL-3.0.

## Layout

```
src/
├── main.rs              bootstrap: Adw.Application, window, actions, layout
├── core/                ★ pure Rust — the v0.3.0 core modules, ported
├── scramble/            vendored bundle, JSC context, worker, protocol
├── platform/            store, random, audio, meta (OS/IO only)
├── ui/                  GTK widgets; the only place that imports gtk4/libadwaita
└── locales/             typed en + zh-CN catalogs
```

- **Port order is in PLAN §6 M18.** Keep the tree compiling and tested while
  moving one module at a time; port each module's tests with it.
- **The scramble boundary stays thin**: request/response as plain data, one
  thread owning the context, the UI seeing an async callback.
- **`Gtk.ColumnView`, not `Gtk.ListBox`** for the solve list: a session can
  hold thousands of solves. The model is a list of solve ids; cells read their
  text in `bind`, so delete/undo can never point at the wrong row.
- **Sizes are continuous.** Keep the `core/layout` formulas and apply them
  from `Gdk.Surface::layout` plus the after-paint pass; a breakpoint fires
  only at a structural boundary. Measure **`window.content()`** (the
  breakpoint bin's child, which the Adaptive Preview also shrinks), never the
  `Gtk.Window` size — but never the post-sidebar content area either, or
  docking the sidebar changes the readout font.
- **The window carries the width bands as `Adw.Breakpoint`s** (≤540, 541–800,
  ≥801). They set no property: without a breakpoint the window's
  `Adw.BreakpointBin` reports the child's minimum, which is what stops the
  Adaptive Preview from shrinking it. Every band's `apply` re-runs the layout
  with `layout_in_band`, which stores the band and clamps the width into it —
  the bin has already been given that width, while `content()` still carries
  the old one for a frame. Do not lay out from `unapply`: the old rectangle is
  still current there and would undo the new band's tier.
- **Bundle extra symbolic icons under `data/icons/hicolor/scalable/actions/`.**
  hicolor's index has no `symbolic/actions` directory; only `symbolic/apps` is
  listed (the app icon lives there). "Scalable" is about resolution, not
  colour — a `*-symbolic.svg` is still recoloured by GTK.
- **The app icon's source is `data/io.github.xlucn.PuzzleTimer-project.svg`**
  (Inkscape, 192 × 152 HIG template). It sits outside `data/icons/` because
  `data/meson.build` installs that whole tree and the Windows bundle copies
  `data/icons/hicolor/*`; the project is not installable data. The two SVGs
  under `data/icons/hicolor/{scalable,symbolic}/apps/` are App Icon Preview
  exports — export them to `data/icons` rather than hand-editing them — and
  the PNGs plus `packaging/windows/puzzle-timer.ico` are regenerated from the
  exported SVG afterwards.
- **The desktop entry is named after `platform::meta::APP_ID`**
  (`io.github.xlucn.PuzzleTimer.desktop`), because a window pairs with the
  entry of that basename — Wayland by app id, X11 by `_GTK_APPLICATION_ID`.
  **The icon carries the id too** (`Icon=` and both SVGs), because a Flatpak
  exports an icon out of `/app/share/icons` only under the application id; a
  shorter name installs and runs but shows a generic icon in the sandbox
  launcher. Rename either only together with the id;
  `tests/desktop_entry.rs` checks all three.
- **`data/io.github.xlucn.PuzzleTimer.metainfo.xml` is the app's public
  face** — software centres and Flatseal read the name, developer and version
  from it, and Flatpak shows none of them when the file is absent or its id
  differs. Its newest `<release>` is the version the store displays, so bump
  it with `Cargo.toml`; `tests/metainfo.rs` checks the id, the launchable and
  that release.
- **GTK CSS has no custom properties.** Install a new provider before dropping
  the old one when a preference changes the sheet.
- **A `Gtk.Overlay` child is not counted in the parent's size request.**
  Overlay a spinner/status on the content it annotates; pin a picture's cap
  with a spacer.

## Scramble engine

- **JSC is the default; V8 is the alternative.** Keep the choice inside
  `src/scramble/` (`ScrambleEngine` + `DefaultEngine`), never in `core/` or
  `ui/`. JSC's win is the small executable — measured 2,758,944 B release,
  1,982,432 B stripped, with the engine in the system library. V8's win is
  independence from `webkitgtk-6.0`.
- The bundle is Closure-compiled ES5 and needs the Node-ish shim documented in
  RUST-PORT.md §3: `global`, `process`, `require`, `module`, `console`, plus
  `SCRAMBLE_NOOBST`/`SCRAMBLE_NOOBSS` (not in the bundle) and boa's `substr`
  fallback.
- Seed once when the context is created; call `setGlobal('preScr', …)` before
  a scramble when the preference asks for it; call `getImage` in the same
  round trip as `getScramble`.
- `getImage` answers **`false`** for the 29 types with no drawing rule — bind
  it as a truthy string / optional string, never as a missing value that
  fails the scramble.
- The full 206-type sweep is the health check. Don't run two slow engines
  concurrently; they contend.

## i18n

- `src/locales/en.rs` holds the English values and they are the msgids;
  `po/*.po` translate them, and each `.po` header's `Plural-Forms` decides
  which form a count takes. `tests/i18n_catalogs.rs` is the completeness
  guarantee. Port the v0.3.0 keys and placeholders, not new wording.
- `cargo run --bin i18n_pot` rewrites `po/puzzle-timer.pot` from `en.rs`;
  `msgmerge --update po/<lang>.po po/puzzle-timer.pot` folds the result into a
  translation. Never edit the English in a `.po`.
- The lookup is `platform::i18n` (`setlocale`, `bindtextdomain`, `LANGUAGE`,
  installed into `core::i18n`); `core` stays free of libc and `.mo` files.
  `build.rs` compiles `po/*.po` into `OUT_DIR/locale`, Meson installs
  `$localedir` and bakes it in — `msgfmt` is therefore a build prerequisite.
- Two keys with the same English share one translation: gettext identifies a
  message by its text. Disambiguating takes a `msgctxt`, not a second file.
- `Adw.AboutDialog` release notes are an **AppStream description**: only
  `<p>`, `<ul>`/`<ol>` with `<li>`, `<em>`, `<code>`; an unknown element aborts
  the dialog. Escape user data.
- `Adw.ActionRow:title` parses markup — call `use_markup(false)` *before*
  setting the text (a builder's `.title()` is applied while markup is still
  on), for type names like `3x3x3 Roux - LSE <M, U>` and user session names.
- Scramble group/section names are translated; the ~209 type names stay
  English. Times stay in the core formatter; dates use the locale-aware
  formatter with room around them.

## Release and docs

- **User-visible prose is written by hand.** An agent drafts README,
  CHANGELOG, CONTRIBUTING, BUILD, DESIGN and in-app strings into the file and
  stops: the change stays **uncommitted** until a person has edited and
  approved it. Only a typo, a wrong number or a stale fact may be fixed
  directly. PLAN.md, AGENTS.md and RUST-PORT.md are exempt working documents.
- **CHANGELOG entries say what the user gets**, one clause each, no widget
  names, no measurements, no bold; admit what is still broken. `### Project`
  holds research and process.
- **The licence is stated in four places and they must agree**: `LICENSE`,
  the package metadata (now `Cargo.toml`), the README's `## License`, the
  About dialog. The About enum is `Gtk.License::Gpl30` (*3.0 or later*).
- **Say early that AI/LLM assistance was used**, in the README and in one line
  in the About `comments`.
- **Tags:** cut a stage only when the user calls it:
  bump `Cargo.toml` → cut the changelog → commit → `git tag -a vX.Y.Z -m …` →
  `git push --follow-tags`. Milestone numbers never enter a version.
  **Pushing the `v*` tag also publishes the GitHub release** (see
  `.github/workflows/build.yml`), whose notes are that version's
  `CHANGELOG.md` section — so the changelog has to be cut before the tag, and
  a tag without a section fails the `release` job instead of publishing
  commit subjects.
- **CI builds Linux x86_64 and aarch64 natively** on the `ubuntu-26.04` and
  `ubuntu-26.04-arm` runners: an aarch64 glibc tarball and Flatpaks for both,
  a Debian x86_64 package in Debian testing, and an Alpine aarch64 package
  inside an `alpine:3.24` container on the arm64 runner: no Arch Linux
  container, no cross-compile. A separate native `windows-2025`
  job publishes two x86_64 MSVC per-user installers: the default on V8 and the
  `-lite` build on the in-box `chakra.dll`, both with gvsbuild. The glibc tarball inherits 26.04's glibc floor, while the
  musl tarball links Alpine 3.24's system GTK 4.22, libadwaita 1.9 and
  JavaScriptCore 6; lowering the `gtk4` feature below `v4_22` is what would let
  an older distribution build them. Anything but a `v*` tag is a development
  build: its files carry `-nightly` and the app reports the label as its
  version, which the Flatpak receives through the manifest's `build-options.env`
  because `flatpak-builder` has no `--env`. Local Linux builds are untouched.
- **M16/M17** package the Rust binary for AUR and Flatpak. The Windows x86_64
  installer is built in CI, not a package-manager submission.
  README/BUILD/AppStream work remains hand-written prose, not generated.
- **The Windows installer's entry is a Rust shim, not a script.** `Puzzle Timer.exe`
  (from `src/bin/launcher.rs`, using `src/bin/windows/launch.rs`) sets the GTK
  environment and starts `bin\puzzle-timer.exe`. Never reintroduce a `.cmd` or
  `.ps1` launcher.
- **`packaging/windows/runtime-dlls.txt` is the DLL set the bundle ships**, the
  modules a running bundle actually loads from the gvsbuild `bin`; re-derive it
  after a GTK bump. GTK 4.22 renders SVG icons itself, so librsvg stays out.
  The bundle also ships only the English/Chinese catalogs and the Chinese
  emoji data; the rest of the GTK locale and emoji files are left behind, and
  Adwaita's X11 cursor theme is removed because Windows uses native cursors.

## Commands

- `cargo test` — unit/integration tests, no display needed for `core/`.
- `cargo run` — the app.
- `cargo build --release` — the package binary.
- `cargo fmt` and `cargo clippy --all-targets -- -D warnings` after a change.
- `meson setup builddir --prefix=~/.local --buildtype=release` then
  `meson install -C builddir` — the install path (binary, desktop file,
  icons). Meson never compiles anything itself: `src/meson.build` runs
  `cargo build --locked --bin puzzle-timer`. `builddir/` is gitignored.
- `flatpak-builder --user --install --force-clean
  --state-dir=builddir/flatpak builddir/flatpak-build
  packaging/flatpak/io.github.xlucn.PuzzleTimer.json`
  — the local Flatpak; needs `org.gnome.Sdk//51` plus the rust-stable
  extension, and runs as `flatpak run io.github.xlucn.PuzzleTimer`.
- `cargo run --bin scramble_sweep` — all 206 types through the default JSC
  bridge; expect `206/206` and 177 images. The Windows job runs it with
  `--features v8-engine`.
- `cargo run --bin i18n_pot` — rewrite `po/puzzle-timer.pot` from the English
  catalog after adding or rewording a string; then `msgmerge` it into each
  `po/*.po`.
- `tools/rust-embed/run.sh` — the engine research harness (Node, deno, V8,
  JSC, optionally QuickJS/boa/libnode). It is a probe, not a dependency.
- Node/npm commands belong to the `legacy` branch only; don't add them back.

### Windows build VM (this machine only)

A VirtualBox Windows 11 guest is this machine's way to build the Windows
bundle without CI. The paths and versions below describe one machine and will
differ elsewhere; `.github/workflows/build.yml` remains the authoritative
Windows build, and nothing in the repo or `cargo test` may depend on the VM.

- Guest Additions 7.2.22 is installed. Drive it with
  `VBoxManage guestcontrol Win11 run|copyto|copyfrom --username VBOX
  --passwordfile <file> ...`, not the GUI: keyboard injection is unreliable
  because the guest IME rewrites paths, and clipboard/drag-and-drop are not
  always on. A transient shared folder (`VBoxManage sharedfolder add Win11 …
  --transient`, then `\\VBoxSvr\<name>` in the guest) is the file fallback.
- The guest account is `VBOX`; its password stays out of the repo, in a
  `chmod 600` file passed to `--passwordfile`.
- Toolchain: Rust stable MSVC (`%USERPROFILE%\.cargo\bin`), Visual Studio 2022
  BuildTools (`…\VC\Auxiliary\Build\vcvars64.bat`), and gvsbuild GTK 4 at
  `C:\gtk-build\gtk\x64\release`. `msgfmt.exe` and `pkg-config.exe` are in
  that GTK `bin`; GTK's `lib\pkgconfig` is the only `PKG_CONFIG_PATH`.
- Source copy: `C:\Users\VBOX\cstimer-gtk` (no git on the guest `PATH`). Sync
  it with `git archive` on the host, `copyto`, then
  `tar -xzf … --strip-components=1` in the guest.
- Import `vcvars64.bat` for the MSVC variables, prepend
  `%USERPROFILE%\.cargo\bin` and the GTK `bin` to `PATH`, prepend the GTK
  `lib` and include directories to `LIB`/`INCLUDE`, and set
  `CARGO_TARGET_DIR`. Then use the CI commands:
  `cargo build --locked --release --target x86_64-pc-windows-msvc
  --features v8-engine --bin puzzle-timer`, and for the launcher
  `--features "v8-engine windows-launcher" --bin puzzle-timer-launcher`; the
  lite build swaps `v8-engine` for `chakra-engine`.
- A cache under `%TEMP%` can lose build-script outputs to Windows cleanup
  (`couldn't find …\out\host.rs`). `cargo clean -p <crate>` does not remove
  the host-side build script, so use a fresh target directory.
- Packaging mirrors the workflow's bundle step: the app and launcher, the
  DLLs in `packaging/windows/runtime-dlls.txt`, the share directories, the
  hicolor icons, the `zh_CN` catalog and emoji file, with the launcher named
  `Puzzle Timer.exe`. Use `Compress-Archive` when 7-Zip is absent.

## Verification (manual; never part of `cargo test`)

- **Verify structure and state, not pixels.** `cargo clippy`, `cargo test`, a
  widget-tree or `stderr` dump; then hand the user a short **checkpoint list**
  to confirm visually. Capture only when asked.
- **Drive the app on a nested display** — `Xephyr :99 -screen 1280x800 -ac
  -br`, everything prefixed `DISPLAY=:99`. Synthetic XTEST on the live Wayland
  session summons a consent prompt; start the app detached from the tool call:
  `setsid bash -c 'DISPLAY=:99 GDK_BACKEND=x11 cargo run > LOG 2>&1' &`.
- **Drive by keys, not clicks.** Every action under test gets an accelerator
  first. Pointer gestures are possible with `tools/xtest.py`, but clicks need
  portal approval and fight the user's mouse.
- **Stop the app when the run ends**: `pkill -f 'target/debug/puzzle-timer'`
  (bracket a character if the pattern would match the pkill's own command
  line), and stop Xephyr too. A frozen-looking run is usually a stale capture:
  restart once, believe the log, don't loop.
- **No screenshots or pixel judgments** unless the user asks.

## Out of scope (agreed, do not add unprompted)

Bluetooth smart cubes, virtual cube, solvers, installers, and packaging beyond
**M16** (AUR), **M17** (Flatpak) and the CI-only Windows x86_64 installer.
Stackmat-compatible external timers landed post-M18 for Linux audio input only
(PLAN.md §6 `External timers`); Windows capture and USB-audio adapters stay out
of scope for now. **M19 (Vala)** is on hold by user call 2026-12-24; it is a
full-parity comparison on a branch only — `main` stays Rust, and adopting Vala
is a separate later call. Deb and AppStream metadata remain closed; Flathub
submission is M17's second half, after the local build works.
