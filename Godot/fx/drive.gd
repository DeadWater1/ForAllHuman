extends RefCounted

const SECTOR: float = PI / 3.0
const M: float = 1.0 / 0.92
const HOME: String = "res://art/fx/"

var tex: Dictionary = {}
var specs: Dictionary = {}
var dials: Dictionary = {}
var _tone: Color = Color.WHITE
var widths: Dictionary = {
 "lab": 1.0, "engineering": 1.0, "warehouse": 1.0, "relay": 1.0,
 "hall": 579.0, "farm": 562.0, "lumber": 403.0, "stone": 414.0, "coal": 414.0,
 "iron": 369.0, "gate": 569.0, "gateB": 569.0,
 "row0": 375.0, "row3": 344.0, "row9": 356.0,
 "generator": 1.0, "plant": 1.0, "hive": 1.0
}

func setup() -> void:
 for n: String in ["gear_brass", "gear_iron", "gear_plate", "dial", "hand", "sails", "farm_front"]:
  var t: Texture2D = _load(n)
  if t != null:
   tex[n] = t
 # 每项: 变换(原图像素), 贴图名, 相对主轮转速
 specs["hall"] = [
  _g(_flat(425, 412, 48, 41), "gear_brass", 1.0),
  _g(_flat(372, 413, 20, 17), "gear_iron", -2.0),
  _g(_flat(522, 512, 25, 15), "gear_iron", 0.6)]
 specs["lumber"] = [_g(_wall(45, 345, 71, 1), "gear_brass", 1.0)]
 var mine: Array = [
  _g(_wall(108, 136, 60, 1), "gear_brass", 1.0),
  _g(_wall(146, 196, 31, 1), "gear_iron", -2.0),
  _g(_wall(209, 134, 38, -1), "gear_iron", 1.6)]
 specs["stone"] = mine
 specs["coal"] = mine
 specs["iron"] = [
  _g(_wall(96, 191, 54, 1), "gear_brass", 1.0),
  _g(_wall(130, 244, 28, 1), "gear_iron", -2.0),
  _g(_wall(183, 196, 34, -1), "gear_iron", 1.6),
  _g(_wall(275, 331, 27, -1), "gear_iron", -1.2)]
 specs["gate"] = [
  _g(_wall(169, 305, 39, 1), "gear_iron", -2.0),
  _g(_wall(317, 375, 39, 1), "gear_iron", -2.0),
  _g(_wall(247, 330, 82, 1), "gear_brass", 1.0)]
 specs["gateB"] = [
  _g(_wall(252, 375, 39, -1), "gear_iron", -2.0),
  _g(_wall(399, 307, 39, -1), "gear_iron", -2.0),
  _g(_wall(325, 339, 82, -1), "gear_brass", 1.0)]
 dials["hall"] = [Transform2D(Vector2(29, -5), Vector2(0, 28), Vector2(60, 508))]
 dials["farm"] = [_flat(379, 262, 26, 25)]
 dials["lumber"] = [Transform2D(Vector2(25, -10), Vector2(0, 26), Vector2(320, 345))]
 dials["stone"] = [_wall(372, 257, 29, -1)]
 dials["coal"] = [_wall(372, 257, 29, -1)]
 dials["iron"] = [_wall(330, 302, 27, -1)]
 dials["gate"] = [_wall(34, 208, 28, 1), _wall(409, 429, 28, 1)]
 dials["gateB"] = [_wall(155, 428, 28, -1), _wall(533, 204, 28, -1)]
 # 单位UV坐标; 半径为投影前值, 转速比按齿数反向啮合
 specs["generator"] = [
  _g(_wall(0.30046, 0.59882, 0.15521, 1), "gear_iron", 1.0),
  _g(_wall(0.42588, 0.72815, 0.05039, 1), "gear_brass", -2.4)]
 specs["plant"] = [
  _g(_wall(0.68825, 0.59263, 0.07188, -1), "gear_iron", 1.0),
  _g(_wall(0.76167, 0.5751, 0.04127, -1), "gear_brass", -1.8)]
 # 巢都: 右墙20齿与12齿反向啮合, 左墙16齿独立转动
 specs["hive"] = [
  _g(_wall(0.70486, 0.6903, 0.06245, -1), "gear_iron", 0.9),
  _g(_wall(0.76619, 0.6233, 0.0347, -1), "gear_brass", -1.5),
  _g(_wall(0.29514, 0.6903, 0.04684, 1), "gear_iron", 1.125)]
 # 仓库20齿与10齿反向啮合; 发电塔飞轮独立转动
 specs["warehouse"] = [
  _front(0.462, 0.24879, 0.14332, 0.02303, 0.5, Color.WHITE),
  _front(0.60062, 0.38203, 0.07166, 0.02303, -1.0, Color(1.0, 0.80, 0.66))]
 specs["relay"] = [_front(0.33592, 0.67314, 0.11602, 0.02578, 0.8, Color.WHITE)]
 dials["warehouse"] = [_flat(0.42581, 0.61458, 0.02252, 0.01818), _wall(0.64839, 0.6797, 0.01843, 1)]
 dials["relay"] = [_flat(0.47721, 0.71041, 0.02965, 0.02394)]
 specs["lab"] = [
  _g(_wall(0.13126, 0.63646, 0.08612, 1), "gear_iron", 0.900),
  _g(_wall(0.21803, 0.65772, 0.05167, 1), "gear_brass", -1.500),
  _g(_wall(0.86028, 0.67248, 0.05741, -1), "gear_iron", 1.286)]
 # 工程中心: 16齿与10齿反向啮合, 炮架齿轮独立; 飞轮在 power_fx
 specs["engineering"] = [
  _g(_wall(0.20821, 0.66917, 0.0496, 1), "gear_brass", 0.9),
  _g(_wall(0.24942, 0.70666, 0.0261, 1), "gear_iron", -1.44),
  _g(_wall(0.7547, 0.71869, 0.0444, -1), "gear_brass", 0.5)]
 dials["engineering"] = [_flat(0.37306, 0.75192, 0.02611, 0.02108)]
 var small:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(HOME+"fittings.json"))
 for key:String in small:
  var a:Array=small[key]
  # UV anchors in a unit source rectangle, matched to each roof variant.
  widths[key]=1.0
  if a[2]>0:specs[key]=[_g(_wall(a[0],a[1],a[2]/.707,1),"gear_iron",.82)]
  if a[5]>0:dials[key]=[_wall(a[3],a[4],a[5]/.707,-1)]

func animate(g, b: Dictionary, k: String, rect: Rect2) -> void:
 if not widths.has(k) or tex.size() < 7:
  return
 var width: float = widths[k]
 var s: float = rect.size.x / width
 var sy:float=rect.size.y if width==1.0 else s*(.94 if k.begins_with("gate") else 1.0)
 var to_screen: Transform2D = Transform2D(Vector2(s, 0), Vector2(0, sy), rect.position)
 var now: float = g.fx.power.clock(g, b)
 _tone = g.fx.power.tone(b)
 var id: int = b.get("id", 0)
 var phase: float = float(posmod(id * 37, 101)) * 0.173
 # 轻微负载波动，角度始终连续
 var drive: float = now * 0.85 + sin(now * 1.7 + phase) * 0.09 + phase
 if k in g.w.LABS:
  drive = float(g.fx.power.turn(b)) * 0.8 + phase
 if k == "farm":
  _mill(g, to_screen, rect, now * 0.72 + sin(now * 0.43 + phase) * 0.16 + phase)
 if specs.has(k):
  _train(g, to_screen, specs[k], drive, s/350.0 if width==1.0 else s)
 if k == "hall":
  _clock(g, to_screen, now)
 if dials.has(k):
  var list: Array = dials[k]
  for i: int in list.size():
   var local: Transform2D = list[i]
   var q: float = phase + float(i) * 2.1
   var a: float = sin(now * 0.8 + q) * 0.75 + sin(now * 2.9 + q) * 0.22 + sin(now * 11.0 + q) * 0.035
   if k == "engineering": # 指针即研究进度
    a = lerpf(-2.2, 2.2, float(g.fx.power.progress(b))) + a * 0.06
   var face: Transform2D = to_screen * local
   _disc(g, face, "dial", Color(0.88, 0.82, 0.74))
   _hand(g, face, a, 0.68, 0.15, Color.WHITE)
 g.draw_set_transform_matrix(Transform2D.IDENTITY)

func _load(n: String) -> Texture2D:
 var path: String = HOME + n + ".webp"
 if not ResourceLoader.exists(path):
  push_warning("drive: missing " + path)
  return null
 var t: Texture2D = load(path) as Texture2D
 if t == null:
  return null
 var im: Image = t.get_image()
 if im == null or im.is_compressed() or im.has_mipmaps():
  return t
 im.generate_mipmaps()
 return ImageTexture.create_from_image(im)

func _g(x: Transform2D, n: String, ratio: float) -> Dictionary:
 return {"x": x, "n": n, "ratio": ratio}

# -Y立面厚齿轮: 锚点在厚度中心, 转动面移到前表面
func _front(u: float, v: float, r: float, depth: float, ratio: float, tint: Color) -> Dictionary:
 var back: Vector2 = Vector2(0.707, -0.417) * depth
 var e: Dictionary = _g(_wall(u - back.x * 0.5, v - back.y * 0.5, r, 1.0), "gear_brass", ratio)
 e["back"] = back
 e["tint"] = tint
 return e

func _flat(x: float, y: float, rx: float, ry: float) -> Transform2D:
 return Transform2D(Vector2(rx, 0), Vector2(0, ry), Vector2(x, y))

func _wall(x: float, y: float, r: float, side: float) -> Transform2D:
 return Transform2D(Vector2(0.707, 0.417 * side) * r, Vector2(0, 0.807) * r, Vector2(x, y))

func _disc(g, x: Transform2D, n: String, tint: Color) -> void:
 var t: Texture2D = tex[n]
 g.draw_set_transform_matrix(x)
 g.draw_texture_rect(t, Rect2(-M, -M, M * 2.0, M * 2.0), false, tint * _tone)

func _gear(g, x: Transform2D, n: String, angle: float, tint: Color) -> void:
 var q: float = fposmod(angle, SECTOR) / SECTOR * 16.0
 var f: int = mini(int(q), 15)
 var rest: float = (q - float(f)) * SECTOR / 16.0
 var cell: Vector2 = Vector2(float(f % 4), floorf(float(f) / 4.0)) * 256.0
 var t: Texture2D = tex[n]
 g.draw_set_transform_matrix(x * Transform2D(rest, Vector2.ZERO))
 g.draw_texture_rect_region(t, Rect2(-M, -M, M * 2.0, M * 2.0), Rect2(cell, Vector2(256, 256)), tint * _tone)

func _train(g, root: Transform2D, list: Array, drive: float, s: float) -> void:
 # 厚齿轮先铺侧缘，盖住烘焙静齿
 for e: Dictionary in list:
  var back: Vector2 = e.get("back", Vector2.ZERO)
  if back == Vector2.ZERO:
   continue
  for i: int in 3:
   var rim: Transform2D = e["x"]
   rim.origin += back * (1.0 - float(i) * 0.33)
   _disc(g, root * rim * Transform2D(0.0, Vector2(1.06, 1.06), 0.0, Vector2.ZERO), "gear_plate", Color(0.62, 0.50, 0.36))
 # 先铺全部背板，避免小轮背板切断大轮
 for e: Dictionary in list:
  var local: Transform2D = e["x"]
  _disc(g, root * local * Transform2D(0.0, Vector2(1.06, 1.06), 0.0, Vector2.ZERO), "gear_plate", Color.WHITE)
 for e: Dictionary in list:
  var local: Transform2D = e["x"]
  var n: String = e["n"]
  var ratio: float = e["ratio"]
  var x: Transform2D = root * local
  var shadow: Transform2D = x
  shadow.origin += Vector2(3.0, 5.0) * s
  _gear(g, shadow, n, drive * ratio, Color(0, 0, 0, 0.55))
  var back: Vector2 = e.get("back", Vector2.ZERO)
  var tint: Color = e.get("tint", Color.WHITE)
  if back != Vector2.ZERO:
   for i: int in 2:
    var side: Transform2D = local
    side.origin += back * (0.36 - float(i) * 0.18)
    _gear(g, root * side, n, drive * ratio, tint * Color(0.42, 0.34, 0.27))
  _gear(g, x, n, drive * ratio, tint)

func _hand(g, face: Transform2D, angle: float, length: float, width: float, tint: Color) -> void:
 var t: Texture2D = tex["hand"]
 var h: float = length / 0.75
 g.draw_set_transform_matrix(face * Transform2D(angle, Vector2.ZERO))
 g.draw_texture_rect(t, Rect2(-width * 0.5, -h * 0.8, width, h), false, tint * _tone)

func _clock(g, root: Transform2D, now: float) -> void:
 var face: Transform2D = root * _flat(289, 316, 66, 59)
 _disc(g, face, "dial", Color.WHITE)
 var minute: float = 50.0 + now / 60.0
 _hand(g, face, (1.0 + minute / 60.0) * TAU / 12.0, 0.46, 0.17, Color.WHITE)
 _hand(g, face, minute * TAU / 60.0, 0.69, 0.13, Color.WHITE)
 # 擒纵式跳秒：急走、回弹、停住
 var part: float = fposmod(now, 1.0)
 var step: float = 1.0 - exp(-part * 16.0) * cos(part * 34.0)
 _hand(g, face, (floorf(now) + step) * TAU / 60.0, 0.77, 0.07, Color(1.5, 0.55, 0.38))

func _mill(g, root: Transform2D, rect: Rect2, angle: float) -> void:
 # 原图两根叶轴的实测共轭半径
 var plane: Transform2D = root * Transform2D(Vector2(120, -89), Vector2(81, 91), Vector2(327, 112))
 var spin: Transform2D = Transform2D(angle, Vector2.ZERO)
 var t: Texture2D = tex["sails"]
 var area: Rect2 = Rect2(-1.08, -1.08, 2.16, 2.16)
 var shadow: Transform2D = plane
 shadow.origin += root.basis_xform(Vector2(5, 9))
 g.draw_set_transform_matrix(shadow * spin)
 g.draw_texture_rect(t, area, false, Color(0, 0, 0, 0.32))
 g.draw_set_transform_matrix(plane * spin)
 g.draw_texture_rect(t, area, false, _tone)
 g.draw_set_transform_matrix(Transform2D.IDENTITY)
 var front: Texture2D = tex["farm_front"]
 g.draw_texture_rect(front, rect, false, _tone)
 var hub: Transform2D = plane * Transform2D(0.0, Vector2(0.27, 0.27), 0.0, Vector2.ZERO)
 _disc(g, hub, "gear_plate", Color.WHITE)
 _gear(g, hub, "gear_brass", angle, Color.WHITE)
