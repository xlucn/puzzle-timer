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

use std::fs;
use std::path::{Path, PathBuf};
use std::process::ExitCode;

// Only the Windows launch path returns `io::Result`s.
#[cfg(windows)]
use std::io;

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
            eprintln!("puzzle-timer: could not start: {error}");
            ExitCode::FAILURE
        }
    }
}

fn run() -> Result<(), Box<dyn std::error::Error>> {
    let root = install_root();
    let marker = root.join("bundle.id");
    let wanted = bundle_id();

    if !current_extraction(&marker).is_some_and(|have| have == wanted) {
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
        launch(&root)?;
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

/// Starts `bin\puzzle-timer.exe` with the same environment the bundle's own
/// launcher script sets, minus the console window.
#[cfg(windows)]
fn launch(root: &Path) -> io::Result<()> {
    use std::os::windows::process::CommandExt as _;
    use std::process::{Command, Stdio};

    /// Keep the desktop quiet: this is a GUI app started by a double-click.
    const CREATE_NO_WINDOW: u32 = 0x0800_0000;

    let bin = root.join("bin");
    let mut path = bin.as_os_str().to_os_string();
    path.push(";");
    path.push(std::env::var_os("PATH").unwrap_or_default());

    let mut command = Command::new(bin.join("puzzle-timer.exe"));
    command.current_dir(root);
    command.env("PATH", path);
    command.env("GTK_DATA_PREFIX", root);
    command.env("GTK_EXE_PREFIX", root);
    command.env(
        "GSETTINGS_SCHEMA_DIR",
        root.join("share").join("glib-2.0").join("schemas"),
    );

    let version_dir = root.join("lib").join("gdk-pixbuf-2.0").join("2.10.0");
    let loaders = version_dir.join("loaders");
    let cache = version_dir.join("loaders.cache");
    if loaders.is_dir() && !cache.is_file() {
        write_loader_cache(root, &loaders, &cache)?;
    }
    if cache.is_file() {
        command.env("GDK_PIXBUF_MODULE_FILE", cache);
    }

    // The app owns its window; detach the console handles so a parent shell
    // never waits on a pipe the child inherited.
    command.stdin(Stdio::null());
    command.stdout(Stdio::null());
    command.stderr(Stdio::null());

    let mut child = command.creation_flags(CREATE_NO_WINDOW).spawn()?;
    // A failed start is the only thing worth reporting; the app runs on.
    let _ = child.try_wait();
    Ok(())
}

/// `gdk-pixbuf` cannot discover its loaders from a copied folder, so the
/// launcher writes the cache the query tool prints.
#[cfg(windows)]
fn write_loader_cache(root: &Path, loaders: &Path, cache: &Path) -> io::Result<()> {
    use std::io::{self, Write as _};
    use std::process::Command;
    let modules: Vec<PathBuf> = fs::read_dir(loaders)?
        .filter_map(|entry| entry.ok().map(|entry| entry.path()))
        .filter(|path| path.extension().is_some_and(|extension| extension == "dll"))
        .collect();
    if modules.is_empty() {
        return Ok(());
    }

    let output = Command::new(root.join("bin").join("gdk-pixbuf-query-loaders.exe"))
        .args(&modules)
        .output()?;
    if !output.status.success() {
        return Err(io::Error::other("gdk-pixbuf-query-loaders failed"));
    }
    let mut file = fs::File::create(cache)?;
    file.write_all(&output.stdout)
}
