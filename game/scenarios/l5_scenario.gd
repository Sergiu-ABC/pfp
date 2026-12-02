extends RefCounted
## Rulare în fereastră (pasul L5): --resolution 1366x768 -- --scenario=l5 --lang=en|ro --shots=<folder> --tag=<t>
## Elementele de gen, prin intrările interfeței: cronologia și bara de timp (A), dobânda și cotele (F1), cardul care
## dă o stea, copiile lui și previzualizarea sinergiilor (F2, G, C), fișa H (hover, fixată, în luptă), vânzarea prin
## tragere pe magazin (pregătire și luptă, T9), avertismentul de loc liber (F1, B) și graficul de daune (rezultat).

const Logic := preload("res://scripts/game_logic.gd")


static func _check(condition: bool, message: String, failures: Array[String]) -> void:
	if not condition:
		failures.append(message)


static func _arm_clock(game: Node, seconds: float) -> void:
	game.session.deadline = Time.get_ticks_msec() + seconds * 1000.0   # ceasul fazei, ca în partida cronometrată


static func run(game: Node) -> void:
	var failures: Array[String] = []
	if not Logic.v1_active:
		push_error("L5 cere profilul v1.")
		game.get_tree().quit(1)
		return
	await game._wait(1.5)
	var state: Dictionary = game.state
	# Runda 2-3: 2-1 câștigată, 2-2 pierdută; Târgul la 2-4, neutra la 2-6.
	state.round = 3
	state.history = [{"round": 1, "fights": [{"home": 0, "away": 3, "winner": "home"}]},
		{"round": 2, "fights": [{"home": 5, "away": 0, "winner": "home"}]}]
	var slot: int = Logic.side_size - game.cols + 2
	state.board.fill(null)
	state.bench.fill(null)
	state.level = 5
	state.board[slot] = Logic.make_unit(state, "coralici")
	state.board[slot + 1] = Logic.make_unit(state, "jaralus")
	state.board[slot - game.cols] = Logic.make_unit(state, "strigafulg")
	state.bench[0] = Logic.make_unit(state, "coralici")
	state.bench[2] = Logic.make_unit(state, "musciel")
	state.gold = 34
	state.bag = ["ac", "scoica"]
	Logic.release_offers(state)
	state.shop = ["coralici", "zbarnel", "jaralus", "cerbunar", "musciel"]
	Logic.recount_stock(state)
	game._sync_units(false)
	game._refresh_ui()
	_arm_clock(game, 24.0)
	await game._wait(0.8)
	_check(game.timeline.rounds.size() == 6 and game.timeline.rounds[2].current, "cronologia: 6 runde, a treia curentă", failures)
	_check(game.timeline.rounds[0].outcome == "win" and game.timeline.rounds[1].outcome == "loss", "cronologia: câștig, pierdere", failures)
	_check(game.interest_coins.lit == 3, "dobânda: 3 monede la 34 aur (%d)" % game.interest_coins.lit, failures)
	_check(game.free_slot_warning() == 2, "avertismentul: 2 locuri libere cu unități în bancă (%d)" % game.free_slot_warning(), failures)
	# 1. Cardul care dă o stea: rama pulsează, copiile pulsează, sinergiile previzualizate, fișa după 500 ms.
	await game._send_motion(game._center(game.cards[0].btn))
	await game._wait(0.75)
	_check(game.evolving_cards().has(0), "cardul Coralici completează evoluția și pulsează", failures)
	_check(game.card_copies().size() == 2, "cele 2 copii pulsează (%d)" % game.card_copies().size(), failures)
	_check(game.offer_panel.visible and game.offer_title.text.contains(game.tr(Logic.describe({"line": "coralici", "rank": 0}).name)), "fișa cardului după 500 ms de hover", failures)
	await game._shot("1-card-evolutie")
	await game._send_motion(game._center(game.cards[1].btn))
	await game._wait(0.75)
	_check(not game.synergy_panel.growing.is_empty(), "sinergiile cardului nou sunt previzualizate", failures)
	await game._shot("2-card-sinergii")
	# 2. Sfatul nivelului: cotele colorate.
	await game._send_motion(game._center(game.level_label))
	await game._wait(0.4)
	_check(game.xp_preview.visible and game.xp_forecast.get_parsed_text().contains("1: "), "cotele la hover pe nivel", failures)
	await game._shot("3-nivel-cote")
	# 3. Fișa H fixată cu clic dreapta pe o unitate de pe tablă.
	var unit_view: Dictionary = game.views[state.board[slot + 1].id]
	await game._right_click(game._screen_of(unit_view))
	await game._send_motion(Vector2(game.get_viewport().get_visible_rect().size.x * 0.5, 200))
	await game._wait(0.3)
	_check(game.tooltip.visible and game.sheet_pin != null, "fișa fixată rămâne fără hover", failures)
	await game._shot("4-fisa-fixata")
	await game._key(KEY_ESCAPE)
	# 4. Vânzarea prin tragere: zona „Vinde · +N●” peste magazin.
	var bench_view: Dictionary = game.views[state.bench[2].id]
	var price: int = Logic.sell_value(state.bench[2])
	await game._drag(game._screen_of(bench_view), game._center(game.cards[2].btn), false)
	await game._wait(0.3)
	_check(game.sell_zone.visible and game.sell_label.text.contains("+%d" % price), "zona de vânzare cât tragi", failures)
	await game._shot("5-vinde-tragere")
	var gold: int = state.gold
	await game._send_button(game._center(game.cards[2].btn), false)
	await game._wait(0.3)
	_check(state.gold == gold + price and state.bench[2] == null, "eliberarea pe magazin vinde (%d → %d)" % [gold, state.gold], failures)
	# 5. Ultimele 5 s: avertismentul de loc liber apare în B.
	_arm_clock(game, 5.5)
	await game._wait(1.0)
	_check(game.toast.text.contains("2"), "avertismentul în B în ultimele 5 s (%s)" % game.toast.text, failures)
	await game._shot("6-loc-liber")
	game.session.deadline = 0.0
	# 6. Lupta: fișa unei unități și vânzarea din bancă (T9).
	await game._key(KEY_SPACE)
	await game._wait(1.4)
	_check(state.phase == "combat", "lupta a pornit (%s)" % state.phase, failures)
	var fighter = null
	for f in game.fighters.values():
		if f.side == "home" and not f.dead:
			fighter = f
	if fighter != null:
		await game._send_motion(game._screen_of(fighter))
		await game._wait(0.7)
		_check(game.tooltip.visible, "fișa în luptă", failures)
	await game._shot("7-lupta-fisa")
	var bench_unit = null
	for v in game.views.values():
		if v.zone == "bench":
			bench_unit = v
	if bench_unit != null and game._live_combat():
		await game._drag(game._screen_of(bench_unit), game._center(game.cards[3].btn), false)
		await game._wait(0.3)
		_check(game.sell_zone.visible, "zona de vânzare și în luptă, pentru bancă", failures)
		await game._shot("8-lupta-vinde")
		await game._send_button(game._center(game.cards[3].btn), false)
		await game._wait(0.3)
	# 7. Rezultatul: graficul de daune.
	await game._key(KEY_S)
	await game._wait(1.2)
	if game.result_panel.visible:
		await game._click(game._center(game.btn_summary))
		await game._send_motion(Vector2(15, 420))
		await game._wait(0.6)
		_check(game.summary_box.visible and game.summary_teams.home.get_child_count() > 0, "graficul de daune", failures)
		var vp: Rect2 = game.get_viewport().get_visible_rect()
		_check(vp.encloses(game.result_panel.get_global_rect()), "panoul de rezultat încape în ecran", failures)
	else:
		failures.append("panoul de rezultat nu a apărut")
	await game._shot("9-rezultat-daune")
	if failures.is_empty():
		print("L5 OK")
		game.get_tree().quit(0)
	else:
		for f in failures:
			print("L5 FAIL ", f)
		game.get_tree().quit(1)
