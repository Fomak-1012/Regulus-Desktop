// 仅在 tools/lab 的临时合成器加载，独立于正式插件，不接触任何设备。
#include <hyprland/src/plugins/PluginAPI.hpp>
#include <hyprland/src/devices/IPointer.hpp>
#include <hyprland/src/managers/HookSystemManager.hpp>
#include <hyprland/src/managers/input/trackpad/TrackpadGestures.hpp>
#include <stdexcept>

APICALL EXPORT std::string PLUGIN_API_VERSION() { return HYPRLAND_API_VERSION; }

namespace {
std::string_view env(const char* key) {
    const char* value = std::getenv(key);
    return value ? value : "";
}

// 与 0.53.3 InputManager.cpp 的回调与合成器处理顺序一致，不投递到任何应用。
void begin(uint32_t count) {
    IPointer::SSwipeBeginEvent e{.fingers = count};
    EMIT_HOOK_EVENT_CANCELLABLE("swipeBegin", e);
    g_pTrackpadGestures->gestureBegin(e);
}

void update(uint32_t count, Vector2D delta) {
    IPointer::SSwipeUpdateEvent e{.fingers = count, .delta = delta};
    EMIT_HOOK_EVENT_CANCELLABLE("swipeUpdate", e);
    g_pTrackpadGestures->gestureUpdate(e);
}

void end(bool cancelled) {
    IPointer::SSwipeEndEvent e{.cancelled = cancelled};
    EMIT_HOOK_EVENT_CANCELLABLE("swipeEnd", e);
    g_pTrackpadGestures->gestureEnd(e);
}

void simulate(uint32_t count, std::initializer_list<Vector2D> deltas, bool cancelled = false) {
    begin(count);
    for (const auto& delta : deltas)
        update(count, delta);
    end(cancelled);
}
} // namespace

APICALL EXPORT PLUGIN_DESCRIPTION_INFO PLUGIN_INIT(HANDLE handle) {
    if (env("REGULUS_LAB") != "inside" || env("REGULUS_TEST") != "1" ||
        !env("XDG_RUNTIME_DIR").starts_with("/tmp/rg.") ||
        std::string_view(__hyprland_api_get_hash()) != __hyprland_api_get_client_hash())
        throw std::runtime_error("仅支持匹配版本的无头隔离测试");
    // begin,指数 / move,x,y / end / cancel 逐步推进；left、right 为整段横滑；suite 为协议回归序列
    HyprlandAPI::addDispatcherV2(handle, "regulus-test-swipe", [](std::string arg) {
        static uint32_t count = 3;
        double          x = 0, y = 0;
        if (arg == "left" || arg == "right") {
            const int d = arg == "left" ? -75 : 75;
            simulate(3, {{d, 0}, {d, 0}, {d, 0}, {d, 0}});
        } else if (std::sscanf(arg.c_str(), "begin,%u", &count) == 1)
            begin(count);
        else if (std::sscanf(arg.c_str(), "move,%lf,%lf", &x, &y) == 2)
            update(count, {x, y});
        else if (arg == "end" || arg == "cancel")
            end(arg == "cancel");
        else if (arg == "suite") {
            simulate(2, {{0, 80}});
            simulate(4, {{40, 0}, {0, 100}});
            simulate(4, {{0, -70}, {0, 0}, {0, 56}});
            simulate(4, {{0, 140}}, true);
            simulate(3, {{0, -90}, {0, -90}});
            simulate(3, {{0, 135}});
            simulate(3, {{-150, 0}, {150, 0}});
            simulate(3, {{-75, 0}, {-75, 0}, {-75, 0}, {-75, 0}});
        } else
            return SDispatchResult{.success = false, .error = "无法识别的滑动指令"};
        return SDispatchResult{};
    });
    return {"regulus-synthetic", "Synthetic lab only", "Regulus", "1.0"};
}
