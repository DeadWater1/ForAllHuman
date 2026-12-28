extends RefCounted
# 断崖山体, 放在 Godot/fx/crags.gd。reset 时按山地距离场铺设岩块并分段建网格,
# 固定图画在底图之上, 随机图插在 frontier 地表与林木之间。

const N: int = 192
const PATH: String = "res://art/fx/crags"
const SLICE: int = 96
const DIAG: float = 0.70710678
const Frontier = preload("res://fx/frontier.gd")
# 依次为大岩脊、中岩体、边缘小岩、碎石底、走向窄脊: 最小深度, 最小缩放, 落在山地内的比例
const DEEP: Array[float] = [1.95, 1.12, 0.0, 0.0, 0.45]
const LEAST: Array[float] = [0.72, 0.64, 0.5, 0.0, 0.59]
const FIT: Array[float] = [0.88, 0.82, 0.0, 0.0, 0.67]

var kit: Frontier
var tex: ImageTexture
var uvs: Array[Array] = []
var boxes: Array[Rect2] = []
var rises: PackedFloat32Array = PackedFloat32Array()
var reach: PackedVector2Array = PackedVector2Array()
var packs: Array[Array] = [[], [], [], [], []]
var item: RID
var sunk: RID
var baked: bool = true
var meshes: Array[ArrayMesh] = []
var bounds: Array[Rect2] = []
var rng: RandomNumberGenerator = RandomNumberGenerator.new()
var swell: FastNoiseLite = FastNoiseLite.new()
var mask: PackedByteArray = PackedByteArray()
var taken: PackedByteArray = PackedByteArray()
var back: PackedInt32Array = PackedInt32Array()
var depth: PackedFloat32Array = PackedFloat32Array()
var picks: Array = []

func _notification(what: int) -> void:
 if what == NOTIFICATION_PREDELETE and item.is_valid():
  RenderingServer.free_rid(item)

func setup() -> void:
 tex = null
 uvs.clear()
 boxes.clear()
 rises.clear()
 reach.clear()
 packs = [[], [], [], [], []]
 if not FileAccess.file_exists(PATH + ".json"):
  push_warning("crags.json 缺失, 请先运行 crags.py 并导入")
  return
 var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(PATH + ".json"))
 if not parsed is Dictionary:
  return
 var info: Dictionary = parsed
 var unit: float = 1.0 / float(info["px"])
 var full: Array = info["size"]
 var wide: float = float(full[0])
 var tall: float = float(full[1])
 for pair: Array in info["reach"]:
  reach.append(Vector2(float(pair[0]), float(pair[1])))
 for row: Array in info["tiles"]:
  var w: float = float(row[3])
  var h: float = float(row[4])
  packs[int(row[0])].append(uvs.size())
  uvs.append([float(row[1]) / wide, float(row[2]) / tall, w / wide, h / tall])
  boxes.append(Rect2(-float(row[5]) * unit, -float(row[6]) * unit, w * unit, h * unit))
  rises.append(float(row[7]))
 kit = Frontier.new()
 tex = kit._texture("crags.png", false)

func reset(g) -> void:
 meshes.clear()
 bounds.clear()
 picks.clear()
 if item.is_valid():
  RenderingServer.canvas_item_clear(item)
 if tex == null:
  return
 baked = int(g.w.map_mode) != 4
 var sid: int = int(g.w.seed_id)
 rng.seed = sid * 5303 + 617
 swell.seed = sid + 211
 swell.frequency = 0.07
 var land: Variant = g.w.land
 var ore: Variant = g.w.ore
 mask.resize(N * N)
 mask.fill(0)
 taken.resize(N * N)
 taken.fill(0)
 back.resize(N * N)
 back.fill(0)
 for y: int in range(N):
  for x: int in range(N):
   var i: int = y * N + x
   if int(land[i]) != 3 or int(ore[i]) != 0:
    continue
   # 固定图的树冠已烘焙, 紧邻林地后方的山格保留原貌
   if baked and x + 1 < N and y + 1 < N and int(land[i + N + 1]) == 2:
    continue
   mask[i] = 3
   back[i] = 1 + (back[i - N - 1] if x > 0 and y > 0 else 8)
 depth = kit._field(mask, 3)
 var order: PackedVector2Array = PackedVector2Array()
 var beds: Array = []
 for i: int in range(N * N):
  if mask[i] != 3:
   continue
  order.append(Vector2(depth[i] + minf(back[i], 6.0) * 0.25 + rng.randf() * 0.75, float(i)))
  var x: int = i % N
  var y: int = floori(float(i) / float(N))
  # 山缘每格都铺碎石底, 盖住底图旧断崖
  var edge: bool = depth[i] < 1.5
  if edge or (x * 2 + y) % 3 == 0:
   var fx: float = float(x) + rng.randf_range(0.3, 0.7)
   var fy: float = float(y) + rng.randf_range(0.3, 0.7)
   var slot: Array = packs[3]
   var t: int = int(slot[rng.randi_range(0, slot.size() - 1)])
   var s: float = (0.68 if edge else 1.10) * rng.randf_range(0.92, 1.08)
   beds.append([(fx + fy) * 0.295, (fx - fy) * 0.5, 0.14 if back[i] == 1 else 0.0, s, t, rng.randf_range(0.82, 0.92)])
 order.sort()
 order.reverse()
 # 先铺大岩脊与中岩体, 再以顺走向的窄脊连接山缘, 最后用小岩收边
 var plan: Array[Vector2] = [Vector2(0.0, 0.43), Vector2(4.0, 0.49), Vector2(1.0, 0.36), Vector2(4.0, 0.21), Vector2(1.0, 0.18), Vector2(2.0, 0.0)]
 for step: Vector2 in plan:
  for q: Vector2 in order:
   _try(int(q.y), int(step.x), step.y)
 _bake(beds)
 _bake(picks)
 picks.clear()

# 身后连续山格的平均数, 用来限制岩体向后遮挡的高度
func _room(x: int, y: int, side: int) -> float:
 var total: float = 0.0
 for k: int in range(-side, side + 1):
  var ax: int = x + k
  var ay: int = y - k
  if ax >= 0 and ay >= 0 and ax < N and ay < N:
   total += float(back[ay * N + ax])
 return total / float(side * 2 + 1) * 0.59 + 0.3

func _try(i: int, tier: int, need: float) -> void:
 var d: float = depth[i]
 if taken[i] != 0 or d < DEEP[tier]:
  return
 var x: int = i % N
 var y: int = floori(float(i) / float(N))
 var lump: float = swell.get_noise_2d(float(x), float(y))
 if tier == 0 and lump < -0.40:
  return
 var slot: Array = packs[tier]
 if slot.is_empty():
  return
 var pick: int = rng.randi_range(0, slot.size() - 1)
 var along: int = 0
 if tier == 4:
  # 偶数图沿格 x 走向, 奇数图沿格 y 走向
  along = _trend(x, y)
  pick = pick - pick % 2 + along
 var t: int = int(slot[pick])
 var size: float = rng.randf_range(0.9, 1.1) * (1.0 + lump * 0.16)
 if d < 1.0:
  size *= 0.92
 # 向脊线聚集体量，背后的山地承接高差。山脚保留清晰边界。
 var room: float = _room(x, y, 1 if tier < 2 else 0)
 if tier == 0 or tier == 1:
  room += 0.36 + minf(d, 4.0) * 0.12
  size *= 1.12 if tier == 0 else 1.04
 elif tier == 4:
  room += 0.44
 size = minf(size, room / rises[t])
 if size < LEAST[tier]:
  return
 if tier != 2:
  if not _claim(x, y, tier, size, need, along):
   return
 else:
  taken[i] = 1
  for n: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
   var ax: int = x + n.x
   var ay: int = y + n.y
   if ax >= 0 and ay >= 0 and ax < N and ay < N and rng.randf() < (0.15 if depth[ay * N + ax] < 1.5 else 0.45):
    taken[ay * N + ax] = 1
 var at: Vector2 = Vector2(float(x) + 0.5, float(y) + 0.5)
 at += Vector2(rng.randf_range(-0.15, 0.15), rng.randf_range(-0.15, 0.15))
 if d < 1.5 and x > 0 and y > 0 and x < N - 1 and y < N - 1:
  # 边缘岩块向山体内侧收, 给通道留空
  var pull: Vector2 = Vector2(depth[i + 1] - depth[i - 1], depth[i + N] - depth[i - N])
  at += pull.limit_length(1.0) * 0.16
 var lift: float = clampf(d - 1.3, 0.0, 4.0) * 0.14 * (1.0 + lump * 0.6)
 lift = clampf(lift, 0.0, maxf(0.0, room - rises[t] * size))
 var v: float = minf(1.0, rng.randf_range(0.88, 0.98) + minf(d, 6.0) * 0.017)
 picks.append([(at.x + at.y) * 0.295, (at.x - at.y) * 0.5, lift, size, t, v])

# 山脊走向: 沿格 x 连续更长取 0, 否则取 1
func _trend(x: int, y: int) -> int:
 var run: int = 0
 for k: int in range(-3, 4):
  if x + k >= 0 and x + k < N and mask[y * N + x + k] == 3:
   run += 1
  if y + k >= 0 and y + k < N and mask[(y + k) * N + x] == 3:
   run -= 1
 if run == 0:
  return (x + y) % 2
 return 0 if run > 0 else 1

func _claim(x: int, y: int, tier: int, size: float, need: float, along: int) -> bool:
 var limit: float = 1.12 if tier == 4 else 0.63
 var r: Vector2 = reach[tier] * size
 var span: int = ceili(maxf(r.x, r.y))
 var total: int = 0
 var inside: int = 0
 var fresh: int = 0
 var hits: PackedInt32Array = PackedInt32Array()
 for dy: int in range(-span, span + 1):
  for dx: int in range(-span, span + 1):
   var u: float = float(dx - dy) * DIAG
   var v: float = float(dx + dy) * DIAG
   if tier == 4:
    u = float(dx if along == 0 else dy)
    v = float(dy if along == 0 else dx)
   u /= r.x
   v /= r.y
   if u * u + v * v > limit:
    continue
   total += 1
   var ax: int = x + dx
   var ay: int = y + dy
   if ax < 0 or ay < 0 or ax >= N or ay >= N:
    inside += 1
    continue
   var k: int = ay * N + ax
   if mask[k] == 3:
    inside += 1
    if taken[k] == 0:
     fresh += 1
    hits.append(k)
 if float(inside) < float(total) * FIT[tier] or float(fresh) < float(total) * need:
  return false
 for k: int in hits:
  taken[k] = 1
 return true

func _before(a: Array, b: Array) -> bool:
 return float(a[0]) < float(b[0])

# 由远及近排序后分段成网格, 段间顺序即遮挡顺序
func _bake(list: Array) -> void:
 list.sort_custom(_before)
 for first: int in range(0, list.size(), SLICE):
  kit._v.clear()
  kit._u.clear()
  kit._c.clear()
  var area: Rect2 = Rect2()
  for k: int in range(first, mini(first + SLICE, list.size())):
   var e: Array = list[k]
   var size: float = float(e[3])
   var t: int = int(e[4])
   var v: float = float(e[5])
   var box: Rect2 = boxes[t]
   var a: Vector2 = Vector2(float(e[1]), float(e[0]) - float(e[2])) + box.position * size
   var c: Vector2 = a + box.size * size
   kit._quad(uvs[t], a, Vector2(c.x, a.y), c, Vector2(a.x, c.y), Color(v, v, v), Color(v * 0.68, v * 0.73, v * 0.82))
   var quad: Rect2 = Rect2(a, c - a)
   area = quad if k == first else area.merge(quad)
  meshes.append(kit._commit())
  bounds.append(area)

func _layer(g) -> RID:
 var terrain: RID = g.frontier.terrain
 if not terrain.is_valid():
  return g.get_canvas_item()
 if not item.is_valid():
  item = kit._item(g, -4096)
 if terrain != sunk:
  # 地表下移一层, 让山体落在地表之上、林木与矿石之下
  RenderingServer.canvas_item_set_draw_index(terrain, -4097)
  sunk = terrain
 return item

func ground(g) -> void:
 if item.is_valid():
  RenderingServer.canvas_item_clear(item)
 if tex == null or meshes.is_empty():
  return
 var zoom: float = g.zoom
 var origin: Vector2 = g.pt(Vector2.ZERO)
 var view: Vector2 = g.screen()
 var target: RID = g.get_canvas_item()
 if baked:
  g.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
 else:
  target = _layer(g)
 var seen: Rect2 = Rect2(-origin / zoom, view / zoom)
 var at: Transform2D = Transform2D(Vector2(zoom, 0.0), Vector2(0.0, zoom), origin)
 for k: int in range(meshes.size()):
  if bounds[k].intersects(seen):
   RenderingServer.canvas_item_add_mesh(target, meshes[k].get_rid(), at, Color.WHITE, tex.get_rid())
