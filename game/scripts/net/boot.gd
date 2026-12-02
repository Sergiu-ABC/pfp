extends Node
## Scena de pornire (pasul O2). Cu `-- --server` pornește serverul online fără scena 3D; altfel încarcă jocul.

const Server := preload("res://scripts/net/server.gd")
const Logic := preload("res://scripts/game_logic.gd")


func _ready() -> void:
	var args := {}
	for a in OS.get_cmdline_user_args():
		var kv := a.trim_prefix("--").split("=", true, 1)
		args[kv[0]] = kv[1] if kv.size() > 1 else "1"
	if not args.has("server"):
		get_tree().change_scene_to_file.call_deferred("res://scenes/main.tscn")
		return
	Engine.max_fps = 30   # fără ecran, bucla n-are de ce să ruleze mai des
	# Datele se încarcă o singură dată: profilul v1, ca în joc, dacă nu se cere `--set=expanded|classic`.
	var profile := String(args.get("set", "v1"))
	Logic.load_data("res://data/rules.json", "res://data/economy.json", true, profile == "expanded", profile == "v1")
	_start_server.call_deferred(args)


## Nodul `Net` stă direct sub rădăcină (/root/Net): clientul trebuie să aibă aceeași cale pentru RPC.
func _start_server(args: Dictionary) -> void:
	var server := Server.new()
	get_tree().root.add_child(server)
	if not server.start_listening(args):
		get_tree().quit(1)
