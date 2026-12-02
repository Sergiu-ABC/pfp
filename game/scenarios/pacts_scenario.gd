extends RefCounted
## Rulare în fereastră (pasul T4): --resolution 1280x720 -- --scenario=pacts --lang=en|ro --shots=<folder> --tag=<t>
## Pactele: ecranul cu cele 3 cărți și cronometrul, reroll-ul pe opțiune (T7), alegerea cu clicul, pictogramele pactelor alese în lista de
## jucători și la inspecția unui rival, apoi un al doilea pact (3-2) cu „Inimă de Element”.

const Logic := preload("res://scripts/game_logic.gd")


static func _check(condition: bool, message: String, failures: Array[String]) -> void:
	if not condition:
		failures.append(message)


static func run(game: Node) -> void:
	var failures: Array[String] = []
	if not Logic.v1_active:
		push_error("PACTS cere --set=v1.")
		game.get_tree().quit(1)
		return
	game.args["timer"] = "0"
	await game._wait(1.5)
	var viewport: Rect2 = game.get_viewport().get_visible_rect()
	var state: Dictionary = game.state
	var view = game.pact_view
	# 2-1: oferta de la începutul partidei.
	state.round = Logic.stage_start(2)   # A5: în v1 2-1 e după etapa 1 (runda 4)
	state.opponent = Logic.round_opponent(state)
	_check(game.session.open_pact_if_due(), "2-1 deschide Pactele", failures)
	game._sync_pact()
	await game._wait(1.0)
	_check(view.active and state.phase == "pact", "ecranul Pactelor e deschis", failures)
	_check(view.cards_box.get_child_count() == 3, "trei cărți (%d)" % view.cards_box.get_child_count(), failures)
	_check(viewport.encloses(view.panel.get_global_rect()), "panoul încape în ecran", failures)
	_check(view.timer.text != "", "cronometrul se vede (%s)" % view.timer.text, failures)
	# T7: reroll pe fiecare opțiune, cu un buton sub fiecare carte.
	_check(not view.reroll_btn.visible and view.reroll_row.visible, "reroll-ul e pe opțiune (T7)", failures)
	_check(view.reroll_row.get_child_count() == 3, "trei butoane de reroll (%d)" % view.reroll_row.get_child_count(), failures)
	var first_options: Array = state.pact.offers[0].options.duplicate()
	await game._shot("1-offer")
	var second_btn: Button = view.reroll_row.get_child(1)
	_check(not second_btn.disabled, "reroll-ul opțiunii 2 e disponibil", failures)
	await game._click(second_btn.get_global_rect().get_center())
	await game._wait(0.6)
	var now_options: Array = state.pact.offers[0].options
	_check(now_options[0] == first_options[0] and now_options[2] == first_options[2] and not first_options.has(now_options[1]), "clicul a schimbat doar pactul 2", failures)
	_check(view.reroll_row.get_child_count() == 3 and (view.reroll_row.get_child(1) as Button).disabled and not (view.reroll_row.get_child(0) as Button).disabled, "doar butonul 2 s-a oprit", failures)
	await game._shot("2-reroll")
	# Alegerea cu un clic pe a doua carte.
	var chosen: String = state.pact.offers[0].options[1]
	var card: Control = view.cards_box.get_child(1)
	await game._click(card.get_global_rect().get_center())
	await game._wait(1.2)
	_check(state.pacts.size() == 1 and state.pacts[0].id == chosen, "clicul a ales pactul %s" % chosen, failures)
	_check(state.phase == "planning" and not view.active, "după alegere începe pregătirea", failures)
	var bots := 0
	for id in state.seats:
		bots += state.seats[id].get("pacts", []).size()
	_check(bots == state.seats.size(), "fiecare bot a ales un pact (%d)" % bots, failures)
	game._rebuild_players()
	await game._wait(0.6)
	var with_pacts: int = game.players_box.get_children().filter(func(r): return r.tooltip_text.contains("  • ")).size()   # L3: pactele sunt în sfatul rândului
	_check(with_pacts == state.seats.size() + 1, "sfatul fiecărui jucător arată pactele (%d)" % with_pacts, failures)
	await game._shot("3-chosen")
	# Inspecția unui rival: pactele lui apar ca pictograme.
	game._visit_player(1)
	await game._wait(1.2)
	_check(game.scout_pacts.visible and game.scout_pacts.get_child_count() >= 2, "inspecția arată pactele rivalului", failures)
	await game._shot("4-inspect")
	game._visit_player(0)
	await game._wait(0.8)
	# 3-2: „Inimă de Element” primește elementul tras la ofertare și îl numără cu +1.
	state.round = Logic.stage_start(3) + 1   # 3-2
	state.opponent = Logic.round_opponent(state)
	Logic.pact_open(state)
	state.pact.offers[0].options[0] = "inima_de_element"
	game._sync_pact()
	game.session.arm(20.0, Time.get_ticks_msec())
	await game._wait(1.0)
	_check(view.active and view.cards_box.get_child_count() == 3, "al doilea ecran de pacte (3-2)", failures)
	await game._shot("5-second-offer")
	await game._click((view.cards_box.get_child(0) as Control).get_global_rect().get_center())
	await game._wait(1.2)
	var heart: Dictionary = state.pacts.back()
	_check(heart.id == "inima_de_element" and heart.has("element"), "Inimă de Element a tras un element (%s)" % str(heart.get("element")), failures)
	_check(state.pacts.size() == 2, "jucătorul are două pacte", failures)
	await game._wait(0.6)
	await game._shot("6-two-pacts")
	# G6/L2: o grilă cu peste 12 obiecte derulează (3 rânduri) în loc să urce peste sinergii; sub ea, caseta cu cotele de XP.
	state.bag = ["ac", "scoica", "picatura", "cremene", "pana", "ac", "scoica", "picatura", "cremene", "pana", "ac", "scoica", "colt", "lama"]
	game.state = state
	game._refresh_ui()
	await game._wait(0.6)
	var inv: Control = game.inventory_panel
	var syn: Control = game.synergy_panel.root
	_check(inv.get_global_rect().size.y <= 3 * 40.0 + 14.0 + 1.0, "grila are cel mult 3 rânduri vizibile (%s)" % str(inv.get_global_rect()), failures)
	if syn.visible:
		_check(syn.get_global_rect().end.y <= inv.get_global_rect().position.y + 1.0, "sinergiile nu intră peste grila de obiecte", failures)
	_check(not game.xp_preview.visible or inv.get_global_rect().end.y <= game.xp_preview.get_global_rect().position.y + 1.0, "grila nu acoperă caseta XP", failures)
	await game._shot("7-inventar-lung")
	for failure in failures:
		push_error("PACTS %s" % failure)
	print("PACTS ", "OK" if failures.is_empty() else "FAIL")
	game.get_tree().quit(0 if failures.is_empty() else 1)
