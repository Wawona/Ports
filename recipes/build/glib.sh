#!/bin/sh
# Reconstruct GLib 2.89.4 from the pinned tarball and the tracked Cocoa
# desktop-entry patch. Installs into staging/glib. Does not replace prefix
# and does not modify src/glib-2.89.4.
set -eu
ROOT=$(CDPATH= cd -- "$(dirname "$0")/../.." && pwd)
TARBALL="$ROOT/cache/glib-2.89.4.tar.xz"
PATCH="$ROOT/patches/glib/0001-Darwin-GDesktopAppInfo-beside-Cocoa.patch"
TREE="$ROOT/cache/src/glib-2.89.4-rebuild"
BUILD="$ROOT/build/glib-rebuild"
STAGING="$ROOT/staging/glib"
EXPECTED=1cdbb799f558832e6f14b8337b5fd599c6918ab144977b55e05e00a5e2e84a2c
URL=https://download.gnome.org/sources/glib/2.89/glib-2.89.4.tar.xz

mkdir -p "$ROOT/cache"
if [ ! -f "$TARBALL" ]; then
  curl -fsSL -o "$TARBALL" "$URL"
fi
got=$(shasum -a 256 "$TARBALL" | awk '{print $1}')
[ "$got" = "$EXPECTED" ] || { echo "ports: glib tarball mismatch ($got)" >&2; exit 2; }
[ -f "$PATCH" ] || { echo "ports: missing $PATCH" >&2; exit 2; }

rm -rf "$TREE"
mkdir -p "$ROOT/cache/src"
tar -xJf "$TARBALL" -C "$ROOT/cache/src"
mv "$ROOT/cache/src/glib-2.89.4" "$TREE"
patch -d "$TREE" -p1 < "$PATCH"

export PATH="/tmp/wawona-meson-venv/bin:/usr/bin:/bin:${PATH:-}"
unset DYLD_LIBRARY_PATH DYLD_FALLBACK_LIBRARY_PATH DYLD_INSERT_LIBRARIES || true
export PKG_CONFIG_LIBDIR="$ROOT/prefix/lib/pkgconfig:$ROOT/prefix/share/pkgconfig"
SDK=$(xcrun --sdk macosx --show-sdk-path)
CC=$(xcrun --find clang)
echo "sdk: $SDK"
echo "cc: $CC"

meson setup "$BUILD" "$TREE" --prefix="$STAGING" --buildtype=release \
  -Dintrospection=disabled -Dtests=false -Ddocumentation=false \
  -Dnls=disabled -Dman-pages=disabled
ninja -C "$BUILD" -j1
meson install -C "$BUILD"
test -f "$STAGING/include/gio-unix-2.0/gio/gdesktopappinfo.h"
test -x "$STAGING/libexec/gio-launch-desktop"
echo "glib staged: $STAGING"
