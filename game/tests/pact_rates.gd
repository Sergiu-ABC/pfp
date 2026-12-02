extends SceneTree
## Cât de des se alege fiecare pact (pasul T4): partide întregi cu profilul v1, semințe fixe, toți cei 8 locuri conduși
## de stilurile boților (jucătorul ia pe rând stilul economie, reroll, nivel după sămânță). Rezultat: pentru fiecare pact
## de câte ori a fost ofertat, de câte ori a fost ales, rata de alegere și locul mediu al celor care l-au ales.
##   godot --headless --path game --script res://tests/pact_rates.gd -- --seeds=1-120 --out=<fișier.json>

const Logic := preload("res://scripts/game_logic.gd")


func _initialize() -> void:
	var args := {}
	for a in OS.get_cmdline_user_args():
		var kv := a.trim_prefix("--").split("=", true, 1)
		args[kv[0]] = kv[1] if kv.size() > 1 else "1"
	Logic.load_data("res://data/rules.json", "res://data/economy.json", true, true, true)
	var seeds := parse_seeds(String(args.get("seeds", "1-120")))
	var offered := {}
	var picked := {}
	var places := {}
	var by_style := {}
	for key in Logic.pact_cfg.list:
		offered[key] = 0
		picked[key] = 0
		places[key] = []
		by_style[key] = {}
	var games := 0
	for seed_value in seeds:
		var style: String = Logic.STYLES[(seed_value - 1) % Logic.STYLES.size()]
		var s := Logic.create(seed_value)
		play(s, style, offered)
		games += 1
		for id in s.players.map(func(p): return p.id):
			var holder: Dictionary = s if id == 0 else s.seats[id]
			var place: int = s.standings[id].place if s.standings.has(id) else 0
			var st: String = style if id == 0 else holder.style
			for pact in holder.get("pacts", []):
				picked[pact.id] += 1
				places[pact.id].append(place)
				by_style[pact.id][st] = int(by_style[pact.id].get(st, 0)) + 1
	var rows: Array = []
	for key in Logic.pact_cfg.list:
		var def: Dictionary = Logic.pact_cfg.list[key]
		var avg := 0.0
		for p in places[key]:
			avg += p
		avg = avg / places[key].size() if not places[key].is_empty() else 0.0
		rows.append({"id": key, "name": def.label, "type": def.type, "offered": offered[key], "picked": picked[key],
			"rate": snappedf(float(picked[key]) / maxf(1.0, offered[key]), 0.001), "avgPlace": snappedf(avg, 0.01), "byStyle": by_style[key]})
	rows.sort_custom(func(a, b): return a.rate > b.rate or (a.rate == b.rate and a.id < b.id))
	print("%d partide, semințele %s–%s" % [games, str(seeds[0]), str(seeds[-1])])
	for r in rows:
		print("  %-20s %-9s ofertat %4d  ales %4d  rata %.3f  loc mediu %.2f" % [r.name, r.type, r.offered, r.picked, r.rate, r.avgPlace])
	if args.has("out"):
		var f := FileAccess.open(String(args.out), FileAccess.WRITE)
		f.store_string(JSON.stringify({"seeds": [seeds[0], seeds[-1], seeds.size()], "games": games, "engine": Engine.get_version_info().string,
			"note": "rata = ales / ofertat; locul mediu = locul final al celor care au ales pactul (1 = câștigător)", "pacts": rows}, " ", false))
		f.close()
		print("scris: ", args.out)
	quit(0)


static func parse_seeds(text: String) -> Array:
	var out: Array = []
	for part in text.split(","):
		if part.contains("-"):
			var ab := part.split("-")
			for n in range(int(ab[0]), int(ab[1]) + 1):
				out.append(n)
		else:
			out.append(int(part))
	return out


## Pactele unei runde: ofertele se numără, jucătorul alege ca un bot al stilului lui, ceilalți alege `pact_step`.
func do_pacts(s: Dictionary, style: String, offered: Dictionary) -> void:
	Logic.pact_open(s)
	for id in s.pact.offers:
		for key in s.pact.offers[id].options:
			offered[key] += 1
	if s.pact.offers.has(0):
		Logic.pact_pick(s, 0, Logic.bot_pact_pick(s.pact.offers[0].options, style))
	Logic.pact_step(s)


func play(s: Dictionary, style: String, offered: Dictionary) -> void:
	s["online"] = true   # jucătorul e tratat ca un bot la alegerile automate; `finish_battle` nu mai joacă singur restul partidei
	var guard := 0
	if Logic.pact_due(s):
		do_pacts(s, style, offered)
	while not Logic.match_over(s) and guard < Logic.MAX_ROUNDS:
		guard += 1
		if s.phase == "planning":
			s["style"] = style
			Logic.bot_plan(s, s.round)
			s.erase("style")
			Logic.begin_battle(s)
			Logic.finish_battle(s)
			if s.phase == "result":
				if s.choice != null:
					Logic.choose_reward(s, 0)
				Logic.advance(s)
			else:
				continue   # jucătorul a fost eliminat: restul partidei se joacă mai jos
		else:
			Logic.advance_bots(s)
			s.round += 1
		if Logic.market_due(s):
			Logic.market_run(s)
		if Logic.pact_due(s):
			do_pacts(s, style, offered)
		if s.phase != "planning":
			Logic.plan_bots(s)
			Logic.settle_round(s, null)
