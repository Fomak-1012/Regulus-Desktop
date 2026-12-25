// 仅给隔离宿主使用。Sway 1.11 默认选 v5，嵌套的 Aquamarine 0.10 请求 v6。
#define _GNU_SOURCE
#include <dlfcn.h>
#include <stdint.h>
struct wlr_xdg_shell;
struct wl_display;
struct wlr_xdg_shell *wlr_xdg_shell_create(struct wl_display *display, uint32_t version) {
    typeof(&wlr_xdg_shell_create) create = dlsym(RTLD_NEXT, "wlr_xdg_shell_create");
    return create(display, version == 5 ? 6 : version);
}
