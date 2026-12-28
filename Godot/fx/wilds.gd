extends RefCounted
# 野外地表细节: setup() 一次, reset(g) 切图一次, ground(g) 在楼宇下方每帧绘制。

const N: int = 192
const CS: int = 8
const CN: int = 24
const PATH: String = "res://art/fx/wilds.png"
const Lodes = preload("res://fx/lodes.gd")
const FLAT: int = 0
const WATER: int = 1
const STAND: int = 2
const MID: Rect2 = Rect2(-0.5, -0.5, 1.0, 1.0)
const FOOT: Rect2 = Rect2(-0.5, -0.9, 1.0, 1.0)

var lodes: Lodes = Lodes.new()
var tex: Texture2D
var src: Array[Rect2] = []
var starts: PackedInt32Array = PackedInt32Array()
var pos: PackedVector2Array = PackedVector2Array()
var dims: PackedFloat32Array = PackedFloat32Array()
var phase: PackedFloat32Array = PackedFloat32Array()
var tiles: PackedInt32Array = PackedInt32Array()
var cells: PackedInt32Array = PackedInt32Array()
var tints: PackedColorArray = PackedColorArray()
var buckets: Array[Array] = [[], [], []]
var rng: RandomNumberGenerator = RandomNumberGenerator.new()
const M: int = N + 1
const SKIN: Array[String] = ["mud", "moss", "straw", "grit"]
var skin: Array[Texture2D] = []
var turf: Array[ArrayMesh] = []

func setup() -> void:
 lodes.setup()
 skin.clear()
 for key: String in SKIN:
  var file: String = "res://art/fx/earth_" + key + ".png"
  if not ResourceLoader.exists(file):
   push_warning("缺少 " + file + ", 请先运行 earth.py 并导入")
   skin.clear()
   break
  skin.append(_mips(load(file) as Texture2D))
 src.clear()
 for i: int in range(32):
  src.append(Rect2(float(i & 3) * 256.0, float(i >> 2) * 256.0, 256.0, 256.0))
 tex = null
 if not ResourceLoader.exists(PATH):
  push_warning("wilds.png 缺失, 请先运行 wilds.py 并导入")
  return
 tex = load(PATH) as Texture2D
 if tex == null:
  return
 var im: Image = tex.get_image()
 if im != null and not im.has_mipmaps():
  if im.is_compressed():
   im.decompress()
  im.generate_mipmaps()
  tex = ImageTexture.create_from_image(im)

func _put(layer: int, x: int, y: int, size: float, tile: int, tint: Color) -> void:
 var fx: float = float(x) + rng.randf_range(0.12, 0.88)
 var fy: float = float(y) + rng.randf_range(0.12, 0.88)
 var iso: Vector2 = Vector2((fx - fy) * 0.5, (fx + fy) * 0.295)
 var k: float = rng.randf_range(0.86, 1.08)
 var c: Color = Color(tint.r * k, tint.g * k, tint.b * k, tint.a)
 buckets[layer].append([iso, size * rng.randf_range(0.82, 1.18), tile, c, y * N + x, rng.randf() * TAU])

func _before(a: Array, b: Array) -> bool:
 var av: Vector2 = a[0]
 var bv: Vector2 = b[0]
 return av.y < bv.y

func _flush() -> void:
 buckets[STAND].sort_custom(_before)
 for layer: int in range(3):
  starts.append(pos.size())
  for item: Array in buckets[layer]:
   pos.append(item[0])
   dims.append(item[1])
   tiles.append(item[2])
   tints.append(item[3])
   cells.append(item[4])
   phase.append(item[5])
  buckets[layer].clear()

func _mips(t: Texture2D) -> Texture2D:
 var im: Image = t.get_image()
 if im == null or im.has_mipmaps():
  return t
 if im.is_compressed():
  im.decompress()
 im.generate_mipmaps()
 return ImageTexture.create_from_image(im)

# 角点距离场: 两遍倒角扫描, 单位为格。
func _spread(d: PackedFloat32Array) -> PackedFloat32Array:
 for y: int in range(M):
  for x: int in range(M):
   var i: int = y * M + x
   var v: float = d[i]
   if v <= 0.0:
    continue
   if x > 0:
    v = minf(v, d[i - 1] + 1.0)
   if y > 0:
    v = minf(v, d[i - M] + 1.0)
    if x > 0:
     v = minf(v, d[i - M - 1] + 1.414)
    if x < N:
     v = minf(v, d[i - M + 1] + 1.414)
   d[i] = v
 for y: int in range(N, -1, -1):
  for x: int in range(N, -1, -1):
   var i: int = y * M + x
   var v: float = d[i]
   if v <= 0.0:
    continue
   if x < N:
    v = minf(v, d[i + 1] + 1.0)
   if y < N:
    v = minf(v, d[i + M] + 1.0)
    if x < N:
     v = minf(v, d[i + M + 1] + 1.414)
    if x > 0:
     v = minf(v, d[i + M - 1] + 1.414)
   d[i] = v
 return d

func _sheet(v: PackedVector2Array, uv: PackedVector2Array, c: PackedColorArray, ids: PackedInt32Array) -> ArrayMesh:
 var data: Array = []
 data.resize(Mesh.ARRAY_MAX)
 data[Mesh.ARRAY_VERTEX] = v
 data[Mesh.ARRAY_TEX_UV] = uv
 data[Mesh.ARRAY_COLOR] = c
 data[Mesh.ARRAY_INDEX] = ids
 var out: ArrayMesh = ArrayMesh.new()
 out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, data)
 return out

# 泥、苔、枯草、砾石四层贴地网格, 切图时烘焙一次。
# 山体(含向上遮挡的格)、林地与矿床外沿渐隐, 水下只铺近岸。
func _lay(land: Variant, ore: Variant, grow: FastNoiseLite, soil: FastNoiseLite) -> void:
 if skin.size() != SKIN.size():
  return
 var shut: PackedFloat32Array = PackedFloat32Array()
 shut.resize(M * M)
 shut.fill(9.0)
 var wet: PackedFloat32Array = shut.duplicate()
 var dry: PackedFloat32Array = shut.duplicate()
 for y: int in range(N):
  for x: int in range(N):
   var i: int = y * N + x
   var at: int = y * M + x
   var kind: int = int(land[i])
   if kind == 4:
    wet[at] = 0.0
    wet[at + 1] = 0.0
    wet[at + M] = 0.0
    wet[at + M + 1] = 0.0
   else:
    dry[at] = 0.0
    dry[at + 1] = 0.0
    dry[at + M] = 0.0
    dry[at + M + 1] = 0.0
   var rise: int = 4 if kind == 3 else (2 if kind == 2 or int(ore[i]) > 0 else 0)
   for k: int in range(mini(rise, mini(x, y) + 1)):
    var j: int = at - k * (M + 1)
    shut[j] = 0.0
    shut[j + 1] = 0.0
    shut[j + M] = 0.0
    shut[j + M + 1] = 0.0
 shut = _spread(shut)
 wet = _spread(wet)
 dry = _spread(dry)
 var ids: PackedInt32Array = PackedInt32Array()
 for y: int in range(CS):
  for x: int in range(CS):
   var q: int = y * (CS + 1) + x
   ids.append_array(PackedInt32Array([q, q + 1, q + CS + 2, q, q + CS + 2, q + CS + 1]))
 for cy: int in range(CN):
  for cx: int in range(CN):
   var v: PackedVector2Array = PackedVector2Array()
   var uv: PackedVector2Array = PackedVector2Array()
   var tone: Array[PackedColorArray] = [PackedColorArray(), PackedColorArray(), PackedColorArray(), PackedColorArray()]
   var most: PackedFloat32Array = PackedFloat32Array([0.0, 0.0, 0.0, 0.0])
   for dy: int in range(CS + 1):
    for dx: int in range(CS + 1):
     var x: int = cx * CS + dx
     var y: int = cy * CS + dy
     var i: int = y * M + x
     v.append(Vector2(float(x - y) * 0.5, float(x + y) * 0.295))
     # 贴图 16 格循环, 四周各留 32 像素回绕边
     uv.append((Vector2((cx & 1) * CS + dx, (cy & 1) * CS + dy) * 64.0 + Vector2(32.0, 32.0)) / 1088.0)
     var s: float = wet[i] - dry[i]
     var rim: float = float(mini(mini(x, y), mini(N - x, N - y)))
     var hold: float = smoothstep(0.1, 1.8, shut[i]) * smoothstep(0.0, 2.5, rim) * smoothstep(-2.6, -1.1, s)
     if hold <= 0.0:
      for j: int in range(4):
       tone[j].append(Color(0.6, 0.6, 0.6, 0.0))
      continue
     var a: float = grow.get_noise_2d(x, y)
     var b: float = soil.get_noise_2d(x, y)
     var c: float = grow.get_noise_2d(float(x) * 2.3 + 71.0, float(y) * 2.3 - 37.0)
     var beach: float = 1.0 - smoothstep(0.3, 2.6 + c * 3.0, s)
     var bare: float = smoothstep(-0.06, 0.24, b + c * 0.35)
     var w: PackedFloat32Array = PackedFloat32Array([
      maxf(beach, bare * 0.82),
      smoothstep(-0.16, 0.20, a - b * 0.8 + c * 0.2) * (1.0 - beach * 0.9) * (1.0 - bare * 0.45) * 0.82,
      smoothstep(0.0, 0.30, c * 0.8 + b * 0.5 - a * 0.2) * (1.0 - beach * 0.7) * 0.85,
      maxf(smoothstep(0.10, 0.36, b * 0.6 - c), beach * smoothstep(-0.16, 0.20, a + c)) * 0.88])
     # 大块明暗; 近水与低洼处偏冷偏暗
     var k: float = clampf(0.86 + b * 0.36 + a * 0.26, 0.58, 1.0)
     var damp: float = maxf(1.0 - smoothstep(-0.3, 2.2, s), smoothstep(0.08, 0.34, -a - c * 0.3) * 0.45)
     var tint: Color = Color(k, k, k).lerp(Color(k * 0.54, k * 0.60, k * 0.62), damp)
     for j: int in range(4):
      var d: float = w[j] * hold
      most[j] = maxf(most[j], d)
      tone[j].append(Color(tint, d))
   for j: int in range(4):
    turf.append(_sheet(v, uv, tone[j], ids) if most[j] > 0.02 else null)

# 贴地灰烬: 世界锚定的循环格, 与芦苇和碎浪同向。
func _ash(g, o: Vector2, z: float, screen: Vector2, now: float) -> void:
 var pts: PackedVector2Array = PackedVector2Array()
 var tone: PackedColorArray = PackedColorArray()
 var span: Vector2 = Vector2(31.0, 19.0) * z
 for k: int in range(14):
  var a: float = fposmod(float(k) * 0.61803, 1.0)
  var b: float = fposmod(float(k) * 0.75488, 1.0)
  var run: float = now * (0.9 + a * 0.8)
  var beat: float = now * 1.3 + float(k)
  var q: Vector2 = o + Vector2(a * 31.0 + run, b * 19.0 - run * 0.3 + sin(beat) * 0.22) * z
  var tail: Vector2 = Vector2(0.10 + a * 0.10, cos(beat) * 0.04 - 0.03) * z
  var px: float = fposmod(q.x, span.x)
  while px < screen.x:
   var py: float = fposmod(q.y, span.y)
   while py < screen.y:
    pts.append(Vector2(px, py))
    pts.append(Vector2(px, py) + tail)
    tone.append(Color(0.58, 0.61, 0.62, 0.07 + b * 0.10))
    py += span.y
   px += span.x
 if not pts.is_empty():
  g.draw_multiline_colors(pts, tone, maxf(1.0, z * 0.026))

func reset(g) -> void:
 lodes.reset(g)
 turf.clear()
 starts.clear()
 pos.clear()
 dims.clear()
 phase.clear()
 tiles.clear()
 cells.clear()
 tints.clear()
 var sid: int = int(g.w.seed_id)
 rng.seed = sid * 7919 + 1847
 var grow: FastNoiseLite = FastNoiseLite.new()
 grow.seed = sid + 31
 grow.frequency = 0.075
 var soil: FastNoiseLite = FastNoiseLite.new()
 soil.seed = sid + 97
 soil.frequency = 0.045
 var land: Variant = g.w.land
 var ore: Variant = g.w.ore
 for cy: int in range(CN):
  for cx: int in range(CN):
   for y: int in range(cy * CS, cy * CS + CS):
    for x: int in range(cx * CS, cx * CS + CS):
     var i: int = y * N + x
     _cell(land, int(land[i]), int(ore[i]), x, y, grow.get_noise_2d(x, y), soil.get_noise_2d(x, y))
   _flush()
 _lay(land, ore, grow, soil)
 starts.append(pos.size())

func _cell(land: Variant, kind: int, mineral: int, x: int, y: int, n: float, m: float) -> void:
 if mineral > 0:
  if rng.randf() < 0.30:
   var t: int = 15 + mineral
   if mineral == 1 and rng.randf() < 0.5:
    t = 19
   _put(STAND, x, y, 1.15, t, Color(0.72, 0.76, 0.78, 0.94))
   # 矿石改由 lodes 绘制, 仍走一遍 _put 以保持植被随机流
   if lodes.tex != null:
    buckets[STAND].pop_back()
  return
 var wet: int = 0
 var wood: int = 0
 var cliff: int = 0
 var open: int = 0
 for dy: int in range(-1, 2):
  for dx: int in range(-1, 2):
   var ax: int = x + dx
   var ay: int = y + dy
   if ax < 0 or ay < 0 or ax >= N or ay >= N:
    continue
   var q: int = int(land[ay * N + ax])
   if q == 4:
    wet += 1
   elif q == 3:
    cliff += 1
   elif q == 2:
    wood += 1
   else:
    open += 1
 var v: int = rng.randi_range(0, 3)
 var h: int = v & 1
 if kind == 4:
  if wet < 9 and n > 0.04 and rng.randf() < 0.24:
   _put(STAND, x, y, 1.25, 4 + v, Color(0.70, 0.74, 0.68, 0.90))
  return
 if kind == 3:
  return
 if kind == 2:
  if open > 0 and rng.randf() < 0.22:
   _put(FLAT, x, y, 1.6, 12 + h, Color(0.62, 0.66, 0.64, 0.68))
  return
 if wet > 0:
  if n > -0.02 and rng.randf() < 0.32:
   _put(STAND, x, y, 1.35, 4 + v, Color(0.74, 0.77, 0.70, 0.92))
  elif rng.randf() < 0.05:
   _put(STAND, x, y, 0.55, 8 + v, Color(0.78, 0.79, 0.76, 0.85))
  return
 if cliff > 0:
  if rng.randf() < 0.12:
   _put(STAND, x, y, 0.72, 8 + v, Color(0.80, 0.82, 0.82, 0.90))
  elif rng.randf() < 0.14:
   _put(STAND, x, y, 0.70, v, Color(0.86, 0.87, 0.78, 0.80))
  return
 if wood > 0:
  if rng.randf() < 0.48:
   _put(FLAT, x, y, 1.8, 12 + v, Color(0.66, 0.67, 0.64, 0.76))
  if rng.randf() < 0.36:
   _put(STAND, x, y, 0.95, v, Color(0.62, 0.68, 0.64, 0.90))
  elif rng.randf() < 0.07:
   _put(STAND, x, y, 1.3, 30 + h, Color(0.60, 0.65, 0.68, 0.88))
  return
 # 空地只留成片矮草与极少枯灌木, 其余层次交给贴地网格
 if n > 0.16 and m < 0.12 and rng.randf() < 0.13:
  _put(STAND, x, y, 0.62, v, Color(0.92, 0.90, 0.78, 0.74))
 elif rng.randf() < 0.002:
  _put(STAND, x, y, 1.15, 30 + h, Color(0.80, 0.82, 0.80, 0.80))

func _visible(o: Vector2, z: float, screen: Vector2) -> PackedInt32Array:
 var out: PackedInt32Array = PackedInt32Array()
 var lo: Vector2 = Vector2(INF, INF)
 var hi: Vector2 = Vector2(-INF, -INF)
 for k: int in range(4):
  var p: Vector2 = (Vector2(screen.x * float(k & 1), screen.y * float(k >> 1)) - o) / z
  var s: float = p.y / 0.59
  var c: Vector2 = Vector2(s + p.x, s - p.x)
  lo = lo.min(c)
  hi = hi.max(c)
 var x0: int = clampi(floori((lo.x - 3.0) / CS), 0, CN)
 var y0: int = clampi(floori((lo.y - 3.0) / CS), 0, CN)
 var x1: int = clampi(floori((hi.x + 3.0) / CS) + 1, 0, CN)
 var y1: int = clampi(floori((hi.y + 3.0) / CS) + 1, 0, CN)
 var half: Vector2 = Vector2(CS * 0.5 + 2.5, CS * 0.295 + 2.0) * z
 var view: Rect2 = Rect2(-half, screen + half * 2.0)
 for cy: int in range(y0, y1):
  for cx: int in range(x0, x1):
   var mid: Vector2 = Vector2(float(cx - cy) * 0.5, float(cx + cy + 1) * 0.295) * CS
   if view.has_point(o + mid * z):
    out.append(cy * CN + cx)
 return out

func ground(g) -> void:
 if tex == null or starts.size() != CN * CN * 3 + 1:
  return
 var o: Vector2 = g.pt(Vector2.ZERO)
 var z: float = g.zoom
 var screen: Vector2 = g.screen()
 var now: float = g.now
 var occ: Variant = g.w.occ
 var seen: PackedInt32Array = _visible(o, z, screen)
 g.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
 var kinds: int = SKIN.size()
 if turf.size() == CN * CN * kinds:
  var at: Transform2D = Transform2D(Vector2(z, 0.0), Vector2(0.0, z), o)
  for k: int in range(kinds):
   for c: int in seen:
    var sheet: ArrayMesh = turf[c * kinds + k]
    if sheet != null:
     g.draw_mesh(sheet, skin[k], at)
 _layer(g, FLAT, seen, o, z, screen, now, occ)
 # 随机地图的矿脉由 frontier 按深度带调用 lodes
 g.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
 if lodes.baked:
  lodes.beds(g.get_canvas_item(), g)
 _pads(g, o, z, screen)
 g.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
 if lodes.baked:
  lodes.rocks(g.get_canvas_item(), g, 0, N * 2)
 _layer(g, STAND, seen, o, z, screen, now, occ)
 g.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
 _ash(g, o, z, screen, now)

func _layer(g, layer: int, seen: PackedInt32Array, o: Vector2, z: float, screen: Vector2, now: float, occ: Variant) -> void:
 for chunk: int in seen:
  var at: int = chunk * 3 + layer
  for k: int in range(starts[at], starts[at + 1]):
   var s: float = dims[k] * z
   var iso: Vector2 = pos[k]
   var p: Vector2 = o + iso * z
   if p.x < -s or p.y < -s or p.x > screen.x + s or p.y > screen.y + s:
    continue
   if int(occ[cells[k]]) != 0:
    continue
   var t: int = tiles[k]
   var c: Color = tints[k]
   var ph: float = phase[k]
   var box: Rect2 = MID
   var ax: Vector2 = Vector2(s, 0.0)
   var ay: Vector2 = Vector2(0.0, s)
   if layer == WATER:
    if t >= 26:
     var f: float = fposmod(now * 0.13 + ph / TAU, 1.0)
     c.a *= sin(f * PI)
     ax *= 0.68 + f * 0.5
     ay *= 0.68 + f * 0.5
    else:
     var glow: float = 0.5 + 0.5 * sin(now * 0.75 + ph)
     c.a *= 0.18 + 0.82 * glow * glow
     p.x += sin(now * 0.23 + ph) * z * 0.22
   elif layer == STAND:
    box = FOOT
    if t < 8 or t >= 30:
     var gust: float = sin(now * 1.05 - iso.x * 0.42 + iso.y * 0.27)
     var bend: float = 0.045 + gust * 0.055 + sin(now * 2.6 + ph) * 0.018
     if t >= 30:
      bend *= 0.3
     ay.x = -bend * s
   elif t >= 20:
    ax = Vector2(0.5, 0.295) * s
    ay = Vector2(-0.5, 0.295) * s
   g.draw_set_transform_matrix(Transform2D(ax, ay, p))
   g.draw_texture_rect_region(tex, box, src[t], c)

func _pads(g, o: Vector2, z: float, screen: Vector2) -> void:
 var lots: Dictionary = g.w.lots
 for id: Variant in lots:
  var b: Dictionary = lots[id]
  var r: Rect2i = b["rect"]
  var w: float = float(r.size.x)
  var h: float = float(r.size.y)
  var mx: float = float(r.position.x) + w * 0.5
  var my: float = float(r.position.y) + h * 0.5
  var p: Vector2 = o + Vector2((mx - my) * 0.5, (mx + my) * 0.295) * z
  var reach: float = (w + h + 2.0) * z * 0.7
  if p.x < -reach or p.y < -reach or p.x > screen.x + reach or p.y > screen.y + reach:
   continue
  var slim: bool = mini(r.size.x, r.size.y) <= 1
  var pad: float = 0.45 if slim else 0.9
  var ax: Vector2 = Vector2(0.5, 0.295) * (w * 1.25 + pad) * z
  var ay: Vector2 = Vector2(-0.5, 0.295) * (h * 1.25 + pad) * z
  var t: int = 28 + (int(b["id"]) & 1)
  g.draw_set_transform_matrix(Transform2D(ax, ay, p))
  g.draw_texture_rect_region(tex, MID, src[t], Color(0.86, 0.86, 0.84, 0.36 if slim else 0.66))
  if not slim:
   # 右下接触阴影, 与现有建筑投影方向一致
   g.draw_set_transform_matrix(Transform2D(ax * 0.88, ay * 0.88, p + Vector2(0.16, 0.07) * z))
   g.draw_texture_rect_region(tex, MID, src[t], Color(0.10, 0.13, 0.15, 0.48))
