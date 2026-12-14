#!/bin/sh
# Wayland 1.24.0 (Darwin patch series) into Ports staging.
# Prerequisites: epoll-shim in staging (./scripts/ports build epoll-shim),
# libffi on PKG_CONFIG path (/tmp/wawona-prefix or PREFIX).
set -eu
ROOT=$(CDPATH= cd -- "$(dirname "$0")/../.." && pwd)
MANIFEST="$ROOT/manifests/sources.toml"
# shellcheck disable=SC1091
. "$ROOT/scripts/lib/build-context.sh"
PORTS_PREFIX=${PORTS_PREFIX:-$ROOT/prefixes/wayland-1.24.0}
PORTS_BUILD=${PORTS_BUILD:-$ROOT/build/wayland-1.24.0}
PORTS_SRC_WORK=${PORTS_SRC_WORK:-$ROOT/cache/work/wayland-1.24.0}
ports_build_context "$ROOT"
STAGING=$PORTS_PREFIX
BUILD=$PORTS_BUILD
WORKDIR=$PORTS_SRC_WORK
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

[ -f "$STAGING/lib/pkgconfig/epoll-shim.pc" ] || { echo "ports: build epoll-shim into $STAGING first" >&2; exit 2; }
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
ports_apply_series "$PATCHDIR" "$WORKDIR"
echo "wayland source tree: $(shasum -a 256 "$WORKDIR/meson.build" | awk '{print $1}')"

command -v meson >/dev/null || { echo "ports: meson not on PATH; set PORTS_HOST_TOOLS" >&2; exit 2; }
SDK=$PORTS_SDK
CC=$PORTS_CC
if ! pkg-config --exists libffi; then
	echo "ports: build libffi into $STAGING first" >&2
	exit 2
fi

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
ports_relocate_prefix "$STAGING"
ports_relativize_pc "$STAGING"

echo "pkg-config wayland-client: $(pkg-config --modversion wayland-client)"
echo "pkg-config wayland-server: $(pkg-config --modversion wayland-server)"
for lib in "$STAGING/lib/libwayland-client.0.dylib" "$STAGING/lib/libwayland-server.0.dylib"; do
	[ -f "$lib" ] || { echo "ports: missing $lib" >&2; exit 2; }
	otool -L "$lib"
done
echo "wayland 1.24.0 installed to $STAGING"