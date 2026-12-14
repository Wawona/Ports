#!/bin/sh
# Record host build tools. These are not target dependencies.
set -eu
record() {
	name=$1
	shift
	if command -v "$name" >/dev/null 2>&1; then
		path=$(command -v "$name")
		ver=$("$@" 2>/dev/null | head -1 || true)
		case "$path" in
		/nix/store/*|/opt/homebrew/*)
			echo "HOST $name PROHIBITED $path $ver"
			;;
		*)
			echo "HOST $name $path $ver"
			;;
		esac
	else
		echo "HOST $name MISSING"
	fi
}
record meson meson --version
record ninja ninja --version
record cmake cmake --version
record pkg-config pkg-config --version
record pkgconf pkgconf --version
record python3 python3 --version
record clang clang --version
record ld ld -v
sdk=$(xcrun --sdk macosx --show-sdk-path 2>/dev/null || true)
echo "SDK $sdk"
record bison bison --version
