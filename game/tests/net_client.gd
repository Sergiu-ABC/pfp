extends SceneTree
## Client headless de probă pentru `net_equivalence.gd` (pasul O4). Vorbește direct protocolul din DESIGN.md
## („Online”), fără interfață și fără NetSession, ca să poată trimite și intenții invalide. Pornire:
##   godot --headless --path game --script res://tests/net_client.gd -- --port=N --nick=Ana --role=host|join
##         [--code=ABC123] [--expect=2] [--flags=early,invalid,edge,dc_plan,dc_combat,flood,pick,emote,spectate,elim] [--lag=150]
##         [--loss=5] --out=<fișier json> [--code-file=<fișier>] [--timeout=240]
## Scrie la sfârșit un JSON cu tot ce a primit: confirmările, jurnalele de luptă (amprente), finalul, evenimentele.
##
## Strat de întârziere: ENet nu oferă simulare de latență sau de pierdere. `--lag` întârzie cu atâtea ms fiecare
## mesaj trimis și primit; `--loss` (procent) simulează pierderea de pachete: la mesajele sigure, o retransmisie
## (+300 ms, ordinea se păstrează, ca pe canalul ordonat al ENet); la `ping` (nesigur), pierderea propriu-zisă.

const NetLink := preload("res://scripts/net/net_link.gd")
const NetServer := preload("res://scripts/net/server.gd")
const Room := preload("res://scripts/net/room.gd")

const STEP_MS := 90
const RETRANSMIT_MS := 300

var host := "127.0.0.1"
var port := 24680
var nick := "Test"
var avatar := 0               # T5: avatarul trimis în hello
var lobby_avatars: Array = []  # avatarele locurilor umane din ultimul lobby
var seat_avatars := {}         # id loc (din vederea mea) -> avatar, din ultima stare primită
var role := "host"
var join_code := ""
var expect := 2
var flags := {}
var lag_ms := 0
var loss := 0.0
var out_path := ""
var code_path := ""
var timeout_ms := 240000

var _link: Node
var _peer: ENetMultiplayerPeer
var _rng := RandomNumberGenerator.new()
var _connected := false
var _started_at := 0
var _out_q: Array = []
var _in_q: Array = []
var _last_out_at := 0
var _last_in_at := 0
var _timed: Array = []          # {at, fn}
var _next_ping := 0
var _quit_at := 0
var _done := false

# starea jocului, așa cum o vede clientul
var code := ""
var seat := -1
var token := ""
var started_sent := false
var phase := ""
var market_done := {}
var pact_done := {}
var round_no := 0
var view: Dictionary = {}
var snap_at := 0
var remaining_ms := 0
var planned_round := -1
var reward_round := -1
var seq := 0
var buy_i := 0
var after_reconnect := false
var flooding := false
var flood_started := 0
var flood_sent := 0
var reconnect_at := 0
var did_dc_plan := false
var did_dc_combat := false
var did_flood := false
var orb_round := -1       # A6: runda în care s-au cules globurile
var orbs_sent := 0        # A6: câte `collect_orb` valide s-au trimis
var did_emote := false
var emote_sent := 0             # C4: emoții trimise (una validă, apoi valori străine și un val de valide)
var move_sent := 0              # C6: `companion_move` trimise (una validă, apoi valori din afara zonei sau străine și un val de valide)
var moves_in: Array = []        # C6: destinațiile primite de la celălalt om
var emotes_in: Array = []       # C4: emoțiile primite de la celălalt om
var did_spectate := false
var spectate_sent := 0          # A4: cereri `spectate` trimise într-o clipă (5 străine, apoi 6 valide)
var spectate_in: Array = []     # A4: răspunsurile primite: {seat, round, has_log, actors, elapsed, remaining}
var elim_probe := -1            # A4: locul eliminat cerut (un rival cu loc în clasament dinaintea luptei)
var elim_round := -1
var elim_tries := 0             # A7: cererea pentru eliminat se reia în runda următoare dacă n-a venit răspuns (de cel mult 3 ori)
var spectate_round := -1        # A4: runda valului de cereri

# ce se raportează
var events: Array = []
var acks: Dictionary = {}       # seq -> {ok, message}
var probes: Array = []
var errors: Array = []
var battles: Dictionary = {}    # runda -> {hash, elapsed, after_reconnect}
var final_info: Dictionary = {}
var reconnects := 0
var closes := 0
var after_reconnect_info: Array = []
var edge: Array = []
var sent_intents := 0
var rtt_samples: Array = []
var invalid_rounds := {}
var timed_out := false


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		var kv: PackedStringArray = a.trim_prefix("--").split("=", true, 1)
		var v: String = kv[1] if kv.size() > 1 else "1"
		match kv[0]:
			"port": port = int(v)
			"nick": nick = v
			"avatar": avatar = int(v)
			"role": role = v
			"code": join_code = v
			"expect": expect = int(v)
			"flags":
				for f in v.split(","):
					flags[f] = true
			"lag": lag_ms = int(v)
			"loss": loss = float(v) / 100.0
			"out": out_path = v
			"code-file": code_path = v
			"timeout": timeout_ms = int(v) * 1000
	_rng.seed = hash(nick) & 0xffff
	_started_at = Time.get_ticks_msec()
	_link = NetLink.new()
	_link.session = self
	root.add_child(_link)
	var api := get_multiplayer()
	api.connected_to_server.connect(_on_connected)
	api.connection_failed.connect(func(): _note("conexiune eșuată"); _retry_soon())
	api.server_disconnected.connect(_on_gone)
	(api as SceneMultiplayer).allow_object_decoding = false
	_connect()


func _note(text: String) -> void:
	events.append("%d %s" % [Time.get_ticks_msec() - _started_at, text])


func _connect() -> void:
	_peer = ENetMultiplayerPeer.new()
	if _peer.create_client(host, port) != OK:
		_note("create_client a eșuat")
		_retry_soon()
		return
	get_multiplayer().multiplayer_peer = _peer


func _retry_soon() -> void:
	reconnect_at = Time.get_ticks_msec() + 400


func _drop() -> void:
	_connected = false
	_out_q.clear()
	_in_q.clear()
	if _peer != null:
		_peer.close()
		_peer = null
	get_multiplayer().multiplayer_peer = null


func _on_connected() -> void:
	_connected = true
	var hello := {"version": String(ProjectSettings.get_setting("application/config/version", "0")),
		"protocol": Room.PROTOCOL, "dataHash": NetServer.compute_data_hash(), "nick": nick, "avatar": avatar}
	if token != "" and reconnects_pending:
		hello["token"] = token
	_send("hello", hello)


var reconnects_pending := false


func _on_gone() -> void:
	closes += 1
	_note("server_disconnected (în joc: %s)" % str(phase != ""))
	_drop()
	flooding = false
	if token != "":
		reconnects_pending = true
		_retry_soon()


# ───────────────────────── transport cu întârziere simulată ─────────────────────────

func _send(type: String, data: Dictionary, fast := false) -> void:
	if not _connected or _peer == null or _peer.get_connection_status() != MultiplayerPeer.CONNECTION_CONNECTED:
		return
	if lag_ms <= 0 and loss <= 0.0:
		_raw_send(type, data, fast)
		return
	var delay := lag_ms
	if _rng.randf() < loss:
		if fast:
			return
		delay += RETRANSMIT_MS
	var at := Time.get_ticks_msec() + delay
	if not fast:
		at = maxi(at, _last_out_at)
		_last_out_at = at
	_out_q.append({"at": at, "type": type, "data": data, "fast": fast})


func _raw_send(type: String, data: Dictionary, fast: bool) -> void:
	if _peer == null or _peer.get_connection_status() != MultiplayerPeer.CONNECTION_CONNECTED:
		return
	if fast:
		_link.net_fast.rpc_id(1, type, data)
	else:
		_link.net_msg.rpc_id(1, type, data)


## Apelată de `Net` (net_link.gd) la fiecare mesaj primit.
func on_message(type: String, data: Dictionary) -> void:
	if lag_ms <= 0 and loss <= 0.0:
		_handle(type, data)
		return
	var delay := lag_ms
	if _rng.randf() < loss:
		if type == "pong":
			return
		delay += RETRANSMIT_MS
	var at := Time.get_ticks_msec() + delay
	if type != "pong":
		at = maxi(at, _last_in_at)
		_last_in_at = at
	_in_q.append({"at": at, "type": type, "data": data})


## Apelată de `Net._process` în fiecare cadru.
func pump(now: int) -> void:
	var i := 0
	while i < _out_q.size():
		if int(_out_q[i].at) <= now:
			var m: Dictionary = _out_q.pop_at(i)
			_raw_send(m.type, m.data, m.fast)
		else:
			i += 1
	i = 0
	while i < _in_q.size():
		if int(_in_q[i].at) <= now:
			var m2: Dictionary = _in_q.pop_at(i)
			_handle(m2.type, m2.data)
		else:
			i += 1
	var j := 0
	while j < _timed.size():
		if int(_timed[j].at) <= now:
			var t: Dictionary = _timed.pop_at(j)
			t.fn.call()
		else:
			j += 1
	if reconnect_at > 0 and now >= reconnect_at and not _connected:
		reconnect_at = 0
		_connect()
	if _connected and now >= _next_ping:
		_next_ping = now + 2000
		_send("ping", {"t": now}, true)
	if flooding:
		var want := int((now - flood_started) * 100.0 / 1000.0)   # 100 de intenții pe secundă
		while flood_sent < want and flooding:
			flood_sent += 1
			if flood_sent % 2 == 0:
				_intent("collect_orb", {"index": flood_sent % 5})   # A6: și culesul, în orice fază
			else:
				_intent("toggle_lock", {})
		if now - flood_started >= 1300:
			flooding = false
	if _quit_at > 0 and now >= _quit_at:
		_finish()
	if not _done and now - _started_at > timeout_ms:
		timed_out = true
		_note("timeout")
		_finish()


func _process(_delta: float) -> bool:
	return _done


func _after(ms: int, fn: Callable) -> void:
	_timed.append({"at": Time.get_ticks_msec() + ms, "fn": fn})


# ───────────────────────── mesaje primite ─────────────────────────

func _handle(type: String, data: Dictionary) -> void:
	match type:
		"welcome":
			if bool(data.get("reconnected", false)):
				reconnects += 1
				after_reconnect = true
				reconnects_pending = false
				_note("reconectat")
			elif role == "host":
				_send("create_room", {})
			else:
				_send("join_room", {"code": join_code})
		"reject":
			errors.append({"code": "reject", "message": String(data.get("reasonEn", ""))})
			_note("reject: " + String(data.get("reasonEn", "")))
		"joined":
			code = String(data.code)
			seat = int(data.seat)
			token = String(data.token)
			if role == "host" and code_path != "":
				var f := FileAccess.open(code_path, FileAccess.WRITE)
				f.store_string(code)
				f = null
		"lobby":
			var humans := 0
			lobby_avatars = data.seats.filter(func(s): return s.kind == "human").map(func(s): return int(s.avatar))
			for s in data.seats:
				if s.kind == "human" and s.connected:
					humans += 1
			if role == "host" and humans >= expect and not started_sent:
				started_sent = true
				_after(200, func(): _send("start", {}))
		"error":
			errors.append({"code": String(data.get("code", "")), "message": String(data.get("message", ""))})
		"ack":
			var s := int(data.get("seq", -1))
			acks[s] = {"ok": bool(data.get("ok", false)), "message": String(data.get("message", ""))}
			for p in probes:
				if int(p.seq) == s and not p.resolved:
					p.resolved = true
					# O4: sonda e despre faza dorită. Dacă serverul trecuse deja în alta (ack-ul poartă faza lui) sau termenul
					# fazei expirase până a sosit (lag, server încărcat), sonda nu mai verifică ce voia și se ignoră.
					if p.has("want_phase") and (String(data.get("phase", p.want_phase)) != String(p.want_phase) or String(data.get("message", "")) == Room.E_EXPIRED):
						p["stale"] = true
					p.ok = bool(data.get("ok", false))
					p.message = String(data.get("message", ""))
					break
		"snapshot":
			_on_snapshot(data)
		"companion_move":
			moves_in.append({"seat": int(data.get("seat", -1)), "x": float(data.get("x", 0.0)), "z": float(data.get("z", 0.0))})
		"emote":
			emotes_in.append({"seat": int(data.get("seat", -1)), "id": String(data.get("id", ""))})
		"spectate":
			var lg = data.get("log")
			spectate_in.append({"seat": int(data.get("seat", -1)), "round": int(data.get("round", -1)), "has_log": lg is Dictionary,
				"actors": lg.actors.size() if lg is Dictionary else 0, "elapsed": int(data.get("elapsedMs", -1)), "remaining": int(data.get("remainingMs", -1))})
		"market":
			if phase == "market" and view.has("market"):
				view["market"] = data.market   # T3: alegerile celorlalți, în timp real
				_market_turn()
		"battle":
			_on_battle(data)
		"result":
			_on_result(data)
		"final":
			final_info = {"hash": _hash(data), "seed": int(data.get("seed", 0)), "standings": data.standings.size(), "round_count": data.log.size()}
			_note("final")
			_quit_at = Time.get_ticks_msec() + 400
		"pong":
			rtt_samples.append(Time.get_ticks_msec() - int(data.get("t", 0)))


static func _hash(v) -> String:
	return JSON.stringify(v, "", true).sha256_text()


func _on_snapshot(d: Dictionary) -> void:
	phase = String(d.phase)
	round_no = int(d.round)
	view = d.view
	for id in view.get("seats", {}):
		seat_avatars[str(id)] = int(view.seats[id].get("avatar", -1))
	snap_at = Time.get_ticks_msec()
	remaining_ms = int(d.remainingMs)
	if after_reconnect:
		after_reconnect = false
		after_reconnect_info.append({"phase": phase, "round": round_no, "remaining": remaining_ms})
	if phase == "market":
		_market_turn()
	if phase == "pact":
		_pact_turn()
	if phase == "planning" and round_no != planned_round:
		planned_round = round_no
		_schedule_plan()
	if phase == "result" and view.get("choice") != null and int(view.choice.picked) < 0 and reward_round != round_no:
		reward_round = round_no
		# `pick`: alege prima opțiune; altfel lasă serverul să aleagă la expirare (auto_reward)
		if flags.has("pick") or round_no % 2 == 0:
			var r := round_no
			_after(120, func(): if phase == "result" and round_no == r: _intent("choose_reward", {"index": 0}))
	if phase == "result" and view.get("loot", []).size() > 0 and orb_round != round_no:
		orb_round = round_no
		_collect_orbs()
	if phase == "result" and flags.has("invalid") and not invalid_rounds.has("result%d" % round_no):
		invalid_rounds["result%d" % round_no] = true
		var r2 := round_no
		_after(100, func(): if phase == "result" and round_no == r2: _probe_phase("result"))


## Pactele (T4): cu `pick`, schimbă oferta o dată (T7: opțiunea 1, reroll pe opțiune) și alege a doua opțiune (ca să difere de alegerea automată, prima);
## cu `invalid`, trimite și intenții greșite pentru faza Pacte. Fără `pick`, lasă serverul să aleagă la expirare.
func _pact_turn() -> void:
	if view.get("pact") == null or pact_done.has(round_no):
		return
	pact_done[round_no] = true
	var r := round_no
	if flags.has("invalid"):
		_after(60, func(): if phase == "pact" and round_no == r: _probe_pact())
	if flags.has("pick"):
		_after(120, func(): if phase == "pact" and round_no == r: _intent("pact_reroll", {"index": 1}))
		_after(220, func(): if phase == "pact" and round_no == r: _intent("pact_pick", {"index": 1}))


func _probe_pact() -> void:
	_probe_want = "pact"
	_probe("pact_pick index 99", [Room.E_ARGS, Room.E_ELIMINATED], {"type": "pact_pick", "args": {"index": 99}})
	_probe("pact_pick index text", [Room.E_ARGS, Room.E_ELIMINATED], {"type": "pact_pick", "args": {"index": "0"}})
	_probe("pact_reroll fără index", [Room.E_ARGS, Room.E_ELIMINATED], {"type": "pact_reroll", "args": {}})
	_probe("pact_reroll index 99", [Room.E_ARGS, Room.E_ELIMINATED], {"type": "pact_reroll", "args": {"index": 99}})
	_probe("buy în pact", [Room.E_PHASE, Room.E_ELIMINATED], {"type": "buy", "args": {"slot": 0}})
	_probe("market_pick în pact", [Room.E_PHASE, Room.E_ELIMINATED], {"type": "market_pick", "args": {"index": 0}})
	_probe_want = ""


## Târgul (T3): în fereastra proprie, cu steagul `pick`, alege ultima unitate liberă (ca să difere de alegerea automată).
func _market_turn() -> void:
	var m = view.get("market")
	if m == null or int(m.window) < 0 or not flags.has("pick") or market_done.has("%d/%d" % [round_no, int(m.window)]):
		return
	var per := 2
	var w := int(m.window)
	if not m.order.slice(w * per, w * per + per).has(0) or m.picks.has(0):
		return
	var free: Array = []
	for i in m.offers.size():
		if int(m.offers[i].by) < 0:
			free.append(i)
	if free.is_empty():
		return
	market_done["%d/%d" % [round_no, w]] = true
	var r := round_no
	var index: int = free[free.size() - 1]
	_after(120, func(): if phase == "market" and round_no == r: _intent("market_pick", {"index": index}))


func _on_battle(d: Dictionary) -> void:
	var r := int(d.round)
	battles[str(r)] = {"hash": _hash({"round": d.round, "opponent": d.opponent, "log": d.log}), "elapsed": int(d.get("elapsedMs", 0)),
		"after_reconnect": after_reconnect_info.size() > 0 and not battles.has(str(r))}
	phase = "combat"
	if r >= 2 and not flags.has("invalid") and not flags.has("flood"):
		# T9 (serverul rulează v1): magazinul e deschis în luptă; cumpărarea intră în bancă, reroll-ul o rundă din trei
		_after(150, func(): if phase == "combat" and round_no == r: _intent("buy", {"slot": r % 5}))
		if r % 3 == 0:
			_after(260, func(): if phase == "combat" and round_no == r: _intent("reroll", {}))
	if flags.has("invalid") and not invalid_rounds.has("combat%d" % r):
		invalid_rounds["combat%d" % r] = true
		_after(100, func(): _probe_phase("combat"))
	if flags.has("spectate") and not did_spectate and r >= 2:
		# A4: valori străine și locul propriu (ignorate), apoi 6 cereri valide în aceeași clipă (trece una: 2 pe secundă)
		did_spectate = true
		spectate_round = r
		_after(300, func():
			for bad in [{"seat": "1"}, {"seat": 0}, {"seat": 99}, {"seat": -1}, {}]:
				_send("spectate", bad)
			for k in 6:
				_send("spectate", {"seat": 1})
			spectate_sent = 11)
	# A7: serverul pornește ceasul luptei înainte de simulare; la o rundă cu monștri grei, sub încărcare, cererea poate
	# ajunge după plafonul de 1200 ms al testului și e ignorată (faza nu mai e „combat”). Atunci se reia la runda următoare.
	var answered := spectate_in.any(func(x): return int(x.seat) == elim_probe and int(x.round) == elim_round)
	if elim_probe >= 0 and r > elim_round and elim_tries < 3 and not answered:
		_note("spectate fără răspuns la runda %d; se reia" % elim_round)
		elim_probe = -1
	if (flags.has("spectate") or flags.has("elim")) and elim_probe < 0:
		for id in view.get("standings", {}):
			if int(id) != 0:   # eliminat într-o rundă trecută: nu luptă, deci răspunsul e `log: null`
				elim_probe = int(id)
				elim_round = r
				elim_tries += 1
				var target := elim_probe
				# în runda valului: după el (300 ms) + 500 ms; altfel imediat, cât mai departe de plafonul luptei (1200 ms)
				_after(850 if r == spectate_round else 60, func(): _send("spectate", {"seat": target}))
				break
	if flags.has("dc_combat") and not did_dc_combat and r >= 3:
		did_dc_combat = true
		_note("deconectare în luptă, runda %d" % r)
		# O4: reconectarea trebuie să cadă tot în luptă (plafonul `--combat-ms`); cu 11 procese Godot pe aceeași mașină un
		# handshake poate dura peste o secundă, deci deconectarea și reîncercarea pornesc cât mai devreme
		_after(40, func(): _drop(); reconnects_pending = true; reconnect_at = Time.get_ticks_msec() + 60)


func _on_result(_d: Dictionary) -> void:
	pass


## A6: globurile de pradă. Cu `pick`, culege toate globurile în afară de ultimul (rămâne pentru culesul automat de la
## finalul fazei); fără `pick`, în rundele pare culege doar primul. Cu `invalid`: index în afara listei, index text și
## același glob de două ori.
func _collect_orbs() -> void:
	var r := round_no
	var n: int = view.loot.size()
	var take: int = maxi(1, n - 1) if flags.has("pick") else (1 if round_no % 2 == 0 else 0)
	_after(60, func():
		if phase != "result" or round_no != r:
			return
		for i in take:
			_intent("collect_orb", {"index": i})
			orbs_sent += 1
		if flags.has("invalid"):
			_probe_want = "result"
			_probe("collect_orb index 99", [Room.E_ARGS, Room.E_ELIMINATED], {"type": "collect_orb", "args": {"index": 99}})
			_probe("collect_orb index text", [Room.E_ARGS, Room.E_ELIMINATED], {"type": "collect_orb", "args": {"index": "0"}})
			_probe("collect_orb fără index", [Room.E_ARGS, Room.E_ELIMINATED], {"type": "collect_orb", "args": {}})
			if take == 0:
				_intent("collect_orb", {"index": 0})
			_probe("collect_orb de două ori", [Room.E_ORB_TAKEN, Room.E_ELIMINATED], {"type": "collect_orb", "args": {"index": 0}})
			_probe_want = "")


# ───────────────────────── intenții ─────────────────────────

func _intent(type: String, args: Dictionary) -> int:
	seq += 1
	sent_intents += 1
	_send("intent", {"seq": seq, "type": type, "args": args})
	return seq


func _probe(name: String, expect_msgs: Array, raw: Dictionary) -> void:
	# `raw` ține câmpurile mesajului `intent`; `seq` se pune aici dacă lipsește
	seq += 1
	sent_intents += 1
	var data := raw.duplicate(true)
	if not data.has("seq"):
		data["seq"] = seq
	probes.append({"name": name, "seq": data["seq"] if typeof(data["seq"]) == TYPE_INT else -1, "expect": expect_msgs, "resolved": false, "ok": null, "message": ""})
	if _probe_want != "":
		probes[-1]["want_phase"] = _probe_want
	_send("intent", data)


func _schedule_plan() -> void:
	var r := round_no
	buy_i = 0
	var steps: Array = ["buy", "buy", "buy", "place", "place", "place", "equip", "xp", "buy", "place", "sell"]
	if r % 2 == 0:
		steps.insert(3, "reroll")
	if flags.has("invalid"):
		steps = ["buy", "buy", "place"]
		for k in 8:
			steps.append("invalid")
	if flags.has("dc_plan") and not did_dc_plan and r >= 2:
		steps.insert(4, "dc")
	if flags.has("flood") and not did_flood and r >= 2:
		steps.append("flood")
	if flags.has("emote") and not did_emote and r >= 2:
		steps.append("emote")
	if flags.has("early"):
		steps.append("ready")
	if flags.has("edge"):
		steps.append("edge")
	for i in steps.size():
		var name: String = steps[i]
		_after(80 + i * STEP_MS, func(): if phase == "planning" and round_no == r: _step(name))


func _step(name: String) -> void:
	match name:
		"buy":
			var shop: Array = view.get("shop", [])
			if not shop.is_empty():
				_intent("buy", {"slot": buy_i % shop.size()})
			buy_i += 1
		"place":
			var m := _find_place()
			if not m.is_empty():
				_intent("move", m)
		"equip":
			var bag: Array = view.get("bag", [])
			var unit = _first_unit(view.get("board", []))
			if unit == null:
				unit = _first_unit(view.get("bench", []))
			if not bag.is_empty() and unit != null:
				_intent("equip", {"id": unit.id, "index": 0})
		"reroll":
			_intent("reroll", {})
		"xp":
			if int(view.get("gold", 0)) >= 8:
				_intent("buy_xp", {})
		"sell":
			var bench: Array = view.get("bench", [])
			var filled := bench.filter(func(u): return u != null)
			if filled.size() >= 5:
				_intent("sell", {"id": filled.back().id})
		"ready":
			_send("ready_fight", {})
		"invalid":
			_next_planning_probe()
		"edge":
			_schedule_edge()
		"dc":
			did_dc_plan = true
			_note("deconectare în pregătire, runda %d" % round_no)
			_drop()
			reconnects_pending = true
			reconnect_at = Time.get_ticks_msec() + 500
		"emote":
			did_emote = true
			_send("emote", {"id": "dance"})
			for bad in [{"id": "x"}, {"id": 5}, {}, {"id": "dance", "extra": 1}]:
				_send("emote", bad)
			for k in 5:
				_send("emote", {"id": "greet"})
			emote_sent = 10
			_send("companion_move", {"x": 8.0, "z": 4.0})
			for bad in [{"x": 9.4, "z": 9.7}, {"x": 40.0, "z": 0.0}, {"x": "8", "z": 4.0}, {"x": 8.0}, {}]:
				_send("companion_move", bad)
			for k in 4:
				_send("companion_move", {"x": -8.0, "z": 4.0})
			move_sent = 10
		"flood":
			did_flood = true
			_note("început de flood, runda %d" % round_no)
			flooding = true
			flood_started = Time.get_ticks_msec()
			flood_sent = 0


static func _first_unit(zone: Array):
	for u in zone:
		if u != null:
			return u
	return null


func _find_place() -> Dictionary:
	var board: Array = view.get("board", [])
	var deployed := board.filter(func(u): return u != null).size()
	if deployed >= int(view.get("level", 1)):
		return {}
	var empty := board.find(null)
	var unit = _first_unit(view.get("bench", []))
	if empty < 0 or unit == null:
		return {}
	return {"id": unit.id, "zone": "board", "slot": empty}


# ───────────────────────── intenții invalide, din altă fază, pentru alt loc ─────────────────────────

func _foreign_id() -> String:
	var mine := {}
	for zone in ["board", "bench"]:
		for u in view.get(zone, []):
			if u != null:
				mine[u.id] = true
	for sid in view.get("seats", {}):
		for zone in ["board", "bench"]:
			for u in view.seats[sid].get(zone, []):
				if u != null and not mine.has(u.id):
					return String(u.id)
	return "nu-e-al-meu-9999"


var _probe_queue: Array = []
var _probe_built := false


## Câte o intenție invalidă pe pas (8 pe rundă), ca să nu depășim limita de 20 de mesaje pe secundă a serverului.
func _next_planning_probe() -> void:
	if not _probe_built:
		_probe_built = true
		_probe_queue = _planning_probes()
	if not _probe_queue.is_empty():
		var p: Callable = _probe_queue.pop_front()
		p.call()


func _planning_probes() -> Array:
	var q: Array = []
	var foreign := _foreign_id()
	var own = _first_unit(view.get("board", []))
	if own == null:
		own = _first_unit(view.get("bench", []))
	var own_id: String = own.id if own != null else "x"
	var A := [Room.E_ARGS]
	q.append(func(): _probe("seq-text", A, {"seq": "abc", "type": "buy", "args": {"slot": 0}}))
	q.append(func(): _probe("tip-lipsă", A, {"type": 5, "args": {}}))
	q.append(func(): _probe("args-listă", A, {"type": "buy", "args": [0]}))
	q.append(func(): _probe("intenție-locală begin_battle", [Room.E_UNKNOWN], {"type": "begin_battle", "args": {}}))
	q.append(func(): _probe("intenție-locală auto_plan", [Room.E_UNKNOWN], {"type": "auto_plan", "args": {"style": "economie"}}))
	q.append(func(): _probe("intenție-locală new_game", [Room.E_UNKNOWN], {"type": "new_game", "args": {"seed": 1}}))
	q.append(func(): _probe("buy slot 99", A, {"type": "buy", "args": {"slot": 99}}))
	q.append(func(): _probe("buy slot -1", A, {"type": "buy", "args": {"slot": -1}}))
	q.append(func(): _probe("buy slot text", A, {"type": "buy", "args": {"slot": "0"}}))
	q.append(func(): _probe("buy slot float", A, {"type": "buy", "args": {"slot": 1.5}}))
	q.append(func(): _probe("buy fără slot", A, {"type": "buy", "args": {}}))
	q.append(func(): _probe("move unitate străină", A, {"type": "move", "args": {"id": foreign, "zone": "board", "slot": 0}}))
	q.append(func(): _probe("sell unitate străină", A, {"type": "sell", "args": {"id": foreign}}))
	q.append(func(): _probe("equip unitate străină", A, {"type": "equip", "args": {"id": foreign, "index": 0}}))
	q.append(func(): _probe("move zonă greșită", A, {"type": "move", "args": {"id": own_id, "zone": "bancă", "slot": 0}}))
	q.append(func(): _probe("move slot 99", A, {"type": "move", "args": {"id": own_id, "zone": "board", "slot": 99}}))
	q.append(func(): _probe("equip index 99", A, {"type": "equip", "args": {"id": own_id, "index": 99}}))
	q.append(func(): _probe("id prea lung", A, {"type": "sell", "args": {"id": "x".repeat(200)}}))
	q.append(func(): _probe("choose_reward în pregătire", [Room.E_PHASE], {"type": "choose_reward", "args": {"index": 0}}))
	q.append(func(): _probe("collect_orb în pregătire", [Room.E_PHASE], {"type": "collect_orb", "args": {"index": 0}}))
	q.append(func(): _probe("pact_pick în pregătire", [Room.E_PHASE], {"type": "pact_pick", "args": {"index": 0}}))
	q.append(func(): _probe("pact_reroll în pregătire", [Room.E_PHASE], {"type": "pact_reroll", "args": {}}))
	q.append(func(): _probe("seq vechi", [Room.E_SEQ], {"seq": 0, "type": "toggle_lock", "args": {}}))
	# O intenție cu un câmp `seat` străin: serverul ia locul din conexiune, nu din mesaj.
	q.append(func(): _probe("seat falsificat", [], {"type": "toggle_lock", "args": {"seat": 1}}))
	q.append(func(): _probe("seat falsificat (buy)", [], {"type": "buy", "args": {"slot": 0, "seat": 1}}))
	q.append(func(): _send("bogus", {}))
	q.append(func(): _send("hello", {"version": "x"}))
	q.append(func(): _send("create_room", {}))
	q.append(func():
		_send("intent", {"seq": seq + 1, "type": "buy", "args": {"slot": 0, "pad": "x".repeat(5000)}})
		seq += 1
		probes.append({"name": "mesaj peste 4 KB", "seq": seq, "expect": [], "resolved": false, "ok": null, "message": "", "silent": true}))
	return q


var _probe_want := ""
const BOARD_LOCKED := "Tabla nu se schimbă în timpul luptei."


func _probe_phase(which: String) -> void:
	_probe_want = which
	_probe_phase_send(which)
	_probe_want = ""


func _probe_phase_send(which: String) -> void:
	var wrong := [Room.E_PHASE, Room.E_ELIMINATED]   # cine a fost eliminat primește E_ELIMINATED, în orice fază
	if which == "combat":
		# T9: magazinul e deschis în luptă, dar tabla nu: o plasare din bancă e refuzată de reguli (sau e fără unitate)
		var own = _first_unit(view.get("bench", []))
		if own != null:
			_probe("plasare pe tablă în luptă", [BOARD_LOCKED, Room.E_ELIMINATED], {"type": "move", "args": {"id": own.id, "zone": "board", "slot": 0}})
	else:
		_probe("buy în %s" % which, wrong, {"type": "buy", "args": {"slot": 0}})
	_probe("move în %s" % which, wrong if which != "combat" else [Room.E_ARGS, Room.E_ELIMINATED], {"type": "move", "args": {"id": "x", "zone": "board", "slot": 0}})
	if which == "result":
		_probe("choose_reward index 99", [Room.E_ARGS, Room.E_NO_REWARD, Room.E_ELIMINATED], {"type": "choose_reward", "args": {"index": 99}})
	else:
		_probe("choose_reward în luptă", wrong, {"type": "choose_reward", "args": {"index": 0}})
		_send("ready_fight", {})   # răspunsul vine ca `error`, nu ca `ack`


# ───────────────────────── intenții în ultimele 100 ms ─────────────────────────

func _schedule_edge() -> void:
	var r := round_no
	var deadline := snap_at + remaining_ms
	for off in [-100, -80, -60, -40, -25, -10, 0, 15]:
		var o: int = off
		var at: int = deadline + o
		_timed.append({"at": at, "fn": func(): _edge_fire(o, r)})


func _edge_fire(offset: int, r: int) -> void:
	if not _connected:
		return
	var s := _intent("toggle_lock", {})
	edge.append({"seq": s, "offset": offset, "round": r, "phase": phase})


# ───────────────────────── sfârșit ─────────────────────────

func _finish() -> void:
	if _done:
		return
	_done = true
	var acked := {}
	for s in acks:
		acked[str(s)] = acks[s]
	for e in edge:
		var a: Dictionary = acks.get(int(e.seq), {})
		e["ok"] = a.get("ok", null)
		e["message"] = a.get("message", "")
	var out := {
		"nick": nick, "avatar": avatar, "lobby_avatars": lobby_avatars, "seat_avatars": seat_avatars, "role": role, "seat": seat, "code": code, "flags": flags.keys(), "lag": lag_ms, "loss": loss,
		"events": events, "probes": probes, "errors": errors, "battles": battles, "final": final_info, "reconnects": reconnects,
		"closes": closes, "after_reconnect": after_reconnect_info, "edge": edge, "sent_intents": sent_intents,
		"accepted": acks.values().filter(func(a): return a.ok).size(), "acks": acked.size(), "flood_sent": flood_sent, "orbs_sent": orbs_sent, "emote_sent": emote_sent, "move_sent": move_sent, "spectate_sent": spectate_sent, "spectate_in": spectate_in, "elim_probe": elim_probe, "elim_round": elim_round, "spectate_round": spectate_round, "moves_in": moves_in, "emotes_in": emotes_in,
		"timed_out": timed_out, "rtt_avg": (rtt_samples.reduce(func(a, b): return a + b, 0) / rtt_samples.size()) if not rtt_samples.is_empty() else -1,
	}
	if out_path != "":
		var f := FileAccess.open(out_path, FileAccess.WRITE)
		if f != null:
			f.store_string(JSON.stringify(out))
	_drop()
	quit(1 if timed_out else 0)
