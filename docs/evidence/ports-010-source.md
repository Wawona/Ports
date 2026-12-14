# PORTS-010 source evidence

Ports `development` started at `3440746e9200a0d774772cd617830beec5a7d369`, matching `origin/development`.

## Patch 0002 identity

Command: `shasum -a 256 patches/wayland/0002-Darwin-test-runner-mach-o-section.patch`

Result: `d219a3a433efb30648e98062815a67e5054339b193fc2ff1c81745305af7d3d8`

The patch only changes `tests/test-runner.c` and `tests/test-runner.h` so Darwin uses `section$start$__TEXT$test_section` and `__TEXT,test_section`. That checksum is identity. The patch was not applied to a tree and the upstream tests were not run in this round.

`0001` still matches `78c6db53099095387e0be91bb8d0ba5b6cd0a00612ebb32eafbc41d56f66a5e0`.

## Verifier

`scripts/test-relocation-policy.sh` exited 0. New negative cases rejected a missing `@rpath`, an `@loader_path` escape, an unresolved `@executable_path`, an absolute `LC_RPATH`, and a symlink whose target leaves the prefix. A QtCore-style framework id resolved. Nested `pkgconfig` directories rewrote to `${pcfiledir}/../..` and `${pcfiledir}/../../..`.

Existing `staging/lib/libwayland-client.0.dylib` still fails. Its id and `LC_RPATH` are under `/Users/8amps/Wawona/Ports/staging/lib`. Staging was not modified.

## Host tools on PATH

`scripts/record-host-tools.sh`: meson, ninja, cmake, and pkg-config are missing. `/opt/homebrew/bin/meson` 1.12.1 exists and is not an allowed host tool for a prefix build. Clang is `/usr/bin/clang` 21.0.0. SDK is MacOSX 27.2. Bison on PATH is GNU Bison 2.3, which is not the previously built 3.8.2.

## Not executed

Prefix A, prefix B, upstream Wayland tests, SHM, GTK, and Qt. `recipes/build/gtk.sh` and `recipes/build/qtbase.sh` call the shared context and refuse to run until `PORTS_PREFIX` already has the dependency `.pc` files and the source checkout. That is not downstream consumption.

Atlas weight stays 273/10325 (2.64%).
