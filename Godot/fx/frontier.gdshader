shader_type canvas_item;
render_mode unshaded, blend_disabled;

uniform sampler2D map_tex : filter_linear, repeat_disable;
uniform sampler2D tint_tex : filter_linear, repeat_disable;
uniform sampler2D rock_tex : filter_linear_mipmap, repeat_enable;
uniform sampler2D soil_tex : filter_linear_mipmap, repeat_enable;
uniform vec2 center = vec2(96.0);
uniform vec2 half_view = vec2(800.0, 450.0);
uniform float zoom = 52.0;
uniform vec2 seed = vec2(0.0);
uniform vec3 climate = vec3(1.0);

const mat2 ROT = mat2(vec2(0.891, 0.454), vec2(-0.454, 0.891));
varying vec2 px;

void vertex() { px = VERTEX; }

vec2 inv(vec2 v) { return vec2(v.y / 0.59 + v.x, v.y / 0.59 - v.x); }

vec4 rock(vec2 w) {
 return textureLod(rock_tex, ROT * w / 16.0 + seed, max(0.0, log2(110.0 / zoom)));
}

void fragment() {
 vec2 s = (px - half_view) / zoom;
 vec2 w = center + inv(s);
 vec2 p = vec2((w.x - w.y) * 0.5, (w.x + w.y) * 0.295);
 float broad = texture(soil_tex, w / 61.0 + seed).r - 0.5;
 float med = texture(soil_tex, ROT * w / 31.0 + seed.yx).g - 0.5;
 float damp = texture(soil_tex, w / 11.3 + seed.yx).g - 0.5;
 float grain = texture(soil_tex, ROT * w / 7.1 + seed).b - 0.5;
 float mark_a = texture(soil_tex, p / 7.3 + seed).a - 0.5;
 float mark_b = texture(soil_tex, p / 5.1 + seed.yx).a - 0.5;
 float detail = damp * 0.7 + grain * 0.45;
 vec2 bent = w + vec2(0.95 * med + 0.5 * detail, 0.4 * detail - 0.85 * med);
 vec4 field = textureLod(map_tex, bent / 192.0, 0.0);
 vec4 tint = textureLod(tint_tex, bent / 192.0, 0.0);
 float raw = textureLod(map_tex, w / 192.0, 0.0).r;
 float forest = smoothstep(-0.9, 0.55, field.g);
 float lake = smoothstep(-0.25, 0.35, field.b);

 vec3 c = mix(vec3(0.318, 0.312, 0.215) * climate, vec3(0.225, 0.262, 0.160), tint.a);
 c = mix(c, vec3(0.141, 0.165, 0.086), forest);
 c = mix(c, vec3(0.302, 0.267, 0.208), smoothstep(-1.0, 0.1, field.r));
 float dirt = clamp(3.0 * (0.45 * broad + 0.62 * med + 0.45 * detail - 0.10), 0.0, 1.0);
 // 枯死斑块、压实湿泥与宽缓泥岸; 林地沿用原色与原对比
 float sere = smoothstep(0.0, 0.24, med - broad * 0.55 + damp * 0.18);
 c = mix(c, vec3(0.345, 0.300, 0.205) * climate, sere * 0.42 * (1.0 - forest));
 vec3 loam = mix(vec3(0.250, 0.205, 0.155), vec3(0.361, 0.267, 0.173), forest);
 c = mix(c, loam, dirt * 0.8 * (1.0 - forest * 0.6));
 c = mix(c, vec3(0.158, 0.146, 0.120), smoothstep(-2.6, -0.1, field.b + med * 1.6) * 0.8);
 c = mix(c, mix(vec3(0.085, 0.105, 0.105), vec3(0.190, 0.185, 0.150), field.a), lake);
 c *= 1.0 + mix(broad * 0.60 + med * 0.34 + detail * 0.15, broad * 0.42 + med * 0.28 + detail * 0.36, forest);

 // 草叶碎石成片出现, 留出安静的空地
 float patch_a = smoothstep(-0.04, 0.2, med + broad * 0.5 + tint.a * 0.18);
 float patch_b = smoothstep(0.0, 0.25, damp - broad * 0.6 + tint.a * 0.12);
 c *= 1.0 + (mark_a * patch_a + mark_b * patch_b * 0.8) * (1.0 - lake) * (1.0 - forest * 0.6) * mix(0.24, 0.95, forest);

 // 矿床染色: 石灰白 / 铁锈橙 / 煤蓝黑
 float vein = smoothstep(-0.15, 0.22, detail + 0.10);
 c = mix(c, vec3(0.50, 0.51, 0.47) * (0.8 + detail), tint.r * (0.30 + 0.45 * vein));
 c = mix(c, vec3(0.50, 0.225, 0.085) * (0.8 + detail), tint.g * (0.35 + 0.5 * vein));
 c = mix(c, vec3(0.055, 0.065, 0.085) * (1.0 + detail), tint.b * (0.55 + 0.4 * vein));

 // 林缘投影
 float grove = textureLod(map_tex, (bent - inv(vec2(0.5, 0.18))) / 192.0, 0.0).g;
 c *= mix(vec3(1.0), vec3(0.48, 0.55, 0.68), smoothstep(-0.6, 0.6, grove) * 0.75);

 // 岩壁由离线图集绘制。山脚只做岩屑过渡与右下方的软阴影。
 if (raw > -4.5) {
  vec2 sun = inv(vec2(0.87,0.32));
  float shadow = 0.0;
  for (int i = 1; i <= 6; i++) {
   float dist = float(i) * 0.36;
   float ridge = textureLod(map_tex,(bent - sun*dist)/192.0,0.0).r;
   shadow = max(shadow, smoothstep(-0.4,0.55+dist*0.42,ridge) * (1.0 - dist*0.34));
  }
  vec4 strata = rock(w);
  float chips = strata.b * 0.25 + strata.a*0.14 + grain*0.33;
  float apron = smoothstep(-1.3,0.15,field.r + chips - 0.2);
  vec3 shale = vec3(0.134,0.143,0.151) * (0.57+chips*1.65+detail*0.48);
  c = mix(c,shale,apron*(1.0-lake));
  c *= mix(vec3(1.0),vec3(0.42,0.50,0.61),shadow);
 }
 vec2 edge = min(w, 192.0 - w);
 c = mix(vec3(0.020, 0.026, 0.026), c, smoothstep(-0.2, 2.5, min(edge.x, edge.y) + med));
 COLOR = vec4(max(c, vec3(0.0)), 1.0);
}
