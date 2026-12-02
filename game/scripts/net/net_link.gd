extends Node
## Nodul `Net` al clientului (pasul O3). Trebuie să stea la /root/Net și să declare aceleași două funcții `@rpc`
## ca serverul (server.gd): `net_msg` (canalul 0, sigur) și `net_fast` (canalul 1, nesigur, doar ping/pong).
## Nu știe nimic despre joc: dă mesajele sesiunii și îi cere să-și facă treburile în fiecare cadru.

var session   # NetSession


func _init() -> void:
	name = "Net"


@rpc("any_peer", "call_remote", "reliable", 0)
func net_msg(type: String, data: Dictionary) -> void:
	if session != null:
		session.on_message(type, data)


@rpc("any_peer", "call_remote", "unreliable", 1)
func net_fast(type: String, data: Dictionary) -> void:
	if session != null:
		session.on_message(type, data)


func _process(_delta: float) -> void:
	if session != null:
		session.pump(Time.get_ticks_msec())
