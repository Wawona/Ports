#!/bin/sh
# Fail when a Mach-O closure, or a textual load dump, contains a forbidden
# runtime path. @rpath/@loader_path/@executable_path are accepted when the
# basename is present beside the library. Exit 1 on contamination.
set -eu

fail=0
note() { echo "$*" >&2; echo "$*" >>"${PORTS_FAIL_LOG:-/dev/null}"; fail=1; }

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

# rest after the @token/ . ".." that leaves root is an escape.
under_root() {
	root=$1
	path=$2
	case "$path" in
	"$root"|"$root"/*) return 0 ;;
	esac
	return 1
}

collapse() {
	# Logical collapse of a/b/../c. Does not touch the filesystem.
	awk -v p="$1" 'BEGIN {
		n=split(p, a, "/")
		out=""
		abs=(substr(p,1,1)=="/")
		for (i=1;i<=n;i++) {
			if (a[i]=="" || a[i]==".") continue
			if (a[i]=="..") {
				sub(/\/[^\/]*$/, "", out)
				continue
			}
			out=out "/" a[i]
		}
		if (out=="") out=(abs ? "/" : ".")
		print out
	}'
}

check_dep() {
	dep=$1
	origin=$2
	root=$3
	if forbidden "$dep"; then
		note "prohibited $origin -> $dep"
		return
	fi
	case "$dep" in
	@rpath/*|@loader_path/*|@executable_path/*)
		rest=${dep#@rpath/}
		rest=${rest#@loader_path/}
		rest=${rest#@executable_path/}
		dir=$(dirname "$origin")
		cand=$(collapse "$dir/$rest")
		alt=$(collapse "$root/lib/$rest")
		if echo "$rest" | grep -q '\.\.'; then
			if ! under_root "$root" "$cand" && ! under_root "$root" "$alt"; then
				note "escape $origin -> $dep"
				return
			fi
		fi
		if [ -e "$cand" ] || [ -e "$alt" ] || [ -e "$root/$rest" ]; then
			return
		fi
		# Framework id: @rpath/Name.framework/Versions/A/Name
		case "$rest" in
		*.framework/*)
			if [ -e "$root/lib/$rest" ] || [ -e "$root/$rest" ]; then
				return
			fi
			;;
		esac
		note "unresolved $origin -> $dep"
		;;
	esac
}

if [ "${1:-}" = "--dump" ]; then
	[ -f "${2:-}" ] || { echo "usage: $0 --dump FILE" >&2; exit 2; }
	origin=
	root=
	while read -r kind rest; do
		case "$kind" in
		ROOT) root=$rest ;;
		BIN) origin=$rest; [ -n "$root" ] || root=$(dirname "$(dirname "$origin")") ;;
		LOAD) check_dep "$rest" "$origin" "$root" ;;
		RPATH)
			case "$rest" in
			@loader_path|@loader_path/*|@executable_path|@executable_path/*|@rpath|@rpath/*) ;;
			*)
				if forbidden "$rest"; then
					note "prohibited rpath $rest"
				fi
				;;
			esac
			;;
		LINK)
			# "path -> target"
			from=${rest%% -> *}
			to=${rest#* -> }
			if [ -L "$from" ] && [ ! -e "$from" ]; then
				note "dangling $from"
			fi
			case "$to" in
			/*)
				if ! under_root "$root" "$to"; then
					note "symlink escape $from -> $to"
				fi
				;;
			esac
			;;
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
PORTS_FAIL_LOG=$seen.fail
export PORTS_FAIL_LOG
while read -r bin; do
	otool -L "$bin" | awk 'NR>1 { print $1 }' | while read -r dep; do
		if forbidden "$dep"; then
			echo "prohibited $bin -> $dep" >>"$seen.fail"
		fi
		otool -l "$bin" | awk '/cmd LC_RPATH/{p=1} p && /path /{print $2; p=0}' | while read -r rp; do
			case "$rp" in
			@*) ;;
			*) echo "prohibited rpath $bin -> $rp" >>"$seen.fail" ;;
			esac
		done
		case "$dep" in
		@rpath/*|@loader_path/*|@executable_path/*)
			root=$(dirname "$(dirname "$bin")")
			# Prefer the prefix that contains the file when it lives in prefix/lib.
			case "$bin" in
			*/lib/*) root=${bin%%/lib/*} ;;
			esac
			check_dep "$dep" "$bin" "$root"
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
