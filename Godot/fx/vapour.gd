extends RefCounted
## Stateless animated coal smoke and steam. Every puff is a pure function of g.now.

const ATLAS: String = "res://art/fx/vapour.png"
const CELL: float = 256.0
const LIMIT: int = 3000
const HOUSE_LIMIT: int = 2000
const CROWDED: int = 30
const WIND: Vector2 = Vector2(-1.0, 0.6)

enum { SOOT, STEAM, COAL, BLACK }
# Values above one are deliberate: they offset the grey atlas and the final grade.
const NEAR: Array[Color] = [
 Color(1.05, 0.93, 0.80), Color(1.72, 1.62, 1.46),
 Color(0.86, 0.70, 0.56), Color(0.38, 0.28, 0.22)]
const FAR: Array[Color] = [
 Color(0.84, 0.86, 0.86), Color(1.36, 1.45, 1.50),
 Color(0.62, 0.60, 0.58), Color(0.25, 0.25, 0.26)]
const EMBER: Color = Color(1.7, 0.92, 0.42)

# u, v, mouth width / rect width, rise, drift (cells), life, puffs, tone, strength
const STACKS: Dictionary = {
 "warehouse": [
  [0.73887, 0.10260, 0.0455, 1.4, 1.1, 5.0, 12, STEAM, 0.20],
  [0.68820, 0.12615, 0.0303, 1.0, 0.8, 4.4, 8, STEAM, 0.13]],
 "relay": [
  [0.74613, 0.36521, 0.0477, 1.5, 1.2, 5.0, 12, STEAM, 0.22]],
 "lab": [
  [0.28011, 0.23607, 0.0496, 1.1, 0.8, 4.6, 8, STEAM, 0.13],
  [0.74696, 0.24405, 0.0389, 0.9, 0.7, 4.2, 6, COAL, 0.09]],
 "engineering": [
  [0.49505, 0.05267, 0.0449, 1.6, 1.2, 5.4, 12, COAL, 0.26],
  [0.56429, 0.14033, 0.0276, 1.0, 0.8, 4.4, 8, STEAM, 0.15]],
 "stone_house": [
  [0.59683, 0.03902, 0.0228, 1.1, 0.8, 4.6, 10, STEAM, 0.15]],
 "hive": [
  [0.71835, 0.30280, 0.0257, 1.2, 0.9, 4.8, 8, STEAM, 0.14],
  [0.26202, 0.41196, 0.0257, 1.0, 0.8, 4.4, 6, COAL, 0.10]],
 "generator": [
  [0.44299, 0.06011, 0.0656, 2.7, 2.1, 7.0, 24, SOOT, 0.40]],
 "plant": [
  [0.84639, 0.09665, 0.0749, 2.8, 2.2, 7.2, 24, STEAM, 0.42],
  [0.76355, 0.19309, 0.0315, 1.6, 1.3, 5.4, 14, STEAM, 0.28],
  [0.52447, 0.08427, 0.0315, 1.7, 1.3, 5.6, 14, STEAM, 0.28]],
 "hall": [
  [0.181, 0.168, 0.088, 3.9, 3.0, 9.0, 31, COAL, 0.455],
  [0.819, 0.168, 0.088, 4.2, 3.2, 9.0, 33, STEAM, 0.51]],
 "lumber": [
  [0.340, 0.028, 0.105, 3.0, 2.3, 7.4, 28, STEAM, 0.54],
  [0.221, 0.156, 0.105, 2.3, 1.8, 6.4, 22, SOOT, 0.42]],
 "iron": [
  [0.449, 0.037, 0.135, 3.4, 2.6, 8.0, 30, COAL, 0.52],
  [0.832, 0.357, 0.095, 2.6, 2.0, 6.6, 25, STEAM, 0.52]],
 "coal": [[0.832, 0.220, 0.100, 3.0, 2.3, 7.4, 28, STEAM, 0.52]],
 "stone": [[0.832, 0.220, 0.100, 2.8, 2.2, 7.0, 27, STEAM, 0.52]],
}

# u, v, direction x, y, length, width (cells), period, burst seconds
const VENTS: Dictionary = {
 "warehouse": [[0.77325, 0.52958, 0.25, -1.0, 0.42, 0.07, 6.3, 0.55]],
 "engineering": [[0.78684, 0.38640, 0.6, -1.0, 0.42, 0.07, 4.9, 0.55]],
 "relay": [[0.50912, 0.74410, 0.35, -1.0, 0.36, 0.06, 5.1, 0.5]],
 "hall": [
  [0.135, 0.859, -1.0, 0.12, 1.15, 0.20, 7.0, 1.5],
  [0.870, 0.859, 1.0, 0.12, 1.15, 0.20, 9.0, 1.5],
  [0.900, 0.710, 0.35, -1.0, 0.85, 0.17, 5.3, 0.9]],
 "lumber": [[0.604, 0.324, -1.0, -0.42, 0.85, 0.14, 4.1, 0.75]],
 "iron": [[0.707, 0.695, 0.1, -1.0, 0.90, 0.18, 4.7, 1.4]],
 "coal": [[0.886, 0.307, 0.75, -0.65, 0.55, 0.11, 6.1, 0.7]],
 "stone": [[0.886, 0.307, 0.75, -0.65, 0.60, 0.12, 5.2, 0.8]],
 "tower": [[0.709, 0.528, 0.85, -0.45, 0.40, 0.08, 7.7, 0.45]],
 "farm": [[0.675, 0.500, 0.8, -0.55, 0.40, 0.08, 8.3, 0.5]],
 "gate": [
  [0.030, 0.457, -1.0, -0.25, 0.50, 0.10, 6.7, 0.6],
  [0.796, 0.890, 0.8, 0.35, 0.50, 0.10, 8.9, 0.6]],
 "gateB": [
  [0.970, 0.457, 1.0, -0.25, 0.50, 0.10, 6.7, 0.6],
  [0.204, 0.890, -0.8, 0.35, 0.50, 0.10, 8.9, 0.6]],
}

class Plume extends RefCounted:
 var at: Vector2
 var width: float
 var rise: float
 var reach: float
 var life: float
 var count: int
 var tone: int
 var force: float
 var key: int
 var rich: bool = true
 var feed: float = 1.0
 var fume: float = 1.0

var _tex: Texture2D
var _high: Array[Plume] = []
var _spent: int = 0
var _load: int = 0

func setup() -> void:
 _high.clear()
 var source: Texture2D = load(ATLAS) as Texture2D
 if source == null:
  push_warning("vapour: missing atlas, run vapour_gen.py")
  return
 var image: Image = source.get_image()
 if image == null:
  _tex = source
  return
 if image.is_compressed():
  image.decompress()
 if not image.has_mipmaps():
  image.generate_mipmaps()
 _tex = ImageTexture.create_from_image(image)

func emit(g, b: Dictionary, k: String, rect: Rect2) -> void:
 if _tex == null:
  return
 # 炉口随动力收放，高处余烟稍后散尽；停稳后只留受损黑烟
 var feed: float = g.fx.power.level(b)
 var fume: float = g.fx.power.fume(b)
 if maxf(feed, fume) <= 0.0:
  _damage(g, b, k, rect, g.zoom)
  return
 var id: int = b.id
 var z: float = g.zoom
 if k.begins_with("row"):
  _house(g, k.trim_prefix("row").to_int(), id, rect, z)
 elif STACKS.has(k):
  var stacks: Array = STACKS[k]
  for i: int in stacks.size():
   var s: Array = stacks[i]
   var q: Plume = Plume.new()
   var u: float = s[0]
   var v: float = s[1]
   var mouth: float = s[2]
   var rise: float = s[3]
   var reach: float = s[4]
   q.at = rect.position + rect.size * Vector2(u, v)
   q.width = maxf(rect.size.x * mouth, z * 0.24)
   q.rise = rise * z
   q.reach = reach * z
   if k in g.w.LABS:
    q.reach *= 0.55 + 0.6 * float(g.fx.power.effort(b))
   q.life = s[5]
   q.count = s[6]
   q.tone = s[7]
   q.force = s[8]
   if k == "engineering":
    q.force *= 0.5 + 0.5 * float(g.fx.power.effort(b))
   q.feed = feed
   q.fume = fume
   q.key = id * 7 + i
   q.rich = k == "hall" or _load <= CROWDED
   _start(g, q)
 if VENTS.has(k):
  var vents: Array = VENTS[k]
  for i: int in vents.size():
   var s: Array = vents[i]
   _vent(g, s, rect, z, id * 11 + i, feed)
 _damage(g, b, k, rect, z)

func sky(g) -> void:
 if _tex == null:
  return
 _mist(g)
 for q: Plume in _high:
  _plume(g, q, true)
 _load = _high.size()
 _high.clear()
 _spent = 0

func _house(g, form: int, id: int, rect: Rect2, z: float) -> void:
 # Most hearths are cold. Only one house in three still has fuel.
 if posmod(id, 3) != 0 or _spent > HOUSE_LIMIT:
  return
 var brick: bool = form in [0, 1, 6, 7]
 var q: Plume = Plume.new()
 q.at = rect.position + rect.size * Vector2(0.353, 0.020 if brick else 0.028)
 q.width = maxf(rect.size.x * (0.085 if brick else 0.075), z * 0.13)
 var vigour: float = 0.8 + 0.4 * _rnd(id, 3)
 q.rise = z * 1.55 * vigour
 q.reach = z * 1.25 * vigour
 q.life = 5.6 + _rnd(id, 4) * 1.4
 q.rich = false
 q.count = 15
 q.tone = COAL if brick else SOOT
 q.force = 0.32
 q.key = id * 7
 _start(g, q)

func _damage(g, b: Dictionary, k: String, rect: Rect2, z: float) -> void:
 var hp: float = b.hp
 var cap: float = g.T[b.kind][6]
 var ratio: float = hp / maxf(cap, 1.0)
 var wall: bool = k.begins_with("join_") or k.begins_with("gate")
 var threshold: float = 0.35 if wall else 0.55
 if ratio >= threshold:
  return
 var harm: float = clampf(1.0 - ratio / threshold, 0.0, 1.0)
 var id: int = b.id
 var q: Plume = Plume.new()
 var seat: Vector2 = Vector2(0.62, 0.40) if k == "hall" else Vector2(0.54, 0.44)
 q.at = rect.position + rect.size * seat
 q.width = z * (0.16 if wall else (0.50 if k == "hall" else 0.27))
 q.rise = z * (0.9 if wall else (3.6 if k == "hall" else 2.4))
 q.reach = q.rise * 0.8
 q.life = 3.6 if wall else 6.8
 q.count = 10 if wall else 24
 q.tone = BLACK
 q.force = (0.22 + 0.22 * harm) if wall else (0.30 + 0.30 * harm)
 q.rich = not wall
 q.key = id * 7 + 5
 _start(g, q)

func _start(g, q: Plume) -> void:
 _plume(g, q, false)
 _high.append(q)

func _plume(g, q: Plume, high: bool) -> void:
 var now: float = g.now
 var t: float = now + float(posmod(q.key, 97)) * 1.37
 var gap: float = q.life / float(q.count)
 var head: int = floori(t / gap)
 var flow: Vector2 = g.proj(WIND)
 flow = flow.normalized()
 var steam: bool = q.tone == STEAM
 for i: int in range(q.count - 1, -1, -1):
  var serial: int = head - i
  var birth: float = float(serial) * gap
  var a: float = clampf((t - birth) / q.life, 0.0, 1.0)
  # The throat is depth sorted; the rising body crosses above roofs.
  var lift: float = smoothstep(0.10, 0.24, a)
  var share: float = lift if high else 1.0 - lift
  if share < 0.01:
   continue
  var r0: float = _rnd(serial, q.key)
  var r1: float = _rnd(serial, q.key + 31)
  var r2: float = _rnd(serial, q.key + 67)
  var climb: float = (1.0 - exp(-0.6 * a)) / 0.4512
  # Gusts travel up the column, so neighbouring puffs bend together.
  var gust: float = 1.0 + 0.17 * sin(now * 0.43 - a * 2.2)
  gust += 0.08 * sin(now * 0.97 - a * 3.6 + 1.3)
  var pos: Vector2 = q.at + flow * q.reach * pow(a, 1.45) * gust
  pos.y -= q.rise * climb
  # Birth time carries the meander, leaving one connected ribbon.
  var sway: float = q.width * 1.35 * smoothstep(0.03, 0.85, a)
  var wave: float = birth * 1.55 + float(posmod(q.key, 53))
  pos += Vector2(sin(wave), cos(wave * 0.77) * 0.45) * sway
  var size: float = q.width * 1.55 * (1.0 + 3.3 * pow(a, 0.72))
  size *= 0.86 + 0.30 * r0
  # Small billows break the ribbon edge without separating it.
  var roll: float = r2 * TAU + (r1 - 0.5) * a * 5.0
  pos += Vector2(cos(roll), sin(roll) * 0.7) * size * 0.19 * smoothstep(0.02, 0.30, a)
  var column: float = 1.0 - smoothstep(0.0, 0.3, a)
  var dims: Vector2 = Vector2(size * (1.12 - 0.16 * column), size * (0.92 + 0.36 * column))
  var tint: Color = NEAR[q.tone].lerp(FAR[q.tone], smoothstep(0.05, 0.60, a))
  var heat: float = (1.0 - smoothstep(0.0, 0.10, a)) * (0.18 if steam else 0.50)
  tint = tint.lerp(EMBER, heat)
  var shade: float = 0.76 + 0.30 * r1
  var body: Color = Color(tint.r * shade, tint.g * shade, tint.b * shade)
  var fade: float = smoothstep(0.0, 0.014, a) * pow(1.0 - a, 1.45)
  var alpha: float = fade * q.force * (1.0 + 0.55 * column) * share
  alpha *= lerpf(q.feed, q.fume, smoothstep(0.10, 0.55, a))
  body.a = minf(alpha, 0.92)
  var turn: float = (r2 - 0.5) * 0.7 + (r0 - 0.5) * 1.2 * a
  var stage: float = a * 2.6 if q.rich else 1.0
  puff(g, pos, dims, turn, body, int(r2 * 4.99), stage)
  if not q.rich or posmod(serial, 2) != 0 or q.tone == BLACK:
   continue
  # A soft crest catches the cold sky and separates the billows.
  var gain: float = 1.22 if steam else 1.32
  var crest: Color = Color(tint.r * gain, tint.g * gain, tint.b * gain)
  crest.a = minf(alpha * (1.15 if steam else 0.65), 0.92)
  var top: Vector2 = pos + Vector2(-0.10, -0.17) * size
  puff(g, top, dims * 0.74, -turn, crest, 5 + int(r0 * 2.99), stage)

func _vent(g, s: Array, rect: Rect2, z: float, key: int, gain: float) -> void:
 var u: float = s[0]
 var v: float = s[1]
 var dx: float = s[2]
 var dy: float = s[3]
 var length: float = s[4]
 var width: float = s[5]
 var period: float = s[6]
 var burst: float = s[7]
 var now: float = g.now
 var clock: float = now + _rnd(key, 9) * period
 var cycle: int = floori(clock / period)
 var local: float = clock - float(cycle) * period
 var life: float = 1.35
 if local > burst + life:
  return
 var origin: Vector2 = rect.position + rect.size * Vector2(u, v)
 var aim: Vector2 = Vector2(dx, dy).normalized()
 var flow: Vector2 = g.proj(WIND)
 var count: int = clampi(ceili(burst / 0.08), 6, 18)
 for i: int in count:
  var age: float = local - burst * float(i) / float(count)
  if age <= 0.0 or age >= life:
   continue
  var a: float = age / life
  var serial: int = cycle * 19 + i
  var r: float = _rnd(serial, key)
  var r1: float = _rnd(serial, key + 41)
  var dir: Vector2 = aim.rotated((r - 0.5) * 0.24)
  var pos: Vector2 = origin + dir * length * z * (1.0 - exp(-2.6 * a))
  pos += flow * z * 0.42 * a * a + Vector2(0.0, -0.45 * z * a * a)
  var size: float = width * z * (0.95 + 3.4 * pow(a, 0.7)) * (0.8 + 0.4 * r1)
  var tint: Color = NEAR[STEAM].lerp(FAR[STEAM], a)
  tint.a = smoothstep(0.0, 0.03, a) * pow(1.0 - a, 1.4) * 0.62 * gain
  var long: float = 1.0 + 0.7 * (1.0 - smoothstep(0.0, 0.35, a))
  # Below a quarter turn keeps baked lighting readable.
  var angle: float = clampf(atan2(dir.y * signf(dir.x + 0.0001), absf(dir.x)), -0.8, 0.8)
  var form: int = int(r * 4.99) if posmod(i, 2) == 0 else 5 + int(r * 2.99)
  puff(g, pos, Vector2(size * long, size), angle * (1.0 - a), tint, form, a * 2.8)

func _mist(g) -> void:
 var now: float = g.now
 var z: float = g.zoom
 var middle: Vector2 = g.center
 var world_seed: int = g.w.seed_id
 world_seed = posmod(world_seed, 997)
 var span: float = 46.0
 for i: int in 8:
  var fx: float = fposmod(_rnd(i, world_seed + 5) + WIND.x * now * 0.0065, 1.0)
  var fy: float = fposmod(_rnd(i, world_seed + 19) + WIND.y * now * 0.0065, 1.0)
  var cell: Vector2 = middle + (Vector2(fx, fy) - Vector2(0.5, 0.5)) * span
  var pos: Vector2 = g.pt(cell)
  var veil: float = sqrt(maxf(0.0, sin(fx * PI) * sin(fy * PI)))
  var breath: float = 0.78 + 0.22 * sin(now * 0.23 + float(i) * 2.1)
  var broad: float = z * (5.0 + 3.5 * _rnd(i, 71))
  var tint: Color = Color(0.46, 0.53, 0.56, 0.08 * veil * breath)
  var morph: float = 1.5 + 1.2 * sin(now * 0.11 + float(i))
  puff(g, pos, Vector2(broad, broad * 0.30), -0.08, tint, 5 + i % 3, morph)

func puff(g, pos: Vector2, dims: Vector2, angle: float, tint: Color, form: int, stage: float) -> void:
 if _tex == null or tint.a < 0.006 or _spent >= LIMIT:
  return
 var view: Vector2 = g.screen()
 var pad: float = maxf(dims.x, dims.y) * 0.75
 if not Rect2(Vector2.ZERO, view).grow(pad).has_point(pos):
  return
 var row: int = clampi(floori(stage), 0, 3)
 var mixed: float = clampf(stage - float(row), 0.0, 1.0)
 var target: Rect2 = Rect2(-dims * 0.5, dims)
 g.draw_set_transform(pos, angle, Vector2.ONE)
 for step: int in 2:
  var part: float = 1.0 - mixed if step == 0 else mixed
  if part < 0.04 or row + step > 3:
   continue
  var source: Rect2 = Rect2(float(form) * CELL, float(row + step) * CELL, CELL, CELL)
  g.draw_texture_rect_region(_tex, target, source, Color(tint.r, tint.g, tint.b, tint.a * part))
  _spent += 1
 g.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

static func _rnd(n: int, salt: int) -> float:
 var v: float = sin(float(posmod(n, 4096)) * 127.1 + float(posmod(salt, 4096)) * 311.7) * 43758.5453
 return v - floorf(v)
