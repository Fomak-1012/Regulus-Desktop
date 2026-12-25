// 折射玻璃的着色器。长度单位除特别注明外均为逻辑像素。
#pragma once

inline constexpr char DOWN_VERT[] = R"(#version 320 es
precision highp float;
out vec2 uv;
void main() {
    vec2 p = vec2(gl_VertexID & 1, gl_VertexID >> 1);
    uv = p;
    gl_Position = vec4(p * 2.0 - 1.0, 0.0, 1.0);
}
)";

inline constexpr char DOWN_FRAG[] = R"(#version 320 es
precision highp float;
uniform highp sampler2D source;
uniform vec2 texel;
in vec2 uv;
out vec4 color;
void main() {
    vec3 c = texture(source, uv).rgb * 4.0;
    c += texture(source, uv + vec2(-texel.x, -texel.y)).rgb;
    c += texture(source, uv + vec2( texel.x, -texel.y)).rgb;
    c += texture(source, uv + vec2(-texel.x,  texel.y)).rgb;
    c += texture(source, uv + vec2( texel.x,  texel.y)).rgb;
    color = vec4(c / 8.0, 1.0);
}
)";

inline constexpr char GLASS_VERT[] = R"(#version 320 es
precision highp float;
precision highp int;
uniform highp sampler2D strip;
uniform mat3 proj;
uniform vec2 origin;
uniform float scale;
out vec2 pos;
flat out vec2 extent;    // 半宽、半高
flat out vec4 shape;     // 圆角、折射带宽、折射深度、背景层级
flat out vec4 tint;
flat out vec4 look;      // 饱和度、高光、投影、不透明度
flat out vec4 more;      // 投影尺寸、羽化、连续曲率、最低对比
flat out vec4 mood;      // 环境色、暗边、压暗、提亮
flat out float ceiling;   // 羽化形体的上缘截止，不越过菜单栏
flat out mat2 toBuffer;  // 逻辑位移换算到缓冲区纹理坐标

int row;
ivec3 cell(int i) {
    return ivec3(texelFetch(strip, ivec2(i * 2 + 1, row), 0).rgb * 255.0 + 0.5);
}
bool header(out int count) {
    ivec3 h = cell(0);
    count = h.b;
    return h.r == 0x52 && h.g == 0x47;
}
float wide(int hi, int lo) { return float(hi * 256 + lo) / 12.0; }

void main() {
    gl_Position = vec4(2.0, 2.0, 2.0, 1.0);
    int count = 0;
    row = 2;
    if (!header(count)) {
        row = textureSize(strip, 0).y - 3;
        if (!header(count))
            return;
    }
    if (gl_InstanceID >= count)
        return;
    int b = 1 + gl_InstanceID * 10;
    ivec3 c0 = cell(b), c1 = cell(b + 1), c2 = cell(b + 2), c3 = cell(b + 3);
    ivec3 c4 = cell(b + 4), c5 = cell(b + 5), c6 = cell(b + 6), c7 = cell(b + 7);
    ivec3 c8 = cell(b + 8);
    vec2 at = vec2(wide(c0.r, c0.g), wide(c0.b, c1.r)) - 600.0;
    vec2 size = vec2(wide(c1.g, c1.b), wide(c2.r, c2.g));
    look = vec4(float(c5.r) / 100.0, float(c6.r) / 255.0, float(c6.g) / 255.0, float(c4.g) / 255.0);
    if (min(size.x, size.y) < 1.0 || look.w <= 0.0)
        return;
    extent = size * 0.5;
    float blur = float(c4.b) * 0.25 * scale;
    shape = vec4(min(float(c2.b) * 0.5, min(extent.x, extent.y)), float(c5.g) * 0.25, float(c5.b) * 0.25,
                 clamp(log2(max(blur, 0.5) / 0.85) - 1.0, 0.0, 4.0));
    tint = vec4(vec3(c3), float(c4.r)) / 255.0;
    more = vec4(float(c6.b) * 0.5, float(c7.g), float(c7.r) / 255.0, float(c7.b) / 255.0);
    mood = vec4(vec3(c8) / 255.0, float(cell(b + 9).r) / 255.0);
    float cut = float(cell(b + 9).g);
    ceiling = cut > 0.0 ? cut - at.y - extent.y : -1e5;
    float margin = max(more.x * 1.9, more.y) + 3.0;
    pos = (vec2(gl_VertexID & 1, gl_VertexID >> 1) * 2.0 - 1.0) * (extent + margin);
    vec2 px = (origin + at + extent + pos) * scale;
    gl_Position = vec4((proj * vec3(px, 1.0)).xy, 0.0, 1.0);
    toBuffer = mat2(proj[0].xy, proj[1].xy) * (0.5 * scale);
}
)";

inline constexpr char GLASS_FRAG[] = R"(#version 320 es
precision highp float;
uniform highp sampler2D level1;
uniform highp sampler2D level2;
uniform highp sampler2D level3;
uniform highp sampler2D level4;
uniform highp sampler2D level5;
uniform vec2 screen;
uniform float scale;
uniform float fade;
in vec2 pos;
flat in vec2 extent;
flat in vec4 shape;
flat in vec4 tint;
flat in vec4 look;
flat in vec4 more;
flat in vec4 mood;
flat in float ceiling;
flat in mat2 toBuffer;
out vec4 color;

// 连续曲率圆角。短边不足以展开时自然过渡为胶囊与正圆。
float field(vec2 p, out vec2 normal) {
    vec2 a = abs(p);
    float r = max(shape.x, 0.01);
    float room = clamp((min(extent.x, extent.y) / r - 1.0) / 0.528, 0.0, 1.0);
    float n = mix(2.0, 2.0 + 1.08 * room, more.z);
    vec2 R = min(vec2(r * mix(1.0, mix(1.28, 1.528, room), more.z)), extent);
    vec2 q = a - (extent - R);
    float d;
    if (q.x > 0.0 && q.y > 0.0) {
        vec2 k = max(q / R, 1e-4);
        float s = pow(pow(k.x, n) + pow(k.y, n), 1.0 / n);
        vec2 g = pow(s, 1.0 - n) * pow(k, vec2(n - 1.0)) / R;
        float m = length(g);
        d = (s - 1.0) / m;
        normal = g / m;
    } else {
        vec2 e = a - extent;
        d = max(e.x, e.y);
        normal = e.x > e.y ? vec2(1.0, 0.0) : vec2(0.0, 1.0);
    }
    normal *= vec2(p.x < 0.0 ? -1.0 : 1.0, p.y < 0.0 ? -1.0 : 1.0);
    return d;
}

// 三次 B 样条重采样，低分辨率层级放大后不出现方格。
vec3 smoothly(highp sampler2D t, vec2 uv) {
    vec2 size = vec2(textureSize(t, 0));
    vec2 x = uv * size - 0.5;
    vec2 f = fract(x);
    x -= f;
    vec2 f2 = f * f, f3 = f2 * f;
    vec2 w0 = (1.0 - f) * (1.0 - f) * (1.0 - f) / 6.0;
    vec2 w1 = (4.0 - 6.0 * f2 + 3.0 * f3) / 6.0;
    vec2 w3 = f3 / 6.0;
    vec2 w2 = 1.0 - w0 - w1 - w3;
    vec2 g0 = w0 + w1, g1 = w2 + w3;
    vec2 h0 = (x - 0.5 + w1 / g0) / size, h1 = (x + 1.5 + w3 / g1) / size;
    return (texture(t, h0).rgb * g0.x + texture(t, vec2(h1.x, h0.y)).rgb * g1.x) * g0.y
         + (texture(t, vec2(h0.x, h1.y)).rgb * g0.x + texture(t, h1).rgb * g1.x) * g1.y;
}
vec3 level(int i, vec2 uv) {
    if (i <= 0) return smoothly(level1, uv);
    if (i == 1) return smoothly(level2, uv);
    if (i == 2) return smoothly(level3, uv);
    if (i == 3) return smoothly(level4, uv);
    return smoothly(level5, uv);
}
vec3 backdrop(vec2 uv, float lod) {
    float base = floor(lod);
    vec3 c = level(int(base), uv);
    float part = lod - base;
    return part < 0.02 ? c : mix(c, level(int(base) + 1, uv), part);
}
float luma(vec3 c) { return dot(c, vec3(0.2126, 0.7152, 0.0722)); }

void main() {
    vec2 n;
    float d = field(pos, n);
    vec2 uv = gl_FragCoord.xy / screen;
    float strength = look.w * fade;

    if (more.y > 0.0) {
        // 成组浮层外围的柔和背景，不带边缘。
        float mask = smoothstep(more.y, 0.0, d) * smoothstep(ceiling, ceiling + 22.0, pos.y);
        if (mask * strength <= 0.002) discard;
        vec3 c = backdrop(uv, shape.w);
        c = mix(c, tint.rgb, tint.a) * (1.0 - mood.z);
        color = vec4(c, 1.0) * mask * strength;
        return;
    }

    float cover = clamp(0.5 - d * scale, 0.0, 1.0);
    vec4 under = vec4(0.0);
    if (cover < 1.0 && look.z + mood.y > 0.0) {
        vec2 ignored;
        float sigma = max(more.x * 0.5, 0.5);
        float ds = field(pos - vec2(0.0, more.x * 0.32), ignored);
        float soft = look.z / (1.0 + exp(clamp(ds * 1.75 / sigma, -30.0, 30.0)));
        float touch = mood.y * (1.0 - smoothstep(0.35, 0.85, d));
        under = vec4(0.0, 0.0, 0.0, 1.0 - (1.0 - soft) * (1.0 - touch));
        if (d > 0.0 && under.a * strength < 0.002) discard;
    } else if (cover <= 0.0)
        discard;

    if (cover <= 0.0) {
        color = under * strength;
        return;
    }

    // 圆弧剖面的边缘：越靠近轮廓，取样越向内弯折。
    float inside = max(-d, 0.0);
    float m = 1.0 - clamp(inside / max(shape.y, 0.01), 0.0, 1.0);
    float bend = shape.z * (1.0 - sqrt(max(0.0, 1.0 - m * m)));
    vec2 shift = toBuffer * (n * bend);
    float lod = max(shape.w - m * 0.8, 0.0);
    vec3 c = backdrop(uv - shift, lod);
    if (m > 0.0 && shape.z > 0.0) {
        // 边缘的轻微色散。
        c.r = mix(c.r, backdrop(uv - shift * 1.10, lod).r, 0.7);
        c.b = mix(c.b, backdrop(uv - shift * 0.90, lod).b, 0.7);
    }
    c = clamp(mix(vec3(luma(c)), c, look.x), 0.0, 1.0) * (1.0 - mood.z);
    vec3 base = tint.rgb;
    if (mood.x > 0.0) {
        // 底色吸收大范围环境色，白色内容上方仍与周围保持同一色温。
        vec2 far = toBuffer * vec2(96.0, 0.0), down = toBuffer * vec2(0.0, 96.0);
        vec3 a = (smoothly(level5, uv) * 2.0 + smoothly(level5, uv + far) + smoothly(level5, uv - far)
                + smoothly(level5, uv + down) + smoothly(level5, uv - down)) / 6.0;
        base = max(base + (a - luma(a)) * mood.x, 0.0);
    }
    c = mix(c, base, tint.a);
    if (more.w > 0.0) {
        // 背景与玻璃基调相反时补足底色，正文始终可读。
        float now = luma(c), goal = luma(base);
        float miss = goal > 0.5 ? more.w - now : now - (1.0 - more.w);
        c = mix(c, base, clamp(miss / max(abs(goal - now), 0.02), 0.0, 1.0));
    }
    // 光从左上方来。迎光与背光的两侧最亮，其余方向收暗。
    float facing = abs(dot(n, normalize(vec2(-0.62, -0.78))));
    float line = 1.0 - smoothstep(0.15, 0.95, abs(inside - 0.4));
    c += look.y * line * mix(0.24, 1.0, facing) * (1.05 - 0.55 * luma(c));
    c += look.y * exp(-inside / 5.0) * 0.04 * facing + mood.w * 0.35;
    c += (fract(52.9829189 * fract(dot(gl_FragCoord.xy, vec2(0.06711056, 0.00583715)))) - 0.5) / 255.0;
    c = clamp(c, 0.0, 1.0);
    color = (vec4(c, 1.0) * cover + under * (1.0 - cover)) * strength;
}
)";
