// 仅供隔离测试使用，不参与部署。逐帧记录合成一帧的 CPU 时间与 GPU 时间。
//   hyprctl dispatch regulus:meter start 输出名
//   hyprctl dispatch regulus:meter flight 输出名    附加窗口形变的上下边界
//   hyprctl dispatch regulus:meter raw 输出名       同 flight，不加 60 Hz 等待
//   hyprctl dispatch regulus:meter 文件路径      停止并写出：毫秒时刻  CPU 微秒  GPU 微秒
#include <hyprland/src/plugins/PluginAPI.hpp>
#include <hyprland/src/render/pass/PassElement.hpp>
// 0.53 未公开绘制队列，隔离计时插件只读观察形变元素，避免把空提交和重复帧算进动画。
#define private public
#include <hyprland/src/render/pass/Pass.hpp>
#undef private
#include <hyprland/src/SharedDefs.hpp>
#include <hyprland/src/helpers/Monitor.hpp>
#include <hyprland/src/managers/HookSystemManager.hpp>
#include <hyprland/src/render/Renderer.hpp>
#include <EGL/egl.h>
#include <GLES3/gl32.h>
#include <GLES2/gl2ext.h>
#include <any>
#include <chrono>
#include <fstream>
#include <thread>
#include <vector>

APICALL EXPORT std::string PLUGIN_API_VERSION() { return HYPRLAND_API_VERSION; }

namespace {
using Clock = std::chrono::steady_clock;

struct Frame {
    Clock::time_point begin, end;
    GLuint marks[2] = {};
    double top = 0, bottom = 0;
};

HANDLE handle = nullptr;
SP<HOOK_CALLBACK_FN> hook;
std::vector<Frame> frames;
bool running = false, open = false, paced = true, flight = false;
std::string output;
Clock::time_point zero, next;
PFNGLGENQUERIESEXTPROC make = nullptr;
PFNGLDELETEQUERIESEXTPROC drop = nullptr;
PFNGLQUERYCOUNTEREXTPROC mark = nullptr;
PFNGLGETQUERYOBJECTUI64VEXTPROC fetch = nullptr;

void stage(void*, SCallbackInfo&, std::any data) {
    if (!running)
        return;
    const auto when = std::any_cast<eRenderStage>(data);
    if (when == RENDER_BEGIN) {
        const auto monitor = g_pHyprOpenGL->m_renderData.pMonitor.lock();
        if (!monitor || monitor->m_name != output)
            return;
        auto& frame = frames.emplace_back();
        make(2, frame.marks);
        mark(frame.marks[0], GL_TIMESTAMP_EXT);
        frame.begin = Clock::now();
        open = true;
    } else if (when == RENDER_POST_WINDOWS && open && flight && !g_pHyprOpenGL->m_renderData.damage.empty()) {
        for (const auto& pass : g_pHyprRenderer->m_renderPass.m_passElements) {
            if (std::string_view(pass->element->passName()) != "RegulusFrameFlight")
                continue;
            if (const auto box = pass->element->boundingBox()) {
                frames.back().top = box->y;
                frames.back().bottom = box->y + box->h;
            }
        }
    } else if (when == RENDER_POST && open) {
        auto& frame = frames.back();
        frame.end = Clock::now();
        g_pHyprRenderer->makeEGLCurrent();
        mark(frame.marks[1], GL_TIMESTAMP_EXT);
        glFlush();
        open = false;
        if (!paced)
            return;
        // 虚拟输出没有垂直同步，会一直满速重画。这里按 60 Hz 节拍放行，等待不计入上面的耗时。
        const auto now = Clock::now();
        next = std::max(next + std::chrono::microseconds(16667), now);
        std::this_thread::sleep_until(next);
    }
}

SDispatchResult meter(std::string arg) {
    g_pHyprRenderer->makeEGLCurrent();
    if (arg.starts_with("start ") || arg.starts_with("flight ") || arg.starts_with("raw ")) {
        paced = !arg.starts_with("raw ");
        flight = !arg.starts_with("start ");
        output = arg.substr(arg.find(' ') + 1);
        frames.clear();
        frames.reserve(4096);
        zero = Clock::now();
        next = {};
        running = true;
        return {};
    }
    running = open = false;
    std::ofstream file(arg);
    for (auto& frame : frames) {
        GLuint64 at[2] = {};
        for (int i = 0; i < 2; i++)
            fetch(frame.marks[i], GL_QUERY_RESULT_EXT, &at[i]);
        drop(2, frame.marks);
        const std::chrono::duration<double, std::milli> since = frame.begin - zero;
        const std::chrono::duration<double, std::micro> cpu = frame.end - frame.begin;
        file << since.count() << ' ' << cpu.count() << ' ' << (at[1] > at[0] ? (at[1] - at[0]) / 1000. : 0.);
        if (flight)
            file << ' ' << frame.top << ' ' << frame.bottom;
        file << '\n';
    }
    frames.clear();
    return {};
}
}

APICALL EXPORT PLUGIN_DESCRIPTION_INFO PLUGIN_INIT(HANDLE plugin) {
    handle = plugin;
    if (!std::getenv("REGULUS_LAB"))
        throw std::runtime_error("只能在隔离环境中使用");
    g_pHyprRenderer->makeEGLCurrent();
    make = reinterpret_cast<PFNGLGENQUERIESEXTPROC>(eglGetProcAddress("glGenQueriesEXT"));
    drop = reinterpret_cast<PFNGLDELETEQUERIESEXTPROC>(eglGetProcAddress("glDeleteQueriesEXT"));
    mark = reinterpret_cast<PFNGLQUERYCOUNTEREXTPROC>(eglGetProcAddress("glQueryCounterEXT"));
    fetch = reinterpret_cast<PFNGLGETQUERYOBJECTUI64VEXTPROC>(eglGetProcAddress("glGetQueryObjectui64vEXT"));
    if (!make || !drop || !mark || !fetch)
        throw std::runtime_error("显卡驱动不支持时间查询");
    hook = HyprlandAPI::registerCallbackDynamic(handle, "render", stage);
    HyprlandAPI::addDispatcherV2(handle, "regulus:meter", meter);
    return {"regulus-meter", "隔离性能计时", "Regulus", "1"};
}

APICALL EXPORT void PLUGIN_EXIT() { running = false; }
