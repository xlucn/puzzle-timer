# Design

The current-state architecture of Puzzle Timer and the decisions behind it —
distilled from [PLAN.md](./PLAN.md), which remains the historical record
(every milestone, measurement, and superseded idea lives there).

## The stack

| Choice | Why |
|---|---|
| `gtk4-rs` + `libadwaita` | Native Adwaita UI in Rust; no web stack and no runtime script host |
| `cstimer_module`, vendored and embedded | Official csTimer bundle: 206 WCA-legal scramble types + SVG images, pure JS, GPL-3.0 |
| JavaScriptCore 6 | Runs the bundle from the system library, so the executable stays small; V8 is the Windows default and Chakra is the Windows lite alternative |
| One scramble thread | One 4×4 WCA scramble takes about a second — it must never run on the UI thread |
| `cargo test` over pure core modules | The timer state machine and the statistics math are testable without a display server |
| `Meson` around Cargo | Installs the binary, the desktop file and the icons; Cargo keeps the dependencies, the features and the version |

## The boundary that shapes everything

```
src/
├── main.rs          bootstrap: Adw.Application, stylesheet, window
├── core/            ★ pure Rust — NO gtk4, NO libadwaita, NO JSC, NO IO
│   ├── timer.rs         state machine: idle → holding → ready → running → stopped
│   │                    (+ inspection-ready → inspecting: 15 s → +2, 17 s → DNF)
│   ├── time.rs          formatting, penalty math, DNF-as-∞, inspection clock
│   ├── stats.rs         single/window averages, trimming, spread, PB target
│   ├── charts.rs        histogram bins and trend series for the charts
│   ├── records.rs       PB history per kind (strict improvements only)
│   ├── activity.rs      local-day buckets, streaks, rolling counts
│   ├── calendar.rs      local calendar days through libc's localtime_r/mktime
│   ├── session.rs       Solve & Session models, CRUD, undo, penalties, comments
│   ├── session_library.rs  session index rules: names, ids, order, active, scramble type
│   ├── cs_timer_format.rs  csTimer data-file codec (parse + format, round-trip tested)
│   ├── session_import.rs   parsed file sessions → library entries and seeded Session objects
│   ├── scramble_types.rs   206-type catalogue + group/section structure (data-driven)
│   ├── scramble_feed.rs    prefetch state machine: type switch / advance / ready
│   ├── layout.rs        every size threshold and the adaptive-layout rules
│   ├── i18n.rs          keys, English msgids, the installed lookup, interpolation
│   ├── preferences.rs   Preferences shape, defaults, per-field validation
│   └── json_number.rs   numbers written the way v0.3.0 wrote them
├── scramble/
│   ├── mod.rs           ScrambleEngine trait and the engine this build uses
│   ├── host.rs          shared Node-ish shim, vendored bundle and JSON payload
│   ├── jsc.rs           JavaScriptCore C API host (Linux default)
│   ├── v8_engine.rs     V8 host (Windows default)
│   ├── chakra.rs        JsRT/Chakra host (Windows lite build)
│   └── worker.rs        the thread that owns the context, jobs in and results out
├── platform/            OS and IO only
│   ├── store.rs         atomic JSON persistence in the XDG data dir
│   ├── random.rs        CSPRNG seeding
│   ├── audio.rs         inspection beeps — pre-rendered pulses, fire-and-forget
│   ├── stackmat.rs      audio capture and source listing for external timers
│   ├── transfer.rs      read/write of the file picked in a Gtk.FileDialog
│   ├── date.rs          locale-aware dates through GLib
│   ├── i18n.rs          gettext catalog installation and language selection
│   └── meta.rs          version/license/URLs from Cargo.toml, changelog embedded
├── locales/
│   └── en.rs            the English msgid table: every user-visible string
└── ui/                  GTK widgets — the only place that imports gtk4/libadwaita
```

`src/ui/style.css` sits beside the UI modules and is compiled in. `vendor/`
holds the scramble bundle. `data/` holds the hicolor icon tree (full-colour and symbolic)
and `io.github.xlucn.PuzzleTimer.desktop` (named after the application id, which
is what a window exports and the shell matches). `po/` holds the gettext
catalogs: `LINGUAS` lists
the languages, `puzzle-timer.pot` is generated from `locales/en.rs`, and each
`.po` is hand-maintained. `docs/` holds the README's screenshot:
documentation, not something an install ships.

Three rules fall out of this split, and they are the ones most worth not
breaking:

1. **`core/` imports neither GTK nor the filesystem.** This keeps the
   timer/stats/session logic unit-testable without a display server, and it is
   the insurance policy: the engine can change, the UI can be rebuilt, and the
   maths and its tests stay put.
2. **OS-specific code lives in `src/platform/`, and the JS engine in
   `src/scramble/`.** Persistence, randomness, audio, file transfer, dates and
   the JavaScriptCore host are all quarantined there.
3. **Only `src/ui/` touches `gtk4` or `libadwaita`.** Widgets talk to `core`
   through plain data and callbacks.

## The key decisions

- **Timing precision.** Start and stop are captured with
  `glib::monotonic_time()` (µs) inside the handler, never in a paint callback.
  Display is formatting an interval, refreshed on a 16 ms tick while running,
  and the tick only exists while there is something to animate. Hold-Space
  logic tracks held keys locally because GTK4 exposes no auto-repeat.
- **Scramble prefetch, one thread.** A dedicated thread creates the
  JavaScriptCore context and owns it for the life of the process; JSC contexts
  are neither `Send` nor `Sync`. The UI hands it plain requests over a channel
  and drains results with `glib::spawn_future_local`, so a slow scramble never
  blocks the window and no JS is evaluated from the main thread. The *next*
  scramble is generated while the user solves, so it is ready the instant they
  finish; the feed is a pure state machine (`core/scramble_feed.rs`).
- **The engine is replaceable.** `ScrambleEngine` in `src/scramble/mod.rs`
  names the two operations the app needs (seed, generate). JSC is the Linux
  default because it links the system library and keeps the binary small; V8
  is the Windows default and Chakra is the Windows lite build. The choice
  stays inside `src/scramble/` and changes nothing in `core/` or `ui/`.
- **The vendored bundle is evaluated, never ported.** The host shim provides
  the Node-ish globals the bundle expects, plus csTimer's
  `SCRAMBLE_NOOBST`/`SCRAMBLE_NOOBSS` tables. A scramble and its diagram are
  one round trip, and `getImage` answering `false` for a type with no drawing
  rule is a normal result, not an error.
- **Native adaptive layout — not a copy of the csTimer webpage.** The window
  uses `Adw.OverlaySplitView` (solve list as a sidebar that becomes a drawer
  on narrow windows), `Adw.Dialog`/`Adw.PreferencesDialog` for secondary UI,
  `Adw.ToastOverlay` for undo and notices, and `Adw.StatusPage` for empty
  states.
  Every size rule lives in `core/layout.rs` as pure functions; `src/ui/` only
  measures and applies. The readout, the scramble text, the scramble slot and
  the diagram box are continuous functions of the window — no size tiers — and
  the structural decisions stay discrete: the selectors' own row at ≤540, the
  sidebar's drawer at ≤800, and the timer/diagram arrangement selected by fit.
  The picture's box follows the window's area (√(width × height)) rather than
  one side, so a portrait and a landscape window of the same size show it at
  the same size. Size
  preferences *scale* those numbers, they never replace them. Resizes come
  from `Gdk.Surface::layout` and the after-paint pass (a breakpoint only fires
  on a boundary crossing), and the sizes read the window, so docking the
  sidebar never changes the font. Below the scramble, the timer and diagram
  use two rows whenever the remaining height fits both; otherwise they use two
  columns if the diagram still fits at its minimum width. When neither
  arrangement fits, the diagram is shed (a zero cap, not a smaller constant)
  rather than letting it sit on the timer. Placement uses the base size curves,
  not the user's scale preferences. Its SVG is parsed once and drawn into a
  pinned box, so resizing never re-parses a picture.
- **`Gtk.ColumnView`, not `Gtk.ListBox`.** A session can hold thousands of
  solves; ColumnView is virtualized and only builds the rows on screen. The
  model is a list of solve *ids*, and each row's display text is computed once
  per rebuild, so a delete (and its undo) can never point at the wrong row.
- **One JSON file per session, atomic writes.** Sessions live under the
  platform's user-data dir; each write goes to a temp file and is renamed into
  place, debounced, with `flush()` on quit. Unreadable files are quarantined,
  never overwritten, and files that cannot be moved aside stay protected from
  later saves. Failed writes keep their queued data for retry, log the path and
  error, and raise a save-failure toast. Files keep the exact v0.3.0 shape,
  down to key order and numbers without a fractional part, so an existing data
  directory is read as it was written.
- **Deletions are always undoable.** Removal is two-phase (`remove()` records
  the index, `restore()` puts it back), surfaced as one undo toast per batch.
  There is deliberately no `Ctrl+Z` — a shortcut that deletes a record is not
  intuitive; the toast is the undo.
- **WCA inspection is a timer state, not a side feature.** The first press
  turns the readout green (`inspection-ready`) without a hold; its release
  starts the 15 s countdown (graded `+2` at 15 s, `DNF` at 17 s), and the
  second press-hold-release starts the solve. Cues at 8 s and 12 s fire
  exactly once each per inspection. Esc cancels.
- **Touch mirrors the keyboard where it can.** The main content view's
  `Gtk.GestureClick` emits the same `keyDown`/`keyUp` calls Space does — the
  whole area under the bars, not just the digits, is the start key — and the
  countdown's Cancel button in the header takes Escape's path — so there is
  exactly one state machine, one deletion path, and one undo, whatever the
  input device. Touch is always accepted; mouse control is opt-in, so a stray
  click cannot arm a solve by default. From the first press until the timer
  stops, the scramble, hints, averages, bottom bar and solve list hide; the
  list's header toggle and the diagram toggle grey out, while the header
  itself stays. The list's previous open/closed state returns when the timer
  is idle or stopped. Ctrl+B and Ctrl+S are inert while the timer owns the
  view. The solve list keeps GTK's own Ctrl/Shift-click multi-select; touch has
  no modifier, so the list carries no touch gesture of its own. Deletion has no
  gesture either: a swipe gives no visible hint that it exists, so it stays on
  the footer's Delete button.
- **External timers are audio input, not serial.** `core/stackmat.rs` decodes
  the 1200-baud stream from mono PCM; `platform/stackmat.rs` lists capture
  sources, starts a recorder and tears it down on drop. Keyboard, mouse and
  touch controls stay active until a valid packet is decoded. After three
  seconds without a packet the app falls back to local controls with a
  no-signal toast, and resumes external mode when packets return while the
  local timer is idle or stopped. A running external solve is abandoned if
  capture stops, while a stopped result stays visible. The recorder is stopped
  when the window closes or quits. Windows capture and USB-audio adapters are
  not supported.
- **One version, one place.** The app version comes from `Cargo.toml` via
  `env!("CARGO_PKG_VERSION")`, never a literal. The About dialog parses its
  release notes from the embedded `CHANGELOG.md`.
- **i18n is gettext over one English table.** `src/locales/en.rs` holds every
  English string and those strings *are* the msgids; `po/*.po` translate them,
  `msgfmt` compiles them, and the lookup is installed into `core` at startup,
  so `core` stays free of libc and files. The `.po` header's plural rule picks
  the form of a count, and the `language` preference is applied before any
  widget is built, so changing it needs a restart. Completeness is
  `tests/i18n_catalogs.rs`, not the compiler: gettext would quietly fall back
  to English.

## csTimer compatibility

The format is a pure codec (`src/core/cs_timer_format.rs`, round-trip tested);
`src/core/session_import.rs` turns parsed sessions into library entries and
seeds their `Session` objects before the library announces them. Only the
file dialogs and the toasts are UI. Two findings from csTimer's own source
shape the export: a file carrying `properties` makes csTimer clear its
`localStorage`, and importing into csTimer **overwrites** sessions rather than
merging — so an export must carry `properties = { sessionN, sessionData }`,
and importing into csTimer is a *restore*, not an append. Importing *from*
csTimer is the safe direction.

## Licensing

GPL-3.0-or-later, required by `cstimer_module` and by the rule for porting
csTimer's GPL source: **the math, not the DOM** (statistics rules, the
data-file format, chart math). It is compatible with GTK/libadwaita (LGPL),
the gtk-rs bindings (MIT) and JavaScriptCore (LGPL-2.1). csTimer and
`cstimer_module` are credited in the About dialog.
