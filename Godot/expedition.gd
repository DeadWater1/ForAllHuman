extends Control
const Campaign=preload("res://campaign.gd")
# Modal "new random survival" dialog. Scriptable: open(), pick(), city.text, seed_box.text, confirm(), cancel().
const BIOMES=["河谷","丘陵","林缘平原"]
const MAX_SEED=2147483646
const CARD=Vector2(640,444)
const INK=Color("efe4c9")
const GOLD=Color("ecbb79")
const DIM=Color("a6b7ae")
var g
var biome:=0
var card:=Panel.new()
var city:=LineEdit.new()
var seed_box:=LineEdit.new()
var note:Label
var start:=Button.new()
var back_out:=Button.new()
var caution:Label
# 首屏模式：必须命名开局或读档，不能取消。
var first:=false
var choices:Array[Button]=[]
var font:=SystemFont.new()

func _init():
 visible=false
 z_index=200

func setup(game):
 if g!=null:return
 g=game
 font.font_names=PackedStringArray(["PingFang SC","Microsoft YaHei","Noto Sans CJK SC"])
 font.font_weight=500
 var back:=plate(Color("101a1cfc"),GOLD,14)
 back.set_border_width_all(2)
 back.shadow_color=Color("03080a99")
 back.shadow_size=12
 card.add_theme_stylebox_override("panel",back)
 card.size=CARD
 card.draw.connect(ornament)
 add_child(card)
 label("新远征",Rect2(44,24,300,44),30,INK)
 label("坚守 %d 天    ·    %d 波尸潮"%[Campaign.DAYS,Campaign.ROUNDS],Rect2(320,24,276,44),16,GOLD).horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT
 label("城市名称",Rect2(44,84,552,24),15,DIM)
 field(city,Rect2(44,110,552,42),"")
 label("地图种子",Rect2(44,162,552,24),15,DIM)
 field(seed_box,Rect2(44,188,552,42),"随机")
 label("地貌",Rect2(44,240,552,24),15,DIM)
 var group:=ButtonGroup.new()
 for i in BIOMES.size():
  var b:=Button.new()
  b.toggle_mode=true
  b.button_group=group
  button(b,Rect2(44+i*188,268,176,44),BIOMES[i],false)
  b.pressed.connect(pick.bind(i))
  choices.append(b)
 caution=label("将替换当前远征",Rect2(44,324,552,26),15,GOLD,true)
 note=label("",Rect2(44,324,552,26),14,Color("e39a78"),true)
 button(back_out,Rect2(44,368,200,48),"取消",false)
 back_out.pressed.connect(leave)
 button(start,Rect2(396,368,200,48),"替换并开始  ▸",true)
 start.pressed.connect(confirm)
 city.text_changed.connect(func(_s):refresh())
 seed_box.text_changed.connect(clean_seed)
 city.text_submitted.connect(func(_s):seed_box.edit.call_deferred())
 seed_box.text_submitted.connect(func(_s):start.grab_focus.call_deferred())
 start.focus_next=start.get_path_to(city)
 city.focus_previous=city.get_path_to(start)
 pick(0)

func plate(bg:Color,edge:Color,cut:int=5)->StyleBoxFlat:
 var s:=StyleBoxFlat.new()
 s.bg_color=bg
 s.border_color=edge
 s.set_border_width_all(1)
 s.set_corner_radius_all(cut)
 s.corner_detail=1
 s.content_margin_left=12
 s.content_margin_right=12
 return s

func place(node:Control,r:Rect2,points:int):
 node.add_theme_font_override("font",font)
 node.add_theme_font_size_override("font_size",points)
 card.add_child(node)
 node.position=r.position
 node.size=r.size

func label(s:String,r:Rect2,points:int,col:Color,central:bool=false)->Label:
 var l:=Label.new()
 l.text=s
 l.add_theme_color_override("font_color",col)
 l.vertical_alignment=VERTICAL_ALIGNMENT_CENTER
 if central:l.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
 place(l,r,points)
 return l

func field(e:LineEdit,r:Rect2,hint:String):
 e.max_length=10
 e.placeholder_text=hint
 e.context_menu_enabled=false
 e.add_theme_stylebox_override("normal",plate(Color("081113"),Color("685d4b")))
 e.add_theme_stylebox_override("focus",plate(Color("00000000"),GOLD))
 e.add_theme_color_override("font_color",INK)
 e.add_theme_color_override("font_placeholder_color",Color("7c8c84"))
 e.add_theme_color_override("caret_color",GOLD)
 place(e,r,18)

func button(b:Button,r:Rect2,s:String,main:bool):
 b.text=s
 var lit:=Color("be8448") if main else Color("31473f")
 b.add_theme_stylebox_override("normal",plate(Color("996339") if main else Color("182427"),GOLD if main else Color("685d4b")))
 for state in ["hover","pressed","hover_pressed"]:
  b.add_theme_stylebox_override(state,plate(lit,GOLD))
 b.add_theme_stylebox_override("disabled",plate(Color("20292a"),Color("514b38")))
 b.add_theme_stylebox_override("focus",plate(Color("00000000"),Color("fff3d3")))
 b.add_theme_color_override("font_color",INK)
 for state in ["font_hover_color","font_pressed_color","font_hover_pressed_color","font_focus_color"]:
  b.add_theme_color_override(state,Color("fff3d3"))
 b.add_theme_color_override("font_disabled_color",Color("7c8c84"))
 place(b,r,17 if main else 15)

func ornament():
 card.draw_line(Vector2(44,76),Vector2(596,76),Color("756144"),1)
 card.draw_line(Vector2(44,356),Vector2(596,356),Color("756144"),1)
 for x in [16.0,CARD.x-16]:
  for y in [18.0,CARD.y-18]:
   card.draw_circle(Vector2(x,y),4,Color("080e0f"))
   card.draw_circle(Vector2(x,y-1),2.8,Color("a38557"))

func _draw():
 draw_rect(Rect2(Vector2.ZERO,size),Color("050c0eb8"))

func _process(_dt):
 if visible:arrange()

func arrange():
 var full:Vector2=g.screen()
 if size!=full:
  size=full
  queue_redraw()
 card.position=((full-CARD)*.5).round()

func pick(i:int):
 biome=clampi(i,0,BIOMES.size()-1)
 choices[biome].set_pressed_no_signal(true)
 for j in choices.size():
  if j!=biome:choices[j].set_pressed_no_signal(false)
 refresh()

func digits(s:String)->String:
 var out:=""
 for ch in s:
  if ch>="0" and ch<="9":out+=ch
 return out

func clean_seed(s:String):
 var kept:=digits(s)
 if kept!=s:
  var at:=digits(s.left(seed_box.caret_column)).length()
  seed_box.text=kept
  seed_box.caret_column=at
 refresh()

func problem()->String:
 var title:=city.text.strip_edges()
 if title.is_empty():return "请先填写城市名称"
 if title.length()>10:return "城市名称最多 10 字"
 var raw:=seed_box.text
 if raw!="" and (digits(raw)!=raw or raw.length()>10 or raw.to_int()<1 or raw.to_int()>MAX_SEED):
  return "种子须为 1 至 2147483646 的整数，或留空"
 return ""

func refresh():
 var why:=problem()
 note.text="" if city.text.strip_edges().is_empty() else why
 start.disabled=why!=""
 caution.visible=not first and note.text==""

func open(initial:bool=false):
 if visible:return
 g.abort_stroke()
 g.dragging=false
 city.text=""
 seed_box.text=""
 pick(0)
 reveal(initial)
 city.edit()
 # The click that opened the dialog must not reach its controls.
 get_viewport().set_input_as_handled()

# 首屏隐藏 HUD，不显示背景局的资源与预报。
func reveal(initial:bool):
 first=initial
 caution.visible=not first
 back_out.text="读取存档" if first else "取消"
 start.text="开始远征  ▸" if first else "替换并开始  ▸"
 g.hud.visible=not first
 arrange()
 visible=true

func dismiss():
 visible=false
 first=false
 if g!=null:g.hud.visible=true

func leave():
 if first:load_saved()
 else:cancel()

# 成功时 reset 已关闭面板；失败则留在首屏并保留已填内容。
func load_saved():
 if not visible or not first:return
 var why:String=g.chronicle.restore(g)
 if why=="":
  g.notify("已读档")
  return
 reveal(true)
 caution.visible=false
 note.text="读档失败："+why

func cancel():
 if not first:dismiss()

func confirm()->bool:
 if not visible:return false
 refresh()
 if start.disabled:return false
 g.w.city_name=city.text.strip_edges()
 g.w.scenario_seed=randi_range(1,MAX_SEED) if seed_box.text=="" else seed_box.text.to_int()
 g.w.biome=biome
 visible=false
 g.reset(4)
 return true

func _input(e):
 if not visible or not e is InputEventKey or not e.pressed:return
 if e.keycode==KEY_ESCAPE and not city.has_ime_text() and not seed_box.has_ime_text():
  get_viewport().set_input_as_handled()
  cancel()
