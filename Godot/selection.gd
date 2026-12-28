extends RefCounted
# 框选、批量操作与市场范围提示。g 为 main.gd 实例，动态取值一律显式标注类型。
const THRESHOLD=6.0
const CONFIRM_MS=5000
# 忽略紧随其后的连击，防止双击直接越过确认。
const BOUNCE_MS=250
const MINT=Color("bdf3d6")
const DANGER=Color("ff6f5a")
const MARKET_FILL=Color("b9c76a26")
const MARKET_LINE=Color("dcdc8cb4")
const MARKET_GLOW=Color("cfe08a2c")
const HOME_FILL=Color("c9e07a4a")
const HOME_LINE=Color("ecf5a6e0")
var pressed:=false
var active:=false
var origin:=Vector2.ZERO
# 起点记在地面坐标上，拖框途中平移或缩放镜头也不会漂移。
var anchor:=Vector2.ZERO
var cursor:=Vector2.ZERO
var preview:Dictionary={}
var covered:Dictionary={}
var armed:Dictionary={}
var armed_at:int=0
var prompt:=""
# 升级入口与排屋视觉，经 g.picker.up 共用。
var up:=preload("res://upgrade_ui.gd").new()

func busy()->bool:return pressed or not armed.is_empty()

func question()->String:return "" if armed.is_empty() else prompt

func disarm():
 armed={}
 prompt=""

func cancel():
 pressed=false
 active=false
 preview={}
 disarm()

# ---- 选择 ----
func begin(g,point:Vector2):
 cancel()
 pressed=true
 origin=point
 cursor=point
 anchor=g.ground_at(point)

func move(point:Vector2):
 cursor=point
 if not active and origin.distance_to(point)>=THRESHOLD:active=true

func release(g,point:Vector2,shift:bool):
 if not pressed:return
 move(point)
 var found:Dictionary={}
 if active:found=hits(g)
 else:
  var id:int=g.pick(point)
  if id>0:found[id]=true
 cancel()
 if shift and found.is_empty():return
 assign(g,merged(g,found,shift))

func assign(g,ids:Dictionary):
 disarm()
 g.selected=0
 g.group={}
 if ids.size()==1:
  var only:int=ids.keys()[0]
  g.selected=only
 elif ids.size()>1:g.group=ids

func current(g)->Dictionary:
 var ids:Dictionary=g.group
 var out:Dictionary=ids.duplicate()
 var only:int=g.selected
 var lots:Dictionary=g.w.lots
 if out.is_empty() and lots.has(only):out[only]=true
 return out

# 拖框时返回松手后的结果，否则返回当前多选。
func shown(g)->Dictionary:
 if active:return preview
 var ids:Dictionary=g.group
 return ids

# Shift：含有未选目标时追加，全部已选时移除。
func merged(g,found:Dictionary,shift:bool)->Dictionary:
 if not shift:return found
 var out:Dictionary=current(g)
 var adding:=false
 for id:int in found:
  if not out.has(id):adding=true
 for id:int in found:
  if adding:out[id]=true
  else:out.erase(id)
 return out

func box(g)->Rect2:
 var start:Vector2=g.pt(anchor)
 return Rect2(start,cursor-start).abs()

func outline(g,r:Rect2i)->PackedVector2Array:
 var a:=Vector2(r.position)
 var b:=Vector2(r.end)
 var out:=PackedVector2Array()
 for v:Vector2 in [a,Vector2(b.x,a.y),b,Vector2(a.x,b.y)]:
  var p:Vector2=g.pt(v)
  out.append(p)
 return out

func corners(r:Rect2)->PackedVector2Array:
 return PackedVector2Array([r.position,Vector2(r.end.x,r.position.y),r.end,Vector2(r.position.x,r.end.y)])

func hits(g)->Dictionary:
 var found:Dictionary={}
 var area:Rect2=box(g).grow(1.0)
 var edge:PackedVector2Array=corners(area)
 var lots:Dictionary=g.w.lots
 for b:Dictionary in lots.values():
  if not g.standing(b):continue
  var r:Rect2i=b.rect
  var foot:PackedVector2Array=outline(g,r)
  var bounds:=Rect2(foot[0],Vector2.ZERO)
  for p:Vector2 in foot:bounds=bounds.expand(p)
  if not area.intersects(bounds):continue
  if Geometry2D.intersect_polygons(edge,foot).is_empty():continue
  var id:int=b.id
  found[id]=true
 return found

# 每帧清理已消失的建筑和过期的拆除确认。
func prune(g):
 if not armed.is_empty() and Time.get_ticks_msec()-armed_at>CONFIRM_MS:disarm()
 var lots:Dictionary=g.w.lots
 var only:int=g.selected
 if only!=0 and not lots.has(only):g.selected=0
 var ids:Dictionary=g.group
 if ids.is_empty():return
 var left:Dictionary={}
 for id:int in ids:
  if lots.has(id):left[id]=true
 if left.size()==ids.size():return
 var hold:Dictionary=armed
 var text:String=prompt
 assign(g,left)
 if left.size()>1:
  armed=hold
  prompt=text

# ---- 批量操作 ----
# 只处理当前选择；仅护甲受损也计入。
func repair(g):
 if not g.editable():return
 var w=g.w
 var order:Array=[]
 var ids:Dictionary=current(g)
 for id:int in ids:
  var b:Dictionary=w.lots[id]
  if not w.needs_repair(b):continue
  var full:int=w.TYPES[b.kind][6]
  var hp:int=b.hp
  var plating:float=g.armor_ratio(b)
  order.append([float(hp)/full,plating,id])
 if order.is_empty():
  g.notify("所选建筑均完好，无需维修")
  return
 # 资金有限时先救最残破的。
 order.sort_custom(func(a:Array,b:Array)->bool:return float(a[0])<float(b[0]) if float(a[0])!=float(b[0]) else float(a[1])<float(b[1]))
 var before:int=w.cash
 var done:int=0
 var reason:=""
 for entry:Array in order:
  var id:int=entry[2]
  var why:String=w.repair(id)
  if why=="":done+=1
  elif reason=="":reason=why
 var spent:int=before-int(w.cash)
 var text:String="维修完成 %d 座  ·  花费 %d"%[done,spent] if done>0 else "未能维修"
 if reason!="":text+="  ·  %d 座未修：%s"%[order.size()-done,reason]
 g.notify(text)

func set_work(g,on:bool):
 if not g.editable():return
 var w=g.w
 var able:int=0
 var sites:int=0
 var done:int=0
 var failed:int=0
 var reason:=""
 var ids:Dictionary=current(g)
 for id:int in ids:
  var b:Dictionary=w.lots[id]
  if not w.job_switchable(b.kind):continue
  if w.building(b):
   sites+=1
   continue
  able+=1
  var off:bool=b.get("disabled",false)
  if off!=on:continue
  var why:String=w.toggle_job(id)
  if why=="":done+=1
  else:
   failed+=1
   if reason=="":reason=why
 var verb:String="启用" if on else "停工"
 if able==0:
  g.notify("所选设施仍在施工，完工后再操作" if sites>0 else "所选建筑不能停工或启用")
  return
 if done==0 and failed==0:
  g.notify("所选岗位均已"+verb)
  return
 var text:String="已%s %d 座"%[verb,done]
 if sites>0:text+="  ·  %d 座施工中未变更"%sites
 if failed>0:text+="  ·  %d 座未成功：%s"%[failed,reason]
 g.notify(text)

func toggle(g):
 var w=g.w
 var ids:Dictionary=current(g)
 for id:int in ids:
  var b:Dictionary=w.lots[id]
  if w.job_switchable(b.kind) and not w.building(b) and not b.get("disabled",false):
   set_work(g,false)
   return
 set_work(g,true)

# 第一次调用只列出目标并等待确认，第二次才真正拆除。
func remove(g):
 if not g.editable():return
 var w=g.w
 var ids:Dictionary=current(g)
 var targets:Dictionary={}
 var refund:int=0
 var released:int=0
 var farms:int=0
 var back:Dictionary={}
 var skipped:int=0
 var reason:=""
 for id:int in ids:
  var why:String=g.removal_error(id)
  if why!="":
   skipped+=1
   if reason=="":reason=why
   continue
  var b:Dictionary=w.lots[id]
  targets[id]=true
  refund+=int(w.refund_for(b))
  w.add_materials(back,w.refund_materials(b))
  released+=int(g.home_food(b))
  farms+=int(g.farm_supply(b))
 if targets.is_empty():
  disarm()
  g.notify("所选建筑均不可拆除" if reason=="" else reason)
  return
 var time:int=Time.get_ticks_msec()
 if armed.is_empty():
  armed=targets
  armed_at=time
  back.erase("food")
  prompt="拆除 %d 座 · 返还 %s"%[targets.size(),w.refund_text(refund,back)]
  if released>0:prompt+="，释放占粮 %d"%released
  if farms>0:prompt+="，食物总量 −%d"%farms
  var claw:int=w.removal_food(targets)
  if claw>0:prompt+="，其余住宅预计多占粮 %d"%claw
  var spill:String=g.spill_note(targets)
  prompt+=spill
  if skipped>0:prompt+="，跳过 %d 座"%skipped
  return
 if time-armed_at<BOUNCE_MS:return
 var ids_to_remove:Array=[]
 for id:int in targets:
  if armed.has(id):ids_to_remove.append(id)
 g.demolish(ids_to_remove)
 disarm()
 prune(g)
 if not w.spilled.is_empty():g.notify("仓满 · %s 未入库"%w.stock_text(w.spilled))

# ---- 绘制 ----
func market_area(g,zone:Rect2i):
 g.diamond(zone,Color(0,0,0,0),MARKET_GLOW,6.0)
 g.diamond(zone,MARKET_FILL,MARKET_LINE,1.6)

# 地面层：更新框选预览，并绘制市场覆盖范围。
func ground(g,placing:bool):
 preview={}
 if active:preview=merged(g,hits(g),Input.is_key_pressed(KEY_SHIFT))
 covered={}
 var w=g.w
 var lots:Dictionary=w.lots
 var homes:Dictionary=w.HOMES
 var tool:String=g.tool
 var only:int=g.selected
 var zone:=Rect2i()
 var n:int=w.N
 var land:Rect2i=Rect2i(0,0,n,n)
 if placing and tool=="market":
  var at:Vector2i=g.hover
  var turn:int=g.turn
  var size:Vector2i=w.shape(tool,turn)
  zone=w.market_zone(Rect2i(at,size))
 elif lots.has(only) and lots[only].kind=="market" and lots[only].staffed and not w.building(lots[only]):
  var r:Rect2i=lots[only].rect
  zone=w.market_zone(r)
 zone=zone.intersection(land)
 if zone.has_area():
  market_area(g,zone)
  for b:Dictionary in lots.values():
   var r:Rect2i=b.rect
   if homes.has(b.kind) and zone.intersects(r):
    var id:int=b.id
    covered[id]=true
 elif placing and homes.has(tool):
  # 摆放住宅时提示哪里能享受市场住宅食物8折。
  for b:Dictionary in lots.values():
   if b.kind!="market" or not b.staffed or w.building(b):continue
   var r:Rect2i=b.rect
   var reach:Rect2i=w.market_zone(r)
   reach=reach.intersection(land)
   market_area(g,reach)

func mark_color(g,b:Dictionary)->Color:
 if armed.has(b.id):return DANGER
 var c:Color=g.lot_color(b)
 return c

# 地基层：位于建筑精灵之下。
func marks(g):
 var lots:Dictionary=g.w.lots
 for id:int in covered:
  if lots.has(id):g.diamond(lots[id].rect,HOME_FILL,HOME_LINE,1.8)
 var ids:Dictionary=shown(g)
 for id:int in ids:
  if not lots.has(id):continue
  var b:Dictionary=lots[id]
  var c:Color=mark_color(g,b)
  g.diamond(b.rect,Color(c,.26),c,1.5)

func brackets(g,points:PackedVector2Array,reach:float,color:Color,width:float):
 var lines:=PackedVector2Array()
 var n:int=points.size()
 for j:int in n:
  var p:Vector2=points[j]
  for k:int in [(j+1)%n,(j+n-1)%n]:
   var q:Vector2=points[k]
   lines.append(p)
   lines.append(p.move_toward(q,minf(reach,p.distance_to(q)*.4)))
 g.draw_multiline(lines,color,width)

# 精灵之上补画角标，密集建筑群里也能看清选中了谁。
func overlay(g):
 var lots:Dictionary=g.w.lots
 var zoom:float=g.zoom
 var size:Vector2=g.screen()
 var view:Rect2=Rect2(Vector2.ZERO,size).grow(zoom*3.0)
 for id:int in covered:
  if not lots.has(id):continue
  var r:Rect2i=lots[id].rect
  var points:PackedVector2Array=outline(g,r)
  if view.has_point(points[0]):brackets(g,points,zoom*.26,HOME_LINE,1.6)
 var ids:Dictionary=shown(g)
 for id:int in ids:
  if not lots.has(id):continue
  var b:Dictionary=lots[id]
  var r:Rect2i=b.rect
  var points:PackedVector2Array=outline(g,r)
  if view.has_point(points[0]):brackets(g,points,zoom*.26,mark_color(g,b),2.0)
 up.overlay(g)

# 最上层：鼠标选框与数量角标。
func frame(g):
 if not active:return
 var area:Rect2=box(g)
 area=Rect2(area.position.round(),area.size.round())
 g.draw_rect(area,Color(MINT,.09))
 g.draw_rect(area.grow(1.0),Color("0a121480"),false,1.0)
 g.draw_rect(area,Color(MINT,.55),false,1.0)
 brackets(g,corners(area),14.0,MINT,2.5)
 var font:Font=ThemeDB.fallback_font
 var label:String=str(preview.size())
 var wide:float=font.get_string_size(label,HORIZONTAL_ALIGNMENT_LEFT,-1,13).x+14.0
 var view:Vector2=g.screen()
 var badge:=Vector2(wide,20)
 var at:Vector2=(cursor+Vector2(14,12)).clamp(Vector2(4,4),view-badge-Vector2(4,4)).round()
 g.draw_rect(Rect2(at,badge),Color("0a1214e0"))
 g.draw_rect(Rect2(at,badge),Color(MINT,.6),false,1.0)
 g.draw_string(font,at+Vector2(7,15),label,HORIZONTAL_ALIGNMENT_LEFT,-1,13,MINT)
