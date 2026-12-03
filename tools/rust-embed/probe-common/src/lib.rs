//! Shared plumbing for the cstimer_module engine probes.
//!
//! The probes answer one question: *can a Rust project run the
//! `cstimer_module` bundle inside a JS engine instead of porting it?* Each
//! engine probe evaluates the real bundle, drives the app's own 206-type
//! catalogue, and prints an `id<TAB>json-string` dump. `run.sh` diffs those
//! dumps against `node-reference.cjs` — byte-identical output is the pass bar.
//!
//! See RUST-PORT.md for the findings these probes produced.

use std::path::{Path, PathBuf};

/// Walk up from this crate until we find the app repo root (marked by the
/// vendored scramble bundle). The bundle moved from `node_modules/` to
/// `vendor/` when the app became a Rust project.
pub fn repo_root() -> PathBuf {
    let mut dir = PathBuf::from(env!("CARGO_MANIFEST_DIR"));
    loop {
        if dir.join("vendor/cstimer_module.js").is_file() {
            return dir;
        }
        if !dir.pop() {
            panic!(
                "could not find the puzzle-timer repo root above {}",
                env!("CARGO_MANIFEST_DIR")
            );
        }
    }
}

/// The Closure-compiled bundle under test.
pub fn bundle_path() -> PathBuf {
    repo_root().join("vendor/cstimer_module.js")
}

/// `id` + `defaultLength` for all 206 types, checked in as `types.json` and
/// kept in step by hand with `src/core/scramble_types.rs`, so probes exercise
/// the app's own catalogue rather than the bundle's raw `getScrambleTypes()`
/// ordering.
pub fn types_json() -> String {
    let path = Path::new(env!("CARGO_MANIFEST_DIR")).join("../types.json");
    std::fs::read_to_string(&path).unwrap_or_else(|e| panic!("reading {}: {e}", path.display()))
}

/// The host shim: everything the bundle expects from a Node-ish global.
///
/// The bundle's `isInNode` test (csTimer's `lib/utillib.js`) is
///     typeof process === 'object' && typeof require === 'function'
///     && typeof global === 'object'
/// and that flag flips `execBoth()` into the *worker* branch — the branch
/// that installs `module.exports`, `self.$` and `self.kernel`. Fake those
/// three globals and the bundle loads with no other host support.
///
/// Two extras are needed:
///   - `SCRAMBLE_NOOBST` / `SCRAMBLE_NOOBSS`: csTimer language strings the
///     module does not bundle. Without them `333noob` throws *and* desyncs
///     the shared seeded RNG, corrupting every later type in the dump.
///   - `String.prototype.substr`: guarded, because boa 0.22 omits this
///     Annex B method and exactly 3 types (`pyrm`, `mpyr`, `333noob`) call it.
pub const SHIM: &str = include_str!("../../shim.js");

/// The JS every probe runs: seed once, then walk the catalogue in lockstep,
/// calling `getImage` between scrambles so the RNG stream stays aligned with
/// the Node reference (which does the same). Returns an expression that
/// evaluates to one string holding both the dump and the counts.
pub fn sweep_expr(types: &str) -> String {
    // The template is a file so the ES5 hosts that cannot use these crates
    // (JScript 9 runs through COM from PowerShell) execute the same script.
    let types = types.replace('\\', "\\\\").replace('\'', "\\'");
    include_str!("../../sweep.js").replace("__TYPES__", &types)
}

/// `sweep_expr` with an `fs` hand-off appended, for engines whose bridge
/// cannot return a value from JS (edon/libnode: `eval_blocking` resolves `()`).
pub fn sweep_to_file_expr(types: &str, out_path: &str) -> String {
    let quoted = serde_json::to_string(out_path).expect("quote path");
    format!(
        r#"
      (function(){{
        var body = {sweep};
        require('fs').writeFileSync({out}, body, 'utf8');
        return 'written';
      }})()
    "#,
        sweep = sweep_expr(types),
        out = quoted
    )
}

/// Split a probe's stdout into (dump lines, counts block) around the markers.
pub fn split_output(text: &str) -> (Vec<String>, String) {
    let mut dump = Vec::new();
    let mut counts = String::new();
    let mut in_dump = false;
    let mut in_counts = false;
    for line in text.lines() {
        match line {
            "===DUMP===" => in_dump = true,
            "===COUNTS===" => {
                in_dump = false;
                in_counts = true;
            }
            _ if in_dump => dump.push(line.to_string()),
            _ if in_counts => {
                counts.push_str(line);
                counts.push('\n');
            }
            _ => {}
        }
    }
    (dump, counts)
}

/// Emit a probe report: engine banner lines first, then the marked dump and
/// counts blocks. `run.sh` extracts the dump between the markers, so every
/// probe must print them even though it parsed them away.
pub fn print_report(dump: &[String], counts: &str) {
    println!("===DUMP===");
    for line in dump {
        println!("{line}");
    }
    print!("===COUNTS===\n{counts}");
}
