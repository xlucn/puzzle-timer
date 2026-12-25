#!/bin/sh
# Build Puzzle Timer.app and its DMG from a Meson install tree.
set -eu

if [ "$#" -ne 6 ]; then
    echo "usage: $0 LABEL SUFFIX INSTALL_PREFIX OUTPUT_DIR ARCH RUNTIME_PREFIX" >&2
    exit 2
fi

label=$1
suffix=$2
prefix=$3
outdir=$4
arch=$5
runtime_prefix=$6
version=$(sed -n 's/^version = "\([^"]*\)"/\1/p' Cargo.toml | head -n 1)
app_name="Puzzle Timer"
bundle="$outdir/$app_name.app"
contents="$bundle/Contents"
macos="$contents/MacOS"
frameworks="$contents/Frameworks"
resources="$contents/Resources"

rm -rf "$bundle"
mkdir -p "$macos" "$frameworks" "$resources/share/locale"

cp "$prefix/bin/puzzle-timer" "$macos/puzzle-timer"
chmod 755 "$macos/puzzle-timer"
# Dereference package-manager symlinks: otherwise links into the Cellar point
# at nonexistent paths inside the bundle and codesign rejects the result.
cp -R -L "$prefix/share/icons" "$resources/"
if [ -d "$prefix/share/puzzle-timer/locale" ]; then
    cp -R -L "$prefix/share/puzzle-timer/locale" "$resources/locale"
fi

# GTK/libadwaita data is relocatable; set the bundle paths from main.rs.
for directory in glib-2.0 libadwaita-1 icons; do
    if [ -d "$runtime_prefix/share/$directory" ]; then
        cp -R -L "$runtime_prefix/share/$directory" "$resources/share/"
    fi
done
# The Adwaita cursor theme is X11-only; macOS uses native cursors. It is
# 19 MB on arm64 and 32 MB on x86_64. Windows drops the same directory.
rm -rf "$resources/share/icons/Adwaita/cursors"
# Ship only the GTK stack's Chinese catalogs; package managers merge unrelated
# tools' .mo files (git, coreutils, iso-codes, ...) into the same directory.
gtk_locales="$runtime_prefix/share/locale/zh_CN/LC_MESSAGES"
if [ -d "$gtk_locales" ]; then
    mkdir -p "$resources/share/locale/zh_CN/LC_MESSAGES"
    for catalog in glib20 gtk40 gdk-pixbuf libadwaita fontconfig fontconfig-conf; do
        if [ -e "$gtk_locales/$catalog.mo" ]; then
            cp -L "$gtk_locales/$catalog.mo" \
                "$resources/share/locale/zh_CN/LC_MESSAGES/"
        fi
    done
fi
if [ -f "$runtime_prefix/share/gtk-4.0/emoji/zh.gresource" ]; then
    mkdir -p "$resources/share/gtk-4.0/emoji"
    cp "$runtime_prefix/share/gtk-4.0/emoji/zh.gresource" "$resources/share/gtk-4.0/emoji/"
fi

# GdkPixbuf loaders live in Frameworks beside the dylibs, so their @loader_path
# dependencies resolve to the bundled dylibs. Only the SVG loader is needed for
# the icon theme (the embedded window icon uses gdk-pixbuf's built-in PNG
# loader); other loaders, notably HEIF on MacPorts, pull in tens of megabytes
# of unused video/image codecs. The cache holds a placeholder path that the
# launcher rewrites to the installed .app at startup.
pixbuf_dir="$resources/lib/gdk-pixbuf-2.0/2.10.0"
source_loaders="$runtime_prefix/lib/gdk-pixbuf-2.0/2.10.0/loaders"
mkdir -p "$pixbuf_dir"
if [ -d "$source_loaders" ]; then
    for loader in "$source_loaders"/*.so; do
        [ -e "$loader" ] || continue
        case "$(basename "$loader")" in
            *pixbufloader*svg*.so|*pixbufloader*png*.so|*pixbufloader*jpeg*.so)
                cp "$loader" "$frameworks/"
                ;;
        esac
    done
fi

# App icon for the Dock and Finder.
iconset="$outdir/AppIcon.iconset"
rm -rf "$iconset"
mkdir -p "$iconset"
source_icon="data/icons/hicolor/256x256/apps/io.github.xlucn.PuzzleTimer.png"
for size in 16 32 128 256 512; do
    sips -z "$size" "$size" "$source_icon" \
        --out "$iconset/icon_${size}x${size}.png" >/dev/null
    double=$((size * 2))
    sips -z "$double" "$double" "$source_icon" \
        --out "$iconset/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$iconset" -o "$resources/AppIcon.icns"
rm -rf "$iconset"

cat > "$contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key><string>en</string>
  <key>CFBundleExecutable</key><string>puzzle-timer</string>
  <key>CFBundleIdentifier</key><string>io.github.xlucn.PuzzleTimer</string>
  <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
  <key>CFBundleName</key><string>$app_name</string>
  <key>CFBundleDisplayName</key><string>$app_name</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$version</string>
  <key>CFBundleVersion</key><string>$version</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
EOF

# Generate the loader cache before dylibbundler rewrites the loaders' absolute
# dependency paths, then rewrite the module paths to the bundle placeholder.
if [ -x "$runtime_prefix/bin/gdk-pixbuf-query-loaders" ] && \
        ls "$frameworks"/libpixbufloader*.so >/dev/null 2>&1; then
    raw_cache="$pixbuf_dir/loaders.cache.raw"
    "$runtime_prefix/bin/gdk-pixbuf-query-loaders" "$frameworks"/libpixbufloader*.so \
        > "$raw_cache"
    sed -E 's#"[^"]*/Frameworks/([^"/]+\.so)"#"@RESOURCES@/Frameworks/\1"#g' \
        "$raw_cache" > "$pixbuf_dir/loaders.cache"
    rm -f "$raw_cache"
fi

# Copy package-manager dylibs and rewrite their install names relative to the
# Frameworks directory. @loader_path/ is shorter than the Homebrew/MacPorts
# prefix, so install_name_tool never needs to grow MacPorts load commands,
# which lack header padding. Fix the executable's paths afterwards: it lives
# in Contents/MacOS and has header padding from build.rs.
#
# The trailing slash on -s matters; a missing library gets "quit" rather than
# an interactive prompt that hangs CI forever.
set -- -b -ns -of \
    -x "$macos/puzzle-timer" \
    -d "$frameworks" \
    -p "@loader_path/" \
    -s "$runtime_prefix/lib/" \
    -i /System/Library -i /usr/lib
for loader in "$frameworks"/*.so; do
    [ -e "$loader" ] || continue
    set -- "$@" -x "$loader"
done
printf 'quit\n' | dylibbundler "$@"

otool -L "$macos/puzzle-timer" | awk 'NR > 1 { print $1 }' |
    while read -r dep; do
        case "$dep" in
            @loader_path/*)
                install_name_tool -change "$dep" \
                    "@executable_path/../Frameworks/${dep#@loader_path/}" \
                    "$macos/puzzle-timer"
                ;;
        esac
    done

for loader in "$frameworks"/*.so; do
    [ -e "$loader" ] || continue
    install_name_tool -id "@loader_path/$(basename "$loader")" "$loader" \
        2>/dev/null || true
done

# Rpaths are no longer needed once every dependency points at @loader_path or
# @executable_path, and dylibbundler can turn two original rpaths into the
# same new one, which dyld rejects as a duplicate LC_RPATH.
remove_rpaths() {
    file=$1
    otool -l "$file" |
        awk '/cmd LC_RPATH/{found=1} found && /path /{print $2; found=0}' |
        sort | uniq -c |
        while read -r count path; do
            i=0
            while [ "$i" -lt "$count" ]; do
                if ! install_name_tool -delete_rpath "$path" "$file" 2>/dev/null; then
                    break
                fi
                i=$((i + 1))
            done
        done
}
for file in "$frameworks"/*.dylib "$frameworks"/*.so "$macos/puzzle-timer"; do
    [ -e "$file" ] || continue
    remove_rpaths "$file"
done

for file in "$frameworks"/*.dylib "$frameworks"/*.so "$macos/puzzle-timer"; do
    [ -e "$file" ] || continue
    links=$(otool -L "$file")
    if printf '%s\n' "$links" | grep -F "$runtime_prefix" >/dev/null; then
        echo "bundle still references the package manager in $file:" >&2
        printf '%s\n' "$links" >&2
        exit 1
    fi
    if printf '%s\n' "$links" | grep -F '@rpath/' >/dev/null; then
        echo "bundle still has an unresolved @rpath in $file:" >&2
        printf '%s\n' "$links" >&2
        exit 1
    fi
    if [ "$file" = "$macos/puzzle-timer" ]; then
        if printf '%s\n' "$links" | grep -F '@loader_path/' >/dev/null; then
            echo "executable still uses @loader_path in $file:" >&2
            printf '%s\n' "$links" >&2
            exit 1
        fi
        continue
    fi
    if printf '%s\n' "$links" | grep -F '@executable_path/' >/dev/null; then
        echo "bundled library still uses @executable_path in $file:" >&2
        printf '%s\n' "$links" >&2
        exit 1
    fi
    printf '%s\n' "$links" | awk 'NR > 1 { print $1 }' |
        while read -r dep; do
            case "$dep" in
                @loader_path/*)
                    name=${dep#@loader_path/}
                    if [ ! -e "$frameworks/$name" ]; then
                        echo "missing bundled dependency $name for $file:" >&2
                        printf '%s\n' "$links" >&2
                        exit 1
                    fi
                    ;;
            esac
        done
done

# Drop local symbol tables before signing. Homebrew and MacPorts ship
# unstripped dylibs; this saves several megabytes in the DMG.
for file in "$frameworks"/*.dylib "$frameworks"/*.so "$macos/puzzle-timer"; do
    [ -e "$file" ] || continue
    strip -x "$file"
done

for file in "$frameworks"/*.dylib "$frameworks"/*.so "$macos/puzzle-timer"; do
    [ -e "$file" ] || continue
    codesign --force --sign - "$file"
done
codesign --force --sign - "$bundle"
codesign --verify --strict "$bundle"
for file in "$frameworks"/*.dylib "$frameworks"/*.so "$macos/puzzle-timer"; do
    [ -e "$file" ] || continue
    codesign --verify --strict "$file"
done

dmg_root="$outdir/dmg-root"
rm -rf "$dmg_root"
mkdir -p "$dmg_root"
cp -R "$bundle" "$dmg_root/"
ln -s /Applications "$dmg_root/Applications"
dmg_name="puzzle-timer-$label$suffix-macos-$arch.dmg"
rm -f "$outdir/$dmg_name"
hdiutil create -volname "$app_name" -srcfolder "$dmg_root" -ov \
    -format UDZO "$outdir/$dmg_name"
rm -rf "$dmg_root"
