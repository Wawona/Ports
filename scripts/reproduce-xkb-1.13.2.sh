#!/bin/sh
# Darwin libxkbcommon 1.13.2 and xkeyboard-config 2.48.
# Tools are pinned archives or Apple SDK binaries. PATH is not searched for Meson.
set -eu
ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
CACHE=${XKB_CACHE:-/tmp/ports-xkb-fetch}
PREFIX=${XKB_PREFIX:-/tmp/ports-xkb-1.13.2}
WORK=${XKB_WORK:-/tmp/ports-xkb-work}
JOBS=${JOBS:-4}
SDK=$(xcrun --sdk macosx --show-sdk-path)
CC=/usr/bin/clang
PYTHON=/usr/bin/python3

fetch() {
	url=$1
	out=$2
	sum=$3
	if [ ! -f "$CACHE/$out" ]; then
		mkdir -p "$CACHE"
		curl -fsSL -o "$CACHE/$out" -L "$url"
	fi
	got=$(shasum -a 256 "$CACHE/$out" | awk '{print $1}')
	if [ "$got" != "$sum" ]; then
		echo "hash mismatch $out" >&2
		exit 1
	fi
}

fetch https://github.com/xkbcommon/libxkbcommon/archive/refs/tags/xkbcommon-1.13.2.tar.gz \
	libxkbcommon-1.13.2.tar.gz \
	acc4d5f7c3cbba5f9f8d08d8bdbeede84ecede46792f47929aa9321873385528
fetch https://www.x.org/archive/individual/data/xkeyboard-config/xkeyboard-config-2.48.tar.xz \
	xkeyboard-config-2.48.tar.xz \
	b77041324f0109f77161ee43743fe04baa485866af8460d31e476ad3f7648fd5
fetch https://github.com/mesonbuild/meson/releases/download/1.7.2/meson-1.7.2.tar.gz \
	meson-1.7.2.tar.gz \
	4d40d63aa748a9c139cc41ab9bffe43edd113c5639d78bde81544ca955aea890
fetch https://github.com/ninja-build/ninja/releases/download/v1.12.1/ninja-mac.zip \
	ninja-mac.zip \
	89a287444b5b3e98f88a945afa50ce937b8ffd1dcc59c555ad9b1baf855298c9
fetch https://www.python.org/ftp/python/3.12.8/Python-3.12.8.tgz \
	Python-3.12.8.tgz \
	5978435c479a376648cb02854df3b892ace9ed7d32b1fead652712bee9d03a45
fetch https://ftp.gnu.org/gnu/bison/bison-3.8.2.tar.xz \
	bison-3.8.2.tar.xz \
	9bba0214ccf7f1079c5d59210045227bcf619519840ebfa80cd3849cff5a5bf2

rm -rf "$WORK"
mkdir -p "$WORK/tools" "$PREFIX"
unzip -q -o "$CACHE/ninja-mac.zip" -d "$WORK/tools"
chmod +x "$WORK/tools/ninja"
tar -xzf "$CACHE/meson-1.7.2.tar.gz" -C "$WORK"
MESON="$PYTHON $WORK/meson-1.7.2/meson.py"

PY=${XKB_PYTHON:-/tmp/ports-xkb-python}
if [ ! -x "$PY/bin/python3" ]; then
	rm -rf "$WORK/Python-3.12.8"
	tar -xzf "$CACHE/Python-3.12.8.tgz" -C "$WORK"
	(
		cd "$WORK/Python-3.12.8"
		./configure --prefix="$PY" --with-ensurepip=no --without-readline
		make -j"$JOBS"
		make install
	)
fi
BISON=${XKB_BISON:-/tmp/ports-xkb-bison}
if [ ! -x "$BISON/bin/bison" ]; then
	rm -rf "$WORK/bison-3.8.2"
	tar -xJf "$CACHE/bison-3.8.2.tar.xz" -C "$WORK"
	(
		cd "$WORK/bison-3.8.2"
		./configure --prefix="$BISON"
		make -j"$JOBS"
		make install
	)
fi
export PATH="$PY/bin:$BISON/bin:/usr/bin:/bin:/usr/sbin:/sbin:$WORK/tools"
unset PKG_CONFIG_PATH DYLD_LIBRARY_PATH DYLD_FALLBACK_LIBRARY_PATH CFLAGS LDFLAGS || true
export CC

build_one() {
	dest=$1
	export CFLAGS="-isysroot $SDK"
	export LDFLAGS="-isysroot $SDK"
	rm -rf "$dest" "$WORK/src" "$WORK/xkbc" "$WORK/xkb"
	mkdir -p "$dest"
	tar -xJf "$CACHE/xkeyboard-config-2.48.tar.xz" -C "$WORK"
	# The x.org tarball unpacks as xkeyboard-config-2.48.
	$MESON setup "$WORK/xkbc" "$WORK/xkeyboard-config-2.48" --prefix="$dest" \
		-Dcompat-rules=true -Dxorg-rules-symlinks=true
	"$WORK/tools/ninja" -C "$WORK/xkbc" -j"$JOBS"
	"$WORK/tools/ninja" -C "$WORK/xkbc" install
	# xkeyboard-config's X11 symlink is absolute. A copied prefix must still resolve.
	ln -sfn ../xkeyboard-config-2 "$dest/share/X11/xkb"
	tar -xzf "$CACHE/libxkbcommon-1.13.2.tar.gz" -C "$WORK"
	patch -d "$WORK/libxkbcommon-xkbcommon-1.13.2" -p1 < "$ROOT/patches/libxkbcommon/darwin-relocatable-xkb-root.patch"
	$MESON setup "$WORK/xkb" "$WORK/libxkbcommon-xkbcommon-1.13.2" --prefix="$dest" \
		-Denable-tools=false \
		-Denable-x11=false \
		-Denable-wayland=false \
		-Denable-docs=false \
		-Denable-xkbregistry=false \
		-Denable-bash-completion=false \
		-Dxkb-config-root="$dest/share/X11/xkb" \
		-Dxkb-config-extra-path="$dest/share/X11/xkb" \
		-Dxkb-config-versioned-extensions-path="$dest/share/X11/xkb" \
		-Dxkb-config-unversioned-extensions-path="$dest/share/X11/xkb" \
		-Dx-locale-root="$dest/share/X11/locale"
	"$WORK/tools/ninja" -C "$WORK/xkb" -j"$JOBS"
	"$WORK/tools/ninja" -C "$WORK/xkb" install
}

build_one "$PREFIX"
cp "$PREFIX/lib/libxkbcommon.1.13.2.dylib" "$WORK/first.dylib" 2>/dev/null \
	|| cp "$PREFIX/lib/libxkbcommon.1.dylib" "$WORK/first.dylib" \
	|| cp "$PREFIX/lib/libxkbcommon.dylib" "$WORK/first.dylib"
# The real versioned file is libxkbcommon.1.dylib or libxkbcommon.0.dylib.
LIB=$(cd "$PREFIX/lib" && ls -1 libxkbcommon.*.dylib | grep -v '\.dylib$' | head -1 || true)
if [ -z "$LIB" ]; then
	LIB=$(cd "$PREFIX/lib" && ls -1 libxkbcommon*.dylib | head -1)
fi
cp "$PREFIX/lib/$LIB" "$WORK/first.dylib"
echo "first library $PREFIX/lib/$LIB"
build_one "$PREFIX"
echo "rebuild library $PREFIX/lib/$LIB"
shasum -a 256 "$WORK/first.dylib" "$PREFIX/lib/$LIB"
