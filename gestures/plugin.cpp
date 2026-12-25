#include "swipe.hpp"
#include <hyprland/src/plugins/PluginAPI.hpp>
#include <hyprland/src/Compositor.hpp>
#include <hyprland/src/desktop/state/FocusState.hpp>
#include <hyprland/src/desktop/view/Window.hpp>
#include <hyprland/src/devices/IPointer.hpp>
#include <hyprland/src/helpers/Monitor.hpp>
#include <hyprland/src/managers/SessionLockManager.hpp>
#include <hyprland/src/managers/eventLoop/EventLoopManager.hpp>
#include <array>
#include <stdexcept>
#include <unordered_map>

namespace {
Regulus::Swipe swipe;
Regulus::Channel socketOut;
std::array<SP<HOOK_CALLBACK_FN>, 3> hooks;

// 滑动切换桌面结束时，合成器会把焦点交给指针下方的窗口，与快捷键切换不一致。
// 滑动开始时记下各桌面的焦点窗口，结束后交还，指针位置不影响正在使用的窗口。
std::unordered_map<WORKSPACEID, PHLWINDOWREF> kept;

void remember() {
    kept.clear();
    for (const auto& ref : g_pCompositor->getWorkspaces())
        if (const auto space = ref.lock(); space && !space->m_isSpecialWorkspace)
            if (const auto window = space->getLastFocusedWindow())
                kept[space->m_id] = window;
}

void restore() {
    const auto monitor = Desktop::focusState()->monitor();
    const auto space   = monitor ? monitor->m_activeWorkspace : nullptr;
    const auto it      = space ? kept.find(space->m_id) : kept.end();
    const auto window  = it != kept.end() ? it->second.lock() : nullptr;
    kept.clear();
    if (window && Desktop::View::validMapped(window) && window->m_workspace == space && !monitor->m_activeSpecialWorkspace && !space->m_hasFullscreenWindow &&
        Desktop::focusState()->window() && Desktop::focusState()->window() != window)
        Desktop::focusState()->fullWindowFocus(window);
}

// 仅订阅三种滑动事件。绝不拦截合成器的工作区处理或客户端输入。
template <class Event, class Fn>
auto listen(HANDLE handle, const char* name, Fn fn) {
    return HyprlandAPI::registerCallbackDynamic(handle, name, [fn](void*, SCallbackInfo& info, std::any data) {
        const auto* event = std::any_cast<Event>(&data);
        if (info.cancelled || !event || !g_pSessionLockManager || g_pSessionLockManager->isSessionLocked())
            return swipe.end(true, socketOut);
        fn(*event);
    });
}
} // namespace

APICALL EXPORT std::string PLUGIN_API_VERSION() { return HYPRLAND_API_VERSION; }

APICALL EXPORT PLUGIN_DESCRIPTION_INFO PLUGIN_INIT(HANDLE handle) {
    if (std::strcmp(__hyprland_api_get_hash(), __hyprland_api_get_client_hash()) != 0)
        throw std::runtime_error("Regulus: Hyprland ABI 不匹配");
    const char* runtime = std::getenv("XDG_RUNTIME_DIR");
    const char* id = std::getenv("HYPRLAND_INSTANCE_SIGNATURE");
    if (!runtime || !id || !socketOut.open(runtime, id))
        throw std::runtime_error("Regulus: 无法建立会话手势通道");

    hooks[0] = listen<IPointer::SSwipeBeginEvent>(handle, "swipeBegin", [](const auto& e) {
        swipe.begin(e.fingers, socketOut);
        if (e.fingers == 3)
            remember();
    });
    hooks[1] = listen<IPointer::SSwipeUpdateEvent>(handle, "swipeUpdate", [](const auto& e) {
        swipe.update(e.fingers, e.delta.x, e.delta.y, socketOut);
    });
    hooks[2] = listen<IPointer::SSwipeEndEvent>(handle, "swipeEnd", [](const auto& e) {
        swipe.end(e.cancelled, socketOut);
        if (!kept.empty())
            g_pEventLoopManager->doLater([] { restore(); });
    });
    for (const auto& hook : hooks)
        if (!hook)
            throw std::runtime_error("Regulus: 无法订阅滑动事件");
    return {"regulus-gestures", "Regulus continuous gestures", "Regulus", "1.0"};
}

APICALL EXPORT void PLUGIN_EXIT() {
    swipe.end(true, socketOut);
    hooks = {};
    kept.clear();
    socketOut.reset();
}
