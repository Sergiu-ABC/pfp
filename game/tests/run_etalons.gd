extends SceneTree
## Reia scenariile-etalon din res://etalons/*.json cu portarea GDScript și compară stare cu stare și
## eveniment cu eveniment. Rulare: godot --headless --path game --script res://tests/run_etalons.gd
## Cod de ieșire 0 = toate identice, 1 = abateri.

const Logic := preload("res://scripts/game_logic.gd")

## Scenarii retrase integral la pasul 07 (schimbări deliberate față de oracol; echivalentele Godot sunt în
## tests/run_tests.gd, testele `test_match_*`, `test_neutral_*`, `test_elimination_*`, `test_final_*`).
const RETIRED := {
	"efecte-shield-drain-s13": "pasul 07: runda 2-6 e neutră (luptă cu Rundă neutră, alegere de obiect), JS o joacă PvP",
	"efecte-splash-direct-s13": "pasul 07: runda 2-6 e neutră (luptă cu Rundă neutră, alegere de obiect), JS o joacă PvP",
	"partida-activa-s3": "pasul 07: partidă întreagă — rundă neutră la 2-6, boți reali, simulare după eliminare și clasament",
	"partida-econ-s1": "pasul 07: partidă întreagă — rundă neutră la 2-6, boți reali, simulare după eliminare și clasament",
	"partida-econ-s99": "pasul 07: partidă întreagă — rundă neutră la 2-6, boți reali, simulare după eliminare și clasament",
	"partida-lock-s2": "pasul 07: partidă întreagă — rundă neutră la 2-6, boți reali, simulare după eliminare și clasament",
	"partida-pasiva-s4": "pasul 07: partidă întreagă — rundă neutră la 2-6, boți reali, simulare după eliminare și clasament",
	"partida-victorie-s5": "pasul 07: partidă întreagă — rundă neutră la 2-6, boți reali, simulare după eliminare și clasament",
}
## Retragere parțială (pasul 04, eliminarea jucătorului): toate scenariile vizate sunt acum retrase integral.
const PARTIAL := {}
const PARTIAL_SKIP := ["board", "bench", "shop"]
## Câmpuri de stare noi (stocul comun), absente din oracol.
const NEW_KEYS := ["pool", "seats", "standings", "history", "choice"]
const NEW_EVENTS := ["wait"]

var skipped := 0
var scenarios := 0
var actions := 0
var events := 0
var states := 0
var failures: Array = []
var inexact_floats := 0


func _initialize() -> void:
	# Paritate cu oracolul JS: fără `overrides` și cu echipele generate ale boților (`realBots` oprit): boții
	# reali din pasul 07 nu există în JS. Stocul comun al jucătorului se calculează la fel ca în JS.
	Logic.load_data("res://data/rules.json", "res://data/economy.json", false)
	Logic.economy.match.realBots = false
	var dir := DirAccess.open("res://etalons")
	var files: Array = []
	for f in dir.get_files():
		if f.ends_with(".json"):
			files.append(f)
	files.sort()
	for f in files:
		if RETIRED.has(f.get_basename()):
			print("retras: %s — %s" % [f.get_basename(), RETIRED[f.get_basename()]])
			continue
		_run_scenario(Logic.normalize(JSON.parse_string(FileAccess.get_file_as_string("res://etalons/" + f))))
	print("scenarii: %d, acțiuni: %d, stări comparate: %d, evenimente comparate: %d, float-uri cu ulp diferit: %d, acțiuni retrase după eliminare: %d" % [scenarios, actions, states, events, inexact_floats, skipped])
	if failures.is_empty():
		print("OK: toate etaloanele sunt identice.")
	else:
		print("EȘEC: %d abateri" % failures.size())
		for line in failures.slice(0, 20):
			print("  " + line)
	quit(0 if failures.is_empty() else 1)


## Cadoul automat al oracolului (un obiect după fiecare rundă impară). Pasul 07 l-a înlocuit cu alegerea unui
## obiect din trei după runda neutră; runnerul îl reproduce ca unealtă de test, la fel ca `set`/`give`, ca să
## compare restul stării. Scenariile care ajung la o rundă neutră sau la final sunt retrase (RETIRED).
static func legacy_gift(round_no: int):
	var g: Dictionary = Logic.rules.rewards
	if round_no % g.every == g.remainder:
		return g["items"][(round_no / g.every + g.shift) % g["items"].size()]
	return null


func _fail(scenario: String, index: int, op: String, what: String) -> void:
	failures.append("[%s #%d %s] %s" % [scenario, index, op, what])


## Întoarce "" dacă valorile sunt egale, altfel calea primei diferențe.
func _diff(a, b, path := "") -> String:
	var ta := typeof(a)
	var tb := typeof(b)
	var a_num := ta == TYPE_INT or ta == TYPE_FLOAT
	var b_num := tb == TYPE_INT or tb == TYPE_FLOAT
	if a_num and b_num:
		if a == b:
			return ""
		# JSON.parse_string din Godot rotunjește uneori ultimul bit al unui double (ex. 0.5929); am verificat că produsele calculate în GDScript sunt identice bit cu bit cu cele din JS. Tolerăm doar 1e-12 relativ.
		if absf(float(a) - float(b)) <= 1e-12 * maxf(1.0, absf(float(b))):
			inexact_floats += 1
			return ""
		return "%s: %s != %s" % [path, str(a), str(b)]
	if ta != tb:
		return "%s: tip %d != %d (%s vs %s)" % [path, ta, tb, str(a), str(b)]
	match ta:
		TYPE_ARRAY:
			if a.size() != b.size():
				return "%s: lungime %d != %d" % [path, a.size(), b.size()]
			for i in a.size():
				var d := _diff(a[i], b[i], path + "[" + str(i) + "]")
				if d != "":
					return d
			return ""
		TYPE_DICTIONARY:
			for k in b:
				if not a.has(k):
					return "%s.%s lipsește" % [path, k]
			for k in a:
				if not b.has(k):
					return "%s.%s în plus" % [path, k]
			for k in b:
				# Pasul 01c: numele mișcărilor sunt cosmetice (oracolul le are în engleză, iar „Water Pulse”, „Hydro Pump”
				# apar la două familii diferite, deci nu au corespondență 1-la-1). Valorile mișcărilor sunt verificate de
				# testele `test_names_*` din run_tests.gd.
				if k == "move":
					continue
				var d := _diff(a[k], b[k], path + "." + str(k))
				if d != "":
					return d
			return ""
	return "" if a == b else "%s: %s != %s" % [path, str(a), str(b)]


func _snapshot(state: Dictionary) -> Dictionary:
	var out := {}
	for k in state:
		if k in NEW_KEYS:
			continue
		if k == "opponent":
			out[k] = state.opponent.id
		elif k == "result" and state.result != null:
			out[k] = state.result.duplicate()
			out[k].item = legacy_gift(state.round)
		elif k == "battle":
			if state.battle == null:
				out[k] = null
			else:
				var b: Dictionary = state.battle
				out[k] = {
					"actors": b.actors, "ticks": b.ticks, "winner": b.winner, "reason": b.reason,
					"homeAlive": b.homeAlive, "awayAlive": b.awayAlive, "eventCount": _js_events(b.events).size(), "final": b.final,
				}
		else:
			out[k] = state[k]
	return out


## Evenimentele introduse după oracol (pasul 05: `wait`) nu există în JS și nu se compară.
func _js_events(list: Array) -> Array:
	return list.filter(func(e): return not (e.type in NEW_EVENTS))


func _apply(state: Dictionary, a: Dictionary):
	match a.op:
		"buy": return Logic.buy(state, a.slot)
		"reroll": return Logic.reroll(state)
		"toggleLock": return Logic.toggle_lock(state)
		"buyXP": return Logic.buy_xp(state)
		"move": return Logic.move(state, a.id, a.zone, a.slot)
		"sell": return Logic.sell(state, a.id)
		"equip": return Logic.equip(state, a.id, a.index)
		"beginBattle": return Logic.begin_battle(state)
		"finishBattle":
			Logic.finish_battle(state)
			return null
		"advance":
			var gift = legacy_gift(state.round)
			var r := Logic.advance(state)
			if r.ok and gift != null:
				state.bag.append(gift)
			return r
		"set":
			var fields: Dictionary = a.get("fields", {})
			for k in fields:
				state[k] = fields[k].duplicate(true) if typeof(fields[k]) in [TYPE_ARRAY, TYPE_DICTIONARY] else fields[k]
			var hp: Dictionary = a.get("hp", {})
			for id in hp:
				state.players[int(id)].hp = hp[id]
			if a.has("opponent"):
				state.opponent = state.players[a.opponent]
			Logic.recount_stock(state)
			return null
		"give":
			var unit := {"id": str(state.nextId), "line": a.line, "rank": a.rank, "item": a.item}
			state.nextId += 1
			state[a.zone][a.slot] = unit
			Logic.recount_stock(state)
			return null
	_fail(str(a), 0, str(a.op), "operație necunoscută")
	return null


func _run_scenario(sc: Dictionary) -> void:
	scenarios += 1
	var name: String = sc.name
	var state := Logic.create(sc.seed)
	var d := _diff(_snapshot(state), sc.initial)
	states += 1
	if d != "":
		_fail(name, -1, "create", d)
		return
	for i in sc.actions.size():
		var a: Dictionary = sc.actions[i]
		actions += 1
		var res = _apply(state, a)
		var dr := _diff(res, a.result)
		if dr != "":
			_fail(name, i, a.op, "rezultat " + dr)
		var got_state := _snapshot(state)
		var want_state: Dictionary = a.state
		if PARTIAL.get(name, -1) == i:
			want_state = want_state.duplicate()
			for k in PARTIAL_SKIP:
				got_state.erase(k)
				want_state.erase(k)
		var ds := _diff(got_state, want_state)
		states += 1
		if ds != "":
			_fail(name, i, a.op, "stare " + ds)
			return
		if PARTIAL.get(name, -1) == i:
			skipped += sc.actions.size() - 1 - i
			return  # acțiunile de după eliminare (jocul continuă fără tablă în JS) nu mai sunt comparabile
		if a.has("events"):
			var got: Array = _js_events(state.battle.events)
			events += a.events.size()
			var de := _diff(got, a.events)
			if de != "":
				_fail(name, i, a.op, "eveniment " + de)
				return
