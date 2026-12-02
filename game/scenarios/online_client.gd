extends SceneTree
## Al doilea client al scenariului `--scenario=online` (pasul O3): un proces fără fereastră, cu intenții scriptate, care
## folosește același NetSession ca jocul. Rulare:
##   Godot_console --headless --path game --script res://scenarios/online_client.gd -- --port=N --code=ABC234 --nick=Bot2 --log=<fișier>
## Intră în cameră cu codul, se declară gata, apoi în fiecare rundă de pregătire cumpără și așază, trimite `ready_fight` și
## scrie în jurnal (o linie JSON pe rând) ce vede, ca scenariul să poată compara cronometrele. Iese după `--rounds` runde.

const Logic := preload("res://scripts/game_logic.gd")
const NetSession := preload("res://scripts/net/net_session.gd")

var args := {}
var net
var rounds_seen := 0
var max_rounds := 2
var _log_file: FileAccess
var _last_round := -1
var _acted_round := -1
var _pact_round := -1
var _wait_frames := 0
var _companion_next := 0      # C6: când trimite din nou emoția și destinația însoțitorului
var _started := false


func _initialize() -> void:
	await process_frame   # nodul `Net` se adaugă în arbore abia după primul cadru
	for a in OS.get_cmdline_user_args():
		var kv := a.trim_prefix("--").split("=", true, 1)
		args[kv[0]] = kv[1] if kv.size() > 1 else "1"
	max_rounds = int(args.get("rounds", "2"))
	if args.has("log"):
		_log_file = FileAccess.open(String(args.log), FileAccess.WRITE)
	Logic.load_data("res://data/rules.json", "res://data/economy.json", true, false, true)
	net = NetSession.new()
	net.rejected.connect(func(r): _log({"ev": "rejected", "reason": r}))
	net.error_received.connect(func(m): _log({"ev": "error", "message": m}))
	net.lobby_changed.connect(_on_lobby)
	net.started.connect(func(): _started = true; _log({"ev": "started"}))
	net.ended.connect(func(r): _log({"ev": "ended", "reason": r}); quit(1 if max_rounds > rounds_seen else 0))
	net.pushed.connect(_on_pushed)
	net.battle_log.connect(func(round_no, battle): _log({"ev": "battle", "round": round_no, "actors": battle.actors.size(), "events": battle.events.size(),
		"ids": battle.actors.map(func(a): return String(a.id)), "winner": battle.winner}))   # A4: ca gazda să-i compare lupta văzută
	var code := String(args.get("code", ""))
	net.open(String(args.get("host", "127.0.0.1")), int(args.get("port", "24680")), String(args.get("nick", "Bot2")),
		net.join_room.bind(code))
	_log({"ev": "open", "code": code})


func _log(entry: Dictionary) -> void:
	entry["unix_ms"] = int(Time.get_unix_time_from_system() * 1000.0)
	if _log_file != null:
		_log_file.store_line(JSON.stringify(entry))
		_log_file.flush()
	print("CLIENT2 ", JSON.stringify(entry))


func _on_lobby(info: Dictionary) -> void:
	var mine: Dictionary = info.seats[net.seat] if net.seat >= 0 and net.seat < info.seats.size() else {}
	if not bool(mine.get("ready", false)):
		net.set_ready(true)
	_log({"ev": "lobby", "seat": net.seat, "humans": info.seats.filter(func(s): return s.kind == "human").size()})


## Termenul fazei curente, în ceasul de perete: cu el scenariul compară cronometrele celor doi clienți.
func _deadline_unix_ms() -> int:
	return int(Time.get_unix_time_from_system() * 1000.0) + int(net.deadline - Time.get_ticks_msec()) if net.deadline > 0.0 else 0


func _on_pushed(kind: String, _data: Dictionary) -> void:
	var state: Dictionary = net.state_for(0)
	if kind in ["emote", "companion_move"]:
		_log({"ev": kind, "seat": _data.get("seat", -1), "id": _data.get("id", ""), "x": _data.get("x", 0.0), "z": _data.get("z", 0.0)})
	if kind in ["snapshot", "round"] and state.get("phase") == "planning":
		if int(state.round) != _last_round:
			_last_round = int(state.round)
			rounds_seen += 1
			_log({"ev": "planning", "round": state.round, "deadline_unix": _deadline_unix_ms(), "gold": state.gold, "rtt": net.rtt_ms})
			if rounds_seen > max_rounds:
				quit(0)
				return
			_wait_frames = 30   # lasă primul instantaneu să se așeze
	elif kind == "snapshot" and state.get("phase") == "result":
		_log({"ev": "result", "round": state.round, "deadline_unix": _deadline_unix_ms(), "hp": state.players[0].hp})


func _process(_delta: float) -> bool:
	if net == null or not _started or net.status != "playing":
		return false
	var state: Dictionary = net.state_for(0)
	if state.get("phase") in ["planning", "result"] and Time.get_ticks_msec() >= _companion_next:
		_companion_next = Time.get_ticks_msec() + 1500
		net.send_companion_move(8.2, 1.0)
		net.send_emote("greet")
	if state.get("phase") == "planning" and _acted_round != int(state.round) and _wait_frames > 0:
		_wait_frames -= 1
		if _wait_frames == 0:
			_acted_round = int(state.round)
			_plan(state)
	elif state.get("phase") == "pact" and state.get("pact") != null and int(state.pact.picked) < 0 and _pact_round != int(state.round):
		_pact_round = int(state.round)   # T4: Pactele, o singură alegere pe rundă (prima opțiune)
		net.intent("pact_pick", {"index": 0})
	elif state.get("phase") == "combat" and net._playing:
		net.intent("finish_battle")   # fără ecran: redarea se încheie la timpul ei, aici o terminăm cât mai repede
	return false


## Cumpără ce poate, așază pe tablă ce încape și anunță că e gata.
func _plan(state: Dictionary) -> void:
	for slot in state.shop.size():
		if state.shop[slot] != null and int(state.gold) >= int(Logic.species[state.shop[slot]].cost):
			net.intent("buy", {"slot": slot})
			await create_timer(0.25).timeout
			state = net.state_for(0)
	for i in state.bench.size():
		var unit = state.bench[i]
		if unit != null and Logic.deployed(state).size() < int(state.level):
			var slot: int = state.board.find(null)
			if slot >= 0:
				net.intent("move", {"id": unit.id, "zone": "board", "slot": slot})
	await create_timer(0.3).timeout
	_log({"ev": "planned", "round": state.round, "board": Logic.deployed(net.state_for(0)).size()})
	net.intent("begin_battle")   # = ready_fight
