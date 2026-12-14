#!/bin/sh
# GTK against a Ports prefix. Same context as Wayland. Does not copy relocation code.
# Cocoa stays enabled. This recipe is not a graphical acceptance test.
set -eu
ROOT=$(CDPATH= cd -- "$(dirname "$0")/../.." && pwd)
# shellcheck disable=SC1091
. "$ROOT/scripts/lib/build-context.sh"
PORTS_PREFIX=${PORTS_PREFIX:?set PORTS_PREFIX to the relocated Wayland prefix}
PORTS_BUILD=${PORTS_BUILD:-$ROOT/build/gtk}
PORTS_SRC_WORK=${PORTS_SRC_WORK:-$ROOT/cache/src/gtk}
ports_build_context "$ROOT"
for pc in wayland-client glib-2.0 cairo pango; do
	pkg-config --exists "$pc" || { echo "ports: $PORTS_PREFIX missing $pc" >&2; exit 2; }
done
[ -d "$PORTS_SRC_WORK/.git" ] || { echo "ports: fetch gtk first (scripts/ports fetch gtk)" >&2; exit 2; }
command -v meson >/dev/null || { echo "ports: meson not on PATH; set PORTS_HOST_TOOLS" >&2; exit 2; }
meson setup "$PORTS_BUILD" "$PORTS_SRC_WORK" \
	--prefix="$PORTS_PREFIX" \
	-Dwayland-backend=true \
	-Dmacos-backend=true \
	-Dx11-backend=false \
	-Dintrospection=disabled \
	-Dbuild-tests=false \
	-Dbuild-demos=false \
	-Dbuild-examples=false
ninja -C "$PORTS_BUILD" -j"$PORTS_JOBS"
ninja -C "$PORTS_BUILD" install
ports_relocate_prefix "$PORTS_PREFIX"
ports_relativize_pc "$PORTS_PREFIX"
echo "gtk installed to $PORTS_PREFIX"
