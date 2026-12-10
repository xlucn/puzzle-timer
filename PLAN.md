# Puzzle Timer — implementation plan

A native Linux cube timer that works like <https://cstimer.net/>, built with
GTK4 + libadwaita via node-gtk. This is the durable plan and the handoff
artifact between sessions. **It is ~140 KB: read it by section, never end to
end.** `§6` is most of it, and the `M0`–`M6` log there is history, not a task
list.

- **Cold start:** §7 → *Where things stand*, the milestone table at the top of
  §6, then the one `###` block for the current milestone. Nothing else.
- **A rule cited by number:** `decision N` in §4 is the numbering source
  comments and `AGENTS.md` use (`decision 15` = touch).
- **A measurement:** §5. **History:** the landed blocks in §6, on demand.
- **Jump:** `grep -n '^## ' PLAN.md` for sections, `grep -n '^### M'` for
  milestones, `grep -n 'decision N'` for a decision.
- §1–§3 are short: scope, stack, module boundaries.

---

## 1. Scope

**MVP (M0–M5):** timers, scrambles, sessions, statistics.

**Scheduled (M7–M19, decided 2026-10-05; M16 added 2026-10-06, M8 added
2026-10-10, M18/M19 added 2026-11-10; queue reordered 2026-10-16, then again
on 2026-11-10).** The queue is now **M18, M16, M17 and M19**: M18 is the Rust
port, M16 and M17 package the Rust app, and M19 is the Vala comparison the
user asked for after Rust. `v0.3.0` landed on 2026-11-10 as the last
TypeScript/node-gtk release; that tree is frozen on branch `legacy` and is no
longer developed. M13 landed 2026-10-22 as `0.1.0`, M15 on 2026-10-31 as a
viable phone verdict, M8/M9/M10 on 2026-11-06, M11 on 2026-11-08 and M12 on
2026-11-10. M14 (touch) landed on 2026-10-23, M7 (size preferences) on
2026-10-28.
Numbers are stable identifiers, not queue positions (§6). Three of the
adjacencies are dependencies rather than preferences: i18n lands ahead of
every string-heavy feature, so those are written translated instead of swept
afterwards; M13 came before M16 because an AUR package needs a name, an icon
and a tag to point at; and the port (M18) comes before the packages because
packaging the temporary Node runtime was only ever a stopgap.

- **M13 — release readiness (landed 2026-10-22).** Versioning from
  `package.json` through `platform/meta.ts`, a CHANGELOG for every tagged
  stage, an About dialog that matches reality (version, repository, issue
  URL, release notes parsed from the changelog, `GPL_3_0`), a README written
  by the author that states plainly how AI/LLM assistance was used, a
  hand-drawn icon with a symbolic variant, the public name **Puzzle Timer**,
  the app id `io.github.xlucn.PuzzleTimer`, and the `v0.1.0` tag — see §6
  M13 and §7.
- **M14 — touch input, and the narrow-window leftovers (landed 2026-10-23).**
  A solve starts with a finger or a click-and-hold, not only with Space:
  touch-hold anywhere in the main content mirrors Space exactly (decision
  15), inspection gained its missing cancel button in the header, the
  scramble and bottom bar clear away while inspecting or solving, and the
  **360×360 diagram/timer overlap** was re-measured and fixed — it
  was real below 640 px wide, and the layout now sheds the picture there (see
  §6 M14).
- **M15 — phone runtime (landed 2026-10-31 — viable).** Tested on a Nura edge
  phone (postmarketOS/Alpine, aarch64, musl, Phosh): Node 24 + `tsx` +
  `node-gtk`, GTK 4.24 / libadwaita 1.10, audio through `paplay`, and the full
  touch checklist pass. The verdict is in §6; it reopened packaging as a
  scoped Alpine package, which the user replaced with Flatpak on 2026-11-18
  (§6 M17). M16's AUR slice was already open.
- **M7 — size preferences (landed 2026-10-28).** Timer readout, scramble text
  and scramble diagram sizes, each a *scale* handed to `layoutFor()` rather
  than a replacement for its own numbers (decision 14). The sizes it scales
  are now continuous functions of the window (decision 16).
- **M8 — scramble type options.** csTimer's per-type controls: the scramble
  **length / count** (number of scrambles for MBLD, move counts for
  random-move types), **neutral orientation**, **pre-scramble** rotations and
  the `444wca → 444m` fast alias. The **case filter is documented as blocked
  upstream** — `cstimer_module` does not export `getExtra`/`rndState`, so it
  would take an upstream change or a re-implementation of the case-filter
  tables. Independent of every other milestone; evidence and design calls in
  §6.
- **M9 — i18n (landed 2026-11-06, gettext since 2026-11-15).** A `t()` over
  gettext catalogs: `src/locales/en.rs` is the source of truth and its values
  are the msgids, `po/*.po` translate them, and a test proves completeness.
  A `language` preference (`system | en | zh-CN`, restart to apply); counts
  take the form the `.po` header's plural rule asks for.
- **M10 — csTimer-compatible import/export (landed 2026-11-06).** One JSON
  codec, both directions (was "dropped as not needed" on 2026-09-30;
  reinstated by decision 2026-10-05). Format evidence in §5, decisions 11–12
  in §4.
- **M11 — records and statistics (landed 2026-11-08).** PB history (value,
  date, how long it stood), σ / best / worst / range, ao50/ao100/ao1000,
  per-day activity (solves/day, current + longest streak, best day), in a
  three-tab Statistics dialog (`Adw.ViewStack`).
- **M12 — charts (landed 2026-11-10).** Time distribution and trend, with
  the math in `core/charts.ts` ported from csTimer's `src/js/stats/trend.js`
  and `src/js/stats/distribution.js` (GPL — port the math, not the DOM), and
  `Gtk.DrawingArea` + Cairo line/bar drawing in `ui/charts.ts`. Stats already
  live in `core/`, so the charts are rendering-only on top.
- **M16 — AUR package (Rust).** `packaging/aur/PKGBUILD` for
  **`puzzle-timer-git`**, tracking `main` and built through Meson so the
  desktop entry, icons and gettext catalogs install with it, depending on the
  system JavaScriptCore. No Node, no node-gyp, no ABI-specific binding, no
  launcher that has to `cd` first. **Landed 2026-11-16**; pushing it to the
  AUR is the user's step, and a release package is the next tag's job. The
  dependency trade-off is in §6.
- **M17 — Flatpak (opened 2026-10-31 by M15; repurposed 2026-11-18).**
  Originally an aarch64 `apk` for the phone M15 proved; the user dropped
  Alpine and put **Flatpak** in the slot instead — a local build against
  `org.gnome.Platform//51` first, Flathub later. The runtime carries GTK 4.24,
  libadwaita 1.9 and JavaScriptCore 6, so the sandbox needs no bundled engine,
  which is the same trade-off the AUR package makes against Arch's
  `webkitgtk-6.0`. Details in §6.
- **M18 — Rust port (scheduled 2026-11-10).** Rewrite the app in Rust with
  `gtk4-rs`/`libadwaita-rs`, keep `cstimer_module` by embedding it in
  JavaScriptCore rather than porting it, and reach byte-for-byte feature
  parity with v0.3.0 on the same data files. This is the milestone that
  retires the temporary Node stage; §6 has the port surface, the module
  boundary and the engine decision.
- **M19 — Vala comparison (scheduled after M18/M16/M17, 2026-11-10).** Build
  the same vertical slice in Vala, with JSC through the installed vapi, and
  compare the two ports on porting effort, build and package size,
  maintainability and runtime behaviour. It is a comparison, not a promise to
  ship Vala; if Vala wins, it reopens M16/M17 rather than running a second
  app forever. Evidence and the module probe are in
  [RUST-PORT.md](./RUST-PORT.md) §10.

**Explicitly out of scope for now:**
- Bluetooth smart cube support (decided: not in v1)
- Virtual cube, solvers, batch generators, cross-session stats
- Packaging/distribution (personal use only for now) — **two exceptions:**
  an AUR package, scheduled as M16 (decided 2026-10-06), and a Flatpak, which
  M17 carries since 2026-11-18 (it was an Alpine package from M15 until the
  user swapped it). Deb and AppStream *publishing* stay closed; the metainfo
  file Flathub requires is M17's second half.

**Long-term goals (added by decision, not scheduled):**
- **Stackmat support** — `serialport` npm package + udev rule; protocol logic
  ported from csTimer's `src/js/hardware/stackmat.js` (GPL). Input source
  feeds `core/timer.ts`, so it is purely additive.

---

## 2. Stack decision (resolved)

| Choice | Verdict |
|---|---|
| `gtk4-rs` + `libadwaita-rs` + JSC | **Chosen for the port (M18, 2026-11-10).** Native Rust; the installed `gtk4` 0.11.5 binds GTK 4.24 and `libadwaita` 0.9.2 binds libadwaita 1.9 APIs (the 1.10-only accessors are unused). JSC 2.54 embeds `cstimer_module` with no Node runtime and a small binary. |
| `node-gtk` + libadwaita | **Legacy.** Chosen for v0.3.0 and frozen there on branch `legacy`; the temporary stage M18 replaces. Active (last push 2026-07), Adwaita first-class, TypeScript scaffold, CSS hot-reload, prebuilds for Node 22/24/26. |
| `cstimer_module` npm | **Chosen, still.** Official (author `cs0x7f`), v0.1.5 released 2026-02, pure JS, GPL-3.0, 206 scramble types + SVG images. M18 vendors the same bundle and embeds it in JSC instead of installing the npm package. |
| Vala + JSC | **M19 comparison (full parity, branch only).** A second, later port with the installed vapi, measured against Rust; `main` stays Rust after it. See [RUST-PORT.md](./RUST-PORT.md) §10. |
| GJS (GNOME's JS runtime) | **Rejected**, despite better long-term maintainability (GNOME-backed, no ABI churn). See evidence in §5. |
| Electron / WebView wrapper | Rejected — user wants native GTK only, no web stack. |
| Python + PyGObject / Rust | Rejected — awkward fit for the JS scramble module. **Revisited 2026-10-08:** embedding the module in a Rust JS engine works and is byte-identical across 206 types, so Rust is no longer ruled out on *this* ground — see [RUST-PORT.md](./RUST-PORT.md). Python alone stays rejected (measured ~190× slower). **Rust chosen 2026-11-10.** |

**License:** GPL-3.0-or-later (LICENSE file). Required by `cstimer_module` and
permitted for porting
csTimer's GPL source. Compatible with GTK/Libadwaita (LGPL) and node-gtk (MIT).

---

## 3. Architecture

> **Main is the Rust port since 2026-11-10 (M18).** The tree below describes
> the v0.3.0 node-gtk app, preserved on branch `legacy`; M18 replaces it
> module by module in the same directories. The boundaries are the part that
> carries over: pure core, platform/IO, UI-only GTK, and a scramble worker
> that never runs on the main thread.

```
src/
├── main.ts              bootstrap: Adw.Application, window, header, actions
├── core/                ★ pure TypeScript — NO `gi:`, NO Node APIs
│   ├── timer.ts          state machine: idle → holding → ready → running → stopped
│   │                     (+ WCA inspection: 15 s → +2, 17 s → DNF, splits)
│   ├── time.ts           formatting, penalty math, DNF-as-∞, inspection clock
│   ├── stats.ts          ao5/ao12/mo3/aoX trimming, best single/avg, PB target
│   ├── session.ts        Solve & Session models, CRUD, undo, penalties, comments
│   ├── sessionLibrary.ts session index rules: names, ids, active, scramble type
│   ├── scrambleTypes.ts  206-type catalogue + 44-group menu (data-driven)
│   ├── scrambleFeed.ts   prefetch state machine: type switch / advance / ready
│   └── preferences.ts    Preferences shape, defaults, per-field validation
├── scramble/
│   ├── worker.ts         worker_threads host for cstimer_module
│   ├── protocol.ts       typed request/response messages worker ↔ main
│   ├── cstimerLang.ts    type-id → cstimer_module language-table mapping
│   └── service.ts        prefetch queue — next scramble is always warm
├── platform/
│   ├── store.ts          atomic JSON persistence in XDG data dir (Node fs)
│   ├── random.ts         CSPRNG seeding (crypto.getRandomValues)
│   └── audio.ts          inspection beeps — pre-rendered C6 WAV pulses played
│                         fire-and-forget: pw-play → paplay → gst → aplay
├── ui/                   GTK widgets only; talks to core via callbacks
│   ├── timerLabel.ts     monospace digits; gray/red/green/white + inspection
│   ├── scrambleTypeButton.ts  header: icon-only type chooser button (J)
│   ├── scrambleTypeTitle.ts   header: Adw.WindowTitle — category / type
│   ├── scrambleTypePicker.ts  shared Adw.Dialog chooser (opened by one button)
│   ├── scramblePanel.ts  scramble text + Gtk.Picture diagram (docked)
│   ├── timesList.ts      Gtk.ColumnView of solves
│   ├── statsStrip.ts     ao5/ao12 line under the timer
│   ├── statsPanel.ts     statistics (Adw.Dialog)
│   ├── sessionMenu.ts    session radio-menu (Gtk.MenuButton + Gio.Menu)
│   ├── shortcuts.ts      Adw.ShortcutsDialog (built fresh on app.shortcuts)
│   ├── preferences.ts    Adw.PreferencesDialog: Timer / Appearance / Scramble
│   └── stringExpression.ts  makeStringExpression() — string search (decision 10; the
│                         Preferences ComboRow dropped it 2026-10-06, see decision 10)
```

### Why the boundary matters
- `core/` purity makes the timer state machine and stats math testable with
  Vitest without a display server.
- It is also the insurance policy: if node-gtk ever becomes unmaintainable
  (single maintainer, per-Node-major prebuilds), a GJS port would touch only
  `ui/` + `platform/` + `scramble/`, carrying `core/` and its tests untouched.

---

## 4. Key technical decisions

1. **Timing precision** — capture start/stop with `GLib.get_monotonic_time()`
   (µs) inside the key handler, never in the paint callback. Display is just
   formatting an interval, refreshed on a 16 ms `GLib.timeout_add` while
   running. csTimer itself only shows milliseconds, so this is parity.

2. **Hold-space logic** — GTK4 does not expose keyboard auto-repeat, so track
   held keys locally and ignore repeat presses. Configurable hold threshold
   before the timer turns green (csTimer's "time of keeping space down").

3. **Scramble prefetch** — worker thread + queue. Generate the *next* scramble
   while the user is solving so it is ready the instant they finish.

4. **Native layout (not the csTimer webpage layout):**
   - `Adw.OverlaySplitView`: solve list as a sliding sidebar over the content,
     auto-collapsing on narrow windows.
   - Center column: scramble text (monospace, display only — copy lives on
     the header's copy button, `Ctrl+C`) → big timer →
     ao5/ao12 label strip.
   - Two headers (layout F, 2026-10-01): the **sidebar's** header carries
     the app name and the app menu (About / Keyboard Shortcuts / Quit),
     with the session switch as a row under it; the **content** header
     carries the sidebar toggle, the scramble type button (two dropdowns
     until 2026-10-04),
     refresh and an app-functions menu (empty until M4+ fills it).
   - Statistics in an `Adw.Dialog`; settings in `Adw.PreferencesDialog`.
   - `Adw.ToastOverlay` for undo ("Solve deleted [Undo]"), `Adw.StatusPage`
     for the empty state.

5. **`Gtk.ColumnView`, not `Gtk.ListBox`** — ListBox builds every row and a
   session can hold thousands of solves; ColumnView is virtualized.

6. **Storage** — one JSON file per session under `GLib.get_user_data_dir()`,
   atomic write (temp file + rename) after each solve, debounced. Revisit only
   if profiling shows a problem (`node:sqlite` is built into Node).

7. **Where per-solve actions live — the toolbar, not a context menu.**
   Select row(s) and act from the footer bar under the list (a
   `Gtk.ActionBar` revealed on selection); M4 puts `+2`, `DNF`, comment and
   delete there, acting on the whole multi-row selection. Deliberately **no
   `Ctrl+Z`**: a shortcut that *deletes* a record is not intuitive (user
   call, 2026-10-01) — deletions are undone from their toast instead. The
   other csTimer-parity shortcuts stay: `Ctrl+1/2/3` = OK/+2/DNF on the
   latest solve, `Alt+1-7` scramble types.

8. **SVG scramble images** — GTK4 has no SVG support; use `Rsvg-2.0` via GI
   → `Gtk.Picture` (typelib confirmed present on this machine).
   **Superseded 2026-10-08 (user call)**: the machine is on GTK 4.24, and
   `Gtk.Svg` (since 4.22) renders in-process — crisper at any scale, ~2-3×
   faster to load (measured 0.6-2.9ms vs 1.9-8.2ms per image), and it drops
   the Rsvg/GdkPixbuf imports and the `Rsvg-2.0` typelib from
   `generate-types`. The tier caps first moved into the SVG's rewritten
   viewport (probe: a Gtk.Picture size request only raises the minimum — the
   paintable's intrinsic size wins, so requests cannot enforce the cap);
   **decision 16** replaced that with a pinned box — the SVG is parsed once at
   its own size and the box's spacer carries the cap, so a resize re-parses
   nothing.
   Caveat found by probe: a few types (megaminx, FTO, multi-blind relays)
   carry CSS that Gtk.Svg's minimal style support declines — the image still
   renders, with warnings on stderr; visually verify those three.

9. **Wayland** — no global key grabs. Hold-space works only while the window
   is focused (same as csTimer in a browser tab). GlobalShortcuts portal is a
   possible later addition, not in MVP.

10. **Scramble-type selector — two dropdowns, not one searchable list.**
    *Superseded for the header on 2026-10-04* — the header showed one
    ellipsizing button (`scrambleTypeButton.ts`; icon-only with the text in
    an `Adw.WindowTitle` since 2026-10-08) — but the reasoning and the
    search gotcha still stand for any `Gtk.DropDown` holding strings, and the
    Preferences `ComboRow` is one. Mirrors
    csTimer's own two-level menu: 44 categories → plain type names (names are
    unique *within* a group, verified — 0 intra-group duplicates, so no
    `group · name` prefixes needed). GTK search gotcha: `Gtk.DropDown`'s search
    is a no-op unless an `expression` is set — `newFromStrings()` passes NULL
    and `set_enable_search(true)` alone silently does nothing. Setting the
    `expression` *property* from node-gtk aborts the process
    (`Unhandled GValue type: GtkExpression`), so build it in the constructor:
    `Gtk.DropDown.new(model, Gtk.PropertyExpression.new(GObject.typeFromName('GtkStringObject'), null, 'string'))`,
    plus `setSearchMatchMode(SUBSTRING)` (the default PREFIX misses "roux" in
    "3x3x3 Roux"). Swapping a level-2 model from JS resets `selected` → 0 and
    emits `notify::selected`; guard the callback while swapping.
    *Amended 2026-10-06* — only half of this was ever load-bearing. The
    Preferences `ComboRow` no longer sets an expression: rendered side by
    side, with and without, it drew an identical selected label and an
    identical popover (GTK 4.22.5 / libadwaita 1.9.4), so "the default
    factory has nothing to show" was wrong for *display* — what needs the
    expression is *search* (ComboRow: "Search requires
    AdwComboRow:expression to be set"). `tools/prefs_probe.mjs` now asserts
    the label renders, the tripwire for a libadwaita release that stops
    doing it; `stringExpression.ts` stays for the searchable dropdowns
    (shrink_demo A/A2).

11. **i18n — gettext over one English msgid table.**
    `src/locales/en.rs` exports the message table, and those values *are* the
    msgids: `po/*.po` translate them, `msgfmt` compiles them, `build.rs` runs
    it during `cargo build`. The lookup is installed into `src/core/i18n.rs`
    from `src/platform/i18n.rs` (`setlocale`, `bindtextdomain`, `LANGUAGE`),
    so `core/` stays pure (rule 1): no libc, no `.mo`, and `t()` is
    unit-testable with a stand-in lookup. Completeness moves from the compiler
    to `tests/i18n_catalogs.rs` — every key translated, no placeholder lost,
    template in step — because gettext's fallback to the msgid would otherwise
    ship English. Each `.po` header's `Plural-Forms` decides the form of a
    count, which hand-written plural matches cannot do for a language with
    more than two. The runtime is still a module-level lookup plus
    `t(key, params)`, deliberately *not* a translator object threaded through
    every widget factory (that would touch every call site for no testability
    gain). The language lives in `Preferences` and applies at **startup**:
    headers and menus are built once, so changing it shows a "restart to
    apply" toast instead of a live re-render. English duplicates share a
    translation — gettext identifies a message by its text, not by our key.

12. **csTimer file compatibility — a pure codec, and what the export must
    contain.** Parsing and serialising live in `src/core/csTimerFormat.ts`
    (pure, round-trip tested); only the file chooser and the toast are UI.
    Two findings from reading csTimer's `export.js` and `lib/storage.js`
    shape the export: `loadData()` runs `localStorage.clear()` when the file
    has a `properties` key, and `storage.importAll()` **overwrites** slots
    `1…sessionN` rather than merging — so importing into csTimer is a
    **restore**, not an append. Our export carries
    `properties = { sessionN, sessionData }`; a real csTimer export (measured
    2026-11-07) carried no `sessionN` even with all 15 session keys, so
    csTimer derives the count — `sessionData` is the load-bearing half and
    the count is belt-and-braces. csTimer resets its own settings to defaults
    in that case; there is no way to preserve settings we were never given,
    and exporting adds no warning step — the save dialog is the whole flow.
    Import *from* csTimer is the safe direction and creates one new session
    per file session (`SessionLibrary` already dedupes names).

13. **Statistics growth — one incremental sorted window, not repeated sorts.**
    `bestWindow()` used to sort every window it inspected; adding ao1000
    would have meant ~40 M comparisons over a few thousand solves, and
    `sessionStats()` runs on dialog open, where a 0.5 s freeze is not
    acceptable. M11 replaced it with an **incrementally maintained sorted
    window**: binary-search insert/remove, and the trimmed mean read off
    running sums in O(1) (`meanWindow` stays the plain-array reference the
    tests speak to). Measured on 50 000 solves: `sessionStats()` 68 ms, all
    seven PB histories 29 ms, activity 11 ms. Charts (M12) keep the split the
    rest of the app uses — binning and series math in `core/`, drawing in
    `ui/` — and no Cairo text (rule 6), so axis labels are
    `Gtk.Label`/Pango overlays.

14. **Size preferences scale the layout's own numbers, they never replace
    them.** Three new
    preferences — timer readout, scramble text, scramble diagram — each a
    multiplier clamped by `normalizePreferences`. `layoutFor()` takes them and
    applies them to its *own* outputs, so `src/core/layout.ts` stays the only
    file that may hold a threshold (the rule its header already states): the
    layout keeps deciding relative growth and the no-clip invariant, and a
    preference only changes how much of it the user gets. What the scales do
    to each output — timer px = the layout's size × scale;
    `scrambleChars` = base ÷ text scale, because a bigger font fits fewer
    characters in the same width, while `scrambleMaxHeight` (px) × scale
    because the same lines are taller; `diagramMax*` × scale. Two
    implementation notes, as landed: the scales are applied *after* the
    layout is finished (**decision 16** replaced the tiers with one curve,
    which the same "scale it last" rule survives), and the bases live in
    `layout.ts`, so
    `src/ui/` is handed px rather than owning a class per size; GTK4 CSS has
    no custom properties, so `src/ui/fontSize.ts` keeps one inline sheet per
    dynamic selector, installing the new one before removing the old. And
    `scramblePanel.ts` no longer keeps a cap of its own — its caps start
    unset and every layout pass fills them from the curve, because a third
    source of diagram size would be a bug waiting to happen.

15. **Touch is the same input model as the keyboard, not a second one.**
    `Timer` already speaks strings: `keyDown('space', now)` / `keyUp('space',
    now)` is what Space does and `keyDown('escape', now)` is what cancels an
    inspection. A `Gtk.GestureClick` on the main content view emits *those
    same calls*, so
    the hold threshold, the inspection countdown, the +2/DNF grading and the
    "a press while running stops the solve" rule carry over with **no new
    state-machine code and no second set of timings to keep in step**. The
    guards the keyboard path already has must be mirrored — a focused text
    entry owns the press, and press-while-running outranks everything else.
    The list keeps GTK's own Ctrl/Shift-click multi-select: touch has no
    modifier, and a custom toggle was not worth its code. Deletion stays on
    the footer's Delete button and its two-step `remove()`/`restore()` undo
    toast, so there stays exactly one deletion path and one undo. Mouse and
    touch share
    `Gtk.GestureClick`, which is why this also gives a desktop user
    click-and-hold to start — a behaviour change worth knowing about before
    it ships, not a side effect to discover after.

16. **Sizes are one continuous function of the window; only structure stays
    tiered** (supersedes the size half of the tier model; the structural
    bands remain). The five width bands stepped the readout at 480/1200/1600
    and drove every cap from a tier table, so a resize jumped and every new
    size meant a new band. Now `layoutFor()` computes the readout as
    `96 × (width/900)^0.55`, clamped by `0.22 × height` and into [72, 224]
    (floor 72 = the no-clip floor measured at the window floor; 96 at 900
    keeps the default window's size; 4K lands ~213), the scramble text is a
    share of that readout (18/96, i.e. 18 px at 900) floored at the 18 px it
    was fixed at before the curve, so a phone keeps a readable size, and
    capped by the readout's 224 (42 px); the scramble slot is
    `0.25 × height` clamped to [90, 240] and
    the diagram box is `0.3 × √(width × height)` tall (floored at 90) — the
    window's linear size, i.e. the square root of its area, so a portrait and
    a landscape window of the same area get the same picture and rotating the
    window cannot change it — and as wide as that height times the widest
    diagram shape (2.1), with no upper cap. Two clamps keep it fitting: a
    window more than 2.25:1 is held to `0.45 × height` (the area rule asks for
    more room than the lower area has), and the wide copy stops where the
    readout's own width (2.5 em of `timerPx`), the split view's minimum
    sidebar (240) and the box's end margin (16) begin, so a 2:1 picture cannot
    outgrow the window beside the timer. The stacked copy is clamped to the
    content width minus 48, and the panel trims the width request to the
    on-screen picture's own aspect so a 4:3 diagram does not reserve a 2:1
    column. *(2026-11-01, user call: the wide picture was smaller than a
    tall-narrow one on a smaller window — the width used to be
    `0.2 × window width`, a width rule for a box whose picture is
    height-bound, so a 2:1 diagram was clipped beside the timer. The height
    rule that replaced it made a rotated window differ — 640×360 got 108 px
    and 360×640 got 189 — so the size moved to the window's area. The 260 cap
    went the same day, on request: a big window keeps growing the picture.)*
    `BREAKPOINTS` keeps
    only `selectorRowMax`
    (540), `drawerMax` (800, plus a height-only `shortMax` for shedding the
    diagram) and the floor. Sizes read the **window**, never the measured
    content area — otherwise Ctrl+B docking the sidebar would change the
    font. Consequences, as landed: two breakpoints instead of five
    (`breakpoint_probe` walks both, 4 applies / 4 unapplies over 6 steps);
    the `[layout]` line is debounced 150 ms so a drag reports once instead of
    once per pixel; and `scramblePanel` parses each SVG **once** at its own
    size and pins the box with `Gtk.Overlay` + a spacer (overlay children do
    not count in the size request), so a resize re-parses nothing —
    `Gtk.Svg` rasterizes at paint time (`tools/diagram_box_probe.mjs`). The
    parse is accepted when the paintable's whole-px size is the declared size
    floored/ceiled/rounded: 74 of the 177 images declare fractional
    dimensions (4x4 is 526×392.667) and an exact comparison hid them all.

---

## 5. Research evidence (measured, not assumed)

### System environment (verified on this machine)
| Item | Value |
|---|---|
| GTK4 | 4.22.5 |
| libadwaita | 1.9.4 (has OverlaySplitView, Adw.Dialog, PreferencesDialog) |
| Typelibs present | Gtk-4.0, Adw-1, Rsvg-2.0, Gst-1.0 (full GStreamer), Pango, Gio, GLib |
| Node | v26.10.0 (node-gtk ships a Node 26 prebuild) |
| GJS | 1.88.1 installed (used for the comparison below) |

Nothing needs to be installed before starting.

### `cstimer_module` (v0.1.5, tested locally)
- Full API surface: `getScrambleTypes`, `getScramble`, `setSeed`, `setGlobal`,
  `getImage`. **Scrambles and SVG images only** — no timer, stats, sessions,
  or solvers. The other ~90% of the app is written here.
- Loads in Node in 33 ms, 206 scramble types.
- **Blocking measurements (reason for the worker):**

  | scramble | time |
  |---|---|
  | 3x3 random-state | ~51 ms |
  | 4x4 WCA random-state | **~1194 ms** |
  | 5x5 / 7x7 / clock (random-move) | <1 ms |

- Pure JS, CommonJS bundle, no native deps. Also ships a `postMessage`
  worker protocol in the bundle.

### GJS vs node-gtk (why node-gtk won)
Ran against GJS 1.88.1 installed locally:
- `import cstimer_module` → `ReferenceError: $ is not defined`; with shims →
  `$.isArray` → `$.UDPOLY_RE`. The bundle only takes its clean export path
  under CommonJS; under ESM it expects csTimer's *extended* jQuery. Not a
  config fix — a porting project.
- `typeof Worker === 'undefined'` → no workers, so the 1.2 s 4x4 scramble
  would freeze the GJS main loop with no escape hatch.
- `globalThis.crypto === undefined` → `cstimer_module` would fall back to
  timestamp seeding (weak/predictable scrambles) unless seeded manually.
- Plus: no npm (stackmat needs `serialport`), no stock TS/test tooling.

GJS wins on maintainability (GNOME-backed, no ABI churn, ships with the
desktop); node-gtk wins on capability for this app's dependencies. The pure
`core/` boundary is what keeps the GJS option open.

### node-gtk risks and how this plan dodges them
| Open issue class | Mitigation |
|---|---|
| Segfaults in custom widget subclassing | Stock widgets + CSS only (rule 5) |
| Cairo toy text API broken (`textExtents` returns `{}`) | Pango / `Gtk.Label` (rule 6) |
| GStreamer unref issue | Audio isolated in `platform/audio.ts`; `pw-play` subprocess fallback |
| Memory consumption report | **Checked at M3** (see §6): 10 000 solves cost ≈ +26 MB, scrolling adds nothing |
| Single maintainer / per-Node ABI prebuilds | Pure `core/` keeps a runtime swap cheap |
| Key events eaten by the focused widget (found in M0: the header `MenuButton` swallowed Space, so the timer never saw it) | `EventControllerKey` in **CAPTURE** phase on the window |
| `@dim_label_color` silently renders white in GTK4/libadwaita (found in M0: dim text was invisible) | Dim text with `alpha(@window_fg_color, 0.55)`; stick to `@window_fg_color`, `@success_color`, `@error_color`, `@warning_color` |
| X11 window screenshots go stale under XWayland (found in M0: `XGetImage` kept returning an old frame while the app painted fine) | For visual checks, force a repaint (resize the window) before capturing, and trust tick logs over screenshots for timing |

### csTimer data-file format (read from csTimer's source, 2026-10-05)

Read out of `cs0x7f/cstimer` @master — `src/js/export.js` (writes and loads
the file), `src/js/lib/storage.js` (`exportAll`/`importAll`),
`src/js/lib/tdconverter.js` (the importer's format sniffer). GPL; porting
the *format* is covered by the same "math, not the DOM" rule as the stats.
Not measured on a live csTimer — a real export file is wanted as a test
fixture (see §7) so the spec below is checked against a golden sample rather
than only against my reading of it.

**File = one JSON object.** Top level: `session1 … sessionN` (plain arrays)
plus a `properties` object.

```
sessionK: [ [[penalty, timeMs, …phaseSplits], scramble, comment, dateEpochSecs], … ]
properties: { sessionN: <int>,
              sessionData: "<JSON string of {1:{name, opt:{scrType, phases}, rank}, …}>" }
```

| Field | Rule |
|---|---|
| `val[0]` penalty | `0` = OK, `2000` = +2, `-1` = DNF — verified in three independent converters in `tdconverter.js` (BlockKeeper, TwistyTimer, DCTimer), all writing penalty at index 0 |
| `val[1]` time | **milliseconds**, raw and unpenalised → maps straight onto `Solve.timeMs` + `Solve.penalty` with no arithmetic |
| `val[2…]` | phase splits — we have no field for them; drop and count |
| index 1 / 2 | scramble / comment (empty string, not absent) |
| index 3 | date in **epoch seconds** → `createdAtMs = date * 1000`; **optional** — older exports omit the element entirely (or write 0), imported as 0 = unknown and rendered as a blank timestamp |
| `sessionData[i].opt.scrType` | csTimer's type id — *already* our id space (`333`, `444wca`, `pyrso`, …); validate against our 206-entry catalogue, fall back to the default |

**Import into csTimer is a restore, and it wipes its settings.**
`export.js:loadData()` does `if ('properties' in data) { localStorage.clear();
… }` before `storage.importAll(data)`; `importAll` then writes
`obj['session'+i]` for `i = 1…kernel.getProp('sessionN')`. Consequences:
importing is a restore, and csTimer's own settings return to defaults (it
shows a delta confirmation first, and there is nothing we could put in
`properties` to stop it). A real export measured 2026-11-07 had **no**
`sessionN` while listing all 15 session keys, so the count comes from the
keys rather than the property; our export still writes it. Import *from*
csTimer reads only, so it is the safe direction.

### Rust: embedding the scrambler vs. porting it (researched 2026-10-08)

**Not scheduled** — recorded so the work isn't repeated. Full findings,
numbers and a re-runnable harness: **[RUST-PORT.md](./RUST-PORT.md)** and
`tools/rust-embed/run.sh`.

- Six JS engines (rusty_v8 direct, JavaScriptCore, deno_core/V8,
  edon/libnode, rquickjs/QuickJS, boa) were driven through all 206 types.
  **Every one produced byte-identical output to Node** (dump md5
  `7750f9e8…`), so a Rust app can embed the module rather than port it.
- The host shim is ~10 lines: fake `global`/`process`/`require` so the bundle's
  `isInNode` test passes, plus the two csTimer lang strings. Under real libnode
  no shim is needed.
- **`v8` (rusty_v8) used directly is the recommended engine** — Node-class
  speed (8.1–9.1 s sweep vs Node's 7.5–8.4 s), 8 crates, no tokio, MIT, V8
  statically linked. `deno_core` is the same V8 with an op system and event
  loop on top (322 crates + tokio) — only worth it if you need ops, Promises
  or ES modules. QuickJS/boa are 24×/55× slower and would blow the 1.2 s 4×4
  budget that motivates rule 4.
- **Packaging size** (§5 of RUST-PORT.md): a static-V8 binary is 44.3 MB;
  JavaScriptCore links its C API into a **0.35 MB** binary with zero crates.
  Prefer the `jsc6` flavour — `gnome-shell` depends on `webkitgtk-6.0`
  directly, so on a GNOME desktop it costs no extra download (and it pulls
  gtk4, our own toolkit); the `jsc4` alternative would add a 141 MiB install
  *and* a gtk3. Full table and trade-offs in RUST-PORT.md.
- **Under Flatpak the JSC argument stops being conditional** (RUST-PORT.md
  §5): `gnome-build-meta` ships WebKitGTK with `-DUSE_GTK4=ON` into
  `elements/sdk-platform.bst`, so `libjavascriptcoregtk-6.0` is in both
  `org.gnome.Platform` and `org.gnome.Sdk` — a runtime a GTK4 app needs
  anyway. Zero extra bytes, no `depends`, no `finish-args`; the 6.0 flavour
  is the *only* one the runtime has. Recorded for whenever M15 reopens
  packaging; no work implied now.
- Porting the dependency instead means ~18 900 lines, of which 3 992 are
  GWT-transpiled Java, plus ~600 sites where JS int32 semantics must be matched
  exactly to keep seed parity. Hours vs. weeks.
- `gtk4-rs` 0.11.5 / `libadwaita` 0.9.2 under gtk-rs are actively maintained —
  a Rust rewrite would improve on `node-gtk`'s single-maintainer risk, and the
  `src/scramble/` boundary (318 lines) means the engine swap touches only that
  directory.

---

## 6. Milestones

Each milestone ends with a runnable app.

Blocks are in **execution order, not numeric order**. Milestone numbers are
stable identifiers from here on — they are about to appear in tag messages
and changelog entries, so renumbering (done twice already) is no longer free.
The queue is **M17 (Flathub) → M19 (Vala)**; M13 landed on 2026-10-22
as `v0.1.0`, M14 on 2026-10-23, M7 on 2026-10-28, **M15 on 2026-10-31**,
**M8, M9 and M10 on 2026-11-06**, **M11 on 2026-11-08**, **M16 on
2026-11-16** and **M18 on 2026-11-14** (tagged `v0.4.0`), and the landed
M0–M6 log closes the section. A number never moves: only the queue does.

| # | Deliverable | Done when |
|---|---|---|
| **M0** | Scaffold via `npx node-gtk create`; `core/timer.ts` state machine; hold-space timing with µs precision and key-repeat handling | App times accurately; Vitest green on the state machine |
| **M1** | Scramble worker (`worker_threads`) + prefetch queue + scramble panel + scramble-type selector | 206 types, zero UI freezes |
| **M2** | Record solves → `Gtk.ColumnView` → atomic JSON in XDG data dir, restart-safe; undo/delete | A usable timer |
| **M3** | Sessions: create/rename/switch/delete, per-session lists and stats, header dropdown | Multi-session works |
| **M4** | Statistics ported from csTimer rules (ao5/ao12/mo3 trimming, DNF-as-∞, PB target), penalties `+2`/`DNF`, WCA inspection with beeps, per-session scramble type | Feature-complete core |
| **M5** | Preferences dialog, full shortcut set, scramble image (Rsvg), dark-mode theming, empty states/toasts, polish | Something to use daily |
| **M6** | Adaptive layout: `Adw.Breakpoint`-driven drawer sidebar on narrow windows (retiring the "drawer is M5 polish" note), a header that adapts instead of truncating, sidebar width bounds that grow with large windows instead of pinning at 320, timer/scramble that use the space they get | The layout looks deliberate at every window size |
| **M7** | Size preferences: timer readout / scramble text / scramble diagram scales, applied by `layoutFor()` rather than beside it; the duplicated diagram caps unified | A size slider changes the live UI and the 360×294 floor still holds |
| **M8** | Scramble type options: length/count, neutral orientation, pre-scramble, fast alias; case filter documented as blocked upstream | Pick `3x3 mbld`, set 3, get exactly three numbered scrambles — and the control resets on type change — **landed 2026-11-06: neutral dropped by measurement, case filter stays blocked** |
| **M9** | i18n: `core/i18n.ts` (`t()` + `Intl.PluralRules`), typed catalogs in `src/locales/`, `language` preference, sweep of every existing UI string | Switch to 中文, restart, and the UI reads Chinese — **landed 2026-11-06** |
| **M10** | csTimer JSON import/export: pure `core/csTimerFormat.ts` codec, `Gtk.FileDialog` open/save, `app.importData`/`app.exportData` with `<Ctrl+O>` / `<Ctrl+Shift+S>` | A csTimer file imports into new sessions and exports back out — **landed 2026-11-06** |
| **M11** | Records & statistics: PB history, σ/best/worst/range, ao50/ao100/ao1000, per-day activity, `Adw.ViewStack` tabs in the Statistics dialog, incremental sorted window | The Statistics dialog answers "when did I set that, and for how long?" — **landed 2026-11-08** |
| **M12** | Charts: distribution histogram + time trend, math in `core/`, `Gtk.DrawingArea` in `ui/` | Both charts render and track the session — **landed 2026-11-10** |
| **M13** | Release readiness: version from `package.json`, CHANGELOG, `Adw.AboutDialog` with the right licence and credits, AI-assistance disclosure, user-first README, icon, public name | `git tag v0.x.y` on a repo a stranger can clone and run |
| **M14** | Touch input: `Gtk.GestureClick` on the main content view (same `keyDown`/`keyUp` calls as Space), inspection's missing cancel button, and a re-measure of the 360×360 overlap | A solve starts with a finger, and the floor layout is confirmed clear — or fixed |
| **M15** | Phone runtime evaluation: arm64 Node, node-gtk native binding, audio, input — a verdict, not a port | A written result: a scoped packaging milestone, or "not viable" — **landed 2026-10-31: viable; M17 attached** |
| **M16** | AUR package: `puzzle-timer-git` PKGBUILD tracking `main`, system JavaScriptCore, Meson install of binary, entry, icons and catalogs | `makepkg -si` installs it and `/usr/bin/puzzle-timer` launches from outside the source tree — **landed 2026-11-16; published to the AUR 2026-11-18** |
| **M17** | Flatpak: `org.gnome.Platform//51` (system GTK, libadwaita and JSC), Meson build, local user install first; Flathub later with AppStream metainfo and vendored crates | `flatpak run io.github.xlucn.PuzzleTimer` launches with the app icon, 中文 and a recorded solve that survives a restart — **local build and CI landed 2026-11-20; the Flathub half and the user checkpoint are open** |
| **M18** | Rust port of the v0.3.0 app, same UI, features, data paths and catalogs | `v0.4.0` tagged with the parity audit closed — **landed 2026-11-14; closed 2026-11-18** |
| **M19** | Vala port to full feature and UI parity, built on a branch against the same data directory **for comparison only** | The parity gate in the M19 block passes and the comparison is recorded; `main` stays Rust — **open; full-parity comparison since 2026-12-05** |

**Post-MVP backlog:** stackmat (§1), then packaging beyond M16/M17 (deb).

### M13 — landed 2026-10-22 (release readiness)

Both halves landed and `v0.1.0` is tagged and pushed. The sub-blocks below keep
the decisions and the evidence that produced them, and the release checklist at
the end of the block is green — it is the recipe for the next cut.

**A — versioning, tagging and disclosure**

**Tagging is part of this milestone** (user call, 2026-10-16). The scheme:

- **`0.0.x` = internal stages; `0.1.0` = the first public release**, which is
  what this milestone delivers. The PKGBUILD draft's `pkgver=0.1.0` already
  points at it.
- **Backfill `v0.0.1 … v0.0.7`** onto the seven landings that already
  happened. Their commits are unambiguous — M4/M5/M6 each end in an
  `M# stage N: PLAN … evidence` commit, M1–M3 in a `docs: hand off M#`
  commit:

  | tag | commit | milestone |
  |---|---|---|
  | `v0.0.1` | `234c32e` | M0 · 2026-09-30 — scaffold, hold-space timer, X11 harness |
  | `v0.0.2` | `bdf41f4` | M1 · 2026-10-01 — scramble worker, prefetch feed, panel |
  | `v0.0.3` | `5e5ed19` | M2 · 2026-10-01 — ColumnView list, atomic store, undo |
  | `v0.0.4` | `5ea184f` | M3 · 2026-10-01 — session library, per-session lists |
  | `v0.0.5` | `5768101` | M4 · 2026-10-02 — statistics, penalties, WCA inspection |
  | `v0.0.6` | `7aca698` | M5 · 2026-10-02 — preferences, theming, SVG diagram |
  | `v0.0.7` | `916b5e4` | M6 · 2026-10-02 — adaptive layout, drawer, phone form |

  Annotated, with the message drawn from §6. **Caveat: those seven commits
  still carry `"version": "0.1.0"` in their `package.json`** — the field only
  becomes meaningful from the bump below, and fixing it would mean rewriting
  history.
- **`package.json` `0.1.0` → `0.0.7`**, matching the last backfilled tag. The
  current value is `npx node-gtk create` boilerplate: it arrived with the
  scaffold and no commit touching `package.json` has ever changed it, so
  nothing has consumed it and no history is lost. `0.0.8` is the next stage.
- **`CHANGELOG.md`**, Keep a Changelog: `[Unreleased]` on top, then `0.0.7`
  … `0.0.1` descending, seeded from §6's descriptions. Entries land under
  `[Unreleased]` *as work happens* — writing it all at tag time from `git
  log` produces a changelog, not a good one.
- **Stages are cut when the user calls it**, not automatically at a milestone
  landing: `npm version 0.0.N --no-git-tag-version` → edit the changelog →
  commit → `git tag -a v0.0.N -m …` → `git push --follow-tags`.
- **Milestone numbers never enter a version.** They have been renumbered
  twice already; versions are a monotonic counter, so a renumber can never
  demand a version rewrite.

**Landed 2026-10-16:** the seven backfilled tags (`v0.0.1` … `v0.0.7`);
`package.json` at `0.0.7` with `name: puzzle-timer`, a real `description`
and `homepage`/`bugs`/`repository`; `CHANGELOG.md`, seeded from §6 and
opened with `[Unreleased]`; and the About dialog's `website`, `issueUrl`,
`releaseNotes` + `releaseNotesVersion` and `addAcknowledgementSection()`.

`meta.ts` grew a **second** file dependency — `../../CHANGELOG.md` — because
the About dialog parses its own release notes from the changelog rather than
carrying a copy that would drift. The packaged layout must ship that file
(M16's PKGBUILD copies it), and AGENTS' load-bearing-paths rule went from
four to five.

**Already done earlier — verified 2026-10-16. This block used to describe all
of it as future work:**

- *one version, one place*: `src/platform/meta.ts` reads `package.json`, and
  `main.ts` passes `version: APP_VERSION`. The import-attribute alternative
  stays ruled out — `resolveJsonModule` is off and `rootDir: "src"` rejects a
  file outside `src/`.
- licence enum corrected to `Gtk.License.GPL_3_0` (*or later*), matching
  `package.json`;
- `Adw.AboutWindow` → `Adw.AboutDialog`, which is also what Statistics,
  Preferences and the type picker already use;
- the AI/LLM disclosure present in **both** places: the README and the About
  `comments` (the README section has since grown into the full disclosure,
  and About keeps the one-line version of it).

**Half A complete (2026-10-17).** The user confirmed the What's New page
renders — version, links, this stage's notes and the "Built with"
acknowledgement all accepted by node-gtk at runtime — and decided **not to
publish the developer email**. The About dialog drops its `developers` list
entirely: `developerName` already credits the author, and the only thing the
list would add is a contact address. The draft PKGBUILD's `Maintainer` line
is name-only for the same reason.
**B — gated on two open decisions**

- **Public name**, cheapest to most irreversible:
  - **Adopted 2026-10-07: `Puzzle Timer`.** The repo is
    `github.com/xlucn/puzzle-timer` (SSH: `git@github.com:xlucn/puzzle-timer.git`),
    which takes the shortlist's preferred option and closes the "final call"
    §7 was carrying — the runner-up, `Inspection`, is dropped. The *Chinese*
    name is still open (see below). The shortlist and its evidence stay,
    because that is what the decision rests on: judge names against the GNOME
    HIG app-naming rules
    (<https://developer.gnome.org/hig/guidelines/app-naming.html>):
    one or two simple nouns, under 15 characters, easy to pronounce, easy to
    draw as an icon — and avoid puns and inside jokes, made-up words,
    acronyms, decorative punctuation, and other projects' names.
    - **`Puzzle Timer`** — 12 chars, two simple nouns (the *Text Editor*
      pattern), passes every rule, and **nothing on Flathub has the name**.
      It also fits the cubing community's own `…Timer` convention (csTimer,
      Twisty Timer, CubeTimer, qubetimer, opentimer), and it is *more*
      on-domain than *Cube Timer*, because the catalogue is 206 puzzle
      types — pyraminx, megaminx, skewb, clock, square-1 — not just cubes.
      One caveat to design around: "puzzle" reads as jigsaw to outsiders,
      so the icon must be a cube and the AppStream summary must say
      speedcubing.
    - **`Inspection`** — 10 chars, the official WCA term for the 15 s,
      free on Flathub, and the *Celluloid* school of name. Held back
      because it is a **common word in development tooling**: GHex
      ("Inspect and edit binary files"), Sonar ("Inspect and debug
      webhooks"), Color Profile Viewer, DevTools inspectors — easy to
      confuse with unrelated apps. Good name, weaker identity.
    - Discarded while searching: **`Cube Timer`** (two Flathub apps
      already — `io.github.vallabhvidy.CubeTimer`, GTK4/libadwaita,
      "inspired by cstimer.net", and `xyz.aguno.CubeTimer`);
      **`Scramble`** (`io.github.tobagin.scramble`, a verified Flathub app
      on our own stack — Vala/GTK4/libadwaita, GPL-3.0-or-later);
      **`Scrambled`** (free, but a participle rather than a simple noun,
      and it reads as eggs); **`Twenty`**, **`Trim`**, **`Stickerless`**
      (puns or insider vocabulary); **`gtkimer`**, **`Kubo`** (made-up
      words).
  - **The Chinese name is chosen freely, never translated** (user call,
    2026-10-05). Literal translation is what makes bilingual names fail:
    Inspection → 检查 (bureaucratic), Scrambled → 打乱的 (an accident),
    Trim → 修剪 (pruning), Stickerless → 无贴纸. Ship a *pair* the way
    WeChat/微信 does — the Latin brand plus a Chinese name picked as a
    Chinese name — rendered through `t('app.name')`, `.desktop`
    `Name[zh_CN]=`, and AppStream `xml:lang`. Candidates offered: 屏息
    (hold your breath) and 谜面 (the surface of a riddle) for the
    shortlisted English names, plus 蓄势, 玄机, 错落, 未解, 分秒, 还原.
    **Deferred (user call, 2026-10-18): no Chinese name for now.** M13
    therefore ships `Puzzle Timer` alone, with no `Name[zh_CN]=` — and
    nothing else waits on it, because M9 owns `t('app.name')` and can add a
    name later without a migration.
  - **`APP_NAME` — landed 2026-10-17**: `'csTimer GTK'` → `'Puzzle Timer'`
    (display only: window title, menus, sidebar, About). The rename carried
    `tools/` with it, because `xtest.py` and `timer_walk.py` match the
    window **by title**. Under M9 it becomes `t('app.name')` either way.
  - `package.json.name` — free, and should become `puzzle-timer` to match the
    repo. The file also still lacks a `repository` field and still carries the
    scaffold's placeholder `description`, both of which the repo now makes
    easy to fill in.
  - **App id — settled 2026-10-19, corrected 2026-11-16.**
    `'com.oliver.cstimergtk'` → `'io.github.xlucn.PuzzleTimer'`, the
    `io.github.<owner>.<App>` convention for a project with no domain of its
    own, which the Flathub app ids cited above already follow. It is the
    GApplication id, and it is **not** the About `applicationIcon` or the icon
    name — both are `puzzle-timer`. **The original note called it the
    `WM_CLASS` and kept the `.desktop` filename as `puzzle-timer.desktop`;
    both were wrong**, and the first install showed it: the window exports
    `_GTK_APPLICATION_ID=io.github.xlucn.PuzzleTimer` (measured with `xprop`
    on the installed binary) and the Wayland app id is the same, while
    `WM_CLASS` is the binary name `puzzle-timer`. A shell pairs a window with
    the `.desktop` file **of the application id**, so the entry is now
    `io.github.xlucn.PuzzleTimer.desktop`; `StartupWMClass=puzzle-timer`
    covers X11 taskbars that match by class instead. `Icon=` still says
    `puzzle-timer`, which is what the theme lookup uses either way.
  - **XDG data dir — renamed once, before publishing.** `APP_DIR` is
    `'puzzle-timer'` and the sessions live in `~/.local/share/puzzle-timer`.
    There is no migration code because nothing has ever been installed from
    this project; the old directory was moved by hand
    (`mv ~/.local/share/cstimer-gtk ~/.local/share/puzzle-timer`). The rule
    holds from here: renaming again would silently repoint at an empty
    directory, so it would need a one-time migration that renames the old
    directory when the new one is absent.
- **Icon.** *(Designed by the author, hand-drawn in Inkscape against the HIG
  template; landed 2026-10-22. Supersedes the generated PLL Ga cube and its
  brief; no generator is kept.)*
  - **In the repo:** `data/icons/hicolor/scalable/apps/io.github.xlucn.PuzzleTimer.svg`
    and `.../symbolic/apps/io.github.xlucn.PuzzleTimer-symbolic.svg`. The
    scalable file is a
    128 × 128 canvas with the artwork in a 104 × 104 box at `+12 +12` — the
    HIG margins, measured off a trimmed render. The baseline-alignment item
    that stayed open under the old icon is therefore closed by construction,
    not by eye.
  - **What it draws:** a 3 × 3 grid of rounded tiles in the Adwaita palette,
    with a stopwatch over the bottom-right. The previous brief ruled out a
    timer element to protect the silhouette; the author's own drawing
    overrides that, and the symbolic variant carries the shape at 16 px
    rather than depending on the full-colour file.
  - **Icon name is the app id (since 2026-11-19)**: `Icon=`, both SVGs, the
    About dialog's `application_icon` and the window all carry
    `io.github.xlucn.PuzzleTimer`. The shorter `puzzle-timer` name survived
    until Flatpak forced the GNOME convention: the exporter only copies an
    icon out of `/app/share/icons` when the file is named after the
    application id, and warned `Icon referenced in desktop file but not
    exported` for the short one, which is a generic icon in the sandbox
    launcher.
  - **The theme search path is the parent of `hicolor`, not `hicolor`
    itself** — `addSearchPath` holds *theme directories*, and pointing it at
    `hicolor` finds nothing (measured). `tools/icon_probe.mjs` checks both
    icons headlessly: `ALL PASS`.
  - **The generator is gone.** `tools/icon/ga-icon.mjs` rotated stickers in
    3D from solved so the picture could not disagree with the algebra; with
    the artwork drawn by hand it had no source to be, and nothing in `src/`
    imported it. The `tools/icon/` directory went with it.
  - **Plumbing — landed 2026-10-17:** the SVGs under `data/icons/hicolor`,
    `Gtk.IconTheme.addSearchPath()` into the repo (a source checkout has no
    install prefix to drop hicolor icons into), `data/puzzle-timer.desktop`
    with `Icon=puzzle-timer` (the entry and the icon were renamed to the
    application id on 2026-11-16 and 2026-11-19 respectively — see the
    app-id note above), and the About dialog's `applicationIcon`
    pointing at that name rather than `APP_ID`. AppStream `metainfo.xml`
    belongs to packaging, which stays out of scope.

**Release checklist**

1. `npm run typecheck`, `npm test`, and the three probes
   (`scramble_probe`, `prefs_probe`, `breakpoint_probe`) all green.
2. README screenshots, taken by the user — AGENTS.md: the agent does not
   take screenshots; the nested-display recipe is in `tools/README.md`.
3. Version bumped, CHANGELOG section written, `git tag vX.Y.Z`.
4. `LICENSE`, README and About all read **GPL-3.0-or-later**.
5. Grep the tree for absolute paths, hostnames and anything else that is
   yours rather than the project's.
6. Confirm `.gitignore` keeps `node_modules/` (and the generated
   `node_modules/.node-gtk-types/`) out of the tag.

**Checkpoint for the user:** clone into a clean directory, read the README
as someone who has never seen the app, then run it and open About — name,
version, licence and credits should all be right, and the disclosure should
read the way you want it to.



### M14 — landed 2026-10-23 (touch input, and the narrow-window leftovers)

Both halves landed. Touch mirrors the keyboard exactly (decision 15): one
state machine, one deletion path, one undo. The 360×360 question had a real
answer — the picture *did* sit on the digits below 640 px wide — and the fix
is a tier rule, not a nudge. Evidence below; `tools/xtest.py` gained
`down`/`up`/`drag` for holds and drags. Two gestures were tried and then
dropped — a left-swipe delete and a long-press selection mode, both for
having no visible affordance (A — touch).

Desktop-verifiable with the harness that already exists — no touch device
needed (testing note below). The governing decision is 15: touch mirrors the
keyboard rather than becoming a second input model.

**A — touch**

- **The main content view.** `Gtk.GestureClick` on the box under the header
  and selector bar — the scramble panel and timer together, not the readout
  alone: press → `timer.keyDown(START_KEY, nowMs())`, release →
  `timer.keyUp(START_KEY, nowMs())` — the exact string `keyId()` produces
  for Space, so `core/timer.ts` is untouched. The decorative diagram is
  `canTarget: false`, so a press over it reaches the content below instead
  of stopping at the picture. Mirror the keyboard path's two guards: a
  focused text entry owns the press (the check `key-pressed` already makes),
  and a press while `state === 'running'` stops the solve ahead of everything
  else (the `wasRunning` branch).
- **Mouse gets it too.** `GestureClick` reports pointer and touch alike, so
  click-and-hold anywhere in the main content starts a solve where only
  Space used to. Decision 15 says that is wanted — the changelog says so
  rather than letting it arrive as a surprise.
- **Inspection has no way out without a keyboard.** Escape is the only
  cancel for the 15 s countdown and there is no button. Add a button that
  exists *only* while inspecting and calls `timer.keyDown('escape',
  nowMs())`. It sits at the right end of the header at every width — the
  bottom bar belongs to the scramble controls, and Cancel must stay
  reachable when the timer has cleared everything else. An overlay is still
  wrong: it would cover the readout.
- **The timer takes the view.** While inspecting or solving, the scramble
  panel, its diagram, the hint/averages and the bottom bar hide; the header
  stays, carrying Cancel. The hold between an inspection and its solve stays
  in the clear view, so the scramble does not flash back for the length of
  that press.
- **The solve list** (`timesList.ts`):
  - **Touch multi-select: tried, dropped (2026-10-23).** A long-press →
    tap-toggle mode came first; a Select button → tap-toggle mode replaced
    it. Both worked, but each cost a view-level gesture, a `pick`/`rowOf`
    row map and a press-time selection snapshot for a case a phone rarely
    needs. The list now keeps GTK's Ctrl/Shift-click highlight and no touch
    gesture of its own; single-row deletion keeps its footer touch path.
  - **Left swipe → delete: tried, dropped (2026-10-23).** The gesture worked
    (it claimed the sequence once clearly horizontal, then needed ≥64 px at
    ≥300 px/s), but a solve row showed nothing to suggest a swipe existed —
    deletion looked like it had quietly disappeared rather than moved. It
    stays on the footer's Delete button, with the existing `remove()` →
    undo toast → `restore()` path. The probe that compared the swipe with
    the scroller's pan went with it.
- **Probe the risk before writing UI.** Gesture competition: a `ColumnView`
  already owns click/selection gestures, and GTK gesture groups make a
  losing gesture *fail* rather than let both fire. A `tools/*_probe` first.
- **Testing note:** XTEST already supplies this — button-down, sleep,
  button-up is a long-press; button-down plus motion is a drag. No touch
  device, no portal, no screenshots. AGENTS.md's keybindings rule is about
  *driving* the app and keeps standing; it never said what input the app may
  accept.
- **Audit: every action needs a touch path.** Almost all have one already
  (footer Edit/Delete, every menu, the header toggles). The gaps:
  `Ctrl+1/2/3` grading has no button — it stays reachable through Edit →
  the penalty group (radios until 2026-10-10, now an `Adw.ToggleGroup` in an
  `Adw.ActionRow`), which is enough — and Escape's jobs: closing dialogs
  and the drawer both have visible equivalents already, inspection did not;
  it has the header's cancel button now.

**Probe results (2026-10-23, for the dropped gesture design).**

- **Gesture competition — both fire.** A view-level `Gtk.GestureClick` and
  `Gtk.GestureLongPress` on a `Gtk.ColumnView` run alongside the view's own
  selection gesture; the selection is not denied, so no gesture group or
  claim dance is needed for press/release.
- **Row lookup by identity works.** `view.pick()` returns the label, the
  `GtkColumnViewCellWidget`, or the row widget depending on where the point
  falls, and node-gtk hands back the *same JS wrapper* for the same GObject.
  `rowOf` therefore maps all three (label, cell, row) to a position; an
  identity map is enough and `pick` never needs a coordinate→row formula.
- **GTK's click wins the ordering.** The selection change from the view's own
  gesture lands *before* our `released` handler, so a tap toggle is rebuilt
  from a selection snapshot taken at press — otherwise the tap would first
  collapse the multi-selection and then toggle nothing.
- **Swipe vs. scroll (measured, then dropped).** The swipe claimed the
  sequence once the drag was clearly horizontal (`maxDx > 24 && maxDx >
  maxDy * 2`); a delete then needed ≥64 px of travel, `|vx| ≥ 300` and
  `|vx| ≥ 2|vy|`, leftward only. Mouse drags do not scroll, so the mouse
  run could not reproduce the touch race — it proved the claim ordering and
  the thresholds, not the end-to-end gesture. No row advertised any of it,
  which is why the feature went.
- **node-gtk shape to remember:** GTK's long-press delay is its 500 ms
  default.

**B — the narrow window's diagram**

- **360×360 overlap — re-measure before fixing anything (2026-10-06).** The
  old explanation died with the nudge: `timerMargins`, `NUDGE_SLACK` and
  `phoneFormFor` were deleted on 2026-10-05, so the timer is now **centred at
  all times** and nothing steps aside for the picture. What the source still
  says: at the floor `scrambleMaxHeight` is **100** (h ≤ `shortMax` 620) while
  `diagramMaxHeight` stays **150** (`roomy` is false, so it never steps down),
  and the picture is a `Gtk.Overlay` child anchored bottom-right with 16 px
  margins — overlay children are not counted in the parent's size request, so
  where it lands relative to the timer is decided by GTK's allocation, not by
  anything readable off the source. §7's "still overlaps the timer" was
  measured **while the nudge existed**, and lifting the timer was what put it
  in the picture's way — so dropping the nudge may already have fixed it.
  `[layout] diagram WxH` logs size, not position, so this needs one real look
  at the floor before any work is scheduled: it may be a non-issue. **If** it
  still collides, the fix belongs in the tier (the smallest tier sheds or
  shrinks the diagram) and, per decision 14, must arrive **through
  `layoutFor()`**, never as a constant in `src/ui/` — and it has to compose
  with M7's `diagramScale`, so do it *after* M7.
  **Measured 2026-10-23 — it still collided, and the tier now sheds it.**
  `[layout] diagram` was extended to print position, not just size, and the
  grid walk (3x3 picture, drawn ~200×150) gave: overlap at **360×294, 360×360,
  540×360 and 600×360** (at 600 the timer's right edge reaches 389 against
  the picture's left edge at 383), clear at **640×294** (~15 px) and
  **650×360** (~20 px). Tall windows never collided — 360×640 clears
  vertically (picture bottom 578, timer bottom 379), and 800×540, 900×540 and
  1600×500 clear. So the rule is the conjunction, not height alone:
  **`h ≤ shortMax` *and* `w < 640` → `diagramMaxWidth`/`Height` = 0**, with
  `diagramShedMax: 640` beside `shortMax` in `BREAKPOINTS`. A non-positive cap
  makes `svgPaintable()` return null, so the `Gtk.Picture` is hidden rather
  than drawing the 1×1 speck the old `Math.max(1, …)` would have produced;
  the picture is an overlay child, so hiding it costs the layout nothing.
  Compose-with-M7 is trivial and deliberate: `diagramScale` multiplies the
  caps, and `0 × scale = 0`. Unit cases: the four overlapping sizes → 0×0,
  650×360 → 440×150, 800×540 and 1600×500 unchanged. Verified in the app at
  360×294, 360×360, 540×360 and 600×360 (`diagram none`), and at 640×294,
  650×360, 360×640, 800×540 and 1600×500 (`clear`, logged with position).
  **Decision 16 replaced the 640 px shed threshold**: the picture sheds when
  `h ≤ shortMax` and `w ≤ selectorRowMax` (540), so 600×360 keeps it now — with
  a 120×108 box (`0.2 × 600` by `0.3 × 360`) against the ~200×150 picture that
  collided there. Not re-measured visually; the two threshold cases
  (600×360 keeps, 540×360 sheds) are unit-tested.
- **Re-check the startup-only `AdwToastOverlay exceeds …` warning.** Its
  stated cause (a first frame measuring the selectors before any tier ran)
  went away with `headerSlack` on 2026-10-04 — so either it is gone and the
  note closes, or it is something else and now has a name.
  *(Closed 2026-10-15: it has a name — the content-min-vs-floor family in
  §7 — and the floor run boots clean: zero warnings from start through
  four resizes.)*
- **Dialog audit at the floor, both orientations:** Statistics, the type
  picker, the keyboard reference, rename/delete, and the edit dialog at
  **360×640** (portrait phone) and **640×294** (landscape phone — tier B
  drawer, timer `s`, `scrambleMaxHeight` 100).
  *(Done 2026-10-23: all five opened/closed at both sizes with zero
  allocation or minimum-size warnings. One transient remains outside that
  audit: dragging the window across the type picker's 540 breakpoint in a
  single resize with the dialog **already open** logs five negative
  `GtkRevealer`/`GtkBox` allocations in one frame — GTK's
  `NavigationSplitView` collapsing while the dialog is re-clamped, which
  opening the dialog at either floor size does not produce. No app code owns
  that frame; recorded rather than papered over.)*

**Checkpoint for the user:** click-and-hold anywhere in the main content and
release to start, with no keyboard anywhere near it; cancel an inspection
with the Cancel button at the header's end at any window width; while the
inspection runs and the solve is timed, the scramble, hints, averages and
bottom bar should be gone, leaving the digits and header; and resize to the
360×294 floor — the diagram should be gone and the digits clear.

### M15 — landed 2026-10-31 (phone runtime — an evaluation, not a port)

A decision gate. Nothing here may change the architecture on its own.

- **The four questions.** Is there an arm64 Node ≥ 20.6 that runs `tsx` +
  `node-gtk`; does node-gtk's native binding build against the phone's GTK 4
  / libadwaita typelibs (it ships prebuilds for desktop Node majors only);
  does audio find a path (`pw-play` → `paplay` → `gst` → `aplay`, all
  desktop assumptions in `platform/audio.ts`); and how much of `tools/`
  survives when the target is Wayland with no Xephyr and no XTEST.
- **Not in scope here:** packaging itself, AppStream metainfo, a Flatpak
  manifest. Those become a milestone only if this reports yes.
- **Deliverable:** a written verdict in §6 with a *scoped* packaging
  milestone attached, or a documented "not viable" that lets the packaging
  line in §1 stay closed.

#### Verdict — 2026-10-31: viable on aarch64/Wayland

Tested on a **Nura edge** phone (postmarketOS/Alpine, musl, aarch64, kernel
7.1.3-msm8953) under **Phosh/Phoc**, from the committed tree at
**`7d9a1a4`** — `v0.2.0` plus the post-tag M7/continuous-size and touch
commits; the phone's checked source hashes match that tree, not the tag
itself. Runtime: Node **24.18.1** (ABI 137),
npm 12.0.2, GTK **4.24.1**, libadwaita **1.10.0**, gobject-introspection 1.86,
gcc 15.2, Python 3.14, make 4.4.1. The node-gtk binding loads against the
phone's typelibs and the app runs; gcc/make/Python are present for a source
build.

- **arm64 Node + `tsx` + `node-gtk`** — yes. The app boots, renders at
  360×673 in the drawer layout, and runs its scramble worker.
- **Native binding / typelibs** — yes. The ABI-137 binding present on the
  phone loads against its typelibs, and `prefs_probe` and `icon_probe` report
  `ALL PASS`; a clean source build on musl is M17's first open question.
- **Audio** — yes. `pw-play` and `gst-launch-1.0` are absent; the fallback
  reaches `paplay`, which plays the generated 8 s/12 s cue WAV with exit 0.
- **Tools** — `scramble_probe` **206/206** types (slowest megaminx 11.8 s,
  off the main thread), `npm test` **246/246**, `npm run typecheck` clean.
  `breakpoint_probe` runs but the compositor clamps every window to 360×673,
  so its width bands are desktop-only; the touch checks are manual.
- **Touch** — the user's visual pass on the phone: start/stop, inspection
  countdown + Cancel, hold-to-start, distraction-free, the left-edge drawer
  swipe, scramble scroll, session menu/type picker, a 4x4 scramble, the
  on-screen keyboard, rotation and Preferences all work. The app log has no
  errors.
- **One recorded warning** — an earlier run with the OSK open logged
  `AdwToastOverlay ... requested 532 px, 462 px available`; a toast could not
  be triggered with the OSK open and no clipping was observed. Treat it as a
  measurement warning to watch, not a blocker.

**Packaging verdict:** viable. The slice M15 attached to M17 was an
postmarketOS/Alpine `apk` for aarch64; on 2026-11-18 the user replaced it with
a Flatpak, so that is what M17 now is. Deb and AppStream publishing stay
closed; M16's AUR slice is separate and x86_64. M17's block is at the end
of §6.

**Checkpoint for the user:** the verdict — delivered 2026-10-31; the touch
pass above is the confirmation.

### M7 — landed 2026-10-28 (size preferences)

Small and self-contained — deliberately the first thing scheduled (user call,
2026-10-05). Decisions: three scales, applied by the tier (decision 14).

- **Fields** — three multipliers on `Preferences`, default `1`, each clamped
  in `normalizePreferences` with a test alongside it: `timerScale` (the
  readout, base 72/96/128 px per tier), `scrambleScale` (the scramble text,
  base 18 px), `diagramScale` (the picture, tier caps 440×150 → 560×190).
  Range 0.75–1.5 (the diagram 0.5–1.5), step 0.05, shown as `Adw.SpinRow`s in
  a new **Sizes** group on the Appearance page — the same row pattern as
  Hold time.
- **Plumbing** — the scales are `layoutFor()`'s fourth argument and are
  applied to the **finished** tier, after every band, ratio and placement has
  been decided: `timerPx` = base × scale, `scramblePx` = 18 × scale,
  `scrambleChars` = base ÷ scale (a bigger font fits fewer characters in the
  same width), `scrambleMaxHeight` × scale, `diagramMax*` × scale. The bases
  (72/96/128 and 18) moved into `layout.ts` (`TIMER_PX`, `SCRAMBLE_PX`), so
  the UI is handed every px it shows and holds none of its own.
- **CSS** — no style class can carry a user multiplier, so `.size-s/m/l` is
  gone: `src/ui/fontSize.ts` owns one inline sheet per dynamic selector and
  removes the previous one *after* the new one is installed. A measuring
  probe (96 → 144 → 12 → 96 px) lands exactly on every size; GTK recomputes
  style on the next frame, so a preference change is one frame behind, never
  wrong, and no frame is painted at a size nobody asked for.
- **Caps unified** — `scramblePanel.ts` keeps no size of its own: its caps
  start at `UNSET` (-1) and the first layout pass fills them from the layout,
  which removed the duplicated `IMAGE_MAX_*` and `TEXT_MAX_*` as well.
- **What still holds** — at default scale the floor reports `360x294` with
  the readout at 72 px and no app warnings. A user scale is honest about the
  room it needs instead: at 1.5 the content's minimum at the floor asks for
  324 px, and libadwaita warns when a window is forced below it — the
  documented rule that a content minimum can only *add* to the window's
  request. The drawer at ≤800 and the selector row at ≤540 are untouched:
  the scales never reach a band.
- **Follow-up (decision 16, 2026-10-29)** — the 72/96/128 ladder and
  `TIMER_PX` are gone. The readout comes from `READOUT` (96 px at 900 wide,
  `×0.55` growth, capped by the window's height, floor 72), the scramble text
  is a share of that readout (18/96, so 18 px at 900 and ~40 px on a 4K
  window), floored at 18 px so a narrow window keeps the size it had before
  the curve, and the scramble slot
  and the diagram box from the `SCRAMBLE_SLOT` / `DIAGRAM` shares of the
  window. The three scales ride on top unchanged (`timerPx` = curve × scale,
  `scrambleChars` = base ÷ scale, …), and the checks above still hold: the
  floor reports `360x294` with the readout at 72 px, no app warnings, and no
  band moves with a scale. The diagram's cap is now a size request on its box
  rather than a rewritten SVG viewport, so a resize re-parses no picture.

**Checkpoint for the user:** at default scale, the floor still reports
`360x294` with no app warnings; then push each scale to an end and confirm at
900×540 that the digits read the size asked for and the diagram still clears
the timer.

### M8 — landed 2026-11-06 (scramble type options)

Added 2026-10-10 — csTimer's per-type scramble options. **Independent of every
other milestone**: it needs nothing from them and none of them needs it, so it
can be picked up whenever.

**What csTimer offers** (read out of `src/js/scramble/scramble.js`): the
options popover beside the type selector holds the **scramble length**
(`scrLen`, enabled by `scrdata[..][2] > 0` — the same test as our
`defaultLength > 0`) and the **case filter** (`scrFlt`, checkboxes over
`getExtra(type, 0)`); the same file registers `scrNeut` (neutral orientation
`n/1/2/6`), `preScr` (training rotations) and `scrFast` (aliases `444wca` →
`444m`). There is **no `scrLen` property** in that registration list — the
length is re-read from the type's `scrdata` entry whenever the type changes
and is never saved.

**What `cstimer_module` can reach.** `getScramble` forwards every argument
verbatim — `scramblers[type].apply(scramblers[type], arguments)` — so the
callback is csTimer's own `(type, len, state, neutLevel)`:

- ✅ **length / count** — measured on this machine: `getScramble('r3ni', 2)`
  returns two numbered scrambles (`1)` `2)`) and `3` returns three, so for
  MBLD `len` *is* the number of scrambles; `getScramble('333o', 10)` returns
  ten moves (25 → 25), so for random-move types it is the move count. Our
  pipeline already carries it end to end — `main.ts` → `scrambleLength(type)`
  → `service.scramble(type, length)` → `protocol { length }` → the worker.
  **Only the control is missing, not a single wire.**
- ◑ **neutral orientation** — the 4th argument, and only partial-solve
  scramblers read it. Measured 2026-11-03 on one seed with `n`/`1`/`2`/`6`:
  `444ctud` and `444l8e` change, while `333`, `444wca`, `444bld`, `444edo`
  and `444cto` return identical scrambles. csTimer passes `~~scrNeut`, so the
  values are numbers. A control would do nothing on nearly every type —
  decide at kickoff whether it is worth having at all.
- ✅ **pre-scramble** and the **fast alias** — `setGlobal('preScr', …)` is
  csTimer's own knob: it leaves `getScramble`'s output unchanged (measured
  2026-11-03, and again 2026-11-05 including the scrambler's third argument)
  and changes `getImage` of the same scramble, so the module draws the
  diagram from it and the text is never rewritten. The fast alias is an id
  map (`444wca` → `444m`, both in the catalogue with `defaultLength: 40`),
  swapped at generation time.
- ❌ **case filter — blocked upstream, not a bug.** `getExtra` and
  `scrMgr.rndState` are bundle-internal; the module exports exactly five
  functions (`getScrambleTypes`, `getScramble`, `setSeed`, `setGlobal`,
  `getImage`) and `setGlobal` is just `kernel.setProp`. Doing it properly
  needs an upstream export, or a faithful re-implementation of the
  case-filter tables. Recorded here so nobody re-opens it as a defect.

**Design calls (user, 2026-10-10; extended 2026-11-03):**

- **Scope: length/count, pre-scramble and the fast alias** — neutral
  orientation drops out (2026-11-03: measured to change only `444ctud`/
  `444l8e`, nothing else), and the case filter stays blocked.
- **The length resets on type change**, mirroring csTimer exactly: it is
  re-read from the type's `defaultLength` whenever the type changes and is
  **not persisted** — so no `Preferences` field and no `SessionEntry` field.
  Anyone adding one later is working against this call.
- **The control is one `Adw.SplitButton` in the header, not a picker row**
  (user call, 2026-11-03): the button half opens the type picker, the arrow
  half edits the type that is already chosen, so choosing and tuning are two
  halves of one control. Its popover holds the length row, labelled by what
  the number counts — `Moves`, `Number of scrambles` for MBLD, `Number of
  cubes` for the relay. Where the catalogue fixes the length
  (`defaultLength: 0`) the popover is detached, which libadwaita renders as
  an insensitive arrow while the picker half stays live — the same effect as
  csTimer greying its field, without freezing the type button. A separate
  options button was rejected: it read as a second, unrelated action beside
  the type, and cost a header slot.

**Where it lives:** the split button joins `scrambleControls`, so the narrow
layout carries it into the bottom bar with refresh/copy. The length belongs
to `ScrambleFeed`: the generator takes `(type, length)`, and both a type
change and a length change discard the visible **and** prefetched scramble,
or the next solve starts on a scramble generated with the old length.

**Landed 2026-11-03 (first pass: length).** `ScrambleFeed` now carries the
length the way it carries the type: the generator takes `(type, length)`,
`setType(type, length)` and `setLength(n)` restart on the existing sequence
stamp, so a late result for the old pair is dropped rather than shown.
`src/ui/scrambleOptions.ts` owns the popover and its rows,
`src/ui/scrambleTypeControl.ts` the split button, and `main.ts` passes
`scrambleLength(type)` on every type change — that is the reset, and the
reason nothing is persisted. Measurements: the split button is 59 px wide
against 74 for the old type + options pair (34 + 34 + 6 spacing), so the
header's minimum shrank; `tools/scramble_control_probe.mjs` checks both
halves, the per-type row, the single-callback edit, rounding, and the
detach/re-attach of the popover around a fixed-length type (24 checks);
`npm test` is 257. Live on Xephyr: `r3ni` at 5 → spin 3 → three numbered
scrambles (5 × 117 words → 3 × 68), one `gdk_frame_timings_submitted` warning
on the spin commit, the same one the popover shows in the probe.

**Pre-scramble (2026-11-05, user call): the module does it.** It is a
**global preference** (`Preferences.preScramble`, an entry row on the
Scramble page of the Preferences dialog), not a popover row and not
per-type: `main.ts` hands it to the worker with every request, and the
worker sets it as csTimer's own `preScr` global (`cstimer.setGlobal`) before
generating. The module then draws the diagram from that setup, so there is
**no text prefixing anywhere** — the scramble text stays the bare scramble.

Measured, and the reason for this split: `setGlobal('preScr', 'y')` changes
`getImage(scramble, type)` for the same scramble (3x3 and 4x4, SVG content
differs), while `getScramble` ignores the setting and also ignores the
scrambler's third argument (`getScramble('333', 0, true)`), so the module
cannot put the setup into the text even if asked.
`tools/prescr_probe.mjs` holds the one-scramble-two-diagrams experiment.

**Fast 4x4 (2026-11-05).** A `Fast scramble` switch in the type control's
popover, shown only where `fastScrambleType()` has an answer — today just
`444wca` → `444m`. It swaps the id in the generator only, so the chosen type
stays what the session and the header show, and both scrambles are 40 moves.
Session-only, like the length. Neutral orientation stays out (finding above).

**Checkpoint for the user:** pick `WCA > 3x3 mbld`, set the count to 3 and
get exactly three numbered scrambles; switch to `3x3x3` and watch the arrow
grey out while the type button still opens the picker (`333` has
`defaultLength: 0`). Then put `y` in Preferences → Scramble → Pre-scramble
and watch the diagram turn with the scramble on screen, text unchanged.

### M9 — landed 2026-11-06 (i18n)

Order settled 2026-10-05: i18n goes **before every string-heavy feature**
(M10 and M11), so those are written translated instead of swept afterwards.
M8 (scramble options) sits *ahead* of it — pulled forward 2026-10-10 — so
its handful of new labels are swept by this milestone rather than born
translated. That is deliberate: M8 is small enough that sweeping it costs
nothing, and waiting behind i18n would have delayed it for no gain.

- **Runtime** — `src/core/i18n.ts` (pure: no `gi:*`, no Node): `setLocale(tag)`,
  `t(key, params?)`, plurals via `Intl.PluralRules`, `formatCount()` and
  `formatDate()` wrappers. A module-level locale, not a translator object
  passed to every widget factory (decision 11).
- **Catalogs** — `src/locales/en.ts` (`as const`, source of truth) and
  `src/locales/zh-CN.ts` typed `Record<keyof typeof en, Message>` so the
  compiler lists every missing translation. Key style: dotted by area
  (`menu.*`, `prefs.*`, `stats.*`, `transfer.*`).
- **Preference** — `language: 'system' | 'en' | 'zh-CN'` on `Preferences`,
  validated in `normalizePreferences` with a test; default `system`, resolved
  once in `main.ts` (before anything builds UI) and passed to `setLocale`.
  Changing it → "restart to apply" toast.
- **Sweep** — every literal in `src/ui/*`, plus `src/main.ts`'s menus,
  toasts and tooltips, plus `src/ui/shortcuts.ts`. Scramble *group* names
  (44) get translated; the 209 type names stay English for now.
- **Timestamps stay as they are** — `formatTimestamp`/`formatFullTimestamp`
  are deliberately compact and numeric (already locale-neutral, and the list
  column is narrow); `Intl.DateTimeFormat` is used for the new PB-history
  dates in M11, where there is room.
- **Stock strings (probed 2026-11-06)** — node-gtk itself never calls
  `setlocale`/`bindtextdomain` (grepped, no matches), but GTK's own
  `gtk_init` does call `setlocale`; under `LANG=zh_CN.UTF-8`,
  `g_dgettext("gtk40", "Close")` answers 关闭. GTK's and libadwaita's own
  labels therefore localise when the desktop has their translations; our
  catalogs cover every app-owned string either way.

**Landed 2026-11-06.** `src/core/i18n.ts` carries the module-level locale,
`t(key, params?)`, `Intl.PluralRules` selection and `formatCount`/`formatDate`;
`src/locales/en.ts` is the source of truth and `zh-CN.ts` is a
`Record<MessageKey, Message>`, with `npm test` at 267. `Preferences.language`
(`system | en | zh-CN`) is validated per field and resolved once in `main.ts`
before the window exists; changing it toasts a restart reminder. Every literal
in `src/ui/*`, `src/main.ts`'s menus/toasts/tooltips and the shortcuts dialog
now goes through `t()`; the 44 scramble *group* names and the four picker
sections are translated, the ~209 type names stay English.
`tools/i18n_probe.mjs` builds the timer, Preferences and the shortcuts dialog
under `zh-CN` and reads the labels back from the widget tree.

**Migrated to gettext 2026-11-15.** The typed Rust catalogs were correct for
two languages and wrong for the third: adding one meant porting the whole
table, and `one`/`other` was all any plural could be. `src/locales/en.rs` is
now the msgid table, `po/zh_CN.po` carries the Chinese, and the `.po`
header's `Plural-Forms` picks the form — so Polish or Russian would be a
`.po`, not a `match`. `tests/i18n_catalogs.rs` replaces the compiler's
exhaustiveness check: every key translated, no placeholder lost, template in
step with `en.rs`. `cargo run --bin i18n_pot` writes
`po/puzzle-timer.pot`; `msgmerge` folds it into each translation. Costs: one
build prerequisite (`msgfmt`), one new module (`src/platform/i18n.rs`, which
owns `setlocale`/`bindtextdomain`/`LANGUAGE` so `core/` stays pure), and the
loss of per-key translations for identical English — `Sessions`, `Moves`
and `{count} solve` each folded to the one reading that fits both uses.

**Checkpoint for the user:** switch Language to 中文, restart, read back the
sidebar app menu, the app-functions menu, Preferences and Statistics.

### M10 — landed 2026-11-06 (csTimer import/export)

- **Codec** — `src/core/csTimerFormat.ts`: `parse(text) → { sessions, warnings }`
  and `format(sessions) → text`, following §5's format table exactly.
  Round-trip tests are the point of the file.
- **Import mapping** — penalty `0/2000/−1 → absent/'plus2'/'dnf'`;
  `date × 1000`; the session's `scrType` applied to every solve (validated
  against the catalogue, else the default); names truncated to 40 and deduped
  by `SessionLibrary`; comments truncated to 500 (**`MAX_COMMENT_LENGTH`** —
  a longer one passes our parser but is then rejected by `isSolve` on the
  next load and would vanish silently); phase splits dropped and counted.
  Sessions ordered by `rank`, each created via `SessionLibrary.create()` and
  seeded straight into `Session` + `scheduleSave()`.
- **Export** — all sessions, `properties = { sessionN, sessionData }`; the
  save dialog follows immediately (no extra confirmation, decision 12).
- **UI** — `app.importData` / `app.exportData` on the app-functions menu,
  `<Ctrl+O>` / `<Ctrl+Shift+S>` (both free as of 2026-10-05; verify with
  `Gtk.acceleratorParse`), entries in `Adw.ShortcutsDialog`.
- **Probe first** — `Gtk.FileDialog.open/save` are typed
  (`node_modules/.node-gtk-types/Gtk-4.0.d.ts:25093`, `open`/`openFinish`,
  `save`/`saveFinish`) and `AsyncCallEnvironment` looks like exactly the
  machinery a GIO async callback needs, but no one here has called one.
  Fallback is `Gtk.FileChooserNative`.

**Landed 2026-11-06.** `src/core/csTimerFormat.ts` parses and writes the
format above; `src/core/sessionImport.ts` turns parsed sessions into library
entries, and `SessionLibrary.create` gained a `beforeAnnounce` hook so the
caller seeds the new `Session` before the list can load an empty file for it.
Import validates the session type against the catalogue, dedupes names with a
numeric suffix, truncates comments, counts dropped phase splits and reports
malformed rows without losing the rest. Rows without a date — csTimer leaves
the element off older solves — still import, with 0 for the timestamp and a
blank date. Sessions are created with
`activate: false` and the import switches once, to the first one, so a
multi-session file does not queue a scramble for every type it passes
through. The solve list and stats strip re-render only when the active
`Session` object changes, not on every library event: rebuilding a 50 000-solve
list once per created session froze the window for ~9 s on a 15-session
import, and the same import now takes ~55 ms. Export writes
`properties = { sessionN, sessionData }` and opens the save dialog directly.
`src/platform/files.ts` does the async read/write; `main.ts` owns the two
dialogs, the menu entries and `<Ctrl>O` / `<Ctrl>Shift+S`.

**File dialog probe (2026-11-06).** `tools/file_dialog_probe.mjs` calls the
real `Gtk.FileDialog`: the async callbacks fire under node-gtk with three
arguments, and a `Gio.Cancellable` makes `openFinish`/`saveFinish` throw
"Dismissed by user" / "Cancelled by application" rather than aborting. The
filter (`patterns: ['*.json', '*.txt']`, because csTimer's own backups
are `.txt` files of JSON) attaches without trouble. Under Xephyr
the dialog is portal-backed and does not map in the nested display, so the
file-picking half is a real-desktop checkpoint; `tools/import_probe.mjs`
covers the file → sessions → index → files → export path headlessly.

**Checkpoint for the user:** import a csTimer file and watch the sessions
appear; export it back and open the result in csTimer.

### M11 — landed 2026-11-08 (records and statistics)

- **`core/stats.ts`** — add `ao50`, `ao100`, `ao1000` to `SPECS` (the trim
  rules stay csTimer's `[1,1]`), spread (σ over finite effective times,
  best/worst/range — cross-check csTimer's `timestat.js` while implementing),
  and the incremental sorted window of decision 13.
- **`core/records.ts`** (new) — `pbHistory(solves, kind)` →
  `{ value, setAtMs, solveId, heldUntilMs | null }[]`. Strict improvement
  only; DNF is ∞ so it can never be a record (and an all-DNF session is
  handled the way `bestWindow` already handles it); a window can improve
  without a new single, so both are tracked.
- **`core/activity.ts`** (new) — local-day buckets, current and longest
  streak, best day, rolling counts. Day boundaries come from `Date` getters
  (local time, no `gi:`/Node needed).
- **`ui/statsPanel.ts`** — `Adw.ViewStack` + `Adw.ViewSwitcher` tabs:
  Summary (today's table), Records, Activity. Charts tab arrives with M12,
  and the later M12 passes fold the other two tabs away: Records and the
  overview figures join Summary, the heat map joins Charts.
- **`ui/statsStrip.ts`** and the list's ao5/ao12 columns are **unchanged** —
  the new windows are dialog-only.

**Landed 2026-11-08.** `core/stats.ts` carries the three long windows and
`spread()` (population σ, best/worst/range over finite times — the dialog no
longer shows it; it stays for the M12 charts); `core/records.ts`
is the strict-improvement history with `heldDays`/`heldSolves`; `core/activity.ts`
buckets local days, fills the last 14, and derives both streaks, the rolling
7/30-day counts and the best day. `ui/statsPanel.ts` puts them in three
`Adw.ViewStack` tabs — Summary, Records, Activity — with the documented
`Adw.ViewSwitcher` + `Adw.ViewSwitcherBar` pair, inside an `Adw.ToolbarView`
so the bar hands its height back to the stack: below the same 450 px
breakpoint as the table, the header swaps the switcher for an `Adw.WindowTitle`
and the bar appears at the bottom (node-gtk cannot box the documented
`title-widget = NULL`, so a real title widget takes its place). Choices worth
keeping: statistics are **per session** (an "all 3x3" scope would need its own
naming); the summary is a `Gtk.ColumnView` (a `Gtk.StringList` of row labels,
with each cell reading its value by position, so no custom GObject subtype);
total time lives in the overview figures; a current streak counts through
*yesterday* (the day is not lost until it has fully passed); the overview
figures and the thirteen-week calendar heat map (so a gap in a streak is
visible) started as two Activity sections and moved to Summary and Charts with
M12; the heat map is scaled against the busiest day *inside* its window and leaves future
days blank, and its cells grow as squares with the card width instead of
widening the gaps; an undated imported solve is counted separately instead of
becoming 1970. `tools/stats_probe.mjs` checks the tabs, the summary
ColumnView, the seven record expanders, the 91-cell heat map and tab switching
headlessly. The strip and the list's ao5/ao12 columns still know only their own
two windows.

**Checkpoint for the user:** the Personal bests section dates and "held
for" figures against what you remember of your own PBs.

### M12 — landed 2026-11-10 (charts)

- **`core/charts.ts`** — `histogram()` counts finite times into csTimer's
  automatic step ladder (about ten bins), and `trend()` returns single /
  ao5 / ao12 points normalized to 0…1 plus the value-axis ticks. DNFs are
  gaps in both.
- **`ui/charts.ts`** — one `chartFrame()` keeps the y-label rail, grid lines
  and plot padding aligned. Cairo draws rectangles and paths only; every
  label is a `Gtk.Label`, including the three-cell x axis and the trend
  legend. The distribution has no value axis — heights are relative to the
  busiest bin — and the trend labels whole seconds (one decimal below a
  second), so the rail stays narrow and the plot takes the rest.
  `Gtk.DrawingArea.setDrawFunc` and `setSourceRgba`/`stroke`/`fill` were
  probed under node-gtk before use (rule 6).
- **The tabs** — **Summary** and **Charts** only. Summary carries the
  averages table, the overview figures and the PB history (Personal bests);
  Charts carries the time distribution, time trend and the Recent days heat
  map.
- **`tools/stats_probe.mjs`** now checks two tabs, the table, figures and
  PB history under Summary, the heat map under Charts, both canvas names,
  and that both canvases get a real allocation after switching to Charts.

**Checkpoint for the user:** open Statistics → Charts on a session with
solves; the bars should track the spread of times, and the gray/red/blue
lines the singles, ao5 and ao12 over solve order. Scroll down for the heat
map, now at the bottom of the same tab.

### M16 — landed 2026-11-16, published 2026-11-18 (AUR package, Rust)

Opened 2026-10-06 as the one exception to the packaging line in §1. The
package was originally the node-gtk tree; **since M18 (2026-11-10) it packages
the Rust binary instead.** The old Node measurements stay in the `legacy`
branch's plan and in this file's history; nothing in them applies to the Rust
package.

**Blockers, both deliberate:**

- **M18 must reach parity first.** A package is the port's first release, not
  a parallel product. **Cleared 2026-11-14** (`v0.4.0`).
- **The repo must be public at tag time.** `makepkg` fetches every `source=()`
  entry over plain HTTP, so `github.com/xlucn/puzzle-timer` as it stands is
  unbuildable for anyone without SSH keys. **Cleared 2026-11-16**: the tag
  tarball answers 200 to an unauthenticated GET.

**The recipe** is `packaging/aur/PKGBUILD` for **`puzzle-timer-git`**, which
tracks `main`; a release package (`puzzle-timer`) is the next-tag job: the
same recipe with a literal `pkgver`, a release-tarball `source=` and a
checksum, instead of `pkgver()` and `SKIP`. It lives in the source tree so it
is reviewed with the code and copied to the AUR repository at submission. The
AUR's own `.SRCINFO` is generated when it is needed
(`makepkg --printsrcinfo > .SRCINFO`) and deliberately not tracked here.

- `source=("$pkgname::git+$url.git#branch=main")`; `pkgver()` turns
  `git describe --long --tags` into `<tag>.r<count>.g<hash>` — the usual VCS
  form — and strips the tag's leading `v`, because pacman sorts
  `v0.4.0.r14.g2526067` *below* `0.4.0` (`vercmp` gives -1) and an AUR helper
  would then keep offering the same build as an update. The `r<count>` keeps
  every commit sorting above the one before; the fallback covers a clone with
  no tags.
- `depends=('gtk4' 'libadwaita' 'webkitgtk-6.0')` — the last one provides
  `libjavascriptcoregtk-6.0`. That is the price of embedding the scramble
  engine without shipping V8: **measured 138.6 MiB installed** on top of
  gtk4's 54.0 MiB and libadwaita's 5.3 MiB, so a GNOME box already has it
  (Epiphany, Help) and a bare one pays it once. A V8 static build stays the
  alternative if that trade is ever wrong.
- `makedepends=('rust' 'pkgconf' 'meson' 'git' 'gettext')`: `rust` brings
  cargo, `git` is what a VCS source needs, and gettext compiles the catalogs
  during `cargo build`.
- `build()`/`package()` are `meson setup --buildtype=release --prefix=/usr` +
  `meson compile` + `DESTDIR="$pkgdir" meson install -C build`. Meson owns
  every path the package installs — binary, desktop entry, all three icon
  directories, the licence and the gettext catalogs — and it bakes the prefix
  into the binary so `$prefix/share/puzzle-timer/locale` is found at runtime
  (the catalogs left `$datadir/locale` on 2026-11-19 because Flatpak splits
  that directory into a language-filtered extension; see M17). A bare
  `cargo build` would leave the binary reading `OUT_DIR` and quietly stay
  English, which is why the -git package does not use one.
- The entry lands as `io.github.xlucn.PuzzleTimer.desktop`, the application
  id, because the shell pairs a window with a `.desktop` file by that name;
  the first install showed the generic icon, which is what put
  `tests/desktop_entry.rs` around the naming. `provides`/`conflicts` on
  `puzzle-timer` keep it from being installed beside the release package.
- The app's data directory and JSON schema do not move: a user upgrading from
  `0.3.0` keeps every solve.
- `check()` is deliberately empty: `cargo test` needs a second compile and the
  suite already gates CI on every push.

**Measured 2026-11-16** (a -git build at `d745f10`, Arch's rust
1.99.1/gtk4 4.24.1/libadwaita 1.10.0/webkitgtk-6.0 2.54.2): `pkgver`
`0.4.0.r246.gd745f10` under the first `pkgver()` (commit count from the root),
1,971,360 B stripped binary, 868 KiB `.pkg.tar.zst`, with
`usr/bin/puzzle-timer`, the entry, the five icons and
`usr/share/puzzle-timer/locale/zh_CN/LC_MESSAGES/puzzle-timer.mo`. The binary
contains `/usr/share/puzzle-timer/locale` and no build directory. `namcap` reports only
implicitly-satisfied dependencies (glib2, pango, cairo, libgcc, glibc,
hicolor-icon-theme) and the `ld-linux` false positive every Rust package gets.
`xprop` on the installed window gave
`_GTK_APPLICATION_ID=io.github.xlucn.PuzzleTimer` and
`WM_CLASS="puzzle-timer"`, which is the pair the entry name and
`StartupWMClass` follow. The `git describe` form now in the file yields
`0.4.0.r14.g2526067` at HEAD (`r14` counts commits since `v0.4.0`) and
`vercmp` puts it one above `0.4.0`.

**Published 2026-11-18:** the AUR repository exists and the package page is
live at <https://aur.archlinux.org/packages/puzzle-timer-git> — maintainer
`xlucn`, `provides`/`conflicts` on `puzzle-timer`, dependencies exactly
`gtk4`, `libadwaita`, `webkitgtk-6.0`, makedeps `rust`, `pkgconf`, `meson`,
`git`, `gettext`. The `.SRCINFO` snapshot read from the
RPC says `0.4.0.r13.gd745f10-1`; that is only the state at push time, since
`pkgver()` recomputes from the clone on every build, so a `-git` install
tracks `main` and currently lands on the newer `r…` form. Nothing else gates
M16.

The AUR copy is hand-maintained and no longer byte-identical to
`packaging/aur/PKGBUILD`: it carries the maintainer's e-mail, a shorter
`pkgdesc`, and none of the tree's explanatory comments. The logic is the
same (VCS source, `git describe` pkgver, Meson build/package). If the tree
copy is meant to stay the reviewed one, reconcile it deliberately rather than
copying over the published file.

### M17 — open 2026-11-18, repurposed for Flatpak

Opened 2026-10-31 by the M15 verdict as an **aarch64 `apk` for
postmarketOS/Alpine**; **on 2026-11-18 the user dropped Alpine and put
Flatpak in this slot instead** (local build first, Flathub submission later).
The APKBUILD was never written, so nothing is left behind: M15's phone verdict
stays as a record of the runtime, not as a packaging target, and
`touch`-specific acceptance now lives only in that record.

**Why the runtime does the work.** `org.gnome.Platform//51` already ships
GTK 4.24.0 (`libgtk-4.so.1.2400.1`), libadwaita 1.9 and JavaScriptCore 6
(`libjavascriptcoregtk-6.0.so.1.8.8`, plus `libwebkitgtk-6.0.so.4`), so the
Flatpak bundles no JSC and the binary links the runtime's copy exactly as the
AUR build links Arch's. That is the property that made JSC the default engine
in the first place; a Flatpak built on `org.gnome.Platform` preserves it.

**The manifest** is `packaging/flatpak/io.github.xlucn.PuzzleTimer.json`:
GNOME Platform/SDK 51, `org.freedesktop.Sdk.Extension.rust-stable//26.08`
(rustc 1.98.0), `command` = `puzzle-timer`, Meson as the build system, and a
`type: dir` source pointing at the tree, skipping `.git`, `builddir`, `target`
and `.flatpak-builder`. Finish-args are Wayland with an X11 fallback, IPC,
`--device=dri` for the renderer and `--socket=pulseaudio`. The app module
passes `--share=network` while the crates are not vendored — see the Flathub
half below; it is the one line a submission may not keep.

**Icon.** A Flatpak exports an application's icon out of `/app/share/icons`
only when the file is named after the application id. The first export
answered `Icon referenced in desktop file but not exported: puzzle-timer`,
because the entry still said `Icon=puzzle-timer`, so **the icon and `Icon=`
were renamed to `io.github.xlucn.PuzzleTimer`** on 2026-11-19 — the name the
SVGs, the About dialog and the window now all carry. The entry stays
`io.github.xlucn.PuzzleTimer.desktop`.

**Audio:** the app plays its inspection beeps by spawning `pw-play` →
`paplay` → `gst-launch` → `aplay`. The runtime carries the first, second and
third (`aplay` is the missing one), and `paplay` reaches the host's
PulseAudio socket: it got as far as opening its input file. `pw-play` does not
— `pw_context_connect() failed: Host is down` — because the sandbox mounts the
Pulse socket, not PipeWire's native one, so the chain falls through to
`paplay`. Whether a beep is actually audible is a checkpoint for an installed
build; the nested display has no sound device of its own.

**Catalogs.** The first export produced an empty `…Locale` extension: Flatpak
splits `$datadir/locale` out of the app into a language-filtered extension and
deploys only the subpaths that match the session's languages, so an English
session received no `zh_CN` catalog — and this app can select Chinese from its
own preferences whatever the session says. Setting
`flatpak config --user --set languages "en;zh"` and updating filled the
deployment, which proved the filtering rather than a broken build. The
catalogs now install to `$datadir/puzzle-timer/locale`, which Flatpak ships
with the app unconditionally (one `.mo`, a few KB); the baked
`PUZZLE_TIMER_LOCALEDIR` and BUILD.md moved with them.

**Local build (this stage).**

```
flatpak remote-add --user flathub https://dl.flathub.org/repo/flathub.flatpakrepo
flatpak install --user flathub org.gnome.Sdk//51 \
    org.freedesktop.Sdk.Extension.rust-stable//26.08
flatpak-builder --user --install --force-clean \
    --state-dir=builddir/flatpak \
    packaging/flatpak/io.github.xlucn.PuzzleTimer.json
flatpak run io.github.xlucn.PuzzleTimer
```

`--user` installs only see user-scope remotes: on this machine `flathub` was
system-wide (and `flatpak-builder`/`flatpak install --user` then answered
"No remote refs found for 'flathub'"), so the remote and its trusted key had
to be added to the user installation. Pointing it at the USTC mirror is what
made the 875 MB SDK + 557 MB extension download work here.

**Flathub half (later, separate call).** It needs what a local build does not:
vendored Cargo sources (`cargo-sources.json` from `flatpak-cargo-generator`,
plus `--offline` and no `--share=network`), a `finish-args` audit, and the
app-id ownership check.

The AppStream entry landed early, on 2026-11-20, because its absence is
visible: Flatseal showed the app with an unknown author and version, since
Flatpak takes those from `$datadir/metainfo`. `data/io.github.xlucn.PuzzleTimer.metainfo.xml`
now carries the id, summary, description, developer (both the `<developer>`
element and the deprecated `<developer_name>` some readers still use), licence,
URLs, OARS rating, a screenshot pointing at `docs/main-window.png` on `main`,
and `0.4.0` as the newest release; `appstreamcli validate` passes and
libflatpak reports `Puzzle Timer` / `0.4.0` / `GPL-3.0-or-later` from the
installed app. Flathub will want that screenshot hosted somewhere stable
rather than on a branch, which is a submission-time decision.

**CI (2026-11-20, aarch64 2026-11-22):** `.github/workflows/build.yml` builds
two files per architecture per push to `main`, tag or manual run — the Meson
install tree as a tarball and a `.flatpak` bundle — and hands them to one of
two release jobs. Pull requests build but publish nothing.

Both architectures build **natively**, with no Arch container and no
cross-compilation. The tarball runs on `ubuntu-26.04` and `ubuntu-26.04-arm`,
installs GTK 4.22, libadwaita 1.9, JavaScriptCore 6, Meson and a Rust toolchain
from apt, and runs `cargo test --locked` before
packaging. This works because the app's `gtk4` feature floor is `v4_22`: no
4.24-gated symbol is used, so the newer crate feature was only a build
constraint. The cost is a glibc floor of the 26.04 release, which is the
current LTS — the 24.04 tarball would not run. The Flatpak builds inside
Flathub's `gnome-51` action image on the same two runners; that image is a
multi-arch manifest, so the arm64 runner pulls an arm64 image, and the
manifest's `org.gnome.Platform//51` supplies GTK 4.24 there rather than the
distribution's.

A push to a branch, or a manual run, replaces **one rolling pre-release**, the
tag `snapshot`: that job deletes the release and its tag and recreates them on
the current commit, so the Releases page holds one set of files for the newest
build rather than one set per push, and the workflow artifacts are only the
handoff from the build jobs to it.

A `v*` tag goes to `release` instead: the files are renamed after the version
(`puzzle-timer-0.4.0-linux-x86_64.tar.gz`), the release is created as
`v<version>` marked latest, and **the notes are that version's `CHANGELOG.md`
section**. The changelog is the right source because its entries are written
for users, while `--generate-notes` would publish commit subjects. The job also
refuses a tag that does not match `Cargo.toml` or a version with no changelog
section, and a re-run of the same tag replaces the files and the text instead
of failing on an existing release.

The build jobs' files carry the label
`puzzle-timer-<version>.r<commits>.g<sha><suffix>-<platform>-<arch>.<ext>` while
they are workflow artifacts, for example
`0.4.0.r33.g58972eb-nightly-linux-x86_64`: every push to `main` builds the same
unreleased `Cargo.toml` version, so the version alone cannot say which build a
run produced, and this is the string
`packaging/aur/PKGBUILD`'s `pkgver()` gives the -git package, so a run's files
and a local `-git` install can be compared. A `version` job reads both
(`fetch-depth: 0` for `git describe`) and publishes the label, because the
tarballs and the bundles must not disagree about the name of the same commit.
It also publishes `suffix`: `-nightly` for anything but a `v*` tag, empty for
a tag, so a release's files never claim to be a development build.

A development build also **reports the label as its version**. `meta::APP_VERSION`
is Cargo's version unless the build sets `PUZZLE_TIMER_VERSION`, which the
tarball passes to Meson's Cargo run and the Flatpak writes into the manifest's
`build-options.env` (flatpak-builder has no `--env` for the action to pass).
`meta::CARGO_VERSION` stays the released version, so the metainfo check and
the About release notes keep pointing at the `0.4.0` section rather than a
label no changelog has. A local build sets nothing and still says `0.4.0`.

The snapshot's assets drop the label again but keep the marker:
`puzzle-timer-nightly-linux-x86_64.tar.gz`,
`puzzle-timer-nightly-linux-aarch64.tar.gz`, the two matching `.flatpak` files
and one `SHA256SUMS`. It is a single moving target, so
`https://github.com/xlucn/puzzle-timer/releases/download/snapshot/puzzle-timer-nightly-linux-x86_64.flatpak`
has to stay valid from one commit to the next for a script to fetch it; the
label lives in its title and notes instead, and the tarball unpacks to a fixed
`puzzle-timer/` root for the same reason. A versioned release keeps the
version in its asset names and carries no `-nightly`, since several of them
stay on the page.

Two consequences of the rolling release: a push that lands while an older run
is between its delete and its create cancels that run
(`cancel-in-progress`) and leaves no release until the next push, and the
release has no history — an older snapshot cannot be downloaded again once
replaced.

**Checkpoint for the user:** install the local build, launch it from the
launcher (icon, not a generic one), generate a scramble in 3x3 and 5x5, switch
to 中文 and restart, open About and read `0.4.0`, and record a solve; the data
files must land in the sandbox's `~/.var/app/io.github.xlucn.PuzzleTimer`
and survive a restart; the inspection beeps are expected to fall through to
`paplay` there, so listen for them.

### M18 — landed 2026-11-14 (Rust port, `v0.4.0`)

Landed as `v0.4.0` on 2026-11-14: every exit criterion below was measured,
the tag is cut, and `main` carries the Rust app. One post-release fix
(`b9449f0`) puts touch back in charge of the timer whatever `mouseStart`
says; the release candidate had tied both to the option.

Opened 2026-11-10 by user call: **the node-gtk/TypeScript stage is temporary;
the app is ported to Rust in `main`, and the v0.3.0 tree is frozen on branch
`legacy`.** M18 is a rewrite of the same app, not a feature release: parity is
the exit condition, and new features wait.

**Why Rust (and why not Vala yet).** `RUST-PORT.md` measured the module
question: every candidate engine reproduces all 206 scrambles byte-for-byte,
so the dependency is **embedded, not ported**. Six engines were tested;
JavaScriptCore 2.54 ships as a system library, needs a ~10-function host shim,
and keeps the binary small. On the GUI side, `gtk4` 0.11.5 binds up to GTK
4.24 and `libadwaita` 0.9.2 up to libadwaita 1.9 (the app uses no 1.10-only
accessor), so the newest widgets the app needs are available. The GTK feature
floor is 4.22 rather than the crate's newest, because no 4.24-gated symbol is
used and Ubuntu 26.04 — the CI runner — ships GTK 4.22. Rust also gives
`cargo test` a clean home for `core/`'s 2,053 test lines and memory safety for
the callback-heavy UI. Vala is measured in §10 of `RUST-PORT.md` and gets its
own comparison milestone (M19) rather than a coin flip now.

**Stack:**

| Layer | Choice |
|---|---|
| UI | `gtk4` 0.11 (`v4_22`) + `libadwaita` 0.9 (`v1_9`) — crate import names are `gtk4`/`libadwaita` in these versions; 4.22 because no 4.24-gated symbol is used and Ubuntu 26.04 ships 4.22 |
| scramble engine | JavaScriptCore 6 (`javascriptcoregtk-6.0`), bound with the 8-function FFI proven in `tools/rust-embed/probe-jsc`. **JSC is the default for binary size**; **V8** (`v8` crate) is the alternative when a self-contained engine beats the 139 MiB `webkitgtk-6.0` dependency. Both sit behind `src/scramble/`'s `ScrambleEngine`. |
| scramble module | vendor `cstimer_module` 0.1.5's bundle; evaluate the shim once per context; never reimplement the maths |
| core | pure Rust modules, no GTK/JSC/IO; `cargo test` |
| persistence | `serde_json` + the existing atomic-write rules and XDG paths |
| CSPRNG | OS entropy (`getrandom` or `/dev/urandom`) |
| i18n | gettext: English msgids in `src/locales/en.rs`, `po/*.po` catalogs, `msgfmt` at build time |
| charts | `gtk4::DrawingArea` + `cairo` |
| audio | spawn the same `pw-play`/`paplay`/gst/`aplay` fallback |
| build | Cargo; one binary plus `data/` (desktop file and icons); the stylesheet and changelog are embedded |

**Port order** (each step keeps the tree compiling and tested):

1. **Scaffold + engine.** Cargo project, minimal Adw window, vendored bundle,
   JSC context on one worker thread, seed + `getScramble`/`getImage` over a
   channel, and a sweep binary that proves `OK=206 images=177 failures=0`.
2. **Core, in dependency order.** `time`, `timer`, `stats`, `charts`,
   `records`, `activity`, `session`, `sessionLibrary`, `csTimerFormat`,
   `sessionImport`, `scrambleTypes`, `scrambleFeed`, `layout`, `i18n`,
   `preferences` — porting each module's tests with it.
3. **Platform.** Store (same paths/schema/atomic rename), random, audio, meta
   (version from `Cargo.toml`, release notes from `CHANGELOG.md`).
4. **UI shell.** `Adw.OverlaySplitView`, `Adw.Breakpoint`s, the sidebar and
   header, timer readout, scramble panel, the continuous-size plumbing from
   `Gdk.Surface::layout`, CSS.
5. **UI features.** `Gtk.ColumnView` list + factories, editors, session
   manager (including drag reorder), statistics (Summary + Charts + heat
   map), preferences, shortcuts, About, import/export file dialogs.
6. **Parity + cutover.** Probe suite, live keyboard/touch checkpoint, data
   round-trip against a real `~/.local/share/puzzle-timer` tree, then tag
   `0.4.0`.

**Hard rules carried into the port:**

- **Data compatibility is not optional.** The Rust app reads the same
  `sessions/_index.json` and per-session files, with the same schema and
  quarantine rules; a user must be able to upgrade without losing solves.
- **A scramble never runs on the main thread**, and **one thread owns the JSC
  context**; results come back to the UI through a channel + idle, never by
  touching the context from a second thread.
- **`core/` stays free of GTK, GLib, JSC and IO**, so its tests run headless
  exactly like the Vitest suite did.
- **No bare user-visible literals.** The typed catalogs are ported before the
  string-heavy UI; `en` remains the source of truth and the compiler must
  catch a missing key.
- **Native adaptive widgets, not reimplementations.** `Adw.OverlaySplitView`,
  `Adw.Dialog`, `Adw.PreferencesDialog`, `Adw.ToastOverlay`,
  `Adw.StatusPage`, `Adw.ViewSwitcher` + `ViewSwitcherBar`; sizes stay a
  continuous function of the window.
- **No feature work disguised as porting.** A missing feature is a parity
  bug, not an excuse to redesign it; record genuine bugs instead.

**Risks to probe early:**

- libadwaita-rs 0.9.2 stops at `v1_9`; the app uses `Adw.Sidebar` (1.9), not
  the 1.10-only `prefix`/`suffix`, but re-check every new widget against the
  crate features.
- `webkitgtk-6.0` is a 139 MiB installed dependency on a bare system; M16/M17
  must decide whether that is acceptable or whether V8 static is the better
  package.
- `Gtk.ColumnView` factories, drag-and-drop, Cairo draw functions and
  `Intl`-style date formatting all need a Rust shape; each gets a small probe
  before the UI around it.
- The Node probe suite (`.mjs` files) does not run against Rust. Port the
  behavioural checks to Rust probe binaries under `tools/`; keep the
  checkpoints, not the implementation.

**Landed (2026-11-11 → 2026-11-12):** `main` is the Rust crate. All fourteen
`core/` modules are ported with their tests (327 tests), `platform/` holds the
store, entropy, audio, metadata and transfer, and `scramble/` runs the bundle
on its own thread behind `ScrambleEngine`. The UI is the real shell: sidebar,
`Gtk.ColumnView` list with undoable delete, timer over the core state machine,
scramble panel with the diagram, the type picker and its options, statistics
(Summary + Charts + heat map), preferences, shortcuts, the session manager
with drag reorder, and csTimer import/export.

Three parity checks are green as of 2026-11-12:

- `cargo run --release --bin scramble_sweep -- --dump | md5sum` gives
  `7750f9e8e1eaf18540c43a8ec7f6d574`, the Node reference's hash — the port's
  own bridge reproduces seed parity, not just the probes.
- A copy of a real `~/.local/share/puzzle-timer` tree (18 index entries, 15
  session files) loads, runs and quits byte-identical; deleting `_index.json`
  makes the app rebuild and write it back once.
- Keyboard checkpoints under Xephyr: a space-hold solve records with its
  scramble, and Ctrl+N/S/M/E/T/,/?/O/Shift+S and F2 all reach their dialogs.

**Parity audit (2026-11-13 → 14):** every file in `legacy:src/ui/` was read
beside its `src/ui/` counterpart, one at a time, plus the pieces of `main.ts`
that build the shell. "Green" had only meant *the feature exists*; the audit
asked whether it is the same widget doing the same thing. It mostly was — the
scramble panel's ghost/pending/error rule, the options popover, the statistics
page and its charts, the time formatter and the font-size provider already
matched line for line — but eleven differences were real, and each is now a
commit rather than a note (two more came out of the live checkpoint run, at
the end of the list):

- the window used the *measured* content width on its first pass, so the timer
  opened at the small size until the first resize (`ff9f2d5`), and the frame
  clock ran whether or not anything was moving (`ff9f2d5`);
- renaming a session and creating one had two different prompts; they are the
  same dialog with the same validation (`db64eb9`);
- the session manager did not follow a switch made in the sidebar (`4253b2b`),
  and the shortcut list was grouped by module instead of by the original's
  order (`ce0953b`);
- the solve editor opened on Cancel's neighbour at 440 px with no suggested
  action and stripped the catalogs' Alt+O/2/D mnemonics (`a0be680`);
- one generic toast stood in for the three store notices, and a session file
  that failed on first touch — not at startup — said nothing (`baa8352`);
- the main menu had three sections, no Statistics, an unnamed About and a
  static Fullscreen label (`f1a4438`);
- the readout asked to expand past its text and scored the inspection
  countdown on one state too many (`c38160f`);
- the type picker was one flat searchable list rather than the original's
  two-level `Adw.NavigationSplitView` + `Adw.Sidebar` with its 540 px
  collapse (`40b75cb`);
- a stored type id the catalogue does not know was adopted anyway (`ddceb71`);
- the length spinner stepped by ten on PageUp/PageDown (`9fefe4d`);
- recording a solve never reached disk until the window closed: the store
  queued the bytes and nothing armed its debounce clock (`6b39bf7`);
- a rewritten file had its keys sorted and its whole numbers printed `…​.0`,
  which is not the shape v0.3.0 wrote (`1c9cc83`).

Nothing from the audit is left open. The legacy `src/core/` list differs only
by `calendar.rs` (the GLib date formatter's month names, which `platform/date`
owns) and by tests moving next to their modules.

**Measured build (2026-11-14, `2cdf1fc`):** a clean `cargo build --release`
gives a **2,758,944 B** `puzzle-timer` (1,982,432 B stripped); the sweep
binary is 1,064,488 B (819,288 B stripped) and links
`libjavascriptcoregtk-6.0.so.1`. The earlier 614 KiB figure was the bare
scaffold, before the UI was ported. The full
206-type sweep through the Rust bridge reports `generated OK=206 empty=0
images=177 failures=0 total=206`. The JSC library's 139 MiB installed
dependency is the trade-off M16 must weigh against a static V8 build; that
V8 backend would be a local change inside `src/scramble/`, not a rewrite of
the app.

**Exit criteria:** `cargo clippy --all-targets -- -D warnings` clean,
`cargo test` at least the v0.3.0 test count, the 206-type sweep green, the set
of live checkpoints signed off, existing data files open unchanged, and
`0.4.0` tagged.

**Port closed 2026-11-18.** A second, independent pass re-checked the port
against `legacy` rather than against the audit's own notes: the catalog is
215 `MessageKey`s for the legacy file's 215 keys, with no invented string and
no key left unused; preferences keep their three pages, thirteen rows,
defaults and clamps; the store keeps its paths, file versions, 250 ms debounce
and `*.corrupt-<ms>` quarantine; the accelerators, chart colours, 13-week heat
map and 250-scramble history match; 335 tests pass against v0.3.0's 329; the
sweep still hashes to `7750f9e8…`.

One drift came out of it: the solve editor collapsed a scramble at **120**
characters instead of the 200 v0.3.0 measured, so 30 catalogue types between
those lengths — 4x4, 5x5, clock, square-1, the 2–3–4 relay — arrived behind a
click that used to show the whole sequence. Fixed in `b0e4ef8`; the dialog is
the same 480 px, so the original measurement still holds.

The live half of this pass was blocked by the host, not the app: it has no X11
window manager (`sway` is Wayland and this `mutter` is the Wayland
compositor), so under Xephyr the window never becomes active, application
accelerators (`Ctrl+Q`, `Ctrl+T`, `Ctrl+,` …) do not fire, and pointer presses
are consumed without activating a row. Raw key events still reach the window —
a space-hold solve was recorded and written to disk — but dialogs cannot be
opened by keyboard here. Future sessions: run an X11 window manager on the
nested display (or accept controller-level checks only); the keyboard
checkpoints recorded on 2026-11-12 and the Adaptive Preview warning run remain
the live evidence.

### M19 — scheduled (Vala comparison, after M18/M16/M17)

Opened 2026-11-10 by user call: Rust ships first, then try the same port in
Vala and compare. This is an evaluation with a shipping-shaped slice, not a
second product running in parallel.

**Why it is worth measuring:** `RUST-PORT.md` §10 shows Vala embeds JSC through
the installed `javascriptcoregtk-6.0` vapi with no hand-written FFI, and the
`libadwaita-1.vapi` covers the installed 1.10 widgets. The porting surface is
the same ~7k non-test lines; the question is which language gets there with
less friction and stays maintainable.

**Slice to build:** window + sidebar + solve list + scramble panel + timer +
one statistics page + preferences, reading the same data directory. That is
enough to measure the hard parts (models/factories, breakpoints, dialogs,
signals, threads) without maintaining two full apps for months.
*(Superseded by the full-parity comparison plan below.)*

**Measure and record:** non-test LOC, build time and dependencies, binary and
package size, startup and scramble latency, test ergonomics, and how much of
the code is GObject boilerplate. The verdict is a comparison, not a cutover:
`main` stays Rust after the port, and any adoption is a separate later user
call that would reopen M16/M17 and M18's cutover version rather than shipping
both.

**Evidence to re-run first:** `tools/rust-embed/probe-vala/run.sh`.

### M19 — full-parity comparison plan (user call, 2026-12-05; role fixed 2026-12-06)

The block above described a **slice** for comparison. On 2026-12-05 the user
asked for a **full Vala port to feature and UI parity**, and on 2026-12-06
fixed its role: it is **only a comparison with Rust, for now**. `main` stays
Rust before, during and after the port; the Vala tree is a measurement
branch, not a release candidate, and nothing is adopted on the strength of
the comparison alone. A later user call may reopen adoption; until then the
Rust app keeps releasing and the Vala tree is not packaged for users.
Maintaining two full apps in parallel stays off the table.

**Branch and layout.** The work lives on branch `vala`, in a `vala/` subtree
with its own Meson project; the Rust tree is untouched there and stays
buildable, so both can be measured side by side and `main` merges into the
branch normally. Build with
`meson setup vala/builddir vala && meson compile -C vala/builddir`; test with
`meson test -C vala/builddir`. The app id carries a `.Vala` suffix so both
apps can run at once.

**Parity gate (all required before the comparison is called parity):**

- the 206-type sweep through the port's own worker: `OK=206`, 177 images,
  seed parity `7750f9e8e1eaf18540c43a8ec7f6d574`;
- a real session tree opens, records and quits byte-identical, including the
  250 ms debounce, atomic rename and `*.corrupt-<ms>` quarantine;
- 218 msgids × English/Chinese catalogs complete, placeholders intact, no
  bare user-visible literal (the catalog test landed at V6);
- every feature in §1 and the M0–M18 blocks: sessions and manager, solve
  list/undo, penalties and inspection/audio, statistics (summary, charts,
  heat map), type picker and options, preferences, shortcuts, About,
  import/export, CSS/theme;
- every adaptive decision matches: 540/800 bands, continuous sizes, diagram
  rows/columns/none, type picker 540, statistics 450, 360×294 floor;
- a live checkpoint at 360, 540, 801 and the default 900, plus keyboard and
  touch input;
- packaging: AUR and Flatpak build from the Vala tree as size and build
  measurements, not a release commitment; Windows is decided separately
  below.

**Port surface on current `main` (non-test lines).**

| Area | Lines | Vala home | Notes |
|---|---:|---|---|
| `core/` | 6,158 | `vala/src/core/` | pure Vala, no GTK; 18 modules including the 206-type catalogue |
| `ui/` | 6,586 | `vala/src/ui/` | 22 files; GObject subclasses, `Gtk.ColumnView` factories, breakpoints, dialogs |
| `platform/` | 1,184 | `vala/src/platform/` | store, date, audio, meta, random, transfer, i18n |
| `scramble/` | 1,041 | `vala/src/scramble/` | `ScrambleEngine` interface, JSC host and worker |
| `locales/` | 314 | `vala/src/locales/` | the 215 msgids; the `.po` catalogs stay |
| app/tools | ~310 | `vala/src/` | bootstrap, sweep, catalog extractor; Windows launcher is Rust-only glue |

**Stages (each ends with something runnable).**

1. **V0 — toolchain proof.** One Meson/valac binary that opens an
   `Adw.ApplicationWindow`, creates a `JSC.Context` on a `GLib.Thread`, and
   round-trips `getScramble` through a `GLib.AsyncQueue` + `Idle.add`. Run the
   fixed `probe-vala/run.sh` (now pointed at `vendor/cstimer_module.js`).
   Decide the version source (V0 is blocked on it; see below).
   **Landed 2026-12-06** — `vala/`, one binary, `--check` headless proof and a
   `meson test` entry; version from `vala/meson.build`.
2. **V1 — core.** Port in the existing dependency order (`time`, `timer`,
   `stats`, `charts`, `records`, `activity`, `session`, `session_library`,
   `cs_timer_format`, `session_import`, `scramble_types`, `scramble_feed`,
   `layout`, `i18n`, `preferences`), carrying the tests into `GLib.Test`.
   **Landed 2026-12-06** — all 16 modules, `json_number` folded into the
   codec; 272 `ok` cases in `meson test`, no failures (commit `88b6355`).
3. **V2 — platform and store.** Json-GLib parse/generate with a **custom
   number writer** so integers and key order match the Rust files; atomic
   writes, quarantine, debounce; CSPRNG from `/dev/urandom`; date, audio,
   metadata, gettext (`GLib.dgettext`) and the `.mo` install path.
   **Landed 2026-12-07** — store, index and preference documents are written
   by a serde_json-compatible pretty printer (two-space indent, `"key": value`,
   shortest-round-trip numbers) and asserted byte-for-byte against the Rust
   shape; 325 `ok` cases in `meson test`, no failures. The catalogs are the
   root `po/` symlinked into `vala/po/`, so `i18n.gettext()` compiles them into
   the build tree and installs `$datadir/puzzle-timer/locale` like Rust.
   Divergence: no `getrandom(2)` `CCode` binding — `/dev/urandom` through
   `GLib.FileStream` is enough for the Linux comparison; a Windows fallback
   stays open.
4. **V3 — engine.** JSC worker and the three-call host API; the sweep binary
   and the parity hash.
   **Landed 2026-12-07** — `scramble-sweep` drives the app's own JSC bridge
   over all 206 catalogue types with seed 42 and `getImage` in the same round
   trip, and its `id<TAB>json-string` dump hashes to
   `7750f9e8e1eaf18540c43a8ec7f6d574` — the Node reference value from
   RUST-PORT §2 — with `OK=206 empty=0 images=177 failures=0`. `--hash` is a
   `meson test` gate, so a shim or bundle drift fails the build. 327 `ok`
   cases headlessly (2 new: the flat catalogue order and serde-compatible
   string quoting).
5. **V4 — UI shell.** Window, bands, header/sidebar, timer, scramble panel
   and diagram, continuous-size plumbing from `Gdk.Surface` layout and the
   after-paint pass.
   **Landed 2026-12-08** — the window carries the three bands, the timer owns
   the view while arming/inspecting/solving, the scramble controls move to the
   bottom bar below 540 px, and the diagram is placed rows/columns/nowhere by
   the layout. The sidebar switches sessions only: new, rename, delete and the
   manager stay V5, and `SessionMenu` hides those controls when it is built
   without their callbacks rather than showing dead rows.
6. **V5 — UI features.** `ColumnView` list and factories, editors, session
   manager with drag reorder, statistics tabs/charts/heat map, preferences,
   shortcuts, About, import/export dialogs.
   **Landed 2026-12-09** — the solve list is a `Gtk.ColumnView` over
   a `Gtk.StringList` of ids with `#`, time, ao5 and ao12, a selection footer
   (Edit, Delete) and the same undo toast as Rust; the editor is one
   `Adw.Dialog` for grade and comment, with DNF shown as `DNF(12.34)` and a
   scramble past 200 characters behind an expander. Sessions now have new,
   rename and delete through `SessionMenu`'s own actions and `Adw.AlertDialog`
   prompts, with Ctrl+N / F2 / Ctrl+Delete accelerators (F2 is swallowed by
   the timer's key controller exactly as in Rust, so the menu is the working
   path in both). The type picker is an `Adw.NavigationSplitView` with an
   `Adw.Sidebar` of categories and a rebuilt list of the browsed group's
   types, collapsing to the sidebar-as-page breakpoint below 540 px, and a
   pick is written to the session's `scrambleType` and persisted. The session
   manager lists every session with its solve count and type, switches on a
   click, renames and deletes from row buttons, and reorders by dragging the
   handle; a library change rebuilds the rows in one idle pass. The shortcuts
   dialog lists every binding by area, and About reads the version, URLs and
   licence from `platform::meta` and renders the release notes from the
   embedded changelog. The preferences dialog writes each timer, appearance
   and scramble row straight through `AppState` and applies it to the running
   window, and the statistics dialog (summary table, activity card, PB
   history, distribution, trend and heat map) and the Data menu's import and
   export are wired. V5 is complete.
7. **V6 — parity and packaging.** The gate above, the data round-trip, live
   checkpoints, i18n completeness, AUR/Flatpak builds as measurements, and the
   measured comparison the original M19 asked for (LOC, build/deps, binary
   size, startup and scramble latency, test ergonomics, boilerplate).
8. **V7 — verdict.** Record the comparison: Rust remains `main` in every
   case and the Vala tree stays a measured reference. Adopting Vala is a
   later user call that reopens M16/M17 and the next version, not an outcome
   of this milestone.

**Decisions and open questions.**

- **Windows.** Vala loses the current Windows story: there is no usable V8
  binding, JavaScriptCoreGTK is not available there, and the Rust app ships
  V8 and the Chakra lite build. For this comparison the default is (a): the
  Vala tree is Linux-only and the Rust Windows builds are untouched; binding
  Chakra JsRT from Vala (COM through `CCode`) or dropping the Windows zip are
  adoption-time questions, not comparison work.
- **Version, one place — decided at V0.** The comparison tree takes its
  version from `vala/meson.build`, generated into `version.vala`; Rust keeps
  `Cargo.toml` and `env!("CARGO_PKG_VERSION")`. AGENTS.md, `meta`, CI stamping
  and the changelog rule stay Rust-side unless adoption is later chosen.
- **Tests — shape decided at V0.** `cargo test` becomes `meson test` +
  `GLib.Test`. V0 ships one headless `--check` test; the port keeps the 335
  tests it can and replaces the four Rust integration tests (`desktop_entry`,
  `flatpak_manifest`, `i18n_catalogs`, `metainfo`) with Meson or small script
  tests. Test ergonomics is one of the comparison's measured columns, not a
  free assumption.
- **Shim duplication.** `vala/resources/shim.js` is a third copy of the host
  shim (`src/scramble/host.rs` and `tools/rust-embed/shim.js` are the others).
  The three must move together; unifying them is a `main`-branch change worth
  making when the port stops being a probe.
- **Vapi split.** `javascriptcoregtk-6.0.vapi` is in
  `/usr/share/vala-0.56/vapi` and `libadwaita-1.vapi` in
  `/usr/share/vala/vapi`; valac finds both here, but `org.gnome.Sdk//51`
  must be checked before the Flatpak stage.
- **Two apps.** The branch is a comparison, not a fork: no feature or fix
  lands only on the Vala side while Rust is `main`.

**Already measured.**

- **V0 (2026-12-06).** `meson setup`/`compile` build one binary from 8 Vala
  files; `puzzle-timer-vala --check` runs headless in ~0.21 s, two engines
  seeded `42` return the same 3x3 scramble as the probe's sample, the diagram
  is 4,469 bytes, and two queued jobs arrive in order. `meson test` passes.
  The window opens under Xephyr at 720×480 and the scramble readout matches.
- **V1 (2026-12-06).** The whole `core/` port — 16 modules, `json_number`
  folded into the codec — passes 272 `GLib.Test` cases headlessly. Vala
  friction worth recording for the verdict: no numeric separators, no
  function overloading, `base` is reserved, `array.length = n` does not
  reallocate (silently writes past a zero-size array), `GLib.Array<T>` cannot
  hold value types, and nullable/boxed values become `GLib.Object` wrappers.
- **V2 (2026-12-07).** 325 `GLib.Test` cases (272 core + 53 platform/store).
  Json-GLib's generator cannot produce the Rust files (it prints `"key" :
  value` and 17 significant digits), so `platform/json_document.vala` walks the
  built tree and formats numbers with the shortest round-tripping `%g`. The
  exact index, session and preferences documents are asserted, not just parsed
  back. Vala friction: `out` is a keyword and cannot name a variable; a
  namespace function called from a constructor is shadowed by a method of the
  same name; `Json.Array`/`Json.Object` iteration is `GLib.List<weak Node>`;
  `GLib.FileStream` has no `close()` (the compact wrapper frees it); the
  generated C needs `GETTEXT_PACKAGE` defined project-wide.
- **V3 (2026-12-07).** `scramble-sweep` over the 206 catalogue types takes
  8.3 s in the debug build and reproduces the Node reference hash
  `7750f9e8e1eaf18540c43a8ec7f6d574` byte for byte (`OK=206 images=177`).
  `--hash` is a Meson gate. No engine friction beyond V0: the three host
  calls and the shim are already the app's, so the port had nothing new to
  earn — which is itself the result.
- **V4 (2026-12-08).** Twelve Vala files build into the shell. Under Xephyr
  the window opens at 900×540, a space-armed solve reaches the session file
  through the 250 ms debounce carrying the engine's own scramble text, window
  resizes at 400/420/500/900/1200 px raise no GTK criticals as the bands
  swap the selector row, and Ctrl+Q exits with the store flushed. Vala
  friction: a method and a property setter cannot share a name
  (`set_preferences` beside `preferences` is a C redefinition), an
  `Adw.Breakpoint` takes ownership of its condition so the local needs
  `(owned)`, and `comment = null` inside an object initializer emits
  `_g_free0 (NULL)` and fails to compile — leaving the default out is the
  fix.
- **V5 parts 1–2 (2026-12-08).** The list and editor are the two new files
  (`ui/times_list.vala`, `ui/solve_editor.vala`), plus `ui/session_dialogs.vala`
  for the name and delete prompts. Under Xephyr a double-click opens the
  editor, its DNF toggle then Save writes `"penalty": "dnf"`, Ctrl+1 clears
  it, the footer's trash removes the row, Ctrl+N creates and activates
  "Practice", the menu's Rename writes "Drills" and its Delete removes the
  active session and falls back to the remaining one, and Ctrl+Q exits
  flushed; `meson test` stays 3/3 with 327 cases. The picker opens from the
  type button, browsing WCA and picking `222so` writes `"scrambleType":
  "222so"` to the index, and at 520 px the dialog collapses to the content
  page and a pick still lands. Vala friction: a captured
  `string[]` is not a null-terminated `char**`, so `css_classes` read past the
  array and crashed inside `g_str_hash` — cell classes are now added one by
  one in `setup`; `var` cannot infer a delegate, so a zero-argument step kept
  in a variable needs a named delegate type; and `SessionMenu` installs
  `session-new`/`rename`/`delete` itself, so a second registration in the
  window only replaces the first; and an `owned` delegate parameter assigned
  to a field arrives as `null` (the "copying delegates" warning is the
  symptom), so the picker's callback is passed by value.
- **V5 parts 3–5 (2026-12-08).** The shortcuts reference, About and the
  preferences dialog are three more files. Under Xephyr the manager's
  reorder/delete/new flows work, Ctrl+? opens the shortcut list, the menu's
  About renders the changelog notes without a `GMarkup` error, and
  Ctrl+comma opens Preferences: toggling inspection, sound, hold and mouse,
  switching theme and language, moving all three size rows, typing a
  pre-scramble (committed on Enter and again on close), and turning the
  diagram off each write `prefs.json` immediately, whose bytes keep the Rust
  key order and integer/double distinction. Vala friction: `Gtk.License`
  spells the GPL-3.0-or-later value `GPL_3_0`, not `GPL_30`; a delegate
  stored in a local and connected twice needs a method and a field instead
  (Vala does not ref a copied delegate); and `Adw.PreferencesDialog`'s page
  switcher takes arrow keys then space, not a click, in the Xephyr run.
- **V5 statistics (2026-12-09).** `ui/statistics.vala` and `ui/charts.vala`
  bring the last big dialog: a summary page whose averages table is a
  `Gtk.ColumnView` over a `StringList` (the cells read a shared row object), an
  overview of the activity numbers, one expandable row per statistic for the
  PB history (built on the first expand and capped at 250), then a charts page
  with the distribution bars, the single/ao5/ao12 trend, and a 13-week heat
  map. Under Xephyr with 60 solves over 34 days the table printed
  `56 of 60 counted · 4 DNFs`, the mean `19.88`, the four standing records with
  their dates, and the histogram/trend drawing areas at 428×170 and 405×172;
  the heat map laid out 91 cells across five levels plus 5 future cells, and
  the same dialog at a 500 px window printed `squeeze` and moved the tabs to a
  bottom bar with the plot at 378 px wide. `meson test` stays 3/3. Vala
  friction: a bare array captured by four `bind` closures is freed with the
  function that built it (the first bind then reads a dead element and
  `g_object_ref` fails), so the rows live on a `GLib.Object`; `Math.imax` does
  not exist, so the heat-map cell clamp is an `if`; `%lld` against a `gint64`
  is a C warning, so axis labels print through `(int)`; and a `Plot` struct
  built field by field is "possibly unassigned", so it is returned as one
  initializer. One deliberate difference: Ctrl+T is guarded by a dialog
  field, so a second press cannot stack a second copy the way the Rust
  action can.
- **V5 data flow (2026-12-08).** `ui/data_flow.vala` adds the Data menu
  section and Ctrl+O / Ctrl+Shift+S. The Gtk.FileDialog half is portal-backed
  and does not map under Xephyr (the same real-desktop checkpoint the Rust
  file records), so the probe drove both halves through two environment
  variables, since removed: a two-session csTimer file created Weekly and
  Blind, their `session*.json` files carried the imported solves with
  `plus2`/`dnf`/comment intact, the index attached `333` and `333oh`, and an
  export of the same run wrote all three sessions back with the csTimer
  row shape. A non-JSON file reported `The file is not valid JSON` and created
  nothing; an export into a missing directory reported the GIO error and left
  no file. `meson test` stays 3/3. One deliberate difference: `seed_session`
  queues a store write for the solves it caches, so quitting straight after an
  import keeps them; the Rust port waits for the session's first edit, which
  drops an import that is never touched again.
- **V6 Flatpak (2026-12-09).** `vala/packaging/flatpak/` builds the comparison
  app as `io.github.xlucn.PuzzleTimer.Vala` against `org.gnome.Sdk//51`, which
  already carries valac 0.56.19 and the whole dependency set (GTK 4.24.1,
  libadwaita 1.10.0, JSC 2.54.4, json-glib 1.10.8) — no extension and no
  network build. The module is `simple` because the Meson source root has to
  be the repo root (the gresource, `CHANGELOG.md` and the shared `po/` sit
  outside `vala/`), so it runs `meson setup _build vala` directly. The
  exported binary is 829,976 B stripped against the Rust JSC release's
  1,982,432 B; `flatpak-builder --run` executes `--check` in the sandbox and
  prints the same seed parity and 4,469-byte diagram. `vala/data/` installs
  the `.Vala` desktop entry and icon locally too, so a `meson install` gives
  the shell a launcher for the comparison build. Recorded as a measurement,
  not a submission: no metainfo, no AppStream, no Flathub.
- **V6 AUR (2026-12-09).** `makepkg` is Arch-only and is not installed here,
  so the AUR half of the packaging gate was measured through the step the
  recipe runs: a `meson setup ... --prefix=/usr`/`compile`/`install` into a
  `DESTDIR`, which placed the binary, the desktop entry, the `.Vala` icon and
  the catalog exactly as the Rust recipe does. A Vala recipe is the Rust one
  with `vala` added to `makedepends` and `meson setup build vala`; writing and
  submitting it is adoption work (M16), not comparison work. Flatpak is built
  and run; AUR is recipe-equivalent only.
- **V6 data round trip (2026-12-09).** A fresh data home recorded one solve in
  the Rust release, then the Vala release opened the same tree, appended a
  second solve (id 2) and quit, then Rust opened it again and appended id 3:
  all three solves survived with their `timeMs`, scramble, type and
  `createdAtMs`, no file was quarantined and `prefs.json` kept its shape. The
  Vala solve's `createdAtMs` carried a fractional millisecond
  (`1796792408669.772`) and Rust read it without complaint, which is the
  cross-parser case the shared format has to allow.
- **V6 measured comparison (2026-12-09).** Same machine, same day:
  - code — Vala 51 `src/*.vala` files, 13,962 lines (10,855 code) and 25
    test files, 6,179 lines; Rust 66 `src/*.rs`, 19,777 lines (17,448 code)
    and 4 integration files, 424 lines, with unit tests inline (tokei).
  - tests — Rust 350 `cargo test` cases in 0.37 s warm; Vala 331
    `GLib.Test` cases plus two Meson gates (round trip, sweep hash) in 8.7 s,
    of which the sweep is 8.5 s and the whole core suite 0.35 s.
  - build — clean release 5.6 s (Vala; 60 s of CPU across cores) against
    68 s (Rust with a fresh `CARGO_TARGET_DIR`, `--locked`); one UI file
    edited and relinked 2.0 s against 21.2 s.
  - size — 867,896 B stripped (Vala local release; 829,976 B from the
    Flatpak export) against 1,724,032 B (Rust release, `strip = "symbols"`,
    down from the 1,982,432 B recorded on 2026-11-14).
  - startup to a mapped window under Xephyr with an empty data home, five
    runs each — 146–149 ms Vala, 136–150 ms Rust.
  - 206-type sweep — 8.41 s Vala, 8.38 s Rust, both `206/206`, 177 images:
    the same engine, so no difference was expected.
  - dependencies — 6 pkg-config libraries against 8 direct crates plus their
    tree. Vala calls `json-glib` where Rust calls `serde_json`, so a distro
    package adds one build dependency, but `ldd` on the two binaries lists the
    same shared libraries: the GTK stack already pulls json-glib in.
  - callback plumbing — 6 `signal` and 37 `delegate` declarations in Vala
    against 93 `RefCell`, 98 `Rc::clone`, 48 `Rc::new`, 99 `borrow_mut()` and
    53 `with_app` sites in Rust.
- `probe-vala --api` with `vendor/cstimer_module.js` reports seed parity
  identical and `OK=206 images=177 no-image=29 failures=0`; the bundle
  evaluates in ~17 ms.
- valac 0.56.19 compiles and links one file against `gtk4`,
  `libadwaita-1` and `javascriptcoregtk-6.0`; the installed GTK is 4.24.2 and
  libadwaita 1.10.0, both covered by the local vapis.
- The only stale piece was the probe path: it pointed at
  `node_modules/cstimer_module/...`, which does not exist on `main`; it now
  uses `vendor/cstimer_module.js`.

**What still favours Rust.** The 350-test suite and its headless `core/`
split, the borrow checker over callback-heavy UI and session code, the
measured V8/Chakra Windows builds, and an already-frozen data format. Vala
has to beat those on UI friction and package size, not only on the module.

**V7 verdict (2026-12-09).** The Vala tree reaches feature and data parity:
it runs from the same XDG tree, records and exports the same files, and every
dialog and adaptive band in the gate above was exercised. On the measured
hard parts it is the faster loop and the smaller binary — 0.87 MB stripped
against 1.72 MB, a 5.6 s clean release build against 68 s, 2.0 s for a
one-file relink against 21.2 s — while startup and the 206-type sweep are
identical. It also carries less UI plumbing: 13,962 source lines against
19,777, with 6 signals and 37 delegates in place of roughly 300
`Rc`/`RefCell`/`with_app` sites, and it writes GLib code without fighting a
binding layer.

Where Rust still wins: the headless `core` split runs 350 tests in 0.37 s and
compiles the crate once, with the borrow checker policing the callback graph.
Vala's delegate-copy and `owned` pitfalls cost real debugging time (all
recorded above), and valac recompiles the whole tree for one edit. Rust also
keeps the V8/Chakra Windows builds and the data format's existing tests.
Vala's remaining gap is adoption, not features: a Windows story, an AUR
recipe and the M16/M17 cutover.

**Decision: no cutover.** `main` stays Rust; the `vala` branch stays a
measured reference at full parity. Adopting Vala is a later user call that
would reopen M16/M17, the Windows build and the cutover version.

**Post-V7 fixes (2026-12-09).** Two defects found while driving the Vala
tree under Xephyr, both fixed and A/B-verified:

- **The Vala About dialog had no icon** because it asked the icon theme for
  `APP_ID` — `io.github.xlucn.PuzzleTimer.Vala` — and nothing installs an
  icon under that name; the installed package ships the base id's
  `io.github.xlucn.PuzzleTimer.svg`, the same artwork. `lookup_icon` proves
  it: the base name resolves to a real file, the `.Vala` name falls back to
  `image-missing` exactly like a nonexistent icon. Fixed with a
  `Platform.APP_ICON` constant (the base id) that `about.vala` uses; the
  `.Vala` app id stays for the desktop entry, so both apps still install
  side by side. No icon search-path workaround.
- **The statistics dialogs warned `AdwToolbarView … exceeds AdwDialog
  width` at narrow widths** in both trees (Vala at a 440 px window: 529
  requested vs 430 available; the old binary emitted 24 warnings, the fixed
  one none with the dialog open). Fixed in both: ellipsized type-column
  labels in `averages_group` and the shared `scroll()` helper's hscrollbar
  policy `Never` → `Automatic`; the 450 px squeeze breakpoint stays.
- **WM-less finding:** under Xephyr (no WM) an `Adw.Dialog` is embedded
  into the parent window with no separate X toplevel, yet still maps,
  presents and measures — the width warnings remain observable, and AT-SPI
  sees the dialog as a child `dialog` node of the frame, which is how the
  fix was verified. Synthetic keys must target an explicit window id:
  `tools/xtest.py` matches titles by substring and both windows are named
  "Puzzle Timer".

**Heatmap follow-up (2026-12-09).** Driving the Charts tab down to 280 px
showed the width fix above was not the whole story: the tab still carried a
horizontal scrollbar at the floor width. Two causes, both in `fit_cells`
(Rust and Vala) and `.heatmap-cell` (shared `style.css`): the 14 px cell
floor stalled the ratchet before the grid could shrink further, and the
subtraction covered only the card's 4 px padding, so the grid minimum stayed
above the tab's allocation. Fixed with an 8 px floor (CSS minimums to match)
and an `OVERHEAD = 4 + 24 + 24` subtraction for the full fixed chain between
grid and scrolled tab — card padding plus the body's and charts box's 12 px
margins on each side. Verified with a temporary instrumented width audit
(recursive `measure` vs allocation dump, gated on `PT_STATS_DEBUG`, removed
before commit): at 280 px the heatmap grid measures min 170 against a 228 px
allocation, the charts viewport min 222 against 280, and the horizontal
scrollbar allocates 0 — no scrollbar at any width from 280 to 360. The
`span < 2` month-label guard needed no extension; at 280 the ~52 px slack
absorbs the 2-column label nudge.

**Heatmap fit, corrected (2026-12-10).** The paragraph above overstated the
result: a sweep that steps widths in order hides the bug behind the previous
fit. Driven straight down to 310, 290 and 280, the Charts tab still carried a
339 px content against a 280–310 px page. The real cause was the resize hook
itself: `Gtk.Widget` has no `width` property, so `notify::width` never fired
and `fit_cells` ran exactly once, at map. It also measured the grid's own
allocation, which stops changing as soon as the grid's minimum exceeds the
page — the one case the fit exists for. The fit now takes `page_size` from
the scrolled tab's horizontal `GtkAdjustment`, whose `changed` signal is the
real resize signal, and defers the size requests to an idle because a request
made inside the viewport's allocation pass does not schedule another layout.
An 8 px slack was added for a two-column month label. Verified the same way
over 280→1280 px including direct 480→280 and 470→280 jumps: `upper ==
page_size` at every settled width, grid min 222 against 228 at 280, and no
`AdwToolbarView … exceeds AdwDialog width` line. Rust and Vala agree
cell-for-cell. The earlier audit's "no scrollbar at any width" was an artifact
of stepping through intermediate widths.

**Vala charts drew nothing (2026-12-10).** The histogram and trend cards in
the Vala build were blank although their `Gtk.DrawingArea` draw callbacks ran.
Two ownership mistakes in `vala/src/ui/charts.vala`, both invisible in Rust:
`chart_frame` took the `ChartDraw` delegate *unowned*, so Vala freed the
closure — and the scalars it captured (`scale` came back as 0.00) — as soon
as the building function returned; and the callbacks captured local or
parameter arrays (`counts`, `series`, `tick_ys`) by pointer, which Vala frees
with the function, so the tick ys read 0 and the bar loop read garbage. Fixed
with an `owned ChartDraw`, a copied tick array, and reading the bins and
series from the captured `Histogram`/`Trend` objects instead of transient
arrays. The screenshot matches Rust bar for bar, and both charts still draw
at a 290 px dialog. This is the same "delegate-copy and `owned`" pitfall
recorded above, now with a concrete symptom and diagnosis.

**Performance and size, Rust vs Vala (2026-12-10).** Release builds of both
trees on the same machine, measured under Xephyr `:99` with software rendering
(llvmpipe through GTK's GL renderer, 16 threads; `GSK_RENDERER=cairo` did not
take effect), warm page cache, active session `4x4` (219 solves). Medians of
7 runs; the stats dialog is 20 D-Bus `statistics` activations per app in one
process, first two discarded. Vala sizes are stripped by hand because the
Meson release build does not strip.

| | Rust | Vala |
| --- | --- | --- |
| executable, stripped | 1.65 MiB | 0.83 MiB (0.72 MiB with `b_lto`) |
| executable, unstripped | (profile strips) | 0.97 MiB |
| `size` text segment | 1.60 MiB | 0.80 MiB |
| window visible after launch | 201 ms | 197 ms |
| settled PSS / RSS | 225 / 311 MiB | 227 / 313 MiB |
| threads / idle CPU | 55 / 0% | 54 / 0% |
| `statistics` dialog open | 13.5 ms | 16.3 ms |
| 206-type scramble sweep | 8.5–9.0 s | 8.5–9.0 s |
| clean app-only release build | 69 s, 432 MB target dir | 3.8 s + 0.7 s setup, 7.1 MB |
| incremental, one UI file | 20.2 s | 1.4 s |

Both binaries link exactly the same 117 shared libraries (146 MiB on disk,
JavaScriptCore 38 MiB and GTK 12 MiB among them) and embed the same 256 KB
`cstimer_module` bundle, so the executable delta is Rust's standard library
and monomorphised gtk-rs glue against valac's thin C calls. Runtime is a
wash: startup, settled memory and scramble generation are indistinguishable,
and the only repeatable Rust edge is statistics-dialog construction, a few
milliseconds over 219 solves (13.5 vs 16.3 ms). Software rendering dominates
the absolute memory figures — peak RSS is ~1.4 GiB during first paint in both
apps because llvmpipe paints with every core — so treat 225 MiB PSS as this
environment's number, not a GPU session's. Vala's wins are size (~2× smaller
stripped, ~2.3× against the LTO build) and rebuild latency (~15× on a one-file
edit, at the cost of the delegate/`owned` pitfalls above). Build-directory
size is not like for like: Cargo's 432 MB includes every compiled dependency.

### After M18 — ideas held for the port's exit

Invariant 10 parks new features until M18 is out, so ideas land here with the
design already checked against the code, and are not implemented early.

- **Click the scramble to read it full-window** (2026-11-18, user idea). Long
  scrambles (7x7's 100 moves, megaminx) already scroll, but inside a
  `scramble_max_height` slot of 90–240 px (`core/layout.rs`), so only two or
  three lines are visible. Clicking the text would give the panel the whole
  content height and hide the timer; Escape (already routed through
  `App::key_down`) or a second click collapses it, and a new scramble
  collapses it too. Expansion should be refused while the timer is running or
  inspecting, and the label can only become selectable while expanded —
  otherwise a select-drag fights click-to-collapse. No new widgets are
  needed: `scramble_panel` already holds the label in a `Gtk.ScrolledWindow`,
  so this is a flag plus an expanded cap in `layout_now`, a `GestureClick` on
  the label, and one `key_down` branch. v0.3.0 has no such view, so this is a
  feature, not a missing port.

### M0 — landed 2026-09-30

Scaffold at the repo root (`npx node-gtk create .`, app id `com.oliver.cstimergtk`),
plus `src/core/timer.ts` (5-state machine — idle → holding → ready → running →
stopped — with auto-repeat dedup living in core so it is testable),
`src/core/time.ts`, `src/ui/timerLabel.ts` and the wiring in `src/main.ts`.
`src/welcome.ts` from the scaffold was removed. **22 Vitest tests green.**

Verified by driving the real app with synthetic X11 keys (python ctypes + XTest):
all five states painted correctly (red "Keep holding…", green "Release to start",
dark counting value, frozen result, dim idle), and the 16 ms tick beat steadily
from 17 ms to 1481 ms with the stopped result matching the last beat.
Two M0 bugs were found and fixed this way — see the risk table in §5. The
harness that did it now lives in [`tools/`](./tools/README.md), so later
milestones can re-verify the same way.

### M1 — landed 2026-10-01

Scramble worker (`src/scramble/worker.ts`, `worker_threads` + `cstimer_module`
v0.1.5) behind a typed protocol, `service.ts` request queue, and a pure
`src/core/scrambleFeed.ts` state machine that keeps the next scramble warm and
hands it over the instant a solve finishes (also regenerates on type switch and
on refresh). UI: `src/ui/scramblePanel.ts` (scramble text, "Generating…"
spinner) and a two-dropdown selector (category → type, both searchable, see
decision 10 in §4 for the GTK `expression` pitfall that made search silently
do nothing). *Both dropdowns were unhooked 2026-10-04 in favour of one
ellipsizing header button; the module was removed 2026-11-02. The pitfall
still applies to any string row with search on (the Preferences ComboRow
keeps search off, and dropped its expression 2026-10-06 — decision 10).*

Evidence:

- `node --import tsx tools/scramble_probe.ts --quiet` → **206/206 types
  generate** (slowest `444bld` 1.79 s — runs in the worker, not the UI thread).
- **40 Vitest tests green** (timer 22 + scrambleFeed + two-level scrambleTypes).
- **Zero freezes, measured:** synthetic keys ran hold-space 0.35 s → release →
  stop at 0.40 s and the timer displayed exactly **0.40** — the main thread
  never stalled; the scramble advanced after the solve.
- Manually verified: type switch (4x4x4) generates without blocking, refresh,
  long relay scramble doesn't resize the window, category/type dropdowns both
  search (`roux`, `pyra`).

### M2 — landed 2026-10-01

Solve recording: `timer.onSolved` reads the scramble that was on screen,
writes `{timeMs, scramble, scrambleType, createdAtMs}` into
`src/core/session.ts` (chronological, **ids never reused**), then advances the
feed. UI: `src/ui/timesList.ts` — a `Gtk.ColumnView` sidebar (never
`Gtk.ListBox`: sessions reach thousands of solves) whose model is a
`Gtk.StringList` of solve *ids* newest-first, rebuilt in one `splice()` per
change; cells read their text from the session in `bind`, so a delete (and the
undo toast that follows it) can never point at the wrong row. Columns size
themselves: `fixed-width` stays at its default of `-1` (GTK's native
content-fit — an explicit width is used "regardless of the size of its
content"), they are **not** resizable (GTK's drag is a bare 1:1 gesture with
no sensitivity setting; user call — this list is a log, not a spreadsheet),
and `Time` + `Solved` have `expand` set — GTK splits the extra width equally
between them, so the columns span the full sidebar — while the digit-only
`#` column keeps its content-fit floor instead of wasting an equal share on
one glyph. All cells are left-aligned (`xalign: 0`): GTK never offers a way
to move a ColumnView header off the left edge, so the cells go under their
headers rather than stranding them (user call, 2026-10-01). Hosted in
`Adw.OverlaySplitView` beside the timer with a header toggle (`collapsed`
stays false — the drawer breakpoint is M6). Sidebar width is in
*logical* px: on this scale-2 session the default 900-logical window puts it
at the `minSidebarWidth` floor (240; `0.25 × 900 < 240`), rising to at most
`maxSidebarWidth` 320 once the window reaches 1280 logical — verified against
libadwaita's source and a live probe, not assumed; see `tools/README.md`
trap 6 before quoting any pixel count from a screenshot. Persistence:
`src/platform/store.ts` writes `{version: 1, solves: [...]}` to
`~/.local/share/cstimer-gtk/sessions/default.json` — debounced 250 ms, atomic
`.tmp` + rename, `flush()` on quit; an unreadable file is quarantined to
`<file>.corrupt-<ts>` behind a toast rather than being overwritten.

Deleting: rows select with a click (Shift/Ctrl-click extends — GTK's own
multi-select behaviour on a `Gtk.MultiSelection`), which reveals the sidebar's
footer bar — a stock `Gtk.ActionBar`, the same bottom bar Warehouse and other
libadwaita apps hang under a list; Adwaita paints its inner box with the
headerbar background + a top shade line, and `revealed=false` collapses it to
nothing, so the bar costs list height only while something is selected. The
bar shows `#8 · 0.60` (one row) or `3 selected`, plus a 🗑 **Delete** button;
the Delete key takes the very same `deleteSelected()` path, so button and key
cannot drift apart. One call carries the whole selection, and one `Adw.Toast`
with **Undo** puts the lot back (`session.restore()` per removal, **in
reverse removal order**, each at the index recorded when it happened).
There is no right-click menu (replaced by this bar — it also took the
popover-blink bug with it) and no Ctrl+Z (removed as unintuitive);
`Session.undo()` went with it, hence 58 tests rather than 59.

Evidence:

- **58 Vitest tests green** (M1's 40 + 14 session + 4 `formatTimestamp`; the
  `undo()` test left with Ctrl+Z).
- **Restart-safe, end to end:** recorded solves → `Ctrl+Q` → file still holds
  them → relaunch → same rows with the same chronological `#`s. Deletions
  during the session left ids 1, 5, 6 in the file — proof ids don't get
  recycled.
- Row click + Delete removed exactly that solve from disk and renumbered the
  rest; the toast's **Undo** put it back at its original position.
- **The footer bar, three states** (screenshots): nothing selected → no bar
  at all (no leftover strip); one row clicked → row highlighted, bar reads
  `#8 · 0.60` + Delete; click Delete → count drops, `Solve deleted` toast
  appears, bar collapses.
- **Multi-select + batch:** click + Shift+Down ×2 highlighted three rows with
  `3 selected` in the bar; Delete removed all three (6 → 3 solves) behind a
  single `3 solves deleted` toast, and its Undo restored all three at their
  original positions. `Ctrl+Z` afterwards changed nothing (action, menu entry
  and `Session.undo()` are gone) and the app log stayed clean.
- The sidebar toggle round-trips and GTK moves the window controls to the
  surviving header by itself.
- `tools/colview_probe.mjs` covers what screenshots can't: factory
  setup/bind, `getPosition()` → id → row text, the `isSelected()` selection
  walk returning exactly the selected ids (`[3, 1]`), and the ActionBar
  revealing (`2 selected`) then collapsing again once a rebuild clears the
  selection.

### M3 — landed 2026-10-01

Sessions. Core: `src/core/sessionLibrary.ts` owns the rules — names unique
case-insensitively, the library is never empty, the last session cannot be
deleted, `create()` switches to the new session, and a session's **id is its
file name, which never changes on rename** (22 tests). Storage:
`sessions/_index.json` + `sessions/<id>.json` under the XDG data dir, ids
validated `/^[a-z0-9][a-z0-9-]{0,63}$/` before they touch a path, a missing or
corrupt index rebuilt from the session files on disk — that rebuild *is* the
M2→M3 migration (`default.json` becomes the `default` session). Solves stay on
the debounced 250 ms atomic write; the index writes immediately (a crash right
after a delete must not leave a ghost entry), `flush()` on exit, and
`deleteSessionFile()` drops a pending write first (16 store tests). UI:
`src/ui/sessionMenu.ts` — one `Gtk.MenuButton` packed **after the sidebar
toggle** (`[toggle][session ▾][WCA][3x3x3][refresh] … title …`), its label the
active session, its `Gio.Menu` a radio-section of sessions plus
`New session… / Rename… / Delete…`. Name dialogs are `Adw.AlertDialog`s with
live duplicate validation (accept stays insensitive until the name is usable);
the delete confirm states the solve count. The sidebar follows the active
session and retitles itself (`name / N solves`); `main.ts` keeps one cached
`Session` per id with its own save subscription, so a change to a background
session still reaches disk — that is what lets an undo toast outlive the
switch that followed it.

Two findings worth carrying forward: `AdwAlertDialog`'s `default-response`
makes the accept button the dialog's default widget, which claims focus on
map — rename's accept is sensitive immediately, so the caret left the entry
(New only worked because an empty name keeps Create insensitive); the dialog
re-claims focus (and selects the initial text) on `map`. And the header grew
its default window to **1080×540**: measured at 900 the header had 660
logical against ~686 of natural demand, so GTK shrank the session label and
the window title (the math is in the `setDefaultSize` comment; staying right
when the window shrinks is M6).

Accelerators (real menu accelerators, GtkMenuButton draws them beside their
items): `<Ctrl+S>` session menu, `<Ctrl+N>` new, `F2` rename,
`<Ctrl>Delete` delete — plain Delete stays the solve list's key.

**Session manager (2026-11-10).** `src/ui/sessionManager.ts` puts a
`view-list-symbolic` button at the sidebar header's end and adds
`app.sessionManager` (`<Ctrl+M>`): an `Adw.Dialog` listing every session with
its solve count and scramble type, a check on the active one, and per-row
rename/delete. Each row's six-dot handle is a `Gtk.DragSource`; the row is a
`Gtk.DropTarget`, top half inserts before and bottom half after, and
`SessionLibrary.move()` owns the reorder (clamped, active unchanged, one
`reordered` event). The index already saves the entries in order, so a drag
survives a restart. Activating a row switches; the dialog stays open and
re-renders on library changes, coalesced through an idle so a row is never
rebuilt inside its own click handler. The name and delete dialogs moved to
`src/ui/sessionDialogs.ts`, so the menu and the manager share one validation
path and one destructive confirmation. `tools/session_probe.mjs` checks the
button, action, accelerator, rows, switching, drag payload/drop reordering
and the last-session delete guard.

Evidence:

- **96 Vitest tests green** (M2's 58 + 22 sessionLibrary + 16 store);
  `npm run typecheck` clean.
- **Every flow driven end-to-end in the running app**, keyboard-only: create
  (`meet weekly` → id `meet-weekly`), switch (index `active` + header label +
  sidebar rows all follow), rename via `F2` (typed text *replaced* the old
  name — the focus fix — and the id stayed `default`), delete (confirm →
  file gone → active fell to its neighbour), duplicate name (Return produced
  no accept), and Delete being inert while only one session remains.
- **Cross-session undo:** deleted a solve in `scratch`, switched to
  `Default`, clicked Undo — the solve came back in `scratch.json` while
  `default.json` kept its 9.
- **Restart-safe:** relaunch restored `active: default`, the name and all 9
  solves.
- **Memory (§5 risk row), measured with 10 000 solves via `XDG_DATA_HOME`:**
  baseline (9 solves) 296.5 MB → 312 MB fresh, 327 MB after recording a
  solve, **322.6 MB after 15 wheel-scrolls** — ≈ +26 MB for 10k records, and
  scrolling *releases* rather than accumulates (the ColumnView stays
  virtualized). Trap for the next one: the store lives at
  `$XDG_DATA_HOME/cstimer-gtk/sessions/`, one directory deeper than a naive
  guess — a wrong path silently boots an empty `Default` instead of failing.

### M4 — landed 2026-10-02

Feature-complete core: statistics, penalties, comments, WCA inspection, and
the app-functions menu M3 left spec-empty — plus a queued feature
(per-session scramble type). Five stages, one feature commit.

**Statistics (stages 1–3).** `core/stats.ts` ports csTimer's rules — the *math*,
not the DOM (AGENTS): ao5/ao12/mo3 with trimming (best/worst dropped, DNF
scores ∞ so it lands in the worst slot and can kill a 3-of-5 average), aoX
generalised, best single/average and a PB target, all strictly per-session.
Penalties and comments join the model and the store: `+2` adds 2 000 ms at
read time, `DNF` scores ∞, a comment rides the solve. UI: an ao5/ao12 strip
under the timer, a `Statistics` `Adw.Dialog` (per-session aggregates + target),
both behind the content header's app-functions ⋮ — the section the handoff
flagged as empty — with `<Ctrl+T>` for the dialog.

**Edit dialog (stage 4).** `Adw.Dialog` over the selected solve: penalty
and comment in one form — *superseded 2026-10-10 (user calls)*: the radio
`ok`/`+2`/`DNF` (with mnemonics) became an `Adw.ToggleGroup` in an
`Adw.ActionRow` (`halign: FILL`, the group at natural width, selection by
toggle *name*), the comment `Gtk.TextView` became an `Adw.EntryRow` (title
doubles as placeholder, `maxLength` caps in the widget, `activatesDefault`
restores Enter-saves and deleted the key-controller workaround), and both
rows live in a `Gtk.ListBox` — the penalty row's `halign: FILL`, not an
`hexpand` on the group, is what fills the row. Unchanged through all of
this: the solve's scramble and full timestamp shown read-only; the dialog
re-claims focus on `map` (the M3 `default-response` trick) so typing lands
in the comment box, not on the default button. `<Ctrl+E>` opens it;
`<Ctrl+1/2/3>` grade the selection directly. — *superseded again later
that day (user call: "a normal dialog with a header bar, save button on
the left of the headerbar")*: the container is now a **plain**
`Adw.Dialog` + `Adw.HeaderBar` — title `Edit solve` in the bar (a plain
HeaderBar reads `adw_dialog_get_title` when it roots, so the string lives
in one place), a suggested `Save` **packed at the bar's left**, and the
dialog's own close button free at the right; close and Escape both
discard, exactly as the old close-response `cancel`, and only the button
writes. The heading/body pair became title + first content line (the
identity wraps, never ellipsizes; 12px insets around the boxed list,
matching the picker). Enter saves through `AdwDialog`'s `default-widget`
plus the EntryRow's `activatesDefault` (`default.activate`), and the
map-time focus claim-dance *superseded above* is deleted:
`focusWidget: commentRow` is native here (`map_tick_cb` grabs it) — the
dance existed only because `AdwAlertDialog` fought for its default
response button (observed 2026-10-02), and there is no response button
in a plain dialog. Probe: 26/26 (structure, title plumbing,
Save-left/close-right geometry, native focus, Enter→save, close-without-
save). — *revised 2026-10-11 (user call: "don't focus commentRow by
default")*: the `focusWidget` goes too — the dialog opens on AdwDialog's
natural default focus, which lands on **Save** (first focusable child;
the sheet close buttons are `can-focus: FALSE`), so Enter-from-open saves;
Tab or the Alt+O/2/D mnemonics reach the form. Probe 28/28, including
both "focus NOT in commentRow" assertions. — *the form re-shaped again
the same day, one user call per wave*: the inert `list` class became
`boxed-list` (the card — background, 12px corners, row rules; `list` is
only GtkListBox's CSS node) and `penaltyGroup` got `valign: CENTER`
(GTK's default `fill` would hand it the row's height); the moment became
the list's first row — an `Adw.ActionRow` titled **Date**, stamp as
subtitle, `property`-classed so the value is the emphasized half rather
than the title, later given a copy suffix; the solve number moved into
the title (`Edit solve #id`), leaving the scored time alone above the
card as a big centered number (`timer-display` `size-s` + `numeric`); the
dialog got `contentWidth: 480` (the probe proved the long scramble
subtitle's natural at 870 is clamped to exactly 480 — the AdwDialog
widget's full-host allocation is just the overlay layer); the scramble
line became an ActionRow **before the comment** with a copy suffix
holding *this solve's* scramble (`property`-classed too; both copies
share one `copyToClipboard`/`copySuffix` path from main.ts's probed
clipboard plumbing, copy buttons `valign: CENTER` after a fill
correction); and the penalty moved below the scramble — final order
Date → Scramble → Penalty → Comment, display rows over the controls.
Probe 36/36. — *and* the big number tracks the penalty toggle live: it
re-reads on `notify::active` (fired by `set_active_toggle` for clicks and
programmatic sets alike) through the shared name-based
`penaltyFromGroup()`, showing the *effective* time — `14.34+` for +2 —
and DNF keeping the solved time in view as `DNF(12.34)` (user calls,
2026-10-11). Probe 39/39, against the real `formatSolve`. The size then
stepped 72 → `title-1` — Adwaita's largest built-in heading (~26px,
weight 800), no new styles (a bespoke 48px rule was drafted first and
dropped for the class-only option) (user call, 2026-10-11), `numeric`
retained for the live rewrites. — *and the tall-row problem solved by
the user's own design*: above `EXPAND_SCRAMBLE_ABOVE` (200 — measured
through cstimer_module: 555wca ≤198 chars stays a plain row, 666wca
starts at 269, 777wca at 355, the 234567 relay runs 943–1072, i.e. 17–19
wrapped lines ≈ a 640px row) the Scramble row becomes an
`Adw.ExpanderRow`: collapsed shows one ellipsized line (`subtitleLines: 1`
— adw-expander-row.c forwards to its internal ActionRow), expanding
reveals the whole scramble in a 160px `Gtk.ScrolledWindow`, so the
dialog grows by a bounded 165px on demand — measured 329px collapsed →
494px expanded, inside the 640 floor. The copy suffix rides both shapes
(the expander has `addSuffix`), `property` cannot follow it in (its
selectors need `box.header` directly on the row; the expander nests its
header), and `addRow` clears the `empty` class itself. Probe 47/47.
— *and* Enter no longer saves from the comment row (user call,
2026-10-11: "shouldn't close the whole dialog with enter, only with the
save button"): `activatesDefault` is off the EntryRow — the template
never set activates-default on the internal text either (adw-entry-row.ui),
so the row's property was the sole gate, and the text widget consumes
Return itself — while `defaultWidget` stays, so Return still resolves to
Save from *outside* the entry (focus opens on Save, so Enter there presses
that very button). The probe drives the save path dialog-side
(`default.activate`) and asserts the row's property false.
— *one scroll view instead of two (user call, 2026-10-15, when the floor
dropped to 294 and the editor stopped fitting it)*: the form moved into a
`Gtk.ScrolledWindow` under the fixed header — Save stays reachable at any
height — and the expander's 160px scroller was removed; the relay's full
text lays out unrolled and the form's scroller carries it. Two measured
mechanics: `Gtk.ScrolledWindow` reports a flat 58px unless
`propagateNaturalHeight` is set (against a 502px form — without it the
dialog collapses to a bare header), and the dialog keeps its collapsed
size when the expander opens, so the same scroller takes the growth; at
the floor the dialog clamps to its parent and the form scrolls beneath
the header. The collapsed size is unchanged by the rework (329px in both
shapes). Probe 50/50 — new checks: clamped parent → scrollable form,
header allocated above it, no inner scroller, full text laid out.
— *buttons swapped (user call, 2026-11-01)*: Cancel at the bar's start, the
suggested Save at the end — where the dialog's own close button used to be.
`show-start-title-buttons` and `show-end-title-buttons` are both off, the
libadwaita-documented way to drop that close button (adw-dialog.c), so the
window has exactly two buttons; Cancel and Escape discard, only Save writes.
`focusWidget: saveButton` keeps the open-on-Save focus the natural order
gave before (Cancel is now the first focusable child, and Return there would
throw the edit away). Probe v6, 50/50.
— *the time became a row (user calls, 2026-11-03)*: the big centered number
above the card is gone; the effective time is the card's first row now — an
`Adw.ActionRow` titled **Time** (no `property` class, so the title keeps the
row's normal size), its value a `title-2` `numeric` suffix at the row's end
for visual balance, still following the penalty toggle — so the dialog is one
list (Time → Date → Scramble → Penalty → Comment) and the separate form box
disappeared, its 12px insets moving onto the card. Probe v7, 51/51.

**WCA inspection (stage 5).** A sixth timer state, `inspecting`: the first
ready→release starts the 15 s countdown (`formatInspection`, orange, clamped),
the second starts the run graded by the inspection's age at release —
≥ 15 s → `+2`, ≥ 17 s → `DNF` — carried through `onSolved(elapsedMs, penalty)`
into `session.add()`. Esc cancels; releasing early during a mid-countdown hold
resumes the countdown; toggling off mid-countdown cancels, mid-hold drops the
grade. The 8 s and 12 s cues fire exactly once each (per-inspection dedup, so
pause/resume jumps cannot double-beep) — pre-rendered C6 WAV pulses via
`platform/audio.ts`, `pw-play → paplay → gst-launch → aplay`, first present
wins, fire-and-forget (§5's mitigation — no GI audio). `app.inspection`
starts ON and stays memory-only until M5's preferences.

**Per-session scramble type (feature, `8b30797`)** — queued by the user: the
type choice belongs to the active session. `SessionEntry.scrambleType?`
(absent = default `333`), `setScrambleType()` emits `retyped` into the
existing index-save subscription; `applySessionType` runs on every switch and
at startup, moving both controls (the header button and the row's chooser)
through `selectType()` **without**
re-announcing `onChange` (which would write the session's own value back onto
itself), and regenerating the feed only when the type actually differs.
`create()` inherits the active session's type; `loadIndex` shape-checks the
stored string (the index stays hand-editable).

Two findings worth carrying forward:

- **A stateful action with a `'b'` parameter type kills every no-argument
  activation** — GTK refuses them ("Trying to invoke action without
  arguments…") and the toggle dies silently. Plain toggles take `null`;
  only `sessionSwitch` is genuinely parameterized. User-caught; both
  directions verified after the fix.
- **Inspection hold behavior is environment, not code** — a physical
  long-hold in Xephyr bounces through the nested server's stock XKB
  auto-repeat (release/press pairs), faking a countdown-on-hold bug that
  never reproduced under GNOME with Wayland *or* `GDK_BACKEND=x11`
  (user-tested, both backends). Don't add timing heuristics; drive hold
  flows with synthetic input.

Evidence:

- **164 Vitest tests green** — 96 (M3) → 148 by stage 4 → 160 with stage 5 →
  164 with the per-session type; `npm run typecheck` clean.
- **User-verified on the live app:** `+2` and `DNF` from the edit dialog
  round-trip into list and store; Esc cancels inspection; both directions of
  the inspection toggle with a clean log; correct hold behavior under GNOME
  on both GDK backends; and the per-session type ("indeed default shows
  4x4x4") after automated round-trips.
- **Automation on Xephyr `:99`:** countdown/+2/DNF label states captured;
  both cue WAVs on disk; graded solves round-trip the store; the type
  round-trip checked with `jq` against `_index.json` after every switch
  (444 ↔ 555 on `Default`, distinct types per session, both restored on
  every switch).
- **Tooling lessons recorded in [`tools/README.md`](./tools/README.md):**
  `XGetImage` staleness is not XWayland-only — `shot` *and* `rootshot` on
  `:99` replayed minutes-old frames, so state claims were checked against
  the store or a human, not pixels; and the type chooser is driven through
  its dialog rather than a popup — see the recipe in
  [`tools/README.md`](./tools/README.md).

---

### M5 — landed 2026-10-02

What makes the app yours: a preferences dialog that owns every setting, dark
mode, the scramble diagram, and a shortcuts window that documents every
binding. Three feature commits (`9f2f59d`, `02d6ae1`, `cf0963c`), then the
shortcut sync and this record.

**Preferences (stage 1, `9f2f59d`).** `core/preferences.ts` is the pure model
— the `Preferences` shape (hold threshold, inspection, its sound cues, the
scramble image, colour scheme), defaults, per-field validation: a bad value
falls back, it never takes the file down. `prefs.json` lives beside the
sessions, quarantined on damage like the index, saved immediately and
atomically. `Timer.setHoldThreshold()` lands the dialog's value on the very
next hold (clamped, NaN-safe). The dialog is an `Adw.PreferencesDialog` built
fresh on open — Timer page first (`SpinRow`, seconds in, ms out, plus the
inspection and sound-cue switches) — reachable from the app-functions ⋮ via
the `app.preferences` action on `<Ctrl+comma>`. One `applyPreferences()` path
merges + persists + pushes, so the header check item, the timer and the file
cannot disagree; inspection is no longer memory-only.

**Dark mode (stage 2, `02d6ae1`).** The `colorScheme` preference (`system` /
`light` / `dark`) drives `Adw.StyleManager`, applied before the window is
presented — first paint is already right — and on every change through the
same `applyPreferences` path: `system` → `DEFAULT` (the default manager,
follows the desktop, light fallback), `light`/`dark` → `FORCE_*`. The dialog
gains its Appearance page: an `Adw.ComboRow` whose label factory is fed with
`setExpression(makeStringExpression())` — the positional/setter path, since
the expression *property* still aborts node-gtk (decision 10). *The call was
removed 2026-10-06: a plain `Gtk.StringList` labels itself on GTK 4.22.5 /
libadwaita 1.9.4, and the probe now asserts it — decision 10.*

**Scramble diagram (stage 3, `cf0963c`).** The image rides the same worker
round trip as the text (`scrambleWithImage`), so both land in one frame; an
image `Map` in `main.ts` (keyed `type\0scramble`, capped at 16) feeds the
panel through a `getImage` getter that also covers the ghost. Images are
always fetched (~1 ms in the worker) — `prefs.scrambleImage` only gates
*display*, so the switch is instant and reflows nothing. The picture is
handed to `main.ts` as an **overlay child of the whole view**: GTK4 does not
count overlay children in the size request, so the diagram floats in the
bottom-right corner (user call) without ever moving the text or the timer, at
any window size. Transparent background (user call) — the SVGs arrive
transparent from `cstimer_module`; the white card of the first draft read as
a stray box. `Rsvg-2.0` joins the generated typelibs, and the dialog gains
its Scramble page (the image switch) in this stage.

**Shortcut sync (stage 4).** `src/ui/shortcuts.ts` now lists every binding,
cross-checked against each `setAccelsForAction` and the key controller — the
two that were missing are `<Ctrl+comma>` (preferences) and `Escape` (cancel
the inspection countdown); the header comment was rewritten to match.

**Parked out of M5 (user calls):** the golden-ratio timer position nudge — a
later task; and the diagram's thin outlines read low-contrast on the dark
theme (accepted for now, noted in a code comment).

Findings worth carrying forward:

- **Overlay children take no size-request space** (measured, stage 3) — the
  right home for anything that must float without shifting layout; expect to
  lean on it again in M6, where the timer and scramble finally use the space
  they get.
- **The probes need the whole runtime**: `prefs_probe` run under bare
  `--import tsx` dies with `ERR_UNSUPPORTED_ESM_URL_SCHEME` on the `gi:`
  protocol — always start it with `--import tsx --import node-gtk/register`.

Evidence:

- **180 Vitest tests green** — 164 (M4) → 180 with the preferences model,
  `prefs.json` round-trips and the hold-threshold clamping; `npm run
  typecheck` clean.
- **`prefs_probe` ALL PASS** — 18 checks against the real dialog (every
  row's read/write round-trip through `prefs.json`, including the ComboRow).
- **`scramble_probe` 206/206** — every type generates; 177 with images, 29
  without (`getImage` returns false, never throws).
- **User-verified on the live app:** it runs dark; `<Ctrl+comma>` opens the
  dialog and it is closed again; the diagram sits in the bottom-right corner
  with a transparent background.
- **Shortcuts window captured fresh** (stable double-shot, no stale-frame
  doubt) with both new chips rendering — `Escape` and `Ctrl+,`, no empty-chip
  parse failures.

### M6 — landed 2026-10-02

Adaptive layout. Every threshold and both decisions live in
`src/core/layout.ts` as pure functions (`layoutFor`, `BREAKPOINTS` — and
`timerMargins` too, until the nudge was dropped on 2026-10-05, see below);
`src/main.ts` only measures and applies. Five **disjoint**
width bands (S ≤480, C 481–540, B 541–800, M 1200–1599, L ≥1600) as
`Adw.BreakpointCondition`s written from those same constants, plus
`Gdk.Surface::layout` for what bands cannot see (height, in-between sizes)
and `Gdk.FrameClock::after-paint`, which now drives `updateDiagram` — the
picture's size log and bottom-bar lift, since it was the timer nudge.

*Size source, revised 2026-10-11 (Adaptive Preview):* `applyLayout` reads
`window.content`'s allocation — the child of the same `AdwBreakpointBin`
the band conditions are evaluated against (adw-application-window.c) — so
one rectangle serves tiers and bands whether the window shows the app
directly or the preview's emulated screen, with no feature test anywhere
in main.ts. The surface read (and its CSD-shadow subtraction) is gone;
`Gdk.Surface::layout` remains as the early, one-frame-stale trigger that
can only re-apply the in-force tier, and after-paint, with fresh
allocations, lands every new one — band crossings, height-only resizes,
preview toggles and emulated-device switches alike. Probe: preview content
360×670 inside a 1000×700 window; `max-width: 360px` applies while the
window is 1000 wide.

- **Drawer sidebar ≤800** — `Adw.OverlaySplitView.collapsed`, auto-hide on
  collapse / auto-show on uncollapse, wired exactly as libadwaita's own
  "Overlay Sidebar" demo: one bidirectional binding between `show-sidebar`
  and the header toggle, so the property *is* the state. `<Ctrl+B>`
  (`app.sidebar`) and `Escape` (drawer only) are the other two callers of
  `setShowSidebar()`; both are in the shortcuts window.
- **Selectors leave the header** for their own row at ≤540 — that width band
  is the whole rule (user call, 2026-10-04; edge moved 600 → **540** on
  2026-10-11, user call — the type picker's collapse breakpoint shares
  `selectorRowMax`, and 540 puts a phone in landscape, its dialog wider
  than 540, on the picker's two-column side). It was previously two conditions:
  the band, **or when the measured labels stopped fitting** — `layoutFor` took
  the header's natural width and handed the row over when it exceeded the room
  by more than `headerSlack` (200). Measured then: the header asks **724px**
  with a 3x3x3 session and **1186px** with the catalogue's worst pair (FTO
  category + Diamond type), the second pushing the window controls off the edge
  of a 900px window, so the band alone could not be the rule. That second
  condition existed only because the two Gtk.DropDowns could *not* shrink; the
  header's selector became one button whose label ellipsizes (icon button +
  ellipsizing `Adw.WindowTitle` since 2026-10-08), so
  `headerSlack` and the demand measurement went with it.
- **Growing sidebar / scaling**: timer `s`/`m`/`l` (also `s` below 480 wide
  *or* 480 tall); scramble slot 60/76/88 chars, 100/160/220 px tall; diagram
  cap 440×150 → 500×170 → 560×190 (the last two only when tall). The sidebar
  width used to scale with the tiers too (`maxSidebarWidth` 320 → 380 at
  ≥1200 → 440 at ≥1600) — *superseded 2026-10-09 (user call)*: 320 is the
  cap at every width, the growth steps are gone, and `sidebarMax` is now a
  constant the tiers merely carry.
- **The nudge** (user rule, 2026-10-02, **halved to a quarter the same
  day**): the timer block sits a quarter of a diagram's height *up* and a
  quarter of its width *left* of where it would otherwise centre — and
  nowhere else moves it (the golden-section rule was deleted). Both margins
  are clamped by `NUDGE_SLACK` (16) against the **window**, never against
  the content's own allocation.
  **Phone form factor (user call, 2026-10-03)**: at ≤600 (tiers C and S, the
  same `selectorRowMax` band that moves the selectors out) the sideways nudge
  is **dropped** — the timer stays horizontally centred — and the lift
  **doubles to half a diagram-height** (`phoneFormFor()` → `phoneForm`, read
  from the surface width like every other layout number). Clamping is
  unchanged, so the invariant still outranks the rule.
  **Dropped entirely (user call, 2026-10-05)**: the timer stays centred at
  all times — "the current method is not clean and elegant". `timerMargins`,
  `TimerPlacement`, `NUDGE_SLACK` and `phoneFormFor` are deleted from
  `layout.ts` (19 nudge tests with them, 217 → 198); `updateNudge` in
  `main.ts` became `updateDiagram`, which keeps only the diagram's own
  duties (size log + bottom-bar lift). The clamping lessons above still
  stand for anything that sizes from a measurement: never clamp against a
  box GTK has already given its minimum, and ground the room in the window,
  not the content's allocation.

Decisions worth carrying forward:

- **No intent memory for the sidebar.** An earlier `sidebarWanted` +
  `notify::show-sidebar` override fought libadwaita's auto-show and ping-
  ponged (43 flips, two handler re-entries each, in one session). A closed
  list reappearing when the window grows back is the accepted price of the
  binding — and `Escape` still closes a drawer.
- **Ground truth is the surface, not a widget allocation.** Mid-resize the
  widgets answer with the *old* size (measured: surface 460, window 890,
  split 762 — three true numbers from three different moments), and a
  decision from any of them is a decision about a window that no longer
  exists. `groundWindowSize()` reads the surface minus the CSD shadow
  (measured 10×10) and feeds both `layoutFor` and the margin clamp.
  *(Revised 2026-10-11 for the Adaptive Preview, user call: "something
  general that naturally works with adaptive preview" — the ground is now
  `window.content`'s allocation, the child of the very breakpoint bin the
  band conditions are evaluated against, so tiers and bands share one
  rectangle in every embedding with **no feature test** — a grep for
  `adaptivePreview` in main.ts comes back empty. The staleness argument
  above turns into a *when* rule: surface `layout` can only re-apply the
  in-force tier, after-paint — fresh allocations — lands the new one; the
  surface read and its 10×10 CSD-shadow subtraction are deleted. Probe
  evidence (`tools/preview_probe.mjs`): preview content 360×670 inside a
  1000×700 window, and
  `max-width: 360px` applies while the window is 1000 wide.)*
- **Never clamp against a box that GTK has already given its minimum.** The
  content's allocation contains the margin being computed, so that clamp is
  a tautology that settles *above* the window and clips (439px of content in
  a 370px window, `libadwaita` then logging "snapshot … without a current
  allocation"). It is also what made the app look frozen: four shrinking
  passes in a row trip GDK's `layout continuously requested, giving up after
  4 tries`, and the frame that never comes looks like a hung UI.
- **A just-revealed bottom bar may report 0.** Since 2026-10-04 the selector
  lives in `Adw.ToolbarView`'s bottom-bar slot. On the frame it is revealed,
  `getBottomBarHeight()` can still be 0; `updateDiagram` therefore floors that
  animated height at the selector bar's natural height. During a hide, it uses
  the actual animated height down to 0. This is the ToolbarView equivalent of
  the old “just-reparented ListBox row reports 0” workaround above.

Evidence:

- **203 Vitest tests green** (180 at M5 → 199 for the layout/nudge core →
  203 with the measured-header rule), `npm run typecheck` clean.
- **`breakpoint_probe` answers all four questions**: apply/unapply fire with
  current sizes, all five disjoint bands fire on every crossing up and down,
  `Gdk.Surface::layout` reports each resize, and `set_default_size` does
  *not* resize a presented window (so verification drives sizes with
  `xdotool windowsize`, in surface px: widget = surface − 10).
- **Full band walk, keyboard only, 0 warnings**: 900 → 700 → 550 → 460 →
  `<Ctrl+B>` → `<Ctrl+B>` → `Escape` → 400×360 (the floor *then*; it is
  360×360 since the HIG change in §7) → 1700 → 900,
  with an aliveness check after every step. The log shows exactly one
  `[sidebar]` line per state change (no ping-pong) and
  `[layout] 390x350 (win 350)` at that floor — content under the window, no
  `AdwToastOverlay exceeds` line anywhere. Re-verified at the new floor:
  `350x350` (360×360) and `350x630` (360×640), still zero warnings — §7.
- **Thresholds re-checked against measurement**: at 801 side-by-side the
  header absorbs 163px (natural 724 in 560) with every control drawn, so
  800 stands; the selectors' own row fits from 531 (its natural with the
  longest labels is 521) so 600 stands; with those labels at 900 the
  controls *were* clipped (absorption 536) and at 950 fine (486) — which is
  what `headerSlack: 200` decided, switching to the row early rather
  than gambling on how much GTK will absorb. **The clipping above is the
  reason `headerSlack` existed, and it was removed 2026-10-04** along with
  the demand measurement, once the selector could ellipsize instead; the
  724/561/521 numbers remain the record of why 800 and 600 were chosen.
  — *the edge is 540 since 2026-10-11 (user call)*: those 521/531 belong
  to the two-dropdown row, and the selector is an icon button with the
  type text in the title since M6, so the row's natural is far under the
  new edge — and the constant also drives the type picker's collapse
  breakpoint, where 540 puts a phone in landscape on its two-column side.
- **The nudge measures right** *(superseded — the nudge was dropped
  2026-10-05, so the timer is centred now; kept for what it proved about
  measuring against the window)*: at 900 the timer block's centre lands 1.5px
  from `content centre − diagram width / 4` (519 measured vs 520.5
  predicted, screenshot pixel scan), and the halving from /2 was visible in
  the same geometry — the old rule put it at 469 (vs 471 predicted), so the
  digits moved 50px right and 38px down, which is the 1/2 → 1/4 change on
  both axes. It moves with the diagram at every tier.

---

## 7. Session handoff

### Where things stand

- Project rules live in [AGENTS.md](./AGENTS.md) (auto-loaded every session).
- This file is the plan of record; update §6 checkboxes/notes as milestones
  land so a cold session can pick up correctly.
- **M18 (Rust port) landed 2026-11-14 and `v0.4.0` was cut the same day; its
  parity was re-audited and closed on 2026-11-18 (one drift fixed,
  `b0e4ef8`). M16 (AUR) is published too: the recipe landed 2026-11-16 and
  `puzzle-timer-git` went live on 2026-11-18.** The v0.3.0 tree is frozen on
  branch `legacy`; `main` is the Rust port. The scramble type control carries the
  length, the pre-scramble (a preference through the module's `preScr`
  global) and the fast 4x4 switch, the UI reads English or Chinese through
  gettext catalogs, a csTimer file imports into sessions and exports back
  out, and Statistics has Summary and Charts tabs. **The queue is
  M17 (Flatpak's Flathub half) → M19 (a full-parity Vala comparison on a
  branch; `main` stays Rust, 2026-12-06).** M13 is out of the queue: it landed
  2026-10-22 as `v0.1.0`;
  M14 (touch input) joined it on 2026-10-23, M7 (size preferences) on
  2026-10-28, and M15 (phone verdict) on 2026-10-31.
  Numbers are stable identifiers, not queue positions (§6). Nothing was
  dropped: M16 landed on 2026-11-16, and M17's local build and CI are green
  while its Flathub half stays open.
  Three decisions settle most of
  the "how": sizes **scale** `layoutFor()` instead of replacing its tiers
  (decision 14), i18n comes before every *string-heavy* feature so M10's and
  M11's are written translated rather than swept later (decision 11) — M8
  sits ahead of it, and having its handful of labels swept is the accepted
  cost of pulling it forward — and csTimer compatibility is one pure codec
  plus the two
  `properties`/`sessionN` findings in §5 (decision 12). Open before M10: a
  sanitized real csTimer export file would be the golden fixture — without
  one, the codec is only tested against my reading of csTimer's source.
  **M16 (AUR) needed two things**, written into its §6 block: M18 had to reach
  parity first, and the repo had to be **public at tag time** — `makepkg`
  fetches over plain HTTP, so the sources must be public. Both cleared on
  2026-11-16, the same day the recipe landed in `packaging/aur/`; the AUR
  repository and its `.SRCINFO` were pushed on 2026-11-18.
  Open before M8 and M9: nothing — M8's one open question (whether the
  bundled scrambler honours the 4th `neutLevel` argument) is a probe inside
  its own block. Probes that gate M10 and M12 (`Gtk.FileDialog` async
  callbacks, `Gtk.DrawingArea.setDrawFunc`) are called
  out at the top of their milestone blocks; M14's gesture probe went with
  the long-press selection it measured, as did the swipe probe with the
  swipe-to-delete it tested. **Ordering
  caveat, now history:** M14 (touch) followed M13 by user call, not by
  dependency, so `0.1.0` shipped **without** touch input; that gap closed on
  2026-10-23.

### The last landed milestones

- **M18 landed 2026-11-14 — the Rust port, `v0.4.0`.** What a cold session
  needs: `main` is Rust (gtk4 0.11 / libadwaita 0.9, JSC 6 behind
  `src/scramble/`), `legacy` is frozen at v0.3.0, and §6 M18 has the parity
  audit, the measured build and the exit criteria; `RUST-PORT.md` has the
  engine evidence. The data files are v0.3.0's, unchanged, and the sweep is
  `206/206` with 177 images. One post-release fix (`b9449f0`) put touch back
  in charge of the timer whatever `mouseStart` says.
- **M15 landed 2026-10-31 — phone runtime verdict: viable.** What a cold
  session needs: tested on a Nura edge phone (postmarketOS/Alpine, musl,
  aarch64, Phosh/Phoc) from the committed tree at `7d9a1a4` (`v0.2.0` plus
  the post-tag layout/touch commits); Node 24.18.1 (ABI 137), GTK 4.24.1,
  libadwaita 1.10.0 and node-gtk work; `npm test` is 246, `scramble_probe`
  is 206/206 (slowest megaminx 11.8 s), `prefs_probe`/`icon_probe` pass, and
  audio falls through to `paplay`. The touch checklist passes on the phone;
  `breakpoint_probe` is desktop-only because the compositor clamps windows to
  360×673. One earlier OSK-open `AdwToastOverlay` height warning was not
  reproduced as clipping. Packaging reopened as **M17**, which the user has
  since repurposed from an Alpine `apk` to a Flatpak; deb/AppStream stay
  closed.
- **Continuous sizes landed 2026-10-29 (decision 16).** What a cold session
  needs: the readout, the scramble slot and the diagram box are now one
  function each of the window's size (decision 16 has the numbers), so
  `BREAKPOINTS` holds only the two structural bands (`selectorRowMax` 540,
  `drawerMax` 800) plus `shortMax` and the floor, and `main.ts` registers
  exactly **two** `Adw.Breakpoint`s. Resizes arrive from
  `Gdk.Surface::layout` and the frame clock's after-paint, because a
  breakpoint only fires on a boundary crossing; sizes read the **window**, so
  Ctrl+B docking the sidebar never changes the font. The `[layout]` line is
  debounced 150 ms — a drag reports once, where it rests, so the floor line is
  still `360x294 (win 294)`. The diagram is parsed **once** per scramble at
  its own size and drawn into a box pinned by `Gtk.Overlay` + spacer
  (`tools/diagram_box_probe.mjs`); nothing re-parses on a resize.
  `npm test` = **250 tests** (446 while `dist/`'s compiled copies ran too;
  `vitest.config.ts` excluded them on 2026-10-30); `breakpoint_probe` walks
  both bands (4 applies, 4 unapplies, 6 steps); `content_min_probe` still fits
  the floor (269 against 294); the app logs no new warnings.
- **M7 landed 2026-10-28 — size preferences.** What a cold session needs: the
  three scales (`timerScale`, `scrambleScale`, `diagramScale`) reach the UI
  only through `layoutFor()`'s fourth argument, which applies them after the
  tier is decided, so no band, ratio or placement can move with them. The
  readout's and the scramble's px and the diagram caps now live in
  `core/layout.ts`; `src/ui/fontSize.ts` turns the px into one inline sheet
  per selector (new sheet first, then the old one is dropped) because GTK4
  CSS has no custom properties, and `scramblePanel.ts` no longer keeps any
  size of its own. A preference change re-runs `applyLayout()` once, from
  `applyPreferences()`. `npm test` = **441 tests**; the floor at default
  scale is still `360x294` with a 72 px readout and no app warnings, while a
  1.5 readout asks for 324 px there — a content minimum can only add to the
  window's request.
- **M14 landed 2026-10-23 — touch input and the floor's diagram fix.** What a
  cold session needs: the main content view's `Gtk.GestureClick` calls the
  same `timer.keyDown`/`keyUp(START_KEY)` the keyboard does, and the
  inspection Cancel button in the header calls `keyDown('escape')` — one
  state machine, never a second input model (decision 15). While inspecting
  or solving, the scramble, hint/averages and bottom bar hide, leaving the
  digits and header. The solve list has no touch selection: GTK's
  Ctrl/Shift-click stays, and a
  long-press tap-toggle mode was tried and dropped as more mechanism than
  the case earned. A left-swipe delete was also dropped for having no
  visible affordance, so deletion stays on the footer's Delete button.
  `tools/xtest.py` grew `down`/`up`/`drag`, so XTEST drives holds and drags.
  The diagram now sheds through `BREAKPOINTS.diagramShedMax` on a
  short *and* narrow window (`layoutFor()` returns 0×0, meaning "do not
  draw"); `[layout] diagram` logs position and overlap.
- **M13 landed 2026-10-22 — `v0.1.0` tagged and pushed.** What a cold session
  needs: the version comes only from `package.json` through
  `platform/meta.ts`, and the About dialog parses its release notes out of
  CHANGELOG.md; the README is the author's own text, with the AI disclosure
  above Features and the licence stated in four places; the icon is
  hand-drawn, so its generator and the PLL Ga brief went with `tools/icon/`;
  the probe scripts carry `io.github.xlucn.PuzzleTimer.probe.<name>` ids so a
  personal one cannot creep back; and the harness probes now derive their
  bands from `core/layout.ts`. The release checklist at the end of §6 M13 is
  green and is the recipe for the next cut.
- **M6 landed 2026-10-02** — adaptive layout is in and verified (the dated
  block in §6 has the decisions and the measurements). What a cold session
  needs to know: `src/core/layout.ts` owns every threshold, the sidebar's
  `show-sidebar` is a plain libadwaita binding (do not add intent memory
  back), and sizes are read from the *surface* because widgets lag a pass
  behind during a resize. `npm test` = **409 tests**; the manual band walk
  (keyboard, Xephyr `:99`) is in `tools/README.md` → Recipes.
  **Next milestone: M8 (scramble type options)** — see §6. M9–M12, M16 and
  M17 are scheduled but deferred, not dropped. The still-unscheduled backlog
  is stackmat and packaging beyond M16/M17 (Flatpak, deb); those stay closed
  (§1).
  Still open from earlier user calls: the diagram's thin outlines read
  low-contrast on the dark theme (accepted for now, noted in a code
  comment), and one startup-only `AdwToastOverlay exceeds` warning with the
  catalogue's longest labels (its stated cause was the first frame measuring
  the selectors in the header before any tier had run — that measurement went
  with `headerSlack` on 2026-10-04, so re-check whether it still reproduces).
  The stats
  rule stands: **per-session, always** (M3's scope), `src/core/` owns the
  math, and csTimer's GPL source may be ported for the *math*, not the DOM
  (AGENTS.md).

### UI decisions, in the order they were made

- **Layout: "F" (2026-10-01)** — the solve list is the **left** sidebar
  (`sidebarPosition: START`, width clamped 240–320 logical), and the sidebar
  owns the session chrome: its header shows the current session, then the
  list. The content header reads
  `[toggle][WCA][3x3x3][refresh] … [app menu ⋮][window controls]` with
  no title — the window title still goes to the taskbar. This layout came out
  of the A–E mockup comparison
  (`mockups/`, GTK and HTML variants — deleted once F landed in the real
  app); the default window is back to **900×540**, since the header lost the
  title and session pill (math in the `setDefaultSize` comment). All three
  items deferred from here are **M6's and now landed**: the long
  category/type selections that outgrow the header (they move to their own
  row instead, §6 M6), the drawer breakpoint (≤800), and the sidebar width
  caps (320 → 380 → 440; *capped at 320 everywhere since 2026-10-09*, see
  §6 M6 scaling). The sidebar app menu of the first build went
  with the 2026-11-01 decision below; `<Ctrl+Q>` stays the quit path that
  always works (`<Ctrl+B>` reopens the list, and `Escape` closes the
  drawer).
- **Solve list columns (user call, 2026-10-02)** — the sidebar reads
  `# | Time | ao5 | ao12`; the `Solved` timestamp column is gone (the moment
  is still spelled out year-to-second in the Edit dialog, which is where a
  solve is read individually). The averages are **as of their own solve** —
  the window *ending* there, not today's number repeated on every row — so
  the column reads as the history of a run. `rebuild()` computes them in one
  pass via `windowAtEach()` (src/core/stats.ts, 207 tests) and a row shows an
  em dash until its window fills, the same rule as the strip under the timer.
  Cross-check on the shipped session: the newest row reads 6.79 / 5.98 at the
  same moment the strip does, and row 9's ao5 (2.18) is its own five with the
  DNF trimmed away.
- **Scramble is display-only, copy is a button (user call, 2026-10-02)** —
  the text is no longer selectable (`selectable: false`), so it left the
  focus chain with it; copy lives on the header beside refresh and on
  `<Ctrl+C>`, with a toast as the only proof the key did anything. GDK4 has
  no `clipboard.set_text`, so the clipboard takes a
  `Gdk.ContentProvider.newForBytes('text/plain;charset=utf-8', …)` — verified
  by pasting back through the edit dialog's comment box (no xclip on this
  box). Two follow-ups from measuring it: the header's demand went 724 →
  **808px** with the extra button, so the measured-header rule now switches
  the selectors to their own row below **848** wide instead of 764 (row at
  835, header at 850 — measured), and `Ctrl+C` inside the comment box still
  copies the *selection*: GTK gives a focused editable its own key bindings
  before the app's accelerators.
- **Keyboard drives the session UI** (useful for testing, shipped as real
  accelerators): `<Ctrl+S>` opens the session menu, `<Ctrl+N>` new, `F2`
  rename, `<Ctrl>Delete` delete — after opening the menu, `Down` + `Return`
  selects a session (the menu focuses its *first* item, not the checked one).
  The keyboard reference is a stock **`Adw.ShortcutsDialog`**
  (`src/ui/shortcuts.ts`, built fresh on `app.shortcuts`, no accelerator of
  its own) — it replaced `Gtk.ShortcutsWindow` (deprecated since GTK 4.18)
  on 2026-10-02: same sections/items shape, but it renders as a libadwaita
  dialog *inside the app's window* rather than as a toplevel, it brings its
  own search field, and it constructs and renders fine under node-gtk — so
  the planned fallback of putting the keys in the About dialog body was
  never needed and is now moot. Watch the key names: gdk_keyval names are
  case-sensitive (`space`, not `Space`), or the chip renders empty (checked
  with `Gtk.acceleratorParse`: all 18 entries parse).
- **Header: type as title/subtitle, icon-only select (user call,
  2026-10-08)** — the "category - type" text left the button and became the
  header's **`Adw.WindowTitle`** (title = category, subtitle = type; split
  tested against `scrambleTypeLabel` by reassembly equivalence in core), so
  the centre slot always names the type in both layouts. The control is now
  an **icon-only button** (`view-list-symbolic`) packed after copy —
  header order: sidebar, refresh, copy, select. The WindowTitle is assigned
  as `titleWidget` once and **never reparented**, which makes the
  stale-`HeaderBar:title-widget` trap (remove() clears the centre bin but not
  the property, adw-header-bar.c) unreachable by construction — that trap is
  why the morning's *button-as-title-widget* experiment (superseded the same
  day) needed `setTitleWidget(null)` instead of `remove()`. Its template
  labels ellipsize (`adw-window-title.ui`), so a long type cannot raise the
  header's minimum (`headerSlack` stays dead), and an empty subtitle hides
  itself, so a hand-edited unknown id shows verbatim on one line. Centre
  alignment: `GtkCenterLayout` positions the centre child at
  `size/2 - width/2` — **absolute centre**, pushed aside only on collision —
  measured +1px drift vs the header's true centre at 900/620/601 (integer
  rounding); the available-gap centre (start box 168 vs end 154) would be
  +7px and is **not** what any `centeringPolicy` gives: `STRICT` only
  size-groups the side boxes so the gap *becomes* symmetric (measured
  identical to `LOOSE` here). Absolute centre is also the common choice —
  it is what every GNOME app's HeaderBar does by default.
- **Image toggle: right side of the bar (user call, 2026-10-08)** — a flat
  `Gtk.ToggleButton` (`image-x-generic-symbolic`, the same icon the
  Preferences group uses) that shows or hides the scramble diagram. It
  drives the **existing `scrambleImage` preference** through
  `applyPreferences` — the same single-writer path the Preferences
  `SwitchRow` uses, so prefs.json, the dialog and the toggle can never
  disagree — and `applyPreferences` mirrors the value back onto the
  button's `active`, with an equality guard in the handler so the mirror
  cannot loop (probe: one write per click, external change propagates,
  same-value assign is a no-op). Placement: `packEnd` in the header —
  `AdwHeaderBar.pack_end` *prepends*, so the last-packed toggle lands
  **left of the app-functions menu**, keeping ⋮ the rightmost app control —
  and right-aligned in the bottom bar via `halign: END` + sole `hexpand`.
  It joins the `placeSelectors` move (four widgets, not three), and it is a
  focus stop: the wide chain gained one stop, `Shift+Tab`×7 (AGENTS
  Focus anchors). Floor: header min 282, row min 156 → 198, both ≤ 360.
- **Narrow: all four bar controls share the bottom bar (user call,
  2026-10-08)** — below 540 refresh, copy, select **and the image toggle**
  move together into `Adw.ToolbarView`'s **bottom toolbar**: the three
  scramble buttons left-packed at natural width, the image toggle
  right-aligned at the far edge (halign END; it is the bar's only
  `hexpand`, so it takes the slack while staying natural — measured, no
  spacer needed; the 6px gap between buttons comes from Adwaita's
  `.toolbar`, not a `spacing` property) —
  replacing the morning's equal-thirds `hexpand` and the original single
  full-width labeled button. The header keeps only sidebar toggle, title and
  app menu. `ToolbarView`
  owns the page structure: header in its top-bar slot, scramble/timer in its
  content slot, and a `.toolbar` `Gtk.Box` in its bottom-bar slot. The same
  four widgets are reparented between the bars; in the header none of them
  expands, so the window controls are unaffected.
  `ToolbarView` supplies native flat-bar styling; its animated bottom-bar
  height is what `updateDiagram` adds to the diagram's bottom clearance (the
  timer-region subtraction went with the nudge, dropped 2026-10-05). Each
  button owns its own activation, so the old
  `Gtk.ListBox` row-activated/key-controller workaround is gone. Both layouts
  open the same `Adw.Dialog`, whose body is an **`Adw.NavigationSplitView`**
  used natively (user call, 2026-10-05). Each `Adw.NavigationPage` carries its
  own `Adw.ToolbarView` + `Adw.HeaderBar`, so the split view itself provides
  the page titles and — collapsed — the back button (a real `AdwBackButton`,
  confirmed in the widget tree). Collapse is an **`Adw.Breakpoint`**
  (`max-width: 540px`, `BREAKPOINTS.selectorRowMax`) applied to `collapsed` via the breakpoint's
  apply/unapply signals (node-gtk can't box the GValue `addSetter` needs). The
  dialog is given only a default `contentWidth`/`contentHeight` (720×480) and
  clamps itself to the parent window — there is no parent-surface listener and
  no manual `contentWidth` chasing, so the switch follows the dialog's
  allocated width. (A breakpoint-bearing dialog also needs an explicit
  `width-request`/`height-request` minimum — AdwDialog docs — or it logs
  "does not have a minimum size" warnings.) The category list is built once;
  the type list holds only the browsed category's rows, refilled by one
  `renderTypes()` when the browse index changes. **Perf fix (user call,
  "the popup is slow", 2026-10-06):** it used to filter all 206 rows in place
  with `Gtk.ListBox.setFilterFunc` — and *that* was the slowness: every
  invalidation crosses the node-gtk boundary once per row (206 rows ≈79ms
  even with a `() => true` predicate, ≈0.4ms/row; `open()` blocked 125–141ms,
  and a category click paid it twice, notify-then-activated). Rebuilding the
  visible ~19 rows costs ≈3ms: `open()` 125–141ms → 14–22ms, click → visible
  ≈140ms → ≈24ms (measured with `/tmp` timing probes; first-ever open keeps a
  one-time ~190ms layout warm-up). The "never rebuilt" rule it replaced was
  guarding against render paths keyed on *layout* state — there is still
  exactly one path, keyed on `browse`. Selecting a category updates
  the type filter and, collapsed, pushes to the content page
  (`showContent = true`); the split view's back button pops it. The active
  type carries a ✓ suffix (`object-select-symbolic`). There is no search
  entry (dropped 2026-10-05 — it was the messy part), and type rows show just
  the type name: the category is the selected row on the left and the content
  page's title, so prefixing it per-row was redundant. The sidebar's 44
  categories sit in **four `Adw.SidebarSection`s** — csTimer's higher classes,
  the disabled `===WCA===`/`===OTHER===`/`===SPECIAL===`/`===JOKES===` header
  rows in `scrdata` (kernel.js renders `/===/` unselectable; zh-cn reads
  WCA/其他/训练/213). Boundaries live in `core/scrambleTypes.ts`
  (`SCRAMBLE_SECTIONS`, unit-tested as a true partition of
  `SCRAMBLE_GROUPS`); section titles and the separators between them are the
  widget's own in both sidebar and page modes, and item indices stay flat
  across sections (probe-verified), so `browse = group index` still holds.
  Navigation, selection and activation are the widgets' own. (Lesson — see
  AGENTS.md "Let adaptive widgets do their job": an earlier ~600-line version
  hand-rolled the collapse, back button, titles and per-state list rebuilds
  that this widget provides; the native rewrite is ~300 lines.)
  `AdwActionRow` titles are parsed as *markup*, so `useMarkup: false` (else
  `3x3x3 Roux - LSE <M, U>` logs a parse warning). Layout consequence: the
  bottom bar's animated slot height is added to the diagram clearance in
  `updateDiagram` (and floors it — see the M6 note above).
  Also: the first frame now takes its tier from the *asked-for* size
  before `present()`, because with `lsll` selected the old order asked **928px
  in an 890px window** on frame one (0 warnings since).
- **Window floor: 360 wide (user call, 2026-10-03)** — the GNOME HIG's
  minimum for the phone form factor (developer.gnome.org/hig/guidelines/
  adaptive.html); 400 was this project's own number, and the comment that
  justified it (the two dropdowns wanting ~282px) died with them. Height
  stays 360, so the floor is square, and the width now equals libadwaita's
  own `AdwWindow` default (360×200) — `minHeight` still performs the
  override the breakpoint docs ask for. The original floor measurements were
  with the `Adw.ButtonRow`; since 2026-10-04 it is the shared `Gtk.Button` in
  `ToolbarView`'s bottom bar. Reverified: **360×360 → `350x350 (win 350)`,
  drawer, selectors in their own row, timer s, WM minimum 360×360, no app
  warnings**; phone shape **360×640 → `350x630`**, toolbar button
  at the bottom (then one full-width labeled button; since 2026-10-08 three
  left-packed icons — that geometry needs re-measuring too), timer and
  picture clear of the bar. At square 360×360 the
  fixed 150px diagram still overlaps the timer — even the nudge clamp could
  not create enough vertical room there; this is the short-window overlay
  limit, not a ToolbarView bar overlap. **That measurement was taken with the
  nudge in place** — the nudge lifted the timer toward the bottom-right
  picture, and was dropped 2026-10-05, so this no longer describes the
  current geometry. **M14 re-measured it on 2026-10-23: at 360×360 it does
  still collide, and the tier now sheds the diagram below 640 wide on a short
  window (`BREAKPOINTS.diagramShedMax`) — see §6 M14 B for the grid.**
  The `390x350` above is the old floor's
  number, kept for what it proved.
- **Height floor 360 → 294 (user call, 2026-10-15)** — the HIG sentence is
  "scale down to 360×294px" (Small Size Handling); the earlier reading took
  360 for both axes and squared the floor. 294 is the height — and exactly
  the height a phone in landscape gives an app. Width stays 360. Headless
  `tools/floor_probe.mjs`, both backends: `heightRequest` floors the *widget* at exactly
  the request — on initial allocation **and** against a forced `xdotool`
  resize — so the expected floor line is **`[layout] 360x294 (win 294)`**,
  reached at xdotool `370×304` under the walk's +10 CSD rule (the probe
  display's own CSD reads +50, hence the probe asserts widget numbers, not
  the shadow). The old `350x350` / WM-minimum-360 expectations cannot arise
  while `widthRequest = 360` is in force (widget ≥ 360 by construction) —
  they predate the requests taking effect in a run. The 350 *fit*
  measurement above is still the only measured vertical fit, and the one
  thing unmeasured is the real content's own minimum: a request can only
  *add* to a floor, so the walk at `370×304` is what confirms the window
  actually reaches 294.
- **Floor vs content: the `AdwToastOverlay exceeds …` family (user report,
  2026-10-15)** — confirmed exactly as the note above feared: at the floor
  the content's own minimum was **300** (bars 91 + panel 77 + timer 145
  with real stats values), so every measure below it warned
  (`requested 300, 294 available`), and width had the same family at the
  360 floor (the header still holding its controls: 650 → 410 until
  `placeSelectors` caught up). Three parts, all needed:
  (1) the stack's minimum came down to 290 — panel top margin 14→8, timer
  box spacing 4→2, measured headless on the real widgets
  (`tools/content_min_probe.mjs`: height is text-independent —
  empty/3x3/relay all equal, and
  width-independent at 505/480/360; 277 after, real = that + the stats
  values the stub never rendered);
  (2) `groundWindowSize` stops believing an over-allocated child —
  `min(content, window widget)`: when the minimum exceeds the window GTK
  still gives the child its request (the report's `505x300 (win 294)`,
  the run's `650x294`), so the ground described a window that did not
  exist and held the wrong tier open — the header kept its controls past
  `selectorRowMax` while the floor had already been reached;
  (3) together the tier now lands on the first pass.
  Verified on the live session (scale-2 XWayland; xdotool args in device
  px): four resizes including two 900×540 → floor crossings — **0
  `AdwToastOverlay` warnings**, log `505x294 (win 294)` and `360x294 (win
  294)`, `selectors in their own row` from the first floor line.
- **Scramble panel stability (2026-10-01)** — the timer must not move when
  the scramble updates, in either direction. The spinner/status row is a
  `Gtk.Overlay` child of the text slot, never stacked under it (stacked cost
  +22 px against a one-line scramble — measured 86 vs 64; GTK4 does not
  measure overlay children). And while the feed is busy the last scramble
  stays on screen as a dimmed ghost (`.scramble-text.pending`, opacity 0.4),
  so a tall text's slot never collapses: the panel height is the text's, in
  every state. First load has no ghost (bare slot); a warm failure still
  reports *under* visible text — the one status that shares the panel with a
  scramble. User-verified live on 4x4.
- **App menu leaves the sidebar; the session switch becomes its title
  (user call, 2026-11-01)** — the app menu (Statistics, then Preferences /
  About / Shortcuts / Quit) moved to the content header's end, after Cancel
  and before the window controls, so it no longer disappears with the
  sidebar — the "unreachable while closed" gap the layout-F note recorded.
  The sidebar header's title slot now holds the session switch itself: the
  same `Gtk.MenuButton`, now compact and centred, label = the current
  session's name. The full-width session row under the header is gone,
  worth ≈42 px of list height, and `timesList` no longer takes
  `appName`/`appMenu` (the app name lives in the window title and the About
  dialog). The menu's New session moved out to a left-aligned `+` button in
  that header (same `app.sessionNew` action, so `Ctrl+N` and the tooltip
  cannot drift); the menu keeps Rename / Delete. `Ctrl+S`, its
  `ensureVisible` reveal and the popover's first-item focus are unchanged —
  the button is still its own anchor, and it is now a focus stop in the
  sidebar header.
  `AdwHeaderBar.packEnd` **prepends**, so the end box is packed
  menu → Cancel → toggle to read image → Cancel → menu, the menu at the
  header's edge; tab order through those three runs right to left.
  Floor unchanged: below 540 the toggle leaves with the scramble controls,
  so the header reads toggle → menu, and the content minimum stays under
  360 (no new warning at the floor).

### Picking it up cold

- To resume: read this section and the current milestone block in §6 — not the
  whole file — then check what exists in `src/` and continue from there.
- Before trusting a screenshot of the running app, read
  [`tools/README.md`](./tools/README.md): X captures are often stale — on
  XWayland *and* on the nested server (M4 saw `shot` and `rootshot` on `:99`
  replay minutes-old frames) — and the duplicate-instance rule means a second
  `npm start` silently attaches to the first.
