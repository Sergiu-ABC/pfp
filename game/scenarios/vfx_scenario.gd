extends RefCounted
## Rulare în fereastră (pasul G4): --resolution 1366x768 -- --scenario=vfx --shots=<folder> --tag=<t> [--speed=1|2|4]
## O luptă 6 contra 6 cu toate abilitățile (direct, splash, shield, drain, grove_guard, tidal_splash) și obiectele
## `scoarta` (thorns), `dinte` (lifesteal), `mantie` (shieldStart), `izvor` (manaStart). Capturi la intervale, apoi
## o a doua luptă sărită (fără efecte rămase). Scrie `vfx-<tag>.json` cu numărătoarea efectelor și timpii de cadru.

const Logic := preload("res://scripts/game_logic.gd")
const ABILITIES := ["direct", "splash", "shield", "drain", "grove_guard", "tidal_splash"]


static func _line_for(effect: String) -> String:
	for line in Logic.lines:
		if Logic.describe({"line": line, "rank": 1}).effect == effect:
			return line
	return ""


static func _team(tag: String, items: Array) -> Array:
	var team: Array = []
	for i in ABILITIES.size():
		var line := _line_for(ABILITIES[i])
		if line == "":
			continue
		var it: Array = [items[i]] if items[i] != "" else []
		team.append({"unit": {"id": "%s%d" % [tag, i], "line": line, "rank": 1, "item": null, "items": it}, "slot": 1 + i + (i / 3) * 0})
	return team


static func run(game: Node) -> void:
	var failures: Array[String] = []
	game.args["timer"] = "0"
	await game._wait(1.2)
	var state: Dictionary = game.state
	state.level = Logic.rules.maximumLevel
	state.board.fill(null)
	state.bench.fill(null)
	for e in _team("h", ["scoarta", "dinte", "mantie", "izvor", "", ""]):
		state.board[e.slot] = e.unit
	Logic.recount_stock(state)
	game._sync_units(false)
	game._refresh_ui()
	await game._wait(0.6)
	game.speed = float(game.args.get("speed", "1"))
	game.vfx.set_speed(game.speed)
	game.vfx.counts.clear()
	var samples := []
	var vp: RID = game.get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(vp, true)
	game.act_fight(_team("a", ["dinte", "scoarta", "", "", "mantie", "izvor"]))
	var t0 := Time.get_ticks_msec()
	var last := Time.get_ticks_usec()
	var n := 0
	while state.phase == "combat" and Time.get_ticks_msec() - t0 < 60000:
		await game.get_tree().process_frame
		var now := Time.get_ticks_usec()
		samples.append((now - last) / 1000.0)
		last = now
		var el := Time.get_ticks_msec() - t0
		if el > 900 + n * 1100 and n < 9:
			n += 1
			await game._shot("lupta-%d" % n)
			last = Time.get_ticks_usec()
	var counts: Dictionary = game.vfx.counts.duplicate()
	for kind in ["bolt", "splash", "tidal", "droplets", "shield", "grove", "drain", "heal", "mana", "thorns", "hit_big", "spark"]:
		if not counts.has(kind):
			failures.append("efectul „%s” nu a pornit niciodată" % kind)
	await game._wait(0.5)
	await game._shot("final")
	# A doua luptă, sărită: niciun efect nu rămâne și nu apar efecte noi în afară de final.
	game.vfx.counts.clear()
	if not (counts.has("end_win") or counts.has("end_lose")):
		failures.append("niciun efect de final de luptă")
	game.act_continue()
	game.vfx.counts.clear()
	game.act_fight(_team("b", ["", "", "", "", "", ""]))
	game.act_skip()
	var skip_kinds: Array = game.vfx.counts.keys()
	for kind in skip_kinds:
		if not String(kind).begins_with("end_"):
			failures.append("sărirea a pornit efectul „%s”" % kind)
	if not game.vfx.travel.is_empty():
		failures.append("proiectile rămase în zbor după salt")
	var sorted_frames := samples.duplicate()
	sorted_frames.sort()
	var total := 0.0
	for s in samples:
		total += s
	var out := {"tag": game.args.get("tag", "x"), "speed": game.speed, "qualityLevel": game.quality_level, "counts": counts, "failures": failures,
		"frames": samples.size(), "meanMs": snappedf(total / maxf(1.0, samples.size()), 0.01),
		"p99": snappedf(sorted_frames[mini(samples.size() - 1, int(0.99 * samples.size()))], 0.01), "maxMs": snappedf(sorted_frames.back(), 0.01),
		"firstFrames": samples.slice(0, 12).map(func(s): return snappedf(s, 0.01))}
	print("VFX ", JSON.stringify(out))
	if game.args.has("shots"):
		var f := FileAccess.open(game.args.shots.path_join("vfx-%s.json" % game.args.get("tag", "x")), FileAccess.WRITE)
		f.store_string(JSON.stringify(out, "  "))
		f.close()
	game.get_tree().quit(1 if not failures.is_empty() else 0)
