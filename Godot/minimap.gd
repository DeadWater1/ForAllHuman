extends RefCounted
# 左下角小地图：正北向上的方形投影。由 hud.gd 绘制并转发鼠标，main.gd 每帧取回镜头位置。
const Campaign=preload("res://campaign.gd")
const N:int=192
const PAD:float=11.0
# 动态层复查间隔：交战中，以及布防或暂停时。
const REFRESH_MS:int=200
const IDLE_MS:int=1000
const GLIDE:float=12.0
const FOG:Color=Color("0a1114")
const GRID:Color=Color("adc2b622")
const SECTORS:int=6
const RIM:Color=Color("8c7350")
const CAMERA:Color=Color("fff5ddd8")
const ALERT:Color=Color("ff3a2c")
const HALL:Color=Color("dfff83")
const WALL:Color=Color("85c5a1")
const LOT:Color=Color("76ed71")
const GUN:Color=Color("c1f895")
const FOE:Color=Color("ff5038")
const DETAIL:int=4
const WEAPONS=["tower","catapult","machine","tesla"]
var box:Rect2=Rect2()
var field:Rect2=Rect2()
var dragging:bool=false
var seeking:bool=false
var goal:Vector2=Vector2.ZERO
var _version:int=-1
var _stage:String=""
var _next:int=0
# 仅在视野或边界变化时重绘地形。地形与标记分层，交战时只刷新薄的标记层。
var _survey:SubViewport
var _data:ImageTexture
var _ground:ViewportTexture
var _hall:=Vector2.ZERO
var _lines:=PackedVector2Array()
var _crosses:=PackedVector2Array()
var _marks_rim:=PackedVector2Array()
# 动态层：建筑与可见敌群。
var _marks:Image
var _dots:ImageTexture

func setup(hud):
 _survey=SubViewport.new()
 _survey.name="Survey"
 _survey.size=Vector2i.ONE*N*DETAIL
 _survey.disable_3d=true
 _survey.gui_disable_input=true
 _survey.render_target_update_mode=SubViewport.UPDATE_DISABLED
 var sheet:=ColorRect.new()
 sheet.size=Vector2(_survey.size)
 var ink:=ShaderMaterial.new()
 ink.shader=preload("res://fx/survey.gdshader")
 _data=ImageTexture.create_from_image(Image.create(N,N,false,Image.FORMAT_RGBA8))
 ink.set_shader_parameter("atlas",_data)
 sheet.material=ink
 _survey.add_child(sheet)
 hud.add_child(_survey)
 _ground=_survey.get_texture()

func cancel():
 dragging=false
 seeking=false

func close():
 cancel()
 _stage=""
 box=Rect2()
 field=Rect2()

func to_map(cell:Vector2)->Vector2:
 return field.position+cell*field.size/float(N)

func to_cell(point:Vector2)->Vector2:
 return ((point-field.position)*float(N)/field.size).clamp(Vector2.ZERO,Vector2(N,N))

func glide(from:Vector2,dt:float)->Vector2:
 if not seeking:return from
 var next:Vector2=from.lerp(goal,1.0-exp(-GLIDE*dt))
 if next.distance_squared_to(goal)>.0025:return next
 seeking=false
 return goal

func _aim(point:Vector2):
 goal=to_cell(point)
 seeking=true

# 返回 true 表示事件已由小地图接管，不再传给场景。
func input(hud,g,event:InputEvent)->bool:
 # 场景正在拖建或框选时，左键与移动一律交回 main。
 var busy:bool=g.picker.pressed or g.stroke
 if busy:dragging=false
 var pinch:InputEventGesture=event as InputEventGesture
 if pinch!=null:return dragging or box.has_point(pinch.position)
 var click:InputEventMouseButton=event as InputEventMouseButton
 if click!=null:
  var over:bool=box.has_point(click.position)
  # 滚轮在小地图上不缩放场景。
  if click.button_index>=MOUSE_BUTTON_WHEEL_UP and click.button_index<=MOUSE_BUTTON_WHEEL_RIGHT:return dragging or over
  if busy or click.button_index!=MOUSE_BUTTON_LEFT:return false
  if not click.pressed:
   var held:bool=dragging
   dragging=false
   return held
  if not over or hud.hit(click.position)!="panel":return false
  if field.has_point(click.position):
   g.follow=false
   g.dragging=false
   dragging=true
   _aim(click.position)
  return true
 var motion:InputEventMouseMotion=event as InputEventMouseMotion
 if motion==null or not dragging:return false
 # 松开事件丢失时立即收尾。
 if (motion.button_mask&MOUSE_BUTTON_MASK_LEFT)==0:
  dragging=false
  return false
 _aim(motion.position)
 return true

# 左右面板使用 HUD 同一次布局计算出的边长与底边。
func draw(hud,g,bounds:Rect2):
 if g.expedition.visible:
  close()
  return
 var view:Vector2=g.screen()
 if box!=bounds:
  box=bounds
  field=box.grow(-PAD)
  _scale_lines()
 _refresh(g,g.w)
 hud.panel(box)
 hud.draw_rect(field,FOG)
 if _ground!=null:hud.draw_texture_rect(_ground,field,false)
 hud.draw_multiline(_lines,GRID,1.0)
 hud.draw_multiline(_crosses,Color("bdcaba42"),1.0)
 if _dots!=null:hud.draw_texture_rect(_dots,field,false)
 _beacon(hud)
 _camera(hud,g,view)
 hud.draw_rect(field,Color("030606bf"),false,3.0)
 hud.draw_rect(field,RIM,false,1.0)
 hud.draw_multiline(_marks_rim,Color("cdad7cb3"),1.0)
 _sides(hud,g)

# 雾面保留分区和细刻度，在探明区域上尽量淡化。
func _scale_lines():
 _lines.clear()
 _crosses.clear()
 _marks_rim.clear()
 for j:int in range(1,SECTORS):
  var at:=to_map(Vector2.ONE*(N*j/float(SECTORS))).floor()+Vector2(.5,.5)
  _lines.append_array(PackedVector2Array([Vector2(at.x,field.position.y),Vector2(at.x,field.end.y),Vector2(field.position.x,at.y),Vector2(field.end.x,at.y)]))
  for i:int in range(1,SECTORS):
   var dot:=Vector2(to_map(Vector2(i*N/float(SECTORS),0)).x,at.y)
   _crosses.append_array(PackedVector2Array([dot-Vector2(2,0),dot+Vector2(2,0),dot-Vector2(0,2),dot+Vector2(0,2)]))
 var a:=field.position
 var b:=field.end
 for i:int in range(1,SECTORS*4):
  var p:=a.lerp(b,i/float(SECTORS*4))
  var d:=5.0 if i%4==0 else 2.0
  _marks_rim.append_array(PackedVector2Array([Vector2(p.x,a.y),Vector2(p.x,a.y+d),Vector2(p.x,b.y),Vector2(p.x,b.y-d),
   Vector2(a.x,p.y),Vector2(a.x+d,p.y),Vector2(b.x,p.y),Vector2(b.x-d,p.y)]))

# 市政厅在密集街区里仍可辨认。菱形与视窗同向，中间为浅色表芯。
func _beacon(hud):
 if _hall==Vector2.ZERO:return
 var p:=to_map(_hall)
 var radius:=clampf(field.size.x*.013,3.9,5.0)
 var mark:=PackedVector2Array()
 for d:Vector2 in [Vector2.UP,Vector2.RIGHT,Vector2.DOWN,Vector2.LEFT,Vector2.UP]:
  mark.append(p+d*radius)
 hud.draw_colored_polygon(mark,Color("24512b"))
 hud.draw_polyline(mark,Color("08170f"),2.65,true)
 hud.draw_polyline(mark,HALL,1.15,true)
 hud.draw_circle(p,1.45,Color("fffbc6"))

func _camera(hud,g,view:Vector2):
 var quad:PackedVector2Array=PackedVector2Array()
 for corner:Vector2 in [Vector2.ZERO,Vector2(view.x,0),view,Vector2(0,view.y)]:
  var cell:Vector2=g.ground_at(corner)
  quad.append(to_map(cell))
 var a:Vector2=field.position
 var b:Vector2=field.end
 var frame:PackedVector2Array=PackedVector2Array([a,Vector2(b.x,a.y),b,Vector2(a.x,b.y)])
 for part:PackedVector2Array in Geometry2D.intersect_polygons(quad,frame):
  part.append(part[0])
  hud.draw_polyline(part,Color("0b0c09bd"),2.65,true)
  hud.draw_polyline(part,CAMERA,1.12,true)

# 由来袭区指向城内的正方向。
static func _inward(area:Rect2i)->Vector2:
 var way:Vector2=Campaign.TOWN-Vector2(area.get_center())
 if absf(way.x)>absf(way.y):return Vector2(signf(way.x),0)
 return Vector2(0,signf(way.y))

# 来袭三角；布防阶段须等警报，之前不取任何方向数据。
func _sides(hud,g):
 var phase:String=g.phase
 var fronts:Array=[]
 if g.w.skirmish:
  if g.w.warned():fronts=g.w.round_fronts()
 elif phase=="fight" and g.w.next_alert():
  fronts=Campaign.fronts(g.w.scenario_seed,g.w.round_id+1)
 elif phase in ["ready","fight"] or (phase=="plan" and g.w.warned()):fronts=g.w.round_fronts()
 var beat:float=.5+.5*sin(Time.get_ticks_msec()*.005)
 var k:float=1.0+.14*beat
 # 三角与光晕收在图内。
 var safe:Rect2=field.grow(-13.0)
 for area:Rect2i in fronts:
  var ahead:Vector2=_inward(area)
  var across:Vector2=ahead.orthogonal()*9.0
  var at:Vector2=to_map(Vector2(area.get_center())).clamp(safe.position,safe.end)
  var tri:PackedVector2Array=PackedVector2Array([at+ahead*11.0*k,at+(across-ahead*6.0)*k,at-(across+ahead*6.0)*k])
  hud.draw_circle(at,10.0+3.0*beat,Color(ALERT,.14+.12*beat))
  hud.draw_colored_polygon(tri,ALERT.lightened(.15*beat))
  tri.append(tri[0])
  hud.draw_polyline(tri,Color("2a0806"),1.3,true)

# 底图只随视野版本重画；阶段、波次、暂停或建筑增减时立即重画动态层，其余时间降频复查。
func _refresh(g,w):
 var version:int=w.vision_version
 if version!=_version:
  _version=version
  _next=0
  _compose(w)
 var phase:String=g.phase
 var fight:bool=phase=="fight"
 var paused:bool=g.paused
 var stage:String="%s/%s/%d/%d/%d"%[phase,paused,int(w.round_id),int(w.uid),int(w.lots.size())]
 var now:int=Time.get_ticks_msec()
 if stage==_stage and now<_next:return
 _stage=stage
 _next=now+(REFRESH_MS if not paused else IDLE_MS)
 _plot(g,w,fight)

# R 为全图地物类型，G 为视野亮度，B 为可建范围。敌情单独按实际视野绘制。
# 类型 1–5 依次为两类地表、林、山、水，6 浅水，7–9 石、铁、煤。
func _compose(w):
 var land:PackedByteArray=w.land
 var shallow:PackedByteArray=w.shallow
 var ore:PackedByteArray=w.ore
 var sight:PackedByteArray=w.sight
 var domain:PackedByteArray=w.domain
 var out:=PackedInt32Array()
 out.resize(N*N)
 for i:int in N*N:
  var kind:int=land[i]+1
  if ore[i]>0:kind=6+ore[i]
  elif kind==5 and shallow[i]!=0:kind=6
  out[i]=kind|(0xff00 if sight[i]==2 else (0xb000 if sight[i]==1 else 0x9c00))|(0xff0000 if domain[i]!=0 else 0)|0xff000000
 _data.update(Image.create_from_data(N,N,false,Image.FORMAT_RGBA8,out.to_byte_array()))
 _survey.render_target_update_mode=SubViewport.UPDATE_ONCE

# 绿色建筑保留实际占地和墙门连接。雾未散尽的地块不提前标出敌人。
func _plot(g,w,fight:bool):
 if _marks==null:_marks=Image.create(N*DETAIL,N*DETAIL,false,Image.FORMAT_RGBA8)
 _marks.fill(Color.TRANSPARENT)
 _hall=Vector2.ZERO
 for b:Dictionary in w.lots.values():
  if not g.standing(b):continue
  var kind:String=b.kind
  var area:Rect2i=b.rect
  if kind=="hall":
   _hall=g.mid(area)
   continue
  var r:=Rect2i(area.position*DETAIL,area.size*DETAIL)
  var wall:bool=w.Structures.rotates(kind)
  var ink:Color=WALL if wall else GUN if kind in WEAPONS else LOT
  _marks.fill_rect(r,Color("102818"))
  var face:=r.grow(-1)
  if wall:
   # 整段墙体相邻的边界只有一道暗线。
   face.size+=Vector2i.ONE
  _marks.fill_rect(face,ink)
  if face.size.y>4:_marks.fill_rect(Rect2i(face.position,Vector2i(face.size.x,2)),ink.lightened(.38))
 var patrol:PackedFloat32Array=w.patrols()
 for j:int in range(0,patrol.size(),w.PATROL_STRIDE):
  _enemy(g,Vector2(patrol[j],patrol[j+1]))
 if fight:
  var units:PackedFloat32Array=w.units
  for i:int in range(0,units.size(),w.STRIDE):
   if units[i+3]>0:_enemy(g,g.unit_pos(i))
 if _dots==null:_dots=ImageTexture.create_from_image(_marks)
 else:_dots.update(_marks)

func _enemy(g,spot:Vector2):
 var bounds:=Rect2i(0,0,N*DETAIL,N*DETAIL)
 var at:=Vector2i((spot*DETAIL).floor())
 if not bounds.has_point(at) or not g.veil.sees(g,spot):return
 if g.w.sight[(at.y/DETAIL)*N+at.x/DETAIL]!=2:return
 var core:=Rect2i(at-Vector2i(2,2),Vector2i(5,5))
 _marks.fill_rect(core.grow(2).intersection(bounds),Color("9e221ce5"))
 _marks.fill_rect(core.intersection(bounds),FOE)
