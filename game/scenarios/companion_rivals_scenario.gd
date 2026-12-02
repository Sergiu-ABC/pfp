extends RefCounted
## Rulare în fereastră (pasul C6): --resolution 1366x768 -- --scenario=companion_rivals --settings=<fișier> --lang=en|ro --shots=<folder> --tag=<t>
## Însoțitorul rivalului vizitat și al adversarului din luptă, pe partea lui de tablă: plimbarea și emoțiile primite online (simulate prin
## mesajele sesiunii), plimbarea unui bot, reacțiile la rezultat.

const Logic := preload("res://scripts/game_logic.gd")
const Rivals := preload("res://scripts/rival_companions.gd")


static func _check(condition: bool, message: String, failures: Array[String]) -> void:
	if not condition:
		failures.append(message)


static func run(game: Node) -> void:
	var failures: Array[String] = []
	if not game.args.has("settings"):
		push_error("COMPANION_RIVALS cere --settings=<fișier>.")
		game.get_tree().quit(1)
		return
	game.args["timer"] = "0"
	await game._wait(1.5)
	var state: Dictionary = game.state
	var rivals = game.rivals
	state.round = 7
	state.opponent = Logic.round_opponent(state)
	game._refresh_ui()
	_check(rivals.shown_id == -1, "în pregătire, fără vizită, nu se vede niciun rival", failures)
	var opp: int = int(state.opponent.id)
	var other: int = 3 if opp != 3 else 4
	state.seats[other]["human"] = true   # un om online: își trimite singur destinațiile și emoțiile (aici simulate)
	# vizită: rivalul apare sus, pe partea lui
	game._visit_player(other)
	await game._wait(2.0)
	_check(rivals.shown_id == other and rivals.views[other].visible, "rivalul vizitat are însoțitorul pe tablă (%d)" % rivals.shown_id, failures)
	var v = rivals.views[other]
	_check(v.position.z < 0.0, "stă pe partea de sus (%s)" % str(v.position), failures)
	await game._shot("1-visit")
	# plimbarea lui, primită online (aici simulată prin mesajul sesiunii)
	var walks: int = rivals.walks_seen
	game._on_session_pushed("companion_move", {"seat": other, "x": 8.2, "z": 1.0})
	await game._wait(0.4)
	_check(rivals.walks_seen == walks + 1 and v.mode == "walk", "primește destinația și pornește (%s)" % v.mode, failures)
	await game._shot("2-walking")
	await game._wait(5.0)
	_check(Vector2(v.position.x, v.position.z).distance_to(Vector2(-8.2, -1.0)) < 0.6, "a ajuns, oglindit (%s)" % str(v.position), failures)
	var seen: int = rivals.emotes_seen
	game._on_session_pushed("emote", {"seat": other, "id": "dance"})
	await game._wait(0.9)
	_check(rivals.emotes_seen == seen + 1 and v.mode == "emote" and v.emote_id == "dance", "dansează la emoția primită (%s)" % v.mode, failures)
	await game._shot("3-emote")
	await game._wait(3.0)
	# un bot (local): se plimbă singur
	state.seats[other]["human"] = false
	var w0: int = rivals.walks_seen
	await game._wait(7.0)
	_check(rivals.walks_seen > w0, "botul se plimbă singur", failures)
	await game._shot("4-bot")
	# lupta: adversarul pe partea lui, apoi reacția la rezultat
	game._visit_player(0)
	await game._wait(0.8)
	_check(rivals.shown_id == -1, "la întoarcere rivalul dispare", failures)
	game.act_buy(0)
	game.act_buy(1)
	var slot := 0
	for u in state.bench.duplicate():
		if u != null:
			Logic.move(state, u.id, "board", slot)
			slot += 1
	game._sync_units(false)
	game.act_fight()
	await game._wait(1.2)
	_check(opp > 0 and rivals.shown_id == opp, "în luptă se vede adversarul (%d / %d)" % [rivals.shown_id, opp], failures)
	await game._shot("5-combat")
	game.act_skip()
	await game._wait(0.8)
	var res: Dictionary = state.result
	var rv = rivals.views.get(opp)
	if rv != null and res.winner == "away":
		_check(rv.mode == "cheer", "adversarul a câștigat: sărbătorește (%s)" % rv.mode, failures)
	elif rv != null and res.winner == "home":
		_check(rv.current == "defeat", "adversarul a pierdut: rămâne abătut (%s)" % rv.current, failures)
	await game._shot("6-result")
	for f in failures:
		push_error("COMPANION_RIVALS %s" % f)
	if failures.is_empty():
		print("COMPANION_RIVALS OK")
	game.get_tree().quit(0 if failures.is_empty() else 1)
