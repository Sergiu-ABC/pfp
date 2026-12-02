extends RefCounted
## Arena plutitoare (A0 macheta, A1 arena): --fullscreen -- --scenario=arena [--quality=0|1|2] --settings=<fișier> --shots=<folder> --tag=<t>
## Tabla și banca sunt pline, ca adâncimea să se
## judece cu unități. Trei cadre: zoomul implicit (`_fit_camera`, neschimbat), apropiat (0,55 din distanță, spre colțul
## stâng din față al tablei) și depărtat (1,3 din distanță, cu unghiul coborât de la 55° la 48°), pe zi și pe amurg.
## Cadrele apropiat și depărtat sunt propunerile din docs/ARENA.md („Camera”), nu zoomul din A2.

const Logic := preload("res://scripts/game_logic.gd")
const ZOOMS := [["implicit", 1.0, 55.0], ["apropiat", 0.55, 55.0], ["departat", 1.3, 48.0]]


static func _check(condition: bool, message: String, failures: Array[String]) -> void:
	if not condition:
		failures.append(message)


static func _frame(game: Node, factor: float, pitch: float) -> void:
	game._fit_camera()
	if is_equal_approx(factor, 1.0):
		return
	var target := Vector3(-2.2, 0.4, 3.6) if factor < 1.0 else Vector3(0, -1.2, 1.0)
	var dir := Vector3(0, sin(deg_to_rad(pitch)), cos(deg_to_rad(pitch)))
	game.camera.h_offset = 0.0
	game.camera.v_offset = 0.0
	game.camera.look_at_from_position(target + dir * game.cam_dist * factor, target)


static func run(game: Node) -> void:
	var failures: Array[String] = []
	game.args["timer"] = "0"
	var state: Dictionary = game.state
	var tiles_before: Vector3 = game.tile_pos(0)
	state.board.fill(null)
	state.bench.fill(null)
	for i in 9:
		state.board[[0, 2, 4, 6, 8, 10, 15, 17, 19][i]] = Logic.make_unit(state, Logic.lines[i % Logic.lines.size()])
	for i in 6:
		state.bench[i] = Logic.make_unit(state, Logic.lines[(i + 3) % Logic.lines.size()])
	Logic.recount_stock(state)
	game._sync_units(false)
	game._refresh_ui()
	await game._wait(2.0)
	_check(String(game.arena.get_script().resource_path).ends_with("arena.gd"), "arena plutitoare încărcată", failures)
	_check(game.tile_pos(0).is_equal_approx(tiles_before), "tabla nu s-a mutat", failures)
	game._fit_camera()
	var cam_default: Vector3 = game.camera.global_position
	for v in 2:
		game.arena.forced = v
		game.arena.set_variant(v)
		for z in ZOOMS:
			_frame(game, float(z[1]), float(z[2]))
			await game._wait(0.6)
			await game._shot("%s-%s" % ["zi" if v == 0 else "amurg", z[0]])
	game._fit_camera()
	_check(game.camera.global_position.is_equal_approx(cam_default), "camera implicită revine la cadrul de azi", failures)
	for f in failures:
		push_error("ARENA %s" % f)
	if failures.is_empty():
		print("ARENA OK cam_dist=%.2f" % game.cam_dist)
	game.get_tree().quit(0 if failures.is_empty() else 1)
