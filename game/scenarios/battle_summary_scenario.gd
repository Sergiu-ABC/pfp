extends RefCounted
## Comparație în scena reală. Schimbăm doar hexagonul lui Bursucel.

const Logic := preload("res://scripts/game_logic.gd")


static func run(game: Node) -> void:
	game.state.board.fill(null)
	game.state.bench.fill(null)
	game.state.board[17] = Logic.make_unit(game.state, "coralici")
	game.state.board[24] = Logic.make_unit(game.state, "bursucel")
	Logic.recount_stock(game.state)
	var start: Dictionary = game.state.duplicate(true)
	var away := [{"unit": {"id": "target", "line": "spinoc", "rank": 0, "item": null}, "slot": 3}]
	var runs := []
	var ok := true
	for slot in [24, 10]:
		game.state = start.duplicate(true)
		if slot != 24:
			ok = Logic.move(game.state, start.board[24].id, "board", slot).ok and ok
		game.toast_until = 0.0
		game._sync_units(false)
		game._refresh_ui()
		await game._wait(0.3)
		game.act_fight(away)
		await game._key(KEY_S)
		var battle: Dictionary = game.state.battle
		var panel_height: float = game.result_panel.size.y
		await game._click(game._center(game.btn_summary))
		await game._send_motion(Vector2(15, 420))
		await game._wait(1.3)
		var result_rect: Rect2 = game.result_panel.get_global_rect()
		var continue_rect: Rect2 = game.btn_continue.get_global_rect()
		var fits: bool = game.summary_box.visible and game.result_text.is_visible_in_tree() \
			and game.btn_continue.is_visible_in_tree() and not game.btn_continue.disabled \
			and result_rect.encloses(continue_rect) and game.get_viewport().get_visible_rect().encloses(result_rect)
		ok = ok and fits
		if not fits:
			print("LAYOUT FAIL ", result_rect, " ", continue_rect, " ", game.get_viewport().get_visible_rect())
		await game._shot("r%d" % (runs.size() + 1))
		runs.append({"actors": battle.actors, "events": battle.events, "summary": game.battle_summary})
		await game._click(game._center(game.btn_summary))
		await game._wait(0.1)
		var collapsed: bool = not game.summary_box.visible and is_equal_approx(game.result_panel.size.y, panel_height)
		ok = ok and collapsed
		if not collapsed:
			print("COLLAPSE FAIL ", game.result_panel.size.y, " vs ", panel_height)
		await game._click(game._center(game.btn_continue))
		ok = ok and game.state.phase == "planning"

	var first_diff := []
	var a: Array = runs[0].events
	var b: Array = runs[1].events
	for i in mini(a.size(), b.size()):
		if a[i] != b[i]:
			first_diff = [a[i], b[i]]
			break
	var expected := [
		{"from": 45, "id": start.board[17].id, "t": 1, "to": 37, "type": "move"},
		{"from": 38, "id": start.board[24].id, "t": 1, "to": 31, "type": "move"},
	]
	ok = ok and first_diff == expected
	print("POSITIONS ", JSON.stringify(runs.map(func(r): return r.actors.map(func(u):
		return {"id": u.id, "name": u.name, "tile": u.tile}))))
	print("FIRST DIFF ", JSON.stringify(first_diff))
	print("SUMMARIES ", JSON.stringify(runs.map(func(r): return r.summary)))
	print("BATTLE SUMMARY ", "OK" if ok else "FAIL")
	game.get_tree().quit(0 if ok else 1)
