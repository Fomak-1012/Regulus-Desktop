#version 440
// 连续曲率圆角矩形。用于玻璃回退、图标底板、选区、按钮等所有实色形体。
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec4 box;     // 可见宽 高 外扩 每逻辑像素的物理像素
    vec4 form;    // 圆角 连续曲率 描边宽 高光强度
    vec4 from;    // 顶部颜色
    vec4 to;      // 底部颜色
    vec4 line;    // 描边颜色
    vec4 drop;    // 投影浓度 尺寸 下移 未用
};
float field(vec2 p, vec2 extent, out vec2 normal) {
    vec2 a = abs(p);
    float r = clamp(form.x, 0.01, min(extent.x, extent.y));
    float room = clamp((min(extent.x, extent.y) / r - 1.0) / 0.528, 0.0, 1.0);
    float n = mix(2.0, 2.0 + 1.08 * room, form.y);
    vec2 R = min(vec2(r * mix(1.0, mix(1.28, 1.528, room), form.y)), extent);
    vec2 q = a - (extent - R);
    float d;
    if (q.x > 0.0 && q.y > 0.0) {
        vec2 k = max(q / R, vec2(1e-4));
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
void main() {
    vec2 extent = box.xy * 0.5;
    vec2 p = qt_TexCoord0 * (box.xy + 2.0 * box.z) - box.z - extent;
    vec2 n;
    float d = field(p, extent, n);
    float cover = clamp(0.5 - d * box.w, 0.0, 1.0);
    vec4 fill = mix(from, to, clamp(p.y / box.y + 0.5, 0.0, 1.0));
    if (form.z > 0.0) {
        float ring = clamp(0.5 + (d + form.z) * box.w, 0.0, 1.0);
        fill = line * ring + fill * (1.0 - line.a * ring);
    }
    if (form.w > 0.0) {
        float facing = abs(dot(n, normalize(vec2(-0.62, -0.78))));
        float rim = 1.0 - smoothstep(0.25, 1.35, abs(-d - 0.55));
        float a = form.w * rim * mix(0.16, 0.92, facing * facing);
        fill = vec4(a) + fill * (1.0 - a);
    }
    vec4 c = fill * cover;
    if (drop.x > 0.0 && cover < 1.0) {
        vec2 ignored;
        float sigma = max(drop.y * 0.5, 0.5);
        float ds = field(p - vec2(0.0, drop.z), extent, ignored);
        float s = drop.x / (1.0 + exp(clamp(ds * 1.75 / sigma, -30.0, 30.0)));
        c += vec4(0.0, 0.0, 0.0, s) * (1.0 - c.a);
    }
    fragColor = c * qt_Opacity;
}
