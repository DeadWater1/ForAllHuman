extends RefCounted
# 店内岗位（纯表现层）：完工在岗的农场、市场各有两名固定工人，按剧本循环干活。
# citizens 汇总时用 assign 同步在岗名单，每帧只推进已有班组；不参与寻路、经济与碰撞。
# 停工：停手淡出，留下农具与盖布的秤。缺员：人和道具都撤走。施工：不绘制。
# 受惊：先回头，再沿通道跑开淡出，警报解除后回到原处。暂停：全部冻结。
# 坐标均为原贴图像素（农场宽 562，市场宽 448），绘制时按 rect 缩放；道具单位为百分之一格。
enum {OFF,WALK,HAUL,HOE,WATER,FILL,WEED,REAP,STOW,LIFT,SORT,WEIGH,DEAL}
const WOOD=Color("6e4c31")
const STRAW=Color("c8a057")
const COPPER=Color("b06f3f")
const BRASS=Color("c79a52")
const STEEL=Color("b4b0a2")
const SOIL=Color("59402c")
const CLOTH=Color("756b5a")
const DROP=Color("a9c6c4")
const LEATHER=Color("86603f")
# 描边依次为背光侧、受光侧、顶缘；WORN 提亮工装中间调，暗部仍是暗部。
const EDGES:Array[Vector2]=[Vector2(1,.25),Vector2(-.9,-.3),Vector2(.1,-1)]
const HEMS:Array[Color]=[Color("493629"),Color("80543a"),Color("94643f")]
const WORN=Color(1.5,1.36,1.2)
const WARES:Array[Color]=[Color("9c4f35"),Color("5f7257"),Color("c8a057")]

class Post:
 var time:float=0.0
 var rate:float=1.0
 var alpha:float=0.0
 var duty:bool=false
 var area:Rect2i
 var look:float=0.0
 var scare:float=-1.0
 var calm:float=0.0
 var away:Vector2=Vector2.RIGHT

var plans:Dictionary={}
var crews:Dictionary={}
var rims:Dictionary={}
var clock:float=0.0
var shade:Color=Color.WHITE
# 工装提亮倍率，暗色场地由 scene 调高。
var gleam:float=1.0

func _init()->void:
 # 农场：收割工在西南前景田垄割穗、搬到木箱；照料工在东南田垄取水、松土、浇灌、除草。
 var bin_side:Vector2=Vector2(268,284)
 var near:Vector2=Vector2(232,263)
 var middle:Vector2=Vector2(202,246)
 var far:Vector2=Vector2(172,229)
 var tap:Vector2=Vector2(436,250)
 var half:Vector2=Vector2(466,233)
 var end:Vector2=Vector2(496,216)
 plans["farm"]={"base":562.0,"roles":[
  role(5,"sickle",Vector2(62,166),Vector2(290,297),[
   [WALK,near,45.0],[REAP,near,2.6,3],[HAUL,bin_side,36.0],[STOW,bin_side,.9,1],
   [WALK,middle,45.0],[REAP,middle,2.6,3],[HAUL,bin_side,36.0],[STOW,bin_side,.9,1],
   [WALK,far,45.0],[REAP,far,2.6,3],[HAUL,bin_side,36.0],[STOW,bin_side,.9,1]]),
  role(5,"can",tap,Vector2(528,197),[
   [FILL,tap,1.6,4],[WALK,end,42.0],[HOE,end,3.4,1],
   [WATER,half,15.0],[WEED,half,1.8,3],[WATER,tap,15.0]])]}
 # 市场：店员在左前棚下称重、放货、点钱；理货工在右前通道搬箱并整理柜台。
 var desk:Vector2=Vector2(106,333)
 var shelf:Vector2=Vector2(92,325)
 var pile:Vector2=Vector2(296,350)
 var stall:Vector2=Vector2(338,326)
 var store:Vector2=Vector2(368,309)
 plans["market"]={"base":448.0,"roles":[
  role(1,"scale",Vector2(90,324),Vector2(122,342),[
   [WEIGH,desk,4.6,1],[HAUL,shelf,26.0],[STOW,shelf,1.0,5],
   [DEAL,shelf,2.8,3],[WALK,desk,30.0],[SORT,desk,2.0,5]]),
  role(1,"crate",Vector2(290,353),Vector2(380,302),[
   [LIFT,store,1.2,7],[HAUL,pile,34.0],[STOW,pile,1.0,4],[SORT,pile,3.4,5],
   [WALK,stall,42.0],[SORT,stall,2.4,5],[WALK,store,42.0]])]}

func reset()->void:
 crews.clear()
 clock=0.0

# 剧本条目：[动作,目标,速度] 为移动，[动作,位置,秒数,朝向] 为原地；首尾自动闭合。
func role(job:int,tool:String,lo:Vector2,hi:Vector2,cues:Array)->Dictionary:
 var steps:Array[Dictionary]=[]
 var span:float=0.0
 var last:Array=cues.back()
 var at:Vector2=last[1]
 for q:Array in cues:
  var to:Vector2=q[1]
  var moving:bool=q.size()<4
  var secs:float=float(q[2])
  if moving:secs=maxf(.01,at.distance_to(to)/secs)
  var dir:int=turn(to-at) if moving else int(q[3])
  steps.append({"act":int(q[0]),"a":at,"b":to,"dir":dir,"secs":secs})
  span+=secs
  at=to
 return {"job":job,"tool":tool,"lo":lo,"hi":hi,"steps":steps,"span":span}

func turn(v:Vector2)->int:
 return posmod(roundi(v.angle()/(PI*.25)),8)

func hire(id:int)->Post:
 var p:Post=Post.new()
 p.time=float(posmod(id*37,101))*.41
 p.rate=.94+float(posmod(id*53,13))*.01
 return p

# 载入时从居民图集取出所需工种，压成半灰剪影供描边。
func outline(sheet:Texture2D,cell:int)->void:
 rims.clear()
 var source:Image=sheet.get_image()
 if source==null or source.is_empty():return
 if source.is_compressed():source.decompress()
 for plan:Dictionary in plans.values():
  var r:Dictionary=plan.roles[0]
  var job:int=r.job
  if rims.has(job):continue
  var flat:Image=source.get_region(Rect2i(0,job*3*cell,source.get_width(),3*cell))
  flat.convert(Image.FORMAT_LA8)
  flat.adjust_bcs(1.0,0.0,1.0)
  flat.generate_mipmaps()
  rims[job]=ImageTexture.create_from_image(flat)

# 随 citizens 汇总调用：areas 为在岗建筑的占地，拆除者移除，其余只切换在岗状态。
func assign(areas:Dictionary,lots:Dictionary)->void:
 for id:int in areas:
  if not crews.has(id):crews[id]=hire(id)
 for id:int in crews.keys():
  if not lots.has(id):
   crews.erase(id)
   continue
  var p:Post=crews[id]
  p.duty=areas.has(id)
  if p.duty:p.area=areas[id]

# 仅在时间流动时调用。
func advance(people:Variant,now:float,dt:float)->void:
 clock=now
 for id:int in crews:
  var p:Post=crews[id]
  if p.duty and now>=p.look:
   p.look=now+.25
   var foe:Vector2=fright(people,p.area)
   if foe.is_finite():
    p.calm=now+3.5
    if p.scare<0.0:
     # 尚未露面者直接躲着，不闪现。
     p.scare=now if p.alpha>.1 else maxf(0.0,now-1.0)
     var d:Vector2=Vector2(p.area.position)+Vector2(p.area.size)*.5-foe
     p.away=Vector2((d.x-d.y)*.5,(d.x+d.y)*.295)
  if p.scare>=0.0 and now>=p.calm:p.scare=-1.0
  var here:bool=p.duty and (p.scare<0.0 or now<p.scare+.5)
  p.alpha=move_toward(p.alpha,1.0 if here else 0.0,dt*(1.7 if p.scare>=0.0 else 2.5))
  if p.duty and p.scare<0.0:p.time+=dt*p.rate

# 从占地外沿朝敌人看，城墙与房屋照常遮挡视线。
func fright(people:Variant,area:Rect2i)->Vector2:
 var foes:Dictionary=people.foes
 if foes.is_empty():return Vector2.INF
 var reach:float=people.SIGHT
 var bucket:int=people.BUCKET
 var box:Rect2=Rect2(area).grow(.5)
 var lo:Vector2i=Vector2i(box.position-Vector2.ONE*reach)/bucket
 var hi:Vector2i=Vector2i(box.end+Vector2.ONE*reach)/bucket
 for y in range(lo.y,hi.y+1):
  for x in range(lo.x,hi.x+1):
   for f:Vector2 in foes.get(Vector2i(x,y),[]):
    var edge:Vector2=f.clamp(box.position,box.end)
    if f.distance_squared_to(edge)<reach*reach and people.sees(edge,f):return f
 return Vector2.INF

func cue(r:Dictionary,time:float)->Dictionary:
 var t:float=fposmod(time,float(r.span))
 var n:int=0
 for s:Dictionary in r.steps:
  var secs:float=s.secs
  if t<secs:return {"s":s,"t":t,"n":n}
  t-=secs
  n+=1
 return {"s":r.steps[0],"t":0.0,"n":0}

func stowed(r:Dictionary,c:Dictionary)->int:
 var n:int=c.n
 var total:int=0
 for i in n+1:
  var s:Dictionary=r.steps[i]
  if int(s.act)==STOW and (i<n or float(c.t)>float(s.secs)*.5):total+=1
 return total

# 由 main.structure 在建筑本体之后调用，与建筑共用深度；按前后顺序绘制。
func draw(g:Variant,people:Variant,b:Dictionary,rect:Rect2,tint:Color)->void:
 var kind:String=b.kind
 if not plans.has(kind) or people.sheet==null:return
 var id:int=b.id
 var shut:bool=b.get("disabled",false)
 if not crews.has(id):
  if not shut:return
  crews[id]=hire(id)
 var p:Post=crews[id]
 var gear:float=1.0 if p.duty or shut else p.alpha
 if gear<.02:return
 var plan:Dictionary=plans[kind]
 var base:float=plan.base
 var roles:Array=plan.roles
 var lead:Dictionary=roles[0]
 var mate:Dictionary=roles[1]
 var cool:Color=Color(tint.r,tint.g,tint.b,gear)
 var closed:bool=shut and not p.duty and p.alpha<.3
 if scene(g,people,p,kind,rect,tint,cool,closed):
  g.draw_set_transform(Vector2.ZERO)
  return
 var c:Dictionary=cue(lead,p.time)
 if kind=="farm":
  actor(g,people,p,mate,rect,base,tint)
  actor(g,people,p,lead,rect,base,tint)
  shade=cool
  place(g,rect,base,Vector2(289,299))
  harvest_bin(g,lead,c,closed)
 else:
  shade=cool
  place(g,rect,base,Vector2(275,354))
  stack(g,mate,cue(mate,p.time))
  actor(g,people,p,lead,rect,base,tint)
  shade=cool
  place(g,rect,base,Vector2(127,346))
  var s:Dictionary=c.s
  balance(g,float(c.t) if int(s.act)==WEIGH else -1.0,closed)
  actor(g,people,p,mate,rect,base,tint)
 g.draw_set_transform(Vector2.ZERO)

func place(g:Variant,rect:Rect2,base:float,px:Vector2)->void:
 var zoom:float=g.zoom
 var at:Vector2=rect.position+px*(rect.size.x/base)
 g.draw_set_transform(Vector2.ZERO)
 g.haze(at,Vector2(.24,.11)*zoom,Color(.03,.027,.03,.6*shade.a))
 g.draw_set_transform(at,0.0,Vector2.ONE*zoom*.01)

func actor(g:Variant,people:Variant,p:Post,r:Dictionary,rect:Rect2,base:float,tint:Color)->void:
 if p.alpha<.03:return
 var c:Dictionary=cue(r,p.time)
 var s:Dictionary=c.s
 var act:int=s.act
 var t:float=c.t
 var secs:float=s.secs
 var k:float=t/secs
 var from:Vector2=s.a
 var to:Vector2=s.b
 var px:Vector2=from.lerp(to,k)
 var dir:int=s.dir
 var row:int=0
 var frame:int=int(from.distance_to(px)*float(r.get("gait",.255)))%8
 var bend:float=0.0
 var lean:float=0.0
 var sway:float=0.0
 if p.scare>=0.0:
  # 惊觉回头，再沿本条通道背敌奔跑；到头则缩身发抖。
  act=OFF
  var lo:Vector2=r.lo
  var hi:Vector2=r.hi
  var goal:Vector2=hi if p.away.dot(hi-lo)>=0.0 else lo
  var age:float=clock-p.scare
  var spot:Vector2=px.move_toward(goal,maxf(0.0,age-.2)*130.0)
  var stuck:bool=age<.2 or spot.is_equal_approx(goal)
  var way:Vector2=goal-px if px.distance_to(goal)>2.0 else p.away
  dir=turn(-p.away if age<.2 else way)
  var ran:float=px.distance_to(spot)
  row=2 if stuck else 0
  frame=int(clock*15.0)%8 if stuck else int(ran*.14)%8
  lean=-.12 if stuck else .34
  sway=sin(clock*22.0)*.05 if stuck else sin(ran*.1)*.1
  px=spot
 elif not p.duty:
  # 停工或缺员：停手站直后淡出。
  row=1 if act==HAUL else 0
  frame=0
  act=OFF
 else:
  var hold:float=smoothstep(0.0,.3,t)*(1.0-smoothstep(secs-.3,secs,t))
  var beat:int=int(t*7.0)%8
  match act:
   HAUL:
    row=1
   HOE,DEAL:
    row=2
    frame=beat
   SORT:
    row=2
    frame=beat
    bend=hold*(.22+.12*sin(t*4.8))
   WEIGH:
    row=2
    frame=mini(int(fposmod(t,1.6)*7.0),8)%8
   REAP:
    row=2
    frame=beat
    bend=hold*(.78+.1*sin(t*5.5))
   WEED:
    bend=hold*(.9-.2*absf(sin(t*4.0)))
   LIFT,STOW:
    bend=sin(k*PI)*.9
    row=1 if (k>.5)==(act==LIFT) else 0
   FILL:
    bend=sin(k*PI)*.4
   _:
    var stance:Vector2=posture(act,t,k,hold)
    bend=stance.x
    sway=stance.y
  lean=bend*.55
 var zoom:float=g.zoom
 var size:float=zoom*float(people.SCALE)
 var cell:float=people.CELL
 var foot:Vector2=people.FOOT
 var job:int=r.job
 var tool:String=r.tool
 var solid:float=smoothstep(0.0,1.0,p.alpha)
 var ahead:Vector2=Vector2.from_angle(dir*PI*.25)
 var at:Vector2=rect.position+px*(rect.size.x/base)
 g.draw_set_transform(Vector2.ZERO)
 g.haze(at,Vector2(.167,.07)*zoom,Color(.03,.027,.03,.75*solid))
 # 行业动作背对镜头时，手里的活先画，由身体遮挡。
 var rear:bool=act>=20 and ahead.y<-.1
 var glow:Color=Color(tint.r,tint.g,tint.b,solid)
 if rear:ply(g,tool,act,t,k,dir,at,glow)
 g.draw_set_transform_matrix(Transform2D(Vector2.RIGHT,Vector2(sway-ahead.x*lean,1.0-bend*.28),at))
 var dest:Rect2=Rect2(-foot*size,Vector2.ONE*cell*size)
 var column:float=(dir*8+frame)*cell
 var rim:Texture2D=rims.get(job)
 if rim!=null:
  var part:Rect2=Rect2(column,row*cell,cell,cell)
  var width:float=clampf(zoom*.006,.6,1.3)
  for i in EDGES.size():
   # 剪影为半灰，颜色加倍即原色；淡出时描边先退，不透出身体。
   var hem:Color=HEMS[i]*2.0
   hem.a=.85*solid*solid
   g.draw_texture_rect_region(rim,Rect2(dest.position+EDGES[i]*width,dest.size),part,hem)
 g.draw_texture_rect_region(people.sheet,dest,Rect2(column,(job*3+row)*cell,cell,cell),Color(WORN.r*gleam,WORN.g*gleam,WORN.b*gleam,solid))
 workwear(g,ahead,zoom*.01,solid)
 g.draw_set_transform(Vector2.ZERO)
 if job==5:wade(g,rect,base,px,tint)
 if act!=OFF and not rear:ply(g,tool,act,t,k,dir,at,glow)

func ply(g:Variant,tool:String,act:int,t:float,k:float,dir:int,at:Vector2,glow:Color)->void:
 var zoom:float=g.zoom
 shade=glow
 g.draw_set_transform(at,0.0,Vector2.ONE*zoom*.01)
 gesture(g,tool,act,t,k,dir)
 g.draw_set_transform(Vector2.ZERO)

# 供 trades.gd 覆写：行业动作的俯仰与摇摆、场内布景。
func posture(_act:int,_t:float,_k:float,_hold:float)->Vector2:
 return Vector2.ZERO

func scene(_g:Variant,_people:Variant,_p:Post,_kind:String,_rect:Rect2,_tint:Color,_cool:Color,_closed:bool)->bool:
 return false

# 磨旧的皮背带、腰带与铜扣，随身体倾斜；背对镜头时不画扣。
func workwear(g:Variant,ahead:Vector2,unit:float,a:float)->void:
 var wide:float=2.6-absf(ahead.x)*.9
 var side:float=-1.0 if ahead.x<-.01 else 1.0
 var strap:Color=Color(LEATHER,.7*a)
 g.draw_line(Vector2(-wide*side,-17.0)*unit,Vector2(wide*side,-11.2)*unit,strap,.9*unit)
 g.draw_line(Vector2(-wide,-10.8)*unit,Vector2(wide,-10.8)*unit,strap,.9*unit)
 if ahead.y>-.1:
  g.draw_rect(Rect2(Vector2(ahead.x*1.4-.6,-11.5)*unit,Vector2(1.2,1.4)*unit),Color(BRASS.darkened(.25),a))

# 用农场原图的作物盖住小腿；锯齿顶边按贴图坐标固定，不随人滑动。
func wade(g:Variant,rect:Rect2,base:float,px:Vector2,tint:Color)->void:
 var tex:Texture2D=g.art["farm"]
 var first:int=floori((px.x-15.0)/5.0)
 var marks:Array[Vector2]=[]
 for i in 8:
  var n:int=first+i
  marks.append(Vector2(n*5.0,px.y-8.0-float(posmod(n*7,5))))
 marks.append(Vector2((first+7)*5.0,px.y+4.0))
 marks.append(Vector2(first*5.0,px.y+4.0))
 var points:PackedVector2Array=PackedVector2Array()
 var uvs:PackedVector2Array=PackedVector2Array()
 for m:Vector2 in marks:
  var local:Vector2=m*(rect.size.x/base)
  points.append(rect.position+local)
  uvs.append(local/rect.size)
 g.draw_colored_polygon(points,tint,uvs,tex)

# 手中道具与节奏反馈，原点为脚底。
func gesture(g:Variant,tool:String,act:int,t:float,k:float,dir:int)->void:
 var fwd:Vector2=Vector2.from_angle(dir*PI*.25)*Vector2(1.0,.59)
 var side:float=-1.0 if fwd.x<-.01 else 1.0
 if tool=="can":
  if act==HOE or act==WEED:can(g,Vector2(-side*8.0,-3.0),-side,0.0)
  else:
   var grip:Vector2=fwd*4.0+Vector2(side*3.0,-9.0)
   var tip:float=.45 if act==WATER else 0.0
   can(g,grip,side,tip)
   if act==WATER:
    var nose:Vector2=grip+Vector2(6.6*side,-2.8).rotated(tip*side)
    for i in 7:
     var f:float=fposmod(t*1.7+i*.381,1.0)
     var fall:Vector2=nose+Vector2(side*(f*4.0+float(i%3)-1.0),f*f*11.0)
     g.draw_rect(Rect2(fall,Vector2(.9,2.0)),ink(DROP,1.0-f*.6))
 match act:
  HOE,WEED:
   crumbs(g,fwd*8.0,fposmod(t*.875,1.0),SOIL)
  REAP:
   var sweep:float=sin(t*7.0*TAU/8.0)
   var hand:Vector2=fwd*7.0+Vector2(sweep*3.0,-5.0)
   g.draw_arc(hand,3.4,sweep-.6,sweep+2.2,8,ink(STEEL),1.2)
   crumbs(g,fwd*8.0+Vector2(0,-4),fposmod(t*.875,1.0),STRAW)
   sheaf(g,Vector2(-side*7.0,-1.0),.35+.6*k,side*1.3,1.0)
  HAUL:
   if tool=="sickle":sheaf(g,Vector2(-fwd.x*2.0,-16.0),1.0,side*1.15,1.0)
  STOW:
   if tool=="sickle" and k<.5:
    sheaf(g,Vector2(0,-16).lerp(fwd*11.0+Vector2(0,-7),k*2.0),1.0,side*1.15*(1.0-k*2.0),1.0)
  SORT:
   var pass_time:float=t/1.3
   var move:float=smoothstep(.1,.85,fposmod(pass_time,1.0))
   var item:Vector2=Vector2(-side*6.0,-3.0).lerp(fwd*7.0+Vector2(0,-12),move)
   item.y-=sin(move*PI)*3.0
   g.draw_rect(Rect2(item-Vector2(1.8,1.8),Vector2(3.6,3.6)),ink(WARES[int(pass_time)%3]))
  DEAL:
   var toss:float=fposmod(t*1.4,1.0)
   g.draw_circle(fwd*6.0+Vector2(0,-11.0-sin(toss*PI)*4.5),1.2,ink(BRASS.lightened(.25)))
   g.draw_rect(Rect2(fwd*6.0+Vector2(-2.6,-9.0),Vector2(5.2,2.2)),ink(WOOD))

func ink(c:Color,a:float=1.0)->Color:
 return Color(c.r*shade.r,c.g*shade.g,c.b*shade.b,a*shade.a)

func poly(g:Variant,points:Array,c:Color,a:float=1.0)->void:
 g.draw_colored_polygon(PackedVector2Array(points),ink(c,a))

func box(g:Variant,o:Vector2,w:float,h:float,c:Color,a:float=1.0)->void:
 var up:Vector2=Vector2(0,-h)
 var left:Vector2=o+Vector2(-w,0)
 var right:Vector2=o+Vector2(w,0)
 var front:Vector2=o+Vector2(0,w*.59)
 var back:Vector2=o-Vector2(0,w*.59)
 poly(g,[left,front,front+up,left+up],c.darkened(.12),a)
 poly(g,[front,right,right+up,front+up],c.darkened(.42),a)
 poly(g,[left+up,front+up,right+up,back+up],c.lightened(.14),a)
 g.draw_line(left+up*.5,front+up*.5,ink(c.darkened(.55),a),.7)
 g.draw_line(front+up*.5,right+up*.5,ink(c.darkened(.65),a),.7)

func sheaf(g:Variant,o:Vector2,size:float,lay:float,a:float)->void:
 var x:Transform2D=Transform2D(lay,o)
 var stalks:PackedVector2Array=PackedVector2Array()
 for i in 5:
  var f:float=float(i)-2.0
  stalks.append(x*(Vector2(-f*.7,3.0)*size))
  stalks.append(x*(Vector2(f*1.5,-6.5+absf(f)*.6)*size))
 g.draw_multiline(stalks,ink(STRAW,a),1.5*size)
 g.draw_line(x*(Vector2(-1.9,0)*size),x*(Vector2(1.9,0)*size),ink(SOIL,a),1.3*size)

func can(g:Variant,o:Vector2,side:float,tip:float)->void:
 var x:Transform2D=Transform2D(tip*side,o)
 poly(g,[x*Vector2(-2.4,-2.2),x*Vector2(2.4,-2.2),x*Vector2(2.9,2.4),x*Vector2(-2.9,2.4)],COPPER)
 g.draw_line(x*Vector2(2.4*side,1.0),x*Vector2(6.6*side,-2.8),ink(COPPER.lightened(.2)),1.1)
 g.draw_polyline(PackedVector2Array([x*Vector2(-2.6*side,-1.0),x*Vector2(-.6*side,-4.8),
  x*Vector2(2.2*side,-2.2)]),ink(BRASS),.8)

func crumbs(g:Variant,o:Vector2,f:float,c:Color)->void:
 if f<.5:return
 var q:float=(f-.5)*2.0
 for j in 4:
  var at:Vector2=o+Vector2((float(j)-1.5)*3.2*q,-sin(q*PI)*(2.5+float(j%2)*2.0))
  g.draw_rect(Rect2(at,Vector2(1.4,1.4)),ink(c,1.0-q))

# 收成木箱：每次放下多一捆，新一轮开始时旧的一批被取走。
func harvest_bin(g:Variant,r:Dictionary,c:Dictionary,closed:bool)->void:
 box(g,Vector2.ZERO,7.0,6.5,WOOD)
 var s:Dictionary=c.s
 var level:int=stowed(r,c)
 var old:float=1.0-float(c.t)/float(s.secs) if int(c.n)==0 else 0.0
 var seats:Array[Vector2]=[Vector2(-3,-8),Vector2(3,-8),Vector2(0,-7)]
 for i in 3:
  var a:float=1.0 if i<level else old
  if a>.02:sheaf(g,seats[i],.9,float(i-1)*.18,a)
 if closed:
  # 停工：锄头靠在箱边。
  g.draw_line(Vector2(11,1),Vector2(5,-18),ink(WOOD.lightened(.2)),1.2)
  g.draw_line(Vector2(5,-18),Vector2(9,-17),ink(STEEL),1.6)

# 理货箱：搬来一箱叠上，整理完后撤去空箱。
func stack(g:Variant,r:Dictionary,c:Dictionary)->void:
 box(g,Vector2.ZERO,4.8,5.0,WOOD)
 var n:int=c.n
 if stowed(r,c)==0 or n>3:return
 var s:Dictionary=c.s
 var a:float=1.0
 if n==3:a=1.0-smoothstep(.82,1.0,float(c.t)/float(s.secs))
 if a>.02:box(g,Vector2(.4,-5.0),4.0,4.4,WOOD.lightened(.1),a)

# 黄铜天平：货物先压低左盘，逐个加砝码后回平；t 小于 0 为空秤。
func balance(g:Variant,t:float,closed:bool)->void:
 box(g,Vector2.ZERO,5.0,5.0,WOOD)
 if closed:
  poly(g,[Vector2(-5.6,-4),Vector2(-2.2,-14),Vector2(2,-14.6),Vector2(5.6,-4),Vector2(0,-.6)],CLOTH)
  g.draw_line(Vector2(-.2,-14),Vector2(0,-1.4),ink(CLOTH.darkened(.35)),.8)
  return
 var tilt:float=0.0
 if t>=0.0:
  tilt=smoothstep(0.0,.35,t)*.34*(1.0-smoothstep(1.4,3.4,t))+sin(t*7.0)*.1*exp(-t*.7)
 var hub:Vector2=Vector2(0,-16)
 var arm:Vector2=Vector2.from_angle(-tilt)*6.2
 g.draw_line(Vector2(0,-5),hub,ink(BRASS.darkened(.2)),1.4)
 g.draw_line(hub-arm,hub+arm,ink(BRASS),1.2)
 for e:float in [-1.0,1.0]:
  var tip:Vector2=hub+arm*e
  var pan:Vector2=tip+Vector2(0,5)
  g.draw_line(tip,pan+Vector2(-2.3,0),ink(BRASS.darkened(.3)),.5)
  g.draw_line(tip,pan+Vector2(2.3,0),ink(BRASS.darkened(.3)),.5)
  g.draw_line(pan-Vector2(2.8,0),pan+Vector2(2.8,0),ink(BRASS.lightened(.15)),1.3)
  if t<0.0:continue
  if e<0.0:g.draw_rect(Rect2(pan+Vector2(-1.8,-3.6),Vector2(3.6,3.2)),ink(WARES[0]))
  else:
   if t>1.2:g.draw_rect(Rect2(pan+Vector2(-1.8,-2.6),Vector2(1.5,2.1)),ink(STEEL))
   if t>2.2:g.draw_rect(Rect2(pan+Vector2(.3,-2.2),Vector2(1.4,1.7)),ink(STEEL))
