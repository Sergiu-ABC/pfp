extends SceneTree
## Fără argumente: probele setului nou. Cu --sim: lotul de 16 semințe, cu --classic pentru pereche.

const Logic := preload("res://scripts/game_logic.gd")
const SimMatch := preload("res://tests/sim_match.gd")
const ODDS := [
	[75, 25, 0, 0, 0], [60, 30, 10, 0, 0], [45, 40, 15, 0, 0], [30, 43, 25, 2, 0],
	[22, 38, 32, 8, 0], [15, 32, 35, 15, 3], [10, 25, 36, 21, 8],
]
const NEW_LINES := ["morisca", "musetel", "iacel", "cuptoras", "cerbunar", "leviaval"]
const SEEDS := 16

var failures := 0


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var expanded := not args.has("--classic")
	Logic.load_data("res://data/rules.json", "res://data/economy.json", true, expanded)
	if args.has("--sim"):
		simulate(expanded)
	elif expanded:
		test_catalog_and_shop()
		test_evolution_and_stock()
		test_effects()
		test_bot_purchase()
		if failures == 0:
			print("OK: catalog, șanse, stoc, aur, evoluții, efecte și recrutare bot.")
	quit(int(failures > 0))


func check(condition: bool, context: String) -> void:
	if not condition:
		failures += 1
		push_error(context)


func test_catalog_and_shop() -> void:
	var classic: Dictionary = Logic.normalize(JSON.parse_string(FileAccess.get_file_as_string("res://data/rules.json")))
	check(Logic.lines.size() == 14 and Logic.form_names.size() == 31, "Catalogul are 14 familii și 31 de forme.")
	for line in classic.species:
		check(Logic.species[line] == classic.species[line], "Familie clasică modificată: " + line)
	for cost in classic.rules.poolSize:
		check(Logic.rules.poolSize[cost] == classic.rules.poolSize[cost], "Stoc clasic modificat: " + cost)
	check(Logic.type_multiplier("vant", ["mugur"]) == 1.3 and Logic.type_multiplier("vant", ["fulger"]) == 0.77,
		"Vânt are propriile afinități la atac.")
	for level in range(3, 10):
		var weights: Array = Logic.rules.shopOdds[str(level)]
		check(weights == ODDS[level - 3], "Șanse diferite la nivelul %d." % level)
		var state := Logic.create(level)
		state.level = level
		var observed := {}
		for _roll in 200:
			Logic.refill_shop(state)
			for line in state.shop:
				if line != null:
					var cost: int = Logic.species[line].cost
					observed[cost] = true
		for cost in range(1, 6):
			check(observed.has(cost) == (weights[cost - 1] > 0), "Ofertă de cost %d la nivelul %d." % [cost, level])
		check(Logic.stock_balanced(state), "Reroll-urile conservă stocul la nivelul %d." % level)
	var depleted := Logic.create(6)
	depleted.level = 7
	for line in depleted.pool:
		depleted.pool[line] = 0
	depleted.pool.leviaval = 1
	check(Logic.generate_shop(depleted).count(null) == Logic.rules.shopSize and depleted.pool.leviaval == 1,
		"Un Legendar în stoc rămâne inaccesibil la nivelul 7 dacă au dispărut treptele eligibile.")
	depleted.level = 8
	var final_draw := Logic.generate_shop(depleted)
	check(final_draw.count("leviaval") == 1 and depleted.pool.leviaval == 0 and Logic.generate_shop(depleted).count(null) == Logic.rules.shopSize,
		"Nivelul 8 poate rezerva ultima copie legendară o singură dată.")


func test_evolution_and_stock() -> void:
	for line in NEW_LINES:
		var state := Logic.create(10)
		var spec: Dictionary = Logic.species[line]
		var cost: int = spec.cost
		check(spec.forms.size() == 2, "Exact două forme: " + line)
		if cost >= 4:
			check(Logic.line_total(line) == (12 if cost == 4 else 9), "Stoc inițial per familie: " + line)
		Logic.release_offers(state)
		state.shop[0] = line
		Logic.recount_stock(state)
		state.gold = cost - 1
		check(not Logic.buy(state, 0).ok and state.shop[0] == line and state.gold == cost - 1,
			"O ofertă prea scumpă rămâne rezervată și aurul rămâne întreg: " + line)
		state.gold = cost * 3
		for slot in range(1, 3):
			state.shop[slot] = line
		Logic.recount_stock(state)
		check(Logic.buy(state, 0).ok, "Prima copie: " + line)
		var anchor: Dictionary = state.bench[1]
		check(Logic.move(state, anchor.id, "board", 4).ok, "Prima copie poate intra pe tablă: " + line)
		check(Logic.buy(state, 1).ok, "A doua copie: " + line)
		check(Logic.offer_evolution(state, line).rank == 1, "Magazinul previzualizează evoluția: " + line)
		check(Logic.buy(state, 2).ok, "A treia copie: " + line)
		check(state.gold == 0 and state.board[4] == anchor and anchor.rank == 1 and Logic.stock_balanced(state),
			"Evoluția consumă trei oferte și păstrează ancora de pe tablă: " + line)
		check(Logic.describe(anchor).key == spec.forms[1], "Forma evoluată se rezolvă din catalog: " + line)
		var pool_before: int = state.pool[line]
		check(Logic.sell(state, anchor.id).ok and state.gold == cost * 3 - 1 and state.pool[line] == pool_before + 3
			and Logic.stock_balanced(state), "Vânzarea formei evoluate restituie trei copii: " + line)


func make_entry(state: Dictionary, line: String, slot: int) -> Dictionary:
	return {"unit": Logic.make_unit(state, line), "slot": slot}


func test_effects() -> void:
	var state := Logic.create(10)
	var home := Logic.make_actors([
		make_entry(state, "cerbunar", 3), make_entry(state, "coralici", 4),
		make_entry(state, "jaralus", 2), make_entry(state, "morisca", 0),
		make_entry(state, "musetel", 10),
	], "home")
	var away := Logic.make_actors([make_entry(state, "iacel", 3)], "away")
	var actors := home + away
	var caster: Dictionary = home[0]
	var neighbor: Dictionary = home[1]
	home[2].shield = 150
	home[4].hp = 0
	var log := {"t": 1, "events": []}
	caster.mana = Logic.rules.mana.castAt
	Logic.strike(caster, away[0], away, 1, log, actors)
	var shields: Array = log.events.filter(func(event): return event.type == "shield")
	check(shields.size() == 2 and caster.shield == Logic.jsround(caster.maxHp * 0.12)
		and neighbor.shield == Logic.jsround(neighbor.maxHp * 0.12), "Cerbunar aplică scut lui și vecinului viu.")
	check(home[2].shield == 150 and home[3].shield == 0 and home[4].shield == 0 and away[0].shield == 0,
		"Scutul mai mare rămâne, iar inamicul, aliatul departe și cel mort nu primesc scut.")
	caster.mana = Logic.rules.mana.castAt
	Logic.strike(caster, away[0], away, 2, log, actors)
	check(log.events.filter(func(event): return event.type == "shield").size() == 2, "Bolta nu stivuiește scutul.")
	var battle := Logic.combat([make_entry(state, "cerbunar", 3), make_entry(state, "iacel", 4)],
		[make_entry(state, "coralici", 3), make_entry(state, "coralici", 2)])
	check(battle.events.any(func(event): return event.type == "cast" and event.move == "Bolta Crângului")
		and battle.events.any(func(event): return event.type == "shield"), "Bucla normală de luptă redă efectul legendar.")

	home = Logic.make_actors([make_entry(state, "leviaval", 3)], "home")
	away = Logic.make_actors([make_entry(state, "jaralus", 3), make_entry(state, "jaralus", 5),
		make_entry(state, "jaralus", 6)], "away")
	log.events.clear()
	home[0].mana = Logic.rules.mana.castAt
	Logic.strike(home[0], away[0], away, 1, log, home + away)
	check(away[0].maxHp - away[0].hp == Logic.jsround(home[0].stats.power * 1.3)
		and away[1].maxHp - away[1].hp == Logic.jsround(home[0].stats.power * 0.30 * 1.3)
		and away[2].hp == away[2].maxHp, "Leviaval extinde daunele de Val la distanța 2, fără a atinge distanța 3.")


func test_bot_purchase() -> void:
	var state := Logic.create(1)
	var seat: Dictionary = state.seats[1]
	seat.style = "economie"
	seat.level = 8
	seat.gold = 5
	for slot in range(7, 12):
		seat.board[slot] = Logic.make_unit(seat, "jaralus")
	Logic.release_offers(seat)
	seat.shop[0] = "leviaval"
	Logic.recount_stock(state)
	Logic.bot_plan(seat, 20)
	check(seat.gold == 0 and Logic.deployed(seat).any(func(entry): return entry.unit.line == "leviaval")
		and Logic.stock_balanced(state), "Un bot cu lot complet investește aurul într-un Legendar și îl pune pe tablă.")

	state = Logic.create(1)
	seat = state.seats[1]
	seat.style = "economie"
	seat.level = 8
	seat.gold = 10
	for slot in range(7, 12):
		seat.board[slot] = Logic.make_unit(seat, "jaralus")
	for slot in range(1, seat.bench.size() - 1):
		var reserve_line := "musciel" if slot <= 2 else "bursucel"
		seat.bench[slot] = Logic.make_unit(seat, reserve_line)
	var spare := Logic.make_unit(seat, "spinoc")
	seat.bench[-1] = spare
	Logic.release_offers(seat)
	seat.shop[0] = "cerbunar"
	Logic.recount_stock(state)
	Logic.bot_plan(seat, 20)
	check(seat.gold == 8 and Logic.get_unit(seat, spare.id) == null
		and Logic.deployed(seat).any(func(entry): return entry.unit.line == "cerbunar") and Logic.stock_balanced(state),
		"Cu banca plină, botul vinde rezerva mai slabă fără a rupe perechile.")


func simulate(expanded: bool) -> void:
	var results: Array = []
	for seed_value in range(1, SEEDS + 1):
		var state := Logic.create(seed_value)
		SimMatch.play(state, Logic.STYLES[seed_value % Logic.STYLES.size()])
		check(Logic.match_over(state) and Logic.stock_balanced(state), "Partidă incompletă sau stoc inconsistent, seed %d." % seed_value)
		if not Logic.match_over(state):
			continue
		var metrics := {"seed": seed_value, "rounds": state.round, "winner": int(Logic.ranking(state)[0].id),
			"late_boards": 0, "late_with_4": 0, "late_with_5": 0, "late_at_8": 0, "late_at_8_with_5": 0,
			"max_5_per_board": 0, "first_5": 0, "max_5_rank": -1, "pvp_draws": 0, "families_5": {}}
		for round_data in state.history:
			if round_data.neutral:
				continue
			for fight in round_data.fights:
				metrics.pvp_draws += int(fight.winner == null)
			for team in round_data.teams.values():
				var is_late: bool = Logic.contest_round(round_data.round).stage >= 5
				var tier4 := 0
				var tier5 := 0
				for unit in team.board:
					var cost: int = Logic.species[unit[0]].cost
					tier4 += int(cost == 4)
					if cost == 5:
						tier5 += 1
						metrics.families_5[unit[0]] = metrics.families_5.get(unit[0], 0) + 1
						metrics.max_5_rank = maxi(metrics.max_5_rank, unit[1])
				if tier5 > 0 and metrics.first_5 == 0:
					metrics.first_5 = round_data.round
				metrics.max_5_per_board = maxi(metrics.max_5_per_board, tier5)
				if is_late:
					metrics.late_boards += 1
					metrics.late_with_4 += int(tier4 > 0)
					metrics.late_with_5 += int(tier5 > 0)
					metrics.late_at_8 += int(team.level >= 8)
					metrics.late_at_8_with_5 += int(team.level >= 8 and tier5 > 0)
		results.append(metrics)
	print(JSON.stringify({"expanded": expanded, "matches": results}))
