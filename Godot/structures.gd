extends RefCounted
# The same sprite resolution, projection and silhouette are used by previews,
# placed buildings and the palette. No simulation state is retained here.
const SEGMENTS={"wall":"join_","stone_wall":"stone_join_"}
const JOINTS=[3,12,5,6,9,10,7,11,13,14,15]
const GATES=["gate","stone_gate"]
const MASONRY=["stone_wall","stone_gate"]
const MATERIALS={"food":"食物","wood":"木材","stone":"石头","iron":"钢铁","coal":"煤炭"}

static func connects(kind:String,turn:int,side:int)->bool:
 return SEGMENTS.has(kind) or (kind in GATES and turn==side/2)

static func masonry(kind:String)->bool:
 return kind in MASONRY

# Everything besides geometry that can invalidate a cached preview.
static func stock(w)->Array:
 var sites:int=0
 for b:Dictionary in w.lots.values():
  if w.building(b):sites+=1
 var research:Array=[]
 for lab:String in w.LABS:
  research.append(w.topic_for(lab))
  research.append(w.progress_for(lab))
 return [w.cash,w.available,w.food,w.wood,w.stone,w.iron,w.coal,w.power_used,w.power_cap,w.food_cap,w.power_left(),research,w.unlocked.keys(),sites]

static func lacking(w,need:Dictionary,count:int=1)->String:
 for key:String in need:
  var amount:int=int(need[key])*count
  var own:int=int(w.get(key))
  if amount>own:return "%s不足，还差 %d"%["可用食物" if key=="food" else MATERIALS.get(key,key),amount-own]
 return ""

# With w given, each entry also shows the current stock.
static func bill(need:Dictionary,count:int=1,w=null)->String:
 var text:=""
 for key:String in need:
  var amount:int=int(need[key])*count
  if amount<=0:continue
  text+="  ·  %s %d"%["占粮" if key=="food" else MATERIALS.get(key,key),amount]
  if w!=null:text+=" / %d"%int(w.get(key))
 return text

static func rotates(kind:String)->bool:
 return SEGMENTS.has(kind) or kind in GATES

static func joint(mask:int,axis:int)->int:
 if mask==0:return 12 if axis else 3
 if mask<4:return 3
 if not (mask&3):return 12
 return mask

static func key(kind:String,turn:int,links:int=0,tile:int=-1)->String:
 if SEGMENTS.has(kind):return SEGMENTS[kind]+str(joint(links,turn))
 if kind=="house" and tile>=0:return "row"+str(absi(hash(tile+998))%12)
 return kind+("B" if turn else "")

static func bounds(tex:Texture2D,p:Vector2,width:float,anchor:float,ratio:float)->Rect2:
 var height:=width*tex.get_height()/tex.get_width()*ratio
 return Rect2(p-Vector2(.5*width,anchor*height),Vector2(width,height))

var silhouettes:Dictionary={}
var visible:Array=[]

func register(tex:Texture2D):
 var mask:=BitMap.new()
 mask.create_from_image_alpha(tex.get_image(),.28)
 silhouettes[tex]=mask

func remember(id:int,tex:Texture2D,rect:Rect2):
 visible.append([id,rect,silhouettes[tex]])

func remember_frame(id:int,tex:Texture2D,rect:Rect2,src:Rect2,xform:Transform2D):
 visible.append([id,rect,silhouettes[tex],xform.affine_inverse(),src])

func pick(point:Vector2,lots:Dictionary)->int:
 # Entries follow painter's order. Look through transparent pixels.
 for j in range(visible.size()-1,-1,-1):
  var item:Array=visible[j]
  var rect:Rect2=item[1]
  var coord:Vector2=item[3]*point if item.size()>3 else point
  if not rect.has_point(coord) or not lots.has(item[0]):continue
  var mask:BitMap=item[2]
  var uv:Vector2=(coord-rect.position)/rect.size
  var pixel:Vector2=item[4].position+uv*item[4].size if item.size()>3 else uv*Vector2(mask.get_size())
  if mask.get_bitv(Vector2i(pixel)):return item[0]
 return 0
