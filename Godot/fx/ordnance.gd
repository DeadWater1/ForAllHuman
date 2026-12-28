extends RefCounted
# 炮塔：索敌、扫视、转头、后坐、炮口火焰、曳光弹。角度均为格坐标角度。

const DIRS := 64
const COLS := 8
const CELL := 192.0
const SPAN := 1.9 * 0.70710678 # 单帧宽度，单位为 zoom
const LIFT := 0.5709 # 1 格高度对应的屏幕 zoom
const AIM_Z := 0.16 # 相机注视高度，与 Blender 脚本一致
const GUN_Z := 0.20
const REACH := 0.83
const KICK := 0.075
const PIVOT := Vector2(143.0 / 326.0, 124.0 / 414.0)
const SIGHT := 8.5 # 略大于射程，提前瞄准；不影响战斗
const FLIGHT := 0.09
const INK := Color(0.07, 0.06, 0.05)
const GAT_Z := 0.30
const GAT_REACH := 1.05
const GAT_KICK := 0.06
const CROWN := Vector2(0.502, 0.116) # 放电塔玻璃球心在贴图中的 UV
const STRUCK := Vector2(0.0, -0.2) # 命中点离地高度，单位为 zoom
const STRIKES: Array[float] = [0.0, 0.055, 0.125] # 主击与两次回击的时刻

var _heads: Array[Texture2D] = []
var _guns: Dictionary = {}
var _where: Dictionary = {}
var _time := 0.0
var _last := -1
var _turn := 0
var _crown := Vector2(0.0, -1.35) # 塔顶相对地面中心的偏移，单位为 zoom
var _ion: GradientTexture2D
var _rng := RandomNumberGenerator.new()
var _volts: Dictionary = {} # 每次齐射缓存一张网格，回击时才重建
var _idle: Array[ArrayMesh] = []
var _verts := PackedVector2Array()
var _uvs := PackedVector2Array()
var _tints := PackedColorArray()
var _under := PackedInt32Array()
var _index := PackedInt32Array()

func setup() -> void:
 _heads.clear()
 for i in 3:
  var t: Texture2D = _fetch("res://art/fx/turret_%d.png" % i)
  if t != null:
   _heads.append(t)
 _ion = _ionize()
 reset()

func _fetch(path: String) -> Texture2D:
 if ResourceLoader.exists(path):
  return load(path) as Texture2D
 push_warning("缺少炮塔资产: " + path)
 return null

func reset() -> void:
 _guns.clear()
 _volts.clear()
 _where.clear()
 _time = 0.0
 _last = -1
 _turn = 0

func _key(c: Vector2) -> Vector2i:
 return Vector2i((c * 4.0).round())

func _gun(g, b: Dictionary) -> Dictionary:
 var id: int = b.get("id", -1)
 if _guns.has(id):
  return _guns[id]
 var c: Vector2 = g.mid(b.rect)
 var hub: Vector2 = g.mid(g.w.lots[1].rect)
 var out: Vector2 = c - hub
 var home: float = out.angle() if out.length() > 0.1 else -PI * 0.5
 var s := {
  "c": c, "home": home, "ang": home, "phase": fposmod(float(id) * 2.399, TAU),
  "unit": -1, "pos": c, "hold": 0.0, "age": 99.0,
  "pivot": Vector2.ZERO, "seen": false, "fire_ang": home,
  "kind": str(b.kind), "spin": 0.0, "rev": 0.0, "heat": 0.0,
  "sight": float(g.W.MACHINE_RANGE) + 1.5 if b.kind == "machine" else SIGHT
 }
 _guns[id] = s
 return s

func step(g, dt: float) -> void:
 var tick: int = g.w.tick
 if tick < _last:
  reset()
 _time += dt
 var lots: Dictionary = g.w.lots
 var ids: Array[int] = []
 _where.clear()
 for id: int in lots:
  var b: Dictionary = lots[id]
  if b.kind != "tower" and b.kind != "machine":
   continue
  var s: Dictionary = _gun(g, b)
  s.seen = false
  s.c = g.mid(b.rect)
  s.age = float(s.age) + dt
  s.hold = maxf(0.0, float(s.hold) - dt)
  _where[_key(s.c)] = id
  # 停工：放弃目标，炮头与枪管凭惯性滑停；已射出的弹道照常飞完
  var off: bool = g.fx.power.halted(b)
  if off:
   var vel: float = float(s.get("vel", 0.0)) * exp(-4.0 * dt)
   s.merge({"hold": 0.0, "unit": -1, "vel": vel}, true)
   s.ang = wrapf(float(s.ang) + vel * float(g.fx.power.level(b)) * dt, -PI, PI)
  if b.kind == "machine":
   var hot: bool = not off and float(s.age) < 0.25
   var goal := 1.0 if hot else 0.0
   s.rev = move_toward(float(s.rev), maxf(goal, 0.07 * float(g.fx.power.level(b))), dt * (7.0 if hot else 0.9))
   s.heat = move_toward(float(s.heat), goal, dt * (0.7 if hot or off else 0.3))
   s.spin = wrapf(float(s.spin) + float(s.rev) * 20.0 * dt, 0.0, TAU * 4.0)
   if not bool(b.get("staffed", false)):
    continue
  if not off:
   ids.append(id)
 for old: int in _guns.keys():
  if not lots.has(old):
   _guns.erase(old)
 _read_fire(g)
 if ids.is_empty() or dt <= 0.0:
  return
 # 每帧只为一座塔全量索敌，其余只跟踪已有目标
 _turn = (_turn + 1) % ids.size()
 _seek(g, _guns[ids[_turn]])
 for id: int in ids:
  var s: Dictionary = _guns[id]
  var was: float = s.ang
  # 重启后转台由慢到快
  _swing(g, s, dt * float(g.fx.power.level(lots[id])))
  s.vel = clampf(angle_difference(was, float(s.ang)) / dt, -2.5, 2.5)

func _read_fire(g) -> void:
 var fire: Array = g.w.fire
 var newest := _last
 var done: Dictionary = {}
 for e: Array in fire:
  var t: int = e[0]
  if t <= _last:
   continue
  newest = maxi(newest, t)
  if e.size()>4 and e[4]=="spit":continue
  if not g.veil.sees(g,e[2]):continue
  var k: Vector2i = _key(e[1])
  var mark := Vector3i(k.x, k.y, t)
  if done.has(mark) or not _where.has(k):
   continue
  done[mark] = true # 同刻第一条才是主目标
  var s: Dictionary = _guns[_where[k]]
  s.pos = e[2]
  s.unit = -1
  s.hold = 0.4
  s.age = maxf(0.0, _age(g, t))
  s.fire_ang = (Vector2(e[2]) - Vector2(s.c)).angle()
 _last = maxi(newest, int(g.w.tick))

func _age(g, t: int) -> float:
 var tick: int = g.w.tick
 var carry: float = g.carry
 return float(tick - t) * 0.05 + carry

func _track(g, s: Dictionary) -> bool:
 var i: int = s.unit
 var u: PackedFloat32Array = g.w.units
 if i < 0 or i + 5 >= u.size() or u[i + 3] <= 0.0:
  return false
 var p: Vector2 = g.unit_pos(i)
 # 数组删减后索引可能换人：位置突变即判为失锁
 if not g.veil.sees(g,p) or p.distance_to(s.pos) > 0.9 or p.distance_to(s.c) > float(s.sight):
  return false
 s.pos = p
 return true

func _seek(g, s: Dictionary) -> void:
 if _track(g, s):
  return # 目标仍有效就不换，避免左右摇摆
 var u: PackedFloat32Array = g.w.units
 var c: Vector2 = s.c
 # 刚开过火则优先接续命中点附近的敌人
 var from: Vector2 = s.pos if float(s.hold) > 0.0 else c
 var sight: float = s.sight
 var best := INF
 var pick := -1
 for i in range(0, u.size(), g.W.STRIDE):
  if u[i + 3] <= 0.0:
   continue
  var p := Vector2(u[i], u[i + 1])
  var d := p.distance_squared_to(from)
  if d < best and p.distance_squared_to(c) < sight * sight and g.veil.sees(g,g.unit_pos(i)):
   best = d
   pick = i
 s.unit = pick
 if pick >= 0:
  s.pos = g.unit_pos(pick)
  s.hold = maxf(float(s.hold), 0.4)

func _swing(g, s: Dictionary, dt: float) -> void:
 if _track(g, s):
  s.hold = maxf(float(s.hold), 0.4)
 var ang: float = s.ang
 var want: float
 var rate: float
 var cap: float
 if float(s.hold) > 0.0:
  var line: Vector2 = Vector2(s.pos) - Vector2(s.c)
  want = line.angle() if line.length() > 0.2 else ang
  var hot: bool = float(s.age) < 0.16
  rate = 34.0 if hot else 11.0
  cap = 24.0 if hot else 6.5
 else:
  # 巡视：缓慢横扫，两端停顿凝望
  var sweep := clampf(sin(_time * 0.62 + float(s.phase)) * 1.45, -1.0, 1.0)
  want = float(s.home) + sweep * 1.25
  rate = 3.5
  cap = 1.5
 if s.kind == "machine":
  cap *= 0.6
 var diff := angle_difference(ang, want)
 if absf(diff) < 0.006:
  return
 var move := diff * (1.0 - exp(-rate * dt))
 s.ang = wrapf(ang + clampf(move, -cap * dt, cap * dt), -PI, PI)

func _ground(v: Vector2) -> Vector2:
 return Vector2((v.x - v.y) * 0.5, (v.x + v.y) * 0.295)

func _recoil(s: Dictionary) -> float:
 var a: float = s.age
 return smoothstep(0.0, 0.025, a) * exp(-maxf(0.0, a - 0.025) * 8.0)

func _muzzle(g, s: Dictionary) -> Vector2:
 var z: float = float(g.zoom) * 0.9 # 视觉缩放0.6.2
 if s.kind == "machine":
  return _spot(s, GAT_REACH - GAT_KICK * _recoil(s), 0.0, GAT_Z, z)
 var dir := Vector2.from_angle(float(s.ang))
 var tip := _ground(dir * (REACH - KICK * _recoil(s)))
 return Vector2(s.pivot) + (tip - Vector2(0.0, GUN_Z * LIFT)) * z

func draw_head(g, b: Dictionary, rect: Rect2) -> void:
 if b.kind == "tesla":
  _coil(g, b, rect)
  return
 var s: Dictionary = _gun(g, b)
 if b.kind == "machine":
  var mount: Vector2 = g.pt(g.mid(b.rect)) - Vector2(0, 0.81 * g.zoom)
  s.pivot = mount
  s.seen = true
  _gatling(g, b, s)
  return
 var pivot := rect.position + rect.size * PIVOT
 s.pivot = pivot
 s.seen = true
 if _heads.size() < 3:
  return
 var z: float = float(g.zoom) * 0.9 # 视觉缩放0.6.2
 var ang: float = s.ang
 var pitch := TAU / float(DIRS)
 var near := roundi(ang / pitch)
 var frame := posmod(near, DIRS)
 var rest := ang - float(near) * pitch
 var r := _recoil(s)
 var pose := clampi(roundi(r * 2.0), 0, 2)
 var slip := (r - float(pose) * 0.5) * KICK
 var dir := Vector2.from_angle(ang)
 # 两帧之间用地平面仿射旋转补足，转动连续且无重影
 var co := cos(rest)
 var si := sin(rest)
 var hinge := Vector2(0.0, -GUN_Z * LIFT * z)
 var org := pivot + hinge - _ground(dir * slip) * z
 g.draw_set_transform_matrix(Transform2D(Vector2(co, si * 0.59), Vector2(-si / 0.59, co), org))
 var side := SPAN * z
 var mid := Vector2(0.0, -AIM_Z * LIFT * z) - hinge
 var dst := Rect2(mid - Vector2.ONE * side * 0.5, Vector2.ONE * side)
 var col := frame % COLS
 var row := floori(float(frame) / float(COLS))
 var src := Rect2(Vector2(col, row) * CELL, Vector2.ONE * CELL)
 var tint: Color = g.fx.power.tone(b)
 var hit: int = b.get("flash", 0)
 var tick: int = g.w.tick
 if hit > 0 and tick - hit < 4:
  tint *= Color(1.0, 0.66, 0.52)
 g.draw_texture_rect_region(_heads[pose], dst, src, tint)
 g.sprites.remember_frame(b.id,_heads[pose],dst,src,Transform2D(Vector2(co,si*.59),Vector2(-si/.59,co),org))
 g.draw_set_transform_matrix(Transform2D.IDENTITY)

func shots(g) -> void:
 var z: float = g.zoom
 var fire: Array = g.w.fire
 var led: Dictionary = {}
 var storm: Dictionary = {}
 for e: Array in fire:
  var t: int = e[0]
  var kind: String = str(e[4]) if e.size() > 4 else "tower"
  if not g.veil.sees(g,e[1] if kind=="spit" else e[2]):continue
  if kind == "spit" or kind == "tesla":
   var since := _age(g, t)
   if since >= 0.0 and since <= 0.3:
    if kind == "spit":
     _spit(g, e, since, z)
    else:
     var nest: Vector2i = _key(e[1])
     var volley := Vector3i(nest.x, nest.y, t)
     if not storm.has(volley):
      storm[volley] = []
     storm[volley].append(e)
   continue
  var k: Vector2i = _key(e[1])
  var mark := Vector3i(k.x, k.y, t)
  var main := not led.has(mark)
  led[mark] = true
  var age := _age(g, t)
  if age < 0.0 or age > 0.3:
   continue
  var from: Vector2 = g.pt(e[1])
  from.y -= z * 0.9
  if _where.has(k):
   var s: Dictionary = _guns[_where[k]]
   if s.seen:
    from = _muzzle(g, s)
  var to: Vector2 = g.pt(e[2])
  to.y -= z * 0.16
  _tracer(g, from, to, age, main, bool(e[3]), z)
 _storm(g, storm, z)
 for id: int in _guns:
  var s: Dictionary = _guns[id]
  if s.seen and float(s.age) < 0.8:
   _blast(g, s, z)

func _tracer(g, from: Vector2, to: Vector2, age: float, main: bool, dead: bool, z: float) -> void:
 var power := 1.0 if main else 0.5
 var head := clampf(age / FLIGHT, 0.0, 1.0)
 var tail := clampf((age - 0.045) / FLIGHT, 0.0, 1.0)
 if tail < 1.0:
  var a := from.lerp(to, tail)
  var m := from.lerp(to, lerpf(tail, head, 0.6))
  var h := from.lerp(to, head)
  g.draw_line(a, h, Color(0.95, 0.30, 0.07, 0.30 * power), z * 0.075 * power, true)
  g.draw_line(m, h, Color(1.0, 0.68, 0.27, 0.85 * power), z * 0.035 * power, true)
  if main and head < 1.0:
   g.draw_circle(h, z * 0.032, Color(1.0, 0.94, 0.74))
 if age < FLIGHT:
  return
 # 命中：短促闪光与定向火星，致命一击更大
 var q := clampf((age - FLIGHT) / 0.2, 0.0, 1.0)
 var fade := (1.0 - q) * (1.0 - q)
 var size := z * (0.62 if dead else 0.4) * (0.6 + 0.4 * power)
 g.haze(to, Vector2(size, size * 0.65) * (0.7 + q), Color(1.0, 0.42, 0.12, 0.55 * fade))
 var count := 6 if main else 3
 for i in count:
  var w := float(i) * 2.399 + to.x * 0.01 / z
  var d := Vector2(cos(w), sin(w) * 0.55 - 0.45)
  var p := to + d * size * 0.7 * q + Vector2(0.0, z * 0.25 * q * q)
  g.draw_line(p, p - d * z * 0.09 * (1.0 - q), Color(1.0, 0.66, 0.26, fade), maxf(1.0, z * 0.02))

func _blast(g, s: Dictionary, z: float) -> void:
 var age: float = s.age
 var tip := _muzzle(g, s)
 var dir := _ground(Vector2.from_angle(float(s.ang)))
 var unit := dir.normalized()
 var side := unit.orthogonal()
 if age < 0.12:
  var q := age / 0.12
  var fade := 1.0 - q
  var reach := z * (0.22 + dir.length() * 0.55) * (0.65 + 0.35 * sin(q * PI))
  g.haze(tip, Vector2(1.15, 0.8) * z, Color(1.0, 0.45, 0.13, 0.55 * fade))
  _tongue(g, tip, unit, side, reach, z * 0.105 * fade, Color(0.96, 0.32, 0.06, 0.85 * fade))
  _tongue(g, tip, unit, side, reach * 0.62, z * 0.06 * fade, Color(1.0, 0.86, 0.48, fade))
  # 制退器两侧喷焰
  for k: float in [-1.0, 1.0]:
   var jet := (side * k - unit * 0.35).normalized()
   _tongue(g, tip - unit * z * 0.03, jet, jet.orthogonal(), reach * 0.36, z * 0.04 * fade, Color(1.0, 0.52, 0.16, 0.8 * fade))
 # 炮口残烟，只在炮口附近短暂停留
 var life := clampf(age / 0.8, 0.0, 1.0)
 var veil := smoothstep(0.0, 0.1, life) * (1.0 - life) * 0.30
 for i in 3:
  var f := float(i)
  var drift := unit * z * (0.08 + f * 0.09) * sqrt(life)
  drift += Vector2(sin(f * 2.1 + age * 2.0) * 0.04, -0.28 * life) * z
  g.haze(tip + drift, Vector2(0.24, 0.19) * z * (0.6 + life + f * 0.15), Color(0.34, 0.32, 0.30, veil))

# 炮塔局部坐标：前向 f、侧向 w、高度 h。
func _spot(s: Dictionary, f: float, w: float, h: float, z: float) -> Vector2:
 var d := Vector2.from_angle(float(s.ang))
 return Vector2(s.pivot) + (_ground(d * f + d.orthogonal() * w) - Vector2(0.0, h * LIFT)) * z

func _plate(g, q: PackedVector2Array, c: Color, z: float) -> void:
 var low := c.darkened(0.4)
 g.draw_primitive(q, PackedColorArray([c, c, low, low]), PackedVector2Array())
 q.append(q[0])
 g.draw_polyline(q, INK, maxf(1.0, z * 0.014), true)

func _box(g, s: Dictionary, f: Vector2, w: Vector2, h: Vector2, z: float, c: Color) -> void:
 var d := Vector2.from_angle(float(s.ang))
 var e := f.y if _ground(d).y > 0.0 else f.x
 var n := w.y if _ground(d.orthogonal()).y > 0.0 else w.x
 _plate(g, PackedVector2Array([_spot(s, e, w.x, h.y, z), _spot(s, e, w.y, h.y, z), _spot(s, e, w.y, h.x, z), _spot(s, e, w.x, h.x, z)]), c.darkened(0.2), z)
 _plate(g, PackedVector2Array([_spot(s, f.x, n, h.y, z), _spot(s, f.y, n, h.y, z), _spot(s, f.y, n, h.x, z), _spot(s, f.x, n, h.x, z)]), c, z)
 _plate(g, PackedVector2Array([_spot(s, f.x, w.x, h.y, z), _spot(s, f.y, w.x, h.y, z), _spot(s, f.y, w.y, h.y, z), _spot(s, f.x, w.y, h.y, z)]), c.lightened(0.25), z)

func _disc(g, at: Vector2, radius: float, c: Color) -> void:
 var rim := PackedVector2Array()
 for i in 24:
  rim.append(at + _ground(Vector2.from_angle(float(i) * TAU / 24.0)) * radius)
 g.draw_colored_polygon(rim, c)

func _gatling(g, b: Dictionary, s: Dictionary) -> void:
 var z: float = float(g.zoom) * 0.9 # 视觉缩放0.6.2
 var tick: int = g.w.tick
 var hit: int = b.get("flash", 0)
 var wash := Color(1.0, 0.66, 0.52) if hit > 0 and tick - hit < 4 else Color.WHITE
 var live: float = g.fx.power.level(b)
 var cool: Color = g.fx.power.tone(b)
 wash *= cool
 var steel := Color("5b646b") * wash
 var dark := Color("30353a") * wash
 var brass := Color("b58a45") * wash
 var ang: float = s.ang
 var dir := Vector2.from_angle(ang)
 var top := Vector2(s.pivot) - Vector2(0.0, 0.03 * z)
 _disc(g, top + Vector2(0.0, 0.06 * z), 0.44 * z, INK)
 _disc(g, top + Vector2(0.0, 0.03 * z), 0.42 * z, dark)
 _disc(g, top, 0.41 * z, brass.darkened(0.25))
 _disc(g, top, 0.31 * z, dark.lightened(0.08))
 for i in 10:
  var stud := top + _ground(Vector2.from_angle(ang + float(i) * TAU / 10.0)) * 0.36 * z
  g.draw_circle(stud, z * 0.019, INK)
  g.draw_circle(stud - Vector2(0.0, z * 0.005), z * 0.011, brass.lightened(0.45))
 var flip := 1.0 if _ground(dir.orthogonal()).y > 0.0 else -1.0
 var away := _ground(dir).y < 0.0
 var cheek := Vector2(-0.025, 0.025)
 # 断电后枪身沉降停靠，座圈不动
 s.pivot = Vector2(s.pivot) + Vector2(0.0, 0.07 * z * (1.0 - live))
 _box(g, s, Vector2(-0.1, 0.08), cheek - Vector2.ONE * 0.15 * flip, Vector2(0.0, 0.32), z, dark)
 if flip < 0.0:
  _crank(g, s, z, brass)
 if away:
  _barrels(g, s, z, steel, brass)
 _box(g, s, Vector2(-0.4, 0.14), Vector2(-0.12, 0.12), Vector2(0.17, 0.41), z, steel)
 var shine := (0.3 + 0.3 * sin(ang * 2.0 + 0.7)) * (0.25 + 0.75 * live)
 g.draw_line(_spot(s, -0.36, 0.03, 0.41, z), _spot(s, 0.1, 0.03, 0.41, z), Color(0.9, 0.95, 1.0, shine), z * 0.02, true)
 for i in 8:
  var bolt := _spot(s, -0.35 + float(i >> 1) * 0.145, 0.092 if i % 2 == 1 else -0.092, 0.41, z)
  g.draw_circle(bolt, z * 0.012, brass.lightened(0.35))
 if not away:
  _barrels(g, s, z, steel, brass)
 var feed := 0.61 + 0.025 * sin(float(s.spin) * 0.5)
 _box(g, s, Vector2(-0.24, -0.08), Vector2(-0.045, 0.045), Vector2(0.41, feed), z, brass)
 _box(g, s, Vector2(-0.1, 0.08), cheek + Vector2.ONE * 0.15 * flip, Vector2(0.0, 0.32), z, dark)
 if flip > 0.0:
  _crank(g, s, z, brass)

func _crank(g, s: Dictionary, z: float, brass: Color) -> void:
 var turn := float(s.spin) * 0.25
 var hub := _spot(s, -0.3, 0.17, 0.29, z)
 var grip := _spot(s, -0.3 + cos(turn) * 0.11, 0.2, 0.29 + sin(turn) * 0.11, z)
 g.draw_circle(hub, z * 0.042, INK)
 g.draw_circle(hub, z * 0.029, brass)
 g.draw_line(hub, grip, INK, z * 0.038, true)
 g.draw_line(hub, grip, brass.lightened(0.2), z * 0.02, true)
 g.draw_circle(grip, z * 0.03, INK)
 g.draw_circle(grip, z * 0.019, Color("7a4a2b"))

func _barrels(g, s: Dictionary, z: float, steel: Color, brass: Color) -> void:
 var heat: float = s.heat
 var reach := GAT_REACH - GAT_KICK * _recoil(s)
 var tilt := signf(_ground(Vector2.from_angle(float(s.ang)).orthogonal()).y)
 var lift := Vector2(0.0, z * 0.008)
 for layer in 2:
  for i in 6:
   var a := float(s.spin) + float(i) * TAU / 6.0
   var w := cos(a) * 0.07
   var h := sin(a) * 0.07
   if (h + w * tilt * 0.5 > 0.0) != (layer == 1):
    continue
   var root := _spot(s, 0.12, w, GAT_Z + h, z)
   var tip := _spot(s, reach, w, GAT_Z + h, z)
   g.draw_line(root, tip, INK, z * 0.054, true)
   g.draw_line(root, tip, steel.lightened(0.18 + h * 2.4), z * 0.034, true)
   g.draw_line(root - lift, tip - lift, Color(0.88, 0.92, 0.94, 0.5), maxf(1.0, z * 0.008), true)
   if heat > 0.02:
    g.draw_line(root.lerp(tip, 0.72), tip, Color(1.0, 0.36, 0.1, 0.65 * heat), z * 0.03, true)
   g.draw_circle(tip, z * 0.026, INK)
   g.draw_circle(tip, z * 0.014, Color("1c1613").lerp(Color("ffb45c"), heat))
 for f: float in [0.24, 0.6, reach - 0.08]:
  var band := PackedVector2Array()
  for i in 13:
   var q := float(i) * TAU / 12.0
   band.append(_spot(s, f, cos(q) * 0.1, GAT_Z + sin(q) * 0.1, z))
  g.draw_polyline(band, INK, z * 0.044, true)
  g.draw_polyline(band, brass.lightened(0.1), z * 0.024, true)

func _noise(n: int) -> float:
 return fposmod(sin(float(n) * 12.9898) * 43758.547, 1.0)

# 闪电：网格以 zoom 为单位、塔顶为原点，平移缩放只改变换；同塔同刻的全部电弧合为一次绘制。
func _ionize() -> GradientTexture2D:
 var ramp := Gradient.new()
 ramp.offsets = PackedFloat32Array([0.0, 0.26, 0.38, 0.54, 0.78, 1.0])
 ramp.colors = PackedColorArray([
  Color.WHITE, Color(0.97, 0.98, 1.0), Color(0.46, 0.66, 1.0, 0.72),
  Color(0.25, 0.42, 1.0, 0.32), Color(0.52, 0.20, 0.96, 0.11), Color(0.50, 0.15, 0.90, 0.0)])
 var tex := GradientTexture2D.new()
 tex.gradient = ramp
 tex.width = 128
 tex.height = 128
 tex.fill = GradientTexture2D.FILL_RADIAL
 tex.fill_from = Vector2(0.5, 0.5)
 tex.fill_to = Vector2(1.0, 0.5)
 return tex

func _quad(k: int, under: bool) -> void:
 var six := PackedInt32Array([k, k + 1, k + 2, k + 1, k + 3, k + 2])
 if under:
  _under.append_array(six)
 else:
  _index.append_array(six)

func _flare(at: Vector2, size: Vector2, tint: Color, under: bool) -> void:
 var k := _verts.size()
 for i in 4:
  var uv := Vector2(float(i & 1), float(i >> 1))
  _verts.append(at + (uv * 2.0 - Vector2.ONE) * size)
  _uvs.append(uv)
  _tints.append(tint)
 _quad(k, under)

# 沿折线铺光带：横截面取径向渐变的中线，自带白核与离子边。
func _ribbon(path: PackedVector2Array, skip: int, w0: float, w1: float, tint: Color, under: bool) -> void:
 var last := path.size() - 1
 for i in range(0, last + 1, skip):
  var u := float(i) / float(last)
  var dir := path[mini(i + skip, last)] - path[maxi(i - skip, 0)]
  var side := dir.normalized().orthogonal() * lerpf(w0, w1, u) * (1.0 if under else 0.7 + 0.6 * _noise(i * 37 + last))
  var c := tint
  if under:
   c.a *= minf(1.0, 4.0 * minf(u, 1.0 - u))
  _verts.append(path[i] - side)
  _verts.append(path[i] + side)
  _uvs.append(Vector2(0.0, 0.5))
  _uvs.append(Vector2(1.0, 0.5))
  _tints.append(c)
  _tints.append(c)
  if i > 0:
   _quad(_verts.size() - 4, under)

# 中点位移分形：前两级走向在回击间保持，细节每击重生。
func _fractal(a: Vector2, b: Vector2, depth: int, salt: int, stroke: int) -> PackedVector2Array:
 var path := PackedVector2Array([a, b])
 for level in depth:
  _rng.seed = hash(Vector3i(salt, level, stroke if level > 1 else 0))
  var rough := 0.10 if level == 0 else minf(0.32, 0.12 + 0.06 * float(level))
  var finer := PackedVector2Array([a])
  for i in path.size() - 1:
   var p := path[i]
   var q := path[i + 1]
   var bend := _rng.randf_range(-rough, rough)
   finer.append(p.lerp(q, _rng.randf_range(0.3, 0.7)) + (q - p).orthogonal() * bend)
   finer.append(q)
  path = finer
 return path

# 递归生长：tip 为末端宽度比例，0 即锥形枝杈；forks 逐级递减，必然终止。
func _grow(a: Vector2, b: Vector2, w: float, tip: float, depth: int, forks: int, salt: int, stroke: int) -> void:
 var path := _fractal(a, b, depth, salt, stroke)
 var trunk := tip > 0.0
 if trunk:
  _ribbon(path, 4, w * 4.2, w * 3.0, Color(0.52, 0.38, 1.0, 0.36), true)
  _ribbon(path, 2, w * 1.2, w * 0.8, Color(0.62, 0.66, 1.0, 0.7), true)
 _ribbon(path, 1, w * (0.7 if trunk else 1.0), w * tip * 0.7, Color.WHITE if trunk else Color(0.82, 0.88, 1.0, 0.92), false)
 var last := path.size() - 1
 for j in forks:
  _rng.seed = hash(Vector3i(salt, j, 77))
  var at := fposmod(float(j) * 0.618 + _rng.randf() * 0.3, 1.0)
  var hand := -1.0 if _rng.randf() < 0.5 else 1.0
  var turn := hand * _rng.randf_range(0.35, 1.05)
  var reach := lerpf(0.12, 0.42, pow(_rng.randf(), 1.8)) * (1.0 - 0.4 * at)
  if not trunk:
   reach *= 1.7
  var root := path[clampi(roundi(lerpf(0.08, 0.84, at) * float(last)), 1, last - 1)]
  _grow(root, root + (b - a).rotated(turn) * reach, w * 0.42, 0.0, maxi(2, depth - 2), mini(2, forks - 1 - j), (salt * 31 + j + 1) & 0xFFFFFF, stroke)

func _cast() -> ArrayMesh:
 var data: Array = []
 data.resize(Mesh.ARRAY_MAX)
 data[Mesh.ARRAY_VERTEX] = _verts
 data[Mesh.ARRAY_TEX_UV] = _uvs
 data[Mesh.ARRAY_COLOR] = _tints
 data[Mesh.ARRAY_INDEX] = _under + _index # 光晕垫底，白核在上
 var mesh := ArrayMesh.new()
 mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, data)
 _verts.clear()
 _uvs.clear()
 _tints.clear()
 _under.clear()
 _index.clear()
 return mesh

func _forge(g, hits: Array, from: Vector2, salt: int, stroke: int, z: float) -> ArrayMesh:
 var fat := maxf(1.0, 36.0 / z) # 远景保底线宽
 for n in hits.size():
  var e: Array = hits[n]
  var goal: Vector2 = g.pt(e[2])
  goal = (goal - from) / z + STRUCK
  var span: float = Vector2(e[1]).distance_to(e[2])
  # 群体受击时，靠后的目标逐级减面，但每个目标都有电弧
  var lod := 0 if n < 4 else (1 if n < 12 else 2)
  var depth := maxi(3, clampi(ceili(span * 0.5) + 4, 5, 6) - lod * 2)
  var forks := maxi(0, (7 if n == 0 else 3) - (stroke + lod) * 2)
  var w := (0.13 if n == 0 else (0.07 if n < 4 else 0.052)) * fat * (1.0 - 0.14 * float(stroke))
  var root := salt + n * 7919
  _grow(Vector2.ZERO, goal, w, 0.72, depth, forks, root, stroke)
  var blow := (1.0 if n == 0 else 0.78) * (1.3 if bool(e[3]) else 1.0)
  _flare(goal, Vector2(0.62, 0.42) * blow, Color(0.62, 0.60, 1.0, 0.45), true)
  _flare(goal, Vector2(0.30, 0.22) * blow, Color.WHITE, false)
  # 落点沿地面窜开的细电
  for j in (3 if n == 0 else 2) - lod:
   var m := root + j * 13 + stroke * 101
   var d := Vector2.from_angle(TAU * (float(j) / 3.0 + _noise(m) * 0.3))
   var leap := Vector2(d.x, d.y * 0.59) * lerpf(0.22, 0.50, _noise(m + 1)) * blow
   _grow(goal, goal + leap, w * 0.5, 0.0, 2, 1, root + 400 + j, stroke)
 _flare(Vector2.ZERO, Vector2(0.70, 0.62), Color(0.55, 0.55, 1.0, 0.42), true)
 _flare(Vector2.ZERO, Vector2(0.34, 0.32), Color.WHITE, false)
 return _cast()

var _nova: ArrayMesh

# 放电星芒：全场共用一张网格，只在每击瞬间绽放。
func _nova_mesh() -> ArrayMesh:
 _flare(Vector2.ZERO, Vector2(1.5, 1.2), Color(0.52, 0.42, 1.0, 0.55), true)
 _flare(Vector2.ZERO, Vector2(0.60, 0.52), Color.WHITE, false)
 for i in 13:
  var d := Vector2.from_angle(TAU * (float(i) + _noise(i * 13) * 0.8) / 13.0)
  var reach := lerpf(0.4, 1.25, pow(_noise(i * 29 + 3), 2.0))
  _grow(Vector2.ZERO, d * reach, 0.075, 0.0, 2, 1 if reach > 0.7 else 0, 900 + i, 0)
 return _cast()

func _storm(g, volleys: Dictionary, z: float) -> void:
 for old: Vector3i in _volts.keys():
  if not volleys.has(old):
   _volts.erase(old)
 var dots := PackedVector2Array()
 var dyes := PackedColorArray()
 for mark: Vector3i in volleys:
  var hits: Array = volleys[mark]
  var lead: Array = hits[0]
  var from: Vector2 = g.pt(lead[1])
  from += _crown * z
  var salt: int = hash(mark) & 0xFFFFF
  var age := _age(g, mark.z)
  var stroke := 0
  for i in STRIKES.size():
   if age >= STRIKES[i]:
    stroke = i
  var since: float = age - STRIKES[stroke]
  # 每击骤亮骤暗，末段只剩蓝紫余光
  var level := (0.28 + 0.72 * exp(-since * 34.0)) * (1.0 - 0.22 * float(stroke))
  level *= 1.0 - smoothstep(0.16, 0.285, age)
  if level <= 0.003:
   continue
  var cell: Dictionary = _volts.get(mark, {})
  if int(cell.get("stroke", -1)) != stroke:
   cell = {"stroke": stroke, "mesh": _forge(g, hits, from, salt, stroke, z)}
   _volts[mark] = cell
  var mesh: ArrayMesh = cell["mesh"]
  var glow := Color(0.50, 0.46, 1.0).lerp(Color.WHITE, minf(1.0, level * 2.4))
  glow.a = sqrt(level)
  g.draw_mesh(mesh, _ion, Transform2D(Vector2(z, 0.0), Vector2(0.0, z), from), glow)
  var flash := exp(-since * 38.0) * (1.0 - 0.2 * float(stroke))
  if flash > 0.05:
   if _nova == null:
    _nova = _nova_mesh()
   for n in range(-1, mini(hits.size(), 8)):
    var spot := from
    if n >= 0:
     var e: Array = hits[n]
     spot = g.pt(e[2])
     spot += STRUCK * z
    var r := z * (1.3 if n < 1 else 0.7) * (0.55 + 0.45 * flash)
    var spin := _noise(salt + (n + 1) * 17 + stroke * 5) * TAU
    g.draw_mesh(_nova, _ion, Transform2D(spin, Vector2(r, r), 0.0, spot), Color(1.0, 1.0, 1.0, flash))
  # 火花：-1 为塔顶，其余为各落点；全场合批并封顶
  for n in range(-1, hits.size()):
   if dots.size() >= 480:
    break
   var at := from
   if n >= 0:
    var e: Array = hits[n]
    at = g.pt(e[2])
    at += STRUCK * z
   for i in (10 if n == 0 else 4):
    var r := salt + (n + 1) * 97 + i * 7
    var life := lerpf(0.13, 0.28, _noise(r))
    if age >= life:
     continue
    var turn := _noise(r + 1) * TAU
    var push := Vector2(cos(turn), sin(turn) * 0.55 - 0.7) * lerpf(1.2, 3.4, _noise(r + 2))
    var speed := push + Vector2(0.0, 9.0 * age)
    var head := at + (push * age + Vector2(0.0, 4.5 * age * age)) * z
    var side := speed.orthogonal().normalized() * maxf(0.8, z * 0.016)
    var cool := 1.0 - age / life
    var hot := Color(0.45, 0.62, 1.0).lerp(Color(0.95, 1.0, 1.0), cool)
    hot.a = sqrt(cool)
    dots.append(head + side)
    dots.append(head - side)
    dots.append(head - speed * minf(age, 0.04) * z)
    dyes.append(hot)
    dyes.append(hot)
    dyes.append(Color(0.48, 0.30, 1.0, 0.0))
 if not dots.is_empty():
  var item: RID = g.get_canvas_item()
  RenderingServer.canvas_item_add_triangle_array(item, PackedInt32Array(range(dots.size())), dots, dyes)

# 待机电晕：八张共用网格轮换，每塔一次绘制。
func _coil(g, b: Dictionary, rect: Rect2) -> void:
 var live: float = g.fx.power.level(b)
 if live <= 0.0:
  return
 var z: float = g.zoom
 var top := rect.position + rect.size * CROWN
 var foot: Vector2 = g.pt(g.mid(b.rect))
 _crown = (top - foot) / z
 var id: int = b.get("id", 0)
 var beat := floori(float(g.now) * 10.0) + id * 97
 g.haze(top, Vector2(0.75, 0.6) * z, Color(0.35, 0.55, 1.0, (0.18 + 0.05 * sin(float(g.now) * 2.3 + float(id))) * live))
 # 球体随原生蓄电变亮；主闪电仍只由放电事件触发
 var fill: float = g.fx.power.charge(b)
 if fill > 0.0:
  var glow := fill * fill * live
  g.haze(top, Vector2(0.62, 0.52) * z * (0.7 + 0.5 * fill), Color(0.45, 0.76, 1.0, 0.75 * glow))
  g.haze(top, Vector2(0.30, 0.26) * z, Color(0.92, 0.98, 1.0, 0.9 * glow))
 if _noise(beat + 5) < 1.0 - 0.7 * live:
  return
 if _idle.is_empty():
  for i in 8:
   for j in 3:
    var d := Vector2.from_angle(_noise(i * 31 + j * 7) * TAU) * Vector2(1.0, 0.8)
    var reach := lerpf(0.24, 0.42, _noise(i * 17 + j * 5 + 2))
    _grow(d * 0.13, d * reach, 0.045, 0.0, 2, 1, i * 101 + j, 0)
   _idle.append(_cast())
 var pick: int = posmod(hash(beat), _idle.size())
 var tint := Color(0.85, 0.90, 1.0, (0.5 + 0.4 * _noise(beat + 1)) * live)
 g.draw_mesh(_idle[pick], _ion, Transform2D(Vector2(z, 0.0), Vector2(0.0, z), top), tint)

func _spit(g, e: Array, age: float, z: float) -> void:
 var from: Vector2 = g.pt(e[1])
 from.y -= z * 0.16
 var to: Vector2 = g.pt(e[2])
 to.y -= z * 0.3
 var head := clampf(age / 0.19, 0.03, 1.0)
 if head < 1.0:
  var rise := z * 0.35 + from.distance_to(to) * 0.16
  var trail := PackedVector2Array()
  for i in 7:
   var u := lerpf(maxf(0.0, head - 0.33), head, float(i) / 6.0)
   trail.append(from.lerp(to, u) - Vector2(0.0, sin(u * PI) * rise))
  g.draw_polyline(trail, Color(0.42, 0.62, 0.08, 0.4), z * 0.085, true)
  g.draw_polyline(trail, Color(0.78, 0.92, 0.22, 0.85), z * 0.035, true)
  var drop := trail[6]
  g.haze(drop, Vector2(0.34, 0.28) * z, Color(0.62, 0.9, 0.12, 0.4))
  g.draw_circle(drop, z * 0.05, Color("8fae1c"))
  g.draw_circle(drop - Vector2(0.015, 0.018) * z, z * 0.022, Color("f0ffa0"))
  return
 var q := clampf((age - 0.19) / 0.11, 0.0, 1.0)
 var fade := 1.0 - q * q
 g.haze(to, Vector2(0.7, 0.45) * z * (0.5 + q), Color(0.55, 0.8, 0.1, 0.5 * fade))
 for i in 7:
  var a := float(i) * TAU / 7.0 + 0.4
  var p := to + Vector2(cos(a), sin(a) * 0.5 - 0.35) * z * 0.36 * q + Vector2(0.0, z * 0.2 * q * q)
  g.draw_circle(p, z * (0.045 - 0.03 * q), Color(0.78, 0.94, 0.24, fade))

func _tongue(g, p: Vector2, d: Vector2, n: Vector2, l: float, w: float, c: Color) -> void:
 if w < 0.25 or l < 1.0:
  return
 var mid := p + d * l * 0.32
 g.draw_colored_polygon(PackedVector2Array([p - n * w * 0.35, mid - n * w, p + d * l, mid + n * w, p + n * w * 0.35]), c)
