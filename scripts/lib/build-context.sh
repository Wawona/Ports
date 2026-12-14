#!/bin/sh
# Shared Darwin build context for Ports recipes.
# Recipes source this file. They do not invent a second prefix policy.
set -eu

ports_build_context() {
	ports_root=$(CDPATH= cd -- "$1" && pwd)
	PORTS_ROOT=$ports_root
	PORTS_ARCH=${PORTS_ARCH:-arm64}
	PORTS_PROFILE=${PORTS_PROFILE:-release}
	PORTS_JOBS=${PORTS_JOBS:-${JOBS:-2}}
	case "$PORTS_JOBS" in
	''|*[!0-9]*) echo "ports: PORTS_JOBS must be an integer" >&2; return 2 ;;
	esac
	PORTS_MACOSX_DEPLOYMENT_TARGET=${PORTS_MACOSX_DEPLOYMENT_TARGET:-26.0}
	PORTS_SDK=${PORTS_SDK:-$(xcrun --sdk macosx --show-sdk-path)}
	PORTS_CC=${PORTS_CC:-$(xcrun --sdk macosx --find clang)}
	PORTS_PREFIX=${PORTS_PREFIX:-$ports_root/prefixes/active}
	mkdir -p "$(dirname "$PORTS_PREFIX")"
	PORTS_PREFIX=$(CDPATH= cd -- "$(dirname "$PORTS_PREFIX")" && pwd)/$(basename "$PORTS_PREFIX")
	case "$PORTS_PREFIX" in
	"$ports_root/staging"|"$ports_root/staging"/*)
		if [ "${PORTS_ALLOW_STAGING:-}" != 1 ]; then
			echo "ports: refusing prefix inside $ports_root/staging (set PORTS_ALLOW_STAGING=1 to override)" >&2
			return 2
		fi
		;;
	esac
	PORTS_BUILD=${PORTS_BUILD:-$ports_root/build/context-$(basename "$PORTS_PREFIX")}
	PORTS_CACHE=${PORTS_CACHE:-$ports_root/cache}
	PORTS_SRC_WORK=${PORTS_SRC_WORK:-$PORTS_CACHE/work/$(basename "$PORTS_PREFIX")}
	PORTS_HOST_TOOLS=${PORTS_HOST_TOOLS:-}
	export MACOSX_DEPLOYMENT_TARGET=$PORTS_MACOSX_DEPLOYMENT_TARGET
	export SDKROOT=$PORTS_SDK
	export PKG_CONFIG_LIBDIR=$PORTS_PREFIX/lib/pkgconfig${PKG_CONFIG_LIBDIR:+:$PORTS_PREFIX/share/pkgconfig}
	export PKG_CONFIG_PATH=
	unset DYLD_LIBRARY_PATH DYLD_FALLBACK_LIBRARY_PATH DYLD_INSERT_LIBRARIES || true
	PORTS_CFLAGS="-isysroot $PORTS_SDK -arch $PORTS_ARCH -mmacosx-version-min=$PORTS_MACOSX_DEPLOYMENT_TARGET"
	PORTS_LDFLAGS="-isysroot $PORTS_SDK -arch $PORTS_ARCH -mmacosx-version-min=$PORTS_MACOSX_DEPLOYMENT_TARGET -L$PORTS_PREFIX/lib -Wl,-rpath,@loader_path -Wl,-rpath,@loader_path/../lib"
	if [ -n "$PORTS_HOST_TOOLS" ]; then
		export PATH="$PORTS_HOST_TOOLS:$PATH"
	fi
	export CC=$PORTS_CC
	export CFLAGS="$PORTS_CFLAGS ${CFLAGS:-}"
	export LDFLAGS="$PORTS_LDFLAGS ${LDFLAGS:-}"
	export CMAKE_OSX_DEPLOYMENT_TARGET=$PORTS_MACOSX_DEPLOYMENT_TARGET
	export CMAKE_OSX_SYSROOT=$PORTS_SDK
	echo "ports context prefix=$PORTS_PREFIX build=$PORTS_BUILD src=$PORTS_SRC_WORK deploy=$PORTS_MACOSX_DEPLOYMENT_TARGET jobs=$PORTS_JOBS sdk=$PORTS_SDK"
}

# Apply patches/NAME/series.toml in file order. Integrity must be 64 hex digits.
ports_apply_series() {
	patchdir=$1
	workdir=$2
	series=$patchdir/series.toml
	[ -f "$series" ] || { echo "ports: missing $series" >&2; return 2; }
	listed=$(mktemp)
	awk '
		$1 == "file" { f=$3; gsub(/"/, "", f); file=f }
		$1 == "integrity" { h=$3; gsub(/"/, "", h); if (file != "") { print file " " h; file="" } }
	' "$series" >"$listed"
	[ -s "$listed" ] || { echo "ports: series has no patches: $series" >&2; rm -f "$listed"; return 2; }
	while read -r name sum; do
		p=$patchdir/$name
		[ -f "$p" ] || { echo "ports: series names missing patch $name" >&2; rm -f "$listed"; return 2; }
		if ! printf '%s' "$sum" | grep -Eq '^[0-9a-f]{64}$'; then
			echo "ports: patch $name integrity is not a sha256 ($sum)" >&2
			rm -f "$listed"
			return 2
		fi
		got=$(shasum -a 256 "$p" | awk '{print $1}')
		[ "$got" = "$sum" ] || { echo "ports: patch hash mismatch $name ($got)" >&2; rm -f "$listed"; return 2; }
		patch -p1 -d "$workdir" --forward -i "$p"
		echo "applied $name $got"
	done <"$listed"
	for p in "$patchdir"/*.patch; do
		[ -f "$p" ] || continue
		base=$(basename "$p")
		grep -q "^$base " "$listed" || { echo "ports: unexpected patch not in series: $base" >&2; rm -f "$listed"; return 2; }
	done
	rm -f "$listed"
}

# Rewrite pkg-config prefix to ${pcfiledir}/../.. so the file survives a prefix move.
ports_relativize_pc() {
	prefix=$1
	find "$prefix" -name '*.pc' -type f 2>/dev/null | while read -r pc; do
		awk '
			BEGIN { done=0 }
			/^prefix=/ && done==0 { print "prefix=${pcfiledir}/../.."; done=1; next }
			{ print }
		' "$pc" >"$pc.tmp"
		mv "$pc.tmp" "$pc"
	done
}

# Point dylib ids and in-prefix loads at @rpath. Ad-hoc sign after the rewrite.
ports_relocate_prefix() {
	prefix=$1
	find "$prefix" -type f \( -name '*.dylib' -o -name '*.so' \) | while read -r lib; do
		ports_relocate_one "$prefix" "$lib"
	done
}

ports_relocate_one() {
	prefix=$1
	lib=$2
	base=$(basename "$lib")
	install_name_tool -id "@rpath/$base" "$lib" || return 2
	otool -L "$lib" | awk 'NR>1 { print $1 }' | while read -r dep; do
		case "$dep" in
		"$prefix"/*)
			install_name_tool -change "$dep" "@rpath/$(basename "$dep")" "$lib" || exit 2
			;;
		esac
	done
	if ! otool -l "$lib" | awk '/cmd LC_RPATH/{p=1} p && /path /{print; p=0}' | grep -q '@loader_path'; then
		install_name_tool -add_rpath @loader_path "$lib" || return 2
	fi
	codesign -s - -f "$lib" >/dev/null
}
