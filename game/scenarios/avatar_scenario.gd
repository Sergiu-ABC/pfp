extends RefCounted
## Rulare în fereastră (pasul T5): --resolution 1280x720 -- --scenario=avatar --settings=<fișier> --lang=en|ro --shots=<folder> --tag=<t>
## Avatarul (alegere salvată, mutare cu clic dreapta, victorie, înfrângere cu proiectile și bară de PV) și seria lângă aur.
## `--settings=` e obligatoriu: scenariul schimbă avatarul și nu trebuie să scrie în setările jucătorului.

const Logic := preload("res://scripts/game_logic.gd")
const AvatarView := preload("res://scripts/avatar_view.gd")


static func _check(condition: bool, message: String, failures: Array[String]) -> void:
	if not condition:
		failures.append(message)


static func _strong_team() -> Array:
	var team: Array = []
	var lines := ["spinoc", "starcel", "zbarnel", "bursucel"]
	for i in lines.size():
		team.append({"unit": {"id": "strong%d" % i, "line": lines[i], "rank": 1, "item": null}, "slot": 2 + i})
	return team


static func _weak_team() -> Array:
	return [{"unit": {"id": "weak", "line": "spinoc", "rank": 0, "item": null}, "slot": 3}]


static func _field(game: Node, world: Vector3) -> Vector2:
	return game.camera.unproject_position(world)


static func run(game: Node) -> void:
	var failures: Array[String] = []
	if not game.args.has("settings"):
		push_error("AVATAR cere --settings=<fișier>, ca să nu scrie în setările jucătorului.")
		game.get_tree().quit(1)
		return
	game.args["timer"] = "0"
	await game._wait(1.5)
	var state: Dictionary = game.state
	var avatar = game.avatar
	_check(avatar != null and avatar.visible, "avatarul e pe tablă", failures)
	_check(Vector2(avatar.position.x, avatar.position.z).distance_to(Vector2(game.avatar_home().x, game.avatar_home().z)) < 0.01, "stă lângă bancă (%s)" % str(avatar.position), failures)
	_check(avatar.kind == 0 and game.settings.avatar == 0, "însoțitorul implicit e Străjera", failures)
	await game._shot("1-strajera")

	# Alegerea din Setări se salvează în settings.cfg și se reciește.
	game._toggle_settings()
	await game._wait(0.3)
	game._set_avatar(1)
	await game._wait(0.5)
	await game._shot("2-settings-fluierar")
	game._toggle_settings()
	var cf := ConfigFile.new()
	_check(cf.load(game._settings_path()) == OK and String(cf.get_value("general", "avatar", "")) == "fluierar", "alegerea e în settings.cfg", failures)
	await game._wait(1.6)

	# Clic dreapta pe un loc liber mută avatarul acolo.
	var spot := Vector3(5.4, 0, 7.2)
	var screen: Vector2 = _field(game, spot)
	await game._send_motion(screen)
	await game._send_button(screen, true, MOUSE_BUTTON_RIGHT)
	await game._send_button(screen, false, MOUSE_BUTTON_RIGHT)
	await game._wait(3.6)
	var moved: float = Vector2(avatar.position.x, avatar.position.z).distance_to(Vector2(spot.x, spot.z))
	_check(moved < 0.35, "clicul dreapta a mutat avatarul (distanță %.2f)" % moved, failures)
	await game._shot("3-moved")
	# Seria: simbolul, lungimea și aurul din runda următoare.
	state.streak = 3
	game._refresh_ui()
	game._rebuild_players()
	await game._wait(0.4)
	_check(game.streak_row.visible and game.streak_label.text == "3 · +%d" % Logic.streak_gold(3), "seria de victorii se vede (%s)" % game.streak_label.text, failures)
	_check(Logic.streak_gold(3) == 1 and Logic.streak_gold(4) == 2, "aurul din serie vine din streakBonuses", failures)
	await game._shot("4-streak-win")

	# Înfrângere: proiectile spre avatar, bara scade animat, avatarul pleacă.
	game.act_buy(0)
	game.act_buy(1)
	var slot := 0
	for u in state.bench.duplicate():
		if u != null:
			Logic.move(state, u.id, "board", slot)
			slot += 1
	game._sync_units(false)
	await game._wait(0.6)
	# Clic dreapta pe o unitate nu mută avatarul.
	var before_home: Vector3 = avatar.home
	var unit_view = game.views.values()[0]
	var unit_screen: Vector2 = game._screen_of(unit_view)
	await game._send_motion(unit_screen)
	await game._send_button(unit_screen, true, MOUSE_BUTTON_RIGHT)
	await game._send_button(unit_screen, false, MOUSE_BUTTON_RIGHT)
	await game._wait(0.4)
	_check(avatar.home == before_home, "clicul dreapta pe o unitate nu mută avatarul", failures)
	state.streak = -2
	var hp_before: int = state.players[0].hp
	var board_units: int = Logic.deployed(state).size()
	game.act_fight(_strong_team())
	game.act_skip()
	var survivors := 0
	for v in game.fighters.values():
		if v.side == "away" and not v.dead:
			survivors += 1
	_check(state.result.winner == "away", "adversarul a câștigat", failures)
	_check(survivors > 0, "au rămas unități ale adversarului (%d)" % survivors, failures)
	_check(avatar.hp_shown > avatar.hp_target, "bara pornește de la PV-ul de dinainte (%.0f → %.0f)" % [avatar.hp_shown, avatar.hp_target], failures)
	await game._wait(0.75)
	await game._shot("5-hit")
	await game._wait(3.6)
	_check(avatar.hits_taken == survivors, "fiecare unitate rămasă a lovit avatarul (%d din %d)" % [avatar.hits_taken, survivors], failures)
	_check(is_equal_approx(avatar.hp_shown, avatar.hp_target) and int(avatar.hp_target) == int(state.players[0].hp), "bara a ajuns la PV-ul real (%d)" % state.players[0].hp, failures)
	_check(int(state.players[0].hp) < hp_before and board_units > 0, "PV-ul jucătorului a scăzut (%d → %d)" % [hp_before, state.players[0].hp], failures)
	_check(avatar.departures == 1 and avatar.is_away(), "avatarul a plecat", failures)
	await game._shot("6-left")
	_check(game.streak_row.visible and game.streak_icon.streak <= -2, "seria de înfrângeri se vede (%s)" % game.streak_label.text, failures)
	game._rebuild_players()
	await game._wait(0.3)
	await game._shot("7-streak-loss")
	await game._click(game._center(game.btn_continue))
	await game._wait(1.2)
	_check(avatar.visible and not avatar.is_away(), "avatarul s-a întors în runda următoare", failures)
	_check(avatar.position.distance_to(avatar.home) < 0.05, "stă la locul ales", failures)

	# Victorie: avatarul sare.
	var jumps_before: int = avatar.jumps
	game.act_fight(_weak_team())
	game.act_skip()
	_check(state.result.winner == "home", "jucătorul a câștigat", failures)
	_check(avatar.jumps == jumps_before + 1, "avatarul a sărit de bucurie", failures)
	await game._wait(0.55)
	await game._shot("8-cheer")
	await game._wait(1.5)
	for failure in failures:
		push_error("AVATAR %s" % failure)
	print("AVATAR ", "OK" if failures.is_empty() else "FAIL")
	game.get_tree().quit(0 if failures.is_empty() else 1)
