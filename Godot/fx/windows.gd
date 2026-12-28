extends RefCounted
# Dim residents behind lit glass. Every sprite is scanned once in setup. The
# figure mesh samples the glass mask, so frames, walls and roofs hide it.
const HALF:Array[Vector2]=[Vector2(.24,-.22),Vector2(.25,.30),Vector2(.22,.52),Vector2(.15,.62),Vector2(.07,.66),Vector2(.09,.72),Vector2(.145,.82),Vector2(.11,.94),Vector2(0,1)]
const HEART:=Vector2(0,.62)
const INK:=Color(.05,.032,.03)
const CELL:=3
const CAST:Dictionary={"hall":3,"stone_house":2,"hive":4}
# Smallest accepted window height, as a share of the sprite height.
const LEAST:Dictionary={"hall":.04,"stone_house":.045,"hive":.03}
const HIVE:Array[Rect2]=[Rect2(.44,.275,.12,.095),Rect2(.45,.19,.10,.055),Rect2(.315,.445,.06,.065),Rect2(.605,.425,.065,.06),Rect2(.442,.78,.116,.11)]
var panes:Dictionary={}
var poses:Array[PackedVector2Array]=[]
var shades:Array[PackedColorArray]=[]
var mesh:=PackedInt32Array()

func setup(g):
 var rim:int=HALF.size()*2-1
 # Five poses from facing the glass to full profile, each with a soft edge.
 for j in 5:
  var turn:float=j/4.0
  var pose:=PackedVector2Array([HEART])
  for i in rim:
   var right:bool=i<HALF.size()
   var p:Vector2=HALF[i if right else rim-1-i]
   if p.y<.7:p.x*=lerpf(1.0,.7,turn)
   elif right and is_equal_approx(p.y,.82):p.x+=.03*turn
   if not right:p.x=-p.x
   pose.append(p)
  for i in range(1,rim+1):pose.append(pose[i]+(pose[i]-HEART).normalized()*.055)
  poses.append(pose)
 for i in rim:
  var a:int=i+1
  var c:int=(i+1)%rim+1
  mesh.append_array(PackedInt32Array([0,a,c,a,a+rim,c,c,a+rim,c+rim]))
 for j in 21:
  var ink:=PackedColorArray()
  ink.resize(rim*2+1)
  ink.fill(Color(INK,j/20.0))
  for i in range(rim+1,rim*2+1):ink[i]=Color(INK,0.0)
  shades.append(ink)
 var keys:Array[String]=["hall","house","stone_house","hive"]
 for j in 12:keys.append("row"+str(j))
 for key in keys:
  if g.art.has(key):scan(key,g.art[key] as Texture2D)

# Wall areas that hold real windows, in sprite fractions. Clocks, lamps,
# skylights and dormers stay outside.
func inside(key:String,u:float,v:float)->bool:
 match key:
  "hall":
   var d:float=u-.5
   if absf(d)<.069:return v>.74 and v<.815
   if absf(d)<.118 or (u<.165 and v>.675):return false
   return absf(v-.775+1.05*d*d)<.06
  "stone_house":
   if v<(.30+.5*u if u<.56 else .452):return false
   if absf(u-.25)<.022 and absf(v-.636)<.04:return false
   return not (absf(u-.44)<.022 and absf(v-.748)<.04)
  "hive":
   for box in HIVE:
    if box.has_point(Vector2(u,v)):return true
   return false
 var eave:float=.36+.51*u if u<.53 else .63-.53*(u-.53)
 return v>eave and v<.94 and not (u>.86 and v>.62)

@warning_ignore("integer_division")
func scan(key:String,tex:Texture2D):
 if tex==null:return
 var src:Image=tex.get_image()
 if src==null or src.is_empty():return
 var im:Image=src.duplicate() as Image
 if im.is_compressed() and im.decompress()!=OK:return
 im.clear_mipmaps()
 im.convert(Image.FORMAT_RGBA8)
 var cap:float=448.0 if key in ["hall","hive"] else 320.0
 var k:float=cap/maxf(im.get_width(),im.get_height())
 if k<1.0:im.resize(roundi(im.get_width()*k),roundi(im.get_height()*k),Image.INTERPOLATE_LANCZOS)
 var w:int=im.get_width()
 var h:int=im.get_height()
 var raw:PackedByteArray=im.get_data()
 var cells:Dictionary={}
 for at in range(0,raw.size(),4):
  var red:int=raw[at]
  if red<=165:continue
  var heat:float=clampf((red-165)/40.0,0.0,1.0)*clampf((raw[at+1]-80)/30.0,0.0,1.0)*clampf((red-raw[at+2]-25)/25.0,0.0,1.0)
  if heat<.25:continue
  var i:int=at>>2
  var x:int=i%w
  var y:int=i/w
  if not inside(key,float(x)/w,float(y)/h):continue
  var cell:=Vector2i(x/CELL,y/CELL)
  if not cells.has(cell):cells[cell]=[]
  cells[cell].append(Vector3(x,y,heat*255.0))
 var glass:=PackedByteArray()
 glass.resize(w*h*2)
 glass.fill(0)
 var found:Array=[]
 # Coarse cells bridge the glazing bars, so panes join into one window.
 while not cells.is_empty():
  var stack:Array=[cells.keys()[0]]
  var dots:Array=[]
  while not stack.is_empty():
   var c:Vector2i=stack.pop_back()
   if not cells.has(c):continue
   dots.append_array(cells[c])
   cells.erase(c)
   for dy in range(-1,2):
    for dx in range(-1,2):stack.append(c+Vector2i(dx,dy))
  var pane:Array=measure(key,dots,h)
  if pane.is_empty():continue
  found.append(pane)
  for p:Vector3 in dots:
   var o:int=(int(p.y)*w+int(p.x))*2
   glass[o]=255
   glass[o+1]=int(p.z)
 if found.is_empty():return
 var mask:=Image.create_from_data(w,h,false,Image.FORMAT_LA8,glass)
 mask.generate_mipmaps()
 panes[key]={"span":Vector2(w,h),"list":found,"mask":ImageTexture.create_from_image(mask)}

# Returns [sill centre, wall slope, half width, figure height] in mask pixels.
func measure(key:String,dots:Array,h:int)->Array:
 var lo:=Vector2(INF,INF)
 var hi:=Vector2(-INF,-INF)
 var mid:=Vector2.ZERO
 for p:Vector3 in dots:
  lo=Vector2(minf(lo.x,p.x),minf(lo.y,p.y))
  hi=Vector2(maxf(hi.x,p.x),maxf(hi.y,p.y))
  mid+=Vector2(p.x,p.y)
 mid/=float(dots.size())
 var xx:=0.0
 var xy:=0.0
 for p:Vector3 in dots:
  xx+=(p.x-mid.x)*(p.x-mid.x)
  xy+=(p.x-mid.x)*(p.y-mid.y)
 var tilt:float=clampf(xy/maxf(xx,1.0),-1.1,1.1)
 var wide:float=hi.x-lo.x+1.0
 var tall:float=hi.y-lo.y+1.0-absf(tilt)*wide
 if wide<5.0 or tall<float(LEAST.get(key,.055))*h or dots.size()<wide*tall*.3:return []
 var cx:float=(lo.x+hi.x)*.5
 var size:float=minf(tall*.93,wide*1.35)
 if key=="hive":size=minf(size,h*.07)
 return [Vector2(cx,mid.y+tilt*(cx-mid.x)+tall*.5),tilt,wide*.5,size]

func draw(g,b:Dictionary,key:String,r:Rect2):
 if not panes.has(key) or float(b.get("hp",1.0))<=0.0:return
 var live:int=int(b.get("residents",0))
 if key!="hall" and live<=0:return
 if not r.intersects(Rect2(Vector2.ZERO,g.screen())):return
 var home:Dictionary=panes[key]
 var list:Array=home["list"]
 var span:Vector2=home["span"]
 var mask:Texture2D=home["mask"]
 var ratio:Vector2=r.size/span
 var view:=Transform2D(Vector2(ratio.x,0),Vector2(0,ratio.y),r.position)
 var unit:=Transform2D(Vector2(1.0/span.x,0),Vector2(0,1.0/span.y),Vector2.ZERO)
 var item:RID=g.get_canvas_item()
 var now:float=g.now
 var cast:int=mini(int(CAST.get(key,2 if live>2 else 1)),list.size())
 for slot in cast:
  var salt:int=hash(Vector2i(int(b.id),slot))
  var beat:float=(now+float((salt>>6)%997)*.037)/(10.0+float(salt%40)*.1)
  var epoch:int=floori(beat)
  var t:float=(beat-epoch)/.82
  if t>=1.0:continue
  var roll:int=hash(Vector3i(int(b.id),slot,epoch))
  # Slots own separate windows, so two figures never share one.
  var pane:Array=list[slot+cast*(roll%ceili(float(list.size()-slot)/cast))]
  var size:float=pane[3]
  if size*ratio.y<3.2:continue
  var way:float=1.0 if (roll>>10)%2==0 else -1.0
  var face:float=way
  var turn:=1.0
  var pace:=1.0
  var lean:=0.0
  var off:=-1.0
  match (roll>>12)%3:
   0: # Pace across, then back.
    off=lerpf(-1.0,1.0,clampf((t if t<.5 else 1.0-t)/.42,0.0,1.0))
    if t>.5:face=-way
   1: # Stop, face the glass, glance aside, walk on.
    var halt:float=float((roll>>16)%5)*.1-.2
    off=lerpf(-1.0,halt,smoothstep(0.0,.25,t))+(1.0-halt)*smoothstep(.75,1.0,t)
    turn=1.0-smoothstep(.25,.33,t)*(1.0-smoothstep(.67,.75,t))
    pace=turn
    var glance:float=smoothstep(.43,.48,t)*(1.0-smoothstep(.56,.61,t))
    if glance>0.0:
     turn=glance
     face=-way
   _: # Lean in from the side of the frame.
    var peek:float=smoothstep(.05,.22,t)*(1.0-smoothstep(.78,.95,t))*(.86+.14*sin(t*19.0))
    off=lerpf(-1.0,-.42,peek)
    lean=.22*peek*way
    turn=.5
    pace=0.0
  var fade:float=smoothstep(0.0,.1,t)*(1.0-smoothstep(.9,1.0,t))
  var shade:int=roundi(fade*(.76+.08*sin(now*.8+salt%11))*20.0)
  if shade<=0:continue
  var gait:float=now*5.2+salt%7
  var dx:float=off*way*(float(pane[2])+size*.3)
  var lift:float=(absf(sin(gait))*.03*pace+sin(now*1.4+salt%7)*.008)*size
  var sill:Vector2=pane[0]
  var foot:=sill+Vector2(dx,float(pane[1])*dx-lift)
  var body:=Transform2D(Vector2(size*face,0),Vector2((lean+sin(gait)*.025*pace)*size,-size),foot)
  var pose:PackedVector2Array=poses[roundi(turn*4.0)]
  var points:PackedVector2Array=(view*body)*pose
  var uvs:PackedVector2Array=(unit*body)*pose
  RenderingServer.canvas_item_add_triangle_array(item,mesh,points,shades[shade],uvs,PackedInt32Array(),PackedFloat32Array(),mask.get_rid())
