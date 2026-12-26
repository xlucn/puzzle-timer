#!/bin/sh
# Build a Debian package from a Meson install tree.
# Run inside Debian with dpkg-dev installed.
set -eu

if [ "$#" -ne 4 ]; then
    echo "usage: $0 LABEL SUFFIX INSTALL_PREFIX OUTPUT_DIR" >&2
    exit 2
fi

label=$1
suffix=$2
prefix=$3
outdir=$4
arch=$(dpkg --print-architecture)
case "$arch" in
    amd64) arch_tag=x86_64 ;;
    arm64) arch_tag=aarch64 ;;
    *) arch_tag=$arch ;;
esac
package_version="${label}${suffix}"
filename="puzzle-timer-$label$suffix-linux-$arch_tag.deb"
work="$outdir/deb-work"
root="$work/root"

rm -rf "$work"
mkdir -p "$root/DEBIAN" "$work/debian"
cp -a "$prefix/usr" "$root/"

cat > "$work/debian/control" <<EOF
Source: puzzle-timer
Section: graphics
Priority: optional
Maintainer: Lu Xu <oliver_lew@outlook.com>
Standards-Version: 4.7.0
Homepage: https://github.com/xlucn/puzzle-timer

Package: puzzle-timer
Architecture: $arch
Depends: \${shlibs:Depends}
Description: native GTK4/libadwaita speedcubing timer
EOF

depends=$(cd "$work" && dpkg-shlibdeps -O "$root/usr/bin/puzzle-timer" |
    sed -n 's/^shlibs:Depends=//p')
if [ -z "$depends" ]; then
    echo "dpkg-shlibdeps produced no dependencies" >&2
    exit 1
fi

cat > "$root/DEBIAN/control" <<EOF
Package: puzzle-timer
Version: $package_version
Architecture: $arch
Maintainer: Lu Xu <oliver_lew@outlook.com>
Installed-Size: $(du -sk "$root" | cut -f1)
Depends: $depends
Recommends: adwaita-icon-theme
Section: graphics
Priority: optional
Homepage: https://github.com/xlucn/puzzle-timer
Description: native GTK4/libadwaita speedcubing timer
 A speedcubing timer with WCA scrambles for 206 puzzle types, sessions,
 statistics and csTimer-compatible import and export.
EOF

(cd "$root" && find usr -type f -exec md5sum {} + | sort > DEBIAN/md5sums)
dpkg-deb --build --root-owner-group "$root" "$outdir/$filename"
rm -rf "$work"
echo "$outdir/$filename"
