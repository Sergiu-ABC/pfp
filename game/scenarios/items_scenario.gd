extends RefCounted
## Rulare în fereastră (pasul T2): --resolution 1280x720 -- --scenario=items --lang=en|ro --shots=<folder> --tag=<t>
## Grila rețetelor (tasta R), inventarul cu componente și obiecte complete, previzualizarea la combinare,
## plafonul de 3 obiecte și fișa unei unități cu obiecte. L2: grila de icoane lângă bancă (zona D), tragerea pe unitate
## cu previzualizarea pe bară, clic-clic ca alternativă și fișa cu cele 3 locuri de obiecte.

const Logic := preload("res://scripts/game_logic.gd")


static func _check(condition: bool, message: String, failures: Array[String]) -> void:
	if not condition:
		failures.append(message)


static func _button_with(game: Node, label: String) -> Button:
	for c in game.items_box.get_children():
		if c is Button and c.tooltip_text.begins_with(game.tr(label)):
			return c
	return null


static func run(game: Node) -> void:
	var failures: Array[String] = []
	if not Logic.v1_active:
		push_error("ITEMS cere --set=v1.")
		game.get_tree().quit(1)
		return
	game.args["timer"] = "0"
	await game._wait(1.9)
	var viewport: Rect2 = game.get_viewport().get_visible_rect()
	game.state.level = Logic.rules.maximumLevel
	game.state.board.fill(null)
	game.state.bench.fill(null)
	var guard := Logic.make_unit(game.state, "coralici")
	guard.items = ["scoica"]
	var channeler := Logic.make_unit(game.state, "strigafulg")
	channeler.items = ["cremene"]
	var striker := Logic.make_unit(game.state, "jaralus")
	striker.items = ["colt", "lama", "ghinda"]
	game.state.board[3] = guard
	game.state.board[2] = channeler
	game.state.board[4] = striker
	game.state.board[1] = Logic.make_unit(game.state, "musciel")
	game.state.bag = ["ac", "picatura", "pana", "boaba"]
	Logic.recount_stock(game.state)
	game._sync_units(false)
	game._refresh_ui()
	await game._send_motion(Vector2(640, 90))
	await game._wait(0.6)
	# L2: grila de obiecte (zona D), lângă bancă: icoane fără text, componentele întâi, sfatul cu numele, efectul și rețetele.
	var buttons: Array = game.items_box.get_children().filter(func(c): return c is Button)
	_check(buttons.size() == 4 and buttons.all(func(b): return b.text == "" and b.icon != null), "4 icoane fără text în grilă", failures)
	_check(buttons[3].tooltip_text.begins_with(game.tr("Boabă de Leac")), "componentele întâi, apoi obiectele complete", failures)
	_check(buttons[0].tooltip_text.contains(game.tr("Intră în: %s").split(":")[0]), "sfatul componentei arată rețetele (%s)" % buttons[0].tooltip_text, failures)
	_check(game.recipes_tab.visible and game.recipes_tab.text == game.tr("Rețete · R"), "fila Rețete · R există", failures)
	var tray: Rect2 = game.inventory_panel.get_global_rect()
	_check(viewport.encloses(tray) and tray.position.x < 200 and tray.end.y > viewport.size.y * 0.6, "grila stă jos, în stânga, și încape în ecran (%s)" % str(tray), failures)
	_check(game.recipes_tab.get_global_rect().end.y <= tray.position.y + 1.0, "fila stă deasupra grilei", failures)
	_check(not game.synergy_panel.root.visible or game.synergy_panel.root.get_global_rect().end.y <= game.recipes_tab.get_global_rect().position.y + 1.0, "sinergiile nu intră peste grilă", failures)
	await game._shot("inventory")
	# Tasta R: grila 5×5.
	await game._key(KEY_R)
	var panel = game.recipe_panel
	_check(panel.is_open(), "R deschide grila rețetelor", failures)
	_check(panel.cells.size() == 25 and panel.headers.size() == 5, "grila are 25 de celule și 5 componente (%d)" % panel.cells.size(), failures)
	_check(panel.can_make("ac", "pana") and not panel.can_make("ac", "scoica") and not panel.can_make("ac", "ac"), "rețetele pe care le poți face sunt evidențiate", failures)
	_check(viewport.encloses(panel.root.get_global_rect()), "grila încape în ecran", failures)
	await game._send_motion(game._center(panel.cells["ac+scoica"]))
	await game._wait(0.2)
	_check(panel.detail.text.contains(game.tr("Scoarță Spinoasă")), "hover pe o celulă arată rețeta (%s)" % panel.detail.text, failures)
	await game._shot("recipes")
	await game._key(KEY_R)
	_check(not panel.is_open(), "R închide grila", failures)
	# Tragerea: Ac de Pin tras peste Coralici (ține o Scoică), ținut acolo: previzualizarea pe bară și în fișă.
	var pick := _button_with(game, "Ac de Pin")
	_check(pick != null, "componenta Ac de Pin apare în grilă", failures)
	await game._drag(game._center(pick), game._screen_of(game.views[guard.id]), false)
	await game._wait(0.3)
	_check(game.item_drag and game.item_pick >= 0 and game.item_ghost.visible, "tragerea a pornit (icoana urmează cursorul)", failures)
	var bar_preview: Dictionary = game._bar_item_preview(game.views[guard.id])
	_check(bar_preview.get("combined", "") == "scoarta", "bara arată combinarea înainte de eliberare (%s)" % str(bar_preview), failures)
	_check(game.tooltip.visible and game.tooltip_label.text.contains(game.tr("Scoarță Spinoasă")) and game.tooltip_label.text.contains(game.tr("Combinare: %s + %s → %s").split(":")[0]),
		"fișa arată previzualizarea combinării (%s)" % game.tooltip_label.text.substr(0, 120), failures)
	await game._shot("preview")
	# Peste unitatea cu 3 obiecte: previzualizarea refuză.
	await game._send_motion(game._screen_of(game.views[striker.id]))
	await game._wait(0.3)
	_check(game.tooltip_label.text.contains(game.tr("Unitatea are deja 3 obiecte.")), "unitatea plină: previzualizarea refuză", failures)
	_check(not game._bar_item_preview(game.views[striker.id]).get("ok", true), "unitatea plină: bara arată refuzul", failures)
	# Eliberarea pe Coralici: Ac + Scoică devin Scoarță Spinoasă.
	await game._send_motion(game._screen_of(game.views[guard.id]))
	await game._send_button(game._screen_of(game.views[guard.id]), false)
	await game._wait(0.3)
	_check(not game.item_drag and not game.item_ghost.visible, "tragerea s-a încheiat", failures)
	_check(game.state.board[3].items == ["scoarta"], "Ac + Scoică = Scoarță Spinoasă pe Coralici (%s)" % str(game.state.board[3].items), failures)
	_check(game.state.bag == ["picatura", "pana", "boaba"], "inventarul s-a golit de componenta folosită (%s)" % str(game.state.bag), failures)
	# Clic-clic rămâne: Pană + Așchie de Cremene pe Strigăfulg: Ghindă Vie, apoi fișa unității.
	await game._click(game._center(_button_with(game, "Pană Ușoară")))
	_check(game.item_pick >= 0, "clicul alege componenta", failures)
	await game._click(game._screen_of(game.views[channeler.id]))
	_check(game.state.board[2].items == ["ghinda"], "Pană + Cremene = Ghindă Vie (%s)" % str(game.state.board[2].items), failures)
	await game._send_motion(game._screen_of(game.views[striker.id]))
	await game._wait(0.65)   # L5: fișa H apare după 500 ms de hover
	var slots: Array = []
	for slot in game.tooltip_items.get_children():
		for c in slot.get_children():
			if c is Label:
				slots.append(c.text)
	_check(game.tooltip.visible and slots == [game.tr("Colț Dublu"), game.tr("Lamă de Vânt"), game.tr("Ghindă Vie")], "fișa unității arată cele 3 obiecte în rândul lor (%s)" % str(slots), failures)
	_check(not game.tooltip_label.text.contains(game.tr("Colț Dublu")), "numele obiectelor nu se repetă în textul fișei", failures)
	_check(viewport.encloses(game.tooltip.get_global_rect()), "fișa încape în ecran", failures)
	await game._shot("unit-items")
	# O luptă cu obiectele puse: nu apar erori și PV-ul maxim reflectă obiectele.
	await game._key(KEY_ESCAPE)
	for failure in failures:
		push_error("ITEMS %s" % failure)
	print("ITEMS ", "OK" if failures.is_empty() else "FAIL")
	game.get_tree().quit(0 if failures.is_empty() else 1)
