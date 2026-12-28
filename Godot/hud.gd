extends Node2D
const Campaign=preload("res://campaign.gd")
var status:=""
var g
var minimap:=preload("res://minimap.gd").new()
var font:=SystemFont.new()
var serif:=SystemFont.new()
var buttons:Dictionary={}
var panels:Array[Rect2]=[]
const INK=Color("efe4c9")
const GOLD=Color("ecbb79")
const DIM=Color("a6b7ae")
const GREEN=Color("9edabe")
const RUST=Color("ff9a76")
const STEEL=Color("86aed0")
const GOODS=["wood","stone","iron","coal"]
const NAMES={"food":"食物","wood":"木材","stone":"石料","iron":"钢铁","coal":"煤炭"}
const TABS=[
 ["防御",["wall","gate","stone_wall","stone_gate","tower","catapult","machine","tesla"]],
 ["民生",["house","stone_house","hive","market"]],
 ["生产",["farm","lumber","stone","warehouse"]],
 ["工业",["iron","coal","generator","plant","relay","lab","engineering"]]]
var hover_card:=""
var hover_started:=0
const HOVER_MS:=320
var tab:=0
var last_tool:=""
# 两个角落的正方形共用边长。选中建筑时才显示中央详情。
var build_box:=Rect2()
var selection_box:=Rect2()
# Esc 菜单只接管输入，不改变玩家原先的暂停状态。
var menu:=false:
 set(value):
  if menu==value:return
  menu=value
  # 同一帧内开关时，上一层按钮与空白区域均不可点穿。
  buttons.clear()
  panels.clear()
  panels.append(get_viewport_rect())
  queue_redraw()
var ore:=""
# 顶栏下沿与存读档槽位。
var crest:=44.0
var dock:=Rect2()
# 下波常驻提示的占位，隐藏时为空。
var notice:=Rect2()
const STUDY_HEAD=74.0
const STUDY_STEP=54.0
const STUDY_FOOT=9.0
# 研究面板页码，仅在高度不足时使用；切换中心后归零。
var study_page:=0
var study_kind:=""
func setup(game):
 g=weakref(game)
 minimap.setup(self)
 font.font_names=PackedStringArray(["PingFang SC","Microsoft YaHei","Noto Sans CJK SC"])
 font.font_weight=500
 serif.font_names=PackedStringArray(["Georgia","Songti SC"])
func hit(p:Vector2)->String:
 for id in buttons:
  if buttons[id].has_point(p):return id
 for r in panels:
  if r.has_point(p):return "panel"
 return ""
var c
func panel(r:Rect2,accent:Color=Color("8c7350"),bg:Color=Color("101a1cf5"),cut:float=7):
 panels.append(r)
 var a:=r.position
 var b:=r.end
 var poly:=PackedVector2Array([a+Vector2(cut,0),Vector2(b.x-cut,a.y),Vector2(b.x,a.y+cut),b-Vector2(0,cut),b-Vector2(cut,0),Vector2(a.x+cut,b.y),Vector2(a.x,b.y-cut),a+Vector2(0,cut)])
 var shade:=poly.duplicate()
 for i in 8:shade[i]+=Vector2(0,4)
 draw_colored_polygon(shade,Color("03080a76"))
 draw_colored_polygon(poly,bg)
 poly.append(poly[0])
 draw_polyline(poly,accent,1.45,true)
 draw_line(a+Vector2(cut,3),Vector2(b.x-cut,a.y+3),Color("dec29737"),1)
 if r.size.y>55 and r.size.x>220:
  for x in [a.x+7,b.x-7]:
   for y in [a.y+8,b.y-8]:
    draw_circle(Vector2(x,y),2.4,Color("080e0f"))
    draw_circle(Vector2(x,y-1),1.5,Color("a38557"))

func text(p:Vector2,s:String,size:int=16,col:Color=INK,central:bool=true,display:bool=false):
 var face:Font=serif if display else font
 var x:=face.get_string_size(s,HORIZONTAL_ALIGNMENT_LEFT,-1,size).x*.5 if central else 0.0
 var point:=(p+Vector2(-x,size*.35)).round()
 draw_string(face,point+Vector2(0,1),s,HORIZONTAL_ALIGNMENT_LEFT,-1,size,Color("050606"))
 draw_string(face,point,s,HORIZONTAL_ALIGNMENT_LEFT,-1,size,col)

func button(id:String,r:Rect2,s:String,lit:bool=false,main:bool=false,off:bool=false):
 buttons[id]=r
 var hot:=r.has_point(c.pointer())
 panel(r,GOLD if hot or lit or main else Color("685d4b"),Color("be8448") if main and hot else Color("996339") if main else Color("31473f") if lit or hot else Color("182427f8"),4)
 fitted(r.get_center(),s,17 if main else 15,r.size.x-10,Color("857f70") if off else Color("fff3d3") if lit or hot or main else INK)

# 说明按分隔点折行，避免横贯屏幕的长条。
func wrapped(message:String,size:int,limit:float)->PackedStringArray:
 var lines:=PackedStringArray()
 var line:=""
 for part:String in message.split("  ·  ",false):
  var bit:String=part.strip_edges()
  if bit=="":continue
  var next:String=bit if line=="" else line+"  ·  "+bit
  if line!="" and measure(next,size)>limit:
   lines.append(line)
   next=bit
  line=next
 if line!="":lines.append(line)
 return lines

# 鼠标提示避开两角和操作卡，中央空地一直可用到屏幕下沿。
func clear_corners(r:Rect2)->Rect2:
 if r.intersects(minimap.box):r.position.x=minimap.box.end.x+10.0
 if r.intersects(build_box):r.position.x=build_box.position.x-r.size.x-10.0
 if selection_box.has_area() and r.intersects(selection_box):r.position.y=selection_box.position.y-r.size.y-10.0
 return r

# A transient, non-interactive readout. Never reserves a rectangle for input.
func readout(message:String,mouse:Vector2,viewport:Vector2,hover_tool:bool):
 var size:=13
 var lines:=wrapped(message,size,420.0)
 if lines.is_empty():return
 var width:=0.0
 for line:String in lines:width=maxf(width,measure(line,size))
 width+=22.0
 var high:=lines.size()*18.0+9.0
 var edge:=viewport.y-8.0
 var pos:=mouse+Vector2(24,20)
 if c.debug or c.tip_time>0 or not Rect2(Vector2.ZERO,viewport).has_point(mouse):
  pos=Vector2((viewport.x-width)*.5,crest+8.0)
 elif mouse.y<crest:pos=Vector2(mouse.x-width*.5,crest+8.0)
 elif hover_tool or mouse.y+high+24.0>=edge:pos=Vector2(mouse.x-width*.5,mouse.y-high-16.0)
 elif c.tool!="":
  var r:=Rect2i(c.hover,c.W.shape(c.tool,c.turn))
  var corner:Vector2=c.pt(Vector2(r.end))
  pos=Vector2(mouse.x+28,corner.y+13)
  var base:Vector2=c.pt(c.mid(c.w.lots[1].rect))
  var span:float=c.sizes.hall[0]*c.zoom
  var hall:=Rect2(base-Vector2(span*.5,span*.89),Vector2(span,span*1.27))
  if pos.x+width>viewport.x-12 or (pos.x>width+64 and Rect2(pos,Vector2(width,high)).intersects(hall)):
   pos.x=mouse.x-width-28
 pos.x=clampf(pos.x,10,viewport.x-width-10)
 pos.y=clampf(pos.y,crest+6.0,edge-high-4.0)
 if Rect2(pos,Vector2(width,high)).intersects(notice):pos.y=notice.end.y+6.0
 var bg:=clear_corners(Rect2(pos.round(),Vector2(width,high)))
 draw_rect(bg,Color("081113e6"))
 draw_rect(Rect2(bg.position,Vector2(2,high)),GOLD)
 for i in lines.size():text(bg.position+Vector2(11,13.5+i*18.0),lines[i],size,INK,false)

# Small brass-era resource glyphs, usable from any canvas. About 16 px at k=1.
func icon(on:CanvasItem,kind:String,p:Vector2,k:float=1.0):
 var dark:=Color("090c0c")
 match kind:
  "worker":
   on.draw_line(p+Vector2(-6,7)*k,p+Vector2(6,7)*k,Color("8b5c39"),5.0*k,true)
   on.draw_circle(p+Vector2(0,1)*k,4.2*k,Color("d6a56c"))
   on.draw_circle(p+Vector2(0,-2.5)*k,4.4*k,Color("d9a441"))
   on.draw_line(p+Vector2(-7,-1)*k,p+Vector2(7,-1)*k,Color("8a5b25"),2.0*k,true)
  "hall":
   for i in 8:
    var d:=Vector2.from_angle(TAU*i/8.0)
    on.draw_line(p+d*5.0*k,p+d*8.0*k,Color("b98436"),2.6*k,true)
   on.draw_circle(p,6.4*k,Color("8a5b25"))
   on.draw_circle(p,5.2*k,Color("f0bd58"))
   on.draw_arc(p,3.5*k,0,TAU,20,Color("8a5b25"),1.0*k,true)
   on.draw_line(p+Vector2(0,-2)*k,p+Vector2(0,2)*k,Color("70451c"),1.4*k,true)
  "farm","food":
   on.draw_line(p+Vector2(-3,8)*k,p+Vector2(2,-6)*k,Color("a88442"),1.4*k,true)
   for i in 3:
    var q:=p+Vector2(-1.4+i*1.3,3.0-i*3.7)*k
    on.draw_line(q,q+Vector2(-4,-3.6)*k,Color("d9b45c"),2.4*k,true)
    on.draw_line(q,q+Vector2(5,-1.6)*k,Color("f0d083"),2.4*k,true)
   on.draw_line(p+Vector2(2,-5)*k,p+Vector2(3.2,-8.5)*k,Color("f0d083"),2.2*k,true)
  "lumber","wood":
   for q:Vector2 in [Vector2(-2,3.5),Vector2(-2,-3)]:
    var a:=p+q*k
    var b:=a+Vector2(7,-2.5)*k
    on.draw_line(a,b,dark,7.0*k,true)
    on.draw_line(a,b,Color("8b5c39"),5.4*k,true)
    on.draw_circle(a,3.3*k,Color("d6a56c"))
    on.draw_arc(a,1.6*k,0,TAU,14,Color("7c4f2e"),.9*k,true)
  "stone":
   var rim:=PackedVector2Array([p+Vector2(-8,3)*k,p+Vector2(-5,-4)*k,p+Vector2(1,-7)*k,p+Vector2(7,-2)*k,p+Vector2(8,4)*k,p+Vector2(2,7)*k,p+Vector2(-5,6)*k])
   on.draw_colored_polygon(rim,Color("76858a"))
   on.draw_colored_polygon(PackedVector2Array([rim[1],rim[2],rim[3],p]),Color("b9c5c3"))
   on.draw_colored_polygon(PackedVector2Array([p,rim[3],rim[4],rim[5]]),Color("56646a"))
   rim.append(rim[0])
   on.draw_polyline(rim,dark,1.0*k,true)
  "iron":
   on.draw_colored_polygon(scaled(p,k,[Vector2(-8,6),Vector2(-5,-1),Vector2(5,-1),Vector2(8,6)]),Color("8799a0"))
   on.draw_colored_polygon(scaled(p,k,[Vector2(-5,-1),Vector2(-3,-5),Vector2(3,-5),Vector2(5,-1)]),Color("c6d2d3"))
  "coal":
   on.draw_colored_polygon(scaled(p,k,[Vector2(-8,4),Vector2(-5,-4),Vector2(1,-7),Vector2(7,-2),Vector2(7,5),Vector2(-2,7)]),Color("4a5359"))
   on.draw_colored_polygon(scaled(p,k,[Vector2(-5,-4),Vector2(1,-7),Vector2(2,-1)]),Color("8b989d"))
   on.draw_colored_polygon(scaled(p,k,[Vector2(2,-1),Vector2(7,-2),Vector2(7,5)]),Color("2a3135"))
  "power":
   on.draw_colored_polygon(scaled(p,k,[Vector2(2,-8),Vector2(-5,1),Vector2(-.5,1),Vector2(-2,8),Vector2(5,-2),Vector2(.8,-2)]),Color("f3cf62"))
  "research":
   on.draw_colored_polygon(scaled(p,k,[Vector2(-2,-7),Vector2(2,-7),Vector2(2,-2),Vector2(7,7),Vector2(-7,7),Vector2(-2,-2)]),Color("b9d3cd"))
   on.draw_colored_polygon(scaled(p,k,[Vector2(-3.4,1),Vector2(3.4,1),Vector2(6,6),Vector2(-6,6)]),Color("4fa58e"))
   on.draw_line(p+Vector2(-3.5,-7)*k,p+Vector2(3.5,-7)*k,Color("b98436"),2.0*k,true)

func scaled(p:Vector2,k:float,points:Array)->PackedVector2Array:
 var out:=PackedVector2Array()
 for q:Vector2 in points:out.append(p+q*k)
 return out

func measure(s:String,size:int,display:bool=false)->float:
 var face:Font=serif if display else font
 return face.get_string_size(s,HORIZONTAL_ALIGNMENT_LEFT,-1,size).x

# 先缩字号，仍放不下则以省略号截断。
func fitted(p:Vector2,s:String,size:int,width:float,col:Color=INK,central:bool=true):
 while size>11 and measure(s,size)>width:size-=1
 if measure(s,size)>width:
  while s.length()>1 and measure(s+"…",size)>width:s=s.left(-1)
  s+="…"
 text(p,s,size,col,central)

func right(p:Vector2,s:String,size:int,width:float,col:Color=INK,display:bool=true):
 while size>10 and measure(s,size,display)>width:size-=1
 text(p-Vector2(measure(s,size,display),0),s,size,col,false,display)

func num(n:int)->String:
 return "%.1f万"%(n/10000.0) if absi(n)>=100000 else str(n)

func rule(p:Vector2,height:float):
 draw_line(p,p+Vector2(0,height),Color("756144"),1)

# 选项卡只属于界面，在此处理并吞掉点击，不会传到地图。
func _input(event:InputEvent):
 var game:Variant=g.get_ref() if g!=null else null
 if game==null or game.expedition.visible or menu:return
 if minimap.input(self,game,event):
  get_viewport().set_input_as_handled()
  return
 var click:=event as InputEventMouseButton
 if click==null or not click.pressed or click.button_index!=MOUSE_BUTTON_LEFT:return
 var id:String=hit(click.position)
 if id=="study_page":
  study_page+=1
  get_viewport().set_input_as_handled()
  queue_redraw()
  return
 if id.begins_with("tab:"):
  tab=id.trim_prefix("tab:").to_int()
  get_viewport().set_input_as_handled()
  queue_redraw()

# 顶部：左侧留给天气，中间资源，右侧日历与操作；返回资源说明。
func masthead(sz:Vector2,w,plan:bool)->String:
 var wide:float=230.0 if plan else 122.0
 var at:float=sz.x-16.0-wide
 panel(Rect2(at,8,wide,36),Color("8c7350"),Color("101a1cf2"),6)
 button("speed",Rect2(at+8,12,44,28),str(c.speed)+"×")
 button("pause",Rect2(at+58,12,56,28),"继续" if c.paused else "暂停",c.paused)
 # 存读档槽位，由 chronicle 在布防阶段填入。
 dock=Rect2(at+120,12,102,28)
 # 宽屏时日历与操作组同排；资源折行时收到操作组下方，不占资源宽度。
 var single:bool=sz.x>=1470.0
 var room:float=sz.x-(498.0 if single else 366.0)
 var split:Array=[8]
 var widest:float=1036.0
 if not single:
  split=[4,4] if room>=514.0 else [3,3,2]
  widest=550.0 if room>=514.0 else 396.0
 var full:float=minf(room,widest*1.08)
 crest=16.0+split.size()*28.0
 almanac(Rect2(at-132.0,8,122,36) if single else Rect2(sz.x-138.0,48,122,24),w)
 notice=Rect2()
 if plan or w.skirmish or (c.phase=="fight" and w.next_alert()):
  forecast(Rect2(sz.x-378,48,362,26) if single else Rect2(sz.x-246,76,230,42),w,not plan and not w.skirmish)
 var left:float=clampf((sz.x-full)*.5,110.0,110.0+room-full)
 return stores(Rect2(left,8,full,crest-8.0),split,w)

# 全局日历：铜质小表盘与当前日期，仅展示。
func almanac(r:Rect2,w):
 panel(r,Color("8c7350"),Color("101a1cf2"),6)
 var stamp:String=w.day_label()
 var o:Vector2=Vector2(r.position.x+18.0,r.get_center().y)
 var hour:int=stamp.get_slice(" ",1).to_int()
 draw_circle(o,8,Color("17211f"))
 draw_arc(o,8,0,TAU,28,Color("d9a957"),1.4,true)
 draw_line(o,o+Vector2(0,-6),Color("a38557"),1.0,true)
 draw_line(o,o+Vector2.from_angle(TAU*hour/12.0-PI*.5)*4.6,INK,1.6,true)
 fitted(Vector2(r.position.x+33.0,o.y),stamp,14,r.size.x-41.0,INK,false)

# 时钟下方的下波提示：宽屏一行，窄屏两行；方向仅在警报后出现。
func forecast(r:Rect2,w,reincoming:bool):
 notice=r
 var alert:bool=reincoming or w.warned()
 panel(r,RUST if alert else Color("8c7350"),Color("101a1cf2"),6)
 var index:int=w.round_id+int(reincoming)
 var head:="坚守至第%d天结束"%Campaign.DAYS
 var force:="末波已击退"
 if index<Campaign.ROUNDS:
  var due:float=w.calendar[index] if reincoming else w.raid_at
  head="%s · %s"%["来袭" if alert else "下波",Campaign.label(due)]
  force="%d 只"%Campaign.count(index)
  if alert:force+=" · "+Campaign.approach(w.scenario_seed,index)
 var flat:bool=r.size.y<30.0
 fitted(r.position+Vector2(12,13),head,15,152.0 if flat else 206.0,RUST if alert else GOLD,false)
 if flat:right(Vector2(r.end.x-12.0,r.position.y+13.0),force,14,178,INK,false)
 else:fitted(r.position+Vector2(12,30),force,13,206,INK,false)

# 资源栏：split 为每行格数，返回指针所在格的说明。
func stores(box:Rect2,split:Array,w)->String:
 panel(box,Color("8c7350"),Color("101a1cf2"),6)
 var m:Vector2=c.pointer()
 var idle:int=w.available
 var people:int=w.workers
 var lack:int=w.shortage
 var cap:int=w.power_cap
 var booked:int=c.power_booked()
 var spare:int=cap-booked
 var rate:float=w.stone_rate()
 var crew_note:String="可用 / 总人口"
 if lack>0:crew_note="缺 %d 人，部分设施停产"%lack
 var grain:int=w.food
 var grain_cap:int=w.food_cap
 var grain_note:String="可用 / 总量"
 if grain<0:grain_note="缺粮 %d，无法新建住宅"%absi(grain)
 var power_note:String="可用 / 总供电  ·  占用 %d"%booked
 if spare<0:power_note="缺电 %d，部分设施停运"%absi(spare)
 var cells:Array=[
  ["hall","金钱",num(w.cash),112,GOLD,str(w.tax_note())],
  ["food","食物","%s / %s"%[num(grain),num(grain_cap)],146,RUST if grain<0 else INK,grain_note],
  ["wood","木材",num(w.wood),104,INK,""],
  ["stone","石料",num(w.stone),188,INK,"平均每 %d 秒净石料 %+.1f"%[int(w.UPKEEP_SECONDS),rate]],
  ["iron","钢铁",num(w.iron),104,INK,""],
  ["coal","煤炭",num(w.coal),104,INK,""],
  ["worker","工人",("缺 %d / %d"%[lack,people]) if lack>0 else "%d / %d"%[idle,people],146,RUST if lack>0 or idle<=0 else INK,crew_note],
  ["power","电力","%d / %d"%[spare,cap],132,RUST if spare<0 else INK,power_note]]
 var note:=""
 var index:=0
 for line in split.size():
  var count:int=split[line]
  var total:=0.0
  for j in count:total+=float(cells[index+j][3])
  var fit:float=(box.size.x-12.0)/total
  var row:float=box.position.y+18.0+line*28.0
  var left:float=box.position.x+6.0
  if line>0:draw_line(Vector2(box.position.x+12,row-14),Vector2(box.end.x-12,row-14),Color("75614455"),1)
  for j in count:
   var cell:Array=cells[index]
   index+=1
   var kind:String=cell[0]
   var width:float=float(cell[3])*fit
   var col:Color=cell[4]
   var tip:String=cell[5]
   var area:=Rect2(left+2,row-12,width-4,24)
   var store_key:String="cash" if kind=="hall" else kind
   if (kind=="worker" and lack>0) or (kind=="power" and spare<0) or (kind=="food" and grain<0):draw_rect(area,Color("8a2f21b0"))
   if w.STOCK_BASE.has(store_key):
    var held:int=w.get(store_key)
    var cap_now:int=w.stock_cap(store_key)
    var full:bool=held>=cap_now
    if full:col=RUST
    var more:String="" if tip=="" else "  ·  "+tip
    tip="%s %d / %d%s%s"%[cell[1],held,cap_now,"  ·  已满" if full else "",more]
    var fill:float=clampf(held/maxf(1.0,float(cap_now)),0.0,1.0)
    draw_rect(Rect2(left+8,row+11,width-16,2),Color("0a1214"))
    draw_rect(Rect2(left+8,row+11,(width-16)*fill,2),RUST if full else DIM)
   if j>0:rule(Vector2(left,row-8),16)
   icon(self,kind,Vector2(left+15,row),.8)
   text(Vector2(left+27,row),cell[1],12,DIM,false)
   var tail:float=72.0 if kind=="stone" else 0.0
   right(Vector2(left+width-8-tail,row),cell[2],15,width-66-tail,col)
   if tail>0:right(Vector2(left+width-8,row),"均%s"%w.stone_pace(),11,68,GREEN if rate>=0 else RUST,false)
   if area.has_point(m):note=tip
   left+=width
 return note

func tile(id:String,r:Rect2,on:bool,locked:bool=false)->bool:
 var hot:=r.has_point(c.pointer())
 buttons[id]=r
 var fill:=Color.BLACK if locked else (Color("35453e") if on else Color("2a3834") if hot else Color("142124"))
 panel(r,GOLD if hot or on else Color("514b38"),fill,4)
 return hot

func padlock(p:Vector2,col:Color):
 draw_arc(p+Vector2(0,-1.5),3.0,PI,TAU,12,col,1.6,true)
 draw_rect(Rect2(p+Vector2(-4.5,-1.5),Vector2(9,6.5)),col)

func layout_corners(sz:Vector2):
 var gap:float=roundf(sz.y*.011)
 var side:float=roundf(minf(sz.y*.347,sz.x*.225))
 var low:float=floorf(sz.y-gap-side)
 build_box=Rect2(floorf(sz.x-gap-side),low,side,side)
 minimap.draw(self,c,Rect2(gap,low,side,side))
 selection_box=Rect2()

# 分类标签下最多三行。只有四种建筑的分类使用两列，留出整行拆除键。
func catalogue(w)->String:
 var over:=""
 if c.tool!=last_tool:
  last_tool=c.tool
  for i in TABS.size():
   if last_tool in TABS[i][1]:tab=i
 panel(build_box)
 var inner:=build_box.grow(-12)
 var gap:=5.0
 var stride:float=(inner.size.x+gap)/TABS.size()
 for i in TABS.size():
  button("tab:%d"%i,Rect2(inner.position+Vector2(stride*i,0),Vector2(stride-gap,30)),TABS[i][0],i==tab)
 var kinds:Array=TABS[tab][1]
 var cols:=2 if kinds.size()==4 else 3
 var grid:=Rect2(inner.position+Vector2(0,38),inner.size-Vector2(0,38))
 var rows:=2 if cols==2 else 3
 var step:=Vector2((grid.size.x+gap)/cols,(grid.size.y+gap-(43.0 if cols==2 else 0.0))/rows)
 for j in kinds.size():
  var id:String=kinds[j]
  var r:=Rect2(grid.position+Vector2(j%cols,j/cols)*step,step-Vector2.ONE*gap)
  if building_tile(id,r,w):over=id
 var origin:=grid.position+Vector2(kinds.size()%cols,rows-1)*step
 if cols==2:origin=Vector2(grid.position.x,grid.end.y-38.0)
 if demolition_tile(Rect2(origin,grid.end-origin),w):over="remove"
 return over

# 按键仍然可用。未解锁的卡片保持黑底，悬停只提亮边框，详情说明解锁条件。
func building_tile(id:String,r:Rect2,w)->bool:
 var on:bool=c.tool==id
 var locked:bool=not w.is_unlocked(id)
 var busy:bool=locked and w.researching(id)
 var hot:=tile(id,r,on,locked)
 var spec:Array=c.T[id]
 var price:int=spec[5]
 var key:String=w.Structures.key(id,c.turn if on else 0)
 var tex:Texture2D=c.fx.sling.icon if id=="catapult" else c.fx.previews.get(key,c.art.get(key))
 var middle:=r.get_center().x
 if tex:
  var k:=minf((r.size.x-24.0)/tex.get_width(),(r.size.y-31.0)/tex.get_height())
  var dims:=tex.get_size()*k
  var at:=Vector2(middle,r.get_center().y-6.0)
  var tint:=Color(.43,.44,.45) if locked else Color(1.23,1.22,1.19)
  draw_texture_rect(tex,Rect2((at-dims*.5).round(),dims),false,tint)
 if locked:
  padlock(Vector2(r.end.x-15,r.position.y+15),GOLD if busy else Color("ac997a"))
  if busy:
   var progress:int=w.progress_for(w.research_lab(id))
   draw_rect(Rect2(r.position.x+5,r.end.y-4,(r.size.x-10)*progress*.01,2),GOLD)
 else:
  right(Vector2(r.end.x-8,r.position.y+14),num(price),13,32,GOLD if w.cash>=price else RUST)
 fitted(Vector2(middle,r.end.y-14),spec[0],14,r.size.x-12,GOLD if busy else Color("959792") if locked else INK)
 return hot

func demolition_tile(r:Rect2,w)->bool:
 var hot:=tile("remove",r,false)
 var group:bool=not c.group.is_empty()
 var valid:bool=c.selected!=1 and w.lots.has(c.selected)
 var title:="确认拆除" if c.picker.question()!="" else ("批量拆除" if group else "拆除")
 var back:="回收 50%"
 if valid and not group:
  var lot:Dictionary=w.lots[c.selected]
  var extra:Dictionary=w.refund_materials(lot).duplicate()
  extra.erase("food")
  back="返 %d 金%s"%[int(w.refund_for(lot)),"" if extra.is_empty() else "+料"]
 var wide:=r.size.x>150.0
 var o:=r.get_center()+Vector2(-56,0) if wide else r.get_center()+Vector2(0,-14)
 draw_line(o+Vector2(-10,12),o+Vector2(10,-11),Color("bc8c58"),5,true)
 draw_line(o+Vector2(1,-14),o+Vector2(16,-2),Color("b5bdb1"),9,true)
 if wide:
  text(r.get_center()+Vector2(-8,0),title,14,INK)
  fitted(r.get_center()+Vector2(53,0),back,12,66,DIM)
 else:
  text(Vector2(o.x,r.end.y-30),title,14,INK)
  fitted(Vector2(o.x,r.end.y-13),back,12,r.size.x-16,DIM)
 return hot

# 鼠标短暂停留再展示造价。卡片不接收点击，避开选中建筑的操作面板。
func guide(id:String,w):
 var locked:bool=not w.is_unlocked(id)
 var bill:Dictionary=w.MATERIALS.get(id,{})
 var items:Dictionary={"hall":int(c.T[id][5])}
 items.merge(bill)
 items.worker=int(w.JOBS.get(id,0))
 if w.POWER_NEED.has(id):items.power=int(w.POWER_NEED[id])
 var width:=maxf(206,items.size()*44+24)
 var sz:=Vector2(width,58 if locked else 36)
 var r:=Rect2(Vector2(build_box.position.x-width-9,buttons[id].get_center().y-sz.y*.5).round(),sz)
 if selection_box.has_area() and r.intersects(selection_box.grow(6)):
  r.position.y=selection_box.position.y-sz.y-8
 panel(r,GOLD,Color("0d1719f5"))
 panels.pop_back()
 var a:=r.position+Vector2(12,18)
 var step:float=(width-24)/items.size()
 for key:String in items:
  var amount:int=items[key]
  var have:int
  match key:
   "worker":have=w.available
   "power":have=c.power_spare()
   "hall":have=w.cash
   _:have=w.get(key)
  icon(self,key,a+Vector2(6,0),.78)
  text(a+Vector2(16,0),num(amount),13,INK if have>=amount else RUST,false,true)
  a.x+=step
 if locked:fitted(r.position+Vector2(width*.5,40),c.unlock_hint(id),13,width-20,GOLD)

# 选中详情独立于建造栏。单选和框选共用右下角拆除键。
func inspect(sz:Vector2,w)->String:
 var group:Dictionary=c.group
 var many:=not group.is_empty()
 if not many and not w.lots.has(c.selected):return ""
 var width:=368.0 if many else 278.0
 selection_box=Rect2(floorf((sz.x-width)*.5),build_box.end.y - 124,width,124)
 panel(selection_box)
 var left:=selection_box.position.x+16
 var top:=selection_box.position.y+10
 var m:Vector2=c.pointer()
 var note:=""
 if many:
  var total:=0
  for id in group:
   if w.lots.has(id) and w.needs_repair(w.lots[id]):total+=int(w.repair_cost(w.lots[id]))
  text(Vector2(left,top+13),"已选 %d 座建筑"%group.size(),17,GOLD,false)
  button("repair",Rect2(left,top+30,336,35),("批量维修  %d"%total) if total>0 else "无需维修",false,false,total==0)
  var offer:Dictionary=c.picker.up.offer(c)
  if offer.is_empty():
   button("stop_group",Rect2(left,top+69,165,35),"全部停工")
   button("start_group",Rect2(left+171,top+69,165,35),"全部启用")
  else:note=upgrade_button(offer,Rect2(left,top+69,336,35))
  return note
 var b:Dictionary=w.lots[c.selected]
 var kind:String=b.kind
 var title:String=c.picker.up.title(w,b)
 var full:int=c.T[kind][6]
 var hp:int=b.hp
 var jobs:int=w.JOBS.get(kind,0)
 var why:String=w.status(b)
 var detail:String=c.lot_detail(b)
 var brief:String=brief_of(kind,detail,w)
 if kind in w.LABS:brief="需电 %d"%int(w.POWER_NEED[kind])
 if kind=="hall":brief=w.tax_note()
 if kind=="warehouse":brief="全城上限 %s"%w.bonus_text()
 if kind=="market":brief="节粮 %d · 范围 %d 格"%[int(w.market_saved.get(c.selected,0)),int(w.MARKET_RADIUS)]
 if w.HOMES.has(kind):
  brief=""
  var home_paid:int=int(w.food_held(b))
  if home_paid>0:
   var home_saved:int=int(w.home_capacity(b))-home_paid
   brief="占粮 %d"%home_paid
   if home_saved>0:brief+="（市场省 %d）"%home_saved
 fitted(Vector2(left,top+11),title,16,120,GOLD,false)
 right(Vector2(left+246,top+11),c.lot_state(b),13,118,c.lot_color(b),false)
 var hurt:bool=w.needs_repair(b)
 var plating:int=w.armor_max(kind)
 if plating>0:
  # 护甲与耐久各占一行：左侧数值，右侧同宽细条。
  var gauges:Array=[["护甲",int(w.armor_of(b)),plating,STEEL],["耐久",hp,full,GREEN]]
  for i in 2:
   var gauge:Array=gauges[i]
   var tint:Color=gauge[3]
   var line_y:float=top+28.0+i*16.0
   fitted(Vector2(left,line_y),"%s %d / %d"%[gauge[0],gauge[1],gauge[2]],13,102,DIM,false)
   c.bar(Vector2(left+150,line_y-2),88,clampf(float(gauge[1])/maxf(1.0,float(gauge[2])),0.0,1.0),tint,4,self)
 else:
  c.bar(Vector2(left+123,top+28),246,clampf(hp/maxf(1.0,full),0.0,1.0),GREEN,3,self)
  text(Vector2(left,top+44),"耐久 %d / %d"%[hp,full],13,DIM,false)
 right(Vector2(left+246,top+44),"占工 %d"%jobs,13,100,DIM,false)
 var site:bool=w.building(b)
 if site:
  var ratio:float=clampf(w.build_ratio(b),0.0,1.0)
  fitted(Vector2(left,top+62),c.picker.up.site_note(w,b),13,246,GOLD,false)
  var lane_x:float=left+126.0 if hurt else left
  var lane_w:float=120.0 if hurt else 246.0
  c.bar(Vector2(lane_x+lane_w*.5,top+88),lane_w-2.0,ratio,GOLD,5,self)
 else:fitted(Vector2(left,top+62),why if why!="" else brief,13,246,RUST if why!="" else INK,false)
 if hurt:
  var price:int=w.repair_cost(b)
  var fix:=Rect2(left,top+74,120,30)
  button("repair",fix,"维修  %d"%price,false,false,w.cash<price)
 if not site:
  var offer:Dictionary=c.picker.up.offer(c)
  if not offer.is_empty():
   var narrow:bool=hurt
   var tell:String=upgrade_button(offer,Rect2(left+(126.0 if narrow else 0.0),top+74,120.0 if narrow else 246.0,30))
   if tell!="":note=tell
 if not site and w.job_switchable(kind):
  var off_duty:bool=b.disabled
  var flip:=Rect2(left+126,top+74,120,30)
  button("toggle",flip,"启用" if off_duty else "停工",off_duty)
 return note

# 升级按钮：宽版列出费用或禁用原因。
func upgrade_button(offer:Dictionary,r:Rect2)->String:
 var why:String=offer.error
 var label:String=c.picker.up.label(c,offer,r.size.x>200.0)
 button("upgrade",r,label,false,false,why!="")
 if not r.has_point(c.pointer()) or (r.size.x>200.0 and int(offer.need.get("food",0))==0):return ""
 var note:String=c.picker.up.describe(c,offer)
 return note

# 市场交易：按钮只登记 ID，成交由 main 处理。
func trade_panel(sz:Vector2,w)->String:
 var m:Vector2=c.pointer()
 var o:=Vector2(sz.x-408,maxf(crest,notice.end.y)+10.0)
 var bulk:int=c.TRADE_BATCH if Input.is_key_pressed(KEY_SHIFT) else 1
 var note:=""
 panel(Rect2(o,Vector2(392,224)),GOLD,Color("101a1cfb"),9)
 text(o+Vector2(20,25),"市场交易",18,GOLD,false)
 var purse:int=w.stock_cap("cash")
 right(o+Vector2(374,25),"金钱  %s / %s"%[num(w.cash),num(purse)],15,180,RUST if w.cash>=purse else INK,false)
 text(o+Vector2(44,54),"资源",12,DIM,false)
 right(o+Vector2(142,54),"库存 / 上限",12,66,DIM,false)
 text(o+Vector2(186,54),"买价 / 卖价",12,DIM)
 text(o+Vector2(301,54),"每次 %d 单位"%bulk,12,GOLD if bulk>1 else DIM)
 for i in GOODS.size():
  var key:String=GOODS[i]
  var rate:Array=w.PRICES[key]
  var have:int=w.get(key)
  var row:=o.y+88+i*36
  draw_line(Vector2(o.x+16,row-18),Vector2(o.x+376,row-18),Color("75614466"),1)
  icon(self,key,Vector2(o.x+28,row),.9)
  text(Vector2(o.x+44,row),NAMES[key],15,INK,false)
  var limit:int=w.stock_cap(key)
  right(Vector2(o.x+142,row),"%s/%s"%[num(have),num(limit)],14,66,RUST if have>=limit else INK)
  fitted(Vector2(o.x+186,row),"%d / %d"%[int(rate[0]),int(rate[1])],14,72,GOLD)
  for side in 2:
   var buying:=side==0
   var sum:int=int(rate[side])*bulk
   var r:=Rect2(o.x+226+side*78,row-14,72,28)
   var over:bool=have+bulk>limit if buying else int(w.cash)+sum>purse
   var off:bool=over or (w.cash<sum if buying else have<bulk)
   button(("buy:" if buying else "sell:")+key,r,("买 ×%d" if buying else "卖 ×%d")%bulk,false,false,off)
   if over and r.has_point(m):note="%s仓满"%(NAMES[key] if buying else "金钱")
 return note

# 研究中心专属面板：按钮只登记 ID，付款与开题由 main 处理。
func research_panel(sz:Vector2,w)->String:
 var lab:Dictionary=w.lots[c.selected]
 var kind:String=lab.kind
 var techs:Array=w.LAB_TOPICS[kind]
 var topic:String=w.topic_for(kind)
 var here:bool=topic!=""
 var online:int=c.labs_online(kind)
 var finished:bool=c.tech_done(techs)
 if kind!=study_kind:
  study_kind=kind
  study_page=0
 # 双列卡片，止于建造面板上方；放不下时分页。
 var top:float=maxf(crest,notice.end.y)+10.0
 var total:int=maxi(1,ceili(techs.size()/2.0))
 var rows:int=clampi(int((build_box.position.y-12.0-top-STUDY_HEAD-STUDY_FOOT)/STUDY_STEP),1,total)
 var pages:int=ceili(float(total)/float(rows))
 study_page=posmod(study_page,pages)
 var wide:float=minf(420.0,sz.x-32.0)
 var card:float=(wide-36.0)*.5
 var o:=Vector2(sz.x-16.0-wide,top)
 var head:=STUDY_HEAD if pages>1 else 46.0
 var base:float=top+head+rows*STUDY_STEP
 panel(Rect2(o,Vector2(wide,base-top+STUDY_FOOT)),GOLD,Color("101a1cfb"),9)
 var seal:=o+Vector2(28,23)
 draw_circle(seal,12,Color("17211f"))
 draw_arc(seal,12,0,TAU,32,Color("d9a957"),1.4,true)
 icon(self,"research",seal,.8)
 fitted(o+Vector2(48,23),str(c.T[kind][0]),17,170,GOLD,false)
 var caption:String=c.lab_line(kind) if here else ("全部解锁" if finished else "")
 if not c.operating(lab):caption=c.lot_state(lab)
 if caption!="":right(o+Vector2(wide-18.0,23),caption,13,214,GREEN if c.operating(lab) else RUST,false)
 if pages>1:button("study_page",Rect2(o+Vector2(wide-98.0,45),Vector2(84,22)),"%d/%d 下页"%[study_page+1,pages])
 var flow:Color=GOLD if online>0 else RUST
 var first:int=study_page*rows*2
 for i:int in range(first,mini(first+rows*2,techs.size())):
  var id:String=techs[i]
  var slot:int=i-first
  var title:String=str(c.T[id][0])
  var price:int=w.TECH_PRICE[id]
  var seconds:int=ceili(float(w.TECH_SECONDS[id]))
  var known:bool=w.is_unlocked(id)
  var active:bool=topic==id
  var blocked:String=c.study_problem(lab,id)
  var ratio:float=clampf(w.elapsed_for(kind)/maxf(1.0,float(seconds)),0.0,1.0) if active else 0.0
  var r:=Rect2(o.x+14.0+(slot%2)*(card+8.0),top+head+(slot/2)*STUDY_STEP,card,STUDY_STEP-6.0)
  var hot:bool=tile("tech:"+id,r,active)
  var hub:Vector2=r.position+Vector2(26,r.size.y*.5)
  draw_circle(hub,19,Color("0b1213"))
  draw_arc(hub,18.5,0,TAU,36,Color(GREEN,.7) if known else Color("8a6533"),1.6,true)
  if active:draw_arc(hub,18.5,-PI*.5,-PI*.5+TAU*ratio,36,flow,2.6,true)
  var key:String=w.Structures.key(id,0)
  var tex:Texture2D=c.fx.sling.icon if id=="catapult" else c.fx.previews.get(key,c.art.get(key))
  if tex:
   var k:float=minf(29.0/tex.get_width(),29.0/tex.get_height())
   var dims:Vector2=tex.get_size()*k
   draw_texture_rect(tex,Rect2(hub-dims*.5,dims),false,Color(1.2,1.19,1.16) if known or active or hot else Color(.78,.8,.8))
  var left:float=r.position.x+52.0
  var row:float=r.position.y+34.0
  fitted(Vector2(left,r.position.y+15.0),title,14,card-60.0,GREEN if known else (GOLD if active else INK),false)
  if known:text(Vector2(left,row),"已解锁",12,GREEN,false)
  elif active:
   c.bar(Vector2(left+45.0,row-2.0),90,ratio,flow,4,self)
   right(Vector2(r.end.x-8.0,row),"%d%%"%w.progress_for(kind),12,34,flow,false)
  else:
   icon(self,"hall",Vector2(left+6.0,row),.55)
   text(Vector2(left+15.0,row),num(price),13,GOLD if w.cash>=price else RUST,false,true)
   text(Vector2(left+54.0,row),"%d 秒"%seconds,12,DIM,false)
   right(Vector2(r.end.x-8.0,row),"研究",12,30,GOLD if blocked=="" else Color("857f70"),false)
 return ""

# 只有菜单内的按钮接受输入。预警日前不显示来袭方位。
func scene_menu(sz:Vector2,w,plan:bool):
 buttons.clear()
 panels.clear()
 var screen:=Rect2(Vector2.ZERO,sz)
 panels.append(screen)
 draw_rect(screen,Color("050b0db3"))
 var box:=Rect2((sz*.5-Vector2(202,164)).round(),Vector2(404,328))
 panel(box,GOLD,Color("101a1cfc"),10)
 var at:=box.position+Vector2(202,0)
 var city:String=w.city_name if w.city_name!="" else "新远征"
 fitted(at+Vector2(0,42),city,28,342,INK)
 fitted(at+Vector2(0,76),"%s   ·   种子 %d"%[c.expedition.BIOMES[w.biome],w.scenario_seed],14,336,DIM)
 draw_line(at+Vector2(-168,99),at+Vector2(168,99),Color("766044"))
 var stage:="布防阶段" if plan else ("迎战准备" if c.phase=="ready" else "交战阶段")
 var wave:="第 %d / %d 波"%[mini(int(w.round_id)+1,Campaign.ROUNDS),Campaign.ROUNDS]
 var line:String="下波  "+w.raid_label() if plan else Campaign.approach(w.scenario_seed,w.round_id)
 if plan and w.warned():line+="  ·  "+Campaign.approach(w.scenario_seed,w.round_id)
 if c.phase=="fight":line+="  ·  击杀 %d / %d"%[w.slain(),w.total]
 if not w.has_raid():line="末波已击退"
 if w.skirmish:
  stage="城郊遇袭"
  wave="击杀 %d / %d"%[w.slain(),w.total]
  if w.has_raid():line="下波  "+w.raid_label()+("  ·  "+Campaign.approach(w.scenario_seed,w.round_id) if w.warned() else "")
 text(at+Vector2(0,124),stage+"   ·   "+wave+"   ·   坚守 %d 天"%Campaign.DAYS,17,GOLD)
 fitted(at+Vector2(0,150),line,14,338,DIM if plan and not w.warned() else RUST)
 button("back",Rect2(at+Vector2(-168,181),Vector2(336,44)),"返回游戏",false,true)
 if plan and not w.has_raid():
  button("expedition",Rect2(at+Vector2(-168,240),Vector2(336,42)),"新远征")
 elif plan:
  button("go",Rect2(at+Vector2(-168,240),Vector2(162,42)),"提前迎战")
  button("expedition",Rect2(at+Vector2(6,240),Vector2(162,42)),"新远征")
 else:
  button("follow",Rect2(at+Vector2(-168,240),Vector2(162,42)),"停止跟随" if c.follow else "跟随前锋",c.follow)
  button("retry",Rect2(at+Vector2(6,240),Vector2(162,42)),"回到布防")

# 指针旁的矿名小签，不占用点击区域。
func ore_tag(at:Vector2,sz:Vector2):
 var wide:float=measure(ore,12)+14.0
 var p:Vector2=(at+Vector2(15,-24)).clamp(Vector2(6,crest+4.0),sz-Vector2(wide+6.0,26.0)).round()
 p=clear_corners(Rect2(p,Vector2(wide,20))).position
 draw_rect(Rect2(p,Vector2(wide,20)),Color("081113d8"))
 text(p+Vector2(wide*.5,10),ore,12,GOLD)

# 选中单体的一行说明；完整信息仍在悬停详情里。
func brief_of(kind:String,detail:String,w)->String:
 var grid:String="电力可用 %d/%d"%[int(c.power_spare()),int(w.power_cap)]
 var every:String=w.attack_every(kind)
 if kind=="catapult":return "每 %s 秒投石 · 维护 2 石/10秒"%every
 if detail!="":return detail
 match kind:
  "tower":return "射程 %d 格 · 每 %s 秒射击"%[int(w.RANGE_TILES),every]
  "machine":return "射程 8.5 格 · 每 %s 秒扫射"%every
  "tesla":
   var coil:Dictionary=w.lots[c.selected]
   var stored:float=w.coil_ratio(coil)
   if stored>=1.0:return "充满待命"
   if w.status(coil)=="":return "储能 %d%%"%int(stored*100.0)
   return "射程 6 格 · 通电 %s 秒充满"%every
  "generator","plant":return grid
  "relay":return "已接通 · 耗电 1 · 最远12格" if w.in_grid(int(c.selected)) else "离线 · 未接通市政厅"
 return ""

func campaign_report(x:float,y:float,sz:Vector2,w):
 buttons.clear()
 var top:float=y*.5-200
 draw_rect(Rect2(Vector2.ZERO,sz),Color("07111388"))
 panel(Rect2(x-320,top,640,400),GOLD,Color("101a1cfb"),14)
 text(Vector2(x,top+36),"百 日 远 征",15,GOLD)
 var city:String=w.city_name
 fitted(Vector2(x,top+82),city+("   ·   沦陷" if w.lost else "   ·   坚守 %d 天"%Campaign.DAYS),34,560,INK)
 var age:String=w.day_label() if w.lost else "第%d天结束"%Campaign.DAYS
 fitted(Vector2(x,top+122),"%s   ·   种子 %d   ·   %s   ·   第 %d / %d 波"%[c.expedition.BIOMES[w.biome],w.scenario_seed,age,mini(w.round_id+1,Campaign.ROUNDS),Campaign.ROUNDS],14,560,DIM)
 var breach:="城墙未破"
 for d in w.deaths:
  if d[1] in ["wall","gate","stone_wall","stone_gate"]:
   var dx:float=float(d[2])-96.0
   var dy:float=float(d[3])-96.0
   var side:String=("东" if dx>=0.0 else "西") if absf(dx)>=absf(dy) else ("南" if dy>=0.0 else "北")
   breach="%s侧%s (%d,%d)"%[side,c.T[d[1]][0],d[2]+1,d[3]+1]
   break
 var idle:int=w.unstaffed_ticks/20
 var rows:=[["累计击杀",str(w.total_slain())],["首次破墙",breach],["感染人数","%d 人"%w.infected],["缺人停产","%d 分 %02d 秒"%[idle/60,idle%60]]]
 for i in rows.size():
  var row:float=top+164+i*36
  text(Vector2(x-190,row),rows[i][0],16,DIM,false)
  text(Vector2(x+10,row),rows[i][1],18,GOLD if i==0 else INK,false)
  draw_line(Vector2(x-200,row+18),Vector2(x+200,row+18),Color("75614466"),1)
 button("reset",Rect2(x-187,top+328,172,46),"同图重开")
 button("retry",Rect2(x+15,top+328,172,46),"回到布防",false,true)

func _draw():
 var s:=status.replace("建造预算","金钱").replace("预算","金钱")
 c=g.get_ref()
 var sz:Vector2=c.screen()
 var x:=sz.x*.5
 var y:=sz.y
 var w=c.w
 var plan:bool=c.phase=="plan"
 var done:bool=c.phase in ["win","loss"]
 var m:Vector2=c.pointer()
 if plan and w.has_raid() and not w.warned():s=s.replace(str(w.round_title()),"")
 buttons.clear();panels.clear()
 if done:menu=false
 if not done:
  var note:String=masthead(sz,w,plan)
  layout_corners(sz)
  var extra:String=inspect(sz,w)
  if extra!="":note=extra
  var card:String=catalogue(w)
  if card=="remove":
   if c.selected>0:note=c.removal_hint()
   card=""
  if w.lots.has(c.selected) and w.lots[c.selected].kind=="market":
   extra=trade_panel(sz,w)
   if extra!="":note=extra
  elif w.lots.has(c.selected) and w.lots[c.selected].kind in w.LABS:
   extra=research_panel(sz,w)
   if extra!="":note=extra
  c.chronicle.draw(self,c)
  if menu:
   scene_menu(sz,w,plan)
   c=null
   return
  var over:String=hit(m)
  # 选中与框选数据已在详情面板，悬停建筑时优先显示造价。
  var tipping:bool=c.tip_time>0
  var info:String=s
  if not tipping:
   if note!="":info=note
   elif over!="":info=""
  var ask:String=c.picker.question()
  if ask!="":
   card=""
   info=ask
  if card!=hover_card:
   hover_card=card
   hover_started=Time.get_ticks_msec()
  if card!="" and not tipping:
   if Time.get_ticks_msec()-hover_started>=HOVER_MS:guide(card,w)
  else:readout(info,m,sz,over!="")
  if ore!="" and info=="" and over=="" and m.y>crest:ore_tag(m,sz)
 if done:
  minimap.close()
  campaign_report(x,y,sz,w)
 c=null
