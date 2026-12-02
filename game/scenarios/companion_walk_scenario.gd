extends RefCounted
## Rulare în fereastră (pașii C3 și A3): --resolution 1366x768 -- --scenario=companion_walk --set=v1 --settings=<fișier> --lang=en|ro --shots=<folder> --tag=<t>
## Însoțitorul merge cu clic dreapta oriunde pe platformă (Walk sub 4 unități, Run peste), peste tablă și printre unități,
## ocolește pietrele de colț, urmează înălțimea podiumului și nu iese în gol. Clicul pe o unitate îi fixează fișa. Se merge
## în pregătire, în luptă, la rezultat, la Pacte și, pe inel, la Târg. Fără urmărire camera nu se mișcă; cu ea, merge după el.

const Logic := preload("res://scripts/game_logic.gd")
const WalkArea := preload("res://scripts/walk_area.gd")


static func _check(condition: bool, message: String, failures: Array[String]) -> void:
	if not condition:
		failures.append(message)


static func _at(x: float, z: float) -> Vector3:
	return Vector3(x, WalkArea.height(Vector2(x, z)), z)


static func _flat(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x, a.z).distance_to(Vector2(b.x, b.z))


static func _right_click(game: Node, world: Vector3) -> void:
	var screen: Vector2 = game.camera.unproject_position(world)
	await game._send_motion(screen)
	await game._send_button(screen, true, MOUSE_BUTTON_RIGHT)
	await game._send_button(screen, false, MOUSE_BUTTON_RIGHT)


## Așteaptă (cel mult `limit` secunde) să se oprească.
static func _arrive(game: Node, limit := 6.0) -> void:
	var t := 0.0
	await game._wait(0.2)
	while game.avatar.mode == "walk" and t < limit:
		await game._wait(0.2)
		t += 0.2
	await game._wait(0.3)


## Primul hexagon de pe jumătatea mea pe al cărui centru un clic dreapta înseamnă mers (fără unitate sub cursor).
static func _free_spot(game: Node, not_near: Vector3) -> Vector3:
	for tile in range(Logic.side_size, game.cols * game.rows):
		var w: Vector3 = game.tile_pos(tile)
		if _flat(w, not_near) > 4.0 and game._inspect_at(game.camera.unproject_position(w)) == null:
			return w
	return game.tile_pos(Logic.side_size)


static func run(game: Node) -> void:
	var failures: Array[String] = []
	if not game.args.has("settings") or not Logic.v1_active:
		push_error("COMPANION_WALK cere --set=v1 și --settings=<fișier>.")
		game.get_tree().quit(1)
		return
	game.args["timer"] = "0"
	game.settings.camera_follow = false
	await game._wait(1.5)
	var state: Dictionary = game.state
	var avatar = game.avatar
	var area = game.walk_area()
	var cam_before: Vector3 = game.camera.global_position
	_check(area.contains(Vector2(avatar.position.x, avatar.position.z)), "acasă e în zona de mers", failures)
	_check(absf(avatar.position.y - WalkArea.GROUND) < 0.01, "acasă stă pe pavaj (%s)" % str(avatar.position), failures)
	await game._shot("01-home")

	# spre dreapta, de-a lungul pervazului: drum lung, Run
	var far := _at(8.3, 4.0)
	await _right_click(game, far)
	await game._wait(0.35)
	_check(avatar.mode == "walk" and avatar.current == "run", "drum lung: Run (%s)" % avatar.current, failures)
	await game._shot("02-running")
	await _arrive(game)
	_check(avatar.mode == "idle" and _flat(avatar.position, far) < 0.3, "a ajuns pe marginea dreaptă (%s)" % str(avatar.position), failures)
	_check(absf(avatar.position.y - far.y) < 0.02, "la înălțimea treptei (%s)" % str(avatar.position), failures)

	# drum scurt: Walk
	await _right_click(game, _at(8.3, 2.0))
	await game._wait(0.3)
	_check(avatar.current == "walk", "drum scurt: Walk (%s)" % avatar.current, failures)
	await _arrive(game)

	# peste tablă: de-a dreptul, la înălțimea dalelor
	var cross := _at(-9.0, 1.0)
	await _right_click(game, cross)
	var on_board := false
	var max_off := 0.0
	for i in 30:
		await game._wait(0.12)
		var p: Vector3 = avatar.position
		if absf(p.x) < 5.0:
			on_board = on_board or absf(p.y) < 0.02
			max_off = maxf(max_off, absf(p.z - 1.5))
		if i == 9:
			await game._shot("03-across-board")
	await _arrive(game)
	_check(on_board and max_off < 1.0, "a trecut drept peste tablă (%.2f)" % max_off, failures)
	_check(_flat(avatar.position, cross) < 0.3 and absf(avatar.position.y - WalkArea.GROUND) < 0.02, "a ajuns pe pavajul din stânga (%s)" % str(avatar.position), failures)

	# printre unități: pe un hexagon gol se merge, pe o unitate clicul dreapta îi fixează fișa
	game.act_buy(0)
	game.act_buy(1)
	var slot := 10
	for u in state.bench.duplicate():
		if u != null:
			Logic.move(state, u.id, "board", slot)
			slot += 2
	game._sync_units(false)
	await game._wait(0.8)
	var units: Array = game.views.values().filter(func(v): return v.zone == "board")
	_check(units.size() >= 1, "am unități pe tablă (%d)" % units.size(), failures)
	var empty := _free_spot(game, avatar.position)
	await _right_click(game, empty)
	_check(avatar.mode == "walk" and _flat(avatar.goal(), empty) < 0.3 and game.sheet_pin == null, "clic pe un hexagon gol: merge (%s)" % str(avatar.goal()), failures)
	await _arrive(game)
	_check(_flat(avatar.position, empty) < 0.3, "a ajuns pe hexagon (%s)" % str(avatar.position), failures)
	await game._shot("04-among-units")
	var unit: Dictionary = units[0]
	var before: Vector3 = avatar.position
	await _right_click(game, unit.root.position + Vector3(0, unit.height * 0.5, 0))
	await game._wait(0.8)
	_check(game.tooltip.visible, "fișa unității se vede", failures)
	_check(is_same(game.sheet_pin, unit) and avatar.mode == "idle" and avatar.position.is_equal_approx(before), "clic pe unitate: fișa fixată, fără mers", failures)
	await game._shot("05-pinned-sheet")
	await _right_click(game, unit.root.position + Vector3(0, unit.height * 0.5, 0))
	# prin unitate: ținta e dincolo de ea
	var through := Vector3(unit.root.position.x * 2.0 - avatar.position.x, 0, unit.root.position.z * 2.0 - avatar.position.z)
	through = _at(clampf(through.x, -9.0, 9.0), clampf(through.z, -7.0, 6.0))
	_check(area.path(Vector2(avatar.position.x, avatar.position.z), Vector2(through.x, through.z)).size() == 1, "prin unitate se trece drept", failures)

	# gol și decor: nimic
	for p in [Vector3(11.0, WalkArea.GROUND, 0.0), Vector3(0.0, WalkArea.GROUND, -8.6)]:
		var target: Vector3 = avatar.goal()
		_check(not game._move_avatar_to(game.camera.unproject_position(p)) and avatar.goal() == target, "în afara zonei nu se merge (%s)" % str(p), failures)

	# piatra de colț se ocolește
	avatar.teleport(_at(-9.0, 6.8))
	var behind := _at(-6.2, 6.8)
	await _right_click(game, behind)
	var inside := false
	for i in 20:
		await game._wait(0.1)
		inside = inside or not area.contains(Vector2(avatar.position.x, avatar.position.z))
	await _arrive(game)
	_check(not inside and _flat(avatar.position, behind) < 0.3, "ocolește piatra de colț (%s)" % str(avatar.position), failures)
	_check(game.camera.global_position.is_equal_approx(cam_before), "fără urmărire camera nu s-a mișcat", failures)

	# în luptă, pe tablă (cu o fișă fixată în pregătire: unitatea ei de pe tablă dispare, iar fișa se închide)
	await _right_click(game, unit.root.position + Vector3(0, unit.height * 0.5, 0))
	await game._wait(0.2)
	game.act_fight()
	await game._wait(2.2)
	_check(state.phase == "combat" and not game.result_shown, "lupta e în curs (%s)" % state.phase, failures)
	_check(not game._pin_valid() and game._sheet_data().get("key", "") != "u%s" % str(unit.unit.id), "fișa unității ascunse nu rămâne în luptă", failures)
	var fighter: Dictionary = game.fighters.values().filter(func(v): return not v.dead)[0]
	await _right_click(game, fighter.root.position + Vector3(0, fighter.height * 0.5, 0))
	await game._wait(0.8)
	_check(game.sheet_pin != null and game.tooltip.visible, "în luptă clicul pe o unitate îi fixează fișa", failures)
	var mid := _free_spot(game, avatar.position)
	await _right_click(game, mid)
	await game._wait(0.35)
	_check(avatar.mode == "walk", "în luptă se merge (%s)" % avatar.mode, failures)
	await game._shot("06-combat-walking")
	await _arrive(game, 4.0)
	_check(_flat(avatar.position, mid) < 0.3 and absf(avatar.position.y) < 0.02, "stă pe tablă în luptă (%s)" % str(avatar.position), failures)
	await game._shot("07-combat-on-board")

	# la rezultat (după o înfrângere însoțitorul pleacă, ca înainte: îl aducem înapoi ca să putem merge)
	game.act_skip()
	await game._wait(0.3)
	_check(game.result_shown, "panoul de rezultat", failures)
	avatar.return_home()
	await _right_click(game, _at(-9.0, 3.0))
	await game._wait(0.35)
	_check(avatar.mode == "walk", "la rezultat se merge (%s)" % avatar.mode, failures)
	await game._shot("08-result")
	await _arrive(game)
	game.act_continue()
	await game._wait(2.4)

	# la Pacte: clic dreapta pe lângă panou
	state.round = 8
	state.phase = "planning"
	state.opponent = Logic.round_opponent(state)
	Logic.pact_open(state)
	game._sync_pact()
	game.session.arm(30.0, Time.get_ticks_msec())
	await game._wait(0.8)
	_check(game.pact_view.active, "ecranul Pactelor", failures)
	avatar.teleport(_at(-6.0, -6.2))   # rândurile din spate se văd pe deasupra panoului
	var pact_to := _at(4.0, -6.2)
	_check(not game.pact_view.panel.get_global_rect().has_point(game.camera.unproject_position(pact_to)), "ținta e pe lângă panou", failures)
	await _right_click(game, pact_to)
	await game._wait(0.6)
	_check(avatar.mode == "walk", "la Pacte se merge (%s)" % avatar.mode, failures)
	await game._shot("09-pact")
	await _arrive(game)
	_check(_flat(avatar.position, pact_to) < 0.3, "a ajuns, la Pacte (%s → %s)" % [str(avatar.position), str(pact_to)], failures)
	game.act_pact_pick(0)
	await game._wait(1.2)

	# la Târg: liber pe inel, fără să treacă prin unitățile din mijloc
	state.round = 7
	state.opponent = Logic.round_opponent(state)
	Logic.recount_stock(state)
	Logic.market_open(state)
	game._sync_market()
	await game._wait(1.6)
	var view = game.market_view
	_check(view.active, "Târgul e deschis", failures)
	var ring_to := Vector3(view.RIM_R, 0, 0)
	await _right_click(game, ring_to)
	await game._wait(0.3)
	_check(avatar.mode == "walk", "la Târg se merge pe inel (%s)" % avatar.mode, failures)
	var min_r := 99.0
	for i in 28:
		await game._wait(0.12)
		min_r = minf(min_r, Vector2(avatar.position.x, avatar.position.z).length())
		if i == 6:
			await game._shot("10-market-stroll")
	await _arrive(game)
	_check(_flat(avatar.position, ring_to) < 0.3 and min_r >= view.RING_R + view.STAND_R - 0.1, "a ocolit mijlocul (raza minimă %.2f)" % min_r, failures)
	_check(not view.stroll(game._screen_of(view.offers[0].view)), "clic dreapta pe o unitate de la Târg: fără mers", failures)
	var guard := 0
	while state.phase == "market" and guard < 14:
		guard += 1
		game._market_advance()
		await game._wait(0.4)
	await game._wait(1.2)
	_check(not view.active and avatar.can_step.is_valid() and area.contains(Vector2(avatar.position.x, avatar.position.z)), "după Târg, înapoi cu zona de mers (%s)" % str(avatar.position), failures)
	if game.pact_view.active:
		game.act_pact_pick(0)
		await game._wait(1.0)

	# zoom fără urmărire: însoțitorul din afara cadrului vine la un loc vizibil
	avatar.teleport(_at(-9.0, 1.0))
	game.cam_set(game.CAM_NEAR, Vector3(8.0, 0, 1.0))
	await game._wait(0.4)
	_check(not game._in_frame(avatar.position), "însoțitorul e în afara cadrului apropiat", failures)
	var near_to := _at(5.0, 1.0)
	var cam_zoomed: Vector3 = game.camera.global_position
	await _right_click(game, near_to)
	await game._wait(0.6)
	_check(avatar.mode == "walk", "pornește din afara cadrului (%s)" % avatar.mode, failures)
	await _arrive(game)
	_check(_flat(avatar.position, near_to) < 0.3, "ajunge în cadru (%s)" % str(avatar.position), failures)
	_check(game.camera.global_position.is_equal_approx(cam_zoomed), "fără urmărire camera apropiată stă", failures)
	await game._shot("11-zoom")

	# cu urmărirea: camera merge după el
	game.settings.camera_follow = true
	var cam_t0: Vector3 = game.cam_t
	var follow_to := _at(-3.0, 4.0)
	await _right_click(game, follow_to)
	await _arrive(game)
	await game._wait(1.2)
	var want: Vector3 = game._clamp_pan(Vector3(avatar.position.x, 0, avatar.position.z), game.cam_f_goal)
	_check(game.cam_t.distance_to(want) < 0.5 and game.cam_t.distance_to(cam_t0) > 1.0, "camera merge după însoțitor (%s / %s)" % [str(game.cam_t), str(want)], failures)
	await game._shot("12-follow")
	game.settings.camera_follow = false
	game.cam_reset(true)

	# la marginea cadrului se oprește
	avatar.can_step = func(p: Vector3) -> bool: return p.x < -2.0
	avatar.teleport(_at(-4.0, 8.4))
	avatar.walk_to(_at(0.0, 8.4), [_at(0.0, 8.4)])
	await game._wait(1.0)
	_check(avatar.stopped_at_edge > 0 and avatar.mode == "idle" and avatar.position.x < -1.9, "se oprește la margine (%s)" % str(avatar.position), failures)
	for f in failures:
		push_error("COMPANION_WALK %s" % f)
	if failures.is_empty():
		print("COMPANION_WALK OK")
	game.get_tree().quit(0 if failures.is_empty() else 1)
