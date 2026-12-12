#!/bin/sh
# EGL capability probe against a candidate libEGL (default: Wawona ANGLE lab dylib).
set -eu
ROOT=$(CDPATH= cd -- "$(dirname "$0")/../.." && pwd)
BUILD="$ROOT/build/egl-capability-probe"
SRC="$ROOT/scripts/egl-capability-probe.c"
SDK=$(xcrun --sdk macosx --show-sdk-path)
CC=$(xcrun --sdk macosx --find clang)
WAWONA_ROOT=$(CDPATH= cd -- "$ROOT/../Wawona" && pwd)
DEFAULT_EGL="$WAWONA_ROOT/.deps/macosx/bundle/Frameworks/libEGL.dylib"
if [ ! -f "$DEFAULT_EGL" ]; then
	DEFAULT_EGL="$WAWONA_ROOT/.angle-test/libEGL.dylib"
fi
EGL_LIB=${EGL_LIB:-$DEFAULT_EGL}
GLES_LIB=${GLES_LIB:-${EGL_LIB%/*}/libGLESv2.dylib}

[ -f "$EGL_LIB" ] || {
	echo "ports: set EGL_LIB to a libEGL.dylib (missing $DEFAULT_EGL)" >&2
	exit 2
}

mkdir -p "$BUILD"
"$CC" -isysroot "$SDK" -O2 -Wall -Wextra -o "$BUILD/egl-capability-probe" "$SRC"

EGL_DIR=$(dirname "$EGL_LIB")
PORTS_STAGING=$(CDPATH= cd -- "$ROOT/../Ports/staging" && pwd)
export DYLD_LIBRARY_PATH="${PORTS_STAGING}/lib:$EGL_DIR:${DYLD_LIBRARY_PATH:-}"
"$BUILD/egl-capability-probe" "$EGL_LIB"
echo "egl-angle probe: pass"