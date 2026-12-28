extends RefCounted
# 纯 GDScript 实时生存地图：分位数阈值控制占比，行程并查集保证干地连通。
# 不使用全局随机数；所有循环都有固定上界。
const N=192
const L=N*N
const GRASS=0
const SOIL=1
const FOREST=2
const RIDGE=3
const WATER=4
const MID=95.5
const DIRS=[Vector2i.LEFT,Vector2i.RIGHT,Vector2i.UP,Vector2i.DOWN]
const FRONTS=[Rect2i(87,6,18,14),Rect2i(172,87,14,18),Rect2i(87,172,18,14),Rect2i(6,87,14,18)]
const MAX_FOREST=7350
const MAX_RIDGE=7550
const POCKET=60
# 预留掩码；0 表示由噪声决定。
const OPEN=1
const APRON=2
const GROVE=3
const FIELD=4
const RIVER=5
const FLOODPLAIN=6
# 每种地貌：山脉、森林、湖泊占比，沃土阈值，山脉、森林噪声频率，林缘梯度。
const BIOMES=[
 [.074,.080,.005,140,.014,.022,0.0],
 [.099,.066,.008,175,.018,.025,0.0],
 [.057,.098,.009,155,.015,.018,.36]]

static func generate(seed_id:int,biome:int)->Dictionary:
 var kind:int=clampi(biome,0,2)
 var spec:Array=BIOMES[kind]
 var rng:=RandomNumberGenerator.new()
 rng.seed=seed_id*7919+kind*104729+17
 var key:int=(seed_id+kind*15485863)&0x7fffffff
 var ridge:PackedByteArray=_noise(key,1,spec[4],2,true)
 var wood:PackedByteArray=_noise(key,2,spec[5],3,false)
 var lake:PackedByteArray=_noise(key,3,.017,2,false)
 var soil:PackedByteArray=_noise(key,4,.021,3,false)
 var mask:=PackedByteArray()
 mask.resize(L)
 mask.fill(0)
 if kind==0:_river(mask,wood,rng,_stream(key,9))
 _lanes(mask,wood,rng)
 var mines:Array[Vector2i]=_center(mask,wood,rng)
 var land:PackedByteArray=_terrain(mask,ridge,wood,lake,soil,spec,rng)
 # 独立随机流，城郊补景与连通修复不改变基地矿脉抽样。
 _break_fields(land,mask,wood,key,kind)
 _flanks(land,mask,soil,wood,spec[3],_stream(key,8))
 _connect(land,_stream(key,7))
 var ore:PackedByteArray=_minerals(land,mask,mines,rng)
 # 矿脉和主通路确定后再收边，不挪动同种子的矿点。
 _recede(land,mask,soil,spec[3],_noise(key,10,.067,1,false))
 var entrances:Array[int]=[96,96*N+191,191*N+96,96*N]
 return {"land":land,"ore":ore,"entrances":entrances}

# 同一片岸线按连续噪声退让一格。只接触原有干地，避免连锁削平。
# 主河道、渡口和开局林场保留；湖岸退得多，山林只削掉少量外沿。
static func _recede(land:PackedByteArray,mask:PackedByteArray,soil:PackedByteArray,threshold:int,wear:PackedByteArray):
 var before:=land.duplicate()
 # 起始领地山林不足 13% 时，按缺少的格数逐步减弱削边，保留原有街区分隔。
 var town:=Rect2i(N/2-20,N/2-20,40,40)
 var cover:=0
 for y in range(town.position.y,town.end.y):
  for x in range(town.position.x,town.end.x):
   var here:int=before[y*N+x]
   if here==RIDGE or here==FOREST:cover+=1
 var shelter:=maxi(0,roundi(town.get_area()*.13)-cover)
 for i in range(N,L-N):
  var tile:int=before[i]
  if tile<=SOIL or wear[i]<(148 if tile==WATER else 201):continue
  if mask[i]==RIVER or mask[i]==GROVE:continue
  var x:int=i%N
  if x==0 or x==N-1:continue
  if shelter>0 and tile!=WATER and town.has_point(Vector2i(x,i/N)) and wear[i]<201+shelter:continue
  if before[i-1]<=SOIL or before[i+1]<=SOIL or before[i-N]<=SOIL or before[i+N]<=SOIL:
   land[i]=SOIL if soil[i]>=threshold else GRASS

# 原生批量采样，归一化为 0..255。
static func _noise(key:int,salt:int,frequency:float,octaves:int,ridged:bool)->PackedByteArray:
 var f:=FastNoiseLite.new()
 f.seed=(key+salt*1000003)&0x7fffffff
 f.noise_type=FastNoiseLite.TYPE_SIMPLEX_SMOOTH
 f.frequency=frequency
 f.fractal_type=FastNoiseLite.FRACTAL_RIDGED if ridged else FastNoiseLite.FRACTAL_FBM
 f.fractal_octaves=octaves
 f.fractal_gain=.4
 f.domain_warp_enabled=true
 f.domain_warp_type=FastNoiseLite.DOMAIN_WARP_SIMPLEX
 f.domain_warp_fractal_type=FastNoiseLite.DOMAIN_WARP_FRACTAL_NONE
 f.domain_warp_amplitude=12.0
 f.domain_warp_frequency=.02
 var image:Image=f.get_image(N,N,false,false,true)
 return image.get_data()

# 边界随噪声起伏的圆斑，半径为 r 至 r+wobble。
static func _blob(mask:PackedByteArray,jitter:PackedByteArray,cx:float,cy:float,r:float,wobble:float,value:int):
 var reach:float=r+wobble
 var x0:int=maxi(0,floori(cx-reach))
 var x1:int=mini(N-1,ceili(cx+reach))
 var scale:float=wobble/255.0
 for y in range(maxi(0,floori(cy-reach)),mini(N-1,ceili(cy+reach))+1):
  var dy:float=(y-cy)*(y-cy)
  for x in range(x0,x1+1):
   var i:int=y*N+x
   var q:float=r+jitter[i]*scale
   if (x-cx)*(x-cx)+dy<=q*q:mask[i]=value

# 河谷主河道：贯穿全图，避开中央与出生区，两岸留出泛滥平原。
static func _river(mask:PackedByteArray,jitter:PackedByteArray,rng:RandomNumberGenerator,fords:RandomNumberGenerator):
 var upright:bool=rng.randf()<.5
 var side:float=-1.0 if rng.randf()<.5 else 1.0
 var base:float=MID+side*rng.randf_range(42.0,46.0)
 var p1:float=rng.randf()*TAU
 var p2:float=rng.randf()*TAU
 var p3:float=rng.randf()*TAU
 var f1:float=rng.randf_range(.045,.06)
 var f2:float=rng.randf_range(.10,.14)
 # 主攻带以外再留两处宽渡口，中心最窄处只剩相邻陆地的浅水。
 var north:=fords.randi_range(35,62)
 var south:=fords.randi_range(129,156)
 for t in N:
  var c:float=base+10.0*sin(t*f1+p1)+3.5*sin(t*f2+p2)
  var slope:float=10.0*f1*cos(t*f1+p1)+3.5*f2*cos(t*f2+p2)
  var stretch:float=sqrt(1.0+slope*slope)
  var bank:=smoothstep(3.0,9.0,float(mini(absi(t-north),absi(t-south))))
  var half:float=lerpf(.90,(1.76+.47*sin(t*.08+p3))*stretch,bank)
  var reach:int=ceili(half+8.0)
  for u in range(maxi(0,floori(c)-reach),mini(N-1,ceili(c)+reach)+1):
   var i:int=t*N+u if upright else u*N+t
   var away:float=absf(u-c)
   if away<=half:mask[i]=RIVER
   elif away<=half+2.0+jitter[i]*.022:mask[i]=FLOODPLAIN

# 四条贯通的进攻带，弯道保留至少七格干地，外沿按噪声起伏。
# 出生区及其前方用不规则圆斑清空，最小半径覆盖整个矩形。
static func _lanes(mask:PackedByteArray,jitter:PackedByteArray,rng:RandomNumberGenerator):
 for side in 4:
  var p1:float=rng.randf()*TAU
  var p2:float=rng.randf()*TAU
  var f1:float=rng.randf_range(.06,.09)
  var last:int=0
  for s in 96:
   var taper:float=sin(PI*s/95.0)
   var bend:float=9.0*sin(s*f1+p1)+3.5*sin(s*.19+p2)
   var now:int=clampi(roundi(bend*taper*taper),last-2,last+2)
   var width:int=4 if s>=34 and s<82 else 3
   for o in range(mini(last,now)-width-1,maxi(last,now)+width+2):
    var i:int=_lane_cell(side,s,96+o)
    var core:bool=o>=mini(last,now)-width and o<=maxi(last,now)+width
    if core or jitter[i]>159:mask[i]=OPEN
   last=now
 for side in 4:
  var r:Rect2i=FRONTS[side]
  var c:Vector2=Vector2(r.position)+Vector2(r.size-Vector2i.ONE)*.5
  var inward:Vector2=(Vector2(MID,MID)-c).normalized()
  var ahead:Vector2=c+inward*10.0
  _blob(mask,jitter,c.x,c.y,11.0,2.0,APRON)
  _blob(mask,jitter,ahead.x,ahead.y,6.0,2.0,APRON)

static func _lane_cell(side:int,s:int,across:int)->int:
 match side:
  0:return s*N+across
  1:return across*N+N-1-s
  2:return (N-1-s)*N+across
 return across*N+s

# 中央空地外按 72 度分布林地、农田及三种矿，采集区互不争地。
# 返回石、铁、煤的矿脉中心。
static func _center(mask:PackedByteArray,jitter:PackedByteArray,rng:RandomNumberGenerator)->Array[Vector2i]:
 _blob(mask,jitter,MID,MID,6.4,2.4,OPEN)
 # 林地位于对角方向，不会压住四条通路。
 var angle:float=PI*.25+rng.randi_range(0,3)*PI*.5+rng.randf_range(-.12,.12)
 var slots:Array[int]=[1,2,3,4]
 _shuffle(slots,rng)
 var mines:Array[Vector2i]=[]
 for k in 3:
  var a:float=angle+slots[k]*TAU/5.0
  var p:=Vector2i(roundi(MID+cos(a)*13.5),roundi(MID+sin(a)*13.5))
  mines.append(p)
  _blob(mask,jitter,p.x,p.y,3.35,1.1,OPEN)
  _access(mask,jitter,Vector2(p))
 var gx:float=MID+cos(angle)*16.5
 var gy:float=MID+sin(angle)*16.5
 _blob(mask,jitter,gx,gy,5.15,1.15,OPEN)
 _access(mask,jitter,Vector2(gx,gy))
 var b:float=angle+slots[3]*TAU/5.0
 _access(mask,jitter,Vector2(MID+cos(b)*10.5,MID+sin(b)*10.5))
 _blob(mask,jitter,MID+cos(b)*10.5,MID+sin(b)*10.5,3.0,1.5,FIELD)
 _blob(mask,jitter,gx,gy,2.6,.8,GROVE)
 return mines

# 采集点须在首都供地连通区中，避免连通修复把孤立的小矿场填平。
static func _access(mask:PackedByteArray,jitter:PackedByteArray,site:Vector2):
 var mid:=Vector2(MID,MID)
 var dir:Vector2=(site-mid).normalized()
 for step in range(6,int(site.distance_to(mid)),2):
  var c:=mid+dir*step
  _blob(mask,jitter,c.x,c.y,1.45,.6,OPEN)

static func _shuffle(a:Array[int],rng:RandomNumberGenerator):
 for i in range(a.size()-1,0,-1):
  var j:int=rng.randi_range(0,i)
  var v:int=a[i]
  a[i]=a[j]
  a[j]=v

static func _stream(key:int,salt:int)->RandomNumberGenerator:
 var stream:=RandomNumberGenerator.new()
 stream.seed=(key+1)*65537+salt*1000003
 return stream

# 优先打断能容纳大片连续街区的空地。选择有净空的地块加入林岛、短岩脊与小水湾。
# 检查候选点的实际净空，城郊更细，外圈更疏。地块只在未预留的干地落笔。
static func _break_fields(land:PackedByteArray,mask:PackedByteArray,jitter:PackedByteArray,key:int,kind:int):
 var rng:=_stream(key,6)
 var chunks:Array[int]=[]
 for j in 169:chunks.append(j)
 _shuffle(chunks,rng)
 var pond:=false
 for block in chunks:
  var origin:=Vector2i(block%13*15,block/13*15)
  var inner:bool=(origin+Vector2i(7,7)-Vector2i(96,96)).length_squared()<650
  # 城外让整片低地留空。仅在一部分区块补小林地与短脊，不铺均匀的障碍网。
  if not inner and rng.randf()>.17:continue
  for pass_id in (3 if inner else 1):
   var best:=0
   var center:=Vector2i.ZERO
   for attempt in (12 if inner else 6):
    var c:=origin+Vector2i(rng.randi_range(0,14),rng.randi_range(0,14))
    if c.x<3 or c.y<3 or c.x>=N-3 or c.y>=N-3:continue
    if mask[c.y*N+c.x]!=0 or land[c.y*N+c.x]>SOIL:continue
    var score:=0
    for ring in [3,5,7]:
     var clear:=true
     for offset in [Vector2i(1,0),Vector2i(-1,0),Vector2i(0,1),Vector2i(0,-1),Vector2i(1,1),Vector2i(-1,1),Vector2i(1,-1),Vector2i(-1,-1)]:
      var pt:Vector2i=c+offset*ring
      if pt.x<0 or pt.y<0 or pt.x>=N or pt.y>=N or land[pt.y*N+pt.x]>SOIL:
       clear=false
       break
     if not clear:break
     score=ring
    if score>best:
     best=score
     center=c
   if best<(3 if inner else 5):continue
   var roll:=rng.randf()
   var tile:=FOREST if roll<[.44,.33,.60][kind] else RIDGE
   if roll>.83:
    if roll>.85:continue
    # 近郊最多点缀一小片水，避开市政厅和最初的采集圈。
    if inner:
     var dist2:float=(Vector2(center)-Vector2(MID,MID)).length_squared()
     if pond or dist2<225.0:continue
     pond=true
    tile=WATER
   var dir:=Vector2.from_angle(rng.randf()*TAU)
   var reach:=minf(float(best)-.3,rng.randf_range(3.1,5.8))
   var across:=reach*rng.randf_range(.42,.76)
   if tile==WATER:
    reach=minf(reach,3.6)
    across=clampf(across,2.1,2.6)
   else:
    across*=.88
   for y in range(maxi(0,center.y-6),mini(N,center.y+7)):
    for x in range(maxi(0,center.x-6),mini(N,center.x+7)):
     var i:=y*N+x
     if mask[i]!=0 or land[i]>SOIL:continue
     var delta:=Vector2(x-center.x,y-center.y)
     var along:=delta.dot(dir)/reach
     var side:=delta.cross(dir)/across
     if along*along+side*side>0.68+jitter[i]*.0025:continue
     land[i]=tile

# 四面各择一翼留下蜿蜒侧路。只开穿阻路的地形，边缘随噪声起伏。
# 主路和侧路的随机流分离，保留预设的开局林场、矿区和来袭区。
static func _flanks(land:PackedByteArray,mask:PackedByteArray,soil:PackedByteArray,jitter:PackedByteArray,threshold:int,rng:RandomNumberGenerator):
 for side in 4:
  var sign_x:=1 if rng.randf()<.5 else -1
  var phase:=rng.randf()*TAU
  var start:=rng.randi_range(33,43)
  var base:=rng.randf_range(10.5,12.4)
  for s in range(start,88):
   var bend:=2.2*sin(phase+s*.16)+1.1*cos(phase+s*.28)
   var offset:=roundi((base+bend)*smoothstep(start,start+9,s))
   for delta in range(-2,3):
    var i:=_lane_cell(side,s,96+sign_x*(offset+delta))
    if land[i]<=SOIL or mask[i]==GROVE:continue
    if absi(delta)==2 and jitter[i]<136:continue
    land[i]=SOIL if soil[i]>=threshold else GRASS

# 返回最低阈值，使不小于它的格数不超过 target。
static func _cut(hist:PackedInt32Array,target:int)->int:
 var sum:int=0
 for v in range(hist.size()-1,-1,-1):
  sum+=hist[v]
  if sum>target:return v+1
 return 0

static func _terrain(mask:PackedByteArray,ridge:PackedByteArray,wood:PackedByteArray,lake:PackedByteArray,soil:PackedByteArray,spec:Array,rng:RandomNumberGenerator)->PackedByteArray:
 var land:=PackedByteArray()
 land.resize(L)
 land.fill(GRASS)
 var high:=PackedByteArray()
 high.resize(L)
 var hr:=PackedInt32Array()
 hr.resize(256)
 hr.fill(0)
 var hw:PackedInt32Array=hr.duplicate()
 for i in L:
  if mask[i]:continue
  # 山脊在贫瘠区更强，沃土因此自然落在谷地。
  var h:int=(ridge[i]*2+255-soil[i])/3
  high[i]=h
  hr[h]+=1
  # 湖泊偏在外圈，边缘渐变，避免在开局领地内生成成片深水。
  var d2:int=(i%N-96)*(i%N-96)+(i/N-96)*(i/N-96)
  if d2<1024:lake[i]=maxi(0,lake[i]-(1024-d2)/11)
  hw[lake[i]]+=1
 var ridge_cut:int=_cut(hr,int(float(spec[0])*L))
 var lake_cut:int=_cut(hw,int(float(spec[2])*L))
 # 林缘平原让森林向随机一侧聚集。
 var angle:float=rng.randf()*TAU
 var gradient:float=spec[6]
 var gx:=PackedInt32Array()
 var gy:=PackedInt32Array()
 gx.resize(N)
 gy.resize(N)
 for k in N:
  gx[k]=roundi((k-MID)*gradient*cos(angle))+128
  gy[k]=roundi((k-MID)*gradient*sin(angle))
 var hf:=PackedInt32Array()
 hf.resize(512)
 hf.fill(0)
 var i:int=0
 for y in N:
  var row:int=gy[y]
  for x in N:
   if mask[i]==0:
    if lake[i]>=lake_cut:land[i]=WATER
    elif high[i]>=ridge_cut:land[i]=RIDGE
    else:hf[wood[i]+gx[x]+row]+=1
   i+=1
 var wood_cut:int=_cut(hf,int(float(spec[1])*L))
 var soil_cut:int=spec[3]
 i=0
 for y in N:
  var row:int=gy[y]
  for x in N:
   var m:int=mask[i]
   if m==0:
    if land[i]==GRASS:
     if wood[i]+gx[x]+row>=wood_cut:land[i]=FOREST
     elif soil[i]>=soil_cut:land[i]=SOIL
   elif m==OPEN:
    if soil[i]>=soil_cut:land[i]=SOIL
   elif m==RIVER:land[i]=WATER
   elif m==GROVE:land[i]=FOREST
   elif m==FIELD:land[i]=SOIL
   elif m==FLOODPLAIN:
    if soil[i]>=95:land[i]=SOIL
   i+=1
 return land

static func _root(parent:PackedInt32Array,at:int)->int:
 var i:int=at
 while parent[i]!=i:
  parent[i]=parent[parent[i]]
  i=parent[i]
 return i

# 仅以干地计算连通，比允许涉浅水更严格。
# 小孤岛并入周边地形，大孤岛向中央开一条自然折线通路。
static func _connect(land:PackedByteArray,rng:RandomNumberGenerator):
 var from:=PackedInt32Array()
 var to:=PackedInt32Array()
 var parent:=PackedInt32Array()
 var above:int=0
 var hub:int=0
 for y in N:
  var first:int=from.size()
  var j:int=above
  var base:int=y*N
  var x:int=0
  while x<N:
   if land[base+x]>SOIL:
    x+=1
    continue
   var a:int=x
   while x<N and land[base+x]<=SOIL:x+=1
   var id:int=from.size()
   from.append(base+a)
   to.append(base+x)
   parent.append(id)
   if y==96 and a<=96 and x>96:hub=id
   while j<first and to[j]-base+N<=a:j+=1
   var k:int=j
   while k<first and from[k]-base+N<x:
    var p:int=_root(parent,k)
    var q:int=_root(parent,id)
    if p!=q:parent[q]=p
    k+=1
  above=first
 var main:int=_root(parent,hub)
 var groups:Dictionary={}
 var pocket:=PackedByteArray()
 pocket.resize(L)
 pocket.fill(0)
 for id in from.size():
  var r:int=_root(parent,id)
  if r==main:continue
  if not groups.has(r):groups[r]=PackedInt32Array()
  var members:PackedInt32Array=groups[r]
  members.append(id)
  groups[r]=members
  for c in range(from[id],to[id]):pocket[c]=1
 var forests:int=land.count(FOREST)
 var ridges:int=land.count(RIDGE)
 var starts:Array[Vector2i]=[]
 for r:int in groups:
  var members:PackedInt32Array=groups[r]
  var size:int=0
  var near:=Vector2i.ZERO
  var best:int=1<<30
  for id in members:
   size+=to[id]-from[id]
   for c:int in [from[id],to[id]-1]:
    var p:=Vector2i(c%N,c/N)
    var d:int=(p-Vector2i(96,96)).length_squared()
    if d<best:
     best=d
     near=p
  var head:int=from[members[0]]
  var tail:int=to[members[0]]
  var type:int=RIDGE
  if head%N>0:type=land[head-1]
  elif tail%N>0:type=land[tail]
  if type==FOREST and forests+size>MAX_FOREST:type=RIDGE
  if size>=POCKET or (type==RIDGE and ridges+size>MAX_RIDGE):
   starts.append(near)
   continue
  if type==FOREST:forests+=size
  elif type==RIDGE:ridges+=size
  for id in members:
   for c in range(from[id],to[id]):land[c]=type
 if starts.is_empty():return
 var before:PackedByteArray=land.duplicate()
 for start in starts:_carve(land,before,pocket,start,rng)

# 曼哈顿距离逐步递减，必然停在中央连通区；刷宽为 3 格。
static func _carve(land:PackedByteArray,before:PackedByteArray,pocket:PackedByteArray,start:Vector2i,rng:RandomNumberGenerator):
 var p:Vector2i=start
 for step in N*2:
  for y in range(maxi(0,p.y-1),mini(N-1,p.y+1)+1):
   for x in range(maxi(0,p.x-1),mini(N-1,p.x+1)+1):
    if land[y*N+x]>SOIL:land[y*N+x]=GRASS
  var i:int=p.y*N+p.x
  if before[i]<=SOIL and pocket[i]==0:return
  var d:Vector2i=Vector2i(96,96)-p
  if d==Vector2i.ZERO:return
  if rng.randi_range(1,absi(d.x)+absi(d.y))<=absi(d.x):p.x+=signi(d.x)
  else:p.y+=signi(d.y)

# 矿脉只长在 dir 的反侧，dir 一侧的 3x3 始终可紧贴中心落位。
static func _vein(ore:PackedByteArray,land:PackedByteArray,mask:PackedByteArray,c:Vector2i,dir:Vector2i,kind:int,size:int,rng:RandomNumberGenerator):
 var cells:Array[Vector2i]=[c]
 ore[c.y*N+c.x]=kind
 for attempt in size*6:
  if cells.size()>=size:return
  var step:Vector2i=DIRS[rng.randi_range(0,3)]
  var p:Vector2i=cells[rng.randi_range(0,cells.size()-1)]+step
  var d:Vector2i=p-c
  if d.length_squared()>6 or d.x*dir.x+d.y*dir.y>0:continue
  var i:int=p.y*N+p.x
  if ore[i] or land[i]>SOIL or mask[i]==APRON:continue
  ore[i]=kind
  cells.append(p)

static func _site_open(land:PackedByteArray,c:Vector2i,dir:Vector2i)->bool:
 var m:Vector2i=c+dir*2
 for y in range(m.y-1,m.y+2):
  for x in range(m.x-1,m.x+2):
   if land[y*N+x]>SOIL:return false
 return true

static func _by_cliff(land:PackedByteArray,c:Vector2i)->bool:
 for d:Vector2i in DIRS:
  var p:Vector2i=c+d*3
  if land[p.y*N+p.x]==RIDGE:return true
 return false

static func _minerals(land:PackedByteArray,mask:PackedByteArray,mines:Array[Vector2i],rng:RandomNumberGenerator)->PackedByteArray:
 var ore:=PackedByteArray()
 ore.resize(L)
 ore.fill(0)
 for k in 3:
  var c:Vector2i=mines[k]
  var d:=Vector2(c)-Vector2(MID,MID)
  var dir:=Vector2i(0,-1 if d.y>0 else 1)
  if absf(d.x)>absf(d.y):dir=Vector2i(-1 if d.x>0 else 1,0)
  _vein(ore,land,mask,c,dir,k+1,rng.randi_range(5,7),rng)
 # 分块抖动保证矿脉间距；优先贴近崖壁，越靠外越富。
 var blocks:Array[int]=[]
 for i in 144:blocks.append(i)
 _shuffle(blocks,rng)
 var placed:int=0
 for block in blocks:
  if placed>=96:break
  var found:=Vector2i(-1,-1)
  var facing:=Vector2i.ZERO
  for attempt in 8:
   var p:=Vector2i(block%12*16+rng.randi_range(3,12),block/12*16+rng.randi_range(3,12))
   var i:int=p.y*N+p.x
   var dir:Vector2i=DIRS[rng.randi_range(0,3)]
   if mask[i] or land[i]>SOIL:continue
   if Vector2(p).distance_squared_to(Vector2(MID,MID))<484.0:continue
   if not _site_open(land,p,dir):continue
   found=p
   facing=dir
   if _by_cliff(land,p):break
  if found.x<0:continue
  var far:float=Vector2(found).distance_to(Vector2(MID,MID))
  var size:int=rng.randi_range(4,6)+mini(4,int(far/24.0))
  _vein(ore,land,mask,found,facing,placed%3+1,size,rng)
  placed+=1
 return ore
