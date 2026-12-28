extends RefCounted
const DIR: String = "res://art/fx/scar_"
const UNIT: float = 112.0
const MID: Vector2 = Vector2(96, 93)
const CORE: float = 17.0
const LANE: float = 9.0
const Rules = preload("res://world.gd")
const LIFE: float = Rules.RUBBLE_TICKS / 20.0
const HOLD: float = 0.7
# 贴图名 -> [亮度, 饱和度]，仅用于荒野遗存，战斗残骸保持原色
const WEAR: Dictionary = {
 "ruin": [0.64, 0.38], "boiler": [0.62, 0.36], "bridge": [0.64, 0.32],
 "crater": [0.86, 0.6], "gear": [0.6, 0.34], "rail": [0.64, 0.34],
 "debris0": [0.62, 0.28], "debris1": [0.62, 0.28],
 "pole0": [0.72, 0.4], "pole1": [0.68, 0.36]
}
# 每件：[贴图, 格偏移x, 格偏移y, 缩放, 明度, 占位半径]
const SITES: Dictionary = {
 "works": [
  ["boiler", 0.0, 0.0, 0.7, 1.08, 1],
  ["gear", 2.4, 0.9, 0.48, 1.0, 1],
  ["debris1", -0.6, 2.3, 0.6, 0.9, 0],
  ["pole1", -2.4, -0.9, 0.78, 0.9, 0]],
 "mill": [
  ["ruin", 0.0, 0.0, 0.7, 1.02, 1],
  ["gear", 2.2, 1.5, 0.44, 0.96, 1],
  ["debris0", -0.9, 2.4, 0.62, 0.9, 0]],
 "track": [
  ["rail", 0.0, 0.0, 0.74, 1.06, 1],
  ["gear", -2.3, 1.0, 0.54, 1.0, 1],
  ["debris0", 1.9, 1.7, 0.54, 0.88, 0]],
 "house": [
  ["ruin", -0.8, -0.8, 0.88, 0.94, 1],
  ["ruin", 2.6, -2.0, 0.66, 0.8, 1],
  ["debris0", 1.6, 1.3, 0.72, 0.86, 0],
  ["debris1", -2.2, 1.9, 0.6, 0.78, 0],
  ["pole1", 0.2, 3.6, 0.8, 0.8, 0]],
 "boiler": [
  ["ruin", -1.6, -1.4, 0.8, 0.86, 1],
  ["boiler", 1.7, 0.3, 0.8, 0.92, 1],
  ["debris1", 0.2, 2.5, 0.74, 0.84, 0],
  ["debris0", 3.4, 2.4, 0.56, 0.74, 0]],
 "yard": [
  ["rail", 0.0, 0.0, 0.82, 0.88, 1],
  ["debris0", -2.4, 0.8, 0.7, 0.82, 0],
  ["gear", 2.2, -1.9, 0.56, 0.8, 1],
  ["debris1", 1.4, 2.4, 0.58, 0.76, 0]],
 "pit": [
  ["crater", 0.0, 0.0, 0.94, 0.92, 1],
  ["debris1", 2.4, -0.8, 0.72, 0.82, 0],
  ["rail", -2.5, 1.7, 0.62, 0.78, 1],
  ["debris0", 0.8, 2.6, 0.56, 0.76, 0],
  ["boiler", -1.9, -2.3, 0.6, 0.84, 1]],
 "bridge": [
  ["bridge", 0.0, 0.0, 0.88, 0.92, 1],
  ["debris0", 2.2, 1.3, 0.66, 0.82, 0],
  ["debris1", -1.9, 2.0, 0.56, 0.76, 0],
  ["rail", 3.0, -1.4, 0.64, 0.84, 1]]
}
const LIMIT: Dictionary = {"house": 8, "boiler": 4, "yard": 4, "pit": 6, "bridge": 5}
const NEAR: Array[String] = ["works", "track", "mill", "works", "track"]
# 铜绿与铁锈色偏；SINK 为倾覆件的最大倾角
const RUST: Dictionary = {"boiler": Color(0.96, 1.06, 1.0), "gear": Color(1.16, 0.98, 0.84), "rail": Color(1.12, 0.98, 0.88)}
const SINK: Dictionary = {"boiler": 0.2, "gear": 0.26, "pole1": 0.16}
var tex: Dictionary = {}
var worn: Dictionary = {}
var props: Array[Dictionary] = []
var wires: Array[Array] = []
var lane_rect: Rect2i = Rect2i()
var stamp_time: float = 0.0
var hall_ms: int = -1

func setup() -> void:
 for n: String in ["ruin", "boiler", "bridge", "crater", "gear", "rail", "debris0", "debris1", "pole0", "pole1", "wreck0", "wreck1", "wreckw", "wreck0_e", "wreck1_e", "wreckw_e", "crack", "crack_e"]:
  tex[n] = load(DIR + n + ".png") as Texture2D
 for n: String in WEAR:
  var grade: Array = WEAR[n]
  var source: Texture2D = tex[n]
  worn[n] = weather(source, float(grade[0]), float(grade[1]))

# 启动时一次性做旧；读不到图像时退回原贴图
func weather(source: Texture2D, light: float, sat: float) -> Texture2D:
 var img: Image = source.get_image()
 if img == null or img.is_empty():
  return source
 if img.is_compressed() and img.decompress() != OK:
  return source
 img.clear_mipmaps()
 img.convert(Image.FORMAT_RGBA8)
 img.adjust_bcs(light, 1.0, sat)
 img.generate_mipmaps()
 return ImageTexture.create_from_image(img)

func h(n: int) -> float:
 return fposmod(sin(float(n % 99991) * 12.9898) * 43758.5453, 1.0)

func clear_at(g, c: Vector2, r: int, busy: bool = true) -> bool:
 var wide: int = r + 2
 for y: int in range(int(c.y) - wide, int(c.y) + wide + 1):
  for x: int in range(int(c.x) - wide, int(c.x) + wide + 1):
   if x < 1 or y < 1 or x > 190 or y > 190:
    return false
   var i: int = y * 192 + x
   if int(g.w.ore[i]) != 0:
    return false
   if absi(x - int(c.x)) <= r and absi(y - int(c.y)) <= r:
    if int(g.w.land[i]) >= 2 or (busy and int(g.w.occ[i]) != 0):
     return false
 return true

# 周边主导地形：0旷野 2林 3岩 4水
func terrain(g, c: Vector2) -> int:
 var count: Array[int] = [0, 0, 0, 0, 0]
 for k: int in 24:
  var reach: float = 3.5 if k < 12 else 5.5
  var p: Vector2 = c + Vector2.from_angle(float(k) * TAU / 12.0) * reach
  var i: int = clampi(int(p.y), 0, 191) * 192 + clampi(int(p.x), 0, 191)
  count[clampi(int(g.w.land[i]), 0, 4)] += 1
 var best: int = 0
 var most: int = 2
 for k: int in [4, 3, 2]:
  if count[k] > most:
   most = count[k]
   best = k
 return best

func add(g, n: String, c: Vector2, r: int, gap: float, s: float, tone: float, core: float = CORE) -> Dictionary:
 if c.distance_to(MID) < core or not clear_at(g, c, r) or covered(g, c, r + 1):
  return {}
 for q: Dictionary in props:
  var p: Vector2 = q["p"]
  if p.distance_to(c) < gap:
   return {}
 var item: Dictionary = {"n": n, "p": c, "r": r, "s": s, "t": tone, "a": 1.0, "lane": false}
 props.append(item)
 return item

func reset(g) -> void:
 props.clear()
 wires.clear()
 hall_ms = -1
 var rng: RandomNumberGenerator = RandomNumberGenerator.new()
 rng.seed = int(g.w.seed_id) * 7919 + 1847
 var camps: Array[Vector2] = outskirts(g)
 var spots: Array[Vector2] = []
 var kinds: Array[String] = []
 var used: Dictionary = {}
 # 前段照顾默认镜头外缘，后段铺向全图
 for i: int in 900:
  var c: Vector2 = Vector2(rng.randf_range(7, 185), rng.randf_range(7, 185))
  var flip: float = rng.randf()
  if i < 180:
   if spots.size() >= 4:
    continue
   c = MID + Vector2.from_angle(rng.randf() * TAU) * rng.randf_range(20.0, 31.0)
  if c.distance_to(MID) < CORE + 2.0 or not clear_at(g, c, 1):
   continue
  var kind: String = "boiler" if flip < 0.5 else "yard"
  match terrain(g, c):
   2:
    kind = "house"
   3:
    kind = "pit"
   4:
    kind = "bridge"
  if int(used.get(kind, 0)) >= int(LIMIT[kind]):
   continue
  var free: bool = not camps.any(func(p: Vector2) -> bool: return p.distance_to(c) < 10.0)
  for j: int in spots.size():
   var gap: float = 40.0 if kinds[j] == kind else 17.0
   if spots[j].distance_to(c) < gap:
    free = false
    break
  if not free:
   continue
  if settle(g, kind, c, rng):
   spots.append(c)
   kinds.append(kind)
   used[kind] = int(used.get(kind, 0)) + 1
 telegraph(g, spots, rng)
 # 零散碎料只留在地形边缘，旷野保持空旷
 for i: int in 420:
  var c: Vector2 = Vector2(rng.randf_range(4, 188), rng.randf_range(4, 188))
  var s: float = rng.randf_range(0.42, 0.66)
  var tone: float = rng.randf_range(0.68, 0.84)
  var pick: int = rng.randi() % 2
  if terrain(g, c) >= 2:
   add(g, "debris%d" % pick, c, 0, 8.0, s, tone)
 props.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
  var p: Vector2 = a["p"]
  var q: Vector2 = b["p"]
  return p.x + p.y < q.x + q.y)
 mark_lane(g)
 stamp_time = 0.0
 for q:Dictionary in props:
  if q.lane:q.a=0.0

# 城郊遗址：分扇区错落，选点只看地形矿藏，读档后不会挪进城里
func outskirts(g) -> Array[Vector2]:
 var camps: Array[Vector2] = []
 var rng: RandomNumberGenerator = RandomNumberGenerator.new()
 var spin: float = h(int(g.w.seed_id) + 5) * TAU
 for k: int in NEAR.size():
  rng.seed = int(g.w.seed_id) * 6151 + k * 977 + 31
  for _t: int in 60:
   var turn: float = spin + (float(k) + rng.randf_range(0.12, 0.88)) * TAU / float(NEAR.size())
   var c: Vector2 = MID + Vector2.from_angle(turn) * rng.randf_range(12.5, 20.0)
   if not clear_at(g, c, 2, false) or camps.any(func(p: Vector2) -> bool: return p.distance_to(c) < 9.0):
    continue
   camps.append(c)
   var mark: int = props.size()
   if settle(g, NEAR[k], c, rng, 10.0) and k % 3 == 0:
    props[mark]["ember"] = true
   break
 # 两截断头电线
 for k: int in range(1, camps.size(), 2):
  var dir: Vector2 = MID.direction_to(camps[k]).orthogonal()
  var run: Array[Dictionary] = []
  for j: int in 3:
   var spot: Vector2 = camps[k] + dir * (4.0 + 3.6 * float(j))
   var pole: Dictionary = add(g, "pole0" if j < 2 else "pole1", spot, 0, 1.8, 0.8, 0.94, 10.0)
   if pole.is_empty():
    break
   if j < 2:
    run.append(pole)
  if run.size() > 1:
   wires.append(run)
 for q: Dictionary in props:
  q["near"] = true
 return camps

func settle(g, kind: String, c: Vector2, rng: RandomNumberGenerator, core: float = CORE) -> bool:
 var flip: bool = rng.randf() < 0.5
 var parts: Array = SITES[kind]
 var first: bool = true
 for part: Array in parts:
  var shift: Vector2 = Vector2(float(part[1]), float(part[2]))
  if flip:
   shift = Vector2(shift.y, shift.x)
  shift += Vector2(rng.randf_range(-0.35, 0.35), rng.randf_range(-0.35, 0.35))
  var s: float = float(part[3]) * rng.randf_range(0.94, 1.06)
  var item: Dictionary = add(g, str(part[0]), c + shift, int(part[5]), 1.7, s, float(part[4]), core)
  if first and item.is_empty():
   return false
  first = false
  item["tilt"] = float(SINK.get(part[0], 0.0)) * rng.randf_range(0.5, 1.0) * (1.0 if flip else -1.0)
 return true

# 聚落之间残存的电报线，断杆处自然中断
func telegraph(g, spots: Array[Vector2], rng: RandomNumberGenerator) -> void:
 var made: int = 0
 var joined: Dictionary = {}
 for i: int in spots.size():
  if made >= 4:
   return
  if joined.has(i):
   continue
  var near: int = -1
  var best: float = 44.0
  for j: int in spots.size():
   var d: float = spots[i].distance_to(spots[j])
   if j != i and not joined.has(j) and d < best:
    best = d
    near = j
  if near < 0:
   continue
  joined[i] = true
  joined[near] = true
  made += 1
  var dir: Vector2 = spots[i].direction_to(spots[near])
  var bow: float = rng.randf_range(-1.6, 1.6)
  var total: int = mini(6, int((best - 7.0) / 4.8) + 1)
  var run: Array[Dictionary] = []
  for k: int in total:
   var u: float = float(k) / maxf(1.0, float(total - 1))
   var c: Vector2 = spots[i] + dir * (4.0 + 4.8 * float(k)) + dir.orthogonal() * bow * sin(u * PI)
   var broken: bool = rng.randf() < 0.3
   var s: float = rng.randf_range(0.82, 0.92)
   var pole: Dictionary = add(g, "pole1" if broken else "pole0", c, 0, 1.8, s, 0.86)
   if pole.is_empty() or broken:
    if run.size() > 1:
     wires.append(run)
    run = []
   else:
    run.append(pole)
  if run.size() > 1:
   wires.append(run)

func mark_lane(g) -> void:
 lane_rect = g.w.front
 var zone: Rect2 = Rect2(lane_rect)
 var from: Vector2 = zone.get_center()
 var active: bool = zone.has_area()
 zone = zone.grow(2.0)
 for q: Dictionary in props:
  var c: Vector2 = q["p"]
  var near: Vector2 = Geometry2D.get_closest_point_to_segment(c, from, MID)
  q["lane"] = active and (zone.has_point(c) or near.distance_to(c) < (4.5 if q.has("near") else LANE))

func covered(g, c: Vector2, r: int) -> bool:
 for y: int in range(int(c.y) - r, int(c.y) + r + 1):
  for x: int in range(int(c.x) - r, int(c.x) + r + 1):
   if int(g.w.occ[clampi(y, 0, 191) * 192 + clampi(x, 0, 191)]) != 0:
    return true
 return false

func seen(g, p: Vector2, m: float) -> bool:
 var s: Vector2 = g.screen()
 return p.x > -m and p.y > -m and p.x < s.x + m and p.y < s.y + m

func stamp(g, n: String, p: Vector2, s: float, c: Color) -> void:
 var t: Texture2D = tex[n]
 blit(g, t, p, s, c)

func blit(g, t: Texture2D, p: Vector2, s: float, c: Color) -> void:
 var z: float = g.zoom
 var d: Vector2 = t.get_size() * z * s / UNIT
 g.draw_texture_rect(t, Rect2(p - d * Vector2(0.5, 0.64), d), false, c)

func clock(g) -> float:
 return float(g.w.tick) / 20.0 + float(g.carry)

func relics(g) -> void:
 var z: float = g.zoom
 var fade: float = clampf(g.now - stamp_time, 0.0, 0.1) * 3.0
 stamp_time = g.now
 var front: Rect2i = g.w.front
 if front != lane_rect:
  mark_lane(g)
 for q: Dictionary in props:
  var c: Vector2 = q["p"]
  var p: Vector2 = g.pt(c)
  if not seen(g, p, z * 6.0):
   continue
  var r: int = q["r"]
  # 被施工清理过的荒野遗存不再长回，免得像未消失的废墟
  if not q.has("gone") and covered(g, c, r + 1):
   q["gone"] = true
  var hidden: bool = bool(q["lane"]) or q.has("gone")
  var a: float = move_toward(float(q["a"]), 0.0 if hidden else 1.0, fade * (0.4 if hidden else 1.0))
  q["a"] = a
  if a <= 0.01 or not seen(g, p, z * 3.0):
   continue
  var n: String = q["n"]
  var s: float = q["s"]
  var t: float = q["t"]
  # 煤灰接地影，让物件沉进地面
  if r > 0 and n != "crater":
   g.haze(p, Vector2(1.25, 0.6) * z * s, Color(0.02, 0.025, 0.03, 0.3 * a))
  var picture: Texture2D = worn[n]
  var tint: Color = RUST.get(n, Color(0.95, 1.0, 1.04))
  var tilt: float = float(q.get("tilt", 0.0))
  g.draw_set_transform(p, tilt)
  blit(g, picture, Vector2.ZERO, s, Color(tint.r * t, tint.g * t, tint.b * t, 0.94 * a))
  g.draw_set_transform(Vector2.ZERO)
  # 灰土漫过底部，形成半埋感
  if r > 0 and tilt != 0.0:
   g.haze(p + Vector2(0, 0.3) * z * s, Vector2(1.1, 0.34) * z * s, Color(0.13, 0.14, 0.15, 0.42 * a))
  if q.has("ember"):
   var now: float = g.now
   var heat: float = a * (0.7 + 0.3 * sin(now * 1.7 + c.x))
   g.haze(p - Vector2(0, 0.2) * z * s, Vector2(0.34, 0.2) * z * s, Color(0.9, 0.24, 0.05, 0.3 * heat))
   var u: float = fposmod(now * 0.22 + h(int(c.x)), 1.0)
   var spark: Vector2 = p + Vector2(0.12 * sin(u * 5.0), -0.25 - u * 0.8) * z
   g.draw_circle(spark, z * 0.016, Color(1.0, 0.45, 0.12, 0.6 * a * sin(u * PI)))

func cable(g, a: Vector2, b: Vector2, sag: Vector2, alpha: float) -> void:
 var pts: PackedVector2Array = PackedVector2Array()
 for k: int in 11:
  var u: float = float(k) / 10.0
  pts.append(a.lerp(b, u) + sag * 4.0 * u * (1.0 - u))
 var z: float = g.zoom
 g.draw_polyline(pts, Color(0.05, 0.057, 0.063, 0.58 * alpha), maxf(1.0, z * 0.016), true)

func lines(g) -> void:
 var z: float = g.zoom
 var now: float = g.now
 for run: Array in wires:
  for i: int in run.size():
   var q: Dictionary = run[i]
   var c: Vector2 = q["p"]
   var a: Vector2 = g.pt(c)
   var alpha: float = q["a"]
   if alpha <= 0.01 or not seen(g, a, z * 5.0):
    continue
   var s: float = q["s"]
   var sway: float = sin(now * 0.9 + c.x) * z
   if i == run.size() - 1:
    # 断端只垂一根残线
    var tip: Vector2 = a + Vector2(0.28, -1.41) * z * s
    var foot: Vector2 = a + Vector2(z * 0.46 + sway * 0.04, -z * 0.12)
    cable(g, tip, foot, Vector2(-z * 0.08 + sway * 0.02, z * 0.12), alpha)
    continue
   var other: Dictionary = run[i + 1]
   var link: float = minf(alpha, float(other["a"]))
   if link <= 0.01:
    continue
   var far: Vector2 = other["p"]
   var b: Vector2 = g.pt(far)
   var s2: float = other["s"]
   for side: int in 2:
    var off: Vector2 = Vector2(-0.28 if side == 0 else 0.28, -1.41) * z
    var sag: Vector2 = Vector2(sway * 0.02, z * (0.2 + 0.1 * float(side)))
    cable(g, a + off * s, b + off * s2, sag, link)

func ground(g) -> void:
 var z: float = g.zoom
 var now: float = g.now
 relics(g)
 lines(g)
 # 战斗残骸：短暂停留后完全淡出
 for item: Array in collapses(g):
  var r: Rect2i = item[0]
  var key: int = item[2]
  var alpha: float = item[3]
  var p: Vector2 = g.pt(g.mid(r))
  if alpha <= 0.01 or not seen(g, p, z * 4.0):
   continue
  var side: int = maxi(r.size.x, r.size.y)
  var n: String = "wreckw" if side < 2 else "wreck%d" % (key % 2)
  var s: float = 1.0 if side < 2 else float(side) / 2.0
  stamp(g, n, p, s, Color(0.95, 0.93, 0.92, alpha))
  var pulse: float = 0.8 + 0.13 * sin(now * 2.3 + float(key))
  var heat: float = alpha * pulse * exp(-float(item[1]) * 0.9)
  stamp(g, n + "_e", p, s, Color(1, 1, 1, heat))
  g.haze(p, Vector2(1.5, 0.8) * z * s, Color(0.85, 0.2, 0.04, 0.16 * heat))

func remains(age: float) -> float:
 return smoothstep(0.0, 0.15, age) * (1.0 - smoothstep(HOLD, LIFE * 0.9, age))

# 当前崩塌：[占地, 年龄秒, 稳定种子, 残骸透明度]
func collapses(g) -> Array[Array]:
 var list: Array[Array] = []
 for j: int in g.w.rubble.size():
  var age: float = age_of(g, j)
  if age >= LIFE:
   continue
  var r: Rect2i = g.w.rubble[j]
  var born: int = g.w.rubble_ticks[j]
  var key: int = r.position.y * 192 + r.position.x + born * 7
  list.append([r, age, key, remains(age)])
 if g.w.lost and g.w.lots.has(1):
  # 失败后模拟时钟停止，市政厅崩塌改走真实时间，残骸保留到重开
  if hall_ms < 0:
   hall_ms = Time.get_ticks_msec()
  var since: float = float(Time.get_ticks_msec() - hall_ms) / 1000.0
  var site: Rect2i = g.w.lots[1]["rect"]
  list.append([site, since, 1, remains(minf(since, HOLD))])
 return list

func age_of(g, j: int) -> float:
 if j >= g.w.rubble_ticks.size():
  return 999.0
 return maxf(0.0, clock(g) - float(g.w.rubble_ticks[j]) / 20.0)

func anchors(k: String) -> PackedVector2Array:
 if k.begins_with("row"):
  return PackedVector2Array([Vector2(0.3, 0.66), Vector2(0.74, 0.68)])
 if k == "hall":
  return PackedVector2Array([Vector2(0.29, 0.5), Vector2(0.7, 0.72)])
 if k == "tower":
  return PackedVector2Array([Vector2(0.32, 0.62), Vector2(0.68, 0.62)])
 if k == "gate":
  return PackedVector2Array([Vector2(0.36, 0.46), Vector2(0.65, 0.65)])
 if k == "gateB":
  return PackedVector2Array([Vector2(0.64, 0.46), Vector2(0.35, 0.65)])
 if k.begins_with("join"):
  return PackedVector2Array([Vector2(0.5, 0.6)])
 return PackedVector2Array([Vector2(0.36, 0.64), Vector2(0.76, 0.66)])

func wounds(g, b: Dictionary, k: String, rect: Rect2) -> void:
 var full: float = maxf(1.0, float(g.T[b["kind"]][6]))
 var hurt: float = 1.0 - clampf(float(b["hp"]) / full, 0.0, 1.0)
 var id: int = int(b["id"])
 var now: float = g.now
 var z: float = g.zoom
 var spots: PackedVector2Array = anchors(k)
 if hurt > 0.2:
  for i: int in spots.size():
   var force: float = clampf((hurt - 0.2 - 0.2 * float(i)) * 2.2, 0.0, 1.0)
   if force <= 0.0:
    continue
   var d: float = minf(rect.size.x, rect.size.y) * (0.24 + 0.14 * force)
   var skew: float = 0.59 if i == 0 else -0.59
   if k == "gate" or k == "gateB":
    skew = 0.59 if k == "gate" else -0.59
   var o: Vector2 = rect.position + rect.size * spots[i]
   g.draw_set_transform_matrix(Transform2D(Vector2(0.85, 0.85 * skew), Vector2(0, 1), o))
   var box: Rect2 = Rect2(-d * 0.5, -d * 0.5, d, d)
   g.draw_texture_rect(tex["crack"], box, false, Color(1, 1, 1, 0.35 + 0.6 * force))
   if hurt > 0.55:
    var glow: float = (hurt - 0.45) * (0.8 + 0.2 * sin(now * 5.0 + float(id + i)))
    g.draw_texture_rect(tex["crack_e"], box, false, Color(1, 1, 1, glow))
   g.draw_set_transform(Vector2.ZERO)
   if hurt > 0.6:
    for q: int in 3:
     var cyc: float = now * 0.8 + h(id * 13 + i * 7 + q)
     var u: float = fposmod(cyc, 1.0)
     var vx: float = h(int(cyc) * 5 + q + id) - 0.5
     var e: Vector2 = o + Vector2(vx * z * u, (-0.3 * u + 0.9 * u * u) * z)
     g.draw_line(e, e + Vector2(vx, 0.5) * z * 0.07, Color(1.0, 0.55, 0.16, 1.0 - u), 1.3, true)
 var hit: int = int(b["flash"])
 var age: float = clock(g) - float(hit) / 20.0
 if hit > 0 and age >= 0.0 and age < 0.4:
  var o: Vector2 = rect.position + rect.size * spots[(hit + id) % spots.size()]
  var fade: float = 1.0 - age / 0.4
  g.haze(o, Vector2(0.45, 0.4) * z, Color(1.0, 0.48, 0.14, 0.3 * fade * fade))
  for q: int in 8:
   var n: int = hit * 31 + id * 17 + q
   var v: Vector2 = Vector2(h(n) * 3.6 - 1.8, -0.5 - h(n + 401) * 2.0) * z
   var p: Vector2 = o + v * age + Vector2(0, 4.5 * z * age * age)
   g.draw_line(p, p - v * 0.045, Color(1.0, 0.68, 0.28, fade), 1.5, true)

func air(g) -> void:
 var z: float = g.zoom
 for item: Array in collapses(g):
  var r: Rect2i = item[0]
  var age: float = item[1]
  var key: int = item[2]
  if age >= LIFE:
   continue
  var o: Vector2 = g.pt(g.mid(r))
  if not seen(g, o, z * 5.0):
   continue
  var s: float = 0.55 + 0.32 * float(maxi(r.size.x, r.size.y))
  var left: float = 1.0 - age / LIFE
  if age < 0.35:
   g.haze(o - Vector2(0, 0.4 * z), Vector2(1.5, 1.0) * z * s, Color(1.0, 0.45, 0.12, 0.5 * (1.0 - age / 0.35)))
  # 尘环
  var spread: float = 1.0 - exp(-age * 2.8)
  var fade: float = minf(age * 8.0, 1.0) * pow(left, 1.6)
  for q: int in 11:
   var a: float = (float(q) + h(key * 41 + q)) * TAU / 11.0
   var p: Vector2 = o + Vector2(cos(a), sin(a) * 0.59) * z * s * spread * (0.7 + 0.6 * h(key + q * 9))
   p.y -= z * age * (0.1 + 0.14 * h(key * 3 + q))
   g.haze(p, Vector2(0.75, 0.5) * z * s * (0.5 + spread * 0.6), Color(0.24, 0.21, 0.19, 0.34 * fade))
  # 飞散碎块
  if age < 1.6:
   for q: int in 20:
    var n: int = key * 97 + q * 5
    var a: float = h(n) * TAU
    var life: float = 0.7 + 0.5 * h(n + 3)
    var t: float = minf(age, life)
    var p: Vector2 = o + Vector2(cos(a), sin(a) * 0.59) * z * s * t * (0.8 + 1.4 * h(n + 1))
    p.y -= 5.0 * z * t * (life - t)
    var d: Vector2 = Vector2.from_angle(a + t * 9.0) * z * (0.04 + 0.07 * h(n + 2))
    var w: Vector2 = d.orthogonal() * 0.45
    var c: Color = Color(0.13, 0.09, 0.07) if q % 3 != 0 else Color(0.55, 0.2, 0.07)
    c.a = clampf((1.6 - age) * 2.5, 0.0, 1.0)
    g.draw_colored_polygon(PackedVector2Array([p - d, p + w, p + d * 0.8, p - w]), c)
  # 余烬随崩塌一起熄灭
  for q: int in 6:
   var cyc: float = age * 0.6 + h(key * 23 + q)
   var u: float = fposmod(cyc, 1.0)
   var x: float = h(int(cyc) * 7 + q + key) - 0.5
   var p: Vector2 = o + Vector2(x * s + sin(age * 2.0 + float(q)) * 0.08 + u * 0.25, -u * 1.5) * z
   g.draw_circle(p, z * 0.018 * (1.3 - u), Color(1.0, 0.42, 0.1, sin(u * PI) * 0.8 * left))
