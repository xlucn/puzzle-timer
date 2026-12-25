//! macOS application-bundle setup.

use std::ffi::OsString;
use std::fs;
use std::path::{Path, PathBuf};

fn set_env(key: &str, value: impl AsRef<std::ffi::OsStr>) {
    // SAFETY: called once from main before GTK starts or any thread is spawned.
    unsafe { std::env::set_var(key, value) }
}

/// Point GTK at the resources and loadable image modules inside a `.app`
/// bundle. A plain binary outside a bundle leaves the environment untouched.
pub fn configure_bundle() {
    let Ok(exe) = std::env::current_exe() else {
        return;
    };
    let Some(contents) = exe.parent().and_then(Path::parent) else {
        return;
    };
    let resources = contents.join("Resources");
    if !resources.join("share").is_dir() {
        return;
    }

    set_env("GTK_DATA_PREFIX", &resources);
    set_env(
        "GSETTINGS_SCHEMA_DIR",
        resources.join("share").join("glib-2.0").join("schemas"),
    );
    set_env(
        "GDK_PIXBUF_MODULEDIR",
        resources
            .join("lib")
            .join("gdk-pixbuf-2.0")
            .join("2.10.0")
            .join("loaders"),
    );

    let data_dir = resources.join("share");
    let data_dirs: OsString = match std::env::var_os("XDG_DATA_DIRS") {
        Some(existing) if !existing.is_empty() => {
            let mut paths = vec![data_dir.clone()];
            paths.extend(std::env::split_paths(&existing));
            std::env::join_paths(paths).unwrap_or_else(|_| data_dir.clone().into_os_string())
        }
        _ => data_dir.into_os_string(),
    };
    set_env("XDG_DATA_DIRS", data_dirs);

    let template = resources
        .join("lib")
        .join("gdk-pixbuf-2.0")
        .join("2.10.0")
        .join("loaders.cache");
    if let Ok(text) = fs::read_to_string(&template) {
        let resources_text = resources.to_string_lossy();
        let text = text.replace("@RESOURCES@", resources_text.as_ref());
        if let Some(cache_dir) = cache_dir() {
            if fs::create_dir_all(&cache_dir).is_ok() {
                let cache = cache_dir.join("gdk-pixbuf-loaders.cache");
                if fs::write(&cache, text).is_ok() {
                    set_env("GDK_PIXBUF_MODULE_FILE", cache);
                }
            }
        }
    }
}

fn cache_dir() -> Option<PathBuf> {
    let home = std::env::var_os("HOME")?;
    Some(
        PathBuf::from(home)
            .join("Library")
            .join("Caches")
            .join("puzzle-timer"),
    )
}
