# PORTS-007: Wayland 1.24.0 Darwin shared layer

## Failing capability

Native Wayland client/server socket I/O, polling, timers, and FD passing on macOS.

## Owning subsystem

`libwayland` 1.24.0 with Darwin patch series `patches/wayland/` and `epoll-shim` in Ports staging.

## Consumers

Wawona compositor (Smithay), GTK/Qt Wayland backends, `wayland-scanner` outputs, catalog guests.

## Upstream

- Tarball: wayland-1.24.0 (`manifests/sources.toml` integrity pin).
- Patch: `0001-Darwin-portability-for-Wayland-1.24.0.patch` (epoll-shim, SO_NOSIGPIPE, LOCAL_PEERPID, `struct itimerspec` fallback when SDK lacks it).

## Reproducible procedure

```text
./scripts/ports build epoll-shim
./scripts/ports build wayland
./scripts/ports test wayland
```

Recipes: `recipes/build/wayland.sh`, `recipes/test/wayland.sh`.

Prefix: `Ports/staging` (controlled; no `/nix/store` or Homebrew on link lines).

## Darwin limitations (documented, not hidden)

| Topic | Limitation |
|-------|------------|
| `struct itimerspec` | Public SDK may lack definition; patch + Meson `HAVE_ITIMERSPEC` gate. ABI risk if SDK layout diverges from POSIX fallback. |
| Upstream unit tests | Mach-O rejects `section("test_section")`; upstream tests stay off (`-Dtests=false`). Conformance uses `scripts/wayland-conformance.c` instead. |
| Peer credentials | Uses Darwin-specific `LOCAL_PEERPID` / patch paths; not identical to Linux `SO_PEERCRED`. |
| ppoll | Not used; patch supplies poll wrapper without ppoll. |

## Verification requirements

Executable: `recipes/test/wayland.sh` links against staging `libwayland-client` and `libwayland-server`, runs socket roundtrip, SCM_RIGHTS, and SIGPIPE visibility.

Status: recipe and probe **implemented**; compile/runtime **pending** when host load allows (swap pressure observed 2026-12-12).

## SIFR

```json
{
  "failing_capability": "wayland",
  "owning_layer": "libwayland 1.24.0 + epoll-shim (Ports staging)",
  "consumers": ["gtk", "qtwayland", "Wawona compositor"],
  "shared_feasible": true,
  "consumer_patch_only": false
}
```