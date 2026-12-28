shader_type canvas_item;
// 随机地图针叶林积雪: 顶点透明度 0.98 标记松树, 其余道具原样输出

uniform float snow = 0.0;

const vec3 LUMA = vec3(0.299, 0.587, 0.114);
varying vec2 local;
varying float phase;
varying flat float pine;

void vertex() {
 // 每四个顶点一张贴片, 次序为左上、右上、右下、左下
 int k = VERTEX_ID % 4;
 local = vec2((k == 1 || k == 2) ? 1.0 : 0.0, (k > 1) ? 1.0 : 0.0);
 phase = COLOR.g * ((k > 1) ? 1.4286 : 1.0) * 40.0;
 pine = step(0.97, COLOR.a) * step(COLOR.a, 0.99);
}

void fragment() {
 if (snow > 0.002) {
  vec4 c = COLOR;
  vec2 fw = max(fwidth(local), vec2(0.000001));
  // 轮廓取样不小于一个屏幕像素, 远景仍可辨
  vec2 o = max(TEXTURE_PIXEL_SIZE * 2.5, fwidth(UV));
  float left = clamp(c.a - texture(TEXTURE, UV - o).a, 0.0, 1.0);
  float right = clamp(c.a - texture(TEXTURE, UV + vec2(o.x, -o.y)).a, 0.0, 1.0);
  float h = local.y;
  float side = local.x - 0.5;
  // 下垂枝层: 上沿承雪, 下沿留暗
  float g = h - abs(side) * fw.y / fw.x * 0.5;
  float f = fract(g * (7.4 - 1.4 * g) + 0.2 * sin(local.x * 21.0 + phase) + 0.1 * sin(local.x * 53.0 - phase * 1.7));
  float shelf = smoothstep(0.0, 0.12, f) * (1.0 - smoothstep(0.24, 0.64, f));
  float under = smoothstep(0.50, 0.85, f) * (1.0 - smoothstep(0.93, 1.0, f));
  float sun = mix(1.0, 0.5, smoothstep(-0.10, 0.14, side));
  float gate = smoothstep(0.05, 0.26, dot(c.rgb, LUMA));
  float cover = max(shelf * (0.34 + 0.66 * gate) * 0.74 * sun, left * (0.26 + 0.42 * shelf));
  cover *= 1.0 - 0.6 * h * h;
  vec3 body = c.rgb * (mix(1.12, 0.84, h) - 0.30 * under);
  body = mix(body, vec3(0.20, 0.29, 0.36), right * 0.42 * (1.0 - 0.5 * h));
  vec3 rime = mix(vec3(0.34, 0.43, 0.51), vec3(0.60, 0.68, 0.73), sun * (0.4 + 0.6 * gate));
  c.rgb = mix(c.rgb, mix(body, rime, cover), snow * pine);
  COLOR = c;
 }
}
