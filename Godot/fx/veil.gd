extends RefCounted
# 战争迷雾与城市边界：只读 w.sight / w.domain，不影响模拟与输入。
const W=preload("res://world.gd")
const HALL=20.0
const NET=preload("res://network.gd")
const COPPER=Color("e6a858")
const RUST=Color("dc7c55")
const INK=Color("080d0fa0")
# 散雾：TRAVEL 为雾锋由近到远的用时，MELT 为单格溶解用时，合计约 1.8 秒。
const TRAVEL=1.0
const MELT=.8
# 开局与读档后的静默期，期间视野变化直接落定。
const CALM=.25
# 雾锋向外多铺的范围（半格计），盖过柔边采样。
const SKIRT=8
const LATER=1.0e9
# 视野 0/1/2 的位掩码：低字节已探明，高字节在视野内。
const TONE:Array[int]=[0,0xff,0xffff]
var layer:ColorRect
var top:Node2D
var mat:=ShaderMaterial.new()
var active:=false
var version:=-1
var rim:=PackedVector2Array()
var zone:=PackedByteArray()
# 每格低 16 位为当前视野，高 16 位为溶解前的旧景；due 为散尽的游戏时刻。
var pix:PackedInt32Array=PackedInt32Array()
var due:PackedFloat32Array=PackedFloat32Array()
var moving:PackedInt32Array=PackedInt32Array()
var eyes:Dictionary={}
var calm:float=0.0
var until:float=0.0
var field:ImageTexture
var dusk:ImageTexture
var land:ImageTexture
# 预览窗口：左上角、边长、可接通为正；gain 为窗口内的供地格。
var probe:=Vector4.ZERO
var gain:ImageTexture
# 预览塔与选中塔的供地格集，仅在位置或地图版本变化时重算。
var ghost:Dictionary={}
var owned:Dictionary={}

func setup(g)->void:
 mat.shader=preload("res://fx/veil.gdshader")
 layer=ColorRect.new()
 layer.name="FogOfWar"
 layer.mouse_filter=Control.MOUSE_FILTER_IGNORE
 layer.material=mat
 layer.hide()
 g.add_child(layer)
 top=Node2D.new()
 top.name="FogOverlay"
 top.draw.connect(_paint.bind(g))
 g.add_child(top)

func reset()->void:
 version=-1
 until=0.0
 probe=Vector4.ZERO
 ghost.clear()
 owned.clear()

func sees(g,at:Vector2)->bool:
 if not active:return true
 var c:=Vector2i(at.floor())
 if not Rect2i(0,0,W.N,W.N).has_point(c):return false
 var i:int=W.idx(c)
 if g.w.sight[i]!=2 or (pix[i]&0xff00)==0:return false
 # 旧视野始终可见，新点亮的格子散尽后才显示敌人。
 return (pix[i]&0xff000000)!=0 or g.now>=due[i]

func advance(g)->void:
 var w:W=g.w
 var cells:int=W.N*W.N
 active=w.borders_enabled and not g.bench and w.sight.size()==cells and w.domain.size()==cells
 layer.visible=active
 top.visible=active
 if not active:
  version=-1
  return
 if version!=w.vision_version:
  if version<0:calm=g.now+CALM
  version=w.vision_version
  if g.now<=calm:_snap(w)
  else:_melt(w,g.now)
  _trace(w)
 layer.size=g.screen()
 mat.set_shader_parameter("view",layer.size)
 mat.set_shader_parameter("origin",g.pt(Vector2.ZERO))
 mat.set_shader_parameter("tile",g.zoom)
 mat.set_shader_parameter("clock",g.now)
 mat.set_shader_parameter("melt",MELT if g.now<until else 0.0)

# 纹理只建一次，之后原地更新。
func _send(slot:String,tex:ImageTexture,img:Image)->ImageTexture:
 if tex==null:
  tex=ImageTexture.create_from_image(img)
  mat.set_shader_parameter(slot,tex)
 else:tex.update(img)
 return tex

# RG 为当前已知与视野，BA 为旧景；一级 mipmap 供着色器取柔边。
func _post()->void:
 var img:Image=Image.create_from_data(W.N,W.N,false,Image.FORMAT_RGBA8,pix.to_byte_array())
 img.generate_mipmaps()
 field=_send("field",field,img)

# 开局、重置与读档：整图直接落定，不播放溶解。
func _snap(w:W)->void:
 var sight:PackedByteArray=w.sight
 var current:Dictionary=w.net._eyes
 eyes=current.duplicate()
 until=0.0
 moving.clear()
 due.resize(sight.size())
 due.fill(0.0)
 pix.resize(sight.size())
 for i:int in sight.size():pix[i]=TONE[sight[i]]*0x10001
 _post()

# 视野变化只处理增减的视野圆：失去的立即隐藏，新点亮的由近到远溶解。
func _melt(w:W,now:float)->void:
 var sight:PackedByteArray=w.sight
 var next:Dictionary=w.net._eyes
 # 已散尽的格子并入旧景。
 var rest:PackedInt32Array=PackedInt32Array()
 for i:int in moving:
  if due[i]>now:rest.append(i)
  else:pix[i]=(pix[i]&0xffff)*0x10001
 moving=rest
 var waves:Array[Vector4i]=[]
 for id:int in next:
  var disk:Vector3i=next[id]
  if eyes.get(id,Vector3i.ZERO)==disk:continue
  var first:int=moving.size()
  var rows:PackedInt32Array=w.net.spans(disk)
  _sift(rows,sight)
  if moving.size()==first:continue
  var near:float=float(disk.z)
  for k:int in range(first,moving.size()):near=minf(near,_gap(moving[k],disk))
  waves.append(Vector4i(disk.x,disk.y,disk.z,floori(near)))
 for id:int in eyes:
  var disk:Vector3i=eyes[id]
  if next.get(id,Vector3i.ZERO)==disk:continue
  var rows:PackedInt32Array=w.net.spans(disk)
  _sift(rows,sight)
 eyes=next.duplicate()
 if not waves.is_empty():
  for wave:Vector4i in waves:_roll(w,wave,now)
  until=now+TRAVEL+MELT
  dusk=_send("due",dusk,Image.create_from_data(W.N,W.N,false,Image.FORMAT_RF,due.to_byte_array()))
 _post()

# 刷新圆内各格；旧景不高于当前视野，新点亮且未在溶解的格子等待分配时刻。
func _sift(rows:PackedInt32Array,sight:PackedByteArray)->void:
 for k:int in range(0,rows.size(),2):
  for i:int in range(rows[k],rows[k+1]):
   var tone:int=TONE[sight[i]]
   var old:int=pix[i]
   if (old&0xffff)==tone:continue
   pix[i]=tone|(old&(tone<<16))
   if tone>0xff and (old&0xffffffff)==(old&0xffff)*0x10001:
    due[i]=LATER
    moving.append(i)

# 格心到视野圆心的距离，以半格计。
func _gap(i:int,disk:Vector3i)->float:
 var c:Vector2i=W.cell(i)
 return Vector2(c*2+Vector2i.ONE-Vector2i(disk.x,disk.y)).length()

# 雾锋铺满整圆及外圈，跨格连续；多塔交叠取较早者，已在溶解的不倒退。
func _roll(w:W,wave:Vector4i,now:float)->void:
 var disk:Vector3i=Vector3i(wave.x,wave.y,wave.z+SKIRT)
 var rows:PackedInt32Array=w.net.spans(disk)
 var pace:float=TRAVEL/maxf(12.0,float(wave.z-wave.w))
 for k:int in range(0,rows.size(),2):
  for i:int in range(rows[k],rows[k+1]):
   var at:float=now+MELT+clampf((_gap(i,disk)-float(wave.w))*pace,0.0,TRAVEL)
   if due[i]<=now or due[i]>at:due[i]=at

# 领地外缘仅在领地变化时重算。
func _trace(w:W)->void:
 if zone==w.domain:return
 zone=w.domain.duplicate()
 land=_send("land",land,Image.create_from_data(W.N,W.N,false,Image.FORMAT_R8,zone))
 rim=_outline(zone,Vector2i(W.N,W.N),Vector2.ZERO)

# 格集外缘，含凹口、内孔与地图边：逐格线扫描并合并共线边。
func _outline(grid:PackedByteArray,size:Vector2i,origin:Vector2)->PackedVector2Array:
 var out:PackedVector2Array=PackedVector2Array()
 for axis:int in 2:
  var across:int=size.x if axis==0 else 1
  var along:int=1 if axis==0 else size.x
  var rows:int=size.y if axis==0 else size.x
  var cols:int=size.x if axis==0 else size.y
  for a:int in rows+1:
   var from:int=-1
   for b:int in cols+1:
    var border:bool=false
    if b<cols:
     var i:int=a*across+b*along
     var near:bool=a>0 and grid[i-across]!=0
     var far:bool=a<rows and grid[i]!=0
     border=near!=far
    if border:
     if from<0:from=b
    elif from>=0:
     out.append(origin+(Vector2(from,a) if axis==0 else Vector2(a,from)))
     out.append(origin+(Vector2(b,a) if axis==0 else Vector2(a,b)))
     from=-1
 return out

# 每格两段短划，随外缘一次算好，绘制时只需一次提交。
func _dashes(edge:PackedVector2Array)->PackedVector2Array:
 var out:PackedVector2Array=PackedVector2Array()
 for j:int in range(0,edge.size(),2):
  var from:Vector2=edge[j]
  var way:Vector2=(edge[j+1]-from).normalized()*.5
  var count:int=roundi(from.distance_to(edge[j+1])*2.0)
  for k:int in count:
   out.append(from+way*(float(k)+.2))
   out.append(from+way*(float(k)+.8))
 return out

# 取塔的实际供地格，与实际判定同源；有更新时返回 true。
func _fit(w:W,r:Rect2i,slot:Dictionary)->bool:
 var key:Vector3i=Vector3i(r.position.x,r.position.y,w.vision_version)
 if slot.has("key") and slot["key"]==key:return false
 var area:Rect2i=r.grow(NET.RELAY_REACH)
 var mask:PackedByteArray=PackedByteArray()
 mask.resize(area.size.x*area.size.y)
 mask.fill(0)
 var cells:PackedInt32Array=w.net.coverage(w,r,true)
 for i:int in cells:
  var c:Vector2i=w.cell(i)
  c-=area.position
  mask[c.y*area.size.x+c.x]=255
 var edge:PackedVector2Array=_outline(mask,area.size,Vector2(area.position))
 slot["key"]=key
 slot["area"]=area
 slot["mask"]=mask
 slot["edge"]=edge
 slot["dash"]=_dashes(edge)
 return true

func _upload()->void:
 var area:Rect2i=ghost["area"]
 var mask:PackedByteArray=ghost["mask"]
 var img:Image=Image.create_from_data(area.size.x,area.size.y,false,Image.FORMAT_R8,mask)
 gain=_send("gain",gain,img)

# 边界线贴地，位于建筑之下；越界着色由着色器完成。
func ground(g)->void:
 if not active:return
 var lot:Dictionary=g.w.lots.get(g.selected,{})
 var shown:bool=g.tool!="" or lot.get("kind","") in ["hall","relay"]
 probe=Vector4.ZERO
 if g.plan.live and g.plan.full and g.plan.tool=="relay":
  if _fit(g.w,g.plan.rect,ghost):_upload()
  var area:Rect2i=ghost["area"]
  probe=Vector4(area.position.x,area.position.y,area.size.x,1.0 if g.plan.problem=="" else -1.0)
 mat.set_shader_parameter("edge",1.0 if shown else 0.0)
 mat.set_shader_parameter("probe",probe)
 if shown and rim.size()>1:
  var xf:Transform2D=g.plan._view(g)
  var line:PackedVector2Array=xf*rim
  g.draw_multiline(line,INK,3.4,true)
  g.draw_multiline(line,COPPER,1.5,true)
 top.queue_redraw()

# 供地外缘：接通为实线，离线为暗色短划。
func _contour(g,slot:Dictionary,tone:Color,dashed:bool)->void:
 var edge:PackedVector2Array=slot["dash" if dashed else "edge"]
 if edge.is_empty():return
 var xf:Transform2D=g.plan._view(g)
 var line:PackedVector2Array=xf*edge
 if dashed:
  top.draw_multiline(line,Color(tone.darkened(.3),.7),1.4,true)
  return
 top.draw_multiline(line,INK,3.2,true)
 top.draw_multiline(line,tone,1.5,true)

# 迷雾之上：来袭预警、发电塔供地外缘与接网状态。
func _paint(g)->void:
 if not active:return
 g.warning(top)
 if probe.w!=0.0:_contour(g,ghost,COPPER if probe.w>0.0 else RUST,probe.w<0.0)
 var lot:Dictionary=g.w.lots.get(g.selected,{})
 if lot.get("kind","")!="relay" or g.w.building(lot):return
 var linked:bool=g.w.in_grid(int(lot.id))
 var tone:Color=COPPER if linked else RUST
 _fit(g.w,lot.rect,owned)
 _contour(g,owned,Color(tone,.75),not linked)
