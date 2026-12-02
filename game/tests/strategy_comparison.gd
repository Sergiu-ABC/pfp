extends SceneTree
## Reia setul din balance.gd pe același loc de jucător, cu două planuri concrete.
## --pool3=12 schimbă în memorie doar stocul pe familie de cost 3.

const Logic := preload("res://scripts/game_logic.gd")
const Balance := preload("res://tests/balance.gd")
const SimMatch := preload("res://tests/sim_match.gd")
const POLICIES := ["reroll", "nivel", "martor"]


func _initialize() -> void:
	var args := {}
	for arg in OS.get_cmdline_user_args():
		var pair := arg.trim_prefix("--").split("=", true, 1)
		args[pair[0]] = pair[1] if pair.size() == 2 else ""
	var seeds := Balance.parse_seeds(args.get("seeds", "1-120"))
	var trace_seeds := Balance.parse_seeds(args.trace) if args.has("trace") else []
	Logic.load_data()
	if seeds.is_empty() or (args.has("pool3") and (not String(args.pool3).is_valid_int() or int(args.pool3) < 1)):
		push_error("Semințe lipsă sau --pool3 invalid.")
		quit(1)
		return
	var initial_pool: int = Logic.rules.poolSize["3"]
	Logic.rules.poolSize["3"] = int(args.get("pool3", initial_pool))
	var families := Logic.lines.filter(func(line): return Logic.species[line].cost == 3)
	var matches: Array = []
	var traces := {}
	for seed_value in seeds:
		var style: String = Logic.STYLES[seed_value % Logic.STYLES.size()]
		var runs := {}
		for policy in POLICIES:
			var s := Logic.create(seed_value)
			s["playerStyle"] = style
			var trace: Array = []
			if policy == "martor":
				SimMatch.play(s, style)
			else:
				play(s, policy, trace)
			if not Logic.match_over(s) or not Logic.stock_balanced(s):
				push_error("Clasament incomplet sau stoc inconsistent: sămânța %d, %s" % [seed_value, policy])
				quit(1)
				return
			runs[policy] = result_for(s, families, trace)
			if seed_value in trace_seeds and policy != "martor":
				traces["%d_%s" % [seed_value, policy]] = trace
		matches.append({"seed": seed_value, "style": style, "runs": runs})
	var report := {"engine": Engine.get_version_info().string, "pool3": Logic.rules.poolSize["3"],
		"rules_sha256": FileAccess.get_sha256("res://data/rules.json"),
		"economy_sha256": FileAccess.get_sha256("res://data/economy.json"),
		"summary": summarize(matches, families), "matches": matches, "traces": traces}
	print(JSON.stringify(report.summary, "  "))
	if args.has("out"):
		var file := FileAccess.open(args.out, FileAccess.WRITE)
		if file == null:
			push_error("Nu se poate scrie: " + args.out)
			quit(1)
			return
		file.store_line(JSON.stringify(report))
		file.close()
	quit(0)


func play(s: Dictionary, policy: String, trace: Array) -> void:
	var plan := {"target": "coralici" if policy == "reroll" else "starcel",
		"abandoned": false, "swapped": false}
	while s.phase == "planning" and s.round <= Logic.MAX_ROUNDS:
		var stage: int = Logic.contest_round(s.round).stage
		var rivals_copies := inspect_rivals(s, plan, policy, stage)
		var before := {"gold": s.gold, "level": s.level, "shop": s.shop.duplicate(), "hp": s.players[0].hp}
		var actions: Array = []
		buy_offers(s, plan, policy, stage, actions)
		var rolls := 0
		if policy == "reroll" and stage <= 3 and s.level <= 4 and family_rank(s, plan.target) < 1:
			var keep := 3 if stage == 2 else 10
			while rolls < 3 and s.gold >= keep + Logic.rules.rerollCost and family_rank(s, plan.target) < 1:
				Logic.reroll(s)
				actions.append(["reroll", s.shop.duplicate()])
				rolls += 1
				if s.shop.count(null) == s.shop.size():
					break
				buy_offers(s, plan, policy, stage, actions)
		if policy == "nivel" or stage >= 4 or (stage == 3 and family_rank(s, plan.target) >= 1):
			var target_level := mini(Logic.rules.maximumLevel, stage + 3)
			var reserve := 20 if s.players[0].hp >= 40 else 10
			while s.level < target_level and s.gold - Logic.rules.xpCost >= reserve:
				Logic.buy_xp(s)
				actions.append(["xp"])
			buy_offers(s, plan, policy, stage, actions)
		while s.level >= 7 and rolls < 3 and s.gold >= 30 + Logic.rules.rerollCost:
			Logic.reroll(s)
			actions.append(["reroll", s.shop.duplicate()])
			rolls += 1
			buy_offers(s, plan, policy, stage, actions)
		if policy == "nivel":
			swap_starter(s, plan, actions)
		Logic.bot_position(s)
		keep_core(s, core_for(plan, policy))
		Logic.bot_equip(s)
		trace.append({"round": s.round, "before": before, "gold": s.gold, "level": s.level, "actions": actions,
			"target": plan.target, "abandoned": plan.abandoned, "swapped": plan.swapped, "rivals_copies": rivals_copies,
			"board": lineup(s.board), "bench": lineup(s.bench),
			"roles": Logic.trait_counts(Logic.deployed(s).map(func(entry): return entry.unit))})
		Logic.begin_battle(s)
		Logic.finish_battle(s)
		if s.phase == "complete":
			break
		if s.choice != null:
			trace[-1]["reward"] = s.choice.options[0]
			Logic.choose_reward(s, 0)
		Logic.advance(s)


func inspect_rivals(s: Dictionary, plan: Dictionary, policy: String, stage: int) -> int:
	if plan.abandoned or plan.swapped or (policy == "reroll" and (stage > 3 or s.level > 4 or family_rank(s, plan.target) >= 1)):
		return -1
	var visible := 0
	for id in s.seats:
		if s.players[id].hp <= 0:
			continue
		for entry in Logic.deployed(s.seats[id]):
			if entry.unit.line == plan.target:
				visible += Logic.copies(entry.unit)
	# Gardianul inițial e comun tuturor. La reroll schimbăm doar după ce adversarii
	# au pus pe tablă împreună echivalentul a cel puțin două evoluții, peste start.
	var limit := 13 if policy == "reroll" else 3
	if s.round > 1 and visible >= limit:
		plan.abandoned = true
		plan.target = "jaralus" if policy == "reroll" else "spinoc"
	return visible


func family_rank(s: Dictionary, line: String) -> int:
	var best := -1
	for entry in Logic.owned(s):
		if entry.unit.line == line:
			best = maxi(best, entry.unit.rank)
	return best


func lineup(slots: Array) -> Array:
	var units: Array = []
	for index in slots.size():
		if slots[index] != null:
			var unit: Dictionary = slots[index]
			units.append([unit.line, unit.rank, index, unit.item])
	return units


func buy_offers(s: Dictionary, plan: Dictionary, policy: String, stage: int, actions: Array) -> void:
	var priorities := [plan.target, "bursucel", "strigafulg", "zbarnel", "musciel", "jaralus", "coralici"]
	if s.level >= 5:
		priorities.append_array(["starcel", "spinoc"])
	var departing := "coralici" if plan.target == "spinoc" else "musciel"
	for line in priorities:
		if policy == "nivel" and (line == departing or (Logic.species[line].cost == 3 and s.level < 5)):
			continue
		for slot in s.shop.size():
			if s.shop[slot] != line:
				continue
			var rank := family_rank(s, line)
			var cost: int = Logic.species[line].cost
			var needed: bool = Logic.owned(s).size() < s.level
			var core: bool = line == plan.target and ((policy == "reroll" and stage <= 3 and rank < 1)
				or (policy == "nivel" and stage >= 3 and s.level >= 5))
			var completes := Logic.will_evolve(s, line)
			var keep := 3 if policy == "reroll" and stage <= 3 else mini(20, (s.gold / 10) * 10)
			# Umple tabla, ia nucleul sau un upgrade, iar perechile și familiile de
			# sprijin se cumpără din surplus și ocupă cel mult patru locuri pe bancă.
			var support: bool = line in ["bursucel", "strigafulg", "zbarnel"]
			var use_surplus: bool = s.gold - cost >= keep and s.bench.count(null) > 5
			if not (needed or core or completes or (use_surplus and (rank >= 0 or support or stage >= 4))):
				continue
			if (policy == "reroll" and line == plan.target and rank >= 1 and stage <= 3
				and not needed) or (rank == Logic.species[line].forms.size() - 1 and not needed):
				continue
			if Logic.buy(s, slot).ok:
				actions.append(["buy", line, slot])


func swap_starter(s: Dictionary, plan: Dictionary, actions: Array) -> void:
	if plan.swapped or Logic.contest_round(s.round).stage < 3 or s.level < 5 or family_rank(s, plan.target) < 0:
		return
	var departing := "coralici" if plan.target == "spinoc" else "musciel"
	for entry in Logic.owned(s):
		if entry.unit.line == departing:
			Logic.sell(s, entry.unit.id)
			actions.append(["sell", departing])
			plan.swapped = true


func core_for(plan: Dictionary, policy: String) -> Array:
	if policy == "reroll":
		return [plan.target, "bursucel" if plan.target == "coralici" else "zbarnel"]
	if plan.target == "spinoc":
		return [plan.target if plan.swapped else "coralici", "bursucel"]
	return [plan.target if plan.swapped else "musciel", "strigafulg"]


## Rezultatul sortării comune, ajustat printr-un schimb legal ca să păstrăm
## familiile planului pe tablă și să putem activa rolul cu două familii distincte.
func keep_core(s: Dictionary, core: Array) -> void:
	for line in core:
		var deployed := Logic.deployed(s)
		if deployed.any(func(entry): return entry.unit.line == line):
			continue
		var incoming = null
		for unit in s.bench:
			if unit != null and unit.line == line and (incoming == null or unit.rank > incoming.rank):
				incoming = unit
		if incoming == null:
			continue
		var outgoing = null
		for entry in deployed:
			if entry.unit.line in core:
				continue
			if outgoing == null or Logic.unit_score(entry.unit) < Logic.unit_score(outgoing.unit):
				outgoing = entry
		if outgoing != null:
			Logic.move(s, incoming.id, "board", outgoing.slot)


func result_for(s: Dictionary, families: Array, trace: Array) -> Dictionary:
	var last := {}
	for round_data in s.history:
		for id in round_data.teams:
			last[id] = round_data.teams[id].board
	var finalists := {}
	for id in s.standings:
		var place: int = s.standings[id].place
		if place <= 4:
			finalists[str(place)] = last[id].map(func(unit): return unit[0]).filter(func(line): return line in families)
	var early_evolution: String = ""
	var swap_round: int = 0
	var abandon_round: int = 0
	for entry in trace:
		if early_evolution.is_empty() and entry.level <= 4:
			for unit in entry.board:
				if unit[0] == entry.target and unit[1] >= 1:
					early_evolution = Logic.contest_round(entry.round).label
		if entry.swapped and swap_round == 0:
			swap_round = entry.round
		if entry.abandoned and abandon_round == 0:
			abandon_round = entry.round
	return {"place": s.standings[0].place, "finalists": finalists,
		"early_evolution": early_evolution, "swap_round": swap_round, "abandon_round": abandon_round}


func summarize(matches: Array, families: Array) -> Dictionary:
	var out := {}
	for policy in POLICIES:
		var cohorts := {}
		for cohort in ["toate"] + Logic.STYLES:
			var stats := {"runs": 0, "place_sum": 0, "top4": 0, "wins": 0, "early_evolution": 0,
				"swap": 0, "abandoned": 0, "cost3": {}}
			for family in families:
				stats.cost3[family] = {"winner": 0, "lobby_top4": 0, "player_top4": 0}
			for m in matches:
				if cohort != "toate" and m.style != cohort:
					continue
				var r: Dictionary = m.runs[policy]
				stats.runs += 1
				stats.place_sum += r.place
				stats.top4 += int(r.place <= 4)
				stats.wins += int(r.place == 1)
				stats.early_evolution += int(not r.early_evolution.is_empty())
				stats.swap += int(r.swap_round > 0)
				stats.abandoned += int(r.abandon_round > 0)
				for family in families:
					for place in r.finalists:
						if family in r.finalists[place]:
							stats.cost3[family].lobby_top4 += 1
							stats.cost3[family].winner += int(place == "1")
							stats.cost3[family].player_top4 += int(int(place) == r.place)
			stats["mean_place"] = float(stats.place_sum) / maxi(1, stats.runs)
			cohorts[cohort] = stats
		out[policy] = cohorts
	return out
