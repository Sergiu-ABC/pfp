extends "res://scripts/session/game_session.gd"
## Sesiunea online (pasul O3): clientul unui server autoritar (server.gd), peste ENet. Are aceeași interfață ca
## LocalSession, deci main.gd nu știe care din ele i-a fost dată. Protocolul e în DESIGN.md, „Online (pasul O1)”.
##
## - Intențiile de pregătire pleacă ca `intent {seq, type, args}`. `move`, `toggle_lock`, `equip` și `choose_reward`
##   sunt pure (fără sămânță sau stoc comun), deci se aplică imediat pe vedere și se confirmă prin `ack`; dacă serverul
##   le respinge, vederea se restabilește. `buy`, `buy_xp`, `reroll` și `sell` depind de stocul și sămânța serverului:
##   întorc `{ok: false, message: ""}` (în așteptare), iar rezultatul vine prin `snapshot`, cu semnalul `pushed`.
## - `state_for()` întoarce ultimul `view`, același Dictionary mereu (se golește și se umple), ca referința din main.gd să rămână bună.
## - Jurnalul luptei (`battle`) merge în `battle_log`. Rezultatul rundei vine în `snapshot`-ul trimis o dată cu jurnalul,
##   dar se arată abia la `finish_battle`, după redare.
## - `auto_plan`, `new_game`, `begin_battle` cu `away` și `load_state` nu există online. `begin_battle` fără argumente
##   înseamnă `ready_fight`.

const Logic := preload("res://scripts/game_logic.gd")
const Loc := preload("res://scripts/loc.gd")
const Room := preload("res://scripts/net/room.gd")
const NetServer := preload("res://scripts/net/server.gd")
const NetLink := preload("res://scripts/net/net_link.gd")

const DEFAULT_PORT := 24680
const PING_MS := 2000
const CONNECT_TIMEOUT_MS := 6000
const RETRY_MS := 2000
const RECONNECT_MS := 30000
const REVEAL_WAIT_MS := 2000
const PREDICTED := ["move", "toggle_lock", "equip", "choose_reward"]
const PENDING := ["buy", "buy_xp", "reroll", "sell", "market_pick", "pact_pick", "pact_reroll"]

## idle · connecting · connected · lobby · playing · reconnecting · closed
signal status_changed(status: String)
signal lobby_changed(info: Dictionary)
signal joined_room(code: String, seat: int)
signal rejected(reason: String)
signal error_received(message: String)
signal started()
signal ended(reason: String)

var host := "127.0.0.1"
var port := DEFAULT_PORT
var nick := ""
var moves_received := 0    # C6: câte destinații ale rivalilor au sosit (teste)
var _last_move_sent := -1000
var emotes_received := 0   # C4: câte emoții ale rivalilor au sosit (teste)
var watches_received := 0  # A4: câte răspunsuri `spectate` au sosit (teste)
var _watch_want := -1      # A4: locul cerut și netrimis încă (limita de 2 pe secundă)
var _last_watch_sent := -1000
var avatar := 0          # avatarul ales (pasul T5), trimis în `hello`
var status := "idle"
var code := ""
var token := ""
var seat := -1                 # locul din lobby (în partidă, vederea îl face 0)
var lobby := {}
var rtt_ms := -1
var reconnect_left_ms := 0     # cât mai durează reîncercarea, în starea `reconnecting`
var reconnected_count := 0

var _link: Node
var _peer: ENetMultiplayerPeer
var _tree: SceneTree
var _view := {}
var _seq := 0
var _pending := {}             # seq -> {type, backup, version}
var _version := 0
var _after_welcome := Callable()
var _connect_started := 0
var _connecting := false
var _next_ping := 0
var _next_try := 0
var _reconnect_until := 0
var _playing := false
var _post := {}                # {d, at}: vederea de după decontare, ținută până se termină redarea
var _next := {}                # {d, at}: runda următoare sosită cât timp redarea nu se terminase
var _revealed_at := 0
var _eliminated := false
var _first_view := true
var _fight_sent := false
var _closed_reason := ""


# ───────────────────────── GameSession ─────────────────────────

func is_online() -> bool:
	return true


func seat_id() -> int:
	return 0


func state_for(_seat: int) -> Dictionary:
	return _view


func load_state(_state: Dictionary) -> void:
	pass   # starea vine doar de la server


## Ceasul fazei îl dictează serverul (vezi `_arm_remaining`); interfața nu-l armează.
func arm(_seconds: float, _now: float) -> void:
	pass


## Doar emite `phase_timer`; expirarea o hotărăște serverul, deci nu întoarce niciodată true.
func poll(now: float) -> bool:
	if deadline <= 0.0:
		return false
	var left := seconds_left(now)
	if left != _last_seconds:
		_last_seconds = left
		phase_timer.emit(String(_view.get("phase", "")), left)
	if now >= deadline:
		deadline = 0.0
	return false


func intent(type: String, args := {}) -> Dictionary:
	var missing := missing_args(type, args)
	if missing != "":
		return Logic.result(false, missing)
	if status == "reconnecting":
		return Logic.result(false, "Conexiunea s-a pierdut. Se reconectează…")
	if status != "playing":
		return Logic.result(false, "Nu ești într-o partidă online.")
	match type:
		"begin_battle":
			return _ready_fight(args)
		"finish_battle":
			_finish_battle()
			return Logic.result(true, "")
		"advance":
			return _advance()
		"auto_plan", "new_game":
			return Logic.result(false, Room.E_UNKNOWN)
	var live: bool = Logic.live_shop() and _playing and Room.LIVE_INTENTS.has(type)   # T9: magazinul în timpul luptei
	if (_playing and not live) or String(_view.get("phase", "")) not in ["planning", "result", "market", "pact", "combat"]:
		return Logic.result(false, Room.E_PHASE)
	if String(_view.get("phase", "")) == "combat" and not live:
		return Logic.result(false, Room.E_PHASE)
	_seq += 1
	var seq := _seq
	var entry := {"type": type, "version": _version}
	var out := Logic.result(false, "")   # în așteptare: rezultatul vine prin snapshot
	if type in PREDICTED:
		entry["backup"] = _view.duplicate(true)
		out = _predict(type, args)
		if not out.ok:
			return out   # respinsă aici: serverul ar respinge-o la fel, deci nu o mai trimitem
	_pending[seq] = entry
	_send("intent", {"seq": seq, "type": type, "args": args})
	return out


func _predict(type: String, args: Dictionary) -> Dictionary:
	match type:
		"move":
			return Logic.move(_view, String(args.id), String(args.zone), int(args.slot))
		"toggle_lock":
			return Logic.toggle_lock(_view)
		"equip":
			return Logic.equip(_view, String(args.id), int(args.index))
	return Logic.choose_reward(_view, int(args.index))


func _ready_fight(args: Dictionary) -> Dictionary:
	if args.has("away"):
		return Logic.result(false, Room.E_UNKNOWN)
	if String(_view.get("phase", "")) != "planning" or _playing:
		return Logic.result(false, Room.E_PHASE)
	if not _fight_sent:
		_fight_sent = true
		_send("ready_fight", {})
		pushed.emit("ready", {})
	return Logic.result(false, "")   # lupta o pornește serverul, când toți sunt gata sau expiră timpul


## Redarea s-a încheiat: abia acum se arată rezultatul, primit încă de la începutul luptei.
func _finish_battle() -> void:
	if not _playing:
		return
	_playing = false
	_revealed_at = Time.get_ticks_msec()
	if _post.is_empty():
		var battle: Dictionary = _view.get("battle", {})
		_view["phase"] = "result"
		_view["result"] = {"winner": battle.get("winner"), "homeDamage": 0, "awayDamage": 0, "placement": null,
			"income": {"base": 0, "interest": 0, "streak": 0, "win": 0, "total": 0}, "item": null}
		return
	var d: Dictionary = _post.d
	var at: int = _post.at
	_post = {}
	_apply_view(d, at, "reveal")


func _advance() -> Dictionary:
	if _playing or _next.is_empty():
		return Logic.result(false, "Se așteaptă începutul rundei următoare.")
	var n: Dictionary = _next
	_next = {}
	_apply_view(n.d, n.at, "silent")
	return Logic.result(true, "")


# ───────────────────────── conexiune ─────────────────────────

## Pornește conexiunea; `then` (create_room sau join_room) rulează după `welcome`.
func open(host_name: String, port_number: int, nickname: String, then := Callable()) -> void:
	host = host_name
	port = port_number
	nick = nickname
	_after_welcome = then
	_closed_reason = ""
	_ensure_link()
	_set_status("connecting")
	_begin_connect()


func create_room() -> void:
	_send("create_room", {})


func join_room(room_code: String) -> void:
	_send("join_room", {"code": room_code.strip_edges().to_upper()})


func set_ready(value: bool) -> void:
	_send("set_ready", {"ready": value})


func start_game() -> void:
	_send("start", {})


## Plecare de bunăvoie: serverul eliberează locul, iar conexiunea se închide.
func leave() -> void:
	if status in ["lobby", "playing", "connected"]:
		_send("leave", {})
	_shutdown("")


func _ensure_link() -> void:
	if _link != null:
		return
	_tree = Engine.get_main_loop() as SceneTree
	_link = NetLink.new()
	_link.session = self
	_tree.root.add_child(_link)
	var api := _tree.get_multiplayer()
	api.connected_to_server.connect(_on_connected)
	api.connection_failed.connect(_on_connect_failed)
	api.server_disconnected.connect(_on_server_gone)
	if api is SceneMultiplayer:
		(api as SceneMultiplayer).allow_object_decoding = false


func _begin_connect() -> void:
	_drop_peer()
	_peer = ENetMultiplayerPeer.new()
	var err := _peer.create_client(host, port)
	if err != OK:
		_peer = null
		_on_connect_failed()
		return
	_connecting = true
	_connect_started = Time.get_ticks_msec()
	_tree.get_multiplayer().multiplayer_peer = _peer


func _drop_peer() -> void:
	if _peer != null:
		_peer.close()
		_peer = null
	if _tree != null:
		_tree.get_multiplayer().multiplayer_peer = null
	_connecting = false


func _on_connected() -> void:
	_connecting = false
	var hello := {"version": String(ProjectSettings.get_setting("application/config/version", "0")),
		"protocol": Room.PROTOCOL, "dataHash": NetServer.compute_data_hash(), "nick": nick, "avatar": avatar}
	if status == "reconnecting" and token != "":
		hello["token"] = token
	_send("hello", hello)


func _on_connect_failed() -> void:
	_connecting = false
	if status == "reconnecting":
		_next_try = Time.get_ticks_msec() + RETRY_MS
		_drop_peer()
		return
	_shutdown(tr("Nu mă pot conecta la serverul %s:%d.") % [host, port])


func _on_server_gone() -> void:
	_connecting = false
	if status == "playing" and token != "":
		_drop_peer()
		_reconnect_until = Time.get_ticks_msec() + RECONNECT_MS
		_next_try = Time.get_ticks_msec()
		_set_status("reconnecting")
		return
	if status != "closed":
		_shutdown(tr("Conexiunea cu serverul s-a pierdut."))


## Apelată din `Net._process` în fiecare cadru: ping, reîncercări, expirări.
func pump(now: int) -> void:
	match status:
		"connecting":
			if _connecting and now - _connect_started > CONNECT_TIMEOUT_MS:
				_shutdown(tr("Nu mă pot conecta la serverul %s:%d.") % [host, port])
		"reconnecting":
			reconnect_left_ms = maxi(0, _reconnect_until - now)
			if now >= _reconnect_until:
				_shutdown(tr("Conexiunea cu serverul s-a pierdut și n-a putut fi refăcută."))
			elif _connecting and now - _connect_started > CONNECT_TIMEOUT_MS:
				_on_connect_failed()
			elif not _connecting and now >= _next_try:
				_begin_connect()
		"connected", "lobby", "playing":
			if now >= _next_ping:
				_next_ping = now + PING_MS
				_send("ping", {"t": now}, true)
	if _watch_want > 0 and status == "playing" and now - _last_watch_sent >= Room.SPECTATE_GAP_MS:
		_last_watch_sent = now
		_send("spectate", {"seat": _watch_want})
		_watch_want = -1
	if status == "playing" and not _playing and not _next.is_empty() and _view.get("phase", "") in ["result", "complete"] \
			and now - _revealed_at >= REVEAL_WAIT_MS and not _eliminated:
		var n: Dictionary = _next
		_next = {}
		_apply_view(n.d, n.at, "push")


func _send(type: String, data: Dictionary, fast := false) -> void:
	if _link == null or _peer == null or _peer.get_connection_status() != MultiplayerPeer.CONNECTION_CONNECTED:
		return
	if fast:
		_link.net_fast.rpc_id(1, type, data)
	else:
		_link.net_msg.rpc_id(1, type, data)


func _set_status(value: String) -> void:
	if status != value:
		status = value
		status_changed.emit(value)


## Închide conexiunea și anunță motivul (gol = plecare de bunăvoie).
func _shutdown(reason: String) -> void:
	if status == "closed":
		return
	_drop_peer()
	_playing = false
	_set_status("closed")
	_closed_reason = reason
	ended.emit(reason)
	if _link != null:
		var api := _tree.get_multiplayer()   # API-ul e cel al arborelui, deci conexiunile mele trebuie scoase
		for pair in [[api.connected_to_server, _on_connected], [api.connection_failed, _on_connect_failed], [api.server_disconnected, _on_server_gone]]:
			if pair[0].is_connected(pair[1]):
				pair[0].disconnect(pair[1])
		_link.session = null
		_link.queue_free()
		_link = null


# ───────────────────────── mesaje ─────────────────────────

func on_message(type: String, data: Dictionary) -> void:
	var now := Time.get_ticks_msec()
	match type:
		"welcome":
			_on_welcome(data)
		"reject":
			var reason := String(data.get("reasonEn", "")) if Loc.lang == "en" else String(data.get("reason", ""))
			rejected.emit(reason)
			_shutdown(reason)
		"joined":
			code = String(data.code)
			token = String(data.token)
			seat = int(data.seat)
			if status != "reconnecting" and status != "playing":
				_set_status("lobby")
			joined_room.emit(code, seat)
		"lobby":
			_on_lobby(data)
		"error":
			_on_error(data)
		"ack":
			_on_ack(data)
		"snapshot":
			_on_snapshot(data, now)
		"battle":
			_on_battle(data)
		"public":
			_on_public(data)
		"market":
			_on_market(data)
		"emote":
			_on_emote(data)
		"companion_move":
			_on_companion_move(data)
		"spectate":
			_on_spectate(data)
		"result":
			pass   # tot ce conține e deja în `snapshot`
		"final":
			_on_final(data)
		"pong":
			var sample := now - int(data.get("t", now))
			rtt_ms = sample if rtt_ms < 0 else int(round(rtt_ms * 0.6 + sample * 0.4))


func _on_welcome(data: Dictionary) -> void:
	if bool(data.get("reconnected", false)):
		reconnected_count += 1
		_fight_sent = false
		_set_status("playing")
		return
	_set_status("connected")
	var then := _after_welcome
	_after_welcome = Callable()
	if then.is_valid():
		then.call()


func _on_lobby(data: Dictionary) -> void:
	lobby = data
	var seats: Array = data.get("seats", [])
	# Locul propriu: aceeași poreclă, cel mai aproape de locul de până acum (un om care pleacă mută locurile).
	var best := -1
	for s in seats:
		if s.kind == "human" and String(s.nick) == nick and (best < 0 or absi(int(s.index) - seat) < absi(best - seat)):
			best = int(s.index)
	if best >= 0:
		seat = best
	if status == "connected":
		_set_status("lobby")
	lobby_changed.emit(data)


func _on_error(data: Dictionary) -> void:
	var message := Loc.msg(String(data.get("message", "")))
	if String(data.get("code", "")) == "room_closed":
		_shutdown(message)
		return
	error_received.emit(message)


func _on_ack(data: Dictionary) -> void:
	var seq := int(data.get("seq", -1))
	var entry: Dictionary = _pending.get(seq, {})
	_pending.erase(seq)
	var ok := bool(data.get("ok", false))
	var message := Loc.msg(String(data.get("message", "")))
	if not ok and entry.has("backup") and int(entry.version) == _version:
		_set_view(entry.backup)   # predicția n-a fost acceptată: înapoi la ce știa serverul
		pushed.emit("snapshot", {"restored": true})
	pushed.emit("ack", {"type": String(entry.get("type", "")), "ok": ok, "message": message})


func _on_snapshot(data: Dictionary, now: int) -> void:
	var phase := String(data.get("phase", ""))
	if status == "lobby" or status == "connected":
		_set_status("playing")
	if _playing:
		if phase == "combat" or phase == "result":
			_post = {"d": data, "at": now}
			var res = data.view.get("result")
			if phase == "combat" and Logic.live_shop() and (res == null or res.get("placement") == null):
				_merge_live(data.view)   # T9: cumpărăturile din luptă se văd imediat; restul vederii așteaptă redarea
		else:
			_next = {"d": data, "at": now}
		return
	if phase == "combat":
		_post = {"d": data, "at": now}   # după reconectare: urmează `battle`, care pornește redarea
		return
	if phase == "result" and not _post.is_empty() and _view.get("phase", "") == "combat":
		_post = {"d": data, "at": now}
		return
	_apply_view(data, now, "push")


## `mode`: "push" anunță interfața, "silent" nu (intenția `advance` a cerut-o ea), "reveal" arată rezultatul după redare.
func _apply_view(data: Dictionary, at: int, mode: String) -> void:
	var view: Dictionary = data.view
	var prev_phase := String(_view.get("phase", ""))
	var gold_before := int(_view.get("gold", 0))
	var level_before := int(_view.get("level", 1))
	if _eliminated and mode != "reveal":
		for key in ["players", "standings", "seats"]:
			if view.has(key):
				_view[key] = view[key]
		pushed.emit("snapshot", {})
		return
	_set_view(view)
	var res = _view.get("result")
	var phase := String(data.get("phase", _view.get("phase", "")))
	if res != null and res.get("placement") != null and phase in ["result", "combat", "complete"]:
		_view["phase"] = "complete"
		_eliminated = true
	elif mode == "reveal":
		_view["phase"] = "result"
	var remaining := int(data.get("remainingMs", 0))
	var left := remaining - (Time.get_ticks_msec() - at) - maxi(0, rtt_ms) / 2
	if String(_view.phase) in ["planning", "result", "market", "pact"] and (mode != "reveal" or String(data.get("phase", "")) == "result") and left > 0:
		deadline = Time.get_ticks_msec() + left
	else:
		deadline = 0.0
	_last_seconds = -2
	if String(_view.phase) == "planning":
		_fight_sent = false
	if mode == "silent":
		return
	if _first_view:
		_first_view = false
		started.emit()
		pushed.emit("snapshot", {"first": true})
	elif prev_phase in ["result", "complete"] and String(_view.phase) in ["planning", "market", "pact"]:
		pushed.emit("round", {"gold_before": gold_before, "level_before": level_before})
	else:
		pushed.emit("snapshot", {"reveal": mode == "reveal"})


## T9: din instantaneul de după o intenție din luptă se iau doar banca, magazinul și economia. Tabla, PV-ul și
## rezultatul rămân cele ale luptei redate (instantaneul are deja decontarea rundei).
const LIVE_KEYS := ["gold", "level", "xp", "bench", "bag", "shop", "locked", "nextId"]


func _merge_live(view: Dictionary) -> void:
	for key in LIVE_KEYS:
		if view.has(key):
			_view[key] = view[key].duplicate(true) if view[key] is Array or view[key] is Dictionary else view[key]
	_version += 1
	pushed.emit("snapshot", {"live": true})


func _set_view(view: Dictionary) -> void:
	_version += 1
	_view.clear()
	_view.merge(view.duplicate(true), true)


func _on_battle(data: Dictionary) -> void:
	var log: Dictionary = data.log
	var battle := {"actors": log.actors, "events": log.events, "winner": log.winner, "ticks": log.ticks,
		"final": [], "homeAlive": 0, "awayAlive": 0}
	_playing = true
	_fight_sent = false
	_view["battle"] = battle
	_view["opponent"] = data.opponent
	_view["phase"] = "combat"
	_view["result"] = null
	_view["choice"] = null
	_version += 1
	battle_log.emit(int(data.round), battle)
	state_changed.emit("begin_battle", Logic.result(true, ""))
	pushed.emit("battle", {"elapsed_ms": int(data.get("elapsedMs", 0))})


## T3: masa Târgului și alegerile celorlalți, în timp real (autorul alegerii primește `snapshot`).
func _on_market(data: Dictionary) -> void:
	if String(_view.get("phase", "")) != "market" or data.get("market") == null:
		return
	_view["market"] = data.market
	_version += 1
	deadline = Time.get_ticks_msec() + maxi(0, int(data.get("remainingMs", 0)) - maxi(0, rtt_ms) / 2)
	_last_seconds = -2
	pushed.emit("market", {})


## Emoția unui rival (C4). Id-ul și locul se verifică și aici: un mesaj străin se ignoră.
func _on_emote(data: Dictionary) -> void:
	var id = data.get("id", "")
	if typeof(id) != TYPE_STRING or not Room.EMOTES.has(id) or typeof(data.get("seat", null)) not in [TYPE_INT, TYPE_FLOAT]:
		return
	if not _view.get("seats", {}).has(int(data.seat)):
		return
	emotes_received += 1
	pushed.emit("emote", {"seat": int(data.seat), "id": id})


## Destinația însoțitorului unui rival (C6): locul și coordonatele se verifică și aici.
func _on_companion_move(data: Dictionary) -> void:
	if typeof(data.get("seat", null)) not in [TYPE_INT, TYPE_FLOAT] or typeof(data.get("x", null)) not in [TYPE_INT, TYPE_FLOAT] or typeof(data.get("z", null)) not in [TYPE_INT, TYPE_FLOAT]:
		return
	var p := Vector2(float(data.x), float(data.z))
	if not _view.get("seats", {}).has(int(data.seat)) or not is_finite(p.x) or not is_finite(p.y) or not Room.WalkArea.standard().contains(p):
		return
	moves_received += 1
	pushed.emit("companion_move", {"seat": int(data.seat), "x": p.x, "z": p.y})


## A4: cere lupta unui rival (vizita în luptă). Cel mult 2 cereri pe secundă: una mai deasă așteaptă în `pump`, iar o cerere
## nouă o înlocuiește pe cea care așteaptă (contează doar ultimul rival ales).
func request_watch(target: int) -> void:
	if status != "playing" or target <= 0:
		return
	var now := Time.get_ticks_msec()
	if now - _last_watch_sent >= Room.SPECTATE_GAP_MS:
		_last_watch_sent = now
		_watch_want = -1
		_send("spectate", {"seat": target})
	else:
		_watch_want = target


## A4: răspunsul serverului: lupta rivalului, cu el pe partea „away”, și ceasul fazei. Un mesaj străin se ignoră.
func _on_spectate(data: Dictionary) -> void:
	var target = data.get("seat", null)
	if typeof(target) not in [TYPE_INT, TYPE_FLOAT] or not _view.get("seats", {}).has(int(target)):
		return
	watches_received += 1
	var battle = null
	var log = data.get("log")
	if log is Dictionary and log.get("actors") is Array and log.get("events") is Array:
		battle = {"actors": log.actors, "events": log.events, "winner": log.get("winner"), "ticks": int(log.get("ticks", 0)),
			"final": [], "homeAlive": 0, "awayAlive": 0}
	var lag := maxi(0, rtt_ms) / 2
	watch_log.emit(int(target), {"battle": battle, "foe": int(data.get("foe", -1)),
		"elapsed_ms": maxi(0, int(data.get("elapsedMs", 0))) + lag, "remaining_ms": maxi(0, int(data.get("remainingMs", 0)) - lag)})


## Trimite destinația însoțitorului meu (cosmetic): cel mult 5 pe secundă, restul se pierd.
func send_companion_move(x: float, z: float) -> void:
	var now := Time.get_ticks_msec()
	if status != "playing" or now - _last_move_sent < Room.MOVE_GAP_MS:
		return
	_last_move_sent = now
	_send("companion_move", {"x": x, "z": z})


## Trimite emoția mea celorlalți (cosmetic; serverul o limitează la una pe secundă).
func send_emote(id: String) -> void:
	if status == "playing" and Room.EMOTES.has(id):
		_send("emote", {"id": id})


func _on_public(data: Dictionary) -> void:
	var id := int(data.seat)
	var seats: Dictionary = _view.get("seats", {})
	if not seats.has(id):
		return
	var entry: Dictionary = seats[id]
	for key in ["board", "bench", "level", "bag", "streak", "pacts", "avatar"]:
		if data.has(key):
			entry[key] = data[key]
	if not _playing and _view.has("players") and id < _view.players.size():
		_view.players[id]["hp"] = int(data.hp)
	pushed.emit("public", {"seat": id})


func _on_final(data: Dictionary) -> void:
	if _playing:
		return
	if String(_view.get("phase", "")) != "complete":
		var place := 0
		for s in data.get("standings", []):
			if int(s.id) == 0:
				place = int(s.place)
		_view["phase"] = "complete"
		var res = _view.get("result")
		if res == null:
			res = {"winner": null, "homeDamage": 0, "awayDamage": 0, "placement": place,
				"income": {"base": 0, "interest": 0, "streak": 0, "win": 0, "total": 0}, "item": null}
			_view["result"] = res
		elif res.get("placement") == null:
			res["placement"] = place
		_eliminated = true
		pushed.emit("snapshot", {"final": true})
	pushed.emit("final", {"seed": data.get("seed", 0)})
