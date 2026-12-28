extends RefCounted
# 天气是 g.now 与地图的纯函数：读档、暂停、倍速自动一致，不触碰模拟。
const FADE:float=5.0
const NAMES:Array[String]=["阴霾","暴雨","飞雪"]
var kind:int=0
var rain:float=0.0
var snow:float=0.0
var veil:ColorRect=ColorRect.new()
var badge:CanvasLayer=CanvasLayer.new()
var face:Control=Control.new()
var look:ShaderMaterial=ShaderMaterial.new()
var font:Font
var salt:int=0
var index:int=0
var from:float=0.0
var until:float=0.0
var birth:float=0.0
var drawn:int=-1

# 雨雪挂在调色层之下，随 layer.hide() 一并消失，并始终低于战雾与 HUD。
func setup(layer:ColorRect)->void:
 look.shader=preload("res://fx/weather.gdshader")
 veil.material=look
 veil.mouse_filter=Control.MOUSE_FILTER_IGNORE
 veil.visible=false
 layer.add_child(veil)
 face.mouse_filter=Control.MOUSE_FILTER_IGNORE
 face.size=Vector2(84,30)
 face.draw.connect(_badge)
 badge.add_child(face)
 layer.add_child(badge)
 layer.visibility_changed.connect(func()->void:badge.visible=layer.visible)

func _span(i:int)->float:
 return 40.0+float(hash(salt+i*104729)%4001)*.01

# 晴雨相间，每四段必有一雨一雪，先后随机。
func _kind(i:int)->int:
 if i%2==0:return 0
 var first:int=1+(hash(salt+(i/4)*7919)&1)
 return first if i%4==1 else 3-first

func step(g,grade:ShaderMaterial)->void:
 var now:float=g.now
 var land:String=str(g.w.get("biome")) if g.w.map_mode==4 else ""
 var fresh:int=hash("%s/%s"%[g.w.seed_id,land])
 if fresh!=salt or now<from or until<=0.0:
  salt=fresh;index=0;from=0.0;birth=0.0
  until=_span(0)
 while now>=until:
  index+=1
  from=until
  until+=_span(index)
  if index%2==1:birth=from
 kind=_kind(index)
 var was:int=_kind(index-1) if index>0 else 0
 var blend:float=smoothstep(0.0,FADE,now-from)
 rain=lerpf(float(was==1),float(kind==1),blend)
 snow=lerpf(float(was==2),float(kind==2),blend)
 grade.set_shader_parameter("rain",rain)
 grade.set_shader_parameter("snow",snow)
 veil.size=g.screen()
 veil.visible=rain+snow>.004
 if veil.visible:
  var values:Dictionary={"clock":now-birth,"rain":rain,"snow":snow,"tile":g.zoom,"view":veil.size,"origin":g.pt(Vector2(96,96))}
  for key:String in values:look.set_shader_parameter(key,values[key])
 # 左上角若已有面板则顺延其下，弹窗与结算时隐藏。
 var dock:Rect2=Rect2(16,11,84,30)
 for r:Rect2 in g.hud.panels:
  if r.grow(6).intersects(dock):dock.position.y=r.end.y+8.0
 var modal:bool=g.expedition.visible or g.phase in ["win","loss"]
 face.position=dock.position
 face.visible=not modal and dock.position.y<160.0
 font=g.hud.font
 if drawn!=kind:
  drawn=kind
  face.queue_redraw()

func _badge()->void:
 if font==null:return
 var ink:Color=[Color("b9a688"),Color("8fb4c4"),Color("cfdde0")][kind]
 face.draw_rect(Rect2(0,0,84,30),Color("101a1cb8"))
 face.draw_rect(Rect2(0,0,2,30),Color("a07c48"))
 var at:Vector2=Vector2(21,12)
 for q:Vector3 in [Vector3(-5,1,3.6),Vector3(0,-2,5),Vector3(5.5,1,3.8)]:
  face.draw_circle(at+Vector2(q.x,q.y),q.z,ink.darkened(.3))
 for i:int in 3:
  var p:Vector2=at+Vector2(-5.0+i*5.0,9)
  match kind:
   0:face.draw_line(p-Vector2(2,0),p+Vector2(1.5,0),ink,1.3,true)
   1:face.draw_line(p+Vector2(1,-2),p+Vector2(-1,3),ink,1.3,true)
   2:face.draw_circle(p+Vector2(0,(i%2)*2.0),1.4,ink)
 face.draw_string(font,Vector2(40,20),NAMES[kind],HORIZONTAL_ALIGNMENT_LEFT,-1,13,Color("d9cdb2"))

# 地面水花画在建筑与单位之前，一次批量提交。
func ground(g)->void:
 if rain<.02 or not veil.is_visible_in_tree():return
 var z:float=g.zoom
 var now:float=g.now
 var view:Vector2=g.screen()
 var base:Vector2=g.pt(Vector2(96,96))
 var points:PackedVector2Array=PackedVector2Array()
 var tints:PackedColorArray=PackedColorArray()
 for i:int in 64:
  var beat:float=now*1.7+float(i)*.618
  var age:float=fposmod(beat,1.0)
  var roll:int=hash(i*8191+int(beat)*131)
  var p:Vector2=Vector2(fposmod(base.x+float(roll&4095),view.x),fposmod(base.y+float((roll>>12)&4095)*.6,view.y))
  var tint:Color=Color(.62,.73,.78,rain*.36*(1.0-age))
  var wide:float=z*(.03+.12*age)
  var oval:Vector2=Vector2(wide,wide*.55)
  for j:int in 6:
   points.append(p+Vector2.from_angle(TAU*j/6.0)*oval)
   points.append(p+Vector2.from_angle(TAU*(j+1)/6.0)*oval)
   tints.append(tint)
  for side:float in [-1.0,1.0]:
   var hop:Vector2=p+Vector2(side*wide*.7,-z*.4*age*(1.0-age))
   points.append(hop)
   points.append(hop+Vector2(side*.02,-.05)*z)
   tints.append(tint)
 g.draw_multiline_colors(points,tints,1.0)
