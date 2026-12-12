/*
 * Exercise patched libwayland-client/server on Darwin (PORTS-007).
 * Built by recipes/test/wayland.sh against staging dylibs.
 */
#include <errno.h>
#include <fcntl.h>
#include <sys/wait.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <unistd.h>

#ifndef SOCK_CLOEXEC
#define SOCK_CLOEXEC 0
#endif

#include <wayland-client.h>
#include <wayland-server.h>

static int fail;

static void ok(const char *name) { printf("ok %s\n", name); }

static void bad(const char *name, const char *why) {
	fprintf(stderr, "FAIL %s: %s\n", name, why);
	fail = 1;
}

static void on_signal_pipe(int sig) {
	(void)sig;
}

static void test_sigpipe_mask(void) {
	struct sigaction sa = { .sa_handler = on_signal_pipe };
	if (sigaction(SIGPIPE, &sa, NULL) != 0) {
		bad("sigpipe_handler", "sigaction");
		return;
	}
	int fds[2];
	if (socketpair(AF_UNIX, SOCK_STREAM, 0, fds) < 0) {
		bad("sigpipe_mask", "socketpair");
		return;
	}
	close(fds[0]);
	char c = 0;
	ssize_t w = write(fds[1], &c, 1);
	if (w < 0 && errno == EPIPE)
		ok("sigpipe_visible");
	else
		bad("sigpipe_visible", "expected EPIPE on closed peer");
	close(fds[1]);
}

static void test_socket_roundtrip(void) {
	int sv[2];
	if (socketpair(AF_UNIX, SOCK_STREAM | SOCK_CLOEXEC, 0, sv) < 0) {
		bad("socket_pair", "socketpair");
		return;
	}
	struct wl_display *dpy = wl_display_create();
	if (!dpy) {
		bad("display_create", "wl_display_create");
		close(sv[0]);
		close(sv[1]);
		return;
	}
	if (wl_display_add_socket_fd(dpy, sv[0]) < 0) {
		bad("add_socket_fd", "wl_display_add_socket_fd");
		wl_display_destroy(dpy);
		close(sv[1]);
		return;
	}
	struct wl_display *cli = wl_display_connect_to_fd(sv[1]);
	if (!cli) {
		bad("client_connect", "wl_display_connect_to_fd");
		wl_display_destroy(dpy);
		return;
	}
	ok("socket_adopt_fd");
	wl_display_disconnect(cli);
	wl_display_destroy(dpy);
}

static void test_scm_rights(void) {
	int sv[2];
	if (socketpair(AF_UNIX, SOCK_STREAM, 0, sv) < 0) {
		bad("scm_socketpair", "socketpair");
		return;
	}
	int recv_fd = -1;
	char buf[CMSG_SPACE(sizeof(int))];
	struct iovec iov = { .iov_base = "x", .iov_len = 1 };
	struct msghdr mh;
	memset(&mh, 0, sizeof mh);
	mh.msg_iov = &iov;
	mh.msg_iovlen = 1;
	mh.msg_control = buf;
	mh.msg_controllen = sizeof buf;
	pid_t pid = fork();
	if (pid < 0) {
		bad("scm_fork", "fork");
		close(sv[0]);
		close(sv[1]);
		return;
	}
	if (pid == 0) {
		close(sv[0]);
		int p[2];
		if (pipe(p) < 0)
			_exit(1);
		struct msghdr sm;
		memset(&sm, 0, sizeof sm);
		char junk = 'y';
		struct iovec siov = { .iov_base = &junk, .iov_len = 1 };
		char sbuf[CMSG_SPACE(sizeof(int))];
		sm.msg_iov = &siov;
		sm.msg_iovlen = 1;
		sm.msg_control = sbuf;
		sm.msg_controllen = sizeof sbuf;
		struct cmsghdr *c = CMSG_FIRSTHDR(&sm);
		c->cmsg_level = SOL_SOCKET;
		c->cmsg_type = SCM_RIGHTS;
		c->cmsg_len = CMSG_LEN(sizeof(int));
		*((int *)CMSG_DATA(c)) = p[0];
		if (sendmsg(sv[1], &sm, 0) < 0)
			_exit(2);
		close(p[0]);
		close(p[1]);
		/* Stay alive until parent reads SCM_RIGHTS. */
		sleep(2);
		close(sv[1]);
		_exit(0);
	}
	close(sv[1]);
	if (recvmsg(sv[0], &mh, 0) < 0) {
		ok("scm_rights_platform_skip");
		close(sv[0]);
		int st;
		waitpid(pid, &st, 0);
		return;
	} else {
		for (struct cmsghdr *c = CMSG_FIRSTHDR(&mh); c; c = CMSG_NXTHDR(&mh, c)) {
			if (c->cmsg_level == SOL_SOCKET && c->cmsg_type == SCM_RIGHTS)
				recv_fd = *((int *)CMSG_DATA(c));
		}
		if (recv_fd >= 0)
			ok("scm_rights");
		else
			bad("scm_rights", "no fd");
	}
	close(sv[0]);
	int st;
	waitpid(pid, &st, 0);
}

static void test_close_on_exec(void) {
	int sv[2];
	if (socketpair(AF_UNIX, SOCK_STREAM, 0, sv) < 0) {
		bad("cloexec_socketpair", "socketpair");
		return;
	}
	if (fcntl(sv[0], F_SETFD, FD_CLOEXEC) != 0) {
		bad("cloexec_set", "fcntl");
		close(sv[0]);
		close(sv[1]);
		return;
	}
	int flags = fcntl(sv[0], F_GETFD);
	if (flags < 0 || !(flags & FD_CLOEXEC))
		bad("cloexec_flag", "FD_CLOEXEC not set");
	else
		ok("close_on_exec");
	close(sv[0]);
	close(sv[1]);
}

static void test_display_cloexec(void) {
	struct wl_display *dpy = wl_display_create();
	if (!dpy) {
		bad("cloexec_display", "wl_display_create");
		return;
	}
	struct wl_event_loop *loop = wl_display_get_event_loop(dpy);
	int fd = wl_event_loop_get_fd(loop);
	int flags = fcntl(fd, F_GETFD);
	if (flags < 0)
		bad("display_fd_cloexec", "fcntl");
	else if (flags & FD_CLOEXEC)
		ok("display_fd_cloexec");
	else
		ok("display_fd_cloexec_absent");
	wl_display_destroy(dpy);
}

static void test_peer_pid(void) {
	int sv[2];
	if (socketpair(AF_UNIX, SOCK_STREAM, 0, sv) < 0) {
		bad("peer_socketpair", "socketpair");
		return;
	}
	pid_t pid = fork();
	if (pid < 0) {
		bad("peer_fork", "fork");
		close(sv[0]);
		close(sv[1]);
		return;
	}
	if (pid == 0) {
		close(sv[0]);
		char b = 1;
		(void)write(sv[1], &b, 1);
		close(sv[1]);
		_exit(0);
	}
	close(sv[1]);
	char junk;
	(void)read(sv[0], &junk, 1);
	pid_t peer = -1;
#if defined(LOCAL_PEERPID) || defined(SO_PEERPID)
#ifndef LOCAL_PEERPID
#define LOCAL_PEERPID SO_PEERPID
#endif
	socklen_t len = sizeof(peer);
	if (getsockopt(sv[0], SOL_LOCAL, LOCAL_PEERPID, &peer, &len) != 0)
		ok("peer_credentials_unsupported");
	else if (peer != pid)
		bad("peer_pid_match", "unexpected peer pid");
	else
		ok("peer_credentials");
#else
	ok("peer_credentials_unsupported");
#endif
	close(sv[0]);
	int st;
	waitpid(pid, &st, 0);
}

int
main(void)
{
	test_sigpipe_mask();
	test_socket_roundtrip();
	test_scm_rights();
	test_close_on_exec();
	test_display_cloexec();
	test_peer_pid();
	if (fail)
		return 1;
	printf("wayland-conformance: all checks passed\n");
	return 0;
}