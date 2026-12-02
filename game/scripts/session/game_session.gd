extends RefCounted
## Interfața dintre redare (main.gd) și reguli (pasul F1). Orice acțiune de joc trece prin `intent()`;
## interfața citește starea doar prin `state_for()`. LocalSession o implementează peste game_logic.gd,
## iar o sesiune online (pasul O3) va trimite aceleași intenții unui server autoritar.
##
## Ceasul fazei stă în sesiune: local îl armează interfața cu durata din setări, online îl va dicta serverul.

signal state_changed(type: String, result: Dictionary)
signal battle_log(round_no: int, battle: Dictionary)
signal phase_timer(phase: String, seconds_left: int)
## O3: schimbări pe care le dictează serverul, nu o intenție a interfeței: `snapshot`, `battle`, `round`, `ack`.
## Sesiunea locală nu le emite niciodată.
signal pushed(kind: String, data: Dictionary)
## T3: Târgul s-a schimbat (deschidere, alegere, fereastră nouă, închidere). Doar sesiunea locală îl emite.
signal market_changed()
## T4: Pactele s-au schimbat (deschidere, alegere, reroll, închidere). Doar sesiunea locală îl emite.
signal pact_changed()
## A4: răspunsul la `request_watch(seat)`: lupta locului `seat` din runda curentă, cu el pe partea „away”. `data`:
## `battle` (null dacă lupta nu se poate vedea), `foe` (locul adversarului, -1 la runda neutră), `elapsed_ms` și
## `remaining_ms` (online, ceasul fazei de pe server; local -1). Cosmetic: nu schimbă starea.
signal watch_log(seat: int, data: Dictionary)

## Intențiile cunoscute și argumentele lor. Aceeași listă devine protocolul online în pasul O1.
const INTENTS := {
	"buy": ["slot"],                 # cumpără oferta din magazin
	"buy_xp": [],                    # cumpără XP
	"reroll": [],                    # oferte noi
	"toggle_lock": [],               # blochează sau deblochează magazinul
	"move": ["id", "zone", "slot"],  # mută o unitate pe tablă sau în bancă
	"equip": ["id", "index"],        # echipează obiectul `index` din inventar
	"sell": ["id"],                  # vinde o unitate
	"begin_battle": [],              # pornește lupta; opțional `away`, o echipă fixă pentru scenarii
	"finish_battle": [],             # redarea s-a încheiat: decontează runda
	"choose_reward": ["index"],      # alege obiectul din recompensa neutră
	"collect_orb": ["index"],        # A6 (v1): culege globul `index` din prada rundei cu monștri, după luptă
	"advance": [],                   # trece la runda următoare
	"market_pick": ["index"],        # Târgul (v1): alege unitatea `index` de pe masă, în fereastra ta
	"pact_pick": ["index"],           # Pactele (v1): alege pactul `index` din oferta ta
	"pact_reroll": [],               # Pactele (v1): schimbă oferta; cu `rerollMode: "each"` (T7) cere `index`, opțiunea de schimbat
	"auto_plan": ["style"],          # --autoplay: jucătorul e condus de codul de decizie al unui stil
	"new_game": ["seed"],            # partidă nouă cu altă sămânță
}

var deadline := 0.0      # ms (Time.get_ticks_msec): când expiră faza curentă; 0 = fără limită
var _last_seconds := -2


func seat_id() -> int:
	return 0


## O sesiune online pornește singură lupta și runda următoare (le dictează serverul); cea locală le pornește interfața.
func is_online() -> bool:
	return false


func state_for(_seat: int) -> Dictionary:
	return {}


## Doar pentru scenarii și teste locale: înlocuiește starea. O sesiune online o ignoră.
func load_state(_state: Dictionary) -> void:
	pass


func intent(type: String, _args := {}) -> Dictionary:
	return {"ok": false, "message": "Acțiune necunoscută: %s." % type}


## A4: cere lupta locului `seat` din runda curentă (vizita în luptă); răspunsul vine prin `watch_log`.
func request_watch(_seat: int) -> void:
	pass


## Pornește ceasul fazei pentru `seconds` (0 = fără limită).
func arm(seconds: float, now: float) -> void:
	deadline = now + seconds * 1000.0 if seconds > 0.0 else 0.0
	_last_seconds = -2


func seconds_left(now: float) -> int:
	return maxi(0, ceili((deadline - now) / 1000.0)) if deadline > 0.0 else -1


## Verifică ceasul: emite `phase_timer` când se schimbă secunda și întoarce true o singură dată, la expirare.
func poll(now: float) -> bool:
	if deadline <= 0.0:
		return false
	if now >= deadline:
		deadline = 0.0
		phase_timer.emit(String(state_for(seat_id()).get("phase", "")), 0)
		return true
	var left := seconds_left(now)
	if left != _last_seconds:
		_last_seconds = left
		phase_timer.emit(String(state_for(seat_id()).get("phase", "")), left)
	return false


## Verifică argumentele obligatorii ale unei intenții. Întoarce "" dacă sunt complete.
static func missing_args(type: String, args: Dictionary) -> String:
	if not INTENTS.has(type):
		return "Acțiune necunoscută: %s." % type
	for key in INTENTS[type]:
		if not args.has(key):
			return "Lipsește argumentul %s pentru %s." % [key, type]
	return ""
