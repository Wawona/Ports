# PORTS-008: Shared EGL and graphics capability map (investigation)

## Question

What must the shared layer provide before GTK, Qt, SDL, GLFW, and Chromium ports get toolkit-specific EGL patches?

## Capability separation

| Capability | Offscreen (EGL surfaceless / FBO) | Native Wayland presentation |
|------------|-----------------------------------|-----------------------------|
| EGL init / config | Often enough with Mesa swrast or ANGLE | Needs WL EGL platform (`EGL_PLATFORM=wayland`) + `wl_egl_window` |
| Context + readback | `glReadPixels` path | Same GL stack; different surface |
| Buffer exchange | GLES FBO only | `wl_surface` + `wl_buffer` (SHM or dmabuf) |
| Sync | `glFence` / implicit | `zwp_linux_dmabuf_v1` / explicit sync on some stacks |
| Presentation | N/A (no compositor) | Compositor must accept attached buffers |

**Do not assume** offscreen-green implies Wayland presentation-green.

## Existing shared infrastructure

| Layer | Role | Wawona / Ports |
|-------|------|----------------|
| iLand | Userspace DRM/KMS/GBM, Wayland-EGL on Apple | L1 product; not in Ports GTK path yet |
| Pixman / Cairo | CPU composition | L0; Ports `pixman` compiled |
| Mesa swrast / Zink | GL/VK software | Not wired in Ports prefix; GTK failed on `epoxy/egl.h` |
| ANGLE | GLES on Metal | iLand bundle; candidate EGL for Darwin toolkit probes |
| libepoxy | EGL/GL dispatch | GTK configure saw missing EGL headers in prefix |

## Findings (source audit, 2026-12-12)

1. GTK Wayland-only configure **passed**; compile **failed** on `epoxy/egl.h` (progress.json). Barrier is **shared EGL headers + dispatch**, not GTK C patches.
2. Wayland **1.24** patch is tracked; infrastructure dylibs were **not** rebuilt into prefix (stale `artifact_untracked`).
3. QtBase configure passed without compile; EGL/Wayland linkage not proven.
4. Forced Wawona graphics path: GL → Zink → Vulkan (KosmicKrisp/MoltenVK). Ports Darwin GTK path needs an explicit **EGL provider** choice (ANGLE vs Mesa) in staging, not per-toolkit `#ifdef` copies.

## Minimal provider probes (planned)

1. `eglGetDisplay` + `eglInitialize` on Wayland platform with staging `libwayland-client`.
2. `eglCreateContext` + surfaceless `eglMakeCurrent` + `glReadPixels` sanity.
3. `wl_egl_window_create` + `eglCreateWindowSurface` on patched Wayland (depends PORTS-007 green).

## Consumers unlocked when probes pass

GTK 4 Wayland backend, Qt Wayland, SDL3 Wayland, future foot/weston catalog clients on Darwin prefix.

## Verification state

| Stage | Status |
|-------|--------|
| Source investigation | **PASS** (this document + progress.json cites) |
| Provider probe implementation | **NOT_RUN** |
| Two-toolkit consumer proof | **NOT_RUN** |

Hostile review: **NOT_AVAILABLE** (same session; labeled self-review on citations only).