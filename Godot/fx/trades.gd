extends "res://fx/indoor_staff.gd"
# 行业岗位（纯表现层）：四种采集建筑的场内班组，以及其余建筑室外在岗者的手持动作。
# 场内坐标为 forge 原图像素；手具以脚底为原点，单位百分之一格，(前伸,离地高) 经 see 投影。
enum {FEED=20,HOIST,CHOP,PICK,MAUL,FORGE,CHISEL,SCOOP,TOSS,RAKE,LEAN,GRAB,LUG,LAY,
 GUARD,SCOUT,WRITE,BREW,VALVE,WIRE,CRATE,
 LEVER,POUR,READ,PEER,SIP,FIT,MOP}
enum {AXE,PICKAX,MALLET}
const YARD:Array[String]=["lumber","stone","coal","iron","plant","lab","engineering"]
const DUTY:Dictionary={"gate":GUARD,"stone_gate":GUARD,"tower":SCOUT,"hall":WRITE,"lab":BREW,"engineering":FORGE,
 "generator":VALVE,"plant":VALVE,"tesla":WIRE,"relay":WIRE,"warehouse":CRATE,"machine":CRATE,
 "catapult":MAUL,"site":CHISEL}
# 面朝外的岗位：站岗、瞭望、记账、配药。
const OUTWARD:Array=[GUARD,SCOUT,WRITE,BREW]
const BEAT:Dictionary={CHOP:1.3,PICK:1.25,MAUL:1.5,FORGE:.85,CHISEL:.6}
const HAFT=Color("a87a4c")
const SHINE=Color("d8d4c4")
const BARK=Color("7a4d30")
const CUT=Color("e0b273")
const ROCK=Color("a9b0b5")
const COAL=Color("3a3f4a")
const HOT=Color("ffb347")
const ARC=Color("8fd4ff")
const PAPER=Color("efe5c8")
const CRIMSON=Color("c4492d")
const SLEEVE=Color("8d6b4c")
const SKIN=Color("d7a47a")
const CHIPS:Dictionary={"stoke":HOT,"log":CUT,"site":CUT,"catapult":CUT,"coal":Color("8791a3"),"bucket":Color("8791a3")}
const LAMPED:Array[String]=["stone","chisel","coal","bucket"]
const HOLD:Dictionary={"log":Vector2(1,20),"stone":Vector2(6,12.5),"bucket":Vector2(6,7),"hot":Vector2(11,11),"shell":Vector2(7,12)}
const SEATS:Array[Vector2]=[Vector2(-3.6,-7),Vector2(3.4,-7),Vector2(0,-5.4),Vector2(0,-9.4)]

var fwd:Vector2=Vector2.RIGHT
var root:Vector2=Vector2(0,-17)
var pose:Vector2=Vector2.ZERO
# 当前弹体是否已装引信，由 scene 逐栋设定。
var fused:bool=false

func _init()->void:
 super()
 operators()
 # 伐木场：锯木工沿木料推进圆锯；砍木工在料堆顶劈木，扛到锯台旁。
 var feed_a:Vector2=Vector2(30,447)
 var feed_b:Vector2=Vector2(64,467)
 var chop_at:Vector2=Vector2(276,424)
 var saw_side:Vector2=Vector2(188,467)
 plans["lumber"]={"base":403.0,"roles":[
  hand(2,"feed",Vector2(10,436),Vector2(70,471),.194,[
   [FEED,feed_b,7.0],[WALK,feed_a,46.0],[HOIST,feed_a,1.5,1]]),
  hand(2,"log",Vector2(180,471),Vector2(290,417),.194,[
   [CHOP,chop_at,5.2,3],[GRAB,chop_at,1.0,3],[LUG,saw_side,44.0],
   [LAY,saw_side,.9,4],[WALK,chop_at,56.0]])]}
 # 采石场：镐工凿左侧岩面并搬石装车；石匠在石堆上錾石、抡大锤。
 var face:Vector2=Vector2(114,299)
 var dray:Vector2=Vector2(72,276)
 var slab_a:Vector2=Vector2(206,266)
 var slab_b:Vector2=Vector2(250,277)
 plans["stone"]={"base":414.0,"roles":[
  hand(4,"stone",Vector2(30,255),Vector2(118,302),.224,[
   [PICK,face,5.0,0],[GRAB,face,.9,0],[LUG,dray,38.0],[LAY,dray,.8,5],[WALK,face,50.0],
   [PICK,face,5.0,0],[GRAB,face,.9,0],[LUG,dray,38.0],[LAY,dray,.8,5],[WALK,face,50.0]]),
  hand(4,"chisel",Vector2(186,262),Vector2(268,282),.224,[
   [CHISEL,slab_a,4.8,1],[WALK,slab_b,42.0],[MAUL,slab_b,4.5,3],[WALK,slab_a,42.0]])]}
 # 煤矿：装车工铲煤入矿车；采煤工在煤堆上刨煤，提煤斗送到井架。
 var shovel_at:Vector2=Vector2(110,295)
 var seam:Vector2=Vector2(228,264)
 var shaft:Vector2=Vector2(176,266)
 var heap:Array=[]
 for i in 4:
  heap.append([SCOOP,shovel_at,1.05,0])
  heap.append([TOSS,shovel_at,.85,5])
 heap.append([LEAN,shovel_at,1.8,1])
 plans["coal"]={"base":414.0,"roles":[
  hand(4,"coal",Vector2(30,252),Vector2(116,298),.235,heap),
  hand(4,"bucket",Vector2(172,267),Vector2(262,274),.235,[
   [PICK,seam,5.0,1],[GRAB,seam,.9,1],[LUG,shaft,36.0],[LAY,shaft,.9,5],[WALK,seam,48.0]])]}
 # 钢铁厂：锻工从热料堆钳取钢坯上砧锻打；炉工在炉前捅火、添煤。
 var smith:Vector2=Vector2(82,327)
 var ingot:Vector2=Vector2(122,349)
 var hearth:Vector2=Vector2(262,392)
 plans["iron"]={"base":369.0,"roles":[
  hand(2,"hot",Vector2(34,302),Vector2(124,350),.314,[
   [FORGE,smith,5.1,0],[WALK,ingot,36.0],[GRAB,ingot,.9,0],[LUG,smith,28.0],[LAY,smith,.8,0]]),
  hand(4,"fire",Vector2(240,404),Vector2(296,374),.314,[
   [RAKE,hearth,3.9,5],[SCOOP,hearth,1.05,7],[TOSS,hearth,.85,5],
   [SCOOP,hearth,1.05,7],[TOSS,hearth,.85,5]])]}

func operators()->void:
 # 发电厂：搬煤工从煤车提煤倒进煤槽；司炉工铲煤投炉，再推拉汽阀。
 var dray:Vector2=Vector2(282,370)
 var bunker:Vector2=Vector2(252,394)
 var grate:Vector2=Vector2(158,336)
 var steam:Vector2=Vector2(166,320)
 var fetch:Array=[]
 var stoke:Array=[]
 for i in 3:
  fetch.append_array([[GRAB,dray,.9,0],[LUG,bunker,28.0],[POUR,bunker,1.8,4],[WALK,dray,34.0]])
  stoke.append_array([[SCOOP,grate,1.05,0],[TOSS,grate,.85,0]])
 fetch.append([MOP,dray,2.2,1])
 stoke.append_array([[WALK,steam,36.0],[LEVER,steam,4.8,4],[WALK,grate,36.0],[LEAN,grate,2.0,1]])
 plans["plant"]={"base":448.0,"roles":[
  hand(4,"bucket",Vector2(236,405),Vector2(290,366),.257,fetch),
  hand(2,"stoke",Vector2(108,336),Vector2(168,318),.257,stoke)]}
 # 科研中心：观测员看镜、记录、翻读笔记；实验员操纵仪表台、调药、喝茶歇息。
 var lens:Vector2=Vector2(344,688)
 var book:Vector2=Vector2(290,666)
 var panel:Vector2=Vector2(482,664)
 var bay:Vector2=Vector2(430,692)
 plans["lab"]={"base":768.0,"roles":[
  hand(3,"notes",Vector2(262,652),Vector2(356,694),.167,[
   [PEER,lens,5.0,0],[WRITE,lens,2.6,1],[WALK,book,50.0],[READ,book,6.4,0],[WALK,lens,50.0]]),
  hand(3,"flask",Vector2(420,698),Vector2(505,652),.167,[
   [LEVER,panel,7.2,4],[WALK,bay,50.0],[BREW,bay,3.6,3],[SIP,bay,3.0,1],[WALK,panel,50.0]])]}
 # 工程中心：锻工钳取热坯上砧锻打；装配工取弹体上台，拧紧引信、验收、送回弹架。
 var block:Vector2=Vector2(420,680)
 var fire:Vector2=Vector2(370,688)
 var vise:Vector2=Vector2(586,606)
 var rack:Vector2=Vector2(628,578)
 plans["engineering"]={"base":768.0,"roles":[
  hand(2,"hot",Vector2(360,690),Vector2(432,684),.171,[
   [FORGE,block,5.1,0],[MOP,block,2.0,1],[WALK,fire,60.0],[GRAB,fire,.9,4],
   [LUG,block,48.0],[LAY,block,.8,0]]),
  hand(3,"shell",Vector2(500,655),Vector2(634,574),.171,[
   [GRAB,rack,1.0,7],[LUG,vise,44.0],[LAY,vise,.9,4],[FIT,vise,5.4,4],[WRITE,vise,2.6,3],
   [GRAB,vise,.9,4],[LUG,rack,44.0],[LAY,rack,.9,7]])]}

# 推拉杆摆角：两端略停，布景与手部共用。
func pull(t:float)->float:
 return clampf(sin(t*TAU/2.4)*1.5,-1.0,1.0)*.6

func lever(g:Variant,q:float)->void:
 var o:Vector2=Vector2(3,-8)
 var e:Vector2=o+Vector2(sin(q),-cos(q))*7.0
 g.draw_line(o,e,ink(SHINE),1.6)
 g.draw_circle(o,1.5,ink(BRASS))
 g.draw_circle(e,1.7,ink(CRIMSON))

func dial(g:Variant,o:Vector2,r:float,q:float)->void:
 g.draw_circle(o,r+.7,ink(BRASS.lightened(.1)))
 g.draw_circle(o,r,ink(PAPER))
 g.draw_line(o,o+Vector2.from_angle(q)*r*.9,ink(CRIMSON),.7)

func vapor(g:Variant,o:Vector2,t:float)->void:
 for i in 3:
  var f:float=fposmod(t*.6+float(i)/3.0,1.0)
  g.draw_circle(o+Vector2(sin(f*5.0+float(i))*1.5,-f*9.0),.8+f*2.2,ink(Color("e4e6e0"),.45*(1.0-f)))

# 汽阀立管：压力表随推拉摆动，动作时喷汽。
func throttle(g:Variant,t:float,time:float,live:bool)->void:
 g.draw_line(Vector2(0,1),Vector2(0,-14),ink(COPPER.darkened(.2)),3.4)
 g.draw_line(Vector2(-.8,1),Vector2(-.8,-14),ink(COPPER.lightened(.3)),.9)
 g.draw_line(Vector2(0,-8),Vector2(3,-8),ink(BRASS),2.4)
 var shake:float=sin(time*9.0)*.08 if live else -1.1
 dial(g,Vector2(0,-16.5),2.6,-PI*.5+pull(t)*1.6+shake)
 lever(g,pull(t))
 if live and t>0.0:vapor(g,Vector2(-1,-20),time)

# 仪表台：双表、指示灯、推杆与放电球。
func console(g:Variant,t:float,time:float,live:bool)->void:
 box(g,Vector2.ZERO,6.5,8.0,STEEL.darkened(.4))
 poly(g,[Vector2(-7.2,-8.4),Vector2(2.4,-8.4),Vector2(2.4,-17),Vector2(-7.2,-17)],COPPER.darkened(.15))
 for i in 2:
  var x:float=-4.8+float(i)*4.8
  var q:float=sin(time*(2.1+float(i)*1.3))*.9 if live else -1.1
  dial(g,Vector2(x,-13.6),1.9,-PI*.5+q)
  g.draw_line(Vector2(x,-17),Vector2(x,-19.6),ink(STEEL),1.0)
  g.draw_circle(Vector2(x,-20),1.2,ink(BRASS.lightened(.2)))
 for i in 3:
  var on:bool=live and fposmod(time*1.3+float(i)*.33,1.0)<.6
  g.draw_circle(Vector2(-5.0+float(i)*2.5,-9.8),.8,ink(HOT if on else SOIL))
 lever(g,pull(t))
 if not live or t<=0.0:return
 var arc:PackedVector2Array=PackedVector2Array()
 for i in 6:
  arc.append(Vector2(-4.8+float(i)*.96,-20.0+sin(time*53.0+float(i)*2.3)*1.7))
 g.draw_circle(Vector2(-2.4,-20),5.0,ink(ARC,.2+.1*sin(time*41.0)))
 g.draw_polyline(arc,ink(ARC.lightened(.2)),1.0)

# 笔记台：摊开的书页，翻阅时纸页掀过书脊；t 小于 0 为无人翻动。
func lectern(g:Variant,t:float,closed:bool)->void:
 box(g,Vector2.ZERO,3.0,8.0,WOOD.lightened(.1))
 poly(g,[Vector2(-6.6,-8.2),Vector2(6.6,-8.2),Vector2(5.8,-14.2),Vector2(-5.8,-14.2)],WOOD.lightened(.25))
 if closed:
  poly(g,[Vector2(-3,-9.2),Vector2(3,-9.2),Vector2(2.7,-13.2),Vector2(-2.7,-13.2)],COPPER)
  return
 for e:float in [-1.0,1.0]:
  poly(g,[Vector2(.2*e,-9),Vector2(5.4*e,-9.4),Vector2(5.0*e,-13.6),Vector2(.2*e,-13.2)],PAPER)
  for i in 3:
   var y:float=-12.3+float(i)*1.1
   g.draw_line(Vector2(1.1*e,y),Vector2(4.2*e,y-.2),ink(SOIL,.75),.45)
 if t<0.0:return
 var f:float=smoothstep(.55,.95,fposmod(t/1.6,1.0))
 if f>0.0 and f<1.0:
  g.draw_line(Vector2(0,-11),Vector2(cos(f*PI)*5.0,-11.0-sin(f*PI)*4.5),ink(Color.WHITE),2.6)

func scope(g:Variant,t:float)->void:
 var hub:Vector2=Vector2(0,-23.5)
 for e:Vector2 in [Vector2(-5,0),Vector2(5,-.5),Vector2(.8,2.6)]:
  g.draw_line(hub,e,ink(HAFT),1.3)
 var ray:Vector2=Vector2.from_angle(-.5+sin(t*TAU/2.5)*.05)
 g.draw_line(hub-ray*8.0,hub+ray*3.0,ink(BRASS.darkened(.15)),2.4)
 g.draw_line(hub+ray*2.0,hub+ray*12.0,ink(BRASS.lightened(.1)),3.8)
 g.draw_line(hub+ray*2.0+Vector2(0,-1),hub+ray*12.0+Vector2(0,-1),ink(PAPER,.8),.8)
 g.draw_circle(hub,1.6,ink(STEEL))
 g.draw_circle(hub+ray*12.0,2.1,ink(ARC,.7+.3*sin(t*5.0)))

func shell(g:Variant,o:Vector2)->void:
 poly(g,[o+Vector2(-2.6,4.5),o+Vector2(-2.6,-1),o+Vector2(-1.5,-3.6),o+Vector2(1.5,-3.6),
  o+Vector2(2.6,-1),o+Vector2(2.6,4.5)],BRASS)
 g.draw_line(o+Vector2(-1.2,-1.4),o+Vector2(-1.2,4),ink(BRASS.lightened(.45)),1.0)
 g.draw_line(o+Vector2(-2.6,2.6),o+Vector2(2.6,2.6),ink(COPPER.darkened(.2)),1.2)
 if fused:poly(g,[o+Vector2(-1.5,-3.6),o+Vector2(1.5,-3.6),o+Vector2(0,-6.6)],CRIMSON)

# 装配台：n 为装配工剧本序号，弹体在放下与取走之间留在台上。
func bench(g:Variant,n:int,k:float)->void:
 box(g,Vector2.ZERO,6.5,6.0,WOOD.lightened(.18))
 for i in 3:
  g.draw_circle(Vector2(-4.6+float(i)*1.3,-6.2+float(i)*.9),.8,ink(CRIMSON))
 g.draw_line(Vector2(3,-7.2),Vector2(5.4,-6),ink(SHINE),1.0)
 if (n==2 and k>=.7) or n==3 or n==4 or (n==5 and k<=.4):shell(g,Vector2(0,-10.5))

func hand(job:int,tool:String,lo:Vector2,hi:Vector2,gait:float,cues:Array)->Dictionary:
 var r:Dictionary=role(job,tool,lo,hi,cues)
 r["gait"]=gait
 return r

func see(v:Vector2)->Vector2:
 return fwd*v.x+Vector2(0,-v.y)

# 挥击曲线：0 为高举，1 为落点；after 为落点之后的碎屑进度。
func fall(t:float,beat:float)->float:
 var u:float=fposmod(t/beat,1.0)
 if u<.5:return 1.0-smoothstep(0.0,.5,u)
 return minf(1.0,pow((u-.5)/.14,2.0))

func after(t:float,beat:float)->float:
 return (fposmod(t/beat,1.0)-.64)/.36

func posture(act:int,t:float,k:float,hold:float)->Vector2:
 var bend:float=0.0
 var sway:float=0.0
 match act:
  CHOP,PICK,MAUL:
   bend=hold*(.1+.6*fall(t,float(BEAT[act])))
  FORGE,CHISEL:
   bend=hold*(.22+.2*fall(t,float(BEAT[act])))
  FEED:
   bend=.42+.08*sin(t*6.0)
  HOIST,GRAB,LAY:
   bend=sin(k*PI)*.85
  SCOOP:
   bend=.2+.55*sin(k*PI)
  TOSS:
   bend=.35*(1.0-k)
  RAKE:
   bend=.3+.14*sin(t*4.8)
  LUG:
   bend=.16
   sway=sin(t*9.0)*.025
  LEAN,WRITE:
   bend=.12
  GUARD:
   sway=sin(t*.9)*.015
  SCOUT:
   sway=sin(t*.8)*.03
  BREW:
   sway=sin(t*5.0)*.015
  VALVE:
   bend=.22+.14*sin(t*TAU/1.5)
  WIRE:
   bend=.1
  LEVER:
   bend=hold*(.2-.22*pull(t))
  POUR:
   bend=.1+.25*sin(k*PI)
  READ:
   bend=hold*(.16+.03*sin(t*2.0))
  PEER:
   bend=hold*.27
  FIT:
   bend=hold*(.2+.05*sin(t*TAU/.9))
  MOP,SIP:
   sway=sin(t*1.6)*.015
  CRATE:
   bend=.7*(1.0-smoothstep(.1,.5,k)) if k<.62 else .7*smoothstep(.7,1.0,k)
 pose=Vector2(bend,sway)
 return pose

# 场内布景与两名工人；返回 false 时由农场、市场的原流程绘制。
func scene(g:Variant,people:Variant,p:Post,kind:String,rect:Rect2,tint:Color,cool:Color,closed:bool)->bool:
 gleam=1.0
 if not YARD.has(kind):return false
 gleam=1.2 if YARD.find(kind)<4 else 1.35
 var plan:Dictionary=plans[kind]
 var base:float=plan.base
 var a:Dictionary=plan.roles[0]
 var z:Dictionary=plan.roles[1]
 var ca:Dictionary=cue(a,p.time)
 var cz:Dictionary=cue(z,p.time)
 var sa:Dictionary=ca.s
 var sz:Dictionary=cz.s
 var act:int=sa.act
 var aid:int=sz.act
 var n:int=ca.n
 var k:float=float(ca.t)/float(sa.secs)
 var old:float=1.0-k if n==0 else 0.0
 var busy:bool=p.duty and p.scare<0.0
 var lit:float=smoothstep(0.0,1.0,p.alpha)
 g.draw_set_transform(Vector2.ZERO)
 if lit>.02:
  pool(g,rect,base,ca,.27*lit)
  pool(g,rect,base,cz,.27*lit)
 shade=cool
 match kind:
  "lumber":
   sawmill(g,rect,base,ca,p.time,busy)
   if int(cz.n)==4:
    var left:float=1.0-smoothstep(.5,1.0,float(cz.t)/float(sz.secs))
    g.draw_line(Vector2(147,474),Vector2(175,458),ink(BARK,left),12.0)
    g.draw_circle(Vector2(147,474),5.5,ink(CUT,left))
   if closed or aid!=CHOP:leave(g,rect,base,Vector2(250,434),AXE)
  "stone":
   place(g,rect,base,Vector2(46,262))
   cart(g,filled(a,ca,LAY)*2,old,ROCK)
   if closed or act!=PICK:leave(g,rect,base,Vector2(134,302),PICKAX)
   if closed or aid!=MAUL:leave(g,rect,base,Vector2(232,284),MALLET)
  "coal":
   place(g,rect,base,Vector2(80,278))
   cart(g,filled(a,ca,TOSS),old,COAL)
   if closed or aid!=PICK:leave(g,rect,base,Vector2(250,272),PICKAX)
  "iron":
   if busy:
    var zoom:float=g.zoom
    g.haze(rect.position+Vector2(248,372)*(rect.size.x/base),Vector2(.5,.36)*zoom,
     Color(1.0,.46,.13,.3+.08*sin(p.time*9.0)))
   place(g,rect,base,Vector2(104,329))
   var heat:float=1.0-k*.75 if act==FORGE else smoothstep(.55,.7,k) if act==LAY else 0.0
   anvil(g,heat if busy else 0.0)
   if closed or act!=FORGE:leave(g,rect,base,Vector2(92,334),MALLET)
   place(g,rect,base,Vector2(279,382))
   box(g,Vector2.ZERO,4.8,4.4,STEEL.darkened(.5))
   chunk(g,Vector2(-1.8,-5.0),2.5,COAL)
   chunk(g,Vector2(1.9,-4.8),2.5,COAL)
  "plant":
   var kz:float=float(cz.t)/float(sz.secs)
   if busy:
    var flare:float=.4*(1.0-kz)/.35 if aid==TOSS and kz>.65 else 0.0
    g.haze(rect.position+Vector2(221,306)*(rect.size.x/base),Vector2(.42,.4)*float(g.zoom),
     Color(1.0,.5,.16,.24+flare))
   place(g,rect,base,Vector2(146,322))
   throttle(g,float(cz.t) if aid==LEVER else 0.0,p.time,busy)
   place(g,rect,base,Vector2(306,360))
   cart(g,4,0.0,COAL)
   if closed or aid==LEVER:
    place(g,rect,base,Vector2(183,347))
    g.draw_line(Vector2.ZERO,Vector2(-5,-15),ink(HAFT),1.7)
    spade(g,Vector2.ZERO)
  "lab":
   place(g,rect,base,Vector2(319,669))
   lectern(g,float(ca.t) if act==READ else -1.0,closed)
   place(g,rect,base,Vector2(373,690))
   scope(g,float(ca.t) if act==PEER else 0.0)
   place(g,rect,base,Vector2(451,667))
   console(g,float(cz.t) if aid==LEVER else 0.0,p.time,busy)
  "engineering":
   if busy:
    g.haze(rect.position+Vector2(340,682)*(rect.size.x/base),Vector2(.34,.25)*float(g.zoom),
     Color(1.0,.46,.13,.34+.08*sin(p.time*9.0)))
   place(g,rect,base,Vector2(340,692))
   box(g,Vector2.ZERO,4.8,4.4,STEEL.darkened(.5))
   for i in 3:
    chunk(g,Vector2(float(i)*2.4-2.4,-5.2+float(i%2)),2.2,HOT if busy else COAL)
   place(g,rect,base,Vector2(454,682))
   var warm:float=1.0-k*.75 if act==FORGE else .25*(1.0-k) if act==MOP else smoothstep(.55,.7,k) if act==LAY else 0.0
   anvil(g,warm if busy else 0.0)
   if closed or act!=FORGE:leave(g,rect,base,Vector2(429,692),MALLET)
   var part:int=cz.n
   var done:float=float(cz.t)/float(sz.secs)
   fused=part>3 or (part==3 and done>.3)
   place(g,rect,base,Vector2(557,609))
   bench(g,part,done)
 actor(g,people,p,z,rect,base,tint)
 actor(g,people,p,a,rect,base,tint)
 return true

# 工位灯光：衬亮工人身后的暗部。
func pool(g:Variant,rect:Rect2,base:float,c:Dictionary,a:float)->void:
 var s:Dictionary=c.s
 var from:Vector2=s.a
 var to:Vector2=s.b
 var zoom:float=g.zoom
 var at:Vector2=rect.position+from.lerp(to,float(c.t)/float(s.secs))*(rect.size.x/base)
 g.haze(at-Vector2(0,.1*zoom),Vector2(.7,.52)*zoom,Color(1.0,.74,.42,a))

func filled(r:Dictionary,c:Dictionary,act:int)->int:
 var n:int=c.n
 var total:int=0
 for i in n+1:
  var s:Dictionary=r.steps[i]
  if int(s.act)==act and (i<n or float(c.t)>float(s.secs)*.7):total+=1
 return total

# 圆锯台：原木随推进变短，锯缝另一侧吐出板材。
func sawmill(g:Variant,rect:Rect2,base:float,c:Dictionary,time:float,busy:bool)->void:
 g.draw_set_transform(rect.position,0.0,Vector2.ONE*(rect.size.x/base))
 var n:int=c.n
 var s:Dictionary=c.s
 var k:float=float(c.t)/float(s.secs)
 var cut:Vector2=Vector2(96,444)
 var along:Vector2=Vector2(.861,.508)
 var bed:float=66.0-39.0*k if n==0 else 27.0*(1.0-k) if n==1 else 66.0
 var sawn:float=0.0 if n==2 else 66.0-bed
 var low:Vector2=Vector2(0,22.0*(1.0-smoothstep(.2,.9,k))) if n==2 else Vector2.ZERO
 var a:float=smoothstep(.1,.35,k) if n==2 else 1.0
 var stand:Vector2=Vector2(58,424)
 g.draw_multiline(PackedVector2Array([stand,stand+Vector2(-8,24),stand,stand+Vector2(9,27)]),ink(WOOD),4.0)
 if sawn>1.0:
  var fade:float=1.0-smoothstep(.6,1.0,k) if n==1 else 1.0
  for i in 2:
   var from:Vector2=cut+Vector2(.861,-.508)*(4.5-9.0*float(i))
   g.draw_line(from,from+along*sawn,ink(CUT.darkened(.2*float(1-i)),fade),6.5)
 if bed>2.0:
  var tail:Vector2=cut-along*bed+low
  var ridge:Vector2=Vector2(1,-5)
  g.draw_line(tail,cut+low,ink(BARK,a),17.0)
  g.draw_line(tail+ridge,cut+low+ridge,ink(BARK.lightened(.25),a),4.0)
  g.draw_circle(cut+low,7.5,ink(CUT,a))
 if not busy:return
 var hub:Vector2=Vector2(120,446)
 for i in 4:
  var q:float=PI+fposmod(time*5.0+float(i)*PI*.25,PI)
  var ray:Vector2=Vector2(cos(q)*34.0,cos(q)*20.0+sin(q)*38.7)
  g.draw_line(hub+ray*.6,hub+ray*.94,ink(SHINE,.5),3.5)
 if n==2:return
 for i in 8:
  var f:float=fposmod(time*1.9+float(i)*.37,1.0)
  var fly:Vector2=Vector2(-6.0-f*(12.0+float(i%3)*8.0),-9.0-f*float(i%4)*9.0+f*f*38.0)
  g.draw_rect(Rect2(cut+fly,Vector2(4.5,4.5)),ink(CUT.lightened(.2),1.0-f*.8))

func cart(g:Variant,level:int,old:float,c:Color)->void:
 box(g,Vector2.ZERO,8.0,6.0,WOOD.lightened(.12))
 for hub:Vector2 in [Vector2(-5.4,1.8),Vector2(-1.2,4.2),Vector2(5.0,2.0)]:
  g.draw_circle(hub,2.1,ink(Color("2b2622")))
  g.draw_circle(hub,.8,ink(BRASS))
 for i in SEATS.size():
  var a:float=1.0 if i<level else old
  if a>.02:chunk(g,SEATS[i],3.4,c,a)

func anvil(g:Variant,heat:float)->void:
 box(g,Vector2.ZERO,3.8,3.6,WOOD)
 poly(g,[Vector2(-7,-8.2),Vector2(5.6,-8.2),Vector2(5.6,-6),Vector2(2,-5.2),Vector2(2.8,-3),
  Vector2(-2.8,-3),Vector2(-2,-5.2),Vector2(-4,-6.4)],Color("6b6f76"))
 g.draw_line(Vector2(-7,-8.2),Vector2(5.6,-8.2),ink(SHINE),.9)
 if heat<=.02:return
 g.draw_circle(Vector2(0,-9.2),6.0,ink(HOT,.28*heat))
 g.draw_line(Vector2(-3.4,-9.3),Vector2(3.4,-9.3),ink(Color("8a3a20").lerp(HOT,heat)),2.6)

func chunk(g:Variant,o:Vector2,r:float,c:Color,a:float=1.0)->void:
 poly(g,[o+Vector2(-1,.3)*r,o+Vector2(-.6,-.7)*r,o+Vector2(.2,-1)*r,o+Vector2(.95,-.3)*r,
  o+Vector2(.7,.7)*r,o+Vector2(-.4,.8)*r],c.darkened(.22),a)
 poly(g,[o+Vector2(-.6,-.7)*r,o+Vector2(.2,-1)*r,o+Vector2(.95,-.3)*r,o+Vector2(0,-.1)*r],c.lightened(.25),a)

# 暂放的工具：头朝下嵌在料上。
func leave(g:Variant,rect:Rect2,base:float,px:Vector2,head:int)->void:
 var zoom:float=g.zoom
 g.draw_set_transform(rect.position+px*(rect.size.x/base),0.0,Vector2.ONE*zoom*.01)
 fwd=Vector2.RIGHT
 implement(g,Vector2(-5.5,11.0),-1.1,12.0,head)
 g.draw_set_transform(Vector2.ZERO)

func implement(g:Variant,grip:Vector2,ang:float,span:float,head:int)->Vector2:
 var line:Vector2=Vector2.from_angle(ang)
 var lead:Vector2=Vector2(line.y,-line.x)
 var tip:Vector2=grip+line*span
 g.draw_line(see(grip-line*2.0),see(tip),ink(HAFT),1.8)
 match head:
  PICKAX:
   g.draw_polyline(PackedVector2Array([see(tip+lead*5.2-line*1.8),see(tip+lead*2.0),
    see(tip-lead*2.0),see(tip-lead*5.2-line*1.8)]),ink(SHINE),2.1)
  AXE:
   poly(g,[see(tip-line*1.6),see(tip+lead*4.6-line*2.8),see(tip+lead*4.6+line*1.6),see(tip+line*.6)],SHINE)
  MALLET:
   g.draw_line(see(tip-lead*2.4),see(tip+lead*2.8),ink(STEEL),4.2)
 return tip

func arms(g:Variant,a:Vector2,b:Vector2)->void:
 for e:Vector2 in [a,b]:
  g.draw_line(root,see(e),ink(SLEEVE),2.1)
  g.draw_circle(see(e),1.2,ink(SKIN))

func burst(g:Variant,o:Vector2,age:float,c:Color,n:int=6)->void:
 if age<0.0 or age>=1.0:return
 g.draw_circle(o,1.6+5.0*age,ink(c,.32*(1.0-age)))
 for i in n:
  var side:float=(fposmod(float(i)*.618+.13,1.0)-.5)*2.2-fwd.x*.45
  var rise:float=-.7-fposmod(float(i)*.37,1.0)*.8
  var at:Vector2=o+Vector2(side*9.0*age,rise*12.0*age+14.0*age*age)
  g.draw_rect(Rect2(at,Vector2(1.7,1.7)),ink(c,1.0-age*.7))

# 放下货物的落点（前伸,离地高）；室外动作的循环时长。
const REST:Dictionary={"log":Vector2(11,3),"stone":Vector2(14,8),"bucket":Vector2(10,2),"hot":Vector2(12,9.4),"shell":Vector2(11.5,9.3)}
const SPAN:Dictionary={MAUL:6.0,FORGE:5.1,CHISEL:4.8,CRATE:3.6,SCOUT:9.0}

func shovel(g:Variant,v:Vector2,laden:bool)->void:
 var o:Vector2=see(v)
 g.draw_line(o,see(v+Vector2(-10.5,6.8)),ink(HAFT),1.7)
 spade(g,o)
 if laden:chunk(g,o+Vector2(0,-1.6),2.8,COAL)
 arms(g,v+Vector2(-4.5,2.9),v+Vector2(-10,6.5))

func spade(g:Variant,o:Vector2)->void:
 poly(g,[o+Vector2(-2.8,-1.3),o+Vector2(2.8,-1.3),o+Vector2(2.1,1.8),o+Vector2(-2.1,1.8)],STEEL)

func burden(g:Variant,tool:String,v:Vector2)->void:
 var o:Vector2=see(v)
 match tool:
  "log":
   var up:Vector2=Vector2(0,-1.4)
   g.draw_line(o-fwd*7.0,o+fwd*7.0,ink(BARK),5.0)
   g.draw_line(o-fwd*7.0+up,o+fwd*7.0+up,ink(BARK.lightened(.25)),1.2)
   g.draw_circle(o+fwd*7.0,2.4,ink(CUT))
  "shell":
   shell(g,o)
  "hot":
   g.draw_circle(o,5.5,ink(HOT,.28))
   g.draw_line(o-Vector2(3,0),o+Vector2(3,0),ink(HOT),2.8)
  "bucket":
   g.draw_arc(o+Vector2(0,-1.5),3.2,PI,TAU,8,ink(BRASS),.8)
   poly(g,[o+Vector2(-3.2,-1.8),o+Vector2(3.2,-1.8),o+Vector2(2.3,3.2),o+Vector2(-2.3,3.2)],STEEL.darkened(.3))
   chunk(g,o+Vector2(0,-2.0),2.4,COAL)
  _:
   chunk(g,o,4.2,ROCK)

func gesture(g:Variant,tool:String,act:int,t:float,k:float,dir:int)->void:
 var ahead:Vector2=Vector2.from_angle(dir*PI*.25)
 fwd=ahead*Vector2(1.0,.59)
 # 肩部随身体俯仰，与 actor 的倾斜矩阵一致。
 root=Vector2((ahead.x*pose.x*.55-pose.y)*17.0,(pose.x*.28-1.0)*17.0)
 if LAMPED.has(tool):
  var brow:Vector2=root*1.3+fwd*2.4
  g.draw_circle(brow,3.6,ink(HOT,.22))
  g.draw_circle(brow,1.1,ink(Color("ffe9b8")))
 if act<FEED:
  super(g,tool,act,t,k,dir)
  return
 var chip:Color=CHIPS.get(tool,ROCK)
 match act:
  FEED,HOIST:
   var lift:float=14.0+sin(t*6.0)*.5 if act==FEED else lerpf(5.0,14.0,smoothstep(.2,.9,k))
   arms(g,Vector2(4.5,lift),Vector2(8.0,lift-.6))
  CHOP,PICK,MAUL:
   var beat:float=BEAT[act]
   var u:float=fall(t,beat)
   var grip:Vector2=Vector2(1,21).lerp(Vector2(5.5,9),u)
   var ang:float=lerpf(2.1,-.55,u)
   var head:int=AXE if act==CHOP else PICKAX if act==PICK else MALLET
   implement(g,grip,ang,10.0,head)
   arms(g,grip,grip+Vector2.from_angle(ang)*3.6)
   burst(g,see(Vector2(11.5,1.5)),after(t,beat),chip)
  FORGE:
   var pace:float=BEAT[FORGE]
   var blow:float=fall(t,pace)
   var fist:Vector2=Vector2(3,18).lerp(Vector2(6,12),blow)
   g.draw_line(see(Vector2(4,10.5)),see(Vector2(10,9.4)),ink(STEEL),1.3)
   implement(g,fist,lerpf(1.7,-.05,blow),6.0,MALLET)
   arms(g,fist,Vector2(4,10.5))
   burst(g,see(Vector2(12,9.6)),after(t,pace),HOT,9)
  CHISEL:
   var tempo:float=BEAT[CHISEL]
   var tap:float=fall(t,tempo)
   var knob:Vector2=Vector2(3.5,14).lerp(Vector2(5,10),tap)
   g.draw_line(see(Vector2(9.2,7.4)),see(Vector2(12,2.4)),ink(SHINE),1.5)
   implement(g,knob,lerpf(1.5,0.0,tap),4.6,MALLET)
   arms(g,knob,Vector2(9,6.4))
   burst(g,see(Vector2(12,2)),after(t,tempo),chip,4)
  SCOOP:
   shovel(g,Vector2(9,8).lerp(Vector2(13,1),sin(minf(k*1.7,1.0)*PI)),k>.3)
  TOSS:
   var fling:float=smoothstep(0.0,.4,k)*(1.0-smoothstep(.55,1.0,k))
   var goal:Vector2=Vector2(37,17.5) if tool=="stoke" else Vector2(20,8) if tool=="coal" else Vector2(14,9)
   shovel(g,Vector2(9,8).lerp(Vector2(13,13),fling),k<.3)
   if k>=.7:burst(g,see(goal),(k-.7)/.3,HOT if tool=="fire" else chip)
   elif k>=.3:
    var f:float=(k-.3)/.4
    chunk(g,see(Vector2(13,13).lerp(goal,f)+Vector2(0,sin(f*PI)*4.0)),3.0,COAL)
  RAKE:
   var reach:float=sin(t*4.8)*2.4
   var poker:Vector2=see(Vector2(15.0+reach,8.0))
   g.draw_line(see(Vector2(1.0+reach,11.5)),poker,ink(STEEL),1.5)
   g.draw_circle(poker,1.5,ink(HOT))
   arms(g,Vector2(3.0+reach,11.0),Vector2(7.0+reach,10.0))
   burst(g,see(Vector2(14,9)),fposmod(t/1.3,1.0),HOT,7)
  LEAN:
   g.draw_line(see(Vector2(6,14)),see(Vector2(7.5,2)),ink(HAFT),1.7)
   spade(g,see(Vector2(7.5,2)))
   arms(g,Vector2(6,13.6),Vector2(6.2,12.2))
  GRAB,LUG,LAY:
   convey(g,tool,act,k)
  GUARD:
   var butt:Vector2=see(Vector2(5,1))
   var muzzle:Vector2=see(Vector2(4,24))
   var lock:Vector2=butt.lerp(muzzle,.5)
   g.draw_line(butt,lock,ink(HAFT.darkened(.2)),2.4)
   g.draw_line(lock,muzzle,ink(SHINE),1.4)
   g.draw_circle(lock,1.3,ink(BRASS))
   arms(g,Vector2(5,13),Vector2(4.8,9.5))
  SCOUT:
   var aim:float=smoothstep(0.0,.1,k)*(1.0-smoothstep(.85,1.0,k))
   var eye:Vector2=Vector2(3,lerpf(12.0,21.0,aim))
   var lens:Vector2=eye+Vector2(9,sin(t*.7)*1.2*aim)
   g.draw_line(see(eye),see(eye.lerp(lens,.55)),ink(BRASS.darkened(.2)),2.0)
   g.draw_line(see(eye.lerp(lens,.5)),see(lens),ink(BRASS),3.0)
   g.draw_circle(see(lens),1.4,ink(DROP))
   arms(g,eye+Vector2(2.5,-1),eye+Vector2(6,-1))
  WRITE:
   var page:Vector2=see(Vector2(7,12))
   poly(g,[page+Vector2(-3.4,-2.6),page+Vector2(3.4,-2.6),page+Vector2(3.9,2.6),page+Vector2(-3.9,2.6)],WOOD)
   poly(g,[page+Vector2(-2.7,-1.9),page+Vector2(2.7,-1.9),page+Vector2(3.1,2),page+Vector2(-3.1,2)],Color("e6dcc2"))
   for i in 3:
    var y:float=-1.0+float(i)*1.1
    g.draw_line(page+Vector2(-2.1,y),page+Vector2(1.9,y),ink(SOIL,.7),.4)
   arms(g,Vector2(6,10.4),Vector2(8.0+sin(t*8.0)*1.4,12.6))
  BREW:
   var o:Vector2=see(Vector2(8,13.5))+Vector2(sin(t*10.0)*.6,0)
   var tonic:Color=Color("7fc96b")
   poly(g,[o+Vector2(-.9,-3.4),o+Vector2(.9,-3.4),o+Vector2(.9,-1.2),o+Vector2(3,2.6),
    o+Vector2(-3,2.6),o+Vector2(-.9,-1.2)],DROP,.75)
   poly(g,[o+Vector2(-1.7,.4),o+Vector2(1.7,.4),o+Vector2(2.7,2.4),o+Vector2(-2.7,2.4)],tonic)
   for i in 3:
    var rise:float=fposmod(t*.5+float(i)/3.0,1.0)
    g.draw_circle(o+Vector2(sin(rise*6.0+float(i))*1.4,-4.0-rise*8.0),.7+rise*1.3,ink(tonic,.6*(1.0-rise)))
   arms(g,Vector2(7,11.5),Vector2(5.5,15))
  VALVE:
   var hub:Vector2=Vector2(11,11)
   var q:float=PI*.5+sin(t*TAU/3.0)*1.2
   var ring:PackedVector2Array=PackedVector2Array()
   for i in 13:ring.append(see(hub+Vector2.from_angle(TAU*float(i)/12.0)*4.2))
   g.draw_polyline(ring,ink(BRASS.lightened(.1)),1.5)
   for i in 3:
    var ray:Vector2=Vector2.from_angle(q+PI*float(i)/3.0)*4.2
    g.draw_line(see(hub-ray),see(hub+ray),ink(BRASS.darkened(.2)),.9)
   for i in 3:
    var puff:float=fposmod(t/1.5+float(i)/3.0,1.0)
    g.draw_circle(see(Vector2(11,16))+Vector2(puff*3.0,-puff*9.0),1.0+puff*2.6,ink(Color("d9dcd8"),.35*(1.0-puff)))
   var turned:Vector2=Vector2.from_angle(q)*4.2
   arms(g,hub+turned,hub-turned)
  WIRE:
   var node:Vector2=see(Vector2(11,10))
   var live:float=fposmod(t,1.5)
   g.draw_line(see(Vector2(5,12)),node,ink(COPPER),1.4)
   arms(g,Vector2(5,12),Vector2(7.5,9))
   if live<.95:
    var bolt:PackedVector2Array=PackedVector2Array()
    for i in 5:bolt.append(node+Vector2((float(i)-2.0)*1.8,sin(t*61.0+float(i)*2.3)*2.2))
    g.draw_circle(node,5.5,ink(ARC,.2+.12*sin(t*47.0)))
    g.draw_polyline(bolt,ink(ARC),1.0)
    burst(g,node,live/.95,ARC,5)
  LEVER:
   var q:float=pull(t)
   arms(g,Vector2(9.0-sin(q)*7.0,6.8+cos(q)*7.0),Vector2(9.5,11.0))
  POUR:
   var tip:float=smoothstep(.12,.4,k)*(1.0-smoothstep(.75,.92,k))
   var pail:Vector2=Vector2(6,7).lerp(Vector2(9.5,15),tip)
   var x:Transform2D=Transform2D(tip*1.9*signf(fwd.x),see(pail))
   var solid:float=1.0-smoothstep(.92,1.0,k)
   if k<.35:chunk(g,x*Vector2(0,-2),2.4,COAL)
   poly(g,[x*Vector2(-3.2,-1.8),x*Vector2(3.2,-1.8),x*Vector2(2.3,3.2),x*Vector2(-2.3,3.2)],STEEL.darkened(.15),solid)
   g.draw_line(x*Vector2(-3.2,-1.8),x*Vector2(3.2,-1.8),ink(BRASS,solid),.9)
   if tip>.6:
    for i in 5:
     var f:float=fposmod(t*1.8+float(i)*.2,1.0)
     chunk(g,see(Vector2(11.5+float(i%3),14.0-f*f*8.0)),1.8,COAL.lightened(.2),1.0-f*.4)
    burst(g,see(Vector2(12.5,6)),fposmod(t*1.4,1.0),chip,5)
   arms(g,pail+Vector2(-1.5,2.4),pail+Vector2(-.5,-2.2))
  READ:
   var u:float=fposmod(t/1.6,1.0)
   var turning:bool=u>.55
   var f:float=cos(smoothstep(.55,.95,u)*PI) if turning else lerpf(-1.0,1.0,smoothstep(0.0,.45,u))
   var lift:float=sqrt(maxf(0.0,1.0-f*f))*4.0 if turning else sin(t*16.0)*.4
   var nib:Vector2=Vector2(10.5+f*3.0,10.0+lift)
   arms(g,nib,Vector2(6.5,8.6))
   g.draw_line(see(nib),see(nib+Vector2(-1.8,5.0)),ink(Color.WHITE),1.1)
  PEER:
   arms(g,Vector2(5.5,16),Vector2(9.0+sin(t*5.0)*.5,19.5))
  SIP:
   var raise:float=smoothstep(.2,.35,k)*(1.0-smoothstep(.6,.75,k))
   var mug:Vector2=Vector2(5.5,12).lerp(Vector2(4,19.5),raise)
   arms(g,mug,Vector2(4.5,9))
   g.draw_rect(Rect2(see(mug)-Vector2(1.5,2.0),Vector2(3.0,3.4)),ink(PAPER))
   vapor(g,see(mug)-Vector2(0,2.4),t)
  FIT:
   var u:float=fposmod(t/.9,1.0)
   var q:float=lerpf(-.6,1.1,smoothstep(0.0,.5,u)-smoothstep(.62,1.0,u))
   var nut:Vector2=Vector2(11.5,13.8)
   var grip:Vector2=nut+Vector2(-cos(q)*6.5,-sin(q)*3.0)
   g.draw_line(see(nut),see(grip),ink(SHINE),1.7)
   g.draw_circle(see(nut),1.9,ink(STEEL))
   arms(g,grip,Vector2(9,9))
   burst(g,see(nut),(u-.48)/.52,HOT,5)
  MOP:
   var wipe:float=smoothstep(.1,.25,k)*(1.0-smoothstep(.8,.95,k))
   var rag:Vector2=Vector2(4,10).lerp(Vector2(3.0+sin(t*7.0)*1.2,22),wipe)
   arms(g,rag,Vector2(4.5,9))
   g.draw_rect(Rect2(see(rag)-Vector2(1.6,1.2),Vector2(3.2,2.4)),ink(PAPER))
  CRATE:
   var raised:float=smoothstep(.1,.5,k) if k<.62 else 1.0-smoothstep(.7,1.0,k)
   var v:Vector2=Vector2(10,lerpf(0.0,8.0,raised))
   box(g,see(v),4.2,4.6,WOOD.lightened(.18))
   arms(g,v+Vector2(-3,3),v+Vector2(2,4))

# 拾起、搬运、放下共用一条轨迹；放下七成时交给场内料堆显示。
func convey(g:Variant,tool:String,act:int,k:float)->void:
 var held:Vector2=HOLD.get(tool,Vector2(6,10))
 var v:Vector2=held
 var shown:bool=true
 if act==GRAB:
  v=(Vector2(11.5,9.3) if tool=="shell" else Vector2(11,2)).lerp(held,smoothstep(.45,1.0,k))
  shown=k>.4
 elif act==LAY:
  var rest:Vector2=REST.get(tool,Vector2(11,3))
  v=held.lerp(rest,smoothstep(.1,.68,k))
  shown=k<.7 or tool=="log"
 if shown:burden(g,tool,v)
 match tool:
  "hot":
   var fist:Vector2=v.lerp(Vector2(1,13),.65)
   g.draw_line(see(fist),see(v),ink(STEEL),1.5)
   arms(g,fist,fist+Vector2(-1.5,.6))
  "bucket":
   arms(g,v+Vector2(-.6,5.2),v+Vector2(.6,5.2))
  _:
   arms(g,v+Vector2(-2.4,-1.6),v+Vector2(2.4,-1.6))

# 室外岗位：施工统一为凿木，其余按建筑类别。
func duty(kind:String,site:bool)->int:
 return int(DUTY.get("site" if site else kind,OFF))

# 站岗类朝外；动手的沿墙侧身，让活计朝向镜头。
func gaze(act:int,out:Vector2,seat:Vector2)->Vector2:
 if OUTWARD.has(act):return out
 return Vector2(absf(seat.y),absf(seat.x))

# 室外在岗者：身体随动作俯仰，道具随 gear 淡入淡出；背对镜头时先画手里的活。
func outdoor(g:Variant,people:Variant,p:Variant,at:Vector2)->void:
 var act:int=p.act
 var dir:int=p.dir
 var gear:float=p.gear
 var solid:float=smoothstep(0.0,1.0,float(p.alpha))
 var zoom:float=g.zoom
 var size:float=zoom*float(people.SCALE)
 var cell:float=people.CELL
 var foot:Vector2=people.FOOT
 var span:float=float(SPAN.get(act,6.0))
 var t:float=fposmod(float(people.clock)+float(p.pace)*40.0,span)
 var k:float=t/span
 var stance:Vector2=posture(act,t,k,1.0)*gear
 pose=stance
 var ahead:Vector2=Vector2.from_angle(dir*PI*.25)
 var rear:bool=ahead.y<-.1
 shade=Color(1,1,1,solid*gear)
 if rear:labor(g,at,act,t,k,dir)
 var row:int=int(p.job)*3+(1 if p.carry else 0)
 var frame:int=int(float(p.stride)*28.0)%8
 g.draw_set_transform_matrix(Transform2D(Vector2.RIGHT,
  Vector2(stance.y-ahead.x*stance.x*.55,1.0-stance.x*.28),at))
 g.draw_texture_rect_region(people.sheet,Rect2(-foot*size,Vector2.ONE*cell*size),
  Rect2((dir*8+frame)*cell,row*cell,cell,cell),Color(1,1,1,solid))
 if not rear:labor(g,at,act,t,k,dir)
 g.draw_set_transform(Vector2.ZERO)

# 室外工位的小布景与手上动作。
func labor(g:Variant,at:Vector2,act:int,t:float,k:float,dir:int)->void:
 var unit:Vector2=Vector2.ONE*float(g.zoom)*.01
 fwd=Vector2.from_angle(dir*PI*.25)*Vector2(1.0,.59)
 if act==FORGE:
  g.draw_set_transform(at+see(Vector2(12,0))*unit,0.0,unit)
  anvil(g,1.0-k*.6)
 g.draw_set_transform(at,0.0,unit)
 var tool:String=""
 match act:
  CHISEL,MAUL:
   tool="site" if act==CHISEL else "catapult"
   box(g,see(Vector2(12.5,0)),5.0,2.4,CUT.darkened(.25))
  VALVE:
   g.draw_line(see(Vector2(11,0)),see(Vector2(11,15)),ink(COPPER.darkened(.25)),3.4)
   g.draw_line(see(Vector2(11,0))+Vector2(-.7,0),see(Vector2(11,15))+Vector2(-.7,0),ink(COPPER.lightened(.25)),.9)
   g.draw_circle(see(Vector2(11,15)),2.0,ink(BRASS))
  WIRE:
   var o:Vector2=see(Vector2(11.5,0))
   box(g,o,3.6,6.5,STEEL.darkened(.45))
   for i in 3:
    var y:float=-7.0-float(i)*1.2
    g.draw_line(o+Vector2(-1.8,y),o+Vector2(1.8,y),ink(COPPER.lightened(.15)),.9)
  CRATE:
   box(g,see(Vector2(10,0))+Vector2(9.0 if fwd.x>=0.0 else -9.0,-4.0),4.4,4.8,WOOD)
 gesture(g,tool,act,t,k,dir)
