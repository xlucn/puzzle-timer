//! Compiles gettext catalogs for the app.
//!
//! `msgfmt` (gettext) must be on `PATH` — Arch: `gettext`. Catalogs are written
//! into `OUT_DIR`, so the source tree carries no generated files.

use std::path::{Path, PathBuf};
use std::process::Command;

/// The text domain, which is also the name of each `.mo`.
const DOMAIN: &str = "puzzle-timer";

fn main() {
    let out_dir = PathBuf::from(std::env::var("OUT_DIR").expect("OUT_DIR is set by Cargo"));
    compile_catalogs(&out_dir);
}

/// Compiles every `po/<language>.po` into `OUT_DIR/locale`, the directory
/// `platform::i18n` reads when the app was not installed by Meson.
fn compile_catalogs(out_dir: &Path) {
    println!("cargo:rerun-if-changed=po/LINGUAS");
    for language in languages() {
        let source = format!("po/{language}.po");
        println!("cargo:rerun-if-changed={source}");

        let directory = out_dir.join("locale").join(&language).join("LC_MESSAGES");
        std::fs::create_dir_all(&directory).expect("could not create the locale directory");

        let status = Command::new("msgfmt")
            .args(["--check", "--output-file"])
            .arg(directory.join(format!("{DOMAIN}.mo")))
            .arg(&source)
            .status()
            .unwrap_or_else(|error| {
                panic!(
                    "could not run msgfmt ({error}).\n\
                     It compiles {source}; install gettext to build, e.g. `pacman -S gettext`."
                )
            });
        assert!(status.success(), "msgfmt failed on {source}");
    }
}

/// The languages in `po/LINGUAS`, one per line, `#` for comments.
fn languages() -> Vec<String> {
    std::fs::read_to_string("po/LINGUAS")
        .expect("po/LINGUAS lists the catalogs to compile")
        .lines()
        .map(str::trim)
        .filter(|line| !line.is_empty() && !line.starts_with('#'))
        .map(str::to_string)
        .collect()
}
