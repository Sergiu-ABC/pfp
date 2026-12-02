extends RefCounted
## Motor de joc fără interfață. Setul clasic pornește de la datele oracolului dist/arena/game.js.
## Obiectele „ok/message” au aceleași mesaje ca în JS, ca să poată fi comparate.

const M32 := 0xFFFFFFFF

static var _ready_data := false
static var rules: Dictionary
static var economy: Dictionary
static var species: Dictionary
static var types: Dictionary
static var strengths: Dictionary
static var traits: Dictionary
static var abilities: Dictionary
static var items: Dictionary
static var components: Dictionary = {}   # componentele profilului v1 (în clasic: gol)
static var recipe_table: Dictionary = {}   # „a+b” (ambele ordini) -> cheia obiectului complet
static var market_cfg: Dictionary = {}   # Târgul (pasul T3): costuri pe etapă, ferestre; în clasic: gol
static var pact_cfg: Dictionary = {}     # Pactele (pasul T4): lista, rundele ofertei, preferințele boților; în clasic: gol
static var monsters: Dictionary = {}     # monștrii rundelor PvE (pasul A5, `monsters.json`), doar în profilul v1; în clasic: gol
static var monster_cfg: Dictionary = {}  # tot fișierul `monsters.json`: echipele pe rundă și prada rundei
static var monsters_path := "res://data/monsters.json"
static var side_size := 0
static var field_size := 0
static var lines: Array = []
static var item_keys: Array = []
static var form_names: Dictionary = {}   # cheia formei → numele afișat (rules.json, species.<familie>.names)
static var coordinates: Array = []
static var neighbors: Array = []
static var dist_table := PackedInt32Array()   # distanța între oricare două hexagoane, precalculată (pasul 11)


## JSON.parse_string întoarce toate numerele ca float; readucem întregii la int.
static func normalize(value):
	match typeof(value):
		TYPE_FLOAT:
			if value == floor(value) and absf(value) < 1e15:
				return int(value)
			return value
		TYPE_ARRAY:
			var out: Array = []
			for v in value:
				out.append(normalize(v))
			return out
		TYPE_DICTIONARY:
			var out := {}
			for k in value:
				out[k] = normalize(value[k])
			return out
	return value


## Calea profilului v1 (probele de balans pot indica o variantă; jocul folosește fișierul din date).
static var v1_path := "res://data/v1_set.json"


## Îmbină `extra` peste `base`, recursiv pe dicționare (cheia `v1` din economy.json, pasul T6).
static func _merge_deep(base: Dictionary, extra: Dictionary) -> void:
	for key in extra:
		if base.get(key) is Dictionary and extra[key] is Dictionary:
			_merge_deep(base[key], extra[key])
		else:
			base[key] = extra[key]


## `economy.json` (scris de mână, doar pentru Godot) conține regulile stocului și `overrides`: valori care
## înlocuiesc cheile din `rules.json` (generat din oracol), ca balansul să se schimbe fără a atinge oracolul.
## Comparația cu etaloanele JS încarcă datele fără `overrides` (use_overrides = false).
## Setul extins se activează explicit la prima încărcare din sesiune; profilul v1 (`v1_set.json`, pasul T1) se
## încarcă peste el (`use_v1` implică setul extins).
static func load_data(path := "res://data/rules.json", economy_path := "res://data/economy.json", use_overrides := true, use_expanded := false, use_v1 := false) -> void:
	if _ready_data:
		return
	var data: Dictionary = normalize(JSON.parse_string(FileAccess.get_file_as_string(path)))
	economy = normalize(JSON.parse_string(FileAccess.get_file_as_string(economy_path)))
	if use_v1 and economy.get("v1") is Dictionary:
		_merge_deep(economy, economy.v1)   # pasul T6: valorile de balans doar pentru profilul v1; clasicul le ignoră
	rules = data.rules
	if use_overrides:
		for key in economy.get("overrides", {}):
			rules[key] = economy.overrides[key]
	species = data.species
	types = data.types
	strengths = data.strengths
	traits = data.traits
	abilities = data.abilities
	items = data.items
	var classic_item_keys: Array = items.keys()
	components = {}
	recipe_table = {}
	market_cfg = {}
	pact_cfg = {}
	monsters = {}
	monster_cfg = {}
	if use_expanded or use_v1:
		var expanded: Dictionary = normalize(JSON.parse_string(FileAccess.get_file_as_string("res://data/expanded_set.json")))
		rules.shopOdds = expanded.shopOdds
		rules.poolSize.merge(expanded.poolSize)
		species.merge(expanded.species)
		strengths.merge(expanded.strengths)
		abilities.merge(expanded.abilities)
	v1_active = use_v1
	if use_v1:
		var v1: Dictionary = normalize(JSON.parse_string(FileAccess.get_file_as_string(v1_path)))
		for key in v1.traits:
			traits[key] = v1.traits[key]   # rolurile primesc trepte, elementele devin sinergii noi
		components = v1.components   # pasul T2: componente, obiecte noi și rețete
		market_cfg = v1.get("market", {})   # pasul T3: Târgul
		pact_cfg = v1.get("pacts", {})      # pasul T4: Pactele
		items.merge(v1.items)
		for key in v1.get("species", {}):
			if species.has(key):
				_merge_deep(species[key], v1.species[key])   # pasul T6: ajustări de balans ale familiilor, doar în profilul v1
			else:
				species[key] = v1.species[key]   # pasul T8: familii noi, doar în profilul v1
		abilities.merge(v1.get("abilities", {}))   # pasul T8: abilități noi doar în date (`adapost`)
		if economy.get("v1") is Dictionary and economy.v1.get("rules") is Dictionary:
			_merge_deep(rules, economy.v1.rules)   # pasul T6: reguli de balans doar pentru v1 (peste setul extins)
		if v1.get("calendar") is Dictionary:
			rules.calendar = rules.calendar.duplicate(true)
			_merge_deep(rules.calendar, v1.calendar)   # pasul A5: etapa 1 cu monștri, apoi etapele de 6
		var mon_text := FileAccess.get_file_as_string(monsters_path)
		if not mon_text.is_empty():
			var mon: Dictionary = normalize(JSON.parse_string(mon_text))
			monsters = mon.get("monsters", {})
			monster_cfg = mon
			abilities.merge(mon.get("abilities", {}))   # abilitățile proprii ale monștrilor (Pas de Uriaș)
		for recipe in v1.recipes:
			recipe_table[recipe.a + "+" + recipe.b] = recipe.item
			recipe_table[recipe.b + "+" + recipe.a] = recipe.item
	side_size = rules.columns * rules.sideRows
	field_size = side_size * 2
	lines = species.keys()
	form_names = {}
	for line in species:
		for i in species[line].forms.size():
			form_names[species[line].forms[i]] = species[line].names[i]
	for key in monsters:
		form_names[key] = monsters[key].name   # A5: forma unui monstru e chiar cheia lui (un singur rang)
	item_keys = classic_item_keys   # generatorul rivalilor și recompensele clasice folosesc doar cele 5 obiecte de bază
	coordinates = []
	for tile in field_size:
		var row: int = tile / rules.columns
		var col: int = tile % rules.columns
		coordinates.append({"col": col, "row": row, "q": col - row / 2})
	dist_table = PackedInt32Array()
	dist_table.resize(field_size * field_size)
	for a in field_size:
		for b in field_size:
			dist_table[a * field_size + b] = _hex_distance(a, b)
	neighbors = []
	for a in field_size:
		var list: Array = []
		for b in field_size:
			if distance(a, b) == 1:
				list.append(b)
		neighbors.append(list)
	_ready_data = true


## Profilul v1 e încărcat? (fără el, `traits` are un singur prag per rol și toate calculele rămân cele clasice)
static var v1_active := false


## Reîncarcă datele (teste care schimbă profilul; jocul încarcă o singură dată).
static func reload_data(use_expanded := false, use_v1 := false) -> void:
	_ready_data = false
	load_data("res://data/rules.json", "res://data/economy.json", true, use_expanded, use_v1)


## Math.round din JS: rotunjire la +infinit pe jumătăți (diferă de round() la valori negative).
static func jsround(x: float) -> int:
	var f := floorf(x)
	return int(f) + (1 if x - f >= 0.5 else 0)


static func distance(a: int, b: int) -> int:
	return dist_table[a * field_size + b]


static func _hex_distance(a: int, b: int) -> int:
	var dq: int = coordinates[a].q - coordinates[b].q
	var dr: int = coordinates[a].row - coordinates[b].row
	return maxi(maxi(absi(dq), absi(dr)), absi(dq + dr))


static func home_tile(slot: int) -> int:
	return side_size + slot


static func away_tile(slot: int) -> int:
	return side_size - 1 - slot


## Numele afișat al unei forme (cu diacritice), din date.
static func form_name(form: String) -> String:
	return form_names[form]


## Cheia formei (modelul) unei linii la rangul dat; un monstru (A5) are o singură formă, cu cheia lui.
static func form_key(line: String, rank: int) -> String:
	return line if monsters.has(line) else String(species[line].forms[rank])


## Costul liniei (culoarea ramei); monștrii nu se cumpără: 0.
static func line_cost(line: String) -> int:
	return 0 if monsters.has(line) else int(species[line].cost)


static func is_monster(line: String) -> bool:
	return monsters.has(line)


static func make_unit(state: Dictionary, line: String) -> Dictionary:
	var id: String = state.get("idPrefix", "") + str(state.nextId)
	state.nextId += 1
	var unit := {"id": id, "line": line, "rank": 0, "item": null}
	if v1_active:
		unit["items"] = []   # profilul v1 (T2): cel mult MAX_ITEMS obiecte; `item` rămâne null
	return unit


## Plafonul de obiecte pe unitate în profilul v1; clasic: unul (`item`).
const MAX_ITEMS := 3


## Obiectele unei unități (chei): în v1 lista `items`, în clasic cel mult cel din `item`.
static func unit_items(unit: Dictionary) -> Array:
	if unit.has("items"):
		return unit.items
	return [] if unit.get("item") == null else [unit.item]


## Definiția unui obiect sau a unei componente (aceleași câmpuri: label, glyph, color, description).
static func item_def(key: String) -> Dictionary:
	return components[key] if components.has(key) else items[key]


static func is_component(key: String) -> bool:
	return components.has(key)


## Efectele unui obiect ca listă de `{kind, …}`: obiectele clasice au un singur `effect`, cele v1 o listă `effects`.
static func item_effects_of(key: String) -> Array:
	var def := item_def(key)
	return def.effects if def.has("effects") else [def.effect]


## Obiectul complet din combinarea a două componente ("" dacă una nu e componentă).
static func recipe_for(a: String, b: String) -> String:
	return recipe_table.get(a + "+" + b, "")


## Ce se întâmplă dacă `key` ajunge pe `unit` (v1), fără să schimbe nimic: o componentă care întâlnește o componentă
## singură pe unitate se combină cu ea (pe locul ei, deci și la plafon); altfel intră în listă dacă mai e loc.
## Întoarce {ok, items (lista rezultată), combined (obiectul nou sau ""), from (componenta consumată)}.
static func equip_preview(unit: Dictionary, key: String) -> Dictionary:
	var held: Array = unit_items(unit).duplicate()
	if is_component(key):
		for i in held.size():
			if is_component(held[i]):
				var made := recipe_for(held[i], key)
				if made != "":
					var from: String = held[i]
					held[i] = made
					return {"ok": true, "items": held, "combined": made, "from": from}
	if held.size() >= MAX_ITEMS:
		return {"ok": false, "items": held, "combined": "", "from": ""}
	held.append(key)
	return {"ok": true, "items": held, "combined": "", "from": ""}


## Cele 2 componente de start ale unui loc din profilul v1, trase cu generatorul locului.
static func start_components(holder: Dictionary) -> Array:
	var keys: Array = components.keys()
	var out: Array = []
	for _i in 2:
		out.append(keys[int(next_random(holder) * keys.size())])
	return out


static func describe(unit: Dictionary) -> Dictionary:
	if monsters.has(unit.line):
		return monster_stats(unit.line, int(unit.get("stage", 2)))
	var spec: Dictionary = species[unit.line]
	var stats: Dictionary = spec.duplicate(true)
	for stat in rules.evolution:
		stats[stat] = jsround(float(spec[stat]) * pow(float(rules.evolution[stat]), float(unit.rank)))
	var key: String = spec.forms[unit.rank]
	stats["key"] = key
	stats["name"] = form_names[key]
	stats["types"] = spec.formTypes[str(unit.rank)] if spec.has("formTypes") and spec.formTypes.has(str(unit.rank)) else spec.types
	stats["move"] = spec.moves[unit.rank]
	return stats


static func contest_round(round_no: int) -> Dictionary:
	var cal: Dictionary = rules.calendar
	if not cal.has("stages"):
		var stage: int = cal.firstStage + (round_no - 1) / cal.roundsPerStage
		var step: int = 1 + (round_no - 1) % cal.roundsPerStage
		return {"stage": stage, "step": step, "label": str(stage) + "-" + str(step)}
	# Pasul A5 (profilul v1): etape de lungimi diferite, `stages` (ultima lungime se repetă).
	var stage: int = cal.firstStage
	var step := round_no
	var i := 0
	while step > stage_length(stage) and i < MAX_ROUNDS:
		step -= stage_length(stage)
		stage += 1
		i += 1
	return {"stage": stage, "step": step, "label": str(stage) + "-" + str(step)}


## Câte runde are etapa `stage`: `calendar.stages` (v1, A5; ultima lungime se repetă) sau `roundsPerStage` (clasic).
static func stage_length(stage: int) -> int:
	var cal: Dictionary = rules.calendar
	if not cal.has("stages"):
		return int(cal.roundsPerStage)
	var lengths: Array = cal.stages
	return int(lengths[clampi(stage - int(cal.firstStage), 0, lengths.size() - 1)])


## Numărul primei runde din etapa `stage` (runda 1 = prima rundă a primei etape).
static func stage_start(stage: int) -> int:
	var out := 1
	for s in range(int(rules.calendar.firstStage), stage):
		out += stage_length(s)
	return out


## Nivelul la începutul partidei: `calendar.levels` pentru prima rundă (v1: nivelul 1 la 1-1), altfel `startingLevel`.
static func start_level() -> int:
	return int(rules.calendar.get("levels", {}).get(contest_round(1).label, rules.startingLevel))


## Etapele fără venit de rundă și fără XP pasiv (v1, A5: etapa 1). Nivelul crește după `calendar.levels`.
static func quiet_round(round_no: int) -> bool:
	return rules.calendar.get("noIncomeStages", []).has(contest_round(round_no).stage)


## Venitul unei runde: `income` sau zero într-o etapă fără venit (v1, etapa 1).
static func round_income(holder: Dictionary, round_no: int, won: bool, lost := false) -> Dictionary:
	if quiet_round(round_no):
		return {"base": 0, "interest": 0, "streak": 0, "win": 0, "total": 0}
	return income(holder, won, lost)


## Trecerea la runda `next_round`: nivelul fixat de calendar (v1: 2 la 1-2, 3 la 2-1), dacă e mai mare decât cel atins.
static func calendar_level(holder: Dictionary, next_round: int) -> void:
	var want = rules.calendar.get("levels", {}).get(contest_round(next_round).label)
	if want != null and int(holder.level) < int(want):
		holder.level = int(want)
		holder.xp = 0


## Plafonul pregătirii rundei, în secunde: `calendar.planningSeconds` pe etapă (v1, A5: 20 s în etapa 1); -1 fără plafon.
static func planning_cap(round_no: int) -> int:
	var cap = rules.calendar.get("planningSeconds", {}).get(str(contest_round(round_no).stage))
	return -1 if cap == null else int(cap)


static func next_random(state: Dictionary) -> float:
	state.rng = (state.rng + 0x6D2B79F5) & M32
	var t: int = state.rng
	t = ((t ^ (t >> 15)) * (t | 1)) & M32
	t = (t ^ ((t + (((t ^ (t >> 7)) * (t | 61)) & M32)) & M32)) & M32
	return float((t ^ (t >> 14)) & M32) / 4294967296.0


static func create(seed_value: int = 1) -> Dictionary:
	load_data()
	var state := {
		"seed": seed_value & M32, "rng": seed_value & M32, "nextId": 1, "round": 1, "phase": "planning",
		"level": start_level(), "xp": 0, "gold": start_gold(), "streak": 0,
		"board": [], "bench": [],
		"bag": rules.start.bag.duplicate(),
		"shop": rules.start.shop.duplicate() if fixed_start_shop() else [],
		"locked": false, "opponent": null, "battle": null, "result": null,
		"players": [], "pool": {}, "seats": {}, "standings": {}, "history": [], "choice": null,
	}
	state.board.resize(side_size)
	state.board.fill(null)
	state.bench.resize(rules.benchSize)
	state.bench.fill(null)
	if v1_active:
		state.bag = start_components(state) if rules.calendar.get("startComponents", true) else []
	state.players.append({"id": 0, "name": rules.player.name, "hp": rules.player.hp, "color": rules.player.color})
	for i in rules.rivals.size():
		var rival: Dictionary = rules.rivals[i]
		state.players.append({"id": i + 1, "name": rival.name, "hp": rules.rivalHp, "color": rival.color})
	_start_units(state)
	if real_bots():
		for player in state.players:
			if player.id != 0:
				state.seats[player.id] = make_seat(state, player.id)
	recount_stock(state)
	if not fixed_start_shop():
		state.shop = generate_shop(state)   # jucătorul trage primul, apoi boții (ordinea ID), ca la avansare
	for id in state.seats:
		state.seats[id].shop = generate_shop(state.seats[id])
	state.opponent = round_opponent(state)
	return state


## Aurul de start: `calendar.startGold` (v1, A5: 2, fiindcă etapa 1 nu are venit de rundă), altfel `initialGold`.
static func start_gold() -> int:
	return int(rules.calendar.get("startGold", rules.initialGold))


## Unitățile de start din `rules.start` (tabla și banca). În v1 (A5, `calendar.startUnits: false`) partida pornește
## cu masa goală: prima unitate vine de la Târgul de deschidere.
static func _start_units(holder: Dictionary) -> void:
	if not rules.calendar.get("startUnits", true):
		return
	for entry in rules.start.board:
		holder.board[entry.slot] = make_unit(holder, entry.line)
	for entry in rules.start.bench:
		holder.bench[entry.slot] = make_unit(holder, entry.line)


## Magazinul de start al jucătorului: fix (cel al etalonului, din `rules.start.shop`) sau tras din stoc cu
## generatorul partidei, ca la boți (`match.startShop` = "drawn" în economy.json, pasul 11). Comparația cu
## oracolul (fără boți reali) folosește mereu magazinul fix.
static func fixed_start_shop() -> bool:
	return not real_bots() or economy.get("match", {}).get("startShop", "fixed") != "drawn"


static func deployed(state: Dictionary) -> Array:
	var out: Array = []
	for slot in state.board.size():
		if state.board[slot] != null:
			out.append({"unit": state.board[slot], "slot": slot})
	return out


static func owned(state: Dictionary) -> Array:
	var out: Array = []
	for zone in ["board", "bench"]:
		for slot in state[zone].size():
			if state[zone][slot] != null:
				out.append({"unit": state[zone][slot], "slot": slot, "zone": zone})
	return out


static func get_unit(state: Dictionary, id: String):
	for entry in owned(state):
		if entry.unit.id == id:
			return entry
	return null


## Câte linii distincte (nu copii) are fiecare sinergie. Rolul unei linii e cel din date; în profilul v1, elementele
## (`kind: "element"`) se numără după tipurile formei celei mai evoluate deținute din linie.
static func trait_counts(units: Array, bonus := {}) -> Dictionary:
	var totals := {}
	for key in traits:
		totals[key] = int(bonus.get(key, 0))   # pasul T4: „Inimă de Element” adaugă 1 la numărarea unui element
	var best := {}   # linie -> rangul cel mai mare
	var order: Array = []
	for unit in units:
		if monsters.has(unit.line):
			continue   # A5: monștrii nu dau sinergii
		if not best.has(unit.line):
			order.append(unit.line)
			best[unit.line] = unit.rank
		else:
			best[unit.line] = maxi(best[unit.line], unit.rank)
	for line in order:
		totals[species[line].role] += 1
		if v1_active:
			for t in describe({"line": line, "rank": best[line]}).types:
				if totals.has(t):
					totals[t] += 1
	return totals


## Treptele unei sinergii (profilul v1); lista e goală în profilul clasic.
static func trait_tiers(key: String) -> Array:
	return traits[key].get("tiers", [])


## Treapta activă (cea mai mare atinsă) pentru `count` linii, sau {} dacă niciuna.
static func active_tier(key: String, count: int) -> Dictionary:
	var out := {}
	for tier in trait_tiers(key):
		if count >= int(tier.count):
			out = tier
	return out


## Liniile care dau o sinergie, în ordinea din date: rolul liniei sau unul din tipurile ei de rang 0.
static func trait_lines(key: String) -> Array:
	var out: Array = []
	for line in species:
		if species[line].role == key or (traits[key].get("kind", "role") == "element" and species[line].types.has(key)):
			out.append(line)
	return out


## Efectele treptelor active care se aplică unei unități (rolul ei și tipurile formei), în ordinea: rol, tipuri.
static func unit_effects(stats: Dictionary, counts: Dictionary) -> Array:
	var out: Array = []
	var keys: Array = [stats.role]
	keys.append_array(stats.types)
	for key in keys:
		if traits.has(key) and counts.get(key, 0) > 0:
			out.append_array(active_tier(key, counts[key]).get("effects", []))
	return out


static func evolution_matches(state: Dictionary, candidate: Dictionary) -> Array:
	var out: Array = []
	for entry in owned(state):
		var unit: Dictionary = entry.unit
		if unit.id != candidate.id and unit.line == candidate.line and unit.rank == candidate.rank:
			out.append(entry)
	return out


static func will_evolve(state: Dictionary, line: String) -> bool:
	return evolution_matches(state, {"id": "", "line": line, "rank": 0}).size() >= rules.copiesToEvolve - 1


# ───────────────────────── Magazinul în luptă (pasul T9, profilul v1) ─────────────────────────

## Profilul v1 lasă magazinul deschis și în luptă (`liveShop` din economy.json → v1.rules). Clasicul: doar în pregătire.
static func live_shop() -> bool:
	return v1_active and bool(rules.get("liveShop", false))


## Locul e în luptă: faza „combat” (local) sau `battleLock`, pus de camera online cât se redă lupta (state.phase e
## atunci deja „result”, iar locurile oamenilor au mereu faza „planning”).
static func in_battle(holder: Dictionary) -> bool:
	return holder.get("phase") == "combat" or bool(holder.get("battleLock", false))


## Magazinul (cumpărare, reroll, XP, lacăt) e deschis: în pregătire sau, cu `live_shop`, în luptă.
static func shop_open(holder: Dictionary) -> bool:
	if in_battle(holder):
		return live_shop()
	return holder.phase == "planning"


## Copiile cu care se poate combina acum `unit`: în luptă doar cele din bancă (tabla nu se schimbă până la final).
static func _evolve_matches(state: Dictionary, unit: Dictionary, bench_only: bool) -> Array:
	var out := evolution_matches(state, unit)
	if bench_only:
		out = out.filter(func(e): return e.zone == "bench")
	return out


## Evoluțiile amânate (T9): o unitate cumpărată în luptă care ar folosi o copie de pe tablă așteaptă sfârșitul luptei.
## Combină acum, în ordinea băncii, orice grup complet (ancora rămâne pe tablă, ca la cumpărare). Întoarce numele
## unităților evoluate. Fără cumpărături în luptă nu există grupuri complete, deci nu schimbă nimic.
static func evolve_pending(state: Dictionary) -> Array:
	var out: Array = []
	var changed := true
	while changed:
		changed = false
		for slot in state.bench.size():
			var unit = state.bench[slot]
			if unit == null or unit.rank >= species[unit.line].forms.size() - 1:
				continue
			if evolution_matches(state, unit).size() >= rules.copiesToEvolve - 1:
				var anchor := _evolve_from(state, {"unit": unit, "zone": "bench", "slot": slot}, false)
				out.append(describe(anchor.unit).name)
				changed = true
				break
	return out


## Camera online (T9): eliminările din decontare (`holdRelease`) întorc unitățile în stoc abia la sfârșitul redării,
## după cumpărăturile din luptă, ca în LocalSession, unde decontarea vine după ele.
static func release_held(state: Dictionary) -> void:
	for id in state.get("heldRelease", []):
		eliminate(state, int(id))
	state.erase("heldRelease")


## Camera online (T9), la sfârșitul redării: scoate `battleLock`, face evoluțiile amânate și recalculează venitul
## locului 0 pe aurul de acum, ca în LocalSession, unde `finish_battle` vine după cumpărăturile din luptă.
static func end_live_battle(state: Dictionary, holder: Dictionary) -> Array:
	holder.erase("battleLock")
	var out := evolve_pending(holder)
	if is_same(holder, state) and state.get("result") is Dictionary and state.get("battle") is Dictionary:
		var winner = state.battle.winner
		state.result.income = round_income(state, int(state.round), winner == "home", winner == "away")
		if not out.is_empty():
			state.result["evolved"] = out
	return out


## Pentru previzualizare: candidatul nou avansează folosind doar copii existente din același rang.
static func offer_evolution(state: Dictionary, line: String) -> Dictionary:
	var candidate := {"id": "", "line": line, "rank": 0}
	var matching := evolution_matches(state, candidate).size()
	var base_owned := matching
	while candidate.rank < species[line].forms.size() - 1 and matching + 1 >= rules.copiesToEvolve:
		candidate.rank += 1
		matching = evolution_matches(state, candidate).size()
	return {"owned": base_owned, "rank": candidate.rank}


static func result(ok: bool, message: String) -> Dictionary:
	return {"ok": ok, "message": message}


static func buy(state: Dictionary, slot: int) -> Dictionary:
	if not shop_open(state):
		return result(false, "Magazinul este deschis în pregătire.")
	var line = state.shop[slot] if slot >= 0 and slot < state.shop.size() else null
	if line == null:
		return result(false, "Alege o ofertă din magazin.")
	if state.gold < species[line].cost:
		return result(false, "Aur insuficient.")
	var bench_slot: int = state.bench.find(null)
	var fighting := in_battle(state)
	# T9: în luptă, cu banca plină, cumpărarea trece doar dacă a treia copie se combină imediat, numai cu unități din bancă
	var fits: bool = _evolve_matches(state, {"id": "", "line": line, "rank": 0}, true).size() >= rules.copiesToEvolve - 1 if fighting else will_evolve(state, line)
	if bench_slot < 0 and not fits:
		return result(false, "Banca este plină.")

	state.gold -= species[line].cost
	state.shop[slot] = null
	var r := _insert_unit(state, line, bench_slot)
	if r.get("pending", false):
		return result(true, String(r.name) + " a intrat în bancă. Evoluează după luptă.")
	return r


## Pune o unitate nouă (rang 0) în bancă, la `bench_slot`, și o evoluează cât se poate (aceeași logică pentru
## magazin și pentru Târg). Cu `bench_slot` −1, unitatea trebuie să poată evolua (`will_evolve`).
static func _insert_unit(state: Dictionary, line: String, bench_slot: int) -> Dictionary:
	var candidate := _evolve_from(state, {"unit": make_unit(state, line), "zone": null, "slot": null}, in_battle(state))
	if candidate.zone == null:
		state.bench[bench_slot] = candidate.unit
	var name_text: String = describe(candidate.unit).name
	var r := result(true, "A evoluat în " + name_text + "." if candidate.unit.rank > 0 else name_text + " a intrat în bancă.")
	if in_battle(state) and candidate.unit.rank < species[line].forms.size() - 1 \
			and evolution_matches(state, candidate.unit).size() >= rules.copiesToEvolve - 1:
		r["pending"] = true   # T9: grupul ar folosi o copie de pe tablă; `evolve_pending` îl combină după luptă
		r["name"] = name_text
	return r


## Avansează `candidate` ({unit, zone, slot}; zone null pentru o unitate încă nepusă) cât timp are copii de același
## rang: ancora e copia de pe tablă, altfel prima copie așezată; celelalte dispar, cu obiectele trecute pe ancoră.
## Întoarce ancora finală. Cu `bench_only` (cumpărare în luptă, T9) se combină doar copii din bancă.
static func _evolve_from(state: Dictionary, candidate: Dictionary, bench_only: bool) -> Dictionary:
	var line: String = candidate.unit.line
	while candidate.unit.rank < species[line].forms.size() - 1:
		var matches := _evolve_matches(state, candidate.unit, bench_only).slice(0, rules.copiesToEvolve - 1)
		if matches.size() < rules.copiesToEvolve - 1:
			break
		var group: Array = [candidate]
		group.append_array(matches)
		var anchor = null
		for entry in group:
			if entry.zone == "board":
				anchor = entry
				break
		if anchor == null:
			for entry in group:
				if entry.zone != null:
					anchor = entry
					break
		for entry in group:
			if entry.unit.id == anchor.unit.id:
				continue
			if v1_active:
				for key in unit_items(entry.unit):   # obiectele copiilor trec pe ancoră până la plafon, restul în inventar
					if anchor.unit.items.size() < MAX_ITEMS:
						anchor.unit.items.append(key)
					else:
						state.bag.append(key)
			elif entry.unit.item != null:
				if anchor.unit.item != null:
					state.bag.append(entry.unit.item)
				else:
					anchor.unit.item = entry.unit.item
			if entry.zone != null:
				state[entry.zone][entry.slot] = null
		anchor.unit.rank += 1
		candidate = anchor
	return candidate


static func weighted(options: Array, state: Dictionary):
	var total := 0
	for option in options:
		total += option.weight
	if not total:
		return null
	var pick: float = next_random(state) * total
	for option in options:
		pick -= option.weight
		if pick < 0:
			return option.value
	return options[options.size() - 1].value


## Trage ofertele din stocul comun: fiecare ofertă rezervă o copie (`state.pool`). Ofertele vechi trebuie
## întoarse înainte (`release_offers`); `refill_shop` face ambele.
static func generate_shop(state: Dictionary) -> Array:
	var pool: Dictionary = state.pool
	var out: Array = []
	for _i in rules.shopSize:
		var open: Array = []
		for line in lines:
			if pool[line] > 0:
				open.append(line)
		var odds: Array = []
		var weights: Array = rules.shopOdds[str(state.level)]
		for index in weights.size():
			var has_cost := false
			for line in open:
				if species[line].cost == index + 1:
					has_cost = true
					break
			odds.append({"value": index + 1, "weight": weights[index] if has_cost else 0})
		var tier = weighted(odds, state)
		if tier == null:
			out.append(null)
			continue
		var choices: Array = []
		for line in open:
			if species[line].cost == tier:
				choices.append({"value": line, "weight": pool[line]})
		var line_pick = weighted(choices, state)
		pool[line_pick] -= 1
		out.append(line_pick)
	return out


static func refill_shop(state: Dictionary) -> void:
	release_offers(state)
	state.shop = generate_shop(state)


# ───────────────────────── Stoc comun (reguli noi din pasul 04, documentate în DESIGN.md) ─────────────────────────

## Câte copii de bază reprezintă o unitate: copiesToEvolve ^ rang.
static func copies(unit: Dictionary) -> int:
	return int(pow(rules.copiesToEvolve, unit.rank))


static func line_total(line: String) -> int:
	return rules.poolSize[str(species[line].cost)]


## Întoarce în stoc ofertele nefolosite și golește magazinul.
static func release_offers(state: Dictionary) -> void:
	for i in state.shop.size():
		if state.shop[i] != null:
			state.pool[state.shop[i]] += 1
			state.shop[i] = null


static func release_unit(state: Dictionary, unit: Dictionary) -> void:
	state.pool[unit.line] += copies(unit)


## Eliminarea unui participant întoarce în stoc tot ce ținea: tabla, banca și ofertele (jucătorul sau locul botului).
static func eliminate(state: Dictionary, id: int) -> void:
	var holder: Dictionary = state if id == 0 else state.seats.get(id, {})
	if holder.is_empty():
		return
	for entry in owned(holder):
		release_unit(state, entry.unit)
		holder[entry.zone][entry.slot] = null
	release_offers(holder)
	drop_loot(holder)   # A6: unitățile din globurile necules


## Recalculează stocul din ce există (jucător, oferte, boți): pornirea unei partide și unelte de test.
static func recount_stock(state: Dictionary) -> void:
	var report := stock_report(state)
	state.pool = {}
	for line in lines:
		var r: Dictionary = report[line]
		state.pool[line] = r.total - r.owned - r.offers - r.bots
	for id in state.get("seats", {}):
		state.seats[id].pool = state.pool   # același dicționar: stocul e comun


## Pe familie: stoc, copii deținute de jucător, oferte afișate (magazin și masa Târgului), copii ale boților (unități + oferte) și totalul fix.
static func stock_report(state: Dictionary) -> Dictionary:
	var out := {}
	for line in lines:
		out[line] = {"total": line_total(line), "stock": state.pool.get(line, 0), "owned": 0, "offers": 0, "bots": 0}
	for entry in owned(state):
		out[entry.unit.line].owned += copies(entry.unit)
	for line in state.shop:
		if line != null:
			out[line].offers += 1
	for orb in _loot_units(state):   # A6: unitățile rezervate în globurile de chihlimbar
		out[orb].offers += 1
	if state.get("market") != null:   # Târgul (T3): unitățile de pe masă, încă nealese, sunt rezervate din stoc
		for offer in state.market.offers:
			if int(offer.by) < 0:
				out[offer.line].offers += 1
	for id in state.get("seats", {}):
		var seat: Dictionary = state.seats[id]
		for entry in owned(seat):
			out[entry.unit.line].bots += copies(entry.unit)
		for line in seat.shop:
			if line != null:
				out[line].bots += 1
		for line in _loot_units(seat):
			out[line].bots += 1
	return out


static func _loot_units(holder: Dictionary) -> Array:
	var out: Array = []
	for i in loot_left(holder):
		if holder.loot[i].kind == "unit":
			out.append(holder.loot[i].line)
	return out


## Invariant: pentru fiecare familie, stoc + deținute + oferte + boți = total, iar stocul nu e negativ.
static func stock_balanced(state: Dictionary) -> bool:
	var report := stock_report(state)
	for line in report:
		var r: Dictionary = report[line]
		if r.stock < 0 or r.stock + r.owned + r.offers + r.bots != r.total:
			return false
	return true


static func reroll(state: Dictionary) -> Dictionary:
	if not shop_open(state):
		return result(false, "Așteaptă faza de pregătire.")
	var free: bool = bool(state.get("freeReroll", false))   # pasul T4: „Ochi Ager”, primul reroll al rundei
	if not free and state.gold < rules.rerollCost:
		return result(false, "Ai nevoie de " + str(rules.rerollCost) + " aur pentru reroll.")
	if free:
		state.freeReroll = false
	else:
		state.gold -= rules.rerollCost
	refill_shop(state)
	state.locked = false
	return result(true, "Magazin reîmprospătat.")


static func toggle_lock(state: Dictionary) -> Dictionary:
	if not shop_open(state):
		return result(false, "Așteaptă faza de pregătire.")
	state.locked = not state.locked
	return result(true, "Ofertele sunt păstrate pentru runda următoare." if state.locked else "Magazin deblocat.")


static func grant_xp(state: Dictionary, amount: int) -> void:
	if state.level == rules.maximumLevel:
		return
	state.xp += amount
	# În JS, levelXp[9] e undefined, iar `xp >= undefined` e fals: nu există prag peste ultimul nivel.
	while rules.levelXp.has(str(state.level)) and state.xp >= rules.levelXp[str(state.level)]:
		state.xp -= rules.levelXp[str(state.level)]
		state.level += 1
	if state.level == rules.maximumLevel:
		state.xp = 0


## Cumpărăturile de XP se fac în pachete întregi. Plafonul tablei este egal cu nivelul.
static func next_level_purchase(state: Dictionary) -> Dictionary:
	var level: int = state.level
	if level >= rules.maximumLevel:
		return {}
	var xp_needed: int = rules.levelXp[str(level)] - state.xp
	var purchases := ceili(xp_needed / float(rules.xpPurchase + pact_sum(state, "xpBonus")))
	return {"level": level + 1, "gold": purchases * rules.xpCost, "purchases": purchases}


static func buy_xp(state: Dictionary) -> Dictionary:
	if not shop_open(state):
		return result(false, "Așteaptă faza de pregătire.")
	if state.level == rules.maximumLevel:
		return result(false, "Ai atins nivelul maxim.")
	if state.gold < rules.xpCost:
		return result(false, "Ai nevoie de " + str(rules.xpCost) + " aur pentru XP.")
	var previous: int = state.level
	state.gold -= rules.xpCost
	var bought: int = rules.xpPurchase + pact_sum(state, "xpBonus")   # pasul T4: „Scară de Lemn”
	grant_xp(state, bought)
	return result(true, "Nivel " + str(state.level) + ". Poți adăuga o unitate." if state.level > previous else "+" + str(bought) + " XP.")


static func move(state: Dictionary, id: String, zone: String, slot: int) -> Dictionary:
	var fighting := in_battle(state) and live_shop()   # T9: în luptă, doar mutări în interiorul băncii
	if state.phase != "planning" and not fighting:
		return result(false, "Pozițiile se schimbă în pregătire.")
	if zone != "board" and zone != "bench":
		return result(false, "Poziție nevalidă.")
	if slot < 0 or slot >= state[zone].size():
		return result(false, "Poziție nevalidă.")
	var origin = get_unit(state, id)
	if origin == null:
		return result(false, "Unitatea nu mai este aici.")
	if fighting and (zone != "bench" or origin.zone != "bench"):
		return result(false, "Tabla nu se schimbă în timpul luptei.")
	var target = state[zone][slot]
	if zone == "board" and origin.zone == "bench" and target == null and deployed(state).size() >= state.level:
		return result(false, "Tabla e plină. Cumpără XP pentru a urca în nivel.")
	state[origin.zone][origin.slot] = target
	state[zone][slot] = origin.unit
	return result(true, "")


static func sell_value(unit: Dictionary) -> int:
	var cost: int = species[unit.line].cost
	var penalty: int = unit.rank * rules.sell.rankPenalty if cost >= rules.sell.penaltyFromCost else 0
	return cost * int(pow(rules.copiesToEvolve, unit.rank)) - penalty


static func sell(state: Dictionary, id: String) -> Dictionary:
	var fighting := in_battle(state) and live_shop()   # T9: în luptă se vând doar unitățile din bancă
	if state.phase != "planning" and not fighting:
		return result(false, "Poți vinde în pregătire.")
	var entry = get_unit(state, id)
	if entry == null:
		return result(false, "Selectează o unitate.")
	if fighting and entry.zone != "bench":
		return result(false, "Unitățile de pe tablă se vând după luptă.")
	var unit: Dictionary = entry.unit
	state[entry.zone][entry.slot] = null
	release_unit(state, unit)
	state.bag.append_array(unit_items(unit))   # obiectele se întorc în inventar așa cum sunt
	var price := sell_value(unit)
	state.gold += price
	return result(true, describe(unit).name + " vândut pentru " + str(price) + " aur.")


static func equip(state: Dictionary, id: String, index: int) -> Dictionary:
	var fighting := in_battle(state) and live_shop()   # T9: în luptă se echipează doar unitățile din bancă
	if state.phase != "planning" and not fighting:
		return result(false, "Poți echipa obiecte în pregătire.")
	var entry = get_unit(state, id)
	var item = state.bag[index] if index >= 0 and index < state.bag.size() else null
	if entry == null or item == null:
		return result(false, "Selectează un obiect și o creatură.")
	if fighting and entry.zone != "bench":
		return result(false, "Unitățile de pe tablă se echipează după luptă.")
	if v1_active:
		var preview := equip_preview(entry.unit, item)
		if not preview.ok:
			return result(false, "Unitatea are deja 3 obiecte.")
		state.bag.remove_at(index)
		entry.unit.items = preview.items
		if preview.combined != "":
			return result(true, item_def(preview.from).label + " și " + item_def(item).label + " s-au combinat în " + items[preview.combined].label + " pe " + describe(entry.unit).name + ".")
		return result(true, item_def(item).label + " echipat pe " + describe(entry.unit).name + ".")
	state.bag.remove_at(index)
	if entry.unit.item != null:
		state.bag.append(entry.unit.item)
	entry.unit.item = item
	return result(true, items[item].label + " echipat pe " + describe(entry.unit).name + ".")


static func type_multiplier(attack_type: String, defense_types: Array) -> float:
	var factor := 1.0
	for t in defense_types:
		factor *= float(strengths[attack_type][t]) if strengths.has(attack_type) and strengths[attack_type].has(t) else 1.0
	return factor


## Explicația unui duel de tipuri, din ACELAȘI tabel `strengths` pe care îl folosește simularea (`strike`).
## Interfața (inspector, cifrele de luptă) nu are alt tabel: ce scrie aici este ce se aplică în daune.
static func matchup(attack_type: String, defense_types: Array) -> Dictionary:
	var mult := type_multiplier(attack_type, defense_types)
	var verdict := "neutru"
	if mult == 0.0:
		verdict = "imun"
	elif mult > 1.0:
		verdict = "super eficient"
	elif mult < 1.0:
		verdict = "puțin eficient"
	var parts: Array = []
	for t in defense_types:
		parts.append({"type": t, "factor": type_multiplier(attack_type, [t])})
	return {"attack": attack_type, "defense": defense_types.duplicate(), "multiplier": mult, "verdict": verdict, "parts": parts}


static func format_multiplier(m: float) -> String:
	var text := String.num(m, 2)
	if text.ends_with(".0"):
		text = text.trim_suffix(".0")
	return "×" + text.replace(".", ",")


## „Apă → Foc ×1,3 (super eficient)”; la două tipuri apărătoare: „Sol → Foc/Zbor ×0 (imun)” cu factorii pe tip.
static func matchup_text(attack_type: String, defense_types: Array) -> String:
	var m := matchup(attack_type, defense_types)
	var names: Array = []
	for t in defense_types:
		names.append(types[t].label)
	var text: String = "%s → %s %s (%s)" % [types[attack_type].label, "/".join(names), format_multiplier(m.multiplier), m.verdict]
	if defense_types.size() > 1:
		var factors: Array = []
		for p in m.parts:
			factors.append(format_multiplier(p.factor))
		text += " = " + " · ".join(factors)
	return text


## Ce tipuri lovește un tip ofensiv mai tare / mai slab / deloc, în ordinea din date.
static func offense_profile(attack_type: String) -> Dictionary:
	var out := {"strong": [], "weak": [], "immune": []}
	for t in types:
		var m := type_multiplier(attack_type, [t])
		if m == 0.0:
			out.immune.append(t)
		elif m > 1.0:
			out.strong.append(t)
		elif m < 1.0:
			out.weak.append(t)
	return out


## Ce tipuri ofensive sunt peste/sub 1 contra unui apărător (cu două tipuri, produsul).
static func defense_profile(defense_types: Array) -> Dictionary:
	var out := {"weak_to": [], "resists": [], "immune_to": []}
	for t in types:
		var m := type_multiplier(t, defense_types)
		if m == 0.0:
			out.immune_to.append(t)
		elif m > 1.0:
			out.weak_to.append(t)
		elif m < 1.0:
			out.resists.append(t)
	return out


static func make_actors(team: Array, side: String) -> Array:
	var units: Array = []
	for entry in team:
		units.append(entry.unit)
	var pacts: Array = team[0].get("pacts", []) if not team.is_empty() else []   # pasul T4: pactele deținătorului, puse de `with_pacts`
	var counts := trait_counts(units, pact_trait_bonus(pacts))
	var out: Array = []
	for entry in team:
		var unit: Dictionary = entry.unit
		var stats := describe(unit)
		var trait_def: Dictionary = traits[stats.role]
		var start_shield := 0.0
		var start_mana := 0
		var regen = null
		if v1_active:
			# Profilul v1: doar treapta cea mai mare atinsă a fiecărei sinergii a unității (rol, apoi tipuri).
			for fx in unit_effects(stats, counts):
				match fx.kind:
					"stat":
						stats[fx.stat] = jsround(float(stats[fx.stat]) * float(fx.factor))
					"regen":
						regen = {"every": int(fx.every), "portion": float(fx.portion)}
					"shieldStart":
						start_shield += float(fx.portion)
					"manaStart":
						start_mana += int(fx.amount)
		elif counts[stats.role] >= 2:
			stats[trait_def.stat] = jsround(float(stats[trait_def.stat]) * float(trait_def.factor))
		var fx_list: Array = []   # efectele de luptă ale obiectelor (copii proprii: `used` se ține pe actor)
		if v1_active:
			# Obiectele v1: multiplicatorii `stats` se compun și se aplică după sinergii, o rotunjire pe stat.
			var item_mult := {}
			for key in unit_items(unit):
				for fx in item_effects_of(key):
					match fx.kind:
						"stats":
							for stat in fx.mult:
								item_mult[stat] = float(item_mult.get(stat, 1.0)) * float(fx.mult[stat])
						"shieldStart":
							start_shield += float(fx.portion)
						"manaStart":
							start_mana += int(fx.amount)
						_:
							var copy: Dictionary = fx.duplicate()
							copy["item"] = key
							fx_list.append(copy)
			for pact in pacts:   # pactele de luptă (T4) se compun cu obiectele: o singură rotunjire pe statistică
				var pdef: Dictionary = pact_cfg.list[pact.id]
				if pdef.kind == "stats" and (not pdef.has("role") or pdef.role == stats.role):
					for stat in pdef.mult:
						item_mult[stat] = float(item_mult.get(stat, 1.0)) * float(pdef.mult[stat])
			for stat in item_mult:
				stats[stat] = jsround(float(stats[stat]) * float(item_mult[stat]))
		elif unit.item != null:
			fx_list.append(items[unit.item].effect.duplicate())
		if stats.has("passive"):
			fx_list.append(stats.passive.duplicate())   # A5: pasivul unui monstru (Ghimpi: `thorns`), ca un efect de obiect
		var carried: Array = unit_items(unit)
		var actor := {
			"id": unit.id, "line": unit.line, "rank": unit.rank, "item": carried[0] if v1_active and not carried.is_empty() else unit.item,
			"fx": fx_list, "items": carried.duplicate(),
			"stats": stats, "side": side, "tile": home_tile(entry.slot) if side == "home" else away_tile(entry.slot),
			"hp": stats.hp, "maxHp": stats.hp, "mana": 0, "shield": 0, "ready": 1, "itemUsed": false,
		}
		if v1_active:
			actor.shield = jsround(stats.hp * start_shield)
			actor.mana = mini(rules.mana.max, start_mana)
			if regen != null:
				actor["regen"] = regen
		out.append(actor)
	return out


## Primul pas spre cel mai apropiat hexagon liber aflat în raza țintei (BFS, vecinii în ordinea din `neighbors`).
## Tablouri împachetate în loc de dicționare (pasul 11): aceeași ordine de vizitare, deci același rezultat.
static func path_step(actor: Dictionary, target: Dictionary, occupied: Dictionary):
	var reach: int = actor.stats.reach
	var goal: int = target.tile
	var visited := PackedByteArray()
	visited.resize(field_size)
	visited[actor.tile] = 1
	var queue := PackedInt32Array([actor.tile])
	var firsts := PackedInt32Array([-1])
	var index := 0
	while index < queue.size():
		var here: int = queue[index]
		var first_here: int = firsts[index]
		index += 1
		for tile in neighbors[here]:
			if visited[tile] or occupied.has(tile):
				continue
			var first: int = first_here if first_here >= 0 else tile
			if dist_table[tile * field_size + goal] <= reach:
				return first
			visited[tile] = 1
			queue.append(tile)
			firsts.append(first)
	return null


static func emit(log, type: String, fields: Dictionary) -> void:
	if log != null:
		var event := {"t": log.t, "type": type}
		event.merge(fields)
		log.events.append(event)


static func heal(actor: Dictionary, points: int, log, cause: String) -> void:
	if actor.hp <= 0:
		return
	var gained: int = mini(actor.maxHp, actor.hp + points) - actor.hp
	actor.hp += gained
	if gained > 0:
		emit(log, "heal", {"id": actor.id, "amount": gained, "cause": cause})


static func damage(actor: Dictionary, amount: int, log, source: String, affinity: float, splash: bool) -> int:
	var absorbed: int = mini(actor.shield, amount)
	actor.shield -= absorbed
	var lost: int = mini(actor.hp, amount - absorbed)
	actor.hp -= lost
	if amount != 0:
		actor.mana = mini(rules.mana.max, actor.mana + rules.mana.onHit)
	emit(log, "damage", {"id": actor.id, "source": source, "amount": lost, "absorbed": absorbed, "affinity": affinity, "splash": splash, "mana": actor.mana})
	if actor.hp <= 0:
		emit(log, "death", {"id": actor.id, "source": source})
		return lost
	for fx in actor.fx:
		if fx.kind == "healBelow" and not fx.get("used", false) and actor.hp <= actor.maxHp * fx.threshold:
			fx["used"] = true
			actor.itemUsed = true
			emit(log, "item", {"id": actor.id, "item": fx.get("item", actor.item)})
			heal(actor, jsround(actor.maxHp * float(fx.portion)), log, "item")
	return lost


static func strike(actor: Dictionary, target: Dictionary, enemies: Array, tick: int, log, actors: Array = []) -> void:
	var casts: bool = actor.mana >= rules.mana.castAt
	var attack_type: String = actor.stats.types[0]
	var affinity := type_multiplier(attack_type, target.stats.types) if casts else 1.0
	var item_boost := 1.0
	var speed := 1.0
	for fx in actor.fx:
		if casts and fx.kind == "typeBoost" and fx.type == attack_type:
			item_boost *= float(fx.factor)
		elif fx.kind == "cadence":
			speed *= float(fx.factor)
	var power: float = actor.stats.power * item_boost if casts else float(actor.stats.attack)
	var mana: int = 0 if casts else mini(rules.mana.max, actor.mana + rules.mana.onAttack)
	if casts:
		emit(log, "cast", {"id": actor.id, "target": target.id, "move": actor.stats.move, "mana": mana})
	else:
		emit(log, "attack", {"id": actor.id, "target": target.id, "mana": mana})
	var shield_before: int = target.shield
	var amount := damage(target, jsround(power * affinity), log, actor.id, affinity, false)
	actor.ready = tick + maxi(1, jsround(actor.stats.cadence * speed))
	actor.mana = mana
	if not casts:
		_basic_attack_effects(actor, target, amount, shield_before, log)
		return
	var ability: Dictionary = abilities[actor.stats.effect]
	if ability.kind == "shield":
		var added := jsround(actor.maxHp * float(ability.portion))
		actor.shield += added
		emit(log, "shield", {"id": actor.id, "amount": added})
	if ability.kind == "drain":
		heal(actor, jsround(amount * float(ability.portion)), log, "drain")
	if ability.kind == "splash":
		for other in enemies:
			if other.id != target.id and other.hp > 0 and distance(other.tile, target.tile) <= ability.radius:
				var factor := type_multiplier(attack_type, other.stats.types)
				damage(other, jsround(power * float(ability.portion) * factor), log, actor.id, factor, true)
	if ability.kind == "shieldAround":
		for other in actors:
			if other.side == actor.side and other.hp > 0 and distance(other.tile, actor.tile) <= ability.radius:
				var limit := jsround(other.maxHp * float(ability.portion))
				var added := maxi(0, limit - other.shield)
				if added > 0:
					other.shield += added
					emit(log, "shield", {"id": other.id, "amount": added})


## Efectele obiectelor doar la atacurile simple (nu la abilități, zonă sau arsură). `lifesteal` vindecă din daunele
## scăzute efectiv din PV; `thorns` întoarce o parte din daunele primite (scut inclus) și nu apelează `strike`, deci
## două `thorns` nu se declanșează între ele.
static func _basic_attack_effects(actor: Dictionary, target: Dictionary, amount: int, shield_before: int, log) -> void:
	for fx in actor.fx:
		if fx.kind == "lifesteal":
			var healed := jsround(amount * float(fx.portion))
			if healed > 0:
				heal(actor, healed, log, "item")
	if target.hp <= 0 or actor.hp <= 0:
		return
	var taken: int = amount + shield_before - target.shield
	for fx in target.fx:
		if fx.kind == "thorns":
			var back := jsround(taken * float(fx.portion))
			if back > 0 and actor.hp > 0:
				damage(actor, back, log, target.id, 1.0, false)


static func snapshot(actor: Dictionary) -> Dictionary:
	var out := {
		"id": actor.id, "name": actor.stats.name, "line": actor.line, "rank": actor.rank, "item": actor.item,
		"tile": actor.tile, "hp": actor.hp, "maxHp": actor.maxHp, "mana": actor.mana, "shield": actor.shield, "side": actor.side,
	}
	if v1_active:
		out["items"] = actor.items.duplicate()
	return out


static func _alive_count(actors: Array, side: String) -> int:
	var n := 0
	for actor in actors:
		if actor.side == side and actor.hp > 0:
			n += 1
	return n


## Sortare stabilă (JS Array.sort e stabil; sort_custom din Godot nu este) după distanța față de actor.
static func _sort_by_distance(list: Array, tile: int) -> void:
	var keys := PackedInt32Array()
	keys.resize(list.size())
	for i in list.size():
		keys[i] = dist_table[tile * field_size + list[i].tile]
	for i in range(1, list.size()):
		var current = list[i]
		var d: int = keys[i]
		var j := i - 1
		while j >= 0 and keys[j] > d:
			list[j + 1] = list[j]
			keys[j + 1] = keys[j]
			j -= 1
		list[j + 1] = current
		keys[j + 1] = d


## Luptă cu jurnal de evenimente. Fără `frames`: redarea cadrelor aparține interfeței.
static func combat(home: Array, away: Array, capture := true) -> Dictionary:
	var actors: Array = make_actors(home, "home")
	actors.append_array(make_actors(away, "away"))
	var start: Array = []
	for actor in actors:
		start.append(snapshot(actor))
	var log = {"t": 0, "events": []} if capture else null
	var home_alive := home.size()
	var away_alive := away.size()
	var ticks := 0
	var tick := 1
	while tick <= rules.battleTicks and home_alive > 0 and away_alive > 0:
		ticks = tick
		if log != null:
			log.t = tick
		var ordered := actors.duplicate()
		if tick % 2 == 0:
			ordered.reverse()
		for actor in ordered:
			if actor.hp <= 0:
				continue
			for fx in actor.fx:
				if fx.kind == "regen" and tick % int(fx.every) == 0:
					heal(actor, jsround(actor.maxHp * float(fx.portion)), log, "item")
			if actor.has("regen") and tick % int(actor.regen.every) == 0:
				heal(actor, jsround(actor.maxHp * float(actor.regen.portion)), log, "synergy")
			if tick < actor.ready:
				continue
			var enemies: Array = []
			for other in actors:
				if other.hp > 0 and other.side != actor.side:
					enemies.append(other)
			if enemies.is_empty():
				break
			_sort_by_distance(enemies, actor.tile)
			var target: Dictionary = enemies[0]
			if distance(actor.tile, target.tile) <= actor.stats.reach:
				strike(actor, target, enemies, tick, log, actors)
			else:
				var occupied := {}
				for other in actors:
					if other.hp > 0:
						occupied[other.tile] = true
				# Ținta de mers: primul inamic, în ordinea țintelor, până la care există traseu liber.
				var step = null
				for enemy in enemies:
					step = path_step(actor, enemy, occupied)
					if step != null:
						break
				if step != null:
					emit(log, "move", {"id": actor.id, "from": actor.tile, "to": step})
					actor.tile = step
				else:
					emit(log, "wait", {"id": actor.id, "tile": actor.tile, "reason": "blocked"})
				actor.ready = tick + rules.moveTicks
		home_alive = _alive_count(actors, "home")
		away_alive = _alive_count(actors, "away")
		tick += 1
	var winner = null
	if home_alive > 0 and away_alive == 0:
		winner = "home"
	if away_alive > 0 and home_alive == 0:
		winner = "away"
	var reason := "timeout" if home_alive > 0 and away_alive > 0 else "elimination"
	if log != null:
		log.t = ticks
		emit(log, "end", {"winner": winner, "reason": reason})
	var final: Array = []
	for actor in actors:
		final.append(snapshot(actor))
	return {
		"actors": start, "events": log.events if log != null else [], "ticks": ticks, "winner": winner, "reason": reason,
		"homeAlive": home_alive, "awayAlive": away_alive, "final": final,
	}


static func rival_team(player: Dictionary, round_no: int) -> Array:
	var count := mini(rules.maximumLevel, 2 + round_no / 2)
	var max_cost := mini(3, 1 + round_no / 3)
	var available: Array = []
	for line in lines:
		if species[line].cost <= max_cost:
			available.append(line)
	var front := [3, 2, 4, 1, 5, 0, 6]
	var rear := [17, 18, 16, 24, 23, 25, 15, 19, 22]
	var front_index := 0
	var rear_index := 0
	var out: Array = []
	for index in count:
		var line: String = available[(player.id + round_no + index * 5 + index / available.size()) % available.size()]
		var spec: Dictionary = species[line]
		var rank := mini(spec.forms.size() - 1,
			int(round_no >= 4 and (index + player.id) % 3 != 0) + int(round_no >= 12 and index % 3 == 0))
		var item = null
		if round_no >= 3 and index < mini(3, round_no / 4):
			item = item_keys[(player.id + index) % item_keys.size()]
		var slot: int
		if spec.reach <= 1 and front_index < front.size():
			slot = front[front_index]
			front_index += 1
		else:
			slot = rear[rear_index]
			rear_index += 1
		var unit := {"id": "r" + str(player.id) + "-" + str(index), "line": line, "rank": rank, "item": item}
		if v1_active:
			unit["item"] = null
			unit["items"] = [] if item == null else [item]
		out.append({"unit": unit, "slot": slot})
	return out


# ───────────────────────── Partida (pasul 07, reguli în DESIGN.md, „Partida”) ─────────────────────────

const STYLES := ["economie", "reroll", "nivel"]
const NEUTRAL := {"id": -1, "name": "Rundă neutră", "hp": 0, "color": "#a3abb8"}
const MONSTERS := {"id": -1, "name": "Monștri", "hp": 0, "color": "#9cc27a"}   # A5: adversarul rundelor cu monștri (v1)
const FRONT_SLOTS := [3, 2, 4, 1, 5, 0, 6]
const REAR_SLOTS := [17, 18, 16, 24, 23, 25, 15, 19, 22]
const MAX_ROUNDS := 120


## Boți reali (locuri cu aur, magazin, nivel și tablă). Oprit doar de comparația cu oracolul JS,
## unde echipele boților rămân cele generate de `rival_team`.
static func real_bots() -> bool:
	return economy.get("match", {}).get("realBots", true)


## Runda `round_no` e PvE? Clasic: ultima rundă a etapei („rundă neutră”). v1 (A5): rundele din `calendar.pve`
## pe etapă (etapa 1: toate trei; altfel `default`, runda 6), toate cu monștri.
static func is_pve(round_no: int) -> bool:
	var cal: Dictionary = rules.calendar
	var c := contest_round(round_no)
	if not cal.has("pve"):
		return c.step == stage_length(c.stage)
	return cal.pve.get(str(c.stage), cal.pve.get("default", [])).has(c.step)


## Numele vechi, păstrat: runda PvE (clasic: neutră; v1: cu monștri).
static func is_neutral(round_no: int) -> bool:
	return is_pve(round_no)


## Rundele PvE au monștri (v1 cu `monsters.json`), nu echipe din familii, și nu au alegerea 1 din 3.
static func monster_rounds() -> bool:
	return v1_active and not monsters.is_empty()


static func style_of(id: int) -> String:
	return STYLES[(id - 1) % STYLES.size()]


## Locul unui bot: aceleași câmpuri ca starea jucătorului, deci aceleași funcții (buy, reroll, buy_xp, move,
## sell, equip, grant_xp, income) se aplică neschimbate. Stocul (`pool`) e același dicționar cu al partidei;
## generatorul e propriu, derivat din sămânța partidei și ID, deci deciziile depind doar de sămânță și stare.
static func make_seat(state: Dictionary, id: int) -> Dictionary:
	var seat := {
		"id": id, "style": style_of(id), "phase": "planning", "idPrefix": "b%d-" % id, "nextId": 1,
		"rng": (state.seed * 31 + id * 0x9E3779B9) & M32,
		"level": start_level(), "xp": 0, "gold": start_gold(), "streak": 0, "won": false,
		"board": [], "bench": [], "bag": rules.start.bag.duplicate(), "shop": [], "locked": false, "pool": state.pool,
	}
	if v1_active:
		seat.bag = start_components(seat) if rules.calendar.get("startComponents", true) else []
	seat.board.resize(side_size)
	seat.board.fill(null)
	seat.bench.resize(rules.benchSize)
	seat.bench.fill(null)
	seat.shop.resize(rules.shopSize)
	seat.shop.fill(null)
	_start_units(seat)
	return seat


static func alive(state: Dictionary) -> Array:
	var out: Array = []
	for player in state.players:
		if player.hp > 0:
			out.append(player)
	return out


## Împerecheri PvP: jucătorul (dacă e în viață) cu primul bot din rotație, apoi boții doi câte doi.
## Rotația se decalează cu runda. La număr impar, ultimul luptă cu o fantomă: copia echipei primului
## adversar din rotație (`ghost`), fără ca fantoma să piardă PV.
static func matchups(state: Dictionary) -> Array:
	var rivals: Array = []
	for player in state.players:
		if player.id != 0 and player.hp > 0:
			rivals.append(player)
	var player_in: bool = state.players[0].hp > 0
	if rivals.is_empty() or (not player_in and rivals.size() < 2):
		return []
	var offset: int = (state.round - 1) % rivals.size()
	var rotated: Array = rivals.slice(offset)
	rotated.append_array(rivals.slice(0, offset))
	var pairs: Array = []
	var index := 0
	if player_in:
		pairs.append({"home": state.players[0], "away": rotated[0], "ghost": false})
		index = 1
	while index < rotated.size():
		var has_away := index + 1 < rotated.size()
		pairs.append({"home": rotated[index], "away": rotated[index + 1] if has_away else rotated[0], "ghost": not has_away})
		index += 2
	return pairs


static func round_opponent(state: Dictionary):
	if is_neutral(state.round):
		return MONSTERS if monster_rounds() else NEUTRAL
	var pairs := matchups(state)
	return pairs[0].away if not pairs.is_empty() and pairs[0].home.id == 0 else NEUTRAL


## Echipa de pe tablă a unui participant; fără boți reali, echipa generată (doar pentru oracol).
static func team_of(state: Dictionary, player: Dictionary) -> Array:
	if player.id == 0:
		return with_pacts(state, deployed(state))
	if state.seats.has(player.id):
		return with_pacts(state.seats[player.id], deployed(state.seats[player.id]))
	return rival_team(player, state.round)


## Adversarul rundei neutre: forme existente, fără obiecte, cu `etapă + unitsOverStage` unități din generatorul fix,
## fiecare cu `rankBonus` ranguri în plus (până la forma maximă). Valorile sunt în economy.json, cheia `neutral`.
static func neutral_team(round_no: int) -> Array:
	if monster_rounds():
		return monster_team(round_no)
	var cfg: Dictionary = economy.get("neutral", {})
	var size: int = mini(rules.maximumLevel, contest_round(round_no).stage + cfg.get("unitsOverStage", 1))
	var out: Array = []
	for entry in rival_team({"id": 0}, round_no).slice(0, size):
		var unit: Dictionary = entry.unit.duplicate()
		unit.id = "n-" + str(out.size())
		unit.rank = mini(species[unit.line].forms.size() - 1, unit.rank + cfg.get("rankBonus", 0))
		unit.item = null
		if v1_active:
			unit["items"] = []
		out.append({"unit": unit, "slot": entry.slot})
	return out


# ───────────────────────── Monștrii (pasul A5, docs/creaturi/monstri.md) ─────────────────────────
# Doar în profilul v1. Monștrii nu sunt familii: nu intră în `species`, deci nici în stoc, magazin, Târg sau sinergii,
# și nu evoluează. Statisticile sunt pe etapă (`stats`), puterea abilității urmează factorul etapei (`stageFactors`).

## Statisticile unui monstru la etapa `stage` (aceleași câmpuri ca `describe`; după ultima etapă din tabel rămâne ultima).
static func monster_stats(key: String, stage: int) -> Dictionary:
	var m: Dictionary = monsters[key]
	var table: Dictionary = m.stats
	var s := stage
	if not table.has(str(s)):
		var known: Array = table.keys().map(func(k): return int(k))
		known.sort()
		s = known[-1] if s > known[-1] else known[0]
	var factors: Array = monster_cfg.get("stageFactors", [1.0])
	var factor := float(factors[clampi(s - 1, 0, factors.size() - 1)])
	var out := {
		"cost": 0, "monster": true, "types": m.types.duplicate(), "role": m.role, "reach": int(m.reach),
		"cadence": int(m.cadence), "hp": int(table[str(s)][0]), "attack": int(table[str(s)][1]),
		"power": jsround(float(m.power) * factor), "effect": m.effect, "key": key, "name": m.name, "move": m.move,
		"survivors": int(m.get("survivors", 1)),
	}
	if m.has("passive"):
		out["passive"] = m.passive.duplicate()
	return out


## Echipa de monștri a rundei `round_no`: lista fixă din `teams` (după eticheta rundei; după ultima, `teamAfter`), în
## față cei de corp la corp (`FRONT_SLOTS`), în spate cei de la distanță (`REAR_SLOTS`). Fără generator: deterministă.
static func monster_team(round_no: int) -> Array:
	var c := contest_round(round_no)
	var teams: Dictionary = monster_cfg.get("teams", {})
	var keys: Array = teams.get(c.label, teams.get(String(monster_cfg.get("teamAfter", "")), []))
	var out: Array = []
	var front := 0
	var rear := 0
	for key in keys:
		var slot: int
		if int(monsters[key].reach) <= 1 and front < FRONT_SLOTS.size():
			slot = FRONT_SLOTS[front]
			front += 1
		else:
			slot = REAR_SLOTS[rear]
			rear += 1
		out.append({"unit": {"id": "m-" + str(out.size()), "line": key, "rank": 0, "item": null, "items": [], "stage": c.stage, "monster": true}, "slot": slot})
	return out


## Câți monștri au supraviețuit, pentru PV pierdute: fiecare contează `survivors` (Bătrânul Ciupercar: 3).
static func monster_survivors(outcome: Dictionary, side := "away") -> int:
	var n := 0
	for a in outcome.final:
		if a.side == side and int(a.hp) > 0:
			n += int(monsters[a.line].get("survivors", 1)) if monsters.has(a.line) else 1
	return n


## Prada rundei cu monștri (A6, ARENA.md „Prada”): globurile de lut (aur), de rouă (componente) și de chihlimbar
## (o unitate din stocul comun sau aur), trase cu generatorul locului din `loot` (`monsters.json`, după eticheta
## rundei; după ultima, `lootAfter`). Unitatea se rezervă din stoc la tragere (ca ofertele), deci ordinea culesului nu
## schimbă stocul. Fără stoc la costul tras se ia cel mai apropiat cost cu stoc (la egalitate, cel mic); fără niciun
## stoc, globul dă aurul echivalent. Globul: `{orb: clay|dew|amber, kind: gold|component|unit, gold|item|line}`;
## `place_loot` îi adaugă locul de pe tablă (`tile`) și `taken`.
static func pve_loot(holder: Dictionary, round_no: int) -> Array:
	var table: Dictionary = monster_cfg.get("loot", {})
	var row: Dictionary = table.get(contest_round(round_no).label, table.get(String(monster_cfg.get("lootAfter", "")), {}))
	var keys: Array = components.keys()
	var out: Array = []
	for g in row.get("clay", []):
		out.append({"orb": "clay", "kind": "gold", "gold": int(g)})
	var count := int(row.get("components", 0))
	if float(row.get("extraChance", 0.0)) > 0.0 and next_random(holder) < float(row.extraChance):
		count += 1
	for _i in count:
		out.append({"orb": "dew", "kind": "component", "item": keys[int(next_random(holder) * keys.size())]})
	var amber = row.get("amber")
	if amber is Dictionary:
		if next_random(holder) < float(amber.get("unitChance", 1.0)):
			var costs: Array = amber.get("costs", [1])
			var cost := int(costs[int(next_random(holder) * costs.size())])
			var line = _loot_line(holder, cost)
			if line == null:
				out.append({"orb": "amber", "kind": "gold", "gold": cost})
			else:
				holder.pool[line] -= 1
				out.append({"orb": "amber", "kind": "unit", "line": line})
		else:
			out.append({"orb": "amber", "kind": "gold", "gold": int(amber.get("gold", 0))})
	return out


## Familia unui glob de chihlimbar: la costul `cost`, după stoc (ponderat, ca magazinul); altfel cel mai apropiat cost
## cu stoc (la egalitate, cel mic); null dacă stocul e gol.
static func _loot_line(holder: Dictionary, cost: int):
	var by_cost := {}
	for line in lines:
		if int(holder.pool.get(line, 0)) > 0:
			var c := int(species[line].cost)
			if not by_cost.has(c):
				by_cost[c] = []
			by_cost[c].append({"value": line, "weight": int(holder.pool[line])})
	if by_cost.is_empty():
		return null
	var best := -1
	for c in by_cost:
		if best < 0 or absi(c - cost) < absi(best - cost) or (absi(c - cost) == absi(best - cost) and c < best):
			best = c
	return weighted(by_cost[best], holder)


## A6: prada fiecărui loc în viață, trasă la `begin_battle` (după planul boților, înaintea cumpărăturilor din luptă),
## deci la fel local și online. Locurile fără ea (fără `begin_battle`: `simulate_to_end`) o trag la decontare.
static func draw_pve_loot(state: Dictionary) -> void:
	for p in state.players:
		var holder: Dictionary = state if p.id == 0 else state.seats.get(p.id, {})
		if not holder.is_empty() and p.hp > 0:
			holder["loot"] = pve_loot(holder, state.round)


## A6: globurile cad unde au murit monștrii. Globul `i` îl poartă monstrul `i` modulo numărul lor. Globurile de rouă
## cad oricum (pierzi sau câștigi), cele de lut și de chihlimbar doar din monștrii uciși (unitatea revine în stoc).
static func place_loot(holder: Dictionary, outcome: Dictionary) -> void:
	var loot: Array = holder.get("loot", [])
	var spots := loot_spots(loot, outcome)
	var kept: Array = []
	for i in loot.size():
		var orb: Dictionary = loot[i]
		if int(spots[i]) < 0:
			_release_orb(holder, orb)
			continue
		orb["tile"] = int(spots[i])
		orb["taken"] = false
		kept.append(orb)
	holder["loot"] = kept


## Locul fiecărui glob din `loot` după lupta `outcome` (monștrii pe partea `side`): hexagonul unde a murit purtătorul
## sau -1 dacă globul nu cade. Fără efecte; o folosește și vizita în luptă (A6), pentru culesul rivalilor.
static func loot_spots(loot: Array, outcome: Dictionary, side := "away") -> Array:
	var foes: Array = outcome.get("final", []).filter(func(a): return a.side == side)
	var out: Array = []
	for i in loot.size():
		if foes.is_empty():
			out.append(-1)
			continue
		var carrier: Dictionary = foes[i % foes.size()]
		out.append(-1 if int(carrier.hp) > 0 and loot[i].orb != "dew" else int(carrier.tile))
	return out


static func _release_orb(holder: Dictionary, orb: Dictionary) -> void:
	if orb.kind == "unit" and not bool(orb.get("taken", false)):
		holder.pool[orb.line] += 1


## A6: globurile încă necules de pe tablă (indici în `loot`).
static func loot_left(holder: Dictionary) -> Array:
	var out: Array = []
	var loot = holder.get("loot")
	if not loot is Array:
		return out
	for i in loot.size():
		if not bool(loot[i].get("taken", false)):
			out.append(i)
	return out


## A6: culege globul `index` (intenția `collect_orb`). Faza o verifică apelantul (LocalSession: „result”; camera:
## faza ei de rezultat). Aurul intră imediat, dar nu contează la dobânda rundei (`lootGold`, scăzut în `income`).
## Unitatea: în bancă; cu banca plină evoluează dacă poate (`will_evolve`), altfel se vinde la costul ei (ca la Târg).
static func collect_orb(holder: Dictionary, index: int) -> Dictionary:
	var loot = holder.get("loot")
	if not loot is Array or loot.is_empty():
		return result(false, "Nu ai globuri de cules.")
	if index < 0 or index >= loot.size():
		return result(false, "Alege un glob de pe tablă.")
	var orb: Dictionary = loot[index]
	if bool(orb.get("taken", false)):
		return result(false, "Globul a fost deja cules.")
	orb["taken"] = true
	match String(orb.kind):
		"gold":
			_loot_gold(holder, int(orb.gold))
			return result(true, "Ai cules " + str(int(orb.gold)) + " aur.")
		"component":
			holder.bag.append(orb.item)
			return result(true, "Ai cules " + String(item_def(orb.item).label) + ".")
	var line: String = orb.line
	var bench_slot: int = holder.bench.find(null)
	if bench_slot < 0 and not will_evolve(holder, line):
		var price: int = species[line].cost
		_loot_gold(holder, price)
		holder.pool[line] += 1
		orb["sold"] = true
		return result(true, form_name(species[line].forms[0]) + " nu a încăput în bancă și a fost vândut pentru " + str(price) + " aur.")
	return _insert_unit(holder, line, bench_slot)


static func _loot_gold(holder: Dictionary, amount: int) -> void:
	holder.gold += amount
	holder["lootGold"] = int(holder.get("lootGold", 0)) + amount


## Globurile rămase se culeg singure la finalul fazei (`advance` / `advance_bots`), în ordine.
static func grant_loot(holder: Dictionary) -> void:
	for i in loot_left(holder):
		collect_orb(holder, i)
	holder.erase("loot")


## Eliminarea: unitățile rezervate în globurile necules revin în stoc.
static func drop_loot(holder: Dictionary) -> void:
	for orb in holder.get("loot", []):
		_release_orb(holder, orb)
	holder.erase("loot")


## Lupta jucătorului. Fără nicio unitate pe tablă lupta se joacă oricum (pierdere: echipa goală nu are
## supraviețuitori). Boții își fac pregătirea chiar înainte de luptă, după jucător.
static func begin_battle(state: Dictionary, away = null) -> Dictionary:
	if state.phase != "planning":
		return result(false, "Runda este deja în desfășurare.")
	plan_bots(state)
	var foe = away
	if foe == null:
		foe = neutral_team(state.round) if is_neutral(state.round) else team_of(state, state.opponent)
	state.battle = combat(with_pacts(state, deployed(state)), foe)
	if live_shop():
		# T9: tot ce ar depinde de ordinea față de cumpărăturile din luptă se fixează aici, ca local (decontare după
		# redare) și online (decontare înaintea ei) să dea aceeași stare: echipa din istoric și obiectele rundei neutre.
		state["battleTeam"] = _team_entry(state)
		if is_neutral(state.round) and not monster_rounds():
			state["battleChoice"] = reward_options(state)
	if is_neutral(state.round) and monster_rounds():
		draw_pve_loot(state)   # A6: trasă aici, ca `battleChoice` (T9), deci la fel local și online
		place_loot(state, state.battle)
	state.phase = "combat"
	return result(true, "Lupta cu " + state.opponent.name + " a început.")


static func plan_bots(state: Dictionary) -> void:
	var ids: Array = state.seats.keys()
	if not is_connected_human(state, 0) and is_human(state, 0):
		ids.push_front(0)   # online: locul 0 e uman deconectat, deci îl joacă botul „economie”
	for id in turn_order(state, ids):
		if state.players[id].hp <= 0:
			continue
		var holder: Dictionary = state if id == 0 else state.seats[id]
		if not is_human(state, id):
			bot_plan(holder, state.round)
		elif not is_connected_human(state, id):
			var style = holder.get("style")   # stilul „economie”, ca la auto_plan; stilul propriu se restaurează
			holder["style"] = "economie"
			bot_plan(holder, state.round)
			if style == null:
				holder.erase("style")
			else:
				holder["style"] = style


## Online (pasul O2): locul `id` e al unui om (`human`), conectat sau nu (`connected`, implicit adevărat).
static func is_human(state: Dictionary, id: int) -> bool:
	var holder: Dictionary = state if id == 0 else state.seats.get(id, {})
	return bool(holder.get("human", false))


static func is_connected_human(state: Dictionary, id: int) -> bool:
	var holder: Dictionary = state if id == 0 else state.seats.get(id, {})
	return bool(holder.get("human", false)) and bool(holder.get("connected", true))


## Adversarul locului `id` în runda curentă: runda neutră sau perechea din `matchups`. Pentru locul 0 e `state.opponent`.
static func opponent_of(state: Dictionary, id: int):
	if id == 0:
		return state.opponent
	if is_neutral(state.round):
		return MONSTERS if monster_rounds() else NEUTRAL
	for pair in matchups(state):
		if pair.home.id == id:
			return pair.away
		if pair.away.id == id and not pair.ghost:
			return pair.home
	return NEUTRAL


## Ordinea în care participanții trag din stocul comun (magazinul nou, pregătirea boților): ID crescător,
## rotit cu runda (pasul 11). Cu ordinea fixă, ultimul ID trăgea mereu ultimul dintr-un stoc golit și ieșea
## sistematic mai jos în clasament (DESIGN.md, pasul 11).
static func turn_order(state: Dictionary, ids: Array) -> Array:
	if ids.is_empty():
		return ids
	var k: int = (state.round - 1) % ids.size()
	return ids.slice(k) + ids.slice(0, k)


static func apply_round_damage(round_no: int, outcome: Dictionary, home: Dictionary, away: Dictionary, ghost: bool) -> Dictionary:
	var impact: int = rules.roundDamage.base + rules.roundDamage.perStage * contest_round(round_no).stage
	var home_damage: int = 0 if outcome.winner == "home" else impact + rules.roundDamage.perSurvivor * outcome.awayAlive
	var away_damage: int = 0 if outcome.winner == "away" else impact + rules.roundDamage.perSurvivor * outcome.homeAlive
	home.hp = maxi(0, home.hp - home_damage)
	if not ghost:
		away.hp = maxi(0, away.hp - away_damage)
	return {"homeDamage": home_damage, "awayDamage": away_damage}


## Aurul din serie (victorii sau înfrângeri la rând) pentru lungimea `streak`: `streakBonuses` din reguli (pasul T5 îl arată în interfață).
static func streak_gold(streak: int) -> int:
	var length := absi(streak)
	var bonus := 0
	for step in rules.streakBonuses:
		if length >= step.min:
			bonus += step.bonus
	return bonus


static func income(state: Dictionary, won: bool, lost := false) -> Dictionary:
	var interest := mini(rules.maxInterest + pact_sum(state, "interestMax"), (state.gold - int(state.get("lootGold", 0))) / rules.interestStep)   # A6: fără aurul din globuri
	var streak_bonus := streak_gold(state.streak)
	var win: int = rules.winBonus if won else 0
	var out := {"base": rules.baseIncome, "interest": interest, "streak": streak_bonus, "win": win,
		"total": rules.baseIncome + interest + streak_bonus + win}
	if not state.get("pacts", []).is_empty():   # pasul T4: aurul din pacte („Izvor de Aur”, „Ploaie după Secetă”)
		var extra := pact_sum(state, "goldPerRound") + (pact_sum(state, "lossGold") if lost else 0)
		out["pact"] = extra
		out.total += extra
	return out


## Seria: victorie +1 (sau reset la 1), înfrângere −1, remiză 0. Runda neutră nu schimbă seria.
static func update_streak(holder: Dictionary, outcome: String, neutral: bool) -> void:
	if neutral:
		return
	if outcome == "win":
		holder.streak = maxi(0, holder.streak) + 1
	elif outcome == "loss":
		holder.streak = mini(0, holder.streak) - 1
	else:
		holder.streak = 0


## Trei obiecte distincte, trase cu generatorul participantului (jucătorul alege; botul alege după stil).
static func reward_options(holder: Dictionary) -> Array:
	var pool: Array = components.keys() if v1_active else item_keys.duplicate()   # v1: trei componente
	var out: Array = []
	for _i in mini(3, pool.size()):
		var index: int = int(next_random(holder) * pool.size())
		out.append(pool[index])
		pool.remove_at(index)
	return out


static func choose_reward(state: Dictionary, index: int) -> Dictionary:
	if state.get("choice") == null:   # `state` poate fi și locul unui om online (fără cheia `choice` până la o rundă neutră)
		return result(false, "Nu ai de ales niciun obiect.")
	if index < 0 or index >= state.choice.options.size():
		return result(false, "Alege unul dintre cele trei obiecte.")
	state.choice.picked = index
	return result(true, item_def(state.choice.options[index]).label + " ales.")


static func _outcome_for(winner, side: String) -> String:
	if winner == null:
		return "draw"
	return "win" if winner == side else "loss"


## Luptele rundei; lupta jucătorului vine gata jucată (`player_outcome`, null dacă jucătorul e eliminat).
## Întoarce PV pierdute per ID, rezultatul per ID (win/loss/draw) și lista luptelor, pentru istoric.
static func resolve_fights(state: Dictionary, player_outcome) -> Dictionary:
	var taken := {}
	var outcomes := {}
	var left := {}
	var battles := {}   # A6: lupta fiecărui loc la runda cu monștri (locul globurilor)
	var fights: Array = []
	var online: bool = state.get("online", false) or _any_human(state)
	if online:
		state["fightLogs"] = {}   # jurnalele rundei curente, doar pentru luptele cu un om
	if is_neutral(state.round):
		var foe := neutral_team(state.round)
		for player in alive(state):
			var human: bool = online and is_human(state, player.id)
			var outcome: Dictionary = player_outcome if player.id == 0 else combat(team_of(state, player), foe, human)
			var dmg := pve_damage(state.round, outcome, player)
			taken[player.id] = dmg.homeDamage
			outcomes[player.id] = _outcome_for(outcome.winner, "home")
			left[player.id] = outcome.homeAlive
			battles[player.id] = outcome
			if human:
				state.fightLogs[player.id] = {"side": "home", "foe": -1, "battle": outcome}
			fights.append({"home": player.id, "away": -1, "ghost": false, "winner": outcome.winner, "homeDamage": dmg.homeDamage, "awayDamage": 0})
		return {"taken": taken, "outcomes": outcomes, "left": left, "fights": fights, "battles": battles}
	for pair in matchups(state):
		var human: bool = online and (is_human(state, pair.home.id) or (not pair.ghost and is_human(state, pair.away.id)))
		var outcome: Dictionary = player_outcome if pair.home.id == 0 else combat(team_of(state, pair.home), team_of(state, pair.away), human)
		var dmg := apply_round_damage(state.round, outcome, pair.home, pair.away, pair.ghost)
		taken[pair.home.id] = dmg.homeDamage
		outcomes[pair.home.id] = _outcome_for(outcome.winner, "home")
		left[pair.home.id] = outcome.homeAlive
		if human:
			state.fightLogs[pair.home.id] = {"side": "home", "foe": pair.away.id, "battle": outcome}
		if not pair.ghost:
			taken[pair.away.id] = dmg.awayDamage
			outcomes[pair.away.id] = _outcome_for(outcome.winner, "away")
			left[pair.away.id] = outcome.awayAlive
			if human:
				state.fightLogs[pair.away.id] = {"side": "away", "foe": pair.home.id, "battle": outcome}
		fights.append({"home": pair.home.id, "away": pair.away.id, "ghost": pair.ghost, "winner": outcome.winner,
			"homeDamage": dmg.homeDamage, "awayDamage": 0 if pair.ghost else dmg.awayDamage})
	return {"taken": taken, "outcomes": outcomes, "left": left, "fights": fights}


## PV pierdute la o rundă PvE. Clasic: ca la PvP, cu o fantomă. v1 cu monștri (A5, ARENA.md „PV pierdute la PvE”):
## în etapele din `calendar.noDamageStages` (etapa 1) nu se pierd PV; altfel ca la PvP, cu monstrul mare numărat
## de `survivors` ori.
static func pve_damage(round_no: int, outcome: Dictionary, player: Dictionary) -> Dictionary:
	if not monster_rounds():
		return apply_round_damage(round_no, outcome, player, NEUTRAL.duplicate(), true)
	if rules.calendar.get("noDamageStages", []).has(contest_round(round_no).stage):
		return {"homeDamage": 0, "awayDamage": 0}
	var weighted := {"winner": outcome.winner, "homeAlive": outcome.homeAlive, "awayAlive": monster_survivors(outcome)}
	return apply_round_damage(round_no, weighted, player, MONSTERS.duplicate(), true)


static func _any_human(state: Dictionary) -> bool:
	for id in state.seats:
		if bool(state.seats[id].get("human", false)):
			return true
	return false


## Locurile celor eliminați în aceeași rundă. Departajare: PV „brute” (PV dinainte − daune, fără plafonare la 0)
## mai mari = loc mai bun; apoi mai multe unități proprii în viață la finalul luptei; apoi PV dinainte de rundă;
## apoi ID mai mic. Dacă rămâne exact unul în viață, e pe locul 1;
## dacă nu rămâne niciunul, cel mai bine departajat dintre ultimii eliminați ia locul 1.
static func place_eliminated(state: Dictionary, before: Dictionary, taken: Dictionary, left := {}) -> Array:
	var still := 0
	var fallen: Array = []
	for player in state.players:
		if state.standings.has(player.id):
			continue
		if player.hp > 0:
			still += 1
		else:
			fallen.append(player)
	for i in range(1, fallen.size()):
		var cur = fallen[i]
		var j := i - 1
		while j >= 0 and _ranks_below(fallen[j], cur, before, taken, left):
			fallen[j + 1] = fallen[j]
			j -= 1
		fallen[j + 1] = cur
	for i in fallen.size():
		state.standings[fallen[i].id] = {"place": still + 1 + i, "round": state.round}
		if state.get("holdRelease", false):
			state.heldRelease.append(fallen[i].id)   # T9 online: stocul primește unitățile la sfârșitul redării
		else:
			eliminate(state, fallen[i].id)
	if still == 1:
		for player in state.players:
			if player.hp > 0:
				state.standings[player.id] = {"place": 1, "round": state.round}
	return fallen


## Adevărat dacă `a` e departajat sub `b`.
static func _ranks_below(a: Dictionary, b: Dictionary, before: Dictionary, taken: Dictionary, left: Dictionary) -> bool:
	var ra: int = before[a.id] - taken.get(a.id, 0)
	var rb: int = before[b.id] - taken.get(b.id, 0)
	if ra != rb:
		return ra < rb
	if left.get(a.id, 0) != left.get(b.id, 0):
		return left.get(a.id, 0) < left.get(b.id, 0)
	if before[a.id] != before[b.id]:
		return before[a.id] < before[b.id]
	return a.id > b.id


static func match_over(state: Dictionary) -> bool:
	return state.standings.size() == state.players.size()


static func _team_entry(holder: Dictionary) -> Dictionary:
	var best := 0
	for entry in owned(holder):
		best = maxi(best, entry.unit.rank)
	var lineup: Array = []
	for entry in deployed(holder):
		lineup.append([entry.unit.line, entry.unit.rank, entry.unit.item if not v1_active else unit_items(entry.unit).duplicate()])
	return {"level": holder.level, "units": lineup.size(), "rank": best, "gold": holder.gold, "board": lineup}


## Rezolvă runda curentă pentru toți: lupte, PV, seriile boților, obiectele rundei neutre ale boților, eliminări.
static func settle_round(state: Dictionary, player_outcome) -> Dictionary:
	var before := {}
	for player in state.players:
		before[player.id] = player.hp
	var neutral := is_neutral(state.round)
	var teams := {}
	for p in state.players:
		var holder: Dictionary = state if p.id == 0 else state.seats.get(p.id, {})
		if not holder.is_empty() and p.hp > 0:
			teams[p.id] = state.battleTeam if p.id == 0 and state.get("battleTeam") != null else _team_entry(holder)
	state.erase("battleTeam")
	var fights := resolve_fights(state, player_outcome)
	for id in state.seats:
		if fights.outcomes.has(id):
			var seat: Dictionary = state.seats[id]
			update_streak(seat, fights.outcomes[id], neutral)
			seat.won = fights.outcomes[id] == "win"
			if not pact_cfg.is_empty():
				seat["lost"] = fights.outcomes[id] == "loss"   # T4: „Ploaie după Secetă”
			if neutral and state.players[id].hp > 0 and monster_rounds():
				if not seat.has("loot"):
					seat["loot"] = pve_loot(seat, state.round)   # fără `begin_battle` (`simulate_to_end`)
				place_loot(seat, fights.battles[id])   # A6: fără alegere; globurile se culeg până la `advance_bots`
			elif neutral and state.players[id].hp > 0:
				if bool(seat.get("human", false)):
					seat["choice"] = {"options": reward_options(seat), "picked": -1}   # omul alege; la expirare alege serverul
				else:
					seat.bag.append(bot_pick_reward(seat, reward_options(seat)))
	var fallen := place_eliminated(state, before, fights.taken, fights.left)
	var ids: Array = []
	for p in fallen:
		ids.append(p.id)
	var hp: Array = []
	for p in state.players:
		hp.append(p.hp)
	state.history.append({"round": state.round, "label": contest_round(state.round).label, "neutral": neutral,
		"fights": fights.fights, "eliminated": ids, "hp": hp, "teams": teams})
	return fights


## Boții trec la runda următoare cu aceleași reguli ca jucătorul (venit, XP pasiv, magazin nou dacă nu e blocat).
## Magazinele noi se trag în `turn_order`; cu `player_draws`, jucătorul (ID 0) își trage magazinul la rândul lui.
static func advance_bots(state: Dictionary, player_draws := false) -> void:
	var ids: Array = [0] if player_draws else []
	for id in state.seats:
		if state.players[id].hp > 0:
			var seat: Dictionary = state.seats[id]
			if seat.get("choice") != null:   # om online: obiectul ales intră în bag înainte de venit, ca la `advance`
				if seat.choice.picked < 0:
					seat.choice.picked = seat.choice.options.find(bot_pick_reward(seat, seat.choice.options))
				seat.bag.append(seat.choice.options[seat.choice.picked])
				seat.choice = null
			grant_loot(seat)   # A6: globurile necules; aurul lor nu intră la dobânda rundei (`lootGold`)
			if not quiet_round(state.round):
				seat.gold += income(seat, seat.won, bool(seat.get("lost", false))).total
				grant_xp(seat, rules.xpPerRound)
			seat.erase("lootGold")
			calendar_level(seat, state.round + 1)
			pact_refresh(seat)
			ids.append(id)
	for id in turn_order(state, ids):
		var holder: Dictionary = state if id == 0 else state.seats[id]
		if not holder.locked:
			refill_shop(holder)
		holder.locked = false


## După eliminarea jucătorului, restul partidei se joacă imediat, fără jucător, până la clasamentul complet.
static func simulate_to_end(state: Dictionary) -> void:
	var guard := 0
	while not match_over(state) and guard < MAX_ROUNDS:
		guard += 1
		advance_bots(state)
		state.round += 1
		if market_due(state):
			market_run(state)
		if pact_due(state):
			pact_run(state)
		plan_bots(state)
		settle_round(state, null)


static func finish_battle(state: Dictionary) -> void:
	if state.phase != "combat":
		return
	var outcome: Dictionary = state.battle
	var neutral := is_neutral(state.round)
	var fights := settle_round(state, outcome)
	update_streak(state, _outcome_for(outcome.winner, "home"), neutral)
	var damage_out := 0
	for f in fights.fights:
		if f.home == 0:
			damage_out = f.awayDamage
	var placement = state.standings[0].place if state.standings.has(0) else null
	var evolved: Array = evolve_pending(state) if live_shop() and placement == null else []   # T9: evoluțiile amânate
	var options = state.get("battleChoice")   # T9: trase la `begin_battle`, înaintea cumpărăturilor din luptă
	state.erase("battleChoice")
	var choosing := neutral and placement == null and not monster_rounds()   # A5: v1 nu mai are alegerea 1 din 3
	if choosing and options == null:
		options = reward_options(state)
	state.choice = {"options": options, "picked": -1} if choosing else null
	state.result = {
		"winner": outcome.winner, "homeDamage": fights.taken.get(0, 0), "awayDamage": damage_out, "placement": placement,
		"income": round_income(state, state.round, outcome.winner == "home", outcome.winner == "away"),
		"item": null,
	}
	if not evolved.is_empty():
		state.result["evolved"] = evolved
	if placement != null and not match_over(state) and not state.get("online", false):
		simulate_to_end(state)   # online: serverul joacă rundele una câte una, cu aceleași cronometre
	state.phase = "result" if placement == null else "complete"


static func advance(state: Dictionary) -> Dictionary:
	if state.phase != "result":
		return result(false, "Încheie întâi lupta.")
	if state.choice != null:
		if state.choice.picked < 0:
			return result(false, "Alege un obiect din cele trei.")
		state.bag.append(state.choice.options[state.choice.picked])
		state.choice = null
	grant_loot(state)   # A6: globurile necules, la finalul fazei
	state.gold += state.result.income.total
	state.erase("lootGold")
	if not quiet_round(state.round):
		grant_xp(state, rules.xpPerRound)
	calendar_level(state, state.round + 1)
	pact_refresh(state)
	advance_bots(state, true)   # magazinele noi: jucătorul și boții, în ordinea rotită a rundei
	state.round += 1
	state.opponent = round_opponent(state)
	state.battle = null
	state.result = null
	state.phase = "planning"
	return result(true, "Runda " + contest_round(state.round).label + ". Pregătire.")


## Clasamentul: întâi cei în viață (PV, apoi ID), apoi eliminații după loc.
static func ranking(state: Dictionary) -> Array:
	var out: Array = state.players.duplicate()
	out.sort_custom(func(a, b):
		var pa: int = state.standings[a.id].place if state.standings.has(a.id) else 0
		var pb: int = state.standings[b.id].place if state.standings.has(b.id) else 0
		if (pa == 0) != (pb == 0):
			return pa == 0
		if pa != pb:
			return pa < pb
		return a.hp > b.hp or (a.hp == b.hp and a.id < b.id))
	return out


# ───────────────────────── Târgul (pasul T3, DESIGN.md „T3. Târgul”) ─────────────────────────
# Doar în profilul v1. La începutul etapelor din `market.costs`, înaintea pregătirii, participanții în viață aleg pe
# rând unități de pe o masă comună, în ordinea crescătoare a PV-ului, câte `perWindow` deodată. Logica nu cunoaște
# ceasul: sesiunea (locală sau camera online) apelează `market_step` la sfârșitul previzualizării și al fiecărei ferestre.
# `state.market` = {round, offers: [{line, component, by, sold}], order, window (−1 = previzualizare), picks, prev}.

## Începe runda `state.round` cu Târg? (profilul v1, runda `market_step_of` a unei etape cu Târg, cel puțin doi participanți)
static func market_due(state: Dictionary) -> bool:
	if market_cfg.is_empty() or state.get("market") != null or int(state.get("marketRound", 0)) == int(state.round):
		return false
	var c := contest_round(state.round)
	return c.step == market_step_of(c.stage) and market_cfg.costs.has(str(c.stage)) and alive(state).size() >= 2


## Runda din etapă la care se ține Târgul: `market.steps` pe etapă (pasul T7: etapa 2 la 2-4), altfel 1.
static func market_step_of(stage: int) -> int:
	return int(market_cfg.get("steps", {}).get(str(stage), 1))


## Deschide Târgul: trage oferta din stocul comun (cu generatorul partidei) și trece faza pe „market”.
static func market_open(state: Dictionary) -> void:
	var c := contest_round(state.round)
	var ids: Array = []
	for p in alive(state):
		ids.append(p.id)
	ids.sort_custom(func(a, b):
		var ha: int = state.players[a].hp
		var hb: int = state.players[b].hp
		return ha < hb or (ha == hb and a < b))
	var costs: Array = market_cfg.costs[str(c.stage)]
	var comp_keys: Array = components.keys()
	var offers: Array = []
	for _i in ids.size() + int(market_cfg.get("extra", 1)):
		# Familiile cu stoc din intervalul de costuri; dacă stocul acestora s-a golit, cele mai apropiate de interval.
		var open: Array = []
		var best_gap := 99
		for line in lines:
			if state.pool[line] <= 0:
				continue
			var cost := int(species[line].cost)
			var gap := 0 if costs.has(cost) else mini(absi(cost - int(costs.min())), absi(cost - int(costs.max())))
			if gap < best_gap:
				best_gap = gap
				open = []
			if gap == best_gap:
				open.append(line)
		if open.is_empty():
			break
		var tiers: Array = []
		var seen: Array = []
		for line in open:
			var cost := int(species[line].cost)
			if not seen.has(cost):
				seen.append(cost)
		seen.sort()
		for cost in seen:
			tiers.append({"value": cost, "weight": 1})
		var tier = weighted(tiers, state)
		var choices: Array = []
		for line in open:
			if int(species[line].cost) == tier:
				choices.append({"value": line, "weight": state.pool[line]})
		var line_pick = weighted(choices, state)
		state.pool[line_pick] -= 1
		offers.append({"line": line_pick, "component": comp_keys[int(next_random(state) * comp_keys.size())], "by": -1, "sold": false})
	state["market"] = {"round": state.round, "offers": offers, "order": ids, "window": -1, "picks": {}, "prev": state.phase}
	state["marketRound"] = state.round
	state.phase = "market"


static func market_window_count(state: Dictionary) -> int:
	return ceili(state.market.order.size() / float(market_cfg.get("perWindow", 2)))


## Participanții ferestrei `w` (în ordinea alegerilor); gol în previzualizare.
static func market_window_ids(state: Dictionary, w: int) -> Array:
	if w < 0:
		return []
	var per := int(market_cfg.get("perWindow", 2))
	return state.market.order.slice(w * per, w * per + per)


## Alege locul `id` pentru el însuși? Boții și oamenii deconectați aleg după plan; jucătorul local și oamenii conectați, nu.
static func market_is_bot(state: Dictionary, id: int) -> bool:
	if id == 0 and not state.get("online", false):
		return false
	return not is_connected_human(state, id)


static func market_free(state: Dictionary) -> Array:
	var out: Array = []
	for i in state.market.offers.size():
		if state.market.offers[i].by < 0:
			out.append(i)
	return out


## Alegerea unui om (sau a jucătorului local): doar în fereastra lui, o singură dată, o unitate încă liberă.
static func market_pick(state: Dictionary, id: int, index: int) -> Dictionary:
	if state.phase != "market" or state.get("market") == null:
		return result(false, "Târgul nu e deschis.")
	var m: Dictionary = state.market
	if m.window < 0:
		return result(false, "Alegerile încep după previzualizare.")
	if not market_window_ids(state, m.window).has(id):
		return result(false, "Nu e fereastra ta.")
	if m.picks.has(id):
		return result(false, "Ai ales deja.")
	if index < 0 or index >= m.offers.size():
		return result(false, "Alege o unitate de pe masă.")
	if m.offers[index].by >= 0:
		return result(false, "Unitatea a fost deja aleasă.")
	return _market_take(state, id, index)


static func _market_take(state: Dictionary, id: int, index: int) -> Dictionary:
	var m: Dictionary = state.market
	var offer: Dictionary = m.offers[index]
	var holder: Dictionary = state if id == 0 else state.seats[id]
	offer.by = id
	m.picks[id] = index
	holder.bag.append(offer.component)   # componenta rămâne oricum
	var line: String = offer.line
	var bench_slot: int = holder.bench.find(null)
	if bench_slot < 0 and not will_evolve(holder, line):
		var price: int = species[line].cost   # banca e plină: unitatea se vinde automat
		holder.gold += price
		state.pool[line] += 1
		offer.sold = true
		return result(true, form_name(species[line].forms[0]) + " nu a încăput în bancă și a fost vândut pentru " + str(price) + " aur.")
	return _insert_unit(holder, line, bench_slot)


## Ce alege un loc când expiră fereastra: un om, unitatea liberă cu cel mai mic index; un bot, după plan.
static func market_auto_index(state: Dictionary, id: int) -> int:
	var free := market_free(state)
	if free.is_empty():
		return -1
	if market_is_bot(state, id):
		return bot_market_pick(state if id == 0 else state.seats[id], state.market.offers, free)
	return free[0]


## Boții aleg, în ordine: o unitate care le completează o evoluție, una care le completează un prag de sinergie,
## apoi componenta preferată stilului. La egalitate contează costul mai mare, apoi indexul mai mic.
static func bot_market_pick(seat: Dictionary, offers: Array, free: Array) -> int:
	var best := -1
	var best_rank := -1
	for i in free:
		var line: String = offers[i].line
		if will_evolve(seat, line) and species[line].cost > best_rank:
			best = i
			best_rank = species[line].cost
	if best >= 0:
		return best
	var best_bonus := 0
	for i in free:
		var line: String = offers[i].line
		var bonus := synergy_bonus(seat, line)
		if bonus > best_bonus:
			best = i
			best_bonus = bonus
	if best >= 0:
		return best
	var comps: Array = []
	for i in free:
		if not comps.has(offers[i].component):
			comps.append(offers[i].component)
	var wanted: String = _bot_pick_component(seat, comps)
	for i in free:
		if offers[i].component == wanted and (best < 0 or species[offers[i].line].cost > species[offers[best].line].cost):
			best = i
	return best


## Trece la pasul următor: sfârșitul previzualizării deschide prima fereastră; sfârșitul unei ferestre face alegerile
## automate ale celor rămași (în ordine) și deschide următoarea. După ultima fereastră Târgul se închide.
## Întoarce true când Târgul s-a încheiat (faza revine la cea de dinainte, de regulă „planning”).
static func market_step(state: Dictionary) -> bool:
	var m: Dictionary = state.market
	for id in market_window_ids(state, m.window):
		if not m.picks.has(id):
			var index := market_auto_index(state, id)
			if index >= 0:
				_market_take(state, id, index)
	m.window += 1
	if m.window < market_window_count(state):
		return false
	for offer in m.offers:   # cele nealese se întorc în stocul comun
		if offer.by < 0:
			state.pool[offer.line] += 1
	state.phase = m.prev
	state["market"] = null
	return true


## Târgul întreg, fără ceas: pentru runde jucate fără oameni (`simulate_to_end`, teste, camera fără oameni în viață).
static func market_run(state: Dictionary) -> void:
	market_open(state)
	while not market_step(state):
		pass


# ───────────────────────── Pactele (pasul T4, DESIGN.md „T4. Pacte”) ─────────────────────────
# Doar în profilul v1. La rundele din `pacts.rounds` (2-1, 3-2, 4-2), înaintea pregătirii (și după Târg, dacă rundele
# coincid), fiecare participant în viață alege 1 din 3 pacte; un singur reroll înlocuiește toate cele 3. Logica nu
# cunoaște ceasul: sesiunea apelează `pact_step` când expiră ceasul sau când au ales toți oamenii; atunci aleg și
# cei rămași (boții după stil, oamenii prima opțiune). Ofertele vin dintr-un generator derivat din sămânță, rundă și
# loc (nu din `state.rng`), deci nu depind de ordinea în care aleg oamenii.
# `state.pact` = {round, offers: {id: {options: [cheia pactului], rerolled, picked}}, prev}; pactele alese stau în
# `holder.pacts` = [{id, element?}] (jucătorul = `state`, un bot = `state.seats[id]`).

static func _pact_holder(state: Dictionary, id: int) -> Dictionary:
	return state if id == 0 else state.seats[id]


## Suma valorii `key` a pactelor de tipul `kind` ale unui deținător (0 în clasic și fără pacte).
static func pact_sum(holder: Dictionary, kind: String, key := "amount") -> int:
	var total := 0
	for pact in holder.get("pacts", []):
		var def: Dictionary = pact_cfg.list[pact.id]
		if def.kind == kind:
			total += int(def.get(key, 0))
	return total


static func _pact_count(holder: Dictionary, kind: String) -> int:
	var n := 0
	for pact in holder.get("pacts", []):
		if pact_cfg.list[pact.id].kind == kind:
			n += 1
	return n


static func pact_has(holder: Dictionary, pact_id: String) -> bool:
	for pact in holder.get("pacts", []):
		if pact.id == pact_id:
			return true
	return false


## Câte puncte adaugă pactele „Inimă de Element” la numărarea fiecărui element.
static func pact_trait_bonus(pacts: Array) -> Dictionary:
	var out := {}
	for pact in pacts:
		if pact_cfg.list[pact.id].kind == "elementBoost" and pact.has("element"):
			out[pact.element] = int(out.get(pact.element, 0)) + int(pact_cfg.list[pact.id].get("amount", 1))
	return out


## Echipa cu pactele deținătorului atașate fiecărei intrări (`make_actors` le citește); neschimbată fără pacte.
static func with_pacts(holder: Dictionary, team: Array) -> Array:
	var pacts: Array = holder.get("pacts", [])
	if pacts.is_empty():
		return team
	var out: Array = []
	for entry in team:
		var copy: Dictionary = entry.duplicate()
		copy["pacts"] = pacts
		out.append(copy)
	return out


## La începutul fiecărei runde: „Ochi Ager” reînnoiește primul reroll gratuit.
static func pact_refresh(holder: Dictionary) -> void:
	if _pact_count(holder, "freeReroll") > 0:
		holder["freeReroll"] = true


## Generator local pentru un loc, o rundă și o „etichetă” de tragere; nu atinge `state.rng`.
static func _pact_stream(state: Dictionary, id: int, tag: int) -> Dictionary:
	return {"rng": ((int(state.seed) * 2654435761) ^ (int(state.round) * 40503 + id * 9973 + tag * 131 + 7)) & M32}


## Începe runda `state.round` cu Pacte? (v1, o rundă din `pacts.rounds`, nedeschise deja, în afara Târgului)
static func pact_due(state: Dictionary) -> bool:
	if pact_cfg.is_empty() or state.get("pact") != null or state.get("market") != null or int(state.get("pactRound", 0)) == int(state.round):
		return false
	return pact_cfg.rounds.has(contest_round(state.round).label) and not alive(state).is_empty()


## Cele `offers` pacte distincte ale locului `id` (tragerea `nth`: 0 la deschidere, 1 la reroll). Pactele deținute nu se
## ofertează din nou; la reroll cele văzute nu revin cât timp mai rămân destule.
static func pact_draw(state: Dictionary, id: int, nth: int, avoid := []) -> Array:
	var holder := _pact_holder(state, id)
	var label: String = contest_round(state.round).label
	var pool: Array = []
	for key in pact_cfg.list:
		if pact_cfg.list[key].offered.has(label) and not pact_has(holder, key):
			pool.append(key)
	var count: int = mini(int(pact_cfg.offers), pool.size())
	var fresh: Array = pool.filter(func(k): return not avoid.has(k))
	if fresh.size() >= count:
		pool = fresh
	var rng := _pact_stream(state, id, nth)
	var out: Array = []
	for _i in count:
		var at := int(next_random(rng) * pool.size())
		out.append(pool[at])
		pool.remove_at(at)
	return out


## Deschide ofertele pentru toți participanții în viață și trece faza pe „pact”.
static func pact_open(state: Dictionary) -> void:
	var offers := {}
	for p in alive(state):
		offers[p.id] = {"options": pact_draw(state, p.id, 0), "rerolled": false, "picked": -1}
		if pact_reroll_each():
			var flags: Array = []
			flags.resize(offers[p.id].options.size())
			flags.fill(false)
			offers[p.id]["rerolls"] = flags   # pasul T7: un reroll pe fiecare opțiune
	state["pact"] = {"round": state.round, "offers": offers, "prev": state.phase}
	state["pactRound"] = state.round
	state.phase = "pact"


## Alegerea unui om (sau a jucătorului local): una singură, dintre cele oferite.
static func pact_pick(state: Dictionary, id: int, index: int) -> Dictionary:
	if state.phase != "pact" or state.get("pact") == null:
		return result(false, "Pactele nu sunt deschise.")
	var offer = state.pact.offers.get(id)
	if offer == null:
		return result(false, "Nu ai de ales un pact.")
	if offer.picked >= 0:
		return result(false, "Ai ales deja un pact.")
	if index < 0 or index >= offer.options.size():
		return result(false, "Alege unul dintre pacte.")
	offer.picked = index
	return _pact_apply(state, id, offer.options[index])


## Reroll-ul pe opțiune (`pacts.rerollMode: "each"`, pasul T7)? Altfel un singur reroll pentru toată oferta.
static func pact_reroll_each() -> bool:
	return String(pact_cfg.get("rerollMode", "all")) == "each"


## Reroll-ul ofertei, înaintea alegerii. Clasic („all”): o singură dată, înlocuiește toate cele 3 pacte (`index` ignorat).
## „each” (T7): înlocuiește doar opțiunea `index`, o dată pe opțiune; `rerolled` devine true când s-au folosit toate.
static func pact_reroll(state: Dictionary, id: int, index := -1) -> Dictionary:
	if state.phase != "pact" or state.get("pact") == null:
		return result(false, "Pactele nu sunt deschise.")
	var offer = state.pact.offers.get(id)
	if offer == null:
		return result(false, "Nu ai de ales un pact.")
	if offer.picked >= 0:
		return result(false, "Ai ales deja un pact.")
	if offer.has("rerolls"):
		if index < 0 or index >= offer.options.size():
			return result(false, "Alege pactul de schimbat.")
		if offer.rerolls[index]:
			return result(false, "Ai schimbat deja acest pact.")
		var fresh := _pact_draw_one(state, id, index, offer.options)
		if fresh == "":
			return result(false, "Nu mai sunt alte pacte de oferit.")
		offer.options[index] = fresh
		offer.rerolls[index] = true
		offer.rerolled = not offer.rerolls.has(false)
		return result(true, "Pact nou.")
	if offer.rerolled:
		return result(false, "Ai folosit deja reroll-ul pactelor.")
	offer.options = pact_draw(state, id, 1, offer.options)
	offer.rerolled = true
	return result(true, "Pacte noi.")


## Un pact nou pentru opțiunea `index` (T7): eligibil la runda curentă, nedeținut și diferit de cele aflate acum în ofertă.
static func _pact_draw_one(state: Dictionary, id: int, index: int, current: Array) -> String:
	var holder := _pact_holder(state, id)
	var label: String = contest_round(state.round).label
	var pool: Array = []
	for key in pact_cfg.list:
		if pact_cfg.list[key].offered.has(label) and not pact_has(holder, key) and not current.has(key):
			pool.append(key)
	if pool.is_empty():
		return ""
	return pool[int(next_random(_pact_stream(state, id, 10 + index)) * pool.size())]


## Ce alege un loc când expiră ceasul: un om, prima opțiune; un bot, după stil.
static func pact_auto_index(state: Dictionary, id: int) -> int:
	var options: Array = state.pact.offers[id].options
	if market_is_bot(state, id):
		return bot_pact_pick(options, String(_pact_holder(state, id).get("style", "economie")), bot_pact_counts(state, id))
	return 0


## Numărătoarea sinergiilor de pe tabla locului `id`, cu pactele lui (pasul T6: boții judecă „Inimă de Element”).
static func bot_pact_counts(state: Dictionary, id: int) -> Dictionary:
	var holder := _pact_holder(state, id)
	var units: Array = []
	for entry in deployed(holder):
		units.append(entry.unit)
	return trait_counts(units, pact_trait_bonus(holder.get("pacts", [])))


## Câte elemente ar atinge un prag cu +1 pe numărătoarea `counts`, din toate elementele (elementul unei „Inimi de Element” e tras la alegere).
static func element_boost_chance(counts: Dictionary) -> float:
	var total := 0
	var hits := 0
	for key in traits:
		if traits[key].get("kind", "role") != "element":
			continue
		total += 1
		for tier in trait_tiers(key):
			if int(tier.count) == int(counts.get(key, 0)) + 1:
				hits += 1
				break
	return float(hits) / maxi(1, total)


## Preferința stilului: întâi pactele din lista lui (în ordine), apoi tipurile lui (în ordine); la egalitate, prima ofertă.
## Cu `counts` (tabla botului), un pact „Inimă de Element” trece înaintea listei când șansa ca +1 să completeze un prag
## (`pacts.botElementMin`) e atinsă; fără `counts`, regula nu se aplică.
static func bot_pact_pick(options: Array, style: String, counts := {}) -> int:
	var cfg: Dictionary = pact_cfg.get("bots", {}).get(style, {})
	var best := 0
	var best_score := -1
	for i in options.size():
		var def: Dictionary = pact_cfg.list[options[i]]
		var score := 0
		var by_id: int = cfg.get("ids", []).find(options[i])
		var by_type: int = cfg.get("types", []).find(def.type)
		if def.kind == "elementBoost" and not counts.is_empty() and element_boost_chance(counts) >= float(pact_cfg.get("botElementMin", 2.0)):
			score = 1005
		elif by_id >= 0:
			score = 1000 - by_id * 10
		elif by_type >= 0:
			score = 100 - by_type * 10
		if score > best_score:
			best_score = score
			best = i
	return best


## Închide ofertele: cei care n-au ales primesc alegerea automată (în ordinea ID), apoi faza revine la cea de dinainte.
static func pact_step(state: Dictionary) -> void:
	var ids: Array = state.pact.offers.keys()
	ids.sort()
	for id in ids:
		var offer: Dictionary = state.pact.offers[id]
		if offer.picked < 0 and state.players[id].hp > 0:
			var index := pact_auto_index(state, id)
			offer.picked = index
			_pact_apply(state, id, offer.options[index])
	state.phase = state.pact.prev
	state["pact"] = null


## Pactele întregi, fără ceas: partide jucate fără oameni (`simulate_to_end`, teste).
static func pact_run(state: Dictionary) -> void:
	pact_open(state)
	pact_step(state)


## Aplică pactul `key` locului `id`: efectele imediate se produc acum, cele pasive stau în `holder.pacts`.
static func _pact_apply(state: Dictionary, id: int, key: String) -> Dictionary:
	var holder := _pact_holder(state, id)
	var def: Dictionary = pact_cfg.list[key]
	var entry := {"id": key}
	match def.kind:
		"gold":
			holder.gold += int(def.amount)
		"xp":
			grant_xp(holder, int(def.amount))
		"components":
			var rng := _pact_stream(state, id, 2)
			var keys: Array = components.keys()
			for _i in int(def.count):
				holder.bag.append(keys[int(next_random(rng) * keys.size())])
		"playerHp":
			state.players[id].hp += int(def.amount)
		"elementBoost":
			var elements: Array = []
			for t in traits:
				if traits[t].get("kind", "role") == "element":
					elements.append(t)
			entry["element"] = elements[int(next_random(_pact_stream(state, id, 3)) * elements.size())]
		"freeReroll":
			holder["freeReroll"] = true
		"friend":
			_pact_friend(state, holder, id, int(def.rank))
	if not holder.has("pacts"):
		holder["pacts"] = []
	holder.pacts.append(entry)
	return result(true, "Pact ales.")


## „Prieten Nou”: o unitate de rang `rank` (★), de costul maxim deblocat la nivelul curent cu stoc pentru toate copiile ei.
## Fără stoc la acel cost, coboară la un cost mai mic, apoi la rangul 0 (pasul T7), ca pactul să dea mereu ceva cât
## mai e o copie în stoc. Intră în bancă, apoi pe tablă doar sub plafonul nivelului (T7: înainte putea depăși plafonul);
## dacă nu e loc, se vinde (stocul revine), ca la Târg.
static func _pact_friend(state: Dictionary, holder: Dictionary, id: int, rank: int) -> void:
	var weights: Array = rules.shopOdds[str(holder.level)]
	var line := ""
	var got := rank
	for r in range(rank, -1, -1):
		var need := int(pow(rules.copiesToEvolve, r))
		for cost in range(weights.size(), 0, -1):
			if weights[cost - 1] <= 0:
				continue
			var open: Array = []
			for l in lines:
				if species[l].cost == cost and holder.pool[l] >= need and r < species[l].forms.size():
					open.append(l)
			if not open.is_empty():
				line = open[int(next_random(_pact_stream(state, id, 4)) * open.size())]
				break
		if line != "":
			got = r
			break
	if line == "":
		return
	var unit := make_unit(holder, line)
	unit.rank = got
	holder.pool[line] -= int(pow(rules.copiesToEvolve, got))
	var slot: int = holder.bench.find(null)
	if slot >= 0:
		holder.bench[slot] = unit
		return
	slot = holder.board.find(null)
	if slot >= 0 and deployed(holder).size() < int(holder.level):
		holder.board[slot] = unit
		return
	holder.gold += sell_value(unit)
	release_unit(holder, unit)


# ───────────────────────── Deciziile boților ─────────────────────────
# Trei stiluri, cu aceleași acțiuni ca jucătorul (buy, reroll, buy_xp, sell, equip). Pragurile fiecărui stil
# sunt date de balans, în `economy.json`, cheia `bots` (vezi DESIGN.md, pasul 11):
#  economie — păstrează aurul la pragurile de dobândă (până la reserveMax), urcă și rerollează doar din surplus;
#  reroll   — din runda spendFromRound cheltuie aurul pe rerolluri și perechi; urcă doar până la etapă + levelCapOffset;
#  nivel    — cumpără XP cu aurul rămas după ce își umple tabla.

## Parametrii stilului unui loc (bot sau jucătorul condus de cod în probe).
static func bot_style(seat: Dictionary) -> Dictionary:
	return economy.get("bots", {}).get(seat.style, {})


## Aurul pe care stilul nu-l cheltuie pe unități care nu formează perechi.
static func bot_reserve(seat: Dictionary, round_no: int) -> int:
	var st := bot_style(seat)
	if st.get("interest", false):
		return mini(st.get("reserveMax", 50), (seat.gold / rules.interestStep) * rules.interestStep)
	return 0 if round_no >= st.get("spendFromRound", 0) else st.get("earlyReserve", 0)


static func unit_score(unit: Dictionary) -> int:
	return species[unit.line].cost * copies(unit) * 10 + 3 * unit_items(unit).size()


## Bonusul de pragul sinergiilor (profilul v1, `economy.synergy.botBonus`, fracție din scorul de bază): >0 dacă
## unitatea completează un prag. O linie nouă completează un prag dacă, adăugată, un contor al ei ajunge exact la
## un prag; o linie deținută e „pivot” dacă un contor al ei stă chiar pe un prag. În profilul clasic e mereu 0.
static func synergy_bonus(seat: Dictionary, line: String, counts: Dictionary = {}) -> int:
	var fraction: float = economy.get("synergy", {}).get("botBonus", 0.0)
	if not v1_active or fraction <= 0.0:
		return 0
	var units: Array = owned(seat).map(func(e): return e.unit)
	var held: bool = units.any(func(u): return u.line == line)
	var now := trait_counts(units) if counts.is_empty() else counts
	if not held:
		units.append({"line": line, "rank": 0})
		now = trait_counts(units)
	var keys: Array = [species[line].role]
	keys.append_array(species[line].types)
	for key in keys:
		if not now.has(key):
			continue
		for tier in trait_tiers(key):
			if int(tier.count) == now[key]:
				return jsround(species[line].cost * 10 * fraction)
	return 0


## Copiile unei familii care mai pot evolua (formele de rang maxim nu mai cer copii).
static func _same_line(seat: Dictionary, line: String) -> int:
	var n := 0
	for entry in owned(seat):
		if entry.unit.line == line and entry.unit.rank < species[line].forms.size() - 1:
			n += copies(entry.unit)
	return n


## Vinde unitatea din bancă cea mai puțin utilă (fără pereche, valoare mică) ca să facă loc.
static func _sell_spare(seat: Dictionary, keep_line: String, max_score := -1) -> bool:
	var worst = null
	var worst_keep := 0
	for entry in owned(seat):
		if entry.zone != "bench" or entry.unit.line == keep_line:
			continue
		var copies_held := _same_line(seat, entry.unit.line)
		var score := unit_score(entry.unit)
		# O achiziție pentru tablă păstrează perechile și rezervele de valoare egală sau mai mare.
		if max_score >= 0 and (score >= max_score or copies_held > 1):
			continue
		var keep := copies_held * 100 + score
		if worst == null or keep < worst_keep:
			worst = entry.unit.id
			worst_keep = keep
	return worst != null and sell(seat, worst).ok


static func _bot_buy_pass(seat: Dictionary, round_no: int) -> void:
	var st := bot_style(seat)
	for slot in seat.shop.size():
		var line = seat.shop[slot]
		if line == null:
			continue
		var cost: int = species[line].cost
		var pair: bool = _same_line(seat, line) > 0
		var needed: bool = owned(seat).size() < seat.level
		var improves := (cost >= 4 or synergy_bonus(seat, line) > 0) and _premium_improves_lineup(seat, line)
		# Cumpărare de probă (o familie nouă, ca viitoare pereche): doar cu `probeFreeBench` locuri libere în bancă și din surplus.
		var probe: bool = st.get("probe", false) and seat.bench.count(null) >= st.get("probeFreeBench", 3) and seat.gold - cost >= bot_reserve(seat, round_no)
		if not (pair or needed or probe or improves):
			continue
		if seat.gold < cost or (seat.gold - cost < bot_reserve(seat, round_no) and not needed and not improves and not will_evolve(seat, line)):
			continue
		if seat.bench.find(null) < 0 and not will_evolve(seat, line):
			if improves:
				if not _sell_spare(seat, line, unit_score({"line": line, "rank": 0, "item": null})):
					continue
			elif not pair or not _sell_spare(seat, line):
				continue
		buy(seat, slot)


## Un cost 4–5 merită cumpărat imediat dacă intră printre cele mai bune `level` unități.
static func _premium_improves_lineup(seat: Dictionary, line: String) -> bool:
	var score := unit_score({"line": line, "rank": 0, "item": null}) + synergy_bonus(seat, line)
	var competitors := 0
	for entry in owned(seat):
		if unit_score(entry.unit) + synergy_bonus(seat, entry.unit.line) >= score:
			competitors += 1
	return competitors < seat.level


## Nivelul-țintă al stilului: fără `levelCapOffset`, nivelul maxim; altfel etapă + levelCapOffset.
static func bot_level_cap(seat: Dictionary, round_no: int) -> int:
	var st := bot_style(seat)
	if st.get("levelCapOffset") == null:
		return rules.maximumLevel
	return mini(rules.maximumLevel, contest_round(round_no).stage + st.levelCapOffset)


static func _bot_level(seat: Dictionary, round_no: int) -> void:
	var floor_gold: int = bot_style(seat).get("levelFloor", 999)
	var cap := bot_level_cap(seat, round_no)
	while seat.level < cap and seat.gold - rules.xpCost >= floor_gold:
		buy_xp(seat)


## Aurul sub care stilul nu mai dă reroll: maximul dintre `rerollAbove` și rezervă + `rerollKeep`;
## sub nivelul `rerollFromLevel` nu dă reroll deloc.
static func bot_reroll_floor(seat: Dictionary, round_no: int) -> int:
	var st := bot_style(seat)
	if seat.level < st.get("rerollFromLevel", 0):
		return 999
	return maxi(st.get("rerollAbove", 999), bot_reserve(seat, round_no) + st.get("rerollKeep", 0))


static func bot_plan(seat: Dictionary, round_no: int) -> void:
	var held := {}
	for entry in owned(seat):
		held[entry.unit.id] = true
	_bot_buy_pass(seat, round_no)
	_bot_level(seat, round_no)
	_bot_buy_pass(seat, round_no)
	var rolls := 0
	while rolls < bot_style(seat).get("maxRolls", 0) and seat.gold - rules.rerollCost >= bot_reroll_floor(seat, round_no):
		reroll(seat)
		_bot_buy_pass(seat, round_no)
		rolls += 1
	bot_position(seat)
	bot_sell(seat, round_no, held)
	bot_equip(seat)
	bot_lock(seat)


## Blocarea (`lockPairs` în date): dacă au rămas în magazin cel puțin `lockPairs` oferte care fac pereche cu ce
## deține botul și pe care nu și le-a permis, păstrează ofertele pentru runda următoare (toggle_lock, ca jucătorul).
static func bot_lock(seat: Dictionary) -> void:
	var need: int = bot_style(seat).get("lockPairs", 0)
	if need <= 0 or seat.locked:
		return
	var pairs := 0
	for line in seat.shop:
		if line != null and _same_line(seat, line) > 0:
			pairs += 1
	if pairs >= need:
		toggle_lock(seat)
		seat["locks"] = seat.get("locks", 0) + 1


## Vânzarea pentru schimbarea compoziției (`sellFromStage` în date): din etapa dată, botul vinde unitățile de rang 0
## din bancă (deci în afara formației) fără nicio altă copie a familiei și cu cost sub `sellBelowCost`, dacă le ținea
## deja la începutul pregătirii (`held`; o probă cumpărată acum își așteaptă perechea); aurul rămâne pentru rundele următoare.
static func bot_sell(seat: Dictionary, round_no: int, held: Dictionary) -> void:
	var st := bot_style(seat)
	_bot_sell_idle(seat, round_no, held)
	if st.get("sellFromStage") == null or contest_round(round_no).stage < st.sellFromStage:
		return
	for entry in owned(seat):
		var unit: Dictionary = entry.unit
		if entry.zone == "bench" and held.has(unit.id) and unit.rank == 0 and species[unit.line].cost < st.get("sellBelowCost", 2) 				and _same_line(seat, unit.line) == copies(unit):
			sell(seat, unit.id)
			seat["sells"] = seat.get("sells", 0) + 1


## Pasul T7 (`benchKeep`, `pairSellFromStage` în `economy.v1.bots`): peste `benchKeep` unități în bancă, botul vinde
## copiile care stau fără rost: perechile de rang 0 și formele de rang 1 ale costului 1 ale familiilor care nu sunt pe
## tablă, cele mai vechi întâi. Pragurile nu se mai judecă aici: `bot_position` a pus deja pe tablă cele mai bune
## unități cu bonusul de prag, iar un test de prag pe bancă le păstra pe aproape toate (DESIGN.md, T7). Fără cheie, nimic.
static func _bot_sell_idle(seat: Dictionary, round_no: int, held: Dictionary) -> void:
	var st := bot_style(seat)
	if st.get("benchKeep") == null or contest_round(round_no).stage < int(st.get("pairSellFromStage", 99)):
		return
	var keep := int(st.benchKeep)
	var on_board := {}
	for e in deployed(seat):
		on_board[e.unit.line] = true
	var idle: Array = []
	for entry in owned(seat):
		var unit: Dictionary = entry.unit
		if entry.zone != "bench" or not held.has(unit.id) or on_board.has(unit.line):
			continue
		var pair: bool = unit.rank == 0 and _same_line(seat, unit.line) > copies(unit)
		var cheap_rank1: bool = unit.rank == 1 and species[unit.line].cost == 1 and species[unit.line].forms.size() > 2
		if pair or cheap_rank1:
			idle.append(unit)
	idle.sort_custom(func(a, b): return a.id.naturalnocasecmp_to(b.id) < 0)
	for unit in idle:
		if seat.bench.size() - seat.bench.count(null) <= keep:
			break
		if get_unit(seat, unit.id) != null and sell(seat, unit.id).ok:
			seat["sells"] = seat.get("sells", 0) + 1


## Cele mai valoroase `nivel` unități pe tablă: corp la corp în față, restul în spate (sloturile generatorului
## vechi). Rezultatul e același cu o serie de mutări permise: plafonul tablei rămâne nivelul.
static func bot_position(seat: Dictionary) -> void:
	var all := owned(seat)
	var counts := trait_counts(all.map(func(e): return e.unit))
	var bonus := {}   # linie -> bonus de prag (0 în profilul clasic)
	for entry in all:
		if not bonus.has(entry.unit.line):
			bonus[entry.unit.line] = synergy_bonus(seat, entry.unit.line, counts)
	all.sort_custom(func(a, b):
		var sa: int = unit_score(a.unit) + bonus[a.unit.line]
		var sb: int = unit_score(b.unit) + bonus[b.unit.line]
		if sa != sb:
			return sa > sb
		return a.unit.id.naturalnocasecmp_to(b.unit.id) < 0)
	seat.board.fill(null)
	seat.bench.fill(null)
	var front := 0
	var rear := 0
	var bench_slot := 0
	for i in all.size():
		var unit: Dictionary = all[i].unit
		if i >= seat.level:
			seat.bench[bench_slot] = unit
			bench_slot += 1
			continue
		var slot: int
		if (species[unit.line].reach <= 1 and front < FRONT_SLOTS.size()) or rear >= REAR_SLOTS.size():
			slot = FRONT_SLOTS[front]
			front += 1
		else:
			slot = REAR_SLOTS[rear]
			rear += 1
		seat.board[slot] = unit


## Scorul cu care un bot pune `key` (componentă sau obiect) pe `unit`, în profilul v1; -INF dacă nu are loc.
## Tabela de preferințe pe rolul purtătorului e în `economy.json`, cheia `itemPrefs`: obiectul care rezultă (sau
## componenta, dacă nu se combină) primește `roleWeight` × poziția inversă în lista rolului; o combinare primește
## `combineBonus` (doar dacă obiectul e în lista rolului); fiecare obiect deja purtat scade cu `slotPenalty`, ca obiectele să se răspândească; un `typeBoost`
## pe tipul principal al purtătorului primește +1000, ca la boții clasici.
static func bot_item_score(unit: Dictionary, key: String) -> float:
	var preview := equip_preview(unit, key)
	if not preview.ok:
		return -INF
	var prefs: Dictionary = economy.get("itemPrefs", {})
	var role_prefs: Dictionary = prefs.get(species[unit.line].role, {})
	var landing: String = preview.combined if preview.combined != "" else key
	var list: Array = role_prefs.get("components" if is_component(landing) else "items", [])
	var score := float(unit_score(unit)) - float(prefs.get("slotPenalty", 25)) * unit_items(unit).size()
	var at := list.find(landing)
	if at >= 0:
		score += float(prefs.get("roleWeight", 8)) * (list.size() - at)
		if preview.combined != "":   # combinarea contează doar dacă obiectul rezultat e dorit de rolul purtătorului
			score += float(prefs.get("combineBonus", 120))
	for fx in item_effects_of(landing):
		if fx.kind == "typeBoost" and describe(unit).types[0] == fx.type:
			score += 1000.0
	return score


## Echiparea botului în v1: fiecare obiect din inventar merge la purtătorul cu cel mai bun scor; unul fără loc rămâne.
static func _bot_equip_v1(seat: Dictionary) -> void:
	var index := 0
	while index < seat.bag.size():
		var best = null
		var best_score := -INF
		for entry in deployed(seat):
			var score := bot_item_score(entry.unit, seat.bag[index])
			if score > best_score:
				best = entry.unit
				best_score = score
		if best == null:
			index += 1
			continue
		equip(seat, best.id, index)


static func bot_equip(seat: Dictionary) -> void:
	if v1_active:
		_bot_equip_v1(seat)
		return
	while not seat.bag.is_empty():
		var fx: Dictionary = items[seat.bag[0]].effect
		var best = null
		var best_score := -1
		for entry in deployed(seat):
			if entry.unit.item != null:
				continue
			var score := unit_score(entry.unit)
			if fx.kind == "typeBoost" and describe(entry.unit).types[0] == fx.type:
				score += 1000
			if score > best_score:
				best = entry.unit
				best_score = score
		if best == null:
			return
		equip(seat, best.id, 0)


const STYLE_ITEMS := {"economie": ["roua", "boaba", "gheara"], "reroll": ["gheara", "boaba", "roua"], "nivel": ["boaba", "roua", "gheara"]}


## Recompensa v1 (componente): valoarea unei componente = pentru fiecare unitate de pe tablă, poziția inversă în lista
## de componente a rolului ei, +3 dacă se combină cu o componentă singură a unității într-un obiect din lista rolului;
## egalitățile le rupe ordinea stilului (`itemPrefs.styles`).
static func _bot_pick_component(seat: Dictionary, options: Array) -> String:
	var prefs: Dictionary = economy.get("itemPrefs", {})
	var order: Array = prefs.get("styles", {}).get(seat.get("style", "economie"), [])
	var best: String = options[0]
	var best_score := -INF
	for key in options:
		var score := 0.1 * (order.size() - order.find(key)) if order.has(key) else 0.0
		for entry in deployed(seat):
			var role_prefs: Dictionary = prefs.get(species[entry.unit.line].role, {})
			var comps: Array = role_prefs.get("components", [])
			var at := comps.find(key)
			if at >= 0:
				score += comps.size() - at
			for held in unit_items(entry.unit):
				if is_component(held) and role_prefs.get("items", []).has(recipe_for(held, key)):
					score += 3.0
		if score > best_score:
			best = key
			best_score = score
	return best


static func bot_pick_reward(seat: Dictionary, options: Array) -> String:
	if v1_active:
		return _bot_pick_component(seat, options)
	var best: String = options[0]
	var best_score := -INF
	for item in options:
		var fx: Dictionary = items[item].effect
		var score := 0.0
		if fx.kind == "typeBoost":
			for entry in deployed(seat):
				if describe(entry.unit).types[0] == fx.type:
					score += 2.0
		else:
			score = 3.0 - STYLE_ITEMS[seat.get("style", "economie")].find(item)
		if score > best_score:
			best = item
			best_score = score
	return best
