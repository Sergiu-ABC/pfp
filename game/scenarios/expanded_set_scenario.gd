extends RefCounted
## Rulare în fereastră: --resolution 1366x768 -- --scenario=expanded-set --lang=en|ro --shots=<folder>

const Logic := preload("res://scripts/game_logic.gd")
const Loc := preload("res://scripts/loc.gd")
const FAMILIES := ["morisca", "musetel", "iacel", "cuptoras", "cerbunar", "leviaval"]


static func _check(condition: bool, message: String, failures: Array[String]) -> void:
	if not condition:
		failures.append(message)


static func _check_layout(game: Node, failures: Array[String]) -> void:
	var viewport: Rect2 = game.get_viewport().get_visible_rect()
	var panel: Rect2 = game.shop_panel.get_global_rect()
	_check(viewport.encloses(panel), "shop %s fits viewport %s" % [panel, viewport], failures)
	for button in [game.btn_xp, game.btn_reroll, game.btn_lock, game.btn_fight]:
		_check(panel.encloses(button.get_global_rect()), "%s fits the shop" % button.text, failures)
	for card in game.cards:
		_check(panel.encloses(card.btn.get_global_rect()), "buy button fits the shop", failures)
		var outline: Rect2 = card.select.get_global_rect()
		for label in [card.name, card.sub, card.role, card.price, card.rarity, card.why, card.badge]:
			if label.visible:
				_check(outline.encloses(label.get_global_rect()), "%s fits its card" % label.text, failures)
	_check(not game.xp_preview.visible or viewport.encloses(game.xp_preview.get_global_rect()), "XP preview fits the viewport", failures)
	if game.offer_panel.visible:
		var offer: Rect2 = game.offer_panel.get_global_rect()
		_check(viewport.encloses(offer) and (not game.xp_preview.visible or not offer.intersects(game.xp_preview.get_global_rect())), "offer inspector fits beside the preview", failures)
		_check(not offer.intersects(panel), "offer inspector leaves the shop accessible", failures)


static func run(game: Node) -> void:
	var failures: Array[String] = []
	if Logic.rules.shopOdds["3"].size() != 5 or not FAMILIES.all(func(line): return Logic.species.has(line)):
		push_error("EXPANDED SET requires --set=expanded.")
		game.get_tree().quit(1)
		return
	await game._wait(1.9)
	_check(game.model_errors.is_empty(), "all new model entries and clips validate", failures)
	_check(game.odds_label.text.contains("3: 0% · 4: 0% · 5: 0%"), "level 3 includes zero odds", failures)
	for line in FAMILIES:
		var species: Dictionary = Logic.species[line]
		for name in species.names + species.moves:
			_check(Loc.table.has(name), "English translation for %s" % name, failures)
		_check(Loc.table.has(Logic.abilities[species.effect].description), "English ability effect for %s" % line, failures)

	game.state.level = 7
	game.state.xp = int(Logic.rules.levelXp["7"]) - int(Logic.rules.xpPurchase)
	game.state.gold = 20
	game._refresh_ui()
	await game._send_motion(Vector2(15, 415))
	_check(game.odds_label.text.contains("4: 8% · 5: 0%"), "level 7 current odds", failures)
	_check(game.xp_forecast.get_parsed_text().contains("4: 15% · 5: 3%"), "level 8 forecast odds", failures)
	_check_layout(game, failures)
	await game._shot("xp-7-to-8")
	var shop_before: Array = game.state.shop.duplicate()
	await game._key(KEY_F)
	_check(game.state.level == 8 and game.state.gold == 20 - Logic.rules.xpCost
		and game.state.shop == shop_before, "XP shortcut levels up and preserves existing offers", failures)
	_check(game.odds_label.text.contains("4: 15% · 5: 3%"), "level 8 current odds", failures)
	_check(game.xp_forecast.get_parsed_text().contains("4: 21% · 5: 8%"), "level 9 forecast odds", failures)
	await game._wait(1.8)

	# Ofertele rare apar simultan pentru captură; stocul și achizițiile rămân cele din motor.
	game.state.shop = ["iacel", "cuptoras", "cerbunar", "leviaval", "musetel"]
	Logic.recount_stock(game.state)
	game._refresh_ui()
	await game._right_click(game._center(game.cards[2].select))
	await game._send_motion(Vector2(15, 415))
	var epic := "Epic" if Loc.lang == "en" else "Epică"
	var legendary := "Legendary" if Loc.lang == "en" else "Legendară"
	_check(game.cards[0].rarity.text == epic and game.cards[2].rarity.text == legendary, "rarity labels on cards", failures)
	_check(game.offer_slot == 2 and game.offer_title.text.contains(legendary)
		and game.offer_stats.text.contains("12%") and game.offer_stats.text.contains("1 hex"),
		"legendary inspector includes rarity and shield details", failures)
	_check_layout(game, failures)
	await game._shot("offers")
	await game._right_click(game._center(game.cards[0].select))
	_check(game.offer_slot == 0 and game.offer_title.text.contains(epic), "epic inspector opens by click", failures)
	await game._key(KEY_ESCAPE)
	_check(not game.offer_panel.visible, "Escape closes the offer inspector", failures)
	var gold: int = game.state.gold
	await game._click(game._center(game.cards[2].btn))
	_check(game.state.shop[2] == null and game.state.gold == gold - 5
		and game.state.bench.any(func(unit): return unit != null and unit.line == "cerbunar"), "legendary purchase", failures)

	game.state.level = Logic.rules.maximumLevel
	game.state.board.fill(null)
	game.state.bench.fill(null)
	for rank in 2:
		var column := 0
		for line in FAMILIES:
			var unit := Logic.make_unit(game.state, line)
			unit.rank = rank
			if rank == 0:
				game.state.board[column] = unit
			else:
				game.state.bench[column + 2] = unit
			column += 1
	Logic.recount_stock(game.state)
	game._sync_units(false)
	game._refresh_ui()
	await game._send_motion(Vector2(15, 415))
	await game._wait(1.7)
	_check(game.btn_xp.disabled and game.odds_label.text != ""
		and game.xp_forecast.get_parsed_text().contains("4: 21% · 5: 8%"), "max level keeps odds visible and disables XP", failures)
	for line in FAMILIES:
		for key in Logic.species[line].forms:
			var spawned: bool = game.views.values().any(func(view): return (
				view.key == key and view.anim != null and not view.meshes.is_empty()))
			_check(spawned, "spawned an animated model for %s" % key, failures)
	_check_layout(game, failures)
	await game._shot("max-level")

	game.state.gold = 0
	game._refresh_ui()
	await game._send_motion(Vector2(15, 415))
	_check(game.econ_reason.text != "" and game.btn_xp.tooltip_text != "" and game.cards[0].btn.disabled,
		"unaffordable offers and odds stay visible together", failures)
	_check_layout(game, failures)

	for failure in failures:
		push_error("EXPANDED SET %s" % failure)
	print("EXPANDED SET ", "OK" if failures.is_empty() else "FAIL")
	game.get_tree().quit(0 if failures.is_empty() else 1)
