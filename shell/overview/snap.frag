#version 440
// 窗口缩略图：连续曲率圆角、投影与细边一次画完。标题栏部分取窗口首行的底色。
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec4 box;     // 可见宽 高 外扩 每逻辑像素的物理像素
    vec4 form;    // 圆角 标题栏高 画面是否就绪 细边浓度
    vec4 drop;    // 投影浓度 尺寸 下移 未用
    vec4 rest;    // 画面未就绪时的底色
};
layout(binding = 1) uniform sampler2D source;
float field(vec2 p, vec2 extent) {
    vec2 a = abs(p);
    float r = clamp(form.x, 0.01, min(extent.x, extent.y));
    float room = clamp((min(extent.x, extent.y) / r - 1.0) / 0.528, 0.0, 1.0);
    float n = 2.0 + 1.08 * room;
    vec2 R = min(vec2(r * mix(1.28, 1.528, room)), extent);
    vec2 q = a - (extent - R);
    if (q.x > 0.0 && q.y > 0.0) {
        vec2 k = max(q / R, vec2(1e-4));
        float s = pow(pow(k.x, n) + pow(k.y, n), 1.0 / n);
        return (s - 1.0) / length(pow(s, 1.0 - n) * pow(k, vec2(n - 1.0)) / R);
    }
    vec2 e = a - extent;
    return max(e.x, e.y);
}
void main() {
    vec2 extent = box.xy * 0.5;
    vec2 p = qt_TexCoord0 * (box.xy + 2.0 * box.z) - box.z - extent;
    float d = field(p, extent);
    float cover = clamp(0.5 - d * box.w, 0.0, 1.0);
    vec2 body = vec2(box.x, box.y - form.y);
    vec2 uv = (p + extent - vec2(0.0, form.y)) / body;
    vec4 shot = texture(source, clamp(uv, vec2(0.0), vec2(1.0)));
    vec4 head = textureLod(source, vec2(0.012, 2.0 / body.y), 0.0);
    vec4 c = mix(rest, uv.y < 0.0 ? head / max(head.a, 0.01) : shot, form.z);
    float line = clamp(1.0 - abs(d * box.w + 0.75), 0.0, 1.0) * form.w;
    c = mix(c, vec4(0.0, 0.0, 0.0, 1.0), line) * cover;
    if (drop.x > 0.0 && cover < 1.0) {
        float sigma = max(drop.y * 0.5, 0.5);
        float ds = field(p - vec2(0.0, drop.z), extent);
        c += vec4(0.0, 0.0, 0.0, drop.x / (1.0 + exp(clamp(ds * 1.75 / sigma, -30.0, 30.0)))) * (1.0 - c.a);
    }
    fragColor = c * qt_Opacity;
}
