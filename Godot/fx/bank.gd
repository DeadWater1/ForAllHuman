extends RefCounted
# 浅水与栈桥: 换图时按 8x8 分区预计算网格, 每帧只绘制可见水域。
const N:int=192
const CS:int=8
const CN:int=24
const SUB:int=4
const PATH:String="res://art/fx/bank_"
const AX:Vector2=Vector2(0.5,0.295)
const AY:Vector2=Vector2(-0.5,0.295)
const UNIT:Rect2=Rect2(0,0,1,1)
const RING:Rect2=Rect2(256,0,128,128)
const SHADE:Rect2=Rect2(384,0,128,128)
const MARK:Rect2=Rect2(256,128,128,128)
# 水流图集: 上部为 16 格循环的开阔水面, 下部横轴沿岸、纵轴离岸距离。
const FLOW:String="""
shader_type canvas_item;
render_mode unshaded,blend_disabled;
uniform float clock=0.0;
uniform float zoom=52.0;
float hs(vec2 p){vec3 q=fract(vec3(p.xyx)*0.1031);q+=dot(q,q.yzx+33.33);return fract((q.x+q.y)*q.z);}
// 斜向格点: 横轴(x-y)与纵深(x+y)各移 n 时重合, 保证 16 格无缝; 单独横轴周期为 2n.x。
float lat(vec2 i,vec2 n){vec2 j=i+0.5;j.x-=n.x*floor(j.y/n.y);return hs(mod(j,vec2(n.x*2.0,n.y)));}
float vn(vec2 p,vec2 n){
 vec2 i=floor(p);vec2 f=p-i;f=f*f*(3.0-2.0*f);
 return mix(mix(lat(i,n),lat(i+vec2(1.0,0.0),n),f.x),mix(lat(i+vec2(0.0,1.0),n),lat(i+vec2(1.0,1.0),n),f.x),f.y);
}
// 整数波矢的行波; 屏幕波长不足数像素时自动淡出, 缩小不闪烁。
float tr(vec2 p,vec2 k,float w){return sin(dot(p,k)*0.3926991-clock*w)*smoothstep(3.0,7.0,zoom*6.68/length(k));}
// 冷青黑水面: 风区内细密短波, 风区外近乎静水。
vec4 swell(vec2 p){
 vec2 q=vec2(p.x-p.y,p.x+p.y);
 float fine=smoothstep(22.0,46.0,zoom);
 float b=vn(q*vec2(0.25,0.5)+vec2(clock*0.03,-clock*0.07),vec2(4.0,8.0));
 float g=vn(q*vec2(0.5,1.0)+vec2(-clock*0.05,-clock*0.13),vec2(8.0,16.0));
 float e=vn(q*vec2(1.0,2.0)+vec2(clock*0.06,-clock*0.10),vec2(16.0,32.0));
 float wind=smoothstep(0.36,0.72,b*0.55+g*0.45);
 vec2 u=p+vec2(b-0.5,g-0.5)*0.8+(e-0.5)*vec2(0.34,0.26);
 float f1=tr(u,vec2(19.0,23.0),1.5)+tr(u,vec2(27.0,21.0),1.8)*0.8+tr(u,vec2(23.0,33.0),2.1)*0.7;
 float f2=tr(u,vec2(37.0,45.0),2.7)+tr(u,vec2(51.0,39.0),3.0)*0.8+tr(u,vec2(41.0,57.0),3.3)*0.6;
 float H=f1*0.30*(0.35+wind*0.65)+f2*0.22*(0.15+wind*0.85);
 float n=vn(vec2(q.x,u.x+u.y)*vec2(2.0,6.0)+vec2(clock*0.18,-clock*0.42),vec2(32.0,96.0));
 float V=0.34+0.16*b;
 float S=smoothstep(0.46,0.78,g*0.5+e*0.2+(1.0-b)*0.3)*0.16;
 float K=smoothstep(0.08,0.70,-H)*(0.10+wind*0.24);
 float M=smoothstep(0.12,0.80,H)*(0.06+wind*0.22);
 float L=smoothstep(0.70,0.92,n*0.72+H*0.34)*wind*fine*0.34*(0.6+0.4*sin(clock*1.7+n*20.0));
 vec3 C=vec3(0.050,0.082,0.088)*V;float A=V;
 C=mix(C,vec3(0.150,0.205,0.215),S);A=mix(A,1.0,S);
 C=mix(C,vec3(0.010,0.024,0.030),K);A=mix(A,1.0,K);
 C=mix(C,vec3(0.185,0.250,0.255),M);A=mix(A,1.0,M);
 C=mix(C,vec3(0.460,0.540,0.540),L);A=mix(A,1.0,L);
 return vec4(C/max(A,0.001),A);
}
// 岸边碎沫: 断续细线随水轻推, 外侧一道更淡的残沫。
vec4 wash(vec2 s){
 float a=vn(vec2(s.x*0.5,clock*0.05),vec2(4.0,8.0));
 float w=vn(vec2(s.x*2.0,s.y*3.0+clock*0.20),vec2(16.0,32.0));
 float gate=smoothstep(0.42,0.70,vn(vec2(s.x*0.75,clock*0.06+5.0),vec2(6.0,16.0)));
 float lace=smoothstep(0.42,0.76,vn(vec2(s.x*3.0,s.y*7.0-clock*0.12),vec2(24.0,64.0))*0.7+w*0.3);
 float lap=0.27+0.09*sin(clock*0.55+a*9.0)+(w-0.5)*0.22;
 float wide=max(0.05,1.6/zoom);
 float e=(s.y-lap)/wide;
 float r=(s.y-lap-0.18)/(wide*1.5);
 return vec4(0.43,0.47,0.45,(exp(-e*e)+0.35*exp(-r*r))*lace*gate*0.44*(0.05/wide));
}
void fragment(){
 if(UV.y<0.8){COLOR=swell(vec2(UV.x,UV.y/0.8)*18.0-1.0);}
 else{COLOR=wash(vec2(UV.x*18.0,(UV.y-0.8)*5.0));}
}
"""

# 可选: 返回 bool, 仅为 true 时显示落点提示; 未设置则光标近水即显示。
var gate:Callable=Callable()
var art:Dictionary={}
var bed:PackedByteArray=PackedByteArray() # 0 陆地, 1 浅水, 2 深水
var rim:PackedByteArray=PackedByteArray() # 1 临水空地, 2 山林矿
var hat:PackedFloat32Array=PackedFloat32Array() # 细分顶点对 3x3 邻格的样条权重
var chunks:Array[Dictionary]=[]
var fringe:PackedInt32Array=PackedInt32Array()
var decks:Dictionary={}
var stamp:int=0
var pool:SubViewport
var tide:ShaderMaterial=ShaderMaterial.new()
var wave:FastNoiseLite=FastNoiseLite.new()

func setup()->void:
 for key:String in ["bed","deep","kit"]:
  var file:String=PATH+key+".png"
  if not ResourceLoader.exists(file):
   push_warning("缺少 "+file+", 请先运行 bank.py 并导入")
   art.clear()
   return
  var tex:Texture2D=load(file) as Texture2D
  var im:Image=tex.get_image()
  if im!=null and not im.has_mipmaps():
   if im.is_compressed():im.decompress()
   im.generate_mipmaps()
   tex=ImageTexture.create_from_image(im)
  art[key]=tex

# 水流只渲染一张小图, 各分区网格共用; 随主节点释放, 切图复用。
func _flow(g)->void:
 if is_instance_valid(pool):return
 var code:Shader=Shader.new()
 code.code=FLOW
 tide.shader=code
 pool=SubViewport.new()
 pool.name="WaterFlow"
 pool.size=Vector2i(768,960)
 pool.disable_3d=true
 pool.transparent_bg=true
 pool.render_target_update_mode=SubViewport.UPDATE_ONCE
 var sheet:ColorRect=ColorRect.new()
 sheet.size=Vector2(768,960)
 sheet.material=tide
 pool.add_child(sheet)
 g.add_child(pool)

func reset(g)->void:
 _flow(g)
 decks.clear()
 var land:Variant=g.w.land
 var shallow:Variant=g.w.shallow
 var mark:int=hash([land,shallow])
 if mark==stamp and bed.size()==N*N:return
 stamp=mark
 wave.seed=int(g.w.seed_id)+211
 wave.frequency=0.55
 bed.resize(N*N)
 rim.resize(N*N)
 rim.fill(0)
 var ore:Variant=g.w.ore
 for i:int in range(N*N):
  var kind:int=int(land[i])
  bed[i]=0 if kind!=4 else (1 if int(shallow[i])==1 else 2)
  if kind==2 or kind==3 or (kind!=4 and int(ore[i])>0):rim[i]=2
 for i:int in range(N*N):
  if bed[i]==0:continue
  var wx:int=i%N
  var wy:int=i/N
  for ny:int in range(maxi(wy-1,0),mini(wy+2,N)):
   for nx:int in range(maxi(wx-1,0),mini(wx+2,N)):
    var j:int=ny*N+nx
    if bed[j]==0 and rim[j]==0:rim[j]=1
 if hat.is_empty():
  for b:int in range(SUB+1):
   for a:int in range(SUB+1):
    for j:int in range(9):hat.append(_hat(float(a)/float(SUB),j%3)*_hat(float(b)/float(SUB),j/3))
 chunks.clear()
 fringe.clear()
 var near:PackedByteArray=PackedByteArray()
 near.resize(CN*CN)
 for cy:int in range(CN):
  for cx:int in range(CN):
   var list:PackedInt32Array=PackedInt32Array()
   for y:int in range(cy*CS,cy*CS+CS):
    for x:int in range(cx*CS,cx*CS+CS):
     if bed[y*N+x]>0 or rim[y*N+x]==1:list.append(y*N+x)
   if list.is_empty():continue
   var item:Dictionary=_weave(list)
   item["mid"]=_mid(cx,cy)
   chunks.append(item)
   for ny:int in range(maxi(cy-1,0),mini(cy+2,CN)):
    for nx:int in range(maxi(cx-1,0),mini(cx+2,CN)):near[ny*CN+nx]=1
 for i:int in range(CN*CN):
  if near[i]==1:fringe.append(i)

func _hat(t:float,k:int)->float:
 if k==1:return 0.5+t*(1.0-t)
 return 0.5*(1.0-t)*(1.0-t) if k==0 else 0.5*t*t

func _mid(cx:int,cy:int)->Vector2:
 return Vector2(float(cx-cy)*0.5,float(cx+cy+1)*0.295)*CS

func _iso(v:Vector2)->Vector2:
 return AX*v.x+AY*v.y

func _type(x:int,y:int)->int:
 if x<0 or y<0 or x>=N or y>=N:return -1
 return bed[y*N+x]

func _gap(p:Vector2,list:PackedVector2Array)->float:
 var best:float=1.0
 for c:Vector2 in list:
  var dx:float=maxf(maxf(c.x-p.x,p.x-c.x-1.0),0.0)
  var dy:float=maxf(maxf(c.y-p.y,p.y-c.y-1.0),0.0)
  best=minf(best,sqrt(dx*dx+dy*dy))
 return best

func _mesh(v:PackedVector2Array,uv:PackedVector2Array,c:PackedColorArray,ids:PackedInt32Array)->ArrayMesh:
 var data:Array=[]
 data.resize(Mesh.ARRAY_MAX)
 data[Mesh.ARRAY_VERTEX]=v
 data[Mesh.ARRAY_TEX_UV]=uv
 data[Mesh.ARRAY_COLOR]=c
 data[Mesh.ARRAY_INDEX]=ids
 var out:ArrayMesh=ArrayMesh.new()
 out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,data)
 return out

func _weave(list:PackedInt32Array)->Dictionary:
 var v:PackedVector2Array=PackedVector2Array()
 var uv:PackedVector2Array=PackedVector2Array()
 var sand:PackedColorArray=PackedColorArray()
 var dark:PackedColorArray=PackedColorArray()
 var foam:PackedColorArray=PackedColorArray()
 var surge:PackedColorArray=PackedColorArray()
 var roll:PackedVector2Array=PackedVector2Array()
 var surf:PackedVector2Array=PackedVector2Array()
 var has_surf:bool=false
 var ids:PackedInt32Array=PackedInt32Array()
 var has_sand:bool=false
 for i:int in list:
  var x:int=i%N
  var y:int=i/N
  var wet9:PackedFloat32Array=PackedFloat32Array()
  var deep9:PackedFloat32Array=PackedFloat32Array()
  var back9:PackedFloat32Array=PackedFloat32Array()
  var hard:PackedVector2Array=PackedVector2Array()
  var calm:bool=true
  for dy:int in range(-1,2):
   for dx:int in range(-1,2):
    var j:int=clampi(y+dy,0,N-1)*N+clampi(x+dx,0,N-1)
    var r:int=clampi(y+dy-1,0,N-1)*N+clampi(x+dx-1,0,N-1)
    wet9.append(1.0 if bed[j]>0 else 0.0)
    deep9.append(1.0 if bed[j]==2 else 0.0)
    back9.append(1.0 if bed[r]>0 else (0.0 if rim[r]==2 else 0.5))
    calm=calm and bed[j]==2 and bed[r]>0
    if rim[j]==2:hard.append(Vector2(x+dx,y+dy))
  # 深水腹地无需细分
  var m:int=1 if calm else SUB
  var hop:int=SUB/m
  var base:int=v.size()
  for b:int in range(m+1):
   for a:int in range(m+1):
    var q:Vector2=Vector2(a,b)/float(m)
    var p:Vector2=Vector2(x,y)+q
    var n:float=wave.get_noise_2dv(p)
    var at:int=(b*hop*(SUB+1)+a*hop)*9
    var water:float=0.0
    var abyss:float=0.0
    var back:float=0.0
    for j:int in range(9):
     var h:float=hat[at+j]
     water+=wet9[j]*h
     abyss+=deep9[j]*h
     back+=back9[j]*h
    # 平滑占有率换算离岸距离, 斜岸不再呈锯齿; 山林矿格边界恒为零
    var shore:float=1.0-sqrt(2.0*clampf(1.0-water,0.0,0.5))
    var keep:float=smoothstep(0.0,0.32,_gap(p,hard))
    var fade:float=smoothstep(0.04,0.46,shore*(1.0+n*0.5))*keep
    var deep:float=smoothstep(0.22,0.88,abyss+n*0.20)
    var beach:float=smoothstep(0.26,0.62,water+n*0.12)*keep
    # 屏幕上方有岸时压暗, 形成沿岸倒影; 山林处更重
    var dim:float=1.0-(1.0-back)*0.55
    # 低频扭曲与阵风强弱, 打散 16 格循环
    var low:Vector2=p*0.11
    var sway:Vector2=Vector2(wave.get_noise_2dv(low),wave.get_noise_2dv(low+Vector2(57,31))).clamp(Vector2(-0.6,-0.6),Vector2(0.6,0.6))*1.5
    var gust:float=clampf(0.72+wave.get_noise_2dv(low*1.7+Vector2(13,71))*0.9,0.36,1.0)
    var k:float=(0.80+gust*0.20)*(1.0+n*0.14)
    v.append(_iso(p))
    uv.append((Vector2(x&15,y&15)+q)/16.0)
    var wet:float=beach*0.94*(1.0-smoothstep(0.9,1.0,deep))
    has_sand=has_sand or wet>0.01
    var lay:float=k*lerpf(0.82,0.54*dim,fade)
    sand.append(Color(lay*0.96,lay*0.92,lay*0.82,wet))
    dark.append(Color(k*dim*0.66,k*dim*0.80,k*dim*0.80,fade*deep*0.95))
    foam.append(Color(dim,dim,dim,fade*gust*lerpf(0.60,1.0,deep)))
    roll.append(Vector2((x&15)+q.x+1.0+sway.x,((y&15)+q.y+1.0+sway.y)*0.8)/18.0)
    surf.append(Vector2((((x+2*y)&15)+q.x+q.y*2.0)/18.0,0.8+shore*0.2))
    surge.append(Color(1,1,1,keep*smoothstep(0.02,0.30,shore)*(1.0-smoothstep(0.55,0.96,shore))*smoothstep(-0.10,0.20,wave.get_noise_2dv(p*0.45+Vector2(91,17)))))
    has_surf=has_surf or shore<0.98
  for b:int in range(m):
   for a:int in range(m):
    var s:int=base+b*(m+1)+a
    ids.append_array(PackedInt32Array([s,s+1,s+m+2,s,s+m+2,s+m+1]))
 return {"bed":_mesh(v,uv,sand,ids) if has_sand else null,"deep":_mesh(v,uv,dark,ids),"swell":_mesh(v,roll,foam,ids),"wash":_mesh(v,surf,surge,ids) if has_surf else null}

# 在 wilds.ground 之后调用: 水面盖住溢出的泥斑, 再补画近水芦苇。
func ground(g,wilds)->void:
 if art.size()<3 or not is_instance_valid(pool) or bed.size()!=N*N or chunks.is_empty():return
 var o:Vector2=g.pt(Vector2.ZERO)
 var z:float=g.zoom
 var screen:Vector2=g.screen()
 var now:float=g.now
 var occ:Variant=g.w.occ
 var half:Vector2=Vector2(CS*0.5+2.5,CS*0.295+2.0)*z
 var view:Rect2=Rect2(-half,screen+half*2.0)
 var at:Transform2D=Transform2D(Vector2(z,0),Vector2(0,z),o)
 var flow:Texture2D=pool.get_texture()
 var drawn:bool=false
 g.draw_set_transform(Vector2.ZERO,0.0,Vector2.ONE)
 for item:Dictionary in chunks:
  var mid:Vector2=item["mid"]
  if not view.has_point(o+mid*z):continue
  drawn=true
  if item["bed"]!=null:g.draw_mesh(item["bed"],art["bed"],at)
  g.draw_mesh(item["deep"],art["deep"],at)
  g.draw_mesh(item["swell"],flow,at)
  if item["wash"]!=null:g.draw_mesh(item["wash"],flow,at)
 if not drawn:return
 tide.set_shader_parameter("clock",now)
 tide.set_shader_parameter("zoom",z)
 pool.render_target_update_mode=SubViewport.UPDATE_ONCE
 _piers(g,o,z,screen,now,occ)
 _hint(g,o,z,occ)
 if wilds.tex!=null and wilds.starts.size()==CN*CN*3+1:
  var seen:PackedInt32Array=PackedInt32Array()
  for c:int in fringe:
   if view.has_point(o+_mid(c%CN,c/CN)*z):seen.append(c)
  wilds._layer(g,2,seen,o,z,screen,now,occ)
 g.draw_set_transform(Vector2.ZERO,0.0,Vector2.ONE)

func _stamp(g,ax:Vector2,ay:Vector2,p:Vector2,region:Rect2,c:Color)->void:
 g.draw_set_transform_matrix(Transform2D(ax,ay,p))
 g.draw_texture_rect_region(art["kit"],UNIT,region,c)

func _wet(id:Variant,r:Rect2i)->PackedInt32Array:
 if decks.has(id) and decks[id][0]==r:return decks[id][1]
 var out:PackedInt32Array=PackedInt32Array()
 for y:int in range(r.position.y,r.end.y):
  for x:int in range(r.position.x,r.end.x):
   if _type(x,y)==1:out.append(y*N+x)
 decks[id]=[r,out]
 return out

func _piers(g,o:Vector2,z:float,screen:Vector2,now:float,occ:Variant)->void:
 var lots:Dictionary=g.w.lots
 var view:Rect2=Rect2(Vector2.ZERO,screen).grow(z*1.5)
 for id:Variant in lots:
  var r:Rect2i=lots[id]["rect"]
  for i:int in _wet(id,r):
   var x:int=i%N
   var y:int=i/N
   var p:Vector2=o+_iso(Vector2(x,y))*z
   if not view.has_point(p):continue
   _side(g,x+1,y,p+AX*z,AY*z,AX*z,z,now,occ,0.62)
   _side(g,x,y+1,p+AY*z,AX*z,AY*z,z,now,occ,0.82)
   _stamp(g,AX*z,AY*z,p,Rect2((x&1)*128,(y&1)*128,128,128),Color(0.86,0.87,0.86))

# 临水侧: 接水阴影、涟漪、木梁侧板、钢桩。
func _side(g,x:int,y:int,p:Vector2,along:Vector2,away:Vector2,z:float,now:float,occ:Variant,light:float)->void:
 if _type(x,y)<1 or int(occ[y*N+x])!=0:return
 _stamp(g,away,along,p,SHADE,Color(0.02,0.04,0.05,0.72))
 var h:int=(x*73+y*151)%97
 if h%3==0:
  var f:float=fposmod(now*0.2+float(h)/97.0,1.0)
  var s:float=0.28+f*0.62
  var c:Vector2=p+(along+away)*0.5
  _stamp(g,AX*z*s,AY*z*s,c-(AX+AY)*z*s*0.5,RING,Color(0.62,0.74,0.76,sin(f*PI)*0.34))
 for k:float in [0.14,0.86]:
  g.draw_set_transform_matrix(Transform2D(Vector2(z,0),Vector2(0,z),p+along*k))
  g.draw_rect(Rect2(-0.035,0.0,0.07,0.23),Color(0.09,0.11,0.12))
  g.draw_rect(Rect2(-0.022,0.0,0.018,0.21),Color(0.34,0.38,0.38))
 _stamp(g,along,Vector2(0,z*0.10),p,Rect2(0,4,128,22),Color(light,light,light)*Color(0.7,0.7,0.7))

# 仅标出光标附近空闲浅水格的四角, 深水格保持无标记。
func _hint(g,o:Vector2,z:float,occ:Variant)->void:
 if gate.is_valid() and not bool(gate.call()):return
 var mouse:Vector2=g.pointer()
 var q:Vector2=(mouse-o)/z
 var s:float=q.y/0.59
 var cell:Vector2=Vector2(s+q.x,s-q.x)
 var cx:int=floori(cell.x)
 var cy:int=floori(cell.y)
 if _type(cx,cy)<1:return
 for y:int in range(cy-3,cy+4):
  for x:int in range(cx-3,cx+4):
   if _type(x,y)!=1 or int(occ[y*N+x])!=0:continue
   var d:float=cell.distance_to(Vector2(x+0.5,y+0.5))
   var a:float=(1.0-smoothstep(0.6,3.6,d))*0.42
   if x==cx and y==cy:a=0.85
   if a>0.01:_stamp(g,AX*z,AY*z,o+_iso(Vector2(x,y))*z,MARK,Color(0.80,0.84,0.74,a))
