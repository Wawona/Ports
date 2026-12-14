#!/bin/sh
# Source-level checks for the shared prefix context and the closure verifier.
# Does not compile Wayland and does not write Ports/staging.
set -eu
ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
. "$ROOT/scripts/lib/build-context.sh"

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

(
	PORTS_PREFIX=$tmp/a ports_build_context "$ROOT"
	printf '%s\n' "$PORTS_PREFIX" >"$tmp/a.path"
	printf '%s\n' "$PORTS_LDFLAGS" >"$tmp/a.ld"
	printf '%s\n' "$PORTS_MACOSX_DEPLOYMENT_TARGET" >"$tmp/deploy"
)
(
	PORTS_PREFIX=$tmp/b ports_build_context "$ROOT"
	printf '%s\n' "$PORTS_PREFIX" >"$tmp/b.path"
	printf '%s\n' "$PORTS_BUILD" >"$tmp/b.build"
	printf '%s\n' "$PORTS_SRC_WORK" >"$tmp/b.src"
)
a=$(cat "$tmp/a.path")
b=$(cat "$tmp/b.path")
[ "$a" != "$b" ]
rpath=$(awk '{ for (i=1;i<=NF;i++) if ($i ~ /^-Wl,-rpath,/) print $i }' "$tmp/a.ld")
printf '%s\n' "$rpath" | grep -q '@loader_path'
if printf '%s\n' "$rpath" | grep -q "$a"; then
	echo "runtime rpath still contains the construction prefix" >&2
	exit 1
fi
[ "$(cat "$tmp/deploy")" = "26.0" ]
echo "REL01 REL02 REL03 REL05 context ok"

if PORTS_PREFIX=$ROOT/staging ports_build_context "$ROOT" >/dev/null 2>"$tmp/stage.err"; then
	echo "staging prefix was accepted" >&2
	exit 1
fi
grep -q staging "$tmp/stage.err"
echo "staging guard ok"

bad=$tmp/bad.dump
cat >"$bad" <<EOF
BIN $tmp/lib/liba.dylib
LOAD /nix/store/dead/lib/libffi.8.dylib
LOAD /usr/lib/libSystem.B.dylib
EOF
if "$ROOT/scripts/verify-relocatable-closure.sh" --dump "$bad"; then
	echo "verifier accepted /nix/store" >&2
	exit 1
fi
mkdir -p "$tmp/lib"
: >"$tmp/lib/libb.dylib"
cat >"$tmp/good.dump" <<EOF
BIN $tmp/lib/liba.dylib
LOAD @rpath/libb.dylib
LOAD /usr/lib/libSystem.B.dylib
EOF
"$ROOT/scripts/verify-relocatable-closure.sh" --dump "$tmp/good.dump"
echo "REL16 dump checks ok"

client=$ROOT/staging/lib/libwayland-client.0.dylib
if [ -f "$client" ]; then
	if "$ROOT/scripts/verify-relocatable-closure.sh" "$client"; then
		echo "existing staging client was accepted" >&2
		exit 1
	fi
	echo "existing staging client rejected"
fi

mkdir -p "$tmp/pc/lib/pkgconfig"
printf 'prefix=%s\nName: x\n' "$tmp/pc" >"$tmp/pc/lib/pkgconfig/x.pc"
ports_relativize_pc "$tmp/pc"
grep -q 'prefix=${pcfiledir}/../..' "$tmp/pc/lib/pkgconfig/x.pc"
echo "REL09 pc rewrite ok"

series=$tmp/series
mkdir -p "$series"
: >"$series/0001-ok.patch"
printf '[[patch]]\nfile = "0001-ok.patch"\nintegrity = "not-a-hash"\n' >"$series/series.toml"
if ports_apply_series "$series" "$tmp"; then
	echo "unpinned patch was applied" >&2
	exit 1
fi
echo "unpinned series rejected"

echo "relocation policy tests passed"
