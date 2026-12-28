extends RefCounted
# Wall runs, live joint previews and joinery. Never edits the simulation
# except through w.place_run() on release. g is never stored.
const W=preload("res://world.gd")
const S=preload("res://structures.gd")
const DIRS:Array[Vector2i]=[Vector2i.LEFT,Vector2i.RIGHT,Vector2i.UP,Vector2i.DOWN]
const HALF=Vector2(.5,.5)
const BASE={"stone_wall":"wall","stone_gate":"gate"}
const EDGE=Color("98d7ba")
const AMBER=Color("ffc274")
const GHOST=Color(.94,1.35,1.28,.76)
const DENIED=Color(1.0,.7,.38,.46)

var dragging:=false
var start:=Vector2i.ZERO
var kind:=""
var axis:=0
var path:Array[Vector2i]=[]
var fresh:Array[Vector2i]=[]
var order:Array[Vector2i]=[]
var ghost:Dictionary={} # cell -> [kind, turn]
var changed:Dictionary={} # existing wall cell -> preview art key
var reason:=""
var stop:=-1
var joined:=0
var signature:Array=[]
var quote:Dictionary={} # 当前方案合计：cash、need、jobs
var lifted:=0 # 其中原位升级的数量

func begin(g,p:Vector2i)->void:
 dragging=true
 start=p
 var tool:String=g.tool
 kind=tool if S.SEGMENTS.has(tool) else "wall"
 _plan(g,p)

func cancel()->void:
 dragging=false
 _clear()

func _clear()->void:
 path.clear();fresh.clear();order.clear();ghost.clear();changed.clear();signature.clear()
 reason="";stop=-1;joined=0;kind="";quote={};lifted=0

func prepare(g,active:bool)->void:
 var tool:String=g.tool
 if dragging and tool!=kind:cancel()
 if not active or not S.rotates(tool):
  # Crossing the HUD during a drag retains the last valid plan.
  if not dragging and not signature.is_empty():_clear()
  return
 var w:W=g.w
 var goal:Vector2i=g.hover
 var facing:int=g.turn
 var next:Array=[tool,dragging,start,goal,facing,S.stock(w),w.uid,w.lots.size(),w.wave,w.map_mode,w.seed_id,w.total,w.tick,int(w.clock*20),w.changes.size(),w.vision_version,w.borders_enabled]
 if next==signature:return
 kind=tool
 _plan(g,goal)
 signature=next

# 纯升级不增加建筑 ID，截短的墙也可能成功。单独返回是否成交。
func release(g,p:Vector2i)->Dictionary:
 if not dragging:return {"placed":false,"message":""}
 _plan(g,p) # Units, cash and occupancy may have changed since the last frame.
 var points:Array[Vector2i]=fresh.duplicate()
 var why:=reason
 var facing:=axis
 var built:=kind
 cancel()
 if points.is_empty():return {"placed":false,"message":why if why!="" else "已有城墙"}
 var result:String=g.w.place_run(points,facing,built)
 if result!="":return {"placed":false,"message":result}
 return {"placed":true,"message":why}

func _route(a:Vector2i,b:Vector2i,first:int)->void:
 var p:=a
 path.append(p)
 for leg in 2:
  if (leg==0)==(first==0):
   while p.x!=b.x:
    p.x+=signi(b.x-p.x)
    path.append(p)
  else:
   while p.y!=b.y:
    p.y+=signi(b.y-p.y)
    path.append(p)

func _lot(w:W,p:Vector2i)->Dictionary:
 if p.x<0 or p.y<0 or p.x>=W.N or p.y>=W.N:return {}
 var id:int=w.occ[p.y*W.N+p.x]
 return w.lots[id] if id!=0 and w.lots.has(id) else {}

# 工具脚印中心格（即指针所在格）压着的、可原位升级的旧门墙。
func under(w:W,type:String,p:Vector2i,facing:int)->Dictionary:
 if not BASE.has(type):return {}
 var b:=_lot(w,p+(W.shape(type,facing)-Vector2i.ONE)/2)
 if b.is_empty() or b["kind"]!=BASE[type] or w.building(b):return {}
 return b

func _plan(g,goal:Vector2i)->void:
 var w:W=g.w
 path.clear();fresh.clear();order.clear();ghost.clear();changed.clear();signature.clear()
 reason="";stop=-1;joined=0;quote={};lifted=0
 axis=g.turn
 if kind in S.GATES:
  var gate:=under(w,kind,goal,axis)
  if gate.is_empty():
   var bill:Dictionary=w.cost(kind,Rect2i(goal,W.shape(kind,axis)))
   quote={"cash":int(W.TYPES[kind][5]),"need":bill,"jobs":int(W.JOBS.get(kind,0))}
   reason=w.check(kind,goal,axis)
   if reason=="":reason=S.lacking(w,bill)
  else:
   # 吸附到旧门：位置与朝向都沿用原门。
   quote=w.upgrade_info(int(gate["id"]))
   goal=(gate["rect"] as Rect2i).position
   axis=gate["turn"]
   reason=quote.get("error","")
   lifted=1
  path.append(goal)
  if reason!="":
   stop=0
   return
  for i in 3:ghost[goal+DIRS[axis*2+1]*i]=[kind,axis]
  for e in 2:
   var side:=axis*2+e
   if _solid(w,goal+DIRS[side]*(1 if e==0 else 3),side):joined+=1
 else:
  _route(start if dragging else goal,goal,axis)
  if path.size()>1:
   if start.y==goal.y:axis=0
   elif start.x==goal.x:axis=1
  var cost:int=W.TYPES[kind][5]
  var goods:Dictionary=w.cost(kind,Rect2i(goal,Vector2i.ONE))
  # 逐段累加，预算用尽即止；末尾只用 run_cost 复核一次。
  var cash:int=0
  var crew:int=0
  var needs:Dictionary={}
  for i in path.size():
   var p:=path[i]
   var b:=_lot(w,p)
   var old:String=b.get("kind","")
   var base:=under(w,kind,p,axis)
   if S.SEGMENTS.has(old) and base.is_empty():
    joined+=1
    continue
   if old in S.GATES:
    var along:int=b["turn"]
    var ok:=path.size()>1
    if i>0 and _axis(p-path[i-1])!=along:ok=false
    if i+1<path.size() and _axis(path[i+1]-p)!=along:ok=false
    if ok:
     joined+=1
     continue
    reason="城门仅两端门柱可接墙"
   else:
    if base.is_empty():
     # 此处 free 仅用于跳过逐段预算，边界仍须单独检查。
     reason=w.border_problem(Rect2i(p,Vector2i.ONE))
     if reason=="" and not w.is_unlocked(kind):reason=W.research_need(kind)
     if reason=="":reason=w.check(kind,p,axis,0,true)
     cash+=cost
     crew+=int(W.JOBS.get(kind,0))
     w.add_materials(needs,goods)
    else:
     var info:Dictionary=w.upgrade_info(int(base["id"]))
     reason=info.get("error","")
     cash+=int(info.get("cash",0))
     w.add_materials(needs,info.get("need",{}))
    if reason=="" and cash>w.cash:reason="建造预算不足"
    if reason=="":reason=S.lacking(w,needs)
    if reason=="" and crew>w.available:reason="工人不足"
   if reason!="":
    stop=i
    break
   fresh.append(p)
   ghost[p]=[kind,axis]
   if not base.is_empty():
    ghost[p]=[kind,int(base["turn"])]
    lifted+=1
  if not fresh.is_empty():
   quote=w.run_cost(fresh,axis,kind)
   var fault:String=quote.get("error","")
   if fault!="":
    reason=fault;stop=0;lifted=0;quote={}
    fresh.clear();ghost.clear()
  order=fresh.duplicate()
  order.sort_custom(func(a:Vector2i,b:Vector2i)->bool:return a.x+a.y<b.x+b.y or (a.x+a.y==b.x+b.y and a.x<b.x))
 for c:Vector2i in ghost:
  for d in DIRS:
   var at:=c+d
   if ghost.has(at) or changed.has(at):continue
   var b:=_lot(w,at)
   var near:String=b.get("kind","")
   if S.SEGMENTS.has(near):
    var facing:int=b["turn"]
    changed[at]=S.key(near,facing,_mask(w,at))

func _axis(d:Vector2i)->int:return 0 if d.x!=0 else 1

func _solid(w:W,at:Vector2i,side:int)->bool:
 if ghost.has(at):
  var item:Array=ghost[at]
  return S.connects(item[0],item[1],side)
 var b:=_lot(w,at)
 return not b.is_empty() and S.connects(b["kind"],b["turn"],side)

func _kind(w:W,at:Vector2i)->String:
 if ghost.has(at):return ghost[at][0]
 return _lot(w,at).get("kind","")

func _mask(w:W,p:Vector2i)->int:
 var mask:=0
 for j in 4:
  if _solid(w,p+DIRS[j],j):mask|=1<<j
 return mask

func facade(_g,b:Dictionary,old:String)->String:
 if changed.is_empty() or not S.SEGMENTS.has(b["kind"]):return old
 var area:Rect2i=b["rect"]
 return changed.get(area.position,old)

# Ground survey marks, underneath buildings.
func ground(g)->void:
 if path.is_empty():return
 var w:W=g.w
 if kind in S.GATES:
  var r:=Rect2i(path[0],W.shape(kind,axis))
  var c:=AMBER if stop>=0 else EDGE
  g.diamond(r,Color(c,.1),Color(c,.6),1.3)
  if stop<0:_shadow(g,S.key(kind,axis),Vector2(r.position)+Vector2(r.size)*.5)
  return
 for i in path.size():
  var p:=path[i]
  if stop>=0 and i>=stop:
   var q:Vector2=g.pt(Vector2(p)+HALF)
   g.draw_circle(q,1.7,Color(.65,.66,.63,.4))
   continue
  g.diamond(Rect2i(p,Vector2i.ONE),Color(EDGE,.09),Color(EDGE,.42),1.0)
 for p in order:_shadow(g,S.key(kind,ghost[p][1],_mask(w,p)),Vector2(p)+HALF)

func _shadow(g,k:String,v:Vector2)->void:
 if not g.art.has("s"+k):return
 var spec:Array=g.sizes[k]
 var z:float=g.zoom
 var wide:float=float(spec[0])*z
 var p:Vector2=g.pt(v)
 g.draw_set_transform_matrix(Transform2D(Vector2(.96,0),Vector2(-.72,-.327),p))
 g.image("s"+k,Vector2.ZERO,wide,spec[2],Color(1,1,1,.4),spec[1])
 g.draw_set_transform(Vector2.ZERO)

func _sprite(g,k:String,v:Vector2,tint:Color)->void:
 var spec:Array=g.sizes[k]
 var z:float=g.zoom
 var p:Vector2=g.pt(v)
 g.image(k,p,float(spec[0])*z,spec[2],tint,spec[1])

func overlay(g)->String:
 if path.is_empty():return ""
 var w:W=g.w
 if kind in S.GATES:
  var r:=Rect2i(path[0],W.shape(kind,axis))
  _sprite(g,S.key(kind,axis),Vector2(r.position)+Vector2(r.size)*.5,DENIED if stop>=0 else GHOST)
  if stop>=0:
   _brackets(g,r)
   return reason
  _fit(g,kind,path[0],axis,1.0,GHOST)
  return "原位升级" if lifted>0 else ""
 for p in order:
  var way:int=ghost[p][1]
  _sprite(g,S.key(kind,way,_mask(w,p)),Vector2(p)+HALF,GHOST)
  _fit(g,kind,p,way,1.0,GHOST)
 if stop>=0:
  if path.size()==1 and _lot(w,path[0]).is_empty():
   _sprite(g,S.key(kind,axis,_mask(w,path[0])),Vector2(path[0])+HALF,DENIED)
  _brackets(g,Rect2i(path[stop],Vector2i.ONE))
 if not dragging:return reason if reason!="" else ("原位升级" if lifted>0 else "")
 if fresh.is_empty():return reason
 var text:="%d 段 · %d 金"%[fresh.size(),int(quote.get("cash",0))]
 text+=S.bill(quote.get("need",{}))
 if reason!="":text+=" · "+reason
 return text

func _brackets(g,r:Rect2i)->void:
 var a:=Vector2(r.position)
 var b:=Vector2(r.end)
 var corners:Array[Vector2]=[a,Vector2(b.x,a.y),b,Vector2(a.x,b.y)]
 for i in 4:
  var c:=corners[i]
  var u:=c+(corners[(i+1)%4]-c).normalized()*.27
  var v:=c+(corners[(i+3)%4]-c).normalized()*.27
  var line:=PackedVector2Array([g.pt(u),g.pt(c),g.pt(v)])
  g.draw_polyline(line,Color(.04,.06,.06,.8),4.0,true)
  g.draw_polyline(line,AMBER,1.8,true)

# Called directly after a placed sprite, so painter's order is preserved.
func trim(g,b:Dictionary,_k:String,rect:Rect2)->void:
 var type:String=b["kind"]
 if not S.rotates(type):return
 var view:Vector2=g.screen()
 if not rect.grow(12).intersects(Rect2(Vector2.ZERO,view)):return
 var area:Rect2i=b["rect"]
 var health:=float(b["hp"])/float(W.TYPES[type][6])
 var age:int=int(g.w.tick)-int(b["flash"])
 var tint:=Color.WHITE.lerp(Color(.62,.6,.58),clampf(1.0-health,0,1))
 if age>=0 and age<4:tint=Color(1.45,1.2,1.0)
 _fit(g,type,area.position,b["turn"],health,tint)

func _fit(g,type:String,p:Vector2i,facing:int,health:float,tint:Color)->void:
 var w:W=g.w
 var lit:=health>.4
 var stone:=S.masonry(type)
 if type in S.GATES:
  for e in 2:
   var side:=facing*2+e
   var tip:=p+DIRS[side]*(0 if e==0 else 2)
   var seam:=Vector2(tip)+HALF+Vector2(DIRS[side])*.5
   if not _solid(w,tip+DIRS[side],side):
    if not stone:_post(g,seam-Vector2(DIRS[side])*.09,0,.17,.12,tint,false)
   elif e==0:_clasp(g,seam,facing,tint)
  return
 var mask:=_mask(w,p)
 var joint:=S.joint(mask,facing)
 var c:=Vector2(p)+HALF
 var straight:=joint==3 or joint==12
 # The rear neighbour is already painted: cover its seam from this side.
 for j in [0,2]:
  if not (mask&(1<<j)):continue
  var seam:=c+Vector2(DIRS[j])*.5
  var near:String=_kind(w,p+DIRS[j])
  if near in S.GATES or S.masonry(near)!=stone:_clasp(g,seam,j/2,tint)
  elif not stone and straight and posmod(p.x+p.y,3)==0:_strap(g,seam,j/2,tint)
 if stone:pass
 elif straight:
  for j in 4:
   var bit:=1<<j
   if joint&bit and not (mask&bit):
    _post(g,c+Vector2(DIRS[j])*.42,0,.6,.085,tint,lit)
 else:
  # Front arms hide the lower column, so only its collar rises above them.
  _post(g,c,.36 if mask&10 else 0.0,.7,.12,tint,lit)
 if health<.45:_scar(g,c,0 if joint&3 else 1,tint)

const CAPS:Texture2D=preload("res://art/fx/caps.png")
const POST_HEIGHT:Array[float]=[34.0,68.0,140.0,169.0]
const UNIT:=200.0

# Anchor is measured in atlas pixels from the region's top left.
func _part(g,region:Rect2,anchor:Vector2,p:Vector2,s:Vector2,tint:Color)->void:
 g.draw_texture_rect_region(CAPS,Rect2(p-anchor*s,region.size*s),region,tint)

func _post(g,v:Vector2,lo:float,hi:float,r:float,tint:Color,lit:bool)->void:
 var z:float=g.zoom
 var ground:Vector2=g.pt(v)
 var a:=ground-Vector2(0,lo*z)
 var cell:=3
 if hi<.3:cell=0
 elif lo>.1:cell=1
 elif r>.1:cell=2
 var s:=Vector2(r*z/24.0,(hi-lo)*z/POST_HEIGHT[cell])
 _part(g,Rect2(cell*80,0,80,224),Vector2(40,200),a,s,tint)
 if not lit or hi<.3:return
 var now:float=g.now
 var pulse:=.86+.14*sin(now*2.3+v.x*1.7+v.y*2.9)
 var lamp:=a-Vector2(0,(hi-lo)*z*.55)+Vector2(-r*.5,r*.295)*z
 g.haze(lamp,Vector2(z*.3,z*.25),Color(1,.5,.2,.11*pulse*tint.a))
 var glow:=Color(tint.r*pulse,tint.g*pulse,tint.b*pulse,tint.a)
 _part(g,Rect2(376,4,20,28),Vector2(10,14),lamp,Vector2.ONE*(z/UNIT),glow)

func _strap(g,seam:Vector2,along:int,tint:Color)->void:
 var z:float=g.zoom
 var side:=Vector2(0,.09) if along==0 else Vector2(.09,0)
 var p:Vector2=g.pt(seam+side)
 var region:=Rect2(324+along*24,4,20,80)
 _part(g,region,Vector2(10,40),p-Vector2(0,z*.23),Vector2.ONE*(z/UNIT),tint)

func _clasp(g,seam:Vector2,along:int,tint:Color)->void:
 var z:float=g.zoom
 var side:=Vector2(0,.1) if along==0 else Vector2(.1,0)
 _post(g,seam,.02,.64,.078,tint,false)
 var p:Vector2=g.pt(seam+side)
 var region:=Rect2(324+along*60,96,52,52)
 for h:float in [.19,.44]:
  _part(g,region,Vector2(26,26),p-Vector2(0,h*z),Vector2.ONE*(z/UNIT),tint)

func _scar(g,c:Vector2,along:int,tint:Color)->void:
 var z:float=g.zoom
 var side:=Vector2(0,.1) if along==0 else Vector2(.1,0)
 var p:Vector2=g.pt(c+side)
 _part(g,Rect2(436,2,48,86),Vector2(24,43),p-Vector2(0,z*.24),Vector2.ONE*(z/UNIT),tint)
