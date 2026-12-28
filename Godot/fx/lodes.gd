extends RefCounted
# 石铁煤矿脉: reset 时按对角线建索引, 两类地图共用 beds(衬地) 与 rocks(矿石)。

const N: int = 192
const PATH: String = "res://art/fx/lodes.png"
const CELL: float = 320.0
const COLS: int = 6
const SPAN: float = 2.0
const STEP: float = 0.295

var tex: Texture2D
var baked: bool = false
var src: Array[Rect2] = []
var rows: PackedInt32Array = PackedInt32Array()
var spots: PackedVector2Array = PackedVector2Array()
var seats: PackedVector2Array = PackedVector2Array()
var sizes: PackedFloat32Array = PackedFloat32Array()
var tiles: PackedInt32Array = PackedInt32Array()
var plots: PackedInt32Array = PackedInt32Array()
var cells: PackedInt32Array = PackedInt32Array()
var mates: PackedInt32Array = PackedInt32Array()
var tints: PackedColorArray = PackedColorArray()
var rng: RandomNumberGenerator = RandomNumberGenerator.new()

func setup() -> void:
 src.clear()
 for row: int in range(4):
  for col: int in range(COLS):
   src.append(Rect2(float(col) * CELL, float(row) * CELL, CELL, CELL))
 tex = null
 if not ResourceLoader.exists(PATH):
  push_warning("lodes.png 缺失, 请先运行 lodes.py 并导入")
  return
 var raw: Texture2D = load(PATH) as Texture2D
 if raw == null:
  return
 var im: Image = raw.get_image()
 if im == null:
  return
 if im.is_compressed():
  im.decompress()
 im.clear_mipmaps()
 im.convert(Image.FORMAT_RGBA8)
 im.fix_alpha_edges()
 im.generate_mipmaps()
 tex = ImageTexture.create_from_image(im)

func _iso(x: float, y: float) -> Vector2:
 return Vector2((x - y) * 0.5, (x + y) * STEP)

func reset(g) -> void:
 rows.clear()
 spots.clear()
 seats.clear()
 sizes.clear()
 tiles.clear()
 plots.clear()
 cells.clear()
 mates.clear()
 tints.clear()
 baked = int(g.w.map_mode) != 4
 if tex == null:
  return
 var ore: Variant = g.w.ore
 rng.seed = int(g.w.seed_id) * 4409 + 271
 var used: PackedInt32Array = PackedInt32Array()
 used.resize(N * N)
 used.fill(-1)
 for s: int in range(N * 2 - 1):
  rows.append(spots.size())
  var x0: int = maxi(0, s - N + 1)
  var x1: int = mini(N, s + 1)
  for x: int in range(x0, x1):
   var i: int = (s - x) * N + x
   var kind: int = int(ore[i])
   if kind > 0 and kind < 4:
    _heap(ore, used, x, s - x, kind)
  # 相邻同矿之间补碎块, 深度介于本对角线与下一条之间
  for x: int in range(x0, x1):
   var y: int = s - x
   var i: int = y * N + x
   var kind: int = int(ore[i])
   if kind < 1 or kind > 3:
    continue
   if x + 1 < N and int(ore[i + 1]) == kind:
    _bridge(i, i + 1, kind, float(x) + 1.0, float(y) + 0.5)
   if y + 1 < N and int(ore[i + N]) == kind:
    _bridge(i, i + N, kind, float(x) + 0.5, float(y) + 1.0)
 rows.append(spots.size())

func _heap(ore: Variant, used: PackedInt32Array, x: int, y: int, kind: int) -> void:
 var i: int = y * N + x
 var mass: int = 0
 var pull: Vector2 = Vector2.ZERO
 for dy: int in range(-1, 2):
  for dx: int in range(-1, 2):
   var ax: int = x + dx
   var ay: int = y + dy
   if (dx == 0 and dy == 0) or ax < 0 or ay < 0 or ax >= N or ay >= N:
    continue
   if int(ore[ay * N + ax]) == kind:
    mass += 1
    pull += Vector2(dx, dy)
 var pick: int = rng.randi_range(0, 3)
 var west: int = used[i - 1] if x > 0 else -1
 var north: int = used[i - N] if y > 0 else -1
 var back: int = used[i - N - 1] if x > 0 and y > 0 else -1
 for t: int in range(3):
  if pick == west or pick == north or pick == back:
   pick = (pick + 1) & 3
 if mass < 4 and rng.randf() < 0.22:
  pick = rng.randi_range(4, 5)
 used[i] = pick
 var at: Vector2 = Vector2(float(x) + 0.5, float(y) + 0.5) + pull.limit_length(1.0) * 0.07
 at += Vector2(rng.randf_range(-0.1, 0.1), rng.randf_range(-0.1, 0.1))
 var size: float = (0.87 + float(mass) * 0.022) * rng.randf_range(0.93, 1.07)
 var bed: int = 18 + (kind - 1) * 2 + rng.randi_range(0, 1)
 _push(at, Vector2(float(x) + 0.5, float(y) + 0.5), size, (kind - 1) * COLS + pick, bed, i, i)

func _bridge(a: int, b: int, kind: int, x: float, y: float) -> void:
 if rng.randf() > 0.72:
  return
 var at: Vector2 = Vector2(x + rng.randf_range(-0.14, 0.14), y + rng.randf_range(-0.14, 0.14))
 _push(at, at, rng.randf_range(0.48, 0.72), (kind - 1) * COLS + rng.randi_range(0, 5), -1, a, b)

func _push(at: Vector2, seat: Vector2, size: float, tile: int, bed: int, cell: int, mate: int) -> void:
 var v: float = rng.randf_range(0.87, 1.0)
 spots.append(_iso(at.x, at.y))
 seats.append(_iso(seat.x, seat.y))
 sizes.append(size)
 tiles.append(tile)
 plots.append(bed)
 cells.append(cell)
 mates.append(mate)
 tints.append(Color(v * 0.98, v, v))

func _run(o: Vector2, z: float, high: float, first: int, last: int) -> Vector2i:
 var top: int = mini(last, N * 2 - 1)
 var low: int = mini(first, top)
 var a: int = clampi(floori(-o.y / (z * STEP)) - 6, low, top)
 var b: int = clampi(ceili((high - o.y) / (z * STEP)) + 6, low, top)
 return Vector2i(rows[a], rows[b])

func _stamp(item: RID, view: Rect2, p: Vector2, s: float, tile: int, c: Color) -> void:
 var box: Rect2 = Rect2(p - Vector2(s, s) * 0.5, Vector2(s, s))
 if view.intersects(box):
  RenderingServer.canvas_item_add_texture_rect_region(item, box, tex.get_rid(), src[tile], c)

# 固定地图先用放大的冷色衬地盖住烘焙旧矿, 有建筑的格子也照常覆盖。
func beds(item: RID, g) -> void:
 if tex == null or rows.size() != N * 2:
  return
 var z: float = g.zoom
 var o: Vector2 = g.pt(Vector2.ZERO)
 var view: Rect2 = Rect2(Vector2.ZERO, g.screen())
 var run: Vector2i = _run(o, z, view.size.y, 0, N * 2)
 for sweep: int in range(0 if baked else 1, 2):
  for k: int in range(run.x, run.y):
   if plots[k] < 0:
    continue
   var p: Vector2 = o + seats[k] * z
   if sweep == 0:
    _stamp(item, view, p - Vector2(0.0, 0.14) * z, z * SPAN * 1.36, plots[k], Color(0.74, 0.82, 0.86))
   else:
    _stamp(item, view, p, z * SPAN * (sizes[k] + 0.06), plots[k], Color(1.0, 1.0, 1.0, 1.0 if baked else 0.86))

# first/last 为对角线 x+y 的范围, 供随机地图按深度带穿插。
func rocks(item: RID, g, first: int, last: int) -> void:
 if tex == null or rows.size() != N * 2:
  return
 var z: float = g.zoom
 var o: Vector2 = g.pt(Vector2.ZERO)
 var view: Rect2 = Rect2(Vector2.ZERO, g.screen())
 var occ: Variant = g.w.occ
 var run: Vector2i = _run(o, z, view.size.y, first, last)
 for k: int in range(run.x, run.y):
  if int(occ[cells[k]]) != 0 or int(occ[mates[k]]) != 0:
   continue
  _stamp(item, view, o + spots[k] * z, z * SPAN * sizes[k], tiles[k], tints[k])
