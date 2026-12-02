extends RefCounted
## Interfața Târgului (pasul T3, profilul v1). Camera trece pe un cerc așezat în mijlocul tablei, pe care stau
## unitățile din oferta comună; ele se rotesc încet. În fereastra ta alegi cu un clic (sau cu tastele 1–9). Un panou arată
## ordinea alegerilor și cronometrul, iar lângă fiecare unitate stă costul și componenta ei. La sfârșit camera revine,
## cu o tranziție scurtă, la tablă. Doar citește starea (`state.market`); alegerea trece prin `main.act_market_pick`.

const Logic := preload("res://scripts/game_logic.gd")
const AvatarView := preload("res://scripts/avatar_view.gd")
const WalkArea := preload("res://scripts/walk_area.gd")

const RING_R := 3.6            # raza cercului pe care stau unitățile
const SPIN := 0.28             # radiani pe secundă
const RIM_R := 5.9              # C5: însoțitorii stau în jurul inelului, pe iarbă
const WALK_IN := RING_R + STAND_R + 0.05   # A3: plimbarea liberă la Târg: inelul dintre unități și margine
const WALK_OUT := 7.4
const STAND_R := 0.95          # cât în afara unității se oprește însoțitorul
const ARRIVE := 0.7            # distanța la care a „ajuns” la unitate
const TAKE_MAX_MS := 1500.0    # cel mult cât așteptăm un însoțitor înainte să ia unitatea oricum
const CAM_MS := 750.0          # tranziția camerei (și înainte, și înapoi)
const PANEL_BG := Color(0.065, 0.085, 0.115, 0.93)
const PANEL_LINE := Color(0.2, 0.26, 0.34)
const GOLD := Color(1.0, 0.81, 0.36)
const GOOD := Color(0.46, 0.9, 0.56)
const MUTED := Color(0.62, 0.68, 0.76)
const TEXT := Color(0.93, 0.95, 0.98)

var main: Node3D
var active := false
var hover_index := -1
var offers: Array = []            # {view, label, line, comp, angle, taken}
var panel: PanelContainer
var title: Label
var status: Label
var chips: GridContainer
var detail: PanelContainer
var detail_label: Label
var labels_root: Control
var ring_nodes: Array = []
var _angle := 0.0
var _last_ms := 0.0
var _cam: Dictionary = {}         # tranziția camerei: {t0, from, to}
var _sig := ""
var _round := -1
var companions := {}              # C5: id jucător → însoțitorul rivalului (AvatarView), cât ține Târgul
var pending := -1                 # unitatea spre care aleargă însoțitorul meu, încă nealeasă
var _saved_step := Callable()
var _saved_rest := PI
var _saved_ground := Callable()
var _my_spot := Vector3.ZERO     # A3: locul meu de pe inel (cel de pe margine sau unde m-am plimbat)


func build(game: Node3D) -> void:
	main = game
	var base := CylinderMesh.new()
	base.top_radius = RING_R + 1.35
	base.bottom_radius = RING_R + 1.5
	base.height = 0.2
	base.radial_segments = 48
	var inner := CylinderMesh.new()
	inner.top_radius = RING_R + 1.05
	inner.bottom_radius = RING_R + 1.05
	inner.height = 0.22
	inner.radial_segments = 48
	var rim := CylinderMesh.new()
	rim.top_radius = RING_R + 1.5
	rim.bottom_radius = RING_R + 1.55
	rim.height = 0.1
	rim.radial_segments = 48
	ring_nodes.append(main._mesh(rim, main._mat(Color(0.82, 0.62, 0.22)), Vector3(0, 0.0, 0)))
	ring_nodes.append(main._mesh(base, main._mat(Color8(0x2a, 0x25, 0x22)), Vector3(0, 0.03, 0)))
	ring_nodes.append(main._mesh(inner, main._mat(Color8(0x36, 0x2f, 0x2a)), Vector3(0, 0.04, 0)))
	for n in ring_nodes:
		n.visible = false
	labels_root = Control.new()
	labels_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	labels_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	main.ui.add_child(labels_root)
	panel = PanelContainer.new()
	panel.name = "MarketPanel"
	panel.add_theme_stylebox_override("panel", _box(PANEL_BG, PANEL_LINE, 1, 6))
	panel.anchor_left = 0.5
	panel.anchor_right = 0.5
	panel.anchor_top = 0.0
	panel.anchor_bottom = 0.0
	panel.offset_left = -300   # L3: 600 lățime, sub bara de sus (A), în locul notificărilor
	panel.offset_right = 300
	panel.offset_top = 56
	panel.offset_bottom = 56
	panel.grow_vertical = Control.GROW_DIRECTION_END
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.visible = false
	main.ui.add_child(panel)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 4)
	panel.add_child(col)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 14)
	col.add_child(head)
	title = _label("", 18, GOLD)
	head.add_child(title)
	status = _label("", 15, TEXT)
	status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	status.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	head.add_child(status)
	chips = GridContainer.new()
	chips.columns = 5
	chips.add_theme_constant_override("h_separation", 4)
	chips.add_theme_constant_override("v_separation", 4)
	col.add_child(chips)
	detail = PanelContainer.new()
	detail.name = "MarketDetail"
	detail.add_theme_stylebox_override("panel", _box(PANEL_BG, PANEL_LINE, 1, 6))
	detail.anchor_left = 0.5
	detail.anchor_right = 0.5
	detail.anchor_top = 1.0
	detail.anchor_bottom = 1.0
	detail.offset_left = -300
	detail.offset_right = 300
	detail.offset_top = -92
	detail.offset_bottom = -14
	detail.mouse_filter = Control.MOUSE_FILTER_IGNORE
	detail.visible = false
	main.ui.add_child(detail)
	detail_label = _label("", 15, TEXT)
	detail_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	detail.add_child(detail_label)


func _box(bg: Color, border: Color, width := 1, radius := 6) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(width)
	s.set_corner_radius_all(radius)
	s.content_margin_left = 8
	s.content_margin_right = 8
	s.content_margin_top = 4
	s.content_margin_bottom = 4
	return s


func _label(text: String, size := 14, color := TEXT) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


# ───────────────────────── cadrarea camerei ─────────────────────────

## Zona de ecran în care trebuie să încapă cercul (sub panoul cu ordinea, fără magazinul de jos).
func safe_rect(vp: Vector2) -> Rect2:
	return Rect2(Vector2(184, 178), vp - Vector2(184 + 184, 178 + 16))   # L3: sub panoul ordinii (2 rânduri, până la y ≈ 152) și etichetele din spate, fără HUD, între C și E


## Punctele care trebuie să se vadă: marginea cercului și capul unei unități din spate.
func frame_points() -> Array:
	var pts: Array = []
	for i in 12:
		var a := TAU * i / 12.0
		pts.append(Vector3(cos(a), 0.0, sin(a)) * (RING_R + 1.5))
	pts.append(Vector3(0, 3.7, -RING_R))   # capul unei unități din spate, cu eticheta ei
	for slot in 8:
		pts.append(_rim_pos(slot) + Vector3(0, 1.4, 0))   # C5: însoțitorii de pe margine
	return pts


func _pose() -> Dictionary:
	return {"xf": main.camera.transform, "h": main.camera.h_offset, "v": main.camera.v_offset}


func _apply_pose(p: Dictionary) -> void:
	main.camera.transform = p.xf
	main.camera.h_offset = p.h
	main.camera.v_offset = p.v


## Pornește tranziția către pozița camerei pe care o calculează `_fit_camera` în starea curentă (`active`).
func _move_camera(instant := false) -> void:
	var from := _pose()
	main._fit_camera()
	var to := _pose()
	_apply_pose(from)
	if instant:
		_apply_pose(to)
		_cam = {}
		return
	_cam = {"t0": Time.get_ticks_msec(), "from": from, "to": to}


# ───────────────────────── intrare, ieșire, sincronizare ─────────────────────────

## Potrivește interfața cu faza din stare: intră în Târg sau iese din el. Întoarce "entered", "left" sau "".
func sync(instant := false) -> String:
	var open: bool = main.state.phase == "market" and main.state.get("market") != null
	if open and not active:
		_enter(instant)
		return "entered"
	if not open and active:
		_leave(instant)
		return "left"
	return ""


func _enter(instant: bool) -> void:
	active = true
	_round = int(main.state.market.round)
	for v in main.views.values():
		v.root.visible = false
	for n in ring_nodes:
		n.visible = true
	panel.visible = true
	detail.visible = true
	_build_offers()
	_enter_companions()
	main.cam_push()   # A2: Târgul pornește de la cadrul lui, cu zoomul resetat
	_move_camera(instant)
	_sig = ""
	_refresh_panel()


func _leave(instant: bool) -> void:
	active = false
	for o in offers:
		_free_offer(o)
	offers.clear()
	for n in ring_nodes:
		n.visible = false
	panel.visible = false
	detail.visible = false
	hover_index = -1
	_leave_companions()
	main._sync_units(false)   # unitățile noi din bancă
	for v in main.views.values():
		v.root.visible = true
	main.cam_pop()   # A2: înapoi la zoomul ales pe tablă
	_move_camera(instant)


## Partidă nouă sau schimbarea sesiunii: totul dispare imediat, camera revine la tablă.
func reset() -> void:
	for o in offers:
		if o.view != null:
			o.view.root.queue_free()
		if o.label != null:
			o.label.queue_free()
	offers.clear()
	var was := active
	active = false
	for n in ring_nodes:
		n.visible = false
	panel.visible = false
	detail.visible = false
	_cam = {}
	hover_index = -1
	main.cam_saved = null
	main.cam_reset(true)
	if was:
		_leave_companions()
		main._fit_camera()


func _free_offer(o: Dictionary) -> void:
	if o.view != null:
		main.add_tween(o.view, {"kind": "fade", "dur": 260.0, "free": true})
		main.leaving.append(o.view)
		o.view = null
	if o.label != null:
		o.label.queue_free()
		o.label = null


func _build_offers() -> void:
	for o in offers:
		_free_offer(o)
	offers.clear()
	var list: Array = main.state.market.offers
	for i in list.size():
		var d: Dictionary = list[i]
		var key: String = Logic.species[d.line].forms[0]
		var a := TAU * i / float(list.size())
		var v: Dictionary = main._spawn_view(key, "home", _ring_pos(a))
		v.zone = "market"
		v.slot = i
		main.add_tween(v, {"kind": "drop", "dur": 420.0}, 90.0 * i)
		var panel_label := PanelContainer.new()
		panel_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var text := _label("", 13, TEXT)
		text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		panel_label.add_child(text)
		labels_root.add_child(panel_label)
		offers.append({"view": v, "label": panel_label, "text": text, "angle": a, "taken": false})
	_refresh_labels()


func _ring_pos(a: float) -> Vector3:
	return Vector3(cos(a + _angle), 0.0, sin(a + _angle)) * RING_R + Vector3(0, 0.12, 0)


# ───────────────────────── cadru ─────────────────────────

func process(now: float) -> void:
	if not _cam.is_empty():
		var k := clampf((now - float(_cam.t0)) / CAM_MS, 0.0, 1.0)
		var e: float = main._ease(k)
		main.camera.transform = _cam.from.xf.interpolate_with(_cam.to.xf, e)
		main.camera.h_offset = lerpf(_cam.from.h, _cam.to.h, e)
		main.camera.v_offset = lerpf(_cam.from.v, _cam.to.v, e)
		if k >= 1.0:
			_cam = {}
	if not active:
		return
	if _last_ms > 0.0:
		_angle += SPIN * (now - _last_ms) / 1000.0
	_last_ms = now
	var m = main.state.get("market")
	if m == null:
		return
	if m.offers.size() != offers.size():
		_build_offers()
	for i in offers.size():
		var o: Dictionary = offers[i]
		var d: Dictionary = m.offers[i]
		var by := int(d.by)
		if by >= 0 and not o.taken:
			_take_step(o, by, now)
		if o.view != null:
			var a: float = o.angle + _angle
			var dir := Vector3(cos(a), 0, sin(a))
			o.view.root.position = dir * RING_R + Vector3(0, 0.12, 0)
			o.view.root.rotation.y = atan2(dir.x, dir.z)
			o.view.home_pos = o.view.root.position
			main._animate(o.view, now)
	_update_pending(now)
	_update_hover()
	_place_labels()
	_refresh_panel()
	_refresh_labels()


func _free_offer_view(o: Dictionary, to = null) -> void:
	if o.view != null:
		if to != null:   # C5: unitatea „sare” pe însoțitor
			main.add_tween(o.view, {"kind": "merge", "dur": 420.0, "from": o.view.root.position, "to": to + Vector3(0, 1.0, 0), "free": true})
		else:
			main.add_tween(o.view, {"kind": "fade", "dur": 300.0, "free": true})
		main.leaving.append(o.view)
		o.view = null
	main.sfx.play("pick", -6.0)


# ───────────────────────── însoțitorii la Târg (C5) ─────────────────────────

func _rim_pos(slot: int) -> Vector3:
	var a := PI + TAU * slot / 8.0   # al meu (locul 0) pe stânga: în față ar rămâne sub panoul de jos
	return Vector3(cos(a), 0.0, sin(a)) * RIM_R


func _companion_of(id: int):
	if id == 0:
		return main.avatar
	return companions.get(id)


func _stand_pos(o: Dictionary) -> Vector3:
	var dir := Vector3(cos(o.angle + _angle), 0, sin(o.angle + _angle))
	return dir * (RING_R + STAND_R)


## Înălțimea terenului la Târg: podiumul, plus discul inelului din mijloc.
func _ground(p: Vector3) -> float:
	var at := Vector2(p.x, p.z)
	var y := WalkArea.height(at)
	if at.length() <= RING_R + 1.5:
		y = maxf(y, 0.15 if at.length() <= RING_R + 1.05 else 0.13)
	return y


## A3: clic dreapta pe inel plimbă liber însoțitorul meu (doar pe ecranul meu). Nu se aplică peste o unitate, cât aleargă
## spre una aleasă sau cât o ia.
func stroll(screen: Vector2) -> bool:
	var a = main.avatar
	if not active or a == null or a.is_away() or a.mode == "slump" or pending >= 0 or _offer_at(screen) >= 0:
		return false
	var m = main.state.get("market")
	if m == null:
		return false
	for i in mini(offers.size(), m.offers.size()):
		if int(m.offers[i].by) == 0 and not offers[i].taken:
			return false
	var p = main._ground_at(screen)
	if p == null:
		return false
	var at := Vector2(p.x, p.z)
	var to := WalkArea.ring_clamp(at, WALK_IN, WALK_OUT)
	if to.distance_to(at) > 1.5:
		return false   # departe de inel
	var via: Array = []
	for q in WalkArea.ring_path(Vector2(a.position.x, a.position.z), to, WALK_IN, RIM_R):
		via.append(Vector3(q.x, 0, q.y))
	_my_spot = Vector3(to.x, 0, to.y)
	a.walk_path(_my_spot, via)
	a.rest_yaw = atan2(to.x, to.y)   # ajuns, privește spre centrul inelului
	return true


func _enter_companions() -> void:
	pending = -1
	_my_spot = _rim_pos(0)
	var a = main.avatar
	if a != null:
		_saved_step = a.can_step
		_saved_rest = a.rest_yaw
		_saved_ground = a.ground
	if a != null and not a.is_away():
		a.can_step = Callable()
		a.ground = _ground
		a.teleport(_rim_pos(0))
		a.face(Vector3.ZERO)
	for p in main.state.players:
		var id := int(p.id)
		if id == 0 or companions.has(id) or id >= 8:
			continue
		var seat: Dictionary = main.state.seats.get(id, {})
		var c: Node3D = AvatarView.new()
		c.preview = true
		c.ground = _ground
		main.add_child(c)
		c.setup(AvatarView.kind_index(int(seat.get("avatar", id))))
		c.position = _rim_pos(id)
		c.snap_ground()
		c.face(Vector3.ZERO)
		companions[id] = c


func _leave_companions() -> void:
	pending = -1
	for id in companions:
		companions[id].queue_free()
	companions.clear()
	var a = main.avatar
	if a != null:
		a.can_step = _saved_step
		a.rest_yaw = _saved_rest
		a.ground = _saved_ground
		if not a.is_away():
			a.teleport(a.home)


## O unitate aleasă (de mine, de un rival sau automat): însoțitorul celui care a ales aleargă la ea, apoi unitatea „sare” pe el
## și el se întoarce pe margine. Fără însoțitor sau după `TAKE_MAX_MS`, unitatea pleacă oricum.
func _take_step(o: Dictionary, by: int, now: float) -> void:
	if not o.has("took"):
		o["took"] = now
	var c = _companion_of(by)
	if c == null or c.is_away() or c.mode == "slump":
		o.taken = true
		_free_offer_view(o)
		return
	var stand := _stand_pos(o)
	c.run_to(stand)
	if Vector2(c.position.x, c.position.z).distance_to(Vector2(stand.x, stand.z)) <= ARRIVE or now - float(o.took) > TAKE_MAX_MS:
		o.taken = true
		_free_offer_view(o, c.position)
		c.return_to(_my_spot if by == 0 else _rim_pos(by))
		c.emote_after_return = "jump"


## Clic sau tastă pe o unitate în fereastra mea: însoțitorul aleargă spre ea; alegerea pleacă la sosire sau, cel târziu, cu o secundă înainte de expirare.
func go(index: int) -> void:
	var a = main.avatar
	if a == null or a.is_away() or not _my_turn() or index < 0 or index >= offers.size() or offers[index].taken:
		main.act_market_pick(index)
		return
	pending = index


func _update_pending(now: float) -> void:
	if pending < 0:
		return
	var m = main.state.get("market")
	if m == null or not _my_turn() or pending >= offers.size() or offers[pending].taken or int(m.offers[pending].by) >= 0:
		pending = -1   # fereastra s-a închis sau unitatea a fost luată de altcineva
		var back = main.avatar
		if back != null and not back.is_away():
			back.return_to(_my_spot)
		return
	var o: Dictionary = offers[pending]
	var a = main.avatar
	var stand := _stand_pos(o)
	a.run_to(stand)
	var arrived := Vector2(a.position.x, a.position.z).distance_to(Vector2(stand.x, stand.z)) <= ARRIVE
	var left: int = main._seconds_left(now)
	if arrived or (left >= 0 and left <= 1):
		var index := pending
		pending = -1
		main.act_market_pick(index)


func _place_labels() -> void:
	var cam: Camera3D = main.camera
	for i in offers.size():
		var o: Dictionary = offers[i]
		var label: Control = o.label
		if label == null:
			continue
		var a: float = o.angle + _angle
		var world := Vector3(cos(a), 0, sin(a)) * RING_R
		var height := 2.1 if o.view == null else maxf(1.7, o.view.height) + 0.35
		if o.view == null:
			height = 0.7
		var head := world + Vector3(0, height, 0)
		label.visible = not cam.is_position_behind(head)
		var p := cam.unproject_position(head)
		label.position = (p - label.size * Vector2(0.5, 1.0)).round()
	_separate_labels()


## Etichetele de pe inel se suprapuneau (G6): cele mai din față rămân pe loc, celelalte urcă până nu mai ating nicio etichetă
## deja așezată și rămân în ecran.
func _separate_labels() -> void:
	var live: Array = offers.filter(func(o): return o.label != null and o.label.visible)
	live.sort_custom(func(a, b): return a.label.position.y + a.label.size.y > b.label.position.y + b.label.size.y)
	var placed: Array[Rect2] = []
	var screen: Vector2 = main.ui.size
	for o in live:
		var label: Control = o.label
		var r := Rect2(label.position, label.size)
		for _pass in 12:
			var hit := false
			for q in placed:
				if r.grow(2).intersects(q):
					r.position.y = q.position.y - r.size.y - 3
					hit = true
			if not hit:
				break
		r.position.x = clampf(r.position.x, 4.0, maxf(4.0, screen.x - r.size.x - 4.0))
		r.position.y = maxf(r.position.y, 4.0)
		label.position = r.position.round()
		placed.append(r)


# ───────────────────────── texte ─────────────────────────

func _name_of(id: int) -> String:
	var players: Array = main.state.players
	if id >= 0 and id < players.size():
		return main.tr(players[id].name)
	return "?"


func _unit_name(line: String) -> String:
	return main.tr(Logic.species[line].names[0])


func _refresh_labels() -> void:
	var m = main.state.get("market")
	if m == null:
		return
	for i in mini(offers.size(), m.offers.size()):
		var o: Dictionary = offers[i]
		var d: Dictionary = m.offers[i]
		var comp: Dictionary = Logic.item_def(d.component)
		var by := int(d.by)
		var cost: int = Logic.species[d.line].cost
		var text: Label = o.text
		var box: PanelContainer = o.label
		if by >= 0:
			text.text = "%s\n%s %s" % [(main.tr("vândută") if d.sold else "→ " + _name_of(by)), comp.glyph, main.tr(comp.label)]
			text.add_theme_color_override("font_color", MUTED)
			box.add_theme_stylebox_override("panel", _box(Color(0.06, 0.07, 0.09, 0.8), Color(0.2, 0.22, 0.26), 1, 5))
			continue
		var mine := _my_turn()
		var tier: Color = main.CostColors.color(cost)
		text.text = "%d. %s · %d●\n%s %s" % [i + 1, _unit_name(d.line), cost, comp.glyph, main.tr(comp.label)]
		text.add_theme_color_override("font_color", TEXT)
		var border := GOLD if (i == hover_index and mine) else tier
		box.add_theme_stylebox_override("panel", _box(Color(0.07, 0.09, 0.12, 0.92), border, 2 if i == hover_index and mine else 1, 5))


## E fereastra mea (locul 0) și n-am ales încă?
func _my_turn() -> bool:
	var m = main.state.get("market")
	if m == null or int(m.window) < 0:
		return false
	return Logic.market_window_ids(main.state, int(m.window)).has(0) and not m.picks.has(0)


func _refresh_panel() -> void:
	var m = main.state.get("market")
	if m == null:
		return
	var w := int(m.window)
	var total: int = Logic.market_window_count(main.state)
	var sig := JSON.stringify([m.order, m.picks, w, main.state.players.map(func(p): return p.hp), main.Loc.lang])
	if sig != _sig:
		_sig = sig
		for c in chips.get_children():
			chips.remove_child(c)
			c.queue_free()
		var current: Array = Logic.market_window_ids(main.state, w)
		for pos in m.order.size():
			var id := int(m.order[pos])
			chips.add_child(_chip(pos, id, current.has(id), m))
	title.text = main.tr("Târgul")
	var left: int = main._seconds_left(Time.get_ticks_msec())
	var secs := " · %d s" % left if left >= 0 else ""
	if w < 0:
		status.text = main.tr("Previzualizare") + secs
		status.add_theme_color_override("font_color", MUTED)
	elif _my_turn():
		status.text = main.tr("Fereastra %d/%d · alege o unitate") % [w + 1, total] + secs
		status.add_theme_color_override("font_color", GOLD)
	else:
		status.text = main.tr("Fereastra %d/%d") % [w + 1, total] + secs
		status.add_theme_color_override("font_color", TEXT)


func _chip(pos: int, id: int, current: bool, m: Dictionary) -> PanelContainer:
	var c := PanelContainer.new()
	c.custom_minimum_size = Vector2(128, 0)
	c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var border := GOLD if current else PANEL_LINE
	if id == 0 and not current:
		border = Color(0.3, 0.64, 1.0)
	c.add_theme_stylebox_override("panel", _box(Color(0.09, 0.115, 0.15, 0.95), border, 2 if current else 1, 5))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 5)
	c.add_child(row)
	row.add_child(_label("%d. %s" % [pos + 1, _name_of(id)], 12, TEXT if id != 0 else Color(0.55, 0.78, 1.0)))
	var sub := ""
	var color := MUTED
	if m.picks.has(id):
		var d: Dictionary = m.offers[int(m.picks[id])]
		sub = "→ " + (_unit_name(d.line) + ("×" if d.sold else ""))
		color = GOOD
	elif current:
		sub = main.tr("alege…")
		color = GOLD
	else:
		sub = "♥%d" % int(main.state.players[id].hp)
	row.add_child(_label(sub, 12, color))
	return c


# ───────────────────────── mouse și tastatură ─────────────────────────

func _offer_at(screen: Vector2) -> int:
	var cam: Camera3D = main.camera
	var o := cam.project_ray_origin(screen)
	var d := cam.project_ray_normal(screen)
	var best := -1
	var best_t := INF
	for i in offers.size():
		var of: Dictionary = offers[i]
		if of.taken or of.view == null:
			continue
		var v: Dictionary = of.view
		var c: Vector3 = v.root.position + Vector3(0, v.height * 0.5, 0)
		var t := (c - o).dot(d)
		if t > 0.0 and (o + d * t).distance_to(c) < maxf(0.8, v.height * 0.45) and t < best_t:
			best = i
			best_t = t
	return best


func _update_hover() -> void:
	hover_index = _offer_at(main.mouse)
	var m = main.state.get("market")
	if m == null:
		return
	var shown := hover_index
	detail.visible = active and shown < 0   # L5 §4.6: unitatea de sub cursor apare în fișa H; jos rămâne doar îndemnul
	if shown < 0:
		detail_label.text = main.tr("Clic pe o unitate în fereastra ta (sau tastele 1–9). Componenta ei intră în inventar.") if _my_turn() \
			else main.tr("Așteaptă fereastra ta. Alegerile celorlalți apar pe masă.")
		return
	var d: Dictionary = m.offers[shown]
	var spec: Dictionary = Logic.species[d.line]
	var comp: Dictionary = Logic.item_def(d.component)
	var types: Array = []
	for t in spec.types:
		types.append(main.tr(Logic.types[t].label))
	detail_label.text = "%s · %s · %s · %d●\n%s %s: %s" % [_unit_name(d.line), main.tr(Logic.traits[spec.role].label), " / ".join(types),
		int(spec.cost), comp.glyph, main.tr(comp.label), main.tr(comp.description)]


## Clic la `screen`: alege unitatea de sub cursor, dacă e fereastra ta. Întoarce true dacă clicul a fost folosit.
func click(screen: Vector2) -> bool:
	if not active:
		return false
	var i := _offer_at(screen)
	if i < 0:
		return false
	go(i)
	return true


func key(keycode: int) -> bool:
	if not active or keycode < KEY_1 or keycode > KEY_9:
		return false
	var i := keycode - KEY_1
	if i < offers.size():
		go(i)
	return true


## Textul fazei pentru eticheta de sus.
func phase_text(now: float) -> String:
	var m = main.state.get("market")
	if m == null:
		return ""
	var w := int(m.window)
	var left: int = main._seconds_left(now)
	var secs := (" · " + main.tr("%d s rămase") % left) if left >= 0 else ""
	if w < 0:
		return main.tr("Târgul · previzualizare") + secs
	return main.tr("Târgul · fereastra %d/%d") % [w + 1, Logic.market_window_count(main.state)] + secs
