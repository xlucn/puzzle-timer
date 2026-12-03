//! One click-to-run file for the portable Windows bundle.
//!
//! GTK ships as a folder of DLLs and data files, so `puzzle-timer.exe` cannot
//! run on its own. This binary is the next best thing: the packaging step's
//! zip is embedded at build time, unpacked once under
//! `%LOCALAPPDATA%\Programs\puzzle-timer`, and the app is started from there.
//!
//! ```text
//! set PUZZLE_TIMER_BUNDLE=puzzle-timer-0.4.0.r12.gabc1234-nightly-windows-x86_64.zip
//! cargo build --release --target x86_64-pc-windows-msvc \
//!     --features "v8-engine windows-bundle" --bin puzzle-timer-bootstrap
//! ```
//!
//! It only makes sense on Windows; elsewhere it unpacks the bundle and stops,
//! which is how the extraction is exercised on a development machine.

#![cfg_attr(windows, windows_subsystem = "windows")]

use std::fs;
use std::path::{Path, PathBuf};
use std::process::ExitCode;

#[path = "windows/launch.rs"]
mod launch;

/// The portable bundle, embedded at compile time by the packaging step.
const BUNDLE: &[u8] = include_bytes!(env!("PUZZLE_TIMER_BUNDLE"));

/// The version and a checksum of the embedded bundle, so a rebuilt bundle of
/// the same version still triggers a fresh extraction.
fn bundle_id() -> String {
    let version = option_env!("PUZZLE_TIMER_VERSION").unwrap_or(env!("CARGO_PKG_VERSION"));
    format!("{version} {:016x} {}", fnv1a(BUNDLE), BUNDLE.len())
}

/// FNV-1a, enough to notice that the embedded bundle changed.
fn fnv1a(bytes: &[u8]) -> u64 {
    let mut hash: u64 = 0xcbf2_9ce4_8422_2325;
    for byte in bytes {
        hash ^= u64::from(*byte);
        hash = hash.wrapping_mul(0x0000_0100_0000_01b3);
    }
    hash
}

/// `%LOCALAPPDATA%\Programs\puzzle-timer`; on a non-Windows host, where a
/// development run unpacks to, under `XDG_DATA_HOME` or `~/.local/share`.
fn install_root() -> PathBuf {
    #[cfg(windows)]
    if let Some(local) = std::env::var_os("LOCALAPPDATA") {
        return PathBuf::from(local).join("Programs").join("puzzle-timer");
    }
    let data = std::env::var_os("XDG_DATA_HOME")
        .map(PathBuf::from)
        .filter(|path| path.is_absolute())
        .or_else(|| std::env::var_os("HOME").map(|home| PathBuf::from(home).join(".local/share")))
        .unwrap_or_else(|| PathBuf::from("."));
    data.join("programs").join("puzzle-timer")
}

fn main() -> ExitCode {
    match run() {
        Ok(()) => ExitCode::SUCCESS,
        Err(error) => {
            let message = format!("could not start: {error}");
            #[cfg(windows)]
            launch::fail(&message);
            #[cfg(not(windows))]
            {
                eprintln!("puzzle-timer: {message}");
                ExitCode::FAILURE
            }
        }
    }
}

fn run() -> Result<(), Box<dyn std::error::Error>> {
    let root = install_root();
    let marker = root.join("bundle.id");
    let wanted = bundle_id();

    if !current_extraction(&marker).is_some_and(|have| have == wanted) {
        // A GUI-subsystem process has no console to print to.
        #[cfg(not(windows))]
        println!("Unpacking Puzzle Timer into {} …", root.display());
        if root.exists() {
            // Leftover files from an older bundle would otherwise be mixed with
            // this one, and a stale DLL is worse than a slow start.
            fs::remove_dir_all(&root)?;
        }
        fs::create_dir_all(&root)?;
        zip::ZipArchive::new(std::io::Cursor::new(BUNDLE))?.extract(&root)?;
        fs::write(&marker, &wanted)?;
    }

    #[cfg(windows)]
    {
        let args: Vec<_> = std::env::args_os().skip(1).collect();
        launch::launch(&root, &args)?;
    }
    #[cfg(not(windows))]
    {
        println!(
            "Unpacked to {} (the app is not launched outside Windows).",
            root.display()
        );
    }
    Ok(())
}

fn current_extraction(marker: &Path) -> Option<String> {
    fs::read_to_string(marker)
        .ok()
        .map(|text| text.trim().to_string())
}
