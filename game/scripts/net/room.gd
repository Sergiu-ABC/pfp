extends RefCounted
## Camera online (pasul O2, protocolul din DESIGN.md, „Online”). Nu știe de rețea și nu citește ceasul:
## orice metodă care depinde de timp primește `now` (milisecunde, ceas injectat). Serverul (server.gd) o
## hrănește cu mesajele clienților și golește `outbox`; testele și rejucarea din O4 o folosesc direct.
##
## O cameră ține o singură stare `Logic`: gazda e locul 0, ceilalți oameni locurile 1…n−1 (în ordinea intrării),
## restul locurilor sunt boți. Camera validează fiecare intenție, ține fazele și cronometrele, joacă runda
## (plan_bots, lupte, decontare) și trimite fiecărui om doar vederea filtrată și permutată a locului lui.

const Logic := preload("res://scripts/game_logic.gd")

const PROTOCOL := 1
const ALPHABET := "ABCDEFGHJKMNPQRSTUVWXYZ23456789"
const CODE_LENGTH := 6
const PREP_INTENTS := ["buy", "buy_xp", "reroll", "toggle_lock", "move", "equip", "sell"]
## T9 (v1, `Logic.live_shop`): intențiile acceptate și în luptă; Logic refuză tot ce ar schimba tabla.
const LIVE_INTENTS := PREP_INTENTS
const MAX_ID_LENGTH := 32
## Câmpuri care nu pleacă niciodată din camera în vederea altcuiva (verificate de teste).
const PRIVATE_KEYS := ["shop", "gold", "xp", "rng", "locked", "pool", "seed"]

# Mesajele de eroare sunt chei din translations.csv; clientul le traduce cu Loc.msg.
const E_PHASE := "Acțiunea nu e permisă în această fază."
const E_EXPIRED := "Timpul fazei a expirat."
const E_ELIMINATED := "Ai fost eliminat din partidă."
const E_SEQ := "Intenție veche sau repetată."
const E_ARGS := "Argumente invalide."
const E_UNKNOWN := "Acțiune nepermisă online."
const E_NOT_HOST := "Doar gazda poate porni partida."
const E_STARTED := "Partida a început deja."
const E_NOT_STARTED := "Partida nu a început."
const E_FULL := "Camera e plină."
const E_NO_SEAT := "Nu ai un loc în această cameră."
const E_NO_REWARD := "Nu ai de ales niciun obiect."
const E_ORB_TAKEN := "Globul a fost deja cules."   # A6: același mesaj ca `Logic.collect_orb`

var code := ""
var phase := "lobby"        # lobby, market (T3), pact (T4), planning, combat, result, final
var members: Array = []     # {nick, token, connected, ready, left}; indexul = locul
var state: Dictionary = {}
var seed_value := 0
var cfg := {}
var deadline := 0           # ms: când expiră faza curentă
var phase_started := 0
var round_started := 0
var closed := false
var close_reason := ""
var outbox: Array = []      # {to: loc sau -1 (toți), type, data}
var log: Array = []         # jurnalul camerei: {t, k, ...}; baza rejucării din O4
var token_source := Callable()   # injectabil în teste; implicit Crypto

var _last_seq := {}
var _ready_fight := {}
var _public_dirty := {}
var _public_last := 0
var _empty_since := -1
var _closes_at := 0
var _opponents := {}
var _fight_logs := {}       # loc -> {side, foe, battle} (copie a state.fightLogs după decontare)
var _watch_logs := {}       # A4: loc -> {side, foe, battle}, toate luptele rundei (și cele fără oameni), pentru `spectate`
var _results := {}          # loc -> datele rezultatului rundei
var _combat_ms := 0
var _final_sent := false
var captured: Array = []    # O4: doar la rejucare, mesajele `battle` și `final`
var final_digest := ""      # O4: amprenta stării la final, pentru compararea cu rejucarea
var _crypto := Crypto.new()


func _init(room_code := "", options := {}) -> void:
	code = room_code
	var match_cfg: Dictionary = Logic.economy.get("match", {}) if not Logic.economy.is_empty() else {}
	cfg = {
		"planning_ms": int(match_cfg.get("planningSeconds", 30)) * 1000,
		"result_ms": int(match_cfg.get("resultSeconds", 5)) * 1000,
		"neutral_result_ms": 15000,
		"empty_ms": 300000,
		"final_ms": 60000,
		"public_ms": 200,
		"combat_ms": 0,   # O4: plafon pentru durata luptei, doar în probe (0 = durata reală a redării)
		"market_preview_ms": 4000,   # T3: previzualizarea Târgului și fereastra de alegere (din v1_set.json; probe: --market-ms=)
		"market_window_ms": 4000,
		"pact_ms": 20000,   # T4: cât durează alegerea pactului (din v1_set.json; probe: --pact-ms=)
	}
	if not Logic.market_cfg.is_empty():
		cfg.market_preview_ms = int(Logic.market_cfg.get("previewMs", 4000))
		cfg.market_window_ms = int(Logic.market_cfg.get("windowMs", 4000))
	if not Logic.pact_cfg.is_empty():
		cfg.pact_ms = int(Logic.pact_cfg.get("ms", 20000))
	cfg.merge(options, true)


static func capacity() -> int:
	return 1 + Logic.rules.rivals.size()


## Porecla: 1–16 caractere (litere, cifre, spațiu, `-`, `_`), fără spații la capete.
## Însoțitorul ales (T5, C2): indicele 0…AVATARS-1 în AvatarView.KINDS. O valoare străină devine 0; e doar vizual, nu intră în reguli.
const AVATARS := 6   # C2: cei 6 însoțitori (AvatarView.KINDS), după indice


## Mesaje cosmetice (C4): emoțiile însoțitorului. Nu intră în stare, în jurnal sau în rejucare; serverul le validează și le limitează.
const EMOTES := ["greet", "dance", "anger"]
const EMOTE_GAP_MS := 1000
const MOVE_GAP_MS := 200   # C6: `companion_move`, cel mult 5 pe secundă pe loc
const SPECTATE_GAP_MS := 500   # A4: `spectate`, cel mult 2 pe secundă pe loc
const RoundFights := preload("res://scripts/session/round_fights.gd")
const WalkArea := preload("res://scripts/walk_area.gd")


## Emoția `data.id` a locului `seat`, trimisă celorlalți oameni din cameră (cu locul văzut din vederea fiecăruia). Un id necunoscut,
## un loc străin sau mai mult de unul pe secundă se ignoră (întoarce false). Nu schimbă nimic în joc.
func emote(seat: int, data: Dictionary, now: int) -> bool:
	if not _is_seat(seat) or members[seat].left or not members[seat].connected or phase == "lobby" or closed:
		return false
	var id = data.get("id", "")
	if typeof(id) != TYPE_STRING or not EMOTES.has(id):
		return false
	if now - int(members[seat].get("emote_at", -1000000)) < EMOTE_GAP_MS:
		return false
	members[seat]["emote_at"] = now
	for j in members.size():
		if j != seat and not members[j].left:
			_send(j, "emote", {"seat": _map(seat, j), "id": id})
	return true


## Destinația însoțitorului locului `seat` (x, z în coordonatele tablei lui), trimisă celorlalți oameni cu locul din vederea fiecăruia.
## Valorile care nu sunt numere finite, cele din afara zonei de mers (gol, decor, pietrele de colț; tabla e permisă, A3) și cele
## mai dese de 200 ms se ignoră.
func companion_move(seat: int, data: Dictionary, now: int) -> bool:
	if not _is_seat(seat) or members[seat].left or not members[seat].connected or phase == "lobby" or closed:
		return false
	var x = data.get("x", null)
	var z = data.get("z", null)
	if typeof(x) not in [TYPE_INT, TYPE_FLOAT] or typeof(z) not in [TYPE_INT, TYPE_FLOAT]:
		return false
	if not is_finite(float(x)) or not is_finite(float(z)) or not WalkArea.standard().contains(Vector2(float(x), float(z))):
		return false
	if now - int(members[seat].get("move_at", -1000000)) < MOVE_GAP_MS:
		return false
	members[seat]["move_at"] = now
	for j in members.size():
		if j != seat and not members[j].left:
			_send(j, "companion_move", {"seat": _map(seat, j), "x": snappedf(float(x), 0.01), "z": snappedf(float(z), 0.01)})
	return true


## A4: vizita în luptă. Locul `seat` cere lupta locului `data.seat` (din vederea lui) din runda curentă; răspunsul `spectate`
## are jurnalul orientat cu locul vizitat pe partea „away”, adversarul lui (din vederea celui care cere), `elapsedMs` și
## `remainingMs` din faza de luptă. Un loc fără luptă în runda asta (eliminat) primește `log: null`. Valorile străine, locul
## propriu, faza greșită și cererile mai dese de 500 ms se ignoră (întoarce false). Nu intră în stare sau în jurnal.
func spectate(seat: int, data: Dictionary, now: int) -> bool:
	if not _is_seat(seat) or members[seat].left or not members[seat].connected or phase != "combat" or closed:
		return false
	var asked = data.get("seat", null)
	if typeof(asked) not in [TYPE_INT, TYPE_FLOAT] or not is_finite(float(asked)) or float(asked) != floorf(float(asked)):
		return false
	var shown := int(asked)
	if shown <= 0 or shown >= capacity():
		return false
	if now - int(members[seat].get("spectate_at", -1000000)) < SPECTATE_GAP_MS:
		return false
	members[seat]["spectate_at"] = now
	var target := _map(shown, seat)
	var reply := {"seat": shown, "round": state.round, "log": null, "foe": -1,
		"elapsedMs": now - phase_started, "remainingMs": maxi(0, deadline - now)}
	if _watch_logs.has(target):
		var entry: Dictionary = _watch_logs[target]
		var b: Dictionary = RoundFights.as_visited(entry)
		reply.log = {"actors": b.actors, "events": b.events, "winner": b.winner, "ticks": b.ticks}
		reply.foe = -1 if int(entry.foe) < 0 else _map(int(entry.foe), seat)
	_send(seat, "spectate", reply)
	return true


static func clean_avatar(value) -> int:
	if typeof(value) != TYPE_INT and typeof(value) != TYPE_FLOAT:
		return 0
	return clampi(int(value), 0, AVATARS - 1)


## Avatarul unui loc: al omului, ales la `hello`; al botului, fix după loc.
func avatar_of(seat: int) -> int:
	return members[seat].avatar if seat < members.size() else seat % AVATARS


static func valid_nick(nick: String) -> bool:
	if nick.length() < 1 or nick.length() > 16 or nick != nick.strip_edges():
		return false
	for ch in nick:
		if not (ch == " " or ch == "-" or ch == "_" or ch.to_lower() != ch.to_upper() or (ch >= "0" and ch <= "9")):
			return false
	return true


# ───────────────────────── lobby ─────────────────────────

func join(nick: String, now: int, avatar := 0) -> Dictionary:
	if closed:
		return _fail("Camera e închisă.")
	if phase != "lobby":
		return _fail(E_STARTED)
	if members.size() >= capacity():
		return _fail(E_FULL)
	members.append({"nick": nick, "token": _new_token(), "connected": true, "ready": false, "left": false, "avatar": clean_avatar(avatar)})
	var seat := members.size() - 1
	_log(now, "join", {"seat": seat, "nick": nick, "avatar": members[seat].avatar})
	_broadcast_lobby()
	return {"ok": true, "message": "", "seat": seat, "token": members[seat].token}


func set_ready(seat: int, ready: bool, _now := 0) -> Dictionary:
	if phase != "lobby":
		return _fail(E_STARTED)
	if not _is_seat(seat):
		return _fail(E_NO_SEAT)
	members[seat].ready = ready
	_broadcast_lobby()
	return {"ok": true, "message": ""}


func start(seat: int, seed_for_game: int, now: int) -> Dictionary:
	if phase != "lobby":
		return _fail(E_STARTED)
	if seat != 0 or members.is_empty():
		return _fail(E_NOT_HOST)
	seed_value = seed_for_game & Logic.M32
	state = Logic.create(seed_value)
	state["online"] = true
	for k in members.size():
		var holder: Dictionary = _holder(k)
		holder["human"] = true
		holder["connected"] = members[k].connected
		state.players[k].name = members[k].nick
	_log(now, "start", {"seed": seed_value, "humans": members.size(), "nicks": members.map(func(m): return m.nick),
		"avatars": members.map(func(m): return m.avatar)})
	if Logic.market_due(state):
		_begin_market(now)   # A5 (v1): Târgul de deschidere, înainte de 1-1
	elif Logic.pact_due(state):
		_begin_pact(now)   # 2-1: primul pact, înaintea primei pregătiri
	else:
		_begin_planning(now)
	return {"ok": true, "message": ""}


## Plecarea unui om. În lobby eliberează locul (următorul devine gazdă); în partidă locul trece la bot.
func leave(seat: int, now: int) -> void:
	if not _is_seat(seat):
		return
	if phase == "lobby":
		_log(now, "leave", {"seat": seat, "nick": members[seat].nick})
		members.remove_at(seat)
		_broadcast_lobby()
		return
	members[seat].left = true
	members[seat].connected = false
	_holder(seat)["connected"] = false
	_log(now, "leave", {"seat": seat, "nick": members[seat].nick})
	_public_dirty[seat] = true
	_check_early(now)


## Conexiunea s-a pierdut. În lobby e ca plecarea; în partidă locul rămâne uman și e jucat de bot până la revenire.
func disconnect_member(seat: int, now: int) -> void:
	if not _is_seat(seat) or not members[seat].connected:
		return
	if phase == "lobby":
		leave(seat, now)
		return
	members[seat].connected = false
	_holder(seat)["connected"] = false
	_log(now, "disconnect", {"seat": seat})
	_public_dirty[seat] = true
	_check_early(now)


## Reconectarea cu token: redă starea curentă (snapshot, lupta în curs, rezultatul sau finalul).
func reconnect(seat: int, now: int) -> void:
	if not _is_seat(seat) or members[seat].left or phase == "lobby":
		return
	members[seat].connected = true
	_holder(seat)["connected"] = true
	_log(now, "reconnect", {"seat": seat})
	_public_dirty[seat] = true
	_send_snapshot(seat, now)
	if phase == "combat" and _fight_logs.has(seat):
		_send(seat, "battle", _battle_message(seat, now - phase_started))
	elif phase == "result" and _results.has(seat):
		_send(seat, "result", _result_message(seat))
	elif phase == "final":
		_send(seat, "final", _final_message(seat))


func seat_of_token(token: String) -> int:
	for k in members.size():
		if members[k].token == token and not members[k].left:
			return k
	return -1


func humans_connected() -> int:
	var n := 0
	for m in members:
		if m.connected and not m.left:
			n += 1
	return n


func lobby_info() -> Dictionary:
	var seats: Array = []
	for i in capacity():
		if i < members.size():
			var m: Dictionary = members[i]
			seats.append({"index": i, "nick": m.nick, "kind": "human", "ready": m.ready, "connected": m.connected, "avatar": m.avatar})
		else:
			seats.append({"index": i, "nick": "", "kind": "empty", "ready": false, "connected": false, "avatar": 0})
	return {"code": code, "host": 0, "seats": seats}


# ───────────────────────── intenții ─────────────────────────

## Validează și aplică o intenție. Respinsă, nu schimbă starea. Trimite `ack` autorului și, dacă a fost
## acceptată, instantaneul lui; ceilalți primesc `public` (grupat, în `tick`).
func intent(seat: int, seq, type, args, now: int) -> Dictionary:
	var message := _intent_error(seat, seq, type, args, now)
	if message != "":
		_log(now, "reject", {"seat": seat, "type": str(type), "reason": message, "round": _round(), "phase": phase})
		if _is_seat(seat):
			_send(seat, "ack", {"seq": seq if typeof(seq) == TYPE_INT else -1, "ok": false, "message": message, "phase": phase})
		return {"ok": false, "message": message}
	var holder: Dictionary = _holder(seat)
	var r: Dictionary
	match String(type):
		"buy":
			r = Logic.buy(holder, int(args.slot))
		"buy_xp":
			r = Logic.buy_xp(holder)
		"reroll":
			r = Logic.reroll(holder)
		"toggle_lock":
			r = Logic.toggle_lock(holder)
		"move":
			r = Logic.move(holder, String(args.id), String(args.zone), int(args.slot))
		"equip":
			r = Logic.equip(holder, String(args.id), int(args.index))
		"sell":
			r = Logic.sell(holder, String(args.id))
		"market_pick":
			r = Logic.market_pick(state, seat, int(args.index))
		"pact_pick":
			r = Logic.pact_pick(state, seat, int(args.index))
		"pact_reroll":
			r = Logic.pact_reroll(state, seat, int(args.get("index", -1)))
		"collect_orb":
			r = Logic.collect_orb(holder, int(args.index))   # A6: în faza de rezultat
		_:
			r = Logic.choose_reward(holder, int(args.index))
	if r.ok:
		_log(now, "intent", {"seat": seat, "seq": seq, "type": type, "args": args.duplicate(true), "round": _round(), "phase": phase})
		_public_dirty[seat] = true
	else:
		_log(now, "reject", {"seat": seat, "type": str(type), "reason": r.message, "round": _round(), "phase": phase})
	_send(seat, "ack", {"seq": seq, "ok": r.ok, "message": r.message, "phase": phase})
	if r.ok:
		_send_snapshot(seat, now)
		if String(type) == "market_pick":
			_send_market(now, seat)   # T3: ceilalți văd alegerea imediat
		if String(type) == "pact_pick":
			_check_pact_early(now)    # T4: când au ales toți oamenii conectați, pactele se închid
	return {"ok": r.ok, "message": r.message}


## Pornire anticipată: lupta începe când toți oamenii conectați și în viață au trimis-o.
func ready_fight(seat: int, now: int) -> Dictionary:
	if phase != "planning":
		return _fail(E_PHASE)
	if not _is_seat(seat) or members[seat].left:
		return _fail(E_NO_SEAT)
	if not _alive(seat):
		return _fail(E_ELIMINATED)
	if now >= deadline:
		return _fail(E_EXPIRED)
	_ready_fight[seat] = true
	_log(now, "ready_fight", {"seat": seat, "round": _round()})
	_check_early(now)
	return {"ok": true, "message": ""}


func _intent_error(seat: int, seq, type, args, now: int) -> String:
	var live: bool = phase == "combat" and Logic.live_shop() and LIVE_INTENTS.has(type)
	if phase != "planning" and phase != "result" and phase != "market" and phase != "pact" and not live:
		return E_PHASE if phase != "lobby" else E_NOT_STARTED
	if not _is_seat(seat) or members[seat].left:
		return E_NO_SEAT
	if typeof(type) != TYPE_STRING or typeof(args) != TYPE_DICTIONARY or typeof(seq) != TYPE_INT:
		return E_ARGS
	if not alive_seat(seat):
		return E_ELIMINATED
	if not (PREP_INTENTS.has(type) or ["choose_reward", "collect_orb", "market_pick", "pact_pick", "pact_reroll"].has(type)):
		return E_UNKNOWN
	var wanted: String = {"choose_reward": "result", "collect_orb": "result", "market_pick": "market", "pact_pick": "pact", "pact_reroll": "pact"}.get(type, "planning")
	if phase != wanted and not live:
		return E_PHASE
	if now >= deadline:
		return E_EXPIRED
	if seq <= int(_last_seq.get(seat, -1)):
		return E_SEQ
	_last_seq[seat] = seq
	return _args_error(_holder(seat), type, args, seat)


func _args_error(holder: Dictionary, type: String, args: Dictionary, seat := -1) -> String:
	match type:
		"buy":
			if not _is_int_in(args.get("slot"), holder.shop.size()):
				return E_ARGS
		"move":
			if not _owns(holder, args.get("id")) or not ["board", "bench"].has(args.get("zone")):
				return E_ARGS
			if not _is_int_in(args.get("slot"), holder[args.zone].size()):
				return E_ARGS
		"equip":
			if not _owns(holder, args.get("id")) or not _is_int_in(args.get("index"), holder.bag.size()):
				return E_ARGS
		"sell":
			if not _owns(holder, args.get("id")):
				return E_ARGS
		"market_pick":
			if state.get("market") == null or not _is_int_in(args.get("index"), state.market.offers.size()):
				return E_ARGS
		"pact_pick":
			if state.get("pact") == null or not state.pact.offers.has(seat) 					or not _is_int_in(args.get("index"), state.pact.offers[seat].options.size()):
				return E_ARGS
		"pact_reroll":   # T7: `index` cerut cu reroll pe opțiune; altfel, dacă e trimis, tot un întreg valid
			var needs: bool = Logic.pact_reroll_each()
			if (needs or args.has("index")) and (state.get("pact") == null or not state.pact.offers.has(seat) 					or not _is_int_in(args.get("index"), state.pact.offers[seat].options.size())):
				return E_ARGS
		"collect_orb":   # A6: index întreg al unui glob încă necules
			if not holder.get("loot") is Array or not _is_int_in(args.get("index"), holder.loot.size()):
				return E_ARGS
			if bool(holder.loot[args.index].get("taken", false)):
				return E_ORB_TAKEN
		"choose_reward":
			if holder.get("choice") == null:
				return E_NO_REWARD
			if not _is_int_in(args.get("index"), holder.choice.options.size()):
				return E_ARGS
	return ""


static func _is_int_in(value, size: int) -> bool:
	return typeof(value) == TYPE_INT and value >= 0 and value < size


func _owns(holder: Dictionary, id) -> bool:
	if typeof(id) != TYPE_STRING or String(id).length() > MAX_ID_LENGTH:
		return false
	for entry in Logic.owned(holder):
		if entry.unit.id == id:
			return true
	return false


# ───────────────────────── ceasul ─────────────────────────

func tick(now: int) -> void:
	if closed:
		return
	if phase == "final":
		if now >= _closes_at:
			_close(now, "final")
			return
	elif humans_connected() == 0:
		if _empty_since < 0:
			_empty_since = now
		elif now - _empty_since >= int(cfg.empty_ms):
			_close(now, "gol")
			return
	else:
		_empty_since = -1
	if now - _public_last >= int(cfg.public_ms):
		_flush_public(now)
	if deadline <= 0 or now < deadline:
		return
	match phase:
		"market":
			_market_step(now)
		"pact":
			_pact_step(now, "timeout")
		"planning":
			_end_planning(now, "timeout")
		"combat":
			_start_result(now)
		"result":
			_end_result(now)


func remaining_ms(now: int) -> int:
	return maxi(0, deadline - now) if deadline > 0 and phase != "lobby" and phase != "final" else 0


func _check_early(now: int) -> void:
	if phase == "pact":
		_check_pact_early(now)
		return
	if phase != "planning":
		return
	var active := 0
	for k in members.size():
		if members[k].connected and not members[k].left and _alive(k):
			active += 1
			if not _ready_fight.has(k):
				return
	if active > 0:
		_end_planning(now, "early")


## T3: începutul unei runde cu Târg (v1). Previzualizarea durează `market_preview_ms`, apoi fiecare fereastră
## `market_window_ms`; la sfârșitul ultimei ferestre începe pregătirea rundei.
func _begin_market(now: int) -> void:
	Logic.market_open(state)
	phase = "market"
	phase_started = now
	round_started = now
	deadline = now + int(cfg.market_preview_ms)
	_ready_fight = {}
	_opponents = {}
	_fight_logs = {}
	_watch_logs = {}
	_results = {}
	for k in members.size():
		if _alive(k):
			_opponents[k] = Logic.opponent_of(state, k)
	_log(now, "market_open", {"round": state.round, "offers": state.market.offers.map(func(o): return [o.line, o.component]), "order": state.market.order.duplicate()})
	for k in members.size():
		_public_dirty[k] = true
		_send_snapshot(k, now)


## Expiră previzualizarea sau o fereastră: alegerile automate, apoi fereastra următoare sau pregătirea.
func _market_step(now: int) -> void:
	_log(now, "market_step", {"round": state.round, "window": int(state.market.window)})
	var done := Logic.market_step(state)
	for k in members.size():
		_public_dirty[k] = true
	if done:
		if Logic.pact_due(state):
			_begin_pact(now)   # runda are și Pacte: după Târg
		else:
			_begin_planning(now)
		return
	phase_started = now
	deadline = now + int(cfg.market_window_ms)
	for k in members.size():
		_send_snapshot(k, now)


## Mesajul `market`: masa și alegerile, trimise tuturor în afară de autorul alegerii (el primește `snapshot`).
func _send_market(now: int, except: int) -> void:
	for k in members.size():
		if k != except:
			_send(k, "market", {"round": _round(), "remainingMs": remaining_ms(now), "market": _market_view(k)})


## Masa văzută de locul `k` (ID-urile 0 și k schimbate, ca în rest); `null` în afara Târgului.
func _market_view(k: int):
	if state.get("market") == null:
		return null
	var m: Dictionary = state.market
	var picks := {}
	for id in m.picks:
		picks[_map(int(id), k)] = m.picks[id]
	return {
		"round": m.round, "window": m.window, "windows": Logic.market_window_count(state), "picks": picks,
		"order": m.order.map(func(id): return _map(int(id), k)),
		"offers": m.offers.map(func(o): return {"line": o.line, "component": o.component, "by": _map(int(o.by), k) if int(o.by) >= 0 else -1, "sold": o.sold}),
	}


## T4: începutul unei runde cu Pacte (v1). Fiecare participant în viață are oferta lui; cronometrul e al serverului.
func _begin_pact(now: int) -> void:
	Logic.pact_open(state)
	phase = "pact"
	phase_started = now
	round_started = now
	deadline = now + int(cfg.pact_ms)
	_ready_fight = {}
	_opponents = {}
	_fight_logs = {}
	_watch_logs = {}
	_results = {}
	for k in members.size():
		if _alive(k):
			_opponents[k] = Logic.opponent_of(state, k)
	var offered := {}
	for id in state.pact.offers:
		offered[str(id)] = state.pact.offers[id].options.duplicate()
	_log(now, "pact_open", {"round": state.round, "offers": offered})
	for k in members.size():
		_public_dirty[k] = true
		_send_snapshot(k, now)


## Expiră ceasul sau au ales toți oamenii: cei rămași (boți, oameni deconectați sau care n-au ales) primesc alegerea
## automată, apoi începe pregătirea.
func _pact_step(now: int, reason: String) -> void:
	_log(now, "pact_step", {"round": state.round, "reason": reason})
	Logic.pact_step(state)
	for k in members.size():
		_public_dirty[k] = true
	_begin_planning(now)


## Închidere anticipată: toți oamenii conectați și în viață au ales (cel puțin unul).
func _check_pact_early(now: int) -> void:
	if phase != "pact" or state.get("pact") == null:
		return
	var active := 0
	for k in members.size():
		if members[k].connected and not members[k].left and _alive(k):
			active += 1
			if int(state.pact.offers[k].picked) < 0:
				return
	if active > 0:
		_pact_step(now, "early")


## Oferta locului `k` (și numai a lui): cheile pactelor, reroll-ul folosit și indexul ales; `null` în afara fazei.
func _pact_view(k: int):
	if state.get("pact") == null or not state.pact.offers.has(k):
		return null
	var o: Dictionary = state.pact.offers[k]
	var view := {"round": state.pact.round, "options": o.options.duplicate(), "rerolled": o.rerolled, "picked": o.picked}
	if o.has("rerolls"):
		view["rerolls"] = o.rerolls.duplicate()   # T7: reroll-ul folosit pe fiecare opțiune
	return view


func _begin_planning(now: int) -> void:
	phase = "planning"
	phase_started = now
	round_started = now
	var cap := Logic.planning_cap(int(state.round))   # A5: 20 s în etapa 1 (v1)
	deadline = now + (int(cfg.planning_ms) if cap < 0 else mini(int(cfg.planning_ms), cap * 1000))
	_ready_fight = {}
	_opponents = {}
	_fight_logs = {}
	_watch_logs = {}
	_results = {}
	for k in members.size():
		if _alive(k):
			_opponents[k] = Logic.opponent_of(state, k)
	_log(now, "round_start", {"round": state.round})
	for k in members.size():
		_send_snapshot(k, now)


func _end_planning(now: int, reason: String) -> void:
	_log(now, "end_planning", {"round": state.round, "reason": reason})
	if Logic.live_shop():
		state["holdRelease"] = true   # T9: eliminările întorc unitățile în stoc după redare (`_start_result`)
		state["heldRelease"] = []
	var human := func(id: int) -> bool: return Logic.is_human(state, id)   # A4: luptele lor vin din `state.fightLogs`
	if _alive(0):
		var r: Dictionary = Logic.begin_battle(state)   # planul boților și al oamenilor deconectați; lupta locului 0
		if not r.ok:
			push_error("begin_battle: " + String(r.message))
		_watch_logs = RoundFights.compute(state, human)   # A4: luptele fără oameni, cu echipele de dinaintea decontării
		Logic.finish_battle(state)
	else:
		Logic.plan_bots(state)
		_watch_logs = RoundFights.compute(state, human)
		Logic.settle_round(state, null)
	state.erase("holdRelease")
	_fight_logs = state.get("fightLogs", {}).duplicate()
	_watch_logs.merge(_fight_logs, true)
	_combat_ms = 1500
	for k in members.size():
		if _fight_logs.has(k):
			var b: Dictionary = _fight_logs[k].battle
			var away := 0
			for a in b.actors:
				if a.side == "away":
					away += 1
			_combat_ms = maxi(_combat_ms, int(1100 + 120 * away + int(b.ticks) * int(Logic.rules.battleTickMs) + 1500))
	if int(cfg.combat_ms) > 0:
		_combat_ms = mini(_combat_ms, int(cfg.combat_ms))
	_build_results()
	phase = "combat"
	phase_started = now
	deadline = now + _combat_ms
	if Logic.live_shop():
		for k in members.size():
			if _alive(k):
				_holder(k)["battleLock"] = true   # T9: magazinul e deschis cât se redă lupta; tabla rămâne cea din luptă
	for k in members.size():
		if _fight_logs.has(k):
			_send(k, "battle", _battle_message(k, 0))
			_send_snapshot(k, now)   # O3: vederea de după decontare; clientul o ține până se termină redarea


func _start_result(now: int) -> void:
	_log(now, "end_combat", {"round": state.round})
	if Logic.live_shop():
		Logic.release_held(state)
		for k in members.size():
			var holder: Dictionary = _holder(k)
			if holder.has("battleLock"):
				Logic.end_live_battle(state, holder)   # T9: evoluțiile amânate și venitul pe aurul de după cumpărături
				if _results.has(k) and _alive(k):
					var r: Dictionary = _results[k]
					r.income = Logic.round_income(holder, int(state.round), r.winner == "home")   # ca în `_build_results`, pe aurul de acum
	phase = "result"
	phase_started = now
	var neutral := Logic.is_neutral(int(state.round))
	deadline = now + int(cfg.neutral_result_ms if neutral and not Logic.monster_rounds() else cfg.result_ms)   # A5: rundele cu monștri n-au alegere
	for k in members.size():
		if _results.has(k):
			_send(k, "result", _result_message(k))
		_send_snapshot(k, now)


func _end_result(now: int) -> void:
	_log(now, "round_end", {"round": state.round, "ms": now - round_started})
	if Logic.match_over(state):
		_final(now)
		return
	_auto_rewards(now)
	if not _humans_in_game():
		Logic.simulate_to_end(state)   # nimeni nu mai joacă: restul partidei se decide imediat
		_final(now)
		return
	if _alive(0):
		var r: Dictionary = Logic.advance(state)
		if not r.ok:
			push_error("advance: " + String(r.message))
	else:
		Logic.advance_bots(state)
		state.round += 1
	if Logic.market_due(state):
		_begin_market(now)
	elif Logic.pact_due(state):
		_begin_pact(now)
	else:
		_begin_planning(now)


## Recompensele nealese la expirare: alege serverul, cu `bot_pick_reward`.
func _auto_rewards(now: int) -> void:
	for k in members.size():
		var holder: Dictionary = _holder(k)
		if _alive(k) and holder.get("choice") != null and holder.choice.picked < 0:
			holder.choice.picked = holder.choice.options.find(Logic.bot_pick_reward(holder, holder.choice.options))
			_log(now, "auto_reward", {"seat": k, "index": holder.choice.picked})


func _final(now: int) -> void:
	phase = "final"
	deadline = 0
	phase_started = now
	_closes_at = now + int(cfg.final_ms)
	final_digest = state_digest()
	_log(now, "final", {"round": state.round, "digest": final_digest, "standings": _standings_list(0).map(func(s): return [s.id, s.place])})
	for k in members.size():
		_send(k, "final", _final_message(k))


func _close(now: int, reason: String) -> void:
	closed = true
	close_reason = reason
	_log(now, "close", {"reason": reason})


func _humans_in_game() -> bool:
	for k in members.size():
		if _alive(k):
			return true
	return false


# ───────────────────────── mesaje și vederi ─────────────────────────

func _send(seat: int, type: String, data: Dictionary) -> void:
	if seat >= 0 and (not _is_seat(seat) or not members[seat].connected):
		return
	outbox.append({"to": seat, "type": type, "data": data})


func take_outbox() -> Array:
	var out := outbox
	outbox = []
	return out


func _broadcast_lobby() -> void:
	var info := lobby_info()
	for k in members.size():
		_send(k, "lobby", info)


func _send_snapshot(seat: int, now: int) -> void:
	if not _is_seat(seat) or not members[seat].connected:
		return
	_send(seat, "snapshot", {"round": _round(), "phase": _view_phase(), "remainingMs": remaining_ms(now), "view": view_for(seat)})


func _flush_public(now: int) -> void:
	_public_last = now
	if _public_dirty.is_empty() or state.is_empty():
		return
	for s in _public_dirty:
		for r in members.size():
			if r == s:
				continue
			var holder: Dictionary = _holder(s)
			_send(r, "public", {
				"seat": _map(s, r), "board": holder.board.duplicate(true), "bench": holder.bench.duplicate(true),
				"level": holder.level, "hp": state.players[s].hp, "streak": holder.streak, "bag": holder.bag.duplicate(),
				"pacts": holder.get("pacts", []).duplicate(true), "avatar": avatar_of(s),
			})
	_public_dirty = {}


func _view_phase() -> String:
	return "complete" if phase == "final" else phase


## Id-ul `id` din punctul de vedere al locului `k`: 0 și k își schimbă locurile.
static func _map(id: int, k: int) -> int:
	if id == 0:
		return k
	if id == k:
		return 0
	return id


## Vederea locului `k`: aceeași formă ca starea locală, cu el însuși pe locul 0. Fără magazinele, aurul, XP-ul,
## blocarea și opțiunile altora; fără `seed`, `rng`, `pool`; fără `history`.
func view_for(k: int) -> Dictionary:
	var holder: Dictionary = _holder(k)
	var players: Array = []
	for p in state.players:
		players.append(p.duplicate())
	var mine: Dictionary = players[k].duplicate()
	var host: Dictionary = players[0].duplicate()
	players[0] = {"id": 0, "name": Logic.rules.player.name, "hp": mine.hp, "color": Logic.rules.player.color}
	if k != 0:
		players[k] = {"id": k, "name": host.name, "hp": host.hp, "color": mine.color}
	var seats := {}
	for j in capacity():
		if j == k:
			continue
		seats[_map(j, k)] = _public_seat(j, k)
	var standings := {}
	for id in state.standings:
		standings[_map(id, k)] = state.standings[id].duplicate()
	var opponent = _opponents.get(k, Logic.NEUTRAL)
	var view := {
		"round": state.round, "phase": _view_phase(), "level": holder.level, "xp": holder.xp, "gold": holder.gold,
		"streak": holder.streak, "board": holder.board.duplicate(true), "bench": holder.bench.duplicate(true),
		"bag": holder.bag.duplicate(), "shop": holder.shop.duplicate(), "locked": holder.locked, "nextId": holder.nextId,
		"opponent": Logic.NEUTRAL if opponent.id < 0 else players[_map(int(opponent.id), k)].duplicate(),
		"battle": null, "result": null, "choice": holder.get("choice").duplicate(true) if holder.get("choice") != null else null,
		"players": players, "seats": seats, "standings": standings, "history": [], "online": true,
		"market": _market_view(k),
		"pacts": holder.get("pacts", []).duplicate(true), "pact": _pact_view(k),
		"loot": holder.get("loot", []).duplicate(true) if holder.get("loot") is Array else [],   # A6: globurile de pe tablă
	}
	if phase == "combat" or phase == "result" or phase == "final":
		if _fight_logs.has(k):
			view.battle = _oriented(k)
		if _results.has(k):
			view.result = _result_state(k)
	return view


func _public_seat(j: int, viewer: int) -> Dictionary:
	var holder: Dictionary = _holder(j)
	var human: bool = bool(holder.get("human", false))
	return {
		"id": _map(j, viewer), "style": "om" if human else holder.get("style", ""), "level": holder.level,
		"board": holder.board.duplicate(true), "bench": holder.bench.duplicate(true), "bag": holder.bag.duplicate(),
		"streak": holder.streak, "won": bool(holder.get("won", false)), "human": human, "connected": bool(holder.get("connected", true)),
		"pacts": holder.get("pacts", []).duplicate(true), "avatar": avatar_of(j),
		"loot": holder.get("loot", []).duplicate(true) if holder.get("loot") is Array else [],   # A6: culesul animat al rivalului
	}


func _standings_list(viewer: int) -> Array:
	var out: Array = []
	for p in Logic.ranking(state):
		out.append({"id": _map(int(p.id), viewer), "name": p.name if p.id != viewer else Logic.rules.player.name, "hp": p.hp,
			"place": state.standings[p.id].place if state.standings.has(p.id) else 0})
	return out


## Jurnalul luptei locului `k`, orientat astfel încât el să fie echipa „home”.
func _oriented(k: int) -> Dictionary:
	var entry: Dictionary = _fight_logs[k]
	return entry.battle.duplicate(true) if entry.side == "home" else _flip_battle(entry.battle)


func _flip_battle(b: Dictionary) -> Dictionary:
	var top: int = Logic.field_size - 1
	var flipped: Dictionary = b.duplicate(true)
	for list_name in ["actors", "final"]:
		for a in flipped[list_name]:
			a.side = "away" if a.side == "home" else "home"
			a.tile = top - int(a.tile)
	for e in flipped.events:
		match e.type:
			"move":
				e["from"] = top - int(e["from"])
				e["to"] = top - int(e["to"])
			"wait":
				e["tile"] = top - int(e["tile"])
			"end":
				e["winner"] = _other_side(e.winner)
	flipped.winner = _other_side(b.winner)
	flipped.homeAlive = b.awayAlive
	flipped.awayAlive = b.homeAlive
	return flipped


static func _other_side(side):
	if side == null:
		return null
	return "away" if side == "home" else "home"


func _battle_message(k: int, elapsed_ms: int) -> Dictionary:
	var b: Dictionary = _oriented(k)
	var foe: int = _fight_logs[k].foe
	var opponent = Logic.NEUTRAL if foe < 0 else _opponent_view(foe, k)
	return {"round": state.round, "opponent": opponent,
		"log": {"actors": b.actors, "events": b.events, "winner": b.winner, "ticks": b.ticks}, "elapsedMs": elapsed_ms}


func _opponent_view(foe: int, k: int) -> Dictionary:
	var p: Dictionary = state.players[foe]
	return {"id": _map(foe, k), "name": p.name, "hp": p.hp, "color": p.color}


## Rezultatul rundei pentru fiecare om care a luptat, calculat după decontare.
func _build_results() -> void:
	_results = {}
	var last: Dictionary = state.history.back()
	for k in members.size():
		if not _fight_logs.has(k):
			continue
		var holder: Dictionary = _holder(k)
		var lost := 0
		var dealt := 0
		for f in last.fights:
			if f.home == k:
				lost = f.homeDamage
				dealt = f.awayDamage
			elif f.away == k and not f.ghost:
				lost = f.awayDamage
				dealt = f.homeDamage
		var entry: Dictionary = _fight_logs[k]
		var winner = entry.battle.winner if entry.side == "home" else _other_side(entry.battle.winner)
		_results[k] = {
			"round": state.round, "income": Logic.round_income(holder, int(state.round), winner == "home") if _alive(k) else {},
			"hpLost": lost, "hpDealt": dealt, "winner": winner,
			"placement": state.standings[k].place if state.standings.has(k) else null,
		}


func _result_message(k: int) -> Dictionary:
	var r: Dictionary = _results[k]
	var out := {"round": r.round, "income": r.income, "hpLost": r.hpLost, "standings": _standings_list(k)}
	var choice = _holder(k).get("choice")
	if choice != null:
		out["choice"] = choice.duplicate(true)
	return out


func _result_state(k: int) -> Dictionary:
	var r: Dictionary = _results[k]
	return {"winner": r.winner, "homeDamage": r.hpLost, "awayDamage": r.hpDealt, "placement": r.placement, "income": r.income, "item": null}


func _final_message(k: int) -> Dictionary:
	var rounds: Array = []
	for h in state.history:
		var hp: Array = h.hp.duplicate()
		var swapped_hp: Array = []
		for id in hp.size():
			swapped_hp.append(hp[_map(id, k)])
		rounds.append({
			"round": h.round, "label": h.label, "neutral": h.neutral, "hp": swapped_hp,
			"eliminated": h.eliminated.map(func(id): return _map(int(id), k)),
			"fights": h.fights.map(func(f): return {"home": _map(int(f.home), k), "away": _map(int(f.away), k) if f.away >= 0 else -1,
				"ghost": f.ghost, "winner": f.winner, "homeDamage": f.homeDamage, "awayDamage": f.awayDamage}),
		})
	return {"standings": _standings_list(k), "seed": seed_value, "log": rounds}


# ───────────────────────── ajutoare ─────────────────────────

func _holder(k: int) -> Dictionary:
	return state if k == 0 else state.seats[k]


func _is_seat(seat: int) -> bool:
	return seat >= 0 and seat < members.size()


func _round() -> int:
	return int(state.round) if not state.is_empty() else 0


func _alive(k: int) -> bool:
	return not state.is_empty() and state.players[k].hp > 0


func alive_seat(k: int) -> bool:
	return _alive(k)


func _fail(message: String) -> Dictionary:
	return {"ok": false, "message": message}


func _new_token() -> String:
	if token_source.is_valid():
		return String(token_source.call())
	return _crypto.generate_random_bytes(16).hex_encode()


func _log(now: int, kind: String, fields := {}) -> void:
	var entry := {"t": now, "k": kind}
	entry.merge(fields)
	log.append(entry)


## Amprenta stării complete (JSON cu chei sortate): două camere au aceeași stare dacă amprentele sunt egale.
func state_digest() -> String:
	return JSON.stringify(state, "", true).sha256_text()


## Intrările jurnalului care schimbă starea jocului: cu ele, `replay` refă aceeași partidă.
func journal() -> Array:
	return log.filter(func(e): return ["start", "intent", "end_planning", "end_combat", "ready_fight", "disconnect", "reconnect", "leave", "round_end", "auto_reward", "market_step", "pact_step"].has(e.k))


## Rejucarea din O4: o cameră nouă, fără rețea și fără ceas real, hrănită cu jurnalul (`journal()`, eventual trecut
## prin JSON) la momentele din jurnal. Intențiile, ieșirile din cameră și pornirile anticipate se aplică; expirările
## (`end_planning` cu motivul „timeout”, `end_combat`, `round_end`) se obțin dând ceasului exact momentul din jurnal.
## Pornirile anticipate `early` și restul tranzițiilor rezultă singure din apelurile de mai sus.
static func replay(entries: Array, options := {}) -> RefCounted:
	var room: RefCounted = (load("res://scripts/net/room.gd") as GDScript).new("REJOC", _ints(options))
	var counter := [0]
	room.token_source = func():
		counter[0] += 1
		return "rejoc-%d" % counter[0]
	for e in entries:
		var t := int(e.t)
		match e.k:
			"start":
				for i in e.nicks.size():
					room.join(String(e.nicks[i]), t, int(e.get("avatars", [])[i]) if i < e.get("avatars", []).size() else 0)
				room.start(0, int(e.seed), t)
			"intent":
				room.intent(int(e.seat), int(e.seq), e.type, _ints(e.args), t)
			"ready_fight":
				room.ready_fight(int(e.seat), t)
			"disconnect":
				room.disconnect_member(int(e.seat), t)
			"reconnect":
				room.reconnect(int(e.seat), t)
			"leave":
				room.leave(int(e.seat), t)
			"end_planning":
				if e.reason == "timeout":
					room.tick(t)
			"pact_step":
				if e.reason == "timeout":
					room.tick(t)
			"end_combat", "round_end", "market_step":
				room.tick(t)
		room.on_replayed()
	return room


## Întregii serializați ca 5.0 de JSON redevin întregi (argumentele intențiilor, opțiunile camerei).
static func _ints(value):
	match typeof(value):
		TYPE_FLOAT:
			return int(value) if value == floorf(value) and absf(value) < 9.0e15 else value
		TYPE_ARRAY:
			return value.map(func(v): return _ints(v))
		TYPE_DICTIONARY:
			var out := {}
			for k in value:
				out[k] = _ints(value[k])
			return out
	return value


## La rejucare ieșirile nu interesează decât `battle` și `final`; restul se aruncă, ca memoria să nu crească.
func on_replayed() -> void:
	for m in outbox:
		if m.type == "battle" or m.type == "final":
			captured.append({"to": m.to, "type": m.type, "data": m.data})
	outbox = []
