#!/bin/sh
# libffi 3.4.7 into Ports staging (authoritative closure for wayland/glib).
set -eu
ROOT=$(CDPATH= cd -- "$(dirname "$0")/../.." && pwd)
STAGING="$ROOT/staging"
TARBALL="$ROOT/cache/libffi-3.4.7.tar.gz"
URL="https://github.com/libffi/libffi/releases/download/v3.4.7/libffi-3.4.7.tar.gz"
EXPECTED=138607dee268bdecf374adf9144c00e839e38541f75f24a1fcf18b78fda48b2d
VERSION=3.4.7
SRC="$ROOT/cache/src/libffi-${VERSION}"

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
mkdir -p "$ROOT/cache/src"
tar -xzf "$TARBALL" -C "$ROOT/cache/src"
[ -d "$SRC" ] || mv "$ROOT/cache/src/libffi-${VERSION}" "$SRC"
[ -f "$SRC/configure" ] || {
	echo "ports: missing $SRC/configure" >&2
	exit 2
}

SDK=$(xcrun --sdk macosx --show-sdk-path)
export CC=$(xcrun --sdk macosx --find clang)
export CFLAGS="-isysroot $SDK -arch arm64 ${CFLAGS:-}"
export LDFLAGS="-isysroot $SDK -arch arm64 ${LDFLAGS:-}"

(
	cd "$SRC"
	make distclean 2>/dev/null || true
	./configure \
		--host=aarch64-apple-darwin \
		--build=aarch64-apple-darwin \
		--prefix="$STAGING" \
		--disable-static \
		--enable-shared
	make -j"${JOBS:-2}"
	make install
)

export PKG_CONFIG_LIBDIR="$STAGING/lib/pkgconfig"
export PATH="/tmp/wawona-meson-venv/bin:/tmp/wawona-prefix/bin:${PATH:-}"
pc="$STAGING/lib/pkgconfig/libffi.pc"
[ -f "$pc" ] || { echo "ports: missing $pc" >&2; exit 2; }
# Some pkg-config builds omit expanded Cflags; wayland Meson needs the include.
awk -v ver="$VERSION" -v incl="$STAGING/include" '
	/^Version:/ { print "Version: " ver; next }
	/^Cflags:/ { print "Cflags: -I" incl; next }
	{ print }
' "$pc" >"$pc.new"
mv "$pc.new" "$pc"

echo "pkg-config libffi: $(pkg-config --modversion libffi)"
echo "pkg-config includedir: $(pkg-config --variable=includedir libffi)"
dylib=$(ls "$STAGING/lib/libffi."*.dylib 2>/dev/null | head -1)
[ -n "$dylib" ] || dylib="$STAGING/lib/libffi.dylib"
[ -f "$dylib" ] || { echo "ports: libffi dylib missing" >&2; exit 2; }
otool -L "$dylib"
echo "libffi ${VERSION} installed to ${STAGING}"