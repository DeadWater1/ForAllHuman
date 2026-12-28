extends RefCounted
# 百日远征。所有日期从第 1 天 00 时起算，战斗与生产共用游戏时钟。
const MODE=4
const DAY_HOURS=24
const HOUR=2.5
const DAY=DAY_HOURS*HOUR
const DAYS=100
const DEADLINE=DAYS*DAY
const READY=3.0
const WARN=DAY
const MAX_PER_CELL=4
const TOWN=Vector2(96,96)
const NORTH=0
const WEST=1
const EAST=2
const SOUTH=3
const SIDE_NAMES=["北","西","东","南"]
const FRONTS=[Rect2i(87,6,18,14),Rect2i(6,87,14,18),Rect2i(172,87,14,18),Rect2i(87,172,18,14)]
# 日期、同时来袭面数和各兵种编成。每面最多 18 × 14 × 4 只。
const DATES=[11,20,29,38,46,54,62,69,76,82,88,93,97]
const WIDTHS=[1,1,1,1,1,2,2,2,2,3,3,3,4]
# 普通、快跑、胖子、女巫、呕吐、重甲。先介绍单一威胁，再引入混编和多向进攻。
const ROSTER=[
 [320,0,0,0,0,0],
 [433,47,0,0,0,0],
 [547,80,13,0,0,0],
 [645,108,26,0,21,0],
 [734,154,36,10,26,0],
 [918,204,46,16,36,0],
 [1044,270,70,20,46,30],
 [1140,348,90,28,62,52],
 [1230,440,116,38,78,78],
 [1317,537,150,51,99,96],
 [1428,669,192,69,123,129],
 [1572,777,228,87,147,159],
 [2080,1044,320,124,204,228]]
const ROUNDS=13
# 相对于首波的钟点偏移。每套时刻都保持波间间隔严格递减，终波在第 97 天上半日。
const HOURS=[
 [0,9,14,12,11,8,2,5,3,10,7,4,1],
 [0,5,6,1,10,12,11,13,8,7,3,4,2],
 [0,5,7,8,10,6,1,9,14,13,3,4,2],
 [0,7,5,2,12,10,4,9,11,8,1,6,3]]

static func schedule(seed_value:int)->Array[float]:
 var rng:=RandomNumberGenerator.new()
 rng.seed=hash("days:%d"%seed_value)
 var shift:=mini(9,rng.randi_range(1,11))
 var pattern:Array=HOURS[rng.randi_range(0,HOURS.size()-1)]
 var out:Array[float]=[]
 for i in ROUNDS:out.append(((DATES[i]-1)*DAY_HOURS+shift+pattern[i])*HOUR)
 return out

static func sides(seed_value:int,round_index:int)->Array[int]:
 var out:Array[int]=[]
 if round_index<0 or round_index>=ROUNDS:return out
 var order:Array[int]=[NORTH,WEST,EAST,SOUTH]
 var rng:=RandomNumberGenerator.new()
 rng.seed=hash("sides:%d"%seed_value)
 _shuffle(order,rng)
 # 首四波各试探一面。其后优先轮到此前受袭次数较少的一侧，不连续重复同一组合。
 var pressure:=[0,0,0,0]
 for stage in range(round_index+1):
  var previous:=out.duplicate()
  out.clear()
  if stage>=4:_shuffle(order,rng)
  for slot in WIDTHS[stage]:
   var best:=-1
   var low:=1000
   for side:int in order:
    if side in out:continue
    var cost:int=pressure[side]*2+int(side in previous)
    if slot==0 and side in previous:cost+=100
    if cost<low:
     best=side
     low=cost
   out.append(best)
   pressure[best]+=1
 return out

static func hours(at:float)->int:
 return floori(at/HOUR+.0000001)

static func label(at:float)->String:
 if at>=DEADLINE:return "第%d天 24时"%DAYS
 var sum:int=hours(at)
 return "第%d天 %02d时"%[sum/DAY_HOURS+1,sum%DAY_HOURS]

static func fronts(seed_value:int,round_index:int)->Array[Rect2i]:
 var out:Array[Rect2i]=[]
 for side:int in sides(seed_value,round_index):out.append(FRONTS[side])
 return out

static func count(round_index:int)->int:
 if round_index<0 or round_index>=ROUNDS:return 0
 var sum:int=0
 for n:int in ROSTER[round_index]:sum+=n
 return sum

static func approach(seed_value:int,round_index:int)->String:
 var names:=PackedStringArray()
 for side:int in sides(seed_value,round_index):names.append(SIDE_NAMES[side])
 match names.size():
  0:return ""
  1:return names[0]+"侧来袭"
  2:return "、".join(names)+"两侧夹击"
  3:return "、".join(names)+"三面夹击"
 return "四面合围"

static func title(seed_value:int,round_index:int)->String:
 var head:=approach(seed_value,round_index)
 var new_kinds:={1:"快跑",2:"胖子",3:"呕吐",4:"女巫",6:"重甲"}
 if new_kinds.has(round_index):head+=" · "+new_kinds[round_index]+"僵尸"
 return head

static func blocks(r:Rect2i)->bool:
 for area:Rect2i in FRONTS:
  if r.intersects(area):return true
 return false

static func _shuffle(list:Array[int],rng:RandomNumberGenerator):
 for i:int in range(list.size()-1,0,-1):
  var j:int=rng.randi_range(0,i)
  var held:int=list[i]
  list[i]=list[j];list[j]=held

# 先铺满每格一只，再铺其余各层；结果按离城由近到远排列。
static func _pick(world,area:Rect2i,need:int,rng:RandomNumberGenerator)->Array[int]:
 var land:PackedByteArray=world.land
 var occ:PackedInt32Array=world.occ
 var width:int=world.N
 var open:Array[int]=[]
 for y:int in range(area.position.y,area.end.y):
  for x:int in range(area.position.x,area.end.x):
   var i:int=y*width+x
   if land[i]<2 and occ[i]==0:open.append(i)
 # Keep the first waves together instead of scattering a thin line
 # across all 252 cells. The back ranks widen as the column grows.
 var out:Array[int]=[]
 var ranks:int=mini(open.size(),ceili(need/3.4))
 open.sort_custom(func(a:int,b:int)->bool:
  var mid:=Vector2(area.get_center())
  var da:=Vector2(a%width+.5,a/width+.5).distance_squared_to(mid)
  var db:=Vector2(b%width+.5,b/width+.5).distance_squared_to(mid)
  return da<db if da!=db else a<b)
 open.resize(ranks)
 for layer:int in MAX_PER_CELL:
  _shuffle(open,rng)
  for i:int in open:
   if out.size()>=need:break
   out.append(i)
 out.sort_custom(func(a:int,b:int)->bool:
  var da:float=Vector2(a%width+.5,a/width+.5).distance_squared_to(TOWN)
  var db:float=Vector2(b%width+.5,b/width+.5).distance_squared_to(TOWN)
  return da<db if da!=db else a<b)
 return out

# 胖子与重甲在最前排掩护，普通、快跑、女巫混编其后，呕吐僵尸压阵；按来袭面数平分兵力。
static func muster(world)->Dictionary:
 var seed_value:int=world.scenario_seed
 var round_index:int=world.round_id
 var rng:RandomNumberGenerator=RandomNumberGenerator.new()
 rng.seed=hash("muster:%d:%d"%[seed_value,round_index])
 var cells:PackedInt32Array=PackedInt32Array()
 var kinds:PackedInt32Array=PackedInt32Array()
 var areas:Array[Rect2i]=fronts(seed_value,round_index)
 var roster:Array=ROSTER[round_index]
 for k:int in areas.size():
  var quota:Array[int]=[]
  for n:int in roster:
   quota.append(n/areas.size()+(1 if k<n%areas.size() else 0))
  var mixed:Array[int]=[]
  for j:int in quota[0]:mixed.append(0)
  for j:int in quota[1]:mixed.append(1)
  for j:int in quota[3]:mixed.append(3)
  _shuffle(mixed,rng)
  var order:Array[int]=[]
  for j:int in quota[2]:order.append(2)
  for j:int in quota[5]:order.append(5)
  _shuffle(order,rng)
  order.append_array(mixed)
  for j:int in quota[4]:order.append(4)
  var picked:Array[int]=_pick(world,areas[k],order.size(),rng)
  for j:int in picked.size():
   cells.append(picked[j]);kinds.append(order[j])
 return {"cells":cells,"kinds":kinds}
