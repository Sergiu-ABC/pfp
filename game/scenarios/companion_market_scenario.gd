extends RefCounted
## Rulare în fereastră (pasul C5): --resolution 1366x768 -- --scenario=companion_market --set=v1 --settings=<fișier> --lang=en|ro --shots=<folder> --tag=<t>
## Târgul cu însoțitorii: toți pe marginea inelului, clicul pe o unitate pornește însoțitorul meu cu Run, alegerea pleacă la sosire,
## unitatea sare pe el, rivalii aleargă la alegerile lor, iar la expirare alegerea pleacă oricum.

const Logic := preload("res://scripts/game_logic.gd")


static func _check(condition: bool, message: String, failures: Array[String]) -> void:
	if not condition:
		failures.append(message)


static func _open(game: Node) -> void:
	var state: Dictionary = game.state
	state.round = 7
	state.opponent = Logic.round_opponent(state)
	state.players[0].hp = 40
	for i in range(1, state.players.size()):
		state.players[i].hp = 45 + 7 * i
	state.bag = ["ac"]
	Logic.recount_stock(state)
	Logic.market_open(state)
	game._sync_market()


static func run(game: Node) -> void:
	var failures: Array[String] = []
	if not Logic.v1_active:
		push_error("COMPANION_MARKET cere --set=v1.")
		game.get_tree().quit(1)
		return
	game.args["timer"] = "0"
	await game._wait(1.5)
	var state: Dictionary = game.state
	var avatar = game.avatar
	game._set_avatar(5)
	await game._wait(2.4)
	if game.args.has("perf"):
		await _perf(game)
		return
	var home: Vector3 = avatar.home
	_open(game)
	await game._wait(1.8)
	var view = game.market_view
	_check(view.active and view.companions.size() == state.players.size() - 1, "7 rivali + al meu pe margine (%d)" % view.companions.size(), failures)
	_check(avatar.position.distance_to(view._rim_pos(0)) < 0.1, "al meu e pe margine", failures)
	await game._shot("1-rim")
	game._market_advance()
	await game._wait(0.5)
	var target := 2
	var line: String = state.market.offers[target].line
	await game._click(game._screen_of(view.offers[target].view))
	await game._wait(0.2)
	_check(view.pending == target or state.market.picks.has(0), "clicul pornește însoțitorul, nu alege încă (pending %d)" % view.pending, failures)
	_check(not state.market.picks.has(0) and avatar.mode == "walk" and avatar.current == "run", "aleargă spre unitate (%s/%s)" % [avatar.mode, avatar.current], failures)
	await game._shot("2-running")
	var guard := 0
	while not state.market.picks.has(0) and guard < 40:
		guard += 1
		await game._wait(0.1)
	_check(state.market.picks.get(0, -1) == target, "alegerea a plecat la sosire (după %d zecimi)" % guard, failures)
	await game._wait(0.15)
	await game._shot("3-hop")
	await game._wait(1.8)
	_check(avatar.position.distance_to(view._rim_pos(0)) < 0.6, "s-a întors pe margine (%s)" % str(avatar.position), failures)
	_check(view.offers[target].taken, "unitatea a plecat de pe masă", failures)
	# rivalii aleargă la alegerile lor
	game._market_advance()
	var saw_rival_run := false
	for i in 12:
		await game._wait(0.12)
		for id in view.companions:
			if view.companions[id].mode == "walk" and view.companions[id].current == "run":
				saw_rival_run = true
		if i == 4 and saw_rival_run:
			await game._shot("4-rivals-run")
	_check(saw_rival_run, "un rival aleargă spre alegerea lui", failures)
	var guard2 := 0
	while state.phase == "market" and guard2 < 12:
		guard2 += 1
		game._market_advance()
		await game._wait(0.5)
	await game._wait(1.0)
	_check(not view.active and view.companions.is_empty(), "rivalii dispar la ieșirea din Târg", failures)
	_check(avatar.position.distance_to(home) < 0.1 and avatar.can_step.is_valid(), "însoțitorul meu e înapoi acasă, cu zona de mers (%s)" % str(avatar.position), failures)
	await game._shot("5-back")

	# expirare: cu sub o secundă rămasă alegerea pleacă înainte de sosire
	state.phase = "planning"
	state.market = null
	_open(game)
	await game._wait(1.5)
	game._market_advance()
	await game._wait(0.5)
	var t2 := 5
	view.go(t2)
	game.session.deadline = Time.get_ticks_msec() + 800.0
	await game._wait(0.4)
	_check(state.market != null and state.market.picks.get(0, -1) == t2, "la expirare alegerea pleacă oricum", failures)
	await game._wait(1.0)
	await game._shot("6-expiry")
	for f in failures:
		push_error("COMPANION_MARKET %s" % f)
	if failures.is_empty():
		print("COMPANION_MARKET OK")
	game.get_tree().quit(0 if failures.is_empty() else 1)


## `--perf`: 8 însoțitori (cei 7 ai rivalilor și al meu, cu cai și oameni) la Târg; măsoară cadrele cât aleargă și iau unități.
static func _perf(game: Node) -> void:
	_open(game)
	await game._wait(1.5)
	var view = game.market_view
	game._market_advance()
	var times: Array = []
	var last := Time.get_ticks_usec()
	var end := last + 6_000_000
	var went := false
	while Time.get_ticks_usec() < end:
		await game.get_tree().process_frame
		var t := Time.get_ticks_usec()
		times.append((t - last) / 1000.0)
		last = t
		if not went and t > end - 5_000_000:
			went = true
			view.go(2)
	times.sort()
	var mean := 0.0
	for x in times:
		mean += x
	mean /= maxf(1.0, times.size())
	var out := {"companions": view.companions.size() + 1, "frames": times.size(), "fps": 1000.0 / mean, "meanMs": mean,
		"p99": times[int(times.size() * 0.99)], "maxMs": times.back(), "adapter": RenderingServer.get_video_adapter_name(), "size": [get_size(game)]}
	print("PERF_MARKET ", JSON.stringify(out))
	if game.args.has("shots"):
		var f := FileAccess.open(String(game.args.shots).path_join("perf-market-%s.json" % game.args.get("tag", "x")), FileAccess.WRITE)
		if f != null:
			f.store_string(JSON.stringify(out))
	game.get_tree().quit(0)


static func get_size(game: Node) -> Vector2:
	return game.get_viewport().get_visible_rect().size
