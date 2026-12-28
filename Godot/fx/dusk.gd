extends RefCounted

const COPPER: Color = Color(1.0, 0.47, 0.15)
const AMBER: Color = Color(1.0, 0.68, 0.30)
const SOOT: Color = Color(0.018, 0.024, 0.029)
const FIELD: Vector2 = Vector2(50.0, 29.0)
const FLAKES: int = 240
const RIBBONS: int = 15

# 每盏灯：贴图 UV 横、纵、半径占贴图宽的比例、亮度
var spots: Dictionary = {
 "warehouse": [
  Vector4(0.368, 0.507, 0.12, 0.9), Vector4(0.294, 0.488, 0.075, 0.9),
  Vector4(0.520, 0.621, 0.075, 0.9), Vector4(0.518, 0.733, 0.075, 0.9)],
 "relay": [
  Vector4(0.509, 0.411, 0.13, 1.0), Vector4(0.509, 0.065, 0.08, 0.9),
  Vector4(0.199, 0.710, 0.08, 0.8)],
 "hall": [
  Vector4(0.497, 0.447, 0.15, 0.65), Vector4(0.497, 0.754, 0.15, 1.0),
  Vector4(0.26, 0.71, 0.13, 0.8), Vector4(0.72, 0.71, 0.13, 0.8),
  Vector4(0.294, 0.394, 0.05, 0.6), Vector4(0.709, 0.394, 0.05, 0.6),
  Vector4(0.344, 0.94, 0.06, 1.0), Vector4(0.653, 0.94, 0.06, 1.0)],
 "tower": [
  Vector4(0.26, 0.495, 0.15, 0.8), Vector4(0.61, 0.507, 0.15, 0.8),
  Vector4(0.623, 0.726, 0.10, 0.5)],
 "farm": [
  Vector4(0.536, 0.695, 0.16, 0.65), Vector4(0.67, 0.68, 0.07, 0.5),
  Vector4(0.563, 0.774, 0.05, 1.0)],
 "iron": [
  Vector4(0.52, 0.82, 0.21, 1.15), Vector4(0.716, 0.752, 0.13, 1.0),
  Vector4(0.895, 0.728, 0.08, 0.5)],
 "lumber": [
  Vector4(0.354, 0.683, 0.17, 0.9), Vector4(0.61, 0.709, 0.12, 0.8),
  Vector4(0.793, 0.613, 0.09, 0.5), Vector4(0.558, 0.879, 0.06, 1.0)],
 "coal": [Vector4(0.80, 0.725, 0.09, 1.0), Vector4(0.898, 0.667, 0.09, 0.5)],
 "stone": [Vector4(0.80, 0.725, 0.09, 1.0), Vector4(0.898, 0.667, 0.09, 0.5)],
 "gate": [
  Vector4(0.171, 0.087, 0.12, 1.2), Vector4(0.829, 0.454, 0.12, 1.2),
  Vector4(0.06, 0.353, 0.05, 0.45), Vector4(0.72, 0.728, 0.05, 0.45)],
 "gateB": [
  Vector4(0.168, 0.445, 0.12, 1.2), Vector4(0.829, 0.078, 0.12, 1.2)],
 "row0": [
  Vector4(0.74, 0.575, 0.09, 0.9), Vector4(0.865, 0.52, 0.08, 0.8),
  Vector4(0.425, 0.805, 0.09, 1.0), Vector4(0.62, 0.832, 0.09, 0.9)],
 "row3": [
  Vector4(0.293, 0.583, 0.09, 0.8), Vector4(0.858, 0.545, 0.09, 0.9),
  Vector4(0.429, 0.834, 0.09, 1.0), Vector4(0.622, 0.829, 0.09, 0.9)],
 "row9": [
  Vector4(0.141, 0.696, 0.09, 0.8), Vector4(0.617, 0.662, 0.08, 0.8),
  Vector4(0.737, 0.624, 0.08, 0.9), Vector4(0.853, 0.546, 0.08, 0.8),
  Vector4(0.386, 0.843, 0.08, 0.9), Vector4(0.617, 0.825, 0.09, 1.0)],
 "row": [
  Vector4(0.43, 0.82, 0.10, 0.75), Vector4(0.62, 0.83, 0.10, 0.75),
  Vector4(0.86, 0.55, 0.09, 0.65)]
}
var flakes: Array[Vector4] = []
var ribbons: Array[Vector3] = []
var fires: Array[Vector4] = []
var pools: Dictionary = {}

func setup() -> void:
 var rng: RandomNumberGenerator = RandomNumberGenerator.new()
 rng.seed = 1847
 flakes.clear()
 ribbons.clear()
 for i: int in range(FLAKES):
  flakes.append(Vector4(rng.randf() * FIELD.x, rng.randf() * FIELD.y, rng.randf(), rng.randf() * TAU))
 for i: int in range(RIBBONS):
  ribbons.append(Vector3(rng.randf() * FIELD.x, rng.randf() * FIELD.y, rng.randf()))

func _hash(n: float) -> float:
 return fposmod(sin(n * 12.9898) * 43758.5453, 1.0)

# 炉火呼吸：非整数频率叠加，确定且不跳帧
func _flame(t: float, s: float) -> float:
 return 0.80 + 0.10 * sin(t * 2.1 + s) + 0.06 * sin(t * 5.3 + s * 2.7) + 0.04 * sin(t * 11.7 + s * 4.1)

# 每 27 秒一次供压不足，暗潮从市政厅向外传过全城
func _sag(t: float, distance: float) -> float:
 var x: float = (fposmod(t - distance * 0.11, 27.0) - 19.0) / 0.55
 return exp(-x * x)

func _health(g, b: Dictionary) -> float:
 var top: float = float(g.T[b["kind"]][6])
 return clampf(float(b["hp"]) / maxf(top, 1.0), 0.0, 1.0)

func ground(g) -> void:
 var last: Dictionary = pools
 pools = {}
 fires.clear()
 var z: float = g.zoom
 var t: float = g.now
 var lots: Dictionary = g.w.lots
 # 先铺煤污再铺灯火，相邻建筑的暗部不会盖掉光
 for layer: int in range(2):
  for id: Variant in lots:
   if not last.has(id):
    continue
   var b: Dictionary = lots[id]
   var r: Rect2i = b["rect"]
   var middle: Vector2 = Vector2(r.position) + Vector2(r.size) * 0.5
   var p: Vector2 = g.pt(middle)
   var span: float = float(r.size.x + r.size.y) * 0.5 * z
   if layer == 0:
    g.haze(p, Vector2(span * 2.0, span * 1.18), Color(SOOT, 0.34))
   else:
    var power: float = last[id]
    var q: Vector2 = p + Vector2(0.0, span * 0.20)
    g.haze(q, Vector2(span * 2.3, span * 1.30), Color(COPPER, 0.115 * power))
    g.haze(q, Vector2(span * 1.3, span * 0.72), Color(AMBER, 0.085 * power))
 _ribbons(g, z, t)

# 贴地灰蛇：细长灰线顺风爬行，战线始终清晰
func _ribbons(g, z: float, t: float) -> void:
 var size: Vector2 = g.screen()
 var center: Vector2 = g.mid(g.w.lots[1].rect)
 var left: Vector2 = -_origin(g, center) / z
 for i: int in range(ribbons.size()):
  var s: Vector3 = ribbons[i]
  var speed: float = 0.62 + s.z * 0.55
  var u: Vector2 = _wrap(Vector2(s.x, s.y) + Vector2(t * speed, t * speed * 0.24) - left)
  var head: Vector2 = u * z
  if head.x > size.x + z * 4.0 or head.y > size.y + z:
   continue
  # 接近循环边界时淡出，避免成段跳现
  var fade: float = _edge(u)
  var gust: float = pow(0.5 + 0.5 * sin(t * 0.31 + s.z * 17.0), 2.0)
  var points: PackedVector2Array = PackedVector2Array()
  var colors: PackedColorArray = PackedColorArray()
  for j: int in range(12):
   var f: float = float(j) / 11.0
   var bend: float = sin(f * 5.2 - t * 1.15 + s.z * 23.0) * 0.10 * f
   points.append(head + Vector2(-f * (1.8 + s.z * 1.5), -f * 0.52 + bend) * z)
   colors.append(Color(0.58, 0.62, 0.61, sin(f * PI) * 0.17 * gust * fade))
  g.draw_polyline_colors(points, colors, maxf(1.0, z * 0.026), true)

func lamp(g, b: Dictionary, k: String, rect: Rect2) -> void:
 var key: String = k
 if not spots.has(key):
  if not k.begins_with("row"):
   return
  key = "row"
 var t: float = g.now
 var id: int = b["id"]
 var seed: float = float(id) * 2.399
 var r: Rect2i = b["rect"]
 var middle: Vector2 = Vector2(r.position) + Vector2(r.size) * 0.5
 var center: Vector2 = g.mid(g.w.lots[1].rect)
 var health: float = _health(g, b)
 var hurt: float = 1.0 - health
 var sag: float = _sag(t, middle.distance_to(center))
 var hit: float = 0.0
 var tick: int = g.w.tick
 var flash: int = b["flash"]
 if tick > 0 and flash > 0 and tick >= flash:
  var carry: float = g.carry
  hit = exp(-(float(tick - flash) / 20.0 + carry) * 5.0)
 var live: float = g.fx.power.level(b)
 var list: Array = spots[key] if live > 0.0 else []
 var total: float = 0.0
 for i: int in range(list.size()):
  var s: Vector4 = list[i]
  var phase: float = seed + float(i) * 1.73
  var flame: float = _flame(t, phase)
  # 住户窗灯偶尔熄灭，过几秒再亮；受损建筑接触不良
  var out: float = 0.0
  if k.begins_with("row"):
   out = smoothstep(0.72, 0.92, sin(t * 0.13 + phase * 3.1)) * 0.85
  var fault: float = hurt * smoothstep(0.35, 0.8, sin(t * 6.1 + phase) * sin(t * 2.3 + phase * 1.9))
  var dim: float = clampf(maxf(out, fault) + sag * 0.55 + hit * 0.6, 0.0, 0.92)
  var power: float = flame * (1.0 - dim) * s.w * live
  total += power
  var p: Vector2 = rect.position + rect.size * Vector2(s.x, s.y)
  var d: float = s.z * rect.size.x
  if dim > 0.03:
   g.haze(p, Vector2(d * 1.7, d * 1.9), Color(SOOT, dim * 0.72 * live))
  g.haze(p, Vector2(d * 3.8, d * 3.2), Color(COPPER, 0.15 * power))
  g.haze(p, Vector2(d * 1.5, d * 1.5), Color(AMBER, 0.20 * power))
 var mean: float = total / float(maxi(list.size(), 1))
 pools[id] = mean * (1.35 if k == "hall" or k == "iron" else 1.0)
 if k == "relay":
  _crown(g, b, rect, live * (1.0 - sag * 0.5))
 if k == "hall":
  fires.append(Vector4(rect.position.x + rect.size.x * 0.18, rect.position.y + rect.size.y * 0.17, seed, 0.8))
  fires.append(Vector4(rect.position.x + rect.size.x * 0.81, rect.position.y + rect.size.y * 0.17, seed + 5.0, 0.8))
 elif k == "iron":
  fires.append(Vector4(rect.position.x + rect.size.x * 0.54, rect.position.y + rect.size.y * 0.78, seed, live))
 elif k == "lumber":
  fires.append(Vector4(rect.position.x + rect.size.x * 0.34, rect.position.y + rect.size.y * 0.04, seed, 0.6 * live))
 smoulder(g, b, k, rect)

# 发电塔：热脉冲沿炽芯上行，冠灯依次呼吸；断供时灯丝蒙暗。
func _crown(g, b: Dictionary, rect: Rect2, live: float) -> void:
 var t: float = g.fx.power.clock(g, b)
 var w: float = rect.size.x
 if live > 0.0:
  for i: int in 3:
   var u: float = fposmod(t * 0.32 + float(i) / 3.0, 1.0)
   var at: Vector2 = rect.position + rect.size * Vector2(0.509, lerpf(0.575, 0.245, u))
   g.haze(at, Vector2(0.15, 0.13) * w, Color(COPPER, 0.42 * sin(u * PI) * live))
 for i: int in 8:
  var a: float = TAU * float(i) / 8.0
  var p: Vector2 = rect.position + rect.size * Vector2(0.50912 + 0.11602 * cos(a), 0.15322 + 0.06845 * sin(a))
  if live < 0.99:
   g.haze(p, Vector2(0.060, 0.085) * w, Color(SOOT, 0.7 * (1.0 - live)))
  var glow: float = (0.22 + 0.78 * pow(0.5 + 0.5 * sin(t * 1.9 - a), 3.0)) * live
  if glow > 0.0:
   g.haze(p, Vector2(0.13, 0.12) * w, Color(COPPER, 0.30 * glow))
   g.haze(p, Vector2(0.046, 0.066) * w, Color(1.0, 0.80, 0.42, 0.85 * glow))

# 受损余火独立于灯火，停工后仍保留。
func smoulder(g, b: Dictionary, k: String, rect: Rect2) -> void:
 var z: float = g.zoom
 if not (spots.has(k) or k.begins_with("row")) or _health(g, b) >= 0.5 or rect.size.x <= z * 0.5:
  return
 var at: Vector2 = rect.get_center()
 fires.append(Vector4(at.x, at.y, float(b["id"]) * 2.399 + 9.0, 1.0))

func air(g) -> void:
 var z: float = g.zoom
 var t: float = g.now
 _embers(g, z, t)
 var size: Vector2 = g.screen()
 var center: Vector2 = g.mid(g.w.lots[1].rect)
 var hearth: Vector2 = _origin(g, center)
 var left: Vector2 = -hearth / z
 for i: int in range(flakes.size()):
  var s: Vector4 = flakes[i]
  var close: float = s.z * s.z
  var wind: Vector2 = Vector2(-0.46 - close * 0.62, 0.23 + close * 0.30) * t
  var sway: Vector2 = Vector2(sin(t * 0.7 + s.w), cos(t * 0.53 + s.w * 1.7) * 0.5) * 0.22
  var u: Vector2 = _wrap(Vector2(s.x, s.y) + wind + sway - left * (1.0 + close * 0.18))
  var p: Vector2 = u * z
  if p.x < -8.0 or p.y < -8.0 or p.x > size.x + 8.0 or p.y > size.y + 8.0:
   continue
  # 灰片翻身时才反光；飘近灯城染上铜色
  var turn: float = 0.35 + 0.65 * absf(sin(t * (0.8 + s.z) + s.w))
  var away: Vector2 = (p - hearth) / z
  var warm: float = exp(-(away.x * away.x + away.y * away.y * 2.6) / 34.0)
  var c: Color = Color(0.56, 0.61, 0.62).lerp(Color(1.0, 0.60, 0.30), warm * 0.75)
  c.a = (0.16 + close * 0.24) * turn * _edge(u)
  var long: float = z * (0.022 + close * 0.055)
  var angle: float = s.w + sin(t * 0.9 + s.w) * 1.2
  var arm: Vector2 = Vector2(cos(angle), sin(angle) * 0.6) * long
  g.draw_line(p - arm, p + arm, c, maxf(1.0, z * (0.018 + close * 0.026)), true)

func _embers(g, z: float, t: float) -> void:
 for f: Vector4 in fires:
  for i: int in range(6):
   var own: float = f.z + float(i) * 7.31
   var life: float = 2.6 + _hash(own) * 2.4
   var clock: float = t / life + _hash(own + 3.0)
   var turn: float = floorf(clock)
   var age: float = clock - turn
   var roll: float = _hash(own + fposmod(turn, 997.0) * 1.37)
   # 多数周期没有火星，稀疏才显得珍贵
   if roll > 0.48 * f.w:
    continue
   var side: float = roll * 4.0 - 1.0
   var x: float = side * 0.12 - age * age * 1.25 + sin(age * 9.0 + own) * 0.07
   var y: float = -age * (1.15 + roll) + age * age * 0.35
   var p: Vector2 = Vector2(f.x, f.y) + Vector2(x, y) * z
   var fade: float = smoothstep(0.0, 0.08, age) * pow(1.0 - age, 1.4)
   fade *= minf((0.48 * f.w - roll) * 16.0, 1.0)
   var c: Color = Color(1.0, 0.74, 0.34).lerp(Color(0.85, 0.20, 0.06), age)
   g.haze(p, Vector2.ONE * z * 0.24, Color(COPPER, fade * 0.22))
   var tail: Vector2 = Vector2(0.018 + age * 0.03, -0.035) * z
   g.draw_line(p - tail, p, Color(c, fade * 0.9), maxf(1.0, z * 0.026), true)

func _origin(g, center: Vector2) -> Vector2:
 var p: Vector2 = g.pt(center)
 return p

func _wrap(v: Vector2) -> Vector2:
 return Vector2(fposmod(v.x, FIELD.x), fposmod(v.y, FIELD.y)) - Vector2.ONE

func _edge(u: Vector2) -> float:
 var x: float = minf(u.x + 1.0, FIELD.x - 1.0 - u.x)
 var y: float = minf(u.y + 1.0, FIELD.y - 1.0 - u.y)
 return clampf(minf(x, y), 0.0, 1.0)
