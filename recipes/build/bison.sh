#!/bin/sh
# Host GNU Bison. Does not replace /usr/bin/bison.
set -eu
ROOT=$(CDPATH= cd -- "$(dirname "$0")/../.." && pwd)
PREFIX="$ROOT/host-tools"
VER=3.8.2
SUM=9bba0214ccf7f1079c5d59210045227bcf619519840ebfa80cd3849cff5a5bf2
TAR="$ROOT/cache/tarballs/bison-$VER.tar.xz"
SRC="$ROOT/cache/src/bison-$VER-r6"
URL="https://ftp.gnu.org/gnu/bison/bison-$VER.tar.xz"

mkdir -p "$ROOT/cache/tarballs" "$ROOT/logs"
if [ ! -f "$TAR" ]; then
  curl -fsSL -o "$TAR" "$URL"
fi
got=$(shasum -a 256 "$TAR" | awk '{print $1}')
[ "$got" = "$SUM" ] || { echo "bison integrity $got" >&2; exit 2; }
if [ -e "$SRC" ]; then
  echo "refusing to extract over $SRC" >&2
  exit 2
fi
mkdir -p "$SRC"
tar -xJf "$TAR" -C "$SRC" --strip-components=1
cd "$SRC"
./configure --prefix="$PREFIX" --disable-nls
make -j2
make install
"$PREFIX/bin/bison" --version | head -1
