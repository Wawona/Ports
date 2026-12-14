#!/bin/sh
# Qt Base into the same prefix context as Wayland.
# Frameworks keep @rpath/Name.framework/... identities via ports_macho_id.
# Not a completed Qt Wayland or Qt Quick acceptance run.
set -eu
ROOT=$(CDPATH= cd -- "$(dirname "$0")/../.." && pwd)
# shellcheck disable=SC1091
. "$ROOT/scripts/lib/build-context.sh"
PORTS_PREFIX=${PORTS_PREFIX:?set PORTS_PREFIX to the relocated Wayland prefix}
PORTS_BUILD=${PORTS_BUILD:-$ROOT/build/qtbase}
PORTS_SRC_WORK=${PORTS_SRC_WORK:-$ROOT/cache/src/qtbase}
ports_build_context "$ROOT"
[ -d "$PORTS_SRC_WORK/.git" ] || { echo "ports: fetch qtbase first" >&2; exit 2; }
command -v cmake >/dev/null || { echo "ports: cmake not on PATH; set PORTS_HOST_TOOLS" >&2; exit 2; }
cmake -G Ninja -S "$PORTS_SRC_WORK" -B "$PORTS_BUILD" \
	-DCMAKE_BUILD_TYPE=Release \
	-DCMAKE_INSTALL_PREFIX="$PORTS_PREFIX" \
	-DCMAKE_OSX_DEPLOYMENT_TARGET="$PORTS_MACOSX_DEPLOYMENT_TARGET" \
	-DCMAKE_OSX_SYSROOT="$PORTS_SDK" \
	-DCMAKE_MACOSX_RPATH=ON \
	-DCMAKE_INSTALL_NAME_DIR="@rpath" \
	-DQT_FEATURE_xcb=OFF \
	-DBUILD_SHARED_LIBS=ON
cmake --build "$PORTS_BUILD" --parallel "$PORTS_JOBS"
cmake --install "$PORTS_BUILD"
ports_relocate_prefix "$PORTS_PREFIX"
ports_relativize_pc "$PORTS_PREFIX"
echo "qtbase installed to $PORTS_PREFIX"
