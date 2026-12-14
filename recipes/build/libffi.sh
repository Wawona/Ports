#!/bin/sh
# libffi 3.4.7 into Ports staging (authoritative closure for wayland/glib).
set -eu
ROOT=$(CDPATH= cd -- "$(dirname "$0")/../.." && pwd)
# shellcheck disable=SC1091
. "$ROOT/scripts/lib/build-context.sh"
PORTS_PREFIX=${PORTS_PREFIX:-$ROOT/prefixes/wayland-1.24.0}
ports_build_context "$ROOT"
STAGING=$PORTS_PREFIX
TARBALL="$ROOT/cache/libffi-3.4.7.tar.gz"
URL="https://github.com/libffi/libffi/releases/download/v3.4.7/libffi-3.4.7.tar.gz"
EXPECTED=138607dee268bdecf374adf9144c00e839e38541f75f24a1fcf18b78fda48b2d
VERSION=3.4.7
SRC="$PORTS_SRC_WORK/libffi-${VERSION}"

mkdir -p "$ROOT/cache"
if [ ! -f "$TARBALL" ]; then
	curl -fsSL -o "$TARBALL" "$URL"
fi
got=$(shasum -a 256 "$TARBALL" | awk '{print $1}')
[ "$got" = "$EXPECTED" ] || {
	echo "ports: libffi tarball mismatch: $got" >&2
	exit 2
}
echo "libffi pin: $VERSION $EXPECTED"

rm -rf "$SRC"
mkdir -p "$PORTS_SRC_WORK"
tar -xzf "$TARBALL" -C "$PORTS_SRC_WORK"
[ -d "$SRC" ] || mv "$PORTS_SRC_WORK/libffi-${VERSION}" "$SRC"
[ -f "$SRC/configure" ] || {
	echo "ports: missing $SRC/configure" >&2
	exit 2
}

SDK=$PORTS_SDK
export CC=$PORTS_CC

(
	cd "$SRC"
	make distclean 2>/dev/null || true
	./configure \
		--host=aarch64-apple-darwin \
		--build=aarch64-apple-darwin \
		--prefix="$STAGING" \
		--disable-static \
		--enable-shared
	make -j"$PORTS_JOBS"
	make -j"$PORTS_JOBS" install
)

ports_relocate_prefix "$STAGING"
export PKG_CONFIG_LIBDIR="$STAGING/lib/pkgconfig"
pc="$STAGING/lib/pkgconfig/libffi.pc"
[ -f "$pc" ] || { echo "ports: missing $pc" >&2; exit 2; }
# Some pkg-config builds omit expanded Cflags; wayland Meson needs the include.
awk -v ver="$VERSION" '
	/^Version:/ { print "Version: " ver; next }
	/^Cflags:/ { print "Cflags: -I${prefix}/include"; next }
	{ print }
' "$pc" >"$pc.new"
mv "$pc.new" "$pc"
ports_relativize_pc "$STAGING"

echo "pkg-config libffi: $(pkg-config --modversion libffi)"
echo "pkg-config includedir: $(pkg-config --variable=includedir libffi)"
dylib=$(ls "$STAGING/lib/libffi."*.dylib 2>/dev/null | head -1)
[ -n "$dylib" ] || dylib="$STAGING/lib/libffi.dylib"
[ -f "$dylib" ] || { echo "ports: libffi dylib missing" >&2; exit 2; }
otool -L "$dylib"
echo "libffi ${VERSION} installed to ${STAGING}"