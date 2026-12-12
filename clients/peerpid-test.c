#define _DARWIN_C_SOURCE
#include <errno.h>
#include <signal.h>
#include <stdio.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/ucred.h>
#include <sys/un.h>
#include <unistd.h>
int main(void) {
	int sv[2];
	if (socketpair(AF_UNIX, SOCK_STREAM, 0, sv) < 0) return 1;
	pid_t child = fork();
	if (child == 0) { close(sv[0]); pause(); return 0; }
	close(sv[1]);
	usleep(100000);
	pid_t got = 0;
	socklen_t len = sizeof got;
	int rc = getsockopt(sv[0], SOL_LOCAL, LOCAL_PEERPID, &got, &len);
	uid_t uid = 0; gid_t gid = 0;
	int eid = getpeereid(sv[0], &uid, &gid);
	struct xucred xu; socklen_t xl = sizeof xu;
	int cr = getsockopt(sv[0], SOL_LOCAL, LOCAL_PEERCRED, &xu, &xl);
	fprintf(stderr, "peerpid rc=%d errno=%d got=%d child=%d len=%u\n", rc, errno, (int)got, (int)child, len);
	fprintf(stderr, "getpeereid rc=%d uid=%d gid=%d\n", eid, (int)uid, (int)gid);
	fprintf(stderr, "xucred rc=%d errno=%d version=%u uid=%d\n", cr, errno, cr ? 0 : xu.cr_version, cr ? -1 : (int)xu.cr_uid);
	kill(child, 9);
	fprintf(stderr, "socketpair_match=%d\n", rc == 0 && got == child);

	char path[] = "/tmp/wawona-peerpid-test.sock";
	unlink(path);
	int lst = socket(AF_UNIX, SOCK_STREAM, 0);
	struct sockaddr_un addr;
	memset(&addr, 0, sizeof addr);
	addr.sun_family = AF_UNIX;
	snprintf(addr.sun_path, sizeof addr.sun_path, "%s", path);
	if (bind(lst, (struct sockaddr *)&addr, sizeof addr) < 0) return 3;
	listen(lst, 1);
	pid_t c2 = fork();
	if (c2 == 0) {
		int c = socket(AF_UNIX, SOCK_STREAM, 0);
		connect(c, (struct sockaddr *)&addr, sizeof addr);
		pause();
		return 0;
	}
	int acc = accept(lst, NULL, NULL);
	pid_t got2 = 0;
	socklen_t l2 = sizeof got2;
	errno = 0;
	int rc2 = getsockopt(acc, SOL_LOCAL, LOCAL_PEERPID, &got2, &l2);
	fprintf(stderr, "accept peerpid rc=%d errno=%d got=%d child=%d\n", rc2, errno, (int)got2, (int)c2);
	kill(c2, 9);
	close(acc);
	unlink(path);
	return (rc2 == 0 && got2 == c2) ? 0 : 4;
}
