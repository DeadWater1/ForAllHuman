extends RefCounted
# 林区树冠: setup() 一次, reset(g) 切图一次, ground(g) 在 wilds 后、楼宇前绘制。

const N: int = 192
const CS: int = 8
const CN: int = 24
const TILE: float = 384.0
const MIST: int = 14
const PATH: String = "res://art/fx/canopy.png"
const FOOT: Rect2 = Rect2(-0.5, -0.94, 1.0, 1.0)
const SHADE: Color = Color(0.025, 0.04, 0.055, 0.34)
const SHEET: int = 1536
const HALF: int = 192
const RIME: Color = Color(0.60, 0.68, 0.73)
const RIME_DIM: Color = Color(0.34, 0.43, 0.51)
const RIM: Color = Color(0.20, 0.29, 0.36)

var tex: Texture2D
var src: Array[Rect2] = []
var starts: PackedInt32Array = PackedInt32Array()
var pos: PackedVector2Array = PackedVector2Array()
var dims: PackedFloat32Array = PackedFloat32Array()
var phase: PackedFloat32Array = PackedFloat32Array()
var tiles: PackedInt32Array = PackedInt32Array()
var cells: PackedInt32Array = PackedInt32Array()
var tints: PackedColorArray = PackedColorArray()
var bucket: Array[Array] = []
var taken: PackedByteArray = PackedByteArray()
var rng: RandomNumberGenerator = RandomNumberGenerator.new()
# snow 由 scene_effects 写入; mask 为真实林格, 供调色层定位
var snow: float = 0.0
var frost: bool = false
var mask: ImageTexture

func setup() -> void:
 src.clear()
 for i: int in range(16):
  src.append(Rect2(float(i & 3) * TILE, float(i >> 2) * TILE, TILE, TILE))
 for i: int in range(16):
  src.append(Rect2(float((i & 7) * HALF), float(SHEET + (i >> 3) * HALF), float(HALF), float(HALF)))
 frost = false
 tex = null
 if not ResourceLoader.exists(PATH):
  push_warning("canopy.png 缺失, 请先运行 canopy.py 并导入")
  return
 tex = load(PATH) as Texture2D
 if tex == null:
  return
 var im: Image = tex.get_image()
 if im == null or im.is_empty():
  return
 if im.is_compressed() and im.decompress() != OK:
  return
 im.clear_mipmaps()
 im.convert(Image.FORMAT_RGBA8)
 if im.get_size() == Vector2i(SHEET, SHEET):
  im = _frost(im)
 im.generate_mipmaps()
 tex = ImageTexture.create_from_image(im)

# 仅启动时烘焙一次: 半尺寸雪枝接在原图集下方, 同一纹理不打断合批
func _frost(im: Image) -> Image:
 var small: Image = im.duplicate() as Image
 small.shrink_x2()
 var base: PackedByteArray = small.get_data()
 var data: PackedByteArray = base.duplicate()
 var stride: int = HALF * 16
 for t: int in range(MIST):
  var org: int = (t >> 2) * HALF * stride + (t & 3) * HALF * 4
  var tip: int = -1
  var low: int = 0
  var axis: float = HALF * 0.5
  for y: int in range(4, HALF):
   var sum: int = 0
   var hits: int = 0
   for x: int in range(HALF):
    if base[org + y * stride + x * 4 + 3] > 120:
     sum += x
     hits += 1
   if hits > 0:
    low = y
    if tip < 0:
     tip = y
     axis = float(sum) / float(hits)
  if tip < 0:
   continue
  var span: float = maxf(1.0, float(low - tip))
  for y: int in range(tip, low + 1):
   var h: float = float(y - tip) / span
   for x: int in range(2, HALF - 2):
    var i: int = org + y * stride + x * 4
    var a: int = base[i + 3]
    if a < 12:
     continue
    var side: float = (float(x) - axis) / span
    # 左上迎光挂雪, 右上只留冷色轮廓
    var left: float = maxf(0.0, float(a - base[i + 3 - stride * 3 - 8]) / 255.0)
    var right: float = maxf(0.0, float(a - base[i + 3 - stride * 3 + 8]) / 255.0)
    var lum: float = (float(base[i]) * 0.299 + float(base[i + 1]) * 0.587 + float(base[i + 2]) * 0.114) / 255.0
    var shelf: float = 0.45
    var under: float = 0.0
    if t < 11:
     # 下垂枝层: 上沿承雪, 下沿留暗
     var g: float = h - absf(side) * 0.5
     var f: float = fposmod(g * (7.4 - 1.4 * g) + 0.2 * sin(float(x) * 0.25 + float(t) * 2.1) + 0.1 * sin(float(x) * 0.63 - float(t) * 1.7), 1.0)
     shelf = smoothstep(0.0, 0.12, f) * (1.0 - smoothstep(0.24, 0.64, f))
     under = smoothstep(0.50, 0.85, f) * (1.0 - smoothstep(0.93, 1.0, f))
    var sun: float = lerpf(1.0, 0.5, smoothstep(-0.05, 0.07, side))
    var gate: float = smoothstep(0.05, 0.26, lum)
    var cover: float = maxf(shelf * (0.34 + 0.66 * gate) * 0.74 * sun, left * (0.26 + 0.42 * shelf))
    cover *= 1.0 - 0.6 * h * h
    var body: float = (lerpf(1.10, 0.74, h) - 0.30 * under) / 255.0
    var c: Color = Color(float(base[i]) * body, float(base[i + 1]) * body, float(base[i + 2]) * body)
    c = c.lerp(RIM, right * 0.42 * (1.0 - 0.5 * h))
    c = c.lerp(RIME_DIM.lerp(RIME, sun * (0.4 + 0.6 * gate)), cover)
    data[i] = c.r8
    data[i + 1] = c.g8
    data[i + 2] = c.b8
 small = Image.create_from_data(HALF * 4, HALF * 4, false, Image.FORMAT_RGBA8, data)
 small.fix_alpha_edges()
 var sheet: Image = Image.create_empty(SHEET, SHEET + HALF * 2, false, Image.FORMAT_RGBA8)
 sheet.blit_rect(im, Rect2i(0, 0, SHEET, SHEET), Vector2i.ZERO)
 for r: int in range(4):
  sheet.blit_rect(small, Rect2i(0, r * HALF, HALF * 4, HALF), Vector2i((r & 1) * HALF * 4, SHEET + (r >> 1) * HALF))
 frost = true
 return sheet

func reset(g) -> void:
 starts.clear()
 pos.clear()
 dims.clear()
 phase.clear()
 tiles.clear()
 cells.clear()
 tints.clear()
 bucket.clear()
 taken.resize(N * N)
 taken.fill(0)
 var wood: PackedByteArray = PackedByteArray()
 wood.resize(N * N)
 wood.fill(0)
 var sid: int = int(g.w.seed_id)
 rng.seed = sid * 6151 + 409
 var grove: FastNoiseLite = FastNoiseLite.new()
 grove.seed = sid + 211
 grove.frequency = 0.115
 var land: Variant = g.w.land
 for cy: int in range(CN):
  for cx: int in range(CN):
   for y: int in range(cy * CS, cy * CS + CS):
    for x: int in range(cx * CS, cx * CS + CS):
     if int(land[y * N + x]) == 2:
      wood[y * N + x] = 255
      _cell(land, x, y, grove.get_noise_2d(x, y))
   _flush()
 starts.append(pos.size())
 mask = ImageTexture.create_from_image(Image.create_from_data(N, N, false, Image.FORMAT_L8, wood))

func _wood(land: Variant, x: int, y: int) -> bool:
 if x < 0 or y < 0 or x >= N or y >= N:
  return true
 return int(land[y * N + x]) == 2

func _depth(land: Variant, x: int, y: int) -> int:
 for r: int in range(1, 4):
  for k: int in range(-r, r + 1):
   if not (_wood(land, x + k, y - r) and _wood(land, x + k, y + r) and _wood(land, x - r, y + k) and _wood(land, x + r, y + k)):
    return r - 1
 return 3

func _cell(land: Variant, x: int, y: int, n: float) -> void:
 var depth: int = _depth(land, x, y)
 if depth == 0:
  return
 # 树梢向屏幕上方延伸, 用身后的连续林格限制树高, 不压林外通路
 var run: int = 1
 while run < 5 and _wood(land, x - run, y - run):
  run += 1
 var limit: float = float(run) * 0.59 + 0.05
 if depth == 3 and run >= 5 and rng.randf() < 0.035:
  _put(x, y, 2.7, MIST + rng.randi_range(0, 1), Color(0.76, 0.84, 0.88, 0.62))
 var chance: float = 0.36
 if n > -0.02:
  chance = 0.74 if depth == 1 else (0.6 if depth == 2 else 0.48)
 for q: Vector2i in [Vector2i(-1, 0), Vector2i(0, -1), Vector2i(-1, -1), Vector2i(1, -1)]:
  var ax: int = x + q.x
  var ay: int = y + q.y
  if ax >= 0 and ay >= 0 and ax < N and taken[ay * N + ax] != 0:
   chance *= 0.8
 if rng.randf() > chance:
  return
 taken[y * N + x] = 1
 var roll: float = rng.randf()
 var tile: int = rng.randi_range(0, 7)
 if roll > 0.91:
  tile = rng.randi_range(11, 13)
 elif roll > 0.76:
  tile = rng.randi_range(8, 10)
 var size: float = minf(rng.randf_range(1.35, 2.35), limit)
 # 矮树偏蓝而淡, 高树保留清晰的明暗结构
 var near: float = clampf((size - 1.1) / 1.2, 0.0, 1.0)
 var tint: Color = Color(0.76, 0.86, 0.89, 0.88).lerp(Color(0.98, 1.03, 1.06, 0.97), near)
 var k: float = rng.randf_range(0.88, 1.08)
 _put(x, y, size, tile, Color(tint.r * k, tint.g * k, tint.b * k, tint.a))

func _put(x: int, y: int, size: float, tile: int, tint: Color) -> void:
 var fx: float = float(x) + rng.randf_range(0.18, 0.82)
 var fy: float = float(y) + rng.randf_range(0.18, 0.82)
 var iso: Vector2 = Vector2((fx - fy) * 0.5, (fx + fy) * 0.295)
 bucket.append([iso, size, tile, tint, y * N + x, rng.randf() * TAU])

func _before(a: Array, b: Array) -> bool:
 var av: Vector2 = a[0]
 var bv: Vector2 = b[0]
 return av.y < bv.y

func _flush() -> void:
 bucket.sort_custom(_before)
 starts.append(pos.size())
 for item: Array in bucket:
  pos.append(item[0])
  dims.append(item[1])
  tiles.append(item[2])
  tints.append(item[3])
  cells.append(item[4])
  phase.append(item[5])
 bucket.clear()

func _visible(o: Vector2, z: float, screen: Vector2) -> PackedInt32Array:
 # 仅收集视野内的可绘制条目, 供投影与树冠两遍共用
 var out: PackedInt32Array = PackedInt32Array()
 var lo: Vector2 = Vector2(INF, INF)
 var hi: Vector2 = Vector2(-INF, -INF)
 for k: int in range(4):
  var p: Vector2 = (Vector2(screen.x * float(k & 1), screen.y * float(k >> 1)) - o) / z
  var s: float = p.y / 0.59
  var c: Vector2 = Vector2(s + p.x, s - p.x)
  lo = lo.min(c)
  hi = hi.max(c)
 var x0: int = clampi(floori((lo.x - 6.0) / CS), 0, CN)
 var y0: int = clampi(floori((lo.y - 6.0) / CS), 0, CN)
 var x1: int = clampi(floori((hi.x + 6.0) / CS) + 1, 0, CN)
 var y1: int = clampi(floori((hi.y + 6.0) / CS) + 1, 0, CN)
 var half: Vector2 = Vector2(CS * 0.5 + 3.0, CS * 0.295 + 3.0) * z
 var view: Rect2 = Rect2(-half, screen + half * 2.0)
 for cy: int in range(y0, y1):
  for cx: int in range(x0, x1):
   var at: int = cy * CN + cx
   if starts[at] == starts[at + 1]:
    continue
   var mid: Vector2 = Vector2(float(cx - cy) * 0.5, float(cx + cy + 1) * 0.295) * CS
   if not view.has_point(o + mid * z):
    continue
   for i: int in range(starts[at], starts[at + 1]):
    var e: float = dims[i] * z
    var q: Vector2 = o + pos[i] * z
    if q.x > -e and q.y > -e and q.x < screen.x + e and q.y < screen.y + e:
     out.append(i)
 return out

func ground(g) -> void:
 if tex == null or starts.size() != CN * CN + 1 or pos.is_empty():
  return
 var o: Vector2 = g.pt(Vector2.ZERO)
 var z: float = g.zoom
 var screen: Vector2 = g.screen()
 var now: float = g.now
 var occ: Variant = g.w.occ
 var seen: PackedInt32Array = _visible(o, z, screen)
 # 雪天加深林隙; 雪枝盖满后原枝淡出, 满雪时每树仍只画一次
 var shade: Color = SHADE
 shade.a += 0.14 * snow
 var bare: float = minf(1.0, (1.0 - snow) * 4.0) if frost else 1.0
 # 枝影沿地面投向右下
 for i: int in seen:
  if tiles[i] >= MIST or int(occ[cells[i]]) != 0:
   continue
  var s: float = dims[i] * z
  g.draw_set_transform_matrix(Transform2D(Vector2(s * 0.72, 0.0), Vector2(-0.44, -0.19) * s, o + pos[i] * z))
  g.draw_texture_rect_region(tex, FOOT, src[tiles[i]], shade)
 for i: int in seen:
  if int(occ[cells[i]]) != 0:
   continue
  var s: float = dims[i] * z
  var bend: float = 0.0
  if tiles[i] < MIST:
   bend = sin(now * 0.72 + phase[i]) * 0.008
  g.draw_set_transform_matrix(Transform2D(Vector2(s, 0.0), Vector2(-bend * s, s), o + pos[i] * z))
  var t: int = tiles[i]
  var tint: Color = tints[i]
  var solid: float = tint.a
  var keep: float = bare if t < MIST else 1.0 - 0.4 * snow
  if keep > 0.0:
   tint.a = solid * keep
   g.draw_texture_rect_region(tex, FOOT, src[t], tint)
  if frost and snow > 0.0 and t < MIST:
   tint.a = solid * snow
   g.draw_texture_rect_region(tex, FOOT, src[t + 16], tint)
 g.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
