#!/bin/sh
# Host-tool check. Does not claim a target library.
set -eu
ROOT=$(CDPATH= cd -- "$(dirname "$0")/../.." && pwd)
BISON=${BISON:-$ROOT/host-tools/bin/bison}
[ -x "$BISON" ] || { echo "ports: bison is not installed in host-tools" >&2; exit 2; }
ver=$("$BISON" --version | head -1)
echo "$ver" | grep -q '3.8.2' || { echo "ports: unexpected $ver" >&2; exit 2; }
tmp=$(mktemp -d)
cat > "$tmp/calc.y" <<'EOF'
%token NUM
%%
input: NUM ;
EOF
"$BISON" -o "$tmp/calc.c" "$tmp/calc.y"
test -s "$tmp/calc.c"
rm -rf "$tmp"
echo "ok bison grammar 3.8.2"
