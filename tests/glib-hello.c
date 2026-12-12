#include <glib.h>
int main(void) {
	g_print("glib %u.%u.%u\n", glib_major_version, glib_minor_version, glib_micro_version);
	return g_strcmp0("a", "a") == 0 ? 0 : 1;
}
