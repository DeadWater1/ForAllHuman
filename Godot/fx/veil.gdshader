shader_type canvas_item;
render_mode unshaded;
uniform sampler2D field:filter_linear_mipmap,repeat_disable;
uniform vec2 view=vec2(1280.0,720.0);
uniform vec2 origin;
uniform float tile=52.0;
uniform float clock;
uniform float edge;
// field：RG 当前已知与视野，BA 溶解前旧景；land：城市范围。
// due：各格散尽时刻；melt：单格溶解时长，0 为无溶解。
uniform sampler2D land:filter_nearest,repeat_disable;
uniform sampler2D due:filter_nearest,repeat_disable;
uniform float melt;
// probe：预览窗口左上角、边长、可接通为正；gain：窗口内逐格供地。
uniform vec4 probe;
uniform sampler2D gain:filter_nearest,repeat_disable;

float hash(vec2 q){return fract(sin(dot(q,vec2(127.1,311.7)))*43758.5453);}
float mist(vec2 q){
 vec2 i=floor(q);
 vec2 f=fract(q);
 f=f*f*(3.0-2.0*f);
 return mix(mix(hash(i),hash(i+vec2(1.0,0.0)),f.x),mix(hash(i+vec2(0.0,1.0)),hash(i+vec2(1.0,1.0)),f.x),f.y);
}
vec4 tap(vec2 q){return textureLod(field,q/192.0,1.0);}
// 旧景残留：1 为溶解前，0 为散尽；逐格双线性插值，雾锋跨格连续。
float left_at(ivec2 c){return clamp((texelFetch(due,clamp(c,ivec2(0),ivec2(191)),0).r-clock)/melt,0.0,1.0);}
float linger(vec2 p){
 vec2 q=p-vec2(0.5);
 ivec2 c=ivec2(floor(q));
 vec2 f=fract(q);
 return mix(mix(left_at(c),left_at(c+ivec2(1,0)),f.x),mix(left_at(c+ivec2(0,1)),left_at(c+ivec2(1,1)),f.x),f.y);
}
void over(inout vec4 base,vec3 ink,float k){
 float a=k+base.a*(1.0-k);
 base=vec4((ink*k+base.rgb*base.a*(1.0-k))/max(a,0.0001),a);
}
// 旋转采样域，避免噪声纹理与地格对齐。
vec2 veer(vec2 q){return vec2(q.x*0.8-q.y*0.6,q.x*0.6+q.y*0.8);}
// 两层烟团，细层以独立漂移翻卷。
float bank(vec2 q,vec2 drift){return mist(q)*0.64+mist(veer(q)*2.1+drift)*0.36;}
void fragment(){
 vec2 d=(UV*view-origin)/tile;
 vec2 p=vec2(d.y/0.59+d.x,d.y/0.59-d.x);
 vec2 flow=vec2(0.16,-0.10)*clock;
 // 低频卷曲扰动 + 反向漂移形成翻动，n 恒在 0..1。
 vec2 smoke_p=veer(p);
 vec2 smoke_curl=vec2(mist(smoke_p*0.16+flow*0.6),mist(smoke_p*0.19+vec2(31.7,12.3)-flow*0.8));
 vec2 smoke_q=smoke_p*0.30+smoke_curl*1.9+flow;
 float smoke_body=bank(smoke_q,-flow*2.2);
 float smoke_lift=clamp(0.5+(smoke_body-bank(smoke_q+vec2(0.22,-0.30),-flow*2.2))*1.7,0.0,1.0);
 float smoke_wisp=mist(smoke_p*vec2(0.55,1.25)+smoke_curl.yx*2.6-flow*1.9);
 float n=clamp(smoke_body*0.72+smoke_wisp*0.28,0.0,1.0);
 // 地形常显，视野只调节雾的厚度。4 次柔化采样；散雾期间另加 4 次。
 vec4 soft=(tap(p+vec2(-1.0,-1.0))+tap(p+vec2(1.0,-1.0))+tap(p+vec2(-1.0,1.0))+tap(p+vec2(1.0,1.0)))*0.25;
 // 烟团噪声咬开雾锋，两端严格为 1 与 0，静止时画面不变。
 float stale=0.0;
 if(melt>0.0){
  stale=smoothstep(0.0,0.35,linger(p)*1.35-smoothstep(0.2,0.8,n));
 }
 float lit=mix(soft.g,soft.a,stale);
 float known=mix(soft.r,soft.b,stale);
 float shade=1.0-smoothstep(0.08,0.91,lit);
 float dim=shade*(0.29+0.11*n+0.06*(1.0-known));
 float smoke_tone=smoothstep(0.28,0.72,n*0.5+smoke_lift*0.32+smoke_curl.x*0.18);
 vec3 coal=mix(vec3(0.028,0.046,0.057),vec3(0.115,0.145,0.159),smoke_tone);
 vec2 m=min(p,vec2(192.0)-p);
 float off_map=1.0-smoothstep(-1.0,0.0,min(m.x,m.y));
 vec4 c=vec4(coal,mix(dim,1.0,off_map));
 // 领地与新增地块逐格判定，地图外裁切。
 vec2 cell=floor(p);
 float inside=step(0.0,min(m.x,m.y));
 float outside=1.0-inside*step(0.002,texelFetch(land,clamp(ivec2(cell),ivec2(0),ivec2(191)),0).r);
 float added=0.0;
 if(probe.w!=0.0){
  ivec2 q=ivec2(cell-probe.xy);
  int side=int(probe.z);
  if(q.x>=0&&q.y>=0&&q.x<side&&q.y<side){
   added=outside*inside*step(0.5,texelFetch(gain,q,0).r);
  }
 }
 over(c,vec3(0.36,0.17,0.10),edge*outside*(1.0-added)*0.13);
 over(c,probe.w>0.0?vec3(0.97,0.88,0.52):vec3(0.50,0.40,0.36),added*0.16);
 COLOR=c;
}
