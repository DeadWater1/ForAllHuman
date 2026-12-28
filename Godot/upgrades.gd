extends RefCounted
# 升级规则、报价与提交。w 为 world.gd 实例，动态取值一律显式标注类型。
const NEXT={"wall":"stone_wall","gate":"stone_gate","house":"stone_house","stone_house":"hive"}
const MERGE_COUNT:int=4
const MERGED_SIZE=Vector2i(4,4)
# 合并巢都的满员人数，同时也是未减免的占粮。
const MERGED_RESIDENTS:int=40
const CORNERS=[Vector2i(0,0),Vector2i(2,0),Vector2i(0,2),Vector2i(2,2)]

static func merged(kind:String,r:Rect2i)->bool:
 return kind=="hive" and r.size==MERGED_SIZE

# market_saved 的键就是营业市场，界面逐帧查询时不必遍历全城。
static func covered(w,r:Rect2i)->bool:
 for id:int in w.market_saved:
  if not w.lots.has(id):continue
  var site_rect:Rect2i=w.lots[id].rect
  var area:Rect2i=w.market_zone(site_rect)
  if area.intersects(r):return true
 return false

# 一级升级只补差价，已抵清的材料不列出；合并付巢都全价。占粮另算。
static func price(w,from:String)->Dictionary:
 var kind:String=NEXT[from]
 var cash:int=int(w.TYPES[kind][5])
 var base:Dictionary=w.MATERIALS.get(kind,{})
 var need:Dictionary=base.duplicate()
 need.erase("food")
 if kind!="hive":
  cash-=int(w.TYPES[from][5])
  var old:Dictionary=w.MATERIALS.get(from,{})
  for key:String in old:
   if not need.has(key):continue
   var gap:int=int(need[key])-int(old[key])
   if gap>0:need[key]=gap
   else:need.erase(key)
 return {"cash":maxi(0,cash),"need":need}

# 空数组或仅含自身为单选，其余一律视为明确多选。
static func multi(id:int,ids:Array)->bool:
 return ids.size()>1 or (ids.size()==1 and int(ids[0])!=id)

# 多选必须恰好四个不同 ID 且全部落在同一方阵，不代为补选。
# 只查所选石屋参与的四种 2×2 排法；优先全部完工的一组，所选 ID 排首位。
static func block(w,id:int,ids:Array)->Dictionary:
 var picked:bool=multi(id,ids)
 if picked and (ids.size()!=MERGE_COUNT or not ids.has(id)):return {}
 var size:int=w.N
 var bounds:=Rect2i(0,0,size,size)
 var home:Rect2i=w.lots[id].rect
 var waiting:Dictionary={}
 for shift:Vector2i in CORNERS:
  var r:=Rect2i(home.position-shift,MERGED_SIZE)
  if not bounds.encloses(r):continue
  var group:Array=[id]
  var done:bool=true
  for corner:Vector2i in CORNERS:
   var at:Vector2i=r.position+corner
   var other:int=w.occ[w.idx(at)]
   if not w.lots.has(other):break
   var b:Dictionary=w.lots[other]
   var foot:Rect2i=b.rect
   if b.kind!="stone_house" or foot.position!=at:break
   if picked and not ids.has(other):break
   if w.building(b):done=false
   if other!=id:group.append(other)
  if group.size()<MERGE_COUNT:continue
  if done:return {"ids":group,"rect":r}
  if waiting.is_empty():waiting={"ids":group,"rect":r}
 return waiting

static func site(w,group:Array,r:Rect2i)->String:
 if w.lost:return "战斗已结束"
 for id:int in group:
  if w.building(w.lots[id]):return "施工中，完工后才能升级"
 if int(w.total)>0 and w.sim.unit_near(r,w.BUILD_CLEARANCE):
  return "僵尸过近 · 尸群距此不足 %d 格"%int(w.BUILD_CLEARANCE)
 return ""

static func funds(w,cash:int,need:Dictionary,jobs:int)->String:
 if int(w.cash)<cash:return "建造预算不足"
 var lack:String=w.material_problem(need)
 if lack!="":return lack
 var idle:int=w.available
 if idle<jobs:return "劳力不足 · 需要 %d 人，可用 %d 人"%[jobs,idle]
 return ""

static func info(w,id:int,ids:Array)->Dictionary:
 if not w.lots.has(id):return {}
 var b:Dictionary=w.lots[id]
 var from:String=b.kind
 if not NEXT.has(from):return {}
 var kind:String=NEXT[from]
 var rect:Rect2i=b.rect
 var group:Array=[id]
 var error:String=""
 # 尚未凑齐四间时，按四间同类估算差额。
 var copies:int=1
 if kind=="hive":
  var found:Dictionary=block(w,id,ids)
  if found.is_empty():
   error="需要四间完工的石头住宅紧贴排成 2×2"
   copies=MERGE_COUNT
  else:
   group=found.ids
   rect=found.rect
 elif multi(id,ids):
  error="只有石头住宅可以多选合并"
 var fee:Dictionary=price(w,from)
 var cash:int=fee.cash
 var need:Dictionary=fee.need
 var jobs:int=int(w.JOBS[kind])
 var held:int=0
 for j:int in group:
  held+=int(w.food_held(w.lots[j]))*copies
  jobs-=int(w.JOBS[from])*copies
 if w.HOMES.has(kind):
  var goal:Rect2i=Rect2i(rect.position,MERGED_SIZE) if kind=="hive" else rect
  var more:int=int(w.home_food(kind,covered(w,goal),goal))-held
  if more>0:need["food"]=more
 var border:String=w.border_problem(rect)
 if border!="":error=border
 if error=="":error=site(w,group,rect)
 if error=="" and not w.is_unlocked(kind):error=w.research_need(kind)
 if error=="":error=funds(w,cash,need,maxi(0,jobs))
 return {"kind":kind,"ids":group,"rect":rect,"turn":int(b.turn),"cash":cash,"need":need,"error":error}

# 仅提交已校验的方案；调用方随后统一结算用工并同步一次原生字段。
# 沿用首个 ID，耐久按原有比例折算，旧住户留住，完工才补满。
static func commit(w,plan:Dictionary):
 var group:Array=plan.ids
 var id:int=group[0]
 var kind:String=plan.kind
 var rect:Rect2i=plan.rect
 var cash:int=plan.cash
 var need:Dictionary=plan.need
 var fee:Dictionary=need.duplicate()
 fee.erase("food")
 var materials:Dictionary=fee.duplicate()
 var paid:int=cash
 var hp:int=0
 var full:int=0
 var armor:int=0
 var plates:int=0
 var residents:int=0
 var b:Dictionary=w.lots[id]
 for j:int in group:
  var old:Dictionary=w.lots[j]
  var spent:Dictionary=old.get("material_paid",{})
  hp+=int(old.hp)
  full+=int(w.TYPES[old.kind][6])
  armor+=int(w.armor_of(old))
  plates+=int(w.armor_max(old.kind))
  residents+=clampi(int(old.get("residents",0)),0,int(w.home_capacity(old)))
  paid+=int(old.paid)
  w.add_materials(materials,spent)
  w.stamp(old,0)
  if j!=id:w.lots.erase(j)
 var top:int=int(w.TYPES[kind][6])
 b.kind=kind
 b.rect=rect
 b.zone=w.zone(kind,rect)
 b.hp=clampi(floori(float(hp)*top/full),1,top)
 # 护甲同样按原有比例折算。
 var cap:int=int(w.armor_max(kind))
 b.armor=floori(float(armor)*cap/plates) if plates>0 else cap
 b.paid=paid
 b.material_paid=materials
 b.residents=residents
 b.made=0.0
 b.build=float(w.BUILD_SECONDS[kind])
 b.upgrading=true
 w.stamp(b,id)
 w.cash-=cash
 w._pay(fee)
 w.changes.append(["upgrade",id,group.duplicate(),int(w.tick)])
 w.last_upgrade_id=id

# 混合墙段：fresh 为新建地块，steps 为可直接提交的升级方案。
static func run_plan(w,points:Array[Vector2i],turn:int,kind:String)->Dictionary:
 var need:Dictionary={}
 var fresh:Array[Vector2i]=[]
 var steps:Array[Dictionary]=[]
 var out:Dictionary={"cash":0,"need":need,"jobs":0,"error":"","fresh":fresh,"steps":steps}
 if points.is_empty():return out
 if kind!="wall" and kind!="stone_wall":
  out.error="只有墙体可以连续建造"
  return out
 var size:int=w.N
 var bounds:=Rect2i(0,0,size,size)
 var fee:Dictionary=price(w,"wall")
 var gap:Dictionary=fee.need
 for p:Vector2i in points:
  var id:int=int(w.occ[w.idx(p)]) if bounds.has_point(p) else 0
  if id>0 and str(NEXT.get(w.lots[id].kind,""))==kind:
   steps.append({"kind":kind,"ids":[id],"rect":Rect2i(p,Vector2i.ONE),"cash":fee.cash,"need":gap})
  else:fresh.append(p)
 var cash:int=int(w.TYPES[kind][5])*fresh.size()+int(fee.cash)*steps.size()
 var jobs:int=int(w.JOBS[kind])*fresh.size()
 if not fresh.is_empty():
  var base:Dictionary=w.cost(kind,Rect2i(fresh[0],Vector2i.ONE))
  for key:String in base:need[key]=int(base[key])*fresh.size()
 if not steps.is_empty():
  for key:String in gap:need[key]=int(need.get(key,0))+int(gap[key])*steps.size()
 out.cash=cash
 out.jobs=jobs
 # 范围先于预算和地形。
 var problem:String=""
 for p:Vector2i in points:
  problem=w.border_problem(Rect2i(p,Vector2i.ONE))
  if problem!="":break
 # 整段都是原位升级时不会经过 check，须在此统一检查科技。
 if problem=="" and not w.is_unlocked(kind):problem=w.research_need(kind)
 if problem=="":problem=funds(w,cash,need,jobs)
 var seen:Dictionary={}
 for p:Vector2i in points:
  if problem!="":break
  if seen.has(p):problem="墙段重复"
  seen[p]=true
 for p:Vector2i in fresh:
  if problem!="":break
  problem=w.check(kind,p,turn)
 for step:Dictionary in steps:
  if problem!="":break
  var group:Array=step.ids
  var r:Rect2i=step.rect
  problem=site(w,group,r)
 out.error=problem
 return out
