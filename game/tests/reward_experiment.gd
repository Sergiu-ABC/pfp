extends SceneTree

const Logic := preload("res://scripts/game_logic.gd")
const Balance := preload("res://tests/balance.gd")
const MODES := ["actuala", "contextuala"]
const ELEMENTAL := ["taciune", "perla"]


func _initialize() -> void:
	var args := {}
	for arg in OS.get_cmdline_user_args():
		var pair := arg.trim_prefix("--").split("=", true, 1)
		args[pair[0]] = pair[1] if pair.size() == 2 else ""
	var seeds := Balance.parse_seeds(args.get("seeds", "1-120"))
	Logic.load_data()
	var matches: Array = []
	for seed_value in seeds:
		var style: String = Logic.STYLES[posmod(seed_value, Logic.STYLES.size())]
		var runs := {}
		for mode in MODES:
			var run := play(seed_value, style, mode == "contextuala")
			if run.is_empty():
				quit(1)
				return
			runs[mode] = run
		var before: Array = runs.actuala.choices
		var after: Array = runs.contextuala.choices
		if before.is_empty() != after.is_empty() or (not before.is_empty() and before[0].start != after[0].start):
			push_error("Condiții diferite înainte de prima alegere, sămânța %d." % seed_value)
			quit(1)
			return
		matches.append({"seed": seed_value, "style": style, "runs": runs})
	var summary := summarize(matches)
	print(JSON.stringify(summary, "  "))
	if args.has("out"):
		var file := FileAccess.open(args.out, FileAccess.WRITE)
		if file == null:
			push_error("Nu se poate scrie: " + args.out)
			quit(1)
			return
		var rows := PackedStringArray()
		for match_row in matches:
			rows.append(JSON.stringify(match_row))
		file.store_string("{\n\"summary\": %s,\n\"matches\": [\n%s\n]\n}\n" % [
			JSON.stringify(summary, "  "), ",\n".join(rows)])
		file.close()
	quit(0)


static func play(seed_value: int, style: String, contextual: bool) -> Dictionary:
	var state := Logic.create(seed_value)
	var decisions: Array = []
	var rounds := 0
	var ticks := 0
	while state.phase == "planning" and rounds < Logic.MAX_ROUNDS:
		rounds += 1
		state["style"] = style
		Logic.bot_plan(state, state.round)
		state.erase("style")
		Logic.begin_battle(state)
		ticks += state.battle.ticks
		Logic.finish_battle(state)
		if state.phase == "complete":
			break
		if state.choice != null:
			var choice := reward_decision(state, contextual)
			if choice.is_empty():
				return {}
			decisions.append(choice)
		if not Logic.advance(state).ok:
			push_error("Avansare eșuată la sămânța %d, runda %d." % [seed_value, state.round])
			return {}
	if not Logic.match_over(state) or not Logic.stock_balanced(state):
		push_error("Clasament incomplet sau stoc inconsistent la sămânța %d." % seed_value)
		return {}
	var seconds: float = rounds * Logic.economy.match.planningSeconds
	seconds += (rounds - 1) * Logic.economy.match.resultSeconds
	seconds += ticks * Logic.rules.battleTickMs / 1000.0
	return {"place": state.standings[0].place, "ranking": Logic.ranking(state).map(func(player): return player.id),
		"player_rounds": rounds, "total_rounds": state.history.size(), "player_ticks": ticks,
		"simulated_seconds": seconds, "choices": decisions}


static func reward_decision(state: Dictionary, contextual: bool) -> Dictionary:
	# Folosim tabla publică existentă, înaintea viitoarelor cumpărături ale rivalului.
	var next_round := state.duplicate()
	next_round.round += 1
	var opponent: Dictionary = Logic.round_opponent(next_round)
	if not state.seats.has(opponent.id):
		push_error("Lipsește rivalul după runda neutră %d, sămânța %d." % [state.round, state.seed])
		return {}
	var away := Logic.team_of(state, opponent)
	var slot_view := {"phase": "planning", "board": state.board.duplicate(true),
		"bench": [], "bag": state.bag.duplicate()}
	Logic.bot_equip(slot_view)
	var starting := {"round": Logic.contest_round(state.round).label, "offered": state.choice.options.duplicate(),
		"rng": state.rng, "opponent": opponent.id, "home_board": board_signature(Logic.deployed(slot_view)),
		"away_board": board_signature(away)}
	# Oferta inițială e trasă deja de motor. Înlocuirea nu consumă valori RNG suplimentare.
	if contextual:
		state.choice.options = contextual_options(slot_view)
	var options: Array = state.choice.options
	var unused := []
	var scores := {}
	var best_index := -1
	var best_score := -INF
	var ties := 0
	var chosen_wearer := ""
	for idx in options.size():
		var item: String = options[idx]
		var pending := slot_view.duplicate(true)
		if eligible_units(pending, item).is_empty():
			unused.append(item)
			continue
		pending.bag.append(item)
		Logic.bot_equip(pending)
		var team := Logic.deployed(pending)
		var wearer: String = ""
		for entry in team:
			if entry.unit.item == item and slot_view.board[entry.slot].item == null:
				wearer = entry.unit.line
				break
		if wearer.is_empty():
			push_error("Obiectul compatibil %s nu a fost echipat." % item)
			return {}
		var fight := Logic.combat(team, away, false)
		var score := fight_score(fight)
		scores[item] = score
		if score > best_score and not is_equal_approx(score, best_score):
			best_index = idx
			best_score = score
			chosen_wearer = wearer
			ties = 1
		elif is_equal_approx(score, best_score):
			ties += 1
			if Logic.item_keys.find(item) < Logic.item_keys.find(options[best_index]):
				best_index = idx
				chosen_wearer = wearer
	if best_index == -1:
		# Dacă nicio opțiune nu are efect imediat, alegerea rămâne în inventar pentru runda următoare.
		best_index = 0
		for idx in range(1, options.size()):
			if Logic.item_keys.find(options[idx]) < Logic.item_keys.find(options[best_index]):
				best_index = idx
	if options.size() != 3 or not Logic.choose_reward(state, best_index).ok:
		push_error("Oferta trebuie să aibă exact trei opțiuni și să accepte alegerea.")
		return {}
	return {"start": starting, "offered": options.duplicate(), "without_wearer": unused,
		"scores": scores, "best_ties": ties, "picked": options[best_index], "proxy_wearer": chosen_wearer}


static func board_signature(team: Array) -> Array:
	var units: Array = []
	for entry in team:
		units.append([entry.slot, entry.unit.line, entry.unit.rank, entry.unit.item])
	return units


static func eligible_units(seat: Dictionary, item: String) -> Array:
	var effect: Dictionary = Logic.items[item].effect
	var eligible: Array = []
	for entry in Logic.deployed(seat):
		if entry.unit.item == null:
			var stats := Logic.describe(entry.unit)
			if effect.kind != "typeBoost" or stats.types[0] == effect.type:
				eligible.append(stats)
	return eligible


static func contextual_options(seat: Dictionary) -> Array:
	var third := "roua"
	var strongest := -1
	for item in ELEMENTAL:
		for stats in eligible_units(seat, item):
			if stats.power > strongest:
				strongest = stats.power
				third = item
	return ["boaba", "gheara", third]


static func fight_score(fight: Dictionary) -> float:
	var remaining := {"home": 0, "away": 0}
	var available := {"home": 0, "away": 0}
	for actor in fight.final:
		remaining[actor.side] += actor.hp
		available[actor.side] += actor.maxHp
	var margin := float(remaining.home) / maxi(1, available.home)
	margin -= float(remaining.away) / maxi(1, available.away)
	return 2.0 * (int(fight.winner == "home") - int(fight.winner == "away")) + margin


static func summarize(matches: Array) -> Dictionary:
	var styles := {}
	for style in Logic.STYLES:
		styles[style] = matches.filter(func(row): return row.style == style)
	var modes := {}
	for mode in MODES:
		var stats := summarize_mode(matches, mode)
		stats["by_style"] = {}
		for style in styles:
			stats.by_style[style] = summarize_mode(styles[style], mode)
		modes[mode] = stats
	var paired := {"better_place": 0, "same_place": 0, "worse_place": 0,
		"first_choices": 0, "first_choice_changed": 0, "matched_round_choices": 0, "matched_round_choice_changed": 0}
	for row in matches:
		var before: Dictionary = row.runs.actuala
		var after: Dictionary = row.runs.contextuala
		paired.better_place += int(after.place < before.place)
		paired.same_place += int(after.place == before.place)
		paired.worse_place += int(after.place > before.place)
		if not before.choices.is_empty():
			paired.first_choices += 1
			paired.first_choice_changed += int(before.choices[0].picked != after.choices[0].picked)
		var after_by_round := {}
		for choice in after.choices:
			after_by_round[choice.start.round] = choice.picked
		for choice in before.choices:
			if after_by_round.has(choice.start.round):
				paired.matched_round_choices += 1
				paired.matched_round_choice_changed += int(after_by_round[choice.start.round] != choice.picked)
	return {"engine": Engine.get_version_info().string, "seeds": matches.map(func(row): return row.seed),
		"rules_sha256": FileAccess.get_sha256("res://data/rules.json"),
		"economy_sha256": FileAccess.get_sha256("res://data/economy.json"), "modes": modes, "paired": paired}


static func summarize_mode(rows: Array, mode: String) -> Dictionary:
	var stats := {"matches": rows.size(), "place_counts": [0, 0, 0, 0, 0, 0, 0, 0], "wins": 0, "top4": 0,
		"choices": 0, "choices_with_unusable_option": 0, "choices_with_no_wearer": 0, "choices_with_tied_best": 0,
		"offered_slots": 0, "unusable_slots": 0, "offered": {}, "without_wearer": {}, "picked": {}}
	for item in Logic.item_keys:
		for counts in [stats.offered, stats.without_wearer, stats.picked]:
			counts[item] = 0
	var places := 0
	var seconds := 0.0
	for row in rows:
		var run: Dictionary = row.runs[mode]
		stats.place_counts[run.place - 1] += 1
		places += run.place
		stats.wins += int(run.place == 1)
		stats.top4 += int(run.place <= 4)
		seconds += run.simulated_seconds
		for choice in run.choices:
			stats.choices += 1
			stats.choices_with_unusable_option += int(not choice.without_wearer.is_empty())
			stats.choices_with_no_wearer += int(choice.without_wearer.size() == choice.offered.size())
			stats.choices_with_tied_best += int(choice.best_ties > 1)
			stats.offered_slots += choice.offered.size()
			stats.unusable_slots += choice.without_wearer.size()
			for item in choice.offered:
				stats.offered[item] += 1
			for item in choice.without_wearer:
				stats.without_wearer[item] += 1
			stats.picked[choice.picked] += 1
	stats["mean_place"] = snappedf(float(places) / maxi(1, rows.size()), 0.0001)
	stats["mean_simulated_seconds"] = snappedf(seconds / maxi(1, rows.size()), 0.0001)
	return stats
