extends RefCounted
# 城市边界、接网与视野数据，只由 world.gd 驱动；来源不变时不重算。
# 建城范围为沿可通地形连到的可建格；视野圆记为 Vector3i(中心x*2,中心y*2,半径*2)，按格心欧氏距离取格，全程整数。
# 市政厅外框半边长（28×28）；塔从占地外沿起最远 12 格，直行 10、斜行 14 计距。
const HALL_REACH:float=14.0
const RELAY_REACH:int=12
const STRAIGHT:int=10
const SLANT:int=14
const BUDGET:int=RELAY_REACH*STRAIGHT
# 市政厅只受外框限制，不限路程。
const UNBOUND:int=1<<20
# 视野圆须盖过供地范围，并多留至少 3 格柔雾。
const HALL_SIGHT:float=23.0
const RELAY_SIGHT:float=21.0
const PLAIN_SIGHT:float=6.0
const SIGHT_MARGIN:float=2.0
# 跨实例递增，换新世界后渲染端也不会撞上旧版本号。
static var serial:int=0
var n:int=0
var domain:PackedByteArray=PackedByteArray()
var sight:PackedByteArray=PackedByteArray()
var version:int=0
# 接网、在岗且有电的塔 ID -> true。
var live:Dictionary={}
var _key:PackedInt32Array=PackedInt32Array()
# 地形分类，以及外框 -> 供地格；均随 reset 清空。
var _soil:PackedByteArray=PackedByteArray()
var _zones:Dictionary={}
# 建筑 ID -> 视野圆；_count 为每格被多少个视野圆覆盖。
var _eyes:Dictionary={}
var _count:PackedInt32Array=PackedInt32Array()

func reset(size:int):
 n=size
 domain.resize(n*n);domain.fill(0)
 sight.resize(n*n);sight.fill(0)
 _count.resize(n*n);_count.fill(0)
 live.clear();_eyes.clear();_key.clear()
 _soil.clear();_zones.clear()
 _bump()

func explored()->PackedByteArray:
 return sight.compress(FileAccess.COMPRESSION_DEFLATE)

# 旧档没有探索记录，只保留现有建筑的视野。
func restore(size:int,old:Variant):
 reset(size)
 if not (old is PackedByteArray):return
 var pack:PackedByteArray=old
 if pack.is_empty():return
 var seen:PackedByteArray=pack.decompress(n*n,FileAccess.COMPRESSION_DEFLATE)
 if seen.size()!=n*n:return
 for i:int in seen.size():
  if seen[i]>0:sight[i]=1

func _bump():
 serial+=1
 version=serial

static func box(r:Rect2i,reach:float)->Rect2i:
 return Rect2i(r.get_center(),Vector2i.ZERO).grow(int(reach))

static func circle(r:Rect2i,radius:float)->Vector3i:
 var c:Vector2i=r.position*2+r.size
 return Vector3i(c.x,c.y,roundi(radius*2.0))

# 圆内每行的 [起始索引,结束索引)，依次平铺。
func spans(disk:Vector3i)->PackedInt32Array:
 var out:PackedInt32Array=PackedInt32Array()
 var top:int=maxi(0,floori((disk.y-disk.z)*.5)-1)
 var bottom:int=mini(n,ceili((disk.y+disk.z)*.5)+1)
 for y:int in range(top,bottom):
  var dy:int=2*y+1-disk.y
  var rest:int=disk.z*disk.z-dy*dy
  if rest<0:continue
  var half:int=floori(sqrt(float(rest)))
  var first:int=maxi(0,ceili((disk.x-half-1)*.5))
  var last:int=mini(n,floori((disk.x+half-1)*.5)+1)
  if first<last:
   out.append(y*n+first)
   out.append(y*n+last)
 return out

# 占地须全部落在格集内。
func holds(grid:PackedByteArray,r:Rect2i)->bool:
 if not Rect2i(0,0,n,n).encloses(r):return false
 for y:int in range(r.position.y,r.end.y):
  for x:int in range(r.position.x,r.end.x):
   if grid[y*n+x]==0:return false
 return true

func _mark(grid:PackedByteArray,cells:PackedInt32Array)->PackedByteArray:
 for i:int in cells:grid[i]=1
 return grid

# 地形整局不变，reset 后首次用到时生成：0 阻断，1 仅可透传（矿脉、入口），2 可建。
func survey(w):
 if _soil.size()==n*n:return
 var veins:PackedByteArray=w.ore
 _soil.resize(n*n)
 _soil.fill(0)
 for i:int in n*n:
  if w.buildable(i):_soil[i]=2 if veins[i]==0 else 1
 for i:int in w.entrances:
  if _soil[i]==2:_soil[i]=1

# 塔的供地格索引，升序，只读。临时预览不写入正式塔的缓存，预览和建成使用同一地形。
func coverage(w,r:Rect2i,preview:bool=false)->PackedInt32Array:
 survey(w)
 if not holds(_soil,r):return PackedInt32Array()
 var limit:Rect2i=r.grow(RELAY_REACH)
 if preview:return _spread(r,limit,BUDGET)
 return _saved(r,limit,BUDGET)

# 市政厅外框内沿可通地形连到的可建格，只读。
func precinct(w,r:Rect2i)->PackedInt32Array:
 survey(w)
 return _saved(r,box(r,HALL_REACH),UNBOUND)

func _saved(r:Rect2i,limit:Rect2i,budget:int)->PackedInt32Array:
 if not _zones.has(limit):_zones[limit]=_spread(r,limit,budget)
 var cells:PackedInt32Array=_zones[limit]
 return cells

# 从占地各格向八邻扩散，斜行要求两侧都通；窗口外圈恒为阻断，无须查界。
func _spread(r:Rect2i,limit:Rect2i,budget:int)->PackedInt32Array:
 var cut:Rect2i=limit.intersection(Rect2i(0,0,n,n))
 var wide:int=limit.size.x+2
 var corner:Vector2i=limit.position-Vector2i.ONE
 var open:PackedByteArray=PackedByteArray()
 open.resize(wide*(limit.size.y+2))
 open.fill(0)
 for y:int in range(cut.position.y,cut.end.y):
  var row:int=(y-corner.y)*wide-corner.x
  for x:int in range(cut.position.x,cut.end.x):
   var i:int=y*n+x
   open[row+x]=_soil[i]
 var cost:PackedInt32Array=PackedInt32Array()
 cost.resize(open.size())
 cost.fill(budget+1)
 var queue:PackedInt32Array=PackedInt32Array()
 for y:int in range(r.position.y,r.end.y):
  for x:int in range(r.position.x,r.end.x):
   var s:int=(y-corner.y)*wide+x-corner.x
   if open[s]==0:continue
   cost[s]=0
   queue.append(s)
 # 前四项直行，后四项斜行；斜行 k 的两侧为直行 k-4 与 (k-3)%4。
 var ways:PackedInt32Array=PackedInt32Array([1,wide,-1,-wide,wide+1,wide-1,-wide-1,1-wide])
 var head:int=0
 while head<queue.size():
  var at:int=queue[head]
  head+=1
  var base:int=cost[at]
  for k:int in 8:
   var to:int=at+ways[k]
   if open[to]==0:continue
   var sum:int=base+(STRAIGHT if k<4 else SLANT)
   if sum>=cost[to]:continue
   if k>=4 and (open[at+ways[k-4]]==0 or open[at+ways[(k-3)%4]]==0):continue
   cost[to]=sum
   queue.append(to)
 var out:PackedInt32Array=PackedInt32Array()
 for y:int in range(cut.position.y,cut.end.y):
  var row:int=(y-corner.y)*wide-corner.x
  for x:int in range(cut.position.x,cut.end.x):
   if open[row+x]==2 and cost[row+x]<=budget:out.append(y*n+x)
 return out

# hubs 为市政厅，crews 为按得电先后分批的完工有工人的塔；从市政厅逐级接通，孤岛不会自循环。
# quotas[j] 为第 j 批接完时通电塔的总数上限。
func link(w,hubs:Array,crews:Array,quotas:Array):
 var key:PackedInt32Array=PackedInt32Array()
 var count:int=0
 for list:Array in [hubs]+crews:
  count+=list.size()
  for b:Dictionary in list:
   var r:Rect2i=b.rect
   key.append(int(b.id))
   key.append(r.position.y*n+r.position.x)
  key.append(-1)
 for quota:int in quotas:key.append(clampi(quota,0,count))
 if key==_key:return
 _key=key
 live.clear()
 var next:PackedByteArray=PackedByteArray()
 next.resize(n*n)
 next.fill(0)
 for b:Dictionary in hubs:
  var r:Rect2i=b.rect
  next=_mark(next,precinct(w,r))
 var waiting:Array=[]
 for j:int in crews.size():
  var quota:int=quotas[j]
  waiting.append_array(crews[j])
  var grew:bool=true
  while grew and live.size()<quota:
   # 整级定下后再向外扩：上游先得电，同级按批次与建造先后。
   var level:Array=[]
   var rest:Array=[]
   for b:Dictionary in waiting:
    var r:Rect2i=b.rect
    if live.size()+level.size()<quota and holds(next,r):level.append(b)
    else:rest.append(b)
   for b:Dictionary in level:
    var r:Rect2i=b.rect
    live[int(b.id)]=true
    next=_mark(next,coverage(w,r))
   waiting=rest
   grew=not level.is_empty()
 if next!=domain:
  domain=next
  _bump()

func _reach(w,kind:String,id:int)->float:
 if kind=="hall":return HALL_SIGHT
 if live.has(id):return RELAY_SIGHT
 var attack:float=0.0
 match kind:
  "tower":attack=float(w.RANGE_TILES)
  "catapult":attack=float(w.CAT_RANGE)
  "machine":attack=float(w.MACHINE_RANGE)
  "tesla":attack=float(w.TESLA_RANGE)
 return maxf(PLAIN_SIGHT,attack+SIGHT_MARGIN)

# 只重画新增、移除或改变的视野圆；升级中的建筑保留视野。
func watch(w):
 var next:Dictionary={}
 var fresh:Array[Vector3i]=[]
 for b:Dictionary in w.lots.values():
  if w.building(b) and not b.get("upgrading",false):continue
  var id:int=b.id
  var kind:String=b.kind
  var r:Rect2i=b.rect
  var disk:Vector3i=circle(r,_reach(w,kind,id))
  next[id]=disk
  if _eyes.get(id,Vector3i.ZERO)!=disk:fresh.append(disk)
 # 先加后减，新旧圆重叠的格子不会被误判为变化。
 var changed:bool=false
 for disk:Vector3i in fresh:
  if _look(disk,1):changed=true
 for id:int in _eyes:
  var disk:Vector3i=_eyes[id]
  if next.get(id,Vector3i.ZERO)!=disk and _look(disk,-1):changed=true
 _eyes=next
 if changed:_bump()

func _look(disk:Vector3i,step:int)->bool:
 var changed:bool=false
 var edge:int=1 if step>0 else 0
 var rows:PackedInt32Array=spans(disk)
 for k:int in range(0,rows.size(),2):
  for i:int in range(rows[k],rows[k+1]):
   _count[i]+=step
   if _count[i]==edge:
    sight[i]=1+edge
    changed=true
 return changed
