#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <xkbcommon/xkbcommon.h>
#include <mach-o/dyld.h>

static int one_layout(struct xkb_context *ctx, const char *layout, xkb_keysym_t expect) {
    struct xkb_rule_names names = {
        .rules = "evdev",
        .model = "pc105",
        .layout = layout,
    };
    struct xkb_keymap *keymap = xkb_keymap_new_from_names(ctx, &names, XKB_KEYMAP_COMPILE_NO_FLAGS);
    if (!keymap) {
        fprintf(stderr, "keymap failed %s\n", layout);
        return 1;
    }
    struct xkb_state *state = xkb_state_new(keymap);
    if (!state) {
        fprintf(stderr, "state failed %s\n", layout);
        xkb_keymap_unref(keymap);
        return 1;
    }
    xkb_keysym_t sym = xkb_state_key_get_one_sym(state, 38);
    printf("layout %s sym %#x\n", layout, sym);
    xkb_state_unref(state);
    xkb_keymap_unref(keymap);
    return sym != expect;
}

int main(void) {
    for (uint32_t i = 0; i < _dyld_image_count(); i++) {
        const char *name = _dyld_get_image_name(i);
        if (name && strstr(name, "libxkbcommon")) {
            printf("loaded %s\n", name);
        }
    }
    int expect_fail = getenv("XKB_EXPECT_FAIL") != NULL;
    enum xkb_context_flags flags = expect_fail ? XKB_CONTEXT_NO_DEFAULT_INCLUDES : XKB_CONTEXT_NO_FLAGS;
    struct xkb_context *ctx = xkb_context_new(flags);
    if (!ctx) {
        fprintf(stderr, "context failed\n");
        return 1;
    }
    if (expect_fail) {
        const char *root = getenv("XKB_CONFIG_ROOT");
        if (!root || !xkb_context_include_path_append(ctx, root)) {
            fprintf(stderr, "invalid include path rejected\n");
            xkb_context_unref(ctx);
            return 0;
        }
    }
    int failed = one_layout(ctx, "us", XKB_KEY_a);
    if (!expect_fail) {
        failed |= one_layout(ctx, "de", XKB_KEY_a);
        failed |= one_layout(ctx, "fr", XKB_KEY_q);
    }
    xkb_context_unref(ctx);
    if (expect_fail) {
        return failed ? 0 : 2;
    }
    return failed;
}
