extends RefCounted
# Catapult presentation. Stateless: every pose and stone derives from w.rocks
# and the simulation clock, so pause, speed and demolished sources just work.
const W=preload("res://world.gd")
const CELL=384.0
const RELEASE=4.0
const SEG=96
const LIGHT=Vector3(-.52,.72,.46)
const STONE=Color(.86,.87,.84)
const SHADE=Color(.17,.19,.22)
const RIM=Color(.035,.04,.045)
const DUST=Color(.56,.51,.44)
const FACES=[0,11,5,0,5,1,0,1,7,0,7,10,0,10,11,1,5,9,5,11,4,11,10,2,10,7,6,7,1,8,3,9,4,3,4,2,3,2,6,3,6,8,3,8,9,4,9,5,2,4,11,6,2,10,8,6,7,9,8,1]

var atlas:Texture2D
var icon:AtlasTexture
var release:=Vector2(.452342,.182636)
var boulder:Array=[]
var chip:Array=[]

func setup(g):
 var source:Texture2D=load("res://art/fx/sling.png")
 var im:Image=source.get_image()
 if im.is_compressed():im.decompress()
 if not im.has_mipmaps():im.generate_mipmaps()
 atlas=ImageTexture.create_from_image(im)
 g.sprites.register(atlas)
 # The palette icon drops the empty margin reserved for the swinging arm.
 icon=AtlasTexture.new()
 icon.atlas=atlas
 icon.region=Rect2(im.get_region(Rect2i(0,0,int(CELL),int(CELL))).get_used_rect())
 var data=JSON.parse_string(FileAccess.get_file_as_string("res://art/fx/sling.json"))
 if data is Dictionary and data.has("release"):
  release=Vector2(float(data.release[0]),float(data.release[1]))
 boulder=_sculpt(true)
 chip=_sculpt(false)

# An icosphere cut by a few planes: broad chiselled faces, uneven silhouette.
func _sculpt(fine:bool)->Array:
 var f:=(1.0+sqrt(5.0))*.5
 var verts:=PackedVector3Array([Vector3(-1,f,0),Vector3(1,f,0),Vector3(-1,-f,0),Vector3(1,-f,0),Vector3(0,-1,f),Vector3(0,1,f),Vector3(0,-1,-f),Vector3(0,1,-f),Vector3(f,0,-1),Vector3(f,0,1),Vector3(-f,0,-1),Vector3(-f,0,1)])
 for i in verts.size():verts[i]=verts[i].normalized()
 var faces:=PackedInt32Array(FACES)
 if fine:
  var split:=PackedInt32Array()
  var cache:Dictionary={}
  for i in range(0,faces.size(),3):
   var m:=PackedInt32Array()
   for j in 3:
    var a:=faces[i+j]
    var b:=faces[i+(j+1)%3]
    var edge:=Vector2i(mini(a,b),maxi(a,b))
    if not cache.has(edge):
     cache[edge]=verts.size()
     verts.append((verts[a]+verts[b]).normalized())
    m.append(int(cache[edge]))
   split.append_array(PackedInt32Array([faces[i],m[0],m[2],faces[i+1],m[1],m[0],faces[i+2],m[2],m[1],m[0],m[1],m[2]]))
  faces=split
 for i in verts.size():
  var v:=verts[i]*(.94+.2*_rand(71,i))
  for j in 6:
   var n:=Vector3(_rand(j,5)-.5,_rand(j,6)-.5,_rand(j,7)-.5).normalized()
   var over:=v.dot(n)-(.74+.1*_rand(j,8))
   if over>0:v-=n*over
  verts[i]=v*Vector3(1.12,.94,1.0)
 return [verts,faces]

func _rand(key:int,j:int)->float:
 return float(hash(Vector2i(key,j))%1000)*.001

func _age(g,rock:Array)->float:
 var tick:int=g.w.tick
 var carry:float=g.carry
 var born:int=rock[0]
 return float(tick-born)+clampf(carry*20.0,0,1)

func _pose(g,id:int)->int:
 var rocks:Array=g.w.rocks
 for j in range(rocks.size()-1,-1,-1):
  if int(rocks[j][3])!=id or not g.veil.sees(g,rocks[j][2]):continue
  var age:=_age(g,rocks[j])
  if age<RELEASE:return 1+mini(2,int(age*3.0/RELEASE))
  if age<6.0:return 4
  if age<10.0:return 5
  var span:=float(W.CAT_FLIGHT+W.CAT_LINGER)-10.0
  return mini(15,6+int((age-10.0)/span*10.0))
 return 0

func bounds(g,p:Vector2,zoom:float)->Rect2:
 var spec:Array=g.sizes.catapult
 var wide:float=float(spec[0])*zoom
 var high:float=wide*float(spec[1])
 return Rect2(p-Vector2(wide*.5,high*float(spec[2])),Vector2(wide,high))

func frame(g,id:int)->Rect2:
 var f:int=_pose(g,id)
 return Rect2(Vector2(f%4,f>>2)*CELL,Vector2.ONE*CELL)

func machine(g,b:Dictionary,p:Vector2,tint:Color)->Rect2:
 var box:=bounds(g,p,g.zoom)
 var src:=frame(g,b.id)
 g.draw_texture_rect_region(atlas,box,src,tint)
 g.sprites.remember_frame(b.id,atlas,box,src,Transform2D.IDENTITY)
 return box

# Ground tile position in xy, height in screen tile widths in z.
func _flight(g,rock:Array,age:float)->Vector3:
 var origin:Vector2=rock[1]
 var impact:Vector2=rock[2]
 var spec:Array=g.sizes.catapult
 var wide:float=spec[0]
 var side:Vector2=g.inv(Vector2((release.x-.5)*wide,0))
 var lift:float=(float(spec[2])-release.y)*wide*float(spec[1])
 var u:=clampf((age-RELEASE)/(float(W.CAT_FLIGHT)-RELEASE),0,1)
 var at:=(origin+side).lerp(impact,u)
 var peak:=2.1+origin.distance_to(impact)*.17
 return Vector3(at.x,at.y,lerpf(lift,.14,u)+4.0*peak*u*(1.0-u))

func _spot(g,v:Vector3)->Vector2:
 var p:Vector2=g.pt(Vector2(v.x,v.y))
 var zoom:float=g.zoom
 return p-Vector2(0,v.z*zoom)

# Shadows, broken soil and the low dust front sit beneath units and buildings.
func ground(g):
 var zoom:float=g.zoom
 for rock:Array in g.w.rocks:
  if not g.veil.sees(g,rock[2]):continue
  var age:=_age(g,rock)
  if age<RELEASE:continue
  if age<W.CAT_FLIGHT:
   var v:=_flight(g,rock,age)
   var p:Vector2=g.pt(Vector2(v.x,v.y))
   var size:=Vector2(1.0,.5)*(.85+v.z*.12)*zoom
   var dark:=clampf(.95-v.z*.09,.4,.95)
   g.haze(p,size,Color(.01,.012,.015,dark))
   g.haze(p,size*.62,Color(.01,.012,.015,dark))
   continue
  var t:=clampf((age-W.CAT_FLIGHT)/float(W.CAT_LINGER),0,1)
  var key:=int(rock[0])*31+int(rock[3])
  var impact:Vector2=rock[2]
  var fade:=1.0-smoothstep(.55,1.0,t)
  for j in 6:
   var off:=Vector2.from_angle(j*TAU/6.0+_rand(key,j))*(.12+.24*_rand(key,j+9))
   var p:Vector2=g.pt(impact+off)
   g.haze(p,Vector2(.95,.46)*zoom,Color(.025,.02,.018,.5*fade))
  var out:=1.0-pow(1.0-t,2.6)
  for j in 34:
   var ray:=Vector2.from_angle((j+_rand(key,j+20)*.9)*TAU/34.0)
   var far:=float(W.CAT_RADIUS)*(.18+.95*out)*(.74+.38*_rand(key,j+60))
   var p:Vector2=g.pt(impact+ray*far)
   p.y-=zoom*.16*out*_rand(key,j+100)
   var span:=zoom*(.4+.55*out)*(.7+.6*_rand(key,j+140))
   g.haze(p,Vector2(span,span*.56),Color(DUST,.34*pow(1.0-t,1.3)))

func air(g):
 var zoom:float=g.zoom
 for rock:Array in g.w.rocks:
  if not g.veil.sees(g,rock[2]):continue
  var age:=_age(g,rock)
  if age<RELEASE:continue
  var key:=int(rock[0])*31+int(rock[3])
  if age>=W.CAT_FLIGHT:
   _burst(g,rock,age-W.CAT_FLIGHT,key,zoom)
   continue
  for j in range(9,0,-1):
   var past:=age-j*.5
   if past<RELEASE:continue
   var span:=zoom*(.42-.022*j)
   g.haze(_spot(g,_flight(g,rock,past)),Vector2(span,span),Color(.62,.6,.55,.2*(1.0-j/10.0)))
  var grow:=smoothstep(RELEASE,RELEASE+7.0,age)
  var axis:=Vector3(.8,.25+.5*_rand(key,1),.35).normalized()
  var spin:=Basis(axis,_rand(key,2)*TAU+age*.21)
  _stone(g,_spot(g,_flight(g,rock,age)),zoom*lerpf(.17,.28,grow),spin,boulder,1.0)

func _burst(g,rock:Array,s:float,key:int,zoom:float):
 var t:=clampf(s/float(W.CAT_LINGER),0,1)
 var out:=1.0-pow(1.0-t,2.4)
 var impact:Vector2=rock[2]
 for j in 11:
  var ray:=Vector2.from_angle(_rand(key,j+200)*TAU)*_rand(key,j+220)
  var p:Vector2=g.pt(impact+ray*(.2+.65*out))
  p.y-=zoom*out*(.2+.85*_rand(key,j+240))
  var span:=zoom*(.45+.8*out)*(.7+.5*_rand(key,j+260))
  g.haze(p,Vector2(span,span*.8),Color(DUST.lightened(.12),.3*pow(1.0-t,1.5)))
 var fade:=1.0-smoothstep(.65,1.0,t)
 if fade<=0:return
 for j in 19:
  var large:=j<5
  var q:=minf(1.0,s/(5.0+6.0*_rand(key,j+300)))
  var ray:=Vector2.from_angle(j*2.39996+_rand(key,j+320))
  var far:=(.35+.4*_rand(key,j+340)) if large else (.55+1.05*_rand(key,j+340))
  var at:=impact+ray*far*q
  var high:=(.35 if large else .55+.75*_rand(key,j+360))*4.0*q*(1.0-q)
  var size:=(.09+.05*_rand(key,j+380)) if large else (.028+.035*_rand(key,j+380))
  var spin:=Basis(Vector3(ray.x,ray.y,.4).normalized(),j+q*7.0)
  _stone(g,_spot(g,Vector3(at.x,at.y,high+size*.6)),zoom*size,spin,chip,fade)

func _stone(g,at:Vector2,radius:float,spin:Basis,mesh:Array,fade:float):
 var verts:PackedVector3Array=mesh[0]
 var faces:PackedInt32Array=mesh[1]
 var view:=PackedVector3Array()
 for v in verts:view.append(spin*v)
 var points:=PackedVector2Array()
 var colors:=PackedColorArray()
 var edge:=PackedVector2Array()
 var edge_colors:=PackedColorArray()
 var border:=radius+clampf(radius*.12,.6,2.0)
 for i in range(0,faces.size(),3):
  var a:=view[faces[i]]
  var b:=view[faces[i+1]]
  var c:=view[faces[i+2]]
  var n:=(b-a).cross(c-a).normalized()
  if n.z<=0:continue
  var grain:=.86+.24*_rand(37,i)
  for v:Vector3 in [a,b,c]:
   var lit:=clampf((n*.72+v.normalized()*.28).dot(LIGHT),0,1)
   var col:=SHADE.lerp(STONE,lit)*grain
   col.a=fade
   var flat:=Vector2(v.x,-v.y)
   points.append(at+flat*radius)
   colors.append(col)
   edge.append(at+flat*border)
   edge_colors.append(Color(RIM,fade))
 if points.is_empty():return
 edge.append_array(points)
 edge_colors.append_array(colors)
 RenderingServer.canvas_item_add_triangle_array(g.get_canvas_item(),PackedInt32Array(range(edge.size())),edge,edge_colors)

# Shared by placement and selection: effective band plus the inner blind area.
func reach(g,at:Vector2,tint:Color=Color("a5edc4")):
 var zoom:float=g.zoom
 var thick:=clampf(zoom/36.0,1.0,2.0)
 var outer:=PackedVector2Array()
 var inner:=PackedVector2Array()
 var colors:=PackedColorArray()
 var index:=PackedInt32Array()
 for j in SEG+1:
  var ray:=Vector2.from_angle(j*TAU/SEG)
  var a:Vector2=g.pt(at+ray*W.CAT_RANGE)
  var b:Vector2=g.pt(at+ray*W.CAT_MIN)
  outer.append(a)
  inner.append(b)
  colors.append(Color(tint,.1))
  if j<SEG:
   var k:=SEG+1+j
   index.append_array(PackedInt32Array([j,j+1,k,j+1,k+1,k]))
 for j in SEG+1:colors.append(Color(tint,.025))
 var band:=outer.duplicate()
 band.append_array(inner)
 RenderingServer.canvas_item_add_triangle_array(g.get_canvas_item(),index,band,colors)
 g.draw_colored_polygon(inner.slice(0,SEG),Color(.93,.4,.22,.1))
 var dashes:=PackedVector2Array()
 for j in range(0,SEG,2):
  dashes.append(inner[j])
  dashes.append(inner[j+1])
 g.draw_polyline(outer,Color(.03,.05,.06,.8),thick+2.0,true)
 g.draw_polyline(outer,Color(tint,.75),thick,true)
 g.draw_multiline(dashes,Color(.03,.05,.06,.8),thick+2.0,true)
 g.draw_multiline(dashes,Color(.95,.58,.36,.9),thick,true)
