/*
 * Provider-independent EGL smoke (PORTS-008a). No Khronos headers required.
 */
#include <dlfcn.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef void *EGLDisplay;
typedef void *EGLConfig;
typedef void *EGLContext;
typedef void *EGLSurface;
typedef unsigned int EGLenum;
typedef int EGLint;
typedef int EGLBoolean;

#define EGL_FALSE 0
#define EGL_TRUE 1
#define EGL_DEFAULT_DISPLAY ((void *)0)
#define EGL_NO_DISPLAY ((EGLDisplay)0)
#define EGL_NO_CONTEXT ((EGLContext)0)
#define EGL_NO_SURFACE ((EGLSurface)0)
#define EGL_OPENGL_ES_API 0x30A0
#define EGL_RENDERABLE_TYPE 0x3040
#define EGL_OPENGL_ES2_BIT 0x0004
#define EGL_SURFACE_TYPE 0x3033
#define EGL_PBUFFER_BIT 0x0001
#define EGL_NONE 0x3038
#define EGL_CONTEXT_CLIENT_VERSION 0x3098
#define EGL_WIDTH 0x3057
#define EGL_HEIGHT 0x3056
#define EGL_EXTENSIONS 0x3055

#define GL_COLOR_BUFFER_BIT 0x00004000
#define GL_RGBA 0x1908
#define GL_UNSIGNED_BYTE 0x1401

static int fail;
static void ok(const char *n) { printf("ok %s\n", n); }
static void bad(const char *n, const char *why) {
	fprintf(stderr, "FAIL %s: %s\n", n, why);
	fail = 1;
}

int main(int argc, char **argv) {
	const char *lib = argc > 1 ? argv[1] : "libEGL.dylib";
	void *handle = dlopen(lib, RTLD_LAZY | RTLD_LOCAL);
	if (!handle) {
		bad("dlopen", dlerror());
		return 1;
	}
	printf("provider_lib %s\n", lib);

	EGLDisplay (*eglGetDisplay)(void *) = dlsym(handle, "eglGetDisplay");
	EGLBoolean (*eglInitialize)(EGLDisplay, EGLint *, EGLint *) = dlsym(handle, "eglInitialize");
	const char *(*eglQueryString)(EGLDisplay, EGLint) = dlsym(handle, "eglQueryString");
	EGLBoolean (*eglBindAPI)(EGLenum) = dlsym(handle, "eglBindAPI");
	EGLBoolean (*eglChooseConfig)(EGLDisplay, const EGLint *, EGLConfig *, EGLint, EGLint *) =
		dlsym(handle, "eglChooseConfig");
	EGLContext (*eglCreateContext)(EGLDisplay, EGLConfig, EGLContext, const EGLint *) =
		dlsym(handle, "eglCreateContext");
	EGLSurface (*eglCreatePbufferSurface)(EGLDisplay, EGLConfig, const EGLint *) =
		dlsym(handle, "eglCreatePbufferSurface");
	EGLBoolean (*eglMakeCurrent)(EGLDisplay, EGLSurface, EGLSurface, EGLContext) =
		dlsym(handle, "eglMakeCurrent");
	EGLBoolean (*eglDestroyContext)(EGLDisplay, EGLContext) = dlsym(handle, "eglDestroyContext");
	EGLBoolean (*eglDestroySurface)(EGLDisplay, EGLSurface) = dlsym(handle, "eglDestroySurface");
	EGLBoolean (*eglTerminate)(EGLDisplay) = dlsym(handle, "eglTerminate");
	EGLint (*eglGetError)(void) = dlsym(handle, "eglGetError");

	void *gles = dlopen("libGLESv2.dylib", RTLD_LAZY | RTLD_LOCAL);
	if (!gles) {
		char path[512];
		snprintf(path, sizeof path, "%s/../libGLESv2.dylib", lib);
		gles = dlopen(path, RTLD_LAZY | RTLD_LOCAL);
	}
	if (!gles) {
		bad("dlopen_gles", dlerror());
		return 1;
	}
	void (*glClearColor)(float, float, float, float) = dlsym(gles, "glClearColor");
	void (*glClear)(unsigned int) = dlsym(gles, "glClear");
	void (*glReadPixels)(int, int, int, int, unsigned int, unsigned int, void *) =
		dlsym(gles, "glReadPixels");
	void (*glFinish)(void) = dlsym(gles, "glFinish");

	if (!eglGetDisplay || !eglInitialize || !eglBindAPI || !eglChooseConfig || !eglCreateContext ||
	    !eglCreatePbufferSurface || !eglMakeCurrent || !eglDestroyContext || !eglDestroySurface ||
	    !eglTerminate || !glClearColor || !glClear || !glReadPixels || !glFinish) {
		bad("resolve", "missing entry point");
		return 1;
	}

	EGLDisplay dpy = eglGetDisplay(EGL_DEFAULT_DISPLAY);
	if (dpy == EGL_NO_DISPLAY) {
		bad("eglGetDisplay", "no display");
		return 1;
	}
	EGLint maj = 0, min = 0;
	if (!eglInitialize(dpy, &maj, &min)) {
		fprintf(stderr, "egl error %#x\n", eglGetError ? eglGetError() : -1);
		bad("eglInitialize", "failed");
		return 1;
	}
	printf("egl_version %d.%d\n", maj, min);
	ok("egl_initialize");
	if (eglQueryString) {
		const char *ext = eglQueryString(dpy, EGL_EXTENSIONS);
		if (ext)
			printf("egl_extensions %s\n", ext);
	}
	if (!eglBindAPI(EGL_OPENGL_ES_API)) {
		bad("eglBindAPI", "failed");
		return 1;
	}
	EGLint attrs[] = { EGL_RENDERABLE_TYPE, EGL_OPENGL_ES2_BIT, EGL_SURFACE_TYPE, EGL_PBUFFER_BIT,
		EGL_NONE };
	EGLConfig cfg;
	EGLint n = 0;
	if (!eglChooseConfig(dpy, attrs, &cfg, 1, &n) || n < 1) {
		bad("eglChooseConfig", "no config");
		return 1;
	}
	ok("egl_choose_config");
	EGLint ctx_attr[] = { EGL_CONTEXT_CLIENT_VERSION, 2, EGL_NONE };
	EGLContext ctx = eglCreateContext(dpy, cfg, EGL_NO_CONTEXT, ctx_attr);
	if (ctx == EGL_NO_CONTEXT) {
		bad("eglCreateContext", "failed");
		return 1;
	}
	EGLint pb[] = { EGL_WIDTH, 4, EGL_HEIGHT, 4, EGL_NONE };
	EGLSurface surf = eglCreatePbufferSurface(dpy, cfg, pb);
	if (surf == EGL_NO_SURFACE) {
		bad("eglCreatePbufferSurface", "failed");
		return 1;
	}
	if (!eglMakeCurrent(dpy, surf, surf, ctx)) {
		bad("eglMakeCurrent", "failed");
		return 1;
	}
	ok("egl_pbuffer_current");
	glClearColor(0.25f, 0.5f, 0.75f, 1.f);
	glClear(GL_COLOR_BUFFER_BIT);
	glFinish();
	unsigned char px[4];
	glReadPixels(0, 0, 1, 1, GL_RGBA, GL_UNSIGNED_BYTE, px);
	if (px[0] == 0 && px[1] == 0 && px[2] == 0)
		bad("read_pixels", "unexpected black");
	else
		ok("read_pixels");
	printf("pixel_rgba %u %u %u %u\n", px[0], px[1], px[2], px[3]);
	eglMakeCurrent(dpy, EGL_NO_SURFACE, EGL_NO_SURFACE, EGL_NO_CONTEXT);
	eglDestroySurface(dpy, surf);
	eglDestroyContext(dpy, ctx);
	eglTerminate(dpy);
	ok("egl_teardown");
	dlclose(gles);
	dlclose(handle);
	if (fail)
		return 1;
	printf("egl-capability-probe: pass\n");
	return 0;
}