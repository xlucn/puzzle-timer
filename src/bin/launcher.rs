//! The portable Windows bundle's entry point.
//!
//! Double-clicking `Puzzle Timer.exe` at the bundle root starts
//! `bin\puzzle-timer.exe` with the GTK environment set, without the console
//! window a `.cmd` or PowerShell script flashes. The one-file stub embeds the
//! same bundle and uses the same launch code after unpacking.

#![cfg_attr(windows, windows_subsystem = "windows")]

#[path = "windows/launch.rs"]
mod launch;

use std::process::ExitCode;

fn main() -> ExitCode {
    #[cfg(windows)]
    {
        let exe = match std::env::current_exe() {
            Ok(path) => path,
            Err(error) => launch::fail(&format!("could not locate the bundle: {error}")),
        };
        let root = match exe.parent() {
            Some(root) => root,
            None => launch::fail("the bundle has no folder"),
        };
        let args: Vec<_> = std::env::args_os().skip(1).collect();
        match launch::launch(root, &args) {
            Ok(()) => ExitCode::SUCCESS,
            Err(error) => launch::fail(&format!("could not start Puzzle Timer: {error}")),
        }
    }
    #[cfg(not(windows))]
    {
        eprintln!("The bundle launcher is Windows-only.");
        ExitCode::FAILURE
    }
}
