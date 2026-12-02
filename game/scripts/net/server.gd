extends Node
## Serverul online (pasul O2). Pornire: `--headless --path game -- --server --port=24680`.
## Un proces ține mai multe camere (room.gd). Transportul e ENetMultiplayerPeer; mesajele merg prin două funcții
## `@rpc` ale nodului `Net`: `net_msg` (canalul 0, sigur) și `net_fast` (canalul 1, nesigur, doar ping/pong).
## Clientul (pasul O3) trebuie să declare aceleași două funcții, cu aceleași adnotări, pe un nod `Net` aflat
## la aceeași cale. Nucleul (`handle`, `on_disconnect`, `tick`) nu atinge rețeaua, deci se testează în proces,
## cu `send_fn` înlocuit; protocolul e cel din DESIGN.md, „Online (pasul O1)”.

const Logic := preload("res://scripts/game_logic.gd")
const Room := preload("res://scripts/net/room.gd")

const DEFAULT_PORT := 24680
const MAX_MESSAGE_BYTES := 4096
const RATE_PER_SECOND := 20
const MAX_STRIKES := 3
const BAD_CODES_LIMIT := 5
const BLOCK_MS := 60000
const STRIKE_TTL_MS := 60000          # o depășire de limită expiră după 60 s (DESIGN.md, „Online”)
const CLOSE_DELAY_MS := 300
const DATA_FILES := ["rules.json", "economy.json", "expanded_set.json", "v1_set.json", "monsters.json"]

var port := DEFAULT_PORT
var max_rooms := 32
var max_clients := 64
var room_options := {}              # trecut camerelor la creare (cronometre, în teste)
var journal_dir := ""               # dacă nu e gol, jurnalul fiecărei camere se salvează aici la închidere
var log_path := ""                  # dacă nu e gol, jurnalul serverului se scrie și în fișier
var log_lines: Array = []
var quiet := false                  # fără ieșire în consolă (teste)
var send_fn := Callable()           # (peer: int, type: String, data: Dictionary, fast: bool); implicit RPC
var close_fn := Callable()          # (peer: int); implicit ENet
var clock_fn := Callable()          # () -> int; implicit Time.get_ticks_msec
var seed_fn := Callable()           # () -> int; implicit Crypto
var version := ""
var data_hash := ""
var seed_queue: Array = []          # O4: semințe fixe pentru probe, folosite pe rând la pornirea partidelor

var _rooms := {}                    # cod -> Room
var _conns := {}                    # peer -> {authed, nick, room, token, window, strikes, bad_codes, blocked_until}
var _tokens := {}                   # token -> cod
var _closing := {}                  # peer -> ms
var _log_cursor := {}               # cod -> câte intrări din jurnalul camerei au ajuns în jurnalul serverului
var _crypto := Crypto.new()
var _peer: ENetMultiplayerPeer


func _init() -> void:
	name = "Net"
	version = String(ProjectSettings.get_setting("application/config/version", "0"))
	data_hash = compute_data_hash()


# ───────────────────────── pornire ─────────────────────────

## Citește opțiunile din linia de comandă (`--port=`, `--log=`, `--journals=`, `--max-rooms=`) și pornește ENet.
func start_listening(args: Dictionary) -> bool:
	port = int(args.get("port", DEFAULT_PORT))
	max_rooms = int(args.get("max-rooms", max_rooms))
	log_path = String(args.get("log", ""))
	journal_dir = String(args.get("journals", ""))
	if args.has("seeds"):   # `--seeds=1,2,3`: sămânța fiecărei partide pornite, în ordine; apoi seminți aleatorii
		for part in String(args.seeds).split(","):
			seed_queue.append(int(part))
	# Cronometre mai scurte pentru probe (`--planning-ms=`, `--result-ms=`, `--neutral-ms=`, `--final-ms=`).
	for key in [["planning-ms", "planning_ms"], ["result-ms", "result_ms"], ["neutral-ms", "neutral_result_ms"], ["final-ms", "final_ms"], ["combat-ms", "combat_ms"]]:
		if args.has(key[0]):
			room_options[key[1]] = int(args[key[0]])
	if args.has("market-ms"):   # T3 (probă): previzualizarea Târgului și fiecare fereastră durează atât
		room_options["market_preview_ms"] = int(args["market-ms"])
		room_options["market_window_ms"] = int(args["market-ms"])
	if args.has("pact-ms"):   # T4 (probă): alegerea pactului durează atât
		room_options["pact_ms"] = int(args["pact-ms"])
	_peer = ENetMultiplayerPeer.new()
	var err := _peer.create_server(port, max_clients)
	if err != OK:
		log_line("EROARE: nu pot asculta pe portul %d (cod %d)" % [port, err])
		return false
	multiplayer.multiplayer_peer = _peer
	var api := multiplayer as SceneMultiplayer
	if api != null:
		api.allow_object_decoding = false
	multiplayer.peer_connected.connect(peer_connected)
	multiplayer.peer_disconnected.connect(func(id: int): on_disconnect(id, _now()))
	log_line("server pornit: port=%d versiune=%s protocol=%d dataHash=%s" % [port, version, Room.PROTOCOL, data_hash.substr(0, 12)])
	return true


func _process(_delta: float) -> void:
	tick(_now())


## SHA-256 peste rules.json, economy.json, expanded_set.json, v1_set.json și monsters.json (A5), în această ordine. Sfârșiturile de rând CR sunt
## ignorate, ca un client Windows și un server Linux să obțină aceeași valoare.
static func compute_data_hash() -> String:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	for file in DATA_FILES:
		var bytes := FileAccess.get_file_as_bytes("res://data/" + file)
		var clean := PackedByteArray()
		for b in bytes:
			if b != 13:
				clean.append(b)
		ctx.update(clean)
	return ctx.finish().hex_encode()


# ───────────────────────── RPC ─────────────────────────

@rpc("any_peer", "call_remote", "reliable", 0)
func net_msg(type: String, data: Dictionary) -> void:
	handle(multiplayer.get_remote_sender_id(), type, data, _now())


@rpc("any_peer", "call_remote", "unreliable", 1)
func net_fast(type: String, data: Dictionary) -> void:
	handle(multiplayer.get_remote_sender_id(), type, data, _now())


func _send(peer: int, type: String, data: Dictionary, fast := false) -> void:
	if send_fn.is_valid():
		send_fn.call(peer, type, data, fast)
	elif multiplayer.multiplayer_peer != null:
		if fast:
			net_fast.rpc_id(peer, type, data)
		else:
			net_msg.rpc_id(peer, type, data)


func _close_peer(peer: int) -> void:
	if close_fn.is_valid():
		close_fn.call(peer)
	elif _peer != null:
		_peer.disconnect_peer(peer)


func _now() -> int:
	return int(clock_fn.call()) if clock_fn.is_valid() else Time.get_ticks_msec()


# ───────────────────────── mesaje ─────────────────────────

func _new_conn() -> Dictionary:
	return {"authed": false, "nick": "", "avatar": 0, "room": "", "token": "", "window": [], "strikes": [], "bad_codes": [], "blocked_until": 0}


func peer_connected(peer: int) -> void:
	_conns[peer] = _new_conn()
	log_line("conexiune nouă peer=%d" % peer)


## Un mesaj de la clientul `peer`. Limite pe conexiune: 20 de mesaje pe secundă (fără ping) și 4 KB pe mesaj; peste ele
## mesajul e ignorat, iar după 3 depășiri conexiunea se închide.
func handle(peer: int, type: String, data: Dictionary, now: int) -> void:
	if not _conns.has(peer):
		_conns[peer] = _new_conn()
	var c: Dictionary = _conns[peer]
	if _closing.has(peer):
		return
	if var_to_bytes(data).size() > MAX_MESSAGE_BYTES:
		_strike(peer, now, "mesaj prea mare (%d B)" % var_to_bytes(data).size())
		return
	if type == "ping":
		_send(peer, "pong", {"t": data.get("t", 0), "serverTime": now}, true)
		return
	var window: Array = c.window
	while not window.is_empty() and now - int(window[0]) >= 1000:
		window.pop_front()
	if window.size() >= RATE_PER_SECOND:
		_strike(peer, now, "peste %d mesaje pe secundă" % RATE_PER_SECOND)
		return
	window.append(now)
	if type == "hello":
		_hello(peer, c, data, now)
		return
	if not c.authed:
		_error(peer, "no_hello", "Trimite întâi hello.")
		return
	match type:
		"create_room":
			_create_room(peer, c, now)
		"join_room":
			_join_room(peer, c, data, now)
		"set_ready", "start", "leave", "intent", "ready_fight", "emote", "companion_move", "spectate":
			_room_message(peer, c, type, data, now)
		_:
			_error(peer, "unknown", "Mesaj necunoscut.")


func _strike(peer: int, now: int, reason: String) -> void:
	var c: Dictionary = _conns[peer]
	var strikes: Array = c.strikes   # momentele depășirilor; fiecare expiră după STRIKE_TTL_MS
	while not strikes.is_empty() and now - int(strikes[0]) >= STRIKE_TTL_MS:
		strikes.pop_front()
	strikes.append(now)
	log_line("depășire de limită peer=%d (%d/%d): %s" % [peer, strikes.size(), MAX_STRIKES, reason])
	if strikes.size() >= MAX_STRIKES:
		log_line("conexiune închisă peer=%d: prea multe depășiri" % peer)
		_closing[peer] = now + CLOSE_DELAY_MS


func _error(peer: int, code: String, message: String) -> void:
	_send(peer, "error", {"code": code, "message": message})


func _reject(peer: int, reason: String, reason_en: String) -> void:
	log_line("hello respins peer=%d: %s" % [peer, reason_en])
	_send(peer, "reject", {"reason": reason, "reasonEn": reason_en})
	_closing[peer] = _now() + CLOSE_DELAY_MS


func _hello(peer: int, c: Dictionary, data: Dictionary, now: int) -> void:
	if c.authed:
		_error(peer, "duplicate_hello", "Ai trimis deja hello.")
		return
	if str(data.get("version", "")) != version:
		_reject(peer, "Serverul are altă versiune: %s" % version, "The server has a different version: %s" % version)
		return
	if int(data.get("protocol", -1)) != Room.PROTOCOL:
		_reject(peer, "Serverul folosește alt protocol: %d" % Room.PROTOCOL, "The server uses a different protocol: %d" % Room.PROTOCOL)
		return
	if str(data.get("dataHash", "")) != data_hash:
		_reject(peer, "Datele jocului diferă de cele ale serverului.", "The game data differs from the server's.")
		return
	var token := str(data.get("token", ""))
	if token != "":
		_reconnect(peer, c, token, now)
		return
	var nick := str(data.get("nick", ""))
	if not Room.valid_nick(nick):
		_reject(peer, "Poreclă invalidă: 1–16 caractere, litere, cifre, spațiu, - sau _.", "Invalid nickname: 1-16 characters, letters, digits, space, - or _.")
		return
	c.authed = true
	c.nick = nick
	c.avatar = Room.clean_avatar(data.get("avatar", 0))
	log_line("intrare peer=%d poreclă=%s" % [peer, nick])
	_send(peer, "welcome", {"serverTime": now, "reconnected": false})


func _reconnect(peer: int, c: Dictionary, token: String, now: int) -> void:
	var code: String = _tokens.get(token, "")
	var room: Room = _rooms.get(code)
	var seat := room.seat_of_token(token) if room != null else -1
	if seat < 0:
		_reject(peer, "Sesiunea nu mai există.", "The session no longer exists.")
		return
	for other in _conns:   # aceeași persoană revine de pe o conexiune nouă: cea veche se închide
		var oc: Dictionary = _conns[other]
		if other != peer and oc.token == token:
			oc.room = ""
			oc.token = ""
			_closing[other] = now + CLOSE_DELAY_MS
	c.authed = true
	c.nick = room.members[seat].nick
	c.room = code
	c.token = token
	log_line("reconectare sala=%s loc=%d peer=%d" % [code, seat, peer])
	_send(peer, "welcome", {"serverTime": now, "reconnected": true})
	_send(peer, "joined", {"code": code, "seat": seat, "token": token})
	room.reconnect(seat, now)
	_drain(room)


func _create_room(peer: int, c: Dictionary, now: int) -> void:
	if c.room != "":
		_error(peer, "in_room", "Ești deja într-o cameră.")
		return
	if _blocked(peer, c, now):
		return
	if _rooms.size() >= max_rooms:
		_error(peer, "server_full", "Serverul are prea multe camere.")
		return
	var code := _new_code()
	var room := Room.new(code, room_options)
	_rooms[code] = room
	_log_cursor[code] = 0
	log_line("cameră creată sala=%s de=%s (camere: %d)" % [code, c.nick, _rooms.size()])
	_enter(peer, c, room, now)


func _join_room(peer: int, c: Dictionary, data: Dictionary, now: int) -> void:
	if c.room != "":
		_error(peer, "in_room", "Ești deja într-o cameră.")
		return
	if _blocked(peer, c, now):
		return
	var code := str(data.get("code", "")).strip_edges().to_upper()
	var room: Room = _rooms.get(code)
	if room == null or room.phase != "lobby":
		var bad: Array = c.bad_codes
		bad.append(now)
		while not bad.is_empty() and now - int(bad[0]) >= 60000:
			bad.pop_front()
		log_line("cod greșit peer=%d cod=%s (%d în ultimul minut)" % [peer, code, bad.size()])
		if bad.size() >= BAD_CODES_LIMIT:
			c.blocked_until = now + BLOCK_MS
			log_line("conexiune blocată 60 s peer=%d: prea multe coduri greșite" % peer)
		_error(peer, "no_room", "Cod necunoscut sau partida a început.")
		return
	_enter(peer, c, room, now)


func _blocked(peer: int, c: Dictionary, now: int) -> bool:
	if now < int(c.blocked_until):
		_error(peer, "blocked", "Prea multe coduri greșite. Încearcă peste un minut.")
		return true
	return false


func _enter(peer: int, c: Dictionary, room: Room, now: int) -> void:
	var r: Dictionary = room.join(c.nick, now, int(c.avatar))
	if not r.ok:
		_error(peer, "cannot_join", r.message)
		_drain(room)
		return
	c.room = room.code
	c.token = r.token
	_tokens[r.token] = room.code
	log_line("intrare în cameră sala=%s loc=%d poreclă=%s" % [room.code, r.seat, c.nick])
	_send(peer, "joined", {"code": room.code, "seat": r.seat, "token": r.token})
	_drain(room)


func _room_message(peer: int, c: Dictionary, type: String, data: Dictionary, now: int) -> void:
	var room: Room = _rooms.get(c.room)
	if room == null:
		_error(peer, "no_room", "Nu ești într-o cameră.")
		return
	var seat := room.seat_of_token(c.token)
	if seat < 0:
		_error(peer, "no_seat", Room.E_NO_SEAT)
		return
	var r := {"ok": true, "message": ""}
	match type:
		"set_ready":
			r = room.set_ready(seat, bool(data.get("ready", false)), now)
		"start":
			r = room.start(seat, _peek_seed(), now)
			if r.ok and not seed_queue.is_empty():
				seed_queue.pop_front()
		"ready_fight":
			r = room.ready_fight(seat, now)
		"companion_move":
			room.companion_move(seat, data, now)   # cosmetic, ca emote
		"emote":
			room.emote(seat, data, now)   # cosmetic: ignorat în tăcere dacă e invalid sau prea des
		"spectate":
			room.spectate(seat, data, now)   # A4: cosmetic, ca emote; răspunde doar celui care cere
		"intent":
			room.intent(seat, data.get("seq"), data.get("type"), data.get("args", {}), now)   # răspunde prin `ack`
		"leave":
			room.leave(seat, now)
			_tokens.erase(c.token)
			c.room = ""
			c.token = ""
	if not r.ok:
		_error(peer, "refused", r.message)
	_drain(room)


func on_disconnect(peer: int, now: int) -> void:
	var c: Dictionary = _conns.get(peer, {})
	_conns.erase(peer)
	_closing.erase(peer)
	if c.is_empty():
		return
	log_line("deconectare peer=%d poreclă=%s" % [peer, c.nick])
	var room: Room = _rooms.get(c.room)
	if room != null:
		var seat := room.seat_of_token(c.token)
		if seat >= 0:
			room.disconnect_member(seat, now)
		_drain(room)


# ───────────────────────── camere ─────────────────────────

func tick(now: int) -> void:
	for peer in _closing.keys():
		if now >= int(_closing[peer]):
			_closing.erase(peer)
			_close_peer(peer)
	for code in _rooms.keys():
		var room: Room = _rooms[code]
		room.tick(now)
		_drain(room)
		if room.closed:
			_remove_room(room)


## Trimite mesajele camerei și copiază în jurnalul serverului intrările noi ale jurnalului camerei.
func _drain(room: Room) -> void:
	for m in room.take_outbox():
		var peer := _peer_of(room, int(m.to))
		if peer > 0:
			_send(peer, m.type, m.data)
	var from: int = _log_cursor.get(room.code, 0)
	for i in range(from, room.log.size()):
		_log_room_entry(room, room.log[i])
	_log_cursor[room.code] = room.log.size()


func _peer_of(room: Room, seat: int) -> int:
	if seat < 0 or seat >= room.members.size():
		return 0
	var token: String = room.members[seat].token
	for peer in _conns:
		if _conns[peer].token == token and _conns[peer].room == room.code:
			return peer
	return 0


## Intrările relevante, pe linii: începutul și sfârșitul partidei, intențiile respinse cu motivul, durata fiecărei runde.
func _log_room_entry(room: Room, e: Dictionary) -> void:
	match e.k:
		"start":
			log_line("partidă pornită sala=%s sămânța=%d oameni=%d (restul boți)" % [room.code, e.seed, e.humans])
		"reject":
			log_line("intenție respinsă sala=%s loc=%d tip=%s motiv=\"%s\" runda=%d faza=%s" % [room.code, e.seat, e.type, e.reason, e.round, e.phase])
		"round_end":
			log_line("rundă încheiată sala=%s runda=%d durată=%d ms" % [room.code, e.round, e.ms])
		"end_planning":
			log_line("pregătire încheiată sala=%s runda=%d motiv=%s" % [room.code, e.round, e.reason])
		"disconnect", "reconnect", "leave":
			log_line("%s sala=%s loc=%d" % [e.k, room.code, e.seat])
		"final":
			log_line("partidă încheiată sala=%s runda=%d clasament=%s" % [room.code, e.round, str(e.standings)])
		"close":
			log_line("cameră închisă sala=%s motiv=%s" % [room.code, e.reason])


func _remove_room(room: Room) -> void:
	_drain(room)
	if journal_dir != "":
		DirAccess.make_dir_recursive_absolute(journal_dir)
		var f := FileAccess.open(journal_dir.path_join(room.code + ".json"), FileAccess.WRITE)
		if f != null:
			f.store_string(JSON.stringify({"code": room.code, "seed": room.seed_value, "cfg": room.cfg, "digest": room.final_digest, "journal": room.journal()}))
	for token in _tokens.keys():
		if _tokens[token] == room.code:
			_tokens.erase(token)
	for peer in _conns:
		if _conns[peer].room == room.code:
			_conns[peer].room = ""
			_conns[peer].token = ""
			_error(peer, "room_closed", "Camera s-a închis.")
	_rooms.erase(room.code)
	_log_cursor.erase(room.code)
	log_line("camere deschise: %d" % _rooms.size())


func room_count() -> int:
	return _rooms.size()


func get_room(code: String) -> Room:
	return _rooms.get(code)


func _new_code() -> String:
	while true:
		var bytes := _crypto.generate_random_bytes(CODE_LEN)
		var code := ""
		for b in bytes:
			code += Room.ALPHABET[int(b) % Room.ALPHABET.length()]
		if not _rooms.has(code):
			return code
	return ""


const CODE_LEN := Room.CODE_LENGTH


## Sămânța următoarei partide; un `start` respins (nu ești gazdă, partida a început) nu consumă din coadă.
func _peek_seed() -> int:
	return int(seed_queue[0]) & Logic.M32 if not seed_queue.is_empty() else _new_seed()


func _new_seed() -> int:
	if seed_fn.is_valid():
		return int(seed_fn.call())
	var bytes := _crypto.generate_random_bytes(4)
	return (int(bytes[0]) << 24 | int(bytes[1]) << 16 | int(bytes[2]) << 8 | int(bytes[3])) & Logic.M32


func log_line(text: String) -> void:
	var line := "[%s] %s" % [Time.get_datetime_string_from_system(false, true), text]
	log_lines.append(line)
	if log_lines.size() > 2000:
		log_lines = log_lines.slice(1000)
	if not quiet:
		print(line)
	if log_path != "":
		var f := FileAccess.open(log_path, FileAccess.READ_WRITE if FileAccess.file_exists(log_path) else FileAccess.WRITE)
		if f != null:
			f.seek_end()
			f.store_line(line)
