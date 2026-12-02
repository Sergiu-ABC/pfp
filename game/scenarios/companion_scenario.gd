extends RefCounted
## Rulare în fereastră (pasul C1): --resolution 1280x720 -- --scenario=companion --shots=<folder> --tag=<t> [--solo=<id>]
## Cei 6 însoțitori pe tablă, lângă o unitate de cost 1 și una de cost 5, cu clipurile Idle, Walk și Run, apoi Ride, accesoriile și paleta
## de aproape. Verifică catalogul (aceleași erori ca testul) și că fiecare clip pornește. Nu atinge avatarul din joc (asta e C2).

const Companions := preload("res://scripts/companion_catalog.gd")
const Logic := preload("res://scripts/game_logic.gd")

const SPACING := 3.1


static func _check(condition: bool, message: String, failures: Array[String]) -> void:
	if not condition:
		failures.append(message)


static func _place(game: Node, cat, stage: Node3D, ids: Array, z: float) -> Dictionary:
	var built := {}
	for i in ids.size():
		var b: Dictionary = cat.build(ids[i])
		b.node.position = Vector3((i - (ids.size() - 1) / 2.0) * SPACING, 0.0, z)
		stage.add_child(b.node)
		built[ids[i]] = b
	return built


static func _play(built: Dictionary, which: String) -> void:
	for id in built:
		var b: Dictionary = built[id]
		var c: Dictionary = b.clips[which]
		if b.player != null and c.has("clip"):
			b.player.play(str(c.clip))
		if b.rider_player != null and c.has("rider"):
			b.rider_player.play(str(c.rider))


static func _frame(game: Node, center: Vector3, distance: float, pitch := 28.0, yaw := 0.0) -> void:
	var dir := Vector3(sin(deg_to_rad(yaw)) * cos(deg_to_rad(pitch)), sin(deg_to_rad(pitch)), cos(deg_to_rad(yaw)) * cos(deg_to_rad(pitch)))
	game.camera.h_offset = 0.0
	game.camera.v_offset = 0.0
	game.camera.look_at_from_position(center + dir * distance, center)


static func run(game: Node) -> void:
	var failures: Array[String] = []
	var cat = Companions.load_file()
	var errs: Array = cat.validate(["strajera", "fluierar", "spuza", "lanuta", "hoinara", "vestitor"])
	for e in errs:
		failures.append("catalog: " + str(e))
	game.args["timer"] = "0"
	await game._wait(1.5)
	for child in game.get_children():
		if child is CanvasLayer:
			child.visible = false
	# referințele de scară: o unitate de cost 1 și una de cost 5 pe tablă
	var state: Dictionary = game.state
	state.level = Logic.rules.maximumLevel
	state.board.fill(null)
	state.bench.fill(null)
	var one := ""
	var five := ""
	for line in Logic.lines:
		var cost: int = Logic.species[line].cost
		if cost == 1 and one.is_empty():
			one = line
		if cost == 5 and five.is_empty():
			five = line
	for pair in [[one, 0], [five, 1]]:
		if not str(pair[0]).is_empty():
			var u := Logic.make_unit(state, pair[0])
			u.rank = 1
			state.bench[pair[1]] = u
	Logic.recount_stock(state)
	game._sync_units(false)
	game._refresh_ui()
	await game._wait(1.2)

	var stage := Node3D.new()
	game.add_child(stage)
	var ids: Array = cat.ids()
	if game.args.has("solo"):
		ids = [str(game.args.solo)]
	var z: float = game.bench_pos(0).z + 3.4
	var built := _place(game, cat, stage, ids, z)
	var centre := Vector3(0, 1.0, z)
	var wide := 8.0 + ids.size() * 0.9
	for which in ["idle", "walk", "run"]:
		_play(built, which)
		await game._wait(0.8)
		_frame(game, Vector3(0, 0.9, z + 0.5), wide, 24.0)
		await game._wait(0.2)
		await game._shot("%s-all" % which)
		for id in built:
			var b: Dictionary = built[id]
			var c: Dictionary = b.clips[which]
			if b.player != null and c.has("clip"):
				_check(b.player.current_animation == str(c.clip), "%s: clipul %s a pornit (%s)" % [id, which, b.player.current_animation], failures)
			if b.rider_player != null and c.has("rider"):
				_check(b.rider_player.current_animation == str(c.rider), "%s: călărețul face %s" % [id, c.rider], failures)
	# de aproape, câte unul, în Idle, pe un fundal curat: din față, din lateral și din spate
	_play(built, "idle")
	var hidden: Array = []
	for child in game.get_children():
		if child is Node3D and child != stage and not child is Camera3D and not child is Light3D and not child is WorldEnvironment and child.visible:
			child.visible = false
			hidden.append(child)
	var floor_mesh := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(60, 60)
	floor_mesh.mesh = plane
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.46, 0.55, 0.42)
	floor_mesh.material_override = mat
	floor_mesh.position = Vector3(0, -0.01, z)
	stage.add_child(floor_mesh)
	await game._wait(0.6)
	for id in built:
		var p: Vector3 = built[id].node.position
		for view in [["front", 205.0], ["side", 75.0], ["rear", 15.0]]:
			for other in built:
				built[other].node.visible = other == id
			var h: float = float(cat.companions[id].height)
			_frame(game, p + Vector3(0, h * 0.5, 0), 0.8 + h * 1.5, 10.0, view[1])
			await game._wait(0.2)
			await game._shot("%s-%s" % [view[0], id])
	for other in built:
		built[other].node.visible = true
	floor_mesh.queue_free()
	for node in hidden:
		node.visible = true
	# scara: unitățile de referință lângă un om
	_frame(game, Vector3(0, 0.9, game.bench_pos(0).z + 1.6), 12.0, 30.0)
	await game._wait(0.2)
	await game._shot("scale-ref")
	if failures.is_empty():
		print("COMPANION OK: %d însoțitori, %d erori" % [ids.size(), failures.size()])
	else:
		for f in failures:
			push_error("COMPANION: " + f)
	game.get_tree().quit(0 if failures.is_empty() else 1)
