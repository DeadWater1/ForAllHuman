extends RefCounted
# 单槽布防存档。文件 = 头部字典 + 正文字节，两者都不含对象。
const Campaign=preload("res://campaign.gd")
const MAX_CLOCK=1000000000.0
const PATH="user://chronicle.save"
const TEMP="user://chronicle.tmp"
const MAGIC="FTH-CHRONICLE"
# 只认当前版本，其他版本一律拒绝，不迁移。
const VERSION=8
const COUNTS=["uid","cash","wood","stone","iron","coal","food_base","food_cap","prior_kills","prior_isolated","tick","infected","unstaffed_ticks"]
const LOT={"id":TYPE_INT,"rect":TYPE_RECT2I,"zone":TYPE_RECT2I,"turn":TYPE_INT,"residents":TYPE_INT,"material_paid":TYPE_DICTIONARY,"staffed":TYPE_BOOL,"disabled":TYPE_BOOL}
const LOT_NUMBERS=["hp","armor","paid","made","build"]
const SURVIVAL=4
const GENERATOR="res://survival_map.gd"
const BUTTON=Vector2(48,28)
const GAP=6.0
const VIEW=["center","zoom","now","speed","paused","grid","turn","death_count"]
const FIELDS={"mode":TYPE_INT,"wave":TYPE_INT,"seed":TYPE_INT,"scenario_seed":TYPE_INT,"city_name":TYPE_STRING,"biome":TYPE_INT,"tick":TYPE_INT,"land":TYPE_PACKED_BYTE_ARRAY,"ore":TYPE_PACKED_BYTE_ARRAY,"entrances":TYPE_PACKED_INT32_ARRAY,"state":TYPE_DICTIONARY,"view":TYPE_DICTIONARY,"commands":TYPE_ARRAY,"combat_log":TYPE_ARRAY,"saved_state":TYPE_DICTIONARY,"saved_layout":TYPE_ARRAY}

func draw(hud,g):
 if g.phase!="plan":return
 # 并入 hud 右上操作组预留的槽位。
 var slot:Rect2=hud.dock
 hud.button("save_game",Rect2(slot.position,BUTTON),"存档")
 hud.button("load_game",Rect2(slot.position+Vector2(BUTTON.x+GAP,0),BUTTON),"读档")

func action(g,id:String)->bool:
 if id!="save_game" and id!="load_game":return false
 if g.phase!="plan":
  g.notify("仅布防阶段可以存档或读档")
  return true
 if id=="save_game":_save(g)
 else:_load(g)
 return true

func _save(g):
 var raw:=_capture(g)
 var file:=FileAccess.open(TEMP,FileAccess.WRITE)
 if file==null:
  g.notify("存档失败：无法写入文件")
  return
 file.store_var({"magic":MAGIC,"version":VERSION,"sha":_digest(raw)},false)
 file.store_var(raw,false)
 file.flush()
 var bad:=file.get_error()!=OK
 file.close()
 # 先回读临时文件，确认完整后才替换旧存档。
 if bad or _read(TEMP).error!="":
  DirAccess.remove_absolute(TEMP)
  g.notify("存档失败：写入校验未通过，旧存档未改动")
  return
 if DirAccess.rename_absolute(TEMP,PATH)!=OK:
  g.notify("存档失败：无法替换旧存档")
  return
 g.notify("已存档")

func _load(g):
 var why:String=restore(g)
 g.notify("已读档" if why=="" else "读档失败："+why)

# 返回失败原因，成功为空；只读存档文件，失败时当前局不变。
func restore(g)->String:
 var result:Dictionary=_read(PATH)
 var why:String=result.error
 if why=="":why=_check(g,result.data)
 if why!="":return why
 var backup:Dictionary=bytes_to_var(_capture(g))
 if _apply(g,result.data):return ""
 _apply(g,backup)
 return "地图重建不一致，已恢复当前布局"

func _digest(raw:PackedByteArray)->PackedByteArray:
 var hash:=HashingContext.new()
 hash.start(HashingContext.HASH_SHA256)
 hash.update(raw)
 return hash.finish()

func _read(path:String)->Dictionary:
 if not FileAccess.file_exists(path):return {"error":"没有找到存档"}
 var file:=FileAccess.open(path,FileAccess.READ)
 if file==null:return {"error":"无法打开存档"}
 var head:Variant=file.get_var(false)
 if not head is Dictionary or not head.get("magic") is String or head.magic!=MAGIC:return {"error":"存档格式无效"}
 if not head.get("version") is int or head.version!=VERSION:return {"error":"存档版本不兼容，旧档已不支持，请开始新远征；文件未改动"}
 var raw:Variant=file.get_var(false)
 if not raw is PackedByteArray or not head.get("sha") is PackedByteArray or head.sha!=_digest(raw):return {"error":"存档已损坏"}
 var data:Variant=bytes_to_var(raw)
 if not data is Dictionary:return {"error":"存档内容无效"}
 return {"error":"","data":data}

func _capture(g)->PackedByteArray:
 var w=g.w
 var view:={}
 for key:String in VIEW:view[key]=g.get(key)
 var scenario:Variant=w.get("scenario_seed")
 var city:Variant=w.get("city_name")
 var biome:Variant=w.get("biome")
 return var_to_bytes({
  "mode":int(w.map_mode),"wave":int(w.wave),"seed":int(w.seed_id),
  "scenario_seed":int(scenario) if scenario!=null else 0,
  "city_name":str(city) if city!=null else "",
  "biome":int(biome) if biome!=null else 0,
  "tick":int(w.tick),"land":w.land,"ore":w.ore,
  "entrances":_ints(w.entrances),"state":w.save_state(),"view":view,
  "commands":g.action_log,"combat_log":w.combat_log,
  "saved_state":g.saved_state,"saved_layout":g.saved_layout})

func _ints(values:Array)->PackedInt32Array:
 var out:=PackedInt32Array()
 for v in values:out.append(int(v))
 return out

# 全部检查都在 reset 之前完成，只读当前游戏。
func _check(g,data:Dictionary)->String:
 for key:String in FIELDS:
  if typeof(data.get(key))!=FIELDS[key]:return "存档字段缺失"
 for key:String in VIEW:
  if typeof(data.view.get(key))!=typeof(g.get(key)):
   if not (data.view.get(key) is float or data.view.get(key) is int) or not (g.get(key) is float or g.get(key) is int):return "视角数据无效"
 var mode:int=data.mode
 if mode!=SURVIVAL:return "未知地图模式"
 var why:=_check_state(g,data.state)
 # 首次开战前没有重试快照，允许为空。
 if why=="" and not data.saved_state.is_empty():why=_check_state(g,data.saved_state)
 if why!="":return why
 if g.w.get("scenario_seed")==null or not ResourceLoader.exists(GENERATOR):return "当前版本不支持随机地图"
 if data.scenario_seed<1 or data.scenario_seed>2147483646 or data.biome<0 or data.biome>2:return "地图种子无效"
 if data.seed!=data.scenario_seed:return "地图种子不一致"
 var generator=load(GENERATOR)
 var made:Dictionary=generator.generate(data.scenario_seed,data.biome)
 var land:PackedByteArray=made.land
 var ore:PackedByteArray=made.ore
 var gates:PackedInt32Array=_ints(made.entrances)
 if land!=data.land or ore!=data.ore or gates!=data.entrances:return "地图与存档不一致"
 return ""

func _check_days(state:Dictionary)->String:
 for key:String in ["clock","raid_at","next_wave_in"]:
  var at:float=state[key]
  if not (at>=0.0 and at<=MAX_CLOCK):return "日历数据无效"
 var stage:int=state.round_id
 if stage<0 or stage>Campaign.ROUNDS:return "波次数据无效"
 if state.clock>=Campaign.DEADLINE or state.raid_at>Campaign.DEADLINE:return "日历数据无效"
 var wait:float=float(state.raid_at)-float(state.clock)
 # 提前叫兵可能让下次备战跨越多段间隔。末波之后只剩百日倒计时。
 if stage==Campaign.ROUNDS:
  if state.raid_at!=Campaign.DEADLINE or absf(state.next_wave_in-wait)>.001:return "终局日期无效"
 elif wait<Campaign.READY-.001 or absf(state.next_wave_in-wait+Campaign.READY)>.001 or int(state.raid_at/Campaign.DAY)+1!=Campaign.DATES[stage]:
  return "来袭日程无效"
 return ""

# 以当前 save_state 为模板锁定字段与类型，缺一即拒绝。
func _check_state(g,state:Dictionary)->String:
 var w=g.w
 var model:Dictionary=w.save_state()
 for key:String in model:
  if typeof(state.get(key))!=typeof(model[key]):return "存档格式与当前版本不符"
 if state.tech_rules!=w.TECH_RULES or state.hour!=Campaign.HOUR:return "存档规则与当前版本不符"
 for key:String in COUNTS:
  if int(state[key])<0:return "资源数据无效"
 var gone:PackedByteArray=state.gone
 var mobilized:=gone.count(1)
 if gone.is_empty() or gone.count(0)+mobilized!=gone.size() or mobilized>state.prior_kills:return "野外群体记录无效"
 var why:String=_check_days(state)
 if why!="":return why
 var known:Dictionary=state.unlocked
 for key:Variant in known:
  if not key is String or not w.RESEARCH_KINDS.has(key) or not known[key] is bool or not known[key]:return "研究项目无效"
 var studies:Dictionary=state.studies
 if studies.size()!=w.LABS.size():return "研究中心数据不完整"
 for lab:String in w.LABS:
  var slot:Variant=studies.get(lab)
  if not slot is Dictionary or not slot.get("topic") is String or not slot.get("elapsed") is float:return "研究数据无效"
  var topic:String=slot.topic
  var elapsed:float=slot.elapsed
  if not is_finite(elapsed) or elapsed<0.0:return "研究进度无效"
  if topic=="":
   if elapsed!=0.0:return "空课题进度无效"
  elif w.research_lab(topic)!=lab or known.has(topic) or (w.RESEARCH_KINDS.has(lab) and not known.has(lab)):
   return "研究项目无效"
  elif elapsed>=float(w.TECH_SECONDS[topic]):return "研究进度无效"
 for e:Variant in state.pending_infection:
  if not e is Dictionary or not e.get("cells") is PackedInt32Array or not e.get("left") is int:return "感染数据无效"
 return _check_lots(w,state)

func _check_lots(w,state:Dictionary)->String:
 var lots:Dictionary=state.lots
 var size:int=w.N
 var bounds:=Rect2i(0,0,size,size)
 for id:Variant in lots:
  if not id is int or id<1 or id>state.uid or not lots[id] is Dictionary:return "建筑编号无效"
  var b:Dictionary=lots[id]
  if not w.TYPES.has(b.get("kind")):return "建筑类型无效"
  for key:String in LOT:
   if typeof(b.get(key))!=LOT[key]:return "建筑字段缺失"
  for key:String in LOT_NUMBERS:
   if not _number(b.get(key)) or float(b[key])<0.0:return "建筑数据无效"
  if b.id!=id or b.turn<0 or b.turn>1 or b.residents<0 or not _number(b.get("flash")):return "建筑数据无效"
  if float(b.build)>float(w.BUILD_SECONDS[b.kind]) or not b.get("upgrading",false) is bool:return "施工数据无效"
  # 以下字段仅部分建筑持有。
  var held:Variant=b.get("reserve",0.0)
  if not _number(held) or float(held)<0.0 or float(held)>float(w.COIL_SECONDS)+.001:return "蓄电数据无效"
  if not _number(b.get("bill",0.0)) or not b.get("owed",false) is bool:return "维护数据无效"
  var paid:Dictionary=b.material_paid
  for key:Variant in paid:
   if not key is String or not _number(paid[key]):return "建筑材料数据无效"
  var rect:Rect2i=b.rect
  var area:Rect2i=b.zone
  if not rect.has_area() or not bounds.encloses(rect) or not bounds.encloses(area):return "建筑位置无效"
 if not lots.has(1) or lots[1].kind!="hall":return "存档缺少市政厅"
 return ""

func _number(value:Variant)->bool:
 return (value is int or value is float) and is_finite(float(value))

func _apply(g,data:Dictionary)->bool:
 var w=g.w
 w.wave=data.wave
 if w.get("scenario_seed")!=null:
  w.scenario_seed=data.scenario_seed
  w.city_name=data.city_name
  w.biome=data.biome
 g.reset(data.mode)
 g.briefing=false
 if w.seed_id!=data.seed or w.land!=data.land or w.ore!=data.ore or _ints(w.entrances)!=data.entrances:return false
 var population:int=w.sim.wild_flags().size()
 for slot:Dictionary in [data.state,data.saved_state]:
  if slot.is_empty():continue
  var gone:PackedByteArray=slot.gone
  if gone.size()!=population or gone.count(0)+gone.count(1)!=population:return false
 w.load_state(data.state)
 w.tick=data.tick
 w.combat_log.assign(data.combat_log)
 g.action_log.assign(data.commands)
 g.saved_layout=data.saved_layout.duplicate(true)
 g.saved_state=data.saved_state.duplicate(true)
 for key:String in VIEW:g.set(key,data.view[key])
 g.previous_zoom=g.zoom
 g.fx.reset(g)
 g.queue_redraw()
 return w.lots.size()==data.state.lots.size()
