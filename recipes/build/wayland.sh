#!/bin/sh
# Wayland 1.24.0 (Darwin patch series) into Ports staging.
# Prerequisites: epoll-shim in staging (./scripts/ports build epoll-shim),
# libffi on PKG_CONFIG path (/tmp/wawona-prefix or PREFIX).
set -eu
ROOT=$(CDPATH= cd -- "$(dirname "$0")/../.." && pwd)
MANIFEST="$ROOT/manifests/sources.toml"
STAGING="$ROOT/staging"
BUILD="$ROOT/build/r7-wayland-1.24.0"
WORKDIR="$ROOT/cache/wayland-1.24.0-src"
TARBALL="$ROOT/cache/wayland-1.24.0.tar.xz"
URL="https://gitlab.freedesktop.org/wayland/wayland/-/releases/1.24.0/downloads/wayland-1.24.0.tar.xz"
SHA=82892487a01ad67b334eca83b54317a7c86a03a89cfadacfef5211f11a5d0536
PATCHDIR="$ROOT/patches/wayland"

field() {
	awk -v id="$1" -v key="$2" '
		/^\[\[project\]\]/ { if (cur == id && found) exit; cur=""; found=0 }
		$1 == "id" { v=$3; gsub(/"/, "", v); cur=v }
		cur == id && $1 == key {
			v=$0; sub(/^[^=]*= */, "", v); gsub(/^"|"$/, "", v); print v; found=1
		}
	' "$MANIFEST"
}

[ -d "$STAGING/lib" ] || { echo "ports: staging missing; build epoll-shim first" >&2; exit 2; }
[ -f "$PATCHDIR/0001-Darwin-portability-for-Wayland-1.24.0.patch" ] || {
	echo "ports: missing Darwin patch" >&2
	exit 2
}

if [ ! -f "$TARBALL" ]; then
	mkdir -p "$ROOT/cache"
	curl -fsSL -o "$TARBALL" "$URL"
fi
got=$(shasum -a 256 "$TARBALL" | awk '{print $1}')
[ "$got" = "$SHA" ] || { echo "ports: wayland tarball hash mismatch ($got)" >&2; exit 2; }

rm -rf "$WORKDIR"
mkdir -p "$WORKDIR"
tar -xJf "$TARBALL" -C "$WORKDIR" --strip-components=1
for p in "$PATCHDIR"/*.patch; do
	[ -f "$p" ] || continue
	patch -p1 -d "$WORKDIR" --forward -i "$p"
done
echo "wayland source tree: $(shasum -a 256 "$WORKDIR/meson.build" | awk '{print $1}')"

export PATH="/tmp/wawona-meson-venv/bin:/tmp/wawona-prefix/bin:${PATH:-}"
SDK=$(xcrun --sdk macosx --show-sdk-path)
CC=$(xcrun --sdk macosx --find clang)
PREFIX_PC="/tmp/wawona-prefix/lib/pkgconfig"
export PKG_CONFIG_LIBDIR="$STAGING/lib/pkgconfig:$PREFIX_PC"
export PKG_CONFIG_PATH=
if ! pkg-config --exists libffi; then
	echo "ports: libffi not on PKG_CONFIG_LIBDIR (need /tmp/wawona-prefix or PREFIX)" >&2
	exit 2
fi
FFI_CFLAGS=$(pkg-config --cflags libffi)
FFI_LIBS=$(pkg-config --libs-only-L libffi 2>/dev/null || true)
export CFLAGS="-isysroot $SDK $FFI_CFLAGS ${CFLAGS:-}"
export LDFLAGS="-isysroot $SDK -L$STAGING/lib -Wl,-rpath,$STAGING/lib $FFI_LIBS ${LDFLAGS:-}"

rm -rf "$BUILD"
FFI_INC=$(pkg-config --variable=includedir libffi)
[ -n "$FFI_INC" ] || { echo "ports: could not read libffi includedir from pkg-config" >&2; exit 2; }
meson setup "$BUILD" "$WORKDIR" \
  --prefix="$STAGING" \
  -Dtests=false \
  -Ddocumentation=false \
  -Ddtd_validation=false \
  -Dc_args="-I$FFI_INC"
ninja -C "$BUILD" -j"${JOBS:-4}"
ninja -C "$BUILD" install

echo "pkg-config wayland-client: $(pkg-config --modversion wayland-client)"
echo "pkg-config wayland-server: $(pkg-config --modversion wayland-server)"
for lib in "$STAGING/lib/libwayland-client.0.dylib" "$STAGING/lib/libwayland-server.0.dylib"; do
	[ -f "$lib" ] || { echo "ports: missing $lib" >&2; exit 2; }
	otool -L "$lib"
done
echo "wayland 1.24.0 installed to $STAGING"