extends RefCounted
# 用电建筑的运转表现。只读经济状态，随游戏时钟推进，暂停即静止。

const KINDS: Array[String] = ["lab", "engineering", "machine", "tesla"]
const COLD := Color(0.36, 0.40, 0.48)
const IDLE := Color(0.50, 0.55, 0.64) # 手动停工：冷暗但轮廓可辨
const HUB := Vector2(0.502, 0.182) # 天球仪圆心 UV
const BORE := 0.107 # 镂空半径，相对贴图宽度
const SUN := Vector3(-0.48, 0.62, 0.62)
const BRASS := Color(0.88, 0.66, 0.32)
const COPPER := Color(0.82, 0.43, 0.25)
const ICE := Color(0.50, 0.80, 1.0)
const RIB: Array[float] = [1.0, 0.6, 0.0, -0.6, -1.0]
const MARKS := 24
const WHEEL := Vector2(0.34833, 0.51183) # 工程中心飞轮轴心 UV
const ANVIL := Vector2(0.301, 0.752) # 汽锤砧面 UV
const HOT := Color(1.0, 0.66, 0.26)
const EMBER := Color(1.0, 0.42, 0.13)

# 飞轮前方的支架与汽锤顶，从原图取回
var _braces: Array[PackedVector2Array] = [
 PackedVector2Array([Vector2(0.3199, 0.5583), Vector2(0.3051, 0.5667), Vector2(0.3715, 0.6865), Vector2(0.3863, 0.6781)]),
 PackedVector2Array([Vector2(0.3078, 0.5659), Vector2(0.2938, 0.5591), Vector2(0.2534, 0.6451), Vector2(0.2674, 0.6518)]),
 PackedVector2Array([Vector2(0.2826, 0.6276), Vector2(0.2891, 0.6211), Vector2(0.3034, 0.6185), Vector2(0.3177, 0.6211), Vector2(0.3242, 0.6289), Vector2(0.3242, 0.6510), Vector2(0.2826, 0.6510)])]

const CREWED: Array[String] = ["lab", "engineering", "machine", "tesla", "generator", "plant", "warehouse", "relay"]
const STOP := 1.4 # 滑停秒数
const START := 2.0 # 起转秒数
const FULL: Dictionary = {
 "run": 1.0, "on": 1.0, "fume": 1.0, "lag": 0.0, "load": 0.0,
 "spin": 0.0, "turn": 0.0, "done": 0.0, "coil": 0.0}

# id -> 动力状态。run 手动启停，on 实际出力，fume 高处余烟，lag 时钟累计滞后。
# 从未停工的普通建筑不建档，视为满转。
var _units: Dictionary = {}
var _fresh := true # 新局或读档首帧直接取稳态
var _pts := PackedVector2Array()
var _cols := PackedColorArray()
var _idx := PackedInt32Array()

func reset() -> void:
 _units.clear()
 _fresh = true

# 玩家手动停工的即时状态；画面读取下面的渐变量。
func halted(b: Dictionary) -> bool:
 return bool(b.get("disabled", false))

func _unit(b: Dictionary) -> Dictionary:
 return _units.get(b.get("id", -1), FULL)

# 设施时钟：随出力快慢推进，相位始终连续。
func clock(g, b: Dictionary) -> float:
 return float(g.now) - float(_unit(b).lag)

func step(g, dt: float) -> void:
 dt = maxf(dt, 0.0)
 var lots: Dictionary = g.w.lots
 for id: int in lots:
  var b: Dictionary = lots[id]
  var mine: bool = g.w.topic_for(b.kind) != ""
  var share: float = g.w.progress_for(b.kind) / 100.0 if mine else 0.0
  var off: bool = halted(b)
  var crewed: bool = CREWED.has(b.kind)
  var manned: bool = not crewed or bool(b.get("staffed", false))
  if not _units.has(id):
   if not off and not crewed:
    continue
   var full: float = 0.0 if (off and _fresh) or not manned else 1.0
   _units[id] = {
    "run": 0.0 if off and _fresh else 1.0, "on": full, "fume": full, "lag": 0.0,
    "load": full if mine else 0.0, "spin": 1.0 if mine else 0.14,
    "turn": float(id) * 1.7, "done": share if mine else 0.0, "coil": float(g.w.coil_ratio(b))}
  var s: Dictionary = _units[id]
  var live: bool = manned and not off
  var goal: float = 1.0 if live else 0.0
  s.run = move_toward(float(s.run), 0.0 if off else 1.0, dt / (STOP if off else START))
  s.on = move_toward(float(s.on), goal, dt / (START if live else STOP))
  s.fume = move_toward(float(s.fume), goal, dt / (3.0 if live else 2.6))
  var pace: float = smoothstep(0.0, 1.0, float(s.on))
  s.lag = float(s.lag) + dt * (1.0 - pace)
  if b.kind == "tesla":
   # 满转时如实显示蓄电，启停途中渐变
   var raw: float = g.w.coil_ratio(b)
   if live and float(s.on) >= 1.0:
    s.coil = raw
   else:
    s.coil = move_toward(float(s.coil), raw, dt * (3.0 if live else 1.0 / STOP))
  elif b.kind in g.w.LABS:
   s.load = move_toward(float(s.load), 1.0 if mine and live else 0.0, dt * 0.7)
   s.spin = move_toward(float(s.spin), 1.0 if mine else 0.14, dt * 0.7)
   s.turn = float(s.turn) + float(s.spin) * pace * 2.4 * dt
   s.done = move_toward(float(s.done), share if mine else 0.0, dt * 0.5)
 for old: int in _units.keys():
  if not lots.has(old):
   _units.erase(old)
 _fresh = false

func level(b: Dictionary) -> float:
 return smoothstep(0.0, 1.0, float(_unit(b).on))

func fume(b: Dictionary) -> float:
 return float(_unit(b).fume)

func charge(b: Dictionary) -> float:
 return float(_unit(b).coil)

func turn(b: Dictionary) -> float:
 return float(_unit(b).turn)

func effort(b: Dictionary) -> float:
 return float(_unit(b).load)

func progress(b: Dictionary) -> float:
 return float(_unit(b).done)

# 手动停工渐入 IDLE，用电建筑断电渐入 COLD。
func tone(b: Dictionary) -> Color:
 var run: float = smoothstep(0.0, 1.0, float(_unit(b).run))
 if not KINDS.has(b.kind) and not (b.kind in ["warehouse", "relay"]):
  return IDLE.lerp(Color.WHITE, run)
 return IDLE.lerp(COLD, run).lerp(Color.WHITE, level(b))

# 挖去贴图里静止的内环，保留外圈刻度盘。
func hollow(tex: Texture2D) -> Texture2D:
 var img: Image = tex.get_image()
 if img == null:
  return tex
 if img.is_compressed():
  img.decompress()
 img.convert(Image.FORMAT_RGBA8)
 var wide := float(img.get_width())
 var hub := HUB * Vector2(img.get_size())
 var bore := BORE * wide
 var from := Vector2i(hub - Vector2.ONE * bore)
 var span := ceili(bore * 2.0) + 1
 for y in range(from.y, from.y + span):
  for x in range(from.x, from.x + span):
   var c: Color = img.get_pixel(x, y)
   c.a *= smoothstep(bore - wide * 0.004, bore, Vector2(x, y).distance_to(hub))
   img.set_pixel(x, y, c)
 if img.has_mipmaps():
  img.generate_mipmaps()
 return ImageTexture.create_from_image(img)

func draw(g, b: Dictionary, r: Rect2) -> void:
 if not KINDS.has(b.kind):
  return
 var s: Dictionary = _unit(b)
 var on := level(b)
 if b.kind == "lab":
  _orrery(g, s, r, on, tone(b))
 elif b.kind == "engineering":
  _forge(g, s, r, on, tone(b))
 elif on > 0.0:
  var phase := float(posmod(int(b.get("id", 0)) * 37, 101)) * 0.173
  if b.kind == "machine":
   _breech(g, r, on, phase)
  else:
   _charge(g, b, r, on, phase)

# 天球仪：整具一次三角网绘制，远半环、核心、近半环依次叠放。
func _orrery(g, s: Dictionary, r: Rect2, on: float, dim: Color) -> void:
 var w := r.size.x
 var c := r.position + r.size * HUB
 var push: float = s.load
 var spin: float = s.turn
 var done: float = s.done
 var brass := BRASS * dim
 var copper := COPPER * dim
 var segs := clampi(roundi(w * 0.08), 16, 36)
 var thick := maxf(w * 0.0062, 1.2)
 var axis := Vector3(0.25, 1.0, 0.0).normalized()
 var outer := Basis(axis, spin * 0.65 + 0.5)
 var inner := Basis(Vector3(1.0, 0.35, 0.0).normalized(), spin + 0.9)
 var plane := Basis(Vector3.BACK, 0.35 + 0.25 * sin(spin * 0.2)) * Basis(Vector3.RIGHT, 1.12)
 _pts.clear()
 _cols.clear()
 _idx.clear()
 _ball(c, w * 0.113, Color(0.07, 0.12, 0.17, 0.5), Color(0.035, 0.05, 0.075, 0.7), 0.0, 28)
 # 研究进度逐格点亮外圈刻度
 for i in MARKS:
  var lit := clampf(done * float(MARKS) - float(i), 0.0, 1.0) * push * on
  if lit <= 0.0:
   break
  var d := Vector2.from_angle(TAU * float(i) / float(MARKS) - PI * 0.5)
  var side := d.orthogonal() * maxf(w * 0.0028, 0.8)
  var ink := Color(ICE, 0.85 * lit)
  var m := _pts.size()
  _put(c + d * w * 0.114 + side, ink)
  _put(c + d * w * 0.114 - side, ink)
  _put(c + d * w * 0.125 + side, ink)
  _put(c + d * w * 0.125 - side, ink)
  _quad(m, m + 1, m + 2, m + 3)
 var frames: Array[Basis] = [outer, inner, plane, plane]
 var bases: Array[int] = [
  _ring(c, outer, w * 0.102, thick, brass, segs),
  _ring(c, inner, w * 0.091, thick * 0.9, copper, segs),
  _ring(c, plane, w * 0.076, thick * 0.6, brass, segs),
  _ring(c, plane, w * 0.052, thick * 0.55, brass, segs)
 ]
 for i in 4:
  _half(bases[i], frames[i], segs, false)
 var head := spin * 1.35
 var twin := 2.1 - spin * 1.9
 if on > 0.0:
  var ray := Color(ICE, on * (0.18 + 0.72 * push))
  _trail(c, plane, w * 0.076, thick * 1.5, head, lerpf(0.5, 2.5, push), ray)
  _trail(c, plane, w * 0.052, thick * 1.2, twin, -lerpf(0.3, 1.8, push), Color(ray, ray.a * 0.7))
 _planet(c, plane, w * 0.076, w * 0.0135, head, copper, false)
 _planet(c, plane, w * 0.052, w * 0.0095, twin, brass, false)
 var power := on * (0.3 + 0.7 * push)
 var size := w * (0.021 + push * (0.005 + 0.005 * done + 0.0015 * sin(spin * 1.5)))
 var glass := Color(0.30, 0.36, 0.42).lerp(Color(0.90, 0.97, 1.0), power)
 _ball(c, size, glass, Color(0.10, 0.14, 0.19).lerp(Color(0.32, 0.66, 0.98), power), 0.25)
 for i in 4:
  _half(bases[i], frames[i], segs, true)
 _planet(c, plane, w * 0.076, w * 0.0135, head, copper, true)
 _planet(c, plane, w * 0.052, w * 0.0095, twin, brass, true)
 var pin := Vector2(axis.x, -axis.y) * w * 0.106
 for at: Vector2 in [c + pin, c - pin]:
  _ball(at, w * 0.0085, brass.lightened(0.35), brass.darkened(0.5))
 RenderingServer.canvas_item_add_triangle_array(g.get_canvas_item(), _idx, _pts, _cols)
 if on <= 0.0:
  return
 g.haze(c, Vector2.ONE * w * (0.15 + 0.15 * push), Color(0.42, 0.72, 1.0, on * (0.08 + 0.30 * push)))
 if push > 0.0:
  g.haze(c + Vector2(0.0, 0.15) * w, Vector2(0.36, 0.15) * w, Color(ICE, 0.17 * push * on))
  _puff(g, r, Vector2(0.352, 0.665), 1.7, 0.0, push * on)
  _puff(g, r, Vector2(0.664, 0.655), 1.7, 0.5, push * on)

# 工程中心：不透明护板盖住烘焙轮辐，其上画转动飞轮，再补回前景支架。
func _forge(g, s: Dictionary, r: Rect2, on: float, dim: Color) -> void:
 var w: float = r.size.x
 var push: float = float(s.load) * on
 var spin: float = float(s.turn) * 0.5
 # 汽锤节拍取自同一转角，停机时一并停住
 var beat: float = float(s.turn) / PI
 var u: float = fposmod(beat, 1.0)
 var flash: float = exp(-u * 7.0)
 var ax: Vector2 = Vector2(0.12529, 0.07392) * r.size
 var ay: Vector2 = Vector2(0.0, 0.14306) * r.size
 var out: Vector2 = Vector2(-0.16486, 0.09726) * r.size
 var mid: Vector2 = r.position + r.size * WHEEL
 var face: Vector2 = mid + out * 0.07
 var segs: int = clampi(roundi(w * 0.1), 20, 44)
 var brass: Color = (BRASS * dim).darkened(0.22)
 var copper: Color = (COPPER * dim).darkened(0.25)
 var edge: Color = copper.darkened(0.7)
 var iron: Color = Color(0.15, 0.12, 0.11) * dim
 var glow: Color = iron.lerp(Color(0.80, 0.30, 0.08), push * (0.36 + 0.16 * flash))
 _pts.clear()
 _cols.clear()
 _idx.clear()
 _rim(face, ax, ay, [0.0, 0.9], [edge, copper.darkened(0.5)], segs, 0.0)
 _rim(mid, ax, ay, [0.0, 0.34, 0.62, 0.86], [glow, glow, iron, iron.darkened(0.5)], segs, 0.0)
 var half: float = maxf(w * 0.0078, 1.0)
 for i: int in 8:
  var a: float = spin + TAU * float(i) / 8.0
  var d: Vector2 = ax * cos(a) + ay * sin(a)
  var side: Vector2 = d.orthogonal().normalized() * half
  _bar(mid + d * 0.16, mid + d * 0.86, side, copper.darkened(0.5), copper.lightened(0.08 + 0.24 * absf(side.y) / half))
 _drum(mid, mid + out * 0.09, ax * 0.25, ay * 0.25, brass, 20)
 _rim(face, ax, ay, [0.815, 0.83, 0.865, 0.885, 0.945, 0.965, 1.0, 1.015],
  [edge, brass, brass, copper, copper, brass, brass.darkened(0.25), Color(edge, 0.0)], segs, 0.22)
 if w > 90.0:
  for i: int in 16:
   var a: float = spin + TAU * (float(i) + 0.5) / 16.0
   _ball(face + (ax * cos(a) + ay * sin(a)) * 0.915, maxf(w * 0.0042, 1.0), brass.lightened(0.35), edge, 0.3, 6)
 # 研究进度沿轮缘顺时针点亮
 for i: int in MARKS:
  var lit: float = clampf(float(s.done) * float(MARKS) - float(i), 0.0, 1.0) * push
  if lit <= 0.0:
   break
  var a: float = TAU * float(i) / float(MARKS) - PI * 0.5
  var d: Vector2 = ax * cos(a) + ay * sin(a)
  var side: Vector2 = (ay * cos(a) - ax * sin(a)).normalized() * maxf(w * 0.0055, 1.4)
  _bar(face + d * 0.94, face + d * 1.005, side, Color(EMBER, 0.75 * lit), Color(1.0, 0.86, 0.52, lit))
 _flush(g)
 var skin: Texture2D = g.art.get("engineering") as Texture2D
 if skin != null:
  var root: Transform2D = Transform2D(Vector2(r.size.x, 0.0), Vector2(0.0, r.size.y), r.position)
  for cut: PackedVector2Array in _braces:
   g.draw_colored_polygon(root * cut, dim, cut, skin)
 var tip: Vector2 = mid + out * 0.26
 _drum(mid + out * 0.09, tip, ax * 0.215, ay * 0.215, copper, 20)
 _ball(tip + (ax * cos(spin) + ay * sin(spin)) * 0.14, maxf(w * 0.006, 1.2), brass.lightened(0.4), edge, 0.3, 8)
 if push > 0.0:
  var anvil: Vector2 = r.position + r.size * ANVIL
  g.haze(anvil + Vector2(0.0, 0.03) * w, Vector2(0.34, 0.17) * w, Color(EMBER, push * (0.08 + 0.22 * flash)))
  g.haze(anvil, Vector2(0.11, 0.09) * w * (1.0 + 0.5 * flash), Color(HOT, push * (0.28 + 0.55 * flash)))
  g.haze(r.position + r.size * Vector2(0.553, 0.592), Vector2(0.13, 0.08) * w, Color(HOT, push * (0.22 + 0.05 * sin(spin * 6.0))))
  _puff(g, r, Vector2(0.303, 0.622), 1.0, beat - float(g.now), push)
  _sparks(anvil, w, u, posmod(floori(beat), 997), push)
 _flush(g)

func _sparks(at: Vector2, w: float, u: float, serial: int, gain: float) -> void:
 for i: int in 10:
  var k: float = fposmod(sin(float(serial * 13 + i * 7) * 12.9898) * 43758.5453, 1.0)
  var j: float = fposmod(k * 17.31, 1.0)
  var life: float = u / (0.28 + 0.30 * j)
  if life >= 1.0:
   continue
  var v: Vector2 = Vector2((k - 0.5) * 0.26, -0.05 - 0.09 * j) * w
  var head: Vector2 = at + v * life + Vector2(0.0, 0.10 * w * life * life)
  var flow: Vector2 = v + Vector2(0.0, 0.20 * w * life)
  var tail: Vector2 = head - flow * 0.12 * minf(life * 6.0, 1.0)
  var side: Vector2 = flow.normalized().orthogonal() * maxf(w * 0.0032, 1.1)
  var fade: float = (1.0 - life) * gain
  _bar(tail, head, side, Color(EMBER, 0.7 * fade), Color(1.0, 0.90, 0.60, fade))

func _flush(g) -> void:
 if not _idx.is_empty():
  RenderingServer.canvas_item_add_triangle_array(g.get_canvas_item(), _idx, _pts, _cols)
 _pts.clear()
 _cols.clear()
 _idx.clear()

# 斜面上的同心色带，明暗固定于世界光向。
func _rim(c: Vector2, ax: Vector2, ay: Vector2, radii: Array[float], inks: Array[Color], segs: int, glint: float) -> void:
 var base: int = _pts.size()
 var n: int = radii.size()
 for i: int in segs:
  var a: float = TAU * float(i) / float(segs)
  var d: Vector2 = ax * cos(a) + ay * sin(a)
  var lum: float = 1.0 - glint * sin(a + 0.5)
  for k: int in n:
   var ink: Color = inks[k]
   _put(c + d * radii[k], Color(ink.r * lum, ink.g * lum, ink.b * lum, ink.a))
 for i: int in segs:
  var p: int = base + i * n
  var q: int = base + ((i + 1) % segs) * n
  for k: int in n - 1:
   _quad(p + k, q + k, p + k + 1, q + k + 1)

# 沿轴向伸出的短圆柱，只画朝向镜头的半圈侧壁与端面。
func _drum(back: Vector2, front: Vector2, ax: Vector2, ay: Vector2, metal: Color, segs: int) -> void:
 var base: int = _pts.size()
 for i: int in 13:
  var t: float = float(i) / 12.0
  var a: float = PI * (t - 0.755)
  var d: Vector2 = ax * cos(a) + ay * sin(a)
  var ink: Color = metal.darkened(0.6 - 0.45 * sin(t * PI))
  _put(back + d, ink)
  _put(front + d, ink)
 for i: int in 12:
  var p: int = base + i * 2
  _quad(p, p + 1, p + 2, p + 3)
 var dark: Color = metal.darkened(0.65)
 _rim(front, ax, ay, [0.0, 0.34, 0.42, 0.86, 1.0], [dark, dark, metal, metal, metal.darkened(0.45)], segs, 0.18)

func _bar(from: Vector2, to: Vector2, side: Vector2, edge: Color, lit: Color) -> void:
 var base: int = _pts.size()
 var inks: Array[Color] = [Color(edge, 0.0), edge, lit, edge, Color(edge, 0.0)]
 for at: Vector2 in [from, to]:
  for k: int in 5:
   _put(at + side * RIB[k], inks[k])
 for k: int in 4:
  _quad(base + k, base + k + 1, base + k + 5, base + k + 6)

# 机枪塔：炉缝余热与锅炉短汽，枪身动作在 ordnance。
func _breech(g, r: Rect2, on: float, phase: float) -> void:
 var w := r.size.x
 var now: float = g.now
 var heat := Color(1.0, 0.56, 0.23, on * (0.32 + 0.07 * sin(now * 2.1 + phase)))
 for uv: Vector2 in [Vector2(0.343, 0.534), Vector2(0.657, 0.530)]:
  g.haze(r.position + r.size * uv, Vector2(0.17, 0.10) * w, heat)
 g.haze(r.position + r.size * Vector2(0.498, 0.768), Vector2.ONE * w * 0.10, heat)
 _puff(g, r, Vector2(0.877, 0.455), 3.4, phase, on * 0.8)

# 放电塔：待命时微光缓行；有敌时按原生进度自下而上点亮线圈。
func _charge(g, b: Dictionary, r: Rect2, on: float, phase: float) -> void:
 var w := r.size.x
 var now: float = g.now
 var fill: float = charge(b)
 for i in 6:
  var lit := clampf(fill * 6.4 - float(i), 0.0, 1.0) * on
  if lit <= 0.0:
   break
  var k := float(i) / 5.0
  var ring := r.position + r.size * Vector2(0.5, lerpf(0.60, 0.27, k))
  var span := Vector2(lerpf(0.38, 0.24, k), 0.08) * w
  g.haze(ring, span, Color(0.42, 0.72, 1.0, 0.70 * lit))
  g.haze(ring, span * 0.6, Color(0.88, 0.96, 1.0, 0.60 * lit))
 for i in 3:
  var u := fposmod(now * 0.34 + phase + float(i) / 3.0, 1.0)
  var at := r.position + r.size * Vector2(0.5, lerpf(0.58, 0.25, u))
  var tint := Color(0.38, 0.64, 1.0, on * 0.24 * (1.0 - fill) * sin(u * PI))
  g.haze(at, Vector2(lerpf(0.34, 0.22, u), 0.085) * w, tint)
 var posts: Array[Vector2] = [Vector2(0.109, 0.509), Vector2(0.5, 0.739), Vector2(0.886, 0.509)]
 for i in 3:
  var beat := pow(0.5 + 0.5 * sin(now * 2.2 + phase - float(i) * TAU / 3.0), 3.0)
  g.haze(r.position + r.size * posts[i], Vector2.ONE * w * 0.12, Color(ICE, on * (0.14 + 0.18 * beat + 0.36 * fill)))
 for uv: Vector2 in [Vector2(0.330, 0.727), Vector2(0.668, 0.727)]:
  g.haze(r.position + r.size * uv, Vector2.ONE * w * 0.085, Color(ICE, on * 0.34))

# 短促泄汽：周期前四成喷出，其余时间无绘制。
func _puff(g, r: Rect2, uv: Vector2, period: float, shift: float, gain: float) -> void:
 var t := fposmod(float(g.now) / period + shift, 1.0) / 0.4
 var w := r.size.x
 for i in 2:
  var u := t - float(i) * 0.16
  if u <= 0.0 or u >= 1.0:
   continue
  var rise := 1.0 - (1.0 - u) * (1.0 - u)
  var at := r.position + r.size * uv + Vector2(0.025 * u, -0.10 * rise) * w
  var fade := minf(u * 8.0, 1.0) * (1.0 - u) * 0.42 * gain
  g.haze(at, Vector2.ONE * w * (0.035 + 0.075 * rise), Color(0.86, 0.89, 0.92, fade))

func _put(p: Vector2, c: Color) -> void:
 _pts.append(p)
 _cols.append(c)

func _quad(a: int, b: int, c: int, d: int) -> void:
 _idx.append(a)
 _idx.append(b)
 _idx.append(c)
 _idx.append(c)
 _idx.append(b)
 _idx.append(d)

func _ring(c: Vector2, f: Basis, rad: float, wide: float, metal: Color, segs: int) -> int:
 var base := _pts.size()
 var side := Vector2.UP
 for i in segs:
  var a := TAU * float(i) / float(segs)
  var p := f.x * cos(a) + f.y * sin(a)
  var d := f.y * cos(a) - f.x * sin(a)
  var flat := Vector2(d.x, -d.y)
  if flat.length() > 0.05:
   side = flat.normalized().orthogonal()
  var at := c + Vector2(p.x, -p.y) * rad
  var near := 0.5 + 0.5 * p.z
  var reach := side * maxf(wide * (0.75 + 0.35 * near), 1.0)
  var body := metal.darkened(0.5 - 0.4 * near)
  var edge := body.darkened(0.5)
  var lit := body.lightened(0.12 + 0.6 * pow(maxf(0.0, p.dot(SUN)), 6.0))
  var clear := Color(edge, 0.0)
  _put(at + reach * RIB[0], clear)
  _put(at + reach * RIB[1], edge)
  _put(at + reach * RIB[2], lit)
  _put(at + reach * RIB[3], edge)
  _put(at + reach * RIB[4], clear)
 return base

func _half(base: int, f: Basis, segs: int, front: bool) -> void:
 for i in segs:
  var a := TAU * (float(i) + 0.5) / float(segs)
  if (f.x.z * cos(a) + f.y.z * sin(a) >= 0.0) != front:
   continue
  var p := base + i * 5
  var q := base + ((i + 1) % segs) * 5
  for k in 4:
   _quad(p + k, q + k, p + k + 1, q + k + 1)

func _trail(c: Vector2, f: Basis, rad: float, wide: float, head: float, sweep: float, col: Color) -> void:
 var base := _pts.size()
 for i in 15:
  var t := float(i) / 14.0
  var a := head - sweep * t
  var p := f.x * cos(a) + f.y * sin(a)
  var d := f.y * cos(a) - f.x * sin(a)
  var side := Vector2(d.x, -d.y).normalized().orthogonal() * wide * (1.0 - 0.6 * t)
  var at := c + Vector2(p.x, -p.y) * rad
  _put(at + side, Color(col, 0.0))
  _put(at, Color(col, col.a * (1.0 - t) * (0.7 + 0.3 * p.z)))
  _put(at - side, Color(col, 0.0))
 for i in 14:
  var p := base + i * 3
  _quad(p, p + 3, p + 1, p + 4)
  _quad(p + 1, p + 4, p + 2, p + 5)

func _planet(c: Vector2, f: Basis, rad: float, size: float, a: float, metal: Color, front: bool) -> void:
 var p := f.x * cos(a) + f.y * sin(a)
 if (p.z >= 0.0) != front:
  return
 var at := c + Vector2(p.x, -p.y) * rad
 _ball(at, maxf(size * (0.9 + 0.15 * p.z), 1.6), metal.lightened(0.45), metal.darkened(0.55))

func _ball(at: Vector2, rad: float, lit: Color, rim: Color, shift: float = 0.3, n: int = 14) -> void:
 var base := _pts.size()
 var body := maxf(rad - 1.2, rad * 0.65)
 _put(at - Vector2(shift, shift) * rad, lit)
 for i in n:
  var d := Vector2.from_angle(TAU * float(i) / float(n))
  _put(at + d * body, rim)
  _put(at + d * rad, Color(rim, 0.0))
 for i in n:
  var p := base + 1 + i * 2
  var q := base + 1 + ((i + 1) % n) * 2
  _idx.append(base)
  _idx.append(p)
  _idx.append(q)
  _quad(p, p + 1, q, q + 1)
