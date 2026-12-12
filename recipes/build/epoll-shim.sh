#!/bin/sh
# Build jiixyj/epoll-shim v0.0.20240608 (commit 5187f4b51316f61ca78c74db117071607a98069c)
# into staging. Does not install over prefix.
set -eu
ROOT=$(CDPATH= cd -- "$(dirname "$0")/../.." && pwd)
SRC="$ROOT/cache/src/epoll-shim"
STAGING="$ROOT/staging"
BUILD="$ROOT/build/r6-epoll-shim"
EXPECTED=5187f4b51316f61ca78c74db117071607a98069c
TAG=v0.0.20240608
VERSION=0.0.20240608

[ -d "$SRC/.git" ] || { echo "ports: missing $SRC" >&2; exit 2; }
dirty=$(git -C "$SRC" status --porcelain || true)
[ -z "$dirty" ] || { echo "ports: refusing to build dirty $SRC" >&2; exit 2; }
got=$(git -C "$SRC" rev-parse HEAD)
[ "$got" = "$EXPECTED" ] || { echo "ports: epoll-shim revision mismatch ($got)" >&2; exit 2; }
# Shallow `ports fetch` may omit tags. Commit pin is authoritative; tag is cosmetic.
if git -C "$SRC" rev-parse "${TAG}^{}" >/dev/null 2>&1; then
	tag=$(git -C "$SRC" rev-parse "${TAG}^{}")
	[ "$tag" = "$EXPECTED" ] || { echo "ports: epoll-shim tag mismatch ($tag)" >&2; exit 2; }
	echo "epoll-shim pin: $TAG $EXPECTED"
else
	echo "epoll-shim pin: commit $EXPECTED (tag $TAG not in shallow clone)"
fi
echo "epoll-shim tree: $(git -C "$SRC" rev-parse 'HEAD^{tree}')"

export PATH="/tmp/wawona-meson-venv/bin:/tmp/wawona-prefix/bin:${PATH:-}"
SDK=$(xcrun --show-sdk-path)
CC=$(xcrun --find clang)
echo "sdk: $SDK"
echo "cc: $CC"

cmake -G Ninja \
  -S "$SRC" \
  -B "$BUILD" \
  -DCMAKE_BUILD_TYPE=RelWithDebInfo \
  -DCMAKE_INSTALL_PREFIX="$STAGING" \
  -DCMAKE_INSTALL_PKGCONFIGDIR="$STAGING/lib/pkgconfig" \
  -DCMAKE_OSX_SYSROOT="$SDK" \
  -DCMAKE_C_COMPILER="$CC" \
  -DCMAKE_C_FLAGS="-isysroot $SDK" \
  -DCMAKE_MACOSX_RPATH=OFF \
  -DCMAKE_INSTALL_NAME_DIR="$STAGING/lib" \
  -DBUILD_SHARED_LIBS=ON \
  -DBUILD_TESTING=ON

cmake --build "$BUILD" --parallel 2
cmake --install "$BUILD"

# Upstream epoll-shim.pc.cmakein ships an empty Version field.
for pc in "$STAGING/lib/pkgconfig/epoll-shim.pc" \
          "$STAGING/lib/pkgconfig/epoll-shim-interpose.pc"; do
  [ -f "$pc" ] || { echo "ports: missing $pc" >&2; exit 2; }
  awk -v ver="$VERSION" '
    /^Version:[[:space:]]*$/ { print "Version: " ver; next }
    { print }
  ' "$pc" > "$pc.tmp"
  mv "$pc.tmp" "$pc"
done

export PKG_CONFIG_LIBDIR="$STAGING/lib/pkgconfig"
unset PKG_CONFIG_PATH || true
echo "pkg-config modversion: $(pkg-config --modversion epoll-shim)"
echo "pkg-config cflags: $(pkg-config --cflags epoll-shim)"
echo "pkg-config libs: $(pkg-config --libs epoll-shim)"
echo "otool -L libepoll-shim.0.dylib:"
otool -L "$STAGING/lib/libepoll-shim.0.dylib"
echo "otool -L libepoll-shim-interpose.0.dylib:"
otool -L "$STAGING/lib/libepoll-shim-interpose.0.dylib"

SMOKE="$BUILD/r6-timer-event-smoke.c"
cat > "$SMOKE" <<'EOF'
#include <errno.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <sys/epoll.h>
#include <sys/eventfd.h>
#include <sys/timerfd.h>
#include <time.h>
#include <unistd.h>

/* Public sys/timerfd.h only forward-declares struct itimerspec. */
struct itimerspec {
	struct timespec it_interval;
	struct timespec it_value;
};

int
main(void)
{
	int ep, efd, tfd, n;
	struct epoll_event ev, out;
	struct itimerspec its;
	uint64_t one = 1, ticks = 0;
	ssize_t rd;

	ep = epoll_create1(EPOLL_CLOEXEC);
	efd = eventfd(0, EFD_CLOEXEC | EFD_NONBLOCK);
	tfd = timerfd_create(CLOCK_MONOTONIC, TFD_CLOEXEC | TFD_NONBLOCK);
	if (ep < 0 || efd < 0 || tfd < 0) {
		perror("create");
		return 1;
	}
	if (write(efd, &one, sizeof one) != (ssize_t)sizeof one) {
		perror("eventfd write");
		return 1;
	}
	memset(&ev, 0, sizeof ev);
	ev.events = EPOLLIN;
	ev.data.fd = efd;
	if (epoll_ctl(ep, EPOLL_CTL_ADD, efd, &ev) < 0) {
		perror("epoll_ctl eventfd");
		return 1;
	}
	memset(&out, 0, sizeof out);
	n = epoll_wait(ep, &out, 1, 1000);
	if (n != 1 || out.data.fd != efd) {
		fprintf(stderr, "eventfd wait n=%d errno=%d\n", n, errno);
		return 1;
	}
	if (epoll_ctl(ep, EPOLL_CTL_DEL, efd, NULL) < 0) {
		perror("epoll_ctl del");
		return 1;
	}
	memset(&its, 0, sizeof its);
	its.it_value.tv_nsec = 20000000L;
	if (timerfd_settime(tfd, 0, &its, NULL) < 0) {
		perror("timerfd_settime");
		return 1;
	}
	memset(&ev, 0, sizeof ev);
	ev.events = EPOLLIN;
	ev.data.fd = tfd;
	if (epoll_ctl(ep, EPOLL_CTL_ADD, tfd, &ev) < 0) {
		perror("epoll_ctl timerfd");
		return 1;
	}
	memset(&out, 0, sizeof out);
	n = epoll_wait(ep, &out, 1, 1000);
	rd = read(tfd, &ticks, sizeof ticks);
	printf("timer epoll_wait=%d fd=%d read=%zd ticks=%llu\n",
	       n, n > 0 ? out.data.fd : -1, rd,
	       (unsigned long long)ticks);
	if (n != 1 || out.data.fd != tfd || rd != (ssize_t)sizeof ticks || ticks < 1)
		return 1;
	return 0;
}
EOF

"$CC" -isysroot "$SDK" -O2 \
  $(pkg-config --cflags epoll-shim) \
  -o "$BUILD/r6-timer-event-smoke" "$SMOKE" \
  $(pkg-config --libs epoll-shim) \
  -Wl,-rpath,"$STAGING/lib"
"$BUILD/r6-timer-event-smoke"
echo "smoke: pass"

echo "ctest slice (not the perf or root suites):"
set +e
ctest --test-dir "$BUILD" -j2 --output-on-failure \
  -R 'epoll-include-test|tst-timerfd' \
  -E 'interpose|root|perf'
ctest_rc=$?
set -e
echo "ctest slice exit: $ctest_rc"
exit "$ctest_rc"
