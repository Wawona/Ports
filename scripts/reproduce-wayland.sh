#!/bin/sh
# Rebuild the Darwin Wayland 1.23.1 checkout into WAWONA_PREFIX.
# Host tools and the prefix are inputs. This script does not download them.
set -eu
ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
PREFIX=${WAWONA_PREFIX:-/tmp/wawona-prefix}
BUILD=${WAWONA_BUILD:-/tmp/wayland-build-r2}
JOBS=${JOBS:-4}
SDK=$(xcrun --sdk macosx --show-sdk-path)
export PATH="$PREFIX/bin:$PATH"
export PKG_CONFIG_PATH="$PREFIX/lib/pkgconfig${PKG_CONFIG_PATH:+:$PKG_CONFIG_PATH}"
export CFLAGS="-I$PREFIX/include -isysroot $SDK ${CFLAGS:-}"
export LDFLAGS="-L$PREFIX/lib -Wl,-rpath,$PREFIX/lib ${LDFLAGS:-}"
meson setup "$BUILD" "$ROOT/src/wayland" --prefix="$PREFIX" -Dtests=false -Ddocumentation=false
ninja -C "$BUILD" -j"$JOBS"
echo "built $BUILD (not installed). Set INSTALL=1 to install."
if [ "${INSTALL:-0}" = 1 ]; then
	ninja -C "$BUILD" install
fi
