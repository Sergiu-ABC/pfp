extends Node
## Portretele cardurilor din magazin (G6): fiecare familie se randează o singură dată, la pornire, dintr-un model printr-un
## SubViewport cu lume proprie (cameră fixă, lumină, fundal transparent), apoi rămâne în cache ca ViewportTexture-copie
## (ImageTexture). Fără ecran (headless) nu se randează nimic și `get_portrait` întoarce null.

const Toon := preload("res://scripts/toon.gd")
const SIZE := 112

signal finished

var cache := {}          # familie -> ImageTexture
var ready_count := 0
var total := 0
var done := false
var _vp: SubViewport
var _holder: Node3D


## `lines`: [{line, key}] — familia și forma de rang 1. `models`: catalogul de modele.
func render_all(models, lines: Array, team: Color) -> void:
	total = lines.size()
	if DisplayServer.get_name() == "headless":
		done = true
		return
	_vp = SubViewport.new()
	_vp.size = Vector2i(SIZE, SIZE)
	_vp.transparent_bg = true
	_vp.own_world_3d = true
	_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_vp.msaa_3d = Viewport.MSAA_4X
	add_child(_vp)
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = 2.0
	cam.position = Vector3(0, 0.95, 4.0)
	cam.rotation_degrees = Vector3(-8, 0, 0)
	_vp.add_child(cam)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-40, 25, 0)
	sun.light_energy = 1.3
	_vp.add_child(sun)
	var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.7, 0.75, 0.85)
	env.ambient_light_energy = 0.8
	var we := WorldEnvironment.new()
	we.environment = env
	_vp.add_child(we)
	_holder = Node3D.new()
	_vp.add_child(_holder)
	for e in lines:
		var built: Dictionary = models.build(e.key)
		var model: Node3D = built.node
		# Încadrare după limitele reale ale plasei (nu după `height`, care poate fi barHeight): aceeași înălțime
		# sau lățime maximă pentru orice formă, centrată în cadru.
		var box: AABB = models.measure(model, 0.0)
		var wide := box.size.x * cos(0.35) + box.size.z * sin(0.35)   # lățimea văzută, după rotația de 0.35 rad
		var sc := minf(1.9 / maxf(box.size.y, 0.05), 1.95 / maxf(wide, 0.05))
		model.scale = Vector3.ONE * sc
		model.rotation.y = 0.35
		var c := box.get_center() * sc
		model.position = Vector3(0, 0.85 - c.y, 0) - Basis(Vector3.UP, 0.35) * Vector3(c.x, 0, c.z)
		_holder.add_child(model)
		Toon.apply_unit(model, team, true)
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		var img := _vp.get_texture().get_image()
		if img != null and not img.is_empty():
			cache[e.line] = ImageTexture.create_from_image(_trim(img))
		ready_count += 1
		model.queue_free()
	_vp.queue_free()
	done = true
	finished.emit()


## Taie imaginea la pixelii opaci (fără margini goale), o pune într-un pătrat cu 6% margine și o aduce la SIZE: încadrarea
## nu depinde de limitele plasei (cele ale modelelor cu schelet pot fi greșite), deci e aceeași pentru orice formă.
func _trim(img: Image) -> Image:
	var r := img.get_used_rect()
	if r.size.x < 2 or r.size.y < 2:
		return img
	var side := int(ceil(maxf(r.size.x, r.size.y) * 1.12))
	var out := Image.create(side, side, false, Image.FORMAT_RGBA8)
	out.blit_rect(img, r, Vector2i((side - r.size.x) / 2, (side - r.size.y) / 2))
	out.resize(SIZE, SIZE, Image.INTERPOLATE_LANCZOS)
	return out


func get_portrait(line: String) -> Texture2D:
	return cache.get(line)
