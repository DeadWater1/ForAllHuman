extends RefCounted
# Balance lives here. All times below use 20 Hz simulation ticks.
const WALKER_HP=100
const CLAW=10
const SWING_TICKS=30
const SHOT=25
const RANGE_TILES=7
const ATTACK_SLOTS=3
const HALF_STEP=12
const RADIUS_PERCENT=17
const MACHINE_RANGE=8.5
const TESLA_RANGE=6.0
const STRIDE=6 # x, y, facing, health, attack cooldown, odometer
# Catapult distances are in tiles, times in ticks. Damage fades to the edge.
const CAT_MIN=4.0
const CAT_RANGE=13.0
const CAT_RADIUS=1.6
const CAT_FLIGHT=32
const CAT_RELOAD=100
const CAT_DAMAGE=80
const CAT_EDGE_DAMAGE=40
const CAT_LINGER=14
# Minimum gap in tiles between a living walker's edge and a new footprint.
const BUILD_CLEARANCE=3.0
const Structures=preload("res://structures.gd")
const Campaign=preload("res://campaign.gd")
const Upgrades=preload("res://upgrades.gd")
const Network=preload("res://network.gd")
# 存档与调用方沿用的波次占位值，实际人数由 Campaign 决定。
const RAID=600
const TOWER_RELOAD=6
const TOWER_VOLLEY=8
const DIRS=[Vector2i.LEFT,Vector2i.RIGHT,Vector2i.UP,Vector2i.DOWN]
const N=192
const L=N*N
# Name, width, depth, harvest padding, mineral, cost, hit points
const TYPES={
 "hall":["市政厅",4,4,0,0,0,450],"house":["木头住宅",2,2,0,0,14,80],
 "farm":["农场",4,3,1,0,20,100],"lumber":["伐木场",2,2,2,0,18,90],
 "stone":["采石场",3,2,2,1,20,110],"iron":["钢铁厂",3,3,2,2,22,130],
 "coal":["煤矿厂",3,2,2,3,20,110],"wall":["木墙",1,1,0,0,3,160],
 "gate":["木城门",3,1,0,0,10,300],"tower":["哨塔",1,1,0,0,42,120],
 "catapult":["投石机",2,2,0,0,84,140],
 "stone_house":["石头住宅",2,2,0,0,30,200],"stone_wall":["石墙",1,1,0,0,6,400],
 "stone_gate":["石城门",3,1,0,0,20,700],"market":["市场",3,3,0,0,60,160],
 "generator":["发电机",2,2,0,0,50,120],"plant":["发电厂",3,3,0,0,110,200],
 "lab":["科技研究中心",3,3,0,0,120,160],"engineering":["工程研究中心",3,3,0,0,120,160],"hive":["巢都",3,3,0,0,80,300],
 "warehouse":["仓库",3,3,0,0,60,160],"machine":["机枪塔",2,2,0,0,150,220],"tesla":["放电塔",2,2,0,0,200,220],
 "relay":["蒸汽发电塔",2,2,0,0,45,150]}
# Resource, amount per cycle, cycle length in game seconds.
const OUTPUT={"hall":["金钱",16,25.0],"lumber":["木材",5,18.0],"stone":["石头",4,24.0],"iron":["铁",3,32.0],"coal":["煤",4,25.0]}
# 食物是容量而非库存：基础配给加上每座运作农场的供给。
const BASE_FOOD:int=16
const FARM_FOOD:int=16
# 玩家建造的工期，单位为游戏秒；市政厅只会预置。
const BUILD_SECONDS={
 "hall":0.0,"house":6.0,"farm":8.0,"lumber":6.0,"stone":8.0,"iron":10.0,"coal":8.0,
 "wall":2.0,"gate":4.0,"tower":6.0,"catapult":10.0,"stone_house":6.0,"stone_wall":2.0,
 "stone_gate":6.0,"market":10.0,"generator":8.0,"plant":14.0,"lab":16.0,"engineering":16.0,"hive":12.0,
 "warehouse":10.0,"machine":12.0,"tesla":14.0,"relay":8.0}
const TECH_PRICE={
 "farm":25,"engineering":40,"iron":30,"coal":30,"warehouse":35,"market":40,"stone_house":40,"plant":70,"hive":60,
 "stone_wall":35,"stone_gate":40,"catapult":50,"machine":80,"tesla":100}
const TECH_SECONDS={
 "farm":48.0,"engineering":72.0,"iron":56.0,"coal":60.0,"warehouse":60.0,"market":72.0,"stone_house":80.0,"plant":135.0,"hive":120.0,
 "stone_wall":60.0,"stone_gate":75.0,"catapult":100.0,"machine":155.0,"tesla":190.0}
# Random survival only: harvest grows with distance from the hall, in tiles.
const YIELD_KINDS=["farm","lumber","stone","iron","coal"]
const YIELD_CENTER=Vector2(96,96)
const YIELD_OUTER=24.0
const YIELD_REMOTE=48.0
const FOOD_PERCENT=[100,150,200]
const YIELD_PERCENT=[100,125,150]
# 完整采集区的资源格数决定是否多产一份，预览、结算、维护预算共用。
const RICH_TILES={"lumber":12,"stone":6,"iron":6,"coal":6}
const YIELD_NAMES=["近郊","外围","远郊"]
const STEP_SECONDS=.05
# Workers per building. Fixed upkeep is served first, then defence, then industry.
const JOBS={"hall":1,"house":1,"farm":2,"lumber":2,"stone":2,"iron":3,"coal":2,"wall":1,"gate":1,"tower":1,"catapult":2,"stone_house":1,"stone_wall":1,"stone_gate":1,"market":2,"generator":2,"plant":4,"lab":3,"engineering":3,"warehouse":2,"hive":2,"machine":2,"tesla":2,"relay":2}
const HALL_WORKERS=18
const HOUSE_RESIDENTS=4
const HOMES={"house":4,"stone_house":8,"hive":16}
# 除此以外的建筑开局即可建造；市政厅只会预置。
const RESEARCH_KINDS=["farm","engineering","iron","coal","warehouse","market","stone_house","plant","hive","stone_wall","stone_gate","catapult","machine","tesla"]
# 科技规则版本，随存档写入，读档时须一致。
const TECH_RULES:int=15
# 科技研究中心沿用旧 ID lab；每个课题只归属一类中心。
const LABS=["lab","engineering"]
const LAB_TOPICS={
 "lab":["farm","engineering","iron","coal","warehouse","market","stone_house","plant","hive"],
 "engineering":["stone_wall","stone_gate","catapult","machine","tesla"]}
const MARKET_RADIUS=8
const MARKET_FOOD_SAVING:int=20
const TRADE_MAX=9999
# 每单位现金价格：[买价,卖价]。
const PRICES={"wood":[3,1],"stone":[4,2],"iron":[8,4],"coal":[5,2]}
const MATERIAL_NAMES={"food":"食物","wood":"木材","stone":"石头","iron":"铁","coal":"煤"}
# 非现金建造需求；food 是住宅长期占用的容量，其余为一次性材料。
# 伐木场只收金钱，木料耗尽也能恢复供给；发电机和科技研究中心只用木石，不得需要铁。
# 先后：先用木石建发电机和科技研究中心，在科技中心解锁钢铁厂或市场取得铁，再建工程研究中心。
const MATERIALS={
 "house":{"food":4,"wood":4},"stone":{"wood":4},"tower":{"wood":4},
 "generator":{"wood":8,"stone":4},"lab":{"wood":12,"stone":8},"relay":{"wood":6,"stone":2},
 "farm":{"wood":6},"iron":{"wood":8,"stone":4},"coal":{"wood":6,"stone":4},"market":{"wood":8,"stone":4},
 "warehouse":{"wood":12,"stone":6},"stone_house":{"food":8,"wood":4,"stone":6},"hive":{"food":16,"stone":12,"iron":10},
 "plant":{"stone":12,"iron":12},"engineering":{"wood":12,"iron":8},
 "wall":{"wood":2},"gate":{"wood":6},"stone_wall":{"stone":2},"stone_gate":{"stone":6},
 "catapult":{"wood":8,"stone":4},"machine":{"stone":4,"iron":10},"tesla":{"stone":8,"iron":16}}
const DEFENCES=["tower","catapult","machine","tesla"]
const INDUSTRY=["farm","lumber","stone","iron","coal","market","generator","plant","lab","engineering","warehouse","relay"]
# 全城储备上限：基础值加上每座在岗仓库的增量；食物、工人、电力为供给制。
const STOCK_BASE={"cash":600,"wood":150,"stone":150,"coal":150,"iron":150}
const STOCK_BONUS={"cash":400,"wood":100,"stone":100,"coal":100,"iron":100}
# Repair price base for the hall, which has no build cost.
const HALL_REPAIR=120
const REPAIR_CLEARANCE=1.0
const REMOVE_CLEARANCE=.5
# Absorbs float drift so 200 steps of 0.05 s complete a 10 s cycle.
const CYCLE_SLACK=.000001
var land:PackedByteArray
var ore:PackedByteArray
# 1 marks water with a walkable orthogonal bank. Raw land stays untouched.
var shallow:PackedByteArray
var occ:PackedInt32Array
var claims:PackedInt32Array
# 仅供沙盒与旧测试显式关闭建造边界；接网、供电与视野照常计算。
var borders_enabled:bool=true
var net:Network=Network.new()
# 以下按 N*N 只读：domain 1 为可建范围；sight 0 未探索，1 曾探索，2 可见。
var domain:PackedByteArray:
 get:return net.domain
var sight:PackedByteArray:
 get:return net.sight
# 范围或视野变化时递增。
var vision_version:int:
 get:return net.version
var lots:Dictionary={}
var entrances:Array=[]
var uid:=0
var cash:=192
var food:int=0
# food 为可用余量，可为负；food_cap 为总量；food_base 为不依赖农场的配给。
var food_cap:int=0
var food_base:int=0
var wood:int=0
var stone:int=0
var iron:int=0
var coal:int=0
# 已完工且在岗的仓库数，由 _assign_staff 刷新，不入档。
var depots:int=0
# 最近一次主动拆除因超限未入库的部分。
var spilled:Dictionary={}
var power_used:int=0
var power_cap:int=0
# 全部未停工用电建筑的需求，含在建与缺电待恢复者，不含断网的塔。
var power_demand:int=0
# 研究按中心类别共享， elapsed 为唯一时钟。界面消息不写入快照。
var studies:Dictionary={}
var completed_research:Array[String]=[]
var unlocked:Dictionary={}
var seed_id:=1847
var front:Rect2i:
 get:return round_fronts()[0] if has_raid() else Rect2i()
var map_mode:int=Campaign.MODE
var scenario_seed:int=1847
var biome:int=0
var city_name:String=""
var round_id:int=0
# 日历时钟与本波开战时刻，均为自开局起的游戏秒；时钟只由 produce 推进。
var clock:float=0.0
var raid_at:float=0.0
var calendar:Array[float]=[]
# 距迎战倒数开始的秒数，由日程推算；写入即改期。
var next_wave_in:float:
 get:
  var left:float=raid_at-clock-(Campaign.READY if has_raid() else 0.0)
  return left if left>CYCLE_SLACK else 0.0
 set(value):raid_at=clock+Campaign.READY+maxf(0.0,value)
var prior_kills:int=0
# 此前各波隔绝退出的总数，本波为 isolated。
var prior_isolated:int=0
var unit_kinds:PackedByteArray=PackedByteArray()
var sim:ValleySiege
# 野外群体不占用波次数。只有受到惊扰的个体需要进入 20 Hz 战斗。
const SCENT=7
const PATROL_STRIDE=7 # x、y、朝向、编号、行程、是否移动、种类
var skirmish:=false
var wild_joined:=0
# 仅存交战序号与原巡游编号的对应关系，让服装、身高和步态在接敌时保持连贯。
var patrol_looks:Dictionary={}
var _wild_dirty:=true
var units:=PackedFloat32Array()
var last_units:=PackedFloat32Array()
var tick:=0
var lost:=false
var kills:=0
var deaths:Array=[]
var fire:Array=[]
# [launch tick, origin, impact, source id], kept until 14 ticks after landing.
var rocks:Array=[]
var fallen:Array=[]
var wave:int=RAID
# 崩塌仅是短暂视觉记录，不占地；两个数组始终同序。
const RUBBLE_TICKS=50
var rubble:Array=[]
var rubble_ticks:Array=[]
var total:=0
var peak:=0
var field_us:=0
var changes:Array=[]
var combat_log:Array=[]
var workers:int=0
var available:int=0
var shortage:int=0
var unstaffed_ticks:int=0
var infected:int=0
# Walkers that left because no building was reachable. Included in kills, so
# total==kills+living still holds; combat kills are kills-isolated.
var isolated:int=0
# {"cells":PackedInt32Array,"left":int}; cells stay reserved until empty.
var pending_infection:Array=[]
# [tick, x, y, residents] for every house destroyed in battle.
var infection_log:Array=[]
var _seeding:=false
# 营业市场 ID -> 覆盖住宅已省食物；随用工结算刷新，不入档，供界面直接读取。
var market_saved:Dictionary={}
# 最近一次升级成功的建筑 ID。
var last_upgrade_id:int=0

static func idx(p:Vector2i)->int:return p.y*N+p.x
static func cell(i:int)->Vector2i:return Vector2i(i%N,i/N)
static func tiles(r:Rect2i)->PackedInt32Array:
 var a:=PackedInt32Array()
 for y in range(r.position.y,r.end.y):
  for x in range(r.position.x,r.end.x):a.append(y*N+x)
 return a
static func shape(kind:String,turn:int)->Vector2i:
 var spec:Array=TYPES[kind]
 if Structures.rotates(kind) and turn==1:return Vector2i(spec[2],spec[1])
 return Vector2i(spec[1],spec[2])
static func zone(kind:String,r:Rect2i)->Rect2i:
 var pad:int=TYPES[kind][3]
 return r.grow(pad).intersection(Rect2i(0,0,N,N)) if pad else Rect2i()

# 参数仅为兼容旧调用而保留，始终按新远征开局。
func setup(_mode:int=Campaign.MODE,_count:int=RAID):
 wave=RAID
 map_mode=Campaign.MODE
 calendar=Campaign.schedule(scenario_seed)
 round_id=0;clock=0.0;raid_at=calendar[0];prior_kills=0;unit_kinds.clear()
 seed_id=scenario_seed
 var data:Dictionary=_survival_data()
 land=PackedByteArray(data.land)
 ore=PackedByteArray(data.mineral)
 shallow=shore(land)
 occ.resize(L);claims.resize(L);occ.fill(0);claims.fill(0)
 net.reset(N)
 lots.clear();entrances.clear();uid=0;cash=192
 food_base=BASE_FOOD;food_cap=BASE_FOOD;food=BASE_FOOD
 # 仅新远征的开局库存；读档由 load_state 按存档覆盖。
 wood=24;stone=12;iron=0;coal=0
 power_used=0;power_cap=0;power_demand=0
 unlocked.clear();completed_research.clear()
 studies.clear()
 for lab:String in LABS:studies[lab]={"topic":"","elapsed":0.0}
 changes.clear();combat_log.clear();rubble.clear();rubble_ticks.clear();fallen.clear();fire.clear();rocks.clear();deaths.clear()
 units.clear();last_units.clear();lost=false;tick=0;kills=0;total=0;peak=0
 last_upgrade_id=0
 infected=0;isolated=0;prior_isolated=0;unstaffed_ticks=0;pending_infection.clear();infection_log.clear()
 _seeding=true
 for route in data.routes:entrances.append(int(route.start))
 for b in data.buildings:
  place(b.id,Vector2i(b.x,b.y),int(b.turn),true)
 sim=ValleySiege.new()
 skirmish=false;wild_joined=0;_wild_dirty=true;patrol_looks.clear()
 var excluded:=PackedInt32Array()
 for area:Rect2i in Campaign.FRONTS:
  excluded.append_array(PackedInt32Array([area.position.x,area.position.y,area.size.x,area.size.y]))
 sim.wild_seed(navigation_land(),excluded,scenario_seed,int(Network.HALL_SIGHT))
 _seeding=false
 _assign_staff()

# 塔是否完工、在岗、有电并逐级连到市政厅。
func in_grid(id:int)->bool:
 return net.live.has(id)

# 建造范围的唯一判断，须先于地形、占用和预算，避免探测雾外敌人。
func border_problem(r:Rect2i,free:bool=false)->String:
 if not Rect2i(0,0,N,N).encloses(r):return "超出地图边界"
 if free or not borders_enabled or net.holds(net.domain,r):return ""
 # 地形常显，敌情仍受视野限制。
 for i:int in tiles(r):
  var why:String=land_problem(i)
  if why!="":return why
 return "超出城市边界 · 接网的蒸汽发电塔可扩展范围"

# 占地内没有未接网的可建格；仅受地形阻挡时仍算城内，便于逐格提示。
func within_border(r:Rect2i)->bool:
 if not Rect2i(0,0,N,N).encloses(r):return false
 for i:int in tiles(r):
  if net.domain[i]==0 and land_problem(i)=="":return false
 return true

func job_switchable(kind:String)->bool:
 return DEFENCES.has(kind) or INDUSTRY.has(kind)

# Recounts labour. Returns true when any building starts or stops.
# b.bill=距下次付费秒数，b.owed=欠费，b.halt=停运原因；均随 lot 存档。
const UPKEEP_SECONDS=10.0
const PLANT_COAL=2
const CATAPULT_STONE=2
const GENERATOR_POWER=3
const PLANT_POWER=12
# 蒸汽塔不产电；此常量仅为兼容外部读取而保留。
const RELAY_POWER=0
const OFF_GRID="未接入市政厅电网"
# 需求未给出 machine/tesla 耗电，暂取 1 和 3，只需改这里。
# 开局核算：伐木 18+发电机 50+科技中心 120=188 金，占工 7，在开局 192 金、18 工人内；
# 石料 4+8=12 恰为开局库存，木料 8+12=20 在开局 24 木内，全程不需要铁。
# 也可先建 4 间木屋和采石场，共 76 金、20 木；之后木料由只收金的伐木场持续补给。
# 单台发电机供 3 电，科技中心耗 2，可独立研究；采石场只需 20 金、4 木，后续石料不会断供。
const POWER_NEED={"machine":1,"tesla":3,"lab":2,"engineering":2,"relay":1}
# b.reserve=放电塔备战期已蓄电秒数，随 lot 存档；战中以原生进度为准。
const COIL_SECONDS:float=ValleySiege.COIL_RELOAD*STEP_SECONDS
const RESEARCH_GOAL=100

func _assign_staff()->bool:
 var changed:bool=false
 var demand:int=0
 var queues:Array=[[],[],[],[]]
 var guards:Array=[]
 var users:Array=[]
 var hubs:Array=[]
 # towers 为全部启用的塔；crews 为其中有工人的：[运行中或刚完工, 重新接网]。
 var towers:Array=[]
 var crews:Array=[[],[]]
 workers=0
 power_cap=0
 power_used=0
 power_demand=0
 for b:Dictionary in lots.values():
  var kind:String=b.kind
  if building(b):
   # 在建只做预留：住宅不占工，其余排在全部已完工建筑之后。
   if _set_run(b,"施工中"):changed=true
   power_demand+=int(POWER_NEED.get(kind,0))
   # 升级中的建筑沿用旧住户与原工位，不排到新建工地之后。
   var raised:bool=b.get("upgrading",false)
   if raised and HOMES.has(kind):workers+=clampi(int(b.get("residents",0)),0,home_capacity(b))
   if raised or not HOMES.has(kind):
    demand+=int(JOBS[kind])
    queues[0 if raised else 3].append(b)
   continue
  if kind=="hall":
   workers+=HALL_WORKERS
   hubs.append(b)
  elif HOMES.has(kind):workers+=clampi(int(b.get("residents",0)),0,home_capacity(b))
  # 投石机停工也要付维护费。
  if kind=="catapult":_pay_upkeep(b)
  if b.disabled:
   if kind=="plant":b.owed=false
   if _set_run(b,"已停工"):changed=true
   continue
  demand+=int(JOBS[kind])
  # 塔的需求待接网后再计，断网的不占电。
  if kind=="relay":towers.append(b)
  else:power_demand+=int(POWER_NEED.get(kind,0))
  var rank:int=1 if DEFENCES.has(kind) else (2 if INDUSTRY.has(kind) else 0)
  queues[rank].append(b)
 var left:int=workers
 for list:Array in queues:
  for b:Dictionary in list:
   var kind:String=b.kind
   var need:int=JOBS[kind]
   if building(b):
    left=maxi(0,left-need)
    if POWER_NEED.has(kind):users.append(b)
    continue
   var why:String=""
   if left<need:
    why="缺少工人"
    if kind=="plant":b.owed=false
   else:
    left-=need
    if kind=="relay":
     # 刚完工的塔沿用施工预留，与运行中的塔同批。
     var held:bool=b.staffed or str(b.get("halt",""))=="施工中"
     crews[0 if held else 1].append(b)
     continue
    if POWER_NEED.has(kind):
     if DEFENCES.has(kind):guards.append(b)
     else:users.append(b)
     continue
    if kind=="generator":power_cap+=GENERATOR_POWER
    elif kind=="plant":
     if _pay_upkeep(b):power_cap+=PLANT_POWER
     else:why="缺少煤炭"
    elif kind=="catapult" and b.owed:why="缺少石头"
   if _set_run(b,why):changed=true
 # 供电次序：防御、运行中的塔（上游优先）、研究中心、在建预留。
 # 重新接网的塔只用余电，不抢已有需求；塔不产电，分配不会循环。
 if _feed(guards):changed=true
 var tower_load:int=int(POWER_NEED["relay"])
 net.link(self,hubs,crews,[(power_cap-power_used)/tower_load,(power_cap-power_demand)/tower_load])
 power_used+=net.live.size()*tower_load
 for b:Dictionary in towers:
  var r:Rect2i=b.rect
  if net.holds(net.domain,r):power_demand+=tower_load
 # 停运的塔保留工人，但不扩地也不散雾。
 for list:Array in crews:
  for b:Dictionary in list:
   var r:Rect2i=b.rect
   var why:String=""
   if not in_grid(int(b.id)):why="缺少电力" if net.holds(net.domain,r) else OFF_GRID
   if _set_run(b,why):changed=true
 net.watch(self)
 _wild_dirty=true
 if _feed(users):changed=true
 # Idle hands, even in a shortage. Using them never displaces a staffed crew.
 available=left
 shortage=maxi(0,demand-workers)
 depots=0
 for b:Dictionary in lots.values():
  if b.kind=="warehouse" and b.staffed:depots+=1
 _settle_food()
 return changed

# 按序配电，电量不够的停运；在建只占预留，不改运行状态。
func _feed(list:Array)->bool:
 var changed:bool=false
 for b:Dictionary in list:
  var load_need:int=int(POWER_NEED[b.kind])
  var powered:bool=power_used+load_need<=power_cap
  if powered:power_used+=load_need
  if not building(b) and _set_run(b,"" if powered else "缺少电力"):changed=true
 return changed

func _set_run(b:Dictionary,why:String)->bool:
 var on:bool=why==""
 var was:bool=b.staffed
 b.staffed=on
 b.halt=why
 if not on:b.erase("reserve")
 return was!=on

# 到期才扣费并续期，未到期重复调用不扣。返回是否已付清。
# 电厂先付煤后发电，停机时剩余时间冻结；投石机建成 10 秒后首次付费。
func _pay_upkeep(b:Dictionary)->bool:
 var kind:String=b.kind
 var fuel:bool=kind=="plant"
 var due:float=float(b.get("bill",0.0 if fuel else UPKEEP_SECONDS))
 if due<=CYCLE_SLACK:
  var price:int=PLANT_COAL if fuel else CATAPULT_STONE
  var stock:int=coal if fuel else stone
  if stock<price:
   b.bill=0.0
   b.owed=true
   return false
  if fuel:coal-=price
  else:stone-=price
  due+=UPKEEP_SECONDS
 b.bill=due
 b.owed=false
 return true

# 空字符串表示正常运作，否则为停运原因。
func status(b:Dictionary)->String:
 if building(b):return "施工中"
 if b.get("disabled",false):return "已停工"
 if b.get("staffed",false):return ""
 return str(b.get("halt","缺少工人"))

# b.build 为剩余施工秒数，缺省视为完工。
func building(b:Dictionary)->bool:
 return float(b.get("build",0.0))>0.0

func build_left(b:Dictionary)->float:
 return maxf(0.0,float(b.get("build",0.0)))

func build_ratio(b:Dictionary)->float:
 var full:float=float(BUILD_SECONDS[b.kind])
 if full<=0.0:return 1.0
 return clampf(1.0-build_left(b)/full,0.0,1.0)

# 可供新建筑预留的电力；待恢复供电的旧建筑也算占用，避免被抢电。
func power_left()->int:
 return maxi(0,power_cap-power_demand)

func power_problem(kind:String)->String:
 var need:int=int(POWER_NEED.get(kind,0))
 if need<=power_left():return ""
 return "电力不足 · 需要 %d，可用 %d"%[need,power_left()]

# 课题所需的研究中心类别，未知课题返回 ""。
static func research_lab(kind:String)->String:
 for lab:String in LABS:
  var topics:Array=LAB_TOPICS[lab]
  if topics.has(kind):return lab
 return ""

# 未解锁提示，仅用于 RESEARCH_KINDS 内的项目。
static func research_need(kind:String)->String:
 return "需要先在%s研究%s"%[str(TYPES[research_lab(kind)][0]),str(TYPES[kind][0])]

func is_unlocked(kind:String)->bool:
 return not RESEARCH_KINDS.has(kind) or unlocked.has(kind)

func topic_for(lab:String)->String:
 return studies[lab].topic if studies.has(lab) else ""

func elapsed_for(lab:String)->float:
 return studies[lab].elapsed if studies.has(lab) else 0.0

func progress_for(lab:String)->int:
 var topic:=topic_for(lab)
 if topic=="":return 0
 return clampi(floori(elapsed_for(lab)*RESEARCH_GOAL/float(TECH_SECONDS[topic])+CYCLE_SLACK),0,RESEARCH_GOAL)

func researching(kind:String)->bool:
 return kind!="" and topic_for(research_lab(kind))==kind

# 同类中心共享一个付费课题，其他类别可独立开题。
func start_research(id:int,kind:String)->String:
 if lost:return "战斗已结束"
 if not lots.has(id):return "建筑不存在"
 var b:Dictionary=lots[id]
 if not LABS.has(b.kind):return "该建筑不是研究中心"
 if not RESEARCH_KINDS.has(kind):return "没有这个研究项目"
 if is_unlocked(kind):return "%s已完成研究"%str(TYPES[kind][0])
 var host:String=research_lab(kind)
 if b.kind!=host:return "%s须在%s研究"%[str(TYPES[kind][0]),str(TYPES[host][0])]
 var topic:=topic_for(host)
 if topic!="":return "正在研究%s，完成后才能开始新项目"%str(TYPES[topic][0])
 var why:String=status(b)
 if why!="":return "%s未运行 · %s"%[str(TYPES[host][0]),why]
 var price:int=int(TECH_PRICE[kind])
 if cash<price:return "研究资金不足 · 需要 %d"%price
 cash-=price
 studies[host]={"topic":kind,"elapsed":0.0}
 return ""

func _advance_research(host:String,span:float):
 var slot:Dictionary=studies[host]
 var topic:String=slot.topic
 if topic=="":return
 slot.elapsed+=span
 if slot.elapsed>=float(TECH_SECONDS[topic])-CYCLE_SLACK:
  unlocked[topic]=true
  completed_research.append(topic)
  slot.topic=""
  slot.elapsed=0.0

# 每 UPKEEP_SECONDS 秒的平均净石料，保留小数：运作中的采石场产量减去全部投石机维护。
func stone_rate()->float:
 var rate:float=0.0
 for b:Dictionary in lots.values():
  var kind:String=b.kind
  if building(b):continue
  if kind=="catapult":rate-=float(CATAPULT_STONE)
  elif kind=="stone" and b.staffed:
   var period:float=OUTPUT[kind][2]
   rate+=float(output_amount(kind,b.rect))*UPKEEP_SECONDS/period
 return rate

# 界面共用的平均净石料文本，例如 +2.5/10秒。
func stone_pace()->String:
 return "%+.1f/%d秒"%[stone_rate(),int(UPKEEP_SECONDS)]

# Call after editing b.residents or b.disabled directly.
func restaff():
 if _assign_staff():_sync_staff()

# Top-left tile per staffed building of this kind, -1 for all other IDs.
func _posts(kind:String)->PackedInt32Array:
 var out:=PackedInt32Array()
 out.resize(uid+1);out.fill(-1)
 for b:Dictionary in lots.values():
  if b.kind!=kind or not b.staffed:continue
  var r:Rect2i=b.rect
  out[int(b.id)]=idx(r.position)
 return out

# Updates weapons only; the native path field is left alone.
func _sync_staff():
 if total<=0:return
 sim.sync_towers(_posts("tower"))
 sim.sync_catapults(_posts("catapult"))
 sim.sync_industrial(_posts("machine"),_posts("tesla"))

# Houses bring their own workers, so they can always end a shortage.
func labor_problem(kind:String,count:int=1)->String:
 if HOMES.has(kind):return ""
 var need:int=int(JOBS[kind])*count
 if available>=need:return ""
 return "劳力不足 · 需要 %d 人，可用 %d 人"%[need,available]

func toggle_job(id:int)->String:
 if lost:return "战斗已结束"
 if not lots.has(id):return "建筑不存在"
 var b:Dictionary=lots[id]
 if not job_switchable(b.kind):return "该建筑不能停工"
 if building(b):return "施工中，完工后才能停工"
 if b.disabled:
  var problem:String=power_problem(b.kind)
  if problem=="":problem=labor_problem(b.kind)
  if problem!="":return problem
 b.disabled=not b.disabled
 changes.append(["disable" if b.disabled else "enable",id,tick])
 restaff()
 return ""

# 护甲上限为耐久的百分比，住宅与墙门没有护甲；结算由原生模块负责。
const ARMOR_PERCENT:int=25
const UNARMORED=["wall","stone_wall","gate","stone_gate"]

func armor_max(kind:String)->int:
 if HOMES.has(kind) or UNARMORED.has(kind):return 0
 return floori(int(TYPES[kind][6])*ARMOR_PERCENT/100.0)

# 当前护甲，缺省视为满甲。
func armor_of(b:Dictionary)->int:
 var cap:int=armor_max(b.kind)
 return clampi(int(b.get("armor",cap)),0,cap)

# 耐久与护甲缺口之和。
func missing_points(b:Dictionary)->int:
 return maxi(0,int(TYPES[b.kind][6])-int(b.hp))+armor_max(b.kind)-armor_of(b)

func needs_repair(b:Dictionary)->bool:
 return missing_points(b)>0

func _armor_table()->PackedInt32Array:
 var out:=PackedInt32Array()
 out.resize(uid+1);out.fill(0)
 for b:Dictionary in lots.values():out[int(b.id)]=armor_of(b)
 return out

# 护甲与耐久每点同价，总价不超过新建价。
func repair_cost(b:Dictionary)->int:
 var spec:Array=TYPES[b.kind]
 var full:int=spec[6]
 var missing:int=missing_points(b)
 if missing==0:return 0
 var price:int=HALL_REPAIR if b.kind=="hall" else int(spec[5])
 return clampi(ceili(float(price)*missing/full),1,price)

func repair(id:int)->String:
 if lost:return "战斗已结束"
 if not lots.has(id):return "建筑不存在"
 var b:Dictionary=lots[id]
 var price:int=repair_cost(b)
 if price==0:return "建筑完好，无需维修"
 var r:Rect2i=b.rect
 if (total>0 and sim.unit_near(r,REPAIR_CLEARANCE)) or patrol_near(r,REPAIR_CLEARANCE):return "僵尸贴近，无法维修"
 if cash<price:return "维修资金不足 · 需要 %d"%price
 cash-=price
 changes.append(["repair",id,tick])
 b.hp=int(TYPES[b.kind][6])
 b.armor=armor_max(b.kind)
 if total>0:configure(true)
 return ""

func removal_problem(id:int)->String:
 if not lots.has(id):return "建筑不存在"
 if id==1:return "市政厅不可拆除"
 var b:Dictionary=lots[id]
 var r:Rect2i=b.rect
 if HOMES.has(b.kind) and ((total>0 and sim.unit_near(r,REMOVE_CLEARANCE)) or patrol_near(r,REMOVE_CLEARANCE)):
  return "僵尸贴身，住宅无法拆除"
 return ""

func infection_reserved(i:int)->bool:
 for e:Dictionary in pending_infection:
  if e.cells.has(i):return true
 return false

func _infect(b:Dictionary):
 if not HOMES.has(b.kind):return
 var n:int=clampi(int(b.residents),0,home_capacity(b))
 var r:Rect2i=b.rect
 infection_log.append([tick,r.position.x,r.position.y,n])
 if n==0:return
 infected+=n
 pending_infection.append({"cells":tiles(r),"left":n})

# One attempt per cell and tick; crowded cells wait for the next tick. Cut-off
# residents still convert in place, then the native step retires them.
func _spawn_pending()->bool:
 if lost or total<=0:return false
 var born:=false
 for j in range(pending_infection.size()-1,-1,-1):
  var e:Dictionary=pending_infection[j]
  var left:int=e.left
  for i:int in e.cells:
   if left<=0:break
   if sim.spawn_infected(i):
    left-=1;total+=1;born=true
  e.left=left
  if left<=0:pending_infection.remove_at(j)
 return born

# Call after any native spawn. New walkers start with equal old/new positions.
func sync_units():
 units=sim.snapshot()
 if last_units.size()>units.size():
  last_units=units.duplicate()
 elif last_units.size()<units.size():
  last_units=last_units.duplicate()
  last_units.append_array(units.slice(last_units.size()))

func has_raid()->bool:
 return round_id<Campaign.ROUNDS

func survived()->bool:
 return not lost and clock>=Campaign.DEADLINE-CYCLE_SLACK and lots.has(1) and lots[1].hp>0

# 交战中继续按日历预告下一波。出兵时不重置仍在运转的战场。
func next_alert()->bool:
 return not skirmish and not last_round() and calendar[round_id+1]-clock<=Campaign.WARN+CYCLE_SLACK

func reinforcement_due()->bool:
 return not skirmish and not last_round() and calendar[round_id+1]-clock<=CYCLE_SLACK

func round_title()->String:
 return Campaign.title(scenario_seed,round_id)

func day_label()->String:
 return Campaign.label(clock)

# 下一波实际开战时刻。
func raid_label()->String:
 return Campaign.label(raid_at)

# 来袭方向是否已揭晓。
func warned()->bool:
 return has_raid() and raid_at-clock<=Campaign.WARN+CYCLE_SLACK

# 开始迎战倒数：只调整当前波，后续仍遵守日历。
func call_raid():
 if has_raid():raid_at=clock+Campaign.READY

func round_count()->int:
 return Campaign.count(round_id)

func round_fronts()->Array[Rect2i]:
 return Campaign.fronts(scenario_seed,round_id)

# 四个来袭区始终禁建。
func raid_cell(p:Vector2i)->bool:
 return Campaign.blocks(Rect2i(p,Vector2i.ONE))

func last_round()->bool:
 return round_id>=Campaign.ROUNDS-1

# 动态读取，感染模块尚未合并时视为没有待转化者。
func infection_clear()->bool:
 var pending:Variant=get("pending_infection")
 if pending is Array:
  var list:Array=pending
  return list.is_empty()
 return true

# 仅供显示：扣除隔绝退出者。清场判断仍用 kills。
func slain()->int:return maxi(0,kills-isolated)
func total_slain()->int:return maxi(0,prior_kills-prior_isolated)+slain()

func wave_cleared()->bool:
 return kills==total and rocks.is_empty() and infection_clear()

func _refresh_kinds():
 var raw:PackedInt32Array=sim.kinds()
 unit_kinds.resize(raw.size())
 for i:int in raw.size():unit_kinds[i]=raw[i]

# 只清战斗状态；布局、耐久、库存、死亡与感染统计以及 tick 都延续。
# 换波或存档前把原生蓄电写回 lots。
func _keep_coils():
 if total<=0:return
 for b:Dictionary in lots.values():
  if b.kind=="tesla":b.reserve=sim.coil_charge(int(b.id))*STEP_SECONDS

func _advance_calendar():
 round_id+=1
 raid_at=calendar[round_id] if has_raid() else Campaign.DEADLINE

# 施工、供电或视野变动后才重算附近可惊动及可能看见的巡游路线。
func _watch_wild():
 if not _wild_dirty:return
 _wild_dirty=false
 var sites:=PackedInt32Array()
 for b:Dictionary in lots.values():
  var r:Rect2i=b.rect
  var reach:=0.0
  if b.staffed and not building(b):
   match b.kind:
    "catapult":reach=CAT_RANGE
    "tower":reach=RANGE_TILES
    "machine":reach=MACHINE_RANGE
    "tesla":reach=TESLA_RANGE
  sites.append_array(PackedInt32Array([r.position.x,r.position.y,r.size.x,r.size.y,roundi(reach*10)]))
 sim.wild_survey(sight,sites,SCENT)

# 返回在视野边界有活动的路线，最终可见性由主画面和小地图共用的雾判定。
func patrols()->PackedFloat32Array:
 _watch_wild()
 return sim.wild_view(clock,false)

func patrol_near(r:Rect2i,gap:float)->bool:
 return not _seeding and borders_enabled and sim.wild_near(r,gap,clock)

func disturbed()->bool:
 _watch_wild()
 return sim.wild_alarm(clock)

func _wake(marching:bool)->int:
 _watch_wild()
 var arrivals:=sim.wild_join(clock,marching)
 var added:=arrivals.size()
 if added>0:
  for j in added:patrol_looks[(total+j)*STRIDE]=arrivals[j]*STRIDE
  total+=added
  wild_joined+=added
  _refresh_kinds()
  sync_units()
 return added

func begin_skirmish()->bool:
 if total>0 or lost or not disturbed():return false
 configure()
 skirmish=_wake(false)>0
 return skirmish

func next_round():
 if not skirmish:_advance_calendar()
 skirmish=false
 _keep_coils()
 prior_kills+=kills
 prior_isolated+=isolated;isolated=0
 # configure 在下次接敌时仅清除战场，常驻野外群体跨波保留。
 units.clear();last_units.clear();unit_kinds.clear();patrol_looks.clear()
 total=0;kills=0;peak=0
 fire.clear();rocks.clear();fallen.clear();combat_log.clear()
 rubble.clear();rubble_ticks.clear()
 for b:Dictionary in lots.values():b.flash=tick-100

func _survival_data()->Dictionary:
 var made:Dictionary=preload("res://survival_map.gd").generate(scenario_seed,biome)
 var routes:Array=[]
 for start:int in made.entrances:routes.append({"start":start})
 return {"land":made.land,"mineral":made.ore,"routes":routes,
  "buildings":[{"id":"hall","x":94,"y":94,"turn":0}]}

# The 4 bits are -X,+X,-Y,+Y. A gate accepts connections only at its end caps.
func links(p:Vector2i)->int:
 var mask:=0
 for j in 4:
  var at:Vector2i=p+DIRS[j]
  if not Rect2i(0,0,N,N).has_point(at):continue
  var id:=occ[idx(at)]
  if not id:continue
  var b:Dictionary=lots[id]
  if Structures.connects(b.kind,b.turn,j):mask|=1<<j
 return mask

static func shore(source:PackedByteArray)->PackedByteArray:
 var out:=PackedByteArray()
 out.resize(L)
 out.fill(0)
 for i in L:
  if source[i]!=4:continue
  for d:Vector2i in DIRS:
   var v:Vector2i=cell(i)+d
   if Rect2i(0,0,N,N).has_point(v) and source[idx(v)]<2:
    out[i]=1
    break
 return out

# Shallows are open ground for walkers; every other terrain value is raw.
func navigation_land()->PackedByteArray:
 var out:PackedByteArray=land.duplicate()
 var i:int=shallow.find(1)
 while i>=0:
  if out[i]==4:out[i]=0
  i=shallow.find(1,i+1)
 return out

func buildable(i:int)->bool:
 return land[i]<2 or (land[i]==4 and shallow[i]==1)

# Only the four orthogonal neighbours count; diagonal contact never does.
func beside_resource(kind:String,p:Vector2i)->bool:
 var mineral:int=TYPES[kind][4]
 for d:Vector2i in DIRS:
  var v:Vector2i=p+d
  if not Rect2i(0,0,N,N).has_point(v):continue
  var j:int=idx(v)
  if kind=="lumber" and land[j]==2:return true
  if mineral>0 and ore[j]==mineral:return true
 return false

# 只看固定地形，不涉及占用与尸群。
func land_problem(i:int)->String:
 if i in entrances:return "来袭入口不可占用"
 if not buildable(i):
  if land[i]==2:return "森林不可建造"
  if land[i]==3:return "山脊不可建造"
  return "深水不可建造，仅岸边一格浅水可建"
 if ore[i]:return "矿脉上不可建造，矿场须紧贴矿脉外侧"
 return ""

func tile_problem(_kind:String,i:int,ignore:int=0)->String:
 var fixed:String=land_problem(i)
 if fixed!="":return fixed
 if occ[i] and occ[i]!=ignore:return "地块已占用"
 if infection_reserved(i):return "感染者即将出现，暂不可建造"
 if (total>0 and sim.occupied_by_unit(i)) or patrol_near(Rect2i(cell(i),Vector2i.ONE),0):return "尸群占据地块，无法施工"
 return ""

# 发电厂与住宅、发电厂之间须留一格，斜角相接也算紧贴；只查外圈地块。
func spacing_problem(kind:String,r:Rect2i)->String:
 var plant:bool=kind=="plant"
 if not plant and not HOMES.has(kind):return ""
 for i:int in tiles(r.grow(1).intersection(Rect2i(0,0,N,N))):
  var id:int=occ[i]
  if id==0:continue
  var other:String=lots[id].kind
  if plant and other=="plant":return "发电厂之间须至少留 1 格空隙"
  if other=="plant" or (plant and HOMES.has(other)):return "发电厂与住宅之间须至少留 1 格空隙"
 return ""

func check(kind:String,p:Vector2i,turn:int=0,ignore:int=0,free:bool=false)->String:
 var spec:Array=TYPES[kind]
 var r:=Rect2i(p,shape(kind,turn))
 if kind=="hall" and not free:return "市政厅仅有一座，不可新建"
 var border:String=border_problem(r,free)
 if border!="":return border
 if Campaign.blocks(r):return "来袭区不可建造，请留出入口"
 var linked:=false
 for i in tiles(r):
  var problem:=tile_problem(kind,i,ignore)
  if problem!="":return problem
  if not linked:linked=beside_resource(kind,cell(i))
 if not DEFENCES.has(kind) and ((total>0 and sim.unit_near(r,BUILD_CLEARANCE)) or patrol_near(r,BUILD_CLEARANCE)):
  return "僵尸过近 · 尸群距此不足 %s 格"%String.num(BUILD_CLEARANCE,1).trim_suffix(".0")
 if spec[4] and not linked:
  return "至少一边须紧贴%s，斜角无效"%["","石矿","铁矿","煤矿"][spec[4]]
 if kind=="lumber" and not linked:return "伐木场至少一边紧贴森林"
 for i in tiles(zone(kind,r)):
  if claims[i] and claims[i]!=ignore:return "采集区不能重叠"
 if not ignore and not free:
  var crowded:String=spacing_problem(kind,r)
  if crowded!="":return crowded
  if not is_unlocked(kind):return research_need(kind)
  if cash<int(spec[5]):return "建造预算不足"
  var lack:String=material_problem(cost(kind,r))
  if lack!="":return lack
  var outage:String=power_problem(kind)
  if outage!="":return outage
  return labor_problem(kind)
 return ""

func art_key(kind:String,p:Vector2i,turn:int)->String:
 var mask:=links(p) if Structures.SEGMENTS.has(kind) else 0
 return Structures.key(kind,turn,mask,idx(p))

func add_rubble(r:Rect2i):
 rubble.append(r);rubble_ticks.append(tick)

func prune_rubble():
 while rubble.size() and int(rubble_ticks[0])<=tick-RUBBLE_TICKS:
  rubble.pop_front();rubble_ticks.pop_front()

# 新占地只要碰到旧残骸就永久清除，之后再拆除也不会重现。
func clear_rubble(area:Rect2i):
 for j in range(rubble.size()-1,-1,-1):
  var r:Rect2i=rubble[j]
  if r.intersects(area):
   rubble.remove_at(j);rubble_ticks.remove_at(j)

func stamp(b:Dictionary,value:int):
 for i in tiles(b.rect):occ[i]=value
 for i in tiles(b.zone):claims[i]=value
 if value:clear_rubble(b.rect)

func place(kind:String,p:Vector2i,turn:int=0,free:bool=false)->String:
 if not Structures.rotates(kind):turn=0
 var reason:=check(kind,p,turn,0,free)
 if not reason.is_empty():return reason
 _insert(kind,p,turn,free)
 if not _seeding:_assign_staff()
 if not free and total>0:configure(true)
 return ""

# Call only with validated footprints. Keep one command per tile for retry,
# but rebuild the native field only once when the whole run is committed.
func _insert(kind:String,p:Vector2i,turn:int,free:bool):
 uid+=1
 var r:=Rect2i(p,shape(kind,turn))
 var need:Dictionary={} if free else cost(kind,r)
 # 食物只占容量，由 _settle_food 统计，不扣除也不记入退款。
 need.erase("food")
 # 免费建筑立即完工；免费住宅自带等额基础配给。
 var work:float=0.0 if free else float(BUILD_SECONDS[kind])
 var residents:int=int(HOMES.get(kind,0)) if free else 0
 if free and HOMES.has(kind):food_base+=home_food(kind,false)
 var b:Dictionary={"id":uid,"kind":kind,"rect":r,"zone":zone(kind,r),"turn":turn,"hp":TYPES[kind][6],"armor":armor_max(kind),"paid":0 if free else TYPES[kind][5],"material_paid":need,"flash":-100,"made":0.0,"build":work,"staffed":false,"disabled":false,"residents":residents}
 lots[uid]=b;stamp(b,uid)
 if not free:
  cash-=b.paid
  _pay(need)
  changes.append(["place",kind,p.x,p.y,turn,tick])

func market_zone(r:Rect2i)->Rect2i:
 return r.grow(MARKET_RADIUS)

# 营业市场 ID -> 覆盖区。
func market_zones()->Dictionary:
 var out:Dictionary={}
 for b:Dictionary in lots.values():
  if b.kind!="market" or not b.staffed:continue
  var r:Rect2i=b.rect
  out[int(b.id)]=market_zone(r)
 return out

static func covered_by(zones:Dictionary,r:Rect2i)->bool:
 for area:Rect2i in zones.values():
  if area.intersects(r):return true
 return false

func in_market(r:Rect2i)->bool:
 return covered_by(market_zones(),r)

# 住宅占粮的唯一算法，报价、结算与预览共用。
static func home_food(kind:String,discount:bool,r:Rect2i=Rect2i())->int:
 var base:Dictionary=MATERIALS.get(kind,{})
 var full:int=Upgrades.MERGED_RESIDENTS if Upgrades.merged(kind,r) else int(base.get("food",0))
 return roundi(full*(100-MARKET_FOOD_SAVING)/100.0) if discount else full

# 住宅当前占用的食物，含在建；b.food 由 _settle_food 按市场覆盖刷新。
func food_held(b:Dictionary)->int:
 if not HOMES.has(b.kind):return 0
 var r:Rect2i=b.get("rect",Rect2i())
 return int(b.get("food",home_food(b.kind,false,r)))

# 假定市场覆盖为 zones 时，skip 以外住宅可少占的食物，负数为多占。
func food_shift(zones:Dictionary,skip:Dictionary={})->int:
 var sum:int=0
 for b:Dictionary in lots.values():
  if not HOMES.has(b.kind) or skip.has(int(b.id)):continue
  var r:Rect2i=b.rect
  sum+=food_held(b)-home_food(b.kind,covered_by(zones,r),r)
 return sum

# 在 r 处新增营业市场可为已有住宅省下的食物，已被覆盖的不重复计。
func market_gain(r:Rect2i)->int:
 var zones:Dictionary=market_zones()
 zones[0]=market_zone(r)
 return food_shift(zones)

# 这些建筑拆除或停工后，其余住宅因失去市场而多占的食物。
func removal_food(ids:Dictionary)->int:
 var zones:Dictionary=market_zones()
 for id:int in ids:zones.erase(id)
 return maxi(0,-food_shift(zones,ids))

# 仅由 _assign_staff 末尾调用：按运作农场与营业市场重算总量、占用和余量。
# 余量允许为负，此时只阻止新住宅。
func _settle_food():
 var zones:Dictionary=market_zones()
 var homes:Array[Dictionary]=[]
 var cap:int=food_base
 var held:int=0
 for b:Dictionary in lots.values():
  var kind:String=b.kind
  var r:Rect2i=b.rect
  if kind=="farm" and b.staffed:cap+=output_amount(kind,r)
  if not HOMES.has(kind):continue
  var due:int=home_food(kind,covered_by(zones,r),r)
  b.food=due
  held+=due
  homes.append(b)
 food_cap=cap
 food=cap-held
 market_saved.clear()
 for id:int in zones:
  var area:Rect2i=zones[id]
  var saved:int=0
  for b:Dictionary in homes:
   var r:Rect2i=b.rect
   if area.intersects(r):saved+=home_food(b.kind,false,r)-food_held(b)
  market_saved[id]=saved

# 仅返回非现金需求，food 为占用量。市场范围内仅住宅食物降低20%，其他原价，多个市场不叠加。
func cost(kind:String,r:Rect2i)->Dictionary:
 var base:Dictionary=MATERIALS.get(kind,{})
 var need:Dictionary=base.duplicate()
 if HOMES.has(kind):
  need["food"]=home_food(kind,in_market(r),r)
 return need

func material_problem(need:Dictionary,count:int=1)->String:
 for key:String in need:
  var amount:int=int(need[key])*count
  var have:int=int(get(key))
  if have<amount:return "%s不足 · 需要 %d，现有 %d"%[MATERIAL_NAMES[key],amount,have]
 return ""

func _pay(need:Dictionary):
 for key:String in need:
  var left:int=int(get(key))-int(need[key])
  set(key,left)

# amount 为正买入，为负卖出；成功返回空字符串。
func trade(id:int,key:String,amount:int)->String:
 if lost:return "战斗已结束"
 if not lots.has(id):return "建筑不存在"
 var b:Dictionary=lots[id]
 if b.kind!="market":return "该建筑不是市场"
 if b.disabled or not b.staffed:return "市场未运行，无法交易"
 if not PRICES.has(key):return "无法交易该物资"
 if amount==0 or amount>TRADE_MAX or amount<-TRADE_MAX:return "交易数量无效"
 var price:int=int(PRICES[key][0 if amount>0 else 1])
 var have:int=int(get(key))
 if amount>0 and cash<price*amount:return "交易资金不足 · 需要 %d"%(price*amount)
 if amount<0 and have<-amount:return "%s库存不足 · 现有 %d"%[MATERIAL_NAMES[key],have]
 if amount>0 and have+amount>stock_cap(key):return "%s将超出仓储上限 · 现有 %d / %d，建仓库可扩容"%[MATERIAL_NAMES[key],have,stock_cap(key)]
 if amount<0 and cash-price*amount>stock_cap("cash"):return "金钱将超出仓储上限 · 现有 %d / %d，建仓库可扩容"%[cash,stock_cap("cash")]
 cash-=price*amount
 set(key,have+amount)
 restaff()
 return ""

# 空字典表示没有上级；ids 为当前多选，选满四间石屋时按指定合并。
func upgrade_info(id:int,ids:Array=[])->Dictionary:
 return Upgrades.info(self,id,ids)

func upgrade(id:int,ids:Array=[])->String:
 if not lots.has(id):return "建筑不存在"
 var plan:Dictionary=upgrade_info(id,ids)
 if plan.is_empty():return "该建筑没有可用升级"
 var problem:String=plan.error
 if problem!="":return problem
 Upgrades.commit(self,plan)
 _assign_staff()
 if total>0:configure(true)
 return ""

# 满员人数；合并巢都按占地识别，独立新建的 3×3 巢都仍为 16 人。
func home_capacity(b:Dictionary)->int:
 var kind:String=b.kind
 var r:Rect2i=b.get("rect",Rect2i())
 return Upgrades.MERGED_RESIDENTS if Upgrades.merged(kind,r) else int(HOMES.get(kind,0))

# 墙段混合报价：空地新建，可升级的旧墙只补差价且不另占工。
func run_cost(points:Array[Vector2i],turn:int,kind:String="wall")->Dictionary:
 var plan:Dictionary=Upgrades.run_plan(self,points,turn,kind)
 plan.erase("fresh")
 plan.erase("steps")
 return plan

func place_run(points:Array[Vector2i],turn:int,kind:String="wall")->String:
 if points.is_empty():return ""
 var plan:Dictionary=Upgrades.run_plan(self,points,turn,kind)
 var problem:String=plan.error
 if problem!="":return problem
 for p:Vector2i in plan.fresh:_insert(kind,p,turn,false)
 for step:Dictionary in plan.steps:Upgrades.commit(self,step)
 _assign_staff()
 if total>0:configure(true)
 return ""

func rotate_lot(id:int)->String:
 if not lots.has(id) or not Structures.rotates(lots[id].kind):return "只有门墙可转向"
 var b:Dictionary=lots[id]
 var s:=shape(b.kind,1-b.turn)
 var p:Vector2i=b.rect.get_center()-s/2
 var reason:=check(b.kind,p,1-b.turn,id)
 if reason!="":return reason
 stamp(b,0);b.rect=Rect2i(p,s);b.turn=1-b.turn;stamp(b,id)
 changes.append(["rotate",id,tick])
 net.watch(self)
 _wild_dirty=true
 if total>0:configure(true)
 return ""

func erase(id:int,refund:bool=true):
 erase_many([id],refund)

# 整批拆完先结算用工与节粮，返还再按拆后的仓储上限入库。
# 市场与住宅同批拆除时，结果与选择顺序无关，并与预览一致。
func erase_many(ids:Array,refund:bool=true):
 var gone:bool=false
 var back:Dictionary={}
 spilled={}
 for id:int in ids:
  var b:Dictionary=lots.get(id,{})
  if not _demolish(id,refund):continue
  gone=true
  if refund:_tally(back,b)
 if not gone:return
 _assign_staff()
 if not refund:return
 for key:String in back:
  var amount:int=back[key]
  var over:int=amount-store(key,amount)
  if over>0:spilled[key]=over
 # 返还的石料可立即补付欠费。
 _assign_staff()
 if total>0:configure(true)

func _demolish(id:int,refund:bool)->bool:
 if not lots.has(id) or id==1:return false
 if refund and removal_problem(id)!="":return false
 var b:Dictionary=lots[id]
 if refund:
  changes.append(["remove",id,tick])
 else:
  add_rubble(b.rect)
 stamp(b,0);lots.erase(id)
 return true

# Advances production by game seconds. Callers own the clock: main.gd while
# planning or counting down, step() during battle. Never call it from both.
# 只在付费、可能补足欠费或完工的时刻分段，长短调用结果一致。
func produce(seconds:float):
 if lost or seconds<=0.0:return
 clock+=seconds
 var left:float=seconds
 var changed:bool=false
 while left>0.0:
  var span:float=minf(left,_next_upkeep())
  left-=span
  if _advance_economy(span) and _assign_staff():changed=true
 if changed:_sync_staff()

# 距下一个结算点的秒数，没有则为 INF。
func _next_upkeep()->float:
 var soon:float=INF
 var coal_short:bool=false
 var stone_short:bool=false
 for b:Dictionary in lots.values():
  var work:float=float(b.get("build",0.0))
  if work>0.0:
   soon=minf(soon,work)
   continue
  var kind:String=b.kind
  if kind!="plant" and kind!="catapult":continue
  if b.get("owed",false):
   if kind=="plant":coal_short=true
   else:stone_short=true
  elif kind=="catapult" or b.staffed:
   soon=minf(soon,float(b.get("bill",UPKEEP_SECONDS)))
 if coal_short or stone_short:
  for b:Dictionary in lots.values():
   var kind:String=b.kind
   if not b.staffed:continue
   if (coal_short and kind=="coal") or (stone_short and kind=="stone"):
    var period:float=OUTPUT[kind][2]
    soon=minf(soon,period-float(b.get("made",0.0)))
 return maxf(soon,CYCLE_SLACK)

# 先发放产出并推进计时；返回是否需要结算，由 _assign_staff 扣费。
func _advance_economy(span:float)->bool:
 var due:bool=false
 var online:Dictionary={}
 var coal_short:bool=false
 var stone_short:bool=false
 for b:Dictionary in lots.values():
  var kind:String=b.kind
  var work:float=float(b.get("build",0.0))
  if work>0.0:
   work-=span
   if work<=CYCLE_SLACK:
    # 完工即入住，随后的 _assign_staff 让它投入运作。
    work=0.0
    b.residents=home_capacity(b)
    b.erase("upgrading")
    due=true
   b.build=work
   continue
  if kind=="plant" or kind=="catapult":
   if b.get("owed",false):
    if kind=="plant":coal_short=true
    else:stone_short=true
   elif kind=="catapult" or b.staffed:
    var rest:float=float(b.get("bill",UPKEEP_SECONDS))-span
    b.bill=rest
    if rest<=CYCLE_SLACK:due=true
   continue
  if not b.staffed:continue
  if LABS.has(kind):
   online[kind]=true
   continue
  if kind=="tesla":
   if total==0:b.reserve=minf(COIL_SECONDS,float(b.get("reserve",0.0))+span)
   continue
  if not OUTPUT.has(kind):continue
  var spec:Array=OUTPUT[kind]
  var period:float=spec[2]
  var made:float=float(b.get("made",0.0))+span
  var cycles:int=floori((made+CYCLE_SLACK)/period)
  if cycles>0:
   made=maxf(0.0,made-cycles*period)
   _credit(spec[0],cycles*output_amount(kind,b.rect))
  b.made=made
 for host:String in online:_advance_research(host,span)
 return due or (coal_short and coal>=PLANT_COAL) or (stone_short and stone>=CATAPULT_STONE)

# 0 near, 1 outer, 2 remote; -1 when distance does not matter.
func yield_band(kind:String,r:Rect2i)->int:
 if not YIELD_KINDS.has(kind):return -1
 var middle:Vector2=Vector2(r.position)+Vector2(r.size)*.5
 var away:float=middle.distance_to(YIELD_CENTER)
 if away<YIELD_OUTER:return 0
 return 1 if away<YIELD_REMOTE else 2

# 住宅税：每名已入住的住宅工人每次缴纳的金钱。
const TAX_PER_RESIDENT:int=1

# workers 只由 _assign_staff 刷新，与结算同刻完工的住户从下次起计税。
func taxpayers()->int:
 return maxi(0,workers-HALL_WORKERS)

# 市政厅每次入账总额，含基础部分。
func tax_income()->int:
 return output_amount("hall",Rect2i())

func tax_parts()->String:
 var base:int=int(OUTPUT["hall"][1])
 return "基础 %d + 住户 %d"%[base,tax_income()-base]

func tax_note()->String:
 return "税收 +%d/%d秒（%s）"%[tax_income(),int(OUTPUT["hall"][2]),tax_parts()]

func rich_site(kind:String,r:Rect2i)->bool:
 if not RICH_TILES.has(kind) or not r.has_area() or land.size()!=L or ore.size()!=L:return false
 var need:int=RICH_TILES[kind]
 var forest:bool=kind=="lumber"
 var mineral:int=TYPES[kind][4]
 var area:=zone(kind,r)
 for y in range(area.position.y,area.end.y):
  for x in range(area.position.x,area.end.x):
   var i:int=y*N+x
   if (land[i]==2 if forest else ore[i]==mineral):
    need-=1
    if need==0:return true
 return false

# 只在一轮采集结束或查询预览时计算，不按帧扫描。
func output_amount(kind:String,r:Rect2i)->int:
 var base:int=FARM_FOOD if kind=="farm" else int(OUTPUT[kind][1])
 if kind=="hall":return base+taxpayers()*TAX_PER_RESIDENT
 var band:int=yield_band(kind,r)
 if band<0:return base
 if kind=="farm":return roundi(base*FOOD_PERCENT[band]/100.0)
 if rich_site(kind,r):base+=1
 var percent:int=YIELD_PERCENT[band]
 return roundi(base*percent/100.0)

func stock_cap(key:String)->int:
 return _cap_at(key,depots)

func _cap_at(key:String,count:int)->int:
 return int(STOCK_BASE.get(key,0))+count*int(STOCK_BONUS.get(key,0))

# 只补到上限，已有超额不截断；返回实际入库量。
func store(key:String,amount:int)->int:
 var have:int=int(get(key))
 var taken:int=clampi(stock_cap(key)-have,0,amount)
 set(key,have+taken)
 return taken

func _tally(sum:Dictionary,b:Dictionary):
 add_materials(sum,{"cash":refund_for(b)})
 add_materials(sum,refund_materials(b))

# 仅供预览：按拆后剩余的在岗仓库估算超限部分，实际以拆除结算为准。
func refund_spill(ids:Dictionary)->Dictionary:
 var back:Dictionary={}
 var out:Dictionary={}
 var left:int=depots
 for id:int in ids:
  if not lots.has(id):continue
  var b:Dictionary=lots[id]
  if b.kind=="warehouse" and b.staffed:left-=1
  _tally(back,b)
 for key:String in back:
  var amount:int=back[key]
  var over:int=amount-clampi(_cap_at(key,left)-int(get(key)),0,amount)
  if over>0:out[key]=over
 return out

func stock_text(sum:Dictionary)->String:
 return refund_text(int(sum.get("cash",0)),sum)

func bonus_text(mark:String="+")->String:
 return "金钱 %s%d，材料各 %s%d"%[mark,int(STOCK_BONUS["cash"]),mark,int(STOCK_BONUS["wood"])]

func _credit(resource:String,amount:int):
 match resource:
  "金钱":store("cash",amount)
  "木材":store("wood",amount)
  "石头":store("stone",amount)
  "铁":store("iron",amount)
  "煤":store("coal",amount)
  _:push_error("Unknown resource: "+resource)

func progress(b:Dictionary)->float:
 var kind:String=b.get("kind","")
 if not OUTPUT.has(kind):return 0.0
 var period:float=OUTPUT[kind][2]
 return clampf(float(b.get("made",0.0))/period,0.0,1.0)

# Pre-battle state. Copied directly rather than replayed, so neither the
# budget nor a changed raid area can drop buildings or shift their ids.
func save_state()->Dictionary:
 _keep_coils()
 return {"gone":sim.wild_flags(),"tech_rules":TECH_RULES,"explored":net.explored(),"iron":iron,"coal":coal,"studies":studies.duplicate(true),"unlocked":unlocked.duplicate(),"food_base":food_base,"food_cap":food_cap,"round_id":round_id,"next_wave_in":next_wave_in,"clock":clock,"raid_at":raid_at,"hour":Campaign.HOUR,"prior_kills":prior_kills,"prior_isolated":prior_isolated,"tick":tick,"deaths":deaths.duplicate(true),"uid":uid,"cash":cash,"food":food,"wood":wood,"stone":stone,"lots":lots.duplicate(true),"changes":changes.duplicate(true),"infected":infected,"infection_log":infection_log.duplicate(true),"pending_infection":pending_infection.duplicate(true),"unstaffed_ticks":unstaffed_ticks}

# Call after setup() on the same map; terrain and combat are already fresh.
# 只接受当前 save_state 的完整格式；存档文件由 chronicle.gd 事先校验。
func load_state(state:Dictionary):
 occ.fill(0);claims.fill(0)
 lots=state.lots.duplicate(true)
 net.restore(N,state.explored)
 changes=state.changes.duplicate(true)
 uid=state.uid;cash=state.cash
 wood=state.wood;stone=state.stone;iron=state.iron;coal=state.coal
 # 食物余量与总量由末尾的 _assign_staff 重算。
 food_base=state.food_base
 unlocked=state.unlocked.duplicate()
 studies=state.studies.duplicate(true)
 completed_research.clear()
 round_id=state.round_id
 clock=state.clock;raid_at=state.raid_at
 if not sim.wild_restore(state.gone):push_error("野外群体记录无效")
 wild_joined=state.gone.count(1)
 skirmish=false
 prior_kills=state.prior_kills;prior_isolated=state.prior_isolated
 tick=state.tick
 deaths=state.deaths.duplicate(true)
 for id:int in lots:stamp(lots[id],id)
 infection_log=state.infection_log.duplicate(true)
 pending_infection=state.pending_infection.duplicate(true)
 infected=state.infected
 unstaffed_ticks=state.unstaffed_ticks
 _assign_staff()

# 主动拆除返还实付的一半，逐座逐项向下取整，与耐久无关。
func refund_for(b:Dictionary)->int:
 return floori(int(b.paid)*.5)

func refund_materials(b:Dictionary)->Dictionary:
 var paid:Dictionary=b.get("material_paid",{})
 var back:Dictionary={}
 for key:String in paid:
  if key=="food":continue
  var amount:int=floori(int(paid[key])*.5)
  if amount>0:back[key]=amount
 return back

func add_materials(sum:Dictionary,extra:Dictionary):
 for key:String in extra:
  sum[key]=int(sum.get(key,0))+int(extra[key])

func refund_text(money:int,back:Dictionary)->String:
 var parts:PackedStringArray=[]
 if money>0:parts.append("%d金"%money)
 for key:String in MATERIAL_NAMES:
  if back.has(key):parts.append("%s%d"%[MATERIAL_NAMES[key],int(back[key])])
 return "无" if parts.is_empty() else " ".join(parts)

func refund_label(b:Dictionary)->String:
 return refund_text(refund_for(b),refund_materials(b))

func configure(edit:bool=false):
 var hp:=PackedInt32Array();hp.resize(uid+1)
 _assign_staff()
 var tower:=_posts("tower")
 for id in lots:
  hp[id]=lots[id].hp
 if not edit:
  sim.tune(PackedInt32Array([WALKER_HP,CLAW,SWING_TICKS,SHOT,TOWER_RELOAD,RANGE_TILES,ATTACK_SLOTS,HALF_STEP,RADIUS_PERCENT,TOWER_VOLLEY]))
 var t:=Time.get_ticks_usec()
 if edit:sim.sync_layout(occ,hp,tower)
 else:sim.configure(navigation_land(),occ,hp,tower)
 sim.sync_armor(_armor_table())
 field_us=Time.get_ticks_usec()-t
 _sync_catapults(edit)

# 真实攻击间隔（游戏秒）；机枪与放电塔直接取原生常量。
func attack_every(kind:String)->String:
 var ticks:int=0
 match kind:
  "tower":ticks=TOWER_RELOAD
  "catapult":ticks=CAT_RELOAD
  "machine":ticks=ValleySiege.GUN_RELOAD
  "tesla":ticks=ValleySiege.COIL_RELOAD
 return String.num(ticks*STEP_SECONDS,2).trim_suffix(".0")

# 放电塔蓄电比例：备战读 lots，战中读原生进度；施工、停工、断电时为 0。
func coil_ratio(b:Dictionary)->float:
 if b.kind!="tesla" or building(b):return 0.0
 if b.get("disabled",false) or not b.get("staffed",false):return 0.0
 if total<=0:return clampf(float(b.get("reserve",0.0))/COIL_SECONDS,0.0,1.0)
 var stored:int=sim.coil_charge(int(b.get("id",0)))
 return float(stored)/float(ValleySiege.COIL_RELOAD)

# 参数仅为兼容旧调用而保留，兵力由 Campaign 编排。
func deploy(_n:int,_stress:bool=false):
 if not has_raid():return
 if not skirmish:configure()
 skirmish=false
 _deploy_squad()
 last_units=units

func reinforce():
 if not reinforcement_due() or lost:return
 _advance_calendar()
 _deploy_squad()

func _deploy_squad():
 var squad:Dictionary=Campaign.muster(self)
 var squad_cells:PackedInt32Array=squad.cells
 var squad_kinds:PackedInt32Array=squad.kinds
 var added:=sim.spawn_wave(squad_cells,squad_kinds)
 if added!=round_count():push_warning("来袭人数 %d，计划 %d"%[added,round_count()])
 total+=added
 _refresh_kinds()
 sync_units()

func step():
 if lost:return
 if total>0 and tick%4==0:_wake(true)
 if total<=kills and pending_infection.is_empty():
  if not rocks.is_empty():_settle_rocks()
  elif total>0:produce(STEP_SECONDS)
  return
 tick+=1
 if shortage>0:unstaffed_ticks+=1
 var razed:=false
 var hits:=sim.step()
 var spat:PackedFloat32Array=sim.spits()
 for i in range(0,spat.size(),4):
  fire.append([tick,Vector2(spat[i],spat[i+1]),Vector2(spat[i+2],spat[i+3]),false,"spit"])
 last_units=units;units=sim.snapshot()
 peak=maxi(peak,sim.max_attackers())
 for i in range(0,hits.size(),3):
  var id:=hits[i]
  var value:=hits[i+2]
  combat_log.append([tick,id,hits[i+1],value])
  if id<0:
   var unit:=hits[i+1]*STRIDE
   if value<=0:fallen.append([tick,unit])
   var gunner:Dictionary=lots[-id]
   var footing:Rect2i=gunner.rect
   fire.append([tick,Vector2(footing.position)+Vector2(footing.size)*.5,Vector2(units[unit],units[unit+1]),value<=0,str(gunner.kind)])
   continue
  var b:Dictionary=lots[id]
  b.hp=value;b.armor=sim.building_armor(id);b.flash=tick
  if value==0:
   deaths.append([tick,b.kind,b.rect.position.x,b.rect.position.y])
   if id==1:lost=true
   else:
    _infect(b)
    erase(id,false)
    razed=true
 _collect_rocks()
 if razed:_sync_staff()
 if _spawn_pending() or last_units.size()!=units.size():sync_units()
 kills=total-sim.live_count()
 isolated=sim.isolated_count()
 produce(STEP_SECONDS)
 if unit_kinds.size()!=total:_refresh_kinds()
 prune_rubble()
 _trim_effects()

func _sync_catapults(edit:bool):
 if not edit:
  rocks.clear()
  sim.tune_catapult(PackedInt32Array([roundi(CAT_MIN*100),roundi(CAT_RANGE*100),roundi(CAT_RADIUS*100),CAT_FLIGHT,CAT_RELOAD,CAT_DAMAGE,CAT_EDGE_DAMAGE]))
 sim.sync_catapults(_posts("catapult"))
 sim.sync_industrial(_posts("machine"),_posts("tesla"))
 if edit:return
 # 仅开战时导入一次备战蓄电，战中编辑不覆盖原生进度。
 var held:=PackedInt32Array()
 held.resize(uid+1)
 for b:Dictionary in lots.values():
  if b.kind=="tesla":held[int(b.id)]=floori((float(b.get("reserve",0.0))+CYCLE_SLACK)/STEP_SECONDS)
 sim.load_coils(held)

func _collect_rocks():
 var launches:PackedFloat32Array=sim.rock_launches()
 for i in range(0,launches.size(),5):
  rocks.append([tick,Vector2(launches[i+1],launches[i+2]),Vector2(launches[i+3],launches[i+4]),int(launches[i])])
 var hits:PackedInt32Array=sim.rock_hits()
 for i in range(0,hits.size(),3):
  combat_log.append([tick,hits[i],hits[i+1],hits[i+2]])
  if hits[i+2]<=0:fallen.append([tick,hits[i+1]*STRIDE])

# After the last kill, only let airborne rocks finish their visual flight.
func _settle_rocks():
 tick+=1
 if shortage>0:unstaffed_ticks+=1
 produce(STEP_SECONDS)
 last_units=units
 prune_rubble()
 _trim_effects()

func _trim_effects():
 while rocks.size() and rocks[0][0]<tick-CAT_FLIGHT-CAT_LINGER:rocks.pop_front()
 while fallen.size() and fallen[0][0]<tick-170:fallen.pop_front()
 while fire.size() and fire[0][0]<tick-5:fire.pop_front()
