shader_type canvas_item;
render_mode unshaded;

uniform float clock = 0.0;
uniform float rain = 0.0;
uniform float snow = 0.0;
uniform float tile = 52.0;
uniform vec2 view = vec2(1600.0, 900.0);
uniform vec2 origin = vec2(0.0);

vec2 hash2(vec2 p) {
 vec3 q = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
 q += dot(q, q.yzx + 33.33);
 return fract((q.xx + q.yz) * q.zy);
}

void fragment() {
 float near_view = smoothstep(22.0, 64.0, tile);
 // 限制粒子尺度：拉远不碎成白雾，推近不糊成光斑
 float k = clamp(tile / 52.0, 0.62, 1.6);
 float a = 0.0;
 if (rain > 0.002) {
  // 三层斜雨：近层更长更疏，头亮尾淡
  for (int i = 0; i < 3; i++) {
   float n = float(i);
   float w = (17.0 + n * 12.0) * k;
   vec2 q = UV * view - origin * (1.0 + n * 0.08);
   q.x += q.y * 0.24 + n * 71.0;
   float lane = floor(q.x / w);
   vec2 r = hash2(vec2(lane, n * 17.0 + 3.0));
   float y = q.y / ((84.0 + n * 46.0) * k) - clock * (5.2 + r.x * 1.4) + r.y * 31.0;
   vec2 h = hash2(vec2(lane, floor(y) + n * 53.0));
   float f = fract(y);
   float off = abs(fract(q.x / w) - 0.2 - h.y * 0.6) * w;
   float body = smoothstep(0.10, 0.66, f) * (1.0 - smoothstep(0.66, 0.70, f));
   float gust = 0.8 + 0.2 * sin(clock * 0.6 + q.x * 0.002);
   a += (1.0 - smoothstep(0.35, 0.9 + n * 0.35, off)) * body * step(h.x, mix(0.34, 0.42, near_view)) * (0.19 + n * 0.04) * gust * rain;
  }
 }
 if (snow > 0.002) {
  // 四层飘雪：远处细密，近处疏淡，沿风向略拉长
  for (int i = 0; i < 4; i++) {
   float n = float(i) / 3.0;
   float s = mix(34.0, 170.0, n * n) * k;
   float v = mix(1.5, 0.75, n);
   vec2 q = (UV * view - origin * (1.0 + n * 0.12)) / s + n * 37.0;
   q += vec2(clock * v * 0.42 + sin(clock * 0.5 + n * 5.0) * 0.22, -clock * v);
   vec2 id = floor(q);
   vec2 h = hash2(id);
   vec2 c = 0.28 + 0.44 * h + 0.16 * sin(clock * (0.7 + h.yx) + h * 6.28);
   float size = max(1.1, mix(1.3, 4.2, n * n) * k * (0.6 + 0.6 * h.x));
   vec2 p = (q - id - c) * s;
   p.x += p.y * 0.42;
   float d = length(p * vec2(1.0, 0.72));
   a += (1.0 - smoothstep(size * 0.3, size, d)) * step(h.y, mix(0.44, 0.58, near_view)) * mix(0.58, 0.20, n) * snow;
  }
 }
 vec3 tint = mix(vec3(0.58, 0.69, 0.76), vec3(0.72, 0.79, 0.83), snow / max(rain + snow, 0.001));
 COLOR = vec4(tint, min(a, 0.52));
}
