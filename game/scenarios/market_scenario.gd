extends RefCounted
## Rulare în fereastră (pasul T3): --resolution 1280x720 -- --scenario=market --lang=en|ro --shots=<folder> --tag=<t>
## Târgul: camera pe cerc, previzualizarea, fereastra ta cu clic pe o unitate, alegerile celorlalți, închiderea și
## tranziția înapoi la tablă. Ceasul îl conduce scenariul (`_market_advance`), nu cronometrul real.

const Logic := preload("res://scripts/game_logic.gd")


static func _check(condition: bool, message: String, failures: Array[String]) -> void:
	if not condition:
		failures.append(message)


static func run(game: Node) -> void:
	var failures: Array[String] = []
	if not Logic.v1_active:
		push_error("MARKET cere --set=v1.")
		game.get_tree().quit(1)
		return
	game.args["timer"] = "0"
	await game._wait(1.5)
	var viewport: Rect2 = game.get_viewport().get_visible_rect()
	var state: Dictionary = game.state
	# 3-1: jucătorul are cel mai puțin PV, deci alege primul; ceilalți în ordinea PV-ului.
	state.round = 7
	state.opponent = Logic.round_opponent(state)
	state.players[0].hp = 40
	for i in range(1, state.players.size()):
		state.players[i].hp = 45 + 7 * i
	state.bag = ["ac"]
	Logic.recount_stock(state)
	var stock_before: Dictionary = state.pool.duplicate()
	Logic.market_open(state)
	_check(state.phase == "market" and state.market.offers.size() == state.players.size() + 1, "oferta are %d unități (%d)" % [state.players.size() + 1, state.market.offers.size()], failures)
	_check(Logic.stock_balanced(state), "stocul comun e echilibrat cu oferta pe masă", failures)
	game._sync_market()
	await game._wait(1.6)
	var view = game.market_view
	_check(view.active, "interfața a intrat în Târg", failures)
	_check(view.offers.size() == state.market.offers.size(), "pe cerc stau %d unități" % view.offers.size(), failures)
	_check(viewport.encloses(view.panel.get_global_rect()), "panoul cu ordinea încape în ecran", failures)
	_check(view.chips.get_child_count() == state.players.size(), "lista are câte un loc pentru fiecare participant (%d)" % view.chips.get_child_count(), failures)
	var frame_ok := true
	for o in view.offers:
		var p: Vector2 = game._screen_of(o.view)
		if not viewport.grow(-6).has_point(p):
			frame_ok = false
	_check(frame_ok, "toate unitățile de pe cerc sunt în ecran", failures)
	await game._shot("1-preview")
	# Sfârșitul previzualizării: se deschide fereastra 1, a ta și a celui de-al doilea.
	game._market_advance()
	await game._wait(0.5)
	_check(int(state.market.window) == 0 and Logic.market_window_ids(state, 0).has(0), "fereastra 1 e a ta", failures)
	var target := 2
	await game._send_motion(game._screen_of(view.offers[target].view))
	await game._wait(0.65)   # L5: fișa H apare după 500 ms de hover
	_check(view.hover_index == target, "cursorul e pe unitatea %d (%d)" % [target + 1, view.hover_index], failures)
	_check(view.detail_label.text.contains(game.tr(Logic.item_def(state.market.offers[target].component).label)), "fișa arată componenta unității (%s)" % view.detail_label.text, failures)
	var sheet_items: Array = []
	for slot in game.tooltip_items.get_children():
		for c in slot.get_children():
			if c is Label:
				sheet_items.append(c.text)
	_check(game.tooltip.visible and sheet_items.has(game.tr(Logic.item_def(state.market.offers[target].component).label)) and not view.detail.visible,
		"L5: fișa H arată unitatea și componenta ei (%s)" % str(sheet_items), failures)
	await game._shot("2-window")
	var line: String = state.market.offers[target].line
	var comp: String = state.market.offers[target].component
	var bench_before: int = state.bench.count(null)
	await game._click(game._screen_of(view.offers[target].view))
	await game._wait(0.5)
	_check(state.market.picks.get(0, -1) == target, "clicul a ales unitatea %d" % (target + 1), failures)
	_check(state.bag.has(comp) and state.bench.count(null) == bench_before - 1, "componenta e în inventar, unitatea în bancă", failures)
	var ok2: Dictionary = Logic.market_pick(state, 0, 0)
	_check(not ok2.ok, "a doua alegere în aceeași fereastră e respinsă (%s)" % ok2.message, failures)
	await game._shot("3-picked")
	# Restul ferestrelor: boții aleg după plan; la sfârșit unitățile nealese se întorc în stoc.
	var guard := 0
	while state.phase == "market" and guard < 12:
		guard += 1
		game._market_advance()
		await game._wait(0.45)
		if guard == 2:
			await game._shot("4-others")
	_check(state.phase == "planning" and state.get("market") == null, "Târgul s-a încheiat, urmează pregătirea (%s)" % state.phase, failures)
	_check(Logic.stock_balanced(state), "stocul comun e echilibrat după alegeri", failures)
	await game._wait(1.0)
	_check(not view.active and view.panel.visible == false, "interfața a ieșit din Târg", failures)
	_check(game.shop_panel.visible, "magazinul e din nou vizibil", failures)
	_check(Logic.owned(state).any(func(e): return e.unit.line == line), "unitatea aleasă apare la jucător", failures)
	await game._shot("5-back")
	for failure in failures:
		push_error("MARKET %s" % failure)
	print("MARKET ", "OK" if failures.is_empty() else "FAIL", " stoc-inainte=", stock_before.size())
	game.get_tree().quit(0 if failures.is_empty() else 1)
