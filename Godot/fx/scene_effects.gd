extends RefCounted
# Keep simulation and presentation independent. All effects follow the same
# stoppable clock, with the grade between world geometry and the HUD.
const PATH="res://art/fx/"
# Buildings drawn from an animated frame, with a matching shadow.
const FRAMED:Array[String]=["farm","tower"]
var sites:=preload("res://fx/worksite.gd").new()
var drive=preload("res://fx/drive.gd").new()
var vapour=preload("res://fx/vapour.gd").new()
var artillery=preload("res://fx/ordnance.gd").new()
var canopy=preload("res://fx/canopy.gd").new()
var crags=preload("res://fx/crags.gd").new()
var wilds=preload("res://fx/wilds.gd").new()
var ruins=preload("res://fx/scars.gd").new()
var dusk=preload("res://fx/dusk.gd").new()
var weather=preload("res://fx/weather.gd").new()
var bank=preload("res://fx/bank.gd").new()
var sling=preload("res://fx/sling.gd").new()
var power=preload("res://power_fx.gd").new()
var windows=preload("res://fx/windows.gd").new()
var grade:=ShaderMaterial.new()
var layer:ColorRect
var previews:Dictionary={}

# Finished forge art comes first. Houses, joints and modules without a
# forge pass use their plain sprite.
func portrait(key:String)->Texture2D:
 var asset:String=PATH+"forge_"+key+".webp"
 if not ResourceLoader.exists(asset):asset="res://art/"+key+".webp"
 return load(asset) as Texture2D

func shadow(key:String)->Texture2D:
 var asset:String=PATH+"frame_shadow_"+key+".png" if key in FRAMED else "res://art/shade_"+key+".png"
 return load(asset) as Texture2D

func setup(g):
 bank.setup()
 bank.gate=func():return g.tool!="" and g.tool!="remove" and g.hud.hit(g.pointer())==""
 for module in [crags,drive,vapour,artillery,wilds,canopy,ruins,dusk]:module.setup()
 for head in artillery._heads:g.sprites.register(head)
 sling.setup(g)
 windows.setup(g)
 for key in g.sizes:
  if key in FRAMED:
   previews[key]=g.art[key]
   g.art[key]=load(PATH+"frame_"+str(key)+".webp")
  if key=="lab":
   previews[key]=g.art[key]
   g.art[key]=power.hollow(g.art[key])
  g.sprites.register(g.art[key])
 grade.shader=preload("res://fx/dusk.gdshader")
 layer=ColorRect.new()
 layer.name="WorldLighting"
 layer.mouse_filter=Control.MOUSE_FILTER_IGNORE
 layer.material=grade
 g.add_child(layer)
 weather.setup(layer)

func reset(g):
 sites.reset()
 power.reset()
 bank.reset(g)
 artillery.reset()
 crags.reset(g)
 wilds.reset(g)
 canopy.reset(g)
 grade.set_shader_parameter("grove_tex",canopy.mask)
 ruins.reset(g)
 dusk.pools.clear()

func advance(g,dt:float):
 power.step(g,dt)
 artillery.step(g,dt)
 layer.size=g.screen()
 grade.set_shader_parameter("clock_sec",g.now)
 grade.set_shader_parameter("tile_width",g.zoom)
 grade.set_shader_parameter("view_size",layer.size)
 grade.set_shader_parameter("origin_px",g.pt(Vector2(96,96)))
 weather.step(g,grade)
 var chill:float=weather.snow if layer.visible else 0.0
 canopy.snow=chill
 g.frontier.snow=chill

func ground(g):
 crags.ground(g)
 wilds.ground(g)
 bank.ground(g,wilds)
 canopy.ground(g)
 ruins.ground(g)
 dusk.ground(g)
 weather.ground(g)

func building(g,b:Dictionary,key:String,r:Rect2):
 windows.draw(g,b,key,r)
 drive.animate(g,b,key,r)
 if b.kind in ["tower","machine","tesla"]:artillery.draw_head(g,b,r)
 power.draw(g,b,r)
 ruins.wounds(g,b,key,r)
 dusk.lamp(g,b,key,r)
 vapour.emit(g,b,key,r)

func air(g):
 vapour.sky(g)
 ruins.air(g)
 dusk.air(g)
 artillery.shots(g)
 sling.air(g)
