// Regulus 窗口框架。
// 只为没有自绘标题栏的窗口补上标题栏，标题栏与内容共用一条连续圆角外轮廓，并提供最小化、还原与缩放。
// 输入通过合成器公开的钩子接收，不替换任何合成器函数，也不改动客户端。
// 装饰定位方式参考 hyprbars（BSD-3-Clause，许可见 LICENSE.hyprbars）。
#include <bits/stdc++.h>

#include <GLES3/gl32.h>
#include <aquamarine/backend/Backend.hpp>
#include <linux/input-event-codes.h>

// 渲染队列、装饰协议与窗口能力在 0.53 没有公开访问接口，做法与上游插件一致。ABI 由加载器逐项核对。
#define private public
#include <hyprland/src/plugins/PluginAPI.hpp>
#include <hyprland/src/Compositor.hpp>
#include <hyprland/src/config/ConfigDataValues.hpp>
#include <hyprland/src/config/ConfigManager.hpp>
#include <hyprland/src/config/ConfigValue.hpp>
#include <hyprland/src/desktop/history/WindowHistoryTracker.hpp>
#include <hyprland/src/desktop/state/FocusState.hpp>
#include <hyprland/src/desktop/view/LayerSurface.hpp>
#include <hyprland/src/desktop/view/WLSurface.hpp>
#include <hyprland/src/desktop/view/Window.hpp>
#include <hyprland/src/managers/EventManager.hpp>
#include <hyprland/src/managers/KeybindManager.hpp>
#include <hyprland/src/managers/LayoutManager.hpp>
#include <hyprland/src/managers/PointerManager.hpp>
#include <hyprland/src/managers/SeatManager.hpp>
#include <hyprland/src/managers/SessionLockManager.hpp>
#include <hyprland/src/managers/cursor/CursorShapeOverrideController.hpp>
#include <hyprland/src/managers/input/InputManager.hpp>
#include <hyprland/src/protocols/LayerShell.hpp>
#include <hyprland/src/protocols/ServerDecorationKDE.hpp>
#include <hyprland/src/protocols/XDGDecoration.hpp>
#include <hyprland/src/protocols/XDGShell.hpp>
#include <hyprland/src/protocols/core/Compositor.hpp>
#include <hyprland/src/protocols/core/DataDevice.hpp>
#include <hyprland/src/render/OpenGL.hpp>
#include <hyprland/src/render/Renderer.hpp>
#include <hyprland/src/render/pass/Pass.hpp>
#include <hyprland/src/render/pass/SurfacePassElement.hpp>
#include <hyprland/src/xwayland/XSurface.hpp>
#undef private

#include "frame.glsl.hpp"

// 本机没有 Pango 头文件。合成器自身已链接这些库，这里只声明用到的稳定 C 接口。
extern "C" {
struct PangoLayout;
struct PangoContext;
struct PangoFontDescription;
PangoLayout*          pango_cairo_create_layout(cairo_t*);
void                  pango_cairo_show_layout(cairo_t*, PangoLayout*);
void                  pango_cairo_context_set_font_options(PangoContext*, const cairo_font_options_t*);
void                  pango_context_set_round_glyph_positions(PangoContext*, int);
PangoContext*         pango_layout_get_context(PangoLayout*);
void                  pango_layout_context_changed(PangoLayout*);
void                  pango_layout_set_text(PangoLayout*, const char*, int);
void                  pango_layout_set_font_description(PangoLayout*, const PangoFontDescription*);
void                  pango_layout_set_single_paragraph_mode(PangoLayout*, int);
void                  pango_layout_set_width(PangoLayout*, int);
void                  pango_layout_set_ellipsize(PangoLayout*, int);
void                  pango_layout_get_pixel_size(PangoLayout*, int*, int*);
int                   pango_layout_get_baseline(PangoLayout*);
PangoFontDescription* pango_font_description_new();
void                  pango_font_description_set_family(PangoFontDescription*, const char*);
void                  pango_font_description_set_weight(PangoFontDescription*, int);
void                  pango_font_description_set_absolute_size(PangoFontDescription*, double);
void                  pango_font_description_free(PangoFontDescription*);
void                  g_object_unref(void*);
}

namespace {
using Desktop::View::CWindow;
using Clock = std::chrono::steady_clock;
using Rgba  = std::array<float, 4>;

constexpr const char* NAME    = "plugin:regulus-frame:";
constexpr const char* STASH   = "special:minimized";
constexpr float       LIGHT   = 14, PITCH = 23; // 按钮直径与圆心间距，参考 26 系统实测
constexpr int         SAMPLES = 96, ROWS = 16;

struct Num {
    Hyprlang::INT* const* at = nullptr;
    Hyprlang::INT operator*() const { return **at; }
};
struct Str {
    Hyprlang::STRING const* at = nullptr;
    const char* operator*() const { return *at; }
};

struct Program {
    GLuint                                 id = 0;
    std::unordered_map<std::string, GLint> at;
    GLint                                  operator[](const char* name) {
        auto it = at.find(name);
        if (it == at.end())
            it = at.emplace(name, glGetUniformLocation(id, name)).first;
        return it->second;
    }
};

// 短促的缓动。只有数值真正改变时才会产生后续帧。
template <size_t N>
struct Ease {
    std::array<float, N> from{}, goal{};
    Clock::time_point    start{};

    float progress() const {
        static auto on = CConfigValue<Hyprlang::INT>("animations:enabled");
        const float t  = std::chrono::duration<float>(Clock::now() - start).count() / .16F;
        return !*on || t >= 1 ? 1 : t * t * (3 - 2 * t);
    }
    std::array<float, N> now() const {
        const float          k = progress();
        std::array<float, N> v;
        for (size_t i = 0; i < N; ++i)
            v[i] = from[i] + (goal[i] - from[i]) * k;
        return v;
    }
    bool moving() const { return from != goal && progress() < 1; }
    bool to(const std::array<float, N>& v, bool jump = false) {
        if (v == goal && !jump)
            return false;
        from  = jump ? v : now();
        goal  = v;
        start = Clock::now();
        return true;
    }
};

// 窗口在某个显示器上的外形，物理像素
struct Shape {
    CBox  frame;
    float top = 0, radius = 0, power = 2, scale = 1;
};

// 按钮靠右排列，从左到右为最小化、缩放、关闭。x 是最左一枚的圆心。
// 直径为奇数像素时圆心落在像素中心，边缘才左右对称。
struct Lights {
    float                x, y, pitch, radius;
    static constexpr int ROLE[] = {1, 2, 0}; // 位置对应的操作：0 关闭，1 最小化，2 缩放
    Lights(float scale, float top, float width) {
        const float d    = std::round(LIGHT * scale);
        const auto  snap = [&](float v) { return int(d) % 2 ? std::floor(v) + .5F : std::round(v); };
        y      = snap(top / 2);
        pitch  = std::round(PITCH * scale);
        x      = std::round(width) - y - 2 * pitch;
        radius = d / 2;
    }
};

struct Text {
    GLuint      tex = 0;
    int         w = 0, h = 0, base = 0, room = 0;
    bool        cut = false, light = false;
    float       scale = 0;
    std::string title, font;
};

class CEdge;
class CBar;

struct Record {
    PHLWINDOWREF window;
    WORKSPACEID  id;
    std::string  name;
    bool         pinned;
};

// 正在飞向程序坞或从中飞出的窗口。真实窗口此时已在目的地，画面取自出发时的快照。
struct Flight {
    PHLWINDOWREF      window{};
    PHLMONITORREF     monitor{};
    SP<CTexture>      shot{};
    CBox              box{};         // 显示器物理像素
    Vector2D          to{};          // 同上，曲线终点
    Vector2D          from{}, across{}, along{};
    float             p = 0;         // 0 在原位，1 在程序坞
    bool              out = true;    // 朝向程序坞
    Clock::time_point last{};
    CBox              drawn{};       // 上一帧占据的范围，全局逻辑坐标
};

enum class Zone { NONE, LEFT, RIGHT, FILL, TOP_LEFT, TOP_RIGHT, BOTTOM_LEFT, BOTTOM_RIGHT };

struct Top {
    WP<CXDGToplevelResource> top;
    CHyprSignalListener      state;
};

struct Watch {
    wl_listener made, gone;
};

struct {
    HANDLE                                 handle = nullptr;
    std::vector<SP<HOOK_CALLBACK_FN>>      hooks;
    std::unordered_map<CWindow*, CEdge*>   edges;
    std::vector<std::pair<std::regex, Rgba>> tints;
    std::vector<std::regex>                skips;
    bool                                   dark = false;

    Program                                ink, edge, pick, flightShader, fade;
    GLuint                                 vao   = 0;
    bool                                   ready = false, broken = false;

    // 轮廓外的背景在窗口绘制前暂存，窗口画完后补回
    struct {
        GLuint                tex = 0, fbo = 0;
        int                   cell = 0;
        PHLWINDOWREF          owner;
        std::array<GLint, 8>  shift{};
    } corner;

    // 内容首行取色，经像素缓冲异步读回，不等待显卡
    struct {
        GLuint                    tex = 0, fbo = 0, pbo = 0;
        GLsync                    fence = nullptr;
        std::vector<PHLWINDOWREF> rows;
        wl_event_source*          timer = nullptr;
        bool                      armed = false;
    } probe;

    // 正在进行的按压
    struct {
        PHLWINDOWREF     window;
        int              light = -1;
        bool             inside = false, drag = false, resize = false, twice = false, spent = false, client = false;
        std::optional<int32_t> finger;
        Vector2D         at;
        wl_event_source* timer = nullptr;
    } press;
    struct {
        PHLWINDOWREF      window;
        Vector2D          at;
        Clock::time_point when{};
    } click;
    std::set<uint32_t>                     held; // 已截下的按键，松开时同样截下
    PHLWINDOWREF                           hot;  // 指针所在的按钮组
    int                                    aim = -1; // 指针正下方的按钮
    bool                                   over = false, rim = false;

    std::vector<Record>                    stash;
    std::vector<Flight>                    flights;
    std::unordered_map<std::string, std::unordered_map<uintptr_t, Vector2D>> slots; // 程序坞上报的落点，按显示器与窗口

    // 拖到屏幕边缘时的贴靠预览，以及贴靠前的大小
    struct {
        Zone              zone = Zone::NONE;
        PHLMONITORREF     monitor;
        CBox              from, to, drawn;
        Clock::time_point start{};
    } snap;
    std::unordered_map<CWindow*, Vector2D> former;

    struct {
        std::vector<PHLMONITORREF> monitors;
        std::vector<PHLWINDOWREF>  windows;
        wl_event_source*           timer = nullptr;
        bool                       armed = false;
    } beat;

    // 外观切换的整屏渐变
    struct {
        PHLMONITORREF     monitor;
        GLuint            tex = 0, fbo = 0;
        Clock::time_point start{};
        float             hold = 0;
    } veil;
    std::vector<Top>                       tops;
    std::unordered_set<Watch*>             clients;
    wl_listener                            arrive{};

    std::vector<std::function<void()>>     jobs;
    wl_event_source*                       idle = nullptr;

    std::unordered_map<std::string, Vector2D> spots; // 各应用上次关闭时的位置，仅存于本次会话

    Num enabled, height, size, night, adaptive, outline, place, pace, barLight, barDark, outerLight, outerDark, innerLight, innerDark, close, minimize, zoom, alarm;
    Str font, align, twice, tint, skip;
} g;

// 事件处理途中不直接改动窗口，等本轮分发结束后再执行。卸载时未执行的任务随之丢弃。
void later(std::function<void()> job) {
    g.jobs.push_back(std::move(job));
    if (!g.idle)
        g.idle = wl_event_loop_add_idle(g_pCompositor->m_wlEventLoop, [](void*) {
            g.idle    = nullptr;
            auto jobs = std::exchange(g.jobs, {});
            for (auto& job : jobs)
                job();
        }, nullptr);
}

SDispatchResult dispatch(const std::string& name, const std::string& arg) {
    const auto it = g_pKeybindManager->m_dispatchers.find(name);
    return it == g_pKeybindManager->m_dispatchers.end() ? SDispatchResult{.success = false, .error = "缺少 " + name} : it->second(arg);
}

std::string address(const PHLWINDOW& w) { return std::format("address:0x{:x}", (uintptr_t)w.get()); }

Rgba rgba(Hyprlang::INT v) { return {((v >> 16) & 255) / 255.F, ((v >> 8) & 255) / 255.F, (v & 255) / 255.F, ((v >> 24) & 255) / 255.F}; }

bool pale(const Rgba& c) { return c[0] * .299F + c[1] * .587F + c[2] * .114F > .5F; }

// ───────────────────────── 着色器与贴图

GLuint compile(GLenum type, const char* src) {
    const GLuint s = glCreateShader(type);
    glShaderSource(s, 1, &src, nullptr);
    glCompileShader(s);
    GLint ok = 0;
    glGetShaderiv(s, GL_COMPILE_STATUS, &ok);
    if (ok)
        return s;
    char log[2048] = {};
    glGetShaderInfoLog(s, sizeof(log) - 1, nullptr, log);
    HyprlandAPI::addNotification(g.handle, std::string("Regulus 窗口框架着色器未通过编译\n") + log, CHyprColor{1, .4, .3, 1}, 9000);
    glDeleteShader(s);
    return 0;
}

bool link(Program& p, const char* vert, const char* frag) {
    const GLuint v = compile(GL_VERTEX_SHADER, vert), f = compile(GL_FRAGMENT_SHADER, frag);
    GLint        ok = 0;
    if (v && f) {
        p.id = glCreateProgram();
        glAttachShader(p.id, v);
        glAttachShader(p.id, f);
        glLinkProgram(p.id);
        glGetProgramiv(p.id, GL_LINK_STATUS, &ok);
    }
    glDeleteShader(v);
    glDeleteShader(f);
    return ok;
}

constexpr const char* HEAD = "#version 320 es\nprecision highp float;\n";

bool prepare() {
    if (g.ready || g.broken)
        return g.ready;
    g.ready  = link(g.ink, INK_VERT, INK_FRAG) && link(g.edge, EDGE_VERT, EDGE_FRAG) && link(g.pick, PICK_VERT, PICK_FRAG) &&
        link(g.flightShader, (std::string(HEAD) + FLIGHT_BEND + FLIGHT_VERT).c_str(), (std::string(HEAD) + FLIGHT_BEND + FLIGHT_FRAG).c_str()) && link(g.fade, PICK_VERT, VEIL_FRAG);
    g.broken = !g.ready;
    glGenVertexArrays(1, &g.vao);
    return g.ready;
}

bool target(GLuint& tex, GLuint& fbo, GLenum format, int w, int h) {
    glDeleteTextures(1, &tex);
    glDeleteFramebuffers(1, &fbo);
    glGenTextures(1, &tex);
    glGenFramebuffers(1, &fbo);
    glBindTexture(GL_TEXTURE_2D, tex);
    glTexStorage2D(GL_TEXTURE_2D, 1, format, w, h);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_NEAREST);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_NEAREST);
    glBindTexture(GL_TEXTURE_2D, 0);
    glBindFramebuffer(GL_DRAW_FRAMEBUFFER, fbo);
    glFramebufferTexture2D(GL_DRAW_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, tex, 0);
    return glCheckFramebufferStatus(GL_DRAW_FRAMEBUFFER) == GL_FRAMEBUFFER_COMPLETE;
}

void project(Program& p) {
    auto&  rd = g_pHyprOpenGL->m_renderData;
    CBox   unit{0, 0, 1, 1};
    Mat3x3 m = rd.projection.copy().multiply(rd.monitorProjection.projectBox(unit, HYPRUTILS_TRANSFORM_NORMAL, 0));
    glUniformMatrix3fv(p["proj"], 1, GL_TRUE, m.getMatrix().data());
}

void paint(const CRegion& area, int instances) {
    area.copy().forEachRect([&](const auto& r) {
        g_pHyprOpenGL->scissor(&r);
        glDrawArraysInstanced(GL_TRIANGLE_STRIP, 0, 4, instances);
    });
}

// ───────────────────────── 几何

Vector2D drift(const PHLWINDOW& w) {
    return w->m_floatingOffset + (w->m_pinned || !w->m_workspace ? Vector2D{} : w->m_workspace->m_renderOffset->value());
}

// 与合成器绘制主表面时相同的取整方式，标题栏底边因此恰好接住内容顶边
Shape measure(const PHLWINDOW& w, const PHLMONITOR& m, float top) {
    const float s = m->m_scale;
    CBox        c{w->m_realPosition->value() + drift(w) - m->m_position, Vector2D{std::max(w->m_realSize->value().x, 5.), std::max(w->m_realSize->value().y, 5.)}};
    c.scale(s).round();
    const float t = std::round(top * s);
    Shape       r{.frame = {c.x, c.y - t, c.w, c.h + t}, .top = t, .radius = w->rounding() * s, .power = w->roundingPower(), .scale = s};
    r.radius      = std::min<float>(r.radius, std::min(r.frame.w, r.frame.h) / 2);
    return r;
}

bool fullscreen(const PHLWINDOW& w) { return w->isEffectiveInternalFSMode(FSMODE_FULLSCREEN); }

// ───────────────────────── 装饰

// 每个窗口都有的细边，同时保存标题栏需要的状态
class CEdge : public IHyprWindowDecoration {
  public:
    CEdge(PHLWINDOW w) : IHyprWindowDecoration(w), window(w), key(w.get()) { g.edges[key] = this; }
    ~CEdge() override {
        g.edges.erase(key);
        if (text.tex) {
            g_pHyprRenderer->makeEGLCurrent();
            glDeleteTextures(1, &text.tex);
        }
    }

    PHLWINDOWREF                      window;
    CWindow*                          key = nullptr;
    CBar*                             bar = nullptr;
    Ease<1>                           focus;
    Ease<4>                           tone;
    bool                              known = false, dirty = false; // 是否取到过内容颜色；是否需要重新取
    std::optional<Rgba>               fixed, sampled, waiting;
    Text                              text;
    WP<CWLSurfaceResource>            surface;
    CHyprSignalListener               commit, state;

    float                             height() const { return bar ? std::clamp<float>(*g.height, 18, 80) : 0; }
    CBox                              box() const; // 标题栏，全局逻辑坐标
    void                              damage();
    void                              ring();
    void                              retone(bool jump = false);
    void                              mark();
    void                              judge(const uint8_t* px, bool opaque);
    void                              bake(const Shape&, bool light);

    SDecorationPositioningInfo        getPositioningInfo() override {
        SDecorationPositioningInfo i;
        i.policy         = DECORATION_POSITION_ABSOLUTE;
        i.edges          = DECORATION_EDGE_TOP | DECORATION_EDGE_BOTTOM | DECORATION_EDGE_LEFT | DECORATION_EDGE_RIGHT;
        i.desiredExtents = {Vector2D{1., 1. + height()}, Vector2D{1., 1.}};
        return i;
    }
    void             onPositioningReply(const SDecorationPositioningReply&) override {}
    void             draw(PHLMONITOR, float const&) override;
    eDecorationType  getDecorationType() override { return DECORATION_CUSTOM; }
    void             updateWindow(PHLWINDOW) override {}
    void             damageEntire() override { ring(); }
    eDecorationLayer getDecorationLayer() override { return DECORATION_LAYER_OVER; }
    uint64_t         getDecorationFlags() override { return DECORATION_NON_SOLID; }
    std::string      getDisplayName() override { return "Regulus Outline"; }
};

class CBar : public IHyprWindowDecoration {
  public:
    CBar(PHLWINDOW w) : IHyprWindowDecoration(w), window(w) {}

    PHLWINDOWREF               window;

    SDecorationPositioningInfo getPositioningInfo() override {
        SDecorationPositioningInfo i;
        i.policy         = DECORATION_POSITION_STICKY;
        i.edges          = DECORATION_EDGE_TOP;
        i.priority       = 10005; // 高于边框，边框与投影包住整个窗口
        i.reserved       = true;
        i.desiredExtents = {Vector2D{0., std::clamp<double>(*g.height, 18, 80)}, Vector2D{}};
        return i;
    }
    void             onPositioningReply(const SDecorationPositioningReply&) override {}
    void             draw(PHLMONITOR, float const&) override;
    eDecorationType  getDecorationType() override { return DECORATION_CUSTOM; }
    void             updateWindow(PHLWINDOW) override {}
    void             damageEntire() override;
    eDecorationLayer getDecorationLayer() override { return DECORATION_LAYER_UNDER; }
    uint64_t         getDecorationFlags() override { return DECORATION_ALLOWS_MOUSE_INPUT | DECORATION_PART_OF_MAIN_WINDOW; }
    std::string      getDisplayName() override { return "Regulus Titlebar"; }
};

CEdge* edgeOf(const PHLWINDOW& w) {
    const auto it = g.edges.find(w.get());
    return w && it != g.edges.end() ? it->second : nullptr;
}

CBox CEdge::box() const {
    const auto w = window.lock();
    if (!w || !bar)
        return {};
    const auto p = w->m_realPosition->value() + drift(w);
    return {p.x, p.y - height(), w->m_realSize->value().x, height()};
}

void CEdge::damage() {
    if (bar)
        g_pHyprRenderer->damageBox(box().expand(1));
}

// 细边一周与四角，不触及窗口中央
void CEdge::ring() {
    const auto w = window.lock();
    if (!validMapped(w))
        return;
    const auto p = w->m_realPosition->value() + drift(w), s = w->m_realSize->value();
    const CBox b{p.x, p.y - height(), s.x, s.y + height()};
    const double r = w->rounding() + 2;
    CRegion    area{b.copy().expand(2)};
    if (b.w > 2 * r && b.h > 2 * r)
        area.subtract(CBox{b.x + r, b.y + 2, b.w - 2 * r, b.h - 4}).subtract(CBox{b.x + 2, b.y + r, b.w - 4, b.h - 2 * r});
    g_pHyprRenderer->damageRegion(area);
}

void CEdge::retone(bool jump) {
    const auto theme = rgba(g.dark ? *g.barDark : *g.barLight);
    if (tone.to(fixed ? *fixed : *g.adaptive && sampled ? *sampled : theme, jump))
        damage(), ring(), mark();
}

// 以标签写明标题栏的有无与深浅，外壳查询窗口列表即可在概览缩略图上补画
void CEdge::mark() {
    const auto w = window.lock();
    if (!w)
        return;
    auto& tags = w->m_ruleApplicator->m_tagKeeper;
    const bool a = tags.applyTag(bar ? "+regulus-bar" : "-regulus-bar"), b = tags.applyTag(bar && !pale(tone.goal) ? "+regulus-bar-dark" : "-regulus-bar-dark");
    if (a || b)
        w->m_ruleApplicator->propertiesChanged(Desktop::Rule::RULE_PROP_TAG);
}

// 首行里占多数的颜色才算底色。文字、图片或视频内容没有稳定的多数色，保持原样。
void CEdge::judge(const uint8_t* px, bool opaque) {
    int best = 0, count = 0;
    const auto near = [&](int a, int b) {
        for (int c = 0; c < 4; ++c)
            if (std::abs(px[a * 4 + c] - px[b * 4 + c]) > 6)
                return false;
        return true;
    };
    for (int i = 0; i < SAMPLES; ++i) {
        int n = 0;
        for (int j = 0; j < SAMPLES; ++j)
            n += near(i, j);
        if (n > count)
            best = i, count = n;
    }
    if (count * 100 < SAMPLES * 55)
        return;
    Rgba sum{};
    for (int j = 0; j < SAMPLES; ++j)
        if (near(best, j))
            for (int c = 0; c < 4; ++c)
                sum[c] += px[j * 4 + c] / 255.F / count;
    const float a = opaque ? 1 : sum[3];
    if (a < .2F)
        return;
    const Rgba c{sum[0] / a, sum[1] / a, sum[2] / a, a};
    const auto same = [&](const std::optional<Rgba>& o) {
        for (int i = 0; o && i < 4; ++i)
            if (std::abs((*o)[i] - c[i]) > .012F)
                return false;
        return o.has_value();
    };
    if (same(sampled))
        waiting.reset();
    else if (!known || same(waiting)) {
        sampled = c;
        waiting.reset();
        retone(!known);
        known = true;
    } else { // 间隔一次仍相同才采用，滚动和播放时标题栏不会闪烁
        waiting = c;
        dirty   = true;
    }
}

void CEdge::bake(const Shape& s, bool light) {
    const auto w    = window.lock();
    const int  room = std::max(0., s.frame.w - (LIGHT + 2 * PITCH + s.top / s.scale + 20) * s.scale);
    if (text.tex && text.title == w->m_title && text.scale == s.scale && text.light == light && text.font == *g.font &&
        (text.room == room || (!text.cut && text.w - 2 <= room)))
        return;
    glDeleteTextures(1, &text.tex);
    text = {.room = room, .light = light, .scale = s.scale, .title = w->m_title, .font = *g.font};
    if (room < 24 * s.scale || text.title.empty())
        return;

    auto* scratch = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, 1, 1);
    auto* cr      = cairo_create(scratch);
    auto* layout  = pango_cairo_create_layout(cr);
    auto* context = pango_layout_get_context(layout);
    auto* options = cairo_font_options_create();
    // 按物理像素渲染，不做字形微调，字距保持小数精度
    cairo_font_options_set_antialias(options, CAIRO_ANTIALIAS_GRAY);
    cairo_font_options_set_hint_style(options, CAIRO_HINT_STYLE_NONE);
    cairo_font_options_set_hint_metrics(options, CAIRO_HINT_METRICS_OFF);
    pango_cairo_context_set_font_options(context, options);
    pango_context_set_round_glyph_positions(context, 0);
    cairo_font_options_destroy(options);
    pango_layout_context_changed(layout);
    auto* font = pango_font_description_new();
    pango_font_description_set_family(font, *g.font);
    pango_font_description_set_weight(font, 700);
    pango_font_description_set_absolute_size(font, std::clamp<double>(*g.size, 8, 32) * s.scale * 1024);
    pango_layout_set_font_description(layout, font);
    pango_font_description_free(font);
    pango_layout_set_single_paragraph_mode(layout, 1);
    pango_layout_set_text(layout, text.title.c_str(), text.title.size());
    int tw = 0, th = 0;
    pango_layout_get_pixel_size(layout, &tw, &th);
    if ((text.cut = tw > room)) {
        pango_layout_set_width(layout, room * 1024);
        pango_layout_set_ellipsize(layout, 3);
        pango_layout_get_pixel_size(layout, &tw, &th);
    }
    const double base = pango_layout_get_baseline(layout) / 1024.;
    text.base         = std::ceil(base);
    text.w            = tw + 2;
    text.h            = th + 1;
    auto* image       = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, text.w, text.h);
    auto* pen         = cairo_create(image);
    const double ink  = light ? 0 : 1;
    cairo_set_source_rgb(pen, ink, ink, ink);
    cairo_move_to(pen, 1, text.base - base);
    pango_cairo_show_layout(pen, layout);
    g_object_unref(layout);
    cairo_destroy(pen);
    cairo_destroy(cr);
    cairo_surface_destroy(scratch);
    cairo_surface_flush(image);

    glGenTextures(1, &text.tex);
    glBindTexture(GL_TEXTURE_2D, text.tex);
    for (auto [name, value] : {std::pair{GL_TEXTURE_MIN_FILTER, GL_NEAREST}, {GL_TEXTURE_MAG_FILTER, GL_NEAREST}, {GL_TEXTURE_SWIZZLE_R, GL_BLUE}, {GL_TEXTURE_SWIZZLE_B, GL_RED}})
        glTexParameteri(GL_TEXTURE_2D, name, value);
    glPixelStorei(GL_UNPACK_ROW_LENGTH, cairo_image_surface_get_stride(image) / 4);
    glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA, text.w, text.h, 0, GL_RGBA, GL_UNSIGNED_BYTE, cairo_image_surface_get_data(image));
    glPixelStorei(GL_UNPACK_ROW_LENGTH, 0);
    glBindTexture(GL_TEXTURE_2D, 0);
    cairo_surface_destroy(image);
}

// ───────────────────────── 渲染

int reach(const Shape& s) { return std::ceil(s.radius) + 2; }

CBox cornerBox(const Shape& s, int i) {
    const double r = reach(s) + 1;
    return {s.frame.x + (i & 1 ? s.frame.w - r + 1 : -1), s.frame.y + (i >> 1 ? s.frame.h - r + 1 : -1), r, r};
}

class CPiece : public IPassElement {
  public:
    PHLWINDOWREF        window;
    PHLMONITORREF       monitor;
    Shape               shape;
    float               alpha = 1;

    bool                needsLiveBlur() override { return false; }
    bool                needsPrecomputeBlur() override { return false; }
    std::optional<CBox> boundingBox() override { return shape.frame.copy().expand(1).scale(1. / shape.scale); }

    // 概览等效果会整体变换渲染队列
    Shape placed() const {
        Shape s  = shape;
        auto& rd = g_pHyprOpenGL->m_renderData;
        rd.renderModif.applyToBox(s.frame);
        const float k = rd.renderModif.combinedScale();
        s.top *= k, s.radius *= k, s.scale *= k;
        return s;
    }
};

class CBarPiece : public CPiece {
  public:
    bool        blur = false, xray = false;

    const char* passName() override { return "RegulusFrameBar"; }
    bool        needsLiveBlur() override { return blur && !xray; }
    bool        needsPrecomputeBlur() override { return blur && xray; }
    CRegion     opaqueRegion() override {
        const auto* e = edgeOf(window.lock());
        if (!e || alpha < 1 || e->tone.goal[3] < 1 || e->tone.from[3] < 1 || shape.radius >= shape.top)
            return {};
        CRegion r{CBox{shape.frame.x + shape.radius + 1, shape.frame.y + 1, shape.frame.w - 2 * shape.radius - 2, shape.top - 1}};
        return r.scale(1. / shape.scale);
    }
    void draw(const CRegion& damage) override;
    void capture(const Shape&);
};

class CEdgePiece : public CPiece {
  public:
    const char* passName() override { return "RegulusFrameEdge"; }
    void        draw(const CRegion& damage) override;
};

// 保存四角背景，并让本窗口随后的表面不再各自倒角
void CBarPiece::capture(const Shape& s) {
    auto&     rd   = g_pHyprOpenGL->m_renderData;
    const int cell = reach(s) + 1;
    if (g.corner.cell < cell) {
        g.corner.cell = cell;
        if (!target(g.corner.tex, g.corner.fbo, GL_RGBA16F, cell * 4, cell)) {
            g.corner.cell = 0;
            rd.currentFB->bind();
            return;
        }
    }
    const auto TR = Math::wlTransformToHyprutils(Math::invertTransform(rd.pMonitor->m_transform));
    g_pHyprOpenGL->setCapStatus(GL_SCISSOR_TEST, false);
    glBindFramebuffer(GL_READ_FRAMEBUFFER, rd.currentFB->getFBID());
    glBindFramebuffer(GL_DRAW_FRAMEBUFFER, g.corner.fbo);
    for (int i = 0; i < 4; ++i) {
        CBox b = cornerBox(s, i);
        b.transform(TR, rd.pMonitor->m_transformedSize.x, rd.pMonitor->m_transformedSize.y).round();
        glBlitFramebuffer(b.x, b.y, b.x + b.w, b.y + b.h, i * cell, 0, i * cell + b.w, b.h, GL_COLOR_BUFFER_BIT, GL_NEAREST);
        g.corner.shift[i * 2]     = i * cell - b.x;
        g.corner.shift[i * 2 + 1] = -b.y;
    }
    glBindFramebuffer(GL_READ_FRAMEBUFFER, 0);
    rd.currentFB->bind();
    g.corner.owner = window;

    bool after = false;
    for (auto& item : g_pHyprRenderer->m_renderPass.m_passElements) {
        auto* el = item->element.get();
        if (el == this)
            after = true;
        else if (after && std::strcmp(el->passName(), "RegulusFrameEdge") == 0 && static_cast<CEdgePiece*>(el)->window == window)
            break;
        else if (after && std::strcmp(el->passName(), "CSurfacePassElement") == 0) {
            auto& data = static_cast<CSurfacePassElement*>(el)->m_data;
            if (data.pWindow == window.lock() && !data.popup)
                data.dontRound = true;
        }
    }
}

void CBarPiece::draw(const CRegion& damage) {
    auto&      rd = g_pHyprOpenGL->m_renderData;
    const auto w  = window.lock();
    auto*      e  = edgeOf(w);
    if (!e || !rd.currentFB || !rd.pMonitor || !prepare())
        return;
    const Shape s = placed();
    if (s.radius >= 1)
        capture(s);

    const auto    tone = e->tone.now();
    const CRegion area = damage.copy().intersect(CBox{s.frame.x, s.frame.y, s.frame.w, s.top});
    if (area.empty())
        return;
    const CBox plate{shape.frame.x, shape.frame.y, shape.frame.w, shape.top};
    g_pHyprOpenGL->renderRect(plate, CHyprColor{tone[0], tone[1], tone[2], tone[3] * alpha}, {.damage = &area, .blur = blur, .blurA = alpha, .xray = xray});

    const bool  light = pale(tone);
    const bool  hot   = g.hot == window;
    const float live  = hot ? 1 : e->focus.now()[0];
    e->bake(s, light);

    const Lights l{s.scale, s.top, (float)s.frame.w};
    const float  ink = light ? 0 : 1, soft = light ? .145F : .17F;
    const float  x0  = std::round(14 * s.scale), x1 = l.x - l.radius - PITCH * s.scale * .6F - e->text.w;
    const float  mid = std::round((s.frame.w - e->text.w) / 2);
    const float  tx  = std::strcmp(*g.align, "left") == 0 ? x0 : std::clamp<float>(mid, x0, std::max<float>(x0, x1));
    const float  ty  = std::round(s.top / 2 + .3636F * std::clamp<float>(*g.size, 8, 32) * s.scale) - e->text.base;

    glBindVertexArray(g.vao);
    g_pHyprOpenGL->blend(true);
    g_pHyprOpenGL->useProgram(g.ink.id);
    project(g.ink);
    glUniform4f(g.ink["lights"], s.frame.x + std::floor(l.x - l.radius - 1), s.frame.y, std::ceil(l.pitch * 2 + l.radius * 2 + 2), s.top);
    glUniform4f(g.ink["title"], s.frame.x + std::floor(tx), s.frame.y + ty, e->text.w, e->text.h);
    glUniform1f(g.ink["titleAlpha"], light ? std::lerp(.34F, .65F, e->focus.now()[0]) : std::lerp(.38F, .84F, e->focus.now()[0]));
    glUniform1f(g.ink["fade"], alpha);
    glUniform2f(g.ink["first"], s.frame.x + l.x, s.frame.y + l.y);
    glUniform1f(g.ink["pitch"], l.pitch);
    glUniform1f(g.ink["radius"], l.radius);
    glUniform1f(g.ink["unit"], s.scale);
    float tones[9];
    int   n = 0;
    for (const auto& c : {rgba(*g.close), rgba(*g.minimize), rgba(*g.zoom)})
        for (int i = 0; i < 3; ++i)
            tones[n++] = c[i];
    glUniform3fv(g.ink["tone"], 3, tones);
    glUniform4f(g.ink["idle"], ink * soft, ink * soft, ink * soft, soft);
    glUniform1f(g.ink["live"], live);
    const bool mine = g.press.window == window && g.press.light >= 0;
    glUniform1i(g.ink["pressed"], mine && g.press.inside ? g.press.light : -1);
    const auto alarm = rgba(*g.alarm);
    glUniform3f(g.ink["alarm"], alarm[0], alarm[1], alarm[2]);
    glUniform1i(g.ink["aim"], hot ? g.aim : -1);
    glUniform1i(g.ink["mark"], !hot ? 0 : g_pInputManager->getModsFromAllKBs() & HL_MODIFIER_ALT ? 2 : 1);
    glActiveTexture(GL_TEXTURE0);
    glBindTexture(GL_TEXTURE_2D, e->text.tex);
    glUniform1i(g.ink["text"], 0);
    paint(area, e->text.tex ? 2 : 1);
    glBindTexture(GL_TEXTURE_2D, 0);
    glBindVertexArray(0);
    g_pHyprOpenGL->scissor(nullptr);
}

void CEdgePiece::draw(const CRegion& damage) {
    auto&      rd   = g_pHyprOpenGL->m_renderData;
    const auto w    = window.lock();
    auto*      e    = edgeOf(w);
    const bool mend = g.corner.owner == window;
    g.corner.owner.reset();
    if (!e || !rd.currentFB || !rd.pMonitor || !prepare())
        return;
    const Shape s = placed();
    CRegion     corners, area{s.frame.copy().expand(1)};
    for (int i = 0; i < 4; ++i)
        corners.add(cornerBox(s, i));
    area.subtract(s.frame.copy().expand(-1)).add(corners).intersect(damage);
    if (area.empty())
        return;

    glBindVertexArray(g.vao);
    g_pHyprOpenGL->useProgram(g.edge.id);
    project(g.edge);
    glUniform4f(g.edge["frame"], s.frame.x, s.frame.y, s.frame.w, s.frame.h);
    glUniform1f(g.edge["reach"], reach(s));
    glUniform1f(g.edge["pad"], 1);
    glUniform1f(g.edge["radius"], s.radius);
    glUniform1f(g.edge["power"], s.power);
    glUniform1f(g.edge["fade"], alpha);
    g_pHyprOpenGL->blend(true);
    if (mend) {
        corners.intersect(damage);
        glActiveTexture(GL_TEXTURE0);
        glBindTexture(GL_TEXTURE_2D, g.corner.tex);
        glUniform1i(g.edge["saved"], 0);
        glUniform2iv(g.edge["shift"], 4, g.corner.shift.data());
        glUniform1i(g.edge["stage"], 0);
        glBlendFunc(GL_ZERO, GL_SRC_ALPHA);
        paint(corners, 4);
        glUniform1i(g.edge["stage"], 1);
        glBlendFunc(GL_ONE, GL_ONE);
        paint(corners, 4);
        g_pHyprOpenGL->blend(true);
        glBindTexture(GL_TEXTURE_2D, 0);
    }
    if (*g.outline) {
        // 深色窗口的外缘更深，并在内侧露出一条高光，浅色窗口只需一条细灰线
        const bool light = e->bar ? pale(e->tone.now()) : !g.dark;
        const auto put   = [&](const char* name, Rgba c, float k) { glUniform4f(g.edge[name], c[0] * c[3] * k, c[1] * c[3] * k, c[2] * c[3] * k, c[3] * k); };
        const float k    = std::lerp(.82F, 1.F, e->focus.now()[0]);
        put("outer", rgba(g.dark ? *g.outerDark : *g.outerLight), k);
        put("inner", rgba(light ? *g.innerLight : *g.innerDark), k);
        glUniform1i(g.edge["stage"], 2);
        paint(area, 8);
    }
    glBindVertexArray(0);
    g_pHyprOpenGL->scissor(nullptr);
}

template <typename T>
UP<T> piece(const PHLWINDOW& w, const PHLMONITOR& m, float top, float a) {
    auto el     = makeUnique<T>();
    el->window  = w;
    el->monitor = m;
    el->shape   = measure(w, m, top);
    el->alpha   = a;
    return el;
}

// ───────────────────────── 哪些窗口需要标题栏

// 客户端要求自绘时绝不再画一条。没有创建装饰对象的客户端同样会自绘。
bool wanted(const PHLWINDOW& w) {
    if (!*g.enabled || !validMapped(w) || !w->wlSurface() || !w->wlSurface()->resource() || !w->m_ruleApplicator->decorate().valueOrDefault())
        return false;
    for (const auto& re : g.skips)
        if (std::regex_match(w->m_class, re))
            return false;
    if (w->m_isX11)
        return !w->m_X11DoesntWantBorders && !w->isX11OverrideRedirect();
    if (!w->m_xdgSurface || !w->m_xdgSurface->m_toplevel || !w->m_xdgSurface->m_toplevel->m_resource)
        return false;
    const auto& list = PROTO::xdgDecoration->m_decorations;
    if (const auto it = list.find(w->m_xdgSurface->m_toplevel->m_resource->resource()); it != list.end())
        return it->second->mostRecentlyRequested != ZXDG_TOPLEVEL_DECORATION_V1_MODE_CLIENT_SIDE;
    for (const auto& d : PROTO::serverDecorationKDE->m_decos)
        if (d->m_surf == w->wlSurface()->resource())
            return d->m_mostRecentlyRequested == ORG_KDE_KWIN_SERVER_DECORATION_MODE_SERVER;
    return false;
}

void probe(bool wait);
void arm(int ms) {
    if (!g.probe.armed)
        g.probe.armed = wl_event_source_timer_update(g.probe.timer, ms) == 0;
}

// 只有最上方几行发生变化才重新取色
void watch(CEdge* e, const PHLWINDOW& w) {
    const auto s = w->wlSurface()->resource();
    if (!s || e->surface == s)
        return;
    e->surface = s;
    e->commit  = s->m_events.commit.listen([e] {
        const auto s = e->surface.lock();
        if (!s || !e->bar || !*g.adaptive || e->fixed || s->m_current.accumulateBufferDamage().copy().intersect(CBox{0, 0, s->m_current.bufferSize.x, 8}).empty())
            return;
        e->dirty = true;
        arm(120);
    });
}

void tint(CEdge* e, const PHLWINDOW& w) {
    e->fixed.reset();
    for (const auto& [re, c] : g.tints)
        if (std::regex_match(w->m_class, re)) {
            e->fixed = c;
            break;
        }
}

// 让浮动窗口连同标题栏留在工作区内。fresh 表示刚打开，合成器居中时还不知道标题栏。
void settle(const PHLWINDOW& w, float top, bool fresh) {
    const auto m = w->m_monitor.lock();
    if (!m || !w->m_isFloating || w->isFullscreen())
        return;
    const auto area = m->logicalBoxMinusReserved();
    auto       pos  = w->m_realPosition->goal();
    const auto size = w->m_realSize->goal();
    if (fresh && std::abs(pos.y + size.y / 2 - area.y - area.h / 2) < 2)
        pos.y += std::floor(top / 2);
    pos.y = std::max(pos.y, area.y + top);
    if (pos == w->m_realPosition->goal())
        return;
    *w->m_realPosition = pos;
    w->m_position      = pos;
    w->sendWindowSize(true);
}

void sync(const PHLWINDOW& w, bool fresh = false) {
    auto* e = edgeOf(w);
    if (!e || !validMapped(w))
        return;
    const bool want = wanted(w);
    if (want && !e->bar) {
        auto bar = makeUnique<CBar>(w);
        e->bar   = bar.get();
        tint(e, w);
        watch(e, w);
        e->retone(true);
        w->addWindowDeco(std::move(bar));
        e->mark();
        e->dirty = true;
        if (fresh)
            probe(true);
        else
            arm(1);
        settle(w, e->height(), fresh);
        g_pDecorationPositioner->repositionDeco(e);
        g_pHyprRenderer->damageWindow(w);
    } else if (!want && e->bar) {
        g_pHyprRenderer->damageWindow(w);
        e->commit.reset();
        e->surface.reset();
        w->removeWindowDeco(std::exchange(e->bar, nullptr));
        e->mark();
        g_pDecorationPositioner->repositionDeco(e);
        g_pHyprRenderer->damageWindow(w);
    }
}

void warp(const PHLWINDOW& w, const Vector2D& at, const Vector2D& size) {
    if (at == w->m_realPosition->goal() && size == w->m_realSize->goal())
        return;
    w->m_realPosition->setValueAndWarp(at);
    w->m_realSize->setValueAndWarp(size);
    w->m_position = at;
    w->m_size     = size;
    w->sendWindowSize(true);
}

// 新窗口回到该应用上次关闭的位置；同一应用再开一个时向右下错开；首次打开居中略偏上。
// 从属窗口与居中的对话框沿用合成器给出的中心，只保证整扇窗口留在菜单栏与程序坞之间。
// 有明确位置的规则和特殊工作区保持原样。
void place(const PHLWINDOW& w, float top) {
    const auto  m    = w->m_monitor.lock();
    const auto& rule = w->m_ruleApplicator->static_;
    if (!*g.place || !m || !w->m_isFloating || w->isFullscreen() || w->m_pinned || !rule.position.empty() || !w->m_workspace || w->m_workspace->m_isSpecialWorkspace)
        return;
    constexpr double EDGE = 8, STEP = 22;
    const auto       area = m->logicalBoxMinusReserved();
    auto             size = w->m_realSize->goal();
    const auto       least = !w->m_isX11 && w->m_xdgSurface && w->m_xdgSurface->m_toplevel ? w->m_xdgSurface->m_toplevel->m_current.minSize : Vector2D{};
    const Vector2D   room{area.w - EDGE * 2, area.h - top - EDGE};
    const auto       middle = w->m_realPosition->goal() + size / 2;
    size = {std::max(std::min(size.x, room.x), least.x), std::max(std::min(size.y, room.y), least.y)};
    if (w->parent() || rule.center.value_or(false) || (w->m_isX11 && w->m_xwaylandSurface && w->m_xwaylandSurface->m_transient)) {
        const auto at = middle - size / 2;
        warp(w, Vector2D{std::max(area.x + EDGE, std::min(at.x, area.x + area.w - EDGE - size.x)), std::max(area.y + top + 4, std::min(at.y, area.y + area.h - size.y))}.floor(), size);
        return;
    }
    Vector2D at{area.x + (area.w - size.x) / 2, area.y + top + std::max(0., area.h - top - size.y) * .4};

    PHLWINDOW   kin;
    const auto& list = g_pCompositor->m_windows;
    const auto  peer = [&](const PHLWINDOW& o) { return o != w && validMapped(o) && o->m_isFloating && !o->isFullscreen() && !o->isHidden() && o->m_workspace == w->m_workspace; };
    for (const auto& o : list)
        if (peer(o) && o->m_class == w->m_class && !o->parent())
            kin = o; // 列表末尾在最上层
    if (kin)
        at = kin->m_realPosition->goal() + Vector2D{STEP, STEP};
    else if (const auto it = g.spots.find(w->m_class); it != g.spots.end())
        at = it->second;
    const auto fit = [&] {
        const Vector2D low{area.x + EDGE, area.y + top + 4}, high{area.x + area.w - EDGE - size.x, area.y + area.h - size.y};
        if (at.x > high.x || at.y > high.y) // 错开到边缘后回到左上重新排
            at = {at.x > high.x ? (kin ? low.x : high.x) : at.x, at.y > high.y ? (kin ? low.y : high.y) : at.y};
        at = {std::max(at.x, low.x), std::max(at.y, low.y)};
    };
    fit();
    for (int i = 0; i < 12; ++i) {
        const bool taken = std::ranges::any_of(list, [&](const auto& o) {
            const auto p = o->m_realPosition->goal();
            return peer(o) && std::abs(p.x - at.x) < 10 && std::abs(p.y - at.y) < 10;
        });
        if (!taken)
            break;
        at = at + Vector2D{STEP, STEP};
        fit();
    }
    warp(w, at.floor(), size);
}

void attach(const PHLWINDOW& w, bool fresh) {
    if (!validMapped(w) || edgeOf(w) || w->isX11OverrideRedirect())
        return;
    auto  edge = makeUnique<CEdge>(w);
    auto* e    = edge.get();
    e->focus.to({w == Desktop::focusState()->window() ? 1.F : 0.F}, true);
    // 排在内置边框之前，先补回四角背景，再由后面的装饰叠加
    w->m_windowDecorations.insert(w->m_windowDecorations.begin(), std::move(edge));
    g_pDecorationPositioner->forceRecalcFor(w);
    w->updateWindowDecos();
    if (w->m_isX11 && w->m_xwaylandSurface)
        e->state = w->m_xwaylandSurface->m_events.stateChanged.listen([ref = PHLWINDOWREF{w}] {
            if (ref && ref->m_xwaylandSurface && ref->m_xwaylandSurface->m_state.requestsMinimize.value_or(false))
                later([ref] { dispatch("regulus:minimize", ref ? address(ref.lock()) : ""); });
        });
    sync(w, fresh);
    if (fresh)
        place(w, e->height());
    e->ring();
}

bool activeOutput(const PHLMONITOR& m) {
    return m && m->m_output && m->m_enabled && m->m_dpmsStatus;
}

// 显示器提前半个刷新周期登记，等下一次垂直同步。无头输出没有同步，等一整个周期。
void beat(const PHLMONITOR& m) {
    if (!activeOutput(m) || g.beat.armed)
        return;
    const auto backend = m->m_output->getBackend();
    const float delay = backend && backend->type() == Aquamarine::AQ_BACKEND_HEADLESS ? 1000.F : 500.F;
    g.beat.armed = wl_event_source_timer_update(g.beat.timer, std::max(1, int(delay / std::max(30.F, m->m_refreshRate)))) == 0;
}

void again(const PHLMONITOR& m) {
    if (std::ranges::find(g.beat.monitors, m) == g.beat.monitors.end())
        g.beat.monitors.push_back(m);
    beat(m);
}

void advanceFlights(const PHLMONITOR& m);

int onBeat(void*) {
    g.beat.armed = false;
    for (const auto& ref : std::exchange(g.beat.windows, {}))
        if (auto* e = edgeOf(ref.lock()))
            e->damage(), e->ring();
    for (const auto& ref : std::exchange(g.beat.monitors, {})) {
        const auto m = ref.lock();
        advanceFlights(m);
        if (activeOutput(m))
            g_pCompositor->scheduleFrameForMonitor(m, Aquamarine::IOutput::AQ_SCHEDULE_ANIMATION);
    }
    return 0;
}

// 绘制时顺带核对策略，协议请求与规则没有对应事件也能及时生效
void review(CEdge* e, const PHLWINDOW& w) {
    if (wanted(w) != (e->bar != nullptr))
        later([ref = e->window] { if (ref) sync(ref.lock()); });
    if (g.dark != (*g.night != 0)) {
        g.dark = *g.night != 0;
        later([] {
            for (auto& [_, e] : g.edges)
                e->retone(), e->damage(), e->ring();
        });
    }
    if (e->bar && e->dirty && !e->fixed && *g.adaptive)
        arm(120);
    if (e->focus.moving() || e->tone.moving()) {
        if (std::ranges::find(g.beat.windows, w) == g.beat.windows.end())
            g.beat.windows.push_back(w);
        beat(w->m_monitor.lock());
    }
}

void CEdge::draw(PHLMONITOR m, float const& a) {
    const auto w = window.lock();
    if (!validMapped(w) || !w->m_ruleApplicator->decorate().valueOrDefault())
        return;
    if (!g_pHyprRenderer->m_bRenderingSnapshot)
        review(this, w);
    g_pHyprRenderer->m_renderPass.add(piece<CEdgePiece>(w, m, height(), a));
}

void CBar::damageEntire() {
    if (auto* e = edgeOf(window.lock()))
        e->damage();
}

void CBar::draw(PHLMONITOR m, float const& a) {
    const auto  w = window.lock();
    const auto* e = edgeOf(w);
    if (!validMapped(w) || !e || e->bar != this)
        return;
    auto el  = piece<CBarPiece>(w, m, e->height(), a);
    el->blur = (e->tone.goal[3] < 1 || a < 1) && g_pHyprRenderer->shouldBlur(w);
    el->xray = el->blur && g_pHyprOpenGL->shouldUseNewBlurOptimizations(nullptr, w);
    g_pHyprRenderer->m_renderPass.add(std::move(el));
}

// ───────────────────────── 取色

void collect(bool wait) {
    auto&      p  = g.probe;
    const auto st = glClientWaitSync(p.fence, GL_SYNC_FLUSH_COMMANDS_BIT, wait ? 12'000'000 : 0);
    if (st == GL_TIMEOUT_EXPIRED)
        return;
    glDeleteSync(std::exchange(p.fence, nullptr));
    glBindBuffer(GL_PIXEL_PACK_BUFFER, p.pbo);
    if (const auto* px = (const uint8_t*)glMapBufferRange(GL_PIXEL_PACK_BUFFER, 0, p.rows.size() * SAMPLES * 4, GL_MAP_READ_BIT)) {
        for (size_t i = 0; i < p.rows.size(); ++i) {
            const auto w = p.rows[i].lock();
            auto*      e = edgeOf(w);
            const auto t = e && e->bar && e->surface ? e->surface->m_current.texture : nullptr;
            if (t)
                e->judge(px + i * SAMPLES * 4, t->m_opaque || t->m_type == TEXTURE_RGBX);
        }
        glUnmapBuffer(GL_PIXEL_PACK_BUFFER);
    }
    glBindBuffer(GL_PIXEL_PACK_BUFFER, 0);
    p.rows.clear();
}

void probe(bool wait) {
    auto& p = g.probe;
    g_pHyprRenderer->makeEGLCurrent();
    if (p.fence)
        collect(wait);
    if (p.fence || !prepare())
        return;
    std::vector<CEdge*> list;
    for (auto& [w, e] : g.edges)
        if (e->bar && e->dirty && !e->fixed && *g.adaptive && w->m_workspace && w->m_workspace->isVisible() && list.size() < ROWS)
            list.push_back(e);
    if (list.empty())
        return;
    if (!p.tex) {
        if (!target(p.tex, p.fbo, GL_RGBA8, SAMPLES, ROWS)) {
            glBindFramebuffer(GL_FRAMEBUFFER, 0);
            return;
        }
        glGenBuffers(1, &p.pbo);
        glBindBuffer(GL_PIXEL_PACK_BUFFER, p.pbo);
        glBufferData(GL_PIXEL_PACK_BUFFER, SAMPLES * ROWS * 4, nullptr, GL_STREAM_READ);
        glBindBuffer(GL_PIXEL_PACK_BUFFER, 0);
    }
    glBindFramebuffer(GL_FRAMEBUFFER, p.fbo);
    g_pHyprOpenGL->blend(false);
    g_pHyprOpenGL->setCapStatus(GL_SCISSOR_TEST, false);
    g_pHyprOpenGL->setCapStatus(GL_STENCIL_TEST, false);
    g_pHyprOpenGL->useProgram(g.pick.id);
    glBindVertexArray(g.vao);
    glActiveTexture(GL_TEXTURE0);
    glUniform1i(g.pick["client"], 0);
    for (auto* e : list) {
        e->dirty     = false;
        const auto s = e->surface.lock();
        const auto t = s ? s->m_current.texture : nullptr;
        if (!t || !t->m_texID || t->m_target != GL_TEXTURE_2D || s->m_current.transform != WL_OUTPUT_TRANSFORM_NORMAL)
            continue;
        CBox view{{}, t->m_size};
        if (s->m_current.viewport.hasSource)
            view = s->m_current.viewport.source.copy().scale(s->m_current.scale).intersection(view);
        if (view.w < 1 || view.h < 1)
            continue;
        t->bind();
        t->setTexParameter(GL_TEXTURE_MIN_FILTER, GL_LINEAR);
        t->setTexParameter(GL_TEXTURE_MAG_FILTER, GL_LINEAR);
        glUniform4f(g.pick["area"], view.x, view.y, view.w, view.h);
        g_pHyprOpenGL->setViewport(0, p.rows.size(), SAMPLES, 1);
        glDrawArrays(GL_TRIANGLE_STRIP, 0, 4);
        t->unbind();
        p.rows.push_back(e->window);
    }
    if (!p.rows.empty()) {
        glBindBuffer(GL_PIXEL_PACK_BUFFER, p.pbo);
        glReadPixels(0, 0, SAMPLES, p.rows.size(), GL_RGBA, GL_UNSIGNED_BYTE, nullptr);
        glBindBuffer(GL_PIXEL_PACK_BUFFER, 0);
        p.fence = glFenceSync(GL_SYNC_GPU_COMMANDS_COMPLETE, 0);
        glFlush();
    }
    glBindVertexArray(0);
    glBindFramebuffer(GL_FRAMEBUFFER, 0);
    g_pHyprOpenGL->blend(true);
    if (p.fence && wait)
        collect(true);
    if (p.fence)
        arm(8);
}

int tick(void*) {
    g.probe.armed = false;
    probe(false);
    for (auto& [_, e] : g.edges)
        if (e->bar && e->dirty && e->window && e->window->m_workspace && e->window->m_workspace->isVisible())
            arm(120);
    return 0;
}

// ───────────────────────── 最小化、还原与缩放

void announceState(const PHLWINDOW& w, bool stashed) {
    g_pEventManager->postEvent(SHyprIPCEvent{.event = "minimized", .data = std::format("{:x},{}", (uintptr_t)w.get(), (int)stashed)});
}

bool stashed(const PHLWINDOW& w) { return w->m_workspace && w->m_workspace->m_name == STASH; }

// 同一工作区里最近使用过的另一个窗口
PHLWINDOW successor(const PHLWINDOW& w) {
    const auto& past = Desktop::History::windowTracker()->fullHistory();
    for (auto it = past.rbegin(); it != past.rend(); ++it) {
        const auto o = it->lock();
        if (o && o != w && validMapped(o) && !o->isHidden() && o->m_workspace == w->m_workspace)
            return o;
    }
    return nullptr;
}

// ───────────────────────── 窗口动画

bool lively() {
    static auto on = CConfigValue<Hyprlang::INT>("animations:enabled");
    return *on && !g_pSessionLockManager->isSessionLocked();
}

// 与 CSS cubic-bezier 相同的缓动
float bezier(float x, float x1, float y1, float x2, float y2) {
    if (x <= 0 || x >= 1)
        return std::clamp(x, 0.F, 1.F);
    const auto at = [](float t, float a, float b) { return 3 * (1 - t) * (1 - t) * t * a + 3 * (1 - t) * t * t * b + t * t * t; };
    float      lo = 0, hi = 1;
    for (int i = 0; i < 18; ++i)
        (at((lo + hi) / 2, x1, x2) < x ? lo : hi) = (lo + hi) / 2;
    return at((lo + hi) / 2, y1, y2);
}

float since(Clock::time_point t) { return std::chrono::duration<float>(Clock::now() - t).count() * std::clamp<float>(*g.pace, 1, 400) / 100; }

constexpr float FLIGHT = .52F, MARGIN = 34; // 时长，阴影所占的边距（逻辑像素）

struct Bend {
    float top, bottom, low, high, pull;
    Bend(const Flight& f, float scale) {
        const auto smooth = [](float a, float b, float x) { x = std::clamp((x - a) / (b - a), 0.F, 1.F); return x * x * (3 - 2 * x); };
        low    = f.box.y;
        high   = std::max<float>(f.to.y + 4 * scale, low + 40 * scale);
        pull   = smooth(0, .5F, f.p);
        top    = std::lerp(low, high - 3 * scale, smooth(.28F, 1, f.p));
        bottom = std::lerp((float)(f.box.y + f.box.h), high, smooth(.02F, .52F, f.p));
    }
};

// 当前形状的外接范围，全局逻辑坐标
CBox extent(const Flight& f, const PHLMONITOR& m) {
    const double s = m->m_scale;
    const Bend   b(f, s);
    // 与 FLIGHT_VERT 一致，阴影随窗口一起拉伸。两条边都是同一条单调曲线的
    // 线性变换，只需检查上下两端，无须在窗口已缩小时仍重绘整个原窗口。
    const double h = std::max(1.F, b.bottom - b.top), pad = MARGIN * s;
    const double top = b.top - h * pad / f.box.h, bottom = b.top + h + h * pad / f.box.h;
    const auto sides = [&](double y) {
        const double u = std::clamp((y - b.low) / (b.high - b.low), 0., 1.);
        const double k = u * u * u * (u * (u * 6 - 15) + 10) * b.pull;
        const double x = std::lerp(f.box.x, f.to.x - 21 * s, k), w = std::lerp(f.box.w, 42 * s, k);
        const double margin = w * pad / f.box.w + 2;
        return std::pair{x - margin, x + w + margin};
    };
    const auto [l0, r0] = sides(top);
    const auto [l1, r1] = sides(bottom);
    const double left = std::min(l0, l1), right = std::max(r0, r1);
    return CBox{left, top, right - left, bottom - top}.scale(1. / s).expand(2).translate(m->m_position);
}

class CFlightPiece : public IPassElement {
  public:
    Flight              f;

    bool                needsLiveBlur() override { return false; }
    bool                needsPrecomputeBlur() override { return false; }
    const char*         passName() override { return "RegulusFrameFlight"; }
    std::optional<CBox> boundingBox() override {
        const auto m = f.monitor.lock();
        return m ? std::optional(extent(f, m).translate(-m->m_position)) : std::nullopt;
    }
    void draw(const CRegion& damage) override {
        const auto m = f.monitor.lock();
        if (!m || !f.shot || !prepare())
            return;
        constexpr int ROWS_ = 56;
        const float   s     = m->m_scale;
        const Bend    b(f, s);
        auto&         p = g.flightShader;
        glBindVertexArray(g.vao);
        g_pHyprOpenGL->blend(true);
        g_pHyprOpenGL->useProgram(p.id);
        project(p);
        glUniform4f(p["box"], f.box.x, f.box.y, f.box.w, f.box.h);
        glUniform4f(p["span"], b.top, std::max(b.bottom, b.top + 1), b.low, b.high);
        glUniform3f(p["aim"], f.to.x, 21 * s, b.pull);
        glUniform2f(p["pad"], MARGIN * s / f.box.w, MARGIN * s / f.box.h);
        glUniform1f(p["rows"], ROWS_);
        glUniform2f(p["from"], f.from.x, f.from.y);
        glUniform2f(p["across"], f.across.x, f.across.y);
        glUniform2f(p["along"], f.along.x, f.along.y);
        glUniform1f(p["fade"], f.p > .93F ? (1 - f.p) / .07F : 1);
        glActiveTexture(GL_TEXTURE0);
        glBindTexture(GL_TEXTURE_2D, f.shot->m_texID);
        glUniform1i(p["shot"], 0);
        paint(damage, ROWS_);
        glBindTexture(GL_TEXTURE_2D, 0);
        glBindVertexArray(0);
        g_pHyprOpenGL->scissor(nullptr);
    }
};

auto flight(const PHLWINDOW& w) { return std::ranges::find_if(g.flights, [&](const auto& f) { return f.window == w; }); }

void land(const Flight& f) {
    if (const auto w = f.window.lock(); w && !f.out) {
        w->m_alpha->setValueAndWarp(1);
        g_pHyprRenderer->damageWindow(w);
    }
}

void ground(const PHLWINDOW& w) { // 立即结束某个窗口的动画
    if (const auto it = flight(w); it != g.flights.end()) {
        g_pHyprRenderer->damageBox(it->drawn);
        land(*it);
        g.flights.erase(it);
    }
}

// 落点：程序坞显示时为对应条目的中心，隐藏时为屏幕下缘正中
Vector2D slotOf(const PHLWINDOW& w, const PHLMONITOR& m) {
    if (const auto it = g.slots.find(m->m_name); it != g.slots.end())
        if (const auto at = it->second.find((uintptr_t)w.get()); at != it->second.end())
            return at->second * m->m_scale;
    return Vector2D{m->m_size.x / 2, m->m_size.y - 4} * m->m_scale;
}

// 起飞。已在途中时沿原路折返，不重新取图。
void fly(const PHLWINDOW& w, bool out) {
    const auto m = w->m_monitor.lock();
    if (const auto it = flight(w); it != g.flights.end()) {
        if (it->monitor == m && activeOutput(m) && lively()) {
            it->out = out;
            w->m_alpha->setValueAndWarp(out ? 1 : 0);
            again(m);
            return;
        }
        ground(w);
    }
    if (!activeOutput(m) || !lively() || w->isHidden())
        return;
    const float top = edgeOf(w) && edgeOf(w)->bar && !fullscreen(w) ? edgeOf(w)->height() : 0;
    Flight      f{.window = w, .monitor = m, .p = out ? 0.F : 1.F, .out = out};
    const auto  at = w->m_realPosition->value() - m->m_position, size = w->m_realSize->value();
    f.box = CBox{at.x, at.y - top, size.x, size.y + top}.scale(m->m_scale).round();
    if (f.box.w < 8 || f.box.h < 8 || f.box.intersection(CBox{{}, m->m_transformedSize}).empty())
        return;
    // 固定的窗口按原位绘制，不受所在工作区是否可见、是否正在滑动影响
    const bool pinned = std::exchange(w->m_pinned, true);
    g_pHyprRenderer->makeEGLCurrent();
    g_pHyprRenderer->makeSnapshot(w);
    w->m_pinned = pinned;
    auto&      all = g_pHyprOpenGL->m_windowFramebuffers;
    const auto it  = all.find(PHLWINDOWREF{w});
    if (it == all.end())
        return;
    f.shot = it->second.getTexture();
    all.erase(it);
    if (!f.shot || !f.shot->m_texID)
        return;
    // 窗口缩到程序坞大小时需要逐级缩小，否则文字会闪烁
    glBindTexture(GL_TEXTURE_2D, f.shot->m_texID);
    glGenerateMipmap(GL_TEXTURE_2D);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR_MIPMAP_LINEAR);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR);
    glBindTexture(GL_TEXTURE_2D, 0);
    // 旋转的显示器，快照与帧缓冲同向，换算三个角
    const auto TR = Math::wlTransformToHyprutils(Math::invertTransform(m->m_transform));
    const auto uv = [&](double x, double y) {
        CBox c{x, y, 0, 0};
        c.transform(TR, m->m_transformedSize.x, m->m_transformedSize.y);
        return Vector2D{c.x / m->m_pixelSize.x, c.y / m->m_pixelSize.y};
    };
    f.from   = uv(f.box.x, f.box.y);
    f.across = uv(f.box.x + f.box.w, f.box.y) - f.from;
    f.along  = uv(f.box.x, f.box.y + f.box.h) - f.from;
    f.to     = slotOf(w, m);
    if (!out)
        w->m_alpha->setValueAndWarp(0);
    f.drawn = extent(f, m);
    g_pHyprRenderer->damageBox(f.drawn);
    g.flights.push_back(std::move(f));
}

// 先推进形变，再用正常的 damageBox 登记前后两块区域。只在 preRender 里
// 调用 damageBox(box, true) 时，焦点动画一结束就只剩空帧，画面停在半途。
void advanceFlights(const PHLMONITOR& m) {
    std::erase_if(g.flights, [&](Flight& f) {
        const auto fm = f.monitor.lock();
        if (fm && fm != m)
            return false;
        if (f.last != Clock::time_point{})
            f.p += (f.out ? 1 : -1) * since(f.last) / FLIGHT;
        f.last = Clock::now();
        g_pHyprRenderer->damageBox(f.drawn);
        if (!activeOutput(fm) || !f.window || !lively() || f.p > 1 || f.p < 0) {
            land(f);
            return true;
        }
        f.drawn = extent(f, fm);
        g_pHyprRenderer->damageBox(f.drawn);
        return false;
    });
}

void advance(const PHLMONITOR& m) {
    std::erase_if(g.flights, [&](Flight& f) {
        // 外屏断开后它不再请求帧。由仍在绘制的输出恢复迁回来的真实窗口。
        const auto fm = f.monitor.lock();
        if (!activeOutput(fm) || !f.window || !lively() || (!f.out && f.window->m_monitor != fm)) {
            g_pHyprRenderer->damageBox(f.drawn);
            land(f);
            return true;
        }
        if (fm == m) {
            if (f.last == Clock::time_point{})
                f.last = Clock::now();
            again(m);
        }
        return false;
    });
    if (g.veil.fbo && (!g.veil.monitor || g.veil.monitor == m)) {
        g_pHyprRenderer->damageBox(m->logicalBox(), true);
        if (!g.veil.monitor || !lively() || since(g.veil.start) >= g.veil.hold + .42F) {
            g_pHyprRenderer->makeEGLCurrent();
            glDeleteFramebuffers(1, &g.veil.fbo);
            glDeleteTextures(1, &g.veil.tex);
            g.veil = {};
        } else
            again(m);
    }
    if (g.snap.monitor == m && g.snap.zone != Zone::NONE && since(g.snap.start) < .26F) {
        g_pHyprRenderer->damageBox(g.snap.to.copy().expand(4), true);
        g_pHyprRenderer->damageBox(g.snap.from.copy().expand(4), true);
        again(m);
    }
}

// ───────────────────────── 外观渐变

class CVeilPiece : public IPassElement {
  public:
    float               alpha = 1;
    bool                needsLiveBlur() override { return false; }
    bool                needsPrecomputeBlur() override { return false; }
    const char*         passName() override { return "RegulusFrameVeil"; }
    void                draw(const CRegion& damage) override {
        if (!g.veil.tex || !prepare())
            return;
        glBindVertexArray(g.vao);
        g_pHyprOpenGL->blend(true);
        g_pHyprOpenGL->useProgram(g.fade.id);
        glUniform1f(g.fade["fade"], alpha);
        glActiveTexture(GL_TEXTURE0);
        glBindTexture(GL_TEXTURE_2D, g.veil.tex);
        glUniform1i(g.fade["old"], 0);
        paint(damage, 1);
        glBindTexture(GL_TEXTURE_2D, 0);
        glBindVertexArray(0);
        g_pHyprOpenGL->scissor(nullptr);
    }
};

// 留住当前画面，应用在它下面换好深浅后再淡出。画面只存在显存里，结束即释放。
SDispatchResult veil(const std::string& arg) {
    const auto m = Desktop::focusState()->monitor();
    if (!m || !lively() || !m->m_enabled || !m->m_dpmsStatus)
        return {};
    auto&      all = g_pHyprOpenGL->m_monitorRenderResources;
    const auto it  = all.find(PHLMONITORREF{m});
    if (it == all.end() || !it->second.offloadFB.isAllocated())
        return {};
    auto& fb = it->second.offloadFB;
    g_pHyprRenderer->makeEGLCurrent();
    if (!prepare() || !target(g.veil.tex, g.veil.fbo, GL_RGB10_A2, fb.m_size.x, fb.m_size.y)) {
        glBindFramebuffer(GL_FRAMEBUFFER, 0);
        return {};
    }
    g_pHyprOpenGL->setCapStatus(GL_SCISSOR_TEST, false);
    glBindFramebuffer(GL_READ_FRAMEBUFFER, fb.getFBID());
    glBindFramebuffer(GL_DRAW_FRAMEBUFFER, g.veil.fbo);
    glBlitFramebuffer(0, 0, fb.m_size.x, fb.m_size.y, 0, 0, fb.m_size.x, fb.m_size.y, GL_COLOR_BUFFER_BIT, GL_NEAREST);
    glBindFramebuffer(GL_FRAMEBUFFER, 0);
    g.veil.monitor = m;
    g.veil.start   = Clock::now();
    g.veil.hold    = std::clamp(std::strtof(arg.c_str(), nullptr), 0.F, 1000.F) / 1000;
    g_pHyprRenderer->damageMonitor(m);
    return {};
}

// ───────────────────────── 贴靠

// 区域内四周留白与平铺相同
CBox berth(const PHLMONITOR& m, Zone z) {
    const auto a = m->logicalBoxMinusReserved();
    CBox       b{a.x + 8, a.y + 4, a.w - 16, a.h - 10};
    if (z == Zone::FILL || z == Zone::NONE)
        return b;
    const double w = std::floor((b.w - 8) / 2), h = std::floor((b.h - 8) / 2);
    if (z == Zone::RIGHT || z == Zone::TOP_RIGHT || z == Zone::BOTTOM_RIGHT)
        b.x += b.w - w;
    b.w = w;
    if (z == Zone::BOTTOM_LEFT || z == Zone::BOTTOM_RIGHT)
        b.y += b.h - h;
    if (z != Zone::LEFT && z != Zone::RIGHT)
        b.h = h;
    return b;
}

Zone zoneAt(const PHLMONITOR& m, const Vector2D& p) {
    const auto  q    = p - m->m_position;
    const bool  left = q.x < 5, right = q.x >= m->m_size.x - 5;
    if (left || right) {
        if (q.y < m->m_size.y * .22)
            return left ? Zone::TOP_LEFT : Zone::TOP_RIGHT;
        if (q.y > m->m_size.y * .8)
            return left ? Zone::BOTTOM_LEFT : Zone::BOTTOM_RIGHT;
        return left ? Zone::LEFT : Zone::RIGHT;
    }
    return q.y < 5 ? Zone::FILL : Zone::NONE;
}

CBox outer(const PHLWINDOW& w, bool goal) {
    const auto   at = goal ? w->m_realPosition->goal() : w->m_realPosition->value(), size = goal ? w->m_realSize->goal() : w->m_realSize->value();
    const double top = edgeOf(w) && edgeOf(w)->bar ? edgeOf(w)->height() : 0;
    return {at.x, at.y - top, size.x, size.y + top};
}

SDispatchResult tile(const PHLWINDOW& w, CBox box) {
    if (!validMapped(w) || stashed(w))
        return {.success = false, .error = "没有可排列的窗口"};
    if (w->isFullscreen())
        g_pCompositor->setWindowFullscreenInternal(w, FSMODE_NONE);
    if (!w->m_isFloating)
        if (const auto r = dispatch("setfloating", address(w)); !r.success)
            return r;
    g.former.try_emplace(w.get(), w->m_realSize->goal());
    const double   top = edgeOf(w) && edgeOf(w)->bar ? edgeOf(w)->height() : 0;
    const Vector2D at{box.x, box.y + top}, size{box.w, box.h - top};
    *w->m_realPosition = at;
    *w->m_realSize     = size;
    w->m_position      = at;
    w->m_size          = size;
    w->sendWindowSize(true);
    g_pCompositor->changeWindowZOrder(w, true);
    return {};
}

class CSnapPiece : public IPassElement {
  public:
    CBox                box; // 物理像素
    float               alpha = 1, scale = 1;
    bool                needsLiveBlur() override { return true; }
    bool                needsPrecomputeBlur() override { return false; }
    const char*         passName() override { return "RegulusFrameSnap"; }
    std::optional<CBox> boundingBox() override { return box.copy().expand(3).scale(1. / scale); }
    void                draw(const CRegion& damage) override {
        const int round = 28 * scale;
        g_pHyprOpenGL->renderRect(box, CHyprColor{1, 1, 1, .24F * alpha}, {.damage = &damage, .round = round, .roundingPower = 3.08F, .blur = true, .blurA = alpha});
        const int  line = std::round(1.5F * scale);
        CGradientValueData edge{CHyprColor{1, 1, 1, .6F * alpha}};
        g_pHyprOpenGL->renderBorder(box.copy().expand(-line), edge, {.round = round - line, .roundingPower = 3.08F, .borderSize = line, .a = 1, .outerRound = round});
    }
};

void preview(const PHLWINDOW& w, const Vector2D& p) {
    auto&      s = g.snap;
    const auto m = g_pCompositor->getMonitorFromVector(p);
    const auto z = m && w->m_isFloating && !w->m_draggingTiled && !w->isX11OverrideRedirect() ? zoneAt(m, p) : Zone::NONE;
    if (z == s.zone && (z == Zone::NONE || s.monitor == m))
        return;
    if (s.zone != Zone::NONE)
        g_pHyprRenderer->damageBox(s.from.copy().expand(4)), g_pHyprRenderer->damageBox(s.to.copy().expand(4));
    s = {.zone = z, .monitor = m, .from = outer(w, false), .to = z == Zone::NONE ? CBox{} : berth(m, z), .drawn = {}, .start = Clock::now()};
    if (z != Zone::NONE)
        g_pHyprRenderer->damageBox(s.to.copy().expand(4));
}

// 各阶段插入动画元素：形变窗口在普通窗口之上、程序坞之下；贴靠预览紧贴被拖动窗口的下方；旧画面盖住一切
void stage(eRenderStage at) {
    if (g_pHyprRenderer->m_bRenderingSnapshot || g.broken)
        return;
    auto&      rd = g_pHyprOpenGL->m_renderData;
    const auto m  = rd.pMonitor.lock();
    if (!m)
        return;
    auto& pass = g_pHyprRenderer->m_renderPass;
    if (at == RENDER_POST_WINDOWS && !g.flights.empty() && lively())
        for (const auto& f : g.flights) {
            if (f.monitor != m)
                continue;
            auto el = makeUnique<CFlightPiece>();
            el->f   = f;
            pass.add(std::move(el));
        }
    else if (at == RENDER_PRE_WINDOW && g.snap.zone != Zone::NONE && g.snap.monitor == m && rd.currentWindow == g.press.window) {
        const float t = std::min(1.F, since(g.snap.start) / .24F), k = lively() ? bezier(t, .2F, .9F, .3F, 1) : 1;
        const auto &a = g.snap.from, &b = g.snap.to;
        auto        el = makeUnique<CSnapPiece>();
        el->box        = CBox{std::lerp(a.x, b.x, k), std::lerp(a.y, b.y, k), std::lerp(a.w, b.w, k), std::lerp(a.h, b.h, k)}.translate(-m->m_position).scale(m->m_scale).round();
        el->alpha      = k;
        el->scale      = m->m_scale;
        pass.add(std::move(el));
    } else if (at == RENDER_LAST_MOMENT && g.veil.tex && g.veil.monitor == m) {
        auto el   = makeUnique<CVeilPiece>();
        el->alpha = 1 - bezier((since(g.veil.start) - g.veil.hold) / .42F, .4F, 0, .2F, 1);
        pass.add(std::move(el));
    }
}

// 形变快照已包含阴影，真实窗口在这段时间不可见。让它直接结束工作区与
// 焦点切换附带的渐变，避免与快照争用同一片重绘区域。
void finishFades(const PHLWINDOW& w) {
    if (flight(w) == g.flights.end())
        return;
    w->m_movingFromWorkspaceAlpha->warp();
    w->m_movingToWorkspaceAlpha->warp();
    w->m_activeInactiveAlpha->warp();
    w->m_realShadowColor->warp();
}

SDispatchResult minimize(const PHLWINDOW& w) {
    if (!validMapped(w) || !w->m_workspace)
        return {.success = false, .error = "没有可最小化的窗口"};
    if (stashed(w))
        return {};
    std::erase_if(g.stash, [&](const auto& r) { return !r.window || r.window == w; });
    g.stash.push_back({w, w->m_workspace->m_id, w->m_workspace->m_name, w->m_pinned});
    fly(w, true);
    w->m_pinned       = false;
    const bool active = Desktop::focusState()->window() == w;
    if (active) // 先交出焦点，合成器便不会按指针位置另选窗口
        if (const auto next = successor(w))
            Desktop::focusState()->fullWindowFocus(next);
    const auto r = dispatch("movetoworkspacesilent", std::string(STASH) + "," + address(w));
    if (!r.success) {
        ground(w);
        return r;
    }
    if (Desktop::focusState()->window() == w)
        Desktop::focusState()->rawWindowFocus(nullptr);
    finishFades(w);
    announceState(w, true);
    return {};
}

std::string token(const Record& r) { return r.id > 0 ? std::to_string(r.id) : r.name.starts_with("special") ? r.name : "name:" + r.name; }

SDispatchResult restore(PHLWINDOW w, bool reveal = true) {
    if (!w)
        for (auto it = g.stash.rbegin(); it != g.stash.rend() && !w; ++it)
            w = it->window.lock();
    if (!validMapped(w) || !stashed(w))
        return {.success = false, .error = "没有已最小化的窗口"};
    const auto it = std::ranges::find_if(g.stash, [&](const auto& r) { return r.window == w; });
    const auto m  = Desktop::focusState()->monitor();
    Record     r  = it != g.stash.end() ? *it : Record{w, m && m->m_activeWorkspace ? m->m_activeWorkspace->m_id : 1, m && m->m_activeWorkspace ? m->m_activeWorkspace->m_name : "1", false};
    if (it != g.stash.end())
        g.stash.erase(it);
    const auto done = dispatch("movetoworkspacesilent", token(r) + "," + address(w));
    if (!done.success)
        return done;
    w->m_pinned = r.pinned && w->m_isFloating;
    announceState(w, false);
    if (!reveal) {
        ground(w);
        return {};
    }
    w->m_realPosition->warp(); // 直接落在最终位置，由形变动画负责过渡
    w->m_realSize->warp();
    w->m_movingFromWorkspaceAlpha->setValueAndWarp(1);
    w->m_movingToWorkspaceAlpha->setValueAndWarp(1);
    fly(w, false);
    if (w->m_workspace && !w->m_workspace->isVisible())
        r.name.starts_with("special:") ? dispatch("togglespecialworkspace", r.name.substr(8)) : dispatch("workspace", token(r));
    Desktop::focusState()->fullWindowFocus(w);
    g_pCompositor->changeWindowZOrder(w, true);
    finishFades(w);
    return {};
}

SDispatchResult zoom(const PHLWINDOW& w, eFullscreenMode mode) {
    if (!validMapped(w) || stashed(w))
        return {.success = false, .error = "没有可缩放的窗口"};
    Desktop::focusState()->fullWindowFocus(w);
    g_pCompositor->changeWindowZOrder(w, true);
    g_pCompositor->setWindowFullscreenInternal(w, w->isEffectiveInternalFSMode(mode) ? FSMODE_NONE : mode);
    return {};
}

// 增减桌面。配置关键字只能设为常驻而不能取消，因此直接改动本次会话的规则，重读配置后恢复默认。
SDispatchResult desk(const std::string& arg) {
    const bool keep = arg.starts_with("keep ");
    const long id   = arg.size() > 5 ? std::strtol(arg.c_str() + 5, nullptr, 10) : 0;
    if ((!keep && !arg.starts_with("drop ")) || id < 1 || id > 99)
        return {.success = false, .error = "用法 regulus:desk keep 4 或 regulus:desk drop 4"};
    auto&      rules = g_pConfigManager->m_workspaceRules;
    const auto name  = std::to_string(id);
    auto       it    = std::ranges::find_if(rules, [&](const auto& r) { return r.workspaceString == name; });
    if (it == rules.end()) {
        SWorkspaceRule r;
        r.workspaceString = r.workspaceName = name;
        r.workspaceId                       = id;
        it                                  = rules.insert(rules.end(), std::move(r));
    }
    it->isPersistent = keep;
    g_pConfigManager->ensurePersistentWorkspacesPresent();
    return {};
}

PHLWINDOW named(std::string arg) {
    std::erase_if(arg, [](unsigned char c) { return std::isspace(c); });
    return arg.empty() ? Desktop::focusState()->window() : g_pCompositor->getWindowByRegex(arg);
}

// 程序坞上报各窗口的落点：显示器名，随后每项为 地址=x,y，坐标相对显示器左上角。空列表表示程序坞已隐藏。
SDispatchResult dock(const std::string& arg) {
    std::istringstream in(arg);
    std::string        name, part;
    if (!(in >> name))
        return {.success = false, .error = "用法 regulus:dock 显示器 [地址=x,y …]"};
    auto& slots = g.slots[name];
    slots.clear();
    while (in >> part) {
        uintptr_t at = 0;
        double    x = 0, y = 0;
        if (std::sscanf(part.c_str(), "0x%lx=%lf,%lf", &at, &x, &y) == 3 && std::isfinite(x) && std::isfinite(y))
            slots[at] = {x, y};
    }
    return {};
}

SDispatchResult arrange(const std::string& arg) {
    std::istringstream in(arg);
    std::string        side, who;
    in >> side >> who;
    const auto w = named(who);
    const auto m = w ? w->m_monitor.lock() : nullptr;
    if (!m)
        return {.success = false, .error = "没有可排列的窗口"};
    if (side == "center") {
        const auto   b = berth(m, Zone::FILL);
        const double x = std::min(1080., std::round(b.w * .72)), y = std::round(b.h * .86);
        return tile(w, {std::round(b.x + (b.w - x) / 2), std::round(b.y + (b.h - y) / 2), x, y});
    }
    if (side != "left" && side != "right" && side != "fill")
        return {.success = false, .error = "用法 regulus:tile left|right|center|fill [窗口]"};
    return tile(w, berth(m, side == "left" ? Zone::LEFT : side == "right" ? Zone::RIGHT : Zone::FILL));
}

// ───────────────────────── 指针与触摸

struct Hit {
    CEdge* edge  = nullptr;
    int    light = -1;
    bool   group = false, rim = false;
};

int grab() {
    static auto on = CConfigValue<Hyprlang::INT>("general:resize_on_border"), border = CConfigValue<Hyprlang::INT>("general:border_size"),
                extend = CConfigValue<Hyprlang::INT>("general:extend_border_grab_area");
    return *on ? *border + *extend : 0;
}

// 指针下最靠前的标题栏。被菜单、面板、弹出层或其他窗口遮住时不算命中。
Hit hit(const Vector2D& p, bool touch = false) {
    const int g_ = touch ? 0 : grab();
    if (std::ranges::none_of(g.edges, [&](const auto& it) { return it.second->bar && it.second->box().expand(g_).containsPoint(p); }))
        return {};
    const auto m = g_pCompositor->getMonitorFromVector(p);
    if (!m || g_pSessionLockManager->isSessionLocked() || !g_pInputManager->m_exclusiveLSes.empty() || PROTO::data->dndActive() || g_pInputManager->isConstrained())
        return {};

    PHLWINDOW w;
    if (touch) { // 合成器的查找固定使用指针位置，触摸需要自行判断前后关系
        for (const auto& o : g_pCompositor->m_windows)
            if (validMapped(o) && !o->isHidden() && o->m_workspace && o->m_workspace->isVisible() &&
                o->getWindowBoxUnified(Desktop::View::RESERVED_EXTENTS | Desktop::View::INPUT_EXTENTS).containsPoint(p) &&
                (!w || (o->m_isFloating && (o->m_pinned || !w->m_pinned)) || (!w->m_isFloating && o->isFullscreen())))
                w = o;
    } else
        w = g_pCompositor->vectorToWindowUnified(p, Desktop::View::RESERVED_EXTENTS | Desktop::View::INPUT_EXTENTS | Desktop::View::ALLOW_FLOATING);
    auto* e = edgeOf(w);
    if (!e || !e->bar || fullscreen(w) || w->hasPopupAt(p))
        return {};
    const auto ws = w->m_workspace;
    if (ws && ws->m_hasFullscreenWindow && !w->isFullscreen() && !(w->m_isFloating && (w->m_createdOverFullscreen || w->m_pinned)))
        return {};

    Vector2D at;
    PHLLS    layer;
    if (g_pCompositor->vectorToLayerPopupSurface(p, m, &at, &layer) || g_pInputManager->m_relay.popupFromCoords(p) ||
        g_pCompositor->vectorToLayerSurface(p, &m->m_layerSurfaceLayers[ZWLR_LAYER_SHELL_V1_LAYER_OVERLAY], &at, &layer) ||
        g_pCompositor->vectorToLayerSurface(p, &m->m_layerSurfaceLayers[ZWLR_LAYER_SHELL_V1_LAYER_TOP], &at, &layer))
        return {};

    const auto box = e->box();
    Hit        h{.edge = e};
    if (g_ > 0 && !w->isFullscreen() && (p.y < box.y + 3 || p.x < box.x || p.x >= box.x + box.w)) {
        h.rim = box.copy().expand(g_).containsPoint(p) && p.y < box.y + box.h;
        return h.rim ? h : Hit{};
    }
    if (!box.containsPoint(p))
        return {};
    const float  s = m->m_scale;
    const Lights l{s, std::round(e->height() * s), (float)std::round(box.w * s)};
    const auto   q = (p - box.pos()) * s;
    if (std::abs(q.y - l.y) <= l.radius + 4 * s && q.x >= l.x - l.radius - 4 * s && q.x <= l.x + 2 * l.pitch + l.radius + 4 * s) {
        h.group     = true;
        const int i = std::clamp((int)std::round((q.x - l.x) / l.pitch), 0, 2);
        if (std::abs(q.x - l.x - i * l.pitch) <= l.radius + 2 * s)
            h.light = Lights::ROLE[i];
    }
    return h;
}

void heat(const PHLWINDOWREF& w, int light) {
    if (g.hot == w && g.aim == light)
        return;
    g.aim          = light;
    const auto old = std::exchange(g.hot, w);
    for (const auto& ref : {old, w})
        if (auto* e = edgeOf(ref.lock()))
            e->damage();
}

void rim(const Hit& h, const Vector2D& p) {
    if (!h.rim) {
        if (std::exchange(g.rim, false))
            Cursor::overrideController->unsetOverride(Cursor::CURSOR_OVERRIDE_WINDOW_EDGE);
        return;
    }
    const auto b = h.edge->box();
    const int  k = 14;
    g.rim        = true;
    Cursor::overrideController->setOverride(p.x < b.x + k ? (p.y < b.y + k ? "nw-resize" : "w-resize") : p.x >= b.x + b.w - k ? (p.y < b.y + k ? "ne-resize" : "e-resize") : "n-resize",
                                            Cursor::CURSOR_OVERRIDE_WINDOW_EDGE);
}

// 指针停在标题栏上时由合成器持有，客户端不会收到越界坐标
void hold(const Vector2D& p, const PHLWINDOW& w) {
    static auto follow = CConfigValue<Hyprlang::INT>("input:follow_mouse"), monitors = CConfigValue<Hyprlang::INT>("misc:mouse_move_focuses_monitor");
    auto&       in      = *g_pInputManager;
    const bool  refocus = in.m_lastCursorPosFloored == p.floor();
    in.m_lastCursorPosFloored = p.floor();
    const auto m              = g_pCompositor->getMonitorFromVector(p);
    if (m && m != Desktop::focusState()->monitor() && *monitors)
        Desktop::focusState()->rawMonitorFocus(m);
    if (m && g_pPointerManager->softwareLockedFor(m))
        g_pCompositor->scheduleFrameForMonitor(m, Aquamarine::IOutput::AQ_SCHEDULE_CURSOR_MOVE);
    if (in.m_borderIconDirection != BORDERICON_NONE) {
        in.m_borderIconDirection = BORDERICON_NONE;
        if (!g.rim)
            Cursor::overrideController->unsetOverride(Cursor::CURSOR_OVERRIDE_WINDOW_EDGE);
    }
    if ((refocus || *follow == 1) && w && Desktop::focusState()->window() != w)
        Desktop::focusState()->rawWindowFocus(w);
    if (!std::exchange(g.over, true) || g_pSeatManager->m_state.pointerFocus) {
        g_pSeatManager->setPointerFocus(nullptr, {});
        g_pHyprRenderer->setCursorFromName("left_ptr");
        in.m_emptyFocusCursorSet = true;
    }
}

void beginDrag(const PHLWINDOW& w, const Vector2D& p, eMouseBindMode mode) {
    if (mode == MBIND_MOVE && w->isFullscreen()) { // 先还原，指针仍落在标题栏的同一比例处
        const auto* e  = edgeOf(w);
        const auto  at = w->m_realPosition->value(), size = w->m_realSize->value();
        const auto  b  = e && e->bar ? e->box() : CBox{at.x, at.y, std::max(1., size.x), 0}; // 自绘标题栏在窗口内部
        const float fx = std::clamp((g.press.at.x - b.x) / b.w, 0., 1.), fy = g.press.at.y - b.y;
        g_pCompositor->setWindowFullscreenInternal(w, FSMODE_NONE);
        if (w->m_isFloating) {
            const Vector2D pos{std::round(p.x - fx * w->m_realSize->goal().x), std::round(p.y - fy + b.h)};
            *w->m_realPosition = pos;
            w->m_position      = pos;
        }
    }
    if (const auto it = g.former.find(w.get()); it != g.former.end()) { // 贴靠过的窗口拖开后恢复原来的大小
        if (mode == MBIND_MOVE && w->m_isFloating) {
            const auto     b    = outer(w, false);
            const auto     size = it->second;
            const float    fx   = std::clamp((g.press.at.x - b.x) / std::max(1., b.w), 0., 1.);
            const Vector2D at{std::round(p.x - fx * size.x), w->m_realPosition->value().y + p.y - g.press.at.y};
            w->m_realPosition->setValueAndWarp(at);
            *w->m_realSize = size;
            w->m_position  = at;
            w->m_size      = size;
            w->sendWindowSize(true);
        }
        g.former.erase(it);
    }
    (mode == MBIND_MOVE ? g.press.drag : g.press.resize) = true;
    g_pInputManager->m_currentlyDraggedWindow            = w;
    g_pInputManager->m_dragMode                          = mode;
    g_pLayoutManager->getCurrentLayout()->onBeginDragWindow();
    if (mode == MBIND_MOVE) // 移动窗口时保持箭头
        Cursor::overrideController->unsetOverride(Cursor::CURSOR_OVERRIDE_SPECIAL_ACTION);
}

void act(const PHLWINDOW& w, int light, bool alt) {
    if (light == 0)
        g_pCompositor->closeWindow(w);
    else if (light == 1)
        minimize(w);
    else if (light == 2)
        zoom(w, alt ? FSMODE_FULLSCREEN : FSMODE_MAXIMIZED);
}

void begin(const Hit& h, const Vector2D& p) {
    const auto w  = h.edge->window.lock();
    auto&      ps = g.press;
    ps.window     = w;
    ps.light      = h.light;
    ps.at         = p;
    ps.inside     = h.light >= 0;
    ps.drag = ps.resize = ps.twice = ps.spent = false;
    if (h.light >= 0) { // 后台窗口的按钮直接生效，不必先激活
        if (h.light == 2)
            wl_event_source_timer_update(ps.timer, 500);
        h.edge->damage();
        return;
    }
    ps.twice = g.click.window == w && p.distance(g.click.at) < 5 && Clock::now() - g.click.when < std::chrono::milliseconds(400);
    g.click  = {w, p, Clock::now()};
    Desktop::focusState()->fullWindowFocus(w);
    if (w->m_isFloating)
        g_pCompositor->changeWindowZOrder(w, true);
}

void finish() {
    auto&      ps     = g.press;
    const auto w      = ps.window.lock();
    const auto light  = ps.light;
    const bool inside = ps.inside, drag = ps.drag || ps.resize, twice = ps.twice, spent = ps.spent;
    ps.window.reset();
    ps.finger.reset();
    ps.light = -1;
    ps.drag = ps.resize = ps.client = false;
    wl_event_source_timer_update(ps.timer, 0);
    if (drag) {
        CKeybindManager::changeMouseBindMode(MBIND_INVALID);
        if (const auto s = std::exchange(g.snap, {}); s.zone != Zone::NONE && validMapped(w) && s.monitor) {
            g_pHyprRenderer->damageBox(s.from.copy().expand(4)), g_pHyprRenderer->damageBox(s.to.copy().expand(4));
            tile(w, s.to);
        } else if (auto* e = edgeOf(w))
            settle(w, e->height(), false);
    } else if (validMapped(w)) {
        edgeOf(w) ? edgeOf(w)->damage() : void();
        const bool alt = g_pInputManager->getModsFromAllKBs() & HL_MODIFIER_ALT;
        if (light >= 0 && inside && !spent)
            later([ref = PHLWINDOWREF{w}, light, alt] { if (ref) act(ref.lock(), light, alt); });
        else if (light < 0 && twice) {
            g.click.window.reset();
            const std::string_view what = *g.twice;
            if (what != "none")
                later([ref = PHLWINDOWREF{w}, light = what == "minimize" ? 1 : 2] { if (ref) act(ref.lock(), light, false); });
        }
    }
    later([] { g_pInputManager->simulateMouseMovement(); });
}

void onMove(SCallbackInfo& info) {
    const auto p  = g_pInputManager->getMouseCoordsInternal();
    auto&      ps = g.press;
    if (const auto w = ps.window.lock(); w && !ps.finger) {
        if (ps.drag || ps.resize) {
            if (ps.drag)
                preview(w, p);
            if (ps.client) { // 拖动期间不向应用发送坐标，落定后再重新进入，应用随即得知新位置
                hold(p, nullptr);
                g_pLayoutManager->getCurrentLayout()->onMouseMove(p);
                info.cancelled = true;
            }
            return;
        }
        if (ps.light < 0) {
            if (p.distance(ps.at) >= 4)
                return beginDrag(w, p, MBIND_MOVE);
        } else if (const auto h = hit(p); ps.inside != (h.edge && h.edge->window == w && h.light == ps.light)) {
            ps.inside = !ps.inside;
            edgeOf(w) ? edgeOf(w)->damage() : void();
        }
        hold(p, nullptr);
        info.cancelled = true;
        return;
    }
    const bool busy = !g_pInputManager->m_currentlyHeldButtons.empty() || g_pInputManager->m_dragMode != MBIND_INVALID || g_pSeatManager->m_seatGrab;
    const auto h    = busy ? Hit{} : hit(p);
    heat(h.group ? h.edge->window : PHLWINDOWREF{}, h.light);
    rim(h, p);
    if (!h.edge) {
        g.over = false;
        return;
    }
    hold(p, h.edge->window.lock());
    info.cancelled = true;
}

void onButton(SCallbackInfo& info, const IPointer::SButtonEvent& e) {
    if (e.state == WL_POINTER_BUTTON_STATE_RELEASED) {
        if (e.button == BTN_LEFT && g.press.client) // 按下时已交给合成器记录，松开也照常放行
            return finish();
        if (!g.held.erase(e.button))
            return;
        info.cancelled = true;
        if (e.button == BTN_LEFT && !g.press.finger)
            finish();
        return;
    }
    const auto p = g_pInputManager->getMouseCoordsInternal();
    if (g.press.window) {
        info.cancelled = true;
        g.held.insert(e.button);
        return;
    }
    if (g_pInputManager->m_clickBehavior != CLICKMODE_DEFAULT || g_pInputManager->getModsFromAllKBs() & HL_MODIFIER_META || !g_pInputManager->m_currentlyHeldButtons.empty())
        return;
    const auto h = hit(p);
    if (!h.edge)
        return;
    info.cancelled = true;
    g.held.insert(e.button);
    if (g_pSeatManager->m_seatGrab) { // 菜单或面板打开时，第一次点击只负责收起它
        g_pSeatManager->setGrab(nullptr);
        return;
    }
    if (e.button != BTN_LEFT)
        return;
    if (h.rim) {
        g.press.window = h.edge->window;
        g.press.at     = p;
        beginDrag(h.edge->window.lock(), p, MBIND_RESIZE);
        return;
    }
    begin(h, p);
}

Vector2D touchPoint(const Vector2D& pos, const SP<ITouch>& device) {
    static PHLMONITORREF last;
    if (device) {
        const auto m = device->m_boundOutput.empty() ? nullptr : g_pCompositor->getMonitorFromName(device->m_boundOutput);
        last         = m ? m : Desktop::focusState()->monitor();
    }
    return last ? last->m_position + pos * last->m_size : Vector2D{};
}

void onTouchDown(SCallbackInfo& info, const ITouch::SDownEvent& e) {
    const auto p = touchPoint(e.pos, e.device);
    if (g.press.window || g_pSeatManager->m_seatGrab)
        return;
    const auto h = hit(p, true);
    if (!h.edge)
        return;
    begin(h, p);
    g.press.finger = e.touchID;
    info.cancelled = true;
}

void onTouchMove(SCallbackInfo& info, const ITouch::SMotionEvent& e) {
    auto&      ps = g.press;
    const auto w  = ps.window.lock();
    if (ps.finger != e.touchID)
        return;
    info.cancelled = true;
    if (!w)
        return;
    const auto p = touchPoint(e.pos, nullptr);
    if (ps.light >= 0) {
        const auto h = hit(p, true);
        if (ps.inside != (h.edge && h.edge->window == w && h.light == ps.light))
            ps.inside = !ps.inside, edgeOf(w)->damage();
    } else if (w->m_isFloating && !w->isFullscreen() && (!ps.twice || p.distance(ps.at) > 12)) {
        g_pHyprRenderer->damageWindow(w);
        const auto pos = w->m_realPosition->goal() + p - ps.at;
        w->m_realPosition->setValueAndWarp(pos);
        w->m_position = pos;
        ps.at         = p;
        ps.twice      = false;
        g_pHyprRenderer->damageWindow(w);
    }
}

void onTouchUp(SCallbackInfo& info, const ITouch::SUpEvent& e) {
    if (g.press.finger != e.touchID)
        return;
    info.cancelled = true;
    const auto w   = g.press.window.lock();
    if (auto* edge = edgeOf(w); edge && g.press.light < 0)
        w->sendWindowSize(true), settle(w, edge->height(), false);
    finish();
}

int hold_(void*) { // 长按绿色按钮进入全屏
    auto& ps = g.press;
    if (const auto w = ps.window.lock(); w && ps.light == 2 && ps.inside) {
        ps.spent = true;
        zoom(w, FSMODE_FULLSCREEN);
    }
    return 0;
}

// ───────────────────────── 窗口能力

void capabilities(const SP<CXDGToplevelResource>& t, bool minimise) {
    if (!t->m_resource || t->m_resource->version() < 5)
        return;
    wl_array list;
    wl_array_init(&list);
    for (uint32_t c : {XDG_TOPLEVEL_WM_CAPABILITIES_FULLSCREEN, XDG_TOPLEVEL_WM_CAPABILITIES_MAXIMIZE, XDG_TOPLEVEL_WM_CAPABILITIES_MINIMIZE})
        if (c != XDG_TOPLEVEL_WM_CAPABILITIES_MINIMIZE || minimise)
            *(uint32_t*)wl_array_add(&list, sizeof(c)) = c;
    t->m_resource->sendWmCapabilities(&list);
    wl_array_release(&list);
    if (t->m_owner && !t->m_owner->m_initialCommit)
        t->m_owner->scheduleConfigure();
}

// 应用自绘标题栏的拖动与边缘缩放。合成器忽略这类请求，由这里接手，前提是左键仍按在该应用上。
void grab(const WP<CXDGToplevelResource>& t, wl_resource* seat, uint32_t serial, eMouseBindMode mode) {
    const auto  w    = t ? t->m_window.lock() : PHLWINDOW{};
    auto&       in   = *g_pInputManager;
    const auto& held = in.m_currentlyHeldButtons;
    if (!edgeOf(w) || !validMapped(w) || g.press.window || in.m_dragMode != MBIND_INVALID || std::ranges::find(held, (uint32_t)BTN_LEFT) == held.end())
        return;
    if (!g_pSeatManager->serialValid(g_pSeatManager->seatResourceForClient(wl_resource_get_client(seat)), serial, false))
        return;
    auto& ps  = g.press;
    ps.window = w;
    ps.light  = -1;
    ps.at     = in.getMouseCoordsInternal();
    ps.inside = ps.twice = ps.spent = false;
    ps.client                       = true;
    g_pSeatManager->setPointerFocus(nullptr, {});
    if (w->m_isFloating)
        g_pCompositor->changeWindowZOrder(w, true);
    beginDrag(w, ps.at, mode);
}

// 告诉客户端可以最小化，它们自带的最小化按钮随之出现，点击后同样由这里处理
void announce() {
    std::erase_if(g.tops, [](const auto& t) { return t.top.expired(); });
    for (const auto& t : PROTO::xdgShell->m_toplevels) {
        if (!t || std::ranges::any_of(g.tops, [&](const auto& o) { return o.top == t; }))
            continue;
        capabilities(t, true);
        WP<CXDGToplevelResource> ref = t;
        t->m_resource->setMove([ref](CXdgToplevel*, wl_resource* seat, uint32_t serial) { grab(ref, seat, serial, MBIND_MOVE); });
        t->m_resource->setResize([ref](CXdgToplevel*, wl_resource* seat, uint32_t serial, xdgToplevelResizeEdge edge) {
            if (edge != XDG_TOPLEVEL_RESIZE_EDGE_NONE)
                grab(ref, seat, serial, MBIND_RESIZE);
        });
        g.tops.push_back({ref, t->m_events.stateChanged.listen([ref] {
                              if (ref && ref->m_state.requestsMinimize.value_or(false))
                                  later([w = ref->m_window] { if (w) minimize(w.lock()); });
                          })});
    }
}

void observe(wl_client* client) {
    auto* w      = new Watch{};
    w->made.notify = [](wl_listener*, void* data) {
        if (std::strcmp(wl_resource_get_class((wl_resource*)data), "xdg_toplevel") == 0)
            later(announce);
    };
    w->gone.notify = [](wl_listener* l, void*) {
        Watch* w = wl_container_of(l, w, gone);
        wl_list_remove(&w->made.link);
        wl_list_remove(&w->gone.link);
        g.clients.erase(w);
        delete w;
    };
    wl_client_add_resource_created_listener(client, &w->made);
    wl_client_add_destroy_listener(client, &w->gone);
    g.clients.insert(w);
}

// ───────────────────────── 配置

void configure() {
    g.tints.clear();
    g.skips.clear();
    const auto split = [](const std::string& s) {
        std::vector<std::string> out;
        std::stringstream        in(s);
        for (std::string part; std::getline(in, part, ';');)
            if (const auto a = part.find_first_not_of(" \t"); a != std::string::npos)
                out.push_back(part.substr(a, part.find_last_not_of(" \t") - a + 1));
        return out;
    };
    const auto bad = [](const std::string& s) { HyprlandAPI::addNotification(g.handle, "Regulus 窗口框架忽略了无法识别的设置 " + s, CHyprColor{1, .7, .2, 1}, 6000); };
    for (const auto& s : split(*g.skip))
        try {
            g.skips.emplace_back(s, std::regex::icase);
        } catch (const std::regex_error&) { bad(s); }
    for (const auto& s : split(*g.tint)) // 类名正则=RRGGBB 或 RRGGBBAA
        try {
            const auto  at  = s.rfind('=');
            const auto  hex = at == std::string::npos ? "" : s.substr(at + 1);
            if ((hex.size() != 6 && hex.size() != 8) || hex.find_first_not_of("0123456789abcdefABCDEF") != std::string::npos)
                throw std::invalid_argument(s);
            const auto v = std::stoull(hex.size() == 6 ? hex + "ff" : hex, nullptr, 16);
            g.tints.emplace_back(std::regex(s.substr(0, at), std::regex::icase), rgba((v >> 8) | ((v & 255) << 24)));
        } catch (const std::exception&) { bad(s); }
    g.dark = *g.night != 0;
    for (const auto& w : g_pCompositor->m_windows)
        if (auto* e = edgeOf(w)) {
            tint(e, w);
            sync(w);
            e->retone();
            if (e->bar)
                g_pDecorationPositioner->repositionDeco(e->bar);
            g_pHyprRenderer->damageWindow(w);
        }
}

Num number(const char* name, Hyprlang::INT value) {
    const auto key = std::string(NAME) + name;
    HyprlandAPI::addConfigValue(g.handle, key, value);
    return {(Hyprlang::INT* const*)HyprlandAPI::getConfigValue(g.handle, key)->getDataStaticPtr()};
}

Str string(const char* name, const char* value) {
    const auto key = std::string(NAME) + name;
    HyprlandAPI::addConfigValue(g.handle, key, Hyprlang::STRING{value});
    return {(Hyprlang::STRING const*)HyprlandAPI::getConfigValue(g.handle, key)->getDataStaticPtr()};
}

void hook(const char* event, std::function<void(SCallbackInfo&, std::any&)> fn) {
    auto h = HyprlandAPI::registerCallbackDynamic(g.handle, event, [fn = std::move(fn)](void*, SCallbackInfo& info, std::any data) { fn(info, data); });
    if (!h)
        throw std::runtime_error(std::string("Regulus: 无法订阅事件 ") + event);
    g.hooks.push_back(std::move(h));
}
} // namespace

APICALL EXPORT std::string PLUGIN_API_VERSION() { return HYPRLAND_API_VERSION; }

APICALL EXPORT PLUGIN_DESCRIPTION_INFO PLUGIN_INIT(HANDLE handle) {
    if (std::strcmp(__hyprland_api_get_hash(), __hyprland_api_get_client_hash()) != 0)
        throw std::runtime_error("Regulus: Hyprland ABI 不匹配");
    g.handle = handle;

    g.enabled    = number("enabled", 1);
    g.height     = number("height", 32);
    g.size       = number("font_size", 13);
    g.night      = number("dark", 0);
    g.adaptive   = number("adaptive", 1);
    g.outline    = number("outline", 1);
    g.place      = number("place", 1);
    g.pace       = number("pace", 100); // 动画速度百分比，测试放慢后取中间帧
    g.barLight   = number("bar_light", 0xfff1f5fb);
    g.barDark    = number("bar_dark", 0xff1a2334);
    g.outerLight = number("outer_light", 0x3d000000);
    g.outerDark  = number("outer_dark", 0x99000000);
    g.innerLight = number("inner_light", 0x59ffffff);
    g.innerDark  = number("inner_dark", 0x2bffffff);
    g.close      = number("close", 0xff3f66cf);
    g.minimize   = number("minimize", 0xffa9c8ff);
    g.zoom       = number("zoom", 0xff6f9cf2);
    g.alarm      = number("close_hover", 0xffe8705f);
    g.font       = string("font", "Inter Variable,Noto Sans CJK SC,Sans");
    g.align      = string("title_align", "left");
    g.twice      = string("double_click", "zoom");
    g.tint       = string("tint", "");
    g.skip       = string("skip", "^org\\.regulus\\.desk$");

    auto* loop    = g_pCompositor->m_wlEventLoop;
    g.probe.timer = wl_event_loop_add_timer(loop, tick, nullptr);
    g.press.timer = wl_event_loop_add_timer(loop, hold_, nullptr);
    g.beat.timer  = wl_event_loop_add_timer(loop, onBeat, nullptr);

    hook("openWindow", [](auto&, auto& data) { attach(std::any_cast<PHLWINDOW>(data), true); });
    hook("closeWindow", [](auto&, auto& data) {
        const auto w = std::any_cast<PHLWINDOW>(data);
        std::erase_if(g.stash, [&](const auto& r) { return !r.window || r.window == w; });
        g.former.erase(w.get());
        if (const auto it = flight(w); it != g.flights.end()) {
            g_pHyprRenderer->damageBox(it->drawn);
            g.flights.erase(it);
        }
        if (w && w->m_isFloating && !w->parent() && !w->isFullscreen() && w->m_workspace && !w->m_workspace->m_isSpecialWorkspace)
            g.spots[w->m_class] = w->m_realPosition->goal();
        if (g.press.window == w)
            g.snap = {};
        if (g.press.window == w && !g.press.drag && !g.press.resize)
            g.press.window.reset();
        if (g.hot == w)
            g.hot.reset();
    });
    hook("moveWindow", [](auto&, auto& data) {
        const auto args = std::any_cast<std::vector<std::any>>(data);
        const auto w    = std::any_cast<PHLWINDOW>(args.at(0));
        if (!stashed(w)) // 用户以其他方式移出后，记录随之作废
            std::erase_if(g.stash, [&](const auto& r) { return !r.window || r.window == w; });
    });
    hook("preRender", [](auto&, auto& data) {
        if (g.flights.empty() && !g.veil.fbo && g.snap.zone == Zone::NONE)
            return;
        if (const auto m = std::any_cast<PHLMONITOR>(data))
            advance(m);
    });
    hook("render", [](auto&, auto& data) { stage(std::any_cast<eRenderStage>(data)); });
    hook("activeWindow", [](auto&, auto&) {
        const auto active = Desktop::focusState()->window();
        for (auto& [w, e] : g.edges)
            if (e->focus.to({w == active.get() ? 1.F : 0.F}))
                e->damage(), e->ring();
    });
    hook("keyboardFocus", [](auto&, auto&) {
        // 菜单与面板借用键盘时，Hyprland 已取消原窗口的 activated 标志。
        // 只恢复前台窗口的外观，输入仍交给浮层。切窗时由合成器正常撤销激活。
        const auto w = Desktop::focusState()->window();
        if (!*g.enabled || !validMapped(w) || w->m_isX11 || !w->m_xdgSurface || !w->m_xdgSurface->m_toplevel || g_pSessionLockManager->isSessionLocked())
            return;
        const auto surface = Desktop::focusState()->surface();
        const auto wl      = surface ? Desktop::View::CWLSurface::fromResource(surface) : nullptr;
        const auto layer   = wl && wl->view() ? Desktop::View::CLayerSurface::fromView(wl->view()) : nullptr;
        if (layer && layer->m_namespace == "regulus-glass-popover")
            w->m_xdgSurface->m_toplevel->setActive(true);
    });
    hook("windowTitle", [](auto&, auto& data) {
        if (auto* e = edgeOf(std::any_cast<PHLWINDOW>(data)))
            e->damage();
    });
    hook("windowUpdateRules", [](auto&, auto& data) {
        later([ref = PHLWINDOWREF{std::any_cast<PHLWINDOW>(data)}] { if (ref) sync(ref.lock()); });
    });
    hook("configReloaded", [](auto&, auto&) { later(configure); });
    hook("mouseMove", [](auto& info, auto&) { onMove(info); });
    hook("mouseButton", [](auto& info, auto& data) { onButton(info, std::any_cast<IPointer::SButtonEvent>(data)); });
    hook("touchDown", [](auto& info, auto& data) { onTouchDown(info, std::any_cast<ITouch::SDownEvent>(data)); });
    hook("touchMove", [](auto& info, auto& data) { onTouchMove(info, std::any_cast<ITouch::SMotionEvent>(data)); });
    hook("touchUp", [](auto& info, auto& data) { onTouchUp(info, std::any_cast<ITouch::SUpEvent>(data)); });
    hook("keyPress", [](auto&, auto&) {
        if (g.hot)
            later([] { if (auto* e = edgeOf(g.hot.lock())) e->damage(); });
    });

    HyprlandAPI::addDispatcherV2(handle, "regulus:minimize", [](std::string arg) { return minimize(named(arg)); });
    HyprlandAPI::addDispatcherV2(handle, "regulus:restore", [](std::string arg) { return restore(arg.empty() ? nullptr : named(arg)); });
    HyprlandAPI::addDispatcherV2(handle, "regulus:desk", [](std::string arg) { return desk(arg); });
    HyprlandAPI::addDispatcherV2(handle, "regulus:dock", [](std::string arg) { return dock(arg); });
    HyprlandAPI::addDispatcherV2(handle, "regulus:tile", [](std::string arg) { return arrange(arg); });
    HyprlandAPI::addDispatcherV2(handle, "regulus:veil", [](std::string arg) { return veil(arg); });
    HyprlandAPI::addDispatcherV2(handle, "regulus:zoom", [](std::string arg) { return zoom(named(arg), FSMODE_MAXIMIZED); });

    g.arrive.notify = [](wl_listener*, void* client) { observe((wl_client*)client); };
    wl_display_add_client_created_listener(g_pCompositor->m_wlDisplay, &g.arrive);
    wl_client* client = nullptr;
    wl_list*   list   = wl_display_get_client_list(g_pCompositor->m_wlDisplay);
    wl_client_for_each(client, list) observe(client);
    announce();

    later([] {
        configure();
        const auto windows = g_pCompositor->m_windows;
        for (const auto& w : windows)
            attach(w, false);
    });
    return {"regulus-frame", "Regulus window frame", "Regulus", "1.0"};
}

APICALL EXPORT void PLUGIN_EXIT() {
    if (!g_pCompositor->m_isShuttingDown) // 不把窗口留在看不见的工作区里
        while (!g.stash.empty())
            if (const auto w = g.stash.back().window.lock(); !w || !restore(w, false).success)
                g.stash.pop_back();
    for (const auto& f : g.flights)
        land(f);
    if (g.press.drag || g.press.resize)
        CKeybindManager::changeMouseBindMode(MBIND_INVALID);
    g.hooks.clear();
    if (g.rim)
        Cursor::overrideController->unsetOverride(Cursor::CURSOR_OVERRIDE_WINDOW_EDGE);

    wl_list_remove(&g.arrive.link);
    for (auto* w : g.clients) {
        wl_list_remove(&w->made.link);
        wl_list_remove(&w->gone.link);
        delete w;
    }
    g.clients.clear();
    for (const auto& t : g.tops)
        if (const auto top = t.top.lock()) {
            capabilities(top, false);
            if (top->m_resource) {
                top->m_resource->setMove(nullptr);
                top->m_resource->setResize(nullptr);
            }
        }
    g.tops.clear();

    // 隐藏、渐隐和未映射的窗口也持有装饰，逐一直接移除，避免留下指向已卸载代码的指针
    g_pHyprRenderer->makeEGLCurrent();
    for (const auto& w : g_pCompositor->m_windows) {
        bool any = false;
        for (auto it = w->m_windowDecorations.begin(); it != w->m_windowDecorations.end();) {
            const auto name = (*it)->getDisplayName();
            if (name != "Regulus Titlebar" && name != "Regulus Outline") {
                ++it;
                continue;
            }
            any = true;
            std::erase(w->m_decosToRemove, it->get());
            g_pDecorationPositioner->uncacheDecoration(it->get());
            it = w->m_windowDecorations.erase(it);
        }
        if (!any || !validMapped(w))
            continue;
        g_pDecorationPositioner->forceRecalcFor(w);
        w->updateWindowDecos();
        g_pLayoutManager->getCurrentLayout()->recalculateWindow(w);
        g_pHyprRenderer->damageWindow(w);
    }
    for (const auto& m : g_pCompositor->m_monitors)
        m->m_scheduledRecalc = true;

    g.jobs.clear();
    if (g.idle)
        wl_event_source_remove(g.idle);
    for (auto* timer : {g.probe.timer, g.press.timer, g.beat.timer})
        if (timer)
            wl_event_source_remove(timer);

    for (const char* name : {"RegulusFrameBar", "RegulusFrameEdge", "RegulusFrameFlight", "RegulusFrameVeil", "RegulusFrameSnap"})
        g_pHyprRenderer->m_renderPass.removeAllOfType(name);
    if (g.probe.fence)
        glDeleteSync(g.probe.fence);
    glDeleteBuffers(1, &g.probe.pbo);
    glDeleteTextures(1, &g.probe.tex);
    glDeleteFramebuffers(1, &g.probe.fbo);
    g.flights.clear();
    glDeleteTextures(1, &g.veil.tex);
    glDeleteFramebuffers(1, &g.veil.fbo);
    glDeleteTextures(1, &g.corner.tex);
    glDeleteFramebuffers(1, &g.corner.fbo);
    if (g.vao)
        glDeleteVertexArrays(1, &g.vao);
    for (auto* p : {&g.ink, &g.edge, &g.pick, &g.flightShader, &g.fade})
        if (p->id)
            glDeleteProgram(p->id);
    g_pHyprOpenGL->useProgram(0);
    // 模块常驻内存，状态须完整复位，再次装载才不会用到旧指针
    std::destroy_at(&g);
    std::construct_at(&g);
    g_pInputManager->simulateMouseMovement();
}
