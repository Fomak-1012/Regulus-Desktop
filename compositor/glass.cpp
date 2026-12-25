// Regulus 折射玻璃。
// 外壳把每块玻璃的几何与材质写进自身表面最上方、位于屏幕之外的几行像素。
// 数据与内容在同一次提交里到达，因此玻璃不会落后于图标或文字。
// 这里只读取已经合成好的背景，不截屏、不改动任何客户端的缓冲区。
#include <bits/stdc++.h>

#include <GLES3/gl32.h>

// 渲染队列与帧缓冲在 0.53 没有公开访问接口，做法与上游插件一致。ABI 由加载器逐项核对。
#define private public
#include <hyprland/src/plugins/PluginAPI.hpp>
#include <hyprland/src/Compositor.hpp>
#include <hyprland/src/desktop/state/FocusState.hpp>
#include <hyprland/src/desktop/view/LayerSurface.hpp>
#include <hyprland/src/desktop/view/WLSurface.hpp>
#include <hyprland/src/desktop/view/Window.hpp>
#include <hyprland/src/managers/PointerManager.hpp>
#include <hyprland/src/managers/SeatManager.hpp>
#include <hyprland/src/managers/input/InputManager.hpp>
#include <hyprland/src/protocols/InputMethodV2.hpp>
#include <hyprland/src/render/OpenGL.hpp>
#include <hyprland/src/render/Renderer.hpp>
#include <hyprland/src/render/pass/Pass.hpp>
#include <hyprland/src/render/pass/SurfacePassElement.hpp>
#undef private

#include "glass.glsl.hpp"

namespace {
constexpr std::string_view PREFIX = "regulus-glass-";
constexpr int              LEVELS = 5;
constexpr int              OVERLAY = 3; // zwlr_layer_shell_v1 的最上层
constexpr int              SHAPES = 32;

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

// 每个显示器一组逐级缩小的背景，仅在玻璃附近发生变化时更新对应区域。
struct Pyramid {
    std::array<GLuint, LEVELS> tex{}, fbo{};
    Vector2D                   size;

    void                       drop() {
        glDeleteTextures(LEVELS, tex.data());
        glDeleteFramebuffers(LEVELS, fbo.data());
        tex = {};
        fbo = {};
    }
    bool ensure(const Vector2D& s) {
        if (size == s && tex[0])
            return true;
        drop();
        size = s;
        glGenTextures(LEVELS, tex.data());
        glGenFramebuffers(LEVELS, fbo.data());
        for (int i = 0; i < LEVELS; ++i) {
            glBindTexture(GL_TEXTURE_2D, tex[i]);
            glTexStorage2D(GL_TEXTURE_2D, 1, GL_RGB10_A2, width(i), height(i));
            for (auto wrap : {GL_TEXTURE_WRAP_S, GL_TEXTURE_WRAP_T})
                glTexParameteri(GL_TEXTURE_2D, wrap, GL_CLAMP_TO_EDGE);
            glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR);
            glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR);
            glBindFramebuffer(GL_DRAW_FRAMEBUFFER, fbo[i]);
            glFramebufferTexture2D(GL_DRAW_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, tex[i], 0);
            if (glCheckFramebufferStatus(GL_DRAW_FRAMEBUFFER) != GL_FRAMEBUFFER_COMPLETE) {
                drop();
                return false;
            }
        }
        glBindTexture(GL_TEXTURE_2D, 0);
        return true;
    }
    int width(int i) const {
        return std::max(1, (int)std::ceil(size.x / (2 << i)));
    }
    int height(int i) const {
        return std::max(1, (int)std::ceil(size.y / (2 << i)));
    }
};

struct {
    HANDLE                                 handle = nullptr;
    SP<HOOK_CALLBACK_FN>                   render, pre, key, move;
    Program                                down, glass;
    GLuint                                 vao = 0;
    bool                                   ready = false, broken = false;
    std::unordered_map<MONITORID, Pyramid> monitors;
    Hyprlang::INT* const*                  popup = nullptr; // 输入法候选窗 0 不处理 1 浅色 2 深色
    SP<CTexture>                           note;            // 候选窗的形体数据
    std::array<double, 4>                  noted{};
    std::chrono::steady_clock::time_point  direct{};        // 最近一次有字母不经转换直接送达应用
} g;

GLuint compile(GLenum type, const std::string& src) {
    const GLuint s = glCreateShader(type);
    const char*  p = src.c_str();
    glShaderSource(s, 1, &p, nullptr);
    glCompileShader(s);
    GLint ok = 0;
    glGetShaderiv(s, GL_COMPILE_STATUS, &ok);
    if (!ok) {
        char log[2048] = {};
        glGetShaderInfoLog(s, sizeof(log) - 1, nullptr, log);
        HyprlandAPI::addNotification(g.handle, std::string("Regulus 玻璃着色器未通过编译\n") + log, CHyprColor{1, .4, .3, 1}, 9000);
        glDeleteShader(s);
        return 0;
    }
    return s;
}

bool link(Program& p, const std::string& vert, const std::string& frag) {
    const GLuint v = compile(GL_VERTEX_SHADER, vert), f = compile(GL_FRAGMENT_SHADER, frag);
    if (!v || !f)
        return false;
    p.id = glCreateProgram();
    glAttachShader(p.id, v);
    glAttachShader(p.id, f);
    glLinkProgram(p.id);
    glDeleteShader(v);
    glDeleteShader(f);
    GLint ok = 0;
    glGetProgramiv(p.id, GL_LINK_STATUS, &ok);
    return ok;
}

bool prepare() {
    if (g.ready || g.broken)
        return g.ready;
    g.ready  = link(g.down, DOWN_VERT, DOWN_FRAG) && link(g.glass, GLASS_VERT, GLASS_FRAG);
    g.broken = !g.ready;
    glGenVertexArrays(1, &g.vao);
    return g.ready;
}

class CGlass : public IPassElement {
  public:
    PHLMONITORREF   monitor;
    SP<CTexture>    data;
    CBox            surface; // 相对显示器的逻辑坐标
    CBox            bounds;
    float           alpha = 1;

    const char*     passName() override { return "RegulusGlass"; }
    bool            needsLiveBlur() override { return true; }
    bool            needsPrecomputeBlur() override { return false; }
    std::optional<CBox> boundingBox() override { return bounds; }

    void            draw(const CRegion& damage) override {
        auto&      rd  = g_pHyprOpenGL->m_renderData;
        const auto mon = monitor.lock();
        if (!mon || !rd.currentFB || !data || !data->m_texID || data->m_target != GL_TEXTURE_2D || !prepare())
            return;
        const float scale = mon->m_scale;
        CBox        px    = bounds.copy().scale(scale).round();
        CRegion     area  = damage.copy().intersect(px);
        if (area.empty())
            return;
        auto&      pyr  = g.monitors[mon->m_id];
        const auto size = mon->m_pixelSize;
        const auto back = rd.currentFB->getTexture();
        if (!back || !pyr.ensure(size)) {
            rd.currentFB->bind();
            return;
        }

        const auto TR = Math::wlTransformToHyprutils(Math::invertTransform(mon->m_transform));
        // 缓冲区坐标系下需要重采样的范围，四周留出模糊与折射的取样半径。
        CBox       ext = area.getExtents();
        ext.expand(110);
        ext.transform(TR, mon->m_transformedSize.x, mon->m_transformedSize.y);

        g_pHyprOpenGL->blend(false);
        g_pHyprOpenGL->setCapStatus(GL_STENCIL_TEST, false);
        glBindVertexArray(g.vao);
        g_pHyprOpenGL->useProgram(g.down.id);
        glUniform1i(g.down["source"], 0);
        glActiveTexture(GL_TEXTURE0);
        for (int i = 0; i < LEVELS; ++i) {
            const int w = pyr.width(i), h = pyr.height(i);
            if (i == 0) {
                back->bind();
                back->setTexParameter(GL_TEXTURE_MIN_FILTER, GL_LINEAR);
                back->setTexParameter(GL_TEXTURE_MAG_FILTER, GL_LINEAR);
            } else
                glBindTexture(GL_TEXTURE_2D, pyr.tex[i - 1]);
            glBindFramebuffer(GL_DRAW_FRAMEBUFFER, pyr.fbo[i]);
            g_pHyprOpenGL->setViewport(0, 0, w, h);
            const double f  = 1.0 / (2 << i);
            const int    x0 = std::max(0, (int)std::floor(ext.x * f) - 2), y0 = std::max(0, (int)std::floor(ext.y * f) - 2);
            const int    x1 = std::min(w, (int)std::ceil((ext.x + ext.width) * f) + 2), y1 = std::min(h, (int)std::ceil((ext.y + ext.height) * f) + 2);
            if (x1 <= x0 || y1 <= y0)
                break;
            g_pHyprOpenGL->scissor(CBox{(double)x0, (double)y0, (double)(x1 - x0), (double)(y1 - y0)}, false);
            const Vector2D src = i ? Vector2D(pyr.width(i - 1), pyr.height(i - 1)) : size;
            glUniform2f(g.down["texel"], 1.F / src.x, 1.F / src.y);
            glDrawArrays(GL_TRIANGLE_STRIP, 0, 4);
        }

        rd.currentFB->bind();
        g_pHyprOpenGL->blend(true);
        g_pHyprOpenGL->useProgram(g.glass.id);
        // 屏幕像素到裁剪空间。显示器旋转已经包含在 monitorProjection 中。
        CBox   unit{0, 0, 1, 1};
        Mat3x3 m = rd.projection.copy().multiply(rd.monitorProjection.projectBox(unit, HYPRUTILS_TRANSFORM_NORMAL, 0));
        glUniformMatrix3fv(g.glass["proj"], 1, GL_TRUE, m.getMatrix().data());
        glUniform2f(g.glass["origin"], surface.x, surface.y);
        glUniform2f(g.glass["screen"], size.x, size.y);
        glUniform1f(g.glass["scale"], scale);
        glUniform1f(g.glass["fade"], alpha);
        for (int i = 0; i < LEVELS; ++i) {
            glActiveTexture(GL_TEXTURE1 + i);
            glBindTexture(GL_TEXTURE_2D, pyr.tex[i]);
            static const char* NAMES[] = {"level1", "level2", "level3", "level4", "level5"};
            glUniform1i(g.glass[NAMES[i]], 1 + i);
        }
        glActiveTexture(GL_TEXTURE0);
        data->bind();
        // 尚未绘制过的纹理沿用需要多级贴图的默认过滤，取值会得到全黑
        data->setTexParameter(GL_TEXTURE_MIN_FILTER, GL_LINEAR);
        data->setTexParameter(GL_TEXTURE_MAG_FILTER, GL_LINEAR);
        glUniform1i(g.glass["strip"], 0);
        area.forEachRect([](const auto& r) {
            g_pHyprOpenGL->scissor(&r);
            glDrawArraysInstanced(GL_TRIANGLE_STRIP, 0, 4, SHAPES);
        });
        for (int i = 0; i < LEVELS; ++i) {
            glActiveTexture(GL_TEXTURE1 + i);
            glBindTexture(GL_TEXTURE_2D, 0);
        }
        glActiveTexture(GL_TEXTURE0);
        data->unbind();
        glBindVertexArray(0);
        g_pHyprOpenGL->scissor(nullptr);
    }
};

// 候选窗不属于外壳，形体由窗口尺寸与主题留白推出，编码与 shell/ui/beacon.frag 相同。
// 留白和圆角须与 look/fcitx/build 一致，材质对应 Theme.qml 中的 menu。
constexpr double LEFT = 14, RIGHT = 14, TOP = 6, BOTTOM = 17, RADIUS = 13;

SP<CTexture> describe(double w, double h, bool dark) {
    const std::array<double, 4> key{w, h, (double)dark, 1};
    if (g.note && g.noted == key)
        return g.note;
    std::vector<uint8_t> cells;
    const auto           put  = [&](std::initializer_list<double> v) { for (double x : v) cells.push_back(std::clamp(std::lround(x), 0L, 255L)); };
    const auto           wide = [](double v) { const long n = std::clamp(std::lround(v * 12), 0L, 65535L); return std::array<double, 2>{(double)(n / 256), (double)(n % 256)}; };
    const auto           x = wide(LEFT + 600), y = wide(TOP + 600), W = wide(w - LEFT - RIGHT), H = wide(h - TOP - BOTTOM);
    put({0x52, 0x47, 1});
    put({x[0], x[1], y[0], y[1], W[0], W[1], H[0], H[1], RADIUS * 2});
    if (dark)
        put({0x26, 0x28, 0x2d, .66 * 255, 255, 12 * 4, 150, 8 * 4, 8 * 4, .34 * 255, .30 * 255, 14 * 2, 255, 0, .72 * 255, .34 * 255, .42 * 255, 0, 0, 0, 0});
    else
        put({0xf4, 0xf4, 0xf5, .78 * 255, 255, 10 * 4, 120, 8 * 4, 8 * 4, .20 * 255, .18 * 255, 14 * 2, 255, 0, .74 * 255, .56 * 255, .25 * 255, 0, 0, 0, 0});
    // 每单元占两像素，着色器从第二行读取
    const int            count = cells.size() / 3, width = count * 2;
    std::vector<uint8_t> px(width * 4 * 4, 255);
    for (int row = 0; row < 4; ++row)
        for (int i = 0; i < width; ++i)
            std::copy_n(&cells[i / 2 * 3], 3, &px[(row * width + i) * 4]);
    g.note  = makeShared<CTexture>(DRM_FORMAT_ABGR8888, px.data(), width * 4, Vector2D(width, 4));
    g.noted = key;
    return g.note;
}

bool candidate(const SP<CWLSurfaceResource>& surface) {
    return surface && g_pInputManager &&
        std::ranges::any_of(g_pInputManager->m_relay.m_inputMethodPopups, [&](const auto& p) { return p && p->getSurface() == surface; });
}

// 文本框所在的最上层浮层，例如搜索栏。合成器把候选窗画在这一层之下，也先命中这一层，两处都要调换。
PHLLS overlay() {
    auto*      field = g_pInputManager ? g_pInputManager->m_relay.getFocusedTextInput() : nullptr;
    const auto wl    = field ? Desktop::View::CWLSurface::fromResource(field->focusedSurface()) : nullptr;
    const auto ls    = wl && wl->view() ? Desktop::View::CLayerSurface::fromView(wl->view()) : nullptr;
    return ls && ls->m_layer == OVERLAY ? ls : nullptr;
}

// 合成器只在候选窗超出屏幕时才翻到文字上方，会盖住固定的程序坞。这里按扣除菜单栏与程序坞后的范围判断，
// 并让上方的间距与下方一致。绘制前调整，命中与重绘范围随之改变。
void settle(const PHLMONITOR& m) {
    auto* field = g_pInputManager ? g_pInputManager->m_relay.getFocusedTextInput() : nullptr;
    if (!m || !field || !field->hasCursorRectangle())
        return;
    // 终端只报告光标底部的一个点，按一行文字的高度估算，否则翻到上方后会盖住正在输入的内容
    const auto   line = field->cursorBox();
    const double tall = line.h < 8 ? 24 : line.h, head = line.y + line.h - tall;
    for (const auto& p : g_pInputManager->m_relay.m_inputMethodPopups) {
        if (!p || !p->m_popup || !p->m_popup->m_mapped)
            continue;
        const auto   box  = p->globalBox();
        const auto   area = m->logicalBoxMinusReserved();
        const double above = head - box.h + BOTTOM - TOP, end = area.y + area.h;
        const bool   under = std::abs(p->m_lastBoxLocal.y - line.y - line.h) < .5;
        if (g_pCompositor->getMonitorFromVector(box.middle()) != m || std::abs(p->m_lastBoxLocal.y - above) < .5)
            continue;
        if (under && (box.y > end || box.y + box.h - BOTTOM + 4 <= end || box.y - tall - box.h < m->m_position.y))
            continue;
        p->damageEntire();
        p->m_lastBoxLocal.y = above;
        p->damageEntire();
    }
}

void raise(std::vector<UP<CRenderPass::SPassElementData>>& list) {
    const auto surface = [](const auto& el) {
        auto* e = el->element.get();
        return e && !std::strcmp(e->passName(), "CSurfacePassElement") ? &static_cast<CSurfacePassElement*>(e)->m_data : nullptr;
    };
    const auto ours  = [&](const auto& el) { const auto* s = surface(el); return s && !s->pLS && !s->pWindow && candidate(s->mainSurface ? s->surface : nullptr); };
    const auto first = std::ranges::find_if(list, ours);
    if (first == list.end())
        return;
    const auto last = std::find_if(list.rbegin(), std::make_reverse_iterator(first), [&](const auto& el) {
        const auto* s = surface(el);
        return s && s->pLS && s->pLS->m_layer == OVERLAY;
    });
    std::stable_partition(first, last.base(), [&](const auto& el) { return !ours(el); });
}

void point(SCallbackInfo& info) {
    if (info.cancelled || !g_pInputManager || !g_pSeatManager || !overlay())
        return;
    auto&      in  = *g_pInputManager;
    const auto p   = in.getMouseCoordsInternal();
    auto*      hit = in.m_relay.popupFromCoords(p);
    if (!hit || (!in.m_currentlyHeldButtons.empty() && g_pSeatManager->m_state.pointerFocus != hit->getSurface()))
        return;
    in.m_lastCursorPosFloored = p.floor();
    if (const auto m = g_pCompositor->getMonitorFromVector(p); m && g_pPointerManager->softwareLockedFor(m))
        g_pCompositor->scheduleFrameForMonitor(m, Aquamarine::IOutput::AQ_SCHEDULE_CURSOR_MOVE);
    const auto local = p - hit->globalBox().pos();
    g_pSeatManager->setPointerFocus(hit->getSurface(), local);
    g_pSeatManager->sendPointerMotion(Time::millis(Time::steadyNow()), local);
    info.cancelled = true;
}

// 终端只在自己收到按键事件时上报光标位置，拼音的起始键却先由输入法取走，候选窗会停在旧处。
// 起始键送往输入法之前，补发一次「超宽带开关已松开」，终端随即重新上报。
// 终端不认识这个键，任何键盘协议下都不产生输入。没有符号的键码会被 GTK 丢弃，不能使用。连续输入英文时不补发。
void locate(const IKeyboard::SKeyEvent& e, const SP<IKeyboard>& from) {
    constexpr uint32_t BLANK = 239; // KEY_UWB
    const bool         letter = (e.keycode >= 16 && e.keycode <= 25) || (e.keycode >= 30 && e.keycode <= 39) || (e.keycode >= 44 && e.keycode <= 50);
    if (!from || !g_pInputManager || e.state != WL_KEYBOARD_KEY_STATE_PRESSED)
        return;
    auto&      relay = g_pInputManager->m_relay;
    const auto ime   = relay.m_inputMethod.lock();
    if (!ime || !ime->hasGrab())
        return;
    const auto now = std::chrono::steady_clock::now();
    if (from->isVirtual() && from->getClient() == ime->grabClient()) { // 输入法原样放行的按键。修饰键可能切换了中英文
        g.direct = letter ? now : std::chrono::steady_clock::time_point{};
        return;
    }
    if (!letter || now - g.direct < std::chrono::seconds(3) || from->m_modifiersState.depressed)
        return;
    const auto window = Desktop::focusState()->window();
    if (!window || (window->m_class != "com.mitchellh.ghostty" && !window->m_class.starts_with("org.regulus.")))
        return;
    auto* field = relay.getFocusedTextInput();
    if (!field || !field->isV3() || !field->isEnabled())
        return;
    const auto& pre = ime->m_current.preeditString;
    if (pre.committed && !pre.string.empty() &&
        std::ranges::any_of(relay.m_inputMethodPopups, [](const auto& p) { return p && p->m_popup && p->m_popup->m_mapped; }))
        return; // 正在选词，位置已知
    g_pSeatManager->sendKeyboardKey(e.timeMs, BLANK, WL_KEYBOARD_KEY_STATE_RELEASED);
}

// 在所属表面之前插入玻璃，保持与其他图层的真实先后关系。
void inject() {
    auto& list = g_pHyprRenderer->m_renderPass.m_passElements;
    if (overlay())
        raise(list);
    const bool typing = g.popup && **g.popup;
    for (size_t i = 0; i < list.size(); ++i) {
        auto* base = list[i]->element.get();
        if (!base || std::strcmp(base->passName(), "CSurfacePassElement") != 0)
            continue;
        auto& s = static_cast<CSurfacePassElement*>(base)->m_data;
        if (!s.mainSurface || !s.texture)
            continue;
        const bool layer = !s.popup && s.pLS && std::string_view(s.pLS->m_namespace).starts_with(PREFIX);
        // XWayland 应用的候选窗是输入法自己的无框窗口，与原生候选窗使用同一套素材
        const bool x11 = s.pWindow && s.pWindow->isX11OverrideRedirect() && s.pWindow->m_class.starts_with("fcitx");
        if (!layer && (!typing || s.pLS || (!x11 && (s.pWindow || !candidate(s.surface)))))
            continue;
        const auto mon = s.pMonitor.lock();
        if (!mon)
            continue;
        auto el     = makeUnique<CGlass>();
        el->monitor = s.pMonitor;
        el->alpha   = s.alpha * s.fadeAlpha;
        el->surface = CBox{s.pos - mon->m_position, Vector2D{s.w, s.h}};
        el->bounds  = el->surface;
        if (layer) {
            el->data = s.texture;
            if (const auto wl = s.pLS->wlSurface(); wl && !wl->m_visibleRegion.empty())
                el->bounds = wl->m_visibleRegion.copy().getExtents().translate(el->surface.pos()).expand(48);
        } else {
            if (s.w < 60 || s.h < 40)
                continue;
            el->data = describe(s.w, s.h, **g.popup == 2);
            s.blur   = false; // 已由玻璃提供背景
        }
        el->bounds = el->bounds.intersection(CBox{{}, mon->m_size});
        if (el->bounds.empty())
            continue;
        list.insert(list.begin() + i, makeUnique<CRenderPass::SPassElementData>(CRegion{}, std::move(el)));
        ++i;
    }
}
} // namespace

APICALL EXPORT std::string PLUGIN_API_VERSION() { return HYPRLAND_API_VERSION; }

APICALL EXPORT PLUGIN_DESCRIPTION_INFO PLUGIN_INIT(HANDLE handle) {
    if (std::strcmp(__hyprland_api_get_hash(), __hyprland_api_get_client_hash()) != 0)
        throw std::runtime_error("Regulus: Hyprland ABI 不匹配");
    g.handle = handle;
    HyprlandAPI::addConfigValue(handle, "plugin:regulus-glass:popup", Hyprlang::INT{0});
    g.popup  = (Hyprlang::INT* const*)HyprlandAPI::getConfigValue(handle, "plugin:regulus-glass:popup")->getDataStaticPtr();
    g.render = HyprlandAPI::registerCallbackDynamic(handle, "render", [](void*, SCallbackInfo&, std::any data) {
        const auto* stage = std::any_cast<eRenderStage>(&data);
        if (stage && *stage == RENDER_LAST_MOMENT && !g.broken)
            inject();
    });
    if (!g.render)
        throw std::runtime_error("Regulus: 无法订阅渲染阶段");
    g.pre = HyprlandAPI::registerCallbackDynamic(handle, "preRender", [](void*, SCallbackInfo&, std::any data) {
        if (const auto* m = std::any_cast<PHLMONITOR>(&data); m && g.popup && **g.popup)
            settle(*m);
    });
    g.key = HyprlandAPI::registerCallbackDynamic(handle, "keyPress", [](void*, SCallbackInfo& info, std::any data) {
        if (info.cancelled)
            return;
        auto* map = std::any_cast<std::unordered_map<std::string, std::any>>(&data);
        if (map && map->contains("event") && map->contains("keyboard"))
            locate(std::any_cast<IKeyboard::SKeyEvent>(map->at("event")), std::any_cast<SP<IKeyboard>>(map->at("keyboard")));
    });
    g.move = HyprlandAPI::registerCallbackDynamic(handle, "mouseMove", [](void*, SCallbackInfo& info, std::any) { point(info); });
    return {"regulus-glass", "Regulus refractive glass backdrop", "Regulus", "1.0"};
}

APICALL EXPORT void PLUGIN_EXIT() {
    g.render.reset();
    g.pre.reset();
    g.key.reset();
    g.move.reset();
    g_pHyprRenderer->m_renderPass.removeAllOfType("RegulusGlass");
    g_pHyprRenderer->makeEGLCurrent();
    for (auto& [id, p] : g.monitors)
        p.drop();
    g.monitors.clear();
    if (g.vao)
        glDeleteVertexArrays(1, &g.vao);
    for (auto* p : {&g.down, &g.glass})
        if (p->id)
            glDeleteProgram(p->id);
    g_pHyprOpenGL->useProgram(0);
    std::destroy_at(&g);        // 模块常驻内存，再次装载前须复位
    std::construct_at(&g);
}
