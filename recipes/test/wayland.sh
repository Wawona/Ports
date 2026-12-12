#!/bin/sh
# Runtime conformance against the patched Wayland dylibs in staging.
set -eu
ROOT=$(CDPATH= cd -- "$(dirname "$0")/../.." && pwd)
STAGING="$ROOT/staging"
BUILD="$ROOT/build/r7-wayland-conformance"
SRC="$ROOT/scripts/wayland-conformance.c"
SDK=$(xcrun --sdk macosx --show-sdk-path)
CC=$(xcrun --sdk macosx --find clang)

[ -f "$STAGING/lib/libwayland-client.0.dylib" ] || {
	echo "ports: build wayland before test" >&2
	exit 2
}

PREFIX_PC="/tmp/wawona-prefix/lib/pkgconfig"
export PATH="/tmp/wawona-prefix/bin:${PATH:-}"
export PKG_CONFIG_LIBDIR="$STAGING/lib/pkgconfig:$PREFIX_PC"
export PKG_CONFIG_PATH=
mkdir -p "$BUILD"
CFLAGS=$(pkg-config --cflags wayland-client wayland-server)
LIBS=$(pkg-config --libs wayland-client wayland-server)

"$CC" -isysroot "$SDK" -O2 -Wall -Wextra $CFLAGS \
  -o "$BUILD/wayland-conformance" "$SRC" $LIBS \
  -Wl,-rpath,"$STAGING/lib"

DYLD_LIBRARY_PATH="$STAGING/lib" "$BUILD/wayland-conformance"
echo "wayland conformance: pass"