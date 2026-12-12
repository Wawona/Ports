#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <time.h>
#include <unistd.h>
#include <wayland-client.h>
#include "xdg-shell-client-protocol.h"

#define BOUND_MS 8000
#define SLICE_MS 100

struct state {
	struct wl_display *display;
	struct wl_registry *registry;
	struct wl_compositor *compositor;
	struct wl_shm *shm;
	struct xdg_wm_base *wm_base;
	struct wl_surface *surface;
	struct xdg_surface *xdg_surface;
	struct xdg_toplevel *toplevel;
	int shm_fmt;
	int configured;
	int acks;
	int closed;
	int width;
	int height;
	uint32_t last_serial;
	struct wl_buffer *buffers[2];
	void *maps[2];
	int fds[2];
	size_t map_size;
	int front;
	int attaches;
	int releases;
	int frame_callbacks;
	int frame_pending;
};

static int64_t now_ms(void)
{
	struct timespec ts;
	clock_gettime(CLOCK_MONOTONIC, &ts);
	return (int64_t)ts.tv_sec * 1000 + ts.tv_nsec / 1000000;
}

static void shm_format(void *data, struct wl_shm *shm, uint32_t format)
{
	struct state *st = data;
	(void)shm;
	if (st->shm_fmt < 0 &&
	    (format == WL_SHM_FORMAT_XRGB8888 || format == WL_SHM_FORMAT_ARGB8888))
		st->shm_fmt = (int)format;
	fprintf(stderr, "shm_format %u\n", format);
}

static const struct wl_shm_listener shm_listener = { shm_format };

static void xdg_wm_base_ping(void *data, struct xdg_wm_base *wm, uint32_t serial)
{
	(void)data;
	xdg_wm_base_pong(wm, serial);
	fprintf(stderr, "pong %u\n", serial);
}

static const struct xdg_wm_base_listener wm_base_listener = { xdg_wm_base_ping };

static void registry_global(void *data, struct wl_registry *reg, uint32_t name,
			    const char *iface, uint32_t version)
{
	struct state *st = data;
	if (strcmp(iface, wl_compositor_interface.name) == 0) {
		st->compositor = wl_registry_bind(reg, name, &wl_compositor_interface,
						  version < 4 ? version : 4);
	} else if (strcmp(iface, wl_shm_interface.name) == 0) {
		st->shm = wl_registry_bind(reg, name, &wl_shm_interface, 1);
		wl_shm_add_listener(st->shm, &shm_listener, st);
	} else if (strcmp(iface, xdg_wm_base_interface.name) == 0) {
		st->wm_base = wl_registry_bind(reg, name, &xdg_wm_base_interface, 1);
		xdg_wm_base_add_listener(st->wm_base, &wm_base_listener, st);
	}
}

static void registry_remove(void *data, struct wl_registry *reg, uint32_t name)
{
	(void)data;
	(void)reg;
	(void)name;
}

static const struct wl_registry_listener registry_listener = {
	registry_global, registry_remove
};

static void buffer_release(void *data, struct wl_buffer *buffer)
{
	struct state *st = data;
	(void)buffer;
	st->releases++;
	fprintf(stderr, "buffer_release %d\n", st->releases);
}

static const struct wl_buffer_listener buffer_listener = { buffer_release };

static void frame_done(void *data, struct wl_callback *cb, uint32_t time)
{
	struct state *st = data;
	wl_callback_destroy(cb);
	st->frame_pending = 0;
	st->frame_callbacks++;
	fprintf(stderr, "frame_callback time=%u count=%d\n", time, st->frame_callbacks);
}

static const struct wl_callback_listener frame_listener = { frame_done };

static int create_pool(struct state *st, int width, int height)
{
	size_t stride = (size_t)width * 4;
	size_t one = stride * (size_t)height;
	size_t bytes;
	int fd;
	void *map;
	struct wl_shm_pool *pool;
	char name[64];

	if (width <= 0 || height <= 0 || stride / 4 != (size_t)width)
		return -1;
	if (one / stride != (size_t)height)
		return -1;
	if (one > (SIZE_MAX / 2))
		return -1;
	bytes = one * 2;

	snprintf(name, sizeof name, "/wawona-shm-%d", getpid());
	fd = shm_open(name, O_RDWR | O_CREAT | O_EXCL, 0600);
	if (fd < 0)
		return -1;
	shm_unlink(name);
	if (ftruncate(fd, (off_t)bytes) < 0) {
		close(fd);
		return -1;
	}
	map = mmap(NULL, bytes, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
	if (map == MAP_FAILED) {
		close(fd);
		return -1;
	}
	pool = wl_shm_create_pool(st->shm, fd, (int32_t)bytes);
	for (int i = 0; i < 2; i++) {
		st->buffers[i] = wl_shm_pool_create_buffer(pool, (int32_t)(one * (size_t)i),
							   width, height, (int32_t)stride,
							   (uint32_t)st->shm_fmt);
		wl_buffer_add_listener(st->buffers[i], &buffer_listener, st);
		st->maps[i] = (char *)map + one * (size_t)i;
		st->fds[i] = fd;
	}
	wl_shm_pool_destroy(pool);
	st->map_size = bytes;
	st->width = width;
	st->height = height;
	return 0;
}

static void paint(struct state *st, int index)
{
	uint32_t *px = st->maps[index];
	int w = st->width;
	int h = st->height;
	for (int y = 0; y < h; y++) {
		for (int x = 0; x < w; x++) {
			int on = ((x / 32) ^ (y / 32)) & 1;
			px[y * w + x] = on ? 0xff20c060 : 0xff2030c0;
		}
	}
}

static void present(struct state *st)
{
	int i = st->front;
	struct wl_callback *cb;

	paint(st, i);
	cb = wl_surface_frame(st->surface);
	wl_callback_add_listener(cb, &frame_listener, st);
	st->frame_pending = 1;
	wl_surface_attach(st->surface, st->buffers[i], 0, 0);
	wl_surface_damage_buffer(st->surface, 0, 0, st->width, st->height);
	wl_surface_commit(st->surface);
	st->attaches++;
	st->front ^= 1;
	fprintf(stderr, "commit %d %dx%d\n", st->attaches, st->width, st->height);
}

static void xdg_surface_configure(void *data, struct xdg_surface *surf, uint32_t serial)
{
	struct state *st = data;
	xdg_surface_ack_configure(surf, serial);
	st->last_serial = serial;
	st->configured = 1;
	st->acks++;
	fprintf(stderr, "ack_configure %u count=%d\n", serial, st->acks);
	if (st->width <= 0 || st->height <= 0) {
		st->width = 320;
		st->height = 200;
	}
	if (!st->buffers[0]) {
		if (create_pool(st, st->width, st->height) < 0) {
			fprintf(stderr, "shm pool failed: %s\n", strerror(errno));
			st->closed = 1;
			return;
		}
	}
	if (st->attaches == 0)
		present(st);
	wl_display_flush(st->display);
}

static const struct xdg_surface_listener xdg_surface_listener = { xdg_surface_configure };

static void toplevel_configure(void *data, struct xdg_toplevel *top, int32_t w, int32_t h,
			       struct wl_array *states)
{
	struct state *st = data;
	(void)top;
	(void)states;
	fprintf(stderr, "toplevel_configure %d %d\n", w, h);
	if (w > 0 && h > 0 && (w != st->width || h != st->height) && st->buffers[0]) {
		fprintf(stderr, "resize requested; keeping first buffer size\n");
	} else if (w > 0 && h > 0) {
		st->width = w;
		st->height = h;
	}
}

static void toplevel_close(void *data, struct xdg_toplevel *top)
{
	struct state *st = data;
	(void)top;
	st->closed = 1;
	fprintf(stderr, "toplevel_close\n");
}

static void toplevel_configure_bounds(void *data, struct xdg_toplevel *top, int32_t w, int32_t h)
{
	(void)data;
	(void)top;
	fprintf(stderr, "configure_bounds %d %d\n", w, h);
}

static void toplevel_wm_capabilities(void *data, struct xdg_toplevel *top, struct wl_array *caps)
{
	(void)data;
	(void)top;
	(void)caps;
	fprintf(stderr, "wm_capabilities\n");
}

static const struct xdg_toplevel_listener toplevel_listener = {
	toplevel_configure,
	toplevel_close,
	toplevel_configure_bounds,
	toplevel_wm_capabilities,
};

/* One slice of the display. 0 = timeout, >0 = dispatched, <0 = error. */
static int dispatch_slice(struct state *st, int timeout_ms)
{
	struct pollfd pfd;
	int rc;

	while (wl_display_prepare_read(st->display) != 0) {
		if (wl_display_dispatch_pending(st->display) < 0)
			return -1;
	}
	if (wl_display_flush(st->display) < 0 && errno != EAGAIN) {
		wl_display_cancel_read(st->display);
		return -1;
	}
	pfd.fd = wl_display_get_fd(st->display);
	pfd.events = POLLIN;
	pfd.revents = 0;
	rc = poll(&pfd, 1, timeout_ms);
	if (rc > 0) {
		if (wl_display_read_events(st->display) < 0)
			return -1;
		return wl_display_dispatch_pending(st->display);
	}
	wl_display_cancel_read(st->display);
	if (rc == 0)
		return 0;
	return -1;
}

int main(void)
{
	struct state st;
	int64_t deadline;
	int protocol_lifecycle_passed;
	int rc = 0;

	memset(&st, 0, sizeof st);
	st.shm_fmt = -1;
	st.width = 320;
	st.height = 200;
	st.fds[0] = -1;
	st.fds[1] = -1;

	fprintf(stderr, "shm-window bound_ms=%d\n", BOUND_MS);

	st.display = wl_display_connect(NULL);
	if (!st.display) {
		perror("wl_display_connect");
		return 1;
	}
	st.registry = wl_display_get_registry(st.display);
	wl_registry_add_listener(st.registry, &registry_listener, &st);
	wl_display_roundtrip(st.display);
	wl_display_roundtrip(st.display);
	if (!st.compositor || !st.shm || !st.wm_base || st.shm_fmt < 0) {
		fprintf(stderr, "missing global compositor=%p shm=%p wm=%p fmt=%d\n",
			(void *)st.compositor, (void *)st.shm, (void *)st.wm_base, st.shm_fmt);
		wl_display_disconnect(st.display);
		return 1;
	}
	fprintf(stderr, "using shm format %d\n", st.shm_fmt);

	st.surface = wl_compositor_create_surface(st.compositor);
	st.xdg_surface = xdg_wm_base_get_xdg_surface(st.wm_base, st.surface);
	xdg_surface_add_listener(st.xdg_surface, &xdg_surface_listener, &st);
	st.toplevel = xdg_surface_get_toplevel(st.xdg_surface);
	xdg_toplevel_add_listener(st.toplevel, &toplevel_listener, &st);
	xdg_toplevel_set_title(st.toplevel, "Wawona Darwin shm");
	wl_surface_commit(st.surface);
	wl_display_flush(st.display);

	deadline = now_ms() + BOUND_MS;
	while (!st.closed && now_ms() < deadline) {
		int left = (int)(deadline - now_ms());
		if (left > SLICE_MS)
			left = SLICE_MS;
		if (left < 1)
			left = 1;
		if (dispatch_slice(&st, left) < 0) {
			fprintf(stderr, "dispatch error: %s\n", strerror(errno));
			rc = 1;
			break;
		}
		/* A displayed buffer may stay unreleased. Submit the next frame
		 * after the frame callback, then the previous buffer can be released. */
		if (st.configured && !st.frame_pending && st.attaches < 3
		    && st.frame_callbacks == st.attaches)
			present(&st);
		if (st.frame_callbacks >= 2 && st.releases >= 1)
			break;
	}

	protocol_lifecycle_passed = st.acks >= 1 && st.frame_callbacks >= 2 && st.releases >= 1;
	fprintf(stderr,
		"exit attaches=%d releases=%d acks=%d frame_callbacks=%d configured=%d serial=%u protocol_lifecycle_passed=%d visible_native_presentation=0\n",
		st.attaches, st.releases, st.acks, st.frame_callbacks, st.configured,
		st.last_serial, protocol_lifecycle_passed);
	wl_display_disconnect(st.display);
	if (rc != 0)
		return rc;
	return protocol_lifecycle_passed ? 0 : 2;
}
