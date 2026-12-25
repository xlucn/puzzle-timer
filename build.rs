//! Compiles gettext catalogs for the app, and on Windows writes the executable
//! icon resource the linker embeds.
//!
//! `msgfmt` (gettext) must be on `PATH` — Arch: `gettext`. Generated files are
//! written into `OUT_DIR`, so the source tree carries no generated files.

use std::path::{Path, PathBuf};
use std::process::Command;

/// The text domain, which is also the name of each `.mo`.
const DOMAIN: &str = "puzzle-timer";

fn main() {
    let out_dir = PathBuf::from(std::env::var("OUT_DIR").expect("OUT_DIR is set by Cargo"));
    compile_catalogs(&out_dir);
    embed_windows_icon(&out_dir);
    link_macos_install_names();
}

/// The macOS app bundle rewrites every dependency to the longer
/// `@executable_path/../Frameworks/...` form; reserve enough header space so
/// `install_name_tool` can edit the executable after linking.
fn link_macos_install_names() {
    if std::env::var("CARGO_CFG_TARGET_OS").as_deref() == Ok("macos") {
        println!("cargo:rustc-link-arg=-Wl,-headerpad_max_install_names");
    }
}

/// Compiles every `po/<language>.po` into `OUT_DIR/locale`, the directory
/// `platform::i18n` reads when the app was not installed by Meson.
fn compile_catalogs(out_dir: &Path) {
    println!("cargo:rerun-if-changed=po/LINGUAS");
    let locale_root = out_dir.join("locale");
    // Drop catalogs for languages that were removed from po/LINGUAS; Cargo
    // reuses OUT_DIR between builds, and a stale .mo would still be shipped
    // or picked up by a local `cargo run`.
    match std::fs::remove_dir_all(&locale_root) {
        Ok(()) => {}
        Err(error) if error.kind() == std::io::ErrorKind::NotFound => {}
        Err(error) => panic!("could not clear {}: {error}", locale_root.display()),
    }
    for language in languages() {
        let source = format!("po/{language}.po");
        println!("cargo:rerun-if-changed={source}");

        let directory = locale_root.join(&language).join("LC_MESSAGES");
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

/// The multi-size icon `packaging/windows/puzzle-timer.ico`; the executable's
/// icon resource is built from it, so it is the only Windows icon to edit. It
/// was rendered once from the scalable SVG at 16–256 px and committed, so the
/// build does not need `rsvg-convert` or an image crate.
const WINDOWS_ICON: &str = "packaging/windows/puzzle-timer.ico";

/// Embeds the icon in every Windows binary.
///
/// The Win32 shell and GTK's window class both read the executable's icon
/// resource, and a Rust binary carries none unless the linker is handed one.
/// The `.res` container is written here rather than committed, so the `.ico`
/// cannot go stale. The GNU linker cannot read a `.res`, and only the MSVC
/// toolchain is supported (the Windows CI build), so the step is skipped
/// elsewhere and Linux builds are untouched.
fn embed_windows_icon(out_dir: &Path) {
    println!("cargo:rerun-if-changed={WINDOWS_ICON}");
    if std::env::var("CARGO_CFG_TARGET_OS").as_deref() != Ok("windows")
        || std::env::var("CARGO_CFG_TARGET_ENV").as_deref() != Ok("msvc")
    {
        return;
    }

    let icon =
        std::fs::read(WINDOWS_ICON).expect("could not read packaging/windows/puzzle-timer.ico");
    let resource = out_dir.join("puzzle-timer.res");
    std::fs::write(&resource, windows_resource(&icon)).expect("could not write the icon resource");
    // Every binary gets it: the app's window icon and the bundle launcher's
    // Explorer icon both come from the module's resources.
    println!("cargo:rustc-link-arg-bins={}", resource.display());
}

/// The resource kinds (Win32 `RT_*` ids) the icon needs.
const RT_ICON: u16 = 3;
const RT_GROUP_ICON: u16 = 14;

/// The language written into every resource block. The icon has no strings, so
/// any valid language does; this is the id `rc.exe` and `llvm-rc` default to.
const LANGUAGE_EN_US: u16 = 0x0409;

/// `MOVEABLE | DISCARDABLE` for icon data and `MOVEABLE | PURE | DISCARDABLE`
/// for the group directory, the flags a resource compiler writes.
const ICON_FLAGS: u16 = 0x1010;
const GROUP_FLAGS: u16 = 0x1030;

/// One image of an `.ico` file.
struct IconImage<'a> {
    width: u8,
    height: u8,
    colours: u8,
    planes: u16,
    bit_count: u16,
    data: &'a [u8],
}

/// Builds a Win32 `.res` file holding the icon's `RT_ICON` images and the
/// `RT_GROUP_ICON` directory that names them, the format `link.exe` embeds.
fn windows_resource(icon: &[u8]) -> Vec<u8> {
    let images = ico_images(icon);
    assert!(!images.is_empty(), "the icon has no images");

    let mut resource = Vec::new();
    // The file opens with an empty resource header.
    push_header(&mut resource, 0, 0xFFFF, 0xFFFF, 0, 0);
    for (index, image) in images.iter().enumerate() {
        let id = u16::try_from(index + 1).expect("an icon has at most 65535 images");
        push_header(
            &mut resource,
            u32::try_from(image.data.len()).expect("an icon image is smaller than 4 GiB"),
            ordinal(RT_ICON),
            ordinal(id),
            ICON_FLAGS,
            LANGUAGE_EN_US,
        );
        resource.extend_from_slice(image.data);
        pad_to_word(&mut resource);
    }

    let mut group = Vec::new();
    group.extend_from_slice(&0u16.to_le_bytes()); // reserved
    group.extend_from_slice(&1u16.to_le_bytes()); // type: icon
    group.extend_from_slice(&u16::try_from(images.len()).unwrap().to_le_bytes());
    for (index, image) in images.iter().enumerate() {
        group.push(image.width);
        group.push(image.height);
        group.push(image.colours);
        group.push(0); // reserved
        group.extend_from_slice(&image.planes.to_le_bytes());
        group.extend_from_slice(&image.bit_count.to_le_bytes());
        group.extend_from_slice(&u32::try_from(image.data.len()).unwrap().to_le_bytes());
        group.extend_from_slice(&u16::try_from(index + 1).unwrap().to_le_bytes());
    }
    push_header(
        &mut resource,
        u32::try_from(group.len()).unwrap(),
        ordinal(RT_GROUP_ICON),
        ordinal(1),
        GROUP_FLAGS,
        LANGUAGE_EN_US,
    );
    resource.extend_from_slice(&group);
    pad_to_word(&mut resource);
    resource
}

/// Writes one 32-byte resource header. `kind` and `name` are either an ordinal
/// from [`ordinal`] or a string offset, as in the `.res` format.
fn push_header(out: &mut Vec<u8>, size: u32, kind: u32, name: u32, flags: u16, language: u16) {
    out.extend_from_slice(&size.to_le_bytes());
    out.extend_from_slice(&32u32.to_le_bytes()); // header size
    out.extend_from_slice(&kind.to_le_bytes());
    out.extend_from_slice(&name.to_le_bytes());
    out.extend_from_slice(&0u32.to_le_bytes()); // data version
    out.extend_from_slice(&flags.to_le_bytes());
    out.extend_from_slice(&language.to_le_bytes());
    out.extend_from_slice(&0u32.to_le_bytes()); // version
    out.extend_from_slice(&0u32.to_le_bytes()); // characteristics
}

/// The `.res` ordinal encoding for a resource kind or name.
fn ordinal(id: u16) -> u32 {
    0xFFFF | (u32::from(id) << 16)
}

/// Each resource block starts on a 4-byte boundary.
fn pad_to_word(out: &mut Vec<u8>) {
    while out.len() % 4 != 0 {
        out.push(0);
    }
}

/// Reads the directory of an `.ico` file; the image bytes are borrowed as-is,
/// which keeps PNG-compressed entries compressed.
fn ico_images(icon: &[u8]) -> Vec<IconImage<'_>> {
    assert!(icon.len() >= 6, "the icon has no header");
    assert_eq!(&icon[0..4], [0, 0, 1, 0], "the icon is not an ICO file");
    let count = usize::from(u16_at(icon, 4));
    assert!(
        icon.len() >= 6 + count * 16,
        "the icon directory is truncated"
    );
    (0..count)
        .map(|index| {
            let entry = &icon[6 + index * 16..6 + (index + 1) * 16];
            let size =
                usize::try_from(u32_at(entry, 8)).expect("an icon image is smaller than 4 GiB");
            let offset = usize::try_from(u32_at(entry, 12)).expect("the icon fits in memory");
            IconImage {
                width: entry[0],
                height: entry[1],
                colours: entry[2],
                planes: u16_at(entry, 4),
                bit_count: u16_at(entry, 6),
                data: &icon[offset..offset + size],
            }
        })
        .collect()
}

fn u16_at(bytes: &[u8], offset: usize) -> u16 {
    u16::from_le_bytes([bytes[offset], bytes[offset + 1]])
}

fn u32_at(bytes: &[u8], offset: usize) -> u32 {
    u32::from_le_bytes([
        bytes[offset],
        bytes[offset + 1],
        bytes[offset + 2],
        bytes[offset + 3],
    ])
}
