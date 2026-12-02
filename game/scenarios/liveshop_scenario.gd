extends RefCounted
## Rulare în fereastră (pasul T9): --resolution 1366x768 -- --scenario=liveshop --lang=en|ro --shots=<folder> --tag=<t>
## Magazinul în luptă, prin intrările interfeței: cumpărare (în bancă), reroll, XP, refuzul plasării pe tablă,
## evoluția amânată până la sfârșitul luptei. Verifică și că magazinul nu acoperă lupta mai mult decât în pregătire.

const Logic := preload("res://scripts/game_logic.gd")
const Loc := preload("res://scripts/loc.gd")


static func _check(condition: bool, message: String, failures: Array[String]) -> void:
	if not condition:
		failures.append(message)


static func run(game: Node) -> void:
	var failures: Array[String] = []
	if not Logic.live_shop():
		push_error("LIVESHOP cere --set=v1.")
		game.get_tree().quit(1)
		return
	game.args["timer"] = "0"
	await game._wait(1.5)
	var state: Dictionary = game.state
	var slot: int = Logic.side_size - game.cols + 2
	state.board.fill(null)
	state.bench.fill(null)
	state.board[slot] = Logic.make_unit(state, "coralici")
	state.board[slot - 1] = Logic.make_unit(state, "jaralus")
	state.bench[0] = Logic.make_unit(state, "coralici")
	state.gold = 30
	Logic.release_offers(state)
	state.shop = ["coralici", "musciel", "jaralus", "musciel", "strigafulg"]
	Logic.recount_stock(state)
	game._sync_units(false)
	game._refresh_ui()
	await game._wait(0.6)
	var shop_rect: Rect2 = game.shop_panel.get_global_rect()
	await game._key(KEY_SPACE)
	await game._wait(1.4)
	_check(state.phase == "combat" and game._live_combat(), "lupta a pornit cu magazinul deschis (%s)" % state.phase, failures)
	# Azi, în luptă, rândul de sub butoane spune „doar în pregătire”; T9 pune acolo o indicație cel mult la fel de lungă.
	var fight_rect: Rect2 = game.shop_panel.get_global_rect()
	var line_h: float = game.econ_reason.get_combined_minimum_size().y + 8.0
	_check(fight_rect.size.x <= shop_rect.size.x and fight_rect.size.y <= shop_rect.size.y + line_h,
		"magazinul nu acoperă lupta mai mult decât azi (%s / pregătire %s)" % [str(fight_rect), str(shop_rect)], failures)
	var font: Font = game.econ_reason.get_theme_font("font")
	var fs: int = game.econ_reason.get_theme_font_size("font_size")
	var old := TranslationServer.translate("Magazin, XP și reroll: doar în pregătire")
	_check(font.get_string_size(game.econ_reason.text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x <= font.get_string_size(old, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x + 0.5,
		"indicația din luptă nu e mai lungă decât „doar în pregătire” (%s)" % game.econ_reason.text, failures)
	_check(not game.cards[1].btn.disabled, "butonul de cumpărare e activ în luptă", failures)
	var board_before := JSON.stringify(state.board)
	var gold0: int = state.gold
	await game._click(game._center(game.cards[1].btn))   # Mușchiel: în bancă
	await game._click(game._center(game.cards[0].btn))   # a treia Coralici: așteaptă sfârșitul luptei
	_check(state.bench.any(func(u): return u != null and u.line == "musciel"), "Mușchiel a intrat în bancă", failures)
	_check(state.bench.filter(func(u): return u != null and u.line == "coralici").size() == 2, "Coralici așteaptă în bancă", failures)
	await game._shot("1-bought")
	await game._key(KEY_F)
	await game._key(KEY_D)
	_check(state.gold == gold0 - 1 - 1 - int(Logic.rules.xpCost) - int(Logic.rules.rerollCost), "aurul scade cu cumpărarea, XP și reroll (%d → %d)" % [gold0, state.gold], failures)
	# O plasare pe tablă, prin clic pe unitatea din bancă și pe un hexagon liber: refuzată.
	var bench_view = null
	for v in game.views.values():
		if v.zone == "bench" and v.unit.line == "musciel":
			bench_view = v
	if bench_view != null:
		await game._click(game._screen_of(bench_view))
		_check(is_same(game.selected, bench_view), "clicul alege unitatea din bancă în luptă", failures)
		await game._click(game.camera.unproject_position(game.tile_pos(Logic.side_size + slot + 1)))
		_check(game.toast.text == TranslationServer.translate("Tabla nu se schimbă în timpul luptei.") or game.toast.text == Loc.msg("Tabla nu se schimbă în timpul luptei."),
			"plasarea pe tablă e refuzată cu mesaj (%s)" % game.toast.text, failures)
	_check(bench_view != null, "Mușchiel are o vedere în bancă", failures)
	_check(JSON.stringify(state.board) == board_before, "tabla rămâne cea din luptă", failures)
	await game._shot("2-board-locked")
	await game._key(KEY_ESCAPE)
	# L2: obiectele se trag și în luptă, dar doar pe unitățile din bancă; tabla refuză.
	state.bag = ["ac", "scoica"]
	game._refresh_ui()
	await game._wait(0.3)
	var on_board = null
	for v in game.views.values():
		if v.zone == "board":
			on_board = v
	if on_board != null:
		await game._drag(game._center(game.items_box.get_child(0)), game._screen_of(on_board))
		_check(state.bag.size() == 2 and (game.toast.text == TranslationServer.translate("Tabla nu se schimbă în timpul luptei.") or game.toast.text == Loc.msg("Tabla nu se schimbă în timpul luptei.")), "obiectul tras pe tablă în luptă e refuzat (%s)" % game.toast.text, failures)
	if bench_view != null:
		await game._drag(game._center(game.items_box.get_child(0)), game._screen_of(bench_view), false)
		await game._wait(0.2)
		await game._shot("2b-item-drag")
		await game._send_button(game._screen_of(bench_view), false)
		await game._wait(0.3)
		_check(state.bag == ["scoica"] and Logic.unit_items(bench_view.unit) == ["ac"], "obiectul tras pe bancă în luptă e echipat (%s)" % str(Logic.unit_items(bench_view.unit)), failures)
	_check(JSON.stringify(state.board) == board_before, "tabla rămâne cea din luptă după obiecte", failures)
	await game._key(KEY_S)   # sare la sfârșitul luptei
	await game._wait(1.8)
	_check(state.phase == "result", "lupta s-a încheiat (%s)" % state.phase, failures)
	_check(int(state.board[slot].rank) == 1, "evoluția amânată s-a făcut pe tablă", failures)
	_check(game.btn_reroll.disabled, "în rezultat magazinul e închis", failures)
	await game._shot("3-evolved")
	for failure in failures:
		push_error("LIVESHOP %s" % failure)
	print("LIVESHOP ", "OK" if failures.is_empty() else "FAIL")
	game.get_tree().quit(0 if failures.is_empty() else 1)
