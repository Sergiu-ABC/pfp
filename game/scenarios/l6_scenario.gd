extends RefCounted
## Rulare în fereastră (pasul L6): --resolution 1366x768 -- --scenario=l6 --hints=1 --settings=user://l6.cfg --lang=en|ro --shots=<folder> --tag=<t>
## Fiecare indiciu al primei partide, la momentul lui: Pactul, Târgul, cumpărarea, plasarea, sinergiile, obiectele și
## rețetele, dobânda, seria și cumpărarea în luptă; apoi ecranul de ajutor cu glosarul.

const Logic := preload("res://scripts/game_logic.gd")
const Hints := preload("res://scripts/hints.gd")


static func _check(condition: bool, message: String, failures: Array[String]) -> void:
	if not condition:
		failures.append(message)


## Doar `id` rămâne nevăzut, deci doar el poate apărea; așteaptă să se așeze și îl fotografiază.
static func _only(game: Node, id: String, failures: Array[String]) -> void:
	if game.hint_id != "":
		game._dismiss_hint()
	var seen := {}
	for d in Hints.DEFS:
		seen[d.id] = true
	seen.erase(id)
	game.hints_seen = seen
	game.hint_gap_until = 0.0
	game.banner_until = 0.0
	await game._wait(0.7)
	_check(game.hint_id == id, "indiciul „%s” apare (acum: „%s”)" % [id, game.hint_id], failures)
	_check(game.hint_panel.visible and game.hint_text.text != "", "„%s”: panoul are text" % id, failures)
	var vp: Rect2 = game.get_viewport().get_visible_rect()
	_check(vp.encloses(game.hint_panel.get_global_rect()), "„%s”: panoul încape în ecran" % id, failures)
	if Hints.def_of(id).ring != "":
		_check(game.hint_ring.visible, "„%s”: rama încadrează zona" % id, failures)
	await game._shot("hint-" + id)
	_check(game.hints_seen.has(id), "„%s” e marcat ca văzut" % id, failures)


static func run(game: Node) -> void:
	var failures: Array[String] = []
	if not Logic.v1_active:
		push_error("L6 cere profilul v1.")
		game.get_tree().quit(1)
		return
	game.args["timer"] = "0"
	await game._wait(1.5)
	var state: Dictionary = game.state
	# Pactul (2-1).
	state.round = Logic.stage_start(2)   # A5: în v1 2-1 e după etapa 1 (runda 4)
	state.opponent = Logic.round_opponent(state)
	_check(game.session.open_pact_if_due(), "2-1 deschide Pactele", failures)
	game._sync_pact()
	await game._wait(1.0)
	await _only(game, "pact", failures)
	game.act_pact_pick(0)
	await game._wait(1.2)
	# Târgul (3-1): jucătorul are cel mai puțin PV.
	game._dismiss_hint()
	state.round = Logic.stage_start(3)   # 3-1 (A5: runda 10 în v1)
	state.opponent = Logic.round_opponent(state)
	state.players[0].hp = 40
	for i in range(1, state.players.size()):
		state.players[i].hp = 45 + 7 * i
	Logic.market_open(state)
	game._sync_market()
	await game._wait(1.6)
	await _only(game, "market", failures)
	var guard := 0
	while state.phase == "market" and guard < 14:
		guard += 1
		game._market_advance()
	game._sync_market()
	await game._wait(1.0)
	game._dismiss_hint()
	# Pregătirea: întâi tabla și banca goale, cu aur (cumpărarea).
	state.board.fill(null)
	state.bench.fill(null)
	state.bag = []
	state.level = 4
	state.gold = 5
	state.streak = 0
	Logic.release_offers(state)
	state.shop = ["coralici", "musciel", "jaralus", "musciel", "strigafulg"]
	Logic.recount_stock(state)
	game._sync_units(false)
	game._refresh_ui()
	await game._wait(0.5)
	await _only(game, "buy", failures)
	# Plasarea: o unitate în bancă și loc liber pe tablă.
	var slot: int = Logic.side_size - game.cols + 2
	state.bench[0] = Logic.make_unit(state, "coralici")
	game._sync_units(false)
	game._refresh_ui()
	await _only(game, "place", failures)
	# Sinergiile: două unități pe tablă.
	state.board[slot] = Logic.make_unit(state, "coralici")
	state.board[slot - 1] = Logic.make_unit(state, "jaralus")
	game._sync_units(false)
	game._refresh_ui()
	await _only(game, "synergy", failures)
	# Obiectele și rețetele.
	state.bag = ["ac", "scoica"]
	game._refresh_ui()
	await _only(game, "items", failures)
	# Dobânda.
	state.gold = 34
	game._refresh_ui()
	await _only(game, "interest", failures)
	# Seria.
	state.streak = 3
	game._refresh_ui()
	await _only(game, "streak", failures)
	# Cumpărarea în luptă (T9).
	await game._key(KEY_SPACE)
	await game._wait(1.4)
	_check(game._live_combat(), "lupta a pornit cu magazinul deschis (%s)" % state.phase, failures)
	await _only(game, "live_buy", failures)
	# Ajutorul cu glosarul; indiciul nu apare peste el.
	game._dismiss_hint()
	game.hints_seen = {}
	game.hint_gap_until = 0.0
	game._toggle_help()
	await game._wait(0.6)
	_check(game.hint_id == "" and not game.hint_panel.visible, "niciun indiciu peste ecranul de ajutor", failures)
	var glossary: GridContainer = game.help_box.get_node("HelpGlossary")
	_check(glossary.get_child_count() == 2 * Hints.GLOSSARY.size(), "glosarul are %d termeni" % Hints.GLOSSARY.size(), failures)
	await game._shot("help-top")
	var scroll: ScrollContainer = game.help_box.get_parent()
	scroll.scroll_vertical = 100000
	await game._wait(0.3)
	await game._shot("help-glosar")
	game._toggle_help()
	game._toggle_settings()
	await game._wait(0.5)
	_check(game.get_viewport().get_visible_rect().encloses(game.settings_panel.get_global_rect()), "Setările, cu rândul de indicii, încap în ecran", failures)
	await game._shot("settings")
	if failures.is_empty():
		print("L6 OK")
		game.get_tree().quit(0)
	else:
		for f in failures:
			print("L6 FAIL ", f)
		game.get_tree().quit(1)
