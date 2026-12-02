extends SceneTree
## T8: foaie de verificare pentru formele noi, randate ca portretele cardurilor (G6), dar mai mari și din două unghiuri.
##   godot --path game --script res://tests/t8_sheet.gd -- --out=<fișier.png> [--forms=a,b,c]

const Models := preload("res://scripts/model_catalog.gd")
const Toon := preload("res://scripts/toon.gd")
const CELL := 240
const FORMS := ["coifel", "glodar", "navalut", "dropita", "zburlan", "vijelar", "saltarel", "arsitar", "lorel", "amurglor", "spumel", "sageval"]


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := {}
	for a in OS.get_cmdline_user_args():
		var kv := a.trim_prefix("--").split("=", true, 1)
		args[kv[0]] = kv[1] if kv.size() > 1 else "1"
	var forms: Array = String(args.get("forms", ",".join(FORMS))).split(",")
	var cat = Models.load_file()
	var vp := SubViewport.new()
	vp.size = Vector2i(CELL, CELL)
	vp.transparent_bg = false
	vp.own_world_3d = true
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	vp.msaa_3d = Viewport.MSAA_4X
	root.add_child(vp)
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = 2.0
	cam.position = Vector3(0, 0.95, 4.0)
	cam.rotation_degrees = Vector3(-8, 0, 0)
	vp.add_child(cam)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-40, 25, 0)
	sun.light_energy = 1.3
	vp.add_child(sun)
	var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.background_color = Color(0.22, 0.26, 0.32)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.7, 0.75, 0.85)
	env.ambient_light_energy = 0.8
	var we := WorldEnvironment.new()
	we.environment = env
	vp.add_child(we)
	var sheet := Image.create(CELL * 2, CELL * forms.size(), false, Image.FORMAT_RGBA8)
	for i in forms.size():
		for v in 2:
			var built: Dictionary = cat.build(forms[i])
			var model: Node3D = built.node
			var h := maxf(float(built.height), 0.4)
			model.scale = Vector3.ONE * (1.7 / h)
			model.rotation.y = 0.35 if v == 0 else 1.9
			vp.add_child(model)
			Toon.apply_unit(model, Color(0.4, 0.7, 1.0), true)
			for f in 4:
				await RenderingServer.frame_post_draw
			var img := vp.get_texture().get_image()
			img.convert(Image.FORMAT_RGBA8)
			sheet.blit_rect(img, Rect2i(0, 0, CELL, CELL), Vector2i(v * CELL, i * CELL))
			model.free()
	sheet.save_png(String(args.get("out", "user://t8_sheet.png")))
	print("foaie: ", forms.size(), " forme")
	quit(0)
