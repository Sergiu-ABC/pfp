extends RefCounted
## Scenariul `--scenario=online` (pasul O3): fereastra jocului e primul client, condus prin mouse simulat, un proces
## `--headless` ține serverul și altul e al doilea client, cu intenții scriptate (online_client.gd).
## Rulare: Godot --path game --resolution 1280x720 -- --scenario=online --lang=en|ro --shots=<dosar> --tag=<nume> [--port=24691]
## Fluxul: Setări → „Joacă online” → creează camera → al doilea client intră cu codul → Gata → Start → Târgul de
## deschidere → etapa 1 (rundele cu monștri) → Pactele de la 2-1 → o rundă completă (cumpărare, mutare, inspectarea
## rivalului uman, luptă, rezultat) → pregătirea următoare, cu cronometrul comparat.

const Logic := preload("res://scripts/game_logic.gd")
const SYNC_LIMIT_MS := 500

var failures := 0
var server_pid := 0
var client_pid := 0
var scratch := ""


static func run(game: Node) -> void:
	await new()._run(game)


func _check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
	print(("ok   " if ok else "FAIL ") + message)


## Așteaptă (cel mult `seconds`) ca `cond` să devină adevărată.
func _until(game: Node, cond: Callable, seconds: float) -> bool:
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < seconds * 1000.0:
		if cond.call():
			return true
		await game.get_tree().process_frame
	return cond.call()


func _read_log(path: String) -> Array:
	var out: Array = []
	if not FileAccess.file_exists(path):
		return out
	for line in FileAccess.get_file_as_string(path).split("\n"):
		if line.strip_edges() != "":
			var parsed = JSON.parse_string(line)
			if parsed is Dictionary:
				out.append(parsed)
	return out


func _drag(game: Node, from: Vector2, to: Vector2) -> void:
	await game._send_motion(from)
	await game._send_button(from, true)
	for i in range(1, 13):
		await game._send_motion(from.lerp(to, i / 12.0))
	await game._send_button(to, false)
	await game._wait(0.4)


func _set_text(edit: LineEdit, text: String) -> void:
	edit.text = text
	edit.text_changed.emit(text)


func _run(game: Node) -> void:
	var port := int(game.args.get("port", "24691"))
	var godot := OS.get_executable_path()
	var project := ProjectSettings.globalize_path("res://")
	scratch = String(game.args.get("shots", OS.get_user_data_dir())).path_join("online-%s" % game.args.get("tag", "x"))
	DirAccess.make_dir_recursive_absolute(scratch)
	var server_log := scratch.path_join("server.log")
	var client_log := scratch.path_join("client2.log")
	DirAccess.remove_absolute(client_log)
	game.args["prefix"] = "online"
	game.settings.nick = ""
	game.settings.server = "127.0.0.1:%d" % port
	game.server_edit.text = game.settings.server
	game.get_window().title = "PFP online"
	# Cronometre scurte pe server, ca proba să nu dureze minute: pregătire 14 s, rezultat 6 s.
	server_pid = OS.create_process(godot, ["--headless", "--path", project, "--", "--server", "--port=%d" % port,
		"--planning-ms=14000", "--result-ms=6000", "--neutral-ms=8000", "--pact-ms=6000", "--market-ms=3000", "--log=" + server_log])
	_check(server_pid > 0, "serverul headless pornit (pid %d, port %d)" % [server_pid, port])
	game.get_tree().create_timer(300.0).timeout.connect(func():   # plasă de siguranță: proba nu rămâne agățată
		print("ONLINE SCENARIO DIF (timp depășit)")
		for pid in [server_pid, client_pid]:
			if pid > 0:
				OS.kill(pid)
		game.get_tree().quit(1))
	await game._wait(3.0)

	# 1. Setări → „Joacă online”.
	await game._key(KEY_O)
	_check(game.settings_panel.visible, "Setări deschise cu O")
	await game._shot("01-setari-server")
	await game._click(game._center(game.btn_online))
	var ui = game.online_ui
	_check(ui.menu_panel.visible and not game.settings_panel.visible, "butonul „Joacă online” deschide panoul")
	await game._click(game._center(ui.nick_edit))
	_set_text(ui.nick_edit, "Ana")
	await game._shot("02-meniu-online")
	_check(game.settings.nick == "Ana", "porecla ține de setări")

	# 2. Creează camera.
	await game._click(game._center(ui.btn_create))
	_check(await _until(game, func(): return ui.lobby_panel.visible and ui.net != null and ui.net.code != "", 8.0), "lobby afișat cu cod")
	var code: String = ui.net.code
	_check(code.length() == 6, "codul are 6 caractere: %s" % code)
	await game._wait(0.3)
	await game._shot("03-lobby-gazda")
	await game._click(game._center(ui.btn_ready))   # Gata (și gazda)
	await game._wait(0.3)

	# 3. Al doilea client intră cu codul.
	client_pid = OS.create_process(godot, ["--headless", "--path", project, "--script", "res://scenarios/online_client.gd", "--",
		"--port=%d" % port, "--code=" + code, "--nick=Bogdan", "--log=" + client_log, "--rounds=5"])   # 1-1…1-3, 2-1, 2-2
	_check(client_pid > 0, "al doilea client pornit (pid %d)" % client_pid)
	_check(await _until(game, func(): return ui._last_lobby.has("seats") and ui._last_lobby.seats[1].kind == "human", 15.0), "al doilea om apare în lobby")
	await game._wait(1.0)
	await game._shot("04-lobby-doi-oameni")
	var seats: Array = ui._last_lobby.seats
	_check(seats[0].kind == "human" and seats[1].kind == "human" and seats[2].kind == "empty", "locurile: 2 oameni, restul libere (bot la start)")
	_check(bool(seats[1].ready), "clientul 2 s-a declarat gata")
	await game._click(game._center(ui.btn_start))

	# 4a. Târgul de deschidere (A5): partida pornește cu el; în fereastra ta iei o unitate cu clic.
	_check(await _until(game, func(): return game.session.is_online() and game.state.phase == "market" and game.market_view.active, 10.0), "partida pornește online cu Târgul de deschidere")
	await game._wait(1.2)
	await game._shot("04a-targ")
	var my_window := func() -> bool:
		return game.state.phase == "market" and game.state.get("market") != null and int(game.state.market.window) >= 0 \
			and Logic.market_window_ids(game.state, int(game.state.market.window)).has(0)
	_check(await _until(game, my_window, 30.0), "fereastra ta de alegere vine de la server")
	await game._wait(0.4)
	var picked_line := ""
	if my_window.call():
		for i in game.state.market.offers.size():
			if not bool(game.state.market.offers[i].sold) and int(game.state.market.offers[i].by) < 0:
				picked_line = String(game.state.market.offers[i].line)
				await game._click(game._screen_of(game.market_view.offers[i].view))
				break
	_check(await _until(game, func(): return Logic.owned(game.state).any(func(e): return String(e.unit.line) == picked_line), 4.0),
		"unitatea aleasă cu clic la Târg e a ta (%s)" % picked_line)

	# 4b. Etapa 1: trei runde cu monștri, fără verificări proprii; ești gata imediat și aștepți serverul.
	for r in [1, 2, 3]:
		_check(await _until(game, func(): return game.state.phase == "planning" and int(game.state.round) == r and not game.result_panel.visible, 40.0),
			"etapa 1: pregătirea rundei 1-%d" % r)
		await game._wait(0.8)
		if r == 1:
			await game._shot("04b-runda-cu-monstri")
		await game._click(game._center(game.btn_fight))
		_check(await _until(game, func(): return game.state.phase != "planning" or int(game.state.round) != r, 20.0), "etapa 1: lupta rundei 1-%d pornește" % r)

	# 4c. Pactele de la 2-1 (T4): oferta e privată, cronometrul vine de la server; alegi, apoi începe pregătirea.
	_check(await _until(game, func(): return game.state.phase == "pact" and game.pact_view.active, 60.0), "după etapa 1 vin Pactele (2-1)")
	await game._wait(0.8)
	_check(game.pact_view.cards_box.get_child_count() == 3 and game.session.seconds_left(Time.get_ticks_msec()) > 0, "oferta are 3 pacte și cronometrul serverului (%d s)" % game.session.seconds_left(Time.get_ticks_msec()))
	await game._shot("04c-pacte")
	game.act_pact_pick(1)
	_check(await _until(game, func(): return game.state.get("pacts", []).size() == 1, 4.0), "pactul ales apare în vederea ta")

	# 5. Runda: pregătire.
	_check(await _until(game, func(): return game.session.is_online() and game.state.phase == "planning" and int(game.state.round) == 4, 10.0), "pregătirea de la 2-1 începe online")
	await game._wait(1.2)
	var snap_ms := Time.get_ticks_msec()
	var my_deadline_unix := int(Time.get_unix_time_from_system() * 1000.0) + int(game.session.deadline - snap_ms)
	var first_round: int = game.state.round
	_check(game.session.seconds_left(snap_ms) > 0 and game.session.seconds_left(snap_ms) <= 14, "cronometrul serverului ajunge la client (%d s)" % game.session.seconds_left(snap_ms))
	_check(game.state.players.size() == 8 and game.state.gold >= 0, "vederea are 8 jucători și aurul propriu")
	await game._shot("05-runda-pregatire")
	var gold_before: int = game.state.gold
	var owned_before: int = Logic.owned(game.state).size()
	await game._click(game._center(game.cards[0].btn))
	_check(await _until(game, func(): return Logic.owned(game.state).size() == owned_before + 1, 4.0), "cumpărare: unitatea apare după confirmarea serverului")
	_check(game.state.gold < gold_before, "aurul scade (%d → %d)" % [gold_before, game.state.gold])
	await game._wait(0.5)
	var bench_unit = null
	for u in game.state.bench:
		if u != null:
			bench_unit = u
			break
	var view_id := String(bench_unit.id) if bench_unit != null else ""
	if bench_unit != null and Logic.deployed(game.state).size() < game.state.level:
		var slot: int = game.state.board.find(null)
		var v: Dictionary = game.views[view_id]
		await _drag(game, game._screen_of(v), game.camera.unproject_position(game.tile_pos(Logic.home_tile(slot))))
		_check(game.state.board[slot] != null and String(game.state.board[slot].id) == view_id, "mutare prin tragere: unitatea e pe tablă (prezisă local)")
		await game._wait(0.6)
		_check(game.state.board[slot] != null and String(game.state.board[slot].id) == view_id, "mutarea rămâne după confirmarea serverului")

	# C6: însoțitorii. Eu salut și mă plimb (clientul 2 trebuie să le primească).
	await game._key(KEY_Z)
	var walk_to: Vector2 = game.camera.unproject_position(Vector3(-8.3, 0, 3.0))
	await game._send_motion(walk_to)
	await game._send_button(walk_to, true, MOUSE_BUTTON_RIGHT)
	await game._send_button(walk_to, false, MOUSE_BUTTON_RIGHT)

	# 5. Inspectarea rivalului care e om.
	var rival := -1
	for id in game.state.seats:
		if bool(game.state.seats[id].human):
			rival = id
	_check(rival > 0 and game.state.seats[rival].style == "om", "rivalul uman e marcat în lista de jucători (loc %d)" % rival)
	await game._click(game._center(game.player_buttons[rival]))
	var team := Logic.team_of(game.state, game.state.players[rival])
	_check(game.visited_id == rival and game.rival_views.size() == team.size(), "inspectarea arată tabla publică a rivalului uman (%d unități)" % team.size())
	_check(not game.state.seats[rival].has("shop") and not game.state.seats[rival].has("gold"), "magazinul și aurul rivalului nu sunt la client")
	await game._shot("06-inspectare-rival-om")
	_check(await _until(game, func(): return game.rivals.shown_id == rival and game.rivals.goals.has(rival) and game.rivals.emotes_seen > 0, 4.0),
		"însoțitorul rivalului uman: destinația și emoția lui sosite online (%s, emoții %d)" % [str(game.rivals.goals.get(rival)), game.rivals.emotes_seen])
	await game._wait(0.4)
	await game._shot("06b-insotitorul-rivalului")
	await game._click(game._center(game.btn_home))
	_check(game.visited_id == 0, "înapoi la tabla proprie")

	# 6. Lupta: ready_fight; serverul începe când ambii oameni sunt gata.
	await game._click(game._center(game.btn_fight))
	_check(await _until(game, func(): return game.playback != null, 20.0), "lupta pornește din mesajul `battle` al serverului")
	_check(game.session.state_for(0).phase == "combat", "faza locală: combat")
	await game._wait(2.5)
	await game._shot("07-lupta-online")

	# A4: vizita în luptă la rivalul uman: `spectate` la server, lupta lui redată în direct, apoi înapoi acasă.
	await game._click(game._center(game.player_buttons[rival]))
	_check(game.visited_id == rival and game.watch != null, "A4: clicul pe rivalul uman, în luptă, îi cere lupta")
	_check(await _until(game, func(): return game.watch != null and game.watch.battle != null, 4.0), "A4: răspunsul `spectate` sosește de la server")
	var theirs_battle := {}
	for e in _read_log(client_log):
		if e.ev == "battle" and int(e.round) == int(game.state.round):
			theirs_battle = e
	if game.watch != null and game.watch.battle != null:
		var seen: Array = game.watch.battle.actors.map(func(a): return String(a.id))
		seen.sort()
		var want: Array = theirs_battle.get("ids", []).duplicate()
		want.sort()
		var flipped = null if theirs_battle.get("winner") == null else ("away" if theirs_battle.winner == "home" else "home")
		_check(not want.is_empty() and seen == want and game.watch.battle.winner == flipped,
			"A4: e lupta celuilalt om, cu el pe partea de sus (%d luptători, învingător %s)" % [seen.size(), str(game.watch.battle.winner)])
		_check(game.fighters.size() == seen.size() and game.watch.ends_at > 0.0, "A4: luptătorii lui pe tablă; vizita se oprește la sfârșitul fazei de pe server")
		var own_ids := {}
		for a in game.state.battle.actors:
			own_ids[String(a.id)] = true
		var foe_ok: bool = (int(game.watch.foe) == 0) == want.all(func(id): return own_ids.has(id))
		_check(foe_ok, "A4: adversarul lui (%d) se potrivește cu luptătorii" % int(game.watch.foe))
	await game._wait(1.2)
	await game._shot("07b-vizita-in-lupta")
	await game._key(KEY_ESCAPE)
	_check(game.visited_id == 0 and game.watch == null and game.playback != null, "A4: Esc revine la lupta ta, care merge mai departe")
	var bot := -1
	for id in game.state.seats:
		if not bool(game.state.seats[id].human) and id != int(game.state.opponent.id) and game.state.players[id].hp > 0:
			bot = id
			break
	game._visit_player(bot)
	_check(await _until(game, func(): return game.watch != null and game.watch.battle != null, 4.0) and game.fighters.size() > 0,
		"A4: și lupta a doi boți vine de la server (loc %d, adversar %d)" % [bot, int(game.watch.foe) if game.watch != null else -2])
	await game._wait(0.3)   # însoțitorii se pun în cadrul următor (`rivals.process`)
	if game.watch != null and game.watch.battle != null:
		var f := int(game.watch.foe)
		_check(f != 0 and not game.avatar.visible and (f < 0 or game.rivals.shown_foe == f) and game.rivals.shown_id == bot,
			"A4: ambii însoțitori: sus al rivalului, jos al adversarului lui; al tău ascuns")
	await game._wait(0.7)
	await game._shot("07c-lupta-a-doi-boti")
	await game._key(KEY_ESCAPE)
	_check(game.visited_id == 0 and game.avatar.visible, "A4: înapoi acasă, cu însoțitorul tău")
	await game._key(KEY_V)
	await game._key(KEY_V)   # 4×: redarea se termină înaintea ceasului serverului
	_check(await _until(game, func(): return game.result_panel.visible, 60.0), "rezultatul apare după redare")
	_check(game.state.phase in ["result", "complete"] and game.state.result != null, "rezultatul din `snapshot` e arătat doar acum")
	await game._wait(0.6)
	await game._shot("08-rezultat")

	# 7. Următoarea pregătire, pornită de server; cronometrele celor doi clienți comparate.
	_check(await _until(game, func(): return game.state.phase == "planning" and game.state.round != first_round and not game.result_panel.visible, 40.0),
		"runda următoare începe singură, la comanda serverului")
	await game._wait(1.0)
	await game._shot("09-runda-urmatoare")
	var second_round := int(game.state.round)
	var my_second := int(Time.get_unix_time_from_system() * 1000.0) + int(game.session.deadline - Time.get_ticks_msec())
	await game._wait(1.0)
	var theirs := {}   # runda → termenul pregătirii văzut de clientul 2
	for e in _read_log(client_log):
		if e.ev == "planning":
			theirs[int(e.round)] = int(e.deadline_unix)
	_check(theirs.has(first_round) and theirs.has(second_round), "clientul 2 a văzut ambele runde de pregătire (%s)" % str(theirs.keys()))
	for pair in [[first_round, my_deadline_unix], [second_round, my_second]]:
		if theirs.has(pair[0]):
			var diff := absi(int(theirs[pair[0]]) - int(pair[1]))
			print("ONLINE TIMER runda %d: client1=%d client2=%d diferență=%d ms" % [pair[0], pair[1], theirs[pair[0]], diff])
			_check(diff <= SYNC_LIMIT_MS, "cronometrul pregătirii, runda %d: diferență %d ms ≤ %d" % [pair[0], diff, SYNC_LIMIT_MS])
	_check(game.online_ui.indicator.visible and game.online_ui.indicator.text.contains(code), "indicatorul de conexiune arată camera și ping-ul: „%s”" % game.online_ui.indicator.text)

	var got_emote := false
	var got_move := false
	for e in _read_log(client_log):
		got_emote = got_emote or (e.ev == "emote" and e.id == "greet")
		got_move = got_move or (e.ev == "companion_move" and absf(float(e.x) + 8.3) < 0.4)
	_check(got_emote, "clientul 2 a primit salutul meu")
	_check(got_move, "clientul 2 a primit plimbarea mea")

	# 8. Plecare: înapoi la jocul local.
	game.session.leave()
	await game._wait(0.5)
	_check(not game.session.is_online(), "după plecare jocul revine la sesiunea locală")
	await game._shot("10-dupa-plecare")

	if server_pid > 0:
		OS.kill(server_pid)
	if client_pid > 0:
		OS.kill(client_pid)
	print("ONLINE SCENARIO %s (%d căderi)" % ["OK" if failures == 0 else "DIF", failures])
	game.get_tree().quit(0 if failures == 0 else 1)
