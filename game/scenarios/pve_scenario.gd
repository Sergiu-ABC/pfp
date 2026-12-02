extends RefCounted
## Rulare în fereastră (pasul A5): --resolution 1366x768 -- --scenario=pve --set=v1 --lang=en|ro --shots=<folder> --tag=<t>
## Etapa 1 a profilului v1: Târgul de deschidere (costul 1), cronologia cu trei runde cu monștri și pălăria din lista de
## jucători, lupta de la 1-1 cu doi Jeleuși, fișa unui monstru („Monstru · nu se cumpără”), rezultatul fără PV pierdute
## și fără venit, apoi runda 4-6 cu Bătrânul Ciupercar și prada.
## A6: globurile de pradă cad pe tablă; clicul dreapta pe un glob trimite însoțitorul, care îl culege la sosire (aurul,
## componenta sau unitatea), iar la Continuă se culeg singure cele rămase. Vizita la un rival cu monștrii: își culege
## globurile din cod.

const Logic := preload("res://scripts/game_logic.gd")


static func _check(condition: bool, message: String, failures: Array[String]) -> void:
	if not condition:
		failures.append(message)


static func _round_of(label: String) -> int:
	for r in range(1, Logic.MAX_ROUNDS):
		if Logic.contest_round(r).label == label:
			return r
	return -1


static func _wait_result(game: Node, limit := 40.0) -> void:
	var t := 0.0
	while game.state.phase == "combat" and t < limit:
		await game._wait(0.25)
		t += 0.25
	await game._wait(0.8)


## A6: clic dreapta (eveniment real) pe globul `o` și așteaptă până îl culege însoțitorul.
static func _pick_by_click(game: Node, o: Dictionary, limit := 8.0) -> bool:
	var index := int(o.index)
	var p: Vector2 = game.camera.unproject_position(o.node.position)
	await game._send_button(p, true, MOUSE_BUTTON_RIGHT)
	await game._send_button(p, false, MOUSE_BUTTON_RIGHT)
	var t := 0.0
	while t < limit and not bool(game.state.loot[index].get("taken", false)):
		await game._wait(0.2)
		t += 0.2
	return bool(game.state.loot[index].get("taken", false))


static func _wait_orbs_landed(game: Node) -> void:
	var t := 0.0
	while t < 4.0 and game.loot_orbs.live(false).any(func(o): return o.state == "fall"):
		await game._wait(0.1)
		t += 0.1


static func run(game: Node) -> void:
	var failures: Array[String] = []
	if not Logic.v1_active:
		push_error("PVE cere --set=v1.")
		game.get_tree().quit(1)
		return
	game.args["timer"] = "0"
	await game._wait(1.5)
	var state: Dictionary = game.state
	_check(state.round == 1 and state.level == 1 and state.gold == 2 and Logic.owned(state).is_empty(), "1-1: nivel 1, 2 aur, masa goală", failures)
	# Târgul de deschidere: unități de cost 1, fiecare cu o componentă.
	_check(game.session.open_start_if_due(), "partida începe cu Târgul de deschidere", failures)
	game._sync_market()
	await game._wait(1.5)
	_check(state.phase == "market" and state.market.offers.all(func(o): return int(Logic.species[o.line].cost) == 1), "Târgul are doar costul 1", failures)
	await game._shot("1-opening-market")
	var guard := 0
	while state.get("market") != null and guard < 20:
		guard += 1
		var m: Dictionary = state.market
		if int(m.window) >= 0 and Logic.market_window_ids(state, int(m.window)).has(0) and not m.picks.has(0):
			game.session.intent("market_pick", {"index": Logic.market_free(state)[0]})
		game.session.market_step()
	game._sync_market()
	await game._wait(0.8)
	var mine: Array = Logic.owned(state)
	_check(mine.size() == 1 and state.bag.size() == 1, "unitatea și componenta Târgului", failures)
	if not mine.is_empty():
		game.session.intent("move", {"id": mine[0].unit.id, "zone": "board", "slot": 3})
	game._sync_units(false)
	game._refresh_ui()
	await game._wait(0.8)
	var kinds: Array = game.timeline_rounds().map(func(r): return r.kind)
	_check(kinds == ["pve", "pve", "pve"], "cronologia: trei runde cu monștri (%s)" % str(kinds), failures)
	var caps := 0
	for row in game.players_box.get_children():
		caps += int(row.find_child("Monsters", true, false) != null)
	_check(caps == state.players.size(), "pălăria monștrilor pe fiecare jucător (%d)" % caps, failures)
	await game._shot("2-planning-1-1")
	# 1-1: doi Jeleuși.
	game.act_fight()
	await game._wait(2.2)
	var monsters: Array = game.fighters.values().filter(func(v): return Logic.is_monster(String(v.get("line", ""))))
	_check(monsters.size() == 2 and monsters.all(func(v): return v.line == "jeleus"), "1-1: doi Jeleuși pe tablă (%d)" % monsters.size(), failures)
	await game._shot("3-battle-1-1")
	if not monsters.is_empty():
		game.sheet_pin = monsters[0]
		await game._wait(0.8)
		_check(game.tooltip.visible and game.unit_sheet.foot.text == game.tr("Monstru · nu se cumpără"), "fișa monstrului", failures)
		_check(not game.unit_sheet.syn.visible, "fișa monstrului nu are sinergii", failures)
		await game._shot("4-monster-sheet")
		game.sheet_pin = null
	await _wait_result(game)
	_check(state.phase == "result" and state.choice == null, "rezultatul fără alegerea 1 din 3", failures)
	_check(int(state.result.homeDamage) == 0 and int(state.result.income.total) == 0, "etapa 1: fără PV pierdute și fără venit", failures)
	_check(game.result_text.text.contains(game.tr("Etapa 1: fără venit de rundă.")), "textul rezultatului", failures)
	await game._shot("5-result-1-1")
	await _wait_orbs_landed(game)
	var loot11: Array = state.get("loot", [])
	_check(game.loot_orbs.live(false).size() == Logic.loot_left(state).size(), "1-1: un glob pe ecran pentru fiecare glob necules (%d)" % loot11.size(), failures)
	# 4-6: Bătrânul Ciupercar și componenta din pradă.
	game.result_panel.visible = false
	for v in game.fighters.values():
		v.root.queue_free()
	game.fighters.clear()
	game.playback = null
	state.round = _round_of("4-6")
	state.phase = "planning"
	state.result = null
	state.battle = null
	state.level = 7
	state.gold = 30
	state.opponent = Logic.round_opponent(state)
	state.board.fill(null)
	state.bench.fill(null)
	var lines := ["coralici", "jaralus", "musciel", "strigafulg", "coifel", "spumel", "lorel"]
	var slots := [3, 2, 4, 1, 5, 17, 18]
	for i in lines.size():
		var u: Dictionary = Logic.make_unit(state, lines[i])
		u.rank = 1
		state.board[slots[i]] = u
	Logic.recount_stock(state)
	game._sync_units(false)
	game._refresh_ui()
	await game._wait(0.8)
	game.act_fight()
	await game._wait(2.5)
	var big: Array = game.fighters.values().filter(func(v): return String(v.get("line", "")) == "ciupercar")
	_check(big.size() == 1, "4-6: Bătrânul Ciupercar pe tablă", failures)
	_check(state.get("loot", []).any(func(o): return o.orb == "dew"), "4-6: prada are cel puțin o componentă", failures)
	await game._shot("6-battle-4-6")
	# A6: vizita la un bot cu monștrii; la sfârșitul luptei lui, însoțitorul lui își culege globurile, din cod
	var rival := -1
	for id in state.seats:
		if state.players[id].hp > 0 and not state.seats[id].get("loot", []).is_empty():
			rival = int(id)
			break
	var rival_opened := -1
	if rival > 0:
		var opened_before: int = game.loot_orbs.opened
		game._watch_player(rival)
		var tw := 0.0
		var dropped := false
		while game.watch != null and tw < 50.0:
			if game.loot_orbs.live(true).size() > 0 and not dropped:
				dropped = true
				await game._wait(1.0)
				await game._shot("6b-rival-orbs-4-6")
			await game._wait(0.25)
			tw += 0.25
		rival_opened = game.loot_orbs.opened - opened_before
		_check(dropped, "vizita: globurile rivalului (loc %d) cad la sfârșitul luptei lui" % rival, failures)
		_check(rival_opened > 0, "vizita: însoțitorul rivalului își culege globurile (%d)" % rival_opened, failures)
	await _wait_result(game, 60.0)
	_check(state.phase == "result" and state.choice == null, "4-6: fără alegere", failures)
	_check(game.result_text.text.contains(game.tr("Pradă: %d globuri pe tablă. Clic dreapta pe un glob: însoțitorul îl culege. Restul se culeg la Continuă.").split("%d")[0]), "rezultatul arată prada", failures)
	await game._wait(0.15)
	await game._shot("7-orbs-falling-4-6")
	await _wait_orbs_landed(game)
	game.result_panel.visible = false   # captura globurilor fără panou; clicul dreapta merge oricum
	var shown: Array = game.loot_orbs.live(false)
	_check(state.battle.winner == "home" and shown.size() == state.loot.size() and shown.size() >= 3, "4-6 câștigată: toate globurile pe tablă (%d)" % shown.size(), failures)
	_check(shown.all(func(o): return Logic.distance(int(o.tile), int(state.loot[int(o.index)].tile)) <= 4), "globurile cad pe hexagoanele monștrilor și se rostogolesc pe cel mai apropiat loc liber", failures)
	await game._shot("8-orbs-on-board-4-6")
	# clic dreapta pe un glob de lut: însoțitorul merge acolo și îl culege
	var clay: Array = shown.filter(func(o): return o.orb.orb == "clay")
	var gold_before: int = state.gold
	if not clay.is_empty():
		var picked: bool = await _pick_by_click(game, clay[0])
		_check(picked, "clic dreapta pe glob: însoțitorul l-a cules", failures)
		_check(state.gold == gold_before + int(clay[0].orb.gold), "aurul din glob (+%d)" % int(clay[0].orb.gold), failures)
		_check(game.loot_orbs.opened >= 1 and game.vfx.counts.get("orb_open", 0) >= 1, "globul s-a deschis cu efect", failures)
		await game._wait(0.1)
		await game._shot("9-orb-opened-4-6")
	_check(game.session.intent("collect_orb", {"index": int(clay[0].index) if not clay.is_empty() else 0}).ok == false, "același glob nu se culege de două ori", failures)
	game.result_panel.visible = true
	var bag_before: int = state.bag.size()
	var dew_left := 0
	for i in Logic.loot_left(state):
		dew_left += 1 if state.loot[i].kind == "component" else 0
	await game._shot("10-result-after-pick-4-6")
	game.act_continue()
	await game._wait(0.8)
	_check(state.bag.size() == bag_before + dew_left, "globurile rămase se culeg la Continuă (%d componente)" % dew_left, failures)
	_check(not state.has("loot") and game.loot_orbs.live(false).is_empty(), "la Continuă nu mai rămâne niciun glob", failures)
	await game._shot("11-after-continue")
	for failure in failures:
		push_error("PVE %s" % failure)
	print("PVE ", "OK" if failures.is_empty() else "FAIL")
	game.get_tree().quit(0 if failures.is_empty() else 1)
