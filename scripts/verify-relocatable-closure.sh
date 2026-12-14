#!/bin/sh
# Fail when a Mach-O closure, or a textual load dump, contains a forbidden
# runtime path. @rpath/@loader_path/@executable_path are accepted when the
# basename is present beside the library. Exit 1 on contamination.
set -eu

fail=0
note() { echo "$*" >&2; fail=1; }

forbidden() {
	case "$1" in
	/usr/lib/*|/System/*|/usr/lib) return 1 ;;
	/nix/store/*|/opt/homebrew/*|/usr/local/*|/Users/*|/private/tmp/*|/tmp/*)
		return 0
		;;
	@rpath/*|@loader_path/*|@executable_path/*)
		return 1
		;;
	/*)
		return 0
		;;
	esac
	return 1
}

check_dep() {
	dep=$1
	origin=$2
	if forbidden "$dep"; then
		note "prohibited $origin -> $dep"
		return
	fi
	case "$dep" in
	@rpath/*|@loader_path/*|@executable_path/*)
		base=$(basename "$dep")
		dir=$(dirname "$origin")
		if [ ! -e "$dir/$base" ] && [ ! -e "$dir/../lib/$base" ]; then
			note "unresolved $origin -> $dep"
		fi
		;;
	esac
}

if [ "${1:-}" = "--dump" ]; then
	[ -f "${2:-}" ] || { echo "usage: $0 --dump FILE" >&2; exit 2; }
	origin=
	while read -r kind rest; do
		case "$kind" in
		BIN) origin=$rest ;;
		LOAD) check_dep "$rest" "$origin" ;;
		esac
	done <"$2"
	exit "$fail"
fi

[ -n "${1:-}" ] || { echo "usage: $0 MACH-O | --dump FILE" >&2; exit 2; }
target=$1
[ -f "$target" ] || { echo "not a file: $target" >&2; exit 2; }
seen=$(mktemp)
queue=$target
while [ -n "$queue" ]; do
	next=
	for bin in $queue; do
		[ -f "$bin" ] || { note "missing $bin"; continue; }
		grep -qx "$bin" "$seen" && continue
		echo "$bin" >>"$seen"
		otool -L "$bin" | awk 'NR>1 { print $1 }' | while read -r dep; do
			case "$dep" in
			/*)
				if [ -f "$dep" ]; then
					echo "$dep" >>"$seen.more"
				fi
				;;
			esac
		done
	done
	queue=
	if [ -f "$seen.more" ]; then
		queue=$(sort -u "$seen.more")
		rm -f "$seen.more"
	fi
done
# check_dep runs in a pipeline subshell. Re-scan saved lines instead.
: >"$seen.fail"
while read -r bin; do
	otool -L "$bin" | awk 'NR>1 { print $1 }' | while read -r dep; do
		if forbidden "$dep"; then
			echo "prohibited $bin -> $dep" >>"$seen.fail"
		fi
		case "$dep" in
		@rpath/*|@loader_path/*|@executable_path/*)
			base=$(basename "$dep")
			dir=$(dirname "$bin")
			if [ ! -e "$dir/$base" ] && [ ! -e "$dir/../lib/$base" ]; then
				echo "unresolved $bin -> $dep" >>"$seen.fail"
			fi
			;;
		esac
	done
done <"$seen"
if [ -s "$seen.fail" ]; then
	cat "$seen.fail" >&2
	rm -f "$seen" "$seen.fail"
	exit 1
fi
rm -f "$seen" "$seen.fail"
echo "relocatable closure ok: $target"
exit 0
