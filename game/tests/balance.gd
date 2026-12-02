extends SceneTree
## Setul de balans al pasului 11: partide întregi cu semințe fixe și lupte 9v9 bogate în efecte.
##   godot --headless --path game --script res://tests/balance.gd -- --seeds=1-120 --out=<fișier.json> [--label=<nume>]
##   [--economy=<variantă economy.json>] [--fights=<lupte 9v9>] [--set=classic|expanded|v1] [--v1=<variantă v1_set.json>]
##   [--monsters=<variantă monsters.json>] (A7)
## Cu --set=v1 (pasul T6) partidele se joacă pe profilul 1.0, cu Târg și Pacte; jucătorul și boții aleg singuri.
## Jucătorul e condus de un stil, pe rând după sămânță (economie, reroll, nivel), deci fiecare stil apare
## pe 8 locuri în medie de 8/3 ori pe partidă. Rezultatul: rezumat pe ecran și JSON complet în --out.

const Logic := preload("res://scripts/game_logic.gd")
const SimMatch := preload("res://tests/sim_match.gd")
const STAGES := ["2-1", "3-1", "4-1", "5-1", "6-1"]
var v1 := false
var pact_offered := {}   # pactele ofertate (v1): cheie -> de câte ori
## Pasul A7: componentele pe loc, prada culeasă, rundele cu monștri pe etichetă și locurile goale din magazin.
var probe := {}


func _initialize() -> void:
	var args := {}
	for a in OS.get_cmdline_user_args():
		var kv := a.trim_prefix("--").split("=", true, 1)
		args[kv[0]] = kv[1] if kv.size() > 1 else "1"
	# --economy=<fișier> probează o variantă de date fără a atinge game/data/economy.json.
	var set_name := String(args.get("set", "classic"))   # classic | expanded (setul extins, fără mecanicile 1.0) | v1
	v1 = set_name == "v1"
	Logic.v1_path = String(args.get("v1", "res://data/v1_set.json"))   # variantă de v1_set.json pentru probe
	if args.has("monsters"):
		Logic.monsters_path = String(args.monsters)   # A7: variantă de monsters.json pentru probe
	Logic.load_data("res://data/rules.json", args.get("economy", "res://data/economy.json"), true, v1 or set_name == "expanded", v1)
	var seeds := parse_seeds(String(args.get("seeds", "1-120")))
	var report := {"label": args.get("label", ""), "set": "v1" if v1 else String(args.get("set", "classic")), "seeds": [seeds[0], seeds[-1], seeds.size()],
		"overrides": Logic.economy.get("overrides", {}), "bots": Logic.economy.get("bots", {}),
		"match": Logic.economy.get("match", {}), "engine": Engine.get_version_info().string}
	report["matches"] = run_matches(seeds)
	report["fights9v9"] = run_9v9(int(args.get("fights", "40")))
	print_summary(report)
	if args.has("out"):
		var f := FileAccess.open(args.out, FileAccess.WRITE)
		f.store_string(JSON.stringify(report, " ", false))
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


static func style_name(s: Dictionary, id: int) -> String:
	return s.playerStyle if id == 0 else s.seats[id].style


func run_matches(seeds: Array) -> Dictionary:
	var by_style := {}
	for st in Logic.STYLES:
		by_style[st] = {"n": 0, "places": [0, 0, 0, 0, 0, 0, 0, 0], "rank1": 0, "rank2": 0, "firstRank1": 0, "firstRank2": 0}
	var fam := {}
	for line in Logic.lines:
		fam[line] = {"fights": 0, "wins": 0, "unitRounds": 0, "winnerBoards": 0, "top4Boards": 0, "rank2UnitRounds": 0}
	var itm := {}
	for key in Logic.items.keys() + Logic.components.keys():   # clasic: cele 5 obiecte; v1: 15 obiecte complete + 5 componente (separate la raport)
		itm[key] = {"fights": 0, "wins": 0, "equippedRounds": 0, "winnerBoards": 0}
	var neutral := {}
	var pvp_fights := 0
	var draws := 0
	var durations: Array = []
	var rounds: Array = []
	var player_rounds: Array = []
	var minutes: Array = []
	var ticks_total := 0
	var fight_ticks := [0, 0]   # ticurile luptelor jucătorului și numărul lor (neutre incluse)
	var pact_stats := {}
	for key in Logic.pact_cfg.get("list", {}):
		pact_stats[key] = {"fights": 0, "wins": 0, "picked": 0, "placeSum": 0, "top4": 0, "firsts": 0}
	pact_offered = {}
	for key in pact_stats:
		pact_offered[key] = 0
	var winner_econ := {}
	var all_econ := {}
	for label in STAGES:
		winner_econ[label] = {"n": 0, "gold": 0, "level": 0, "units": 0}
		all_econ[label] = {"n": 0, "gold": 0, "level": 0, "units": 0}
	var winners_style := {}
	var style_econ := {}
	for st in Logic.STYLES:
		style_econ[st] = {}
		for label in STAGES:
			style_econ[st][label] = {"n": 0, "gold": 0, "level": 0, "units": 0, "value": 0}
	var player_places := {}
	var seat_places := {}
	var bot_actions := [0, 0]
	for st in Logic.STYLES:
		player_places[st] = [0, 0]
	var per_match: Array = []
	probe = {"components": {}, "loot": {}, "shopEmpty": 0, "shopSlots": 0, "shopByStage": {}, "shopEmptyLocked": 0}
	var pve_label := {}
	var pve_style := {}
	for seed_value in seeds:
		var t0 := Time.get_ticks_usec()
		var s := Logic.create(seed_value)
		s["playerStyle"] = Logic.STYLES[seed_value % 3]
		var pr := play_v1(s, s.playerStyle) if v1 else SimMatch.play(s, s.playerStyle)
		fight_ticks[0] += s.get("playerTicks", 0)
		fight_ticks[1] += pr
		# Pactele fiecărui loc și runda din care contează (al n-lea pact = a n-a rundă din `pacts.rounds`).
		var pact_from := {}
		if v1:
			var from_round := {}
			for h in s.history:
				if not from_round.has(h.label):
					from_round[h.label] = h.round
			for id in s.players.map(func(p): return p.id):
				var holder: Dictionary = s if id == 0 else s.seats[id]
				var list: Array = []
				var picks: Array = holder.get("pacts", [])
				for i in picks.size():
					list.append({"id": picks[i].id, "from": from_round.get(Logic.pact_cfg.rounds[i], 9999)})
				pact_from[id] = list
		durations.append((Time.get_ticks_usec() - t0) / 1000.0)
		rounds.append(s.history.size())
		player_rounds.append(pr)
		# Durata la ritm real: 30 s pregătire + lupta la 1× + 5 s rezultat, pe fiecare rundă a jucătorului.
		minutes.append((pr * 35.0 + s.playerTicks * Logic.rules.battleTickMs / 1000.0) / 60.0)
		var last_board := {}
		var first := {}
		for h in s.history:
			var lbl: String = h.label
			for id in h.teams:
				var t: Dictionary = h.teams[id]
				last_board[id] = t.board
				var f: Dictionary = first.get(id, {})
				if t.rank >= 1 and not f.has("r1"):
					f["r1"] = h.round
				if t.rank >= 2 and not f.has("r2"):
					f["r2"] = h.round
				first[id] = f
				for u in t.board:
					fam[u[0]].unitRounds += 1
					if u[1] >= 2:
						fam[u[0]].rank2UnitRounds += 1
					for key in item_list(u[2]):
						itm[key].equippedRounds += 1
				if lbl in STAGES:
					var se: Dictionary = style_econ[style_name(s, id)][lbl]
					se.n += 1
					se.gold += t.gold
					se.level += t.level
					se.units += t.units
					for u in t.board:
						se.value += Logic.species[u[0]].cost * int(pow(3, u[1]))
					all_econ[lbl].n += 1
					all_econ[lbl].gold += t.gold
					all_econ[lbl].level += t.level
					all_econ[lbl].units += t.units
			for fight in h.fights:
				if h.neutral:
					var st: String = h.label.split("-")[0]
					var nb: Dictionary = neutral.get(st, {"fights": 0, "lost": 0})
					nb.fights += 1
					nb.lost += int(fight.winner != "home")
					neutral[st] = nb
					var lb: Dictionary = pve_label.get(h.label, {"fights": 0, "lost": 0})
					lb.fights += 1
					lb.lost += int(fight.winner != "home")
					pve_label[h.label] = lb
					if int(h.label.split("-")[0]) >= 4:   # A7: rundele cu monștri din etapele 4+ pierdute, pe stilul locului
						var ps: Array = pve_style.get(style_name(s, int(fight.home)), [0, 0])
						ps[0] += int(fight.winner != "home")
						ps[1] += 1
						pve_style[style_name(s, int(fight.home))] = ps
					continue
				pvp_fights += 1
				draws += int(fight.winner == null)
				var sides := [[fight.home, "home"]]
				if not fight.ghost:
					sides.append([fight.away, "away"])
				for side in sides:
					if not h.teams.has(side[0]):
						continue
					var won := int(fight.winner == side[1])
					var seen := {}
					var seen_items := {}
					for u in h.teams[side[0]].board:
						seen[u[0]] = true
						for key in item_list(u[2]):
							seen_items[key] = true
						for pact in pact_from.get(side[0], []):
							if h.round >= pact.from:
								pact_stats[pact.id].fights += 1
								pact_stats[pact.id].wins += won
					for line in seen:
						fam[line].fights += 1
						fam[line].wins += won
					for key in seen_items:
						itm[key].fights += 1
						itm[key].wins += won
		var winner := -1
		var places := {}
		for id in s.standings:
			places[id] = s.standings[id].place
			if s.standings[id].place == 1:
				winner = id
		for id in pact_from:
			for pact in pact_from[id]:
				var ps: Dictionary = pact_stats[pact.id]
				ps.picked += 1
				ps.placeSum += places.get(id, 8)
				ps.top4 += int(places.get(id, 8) <= 4)
				ps.firsts += int(places.get(id, 8) == 1)
		for id in places:
			var st: Dictionary = by_style[style_name(s, id)]
			st.n += 1
			st.places[places[id] - 1] += 1
			var f: Dictionary = first.get(id, {})
			st.rank1 += int(f.has("r1"))
			st.rank2 += int(f.has("r2"))
			st.firstRank1 += f.get("r1", 0)
			st.firstRank2 += f.get("r2", 0)
			if places[id] <= 4:
				var lines_seen := {}
				for u in last_board.get(id, []):
					lines_seen[u[0]] = true
				for line in lines_seen:
					fam[line].top4Boards += 1
		for id in s.seats:
			bot_actions[0] += s.seats[id].get("locks", 0)
			bot_actions[1] += s.seats[id].get("sells", 0)
		for id in places:
			seat_places[id] = seat_places.get(id, 0) + places[id]
		player_places[s.playerStyle][0] += 1
		player_places[s.playerStyle][1] += places.get(0, 0)
		if winner >= 0:
			var ws := style_name(s, winner)
			winners_style[ws] = winners_style.get(ws, 0) + 1
			var lines_seen := {}
			for u in last_board.get(winner, []):
				lines_seen[u[0]] = true
				for key in item_list(u[2]):
					itm[key].winnerBoards += 1
			for line in lines_seen:
				fam[line].winnerBoards += 1
			for h in s.history:
				if h.label in STAGES and h.teams.has(winner):
					var t: Dictionary = h.teams[winner]
					winner_econ[h.label].n += 1
					winner_econ[h.label].gold += t.gold
					winner_econ[h.label].level += t.level
					winner_econ[h.label].units += t.units
		per_match.append({"seed": seed_value, "playerStyle": s.playerStyle, "playerPlace": places.get(0, 0),
			"rounds": s.history.size(), "ms": snappedf(durations[-1], 0.1), "winner": winner,
			"winnerStyle": style_name(s, winner) if winner >= 0 else ""})
	var style_out := {}
	for st in by_style:
		var b: Dictionary = by_style[st]
		var total := 0
		for i in 8:
			total += (i + 1) * b.places[i]
		style_out[st] = {"n": b.n, "places": b.places, "meanPlace": snappedf(float(total) / maxi(1, b.n), 0.01),
			"top4": snappedf(float(b.places[0] + b.places[1] + b.places[2] + b.places[3]) / maxi(1, b.n), 0.001),
			"bottom2": snappedf(float(b.places[6] + b.places[7]) / maxi(1, b.n), 0.001),
			"wins": b.places[0], "reachRank1": snappedf(float(b.rank1) / maxi(1, b.n), 0.001),
			"reachRank2": snappedf(float(b.rank2) / maxi(1, b.n), 0.001),
			"meanRoundFirstRank1": snappedf(float(b.firstRank1) / maxi(1, b.rank1), 0.1),
			"meanRoundFirstRank2": snappedf(float(b.firstRank2) / maxi(1, b.rank2), 0.1)}
	for line in fam:
		var b: Dictionary = fam[line]
		b["winRate"] = snappedf(float(b.wins) / maxi(1, b.fights), 0.001)
		b["presence"] = snappedf(float(b.fights) / maxi(1, pvp_fights * 2), 0.001)
	for key in itm:
		itm[key]["winRate"] = snappedf(float(itm[key].wins) / maxi(1, itm[key].fights), 0.001)
	var pact_out := {}
	for key in pact_stats:
		var p: Dictionary = pact_stats[key]
		pact_out[key] = {"offered": pact_offered[key], "picked": p.picked, "pickRate": snappedf(float(p.picked) / maxi(1, pact_offered[key]), 0.001),
			"fights": p.fights, "wins": p.wins, "winRate": snappedf(float(p.wins) / maxi(1, p.fights), 0.001),
			"meanPlace": snappedf(float(p.placeSum) / maxi(1, p.picked), 0.01), "top4": snappedf(float(p.top4) / maxi(1, p.picked), 0.001), "firsts": p.firsts}
	for st in neutral:
		neutral[st]["lostRate"] = snappedf(float(neutral[st].lost) / maxi(1, neutral[st].fights), 0.001)
	for table in [winner_econ, all_econ]:
		for label in table:
			var e: Dictionary = table[label]
			var n: int = maxi(1, e.n)
			table[label] = {"n": e.n, "gold": snappedf(float(e.gold) / n, 0.1), "level": snappedf(float(e.level) / n, 0.01), "units": snappedf(float(e.units) / n, 0.01)}
	for st in style_econ:
		for label in style_econ[st]:
			var e: Dictionary = style_econ[st][label]
			var n: int = maxi(1, e.n)
			style_econ[st][label] = {"n": e.n, "gold": snappedf(float(e.gold) / n, 0.1), "level": snappedf(float(e.level) / n, 0.01), "boardValue": snappedf(float(e.value) / n, 0.1)}
	var neutral_total := [0, 0]
	for st in neutral:
		neutral_total[0] += neutral[st].lost
		neutral_total[1] += neutral[st].fights
	var player_out := {}
	for st in player_places:
		player_out[st] = {"n": player_places[st][0], "meanPlace": snappedf(float(player_places[st][1]) / maxi(1, player_places[st][0]), 0.01)}
	durations.sort()
	var seat_out := {}
	for id in seat_places:
		seat_out[str(id)] = snappedf(float(seat_places[id]) / seeds.size(), 0.01)
	return {"botLocksPerMatch": snappedf(float(bot_actions[0]) / seeds.size(), 0.1), "botSellsPerMatch": snappedf(float(bot_actions[1]) / seeds.size(), 0.1), "meanPlaceBySeat": seat_out, "playerByStyle": player_out, "styleEconomy": style_econ, "count": seeds.size(), "styles": style_out, "winnersByStyle": winners_style, "families": fam, "items": itm, "pacts": pact_out,
"fightTicks": {"mean": snappedf(float(fight_ticks[0]) / maxi(1, fight_ticks[1]), 0.01), "ticks": fight_ticks[0], "fights": fight_ticks[1]},
"top4All": snappedf(top4_total(by_style), 0.001),
		"neutral": neutral, "pveByLabel": pve_label, "pveLate4PlusByStyle": pve_style, "a7": a7_out(seeds.size()), "neutralLostRate": snappedf(float(neutral_total[0]) / maxi(1, neutral_total[1]), 0.001),
		"pvpFights": pvp_fights, "draws": draws,
		"winnerEconomy": winner_econ, "allEconomy": all_econ,
		"msPerMatch": {"mean": snappedf(mean(durations), 0.1), "p50": snappedf(durations[durations.size() / 2], 0.1), "max": snappedf(durations[-1], 0.1)},
		"rounds": {"mean": snappedf(mean(rounds), 0.1), "min": rounds.min(), "max": rounds.max()},
		"playerRounds": {"mean": snappedf(mean(player_rounds), 0.1)}, "realMinutes": {"mean": snappedf(mean(minutes), 0.1), "min": snappedf(minutes.min(), 0.1), "max": snappedf(minutes.max(), 0.1)}, "perMatch": per_match}


## Măsurile A7: componente medii pe loc la începutul etapelor, prada pe jucător și pe partidă, locurile goale.
func a7_out(n_matches: int) -> Dictionary:
	var comp := {}
	for label in probe.components:
		var row: Array = probe.components[label]
		comp[label] = {"n": row[1], "mean": snappedf(float(row[0]) / maxi(1, row[1]), 0.01)}
	var loot := {}
	var tot := {"gold": 0.0, "units": 0.0, "components": 0.0}
	for stage in probe.loot:
		var r: Dictionary = probe.loot[stage]
		loot[stage] = {}
		for k in r:
			loot[stage][k] = snappedf(float(r[k]) / (8.0 * n_matches), 0.01)   # pe loc (8 locuri pe partidă)
			tot[k] += float(r[k]) / (8.0 * n_matches)
	for k in tot:
		tot[k] = snappedf(tot[k], 0.01)
	return {"componentsPerSeat": comp, "lootPerSeat": loot, "lootTotalPerSeat": tot,
		"shopEmptyByStage": probe.shopByStage, "shopEmpty": probe.shopEmpty, "shopEmptyLocked": probe.shopEmptyLocked, "shopSlots": probe.shopSlots,
		"shopEmptyRate": snappedf(float(probe.shopEmpty) / maxi(1, probe.shopSlots), 0.0001)}


## Obiectele unei unități din jurnal: lista (v1), cheia (clasic) sau nimic.
static func item_list(raw) -> Array:
	if raw == null:
		return []
	return raw if raw is Array else [raw]


## Frecvența top 4, pe toate locurile ocupate de toți cei 8 jucători.
static func top4_total(by_style: Dictionary) -> float:
	var n := 0
	var t := 0
	for st in by_style:
		n += by_style[st].n
		t += by_style[st].places[0] + by_style[st].places[1] + by_style[st].places[2] + by_style[st].places[3]
	return float(t) / maxi(1, n)


## Partida v1 cap-coadă, ca în `pact_rates.gd`: jucătorul e condus de stilul lui (și la Târg, și la pacte), ca boții.
func play_v1(s: Dictionary, style: String) -> int:
	s["online"] = true   # jucătorul e tratat ca un bot la alegerile automate; `finish_battle` nu mai joacă singur restul partidei
	var rounds := 0
	var guard := 0
	if Logic.market_due(s):
		Logic.market_run(s)   # A7: Târgul de deschidere de la 1-1 (lipsea din set la A5 și A6)
	if Logic.pact_due(s):
		do_pacts(s, style)
	while not Logic.match_over(s) and guard < Logic.MAX_ROUNDS:
		guard += 1
		if s.phase == "planning":
			sample_round(s, true)
			rounds += 1
			s["style"] = style
			Logic.bot_plan(s, s.round)
			s.erase("style")
			Logic.begin_battle(s)
			s["playerTicks"] = s.get("playerTicks", 0) + s.battle.ticks
			Logic.finish_battle(s)
			if s.phase == "result":
				if s.choice != null:
					Logic.choose_reward(s, 0)
				count_loot(s, true)
				Logic.advance(s)
			else:
				continue   # jucătorul a fost eliminat: restul partidei se joacă mai jos
		else:
			count_loot(s, false)
			Logic.advance_bots(s)
			s.round += 1
		if Logic.market_due(s):
			Logic.market_run(s)
		if Logic.pact_due(s):
			do_pacts(s, style)
		if s.phase != "planning":
			sample_round(s, false)
			Logic.plan_bots(s)
			Logic.settle_round(s, null)
	return rounds


## Componentele unui loc (în inventar și pe unitățile lui): o componentă = 1, un obiect complet = 2.
static func component_total(holder: Dictionary) -> int:
	var keys: Array = holder.get("bag", []).duplicate()
	for e in Logic.owned(holder):
		keys.append_array(Logic.unit_items(e.unit))
	var n := 0
	for k in keys:
		n += 1 if Logic.components.has(k) else (2 if Logic.items.has(k) else 0)
	return n


## La începutul pregătirii: componentele pe etapă (fiecare loc în viață) și locurile goale din magazin în etapele 2–4.
## `alive` = jucătorul e în viață (magazinul lui contează doar atunci, ca în `test_t7_stock_stays_open…`).
func sample_round(s: Dictionary, player_alive: bool) -> void:
	var c := Logic.contest_round(s.round)
	var holders: Array = []
	if player_alive:
		holders.append(s)
	for id in s.seats:
		if s.players[id].hp > 0:
			holders.append(s.seats[id])
	if c.stage >= 2 and c.stage <= 4:
		var by: Array = probe.shopByStage.get(str(c.stage), [0, 0])
		for h in holders:
			probe.shopEmpty += h.shop.count(null)
			probe.shopSlots += h.shop.size()
			by[0] += h.shop.count(null)
			by[1] += h.shop.size()
			if bool(h.get("probeLocked", false)):
				probe.shopEmptyLocked += h.shop.count(null)
		probe.shopByStage[str(c.stage)] = by
	if c.label in STAGES:
		var row: Array = probe.components.get(c.label, [0, 0])
		for h in holders:
			row[0] += component_total(h)
			row[1] += 1
		probe.components[c.label] = row


## Prada rămasă pe tablă înainte de `advance` / `advance_bots` (A6: tot ce a căzut se culege), pe etapă.
func count_loot(s: Dictionary, player: bool) -> void:
	var holders: Array = s.seats.values()   # `advance` culege și prada boților (`advance_bots`)
	if player:
		holders.append(s)
	for h in holders:
		h["probeLocked"] = bool(h.get("locked", false))   # magazinul blocat trece neschimbat în runda următoare, cu locurile cumpărate goale
	var stage := str(Logic.contest_round(s.round).stage)
	var row: Dictionary = probe.loot.get(stage, {"gold": 0, "units": 0, "components": 0})
	for h in holders:
		var loot = h.get("loot")
		if not loot is Array:
			continue
		for orb in loot:
			match String(orb.get("kind", "")):
				"gold":
					row.gold += int(orb.gold)
				"unit":
					row.units += 1
				"component":
					row.components += 1
	probe.loot[stage] = row


func do_pacts(s: Dictionary, style: String) -> void:
	Logic.pact_open(s)
	for id in s.pact.offers:
		for key in s.pact.offers[id].options:
			pact_offered[key] += 1
	if s.pact.offers.has(0):
		Logic.pact_pick(s, 0, Logic.bot_pact_pick(s.pact.offers[0].options, style, Logic.bot_pact_counts(s, 0)))
	Logic.pact_step(s)


static func mean(values: Array) -> float:
	var t := 0.0
	for v in values:
		t += v
	return t / maxi(1, values.size())


## Lupte 9v9 cu forme evoluate, toate obiectele și toate efectele (scut, drenaj, zonă), generate determinist.
## Întoarce timpul de simulare, ticurile, numărul de evenimente pe tip și lupta cea mai bogată (pentru proba de cadru).
func run_9v9(count: int) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = 911
	var out: Array = []
	var heaviest := {}
	var heavy_events := 0
	var times: Array = []
	for n in count:
		var teams := [[], []]
		for side in 2:
			var front := 0
			var rear := 0
			for i in 9:
				var line: String = Logic.lines[rng.randi() % Logic.lines.size()]
				var spec: Dictionary = Logic.species[line]
				var rank: int = mini(spec.forms.size() - 1, 1 + rng.randi() % 2)
				var item = Logic.item_keys[rng.randi() % Logic.item_keys.size()]
				var unit_extra := {}
				if v1:
					var all_items: Array = Logic.items.keys()
					unit_extra = {"items": [all_items[rng.randi() % all_items.size()]]}
				var slot: int
				if spec.reach <= 1 and front < Logic.FRONT_SLOTS.size():
					slot = Logic.FRONT_SLOTS[front]
					front += 1
				else:
					slot = Logic.REAR_SLOTS[rear]
					rear += 1
				var unit := {"id": "%s%d" % ["ha"[side], i], "line": line, "rank": rank, "item": item}
				unit.merge(unit_extra)
				teams[side].append({"unit": unit, "slot": slot})
		var t0 := Time.get_ticks_usec()
		var b := Logic.combat(teams[0], teams[1])
		var us := Time.get_ticks_usec() - t0
		times.append(us / 1000.0)
		var kinds := {}
		for e in b.events:
			kinds[e.type] = kinds.get(e.type, 0) + 1
		out.append({"ticks": b.ticks, "winner": b.winner, "events": b.events.size(), "kinds": kinds, "ms": snappedf(us / 1000.0, 0.01)})
		if b.events.size() > heavy_events:
			heavy_events = b.events.size()
			heaviest = {"index": n, "home": teams[0], "away": teams[1], "ticks": b.ticks, "events": b.events.size()}
	times.sort()
	return {"count": count, "msMean": snappedf(mean(times), 0.01), "msMax": snappedf(times[-1], 0.01), "fights": out, "heaviest": heaviest}


func print_summary(r: Dictionary) -> void:
	var m: Dictionary = r.matches
	print("partide %d · %.0f ms/partidă (max %.0f) · runde %.1f (%d–%d) · PvP %d, remize %d · neutre pierdute %.1f%%" % [
		m.count, m.msPerMatch.mean, m.msPerMatch.max, m.rounds.mean, m.rounds.min, m.rounds.max, m.pvpFights, m.draws, 100.0 * m.neutralLostRate])
	print("durata la 1× pentru jucător: %.1f min (%.1f–%.1f), runde jucate %.1f" % [m.realMinutes.mean, m.realMinutes.min, m.realMinutes.max, m.playerRounds.mean])
	print("neutre pe etapă: ", JSON.stringify(m.neutral))
	print("monștri pe etichetă: ", JSON.stringify(m.pveByLabel))
	print("A7: ", JSON.stringify(m.a7))
	for st in m.styles:
		var b: Dictionary = m.styles[st]
		print("  %-8s n=%d loc mediu %.2f · top4 %.0f%% · loc 7–8 %.0f%% · câștigă %d · ★★ %.0f%% (runda %.1f) · ★★★ %.0f%% (runda %.1f) · locuri %s" % [
			st, b.n, b.meanPlace, 100 * b.top4, 100 * b.bottom2, b.wins, 100 * b.reachRank1, b.meanRoundFirstRank1, 100 * b.reachRank2, b.meanRoundFirstRank2, str(b.places)])
	for line in m.families:
		var b: Dictionary = m.families[line]
		print("  %-10s prezență %.0f%% · victorii %.0f%% · pe tabla câștigătorului %d · top4 %d · ★★★ unit-runde %d" % [line, 100 * b.presence, 100 * b.winRate, b.winnerBoards, b.top4Boards, b.rank2UnitRounds])
	for key in m.items:
		var b: Dictionary = m.items[key]
		print("  %-10s echipat %d unit-runde · victorii %.0f%% · la câștigător %d" % [key, b.equippedRounds, 100 * b.winRate, b.winnerBoards])
	print("boți, pe partidă (toți cei 7): blocări %.1f, vânzări pentru compoziție %.1f" % [m.botLocksPerMatch, m.botSellsPerMatch])
	print("loc mediu pe loc (0 = jucătorul): ", JSON.stringify(m.meanPlaceBySeat))
	print("câștigători pe stil: ", m.winnersByStyle, " · jucătorul (loc mediu pe stil): ", JSON.stringify(m.playerByStyle))
	for label in STAGES:
		var w: Dictionary = m.winnerEconomy[label]
		var a: Dictionary = m.allEconomy[label]
		print("  %s câștigător aur %.1f nv %.2f tablă %.2f | toți aur %.1f nv %.2f tablă %.2f" % [label, w.gold, w.level, w.units, a.gold, a.level, a.units])
	for st in m.styleEconomy:
		var parts: Array = []
		for label in STAGES:
			var e: Dictionary = m.styleEconomy[st][label]
			parts.append("%s aur %.0f nv %.1f valoare %.0f" % [label, e.gold, e.level, e.boardValue])
		print("  %-8s %s" % [st, " | ".join(parts)])
	var f: Dictionary = r.fights9v9
	print("9v9: %d lupte · %.2f ms medie, max %.2f ms · cea mai bogată: %d evenimente, %d ticuri" % [f.count, f.msMean, f.msMax, f.heaviest.events, f.heaviest.ticks])
