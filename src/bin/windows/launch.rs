//! Starting the app from a copied GTK runtime.
//!
//! Both Windows entry points use this: the bundle's `Puzzle Timer.exe` shim
//! and the one-file stub after it has unpacked itself. The GTK folder cannot
//! be found on its own, so the launcher points the process at `bin` and at the
//! data directories that sit next to it.

#[cfg(windows)]
use std::ffi::OsString;
#[cfg(windows)]
use std::io;
#[cfg(windows)]
use std::path::Path;

/// Starts `bin\puzzle-timer.exe` under `root` with the bundle's environment,
/// passing `args` through. The child owns its window; the launcher exits
/// immediately so no console or parent process lingers.
#[cfg(windows)]
pub fn launch(root: &Path, args: &[OsString]) -> io::Result<()> {
    use std::os::windows::process::CommandExt as _;
    use std::process::{Command, Stdio};

    /// Keep the desktop quiet: this is a GUI app started by a double-click.
    const CREATE_NO_WINDOW: u32 = 0x0800_0000;

    let bin = root.join("bin");
    let mut path = bin.as_os_str().to_os_string();
    path.push(";");
    path.push(std::env::var_os("PATH").unwrap_or_default());

    let mut command = Command::new(bin.join("puzzle-timer.exe"));
    command.args(args);
    command.current_dir(root);
    command.env("PATH", path);
    command.env("GTK_DATA_PREFIX", root);
    command.env("GTK_EXE_PREFIX", root);
    command.env(
        "GSETTINGS_SCHEMA_DIR",
        root.join("share").join("glib-2.0").join("schemas"),
    );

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

/// Reports a start failure where a double-click can see it, instead of on a
/// console the process does not own.
#[cfg(windows)]
pub fn fail(message: &str) -> ! {
    use std::os::windows::ffi::OsStrExt as _;

    #[link(name = "user32")]
    unsafe extern "system" {
        fn MessageBoxW(
            window: *mut core::ffi::c_void,
            text: *const u16,
            caption: *const u16,
            kind: u32,
        ) -> i32;
    }

    const MB_ICONERROR: u32 = 0x0000_0010;
    let text: Vec<u16> = std::ffi::OsStr::new(message)
        .encode_wide()
        .chain(Some(0))
        .collect();
    let caption: Vec<u16> = "Puzzle Timer".encode_utf16().chain(Some(0)).collect();
    // SAFETY: both strings are NUL-terminated and outlive the call.
    unsafe {
        MessageBoxW(
            std::ptr::null_mut(),
            text.as_ptr(),
            caption.as_ptr(),
            MB_ICONERROR,
        );
    }
    std::process::exit(1);
}
