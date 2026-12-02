extends RefCounted
## Rulare în fereastră (pasul C2): --resolution 1366x768 -- --scenario=companion_pick --settings=<fișier> --lang=en|ro --shots=<folder> --tag=<t> [--full]
## Ecranul de alegere cu cei 6 în previzualizare, apoi fiecare însoțitor în joc, la victorie și la înfrângere (fără `--full`: doar Străjera, Vulpița și Vestitorul
## la victorie și înfrângere). `--settings=` e obligatoriu: scenariul schimbă alegerea și nu trebuie să scrie în setările jucătorului.

const AvatarView := preload("res://scripts/avatar_view.gd")


static func _check(condition: bool, message: String, failures: Array[String]) -> void:
	if not condition:
		failures.append(message)


static func run(game: Node) -> void:
	var failures: Array[String] = []
	if not game.args.has("settings"):
		push_error("COMPANION_PICK cere --settings=<fișier>, ca să nu scrie în setările jucătorului.")
		game.get_tree().quit(1)
		return
	game.args["timer"] = "0"
	await game._wait(1.5)
	var avatar = game.avatar
	_check(avatar.kind == 0 and game.settings.avatar == 0, "implicit: Străjera", failures)
	_check(avatar._player != null and avatar._player.is_playing(), "însoțitorul rulează un clip", failures)

	# ecranul de alegere: din Setări, cu cei 6 în previzualizare animată
	game._toggle_settings()
	await game._wait(0.4)
	await game._shot("1-settings")
	game._open_companion_picker()
	await game._wait(1.4)
	_check(game.companion_panel.visible and not game.settings_panel.visible, "ecranul de alegere e deschis", failures)
	_check(game.companion_picker.cards.size() == 6, "șase cartonașe", failures)
	await game._shot("2-picker")
	game.companion_picker.chosen.emit(2)
	await game._wait(0.4)
	_check(game.settings.avatar == 2 and avatar.kind == 2, "alegerea s-a aplicat", failures)
	await game._shot("3-picker-chosen")
	game._close_companion_picker()
	game._toggle_settings()
	var cf := ConfigFile.new()
	_check(cf.load(game._settings_path()) == OK and String(cf.get_value("general", "avatar", "")) == "spuza", "alegerea e în settings.cfg ca id", failures)

	var full: bool = game.args.has("full")
	for i in AvatarView.KINDS.size():
		var id: String = AvatarView.KINDS[i].id
		game._set_avatar(i)
		await game._wait(2.3)
		await game._shot("4-ingame-%s" % id)
		if not full and not id in ["strajera", "spuza", "vestitor"]:
			continue
		var clips: Dictionary = AvatarView.catalog().companions[id].clips
		avatar.cheer()
		await game._wait(0.8)
		_check(avatar.current == "victory", "%s: victorie" % id, failures)
		if avatar._player != null:
			_check(avatar._player.current_animation == str(clips.victory.clip), "%s: clipul de victorie (%s)" % [id, avatar._player.current_animation], failures)
		await game._shot("5-victory-%s" % id)
		await game._wait(1.6)
		_check(avatar.current == "idle", "%s: înapoi la Idle" % id, failures)
		var hits0: int = avatar.hits_taken
		var src: Vector3 = avatar.position + Vector3(-1.5, 1.0, -6.0)
		avatar.take_defeat([src, src + Vector3(2, 0, 0)], 12, 88, true)
		await game._wait(1.7)
		_check(avatar.hits_taken - hits0 == 2, "%s: două lovituri (%d)" % [id, avatar.hits_taken - hits0], failures)
		await game._shot("6-defeat-%s" % id)
		await game._wait(2.4)
		_check(avatar.is_away(), "%s: a plecat" % id, failures)
		avatar.return_home()
		await game._wait(0.6)
		_check(avatar.visible and not avatar.is_away(), "%s: s-a întors" % id, failures)
	for f in failures:
		push_error("COMPANION_PICK %s" % f)
	if failures.is_empty():
		print("COMPANION_PICK OK")
	game.get_tree().quit(0 if failures.is_empty() else 1)
