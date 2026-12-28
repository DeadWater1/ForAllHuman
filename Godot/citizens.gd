extends RefCounted
# 表现层居民：只读世界数据，不参与人口、经济与碰撞。放在项目根目录 res://citizens.gd
const W=preload("res://world.gd")
const SHEET="res://art/fx/people.png"
const CELL=64.0
const FOOT=Vector2(32,55)
const SCALE=.28*.88/46.0
const HALF=Vector2(.5,.5)
const NONE=Vector2i(-1,-1)
const REACH=40
const BUCKET=5
const SIGHT=5.0
const RUN=7
const RUSH=3.4
const STEPS:Array[Vector2i]=[Vector2i(1,0),Vector2i(-1,0),Vector2i(0,1),Vector2i(0,-1),
 Vector2i(1,1),Vector2i(-1,1),Vector2i(1,-1),Vector2i(-1,-1)]
const RESIDENTS_PER_FOLK=8.0
const MAX_STROLL=12
const MAX_STAFF=28
const MAX_FOLK=MAX_STROLL+MAX_STAFF
const PATHS_PER_FRAME=2
const HOMES=["house","stone_house","hive"]
const JOBS={"hall":3,"gate":2,"stone_gate":2,"market":1,"warehouse":2,"iron":2,"lumber":2,"generator":2,"plant":2,"machine":2,"tesla":2,
 "catapult":2,"tower":2,"relay":2,"lab":3,"engineering":3,"stone":4,"coal":4,"farm":5}
enum {IDLE,WALK,TALK,HIDE}

class Person:
 var pos:Vector2
 var lane:Vector2
 var face:Vector2
 var path:Array[Vector2i]=[]
 var state:int=0
 var job:int=0
 var work:int=0
 var dir:int=2
 var until:float=0.0
 var chat:float=0.0
 var stride:float=0.0
 var pace:float=.4
 var alpha:float=0.0
 var outbound:bool=false
 var carry:bool=false
 var deed:bool=false
 var busy:bool=false
 var flee:bool=false
 var look:float=0.0
 var wake:float=0.0
 var veer:float=0.0
 var away:Vector2=Vector2.RIGHT
 # staff=true 为岗位工人（work 即所属建筑编号），false 为流动居民。
 var staff:bool=false
 # act 为室外岗位动作，gear 为道具显隐。
 var act:int=0
 var gear:float=0.0
 var fixed:bool=false
 var quit:bool=false
 var desk:Vector2i=NONE
 var seat:Vector2
 var shift:Vector2
 var back:Array[Vector2i]=[]

# 完工在岗的农场、市场由店内演员表现，不再另设室外岗位。
# 四种采集建筑同样在场内表现；其余建筑的室外动作也由它绘制。
var indoor:=preload("res://fx/trades.gd").new()
var sheet:Texture2D
var folk:Array[Person]=[]
var homes:Array[Rect2i]=[]
var works:Array[Dictionary]=[]
var marts:Array[Dictionary]=[]
var posts:Dictionary={}
# 店内在岗建筑：编号 -> 占地。
var crew:Dictionary={}
var land:W
var war:bool=false
var live:Dictionary={}
var key:Vector4i=-Vector4i.ONE
var threat:Dictionary={}
var foes:Dictionary={}
var crowd:Dictionary={}
var alarm:float=-10.0
var grid:=AStarGrid2D.new()
var rng:=RandomNumberGenerator.new()
var hub:Rect2i
var open:=false
var mark:int=0
var goal:int=0
var budget:int=0
var clock:float=0.0
var scan_at:float=0.0
var spawn_at:float=0.0

func _init()->void:
 if ResourceLoader.exists(SHEET):
  sheet=load(SHEET)
  indoor.outline(sheet,int(CELL))
 grid.diagonal_mode=AStarGrid2D.DIAGONAL_MODE_NEVER
 grid.default_compute_heuristic=AStarGrid2D.HEURISTIC_MANHATTAN
 grid.default_estimate_heuristic=AStarGrid2D.HEURISTIC_MANHATTAN
 reset()

func reset()->void:
 folk.clear();homes.clear();works.clear();threat.clear();live.clear()
 marts.clear();posts.clear();crew.clear();land=null;war=false
 foes.clear();crowd.clear();alarm=-10.0
 key=-Vector4i.ONE
 open=false;mark=0;goal=0;clock=0.0;scan_at=0.0;spawn_at=0.0
 rng.seed=1847
 indoor.reset()

func advance(g:Variant,dt:float)->void:
 var now:float=g.now
 if now<clock:reset()
 clock=now
 if sheet==null:return
 var w:W=g.w
 if w==null:return
 var fight:bool=g.phase=="fight"
 var tag:Vector4i=Vector4i(w.changes.size(),w.uid,w.lots.size(),1 if fight else 0)
 # 布局变化立即刷新（含暂停）；其余状态每半秒汇总。
 if tag!=key or (dt>0.0 and now>=scan_at):
  key=tag
  scan_at=now+.5
  scan(g)
  settle(now)
  if dt>0.0:
   enlist(now)
   indoor.assign(crew,w.lots)
 if dt<=0.0:
  # 恢复运行的首帧重新汇总，捕捉暂停中的停工切换。
  scan_at=0.0
  return
 indoor.advance(self,now,minf(dt,.2))
 if not open:return
 budget=PATHS_PER_FRAME
 if count(false)<goal and now>=maxf(spawn_at,alarm+3.0):
  spawn_at=now+.2
  spawn(now)
 var delta:float=minf(dt,.2)
 for i in range(folk.size()-1,-1,-1):
  var p:Person=folk[i]
  if not step(p,now,delta):
   folk.remove_at(i)
   continue
  var gone:bool=p.quit or p.state==HIDE or (p.flee and now>=p.until)
  p.alpha=move_toward(p.alpha,0.0 if gone else 1.0,delta*(1.0 if gone and p.flee else 3.0))
  if p.act>0:
   var ready:bool=p.busy and p.state==IDLE and not p.flee and not gone
   p.gear=move_toward(p.gear,1.0 if ready else 0.0,delta*4.0)
  if p.quit and p.alpha<=.01:folk.remove_at(i)

# 每半秒汇总一次地点与威胁；仅布局变化时重建寻路网格。
func scan(g:Variant)->void:
 var w:W=g.w
 var fight:bool=g.phase=="fight"
 var stamp:int=w.changes.size()*32+(17 if fight else 5)
 var box:Rect2i=Rect2i()
 var people:int=0
 land=w;war=fight
 homes.clear();works.clear();marts.clear();posts.clear();crew.clear();hub=Rect2i()
 for b:Dictionary in w.lots.values():
  if not g.standing(b):continue
  var id:int=b.id
  var kind:String=b.kind
  var area:Rect2i=b.rect
  var shut:bool=kind.ends_with("gate") and w.building(b)
  stamp=posmod(stamp*31+id*7+W.idx(area.position)*8+area.size.x+(500009 if shut else 0),1000000007)
  box=area if box.size==Vector2i.ZERO else box.merge(area)
  if kind=="hall":hub=area
  var site:bool=w.building(b)
  if HOMES.has(kind):
   # 只算真实入住者；新建工地无人，升级保留旧住户。
   if site and not b.get("upgrading",false):continue
   var n:int=clampi(int(b.get("residents",0)),0,int(w.home_capacity(b)))
   if n>0:
    people+=n
    homes.append(area)
   continue
  # 连续墙不在 JOBS 中，因此不设岗。
  if not JOBS.has(kind):continue
  if not site and (b.get("disabled",false) or not b.get("staffed",false)):continue
  var post:Dictionary={"id":id,"rect":area,"kind":kind,"job":2 if site else int(JOBS[kind]),"act":indoor.duty(kind,site)}
  works.append(post)
  if not site and indoor.plans.has(kind):crew[id]=area
  else:posts[id]=post
  if not site and (kind=="market" or kind=="warehouse"):marts.append(post)
 live.clear()
 live[middle(hub)]=0
 for r:Rect2i in homes:live[middle(r)]=0
 for s:Dictionary in works:live[middle(s.rect)]=s.id
 if hub.size==Vector2i.ZERO:
  if not homes.is_empty():hub=homes[0]
  elif not works.is_empty():hub=works[0].rect
  else:
   open=false;folk.clear()
   return
 if stamp!=mark or not open:
  mark=stamp;open=true
  for p:Person in folk:
   if p.flee:p.path.clear()
  var limit:Rect2i=Rect2i(hub.get_center()-Vector2i.ONE*REACH,Vector2i.ONE*REACH*2)
  rebuild(w,box.grow(8).intersection(limit).intersection(Rect2i(0,0,W.N,W.N)),fight)
 goal=0 if people<=0 else clampi(roundi(people/RESIDENTS_PER_FOLK),1,MAX_STROLL)
 appoint(g)
 # 每格只留一名活敌：粗桶用于快速排除，桶内坐标用于实际测距。
 threat.clear();foes.clear();crowd.clear()
 for i in range(0,w.units.size(),W.STRIDE):
  if w.units[i+3]<=0:continue
  var at:Vector2=Vector2(w.units[i],w.units[i+1])
  var c:Vector2i=Vector2i(at)
  if crowd.has(c) or not g.veil.sees(g,at):continue
  crowd[c]=true
  var k:Vector2i=c/BUCKET
  if foes.has(k):
   foes[k].append(at)
   continue
  foes[k]=[at]
  for y in range(-1,2):
   for x in range(-1,2):threat[k+Vector2i(x,y)]=true

func middle(area:Rect2i)->Vector2:
 return Vector2(area.position)+Vector2(area.size)*.5

# 刷新后移除被覆盖者；目的地停用或被毁者停手并重新选择。
func settle(now:float)->void:
 for i in range(folk.size()-1,-1,-1):
  var p:Person=folk[i]
  if not can(p,Vector2i(p.pos)) or not can(p,Vector2i(p.pos+p.lane)):
   folk.remove_at(i)
   continue
  if p.staff:
   # 拆除立即消失；停工、缺人、断网或完工换岗则淡出。
   var site:Dictionary=job_site(p.work)
   if int(site.get("job",-1))!=p.job or int(site.get("act",p.act))!=p.act:
    if land.lots.has(p.work):p.quit=true
    else:folk.remove_at(i)
   continue
  if goal==0:p.quit=true
  if p.flee or not p.deed:continue
  if p.state!=WALK and not (p.state==IDLE and p.busy):continue
  if live.has(p.face) and (not p.outbound or p.work==0 or live[p.face]==p.work):continue
  if p.state==WALK:p.outbound=not p.outbound
  p.state=IDLE;p.busy=false;p.until=now

func rebuild(w:W,region:Rect2i,fight:bool)->void:
 grid.region=region
 grid.update()
 for y in range(region.position.y,region.end.y):
  for x in range(region.position.x,region.end.x):
   var c:Vector2i=Vector2i(x,y)
   grid.set_point_solid(c,blocked(w,c,fight))

func passable(c:Vector2i)->bool:
 return grid.is_in_boundsv(c) and not grid.is_point_solid(c)

func blocked(w:W,c:Vector2i,fight:bool)->bool:
 var i:int=W.idx(c)
 var b:Variant=w.lots.get(w.occ[i])
 # 平时可穿完工城门，施工与战时关闭。
 if b!=null:return fight or not String(b.kind).ends_with("gate") or w.building(b)
 return not w.buildable(i)

# 岗位工人可在寻路网格外的远郊活动，按需只查单格。
func roam(c:Vector2i)->bool:
 if grid.is_in_boundsv(c):return not grid.is_point_solid(c)
 return land!=null and Rect2i(0,0,W.N,W.N).has_point(c) and not blocked(land,c,war)

func can(p:Person,c:Vector2i)->bool:
 return roam(c) if p.staff else passable(c)

func count(staff:bool)->int:
 var n:int=0
 for p:Person in folk:
  if p.staff==staff and not p.quit:n+=1
 return n

func danger(c:Vector2i)->bool:
 return not threat.is_empty() and threat.has(c/BUCKET)

func pick(a:Array)->Variant:
 return a[rng.randi_range(0,a.size()-1)]

# 优先选朝向镜头的两侧，避免人被建筑挡住。
func sides(area:Rect2i)->Array:
 var front:Array[Vector2i]=[]
 var back:Array[Vector2i]=[]
 for x in range(area.position.x,area.end.x):
  front.append(Vector2i(x,area.end.y))
  back.append(Vector2i(x,area.position.y-1))
 for y in range(area.position.y,area.end.y):
  front.append(Vector2i(area.end.x,y))
  back.append(Vector2i(area.position.x-1,y))
 return [front,back]

func door(area:Rect2i)->Vector2i:
 for line:Array in sides(area):
  var spots:Array=line.filter(passable)
  if spots.is_empty():continue
  var c:Vector2i=pick(spots)
  return c
 return NONE

func stroll()->Vector2i:
 for n in 12:
  var c:Vector2i=hub.get_center()+Vector2i(rng.randi_range(-7,7),rng.randi_range(-7,7))
  if passable(c):return c
 return door(hub)

func job_site(id:int)->Dictionary:
 return posts.get(id,{})

# 岗位超出预算时：画面内优先，其次保留在岗者，最后取离镜头近的。
func appoint(g:Variant)->void:
 var list:Array=posts.values()
 if list.size()>MAX_STAFF:
  var held:Dictionary={}
  for p:Person in folk:
   if p.staff and not p.quit:held[p.work]=true
  var size:Vector2=g.screen()
  var zoom:float=g.zoom
  var focus:Vector2=g.center
  var view:Rect2=Rect2(Vector2.ZERO,size).grow(zoom*1.5)
  for s:Dictionary in list:
   var at:Vector2=middle(s.rect)
   var spot_at:Vector2=g.pt(at)
   var seen:bool=view.has_point(spot_at)
   var rank:float=float(posmod(int(s.id)*7919,997)) if seen else 2000.0+at.distance_to(focus)
   if not held.has(s.id):rank+=1000.0
   s["rank"]=rank
  list.sort_custom(func(a:Dictionary,b:Dictionary)->bool:return float(a.rank)<float(b.rank))
  list.resize(MAX_STAFF)
 posts.clear()
 for s:Dictionary in list:posts[s.id]=s

# 每栋选一格：朝镜头、开阔处优先；城门只站内侧两端，让出通道。
func station(s:Dictionary,taken:Dictionary)->Vector2i:
 var area:Rect2i=s.rect
 var gate:bool=String(s.kind).ends_with("gate")
 var mid:Vector2i=area.position+area.size/2
 var core:Vector2=middle(area)
 var home:Vector2=middle(hub)
 var lines:Array=sides(area)
 var best:Vector2i=NONE
 var top:float=-INF
 for n in lines.size():
  for c:Vector2i in lines[n]:
   if taken.has(c) or not roam(c):continue
   if gate and (c.x==mid.x or c.y==mid.y):continue
   var at:Vector2=Vector2(c)+HALF
   var score:float=0.0
   if gate:score=-at.distance_to(home)
   else:
    score=-4.0*n-at.distance_to(core)*.3+rng.randf()*.3
    for k in 4:
     if roam(c+STEPS[k]):score+=.6
   if score>top:
    top=score
    best=c
 return best

# 为空缺岗位补人；场地封死或有敌情则空着，不去别处上班。
func enlist(now:float)->void:
 var held:Dictionary={}
 var taken:Dictionary={}
 for p:Person in folk:
  if p.staff and not p.quit:
   held[p.work]=true
   taken[p.desk]=true
 for s:Dictionary in posts.values():
  if folk.size()>=MAX_FOLK:return
  if held.has(s.id):continue
  var at:Vector2i=station(s,taken)
  if at==NONE or danger(at):continue
  taken[at]=true
  var area:Rect2i=s.rect
  var kind:String=s.kind
  var p:Person=Person.new()
  p.staff=true
  p.work=s.id
  p.job=s.job
  p.act=int(s.get("act",0))
  p.desk=at
  p.fixed=kind=="hall" or kind.ends_with("gate")
  p.pos=Vector2(at)+HALF
  p.face=middle(area)
  # 贴近墙根站立，不占路中。
  p.seat=(p.pos.clamp(Vector2(area.position),Vector2(area.end))-p.pos)*.4
  if kind.ends_with("gate"):p.seat=Vector2((at-area.position-area.size/2).sign())*.25
  p.lane=p.seat
  p.shift=p.seat
  p.pace=rng.randf_range(.36,.5)
  p.busy=true
  p.deed=true
  p.dir=bearing(p)
  p.until=now+rng.randf_range(2.0,7.0)
  p.look=now+rng.randf_range(0.0,.3)
  folk.append(p)

# 五步内的小广搜，去程与原路返程一次算好。
func errand(p:Person)->bool:
 budget-=1
 var from:Vector2i=Vector2i(p.pos)
 var came:Dictionary={from:from}
 var deep:Dictionary={from:0}
 var queue:Array[Vector2i]=[from]
 var ends:Array[Vector2i]=[]
 var i:int=0
 while i<queue.size():
  var c:Vector2i=queue[i]
  var n:int=deep[c]
  i+=1
  if n>=3 and not danger(c):ends.append(c)
  if n>=5:continue
  for k in 4:
   var to:Vector2i=c+STEPS[k]
   if came.has(to) or not roam(to):continue
   came[to]=c
   deep[to]=n+1
   queue.append(to)
 if ends.is_empty():return false
 var at:Vector2i=pick(ends)
 p.path.clear();p.back.clear()
 while at!=from:
  p.path.push_front(at)
  at=came[at]
  p.back.append(at)
 p.state=WALK;p.busy=false;p.outbound=true
 p.carry=rng.randf()<.6
 p.stride=0.0
 return true

# 岗位循环：干活、挪步张望，偶尔短途送货后原路返回。
func serve(p:Person,now:float,dt:float)->bool:
 if p.state==HIDE:return false
 if p.state==WALK:
  if not p.path.is_empty():
   # 前路被封：就地淡出，由岗位处重新派人。
   if roam(p.path[0]):tread(p,1.0,dt)
   else:p.quit=true
   return true
  p.state=IDLE
  p.stride=0.0
  if p.outbound:p.until=now+rng.randf_range(1.0,2.2)
  else:
   p.carry=false
   p.busy=true
   p.dir=bearing(p)
   p.until=now+rng.randf_range(3.0,7.0)
  return true
 if p.lane!=p.shift:
  var d:Vector2=p.shift-p.lane
  var move:float=p.pace*.5*dt
  p.dir=heading(d)
  p.stride+=minf(move,d.length())
  p.lane=p.lane.move_toward(p.shift,move)
  if p.lane==p.shift:
   p.stride=0.0
   p.busy=rng.randf()<.8
   var gaze:Vector2=p.face-p.pos-p.lane
   p.dir=bearing(p) if p.busy else heading(-gaze)
  return true
 if now<p.until or p.quit:return true
 if p.outbound:
  p.outbound=false
  p.carry=not p.carry
  p.state=WALK
  p.path=p.back
  p.back=[]
  return true
 if not p.fixed and not war and budget>0 and rng.randf()<.2 and errand(p):return true
 p.busy=false
 p.shift=p.seat+Vector2(rng.randf_range(-.08,.08),rng.randf_range(-.08,.08))
 p.until=now+rng.randf_range(3.5,8.0)
 return true

func spawn(now:float)->void:
 var area:Rect2i=hub
 if not homes.is_empty():area=pick(homes)
 var at:Vector2i=door(area)
 if at==NONE:at=door(hub)
 if at==NONE or danger(at):return
 var p:Person=Person.new()
 p.pos=Vector2(at)+HALF
 p.lane=Vector2(rng.randf_range(-.2,.2),rng.randf_range(-.2,.2))
 p.pace=rng.randf_range(.36,.5)
 p.until=now+rng.randf_range(0.0,.8)
 p.chat=now+rng.randf_range(2.0,8.0)
 folk.append(p)

func route(p:Person,to:Vector2i)->bool:
 budget-=1
 var from:Vector2i=Vector2i(p.pos)
 if to==NONE or to==from or not passable(from) or not passable(to):return false
 var way:Array[Vector2i]=grid.get_id_path(from,to)
 if way.size()<2:return false
 way.remove_at(0)
 p.path=way;p.state=WALK;p.busy=false
 return true

# 流动居民在住处/市政厅与集市、仓库之间往返，或散步串门；不占岗位。
func choose(p:Person,now:float)->void:
 if budget<=0:return
 var out:bool=not p.outbound
 var area:Rect2i=hub
 var to:Vector2i=NONE
 var deed:bool=true
 if out:
  var s:Dictionary={}
  if not marts.is_empty() and rng.randf()<.4:s=pick(marts)
  p.work=int(s.get("id",0))
  if not s.is_empty():area=s.rect
  elif not homes.is_empty() and rng.randf()<.5:area=pick(homes)
  else:
   to=stroll()
   deed=false
 elif not homes.is_empty() and rng.randf()<.75:area=pick(homes)
 if to==NONE:to=door(area)
 if to==NONE or danger(to) or not route(p,to):
  p.busy=false
  p.until=now+rng.randf_range(.8,2.0)
  return
 p.outbound=out;p.deed=deed;p.flee=false
 p.face=middle(area)
 p.carry=p.job==1 or (not out and p.work>0 and rng.randf()<.75)

# 返回视野内的一名活敌；没有则为 INF。
func spot(at:Vector2)->Vector2:
 var k:Vector2i=Vector2i(at)/BUCKET
 if not threat.has(k):return Vector2.INF
 for y in range(-1,2):
  for x in range(-1,2):
   for f:Vector2 in foes.get(k+Vector2i(x,y),[]):
    if f.distance_squared_to(at)<SIGHT*SIGHT and sees(at,f):return f
 return Vector2.INF

func sees(a:Vector2,b:Vector2)->bool:
 var n:int=ceili(a.distance_to(b)*2.0)
 for i in range(1,n):
  var c:Vector2i=Vector2i(a.lerp(b,float(i)/n))
  if c!=Vector2i(b) and grid.is_in_boundsv(c) and grid.is_point_solid(c):return false
 return true

# 先回头惊觉，再奔逃；until 之后边跑边淡出。
func escape(p:Person,foe:Vector2,now:float)->void:
 p.flee=true;p.carry=false;p.busy=false;p.deed=false
 p.path.clear()
 p.state=WALK
 p.dir=heading(foe-p.pos)
 p.veer=rng.randf_range(-.9,.9)
 p.wake=now+rng.randf_range(.1,.3)
 p.until=p.wake+rng.randf_range(1.5,2.8)

# 小范围广搜：只走可通行格，沿各自偏转的背敌方向散开。
func bolt(p:Person)->bool:
 budget-=1
 var from:Vector2i=Vector2i(p.pos)
 var k:Vector2i=from/BUCKET
 var push:Vector2=Vector2.ZERO
 for y in range(-1,2):
  for x in range(-1,2):
   for f:Vector2 in foes.get(k+Vector2i(x,y),[]):
    var d:Vector2=p.pos-f
    push+=d/maxf(.2,pow(d.length(),3.0))
 if push.length_squared()>.000001:p.away=push.normalized().rotated(p.veer)
 var came:Dictionary={from:from}
 var queue:Array[Vector2i]=[from]
 var best:Vector2i=from
 var top:float=-INF
 var i:int=0
 while i<queue.size():
  var c:Vector2i=queue[i]
  i+=1
  if c!=from:
   var rel:Vector2=Vector2(c-from)
   var risk:Array=foes.get(c/BUCKET,[])
   var score:float=rel.dot(p.away)-absf(rel.cross(p.away))*.3-mini(risk.size(),8)*.5+rng.randf()
   if score>top:
    top=score
    best=c
  for s:Vector2i in STEPS:
   var n:Vector2i=c+s
   var r:Vector2i=n-from
   if maxi(absi(r.x),absi(r.y))>RUN or Vector2(r).dot(p.away)<-2.0:continue
   if came.has(n) or crowd.has(n) or not can(p,n):continue
   # 斜跑不切墙角。
   if s.x!=0 and s.y!=0 and not (can(p,c+Vector2i(s.x,0)) and can(p,c+Vector2i(0,s.y))):continue
   came[n]=c
   queue.append(n)
 if best==from:return false
 p.path.clear()
 while best!=from:
  p.path.push_front(best)
  best=came[best]
 return true

func run(p:Person,now:float,dt:float)->void:
 if now>=p.until and p.alpha<=.01:
  p.path.clear()
  p.state=HIDE
  p.until=now+rng.randf_range(2.0,4.0)
  return
 if now<p.wake:return
 if not p.path.is_empty():
  if not can(p,p.path[0]) or crowd.has(p.path[mini(1,p.path.size()-1)]):p.path.clear()
  else:tread(p,RUSH,dt)
 if p.path.is_empty() and budget>0 and not bolt(p):p.wake=now+.3

func arrive(p:Person,now:float)->void:
 if p.flee or (not p.outbound and rng.randf()<.4):p.state=HIDE
 else:
  p.state=IDLE
  p.busy=p.deed
  p.dir=heading(p.face-p.pos)
 p.until=now+rng.randf_range(2.0,5.0)

func meet(p:Person,now:float)->void:
 if p.flee or now<p.chat:return
 for q in folk:
  if q==p or q.staff or q.quit or q.state!=WALK or q.flee or now<q.chat:continue
  if q.pos.distance_squared_to(p.pos)>1.2:continue
  p.chat=now+rng.randf_range(10.0,18.0)
  q.chat=now+rng.randf_range(10.0,18.0)
  if rng.randf()<.4:return
  var gap:Vector2=q.pos+q.lane-p.pos-p.lane
  p.dir=heading(gap);q.dir=heading(-gap)
  p.state=TALK;q.state=TALK
  p.until=now+rng.randf_range(1.5,3.0);q.until=p.until
  return

# 返回 false 表示移除该居民，之后按目标人数补充。
func step(p:Person,now:float,dt:float)->bool:
 var here:Vector2i=Vector2i(p.pos)
 if not can(p,here):return false
 if now>=p.look:
  p.look=now+rng.randf_range(.18,.3)
  var foe:Vector2=spot(p.pos)
  if foe.is_finite():
   alarm=now
   if not p.flee and p.state!=HIDE:escape(p,foe,now)
 if p.flee and p.state!=HIDE:
  run(p,now,dt)
  return true
 if p.staff:return serve(p,now,dt)
 match p.state:
  HIDE:
   if now<p.until or danger(here):return true
   if p.flee:
    # 警报解除后从住处出门，不在野外原地浮现。
    var area:Rect2i=hub
    if not homes.is_empty():area=pick(homes)
    var at:Vector2i=door(area)
    if now<alarm+3.0 or at==NONE or danger(at):
     p.until=now+rng.randf_range(.5,1.5)
     return true
    p.pos=Vector2(at)+HALF
    p.outbound=false
   p.state=IDLE;p.busy=false;p.flee=false;p.until=now
   return true
  TALK:
   if now>=p.until:p.state=WALK
   return true
  IDLE:
   if now<p.until or p.quit:return true
   if count(false)>goal:
    p.quit=true
    return true
   choose(p,now)
   return true
 if p.path.is_empty():
  arrive(p,now)
  return true
 if not passable(p.path[0]):
  # 前路被新建筑封住：保持本趟去向，重新选路。
  p.state=IDLE;p.busy=false;p.flee=false;p.until=now
  p.outbound=not p.outbound
  return true
 if not tread(p,1.0,dt):return true
 if p.path.is_empty():arrive(p,now)
 else:meet(p,now)
 return true

# 走向下一格，抵达格心时返回 true。
func tread(p:Person,speed:float,dt:float)->bool:
 var to:Vector2=Vector2(p.path[0])+HALF
 var d:Vector2=to-p.pos
 var gap:float=d.length()
 var move:float=p.pace*speed*dt
 if gap>.001:p.dir=heading(d)
 p.stride+=minf(move,gap)
 if move<gap:
  p.pos+=d/gap*move
  return false
 p.pos=to
 p.path.remove_at(0)
 return true

# 在岗朝向由岗位动作决定，无动作者面向建筑。
func bearing(p:Person)->int:
 var v:Vector2=p.face-p.pos-p.lane
 if p.act>0:v=indoor.gaze(p.act,-v,p.seat)
 return heading(v)

func heading(v:Vector2)->int:
 var s:Vector2=Vector2((v.x-v.y)*.5,(v.x+v.y)*.295)
 return posmod(roundi(s.angle()/(PI*.25)),8)

# 先铺阴影并加入主场景深度队列，第四项为居民下标。
func collect(g:Variant,items:Array,mask:Rect2)->void:
 if sheet==null:return
 var zoom:float=g.zoom
 for i in folk.size():
  var p:Person=folk[i]
  if p.alpha<.03:continue
  var at:Vector2=g.pt(p.pos+p.lane)
  if not mask.has_point(at):continue
  g.haze(at,Vector2(.19,.08)*.88*zoom,Color(.03,.027,.03,.75*smoothstep(0.0,1.0,p.alpha)))
  items.append([at.y,0,at,i])

func draw(g:Variant,i:int,at:Vector2)->void:
 var p:Person=folk[i]
 if p.gear>0.0 and not p.flee:
  indoor.outdoor(g,self,p,at)
  return
 var cower:bool=p.flee and p.path.is_empty()
 var act:bool=cower or p.state==TALK or (p.state==IDLE and p.busy)
 var row:int=p.job*3+(2 if act else 1 if p.carry else 0)
 var frame:int=0
 if act:frame=int((clock+p.pace*20.0)*(15.0 if cower else 7.0))%8
 elif p.state==WALK or p.staff:frame=int(p.stride*(15.0 if p.flee else 28.0))%8
 var zoom:float=g.zoom
 var k:float=zoom*SCALE
 if p.flee:
  # 以脚底为原点前倾、摆动与颠簸；惊觉或被困时后仰发抖。
  var ahead:Vector2=Vector2.from_angle(p.dir*PI*.25)
  var beat:float=(clock*22.0+p.pace*50.0) if cower else (p.stride*15.0*TAU/8.0)
  var lean:float=-.12 if cower else (.32+.06*sin(beat*2.0))
  var sway:float=sin(beat)*(.05 if cower else .1)
  var hop:float=absf(sin(beat))*(.012 if cower else .03)*zoom
  g.draw_set_transform_matrix(Transform2D(Vector2.RIGHT,
   Vector2(sway-ahead.x*lean,1.0-ahead.y*lean*.5),at-Vector2(0,hop)))
  at=Vector2.ZERO
 g.draw_texture_rect_region(sheet,Rect2(at-FOOT*k,Vector2.ONE*CELL*k),
  Rect2((p.dir*8+frame)*CELL,row*CELL,CELL,CELL),Color(1,1,1,smoothstep(0.0,1.0,p.alpha)))
 if p.flee:g.draw_set_transform(Vector2.ZERO)
