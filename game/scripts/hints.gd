extends RefCounted
## Pasul L6: indiciile primei partide și glosarul din ajutor. Un indiciu apare o singură dată, la momentul din joc la
## care se referă, lângă zona din hartă (docs/UI-LIZIBILITATE.md §1); starea „văzut” stă în settings.cfg (`[hints]`).
## Textele sunt în română (cheile traducerii), iar `main.gd` le afișează cu `tr()`.

const Logic := preload("res://scripts/game_logic.gd")

## În ordinea priorității. `at` = unde stă panoul („top” sub notificări, „bottom” când HUD-ul e ascuns), `ring` = zona
## încadrată (numele câmpului din main.gd; gol = fără ramă), `arrow` = direcția spre ea.
const DEFS := [
	{"id": "market", "at": "bottom", "ring": "", "arrow": "◆", "title": "Târgul",
		"text": "Târgul: toți aleg pe rând, în ordinea PV-ului (cel mai mic întâi), câte o unitate de pe cerc. Clic pe o unitate în fereastra ta o ia; vine cu o componentă."},
	{"id": "pact", "at": "bottom", "ring": "", "arrow": "◆", "title": "Pactul",
		"text": "Pactul: alegi unul din 3, iar bonusul ține toată partida. Tastele 1–3 aleg; sub fiecare card, „Schimbă pactul” îl înlocuiește o singură dată."},
	{"id": "live_buy", "at": "top", "ring": "card_row", "arrow": "▼", "title": "Cumpărarea în luptă",
		"text": "Magazinul rămâne deschis și în luptă: ce cumperi ajunge în bancă, iar tabla se schimbă abia în pregătire."},
	{"id": "buy", "at": "top", "ring": "card_row", "arrow": "▼", "title": "Cumpărare",
		"text": "Clic pe un card din magazin îl cumpără; unitatea ajunge în bancă. Clic dreapta pe card: detalii. Costul e culoarea ramei și cifra din bijuterie."},
	{"id": "place", "at": "top", "ring": "board_label", "arrow": "▼", "title": "Plasare",
		"text": "Trage unitatea din bancă pe tablă. Câte unități ții pe tablă arată „Tablă n/m” și crește cu nivelul."},
	{"id": "synergy", "at": "top", "ring": "synergy_root", "arrow": "◀", "title": "Sinergii",
		"text": "Unitățile cu același element sau rol dau bonusuri la praguri. Punctele sunt pragurile; cel auriu e treapta activă. Clic pe un rând: detalii."},
	{"id": "items", "at": "top", "ring": "inventory_panel", "arrow": "◀", "title": "Obiecte și rețete",
		"text": "Trage un obiect pe o unitate ca să-l echipezi. Două componente se combină într-un obiect complet; R arată rețetele, cu ce ai deja evidențiat."},
	{"id": "interest", "at": "top", "ring": "interest_coins", "arrow": "▼", "title": "Dobândă",
		"text": "Aurul ținut aduce dobândă: +1 ● la fiecare 10 ● păstrate până la runda următoare, cel mult 5. Monedele de lângă aur arată câte ai."},
	{"id": "streak", "at": "top", "ring": "streak_row", "arrow": "▼", "title": "Serie",
		"text": "Victoriile la rând (sau înfrângerile la rând) aduc aur în plus în runda următoare. Simbolul de lângă aur arată seria și bonusul."},
]

## Glosarul din ajutor: termen și explicație, în ordinea din plan.
const GLOSSARY := [
	["Sinergie", "Bonus al echipei când ții pe tablă mai multe unități cu același element sau rol. Se vede în stânga, ca icon cu număr."],
	["Prag", "Numărul de unități la care o sinergie urcă o treaptă. Punctele din panou sunt pragurile; cel auriu e treapta activă."],
	["Rețetă", "Două componente se combină într-un obiect complet. R deschide lista rețetelor, cu componentele pe care le ai evidențiate."],
	["Târg", "Rundă de alegere comună, la începutul etapelor 3–6: pe rând, în ordinea PV-ului, fiecare ia o unitate cu o componentă."],
	["Globuri de pradă", "După o rundă cu monștri, globurile cad unde au murit monștrii: lutul dă aur, roua o componentă, chihlimbarul o unitate sau aur. Clic dreapta pe glob sau treci prin el ca să-l culegi; restul se culeg la Continuă."],
	["Pact", "La 2-1, 3-2 și 4-2 alegi un pact din 3. Bonusul ține toată partida; fiecare pact se poate schimba o singură dată."],
	["Serie", "Victorii sau înfrângeri la rând. De la 2 în sus aduc aur în plus în runda următoare."],
	["Dobândă", "+1 ● la fiecare 10 ● păstrate până la runda următoare, cel mult 5. Monedele de lângă aur arată câte ai."],
	["Cost și culoare", "Costul (1–5 ●) e prețul unității. Culoarea ramei îl arată: gri 1, verde 2, albastru 3, mov 4, galben 5; cifra e și în bijuterie."],
]


## Starea „văzut”: cheile din `[hints]` care sunt adevărate.
static func load_seen(cf: ConfigFile) -> Dictionary:
	var seen := {}
	if cf.has_section("hints"):
		for id in cf.get_section_keys("hints"):
			if id != "enabled" and bool(cf.get_value("hints", id, false)):
				seen[id] = true
	return seen


static func def_of(id: String) -> Dictionary:
	for d in DEFS:
		if d.id == id:
			return d
	return {}


## Primul indiciu nevăzut a cărui condiție e adevărată acum, sau "". `g` e `main.gd`.
static func due(g: Node, seen: Dictionary) -> String:
	if g.state.is_empty():
		return ""
	for d in DEFS:
		if not seen.has(d.id) and holds(g, d.id):
			return d.id
	return ""


static func holds(g: Node, id: String) -> bool:
	var s: Dictionary = g.state
	match id:
		"market":
			return g.market_view.active and s.phase == "market"
		"pact":
			return g.pact_view.active
		"live_buy":
			return g._live_combat()
		"buy":
			return g._editing_board() and Logic.owned(s).is_empty() and s.gold > 0 and g.shop_panel.is_visible_in_tree()
		"place":
			return g._editing_board() and g.free_slot_warning() > 0
		"synergy":
			return g._editing_board() and Logic.deployed(s).size() >= 2 and g.synergy_panel.rows.size() > 0 and g.synergy_panel.root.is_visible_in_tree()
		"items":
			return g._editing_board() and s.bag.size() > 0 and g.inventory_panel.is_visible_in_tree()
		"interest":
			return g._editing_board() and int(s.gold) >= int(Logic.rules.interestStep) and g.interest_coins.is_visible_in_tree()
		"streak":
			return g._editing_board() and g.streak_row.visible
	return false
