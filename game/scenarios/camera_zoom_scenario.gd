extends RefCounted
## Camera (pasul A2): --resolution 1366x768 -- --scenario=camera_zoom --settings=<fișier> --lang=en|ro --shots=<folder> --tag=<t>
## Pornește la zoomul implicit. Rotița apropie spre cursor (punctul de sub cursor rămâne pe loc), clicul mijloc tras
## panoramează în limitele platformei, Home revine la cadrul implicit. La 0,55, 1,0 și 1,3 se verifică pickingul:
## hexagoanele, unitățile, tragerea bancă → tablă, clicul dreapta (fișa fixată) și barele (capul unității pe ecran).
## Rotița deasupra magazinului nu face zoom. Urmărirea însoțitorului și Târgul (zoom resetat, apoi refăcut) la final.

const Logic := preload("res://scripts/game_logic.gd")


static func _check(condition: bool, message: String, failures: Array[String]) -> void:
	if not condition:
		failures.append(message)


static func _wheel(game: Node, screen: Vector2, up: bool, steps: int) -> void:
	await game._send_motion(screen)
	for i in steps:
		for pressed in [true, false]:
			var b := InputEventMouseButton.new()
			b.position = game._to_window(screen)
			b.global_position = b.position
			b.device = game.SCENARIO_DEVICE
			b.button_index = MOUSE_BUTTON_WHEEL_UP if up else MOUSE_BUTTON_WHEEL_DOWN
			b.pressed = pressed
			b.factor = 1.0
			Input.parse_input_event(b)
			await game.get_tree().process_frame
	await game._wait(0.6)


static func _middle(game: Node, screen: Vector2, pressed: bool, double := false) -> void:
	var b := InputEventMouseButton.new()
	b.position = game._to_window(screen)
	b.global_position = b.position
	b.device = game.SCENARIO_DEVICE
	b.button_index = MOUSE_BUTTON_MIDDLE
	b.pressed = pressed
	b.double_click = double
	b.button_mask = MOUSE_BUTTON_MASK_MIDDLE if pressed else 0
	Input.parse_input_event(b)
	await game.get_tree().process_frame
	await game.get_tree().process_frame


static func _on_screen(game: Node, world: Vector3) -> bool:
	var vp: Vector2 = game.get_viewport().get_visible_rect().size
	return not game.camera.is_position_behind(world) and Rect2(Vector2(8, 8), vp - Vector2(16, 16)).has_point(game.camera.unproject_position(world))


## Pickingul la zoomul de acum: fiecare hexagon vizibil se alege pe el însuși, fiecare unitate vizibilă e găsită de rază,
## capul ei (unde stă bara) e pe ecran, clicul dreapta fixează fișa, iar o unitate din bancă se trage pe tablă și înapoi.
static func _picking(game: Node, label: String, failures: Array[String]) -> void:
	var tiles := 0
	for tile in range(Logic.side_size, game.cols * game.rows):
		var w: Vector3 = game.tile_pos(tile)
		if not _on_screen(game, w):
			continue
		var s = game._slot_at(game.camera.unproject_position(w))
		tiles += 1
		_check(s != null and s.zone == "board" and int(s.slot) == tile - Logic.side_size, "%s: hexagonul %d (%s)" % [label, tile, str(s)], failures)
	_check(tiles >= 6, "%s: cel puțin 6 hexagoane pe ecran (%d)" % [label, tiles], failures)
	var units := 0
	for v in game.views.values():
		var c: Vector3 = v.root.position + Vector3(0, v.height * 0.5, 0)
		if not v.root.visible or not _on_screen(game, c):
			continue
		units += 1
		var got = game._unit_at(game.camera.unproject_position(c))
		_check(got != null and is_same(got, v), "%s: unitatea din %s %d" % [label, v.zone, v.slot], failures)
	_check(units >= 3, "%s: cel puțin 3 unități pe ecran (%d)" % [label, units], failures)
	# clic dreapta pe o unitate de pe tablă: fișa se fixează, al doilea clic o eliberează
	var target = null
	for v in game.views.values():
		if v.zone == "board" and _on_screen(game, v.root.position + Vector3(0, v.height, 0)):
			target = v
			break
	_check(target != null, "%s: o unitate de pe tablă pe ecran" % label, failures)
	if target != null:
		var head: Vector3 = target.root.position + Vector3(0, target.height * 0.5, 0)
		await game._right_click(game.camera.unproject_position(head))
		_check(is_same(game.sheet_pin, target), "%s: clicul dreapta fixează fișa" % label, failures)
		await game._right_click(game.camera.unproject_position(head))
		_check(game.sheet_pin == null, "%s: al doilea clic dreapta o eliberează" % label, failures)
	# tragere: o unitate din bancă pe un hexagon gol vizibil, apoi înapoi
	var from = null
	for v in game.views.values():
		if v.zone == "bench" and game.safe_rect().has_point(game.camera.unproject_position(v.root.position + Vector3(0, v.height * 0.5, 0))):
			from = v
			break
	var empty := -1
	for slot in Logic.side_size:
		if game.state.board[slot] == null and _on_screen(game, game.tile_pos(Logic.side_size + slot)):
			empty = slot
			break
	if from == null or empty < 0:
		_check(label == "0.55", "%s: o unitate din bancă și un hexagon gol pe ecran" % label, failures)   # apropiat, banca poate ieși din cadru
		return
	var bench_slot: int = from.slot
	var unit_id = game.state.bench[bench_slot].id
	var a: Vector2 = game.camera.unproject_position(from.root.position + Vector3(0, from.height * 0.5, 0))
	var b: Vector2 = game.camera.unproject_position(game.tile_pos(Logic.side_size + empty))
	await game._drag(a, b)
	await game._wait(0.4)
	var placed = game.state.board[empty]
	_check(placed != null and placed.id == unit_id, "%s: tragerea pune unitatea pe hexagonul %d" % [label, empty], failures)
	if placed != null:
		var v = game._occupant("board", empty)
		if v != null:
			await game._drag(game.camera.unproject_position(v.root.position + Vector3(0, v.height * 0.5, 0)), game.camera.unproject_position(game.bench_pos(bench_slot)))
			await game._wait(0.4)
		_check(game.state.bench[bench_slot] != null and game.state.bench[bench_slot].id == unit_id, "%s: și înapoi în bancă" % label, failures)


static func run(game: Node) -> void:
	var failures: Array[String] = []
	game.args["timer"] = "0"
	game.settings.camera_follow = false
	var state: Dictionary = game.state
	state.board.fill(null)
	state.bench.fill(null)
	state.level = 9   # loc pe tablă pentru tragere
	for i in 7:
		state.board[[0, 2, 4, 9, 13, 17, 19][i]] = Logic.make_unit(state, Logic.lines[i % Logic.lines.size()])
	for i in 4:
		state.bench[i] = Logic.make_unit(state, Logic.lines[(i + 3) % Logic.lines.size()])
	Logic.recount_stock(state)
	game._sync_units(false)
	game._refresh_ui()
	await game._wait(1.5)
	var cam_default: Vector3 = game.camera.global_position
	_check(game.cam_at_default(), "pornește la zoomul implicit", failures)
	await _picking(game, "1.0", failures)
	await game._shot("1-default")

	# rotița deasupra magazinului nu face zoom
	var shop: Vector2 = game.shop_panel.get_global_rect().get_center()
	await _wheel(game, shop, true, 2)
	_check(game.cam_at_default(), "rotița peste magazin nu face zoom (%.2f)" % game.cam_f_goal, failures)

	# la 1,0 panoramarea e blocată
	var mid: Vector2 = game.camera.unproject_position(game.tile_pos(Logic.side_size + 3))
	await _middle(game, mid, true)
	await game._send_motion(mid + Vector2(200, 80))
	await _middle(game, mid + Vector2(200, 80), false)
	_check(game.cam_t.length() < 0.001 and game.camera.global_position.is_equal_approx(cam_default), "la 1,0 panoramarea e blocată", failures)

	# apropiere spre cursor: punctul de sub cursor rămâne pe loc
	var aim: Vector2 = game.camera.unproject_position(game.tile_pos(Logic.side_size + 1))
	var ground_before = game._ground_at(aim)
	await _wheel(game, aim, true, 8)
	await game._wait(0.4)
	_check(is_equal_approx(game.cam_f, game.CAM_NEAR), "apropierea se oprește la 0,55 (%.3f)" % game.cam_f, failures)
	var ground_after = game._ground_at(aim)
	_check(ground_after != null and ground_after.distance_to(ground_before) < 0.25, "zoomul e spre cursor (%s → %s)" % [str(ground_before), str(ground_after)], failures)
	_check(not game.cam_at_default() and game.camera.fov == game.CAM_FOV, "la alt zoom FOV-ul rămâne fix", failures)
	await _picking(game, "0.55", failures)
	await game._shot("2-near")

	# panoramare: punctul apucat rămâne sub cursor; ținta nu iese din platformă
	var grab: Vector2 = game.get_viewport().get_visible_rect().size * Vector2(0.5, 0.45)
	var g0 = game._ground_at(grab)
	await _middle(game, grab, true)
	for i in range(1, 6):
		await game._send_motion(grab + Vector2(-30, 12) * i)
	var g1 = game._ground_at(grab + Vector2(-150, 60))
	_check(g1 != null and g1.distance_to(g0) < 0.05, "panoramarea ține punctul sub cursor (%s / %s)" % [str(g0), str(g1)], failures)
	for i in 40:
		await game._send_motion(grab + Vector2(-150 - 60 * i, 60 + 30 * i))
	await _middle(game, grab, false)
	var t: Vector3 = game.cam_t
	_check(t.x >= -9.001 and t.x <= 9.001 and t.z >= -7.001 and t.z <= 9.001 and t.length() > 0.5, "panoramarea rămâne pe platformă (%s)" % str(t), failures)
	await game._send_motion(grab + Vector2(300, 0))
	_check(game.cam_t.is_equal_approx(t), "după eliberare, mișcarea nu mai panoramează", failures)
	await game._shot("3-panned")

	# Home: înapoi la cadrul implicit în ~0,3 s
	await game._key(KEY_HOME)
	await game._wait(0.6)
	_check(game.cam_at_default() and game.camera.global_position.distance_to(cam_default) < 0.01, "Home revine la cadrul implicit", failures)

	# depărtat: 1,3, unghiul 48°
	await _wheel(game, aim, false, 5)
	await game._wait(0.4)
	_check(is_equal_approx(game.cam_f, game.CAM_FAR), "depărtarea se oprește la 1,3 (%.3f)" % game.cam_f, failures)
	var pitch := rad_to_deg(-game.camera.global_transform.basis.z.angle_to(Vector3(game.camera.global_transform.basis.z.x, 0, game.camera.global_transform.basis.z.z)))
	_check(absf(absf(pitch) - game.CAM_FAR_PITCH) < 0.5, "la 1,3 unghiul e 48° (%.1f)" % pitch, failures)
	await _picking(game, "1.3", failures)
	await game._shot("4-far")

	# dublu clic mijloc: resetare
	await _middle(game, mid, true, true)
	await _middle(game, mid, false)
	await game._wait(0.6)
	_check(game.cam_at_default() and game.camera.global_position.distance_to(cam_default) < 0.01, "dublu clic mijloc revine la cadrul implicit", failures)

	# urmărirea însoțitorului: doar apropiat
	game.settings.camera_follow = true
	await _wheel(game, mid, true, 6)
	var spot := Vector3(7.5, 0, 4.5)
	game.avatar.walk_to(spot, [spot])
	await game._wait(4.0)
	var limit: Vector3 = game._clamp_pan(Vector3(game.avatar.position.x, 0, game.avatar.position.z), game.cam_f_goal)
	_check(game.cam_t.distance_to(limit) < 0.5, "camera urmărește însoțitorul (%s / %s)" % [str(game.cam_t), str(limit)], failures)
	await game._shot("5-follow")
	game.settings.camera_follow = false
	game.avatar.walk_to(game.avatar_home(), [game.avatar_home()])

	# Târgul: zoomul se resetează la intrare și revine la ieșire
	var f_before: float = game.cam_f_goal
	game.cam_push()
	_check(game.cam_at_default(), "Târgul pornește cu zoomul resetat", failures)
	game.cam_pop()
	_check(is_equal_approx(game.cam_f_goal, f_before), "după Târg revine zoomul ales", failures)
	game.cam_reset(true)
	await game._wait(0.3)
	_check(game.camera.global_position.distance_to(cam_default) < 0.01, "resetarea instant revine la cadrul implicit", failures)

	# ajutorul (F1) cu tastele camerei și opțiunea din Setări
	game._toggle_help()
	await game._wait(0.3)
	await game._shot("6-help")
	game._toggle_help()
	game._toggle_settings()
	await game._wait(0.3)
	_check(game.follow_check.is_visible_in_tree(), "opțiunea de urmărire e în Setări", failures)
	await game._shot("7-settings")
	game._toggle_settings()

	for f in failures:
		push_error("CAMERA_ZOOM %s" % f)
	if failures.is_empty():
		print("CAMERA_ZOOM OK")
	game.get_tree().quit(0 if failures.is_empty() else 1)
