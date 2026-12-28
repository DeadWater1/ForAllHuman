shader_type canvas_item;
render_mode unshaded;

// Each texel stores the terrain, current light and city coverage.
// UV is always north-up.
uniform sampler2D atlas : filter_nearest, repeat_disable;
const float N = 192.0;

float hash21(vec2 v) {
 vec3 p = fract(vec3(v.xyx) * vec3(0.1031, 0.1030, 0.0973));
 p += dot(p, p.yzx + 33.33);
 return fract((p.x + p.y) * p.z);
}

float noise2(vec2 v) {
 vec2 cell = floor(v);
 vec2 f = fract(v);
 f = f*f*(3.0-2.0*f);
 return mix(mix(hash21(cell), hash21(cell+vec2(1,0)), f.x),
            mix(hash21(cell+vec2(0,1)), hash21(cell+vec2(1,1)), f.x), f.y);
}

vec3 sample_cell(vec2 p) {
 return texture(atlas, p / N).rgb;
}

float kind(vec2 p) {
 return floor(255.0*sample_cell(p).r+0.5);
}

float match_tile(vec2 p, float k) {
 float t = kind(p);
 return float(t==k || (k==5.0 && t==6.0));
}

// A dark smoked surface. These patterns depend only on coordinates.
vec3 cover(vec2 p, float grain) {
 vec2 q = mat2(vec2(.86,.51),vec2(-.51,.86))*p;
 vec2 warp = vec2(noise2(q*.09),noise2(q*.085+31.7));
 q += warp*8.0;
 float cloud = noise2(q*.042)*.51 + noise2(q*.13)*.32 + noise2(q*.37)*.17;
 float falloff = 1.0 - smoothstep(40.0,143.0,length(p-96.0));
 float scratch = smoothstep(.8,.99,fract((p.x+p.y)/2.5));
 return mix(vec3(.016,.024,.029),vec3(.10,.148,.156),cloud*cloud+.16*falloff)
        + .017*(grain-.5) + .009*scratch;
}

// Show the illuminated slope, a darker opposite face and a broken contour.
vec3 terrain(vec2 p, float type, float grain) {
 float earth = noise2(p*.18)*.48 + noise2(p*.56)*.32 + noise2(p*1.7)*.2;
 vec3 col = mix(vec3(.275,.225,.164),vec3(.645,.581,.415),earth);
 if (type <= 2.0) {
  col *= type==2.0 ? vec3(.88,1.04,.83) : vec3(1.0);
  float above = kind(p-vec2(.65,.85));
  if (above==3.0 || above==4.0) col *= .58;
  col *= .89+.22*grain;
 } else if (type == 3.0) {
  // Dense, staggered crowns with dark gaps along the treeline.
  vec2 q = p*vec2(.94,.78);
  q.x += mod(floor(q.y),2.0)*.5;
  vec2 u = fract(q)-.5;
  float crown = 1.0-smoothstep(.05,.61,length(u+vec2(.08,.14)));
  float sun = 1.0-match_tile(p-vec2(.6,.8),3.0);
  float pine = .09 + .42*crown + .26*hash21(floor(q)) + .19*sun + .1*grain;
  col = mix(vec3(.019,.085,.068),vec3(.27,.53,.285),pine*pine*1.3);
 } else if (type == 4.0) {
  float nw = match_tile(p-vec2(.85,.9),4.0);
  float se = match_tile(p+vec2(.7,1.1),4.0);
  float face = noise2(p*vec2(.88,.48));
  float sun = clamp(.5+.4*(se-nw)+1.1*(face-noise2(p*vec2(.88,.48)-vec2(.38,.34))),0.,1.);
  float light = floor(sun*5.0)*.19 + .17*(grain-.5);
  col = mix(vec3(.17,.18,.195),vec3(.81,.77,.677),light);
 } else if (type <= 6.0) {
  float shallow = float(type==6.0);
  float bank = 1.0 - min(match_tile(p-vec2(.65,.6),5.), match_tile(p+vec2(.65,.6),5.));
  float glint = noise2(p*vec2(.48,3.1));
  col = mix(vec3(.045,.18,.235),vec3(.15,.46,.525),.22*earth+.44*shallow+.24*glint);
  col += vec3(.24,.28,.245)*bank*(.58+.42*glint);
 } else {
  // Pale stone, oxidised iron and coal with cold highlights.
  vec3 ore = type==7.0 ? vec3(.92,.88,.73) : (type==8.0 ? vec3(.99,.50,.207) : vec3(.26,.235,.32));
  float rim = 1.0-match_tile(p-vec2(.42,.5),type);
  col = ore*(.67+.48*grain)+rim*.18;
  if (match_tile(p+vec2(.4,.5),type)==0.0) col *= .59;
 }
 return col;
}

void fragment() {
 vec2 p = UV*N;
 float grain = hash21(floor(p*4.0));
 vec3 fog = cover(p,grain);
 vec3 cell = sample_cell(p);
 vec2 j = vec2(noise2(p*1.15),noise2(p*1.18+9.7))-.5;
 vec2 q = p+j*.65;
 // Keep thin veins registered to the cursor even on a scaled map.
 float t = kind(p);
 if (t < 7.0 && kind(q) < 7.0) t=kind(q);
 vec3 land = terrain(q,t,grain);
 vec3 a = sample_cell(p-vec2(.45,0));
 vec3 b = sample_cell(p+vec2(.45,0));
 vec3 c = sample_cell(p-vec2(0,.45));
 vec3 d = sample_cell(p+vec2(0,.45));
 float boundary = cell.b*(1.0-min(min(a.b,b.b),min(c.b,d.b)));
 land = mix(land,vec3(.91,.775,.425),boundary*.66);
 float strength = cell.g;
 if (strength < .75) {
  land = mix(vec3(dot(land,vec3(.3,.59,.11))),land,.78);
  strength += t>=7.0 ? .21 : (t==3.0 ? .07 : 0.0);
 }
 COLOR=vec4(mix(fog,land,strength),1.0);
}
