extends RefCounted
# Placement drafting layer. Geometry is cached in tile space and rebuilt only
# when the cursor cell, tool, budget or world changes; one affine per frame
# projects it. No reference to the main node is retained.
const W=preload("res://world.gd")
const S=preload("res://structures.gd")
const REACH=6
const LAND_TIME=.75
const MAX_LANDED=24
const DIRS=[Vector2i.LEFT,Vector2i.RIGHT,Vector2i.UP,Vector2i.DOWN]
const MAP=Rect2i(0,0,W.N,W.N)
const GOOD=Color("a3d6b6")
const BAD=Color("ee9057")
const POOR=Color("dfbd74")
const INK=Color("080d0fd0")
const STEEL=Color("91a8b3")
const LINE=Color("cbd3c5")
const BRASS=Color("ffc47c")
# Forest, stone, iron, coal
const RESOURCE=[Color("93c79a"),Color("c5cdcd"),Color("d79562"),Color("9caec4")]

var live:=false
var full:=false
var inside:=true
var tool:=""
var cost:=0
var cash:=0
var problem:=""
var gain:=""
var tint:=GOOD
var rect:=Rect2i()
var zone:=Rect2i()
var stamp:Array=[]
var landed:Array=[]
var lattice:=PackedVector2Array()
var lattice_colors:=PackedColorArray()
var seams:=PackedVector2Array()
var contact:=PackedVector2Array()
var claimed:=PackedVector2Array()
var border:=PackedVector2Array()
var overlap:=PackedVector2Array()
var blocked:=PackedVector2Array()
var corners:=PackedVector2Array()
var bad_cells:Array[Vector2i]=[]
var ore_cells:Array[Vector2i]=[]
var circle:=PackedVector2Array()
var ticks:=PackedVector2Array()

func _init():
 for j in 97:
  circle.append(Vector2.from_angle(j*TAU/96)*W.RANGE_TILES)
 for j in 48:
  var ray:=Vector2.from_angle(j*TAU/48)
  ticks.append(ray*(W.RANGE_TILES-(.38 if j%4==0 else .16)))
  ticks.append(ray*W.RANGE_TILES)

func reset():
 live=false
 full=false
 stamp.clear()
 landed.clear()
 _clear()

func _clear():
 lattice.clear()
 lattice_colors.clear()
 seams.clear()
 contact.clear()
 claimed.clear()
 border.clear()
 overlap.clear()
 blocked.clear()
 corners.clear()
 bad_cells.clear()
 ore_cells.clear()

func prepare(g,active:bool):
 while landed.size()>0 and _age(landed[0])>=1.0:
  landed.pop_front()
 live=active
 if not live:
  full=false
  stamp.clear()
  return
 var world:W=g.w
 var kind:String=g.tool
 var at:Vector2i=g.hover
 var turn:int=g.turn
 if not W.TYPES.has(kind):
  live=false
  full=false
  stamp.clear()
  return
 var key:Array=[kind,at,turn,S.stock(world),world.tick if not S.rotates(kind) else 0,int(world.clock*20),world.uid,world.lots.size(),world.changes.size(),world.seed_id,world.wave,world.total,world.vision_version,world.power_left()]
 if key==stamp:return
 stamp=key
 tool=kind
 cash=world.cash
 full=not S.rotates(kind)
 rect=Rect2i(at,W.shape(kind,turn))
 _rebuild(world,turn)

func _rebuild(world:W,turn:int):
 _clear()
 var spec:Array=W.TYPES[tool]
 cost=spec[5]
 var window:=rect.grow(REACH).intersection(MAP)
 if window.has_area():_grid(window)
 if not full:return
 zone=W.zone(tool,rect)
 problem=world.check(tool,rect.position,turn)
 inside=not world.borders_enabled or world.within_border(rect)
 var goods:Dictionary=world.cost(tool,rect)
 var lack:String=S.lacking(world,goods)
 var demand:int=W.POWER_NEED.get(tool,0)
 var spare:int=world.power_left()
 if problem=="" and demand>0 and demand>spare:problem="可用电力不足，还差 %d"%(demand-spare)
 if problem=="":problem=lack
 gain=""
 if W.HOMES.has(tool) and world.in_market(rect):
  gain="占粮 %d"%int(goods.get("food",0))
 elif tool=="market":
  gain="节粮 +%d"%int(world.market_gain(rect))
 elif tool=="farm":gain="食物 +%d"%int(world.output_amount(tool,rect))
 elif W.OUTPUT.has(tool):
  var made:Array=W.OUTPUT[tool]
  gain="%s +%d / %d秒"%[made[0],world.output_amount(tool,rect),int(made[2])]
 tint=GOOD if problem=="" else BAD
 if problem!="" and problem in ["建造预算不足",lack]:tint=POOR
 _brackets(corners,Rect2(rect),.36)
 for y in range(rect.position.y,rect.end.y):
  for x in range(rect.position.x,rect.end.x):
   var c:=Vector2i(x,y)
   if inside and (not MAP.has_point(c) or world.raid_cell(c) or world.tile_problem(tool,W.idx(c))!=""):
    bad_cells.append(c)
    _hatch(blocked,Rect2i(c,Vector2i.ONE),.5)
 if zone.has_area():
  _dashes(border,zone,.12)
  for b:Dictionary in world.lots.values():
   var other:Rect2i=b.zone
   if not other.has_area() or not other.intersects(window):continue
   _dashes(claimed,other,.32)
   var clash:=zone.intersection(other)
   if clash.has_area():_hatch(overlap,clash,1.45)
 var mineral:int=spec[4]
 if window.has_area() and (mineral>0 or tool=="lumber"):
  _resources(world,window,mineral)

func _grid(window:Rect2i):
 var area:=Rect2(rect)
 for y in range(window.position.y,window.end.y+1):
  for x in range(window.position.x,window.end.x+1):
   var p:=Vector2(x,y)
   if x<window.end.x:_segment(p,p+Vector2.RIGHT,area)
   if y<window.end.y:_segment(p,p+Vector2.DOWN,area)

func _segment(a:Vector2,b:Vector2,area:Rect2):
 var m:=(a+b)*.5
 var gap:=(area.position-m).max(m-area.end).max(Vector2.ZERO)
 var f:=clampf(1.0-gap.length()/float(REACH),0.0,1.0)
 if f<.04:return
 lattice.append(a)
 lattice.append(b)
 lattice_colors.append(Color(LINE,.36*f*f))

# Trace buildable ground that touches the resource, for mines and lumber alike.
# Matching ore inside the harvest zone is tinted separately.
func _resources(world:W,window:Rect2i,mineral:int):
 for y in range(window.position.y,window.end.y):
  for x in range(window.position.x,window.end.x):
   var c:=Vector2i(x,y)
   var i:int=W.idx(c)
   if mineral>0 and world.ore[i]==mineral and zone.has_point(c):ore_cells.append(c)
   if world.occ[i]!=0 or world.ore[i]!=0 or not world.buildable(i):continue
   var inside:=rect.has_point(c)
   for j in 4:
    var d:Vector2i=DIRS[j]
    var n:Vector2i=c+d
    if not MAP.has_point(n):continue
    var k:int=W.idx(n)
    var edge:bool=world.ore[k]==mineral if mineral>0 else world.land[k]==2
    if not edge:continue
    var a:=Vector2(c)+Vector2(maxi(d.x,0),maxi(d.y,0))
    var b:=a+(Vector2.DOWN if d.x!=0 else Vector2.RIGHT)
    if inside:
     contact.append(a)
     contact.append(b)
    else:
     seams.append(a)
     seams.append(b)

func _dashes(out:PackedVector2Array,r:Rect2i,gap:float):
 var a:=Vector2(r.position)
 var b:=Vector2(r.end)
 for x in r.size.x:
  for y:float in [a.y,b.y]:
   out.append(Vector2(a.x+x+gap,y))
   out.append(Vector2(a.x+x+1.0-gap,y))
 for y in r.size.y:
  for x:float in [a.x,b.x]:
   out.append(Vector2(x,a.y+y+gap))
   out.append(Vector2(x,a.y+y+1.0-gap))

func _brackets(out:PackedVector2Array,r:Rect2,arm:float):
 for sx in 2:
  for sy in 2:
   var p:=r.position+r.size*Vector2(sx,sy)
   out.append(p)
   out.append(p+Vector2(arm*(1-2*sx),0))
   out.append(p)
   out.append(p+Vector2(0,arm*(1-2*sy)))

# Tile direction (1,3) projects to a clean screen diagonal. Integer tile
# origins keep the strokes continuous between adjacent cells.
func _hatch(out:PackedVector2Array,r:Rect2i,step:float):
 var o:=Vector2(r.position)
 var w:=float(r.size.x)
 var h:=float(r.size.y)
 var k:=-h+step*.5
 while k<3.0*w:
  var y0:=maxf(0.0,-k)
  var y1:=minf(h,3.0*w-k)
  if y1>y0:
   out.append(o+Vector2((k+y0)/3.0,y0))
   out.append(o+Vector2((k+y1)/3.0,y1))
  k+=step

func _view(g)->Transform2D:
 var z:float=g.zoom
 return Transform2D(g.proj(Vector2.RIGHT)*z,g.proj(Vector2.DOWN)*z,g.pt(Vector2.ZERO))

func _quad(xf:Transform2D,r:Rect2)->PackedVector2Array:
 return xf*PackedVector2Array([r.position,Vector2(r.end.x,r.position.y),r.end,Vector2(r.position.x,r.end.y)])

func _lines(g,xf:Transform2D,points:PackedVector2Array,color:Color,width:float):
 if points.size()>1:g.draw_multiline(xf*points,color,width,true)

func _fill(g,xf:Transform2D,r:Rect2,color:Color):
 if r.has_area():g.draw_colored_polygon(_quad(xf,r),color)

func ground(g):
 if not live and landed.is_empty():return
 var xf:=_view(g)
 var zoom:float=g.zoom
 if live:
  if not g.grid and lattice.size()>1:
   g.draw_multiline_colors(xf*lattice,lattice_colors,1.0,true)
  if full:_plan(g,xf,zoom)
 for item:Array in landed:
  if g.w.lots.has(item[3]):_landing(g,xf,zoom,item)

func _plan(g,xf:Transform2D,zoom:float):
 var thick:=clampf(zoom/36.0,1.0,2.0)
 var spec:Array=W.TYPES[tool]
 var mineral:int=spec[4]
 var hue:Color=RESOURCE[mineral]
 _lines(g,xf,claimed,Color(STEEL,.5),thick)
 if zone.has_area():
  _fill(g,xf,Rect2(zone),Color(tint,.055))
  _lines(g,xf,border,Color(tint,.68),thick)
 _lines(g,xf,seams,INK,thick+2.0)
 _lines(g,xf,seams,Color(hue,.72),thick)
 var reach:float=0.0
 match tool:
  "tower":reach=float(W.RANGE_TILES)
  "machine":reach=float(W.MACHINE_RANGE)
  "tesla":reach=float(W.TESLA_RANGE)
 if reach>0.0:
  var place:=Transform2D(0.0,Vector2.ONE*(reach/float(W.RANGE_TILES)),0.0,Vector2(rect.position)+Vector2(rect.size)*.5)
  var ring:=xf*(place*circle)
  var marks:=xf*(place*ticks)
  g.draw_colored_polygon(ring.slice(0,96),Color(tint,.045))
  g.draw_polyline(ring,INK,thick+2.0,true)
  g.draw_polyline(ring,Color(tint,.72),thick,true)
  g.draw_multiline(marks,Color(tint,.6),thick,true)
 if tool=="catapult":
  g.fx.sling.reach(g,Vector2(rect.position)+Vector2(rect.size)*.5,tint)

func overlay(g)->String:
 if not live or not full:return ""
 _ghost(g,_view(g),g.zoom)
 if problem=="建造预算不足":return "还差 %d 金"%maxi(0,cost-cash)
 return problem if problem!="" else gain

func _ghost(g,xf:Transform2D,zoom:float):
 var thick:=clampf(zoom/30.0,1.4,2.4)
 _lines(g,xf,overlap,INK,thick+1.6)
 _lines(g,xf,overlap,Color(BAD,.55),thick*.7)
 _fill(g,xf,Rect2(rect),Color(tint,.15))
 for c in ore_cells:
  var hue:Color=RESOURCE[int(W.TYPES[tool][4])]
  _fill(g,xf,Rect2(Vector2(c),Vector2.ONE).grow(-.07),Color(hue,.24))
 for c in bad_cells:
  _fill(g,xf,Rect2(Vector2(c),Vector2.ONE),Color(BAD,.18))
 var world:W=g.w
 var turn:int=g.turn
 var key:=world.art_key(tool,rect.position,turn)
 var art:Dictionary=g.art
 var previews:Dictionary=g.fx.previews
 var tex:Texture2D=previews.get(key,art[key])
 var sizes:Dictionary=g.sizes
 var spec:Array=sizes[key]
 var near:Vector2=Vector2.ZERO
 if W.HOMES.has(tool) and rect.size==Vector2i(2,2):near=g.picker.up.pull(world,rect.position)
 var foot:Vector2=xf*(Vector2(rect.position)+Vector2(rect.size)*.5+near)
 var wide:float=spec[0]
 var anchor:float=spec[2]
 var ratio:float=spec[1]
 var box:=S.bounds(tex,foot,wide*zoom,anchor,ratio)
 var shade:=Color(.94,1.0,.94,.78)
 if problem!="":shade=Color(1.0,.82,.6,.56) if tint==POOR else Color(1.0,.68,.5,.46)
 g.draw_texture_rect(tex,box,false,shade)
 _lines(g,xf,blocked,Color(INK,.6),thick+1.0)
 _lines(g,xf,blocked,Color(BAD,.78),thick*.65)
 var outline:=_quad(xf,Rect2(rect))
 outline.append(outline[0])
 g.draw_polyline(outline,Color(tint,.42),1.0,true)
 _lines(g,xf,contact,INK,thick+3.0)
 _lines(g,xf,contact,RESOURCE[int(W.TYPES[tool][4])],thick+.6)
 _lines(g,xf,corners,INK,thick+2.4)
 _lines(g,xf,corners,tint,thick)

func placed(_g,b:Dictionary):
 landed.append([b.rect,Time.get_ticks_msec(),b.kind,b.id])
 if landed.size()>MAX_LANDED:landed.pop_front()

# Interface time stays responsive while the simulation is paused or sped up.
func _age(item:Array)->float:
 var born:int=item[1]
 return float(Time.get_ticks_msec()-born)/(LAND_TIME*1000.0)

func _landing(g,xf:Transform2D,zoom:float,item:Array):
 var t:=clampf(_age(item),0.0,1.0)
 var ease_out:=1.0-pow(1.0-t,3.0)
 var fade:=(1.0-t)*(1.0-t)
 var r:=Rect2(item[0] as Rect2i)
 var heart:Vector2=g.mid(item[0])
 r.position+=heart-r.get_center()
 var kind:String=item[2]
 var strength:=.55 if S.SEGMENTS.has(kind) else 1.0
 _fill(g,xf,r.grow(.06),Color(BRASS,.24*fade*strength))
 var ring:=_quad(xf,r.grow(.04+.34*ease_out))
 ring.append(ring[0])
 g.draw_polyline(ring,Color(BRASS,.8*fade*strength),clampf(zoom/30.0,1.2,2.2),true)
 # Low ash is pushed out from the four sides, staying beneath the building.
 var middle:=r.get_center()
 for j in 4:
  var d:=Vector2(DIRS[j] as Vector2i)
  var p:Vector2=xf*(middle+d*(r.size*.5+Vector2.ONE*(.1+.4*ease_out)))
  var span:=zoom*(.6+.5*ease_out)*(.7+.15*(r.size.x+r.size.y))
  g.haze(p,Vector2(span,span*.5),Color(.55,.53,.49,.2*fade*strength))
