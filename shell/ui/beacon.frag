#version 440
// 把一块玻璃的几何与材质写成 10 个定长单元，每单元宽 2 个物理像素。
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec4 rect;    // x y 宽 高
    vec4 tone;    // 底色 rgb 与浓度
    vec4 form;    // 圆角 连续曲率 不透明度 羽化
    vec4 light;   // 模糊 饱和度 高光 最低对比
    vec4 edge;    // 折射带宽 折射深度 投影浓度 投影尺寸
    vec4 mood;    // 环境色 暗边 压暗 提亮
    vec4 rest;    // 上缘截止
};
vec2 wide(float v) {
    float n = clamp(floor(v * 12.0 + 0.5), 0.0, 65535.0);
    float hi = floor(n / 256.0);
    return vec2(hi, n - hi * 256.0) / 255.0;
}
float byte8(float v) { return clamp(floor(v + 0.5), 0.0, 255.0) / 255.0; }
void main() {
    int i = int(clamp(floor(qt_TexCoord0.x * 10.0), 0.0, 9.0));
    vec2 x = wide(rect.x + 600.0), y = wide(rect.y + 600.0), w = wide(rect.z), h = wide(rect.w);
    vec3 c;
    if (i == 0) c = vec3(x, y.x);
    else if (i == 1) c = vec3(y.y, w);
    else if (i == 2) c = vec3(h, byte8(form.x * 2.0));
    else if (i == 3) c = vec3(byte8(tone.r * 255.0), byte8(tone.g * 255.0), byte8(tone.b * 255.0));
    else if (i == 4) c = vec3(byte8(tone.a * 255.0), byte8(form.z * 255.0), byte8(light.x * 4.0));
    else if (i == 5) c = vec3(byte8(light.y * 100.0), byte8(edge.x * 4.0), byte8(edge.y * 4.0));
    else if (i == 6) c = vec3(byte8(light.z * 255.0), byte8(edge.z * 255.0), byte8(edge.w * 2.0));
    else if (i == 7) c = vec3(byte8(form.y * 255.0), byte8(form.w), byte8(light.w * 255.0));
    else if (i == 8) c = vec3(byte8(mood.x * 255.0), byte8(mood.y * 255.0), byte8(mood.z * 255.0));
    else c = vec3(byte8(mood.w * 255.0), byte8(rest.x), 0.0);
    fragColor = vec4(c, 1.0);
}
