extends Node2D
const W=preload("res://world.gd")
const T=W.TYPES
const UI=preload("res://hud.gd")
const TOOLS=["wall","gate","tower","house","farm","lumber","stone","iron","coal","catapult",
 "stone_house","stone_wall","stone_gate","market","generator","plant","lab","engineering","hive","machine","tesla","warehouse","relay","remove"]
const POWERED=["generator","plant","lab","engineering","machine","tesla","relay"]
const TRADE_BATCH=5
const ORES:Array[String]=["","石矿","铁矿","煤矿"]
const MIN_ZOOM=34.0
const MAX_ZOOM=76.0
const DEFAULT_ZOOM=52.0
# 边缘平移感应带宽；最外侧 EDGE_RIM 内忽略面板空白，贴边面板不会封死整个方向。
const EDGE_BAND=14.0
const EDGE_RIM=4.0
const UNIT_SCALE=.83
const PALETTE=[Color("d2cdc4"),Color("c4cbd0"),Color("d8cbb8"),Color("c2cec7"),Color("b9ada1"),Color("cdc0b0"),Color("dcdad2"),Color("c9bbb0")]
var wave:int:
 get:return w.wave
var previous_zoom:=DEFAULT_ZOOM
var combat:Texture2D
var tracking:=-1
const Structures=W.Structures
var sprites:=Structures.new()
var w:=W.new()
var hud=UI.new()
var chronicle=preload("res://chronicle.gd").new()
var frontier=preload("res://fx/frontier.gd").new()
var fiends=preload("res://fx/fiends.gd").new()
var expedition=preload("res://expedition.gd").new()
var fx:=preload("res://fx/scene_effects.gd").new()
var citizens:=preload("res://citizens.gd").new()
var veil:=preload("res://fx/veil.gd").new()
var art:Dictionary={}
var sizes:Dictionary
var ground:Array=[]
var glow:Texture2D
var walking:Texture2D
var center:=Vector2(96,93)
var zoom:=DEFAULT_ZOOM
var turn:=0
var tool:=""
var grid:=false
var debug:=false
var phase:="plan"
var remaining:=0.0
var paused:=false
var speed:=1
var carry:=0.0
var ms:=0.0
var tip:=""
var tip_time:=0.0
# 新开随机生存后，待界面空闲时提示一次下波日期。
var briefing:=false
var selected:=0
# 仅多选时非空：id -> true，此时 selected 为 0。
var group:Dictionary={}
var picker:=preload("res://selection.gd").new()
var dragging:=false
# 仅由无按键的真实鼠标移动置位；失焦、出窗、按键、弹窗、缩放窗口后需再次移动。
var edge_ready:=false
var edge_window:=Vector2i.ZERO
var stroke:=false
var draft=preload("res://rampart.gd").new()
var plan=preload("res://blueprint.gd").new()
var hover:Vector2i
var now:=0.0
var capture:=""
var saved_layout:Array=[]
var saved_state:Dictionary={}
var death_count:=0
var follow:=false
var action_log:Array=[]
var bench:=false
var visible_agents:=0
var visible_patrols:=0
var snap_count:=0
# 上一帧的研究项目，用于在解锁瞬间提示一次。

func _ready():
 texture_filter=CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
 sizes=JSON.parse_string(FileAccess.get_file_as_string("res://art/meta.json"))
 # 视觉缩放0.6.2
 for key:String in sizes:
  if key=="hive":continue
  var dim:Array=sizes[key]
  var seam:bool="gate" in key
  var broad:float=float(dim[0])*(1.0 if seam else .9)
  var ratio:float=float(dim[1])*(.94 if seam else 1.0)
  sizes[key]=[broad,ratio,float(dim[2])]
 for prefix in Structures.SEGMENTS.values():
  for mask in Structures.JOINTS:sizes[prefix+str(mask)]=[1.2,.94,.74]
 for k in sizes:
  art[k]=fx.portrait(k)
  fit_home(k)
  art["s"+k]=fx.shadow(k)
 for k in ["slab0","slab1","slab2","slab3","box0","lantern"]:
  art[k]=load("res://art/"+k+".webp")
 walking=load("res://art/walk.png")
 combat=load("res://art/combat.png")
 var im:=Image.create(96,96,false,Image.FORMAT_RGBA8)
 for y in 96:
  for x in 96:im.set_pixel(x,y,Color(1,1,1,pow(maxf(0,1-Vector2(x-47.5,y-47.5).length()/48),2)))
 glow=ImageTexture.create_from_image(im)
 fx.setup(self)
 veil.setup(self)
 fiends.setup()
 hud.setup(self)
 add_child(hud)
 expedition.setup(self)
 add_child(expedition)
 # 首屏背景只初始化一次随机地图；命名或读档后才开始计时。
 w.city_name=""
 w.scenario_seed=randi_range(1,expedition.MAX_SEED)
 w.biome=randi_range(0,expedition.BIOMES.size()-1)
 reset(4)
 expedition.open(true)
 for arg in OS.get_cmdline_user_args():
  if arg.begins_with("--shot="):capture=arg.substr(7)
  if arg=="--circles":debug=true
  if arg.begins_with("--time="):now=arg.substr(7).to_float()
  if arg=="--close":zoom=MAX_ZOOM;center=Vector2(96,96)
  if arg=="--smoke":
   print("FTH_SMOKE ",w.lots.size()," ",w.land.size()," ",walking.get_size())
   get_tree().quit()
 if not capture.is_empty() and now==0:now=4.5
 fx.advance(self,now)
 veil.advance(self)

func reset(mode:int):
 hud.menu=false
 expedition.dismiss()
 sprites.visible.clear()
 clear_selection();draft.cancel();plan.reset()
 w.setup(mode,wave)
 saved_state={}
 fx.reset(self)
 citizens.reset()
 veil.reset()
 fiends.reset()
 frontier.reset(self)
 phase="plan";paused=false;tool="";selected=0;turn=0;grid=false;carry=0;speed=1;death_count=0;now=0
 stroke=false;dragging=false;follow=false;tip="";tip_time=0;action_log.clear()
 briefing=true
 home();queue_redraw()

func home():
 hud.minimap.cancel()
 center=Vector2(96,96)
 zoom=DEFAULT_ZOOM;previous_zoom=zoom;follow=false

func change_zoom(value:float,pivot:Vector2):
 var anchor:=ground_at(pivot)
 zoom=clampf(value,MIN_ZOOM,MAX_ZOOM)
 center+=anchor-ground_at(pivot)

func unit_pos(i:int)->Vector2:
 var f:=clampf(carry*20,0,1)
 return Vector2(lerpf(w.last_units[i],w.units[i],f),lerpf(w.last_units[i+1],w.units[i+1],f))

# 住宅密排0.6.7：[可见宽度(格), 高度系数]，占地仍为2×2。
const HOME_FIT:Dictionary={"house":[1.54,.935],"stone_house":[1.73,.955]}

# 按贴图不透明部分换算宽度，透明边不计入；所有绘制统一读取 sizes。
func fit_home(k:String):
 var kind:String="house" if k.begins_with("row") else "stone_house" if k.begins_with("stone_house") else k
 if not HOME_FIT.has(kind):return
 var fit:Array=HOME_FIT[kind]
 var dim:Array=sizes[k]
 var tex:Texture2D=art[k]
 sizes[k]=[float(fit[0])/home_fill(tex),float(dim[1])*float(fit[1]),float(dim[2])]

func home_fill(tex:Texture2D)->float:
 var im:Image=tex.get_image()
 if im==null or im.is_empty():return 1.0
 if im.is_compressed():
  im=im.duplicate() as Image
  if im.decompress()!=OK:return 1.0
 var cols:int=im.get_width()
 var low:int=cols
 var high:int=-1
 for y:int in range(0,im.get_height(),2):
  var x:int=0
  while x<low and im.get_pixel(x,y).a<.5:x+=1
  low=x
  x=cols-1
  while x>high and im.get_pixel(x,y).a<.5:x-=1
  high=x
 if high<low:return 1.0
 return clampf(float(high-low+1)/float(cols),.6,1.0)

func screen()->Vector2:return get_viewport_rect().size
func proj(v:Vector2)->Vector2:return Vector2((v.x-v.y)*.5,(v.x+v.y)*.295)
func inv(v:Vector2)->Vector2:return Vector2(v.y/.59+v.x,v.y/.59-v.x)
func pt(v:Vector2)->Vector2:return screen()*.5+zoom*proj(v-center)
func ground_at(s:Vector2)->Vector2:return center+inv((s-screen()*.5)/zoom)
func pointer()->Vector2:
 return Vector2(-500,-500) if expedition.visible or capture!="" else get_global_mouse_position()

# 纯函数，可单独测试：返回屏幕方向，越靠边越长，长度不超过 1，带外或窗外为零。
static func edge_vector(point:Vector2,view:Vector2,band:float=EDGE_BAND)->Vector2:
 if band<=0.0 or not Rect2(Vector2.ZERO,view).has_point(point):return Vector2.ZERO
 var far:Vector2=view-point
 var push:Vector2=Vector2(
  smoothstep(0.0,band,band-far.x)-smoothstep(0.0,band,band-point.x),
  smoothstep(0.0,band,band-far.y)-smoothstep(0.0,band,band-point.y))
 return push.limit_length(1.0)

# 当前帧的边缘平移方向。截图或弹窗时 pointer() 在窗外，结果恒为零。
func edge_drift()->Vector2:
 if not edge_ready or DisplayServer.get_name()=="headless":return Vector2.ZERO
 var window:Window=get_window()
 var held:int=Input.get_mouse_button_mask()
 var busy:bool=dragging or stroke or picker.pressed or held!=0
 if busy or expedition.visible or phase in ["win","loss"] or not window.has_focus() or window.size!=edge_window:
  edge_window=window.size
  edge_ready=false
  return Vector2.ZERO
 var view:Vector2=screen()
 var point:Vector2=pointer()
 var push:Vector2=edge_vector(point,view)
 if push==Vector2.ZERO:return push
 var id:String=hud.hit(point)
 if id!="":return Vector2.ZERO
 var inner:Rect2=Rect2(Vector2.ZERO,view).grow(-EDGE_RIM)
 if inner.has_point(point) and over_hud(point):return Vector2.ZERO
 return push

func focus_cell(point:Vector2=pointer())->Vector2i:
 var v:=ground_at(point)
 if tool!="":v-=(Vector2(W.shape(tool,turn))-Vector2.ONE)/2
 return Vector2i(v.floor())

# Pick the frontmost opaque sprite so a roof or a parapet can be clicked
# directly. Empty pixels fall back to the footprint on the ground.
func pick(point:Vector2)->int:
 var id:=sprites.pick(point,w.lots)
 if id:return id
 var at:=Vector2i(ground_at(point).floor())
 return w.occ[W.idx(at)] if Rect2i(0,0,W.N,W.N).has_point(at) else 0

# 空闲指针下的露天矿名；界面、建筑遮挡与任何操作中均为空。
func ore_name(point:Vector2,covered:int)->String:
 if covered!=0 or tool!="" or debug or dragging or stroke or picker.busy() or expedition.visible or not editable():return ""
 if not Rect2(Vector2.ZERO,screen()).has_point(point) or over_hud(point):return ""
 var at:Vector2i=Vector2i(ground_at(point).floor())
 if not Rect2i(0,0,W.N,W.N).has_point(at):return ""
 var i:int=W.idx(at)
 if w.occ[i]!=0:return ""
 var kind:int=w.ore[i]
 return ORES[kind] if kind>0 and kind<ORES.size() else ""

# 零星接敌独立于远征波次。战前快照保留尚未受惊的个体和准确时钟。
func encounter():
 if not w.disturbed():return
 var state:=w.save_state()
 if not w.begin_skirmish():return
 saved_layout=w.changes.duplicate(true)
 saved_state=state
 phase="fight";carry=0;tracking=-1
 notify("城郊遇袭")

func start():
 if phase!="plan" or not w.has_raid():return
 saved_layout=w.changes.duplicate(true)
 saved_state=w.save_state()
 # 重试点保留改期前的日程。
 var known:bool=w.warned()
 w.call_raid()
 phase="ready";remaining=W.Campaign.READY;tool="";clear_selection();abort_stroke();paused=false;speed=1
 hud.minimap.cancel()
 center=Vector2(96,96).lerp(Vector2(w.front.get_center()),.12)
 tip_time=0;follow=false;tracking=-1
 if not known:herald()

# Stock and cycle progress at the moment the battle was started.
func opening_stock()->Dictionary:
 if saved_state.is_empty():return {}
 var made:Dictionary={}
 var old_lots:Dictionary=saved_state.lots
 for id:int in old_lots:
  var b:Dictionary=old_lots[id]
  if W.OUTPUT.has(b.kind):made[str(id)]=b.made
 return {"cash":saved_state.cash,"food":saved_state.get("food",0),"wood":saved_state.wood,"stone":saved_state.stone,"progress":made}

func retry():
 var state:Dictionary=saved_state
 reset(w.map_mode)
 briefing=false
 if not state.is_empty():
  w.load_state(state)
  saved_state=state
  death_count=w.deaths.size()
  if w.map_mode==4:paused=true
 notify("已恢复迎战时的状态 · 已暂停" if paused else "已恢复开战前的布局")

func notify(message:String):
 tip=message;tip_time=2.0

# 开局由右上角持续预报。击退后短暂提示整备信息。
func remind(lead:String=""):
 if not w.has_raid():
  notify("末波已击退 · 坚守至第%d天结束"%W.Campaign.DAYS)
  return
 notify("%s第%d波 · %s · %d 只来袭"%[lead,w.round_id+1,w.raid_label(),w.round_count()])
 tip_time=0.0 if lead=="" else 3.0

# 来袭方向揭晓时提示一次。
func herald():
 notify("敌袭预警 · %s · %s"%[w.raid_label(),w.round_title()])
 tip_time=4.0

# 波间整备：保留城镇，仅清空战斗表现，并把重试点移到本次布防开始。
func advance_round():
 if w.skirmish:
  w.next_round()
  fiends.reset()
  phase="plan";carry=0;follow=false;tracking=-1
  return
 picker.cancel();draft.cancel();plan.reset()
 var downed:int=w.slain()
 w.next_round()
 if w.has_raid():
  saved_layout=w.changes.duplicate(true)
  saved_state=w.save_state()
 fx.reset(self);sprites.visible.clear()
 fiends.reset()
 phase="plan";remaining=0;carry=0;speed=1;paused=false
 stroke=false;dragging=false;follow=false;tracking=-1
 death_count=w.deaths.size()
 if w.warned():herald()
 else:remind("击退 %d 只  ·  "%downed)

# 标出本轮每个来袭区、朝城一侧的进攻边和推进箭头。
func draw_fronts(canvas:CanvasItem=self):
 if not w.warned():return
 for area:Rect2i in w.round_fronts():
  diamond(area,Color("db763e30"),Color("f3ac68c0"),1.8,canvas)
  var half:Vector2=Vector2(area.size)*.5
  var middle:Vector2=Vector2(area.position)+half
  var to_town:Vector2=Vector2(96,96)-middle
  var ahead:Vector2=Vector2(0,signf(to_town.y))
  if absf(to_town.x)>absf(to_town.y):ahead=Vector2(signf(to_town.x),0)
  var side:Vector2=Vector2(-ahead.y,ahead.x)
  var edge:Vector2=middle+ahead*absf(half.dot(ahead))
  var span:Vector2=side*absf(half.dot(side))
  canvas.draw_line(pt(edge-span),pt(edge+span),Color("ffb066e0"),3,true)
  for j:float in [-.64,0.0,.64]:
   var point:Vector2=edge+span*j+ahead*2.2
   var back:Vector2=point-ahead*1.2
   canvas.draw_polyline(PackedVector2Array([pt(back+side*.9),pt(point),pt(back-side*.9)]),Color("ffc685e0"),2.5,true)

func warning(canvas:CanvasItem=self):
 if phase in ["plan","ready"] or w.skirmish:draw_fronts(canvas)

func finish():
 if not w.lost and not w.survived():return
 if not w.lost:w.clock=W.Campaign.DEADLINE
 draft.cancel()
 phase="loss" if w.lost else "win"
 # 结算画面不保留普通残骸；市政厅不进入 rubble，不受影响。
 w.clear_rubble(Rect2i(0,0,W.N,W.N))
 sprites.visible.clear()
 stroke=false;tool="";follow=false;clear_selection()
 var data:={"map":w.seed_id,"mode":w.map_mode,"build":saved_layout,"edits":w.changes.slice(saved_layout.size()),"commands":action_log,"wave":w.total,"ticks":w.tick,"result":phase,"clock":w.clock,"round":mini(w.round_id+1,W.Campaign.ROUNDS),"slain":w.total_slain(),"damage":w.combat_log,"losses":w.deaths,"opening":opening_stock()}
 if capture.is_empty() and DisplayServer.get_name()!="headless":
  var fp:=FileAccess.open("user://last_battle.json",FileAccess.WRITE)
  if fp:fp.store_string(JSON.stringify(data))

func _process(dt:float):
 var old_time:=now
 snap_count+=1
 if capture!="" and snap_count==5:
  get_viewport().get_texture().get_image().save_png(capture);get_tree().quit()
 if hud.menu:
  hud.queue_redraw()
  return
 if not expedition.visible:fx.sites.advance(w,dt)
 tip_time-=dt
 if briefing and tip_time<=0.0 and not expedition.visible:
  briefing=false
  if phase=="plan":remind()
 var v:=Vector2(Input.get_axis("ui_left","ui_right"),Input.get_axis("ui_up","ui_down"))
 v.x+=int(Input.is_key_pressed(KEY_D))-int(Input.is_key_pressed(KEY_A))
 v.y+=int(Input.is_key_pressed(KEY_S))-int(Input.is_key_pressed(KEY_W))
 # 键盘优先，不与边缘平移叠加；dt 为真实时间，除以 zoom 保持屏幕速度恒定。
 v=v.normalized() if v!=Vector2.ZERO else edge_drift()
 if v!=Vector2.ZERO and not expedition.visible:
  center+=inv(v)*dt*570/zoom;follow=false
 # 其他镜头操作优先，立即终止小地图定位。
 if v!=Vector2.ZERO or dragging or follow or expedition.visible:hud.minimap.cancel()
 center=hud.minimap.glide(center,dt)
 center=center.clamp(Vector2.ZERO,Vector2(192,192))
 # 备战时间已用尽（重试或读档）：暂停等待迎战，不再生产。
 if phase=="plan" and w.has_raid() and w.next_wave_in<=0.0:paused=true
 if not expedition.visible and not paused and not phase in ["win","loss"] and capture.is_empty():
  now+=dt*speed
  if phase=="plan" and dt>0.0:encounter()
  # Battle time is produced by w.step(), one simulation step at a time.
  var was_ready:bool=phase=="ready"
  if phase in ["plan","ready"]:
   # 截到倒数与开战的准确时刻，帧长和倍速不影响预告钟点。
   var span:float=minf(dt*speed,W.Campaign.DEADLINE-w.clock)
   if was_ready:span=minf(span,remaining)
   elif w.map_mode==4:span=minf(span,w.next_wave_in)
   var known:bool=w.warned()
   w.produce(span)
   if w.survived():finish()
   elif was_ready:remaining-=span
   elif w.map_mode==4:
    if w.next_wave_in<=0.0:start()
    elif not known and w.warned():herald()
  if was_ready and phase=="ready":
   if remaining<=0:
    phase="fight";w.deploy(wave);carry=0
    if w.map_mode==4 and w.total==0:
     phase="plan";w.next_wave_in=W.Campaign.WARN
     notify("来袭生成失败，请检查出生区与原生模块")
  elif phase=="fight":
   carry+=minf(dt,.2)*speed
   while carry>=.05:
    var begin:=Time.get_ticks_usec()
    var infected_before:int=w.infected
    var alerted:=w.warned() if w.skirmish else w.next_alert()
    w.step();carry-=.05
    ms=(Time.get_ticks_usec()-begin)*.001
    if w.deaths.size()>death_count:
     death_count=w.deaths.size()
     notify(loss_tip(w.infected-infected_before))
     sprites.visible.clear()
     if not w.lots.has(selected):selected=0
    # 同一仿真步内，市政厅沦陷优先于百日胜利。前波残敌不阻塞后续日程。
    if w.lost or w.survived():
     finish()
     break
    if w.skirmish:
     if w.has_raid() and w.clock>=w.raid_at-W.CYCLE_SLACK:
      w.deploy(wave)
      notify("第%d波 · %s"%[w.round_id+1,w.round_title()])
     elif w.wave_cleared() and (not w.has_raid() or w.next_wave_in>0):
      advance_round()
      break
     elif not alerted and w.warned():herald()
    elif w.reinforcement_due():
     w.reinforce()
     notify("第%d波 · %s"%[w.round_id+1,w.round_title()])
    elif w.wave_cleared() and (w.last_round() or w.calendar[w.round_id+1]-w.clock>W.Campaign.READY):
     advance_round()
     break
    elif not alerted and w.next_alert():
     notify("敌袭预警 · %s · %s"%[W.Campaign.label(w.calendar[w.round_id+1]),W.Campaign.title(w.scenario_seed,w.round_id+1)])
 if follow and phase=="fight" and not paused:
  if tracking<0 or w.units[tracking+3]<=0 or not veil.sees(self,unit_pos(tracking)):
   tracking=-1
   var best:=-1.0
   for i in range(0,w.units.size(),W.STRIDE):
    if w.units[i+3]>0 and w.units[i+1]>best and veil.sees(self,unit_pos(i)):
     best=w.units[i+1];tracking=i
  if tracking>=0:center=center.lerp(unit_pos(tracking),1-exp(-6*dt))
 hover=focus_cell()
 watch_study()
 picker.prune(self)
 veil.advance(self)
 fx.advance(self,now-old_time)
 citizens.advance(self,now-old_time)
 queue_redraw()

func editable()->bool:return phase in ["plan","ready","fight"]

# 完工、启用、满员且无故障。
func operating(b:Dictionary)->bool:
 if w.building(b) or b.get("disabled",false) or not b.get("staffed",true):return false
 return w.status(b)==""

# 已占电力含在建预留；可用为负表示缺电。
func power_booked()->int:
 return int(w.power_demand)

func power_spare()->int:
 return int(w.power_cap)-power_booked()

# 农场当前提供的固定容量；在建、停工、缺工时为 0。
func farm_supply(b:Dictionary)->int:
 if b.kind!="farm" or not operating(b):return 0
 return int(w.output_amount("farm",b.rect))

func home_food(b:Dictionary)->int:
 return int(w.food_held(b)) if w.HOMES.has(b.kind) else 0

func labs_online(lab:String)->int:
 var count:int=0
 for b:Dictionary in w.lots.values():
  if b.kind==lab and operating(b):count+=1
 return count

func tech_done(kinds:Array=W.TECH_PRICE.keys())->bool:
 for kind:String in kinds:
  if not w.is_unlocked(kind):return false
 return true

func lab_line(lab:String)->String:
 var topic:String=w.topic_for(lab)
 if topic=="":
  return "本中心项目已全部解锁" if tech_done(W.LAB_TOPICS[lab]) else "尚未选择研究项目"
 var progress:int=w.progress_for(lab)
 if labs_online(lab)==0:return "%s停研  ·  进度保留 %d%%"%[T[topic][0],progress]
 var left:int=maxi(0,ceili(float(W.TECH_SECONDS[topic])-w.elapsed_for(lab)-W.CYCLE_SLACK))
 return "研究%s %d%%  ·  剩余 %d 秒"%[T[topic][0],progress,left]

# 仅供面板说明与置灰；能否开题以 w.start_research 的结果为准。
func study_problem(b:Dictionary,kind:String)->String:
 var title:String=T[kind][0]
 if w.is_unlocked(kind):return title+"已解锁，可直接建造"
 var topic:String=w.topic_for(b.kind)
 if topic==kind:return lab_line(b.kind)
 if topic!="":return "正在研究%s，完成后再选"%T[topic][0]
 if w.building(b):return "研究中心施工中，完工后可研究"
 if not operating(b):return "研究中心%s，恢复运行后可研究"%lot_state(b)
 var short:int=int(W.TECH_PRICE[kind])-int(w.cash)
 return "金钱不足，还差 %d"%short if short>0 else ""

# 锁定建筑的研究去处；所需中心尚未解锁时，先指向能研究它的中心。
func unlock_hint(kind:String)->String:
 if w.is_unlocked(kind):return ""
 var lab:String=w.research_lab(kind)
 if lab=="":return "尚未解锁"
 if w.researching(kind):return "研究中 %d%%"%w.progress_for(lab)
 if not w.is_unlocked(lab):return "%s → %s"%[T[w.research_lab(lab)][0],T[lab][0]]
 return T[lab][0]

func lot_state(b:Dictionary)->String:
 var kind:String=b.kind
 if w.building(b):return ("升级中 %d%%" if b.get("upgrading",false) else "施工中 %d%%")%int(clampf(w.build_ratio(b),0.0,1.0)*100.0)
 var why:String=w.status(b)
 if w.HOMES.has(kind):
  var living:String="住户 %d / %d"%[int(b.get("residents",0)),int(w.home_capacity(b))]
  return living if why=="" else living+"  ·  "+why
 if b.get("disabled",false):return "已停工"
 if why!="":return why
 if not b.get("staffed",true):return "缺工停产"
 if kind in W.LABS:
  if w.topic_for(kind)!="":return "研究中"
  if tech_done(W.LAB_TOPICS[kind]):return "研究齐备"
  return "待选项目"
 match kind:
  "farm":return "容量 +%d"%farm_supply(b)
  "market":return "营业中"
  "relay":return "已接通" if w.in_grid(int(b.id)) else "离线"
 return "在岗"

# 蓝色短格对应原生蓄电进度，蓄满即放电。
func coil_bar(p:Vector2,ratio:float):
 var wide:float=clampf(zoom*.9,20.0,60.0)
 var cell:float=wide/6.0
 var at:Vector2=p-Vector2(wide*.5,11.0)
 var ink:Color=Color("6fc4ff").lerp(Color("f2fbff"),ratio*.7)
 draw_rect(Rect2(at-Vector2(2,2),Vector2(wide+3.0,7)),Color("071019d8"))
 for i in 6:
  var lit:float=clampf(ratio*6.0-float(i),0.0,1.0)
  var slot:Vector2=at+Vector2(cell*float(i),0)
  draw_rect(Rect2(slot,Vector2(cell-1.0,3)),Color("24405a"))
  if lit>0.0:draw_rect(Rect2(slot,Vector2((cell-1.0)*lit,3)),ink)

func lot_color(b:Dictionary)->Color:
 if w.building(b):return Color("f0b866")
 if b.get("disabled",false):return Color("a9b4b8")
 var why:String=w.status(b)
 if why!="" or not b.get("staffed",true) or (b.kind=="relay" and not w.in_grid(int(b.id))):return Color("ff7a58")
 return Color("f9d291")

# 金钱与材料退半，住宅占粮全额释放，两者分开说明。
func refund_note(b:Dictionary)->String:
 var goods:Dictionary=w.refund_materials(b).duplicate()
 goods.erase("food")
 var line:String=w.refund_text(w.refund_for(b),goods)
 var held:int=home_food(b)
 if held>0:line+="  ·  释放占粮 %d"%held
 return line

# 停用或拆除农场、市场后会收回的可用食物。
func food_loss(b:Dictionary)->String:
 if b.kind=="warehouse" and operating(b):return "  ·  全城上限 %s，库存保留"%w.bonus_text("−")
 if b.kind=="relay" and w.in_grid(int(b.id)):return "  ·  后继塔可能断链"
 var loss:int=farm_supply(b)
 if b.kind=="market" and operating(b):loss=int(w.removal_food({int(b.id):true}))
 return "  ·  可用食物预计 −%d"%loss if loss>0 else ""

# 拆除预览：返还为理论值，超出仓储上限的部分另行提示。
func spill_note(ids:Dictionary)->String:
 var over:Dictionary=w.refund_spill(ids)
 return "" if over.is_empty() else "  ·  仓储不足，预计 %s 不入库"%w.stock_text(over)

func lot_detail(b:Dictionary)->String:
 var kind:String=b.kind
 if w.building(b):return picker.up.site_note(w,b)
 if W.OUTPUT.has(kind):
  var made:Array=W.OUTPUT[kind]
  return "%s +%d / %d秒"%[made[0],w.output_amount(kind,b.rect),int(made[2])]
 return ""

func removal_error(lot:int)->String:
 if not w.lots.has(lot):return "未选中建筑"
 if lot==1:return "市政厅无法拆除"
 return w.removal_problem(lot)

func removal_hint()->String:
 var why:=removal_error(selected)
 if why!="":return why
 var b:Dictionary=w.lots[selected]
 return "返还 "+refund_note(b)+food_loss(b)+spill_note({int(b.id):true})

func repair_selected():
 if not editable() or not w.lots.has(selected):return
 var b:Dictionary=w.lots[selected]
 if not w.needs_repair(b):notify("建筑完好，无需维修");return
 var why:String=w.repair(selected)
 if why!="":notify(why)

func toggle_selected():
 if not editable() or not w.lots.has(selected):return
 var b:Dictionary=w.lots[selected]
 if w.building(b):notify("施工中");return
 var why:String=w.toggle_job(selected)
 if why!="":notify(why)

func loss_tip(turned:int)->String:
 if turned>0:return "住宅沦陷  ·  %d 名住户转为普通僵尸"%turned
 return T[w.deaths[-1][1]][0]+" 被摧毁"

func demolish(ids:Array):
 # 墙段的连接贴图要在整批拆除之前取样，删除失败的建筑不播动画。
 var shots:=fx.sites.capture(self,ids)
 w.erase_many(ids)
 fx.sites.commit(w,shots)

func remove_lot(lot:int):
 if not editable():return
 var why:=removal_error(lot)
 if why!="":notify(why);return
 tip_time=0
 demolish([lot])
 if lot==selected:selected=0

func act(id:String):
 if expedition.visible:return
 if hud.menu:
  if id=="back":
   hud.menu=false
   return
  if not (id in ["go","expedition"] if phase=="plan" else id in ["follow","retry"]):return
  hud.menu=false
 if chronicle.action(self,id):return
 if phase=="fight":action_log.append([w.tick,id])
 match id:
  "go":
   if phase=="plan":start()
   elif phase in ["win","loss"]:retry()
   else:notify("迎战已经开始  ·  空格暂停")
  "pause":toggle_pause()
  "expedition":picker.cancel();dragging=false;expedition.open()
  "reset":reset(w.map_mode)
  "retry":retry()
  "resume_prep":
   if phase=="plan" and w.map_mode==4 and w.next_wave_in>0.0:paused=false
  "home":home()
  "plus":change_zoom(zoom*1.12,screen()*.5)
  "minus":change_zoom(zoom/1.12,screen()*.5)
  "wide":
   if zoom>MIN_ZOOM+.01:
    previous_zoom=zoom;change_zoom(MIN_ZOOM,screen()*.5)
   else:change_zoom(previous_zoom,screen()*.5)
  "delete","remove":
   tool=""
   if group.is_empty():
    var old:Dictionary=w.lots.get(selected,{})
    w.spilled={}
    remove_lot(selected)
    if not old.is_empty() and not w.spilled.is_empty():
     notify("仓满 · %s 未入库"%w.stock_text(w.spilled))
   else:picker.remove(self)
  "repair":
   if group.is_empty():repair_selected()
   else:picker.repair(self)
  "toggle":
   if group.is_empty():toggle_selected()
   else:picker.toggle(self)
  "upgrade":picker.up.run(self)
  "stop_group":picker.set_work(self,false)
  "start_group":picker.set_work(self,true)
  "follow":follow=not follow;tracking=-1
  "speed":speed=1 if speed==4 else speed*2
  "grid":grid=not grid
  "rotate":
   if not editable():return
   if Structures.rotates(tool):turn=1-turn;tip_time=0
   elif tool!="":notify("只有城门和城墙可转向")
   else:
    var lot_id:=selected
    if not w.lots.has(lot_id):lot_id=pick(get_global_mouse_position())
    var reason:=w.rotate_lot(lot_id)
    if reason!="":notify(reason)
    elif Structures.SEGMENTS.has(w.lots[lot_id].kind) and w.links(w.lots[lot_id].rect.position):
     notify("相邻墙段自动衔接")
  _:
   if id.begins_with("buy:") or id.begins_with("sell:"):trade(id)
   elif id.begins_with("tech:"):study(id.trim_prefix("tech:"))
   elif editable() and T.has(id) and not w.is_unlocked(id):
    tool=""
    notify("%s未解锁  ·  %s"%[T[id][0],unlock_hint(id)])
   elif editable() and id in TOOLS:
    tool="" if tool==id else id
    turn=0;clear_selection();tip_time=0
 if stroke and not id in ["rotate","pause"]:
  abort_stroke()

func clear_selection():
 selected=0
 group={}
 picker.cancel()

# 暂停只冻结时间，建造、维修、框选照常可用。
func toggle_pause():
 if not editable():return
 if phase=="plan" and w.has_raid() and w.next_wave_in<=0.0:
  paused=true
  notify("备战时间已用尽  ·  按回车迎战")
  return
 paused=not paused
 tip_time=0

# 付款开题；拒绝时由 world 给出原因，不改变任何状态。
func study(kind:String):
 var lab:String=w.research_lab(kind)
 if not editable() or lab=="":return
 if not w.lots.has(selected) or w.lots[selected].kind!=lab:
  notify("请先选中%s再选择项目"%[T[lab][0]])
  return
 var why:String=w.start_research(selected,kind)
 if why!="":
  notify(why)
  return
 tip_time=0

func watch_study():
 # 读档后所持建筑可能重新锁定，立即放下。
 if tool!="" and T.has(tool) and not w.is_unlocked(tool):
  tool=""
  abort_stroke()
 if w.completed_research.is_empty():return
 var titles:=PackedStringArray()
 for topic:String in w.completed_research:titles.append(T[topic][0])
 w.completed_research.clear()
 notify("%s研究完成"%"、".join(titles))

# id 形如 buy:wood / sell:coal，按住 Shift 一次交易 5 份。
func trade(id:String):
 if not editable():return
 var parts:PackedStringArray=id.split(":")
 if parts.size()!=2 or not w.PRICES.has(parts[1]):return
 if not w.lots.has(selected) or w.lots[selected].kind!="market":
  notify("请先选中市场再交易")
  return
 var key:String=parts[1]
 var buying:bool=parts[0]=="buy"
 var amount:int=TRADE_BATCH if Input.is_key_pressed(KEY_SHIFT) else 1
 var why:String=w.trade(selected,key,amount if buying else -amount)
 if why!="":
  notify(why)
  return
 tip_time=0

# 按钮之外的面板空白处同样拦截，避免点穿到场景。
func over_hud(point:Vector2)->bool:
 if hud.menu:return true
 var id:String=hud.hit(point)
 if id!="" or hud.minimap.dragging:return true
 var view:Vector2=screen()
 for r:Rect2 in hud.panels:
  if r.has_point(point) and r.get_area()<view.x*view.y*.5:return true
 return false

func abort_stroke():
 stroke=false
 draft.cancel()

func _notification(what:int):
 if what==NOTIFICATION_WM_WINDOW_FOCUS_OUT or what==NOTIFICATION_WM_MOUSE_EXIT:edge_ready=false
 if what==NOTIFICATION_WM_WINDOW_FOCUS_OUT:
  dragging=false
  picker.cancel()
  hud.minimap.cancel()
  if stroke:abort_stroke()

# 一次成功的下单结束选址。失败时保留工具，允许挪动后重试。
func finish_placement():
 tool=""
 turn=0
 draft.cancel()
 plan.prepare(self,false)
 queue_redraw()

func paint(p:Vector2i):
 if not editable() or tool=="" or not Rect2i(0,0,192,192).has_point(p):return
 var gate:Dictionary=draft.under(w,tool,p,turn)
 if not gate.is_empty():
  if picker.up.commit(self,int(gate.id),w.upgrade_info(int(gate.id))):finish_placement()
  return
 var reason:=w.place(tool,p,turn)
 if reason!="":notify(reason)
 else:
  tip_time=0
  plan.placed(self,w.lots[w.uid])
  finish_placement()

func toggle_menu():
 if not editable() or expedition.visible:return
 if not hud.menu:
  # 保留选中的建筑和工具。中止未松开的拖动，避免返回时意外落墙或框选。
  abort_stroke()
  picker.cancel()
  hud.minimap.cancel()
  dragging=false
  edge_ready=false
 hud.menu=not hud.menu
 queue_redraw()

func _input(e):
 if expedition.visible:return
 if e is InputEventKey and e.pressed and not e.echo and e.keycode==KEY_ESCAPE:
  toggle_menu()
  return
 if hud.menu:
  if e is InputEventMouseButton and e.pressed and e.button_index==MOUSE_BUTTON_LEFT:
   act(hud.hit(e.position))
  elif e is InputEventKey and e.pressed and not e.echo:
   match e.keycode:
    KEY_N:act("expedition")
    KEY_ENTER,KEY_KP_ENTER:act("go")
    KEY_F:act("follow")
  return
 if e is InputEventKey and e.pressed and not e.echo:
  match e.keycode:
   KEY_F5:act("save_game")
   KEY_F9:act("load_game")
   KEY_SPACE,KEY_P:act("pause")
   KEY_ENTER,KEY_KP_ENTER:act("go")
   KEY_R:act("rotate")
   KEY_G:act("grid")
   KEY_N:act("expedition")
   KEY_H:act("home")
   KEY_F:act("follow")
   KEY_TAB:act("speed")
   KEY_F3:debug=not debug
   KEY_M:act("wide")
   KEY_C:act("catapult")
   KEY_MINUS,KEY_KP_SUBTRACT:act("minus")
   KEY_PLUS,KEY_EQUAL,KEY_KP_ADD:act("plus")
   KEY_DELETE,KEY_BACKSPACE:act("delete")
   _:
    if e.keycode>=KEY_1 and e.keycode<=KEY_9:act(TOOLS[e.keycode-KEY_1])
    if e.keycode==KEY_0:act("remove")
 if e is InputEventMagnifyGesture:
  change_zoom(zoom*e.factor,e.position);follow=false;return
 if e is InputEventPanGesture:
  change_zoom(zoom*pow(1.05,-e.delta.y),e.position);follow=false;return
 if e is InputEventMouseButton:
  if not e.pressed:
   if e.button_index in [2,3]:dragging=false
   if e.button_index==1 and picker.pressed:picker.release(self,e.position,e.shift_pressed)
   if e.button_index==1 and stroke:
    if not over_hud(e.position) and Rect2(Vector2.ZERO,screen()).has_point(e.position) and editable():
     var old_uid:=w.uid
     hover=focus_cell(e.position)
     var result:Dictionary=draft.release(self,hover)
     if result.placed:finish_placement()
     for id in range(old_uid+1,w.uid+1):plan.placed(self,w.lots[id])
     if result.message!="":notify(result.message)
     else:tip_time=0
    abort_stroke()
   return
  if e.button_index in [4,5]:
   var factor:float=e.factor if e.factor>0 else 1.0
   change_zoom(zoom*pow(1.11,factor if e.button_index==4 else -factor),e.position)
   follow=false;return
  if e.button_index in [2,3] and over_hud(e.position):return
  if e.button_index==2 and picker.pressed:picker.cancel();return
  if e.button_index==2 and (tool!="" or selected or not group.is_empty()):
   tool="";clear_selection();abort_stroke();return
  if e.button_index in [2,3]:dragging=true;follow=false;return
  if e.button_index!=1:return
  var id:String=hud.hit(e.position)
  if id!="":act(id);return
  if over_hud(e.position) or phase in ["win","loss"]:return
  hover=focus_cell(e.position)
  if Structures.SEGMENTS.has(tool):
   stroke=true;follow=false;tip_time=0
   draft.begin(self,hover)
  elif tool!="":paint(hover)
  else:
   follow=false
   picker.begin(self,e.position)
 if e is InputEventMouseMotion:
  # 按键掩码缺失说明松开事件丢失（切窗、弹窗），立即收尾。
  var held:int=e.button_mask
  if e.relative!=Vector2.ZERO:
   edge_ready=held==0
   edge_window=get_window().size
  if dragging:
   if held&(MOUSE_BUTTON_MASK_RIGHT|MOUSE_BUTTON_MASK_MIDDLE):center-=inv(e.relative/zoom)
   else:dragging=false
  if picker.pressed:
   if held&MOUSE_BUTTON_MASK_LEFT:picker.move(e.position)
   else:picker.cancel()

func image(k:String,p:Vector2,width:float,anchor:float=.5,col:Color=Color.WHITE,ratio:float=1.0)->Rect2:
 var tex:Texture2D=art[k]
 var bounds:=Structures.bounds(tex,p,width,anchor,ratio)
 draw_texture_rect(tex,bounds,false,col)
 return bounds

func haze(p:Vector2,d:Vector2,c:Color):
 draw_texture_rect(glow,Rect2(p-d*.5,d),false,c)

func diamond(r:Rect2i,fill:Color,line:Color,thick:float=1,canvas:CanvasItem=self):
 if not r.has_area():return
 var a:=Vector2(r.position)
 var b:=Vector2(r.end)
 var pts:=PackedVector2Array([pt(a),pt(Vector2(b.x,a.y)),pt(b),pt(Vector2(a.x,b.y))])
 canvas.draw_colored_polygon(pts,fill)
 pts.append(pts[0]);canvas.draw_polyline(pts,line,thick,true)

func range_ring(v:Vector2,radius:float=W.RANGE_TILES):
 var arr:=PackedVector2Array()
 for j in 81:arr.append(pt(v+Vector2.from_angle(j*TAU/80)*radius))
 draw_colored_polygon(arr,Color("8fe8c115"))
 draw_polyline(arr,Color("a5edc4bb"),1.7,true)

func facade(b:Dictionary)->String:
 return draft.facade(self,b,w.art_key(b.kind,b.rect.position,b.turn))

# 视觉中心：固定为占地中心，不随邻居增减移动。
func mid(r:Rect2i)->Vector2:return Vector2(r.position)+Vector2(r.size)*.5

# 合并巢都沿用原图，按占地放大。
func bulk(b:Dictionary)->float:
 return float(b.rect.size.x)/float(T["hive"][1]) if b.kind=="hive" else 1.0

# 贴图顶端相对地面锚点的高度，单位为格。
func crown(k:String)->float:
 var s:Array=sizes[k]
 var box:Rect2=Structures.bounds(art[k],Vector2.ZERO,s[0],s[2],s[1])
 return -box.position.y

func footing(b:Dictionary,p:Vector2):
 var k:=facade(b)
 var spec:Array=sizes[k]
 var wide:float=spec[0]*zoom*bulk(b)
 var extent:float=(b.rect.size.x+b.rect.size.y)*.5*zoom
 var slab:=wide*1.48 if k=="hall" else extent*(1.19 if b.kind=="house" else 1.38)
 draw_texture_rect(art["slab"+str(b.id%4)],Rect2(p-Vector2(slab,slab*.59)*.5,Vector2(slab,slab*.59)),false,Color(1,1,1,.52))
 draw_set_transform_matrix(Transform2D(Vector2(.96,0),Vector2(-.72,-.327),p))
 var shade:=.62*smoothstep(.0,.85,w.build_ratio(b)) if w.building(b) else .62
 image("s"+k,Vector2.ZERO,wide,spec[2],Color(1,1,1,shade),spec[1])
 draw_set_transform(Vector2.ZERO)
 haze(p,Vector2(1.68,.74)*(wide*.6 if b.kind=="catapult" else minf(wide,extent*.9) if HOME_FIT.has(b.kind) else wide),Color("090a0bdd"))

# 失败后市政厅数据留给 HUD，但场景中不再绘制。
func standing(b:Dictionary)->bool:
 return not (w.lost and b.id==1)

func structure(b:Dictionary,p:Vector2):
 var k:=facade(b)
 var spec:Array=sizes[k]
 var wide:float=spec[0]*zoom*bulk(b)
 var tint:=Color(1.8,1.13,.95) if w.tick-b.flash<4 else Color.WHITE
 var rect:Rect2
 if w.building(b):
  fx.sites.construct(self,b,k,p,tint)
  return
 var cool:Color=fx.power.tone(b)
 tint*=cool
 if b.kind=="catapult":rect=fx.sling.machine(self,b,p,tint)
 else:
  rect=image(k,p,wide,spec[2],tint,spec[1])
  sprites.remember(b.id,art[k],rect)
 fx.building(self,b,k,rect)
 citizens.indoor.draw(self,citizens,b,rect,tint)
 if Structures.rotates(b.kind):draft.trim(self,b,k,rect)
 if Structures.SEGMENTS.has(b.kind) or b.kind=="catapult":return
 var hall:=k=="hall"
 var loc:=p+Vector2(0,.135 if hall else -.22 if k=="tower" else .05)*wide
 var ember:=Color("ff94294a" if hall else "ff983027")
 ember.a*=float(fx.power.level(b))
 if ember.a>.004:haze(loc,Vector2(1,.57)*wide,ember)
 if zoom>24 and (hall or k in ["farm","lumber","iron","coal","stone"]):
  image("box0",p+Vector2(.28,.12)*wide,.19*zoom,.81,cool)
  image("lantern",p+Vector2(.11,.23)*wide,.14*zoom,.88,cool)
  var glow:float=fx.power.level(b)
  if glow>0.0:haze(p+Vector2(.11,.23)*wide-Vector2(0,zoom*.18),Vector2.ONE*zoom*.51,Color(Color("ffba51"),.502*glow))

func costume(i:int)->int:
 return ((hash(i+31)>>9)&3)*8

func draw_fallen(body:Array):
 var index:int=int(body[1])/W.STRIDE
 var kind:int=w.unit_kinds[index] if index<w.unit_kinds.size() else 0
 if kind>0:
  fiends.fallen(self,body,kind)
  return
 var age:float=w.tick-body[0]+clampf(carry*20,0,1)
 var i:int=body[1]
 var p:=pt(Vector2(w.units[i],w.units[i+1]))
 var size:=zoom*UNIT_SCALE*1.253*.88
 var fade:=clampf(1-(age-80)/90,0,1)
 var row:=16+mini(15,int(age*1.38))
 var tint:=Color.WHITE.lerp(Color("71655b"),clampf(age/15,0,1))
 tint.a=fade
 haze(p,Vector2(.48,.19)*zoom*.88,Color(.12,.055,.042,fade*.9))
 draw_texture_rect_region(combat,Rect2(p-Vector2.ONE*size*.5,Vector2.ONE*size),Rect2((costume(w.patrol_looks.get(i,i))+w.units[i+2])*128,row*128,128,128),tint)

func walker_sprite(atlas:Texture2D,p:Vector2,size:float,frame:int,row:int,col:Color):
 draw_texture_rect_region(atlas,Rect2(p-Vector2(.5,.71875)*size,Vector2.ONE*size),Rect2(frame*128,row*128,128,128),col)

func draw_patrol(batch:PackedFloat32Array,i:int,p:Vector2):
 var id:=int(batch[i+3])*W.STRIDE
 var kind:=int(batch[i+6])
 if kind>0:
  fiends.roam(self,p,kind,id,int(batch[i+2]),batch[i+4],batch[i+5]>0)
  return
 var variant:=hash(31+id)%47
 var size:=zoom*UNIT_SCALE*(.94+variant*.0026)*.88
 var face:=costume(id)+int(batch[i+2])
 var path:=batch[i+4]
 var row:=int(path*32/((.48+.0036*variant)*.88)+variant*5)%32
 if batch[i+5]==0.0:
  p.x+=zoom*.012*sin(w.clock*2.1+variant)
 walker_sprite(walking,p,size,face,row,PALETTE[variant%PALETTE.size()])

func draw_unit(i:int,p:Vector2):
 var kind:int=w.unit_kinds[i/W.STRIDE] if i/W.STRIDE<w.unit_kinds.size() else 0
 if kind>0:
  fiends.unit(self,i,p,kind)
  return
 var look:int=w.patrol_looks.get(i,i)
 var variant:=hash(31+look)%47
 var size:=zoom*UNIT_SCALE*(.94+variant*.0026)*.88
 var frame:=costume(look)+int(w.units[i+2])
 var alpha:=clampf(carry*20,0,1)
 var cool:=int(w.units[i+4])
 var path:=lerpf(w.last_units[i+5],w.units[i+5],alpha)
 var row:=int(path*32/((.48+.0036*variant)*.88)+variant*5)%32
 var atlas:=walking
 if cool>=W.SWING_TICKS-10 and w.units[i+5]==w.last_units[i+5]:
  row=mini(15,int((W.SWING_TICKS-cool+alpha)*1.52))
  atlas=combat
 var col:Color=PALETTE[variant%PALETTE.size()]
 # In a crush, lean the body while leaving the ground anchor fixed.
 var rest:float=0.0 if atlas==combat else 1.0-clampf((w.units[i+5]-w.last_units[i+5])/.014,0,1)
 var idle:float=fiends.settle(self,i,rest,atlas==combat)
 var foot:Vector2=p
 if idle>.01:
  draw_set_transform_matrix(fiends.press(self,i,p,idle,0))
  p=Vector2.ZERO
 if w.units[i+3]<W.WALKER_HP:col=col.lerp(Color("d6886a"),.25)
 walker_sprite(atlas,p,size,frame,row,col)
 if idle>.01:
  draw_set_transform(Vector2.ZERO)
  p=foot
 if w.units[i+3]<W.WALKER_HP and zoom>=68:
  bar(p-Vector2(0,size*.51),size*.21,w.units[i+3]/W.WALKER_HP,Color("e38b64"),2)

func bar(pos:Vector2,width:float,ratio:float,c:Color,height:float=5,canvas:CanvasItem=self):
 var p:=(pos-Vector2(width*.5,0)).round()
 canvas.draw_rect(Rect2(p-Vector2(1,1),Vector2(width+2,height+2)),Color("0a1214ed"))
 canvas.draw_rect(Rect2(p,Vector2(width*ratio,height)),c)

# 住宅护甲上限为 0，视为完好且不显示。
func armor_ratio(b:Dictionary)->float:
 var cap:int=w.armor_max(b.kind)
 return 1.0 if cap<=0 else float(w.armor_of(b))/float(cap)

const ARMOR_GAP=7.0
# 护甲条紧贴血条上方且同宽；返回上方蓄电条需要让出的高度。
func armor_bar(p:Vector2,b:Dictionary,width:float)->float:
 var cap:int=w.armor_max(b.kind)
 if cap<=0:return 0.0
 bar(p-Vector2(0,ARMOR_GAP),width,armor_ratio(b),UI.STEEL,4.0)
 return 5.0

const OUTPUT_GAP=8.0
# Production cycle, aligned beneath the selected building's health bar.
func output_bar(p:Vector2,b:Dictionary):
 var width:float=clampf(zoom*1.08,17,88)
 var ratio:float=clampf(w.progress(b),0.0,1.0)
 var at:=p+Vector2(0,OUTPUT_GAP)
 bar(at,width,ratio,Color("ffc938"))
 hud.icon(self,b.kind,at+Vector2(-width*.5-10,-2),.7)

func site_bar(p:Vector2,b:Dictionary,below:bool):
 var low:bool=Structures.rotates(b.kind)
 var width:float=clampf(zoom*(.5 if low else 1.0),16.0,84.0)
 var at:Vector2=p+Vector2(0,OUTPUT_GAP if below else 0.0)
 bar(at,width,clampf(w.build_ratio(b),0.0,1.0),Color("e6a84a"),2.0 if low else 4.0)

func _draw():
 var view:=screen()
 var rect:=Rect2(Vector2.ZERO,view)
 frontier.ground(self)
 fx.ground(self)
 var mouse:=pointer()
 var placing:bool=tool!="" and rect.has_point(mouse) and not over_hud(mouse)
 draft.prepare(self,placing and Structures.rotates(tool))
 plan.prepare(self,placing)
 if grid:
  for j in 193:
   draw_line(pt(Vector2(j,0)),pt(Vector2(j,192)),Color("d8e6d438"),1,true)
   draw_line(pt(Vector2(0,j)),pt(Vector2(192,j)),Color("d8e6d438"),1,true)
 picker.ground(self,placing)
 plan.ground(self)
 veil.ground(self)
 draft.ground(self)
 fx.sling.ground(self)
 if not veil.active:warning()
 for body in w.fallen:
  var fell:int=int(body[1])
  if veil.sees(self,Vector2(w.units[fell],w.units[fell+1])):draw_fallen(body)
 var items:Array=[]
 var mask:=rect.grow(zoom*3.5)
 var hover_id:int=pick(mouse) if tool=="" and not picker.active and not over_hud(mouse) else 0
 sprites.visible.clear()
 for b in w.lots.values():
  if not standing(b):continue
  var v:=mid(b.rect)
  var p:=pt(v)
  if not mask.has_point(p):continue
  footing(b,p)
  if b.id==selected:
   var mark:=lot_color(b)
   diamond(b.rect,Color(mark,.27),mark)
   if b.kind=="tower":range_ring(v)
   elif b.kind=="machine":range_ring(v,W.MACHINE_RANGE)
   elif b.kind=="tesla":range_ring(v,W.TESLA_RANGE)
   elif b.kind=="catapult":fx.sling.reach(self,v)
  if b.zone.has_area() and b.id==selected:
   diamond(b.zone,Color("d6ae6329"),Color("e0a857cf"))
  items.append([p.y+zoom*.04,b.id,p])
 picker.marks(self)
 visible_agents=0;visible_patrols=0
 var patrol:=w.patrols()
 for j in range(0,patrol.size(),W.PATROL_STRIDE):
  var location:=Vector2(patrol[j],patrol[j+1])
  if w.sight[W.idx(Vector2i(location))]!=2 or not veil.sees(self,location):continue
  var screen_pos:=pt(location)
  if not mask.has_point(screen_pos):continue
  if rect.has_point(screen_pos):
   visible_agents+=1
   visible_patrols+=1
  var shade:=minf(1.0,fiends.BODY[int(patrol[j+6])])
  haze(screen_pos+Vector2(-.04,-.018)*zoom,Vector2(.45,.19)*zoom*shade,Color("080708ef"))
  # 与战斗单位共用画序，负索引的第二段仅用于野外个体。
  items.append([screen_pos.y,-w.units.size()-j,screen_pos])
 for i in range(0,w.units.size(),W.STRIDE):
  if w.units[i+3]<=0:continue
  var pos:=unit_pos(i)
  if not veil.sees(self,pos):continue
  var p:=pt(pos)
  if rect.has_point(p):visible_agents+=1
  if mask.has_point(p):
   haze(p+Vector2(-.04,-.018)*zoom,Vector2(.45,.19)*zoom*(fiends.BODY[0] if fiends.BODY[int((w.unit_kinds[i/W.STRIDE] if i/W.STRIDE<w.unit_kinds.size() else 0))]<1.0 else 1.0),Color("080708ef"))
   items.append([p.y,-i,p])
 fx.sites.collect(self,items,mask)
 citizens.collect(self,items,mask)
 items.sort_custom(func(a,b):return a[0]<b[0])
 for item in items:
  if item.size()==5:fx.sites.collapse(self,item[4],item[2])
  elif item.size()>3:citizens.draw(self,item[3],item[2])
  elif item[1]>0:structure(w.lots[item[1]],item[2])
  elif -item[1]>=w.units.size():draw_patrol(patrol,-item[1]-w.units.size(),item[2])
  else:draw_unit(-item[1],item[2])
 if debug:
  for item in items:
   if item.size()>3:continue
   if item[1]>0:
    diamond(w.lots[item[1]].rect,Color("d6bf8718"),Color("ffc260b0"))
   else:
    draw_set_transform(item[2],0,Vector2(1,.59))
    draw_arc(Vector2.ZERO,zoom*.707107*W.RADIUS_PERCENT/100,0,TAU,24,Color("87e3c9ed"),1.8,true)
    draw_set_transform(Vector2.ZERO)
  draw_set_transform(Vector2.ZERO)
 fx.air(self)
 picker.overlay(self)
 var marked:Dictionary=picker.shown(self)
 for b in w.lots.values():
  if not standing(b):continue
  var maxhp:int=T[b.kind][6]
  var site:bool=w.building(b)
  var plate:bool=w.needs_repair(b) or b.id==selected or marked.has(b.id) or (b.id==hover_id and (not site or w.armor_max(b.kind)>0))
  var stored:float=w.coil_ratio(b)
  # 充满待命只在选中或悬停时显示蓝条，平时由线圈与亮球表现。
  if stored>=1.0 and b.id!=selected and b.id!=hover_id:stored=0.0
  if not site and not plate and stored<=0.0:continue
  var p:=pt(mid(b.rect))-Vector2(0,zoom*(sizes.hall[0]*.60 if b.kind=="hall" else 1.42 if b.kind=="catapult" else 1.26 if b.kind=="machine" else 1.57 if b.kind=="tesla" else sizes.hive[0]*sizes.hive[2]*bulk(b) if b.kind=="hive" else 1.78 if b.kind=="plant" else sizes[b.kind][0]*sizes[b.kind][2] if b.kind in W.LABS else 1.50 if b.kind=="market" else crown(b.kind) if b.kind in ["warehouse","relay"] else sizes.stone_house[0]*sizes.stone_house[1]*.81 if b.kind=="stone_house" else sizes.house[0]*sizes.house[1]*.73 if b.kind=="house" else .85))
  if b.kind in W.LABS:p.y-=30.0 if site and plate else 6.0
  elif not b.kind in ["hall","hive"]:p=p.lerp(pt(mid(b.rect)),.1)
  if site:
   var roof:float=fx.sites.bar_height(self,b)
   p.y=minf(p.y,pt(mid(b.rect)).y-roof-(16.0 if plate else 8.0))
  var lift:float=0.0
  if plate:
   var span:float=clampf(zoom*(.48 if b.kind in ["wall","stone_wall"] else 1.08),17,88)
   bar(p,span,float(b.hp)/maxhp,Color("f68c62" if b.hp<maxhp*.4 else "97d1b5"))
   lift=armor_bar(p,b,span)
  if site:site_bar(p,b,plate)
  elif b.id==selected and W.OUTPUT.has(b.kind):output_bar(p,b)
  if stored>0.0:coil_bar(p-Vector2(0,lift),stored)
 picker.frame(self)
 var hint:String=plan.overlay(self)
 var wall_hint:String=draft.overlay(self)
 if wall_hint!="":hint=wall_hint
 if debug:
  if w.tick>0 and Rect2i(0,0,192,192).has_point(hover):
   var a:=w.sim.nearest(W.idx(hover),0)
   if a.size() and a[1]>=0 and veil.sees(self,Vector2(W.cell(a[2]))):draw_line(pt(Vector2(hover)+Vector2(.5,.5)),pt(Vector2(W.cell(a[2]))+Vector2(.5,.5)),Color("fbd488"),2)
  hint="FPS %d    模拟 %.2f ms    距离场 %.2f ms    %d, %d"%[Engine.get_frames_per_second(),ms,w.field_us*.001,hover.x,hover.y]
 hud.status=tip if tip_time>0 and not stroke and not debug and (not placing or tip_time>1.8) else hint
 var ask:String=picker.question()
 if ask!="":hud.status=ask
 hud.ore=ore_name(mouse,hover_id)
 hud.queue_redraw()
