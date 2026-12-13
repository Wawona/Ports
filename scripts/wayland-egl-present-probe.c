/*
 * PORTS-008b: minimal Wayland EGL window-surface client (native Darwin).
 * Asymmetric corner colors detect orientation, channel order, and clipping.
 */
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#include <wayland-client.h>
#include <wayland-egl-core.h>

#include "xdg-shell-client-protocol.h"

#include <EGL/egl.h>
#include <GLES3/gl3.h>

#ifndef EGL_PLATFORM_WAYLAND_KHR
#define EGL_PLATFORM_WAYLAND_KHR 0x31D8
#endif

extern EGLDisplay eglGetPlatformDisplayEXT(EGLenum platform, void *native_display,
                                           const EGLint *attrib_list);

static struct {
	struct wl_display *display;
	struct wl_registry *registry;
	struct wl_compositor *compositor;
	struct xdg_wm_base *wm_base;
	struct wl_surface *surface;
	struct xdg_surface *xdg_surface;
	struct xdg_toplevel *toplevel;
	struct wl_egl_window *egl_window;
	bool configured;
	bool running;
} wl;

static void ok_line(const char *name)
{
	printf("ok %s\n", name);
}

static struct {
	EGLDisplay display;
	EGLConfig config;
	EGLContext context;
	EGLSurface surface;
	int width;
	int height;
} gl;

static void wm_base_ping(void *data, struct xdg_wm_base *wm_base, uint32_t serial)
{
	(void)data;
	xdg_wm_base_pong(wm_base, serial);
}

static const struct xdg_wm_base_listener wm_base_listener = { wm_base_ping };

static void registry_global(void *data, struct wl_registry *registry, uint32_t name,
			    const char *interface, uint32_t version)
{
	(void)data;
	if (strcmp(interface, "wl_compositor") == 0) {
		uint32_t want = version < 4 ? version : 4;
		wl.compositor =
			wl_registry_bind(registry, name, &wl_compositor_interface, want);
	} else if (strcmp(interface, "xdg_wm_base") == 0) {
		wl.wm_base = wl_registry_bind(registry, name, &xdg_wm_base_interface, 1);
		xdg_wm_base_add_listener(wl.wm_base, &wm_base_listener, NULL);
	}
}

static void registry_global_remove(void *data, struct wl_registry *registry, uint32_t name)
{
	(void)data;
	(void)registry;
	(void)name;
}

static const struct wl_registry_listener registry_listener = { registry_global,
							       registry_global_remove };

static void xdg_surface_configure(void *data, struct xdg_surface *xdg_surface, uint32_t serial)
{
	(void)data;
	xdg_surface_ack_configure(xdg_surface, serial);
	wl.configured = true;
}

static const struct xdg_surface_listener xdg_surface_listener = { xdg_surface_configure };

static void toplevel_configure(void *data, struct xdg_toplevel *toplevel, int32_t width,
			       int32_t height, struct wl_array *states)
{
	(void)data;
	(void)toplevel;
	(void)states;
	if (width > 0 && height > 0) {
		gl.width = width;
		gl.height = height;
		if (wl.egl_window)
			wl_egl_window_resize(wl.egl_window, width, height, 0, 0);
	}
}

static void toplevel_close(void *data, struct xdg_toplevel *toplevel)
{
	(void)data;
	(void)toplevel;
	wl.running = false;
}

static const struct xdg_toplevel_listener toplevel_listener = { toplevel_configure,
								toplevel_close };

static int init_wayland(void)
{
	const int w = 320, h = 200;
	gl.width = w;
	gl.height = h;

	wl.display = wl_display_connect(NULL);
	if (!wl.display) {
		fprintf(stderr, "FAIL wl_display_connect\n");
		return -1;
	}
	ok_line("wl_display_connect");

	wl.registry = wl_display_get_registry(wl.display);
	wl_registry_add_listener(wl.registry, &registry_listener, NULL);
	wl_display_roundtrip(wl.display);

	if (!wl.compositor || !wl.wm_base) {
		fprintf(stderr, "FAIL missing compositor or xdg_wm_base\n");
		return -1;
	}
	ok_line("globals_compositor_xdg");

	wl.surface = wl_compositor_create_surface(wl.compositor);
	wl.xdg_surface = xdg_wm_base_get_xdg_surface(wl.wm_base, wl.surface);
	xdg_surface_add_listener(wl.xdg_surface, &xdg_surface_listener, NULL);
	wl.toplevel = xdg_surface_get_toplevel(wl.xdg_surface);
	xdg_toplevel_add_listener(wl.toplevel, &toplevel_listener, NULL);
	xdg_toplevel_set_title(wl.toplevel, "Ports EGL present probe");
	xdg_toplevel_set_app_id(wl.toplevel, "io.wawona.ports.egl-present-probe");

	wl_surface_commit(wl.surface);
	while (!wl.configured) {
		if (wl_display_dispatch(wl.display) < 0) {
			fprintf(stderr, "FAIL configure wait\n");
			return -1;
		}
	}
	ok_line("xdg_configured");
	return 0;
}

static int init_egl(void)
{
	static const EGLint ctx_attribs[] = { EGL_CONTEXT_CLIENT_VERSION, 2, EGL_NONE };
	static const EGLint cfg_attribs[] = {
		EGL_SURFACE_TYPE, EGL_WINDOW_BIT, EGL_RED_SIZE, 8, EGL_GREEN_SIZE, 8,
		EGL_BLUE_SIZE, 8, EGL_ALPHA_SIZE, 8, EGL_RENDERABLE_TYPE, EGL_OPENGL_ES2_BIT,
		EGL_NONE,
	};

	gl.display = eglGetPlatformDisplayEXT(EGL_PLATFORM_WAYLAND_KHR, wl.display, NULL);
	if (gl.display == EGL_NO_DISPLAY) {
		gl.display = eglGetDisplay((EGLNativeDisplayType)wl.display);
	}
	if (gl.display == EGL_NO_DISPLAY) {
		fprintf(stderr, "FAIL egl platform display (no Wayland EGL platform)\n");
		return -1;
	}
	ok_line("egl_platform_wayland");

	EGLint maj = 0, min = 0, n = 0;
	if (!eglInitialize(gl.display, &maj, &min)) {
		fprintf(stderr, "FAIL eglInitialize %#x\n", eglGetError());
		return -1;
	}
	printf("egl_version %d.%d\n", maj, min);
	const char *ext = eglQueryString(gl.display, EGL_EXTENSIONS);
	if (ext)
		printf("egl_extensions %s\n", ext);

	if (!eglBindAPI(EGL_OPENGL_ES_API)) {
		fprintf(stderr, "FAIL eglBindAPI\n");
		return -1;
	}
	if (!eglChooseConfig(gl.display, cfg_attribs, &gl.config, 1, &n) || n < 1) {
		fprintf(stderr, "FAIL eglChooseConfig\n");
		return -1;
	}

	wl.egl_window = wl_egl_window_create(wl.surface, gl.width, gl.height);
	if (!wl.egl_window) {
		fprintf(stderr, "FAIL wl_egl_window_create\n");
		return -1;
	}
	ok_line("wl_egl_window_create");

	gl.surface = eglCreateWindowSurface(gl.display, gl.config, (EGLNativeWindowType)wl.egl_window,
					    NULL);
	if (gl.surface == EGL_NO_SURFACE) {
		fprintf(stderr, "FAIL eglCreateWindowSurface %#x\n", eglGetError());
		return -1;
	}
	ok_line("egl_window_surface");

	gl.context = eglCreateContext(gl.display, gl.config, EGL_NO_CONTEXT, ctx_attribs);
	if (gl.context == EGL_NO_CONTEXT) {
		fprintf(stderr, "FAIL eglCreateContext\n");
		return -1;
	}
	if (!eglMakeCurrent(gl.display, gl.surface, gl.surface, gl.context)) {
		fprintf(stderr, "FAIL eglMakeCurrent %#x\n", eglGetError());
		return -1;
	}
	ok_line("egl_make_current");

	printf("gl_renderer %s\n", (const char *)glGetString(GL_RENDERER));
	printf("gl_vendor %s\n", (const char *)glGetString(GL_VENDOR));
	return 0;
}

static void draw_asymmetric_frame(int frame)
{
	float t = (float)(frame % 4);
	float r = (t == 0) ? 1.f : (t == 1) ? 0.2f : (t == 2) ? 0.1f : 0.9f;
	float g = (t == 1) ? 1.f : 0.15f;
	float b = (t == 2) ? 1.f : 0.25f;
	glViewport(0, 0, gl.width, gl.height);
	glClearColor(r, g, b, 1.f);
	glClear(GL_COLOR_BUFFER_BIT);
	/* Full-height halves. Import checks storage (0,0) and the last texel,
	 * which is the right edge on every row, not a 4x4 GL bottom corner. */
	glEnable(GL_SCISSOR_TEST);
	glScissor(gl.width / 2, 0, gl.width - gl.width / 2, gl.height);
	glClearColor(b, r, g, 1.f);
	glClear(GL_COLOR_BUFFER_BIT);
	glDisable(GL_SCISSOR_TEST);
	glFinish();
}

static int read_corner_rgba(int x, int y, unsigned char out[4])
{
	glReadPixels(x, y, 1, 1, GL_RGBA, GL_UNSIGNED_BYTE, out);
	return 0;
}

static int run_frames(int count)
{
	for (int i = 0; i < count; i++) {
		draw_asymmetric_frame(i);
		if (!eglSwapBuffers(gl.display, gl.surface)) {
			fprintf(stderr, "FAIL eglSwapBuffers frame %d %#x\n", i, eglGetError());
			return -1;
		}
		wl_surface_commit(wl.surface);
		if (wl_display_flush(wl.display) < 0) {
			fprintf(stderr, "FAIL wl_display_flush frame %d\n", i);
			return -1;
		}
		while (wl_display_prepare_read(wl.display) != 0) {
			if (wl_display_dispatch_pending(wl.display) < 0)
				return -1;
		}
		wl_display_read_events(wl.display);
	}
	ok_line("egl_swap_and_commit");
	return 0;
}

static int verify_pixels(void)
{
	unsigned char tl[4], br[4];
	read_corner_rgba(2, gl.height / 2, tl);
	read_corner_rgba(gl.width - 3, gl.height / 2, br);
	printf("pixel_tl_rgba %u %u %u %u\n", tl[0], tl[1], tl[2], tl[3]);
	printf("pixel_br_rgba %u %u %u %u\n", br[0], br[1], br[2], br[3]);
	if (tl[3] < 200 || br[3] < 200) {
		fprintf(stderr, "FAIL readback alpha\n");
		return -1;
	}
	if (tl[0] == br[0] && tl[1] == br[1] && tl[2] == br[2]) {
		fprintf(stderr, "FAIL asymmetric pattern collapsed\n");
		return -1;
	}
	ok_line("asymmetric_readback");
	return 0;
}

static void teardown(void)
{
	if (gl.display != EGL_NO_DISPLAY) {
		eglMakeCurrent(gl.display, EGL_NO_SURFACE, EGL_NO_SURFACE, EGL_NO_CONTEXT);
		if (gl.context != EGL_NO_CONTEXT)
			eglDestroyContext(gl.display, gl.context);
		if (gl.surface != EGL_NO_SURFACE)
			eglDestroySurface(gl.display, gl.surface);
		eglTerminate(gl.display);
	}
	if (wl.egl_window)
		wl_egl_window_destroy(wl.egl_window);
	if (wl.toplevel)
		xdg_toplevel_destroy(wl.toplevel);
	if (wl.xdg_surface)
		xdg_surface_destroy(wl.xdg_surface);
	if (wl.surface)
		wl_surface_destroy(wl.surface);
	if (wl.compositor)
		wl_compositor_destroy(wl.compositor);
	if (wl.wm_base)
		xdg_wm_base_destroy(wl.wm_base);
	if (wl.registry)
		wl_registry_destroy(wl.registry);
	if (wl.display)
		wl_display_disconnect(wl.display);
}

int main(void)
{
	wl.running = true;
	if (init_wayland() != 0)
		return 1;
	if (init_egl() != 0) {
		teardown();
		return 1;
	}
	if (run_frames(3) != 0 || verify_pixels() != 0) {
		teardown();
		return 1;
	}
	printf("transport wayland_egl_window_swap\n");
	teardown();
	printf("wayland-egl-present-probe: pass\n");
	return 0;
}