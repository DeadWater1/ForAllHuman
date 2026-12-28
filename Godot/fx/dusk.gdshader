shader_type canvas_item;
render_mode unshaded, blend_disabled;

uniform sampler2D screen_tex : hint_screen_texture, repeat_disable, filter_linear_mipmap;
uniform float clock_sec = 0.0;
uniform vec2 origin_px = vec2(800.0, 450.0);
uniform vec2 view_size = vec2(1600.0, 900.0);
uniform float tile_width = 52.0;
uniform float strength : hint_range(0.0, 1.0) = 1.0;
uniform float exposure : hint_range(0.5, 1.2) = 0.80;
uniform float bloom : hint_range(0.0, 2.0) = 0.85;
uniform float rain = 0.0;
uniform float snow = 0.0;
uniform sampler2D grove_tex : hint_default_black, repeat_disable, filter_linear;

const vec3 LUMA = vec3(0.299, 0.587, 0.114);

float hash(vec2 p) {
 vec3 q = fract(vec3(p.xyx) * 0.1031);
 q += dot(q, q.yzx + 33.33);
 return fract((q.x + q.y) * q.z);
}

float noise(vec2 p) {
 vec2 i = floor(p);
 vec2 f = p - i;
 f = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
 return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x),
  mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

// 火光识别：偏铜黄且足够亮，褐土和枯木不会入选
float fire(vec3 c) {
 return smoothstep(0.16, 0.42, c.r - c.b) * smoothstep(0.30, 0.66, c.r);
}

// 电光识别：越亮所需蓝差越小，灰烟与暖白不入选
float volt(vec3 c) {
 float need = mix(0.30, 0.0, smoothstep(0.70, 1.0, c.b));
 return smoothstep(need - 0.08, need, c.b - c.r) * smoothstep(0.42, 0.70, c.b);
}

vec3 glow(vec3 c) {
 return c * smoothstep(0.10, 0.40, c.r - c.b);
}

void fragment() {
 vec2 uv = SCREEN_UV;
 vec3 src = textureLod(screen_tex, uv, 0.0).rgb;

 // 近环兼作局部对比的低频底，远环只作灯火泛光，共 9 次采样
 vec2 n = vec2(tile_width * 0.10) / view_size;
 vec3 a = textureLod(screen_tex, uv + n * vec2(1.0, 0.4), 2.0).rgb;
 vec3 b = textureLod(screen_tex, uv + n * vec2(-0.4, 1.0), 2.0).rgb;
 vec3 c = textureLod(screen_tex, uv + n * vec2(-1.0, -0.4), 2.0).rgb;
 vec3 d = textureLod(screen_tex, uv + n * vec2(0.4, -1.0), 2.0).rgb;
 vec2 w = vec2(tile_width * 0.46) / view_size;
 vec3 e = textureLod(screen_tex, uv + w * vec2(0.8, 0.6), 4.0).rgb;
 vec3 f = textureLod(screen_tex, uv + w * vec2(-0.6, 0.8), 4.0).rgb;
 vec3 g = textureLod(screen_tex, uv + w * vec2(-0.8, -0.6), 4.0).rgb;
 vec3 h = textureLod(screen_tex, uv + w * vec2(0.6, -0.8), 4.0).rgb;
 vec3 soft = (a + b + c + d) * 0.25;
 vec3 halo = (glow(a) + glow(b) + glow(c) + glow(d)) * 0.10
  + (glow(e) + glow(f) + glow(g) + glow(h)) * 0.15;

 // 屏幕还原为格坐标，云影钉在大地上，不随镜头滑动
 vec2 s = (UV * view_size - origin_px) / max(tile_width, 1.0);
 vec2 cell = vec2(s.x + s.y / 0.59, s.y / 0.59 - s.x);
 vec2 drift = vec2(clock_sec * 0.034, clock_sec * -0.021);
 float cloud = noise(cell * 0.115 + drift) * 0.68
  + noise(cell * 0.27 + drift * 1.7 + 19.0) * 0.32;
 float shade = smoothstep(0.34, 0.66, cloud);
 float town = exp(-dot(cell, cell) / 150.0);

 float lum = dot(src, LUMA);
 float lit = fire(src);
 float near_fire = clamp(dot(halo, LUMA) * 2.2, 0.0, 1.0);

 // 大地：褪去健康的绿与蓝，只留煤灰和铁青
 float chroma = max(src.r, max(src.g, src.b)) - min(src.r, min(src.g, src.b));
 float drain = mix(0.56, 0.74, smoothstep(0.10, 0.34, chroma));
 vec3 cold = mix(src, vec3(lum), drain) * vec3(0.84, 0.97, 1.05);
 cold += (src - soft) * 0.46;
 cold = max(cold, vec3(0.0));

 float light = exposure * mix(0.64 + 0.12 * rain + 0.08 * snow, 1.04, shade);
 light = mix(light, exposure * 1.06, town * 0.48);
 light = mix(light, 1.0, near_fire * 0.55);
 cold *= light;

 // 煤渍斑驳：均值为一，只增质地不压暗
 float soot = noise(cell * 1.7 + 7.0) * 0.6 + noise(cell * 4.3) * 0.4;
 cold *= 1.0 + (soot - 0.5) * 0.24 * (1.0 - near_fire);

 // 锈铁旧砖从铁青里斑驳透出，城区更重；上沿接一线灰茶端光
 float rust = smoothstep(0.03, 0.15, src.r - src.b) * smoothstep(0.30, 0.62, soot);
 cold = mix(cold, dot(cold, LUMA) * vec3(1.26, 0.94, 0.72), rust * mix(0.16, 0.46, town));
 float rim = clamp(dot(src - d, LUMA), 0.0, 0.18);
 cold += rim * mix(vec3(0.20, 0.25, 0.27), vec3(0.62, 0.38, 0.19), clamp(near_fire + town * 0.35, 0.0, 1.0));

 // 暗部抬脚：深影留有冷青轮廓，单位脚底不会糊成黑块
 float cl = dot(cold, LUMA);
 cold += vec3(0.022, 0.031, 0.037) * (1.0 - smoothstep(0.0, 0.20, cl));

 // 火：保留饱和，压住黄白，偏向炉铜
 vec3 warm = mix(vec3(lum), src, 1.10) * vec3(1.05, 0.93, 0.76);
 warm += (src - soft) * 0.16;
 vec3 col = mix(cold, warm, lit);

 // 平坦处才积水挂霜；单位与檐口细节多，轮廓保持清楚
 float calm = (1.0 - smoothstep(0.05, 0.20, length(src - soft))) * (1.0 - lit);
 float patchy = noise(cell * 0.62 + 31.0) * 0.64 + noise(cell * 2.1 + 5.0) * 0.36;
 // 镜头分级：0 为远景，1 为近景；起伏用于在雨雪中找回树岩明暗
 float near_view = smoothstep(22.0, 64.0, tile_width);
 float relief = dot(src - soft, LUMA) * (1.0 - lit);
 if (rain > 0.002) {
  // 只有零散洼地留反光，其余地面微湿；远景收敛倒影
  float pool = smoothstep(0.57, 0.70, patchy) * calm;
  float gleam = mix(0.35, 0.80, near_view);
  float wave = sin(cell.x * 9.0 + clock_sec * 5.0) * sin(cell.y * 11.0 - clock_sec * 4.2) * gleam;
  vec2 up = vec2(wave * 0.035, wave * 0.05 - 0.42) * tile_width / view_size;
  vec3 mirror = textureLod(screen_tex, uv + up, 2.0).rgb;
  col *= 1.0 - rain * mix(0.03, 0.13, pool);
  col += rain * pool * gleam * (mirror * vec3(0.20, 0.25, 0.29) + vec3(0.010, 0.017, 0.022) * (1.0 + wave));
  col += rain * calm * gleam * mix(0.06, 0.20, pool) * glow(mirror);
  col *= 1.0 + clamp(relief * 2.4, -0.16, 0.12) * rain;
 }
 if (snow > 0.002) {
  // 远景只剩薄霜，近景积在洼地与上沿；雪色跟随底图明度，炉火周围融化
  float grain = patchy * 0.7 + soot * 0.3;
  float spread = mix(0.20, 0.09, near_view);
  float bed = smoothstep(0.57 - spread, 0.57 + spread, grain) * (0.15 + 0.85 * calm);
  // 真实林格定位：树冠向上伸出，兼取前方林格；暖色砖木不计入
  vec2 at = (cell + 96.0) / 192.0;
  float grove = max(textureLod(grove_tex, at + 0.4 / 192.0, 0.0).r, textureLod(grove_tex, at + 1.7 / 192.0, 0.0).r * 0.8);
  grove *= 1.0 - smoothstep(0.07, 0.18, src.r - src.b);
  // 林内少铺平霜，留出深色林隙，只在枝梢上沿挂薄雪
  float ledge = smoothstep(mix(0.02, 0.012, grove), mix(0.13, 0.085, grove), dot(src - d, LUMA));
  float cover = bed * mix(0.22, 0.46, near_view) * (1.0 - 0.72 * grove);
  cover += ledge * mix(mix(0.10, 0.26, near_view), mix(0.24, 0.30, near_view), grove);
  cover = min(cover, 0.58) * snow * (1.0 - lit) * (1.0 - near_fire * 0.85);
  float body = min(dot(col, LUMA), 0.5);
  vec3 rime = vec3(0.84, 0.97, 1.06) * (mix(0.13, 0.22, near_view) + body * 0.95);
  col = mix(col, rime, cover);
  col *= 1.0 + clamp(relief * mix(3.2, 4.4, grove), mix(-0.30, -0.36, grove), mix(0.10, 0.16, grove)) * snow;
 }

 // 煤尘中的光晕，以滤色叠加避免烧白
 vec3 spill = halo * vec3(1.0, 0.54, 0.22) * bloom;
 spill *= 0.86 + 0.14 * shade;
 col = 1.0 - (1.0 - clamp(col, 0.0, 1.0)) * (1.0 - clamp(spill * 0.72, 0.0, 0.72));

 // 只在云隙中泛起极薄的冷空气，不形成全屏雾
 col += vec3(0.013, 0.019, 0.023) * shade * (1.0 - town) * (1.0 - lit) * (1.0 - 0.7 * min(rain + snow, 1.0));

 // 灰茶煤烟贴着街区缓行，郊外换作冷雾，灯火处散开
 float reek = noise(vec2(cell.x * 0.16 - clock_sec * 0.10, cell.y * 0.42 + clock_sec * 0.03) + 43.0);
 reek = smoothstep(0.50, 0.86, reek) * (0.15 - 0.09 * rain - 0.10 * snow) * (1.0 - max(lit, near_fire));
 col = mix(col, mix(vec3(0.20, 0.235, 0.25), vec3(0.27, 0.235, 0.19), town), reek);

 // 偏心暗角，北方天色更沉；灯火处减弱
 vec2 v = (UV - vec2(0.5, 0.54)) * vec2(1.05, 1.14);
 float edge = smoothstep(0.16, 0.86, dot(v, v) * 2.1);
 col *= 1.0 - edge * mix(0.50 - 0.12 * rain, 0.18, max(lit, near_fire));

 // 电弧保留白热与色度，近环只补局部溢光
 col = mix(col, min(src * 1.06, vec3(1.0)), volt(src));
 col += soft * volt(soft) * 0.4;

 // 静态抖色，仅用于消除暗部色带
 col += (hash(floor(UV * view_size)) - 0.5) / 255.0;
 COLOR = vec4(mix(src, clamp(col, 0.0, 1.0), strength), 1.0);
}
