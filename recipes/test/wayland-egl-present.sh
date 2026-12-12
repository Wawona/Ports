#!/bin/sh
# PORTS-008b: Wayland EGL window surface against isolated Wawona compositor-host.
set -eu
ROOT=$(CDPATH= cd -- "$(dirname "$0")/../.." && pwd)
BUILD="$ROOT/build/wayland-egl-present-probe"
SRC="$ROOT/scripts/wayland-egl-present-probe.c"
PROTO="$ROOT/scripts/protocols/xdg-shell.xml"
WAWONA=$(CDPATH= cd -- "$ROOT/../Wawona" && pwd)
HOST="${WAWONA_COMPOSITOR_HOST:-$WAWONA/target/aarch64-apple-darwin/debug/wawona-macos-compositor-host}"
STAGING="$ROOT/staging"
SCANNER="$STAGING/bin/wayland-scanner"
SDK=$(xcrun --sdk macosx --show-sdk-path)
CC=$(xcrun --sdk macosx --find clang)

ANGLE_INC=$(ls -d "$WAWONA/.deps/macosx/store/"*-angle-*/include 2>/dev/null | head -1)
ILAND_LIB=$(ls -d "$WAWONA/.deps/macosx/store/"*-iland-userland-*/lib 2>/dev/null | head -1)
[ -f "$ILAND_LIB/libEGL.dylib" ] || {
	echo "ports wayland-egl-present: iLand libEGL missing ($ILAND_LIB)" >&2
	exit 2
}
EGL_LIB="${EGL_LIB:-$WAWONA/.deps/macosx/bundle/Frameworks/libEGL.dylib}"
GLES_LIB="${GLES_LIB:-}"
if [ -z "$GLES_LIB" ] || [ ! -f "$GLES_LIB" ]; then
	for d in "$WAWONA/.deps/macosx/store/"*-angle-*/lib; do
		[ -f "$d/libGLESv2.dylib" ] || continue
		GLES_LIB="$d/libGLESv2.dylib"
		break
	done
fi

[ -x "$SCANNER" ] || {
	echo "ports wayland-egl-present: missing $SCANNER (build Ports wayland)" >&2
	exit 2
}
[ -f "$PROTO" ] || {
	echo "ports wayland-egl-present: missing $PROTO" >&2
	exit 2
}
[ -f "$EGL_LIB" ] || {
	echo "ports wayland-egl-present: set EGL_LIB (missing $EGL_LIB)" >&2
	exit 2
}
[ -f "$GLES_LIB" ] || {
	echo "ports wayland-egl-present: set GLES_LIB (ANGLE store libGLESv2)" >&2
	exit 2
}
[ -x "$HOST" ] || {
	echo "ports wayland-egl-present: build compositor-host first ($HOST)" >&2
	exit 2
}

ANGLE_LIB_DIR=$(dirname "$GLES_LIB")
mkdir -p "$BUILD"
"$SCANNER" client-header "$PROTO" "$BUILD/xdg-shell-client-protocol.h"
"$SCANNER" private-code "$PROTO" "$BUILD/xdg-shell-protocol.c"
"$CC" -isysroot "$SDK" -O2 -Wall -Wextra \
	-I"$BUILD" -I"$STAGING/include" -I"$ANGLE_INC" \
	-o "$BUILD/wayland-egl-present-probe" "$SRC" "$BUILD/xdg-shell-protocol.c" \
	-L"$STAGING/lib" -L"$ILAND_LIB" -L"$ANGLE_LIB_DIR" \
	-lwayland-client -lEGL -lGLESv2 \
	-Wl,-rpath,"$ILAND_LIB" -Wl,-rpath,"$STAGING/lib" -Wl,-rpath,"$ANGLE_LIB_DIR"
# ANGLE libEGL is the Cocoa window path. The probe must resolve iLand's.
if otool -L "$BUILD/wayland-egl-present-probe" | grep -q 'angle-.*/lib/libEGL.dylib'; then
	echo "ports wayland-egl-present: probe linked ANGLE libEGL" >&2
	exit 1
fi
if ! otool -L "$BUILD/wayland-egl-present-probe" | grep -q '@rpath/libEGL.dylib'; then
	echo "ports wayland-egl-present: probe did not link iLand libEGL" >&2
	exit 1
fi

RUNTIME="${WAWONA_EGL_RUNTIME:-/tmp/wawona-egl-probe-$$}"
mkdir -p "$RUNTIME"
chmod 700 "$RUNTIME"
rm -f "$RUNTIME/wayland-0" "$RUNTIME/wayland-0.lock"
HOST_LOG="$BUILD/compositor-host.log"
: >"$HOST_LOG"
BRIDGE_SOCK="/tmp/wawona-egl-bridge-$$"
BRIDGE_POOL="/tmp/wawona-egl-pool-$$"
rm -f "$BRIDGE_SOCK"

ANGLE_LIB_DIR=$(dirname "$GLES_LIB")
XKB_CAND="$WAWONA/.deps/macosx-candidate-xkb/lib"
XKB_STORE=$(ls -d "$WAWONA/.deps/macosx/store/"*libxkbcommon*/lib 2>/dev/null | head -1)
# iLand libEGL must precede ANGLE. ANGLE's libEGL.dylib is the Cocoa window path.
export DYLD_LIBRARY_PATH="${ILAND_LIB}:${STAGING}/lib:${XKB_CAND}:${XKB_STORE}:${ANGLE_LIB_DIR}:$(dirname "$EGL_LIB"):${DYLD_LIBRARY_PATH:-}"

export XDG_RUNTIME_DIR="$RUNTIME"
export WAYLAND_DISPLAY="${WAYLAND_DISPLAY:-wayland-0}"
export WAWONA_XKB_DATAROOT="${WAWONA_XKB_DATAROOT:-$WAWONA/.deps/macosx-candidate-xkb/share/X11/xkb}"
export WWN_BRIDGE_CONTROL="$BRIDGE_SOCK"
export WWN_BRIDGE_POOL="$BRIDGE_POOL"
export WWN_BRIDGE_PRESENT=1
"$HOST" >>"$HOST_LOG" 2>&1 &
HPID=$!
cleanup() {
	kill "$HPID" 2>/dev/null || true
	wait "$HPID" 2>/dev/null || true
}
trap cleanup EXIT INT TERM

SOCK="$RUNTIME/wayland-0"
TRIES=120
while [ "$TRIES" -gt 0 ]; do
	if [ -S "$SOCK" ]; then
		break
	fi
	if ! kill -0 "$HPID" 2>/dev/null; then
		echo "ports wayland-egl-present: compositor-host exited early:" >&2
		tail -30 "$HOST_LOG" >&2 || true
		exit 1
	fi
	TRIES=$((TRIES - 1))
	sleep 0.25
done
[ -S "$SOCK" ] || {
	echo "ports wayland-egl-present: socket missing $SOCK" >&2
	exit 1
}

"$BUILD/wayland-egl-present-probe"
if grep -q "Compositor started successfully" "$HOST_LOG" 2>/dev/null; then
	echo "ok compositor_host_start"
fi
if grep -qi "present" "$HOST_LOG" 2>/dev/null; then
	echo "ok compositor_present_trace"
fi
echo "wayland-egl-present: pass"