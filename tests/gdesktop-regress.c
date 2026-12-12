#include <gio/gdesktopappinfo.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

extern char *_g_unix_content_type_unalias (const char *type);

static int fail;

static void expect(int cond, const char *msg) {
  if (!cond) { fprintf(stderr, "FAIL %s\n", msg); fail = 1; }
  else printf("ok %s\n", msg);
}

int main(void) {
  const char *home = getenv("XDG_DATA_HOME");
  char *alias;
  char *unknown;
  GDesktopAppInfo *info;
  GDesktopAppInfo *by_id;
  GError *err = NULL;
  char path[1024];

  expect(home != NULL, "XDG_DATA_HOME set");
  alias = _g_unix_content_type_unalias("application/x-ports-alias");
  unknown = _g_unix_content_type_unalias("application/x-ports-unknown");
  expect(alias && strcmp(alias, "text/plain") == 0, "alias maps to text/plain");
  expect(unknown && strcmp(unknown, "application/x-ports-unknown") == 0, "unknown type unchanged");
  g_free(alias);
  g_free(unknown);

  snprintf(path, sizeof path, "%s/applications/ports-hello.desktop", home);
  info = g_desktop_app_info_new_from_filename(path);
  expect(info != NULL, "parse valid desktop file");
  if (info) {
    expect(strcmp(g_app_info_get_name(G_APP_INFO(info)), "Ports Hello") == 0, "name");
    expect(strcmp(g_app_info_get_executable(G_APP_INFO(info)), "/tmp/ports-marker.sh") == 0, "executable");
  }
  by_id = g_desktop_app_info_new("ports-hello.desktop");
  expect(by_id != NULL, "discover by id");
  info = g_desktop_app_info_new_from_filename("/tmp/ports-malformed.desktop");
  expect(info == NULL, "reject malformed desktop file");

  unsetenv("GIO_LAUNCH_DESKTOP");
  by_id = g_desktop_app_info_new("ports-hello.desktop");
  if (!by_id || !g_app_info_launch(G_APP_INFO(by_id), NULL, NULL, &err)) {
    fprintf(stderr, "launch: %s\n", err ? err->message : "fail");
    fail = 1;
  } else {
    int i;
    printf("ok launch returned\n");
    for (i = 0; i < 50; i++) {
      FILE *proof = fopen("/tmp/ports-launch-proof", "r");
      if (proof) {
        char buf[128];
        if (fgets(buf, sizeof buf, proof))
          printf("ok child wrote: %s", buf);
        else
          expect(0, "child wrote proof");
        fclose(proof);
        break;
      }
      g_usleep(20 * 1000);
    }
    expect(g_file_test("/tmp/ports-launch-proof", G_FILE_TEST_EXISTS), "child executed");
  }
  return fail;
}
