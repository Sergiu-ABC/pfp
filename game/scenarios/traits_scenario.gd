extends RefCounted
## Rulare în fereastră (pasul T1): --resolution 1280x720 -- --scenario=traits --lang=en|ro --shots=<folder> --tag=<t>
## Pune pe tablă 4 Canalizatori (treapta 4) și alte sinergii, verifică panoul cu praguri, fișa de hover și panoul rivalului.

const Logic := preload("res://scripts/game_logic.gd")
const BOARD := ["musciel", "strigafulg", "starcel", "morisca", "coralici", "bursucel", "jaralus", "zbarnel"]


static func _check(condition: bool, message: String, failures: Array[String]) -> void:
	if not condition:
		failures.append(message)


static func run(game: Node) -> void:
	var failures: Array[String] = []
	if not Logic.v1_active:
		push_error("TRAITS cere --set=v1.")
		game.get_tree().quit(1)
		return
	game.args["timer"] = "0"
	await game._wait(1.9)
	game.state.level = Logic.rules.maximumLevel
	game.state.board.fill(null)
	game.state.bench.fill(null)
	for i in BOARD.size():
		game.state.board[i] = Logic.make_unit(game.state, BOARD[i])
	Logic.recount_stock(game.state)
	game._sync_units(false)
	game._refresh_ui()
	await game._send_motion(Vector2(640, 90))
	await game._wait(0.6)
	var panel = game.synergy_panel
	var viewport: Rect2 = game.get_viewport().get_visible_rect()
	_check(panel.root.visible and viewport.encloses(panel.root.get_global_rect()), "panoul de sinergii e vizibil și încape", failures)
	for key in ["channeler", "guard", "striker", "val", "fulger"]:
		_check(panel.rows.has(key) or panel.extra.has(key), "rândul %s există (sau e în „+n”)" % key, failures)
	_check(not panel.rows.has("mugur") or panel.rows.mugur != null, "rândurile se numără pe familii", failures)
	_check(panel.root.get_global_rect().end.y <= game.shop_panel.get_global_rect().position.y, "panoul nu acoperă magazinul", failures)
	await game._shot("panel")
	# Hover pe Canalizator: fișa arată cele 6 linii, 4 aprinse și 2 estompate.
	var row: Control = panel.rows.channeler
	await game._send_motion(row.get_global_rect().get_center())
	await game._wait(0.3)
	_check(panel.detail.visible and panel.detail_key == "channeler", "hover deschide fișa Canalizator", failures)
	var lines: Dictionary = panel.detail_lines("channeler")
	_check(lines.size() == 6 and lines.values().count(true) == 4, "fișa: 6 linii, 4 pe tablă", failures)
	var dimmed := 0
	for c in panel.detail_box.get_children():
		if c.name.begins_with("Line_") and c.modulate.a < 0.5:
			dimmed += 1
	_check(dimmed == 2, "două linii estompate în fișă (%d)" % dimmed, failures)
	_check(viewport.encloses(panel.detail.get_global_rect()), "fișa încape în ecran", failures)
	await game._shot("hover")
	await game._send_motion(Vector2(640, 90))
	_check(not panel.detail.visible, "fișa se închide la ieșirea mouse-ului", failures)
	# Rivalul: același panou, cu titlul lui.
	var rival: int = game.state.opponent.id
	await game._click(game._center(game.player_buttons[rival]))
	await game._wait(0.3)
	_check(game.visited_id == rival and panel.root.visible and not panel.rows.is_empty(),
		"panoul arată sinergiile rivalului la inspecție", failures)
	_check(panel.title.text.contains(game.state.players[rival].name), "titlul panoului poartă numele rivalului", failures)
	_check(viewport.encloses(panel.root.get_global_rect()), "panoul rivalului încape", failures)
	await game._shot("rival")
	await game._key(KEY_ESCAPE)
	for failure in failures:
		push_error("TRAITS %s" % failure)
	print("TRAITS ", "OK" if failures.is_empty() else "FAIL")
	game.get_tree().quit(0 if failures.is_empty() else 1)
