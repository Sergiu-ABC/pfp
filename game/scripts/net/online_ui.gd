extends RefCounted
## Interfața online (pasul O3): panoul „Joacă online”, lobby-ul cu codul camerei și indicatorul de conexiune din partidă.
## Construiește nodurile pe interfața lui main.gd și conduce un NetSession până la începutul partidei, când îl dă lui main.
## Textele fixe se traduc singure (literal pe nod); cele asamblate trec prin tr().

const NetSession := preload("res://scripts/net/net_session.gd")
const Room := preload("res://scripts/net/room.gd")

var game: Node
var menu_panel: PanelContainer
var lobby_panel: PanelContainer
var nick_edit: LineEdit
var code_edit: LineEdit
var menu_status: Label
var btn_create: Button
var btn_join: Button
var lobby_code: Label
var lobby_info: Label
var lobby_rows: Array = []          # [{index, name, state}]
var btn_ready: Button
var btn_start: Button
var lobby_status: Label
var indicator: Label
var backdrop: ColorRect
var net: RefCounted                 # NetSession în curs de conectare sau în lobby
var _ready_value := false
var _last_lobby := {}


func setup(main: Node) -> void:
	game = main
	_build_menu()
	_build_lobby()
	_build_backdrop()
	indicator = main._label_node("", 12, main.MUTED)
	indicator.mouse_filter = Control.MOUSE_FILTER_IGNORE
	indicator.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	main._place_ctrl(indicator, Vector4(0.5, 0, 0.5, 0), Vector4(-230, 64, 230, 84))
	indicator.visible = false
	main.ui.add_child(indicator)


## Fundal opac sub meniul online și lobby: ecranele au fundal propriu și jocul local din spate nu se mai vede (G6).
func _build_backdrop() -> void:
	backdrop = ColorRect.new()
	backdrop.name = "OnlineBackdrop"
	backdrop.color = Color(0.035, 0.05, 0.075, 1.0)
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	backdrop.visible = false
	game.ui.add_child(backdrop)
	game.ui.move_child(backdrop, menu_panel.get_index())   # sub ambele panouri, peste tot restul interfeței
	menu_panel.visibility_changed.connect(_sync_backdrop)
	lobby_panel.visibility_changed.connect(_sync_backdrop)


func _sync_backdrop() -> void:
	backdrop.visible = menu_panel.visible or lobby_panel.visible


# ───────────────────────── panoul „Joacă online” ─────────────────────────

func _build_menu() -> void:
	menu_panel = game._panel(Vector4(0.5, 0.5, 0.5, 0.5), Vector4(-220, -190, 220, 190))
	menu_panel.add_theme_stylebox_override("panel", game._sb(Color(0.06, 0.08, 0.11, 0.97), Color(0.55, 0.66, 0.8), 2, 10))
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	menu_panel.add_child(box)
	box.add_child(game._label_node("Joacă online", 22, game.GOLD))
	box.add_child(game._label_node("Poreclă", 13, game.MUTED))
	nick_edit = LineEdit.new()
	nick_edit.max_length = 16
	nick_edit.custom_minimum_size = Vector2(380, 30)
	nick_edit.placeholder_text = "Poreclă"
	nick_edit.text_changed.connect(func(t: String): game.settings.nick = t; game._save_settings())
	box.add_child(nick_edit)
	box.add_child(game._label_node("Camere private de până la 8 jucători; locurile goale devin boți.", 12, game.MUTED))
	btn_create = game._button("Creează cameră", _create, 15)
	box.add_child(btn_create)
	var join_row := HBoxContainer.new()
	join_row.add_theme_constant_override("separation", 8)
	box.add_child(join_row)
	code_edit = LineEdit.new()
	code_edit.max_length = 6
	code_edit.placeholder_text = "COD"
	code_edit.custom_minimum_size = Vector2(150, 30)
	code_edit.text_changed.connect(func(t: String):
		var up := t.to_upper()
		if up != t:
			code_edit.text = up
			code_edit.caret_column = up.length())
	code_edit.text_submitted.connect(func(_t: String): _join())
	join_row.add_child(code_edit)
	btn_join = game._button("Intră cu cod", _join, 15)
	btn_join.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	join_row.add_child(btn_join)
	menu_status = game._label_node("", 13, game.MUTED)
	menu_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	menu_status.custom_minimum_size = Vector2(380, 36)
	box.add_child(menu_status)
	box.add_child(game._label_node("Adresa serverului se schimbă în Setări.", 11, game.MUTED))
	box.add_child(game._button("Închide", close_menu, 14))
	menu_panel.visible = false


func open_menu(message := "") -> void:
	nick_edit.text = String(game.settings.get("nick", ""))
	menu_status.text = message
	menu_status.add_theme_color_override("font_color", game.BAD if message != "" else game.MUTED)
	_set_busy(false)
	lobby_panel.visible = false
	menu_panel.visible = true
	code_edit.grab_focus()


func close_menu() -> void:
	menu_panel.visible = false
	game.get_viewport().gui_release_focus()
	if net != null and net.status != "playing":
		_abandon()


func _set_busy(busy: bool) -> void:
	btn_create.disabled = busy
	btn_join.disabled = busy


## Adresa din Setări, „gazdă” sau „gazdă:port”.
func server_address() -> Array:
	var text := String(game.settings.get("server", "127.0.0.1:24680")).strip_edges()
	var host := text
	var port := NetSession.DEFAULT_PORT
	var colon := text.rfind(":")
	if colon > 0 and text.substr(colon + 1).is_valid_int():
		host = text.substr(0, colon)
		port = int(text.substr(colon + 1))
	return [host if host != "" else "127.0.0.1", port]


func _begin(create: bool) -> void:
	var nick := nick_edit.text.strip_edges()
	if not Room.valid_nick(nick):
		_menu_error(tr("Poreclă invalidă: 1–16 caractere, litere, cifre, spațiu, - sau _."))
		return
	var code := code_edit.text.strip_edges().to_upper()
	if not create and code.length() != Room.CODE_LENGTH:
		_menu_error(tr("Codul are 6 caractere."))
		return
	game.settings.nick = nick
	game._save_settings()
	_abandon()
	net = NetSession.new()
	net.avatar = int(game.settings.get("avatar", 0))
	net.rejected.connect(func(reason: String): _menu_error(reason))
	net.error_received.connect(func(message: String): _on_error(message))
	net.lobby_changed.connect(_on_lobby)
	net.joined_room.connect(func(_c: String, _s: int): _show_lobby())
	net.started.connect(_on_started)
	net.ended.connect(_on_ended.bind(net))
	var address := server_address()
	menu_status.text = tr("Se conectează la %s:%d…") % [address[0], address[1]]
	menu_status.add_theme_color_override("font_color", game.MUTED)
	_set_busy(true)
	net.open(address[0], address[1], nick, net.create_room if create else net.join_room.bind(code))


func _create() -> void:
	_begin(true)


func _join() -> void:
	_begin(false)


func _menu_error(message: String) -> void:
	menu_status.text = message
	menu_status.add_theme_color_override("font_color", game.BAD)
	_set_busy(false)
	if lobby_panel.visible:
		lobby_panel.visible = false
		menu_panel.visible = true


## Erori ale serverului (cod greșit, cameră plină…): în lobby se arată acolo, altfel în panoul de meniu.
func _on_error(message: String) -> void:
	if lobby_panel.visible:
		lobby_status.text = message
	else:
		_menu_error(message)
		if net != null and net.status != "lobby":
			_abandon()


## Renunță la conexiunea pornită din panou (nu la cea predată jocului).
func _abandon() -> void:
	if net != null:
		var old: RefCounted = net
		net = null
		if old.status != "closed":
			old.leave()


# ───────────────────────── lobby ─────────────────────────

func _build_lobby() -> void:
	lobby_panel = game._panel(Vector4(0.5, 0.5, 0.5, 0.5), Vector4(-270, -270, 270, 270))
	lobby_panel.add_theme_stylebox_override("panel", game._sb(Color(0.06, 0.08, 0.11, 0.97), Color(0.55, 0.66, 0.8), 2, 10))
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	lobby_panel.add_child(box)
	var head: Label = game._label_node("Cameră privată", 14, game.MUTED)
	head.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(head)
	lobby_code = game._label_node("······", 60, game.GOLD)
	lobby_code.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(lobby_code)
	var copy: Button = game._button("Copiază codul", _copy_code, 14)
	copy.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	box.add_child(copy)
	lobby_info = game._label_node("Trimite codul prietenilor. Locurile goale devin boți la start.", 12, game.MUTED)
	lobby_info.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(lobby_info)
	var grid := VBoxContainer.new()
	grid.add_theme_constant_override("separation", 3)
	box.add_child(grid)
	for i in Room.capacity():
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		var idx: Label = game._label_node("%d" % (i + 1), 14, game.MUTED)
		idx.custom_minimum_size.x = 22
		var name_label: Label = game._label_node("", 15)
		name_label.custom_minimum_size.x = 260
		var state_label: Label = game._label_node("", 13, game.MUTED)
		state_label.custom_minimum_size.x = 170
		row.add_child(idx)
		row.add_child(name_label)
		row.add_child(state_label)
		grid.add_child(row)
		lobby_rows.append({"name": name_label, "state": state_label})
	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 8)
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_child(buttons)
	btn_ready = game._button("Gata", _toggle_ready, 16)
	btn_ready.custom_minimum_size = Vector2(120, 40)
	buttons.add_child(btn_ready)
	btn_start = game._button("Pornește", func(): if net != null: net.start_game(), 16)
	btn_start.custom_minimum_size = Vector2(120, 40)
	buttons.add_child(btn_start)
	buttons.add_child(game._button("Părăsește camera", _leave_lobby, 14))
	lobby_status = game._label_node("", 13, game.BAD)
	lobby_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(lobby_status)
	lobby_panel.visible = false


func _show_lobby() -> void:
	menu_panel.visible = false
	lobby_panel.visible = true
	_ready_value = false
	lobby_status.text = ""
	if net != null:
		lobby_code.text = net.code
	_refresh_lobby()


func _on_lobby(info: Dictionary) -> void:
	_last_lobby = info
	_refresh_lobby()


func _refresh_lobby() -> void:
	if net == null or _last_lobby.is_empty():
		return
	lobby_code.text = String(_last_lobby.code)
	var seats: Array = _last_lobby.seats
	var humans := 0
	for i in lobby_rows.size():
		var s: Dictionary = seats[i]
		var name_label: Label = lobby_rows[i].name
		var state_label: Label = lobby_rows[i].state
		match String(s.kind):
			"human":
				humans += 1
				name_label.text = tr("%s (tu)") % s.nick if i == net.seat else String(s.nick)
				name_label.add_theme_color_override("font_color", game.GOLD if i == net.seat else game.TEXT)
				if not bool(s.connected):
					state_label.text = tr("deconectat")
					state_label.add_theme_color_override("font_color", game.BAD)
				else:
					state_label.text = tr("om · gata") if bool(s.ready) else tr("om")
					state_label.add_theme_color_override("font_color", game.GOOD if bool(s.ready) else game.MUTED)
			"bot":
				name_label.text = tr("Bot automat")
				name_label.add_theme_color_override("font_color", game.MUTED)
				state_label.text = tr("automat")
				state_label.add_theme_color_override("font_color", game.MUTED)
			_:
				name_label.text = tr("— loc liber —")
				name_label.add_theme_color_override("font_color", game.MUTED)
				state_label.text = tr("gol · bot la start")
				state_label.add_theme_color_override("font_color", game.MUTED)
	var mine: Dictionary = seats[net.seat] if net.seat >= 0 and net.seat < seats.size() else {}
	_ready_value = bool(mine.get("ready", false))
	btn_ready.text = tr("Nu sunt gata") if _ready_value else tr("Gata")
	btn_start.visible = net.seat == 0
	lobby_info.text = tr("Trimite codul prietenilor. Locurile goale devin boți la start.") if humans < lobby_rows.size() \
		else tr("Camera e plină.")


func _toggle_ready() -> void:
	if net != null:
		net.set_ready(not _ready_value)


func _copy_code() -> void:
	if net != null:
		DisplayServer.clipboard_set(net.code)
		lobby_status.text = tr("Cod copiat.")
		lobby_status.add_theme_color_override("font_color", game.GOOD)


func _leave_lobby() -> void:
	_abandon()
	lobby_panel.visible = false
	_last_lobby = {}
	open_menu()


# ───────────────────────── partida ─────────────────────────

func _on_started() -> void:
	menu_panel.visible = false
	lobby_panel.visible = false
	var started: RefCounted = net
	net = null
	game.attach_online(started)
	indicator.visible = true


func _on_ended(reason: String, source: RefCounted) -> void:
	if source == net:   # încă în panou sau în lobby: înapoi la meniu, cu motivul
		net = null
		lobby_panel.visible = false
		menu_panel.visible = true
		_menu_error(reason if reason != "" else tr("Conexiunea s-a închis."))
	elif game.session == source:   # în partidă: înapoi la jocul local
		indicator.visible = false
		game.detach_online(reason)


## Indicatorul din partidă: ping sau reconectare, în fiecare cadru.
func refresh_indicator() -> void:
	var s = game.session
	if s == null or not s.is_online():
		indicator.visible = false
		return
	indicator.visible = true
	if s.status == "reconnecting":
		indicator.text = tr("Conexiune pierdută · reîncerc (%d s)") % ceili(s.reconnect_left_ms / 1000.0)
		indicator.add_theme_color_override("font_color", game.BAD)
	else:
		var ping := "%d ms" % s.rtt_ms if s.rtt_ms >= 0 else "…"
		indicator.text = tr("Online · cameră %s · ping %s") % [s.code, ping]
		var color: Color = game.GOOD if s.rtt_ms < 120 else (game.GOLD if s.rtt_ms < 250 else game.BAD)
		indicator.add_theme_color_override("font_color", color if s.rtt_ms >= 0 else game.MUTED)
