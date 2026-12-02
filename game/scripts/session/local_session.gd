extends "res://scripts/session/game_session.gd"
## Sesiunea locală (pasul F1): un jucător și șapte boți, cu regulile din game_logic.gd rulate în proces.
## Fiecare intenție apelează exact o funcție din Logic, deci comportamentul e cel de dinaintea sesiunii.

const Logic := preload("res://scripts/game_logic.gd")
const RoundFights := preload("res://scripts/session/round_fights.gd")

var state: Dictionary
## A4: luptele celorlalți din runda curentă (loc → {side, foe, battle}), simulate o dată, la prima vizită în luptă.
## `Logic.resolve_fights` nu le păstrează local; se calculează între `begin_battle` și decontare, cu aceleași echipe.
var fight_logs := {}
var _fights_round := -1


func _init(seed_value := 1) -> void:
	state = Logic.create(seed_value)


func state_for(_seat: int) -> Dictionary:
	return state


func load_state(value: Dictionary) -> void:
	state = value
	fight_logs = {}
	_fights_round = -1


## A4: lupta locului `seat`, cât timp runda e în luptă. Lupta ta e `state.battle`; a adversarului tău e aceeași.
func request_watch(seat: int) -> void:
	watch_log.emit(seat, watch_entry(seat))


func watch_entry(seat: int) -> Dictionary:
	var none := {"battle": null, "foe": -1, "elapsed_ms": -1, "remaining_ms": -1}
	if state.phase != "combat" or state.battle == null or seat <= 0 or seat >= state.players.size() or state.players[seat].hp <= 0:
		return none
	if _fights_round != int(state.round):
		_fights_round = int(state.round)
		var known := {0: {"side": "home", "foe": int(state.opponent.id), "battle": state.battle}}
		if int(state.opponent.id) > 0:
			known[int(state.opponent.id)] = {"side": "away", "foe": 0, "battle": state.battle}
		fight_logs = RoundFights.compute(state, null, known)
	if not fight_logs.has(seat):
		return none
	var entry: Dictionary = fight_logs[seat]
	return {"battle": RoundFights.as_visited(entry), "foe": int(entry.foe), "elapsed_ms": -1, "remaining_ms": -1}


## Târgul local (pasul T3): sfârșitul previzualizării sau al unei ferestre. Ceasul îl ține interfața (4 s) sau, în
## Antrenament, jucătorul. Întoarce true când Târgul s-a încheiat și faza e din nou „planning”.
func market_step() -> bool:
	if state.get("market") == null:
		return false
	var done := Logic.market_step(state)
	if done and Logic.pact_due(state):
		Logic.pact_open(state)   # pasul T4: dacă runda are și Pacte, ele urmează după Târg
		pact_changed.emit()
	market_changed.emit()
	return done


## Pactele locale (pasul T4): le deschide `open_pact_if_due` (începutul partidei) sau `advance`; se închid când alegi sau
## când expiră ceasul (interfața apelează `pact_step`). Boții aleg la închidere, după stil.
func open_pact_if_due() -> bool:
	if not Logic.pact_due(state):
		return false
	Logic.pact_open(state)
	pact_changed.emit()
	return true


## Începutul partidei (v1): Târgul de deschidere (A5, înainte de 1-1) sau, fără el, Pactele de la 2-1 (T4).
func open_start_if_due() -> bool:
	if Logic.market_due(state):
		Logic.market_open(state)
		market_changed.emit()
		return true
	return open_pact_if_due()


func pact_step() -> void:
	if state.get("pact") == null:
		return
	Logic.pact_step(state)
	pact_changed.emit()


func intent(type: String, args := {}) -> Dictionary:
	var missing := missing_args(type, args)
	if missing != "":
		return Logic.result(false, missing)
	var r: Dictionary
	match type:
		"buy":
			r = Logic.buy(state, int(args.slot))
		"buy_xp":
			r = Logic.buy_xp(state)
		"reroll":
			r = Logic.reroll(state)
		"toggle_lock":
			r = Logic.toggle_lock(state)
		"move":
			r = Logic.move(state, String(args.id), String(args.zone), int(args.slot))
		"equip":
			r = Logic.equip(state, String(args.id), int(args.index))
		"sell":
			r = Logic.sell(state, String(args.id))
		"begin_battle":
			r = Logic.begin_battle(state, args.get("away"))
			fight_logs = {}
			_fights_round = -1
			if r.ok:
				battle_log.emit(int(state.round), state.battle)
		"finish_battle":
			Logic.finish_battle(state)
			r = Logic.result(true, "")
		"choose_reward":
			r = Logic.choose_reward(state, int(args.index))
		"collect_orb":
			r = Logic.collect_orb(state, int(args.index)) if state.phase == "result" else Logic.result(false, "Globurile se culeg după luptă.")
		"advance":
			r = Logic.advance(state)
			if r.ok and Logic.market_due(state):
				Logic.market_open(state)   # pasul T3: Târgul, înaintea pregătirii
				market_changed.emit()
			elif r.ok:
				open_pact_if_due()   # pasul T4: Pactele, înaintea pregătirii (dacă runda are și Târg, urmează după el)
		"market_pick":
			r = Logic.market_pick(state, 0, int(args.index))
			if r.ok:
				market_changed.emit()
		"pact_pick":
			r = Logic.pact_pick(state, 0, int(args.index))
			if r.ok:
				pact_changed.emit()
		"pact_reroll":
			r = Logic.pact_reroll(state, 0, int(args.get("index", -1)))
			if r.ok:
				pact_changed.emit()
		"auto_plan":
			state["style"] = String(args.style)
			Logic.bot_plan(state, state.round)
			state.erase("style")
			r = Logic.result(true, "")
		"new_game":
			state = Logic.create(int(args.seed))
			r = Logic.result(true, "")
	state_changed.emit(type, r)
	return r
