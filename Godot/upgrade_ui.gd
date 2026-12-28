extends RefCounted
# 升级入口与住宅排屋视觉。升级一律经 w.upgrade 提交；g 为 main.gd 实例，不保存。
const MERGED=preload("res://upgrades.gd").MERGED_RESIDENTS
const GOLD=Color("ffd28a")
const RUST=Color("ff9a76")
var stamp:Array=[]
var cached:Dictionary={}

# ---- 文案：b 可为建筑，也可为 upgrade_info 的结果 ----
func merged(w,b:Dictionary)->bool:
 if b.kind!="hive":return false
 var r:Rect2i=b.rect
 return b.has("ids") or r.size.x>int(w.TYPES["hive"][1])

func title(w,b:Dictionary)->String:
 return "合并巢都" if merged(w,b) else str(w.TYPES[b.kind][0])

func room(w,b:Dictionary)->int:
 return MERGED if merged(w,b) else int(w.HOMES.get(b.kind,0))

func site_note(w,b:Dictionary)->String:
 if not w.HOMES.has(b.kind):return ""
 if not b.get("upgrading",false):return "容量 %d 人"%room(w,b)
 return "住户 %d → %d"%[int(b.get("residents",0)),room(w,b)]

func price(w,info:Dictionary)->String:
 var need:Dictionary=info.need
 var goods:Dictionary={}
 for key:String in need:
  if key!="food" and int(need[key])>0:goods[key]=int(need[key])
 var text:String=w.refund_text(int(info.cash),goods)
 return text

func label(g,info:Dictionary,wide:bool)->String:
 var head:String="升级"+title(g.w,info)
 if not wide:return "%s %d金"%[head,int(info.cash)]
 var why:String=info.error
 if why!="":return "%s · %s"%[head,why]
 return "%s · %s"%[head,price(g.w,info)]

func describe(g,info:Dictionary)->String:
 if info.error!="":return info.error
 var extra:int=int(info.need.get("food",0))
 return price(g.w,info)+(" · 占粮 %+d"%extra if extra!=0 else "")

# ---- 升级 ----
# 单选一座，或正好多选四间石屋时给出升级方案；状态不变则沿用缓存。
func offer(g)->Dictionary:
 var w=g.w
 var lots:Dictionary=w.lots
 var group:Dictionary=g.group
 var only:int=g.selected
 var ids:Array=[]
 if group.size()==4:ids=group.keys()
 elif group.is_empty() and lots.has(only):ids=[only]
 if ids.is_empty():return {}
 for id:int in ids:
  if not lots.has(id) or (ids.size()==4 and lots[id].kind!="stone_house"):return {}
 var key:Array=[ids,w.tick,w.uid,lots.size(),w.changes.size(),w.workers,w.available,w.cash,w.food,w.wood,w.stone,w.iron,w.coal,w.unlocked.size(),w.map_mode]
 if key!=stamp:
  stamp=key
  cached=w.upgrade_info(int(ids[0]),ids if ids.size()==4 else [])
 return cached

func run(g)->void:
 if not g.editable():return
 # 先撤销待确认的批量拆除，避免合并后的建筑被误拆。
 g.picker.disarm()
 var ids:Dictionary=g.picker.current(g)
 if ids.is_empty():
  g.notify("请先点选要升级的建筑")
  return
 commit(g,int(ids.keys()[0]),offer(g))

func commit(g,id:int,info:Dictionary)->bool:
 if info.is_empty():
  g.notify("所选建筑没有可用升级")
  return false
 var w=g.w
 var ids:Array=info.ids
 var why:String=info.error
 if why=="":why=w.upgrade(id,ids if ids.size()==4 else [])
 if why!="":
  g.notify(why)
  return false
 var fresh:int=w.last_upgrade_id
 if w.lots.has(fresh):
  if g.tool=="":
   g.clear_selection()
   g.selected=fresh
  g.plan.placed(g,w.lots[fresh])
 g.tip_time=0
 return true

# 悬停升级按钮时标出升级或合并的占地。
func overlay(g)->void:
 var over:String=g.hud.hit(g.pointer())
 if over!="upgrade":return
 var info:Dictionary=offer(g)
 if info.is_empty():return
 var area:Rect2i=info.rect
 if not area.has_area():return
 var why:String=info.error
 var tone:Color=GOLD if why=="" else RUST
 var ids:Array=info.ids
 var lots:Dictionary=g.w.lots
 var zoom:float=g.zoom
 g.diamond(area,Color(tone,.22),tone,3.0)
 if ids.size()>1:
  for id:int in ids:
   if lots.has(id):g.diamond(lots[id].rect,Color(tone,.1),Color(tone,.75),1.4)
 g.picker.brackets(g,g.picker.outline(g,area),zoom*.5,tone,4.0)

# ---- 住宅视觉锚点 ----
# 固定格心：2×2 住宅占地本就共边密排，偏移不得依赖邻居，否则拆建时地基与阴影会跳动。
# 建造预览与已有建筑共用同一锚点。
func pull(_w,_p:Vector2i)->Vector2:
 return Vector2.ZERO

func nudge(w,r:Rect2i)->Vector2:
 return pull(w,r.position)
