// 隔离合成器的常驻指针与键盘。不带参数时作为服务运行，带参数时把指令交给它并等待完成。
//   input "m 700 400" c "k super+space" "t keyan" "w 200" "g 900 400 300"
// m 移动  g 匀速滑到(毫秒)  d/u/c 按下/松开/点击  s 滚动  k 击键组合  K/R 按住/松开  t 输入英文  w 等待
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <linux/input-event-codes.h>
#include <poll.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>
#include <xkbcommon/xkbcommon.h>
#include "keyboard.h"
#include "pointer.h"

static struct wl_display *display;
static struct zwlr_virtual_pointer_manager_v1 *pointers;
static struct zwp_virtual_keyboard_manager_v1 *keyboards;
static struct wl_seat *seat;
static struct zwlr_virtual_pointer_v1 *mouse;
static struct zwp_virtual_keyboard_v1 *board;
static struct xkb_state *state;
static double px = 720, py = 450;
static int width = 1440, height = 900;

static void add(void *data, struct wl_registry *reg, uint32_t name, const char *iface, uint32_t ver) {
    if (!strcmp(iface, zwlr_virtual_pointer_manager_v1_interface.name))
        pointers = wl_registry_bind(reg, name, &zwlr_virtual_pointer_manager_v1_interface, 1);
    else if (!strcmp(iface, zwp_virtual_keyboard_manager_v1_interface.name))
        keyboards = wl_registry_bind(reg, name, &zwp_virtual_keyboard_manager_v1_interface, 1);
    else if (!strcmp(iface, wl_seat_interface.name))
        seat = wl_registry_bind(reg, name, &wl_seat_interface, 1);
}
static void gone(void *data, struct wl_registry *reg, uint32_t name) {}

static uint32_t now(void) {
    struct timespec t;
    clock_gettime(CLOCK_MONOTONIC, &t);
    return t.tv_sec * 1000 + t.tv_nsec / 1000000;
}

// 等待期间继续处理协议消息
static void rest(int ms) {
    const uint32_t end = now() + ms;
    for (;;) {
        wl_display_dispatch_pending(display);
        wl_display_flush(display);
        const int left = (int)(end - now());
        if (left <= 0)
            return;
        struct pollfd p = {wl_display_get_fd(display), POLLIN, 0};
        if (poll(&p, 1, left) > 0 && wl_display_dispatch(display) < 0)
            exit(0);
    }
}

static const struct { const char *name; int code; } names[] = {
    {"esc", KEY_ESC}, {"escape", KEY_ESC}, {"return", KEY_ENTER}, {"control", KEY_LEFTCTRL}, {"tab", KEY_TAB}, {"enter", KEY_ENTER}, {"space", KEY_SPACE}, {"backspace", KEY_BACKSPACE}, {"delete", KEY_DELETE},
    {"shift", KEY_LEFTSHIFT}, {"ctrl", KEY_LEFTCTRL}, {"alt", KEY_LEFTALT}, {"super", KEY_LEFTMETA}, {"left", KEY_LEFT}, {"right", KEY_RIGHT},
    {"up", KEY_UP}, {"down", KEY_DOWN}, {"home", KEY_HOME}, {"end", KEY_END}, {"pageup", KEY_PAGEUP}, {"pagedown", KEY_PAGEDOWN},
    {"f1", KEY_F1}, {"f2", KEY_F2}, {"f5", KEY_F5}, {"f11", KEY_F11}, {"grave", KEY_GRAVE}, {"minus", KEY_MINUS}, {"equal", KEY_EQUAL}, {"comma", KEY_COMMA},
    {"dot", KEY_DOT}, {"slash", KEY_SLASH}, {"semicolon", KEY_SEMICOLON}, {"apostrophe", KEY_APOSTROPHE}, {"leftbrace", KEY_LEFTBRACE},
    {"rightbrace", KEY_RIGHTBRACE}, {"backslash", KEY_BACKSLASH}, {"menu", KEY_COMPOSE}, {"volup", KEY_VOLUMEUP}, {"voldown", KEY_VOLUMEDOWN},
    {"mute", KEY_MUTE}, {"micmute", KEY_MICMUTE}, {"brightup", KEY_BRIGHTNESSUP}, {"brightdown", KEY_BRIGHTNESSDOWN}, {"print", KEY_SYSRQ}};
static const char *plain = "\0331234567890-=\b\tqwertyuiop[]\n\001asdfghjkl;'`\002\\zxcvbnm,./";
static const char *upper = "\0\033!@#$%^&*()_+\b\tQWERTYUIOP{}\n\001ASDFGHJKL:\"~\002|ZXCVBNM<>?";

static int code_of(const char *name) {
    for (size_t i = 0; i < sizeof names / sizeof *names; ++i)
        if (!strcasecmp(names[i].name, name))
            return names[i].code;
    const char *at = strlen(name) == 1 ? strchr(plain, name[0]) : NULL;
    return at ? (int)(at - plain) + 1 : 0;
}

static void press(int code, int down) {
    if (!code)
        return;
    zwp_virtual_keyboard_v1_key(board, now(), code, down);
    xkb_state_update_key(state, code + 8, down ? XKB_KEY_DOWN : XKB_KEY_UP);
    zwp_virtual_keyboard_v1_modifiers(board, xkb_state_serialize_mods(state, XKB_STATE_MODS_DEPRESSED), xkb_state_serialize_mods(state, XKB_STATE_MODS_LATCHED),
                                      xkb_state_serialize_mods(state, XKB_STATE_MODS_LOCKED), xkb_state_serialize_layout(state, XKB_STATE_LAYOUT_EFFECTIVE));
    rest(8);
}

static void chord(char *text) {
    int codes[6], n = 0;
    for (char *save, *part = strtok_r(text, "+", &save); part && n < 6; part = strtok_r(NULL, "+", &save))
        codes[n++] = code_of(part);
    for (int i = 0; i < n; ++i)
        press(codes[i], 1);
    rest(20);
    while (n--)
        press(codes[n], 0);
}

static void type(const char *text) {
    for (; *text; ++text) {
        const char *at = strchr(plain, *text);
        const char *shifted = at || *text == ' ' ? NULL : memchr(upper + 1, *text, strlen(upper + 1));
        const int code = *text == ' ' ? KEY_SPACE : at ? (int)(at - plain) + 1 : shifted ? (int)(shifted - upper) : 0;
        if (shifted)
            press(KEY_LEFTSHIFT, 1);
        press(code, 1);
        press(code, 0);
        if (shifted)
            press(KEY_LEFTSHIFT, 0);
        rest(14);
    }
}

static void move(double x, double y) {
    px = x, py = y;
    zwlr_virtual_pointer_v1_motion_absolute(mouse, now(), (uint32_t)(x * 16), (uint32_t)(y * 16), width * 16, height * 16);
    zwlr_virtual_pointer_v1_frame(mouse);
}

static void button(const char *which, int down) {
    const int code = !strcmp(which, "right") ? BTN_RIGHT : !strcmp(which, "middle") ? BTN_MIDDLE : BTN_LEFT;
    zwlr_virtual_pointer_v1_button(mouse, now(), code, down);
    zwlr_virtual_pointer_v1_frame(mouse);
    rest(12);
}

static void run(char *line) {
    const char  op = line[0];
    char       *arg = line[0] && line[1] == ' ' ? line + 2 : line + strlen(line);
    double      a = 0, b = 0, c = 0;
    sscanf(arg, "%lf %lf %lf", &a, &b, &c);
    switch (op) {
    case 'm': move(a, b); rest(16); break;
    case 'g': {
        const double x = px, y = py;
        const int    steps = c > 0 ? (int)(c / 8) + 1 : 1;
        for (int i = 1; i <= steps; ++i) {
            move(x + (a - x) * i / steps, y + (b - y) * i / steps);
            rest(8);
        }
        break;
    }
    case 'd': button(arg, 1); break;
    case 'u': button(arg, 0); break;
    case 'c': button(arg, 1); rest(24); button(arg, 0); break;
    case 's':
        zwlr_virtual_pointer_v1_axis_source(mouse, WL_POINTER_AXIS_SOURCE_WHEEL);
        zwlr_virtual_pointer_v1_axis_discrete(mouse, now(), b ? 1 : 0, wl_fixed_from_double((b ? b : a) * 15), (int)(b ? b : a));
        zwlr_virtual_pointer_v1_frame(mouse);
        rest(16);
        break;
    case 'k': chord(arg); break;
    case 'K': press(code_of(arg), 1); break;
    case 'R': press(code_of(arg), 0); break;
    case 't': type(arg); break;
    case 'w': rest((int)a); break;
    case 'z': width = (int)a, height = (int)b; break;
    }
}

// 键名写错时立即报错，避免测试在没有按键的情况下继续
static int known(const char *line) {
    if (!strchr("kKR", line[0]))
        return 1;
    char copy[128];
    snprintf(copy, sizeof copy, "%s", line + 2);
    for (char *save, *part = strtok_r(copy, "+", &save); part; part = strtok_r(NULL, "+", &save))
        if (!code_of(part)) {
            fprintf(stderr, "未知按键：%s\n", part);
            return 0;
        }
    return 1;
}

static int tell(const char *fifo, const char *ack, int n, char **args) {
    for (int i = 0; i < n; ++i)
        if (!known(args[i]))
            return 3;
    char  token[32], text[4096];
    size_t at = 0;
    snprintf(token, sizeof token, "%d", getpid());
    for (int i = 0; i < n; ++i)
        at += snprintf(text + at, sizeof text - at, "%s\n", args[i]);
    snprintf(text + at, sizeof text - at, "= %s\n", token);
    const int fd = open(fifo, O_WRONLY);
    if (fd < 0 || write(fd, text, strlen(text)) < 0)
        return 1;
    close(fd);
    for (int i = 0; i < 6000; ++i, usleep(5000)) {
        char       got[32] = {0};
        const int  f = open(ack, O_RDONLY);
        if (f >= 0) {
            const ssize_t size = read(f, got, sizeof got - 1);
            close(f);
            if (size > 0 && !strcmp(got, token))
                return 0;
        }
    }
    return 2;
}

int main(int argc, char **argv) {
    const char *dir = getenv("XDG_RUNTIME_DIR"), *lab = getenv("REGULUS_LAB");
    char        fifo[256], ack[256], part[256];
    if (!dir || strncmp(dir, "/tmp/rg.", 8) || !lab || strcmp(lab, "inside"))
        return 1;
    snprintf(fifo, sizeof fifo, "%s/input", dir);
    snprintf(ack, sizeof ack, "%s/input.ack", dir);
    snprintf(part, sizeof part, "%s/input.part", dir);
    if (argc > 1)
        return tell(fifo, ack, argc - 1, argv + 1);

    display = wl_display_connect("wayland-2");
    if (!display)
        return 1;
    struct wl_registry *reg = wl_display_get_registry(display);
    const struct wl_registry_listener listener = {add, gone};
    wl_registry_add_listener(reg, &listener, 0);
    wl_display_roundtrip(display);
    if (!pointers || !keyboards || !seat)
        return 1;
    mouse = zwlr_virtual_pointer_manager_v1_create_virtual_pointer(pointers, NULL);
    board = zwp_virtual_keyboard_manager_v1_create_virtual_keyboard(keyboards, seat);
    struct xkb_context          *ctx = xkb_context_new(XKB_CONTEXT_NO_FLAGS);
    const struct xkb_rule_names  us = {.rules = "evdev", .model = "pc105", .layout = "us"};
    struct xkb_keymap           *map = xkb_keymap_new_from_names(ctx, &us, XKB_KEYMAP_COMPILE_NO_FLAGS);
    char                        *text = xkb_keymap_get_as_string(map, XKB_KEYMAP_FORMAT_TEXT_V1);
    const size_t                 size = strlen(text) + 1;
    const int                    fd = memfd_create("keymap", MFD_CLOEXEC);
    if (write(fd, text, size) != (ssize_t)size)
        return 1;
    zwp_virtual_keyboard_v1_keymap(board, WL_KEYBOARD_KEYMAP_FORMAT_XKB_V1, fd, size);
    state = xkb_state_new(map);
    wl_display_roundtrip(display);

    mkfifo(fifo, 0600);
    const int in = open(fifo, O_RDWR | O_CLOEXEC);
    char      buf[8192];
    size_t    used = 0;
    for (;;) {
        struct pollfd p[2] = {{wl_display_get_fd(display), POLLIN, 0}, {in, POLLIN, 0}};
        wl_display_flush(display);
        if (poll(p, 2, -1) < 0 && errno != EINTR)
            return 1;
        if (p[0].revents && wl_display_dispatch(display) < 0)
            return 0;
        if (!(p[1].revents & POLLIN))
            continue;
        const ssize_t got = read(in, buf + used, sizeof buf - used - 1);
        if (got <= 0)
            continue;
        used += got;
        buf[used] = 0;
        char *line = buf;
        for (char *end; (end = strchr(line, '\n')); line = end + 1) {
            *end = 0;
            if (line[0] != '=') {
                run(line);
                continue;
            }
            wl_display_roundtrip(display);
            FILE *f = fopen(part, "w");
            fputs(line + 2, f);
            fclose(f);
            rename(part, ack);
        }
        used = strlen(line);
        memmove(buf, line, used + 1);
    }
}
