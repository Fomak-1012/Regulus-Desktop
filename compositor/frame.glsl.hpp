#pragma once
// 窗口框架的着色器。坐标一律是显示器物理像素，原点在左上角，与缩放、旋转无关。

// 标题栏上的按钮与标题。实例 0 为按钮组，实例 1 为标题贴图。
constexpr const char* INK_VERT = R"(#version 320 es
precision highp float;
uniform mat3 proj;
uniform vec4 lights, title;
out vec2 at;
flat out int part;
void main() {
    vec4 r = gl_InstanceID == 0 ? lights : title;
    at = r.xy + r.zw * vec2(gl_VertexID & 1, gl_VertexID >> 1);
    part = gl_InstanceID;
    gl_Position = vec4((proj * vec3(at, 1.)).xy, 0., 1.);
})";

constexpr const char* INK_FRAG = R"(#version 320 es
precision highp float;
in vec2 at;
flat in int part;
uniform sampler2D text;
uniform vec4 title;
uniform float titleAlpha, fade;
uniform vec2 first;                  // 首个按钮圆心
uniform float pitch, radius, unit;   // 间距、半径、每逻辑像素的物理像素数
uniform vec3 tone[3], alarm;         // 按操作排列；alarm 为指针落在关闭上时的颜色
uniform vec4 idle;                   // 失焦时的中性色，预乘
uniform float live;                  // 0 中性，1 彩色
uniform int pressed, aim, mark;      // mark：0 无字形，1 缩放为方框，2 缩放为全屏字形
out vec4 color;

float cover(float d) { return clamp(.5 - d, 0., 1.); }
float bar(vec2 p, vec2 h, float r) { return cover(length(p - h * clamp(dot(p, h) / dot(h, h), -1., 1.)) - r); }

float glyph(int i, vec2 p) {
    if (i == 0) return max(bar(p, vec2(2.62) * unit, .95 * unit), bar(p, vec2(-2.62, 2.62) * unit, .95 * unit));
    float flat_ = bar(p, vec2(2.95 * unit, 0.), unit);
    if (i == 1) return flat_;
    if (mark == 1) {
        vec2 b = abs(p) - 1.75 * unit;
        return cover(abs(length(max(b, 0.)) + min(max(b.x, b.y), 0.) - .95 * unit) - .62 * unit);
    }
    vec2 q = abs(p) - 2. * unit;
    float box = length(max(q, 0.)) + min(max(q.x, q.y), 0.) - unit;
    return min(cover(box), cover(.78 * unit - abs(p.x + p.y) * .7071));
}

void main() {
    if (part == 1) {
        color = texelFetch(text, ivec2(at - title.xy), 0) * titleAlpha * fade;
        return;
    }
    int i = clamp(int(round((at.x - first.x) / pitch)), 0, 2);
    vec2 p = at - first - vec2(pitch * float(i), 0.);
    i = i == 2 ? 0 : i + 1;
    float d = length(p), disc = cover(d - radius);
    if (disc <= 0.) discard;
    vec3 c = i == 0 && aim == 0 ? alarm : tone[i];
    // 与 GTK 和 QML 共用 0.6 逻辑像素、14% 黑的内描边。
    c *= 1. - .14 * cover(radius - .6 * unit - d);
    if (mark > 0) c *= 1. - .52 * glyph(i, p);
    vec4 o = mix(idle, vec4(c, 1.), live);
    if (i == pressed) o.rgb *= .78;
    color = o * disc * fade;
})";

// 外轮廓。前四个实例是圆角方块，后四个是边缘细条，中间大片区域不产生像素。
constexpr const char* EDGE_VERT = R"(#version 320 es
precision highp float;
uniform mat3 proj;
uniform vec4 frame;
uniform float reach, pad;
out vec2 at;
flat out int corner;
void main() {
    vec2 s = frame.zw, a, b;
    int i = gl_InstanceID;
    if (i < 4) {
        vec2 c = vec2(i & 1, i >> 1);
        a = mix(vec2(-pad), s - reach, c);
        b = mix(vec2(reach), s + pad, c);
    } else if (i < 6) {
        float y = i == 4 ? 0. : s.y;
        a = vec2(reach, y - pad);
        b = vec2(s.x - reach, y + pad);
    } else {
        float x = i == 6 ? 0. : s.x;
        a = vec2(x - pad, reach);
        b = vec2(x + pad, s.y - reach);
    }
    vec2 v = mix(a, b, vec2(gl_VertexID & 1, gl_VertexID >> 1));
    at = v - s * .5;
    corner = i;
    gl_Position = vec4((proj * vec3(frame.xy + v, 1.)).xy, 0., 1.);
})";

constexpr const char* EDGE_FRAG = R"(#version 320 es
precision highp float;
in vec2 at;
flat in int corner;
uniform vec4 frame;
uniform float radius, power, fade;
uniform int stage;          // 0 保留轮廓内的窗口，1 补回轮廓外的背景，2 细边
uniform sampler2D saved;
uniform ivec2 shift[4];
uniform vec4 outer, inner;  // 预乘
out vec4 color;

// 到连续圆角矩形边界的距离，内负外正，圆角形状与合成器的 rounding_power 相同
float edge(vec2 p) {
    vec2 h = frame.zw * .5, q = abs(p) - h + radius;
    if (min(q.x, q.y) <= 0. || radius <= 0.) return max(abs(p.x) - h.x, abs(p.y) - h.y);
    float m = max(q.x, q.y);
    vec2 n = q / m;
    float l = pow(pow(n.x, power) + pow(n.y, power), 1. / power);
    return (m * l - radius) / length(pow(n / l, vec2(power - 1.)));
}

void main() {
    float d = edge(at);
    if (stage == 2) {
        float o = clamp(1. - abs(d - .5), 0., 1.), i = clamp(1. - abs(d + .5), 0., 1.);
        color = (outer * o + inner * i) * fade;
        return;
    }
    float inside = clamp(.5 - d, 0., 1.);
    color = stage == 0 ? vec4(inside) : texelFetch(saved, ivec2(gl_FragCoord.xy) + shift[corner], 0) * (1. - inside);
})";

// 取色。每个窗口占一行，依次读取内容最上方三行、每行 32 点。
constexpr const char* PICK_VERT = R"(#version 320 es
void main() {
    gl_Position = vec4(vec2(gl_VertexID & 1, gl_VertexID >> 1) * 2. - 1., 0., 1.);
})";

constexpr const char* PICK_FRAG = R"(#version 320 es
precision highp float;
uniform highp sampler2D client;
uniform vec4 area;
out vec4 color;
void main() {
    int n = int(gl_FragCoord.x);
    float y = float(1 + (n / 32) * (n / 32 + 3) / 2);
    vec2 p = vec2((float(n % 32) + .5) / 32. * area.z, min(y, area.w - 1.));
    color = texelFetch(client, ivec2(area.xy + p), 0);
})";

// 最小化与还原的形变。窗口画面切成横条，两条侧边各沿一条 S 形曲线收向程序坞，下缘先到，上缘随后滑入。
// 位置在片元中逐点反算，横条之间没有接缝；贴图含四周的阴影，因此 u、v 允许略微超出 0–1。
constexpr const char* FLIGHT_BEND = R"(
uniform vec4 box, span;      // 窗口外框；top、bottom、曲线起点、曲线终点
uniform vec3 aim;            // 终点中心、终点半宽、收拢程度
uniform vec2 pad;            // 贴图在四周多取的比例
vec2 sides(float y) {
    float t = clamp((y - span.z) / (span.w - span.z), 0., 1.);
    t = t * t * t * (t * (t * 6. - 15.) + 10.) * aim.z;
    return mix(vec2(box.x, box.x + box.z), vec2(aim.x - aim.y, aim.x + aim.y), t);
}
)";

constexpr const char* FLIGHT_VERT = R"(
uniform mat3 proj;
uniform float rows;
out vec2 at;
void main() {
    float v = mix(-pad.y, 1. + pad.y, (float(gl_InstanceID) + float(gl_VertexID >> 1)) / rows);
    float y = mix(span.x, span.y, v);
    vec2 e = sides(y);
    float m = (e.y - e.x) * pad.x + 2.;
    at = vec2((gl_VertexID & 1) == 0 ? e.x - m : e.y + m, y);
    gl_Position = vec4((proj * vec3(at, 1.)).xy, 0., 1.);
}
)";

constexpr const char* FLIGHT_FRAG = R"(
in vec2 at;
uniform sampler2D shot;
uniform vec2 from, across, along;   // 窗口在贴图中的左上角与两条边
uniform float fade;
out vec4 color;
void main() {
    vec2 e = sides(at.y), p = vec2((at.x - e.x) / (e.y - e.x), (at.y - span.x) / (span.y - span.x));
    vec2 uv = from + p.x * across + p.y * along;
    vec4 c = texture(shot, uv);
    if (any(greaterThan(abs(p - .5), .5 + pad)) || any(greaterThan(abs(uv - .5), vec2(.5)))) discard;
    color = c * fade;
}
)";

// 外观切换时盖在最上层、逐渐淡出的旧画面。与帧缓冲同尺寸同朝向，逐像素对应。
constexpr const char* VEIL_FRAG = R"(#version 320 es
precision highp float;
uniform highp sampler2D old;
uniform float fade;
out vec4 color;
void main() { color = vec4(texelFetch(old, ivec2(gl_FragCoord.xy), 0).rgb, 1.) * fade; }
)";
