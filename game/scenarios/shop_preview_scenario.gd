extends RefCounted
## Probă cu intrări reale ale interfeței și două cheltuieli din aceeași stare.

const Logic := preload("res://scripts/game_logic.gd")


static func run(game: Node) -> void:
	var start: Dictionary = game.state.duplicate(true)
	var ok := true
	await game._wait(1.9)
	var viewport_rect: Rect2 = game.get_viewport().get_visible_rect()
	await game._right_click(game._center(game.cards[0].select))   # L3: clicul dreapta inspectează, clicul cumpără
	var opened: bool = game.offer_panel.visible and game.offer_slot == 0
	ok = ok and opened and game.state == start
	await game._send_motion(game._center(game.level_label))   # L3: caseta cu cotele apare la hover pe nivel
	await game._wait(0.3)
	ok = ok and game.xp_preview.visible and viewport_rect.encloses(game.offer_panel.get_global_rect()) \
		and viewport_rect.encloses(game.xp_preview.get_global_rect()) \
		and not game.offer_panel.get_global_rect().intersects(game.xp_preview.get_global_rect())
	await game._shot("alegere")
	await game._key(KEY_ESCAPE)
	ok = ok and not game.offer_panel.visible
	await game._key(KEY_TAB)
	ok = ok and game.get_viewport().gui_get_focus_owner() == game.cards[0].btn and game.state == start
	await game._key(KEY_ESCAPE)

	await game._key(KEY_F)
	await game._key(KEY_F)
	var leveled: Dictionary = game.state.duplicate(true)
	ok = ok and leveled.gold == 0 and leveled.level == 4 and leveled.shop == start.shop

	game.state = start.duplicate(true)
	game._refresh_ui()
	for i in 4:
		await game._key(KEY_D)
	var rerolled: Dictionary = game.state.duplicate(true)
	ok = ok and rerolled.gold == 0 and rerolled.level == 3 and rerolled.xp == 0 and rerolled.shop != start.shop
	print("SHOP CHOICE ", JSON.stringify({
		"start": {"gold": start.gold, "shop": start.shop},
		"xp": {"gold": leveled.gold, "level": leveled.level, "xp": leveled.xp, "shop": leveled.shop},
		"reroll": {"gold": rerolled.gold, "level": rerolled.level, "shop": rerolled.shop},
	}))
	game.state = start.duplicate(true)
	game.state.bench[0] = Logic.make_unit(game.state, "coralici")
	for i in range(1, game.state.bench.size()):
		game.state.bench[i] = Logic.make_unit(game.state, "musciel" if i % 2 else "strigafulg")
	Logic.recount_stock(game.state)
	game._sync_units(false)
	game._refresh_ui()
	await game._right_click(game._center(game.cards[4].select))
	ok = ok and game.cards[4].btn.disabled and game.offer_slot == 4
	await game._right_click(game._center(game.cards[0].select))
	ok = ok and not game.cards[0].btn.disabled and game.offer_slot == 0
	await game._send_motion(Vector2(15, 415))
	await game._wait(1.4)
	ok = ok and game.cards[0].select.get_global_rect().encloses(game.cards[0].badge.get_global_rect()) \
		and game.cards[4].select.get_global_rect().encloses(game.cards[4].why.get_global_rect())
	await game._shot("evolutie")
	await game._click(game._center(game.cards[0].btn))
	ok = ok and game.state.board.any(func(u): return u != null and u.line == "coralici" and u.rank == 1) \
		and not game.offer_panel.visible
	await game._key(KEY_TAB)
	ok = ok and game.get_viewport().gui_get_focus_owner() == game.cards[1].btn
	game.state.level = Logic.rules.maximumLevel
	game._refresh_ui()
	await game._key(KEY_F)
	ok = ok and game.btn_xp.disabled and game.state.gold == 7 and game.xp_forecast.get_parsed_text() != ""
	print("SHOP PREVIEW ", "OK" if ok else "FAIL")
	game.get_tree().quit(0 if ok else 1)
