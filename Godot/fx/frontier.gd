extends RefCounted
# 随机地图静态层: 地表与山影由着色器生成, 森林和矿石按深度带预建网格

const N: int = 192
const BAND: int = 4
const SPAN: int = 48
const SEGS: int = 8
const BANDS: int = 96
const DIR: String = "res://art/fx/"
const Lodes = preload("res://fx/lodes.gd")

var lodes: Lodes
var terrain: RID
var props: RID
var material: ShaderMaterial
var frost: ShaderMaterial
var snow: float = 0.0
var atlas: ImageTexture
var meta: Dictionary = {}
var map_tex: ImageTexture
var tint_tex: ImageTexture
var meshes: Array = []
var ready: bool = false
var rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _v: PackedVector2Array = PackedVector2Array()
var _u: PackedVector2Array = PackedVector2Array()
var _c: PackedColorArray = PackedColorArray()

func _notification(what: int) -> void:
 if what == NOTIFICATION_PREDELETE:
  if terrain.is_valid():
   RenderingServer.free_rid(terrain)
  if props.is_valid():
   RenderingServer.free_rid(props)

func hide() -> void:
 if terrain.is_valid():
  RenderingServer.canvas_item_set_visible(terrain, false)
  RenderingServer.canvas_item_set_visible(props, false)

func _texture(name: String, sprite: bool) -> ImageTexture:
 var path: String = DIR + name
 var im: Image = null
 if ResourceLoader.exists(path):
  var tex: Texture2D = load(path) as Texture2D
  if tex != null:
   im = tex.get_image()
 if im == null:
  im = Image.load_from_file(ProjectSettings.globalize_path(path))
 if im == null:
  push_error("frontier: 缺少 " + path + ", 请先运行 frontier_art.py")
  return null
 if im.is_compressed():
  im.decompress()
 im.clear_mipmaps()
 im.convert(Image.FORMAT_RGBA8)
 if sprite:
  im.fix_alpha_edges()
 im.generate_mipmaps()
 return ImageTexture.create_from_image(im)

func _setup(g: Node2D) -> bool:
 if material != null:
  return true
 var rock: ImageTexture = _texture("frontier_rock.png", false)
 var soil: ImageTexture = _texture("frontier_soil.png", false)
 atlas = _texture("frontier_atlas.png", true)
 var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(DIR + "frontier_atlas.json"))
 if rock == null or soil == null or atlas == null or not parsed is Dictionary:
  return false
 meta = parsed
 material = ShaderMaterial.new()
 material.shader = load("res://fx/frontier.gdshader")
 material.set_shader_parameter("rock_tex", rock)
 material.set_shader_parameter("soil_tex", soil)
 terrain = _item(g, -4096)
 props = _item(g, -4095)
 RenderingServer.canvas_item_set_material(terrain, material.get_rid())
 frost = ShaderMaterial.new()
 frost.shader = load("res://fx/frontier_snow.gdshader")
 RenderingServer.canvas_item_set_material(props, frost.get_rid())
 return true

func _item(g: Node2D, order: int) -> RID:
 var r: RID = RenderingServer.canvas_item_create()
 RenderingServer.canvas_item_set_parent(r, g.get_canvas_item())
 RenderingServer.canvas_item_set_draw_behind_parent(r, true)
 RenderingServer.canvas_item_set_draw_index(r, order)
 RenderingServer.canvas_item_set_default_texture_filter(r, RenderingServer.CANVAS_ITEM_TEXTURE_FILTER_LINEAR_WITH_MIPMAPS)
 return r

# 两遍倒角距离, 区内为正, 区外为负
func _field(land: PackedByteArray, kind: int) -> PackedFloat32Array:
 var d: PackedFloat32Array = PackedFloat32Array()
 d.resize(N * N)
 d.fill(8.0)
 for y: int in range(1, N - 1):
  for i: int in range(y * N + 1, y * N + N - 1):
   var a: bool = land[i] == kind
   if (land[i - 1] == kind) != a or (land[i + 1] == kind) != a or (land[i - N] == kind) != a or (land[i + N] == kind) != a:
    d[i] = 0.5
   else:
    d[i] = minf(8.0, minf(minf(d[i - 1], d[i - N]) + 1.0, minf(d[i - N - 1], d[i - N + 1]) + 1.414))
 for y: int in range(N - 2, 0, -1):
  for i: int in range(y * N + N - 2, y * N, -1):
   d[i] = minf(d[i], minf(minf(d[i + 1], d[i + N]) + 1.0, minf(d[i + N + 1], d[i + N - 1]) + 1.414))
 for k: int in N:
  d[k * N] = d[k * N + 1]
  d[k * N + N - 1] = d[k * N + N - 2]
 for k: int in N:
  d[k] = d[k + N]
  d[(N - 1) * N + k] = d[(N - 2) * N + k]
 for i: int in N * N:
  if land[i] != kind:
   d[i] = -d[i]
 return d

func reset(g: Node2D) -> void:
 ready = false
 hide()
 if not _setup(g):
  return
 lodes = g.fx.wilds.lodes
 var w: Variant = g.w
 var land: PackedByteArray = w.land
 var ore: Variant = w.ore
 var shallow: Variant = w.shallow
 var seed_id: int = w.seed_id
 var biome: int = w.biome
 var ridge: PackedFloat32Array = _field(land, 3)
 var wood: PackedFloat32Array = _field(land, 2)
 var lake: PackedFloat32Array = _field(land, 4)
 var data: PackedFloat32Array = PackedFloat32Array()
 data.resize(N * N * 4)
 var tint: PackedByteArray = PackedByteArray()
 tint.resize(N * N * 4)
 for i: int in N * N:
  var k: int = i * 4
  data[k] = ridge[i]
  data[k + 1] = wood[i]
  data[k + 2] = lake[i]
  data[k + 3] = 1.0 if int(shallow[i]) != 0 else 0.0
  var kind: int = ore[i]
  if kind > 0 and kind < 4:
   tint[k + kind - 1] = 255
  if land[i] == 1:
   tint[k + 3] = 255
 var im: Image = Image.create_from_data(N, N, false, Image.FORMAT_RGBAF, data.to_byte_array())
 im.convert(Image.FORMAT_RGBAH)
 map_tex = ImageTexture.create_from_image(im)
 tint_tex = ImageTexture.create_from_image(Image.create_from_data(N, N, false, Image.FORMAT_RGBA8, tint))
 rng.seed = seed_id * 7919 + 104729
 material.set_shader_parameter("map_tex", map_tex)
 material.set_shader_parameter("tint_tex", tint_tex)
 material.set_shader_parameter("seed", Vector2(rng.randf(), rng.randf()))
 var climates: Array[Vector3] = [Vector3(1, 1, 1), Vector3(1.05, 0.96, 0.94), Vector3(0.90, 1.0, 0.95)]
 material.set_shader_parameter("climate", climates[clampi(biome, 0, 2)])
 _build(land, ore, wood, ridge)
 ready = true

func _build(land: PackedByteArray, ore: Variant, wood: PackedFloat32Array, ridge: PackedFloat32Array) -> void:
 meshes.clear()
 meshes.resize(BANDS * SEGS)
 for b: int in BANDS:
  for k: int in SEGS:
   _v.clear()
   _u.clear()
   _c.clear()
   var left: int = k * SPAN - N
   for s: int in range(b * BAND, b * BAND + BAND):
    var x0: int = maxi(ceili((s + left) * 0.5), maxi(0, s - N + 1))
    var x1: int = mini(ceili((s + left + SPAN) * 0.5), mini(N, s + 1))
    for x: int in range(x0, x1):
     var i: int = (s - x) * N + x
     var kind: int = ore[i]
     if kind > 0:
      _ore(x, s - x, kind)
     elif land[i] == 2:
      _trees(land, x, s - x, wood[i])
     elif land[i] < 2:
      _scrub(x, s - x, wood[i], ridge[i])
   if not _v.is_empty():
    meshes[b * SEGS + k] = _commit()

func _commit() -> ArrayMesh:
 var count: int = _v.size() >> 2
 var ids: PackedInt32Array = PackedInt32Array()
 ids.resize(count * 6)
 for q: int in count:
  var a: int = q * 4
  var o: int = q * 6
  ids[o] = a
  ids[o + 1] = a + 1
  ids[o + 2] = a + 2
  ids[o + 3] = a
  ids[o + 4] = a + 2
  ids[o + 5] = a + 3
 var arrays: Array = []
 arrays.resize(Mesh.ARRAY_MAX)
 arrays[Mesh.ARRAY_VERTEX] = _v
 arrays[Mesh.ARRAY_TEX_UV] = _u
 arrays[Mesh.ARRAY_COLOR] = _c
 arrays[Mesh.ARRAY_INDEX] = ids
 var mesh: ArrayMesh = ArrayMesh.new()
 mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
 return mesh

# size 为宽度(格), tall 为真时表示高度
func _put(name: String, x: float, y: float, size: float, tall: bool, tint: Color, shadow: bool) -> void:
 if not meta.has(name):
  return
 var m: Array = meta[name]
 var aspect: float = m[4]
 var foot: float = m[5]
 var wide: float = size * aspect if tall else size
 var high: float = wide / aspect
 var p: Vector2 = Vector2((x - y) * 0.5, (x + y) * 0.295)
 var up: float = high * foot
 var down: float = high - up
 var half: float = wide * 0.5
 if shadow:
  _quad(m, p + Vector2(up * 0.72 - half, up * 0.24), p + Vector2(up * 0.72 + half, up * 0.24),
   p + Vector2(half, down * 0.3), p + Vector2(-half, down * 0.3), Color(0.01, 0.02, 0.03, 0.2), Color(0.01, 0.02, 0.03, 0.58))
 _quad(m, p + Vector2(-half, -up), p + Vector2(half, -up), p + Vector2(half, down), p + Vector2(-half, down),
  tint, Color(tint.r * 0.68, tint.g * 0.7, tint.b * 0.74, tint.a))

func _quad(m: Array, a: Vector2, b: Vector2, c: Vector2, d: Vector2, top: Color, low: Color) -> void:
 var u: float = m[0]
 var v: float = m[1]
 var uw: float = m[2]
 var vh: float = m[3]
 _v.append(a)
 _v.append(b)
 _v.append(c)
 _v.append(d)
 _u.append(Vector2(u, v))
 _u.append(Vector2(u + uw, v))
 _u.append(Vector2(u + uw, v + vh))
 _u.append(Vector2(u, v + vh))
 _c.append(top)
 _c.append(top)
 _c.append(low)
 _c.append(low)

func _trees(land: PackedByteArray, x: int, y: int, depth: float) -> void:
 # 山体会遮住正后方的林木, 不让树冠压到岩壁上
 for k: int in range(1, 3):
  if x + k < N and y + k < N and land[(y + k) * N + x + k] == 3:
   return
 var rim: bool = depth < 1.0
 var count: int = 2 if rim or rng.randf() < 0.55 else 1
 for j: int in count:
  var a: float = x + 0.5 + (-0.24 if j == 0 else 0.22) + rng.randf_range(-0.16, 0.16)
  var b: float = y + 0.5 + (0.13 if j == 0 else -0.19) + rng.randf_range(-0.16, 0.16)
  var high: float = (1.5 if j == 0 else 1.2) + rng.randf() * 0.72
  if rim:
   high *= 0.88
  var l: float = rng.randf_range(0.84, 1.07)
  # 透明度 0.98 是 frontier_snow 识别松树的标记
  _put("pine" + str(rng.randi_range(0, 17)), a, b, high, true, Color(l * 0.94, l, l * 0.98, 0.98), rim and j == 0)

func _ore(x: int, y: int, kind: int) -> void:
 var tint: Color = Color(0.94, 0.98, 1.0)
 if kind == 2:
  tint = Color(1.0, 0.76, 0.58)
 elif kind == 3:
  tint = Color(0.52, 0.58, 0.70)
 # 先取随机数再判断, 保持后续植被随机流不变
 var pick: int = rng.randi_range(0, 3)
 var wide: float = rng.randf_range(0.88, 1.16)
 if lodes != null and lodes.tex != null:
  return
 _put("lode" + str((kind - 1) * 4 + pick), x + 0.5, y + 0.5, wide, false, tint, true)

func _scrub(x: int, y: int, wood: float, ridge: float) -> void:
 var a: float = x + rng.randf()
 var b: float = y + rng.randf()
 var roll: float = rng.randf()
 if ridge > -1.1 and roll < 0.42:
  _put("talus" + str(rng.randi_range(0, 4)), a, b, rng.randf_range(0.25, 0.62), false, Color(0.82, 0.84, 0.86), true)
 elif roll < (0.42 if wood > -1.1 else 0.055):
  _put("bush" + str(rng.randi_range(0, 6)), a, b, rng.randf_range(0.24, 0.52), false, Color(0.86, 0.90, 0.84), true)
 elif roll > 0.9965:
  _put("ash" + str(rng.randi_range(0, 2)), a, b, rng.randf_range(0.7, 1.2), false, Color(0.8, 0.8, 0.8, 0.8), false)

func ground(g: Node2D) -> void:
 if not ready:
  return
 var view: Vector2 = g.screen()
 var zoom: float = g.zoom
 var center: Vector2 = g.center
 var origin: Vector2 = g.pt(Vector2.ZERO)
 material.set_shader_parameter("center", center)
 material.set_shader_parameter("half_view", view * 0.5)
 material.set_shader_parameter("zoom", zoom)
 frost.set_shader_parameter("snow", snow)
 RenderingServer.canvas_item_set_visible(terrain, true)
 RenderingServer.canvas_item_set_visible(props, true)
 RenderingServer.canvas_item_clear(terrain)
 RenderingServer.canvas_item_add_rect(terrain, Rect2(Vector2.ZERO, view), Color.WHITE)
 RenderingServer.canvas_item_clear(props)
 var lo: Vector2 = -origin / zoom
 var hi: Vector2 = (view - origin) / zoom
 var b0: int = clampi(floori((lo.y - 1.0) / (0.295 * BAND)), 0, BANDS)
 var b1: int = clampi(ceili((hi.y + 3.0) / (0.295 * BAND)), 0, BANDS)
 var k0: int = clampi(floori(((lo.x - 2.0) * 2.0 + N) / SPAN), 0, SEGS)
 var k1: int = clampi(ceili(((hi.x + 2.0) * 2.0 + N) / SPAN), 0, SEGS)
 var xf: Transform2D = Transform2D(Vector2(zoom, 0), Vector2(0, zoom), origin)
 if lodes != null:
  lodes.beds(props, g)
 for b: int in range(b0, b1):
  if lodes != null:
   lodes.rocks(props, g, b * BAND, b * BAND + BAND)
  for k: int in range(k0, k1):
   var mesh: ArrayMesh = meshes[b * SEGS + k]
   if mesh != null:
    RenderingServer.canvas_item_add_mesh(props, mesh.get_rid(), xf, Color.WHITE, atlas.get_rid())
