extends RefCounted
# Index 0 is unused so that every table is addressed by kind.
const CELL:=128
const WALK_ROWS:=16
const ATTACK_ROW:=16
const FALL_ROW:=24
const CROP:=608.0/544.0
const MODEL_UNIT:=148.0/544.0
const HP:Array[float]=[1.0,70.0,600.0,120.0,145.0,400.0]
const INTERVAL:Array[int]=[1,20,36,12,48,36]
const BODY:Array[float]=[.88,.88,1.28,.8976,.88,1.2]
# Model-space ground distance per cycle: 2 * reach / stance share.
const STRIDE:Array[float]=[1.0,2.2105,0.6452,1.6,.78,.67]
const ATTACK_RATE:Array[float]=[1.0,0.8,0.5,0.8,0.5,0.5]
const FALL_RATE:Array[float]=[1.0,0.7,0.5,0.7,0.6,0.45]
const SLOT:=6
const CORE:=240.0 # Ironclad health beneath its plates.
const BLEND:=.12
# Ground headings on screen: right, then clockwise in 45 degree codes.
const HEADING:Array[Vector2]=[Vector2(1.06,0),Vector2(.75,.44),Vector2(0,.63),Vector2(-.75,.44),Vector2(-1.06,0),Vector2(-.75,-.44),Vector2(0,-.63),Vector2(.75,-.44)]
const LEAN:Array[float]=[1.0,1.15,.6,1.1,.5,.5]
const TEMPO:Array[float]=[1.0,1.2,.7,1.25,.8,.65]
var sheets:Array[Texture2D]=[]
# Render-only state, addressed by the stable unit slot.
var weights:=PackedFloat32Array()
var stamps:=PackedFloat64Array()
var planted:=PackedFloat32Array()

# Slots are reused between battles, so no pose may survive one.
func reset()->void:
 weights.clear()
 stamps.clear()
 planted.clear()

func setup()->void:
 sheets=[null]
 for kind:int in range(1,HP.size()):
  sheets.append(load("res://art/fx/fiend_%d.png"%kind) as Texture2D)

func cell(face:int,row:int)->Rect2:
 return Rect2(face*CELL,row*CELL,CELL,CELL)

# Ease the idle weight in simulation time, so a pause freezes it.
# A strike drops it at once: attack frames are never deformed.
func settle(g,i:int,rest:float,strike:bool=false)->float:
 var slot:int=i/SLOT
 if slot>=weights.size():
  var old:int=weights.size()
  var count:int=maxi(slot+1,g.w.units.size()/SLOT)
  weights.resize(count)
  stamps.resize(count)
  planted.resize(count)
  for j in range(old,count):
   weights[j]=0.0
   stamps[j]=-1000.0
   planted[j]=-1.0
 var tick:float=g.w.tick
 var carry:float=g.carry
 var time:float=tick+clampf(carry*20,0,1)
 var passed:float=time-stamps[slot]
 stamps[slot]=time
 if strike:
  weights[slot]=0.0
  return 0.0
 var weight:float=weights[slot]
 # Steady walking: nothing to ease.
 if rest<=0.0 and weight<=0.0:return 0.0
 if passed<-1.0 or passed>20.0:
  # New battle, loaded state or a unit that was off screen.
  weight=rest
  planted[slot]=-1.0
 elif passed>0.0:
  weight=move_toward(weight,rest,passed*BLEND)
 weights[slot]=weight
 return weight

# Forward pressure, slight sway and irregular surges. The origin is the
# foot anchor, so only the body above it is displaced.
func press(g,i:int,p:Vector2,weight:float,kind:int)->Transform2D:
 var slot:int=i/SLOT
 var units=g.w.units
 var tick:float=g.w.tick
 var carry:float=g.carry
 var time:float=(tick+clampf(carry*20,0,1))*TEMPO[kind]
 var own:float=fposmod(slot*.618034,1.0)
 var beat:float=time/(50.0+own*38.0)+own*7.3
 var turn:float=floorf(beat)
 var u:float=beat-turn
 var chance:float=fposmod(sin(turn*12.9898+slot*.377)*4375.85,1.0)
 var surge:float=0.0
 if chance<.55:
  surge=smoothstep(.08,.3,u)*(1.0-smoothstep(.42,.95,u))*(.6+chance*.7)
 var lean:float=.028+.012*sin(time*(.05+own*.03)+own*TAU)+.085*surge
 var sway:float=sin(time*(.085+own*.05)+slot*3.83)*.02*(1.0-surge*.6)
 var ahead:Vector2=HEADING[int(units[i+2])&7]*lean
 var amount:float=weight*LEAN[kind]
 return Transform2D(Vector2.RIGHT,Vector2((sway-ahead.x)*amount,1.0-ahead.y*amount),p)

# 巡游与追击共享同一套八向图集与步长，体型和步相按原巡游编号保持一致。
func walk_frame(kind:int,path:float,variant:int,scale:float)->int:
 var cycle:float=STRIDE[kind]*MODEL_UNIT*scale
 return posmod(int((path/cycle+variant/47.0)*WALK_ROWS),WALK_ROWS)

func roam(g,p:Vector2,kind:int,id:int,face:int,path:float,moving:bool)->void:
 var variant:int=hash(31+id)%47
 var scale:float=g.UNIT_SCALE*BODY[kind]*(.94+variant*.0026)
 var size:float=g.zoom*scale*CROP
 var row:int=walk_frame(kind,path,variant,scale)
 if not moving:p.x+=g.zoom*.012*sin(g.w.clock*2.1+variant)
 var tint:=Color.WHITE.darkened((variant%5)*.035)
 g.draw_texture_rect_region(sheets[kind],Rect2(p-Vector2(.5,.71875)*size,Vector2.ONE*size),cell(face,row),tint)
 if kind==3 or kind==4:gleam(g,Transform2D(0.0,p),face,size,kind,id/SLOT,false)

func unit(g,i:int,p:Vector2,kind:int)->void:
 var sheet:Texture2D=sheets[kind]
 var units=g.w.units
 var last=g.w.last_units
 var variant:int=hash(31+int(g.w.patrol_looks.get(i,i)))%47
 var zoom:float=g.zoom
 var unit_scale:float=g.UNIT_SCALE
 var grow:float=BODY[kind]*(.94+variant*.0026)
 var size:float=zoom*unit_scale*grow*CROP
 var alpha:float=clampf(g.carry*20,0,1)
 var now:float=units[i+5]
 var before:float=last[i+5]
 var cool:int=int(units[i+4])
 var row:int=ATTACK_ROW
 var moving:bool=now-before>.0005
 var frame:int=-1
 if not moving and cool>0:
  frame=int((INTERVAL[kind]-cool+alpha)*ATTACK_RATE[kind])
 var swing:bool=frame>=0 and frame<8
 var rest:float=0.0 if swing else 1.0-clampf((now-before)/.014,0,1)
 var idle:float=settle(g,i,rest,swing)
 var slot:int=i/SLOT
 var path:float=lerpf(before,now,alpha)
 if swing:
  # After the swing, hold the planted ready pose.
  row=ATTACK_ROW+frame
  planted[slot]=path
 else:
  # Tiny crowd nudges must not flicker between the walk and ready poses.
  if planted[slot]>=0.0 and absf(path-planted[slot])>.03:planted[slot]=-1.0
  if planted[slot]<0.0 and not moving and idle>=.6:planted[slot]=path
  if planted[slot]<0.0:
   row=walk_frame(kind,path,variant,unit_scale*grow)
 var hp:float=units[i+3]
 var hurt:bool=hp<HP[kind]
 var plated:bool=kind==5 and hp>CORE
 var col:Color=Color.WHITE.darkened((variant%5)*.035)
 if hurt and not plated:
  col=col.lerp(Color("d6886a"),.25)
 var origin:Vector2=p
 var pose:Transform2D=Transform2D(0.0,p)
 if idle>.01:
  pose=press(g,i,p,idle,kind)
  g.draw_set_transform_matrix(pose)
  origin=Vector2.ZERO
 g.draw_texture_rect_region(sheet,Rect2(origin-Vector2(.5,.71875)*size,Vector2.ONE*size),cell(int(units[i+2]),row),col)
 if idle>.01:
  g.draw_set_transform(Vector2.ZERO)
 if kind==3 or kind==4:gleam(g,pose,int(units[i+2])&7,size,kind,slot,swing)
 if hurt and zoom>=68:
  var top:Vector2=p-Vector2(0,size*.5)
  if plated:plates(g,top,size*.3,(hp-CORE)/(HP[kind]-CORE))
  else:g.bar(top,size*.21,clampf(hp/(CORE if kind==5 else HP[kind]),0,1),Color("e38b64"),2)

# Witch eyes and spitter maw, attached to the deformed body.
func gleam(g,pose:Transform2D,face:int,size:float,kind:int,slot:int,hot:bool)->void:
 var ahead:Vector2=HEADING[face]
 var time:float=float(g.w.tick)+clampf(float(g.carry)*20,0,1)
 var beat:float=(.75+.25*sin(time*.16+slot*2.4))*(.4 if ahead.y<-.1 else 1.0)
 var witch:bool=kind==3
 var local:Vector2=Vector2(ahead.x*.03,-.37) if witch else Vector2(ahead.x*.14,ahead.y*.14-.13)
 var at:Vector2=pose*(local*size)
 var tint:Color=Color(1.0,.13,.08) if witch else Color(.68,.95,.14)
 tint.a=beat*(.6 if hot else .36)
 g.haze(at,Vector2(.17,.13)*size,tint)
 if ahead.y>=-.1:g.draw_circle(at,maxf(.7,size*.011),Color(tint.lightened(.45),beat))

func plates(g,at:Vector2,width:float,ratio:float)->void:
 var pitch:float=width/5.0
 var left:Vector2=at-Vector2(width*.5,2)
 g.draw_rect(Rect2(left-Vector2.ONE,Vector2(width+1.0,5)),Color("10161d"))
 for k:int in 5:
  var spot:Vector2=left+Vector2(pitch*k,0)
  var fill:float=(pitch-1.0)*clampf(ratio*5.0-k,0,1)
  g.draw_rect(Rect2(spot,Vector2(pitch-1.0,3)),Color("2c3c4c"))
  if fill>0.0:
   g.draw_rect(Rect2(spot,Vector2(fill,3)),Color("6fa3cf"))
   g.draw_rect(Rect2(spot,Vector2(fill,1)),Color("c4e1f5"))

func fallen(g,body:Array,kind:int)->void:
 var units=g.w.units
 var i:int=body[1]
 var tick:float=g.w.tick
 var born:float=body[0]
 var age:float=maxf(0,tick-born+clampf(g.carry*20,0,1))
 var p:Vector2=g.pt(Vector2(units[i],units[i+1]))
 var variant:int=hash(31+int(g.w.patrol_looks.get(i,i)))%47
 var zoom:float=g.zoom
 var unit_scale:float=g.UNIT_SCALE
 var size:float=zoom*unit_scale*BODY[kind]*(.94+variant*.0026)*CROP
 var fade:float=clampf(1-(age-80)/90,0,1)
 var row:int=FALL_ROW+mini(7,int(age*FALL_RATE[kind]))
 var tint:Color=Color.WHITE.lerp(Color("71655b"),clampf(age/15,0,1))
 tint.a=fade
 g.haze(p,Vector2(.48,.19)*zoom*BODY[kind],Color(.12,.055,.042,fade*.9))
 g.draw_texture_rect_region(sheets[kind],Rect2(p-Vector2(.5,.71875)*size,Vector2.ONE*size),cell(int(units[i+2]),row),tint)
