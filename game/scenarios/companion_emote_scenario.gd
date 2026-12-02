extends RefCounted
## Rulare în fereastră (pasul C4): --resolution 1366x768 -- --scenario=companion_emote --settings=<fișier> --lang=en|ro --shots=<folder> --tag=<t> [--full]
## Emoțiile pe taste (Z salut, X dans, C supărare) cu timp de așteptare, reacția la evoluția unei unități și ajutorul cu tastele.

const AvatarView := preload("res://scripts/avatar_view.gd")
const Logic := preload("res://scripts/game_logic.gd")


static func _check(condition: bool, message: String, failures: Array[String]) -> void:
	if not condition:
		failures.append(message)


static func run(game: Node) -> void:
	var failures: Array[String] = []
	if not game.args.has("settings"):
		push_error("COMPANION_EMOTE cere --settings=<fișier>.")
		game.get_tree().quit(1)
		return
	game.args["timer"] = "0"
	await game._wait(1.5)
	var avatar = game.avatar
	var ids: Array = [0, 2, 5] if not game.args.has("full") else [0, 1, 2, 3, 4, 5]
	for i in ids:
		var id: String = AvatarView.KINDS[i].id
		game._set_avatar(i)
		await game._wait(2.4)
		game.emote_ready_t = 0.0
		var before: int = avatar.emotes_played
		await game._key(KEY_Z)
		await game._wait(0.5)
		_check(avatar.mode == "emote" and avatar.emote_id == "greet", "%s: Z = salut (%s)" % [id, avatar.mode], failures)
		await game._shot("1-greet-%s" % id)
		await game._key(KEY_X)   # în timpul așteptării: nu face nimic
		_check(avatar.emote_id == "greet" and avatar.emotes_played == before + 1, "%s: X în timpul salutului e ignorat" % id, failures)
		await game._wait(2.2)
		await game._key(KEY_X)
		await game._wait(0.9)
		_check(avatar.mode == "emote" and avatar.emote_id == "dance", "%s: X = dans (%s)" % [id, avatar.mode], failures)
		await game._shot("2-dance-%s" % id)
		await game._wait(3.4)
		await game._key(KEY_C)
		await game._wait(0.5)
		_check(avatar.mode == "emote" and avatar.emote_id == "anger", "%s: C = supărare (%s)" % [id, avatar.mode], failures)
		await game._shot("3-anger-%s" % id)
		await game._wait(1.8)
		_check(avatar.mode == "idle", "%s: înapoi la odihnă" % id, failures)

	# evoluția unei unități: reacția automată (săritura)
	game._set_avatar(0)
	await game._wait(2.6)
	var state: Dictionary = game.state
	state.gold = 50
	var line: String = Logic.lines[0]
	for slot in state.shop.size():
		state.shop[slot] = line
	var plays: int = avatar.emotes_played
	for slot in 3:
		game.act_buy(slot)
		await game._wait(0.2)
	await game._wait(0.3)
	_check(game.evolutions > 0, "o unitate a evoluat", failures)
	_check(avatar.emotes_played > plays and avatar.emote_id == "jump", "evoluția: însoțitorul sare (%s)" % avatar.emote_id, failures)
	await game._shot("4-evolve-jump")
	await game._wait(1.5)

	# ajutorul arată tastele
	game._toggle_help()
	await game._wait(0.4)
	await game._shot("5-help-keys")
	game._toggle_help()
	for f in failures:
		push_error("COMPANION_EMOTE %s" % f)
	if failures.is_empty():
		print("COMPANION_EMOTE OK")
	game.get_tree().quit(0 if failures.is_empty() else 1)
