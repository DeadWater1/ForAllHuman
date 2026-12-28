extends RefCounted
# 工地随模拟时间推进。手动拆除只留下不可拾取的画面快照，不再占地。
const S=preload("res://structures.gd")
const LIFE:=1.16
const SOOT:=Color("191815")
const BRASS:=Color("e3af60")
const EDGE:=Color("bb8957")
const IRON:=Color("514536")
var falling:Array[Dictionary]=[]

func reset():
 falling.clear()

func _rand(id:int,i:int)->float:
 return float(hash(Vector2i(id,i))&65535)/65536.0

# src 在图集内，box 在以落脚点为原点的格子投影内。拆除时不保存屏幕坐标。
func _frame(g,b:Dictionary,k:String)->Dictionary:
 var s:Array=g.sizes[k]
 var wide:float=s[0]*g.bulk(b)
 var tex:Texture2D=g.art[k]
 var box:=S.bounds(tex,Vector2.ZERO,wide,s[2],s[1])
 var src:=Rect2(Vector2.ZERO,tex.get_size())
 if b.kind=="catapult":
  tex=g.fx.sling.atlas
  src=g.fx.sling.frame(g,b.id)
  box=g.fx.sling.bounds(g,Vector2.ZERO,1.0)
 return {"tex":tex,"src":src,"box":box}

func _course(progress:float,upgrade:bool)->float:
 return lerpf(.38 if upgrade else .09,1.0,smoothstep(.01,.91,progress)*.56+clampf(progress/.91,0,1)*.44)

func capture(g,ids:Array)->Array[Dictionary]:
 var pending:Array[Dictionary]=[]
 var screen:=Rect2(Vector2.ZERO,g.screen()).grow(5.0*g.zoom)
 for id:int in ids:
  if id==1 or not g.w.lots.has(id):continue
  var b:Dictionary=g.w.lots[id]
  if not screen.has_point(g.pt(g.mid(b.rect))):continue
  var shot:=_frame(g,b,g.facade(b))
  shot.id=id
  shot.lot=b.rect
  shot.low=S.rotates(b.kind)
  shot.light=ids.size()>40
  shot.t=-_rand(id,2)*.105 if ids.size()>1 else 0.0
  shot.tiles=g.w.tiles(b.rect)
  shot.progress=g.w.build_ratio(b)
  shot.upgrade=b.get("upgrading",false)
  pending.append(shot)
 return pending

func commit(w,shots:Array[Dictionary]):
 for shot in shots:
  if not w.lots.has(shot.id):falling.append(shot)

func _replaced(w,shot:Dictionary)->bool:
 for cell in shot.tiles:
  if w.occ[cell]!=0:return true
 return false

func advance(w,dt:float):
 for i in range(falling.size()-1,-1,-1):
  var shot:=falling[i]
  shot.t+=dt
  if shot.t>=LIFE or _replaced(w,shot):falling.remove_at(i)

func collect(g,items:Array,mask:Rect2):
 for shot in falling:
  var p:Vector2=g.pt(g.mid(shot.lot))
  if mask.has_point(p) and not _replaced(g.w,shot):
   items.append([p.y+g.zoom*.04,0,p,null,shot])

func _beam(g,a:Vector2,b:Vector2,w:float,alpha:float,edge:Color=EDGE):
 if alpha<.015 or a.distance_squared_to(b)<.2:return
 g.draw_line(a,b,Color(SOOT,alpha),w+1.65,true)
 g.draw_line(a,b,Color(IRON,alpha),w,true)
 var lip:=Vector2(-.24,-.42)*w
 g.draw_line(a+lip,b+lip,Color(edge,alpha*.93),maxf(.65,w*.38),true)

func _sparks(g,p:Vector2,z:float,clock:float,id:int,alpha:float,n:int):
 var cycle:=floori(clock)
 var t:=clock-cycle
 if t>.68 or alpha<.01:return
 var flame:=alpha*(1.0-smoothstep(.03,.36,t))
 g.haze(p,Vector2(.68,.53)*z,Color(1.75,.61,.13,flame))
 g.draw_circle(p,1.55,Color(1.9,1.56,.73,flame),true,-1,true)
 for i in n:
  var u:=t*(1.52+.73*_rand(id,i+11))
  if u>1.0:continue
  var v:=Vector2((_rand(cycle+id,i)-.5)*.62,.02-_rand(id,i+88)*.36)
  var at:=p+z*u*(v+Vector2(0,.53*u))
  var ray:=z*.074*(v+Vector2(0,1.06*u))
  g.draw_line(at,at+ray,Color(1.65,.76+.5*_rand(i,4),.32,alpha*(1-u*u)),1.3,true)

# 复用岸边木栈道的铆钉木板。每个施工平台只铺两块板。
func _deck(g,a:Vector2,b:Vector2,across:Vector2,alpha:float,index:int):
 if alpha<.02 or not g.fx.bank.art.has("kit"):return
 var side:Vector2=across
 var corners:=PackedVector2Array([a,b,b+side,a+side])
 var y:=float((index%6)*32+1)/256
 var uvs:=PackedVector2Array([Vector2(0,y),Vector2(.497,y),Vector2(.497,y+.24),Vector2(0,y+.24)])
 g.draw_polygon(corners,PackedColorArray([Color(1.36,1.21,1.06,alpha)]),uvs,g.fx.bank.art.kit)

func _decking(g,p:Vector2,left:Vector2,front:Vector2,alpha:float):
 var a:=p-front
 var b:=p-left
 var across:=(front+left)/7.0
 for j in 7:
  var step:=across*j
  _deck(g,a+step,b+step,across,alpha,j)

func _scaffold(g,points:Array,rise:float,z:float,alpha:float,front:bool,low:bool):
 if alpha<.02:return
 var lift:=Vector2.UP*rise
 var w:=clampf(z*.031,1.12,2.6)
 var bays:=1 if low or points[1].distance_to(points[2])<z*1.72 else 2
 var a:Vector2=points[0]
 for j in [1,2]:
  var b:Vector2=points[j]
  _beam(g,b,b+lift,w,alpha)
  var sections:=2 if not low and a.distance_to(b)>z*1.03 else 1
  if sections==2:_beam(g,(a+b)*.5,(a+b)*.5+lift,w*.74,alpha)
  for floor_id in bays:
   var step:=lift/bays
   var start:=a+step*floor_id
   var end:=b+step*floor_id
   for section in sections:
    var lo:=start.lerp(end,float(section)/sections)
    var hi:=start.lerp(end,float(section+1)/sections)
    if (floor_id+section)%2:lo+=step
    else:hi+=step
    _beam(g,lo,hi,w*.48,alpha*.87,Color("977453"))
   if not low:
    var across:Vector2=(points[3-j]-a).normalized()*z*.118
    _deck(g,start+step,end+step,across,alpha,j+floor_id)
   _beam(g,start+step,end+step,w*1.16,alpha)
   if not front or low:continue
   _beam(g,start+step+Vector2.UP*z*.088,end+step+Vector2.UP*z*.088,w*.37,alpha*.85)
   for nail in [start+step,end+step]:
    g.draw_circle(nail,w*.74,Color(SOOT,alpha))
    g.draw_circle(nail-Vector2(.4,.5),w*.43,Color(BRASS,alpha))
 _beam(g,a,a+lift,w*1.1,alpha)

func _crane(g,base:Vector2,head:Vector2,z:float,clock:float,alpha:float,side:float):
 if alpha<.02:return
 var w:=z*.041
 var hook:=head+Vector2(z*side*.46,-z*.087)
 var tail:=head+Vector2(-z*side*.13,0)
 var top:=head+Vector2.UP*z*.2
 var bolt:=head+Vector2.DOWN*z*.28
 _beam(g,base,top,w,alpha)
 _beam(g,bolt,hook,w*.72,alpha)
 _beam(g,tail,hook,w*.95,alpha)
 _beam(g,top,tail,.65,alpha)
 _beam(g,top,hook,.65,alpha)
 _beam(g,base+Vector2(-side*z*.14,z*.07),bolt,w*.7,alpha)
 for hub in [head,hook,base+Vector2.UP*z*.09]:
  g.draw_circle(hub,w*1.65,Color(SOOT,alpha),true,-1,true)
  g.draw_arc(hub,w*1.17,0,TAU,14,Color(BRASS,alpha),w*.44,true)
  g.draw_circle(hub,w*.42,Color(EDGE,alpha))
 var height:=maxf(z*.17,base.y-hook.y-z*.14)
 var q:=.5+.5*cos(clock*2.8)
 var load_at:=hook+Vector2(z*.026*sin(clock*5.6),lerpf(z*.16,height,q))
 _beam(g,hook,load_at,.55,alpha,Color("908471"))
 for dx in [-.082,.082]:_beam(g,load_at,load_at+Vector2(dx,.10)*z,.5,alpha)
 var tex:Texture2D=g.art.box0
 var box:=S.bounds(tex,load_at+Vector2(0,.105)*z,z*.235,.3,1.0)
 g.draw_texture_rect(tex,box,false,Color(1.27,1.14,.96,alpha))

func bar_height(g,b:Dictionary)->float:
 var low:=S.rotates(b.kind)
 var front:float=(b.rect.size.x+b.rect.size.y)*.295*(.45 if low else .402)
 var high:float=g.crown(g.facade(b))*g.bulk(b)
 if b.kind=="catapult":high=1.42
 return g.zoom*maxf(front+_height(low,high)+.10,high)

func _height(low:bool,high:float)->float:
 return .36 if low else clampf(high*.61,.34,1.23)

func construct(g,b:Dictionary,k:String,p:Vector2,tint:Color):
 var m:=_frame(g,b,k)
 var z:float=g.zoom
 var box:=Rect2(p+m.box.position*z,m.box.size*z)
 g.sprites.remember_frame(b.id,m.tex,box,m.src,Transform2D.IDENTITY)
 var t:float=g.w.build_ratio(b)
 var u:=_course(t,b.get("upgrading",false))
 var low:=S.rotates(b.kind)
 var id:int=b.id
 var clock:float=g.now+_rand(id,9)*13.0
 var release:=smoothstep(.8,1.0,t)
 var alpha:=1.0-release
 var span:=Vector2(b.rect.size)*(.45 if low else .402)
 var left:Vector2=g.proj(Vector2(-span.x,span.y))*z
 var front:Vector2=g.proj(span)*z
 var lift:=_height(low,-m.box.position.y)
 var rise:=z*lift*(.22+.78*smoothstep(.0,.59,t))*(1.0-.65*release)
 if not low:_decking(g,p,left,front,1.0-smoothstep(.29,.65,t))
 _scaffold(g,[p-front,p+left,p-left],rise,z,alpha*.81,false,low)
 # 先铺木料、铁件和地基，再把各跨依次装到位。各跨收口时回到原图像素。
 var broad:=minf(box.size.x,z*span.x*2.55)
 var stock:Texture2D=g.fx.ruins.tex["debris"+str(id%2)]
 var base:=S.bounds(stock,p,broad,.5,1.0)
 g.draw_texture_rect(stock,base,false,Color(.83,.75,.64,1.0-smoothstep(.18,.53,t)))
 var coat:=Color("686760").lerp(Color.WHITE,smoothstep(.2,.99,t))*tint
 var cols:=3 if low else 6
 for j in cols:
  var edge:=_lip(id,j,u)
  var local:=Rect2(float(j)/cols,edge,1.0/cols,1.0-edge)
  var target:=Rect2(box.position+box.size*local.position,box.size*local.size)
  var source:=Rect2(m.src.position+m.src.size*local.position,m.src.size*local.size)
  g.draw_texture_rect_region(m.tex,target,source,coat)
 _scaffold(g,[p+front,p+left,p-left],rise,z,alpha,true,low)
 if not low and b.rect.size.x>1:
  var side:float=1 if id%2 else -1
  var foot:Vector2=p+left*side
  var high:=maxf(rise+.12*z,minf(z*1.96,p.y-box.position.y)*(.25+.74*smoothstep(.02,.58,t)))
  _crane(g,foot,foot+Vector2.UP*high,z,clock,alpha*smoothstep(.02,.18,t),side)
 var at:=p+front.lerp(left if int(clock*1.35)%2 else -left,.25+.48*_rand(id,floori(clock*1.35)))
 at.y-=rise
 _sparks(g,at,z,clock*1.35,id,alpha,4 if low else 9)
 if low or alpha<.02:return
 for j in 3:
  var f:=fposmod(clock*.84+j*.333,1.0)
  var wind:=Vector2(-.23*f,-.37*f)*z
  var mist:=p+front*.5+wind+left*(j-1)*.65
  g.fx.vapour.puff(g,mist,Vector2(.78,.54)*z*(.45+f),f*.27,Color(1.28,1.14,.94,sin(f*PI)*alpha*.46),j+1,3.0*f)

func _lip(id:int,j:int,u:float)->float:
 return 1.0-clampf(u+(_rand(id,j)-.5)*minf(.142,minf(u,1-u)),0,1)

# 破口在相邻片之间共享。外沿和施工的上沿固定，避免从未建好的楼层掉下碎块。
func _corner(id:int,x:int,y:int,n:int,rows:int,edge:float)->Vector2:
 var num:=y*32+x
 var dx:=.54*(_rand(id,num)-.5) if x>0 and x<n else 0.0
 var dy:=.48*(_rand(id,num+411)-.5) if y>0 and y<rows else 0.0
 return Vector2((x+dx)/n,lerpf(edge,1.0,(y+dy)/rows))

func collapse(g,m:Dictionary,p:Vector2):
 var z:float=g.zoom
 var t:=maxf(m.t/LIFE,0.0)
 var id:int=m.id
 var box:=Rect2(p+m.box.position*z,m.box.size*z)
 var width:=minf(box.size.x,z*(m.lot.size.x+m.lot.size.y)*.54)
 var u:=_course(m.progress,m.upgrade)
 var flat:bool=m.low or m.light
 var strength:=1.0-smoothstep(.52,.98,t)
 g.haze(p,Vector2(1.32,.67)*width,Color(.07,.05,.04,strength))
 var pile:Texture2D=g.fx.ruins.tex["debris"+str(id%2)]
 var debris:=S.bounds(pile,p,width*(.6+.56*smoothstep(.0,.48,t)),.52,1)
 g.draw_texture_rect(pile,debris,false,Color(.93,.85,.69,strength*smoothstep(.06,.31,t)))
 if m.progress<1 and t<.4:
  var span:=Vector2(m.lot.size)*(.45 if m.low else .402)
  var left:Vector2=g.proj(Vector2(-span.x,span.y))*z
  var front:Vector2=g.proj(span)*z
  var fade:=(1.0-smoothstep(.0,.36,t))*(1.0-smoothstep(.8,1.0,m.progress))
  var height:=z*_height(m.low,-m.box.position.y)*(.22+.78*smoothstep(.0,.59,m.progress))*fade
  if not m.low:_decking(g,p,left,front,fade*(1.0-smoothstep(.29,.65,m.progress)))
  _scaffold(g,[p-front,p+left,p-left],height,z,fade*.81,false,m.low)
  _scaffold(g,[p+front,p+left,p-left],height,z,fade,true,m.low)
 if t<.68:
  var cols:=3 if flat and (m.low or m.progress>=1.0) else 6
  var rows:=2 if flat or u<.5 else 4
  var tex_size:Vector2=m.tex.get_size()
  for y in range(rows-1,-1,-1):
   for x in cols:
    var index:=y*cols+x
    var noise:=_rand(id,index+144)
    var f:=clampf((t-.06*noise-.06*(1.0-float(y)/rows))/.48,0,1)
    if f>=1:continue
    var edge:=_lip(id,x,u)
    var poly:=PackedVector2Array()
    var uv:=PackedVector2Array()
    for delta in [Vector2i.ZERO,Vector2i.RIGHT,Vector2i.ONE,Vector2i.DOWN]:
     var xy:=_corner(id,x+delta.x,y+delta.y,cols,rows,edge)
     poly.append(box.position+box.size*xy)
     uv.append((m.src.position+m.src.size*xy)/tex_size)
    var pivot:Vector2=(poly[0]+poly[2])*.5
    var hit:=clampf(f*(1.15+noise*.57),0,1)
    var sink:=hit*hit
    var twist:=(_rand(id,index+110)-.5)*1.67*f
    var target:=p+Vector2((pivot.x-p.x)*.89+(noise-.5)*width*.34,(_rand(id,index+89)-.5)*width*.29)
    var to:=pivot.lerp(target,sink)+Vector2(0,-sin(f*PI)*.035*z)
    var scale:=Vector2(1.0-.23*sink,1.0-.65*sink)
    for j in 4:poly[j]=to+((poly[j]-pivot)*scale).rotated(twist)
    var col:=Color.WHITE.lerp(Color("736456"),minf(.99,1-u+sink))
    col.a=1.0-smoothstep(.61,1.0,f)
    g.draw_polygon(poly,PackedColorArray([col]),uv,m.tex)
 if t<.36:_sparks(g,p+Vector2(width*.13,-z*.12),z,t*2.2,id,1,5 if flat else 12)
 for j in (4 if flat else 11):
  var v:=_rand(id,j+200)
  var f:=clampf((t-v*.22)/.78,0,1)
  if f<=0 or f>=1:continue
  var sign_x:=1.0 if j%2 else -1.0
  var at:=p+Vector2(sign_x*(.07+v*.36+f*.24)-.12*f,(_rand(id,j)-.44)*.22-f*.29)*width
  var size:=Vector2(.95,.74)*(.32+f*.94)*width
  var tone:=Color("806e5a").lerp(Color("f4e3c6"),v)
  tone.a=.9*smoothstep(0,.18,f)*(1-smoothstep(.26,1.0,f))
  g.fx.vapour.puff(g,at,size,sign_x*f*.52,tone,j%6,f*3)
 for j in (5 if flat else 16):
  var f:=clampf((t-.09-_rand(id,j+97)*.23)/.53,0,1)
  if f<=0 or f>=1:continue
  var d:=Vector2((_rand(id,j+116)-.5)*1.6,(_rand(id,j)-.5)*.47)
  var pos:=p+width*Vector2(d.x*(.21+f*.67),d.y*f-sin(PI*f)*(.06+.24*_rand(id,j+122)))
  var tip:=pos+Vector2.from_angle(f*(j+2))*z*.067
  g.draw_line(pos,tip,Color(EDGE if j%4==0 else SOOT,1.0-smoothstep(.7,1.0,f)),z*.028,true)
