extends RefCounted
## Probă în fereastra jocului, prin evenimente de mouse și tastatură.

const Logic := preload("res://scripts/game_logic.gd")
var failures := 0


static func run(game: Node) -> void:
	await new()._run(game)


func _check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
	print(("ok   " if ok else "FAIL ") + message)


func _equal(game: Node, baseline: Dictionary, point: String) -> void:
	var same := JSON.stringify(game.state) == JSON.stringify(baseline)
	_check(same, point)
	if not same:
		for key in baseline:
			if JSON.stringify(game.state.get(key)) != JSON.stringify(baseline[key]):
				print("     diferă: ", key, "  ", JSON.stringify(game.state.get(key)).left(300), "  ≠  ", JSON.stringify(baseline[key]).left(300))


func _run(game: Node) -> void:
	game.args["timer"] = "0"
	game.args["result-timer"] = "0"
	game._arm_phase()
	var baseline := Logic.create(game.state.seed)
	await game._wait(0.25)
	var rival: int = game.state.opponent.id
	await game._click(game._center(game.player_buttons[rival]))
	_check(game.visited_id == rival and not game.shop_panel.visible and not game.inventory_panel.visible,
		"mouse: tabla adversarului, fără magazin sau inventar")
	var entry: Dictionary = Logic.team_of(game.state, game.state.players[rival])[0]
	var tile := Logic.away_tile(entry.slot)
	await game._send_motion(game.camera.unproject_position(game.tile_pos(tile)))
	await game._wait(0.65)   # L5: fișa H apare după 500 ms de hover
	_check(game.hover != null and game.hover.unit.id == entry.unit.id and game.tooltip.visible,
		"mouse: inspectorul găsește unitatea de pe hexagonul rivalului")
	await game._key(KEY_D)
	await game._key(KEY_F)
	await game._key(KEY_E)
	_equal(game, baseline, "magazinul, aurul și formațiile coincid după vizită și tastele de editare")
	await game._key(KEY_ESCAPE)
	_check(game.visited_id == 0 and game.shop_panel.visible, "Escape: revine la tabla proprie")

	# Pornim navigarea fără focus, inclusiv de pe cardurile proprii din magazin.
	await game._click(Vector2(25, 400))
	for i in 24:
		await game._key(KEY_TAB)
		if game.get_viewport().gui_get_focus_owner() == game.player_buttons[rival]:
			break
	_check(game.get_viewport().gui_get_focus_owner() == game.player_buttons[rival], "Tab: ajunge la rândul rivalului")
	await game._key(KEY_ENTER)
	_check(game.visited_id == rival, "Enter: deschide tabla din rândul focalizat")
	await game._click(game._center(game.btn_home))
	_check(game.visited_id == 0 and game.shop_panel.visible, "butonul Înapoi: redeschide magazinul propriu")

	await game._key(KEY_D)
	Logic.reroll(baseline)
	await game._click(game._center(game.player_buttons[rival]))
	await game._key(KEY_SPACE)
	Logic.begin_battle(baseline)
	_check(game.visited_id == 0 and game.state.phase == "combat", "Spațiu în vizită: revine și pornește lupta")
	_equal(game, baseline, "aceeași sămânță și același reroll: stoc, aur, formații și jurnal identice")
	for i in 4:
		await game._key(KEY_S)
		Logic.finish_battle(baseline)
		_equal(game, baseline, "2-%d: rezultat identic" % game.state.round)
		await game._key(KEY_SPACE)
		Logic.advance(baseline)
		_equal(game, baseline, "2-%d: venit și pregătire identice" % game.state.round)
		if i < 3:
			await game._key(KEY_SPACE)
			Logic.begin_battle(baseline)

	rival = game.state.opponent.id
	var team := Logic.team_of(game.state, game.state.players[rival])
	await game._click(game._center(game.player_buttons[rival]))
	_check(game.visited_id == rival and game.rival_views.size() == team.size(),
		"vizita arată toate unitățile publice ale adversarului curent")
	for e in team:
		var v: Dictionary = game.rival_views[Logic.away_tile(e.slot)]
		_check(v.rank == e.unit.rank and v.item == e.unit.item and v.root.position.is_equal_approx(
			game.tile_pos(Logic.away_tile(e.slot))), "rang, obiect și poziție pentru " + Logic.describe(e.unit).name)
	print("VISIT ", JSON.stringify({"stage": game._label(), "rival": game.state.opponent.name,
		"team": team, "home": Logic.deployed(game.state), "stock": game.state.pool,
		"gold": game.state.gold, "shop": game.state.shop}))
	await game._wait(2.6)
	await game._send_motion(Vector2(15, 420))
	game.args["timer"] = "4"
	game._arm_phase()
	game._refresh_phase_label(Time.get_ticks_msec())
	var deadline: float = game.phase_deadline
	await game._shot("tabla-rivalului")
	await game._wait(1.2)
	_check(game.visited_id == rival and game.phase_deadline == deadline and game.phase_seconds_left < 4,
		"cronometru: continuă în timpul vizitei")
	await game._wait(3.0)
	Logic.begin_battle(baseline)
	_check(game.visited_id == 0 and game.rival_views.is_empty() and game.state.phase == "combat"
		and game.shop_panel.visible, "expirare: revine automat și pornește lupta")
	_equal(game, baseline, "lupta pornită prin expirare coincide cu proba fără vizite")
	await game._key(KEY_S)
	Logic.finish_battle(baseline)
	_equal(game, baseline, "rezultatul după expirare coincide cu proba fără vizite")
	game.args["timer"] = "0"
	await game._key(KEY_SPACE)
	Logic.advance(baseline)

	# Eliminare controlată pentru a verifica rândul inert, fără a prelungi proba până la finalul partidei.
	var eliminated := 2
	for st in [game.state, baseline]:
		st.players[eliminated].hp = 0
		st.standings[eliminated] = {"place": 8, "round": st.round - 1}
		Logic.eliminate(st, eliminated)
	game._refresh_ui()
	await game._wait(0.2)
	var row: Control = game.players_box.get_node("Row%d" % eliminated)   # L3: rândul clicabil e `Row<id>`, cu `Player<id>` în el
	await game._click(game._center(row))
	game._visit_player(eliminated)
	_check(game.visited_id == 0 and not game.player_buttons.has(eliminated),
		"rivalul eliminat rămâne în clasament și nu poate fi vizitat")
	await _combat_visit(game, baseline, eliminated)
	game.get_tree().quit(0 if failures == 0 else 1)


## A4: vizita în luptă. Lupta rivalului se redă în direct, sincronizată cu a ta, care merge în fundal; Q/W trec prin
## clasament (fără eliminați), Esc și butonul te întorc, iar când se termină ambele lupte revii singur la rezultat.
## Starea jocului rămâne cea a probei fără vizite.
func _combat_visit(game: Node, baseline: Dictionary, eliminated: int) -> void:
	_equal(game, baseline, "A4: aceeași stare înaintea luptei cu vizite")
	await game._key(KEY_SPACE)
	Logic.begin_battle(baseline)
	_check(game.state.phase == "combat" and game.playback != null, "A4: lupta a pornit")
	_equal(game, baseline, "A4: lupta pornită coincide cu proba fără vizite")
	await game._wait(0.4)
	var opp: int = int(game.state.opponent.id)
	var order: Array = []
	for p in Logic.ranking(game.state):
		if p.hp > 0:
			order.append(int(p.id))
	_check(game.player_buttons.has(order[1] if order[0] == 0 else order[0]) and not game.player_buttons.has(eliminated),
		"A4: în luptă, clasamentul are butoane de vizită, fără eliminat")
	var cam_before: Transform3D = game.camera.global_transform
	await game._key(KEY_W)
	var first: int = order[(order.find(0) + 1) % order.size()]
	_check(game.visited_id == first and game.watch != null and game.watch.battle != null, "A4: W vizitează următorul din clasament (%d)" % first)
	_check(game.scout_panel.visible and not game.shop_panel.visible and game.scout_fight.visible, "A4: panoul vizitei, cu semnul luptei tale")
	var mine: Dictionary = game.home_fight
	_check(mine != null and not mine.done, "A4: lupta ta continuă în fundal")
	var ids := {}
	for a in game.watch.battle.actors:
		ids[a.id] = a.side
	var rival_ids := {}
	for e in Logic.team_of(game.state, game.state.players[first]):
		rival_ids[e.unit.id] = true
	var ok_sides := true
	for id in ids:
		ok_sides = ok_sides and game.fighters.has(id) and ((ids[id] == "away") == rival_ids.has(id))
	_check(ok_sides and game.fighters.size() == ids.size(), "A4: pe tablă e lupta rivalului: el sus (away), adversarul lui jos")
	var foe: int = int(game.watch.foe)
	_check(foe == (0 if first == opp else foe), "A4: adversarul tău are ca adversar pe tine")
	_check(game.avatar.visible == (foe == 0) and (foe <= 0 or game.rivals.shown_foe == foe) and game.rivals.shown_id == first,
		"A4: ambii însoțitori (sus %d, jos %d)" % [game.rivals.shown_id, foe])
	await game._wait(0.8)
	var t_home: float = game._home_phase_ms()
	var t_watch: float = game._intro_ms(game.watch.battle) - game.playback.delay if game.playback.delay > 0 else game._intro_ms(game.watch.battle) + game.playback.ms
	_check(absf(t_home - t_watch) < 50.0, "A4: lupta vizitată e sincronizată cu ceasul fazei (%d / %d ms)" % [t_home, t_watch])
	_equal(game, baseline, "A4: vizita nu schimbă starea")
	_check(game.camera.global_transform.origin.distance_to(cam_before.origin) < 0.05, "A4: camera nu se schimbă la vizită (ARENA.md, „Vizita”)")
	await game._shot("lupta-rivalului")
	await game._key(KEY_Q)
	_check(game.visited_id == 0 and game.watch == null and game.home_fight == null, "A4: Q de la primul rival revine acasă (tu ești în clasament)")
	var own_ok: bool = game.playback != null and game.fighters.size() == game.state.battle.actors.size()
	for a in game.state.battle.actors:
		own_ok = own_ok and game.fighters.has(a.id)
	_check(own_ok and game.playback.next >= mine.pb.next - 1,
		"A4: acasă, lupta ta reapare la momentul la care a ajuns")
	await game._key(KEY_Q)
	var last: int = order[(order.find(0) - 1 + order.size()) % order.size()]
	_check(game.visited_id == last and game.watch != null, "A4: Q vizitează anteriorul din clasament (%d)" % last)
	game._visit_player(eliminated)
	_check(game.visited_id == last, "A4: rivalul eliminat nu se poate vizita nici în luptă")
	await game._key(KEY_ESCAPE)
	_check(game.visited_id == 0 and game.watch == null, "A4: Esc revine acasă")
	await game._click(game._center(game.player_buttons[first]))
	_check(game.visited_id == first and game.watch != null, "A4: clicul pe clasament vizitează lupta")
	await game._click(game._center(game.btn_home))
	_check(game.visited_id == 0, "A4: butonul Înapoi revine acasă")
	# Lupta mai lungă: vizita rămâne până la final, iar semnul arată cum s-a terminat lupta ta.
	var longest := -1
	var longest_ticks := -1
	var fights: Dictionary = game.session.fight_logs
	for id in fights:
		if id != 0 and game.state.players[id].hp > 0 and int(fights[id].battle.ticks) > longest_ticks:
			longest_ticks = int(fights[id].battle.ticks)
			longest = id
	game.act_speed()
	game.act_speed()   # 4×: aceeași viteză pentru ambele lupte
	game._visit_player(longest)
	_check(game.visited_id == longest, "A4: vizita la lupta cea mai lungă (%d tickuri; a ta %d)" % [longest_ticks, int(game.state.battle.ticks)])
	var ended := await _until(game, func(): return game.home_fight == null or game.home_fight.done, 40.0)
	if game.home_fight != null and int(game.state.battle.ticks) < longest_ticks:
		_check(ended and game.visited_id == longest and game.scout_fight.visible and game.scout_fight.text.contains(game._verdict(game.state.battle.winner)),
			"A4: lupta ta s-a terminat în fundal; semnul arată „%s”" % game.scout_fight.text)
		_check(game.state.phase == "combat" and not game.result_panel.visible, "A4: rezultatul așteaptă finalul luptei vizitate")
		await game._shot("semnul-luptei-tale")
	var back := await _until(game, func(): return game.visited_id == 0 and game.result_panel.visible, 40.0)
	_check(back and game.watch == null and game.state.phase == "result", "A4: la sfârșitul fazei de luptă revii singur acasă, la rezultat")
	Logic.finish_battle(baseline)
	_equal(game, baseline, "A4: rezultatul rundei e cel al probei fără vizite")
	var expected = fights[longest].battle.winner
	var settled := _streak_sign(game.state.seats[longest].streak)
	var want := 0 if expected == null else (1 if expected == fights[longest].side else -1)
	_check(want == 0 or Logic.is_neutral(game.state.round) or settled == want, "A4: lupta văzută are rezultatul decontat (serie %d)" % game.state.seats[longest].streak)
	game.act_speed()
	await game._shot("rezultat-dupa-vizita")


static func _streak_sign(streak: int) -> int:
	return 1 if streak > 0 else (-1 if streak < 0 else 0)


func _until(game: Node, cond: Callable, seconds: float) -> bool:
	var t0 := Time.get_ticks_msec()
	while not cond.call():
		if Time.get_ticks_msec() - t0 > seconds * 1000.0:
			return false
		await game._wait(0.1)
	return true
