#include <errno.h>
#include <stdio.h>
#include <sys/socket.h>
#include <sys/wait.h>
#include <unistd.h>
#include <wayland-client.h>
int main(void) {
	int sv[2];
	pid_t pid;
	if (socketpair(AF_UNIX, SOCK_STREAM, 0, sv) < 0) return 1;
	pid = fork();
	if (pid < 0) return 1;
	if (pid == 0) {
		struct wl_display *d;
		char b = 'x';
		close(sv[0]);
		d = wl_display_connect_to_fd(sv[1]);
		if (!d) return 3;
		usleep(200000);
		for (int i = 0; i < 8; i++) {
			ssize_t n = write(wl_display_get_fd(d), &b, 1);
			if (n < 0) {
				fprintf(stderr, "write errno=%d\n", errno);
				return errno == EPIPE ? 0 : 4;
			}
		}
		fprintf(stderr, "write never failed\n");
		return 6;
	}
	close(sv[1]);
	usleep(50000);
	close(sv[0]);
	int st = 0;
	waitpid(pid, &st, 0);
	if (WIFSIGNALED(st)) {
		fprintf(stderr, "child signal %d\n", WTERMSIG(st));
		return 5;
	}
	fprintf(stderr, "child exit %d\n", WEXITSTATUS(st));
	return WEXITSTATUS(st);
}
