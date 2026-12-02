extends SceneTree
## Echivalență și robustețe online (pasul O4). Rulare:
##   godot --headless --path game --script res://tests/net_equivalence.gd -- [--port=24790] [--work=<dosar>]   (sau: npm run test:net)
##
## Pornește un server headless (cronometre scurte) și, ca procese separate, clienți headless (net_client.gd) cu intenții
## scriptate: 5 camere cu 2 oameni pe semințele 1–5 (câte un caz de robustețe în fiecare) și 5 camere cu un om pe
## aceleași semințe. Serverul își salvează jurnalul fiecărei camere (`--journals`). Testul rejoacă jurnalul într-o
## cameră fără rețea (Room.replay, ceas simulat) și compară: amprenta stării finale, jurnalele luptelor și finalul
## primite de clienți. Cu un singur om compară și cu LocalSession, fără câmpurile online, human, connected și fightLogs.

const Logic := preload("res://scripts/game_logic.gd")
const Room := preload("res://scripts/net/room.gd")
const LocalSession := preload("res://scripts/session/local_session.gd")

const PLANNING_MS := 1500
const COMBAT_MS := 1200
const MARKET_MS := 700   # T3: previzualizarea și fiecare fereastră a Târgului
const IGNORED_KEYS := ["online", "human", "connected", "fightLogs"]

var port := 24790
var work := ""
var godot := ""
var project := ""
var server_pid := 0
var pids: Array = []
var results: Array = []      # {name, ok, detail}
var server_lines: Array = []

# camera: id, sămânța așteptată, oameni, steagurile fiecărui client
var rooms := [
	{"id": "R1", "seed": 1, "host": {"flags": "early,pick"}, "join": {"flags": "early"}},
	{"id": "R2", "seed": 2, "host": {"flags": "early,pick,emote,elim"}, "join": {"flags": "spectate"}},
	{"id": "R3", "seed": 3, "host": {"flags": "invalid,pick"}, "join": {"flags": "edge"}},
	{"id": "R4", "seed": 4, "host": {"flags": "dc_plan,pick"}, "join": {"flags": "dc_combat,early"}},
	{"id": "R5", "seed": 5, "host": {"flags": "early,pick", "lag": 150, "loss": 5}, "join": {"flags": "flood,early"}},
	{"id": "S1", "seed": 1, "host": {"flags": "early,pick"}},
	{"id": "S2", "seed": 2, "host": {"flags": "pick"}},
	{"id": "S3", "seed": 3, "host": {"flags": "early"}},
	{"id": "S4", "seed": 4, "host": {"flags": "early,pick"}},
	{"id": "S5", "seed": 5, "host": {"flags": "early,pick"}},
]


func _initialize() -> void:
	_run()


func _run() -> void:
	for a in OS.get_cmdline_user_args():
		var kv: PackedStringArray = a.trim_prefix("--").split("=", true, 1)
		if kv[0] == "port":
			port = int(kv[1])
		elif kv[0] == "work":
			work = kv[1]
	if work == "":
		work = ProjectSettings.globalize_path("user://net_test")
	DirAccess.make_dir_recursive_absolute(work)
	for f in DirAccess.get_files_at(work):
		DirAccess.remove_absolute(work.path_join(f))
	DirAccess.make_dir_recursive_absolute(work.path_join("journals"))
	for f in DirAccess.get_files_at(work.path_join("journals")):
		DirAccess.remove_absolute(work.path_join("journals").path_join(f))
	godot = OS.get_executable_path()
	project = ProjectSettings.globalize_path("res://")
	Logic.load_data("res://data/rules.json", "res://data/economy.json", true, false, true)   # profilul v1, ca serverul

	var seeds: Array = []
	for r in rooms:
		seeds.append(str(r.seed))
	var log_path := work.path_join("server.log")
	server_pid = OS.create_process(godot, ["--headless", "--path", project, "--", "--server", "--port=%d" % port,
		"--planning-ms=%d" % PLANNING_MS, "--result-ms=400", "--neutral-ms=600", "--final-ms=1500", "--combat-ms=%d" % COMBAT_MS, "--market-ms=%d" % MARKET_MS,
		"--journals=" + work.path_join("journals"), "--log=" + log_path, "--seeds=" + ",".join(seeds)])
	_check("serverul pornește", server_pid > 0, "pid %d" % server_pid)
	if not await _wait_for(func(): return _read(log_path).contains("server pornit"), 30.0):
		_check("serverul ascultă", false, "fără răspuns în 30 s")
		_finish()
		return

	var clients: Array = []   # {room, role, pid, out}
	for i in rooms.size():
		var room: Dictionary = rooms[i]
		var solo := not room.has("join")
		var code_file := work.path_join(room.id + ".code")
		clients.append(_launch_client(room, "host", {"code-file": code_file, "expect": 1 if solo else 2}))
		if not await _wait_for(func(): return FileAccess.file_exists(code_file) and _read(code_file).length() == 6, 40.0):
			_check("camera %s creată" % room.id, false, "fără cod")
			continue
		if not solo:
			clients.append(_launch_client(room, "join", {"code": _read(code_file)}))
		# următoarea cameră pornește după ce această partidă a început: sămânța fiecăreia vine din coadă, în ordine
		if not await _wait_for(func(): return _count(_read(log_path), "partidă pornită") >= i + 1, 40.0):
			_check("partida %s pornește" % room.id, false, "serverul n-a pornit-o")
	# așteaptă clienții
	var deadline := Time.get_ticks_msec() + 300000
	while Time.get_ticks_msec() < deadline:
		var running := 0
		for c in clients:
			if OS.is_process_running(int(c.pid)):
				running += 1
		if running == 0:
			break
		await create_timer(0.5).timeout
	for c in clients:
		if OS.is_process_running(int(c.pid)):
			OS.kill(int(c.pid))
			_check("client %s/%s terminat" % [c.room.id, c.role], false, "încă rula după 300 s")
	# jurnalele se scriu la închiderea camerei (final-ms după final)
	await _wait_for(func(): return DirAccess.get_files_at(work.path_join("journals")).size() >= rooms.size(), 30.0)
	await create_timer(0.3).timeout
	server_lines = _read(log_path).split("\n")
	OS.kill(server_pid)

	_analyze(clients)
	_finish()


func _launch_client(room: Dictionary, role: String, extra: Dictionary) -> Dictionary:
	var spec: Dictionary = room[role]
	var out := work.path_join("%s_%s.json" % [room.id, role])
	var nick := "%s%s" % [room.id, "A" if role == "host" else "B"]
	var args := ["--headless", "--path", project, "--script", "res://tests/net_client.gd", "--", "--port=%d" % port,
		"--role=" + role, "--nick=" + nick, "--avatar=" + ("1" if role == "host" else "3"), "--out=" + out, "--flags=" + String(spec.flags), "--timeout=240"]
	if spec.has("lag"):
		args.append("--lag=%d" % int(spec.lag))
		args.append("--loss=%d" % int(spec.loss))
	for k in extra:
		args.append("--%s=%s" % [k, str(extra[k])])
	var pid := OS.create_process(godot, args)
	pids.append(pid)
	return {"room": room, "role": role, "pid": pid, "out": out}


# ───────────────────────── analiza ─────────────────────────

func _analyze(clients: Array) -> void:
	var by_code := {}
	for f in DirAccess.get_files_at(work.path_join("journals")):
		var data = JSON.parse_string(_read(work.path_join("journals").path_join(f)))
		if data is Dictionary:
			by_code[String(data.code)] = data
	var outs := {}   # "R1_host" -> JSON
	for c in clients:
		var key := "%s_%s" % [c.room.id, c.role]
		var o = JSON.parse_string(_read(c.out)) if FileAccess.file_exists(c.out) else null
		outs[key] = o if o is Dictionary else {}
		_check("%s: clientul a terminat și a primit finalul" % key, o is Dictionary and not bool(o.get("timed_out", true)) and not o.final.is_empty(),
			"fișier lipsă sau fără final" if not o is Dictionary else str(o.get("events", []).slice(-3)))
	var replays := {}
	var market_picks := 0
	var pact_picks := 0
	var pact_rerolls := 0
	var live_intents := 0
	for room in rooms:
		var host: Dictionary = outs.get(room.id + "_host", {})
		var code := String(host.get("code", ""))
		var data: Dictionary = by_code.get(code, {})
		if data.is_empty():
			_check("%s: jurnalul camerei a fost salvat" % room.id, false, "cod %s" % code)
			continue
		_check("%s: sămânța camerei e %d" % [room.id, room.seed], int(data.seed) == int(room.seed), "obținut %s" % str(data.seed))
		var replay: RefCounted = Room.replay(data.journal, data.cfg)
		replays[room.id] = {"room": replay, "data": data}
		_check("%s: rejucarea ajunge în final" % room.id, replay.phase == "final", replay.phase)
		_check("%s: starea finală rejucată = starea serverului (amprentă)" % room.id,
			String(data.digest) != "" and replay.final_digest == String(data.digest), "server %s… rejucare %s…" % [String(data.digest).substr(0, 10), replay.final_digest.substr(0, 10)])
		var steps := 0   # T3: Târgul apare în jurnal (ferestre expirate) și cel puțin o alegere de om a fost acceptată
		var picks := 0
		for e in Room._ints(data.journal):
			if e.k == "market_step":
				steps += 1
			elif e.k == "intent" and e.type == "market_pick":
				picks += 1
		market_picks += picks
		for e in Room._ints(data.journal):
			if e.k == "intent" and String(e.phase) == "combat":
				live_intents += 1   # T9: cumpărături, reroll-uri și lacăte acceptate în luptă
		var pact_steps := 0   # T4: Pactele apar în jurnal (închideri) și omul a ales / a schimbat oferta
		for e in Room._ints(data.journal):
			if e.k == "pact_step":
				pact_steps += 1
			elif e.k == "intent" and e.type == "pact_pick":
				pact_picks += 1
			elif e.k == "intent" and e.type == "pact_reroll":
				pact_rerolls += 1
		_check("%s: jurnalul conține Pactele (%d închideri)" % [room.id, pact_steps], pact_steps >= 1, "închideri %d" % pact_steps)   # câte rânduri de Pacte apucă un om (2-1, 3-2, 4-2) depinde de cât rezistă în partidă
		_check("%s: jurnalul conține Târgul (%d pași, %d alegeri ale oamenilor)" % [room.id, steps, picks], steps > 0, "pași %d" % steps)
		for role in ["host", "join"]:
			var o: Dictionary = outs.get("%s_%s" % [room.id, role], {})
			if not o.is_empty():
				_compare_client(room.id, role, o, replay)
		if not room.has("join"):
			_compare_local(room.id, data, replay)
	_check("Târgul: oamenii au ales în ferestrele lor (%d alegeri acceptate în toate camerele)" % market_picks, market_picks > 0)
	_check("Pactele: oamenii au ales și au schimbat oferta (%d alegeri, %d reroll-uri acceptate)" % [pact_picks, pact_rerolls], pact_picks > 0 and pact_rerolls > 0)
	_check("T9: intenții de magazin acceptate în luptă, în jurnale (%d)" % live_intents, live_intents > 0)
	_cases(outs, replays)


## Jurnalele de luptă și finalul primite de un client trebuie să fie cele ale rejucării, pentru locul lui.
func _compare_client(room_id: String, role: String, o: Dictionary, replay: RefCounted) -> void:
	var seat := int(o.seat)
	var want_battles := {}
	var want_final := ""
	for m in replay.captured:
		if int(m.to) != seat:
			continue
		if m.type == "battle":
			want_battles[str(int(m.data.round))] = _hash({"round": m.data.round, "opponent": m.data.opponent, "log": m.data.log})
		elif m.type == "final":
			want_final = _hash(m.data)
	var same := 0
	var bad: Array = []
	for r in o.battles:
		if want_battles.get(r, "") == o.battles[r].hash:
			same += 1
		else:
			bad.append(r)
	_check("%s/%s: %d jurnale de luptă primite = jurnalele rejucate" % [room_id, role, o.battles.size()], bad.is_empty() and same > 0, "diferă rundele %s" % str(bad))
	_check("%s/%s: finalul primit = finalul rejucat (clasament, sămânță, istoric)" % [room_id, role], want_final != "" and String(o.final.hash) == want_final)
	# T5: avatarul trimis în hello ajunge în lobby și în datele publice ale locului; botul primește unul fix după loc.
	var mine := int(o.avatar)
	var seat_av: Dictionary = o.get("seat_avatars", {})
	var bad_seats: Array = []
	for j in replay.capacity():
		if j == seat:
			continue
		var id: int = seat if j == 0 else j   # locurile 0 și `seat` își schimbă locul în vederea clientului
		var want: int = int(replay.avatar_of(j))
		if int(seat_av.get(str(id), -1)) != want:
			bad_seats.append("%d (vede %s, vrea %d)" % [id, str(seat_av.get(str(id), "?")), want])
	_check("%s/%s: avatarele locurilor din date publice = cele din jurnalul rejucat" % [room_id, role], bad_seats.is_empty() and seat_av.size() == replay.capacity() - 1, str(bad_seats))
	_check("%s/%s: lobby-ul purta avatarele alese" % [room_id, role], not o.lobby_avatars.is_empty() and o.lobby_avatars.map(func(x): return int(x)).has(mine), str(o.lobby_avatars))


## Un singur om: aceleași intenții prin LocalSession dau aceeași stare, aceleași jurnale de luptă și același clasament.
func _compare_local(room_id: String, data: Dictionary, replay: RefCounted) -> void:
	var entries: Array = Room._ints(data.journal)
	var start: Dictionary = entries[0]
	var s := LocalSession.new(int(start.seed))
	s.state.players[0].name = String(start.nicks[0])
	s.open_start_if_due()   # A5: Târgul de deschidere (v1), altfel T4: 2-1 începe cu Pacte, ca în cameră
	var logs := {}
	s.battle_log.connect(func(r: int, b: Dictionary): logs[str(r)] = _hash({"actors": b.actors, "events": b.events, "winner": b.winner, "ticks": b.ticks}))
	var pending_advance := false
	var failed := ""
	for e in entries:
		if pending_advance and e.k != "auto_reward" and e.k != "round_end":
			pending_advance = false
			if not Logic.match_over(s.state):
				s.intent("advance")
		match e.k:
			"intent":
				var r: Dictionary = s.intent(String(e.type), e.args)
				if not r.ok and failed == "":
					failed = "intenția %s (runda %d) respinsă local: %s" % [e.type, int(e.round), r.message]
			"end_planning":
				s.intent("begin_battle")
			"end_combat":
				s.intent("finish_battle")   # T9: după intențiile din luptă, ca la sfârșitul redării în cameră
			"round_end":
				pending_advance = true
			"market_step":
				s.market_step()   # T3: sfârșitul previzualizării sau al unei ferestre a Târgului
			"pact_step":
				s.pact_step()     # T4: închiderea Pactelor (expirare sau toți oamenii au ales)
			"auto_reward":
				s.intent("choose_reward", {"index": int(e.index)})
	var local_state = _normalized(s.state)
	var room_state = _normalized(replay.state)
	_check("%s: toate intențiile acceptate de server sunt acceptate și de LocalSession" % room_id, failed == "", failed)
	var same_state := JSON.stringify(local_state, "", true) == JSON.stringify(room_state, "", true)
	_check("%s: starea finală = LocalSession (fără online, human, connected, fightLogs)" % room_id, same_state, _first_diff(local_state, room_state))
	var want_logs := {}
	for m in replay.captured:
		if m.type == "battle" and int(m.to) == 0:
			want_logs[str(int(m.data.round))] = _hash({"actors": m.data.log.actors, "events": m.data.log.events, "winner": m.data.log.winner, "ticks": m.data.log.ticks})
	_check("%s: %d jurnale de luptă = LocalSession" % [room_id, logs.size()], logs == want_logs and logs.size() > 0,
		"local %d, cameră %d" % [logs.size(), want_logs.size()])
	_check("%s: clasamentul = LocalSession" % room_id, JSON.stringify(Logic.ranking(s.state), "", true) == JSON.stringify(Logic.ranking(replay.state), "", true))


func _normalized(v):
	match typeof(v):
		TYPE_DICTIONARY:
			var out := {}
			for k in v:
				if IGNORED_KEYS.has(k):
					continue
				out[k] = _normalized(v[k])
			return out
		TYPE_ARRAY:
			return v.map(func(x): return _normalized(x))
	return v


func _first_diff(a, b, path := "") -> String:
	if typeof(a) != typeof(b):
		return "%s: tip diferit" % path
	if a is Dictionary:
		for k in a:
			if not b.has(k):
				return "%s/%s lipsește din cameră" % [path, str(k)]
			var d := _first_diff(a[k], b[k], "%s/%s" % [path, str(k)])
			if d != "":
				return d
		for k in b:
			if not a.has(k):
				return "%s/%s lipsește local" % [path, str(k)]
		return ""
	if a is Array:
		if a.size() != b.size():
			return "%s: lungimi %d și %d" % [path, a.size(), b.size()]
		for i in a.size():
			var d := _first_diff(a[i], b[i], "%s[%d]" % [path, i])
			if d != "":
				return d
		return ""
	return "" if a == b else "%s: %s ≠ %s" % [path, str(a), str(b)]


# ───────────────────────── cazurile de robustețe ─────────────────────────

func _phase_at(journal: Array, index: int) -> String:
	var ph := "planning"
	for i in index:
		match journal[i].k:
			"start", "round_end":
				ph = "planning"
			"end_planning":
				ph = "combat"
			"end_combat":
				ph = "result"
	return ph


func _cases(outs: Dictionary, replays: Dictionary) -> void:
	var log_text := "\n".join(server_lines)

	# 1. intenții invalide, din altă fază, pentru alt loc
	var h: Dictionary = outs.get("R3_host", {})
	if not h.is_empty():
		var unresolved: Array = []
		var wrong: Array = []
		var counted := 0
		for p in h.probes:
			if bool(p.get("silent", false)):
				if bool(p.resolved):
					wrong.append(p.name + " (a primit răspuns)")
				continue
			if not bool(p.resolved):
				unresolved.append(p.name)
				continue
			if bool(p.get("stale", false)):
				continue   # serverul trecuse în altă fază până la sosirea sondei (lag); ack-ul poartă faza
			if p.expect.is_empty():
				continue   # seat falsificat: orice rezultat e bun, atâta timp cât starea rămâne echivalentă
			counted += 1
			if bool(p.ok) or not p.expect.has(p.message):
				wrong.append("%s → ok=%s %s" % [p.name, str(p.ok), p.message])
		_check("invalide: %d intenții invalide/din altă fază/străine respinse cu mesajul așteptat" % counted, wrong.is_empty() and unresolved.is_empty() and counted >= 40,
			"greșite %s, fără răspuns %s" % [str(wrong.slice(0, 4)), str(unresolved.slice(0, 4))])
		var codes := {}
		for e in h.errors:
			codes["%s|%s" % [e.code, e.message]] = true
		for want in [["unknown", "Mesaj necunoscut."], ["duplicate_hello", "deja hello"], ["in_room", "Ești deja într-o cameră."], ["refused", Room.E_PHASE]]:
			var found := false
			for k in codes:
				if k.begins_with(want[0] + "|") and k.contains(want[1]):
					found = true
			_check("invalide: serverul răspunde cu eroarea „%s”" % want[0], found, str(codes.keys()))
		_check("invalide: mesajul de peste 4 KB e ignorat și numărat ca depășire", log_text.contains("mesaj prea mare"))
		_check("invalide: respingerile apar în jurnalul serverului, cu motiv", log_text.contains("intenție respinsă") and log_text.contains("motiv="))

	# 2. intenții în ultimele 100 ms ale cronometrului
	var j: Dictionary = outs.get("R3_join", {})
	if not j.is_empty() and replays.has("R3"):
		var journal: Array = Room._ints(replays.R3.data.journal)
		var accepted := 0
		var expired := 0
		var live := 0   # T9: după sfârșitul pregătirii, lacătul e acceptat ca intenție din luptă (faza „combat” în jurnal)
		var odd: Array = []
		var end_of := {}   # runda -> t al end_planning
		for e in journal:
			if e.k == "end_planning":
				end_of[int(e.round)] = int(e.t)
		var in_journal := {}
		for e in journal:
			if e.k == "intent" and int(e.seat) == 1:
				in_journal[int(e.seq)] = e
		var last_accept_gap := 99999
		for e in j.edge:
			if bool(e.get("ok", false)):
				accepted += 1
				var entry = in_journal.get(int(e.seq))
				if entry == null:
					odd.append("seq %d acceptat, dar lipsește din jurnal" % int(e.seq))
				elif String(entry.phase) == "combat":
					live += 1
					accepted -= 1
				elif end_of.has(int(entry.round)):
					var gap: int = int(end_of[int(entry.round)]) - int(entry.t)
					last_accept_gap = mini(last_accept_gap, gap)
					if gap < 0 or String(entry.phase) != "planning":
						odd.append("seq %d acceptat după expirare (%d ms)" % [int(e.seq), gap])
			elif e.get("ok") == null:
				odd.append("seq %d fără ack" % int(e.seq))
			else:
				expired += 1
				if not [Room.E_EXPIRED, Room.E_PHASE, Room.E_ELIMINATED].has(String(e.message)):
					odd.append("seq %d respins cu alt motiv: %s" % [int(e.seq), String(e.message)])
				if in_journal.has(int(e.seq)):
					odd.append("seq %d respins, dar în jurnal" % int(e.seq))
		_check("100 ms: %d intenții acceptate în pregătire, %d respinse (expirat), %d acceptate în luptă (T9); cele din pregătire au t < sfârșitul ei (min. %d ms înainte)" % [accepted, expired, live, last_accept_gap],
			odd.is_empty() and accepted > 0 and expired + live > 0 and j.edge.size() >= 16, str(odd.slice(0, 4)))

	# 3. deconectare în pregătire și în luptă, cu reconectare cu token
	var r4h: Dictionary = outs.get("R4_host", {})
	var r4j: Dictionary = outs.get("R4_join", {})
	if replays.has("R4") and not r4h.is_empty() and not r4j.is_empty():
		var journal4: Array = Room._ints(replays.R4.data.journal)
		var dc_phases: Array = []
		var rc_phases: Array = []
		for i in journal4.size():
			if journal4[i].k == "disconnect":
				dc_phases.append("%d:%s" % [int(journal4[i].seat), _phase_at(journal4, i)])
			elif journal4[i].k == "reconnect":
				rc_phases.append("%d:%s" % [int(journal4[i].seat), _phase_at(journal4, i)])
		_check("reconectare în pregătire: gazda a revenit cu token (jurnal: deconectat %s, reconectat %s)" % [str(dc_phases), str(rc_phases)],
			int(r4h.reconnects) >= 1 and dc_phases.has("0:planning") and rc_phases.has("0:planning"))
		var snap: Dictionary = r4h.after_reconnect[0] if not r4h.after_reconnect.is_empty() else {}
		_check("reconectare în pregătire: primește `snapshot` de pregătire cu timp rămas", snap.get("phase", "") == "planning" and int(snap.get("remaining", 0)) > 0, str(snap))
		var resumed := 0
		for r in r4j.battles:
			if int(r4j.battles[r].elapsed) > 0:
				resumed += 1
		_check("reconectare în luptă: al doilea om a revenit în luptă și a primit jurnalul cu elapsedMs > 0 (%d)" % resumed,
			int(r4j.reconnects) >= 1 and dc_phases.has("1:combat") and rc_phases.has("1:combat") and resumed >= 1, "%s %s" % [str(dc_phases), str(rc_phases)])

	# 4. latență 150 ms și 5% pierdere (strat de întârziere în client)
	var r5h: Dictionary = outs.get("R5_host", {})
	if not r5h.is_empty():
		var ratio := float(r5h.accepted) / maxf(1.0, float(r5h.sent_intents))
		_check("latență 150 ms + 5%% pierdere: clientul termină partida; RTT mediu %d ms; %d din %d intenții acceptate" % [int(r5h.rtt_avg), int(r5h.accepted), int(r5h.sent_intents)],
			not r5h.final.is_empty() and int(r5h.rtt_avg) >= 250 and int(r5h.accepted) > 0 and ratio > 0.4)

	# 5. un client trimite 100 de intenții pe secundă
	var r5j: Dictionary = outs.get("R5_join", {})
	if not r5j.is_empty():
		_check("flood: clientul a trimis %d intenții cu 100/s (limita serverului: 20/s)" % int(r5j.flood_sent), int(r5j.flood_sent) >= 25)
		_check("flood: serverul numără depășirile și închide conexiunea (3/3)", log_text.contains("(3/3)") and log_text.contains("prea multe depășiri"))
		_check("flood: clientul reconectat cu token joacă mai departe până la final", int(r5j.closes) >= 1 and int(r5j.reconnects) >= 1 and not r5j.final.is_empty(), str(r5j.events.slice(-4)))
		var ok_during := 0
		for e in r5j.events:
			ok_during += 1 if String(e).contains("flood") else 0
		_check("flood: celălalt jucător (cu latență) nu e afectat și ajunge la final", not r5h.is_empty() and not r5h.final.is_empty())

	# 5b. A6: culesul globurilor intră în jurnal și în rejucare; la final nu rămâne niciun glob necules
	var collected := 0
	var orbs_sent := 0
	for k in outs:
		orbs_sent += int(outs[k].get("orbs_sent", 0))
	for id in replays:
		for e in Room._ints(replays[id].data.journal):
			if e.k == "intent" and String(e.type) == "collect_orb":
				collected += 1
	_check("collect_orb: %d globuri culese de clienți (%d trimise) sunt în jurnale și în rejucare" % [collected, orbs_sent], collected > 0 and orbs_sent > 0)
	var r3: Dictionary = outs.get("R3_host", {})
	var twice: Array = r3.get("probes", []).filter(func(p): return String(p.name) == "collect_orb de două ori" and bool(p.resolved) and not bool(p.get("stale", false)))
	_check("collect_orb: același glob de două ori e respins (%d sonde)" % twice.size(), twice.size() > 0 and twice.all(func(p): return not bool(p.ok)), str(twice.slice(0, 2)))

	# 6. C4: emoțiile sunt cosmetice, validate și limitate la una pe secundă; celălalt om o primește cu locul din vederea lui
	var r2h: Dictionary = outs.get("R2_host", {})
	var r2j: Dictionary = outs.get("R2_join", {})
	if not r2h.is_empty() and not r2j.is_empty():
		_check("emote: gazda a trimis 10 mesaje (1 valid, 4 străine, 5 valide în aceeași secundă)", int(r2h.emote_sent) == 10)
		_check("emote: celălalt om a primit exact una (restul: valori străine și peste limita de 1/s)", r2j.emotes_in.size() == 1, str(r2j.emotes_in))
		_check("emote: id-ul `dance` și gazda pe locul 1 din vederea lui", r2j.emotes_in.size() == 1 and String(r2j.emotes_in[0].id) == "dance" and int(r2j.emotes_in[0].seat) == 1, str(r2j.emotes_in))
		_check("emote: gazda nu și-a primit emoția înapoi", r2h.emotes_in.is_empty(), str(r2h.emotes_in))
		_check("companion_move: gazda a trimis 10 mesaje (1 valid, 5 din afara zonei sau străine, 4 valide într-o clipă)", int(r2h.move_sent) == 10)
		_check("companion_move: celălalt om a primit exact una, cu coordonatele validate și gazda pe locul 1", r2j.moves_in.size() == 1 and int(r2j.moves_in[0].seat) == 1 and is_equal_approx(float(r2j.moves_in[0].x), 8.0) and is_equal_approx(float(r2j.moves_in[0].z), 4.0), str(r2j.moves_in))
		_check("companion_move: gazda nu și-a primit mesajul înapoi", r2h.moves_in.is_empty(), str(r2h.moves_in))
		_check("emote: partida a ajuns la final în ambele ferestre", not r2h.final.is_empty() and not r2j.final.is_empty())
		# 7. A4: `spectate`: valori străine și locul propriu ignorate, 2 pe secundă, eliminatul fără jurnal
		var burst: Array = r2j.spectate_in.filter(func(x): return int(x.round) == int(r2j.spectate_round) and int(x.seat) == 1)
		_check("spectate: al doilea om a trimis 11 cereri într-o clipă (5 străine sau pentru el însuși, 6 valide)", int(r2j.spectate_sent) == 11)
		_check("spectate: a primit exact un răspuns pentru gazdă (restul peste 2/s), cu jurnal și ceasul fazei", burst.size() == 1 and bool(burst[0].has_log)
			and int(burst[0].actors) > 0 and int(burst[0].elapsed) >= 0 and int(burst[0].remaining) > 0, str(burst))
		_check("spectate: niciun răspuns pentru valorile străine sau pentru locul propriu", r2j.spectate_in.all(func(x): return int(x.seat) >= 1 and int(x.seat) <= 7), str(r2j.spectate_in))
		# eliminatul: îl cere oricare dintre cei doi oameni vede întâi un rival eliminat cât mai luptă el însuși
		var probes := 0
		var elim_ok := true
		for o in [r2h, r2j]:
			if int(o.elim_probe) > 0:
				probes += 1
				var elim: Array = o.spectate_in.filter(func(x): return int(x.seat) == int(o.elim_probe) and int(x.round) == int(o.elim_round))
				elim_ok = elim_ok and elim.size() == 1 and not bool(elim[0].has_log)
		_check("spectate: rivalul eliminat nu are luptă: răspuns cu `log: null` (%d probe: gazda loc %d, al doilea loc %d)" % [probes, int(r2h.elim_probe), int(r2j.elim_probe)],
			probes >= 1 and elim_ok, "%s %s" % [str(r2h.spectate_in), str(r2j.spectate_in)])
		_check("spectate: gazda primește doar răspunsul la cererea ei", r2h.spectate_in.all(func(x): return int(x.seat) == int(r2h.elim_probe)), str(r2h.spectate_in))


# ───────────────────────── ajutoare ─────────────────────────

func _check(name: String, ok: bool, detail := "") -> void:
	results.append({"name": name, "ok": ok, "detail": detail})
	print("%s %s%s" % ["ok  " if ok else "FAIL", name, "" if ok or detail == "" else "  [" + detail + "]"])


func _finish() -> void:
	for pid in pids:
		if OS.is_process_running(int(pid)):
			OS.kill(int(pid))
	if server_pid > 0 and OS.is_process_running(server_pid):
		OS.kill(server_pid)
	var failed := results.filter(func(r): return not r.ok).size()
	print("verificări: %d, căzute: %d" % [results.size(), failed])
	print("OK: echivalență și robustețe." if failed == 0 else "EȘEC: %d verificări căzute" % failed)
	quit(0 if failed == 0 else 1)


static func _hash(v) -> String:
	return JSON.stringify(v, "", true).sha256_text()


func _read(path: String) -> String:
	return FileAccess.get_file_as_string(path) if FileAccess.file_exists(path) else ""


static func _count(text: String, needle: String) -> int:
	return text.count(needle)


func _wait_for(cond: Callable, seconds: float) -> bool:
	var end := Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < end:
		if cond.call():
			return true
		await create_timer(0.25).timeout
	return cond.call()
