extends SceneTree
## Simulare rapidă de partide întregi, fără ecran: jucătorul e condus de același cod de decizie ca boții.
##   godot --headless --path game --script res://tests/sim_match.gd -- --seeds=1,2,3 --style=nivel
## Scrie pe fiecare rând: sămânța, runde, locul jucătorului, clasamentul, nivelurile finale, timpul.

const Logic := preload("res://scripts/game_logic.gd")


func _initialize() -> void:
	Logic.load_data()
	var args := {}
	for a in OS.get_cmdline_user_args():
		var kv := a.trim_prefix("--").split("=", true, 1)
		args[kv[0]] = kv[1] if kv.size() > 1 else "1"
	var style: String = args.get("style", "economie")
	for text in String(args.get("seeds", "1")).split(","):
		var t0 := Time.get_ticks_msec()
		var s := Logic.create(int(text))
		var rounds := play(s, style)
		var order: Array = []
		for p in Logic.ranking(s):
			order.append("%s:%d" % [p.name, s.standings[p.id].place if s.standings.has(p.id) else 0])
		var peak := {}
		for h in s.history:
			for id in h.teams:
				var t: Dictionary = h.teams[id]
				var p: Array = peak.get(id, [0, 0, 0])
				peak[id] = [maxi(p[0], t.level), maxi(p[1], t.units), maxi(p[2], t.rank)]
		var nl := 0
		var nt := 0
		var draws := 0
		var ghosts := 0
		for h in s.history:
			for f in h.fights:
				if h.neutral:
					nt += 1
					nl += int(f.winner != "home")
				draws += int(f.winner == null)
				ghosts += int(f.ghost)
		print("  neutre pierdute %d/%d, remize %d, fantome %d" % [nl, nt, draws, ghosts])
		var styles: Array = []
		for id in s.seats:
			styles.append("%s=%s%s" % [s.players[id].name, s.seats[id].style.substr(0, 3), str(peak.get(id))])
		print("seed=%s runde jucător=%d runde total=%d loc=%s ms=%d | %s | tu%s | %s" % [text, rounds, s.history.size(), str(s.result.placement), Time.get_ticks_msec() - t0, " ".join(order), str(peak.get(0)), " ".join(styles)])
	quit(0)


## Joacă o partidă cap-coadă: pregătire automată, luptă, alegerea primului obiect, avansare.
static func play(s: Dictionary, style: String) -> int:
	var rounds := 0
	while s.phase == "planning" and rounds < Logic.MAX_ROUNDS:
		rounds += 1
		s["style"] = style
		Logic.bot_plan(s, s.round)
		s.erase("style")
		var t0 := Time.get_ticks_msec()
		Logic.begin_battle(s)
		var t1 := Time.get_ticks_msec()
		s["playerTicks"] = s.get("playerTicks", 0) + s.battle.ticks
		Logic.finish_battle(s)
		for a in OS.get_cmdline_user_args():
			if a.begins_with("--watch="):
				var seat: Dictionary = s.seats[int(a.split("=")[1])]
				var units: Array = []
				for e in Logic.owned(seat):
					units.append("%s%d%s" % [e.unit.line.substr(0, 4), e.unit.rank, "*" if e.zone == "board" else ""])
				print("  %s nv%d aur%d PV%d %s | magazin %s" % [Logic.contest_round(s.round).label, seat.level, seat.gold, s.players[seat.id].hp, " ".join(units), str(seat.shop)])
		if OS.get_cmdline_user_args().has("--trace"):
			var lv: Array = []
			for id in s.seats:
				lv.append("%d/%d/%d" % [s.seats[id].level, s.seats[id].gold, Logic.deployed(s.seats[id]).size()])
			print("  %s  lupta %d ms, restul %d ms, tick %d, PV %s, boți nv/aur/tablă %s" % [Logic.contest_round(s.round).label, t1 - t0, Time.get_ticks_msec() - t1, s.battle.ticks, str(s.players.map(func(p): return p.hp)), " ".join(lv)])
		if s.phase == "complete":
			break
		if s.choice != null:
			Logic.choose_reward(s, 0)
		Logic.advance(s)
	return rounds
