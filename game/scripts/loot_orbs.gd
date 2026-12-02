extends RefCounted
## Globurile de pradă pe ecran (pasul A6, profilul v1). După o rundă cu monștri, globurile tale (`state.loot`) cad pe
## hexagoanele unde au murit monștrii. Clicul dreapta pe un glob trimite însoțitorul acolo; când ajunge (sau când doar
## trece prin el), pleacă `collect_orb`. Globul se deschide cu un efect, iar conținutul zboară spre aur, inventar sau
## bancă. La „Continuă”, cele rămase se deschid singure (regulile le culeg în `advance`).
## În vizita la lupta unui rival cu monștrii, globurile lui cad la sfârșitul luptei și însoțitorul lui le culege din
## cod, fără nicio intenție (doar cosmetic).

const WalkArea := preload("res://scripts/walk_area.gd")
const Logic := preload("res://scripts/game_logic.gd")

const COLORS := {"clay": Color(0.86, 0.56, 0.24), "dew": Color(0.32, 0.84, 0.76), "amber": Color(1.0, 0.74, 0.3)}
const FALL_MS := 900.0          # cade pe hexagonul monstrului (primele ~55%), apoi se rostogolește pe locul liber
const FALL_HEIGHT := 3.4
const STAGGER_MS := 150.0
const FLOAT_Y := 0.5
const PICK_RADIUS := 0.62      # trecerea prin glob îl culege
const CLICK_PX := 36.0         # clicul dreapta: cât de aproape de glob, pe ecran
const RETRY_MS := 900.0

var main: Node3D
var orbs: Array = []           # {index, orb, node, rest, t0, state: fall|rest|pending|gone, rival, retry}
var labels: Array = []         # „vândut”: {node, t0}
var rival_id := -1
var target := -1               # globul spre care merge însoțitorul (clic dreapta)
var opened := 0                # câte globuri s-au deschis (teste, capturi)
var collected := 0             # câte `collect_orb` au plecat (teste)
var _mesh: SphereMesh
var _ring: TorusMesh
var _mats := {}
var _ring_mats := {}


func _init(m: Node3D) -> void:
	main = m


func _material(kind: String) -> StandardMaterial3D:
	if _mats.has(kind):
		return _mats[kind]
	var c: Color = COLORS.get(kind, Color.WHITE)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = c
	mat.emission_enabled = true
	mat.emission = c
	mat.emission_energy_multiplier = 2.2
	mat.roughness = 0.3
	mat.rim_enabled = true
	mat.rim = 0.6
	_mats[kind] = mat
	return mat


## Inelul de pe sol de sub glob: arată locul și când globul e printre unități.
func _ring_node(kind: String) -> MeshInstance3D:
	if _ring == null:
		_ring = TorusMesh.new()
		_ring.inner_radius = 0.3
		_ring.outer_radius = 0.38
		_ring.rings = 16 if int(main.quality_level) > 0 else 10
		_ring.ring_segments = 4
	if not _ring_mats.has(kind):
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.albedo_color = COLORS.get(kind, Color.WHITE)
		_ring_mats[kind] = m
	var r := MeshInstance3D.new()
	r.mesh = _ring
	r.material_override = _ring_mats[kind]
	r.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	r.scale = Vector3(1.0, 0.25, 1.0)
	return r


func _sphere() -> SphereMesh:
	if _mesh == null:
		_mesh = SphereMesh.new()
		_mesh.radius = 0.27
		_mesh.height = 0.54
		_mesh.radial_segments = 16 if int(main.quality_level) > 0 else 10   # Low: mai puține fețe
		_mesh.rings = 8 if int(main.quality_level) > 0 else 5
	return _mesh


## Globurile tale, după lupta ta. `loot`: lista din stare (cu `tile` și `taken`). `battle`: lupta de la care rămân
## unitățile pe tablă; globurile se rostogolesc pe cel mai apropiat hexagon liber, ca să nu stea ascunse sub ele.
func drop(loot: Array, battle = null) -> void:
	clear()
	var taken := _occupied(battle)
	var order := 0
	for i in loot.size():
		if bool(loot[i].get("taken", false)) or not loot[i].has("tile"):
			continue
		_spawn(i, loot[i], int(loot[i].tile), _free_tile(int(loot[i].tile), taken), false, order)
		order += 1


## Vizita la un rival: globurile lui cad pe hexagoanele din vederea vizitei (`tiles`), iar însoțitorul lui le culege.
func drop_rival(id: int, loot: Array, tiles: Array, battle = null) -> void:
	clear_rival()
	rival_id = id
	var taken := _occupied(battle)
	var order := 0
	for i in loot.size():
		if i < tiles.size() and int(tiles[i]) >= 0:
			_spawn(i, loot[i], int(tiles[i]), _free_tile(int(tiles[i]), taken), true, order)
			order += 1


## Hexagoanele cu unități în viață la sfârșitul luptei (doar pentru așezarea globurilor pe ecran).
static func _occupied(battle) -> Dictionary:
	var out := {}
	if battle is Dictionary:
		for a in battle.get("final", []):
			if int(a.hp) > 0:
				out[int(a.tile)] = true
	return out


## Hexagonul pe care se oprește globul: cel mai apropiat de `tile` fără unitate în viață la cel mult un hexagon (altfel
## modelele îl acoperă) și fără alt glob; dacă nu există, cel mai apropiat fără unitate. Pur vizual: regulile țin
## hexagonul monstrului. `taken`: unitățile (true) și globurile („orb”).
static func _free_tile(tile: int, taken: Dictionary) -> int:
	var best := -1
	var best_d := 999
	for clear_units in [true, false]:
		for t in Logic.field_size:
			if taken.has(t):
				continue
			if clear_units and taken.keys().any(func(u): return taken[u] is bool and Logic.distance(int(u), t) <= 1):
				continue
			var d := Logic.distance(tile, t)
			if d < best_d:
				best_d = d
				best = t
		if best >= 0:
			break
	if best < 0:
		best = tile
	taken[best] = "orb"
	return best


func _spawn(index: int, orb: Dictionary, death_tile: int, tile: int, rival: bool, order: int) -> void:
	var base: Vector3 = main.tile_pos(tile)
	var death: Vector3 = main.tile_pos(death_tile)
	var same := 0
	for o in orbs:
		if o.tile == tile and o.rival == rival:
			same += 1
	var p2 := Vector2(base.x, base.z) + (Vector2(cos(same * 2.1), sin(same * 2.1)) * 0.34 if same > 0 else Vector2.ZERO)
	var rest := Vector3(p2.x, WalkArea.height(p2) + FLOAT_Y, p2.y)
	var node := MeshInstance3D.new()
	node.mesh = _sphere()
	node.material_override = _material(String(orb.get("orb", "clay")))
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var start := Vector3(death.x, WalkArea.height(Vector2(death.x, death.z)) + FLOAT_Y, death.z)
	node.position = start + Vector3(0, FALL_HEIGHT, 0)
	node.scale = Vector3.ONE * 0.01
	main.add_child(node)
	var ring := _ring_node(String(orb.get("orb", "clay")))
	ring.position = Vector3(rest.x, rest.y - FLOAT_Y + 0.03, rest.z)
	ring.visible = false
	main.add_child(ring)
	orbs.append({"index": index, "orb": orb.duplicate(), "node": node, "ring": ring, "rest": rest, "start": start, "tile": tile, "rival": rival,
		"t0": float(Time.get_ticks_msec()) + STAGGER_MS * order, "state": "fall", "retry": 0.0})


func live(rival := false) -> Array:
	return orbs.filter(func(o): return o.rival == rival and o.state != "gone")


func process(now: float) -> void:
	for o in orbs:
		if o.state == "gone":
			continue
		var node: MeshInstance3D = o.node
		if o.state == "fall":
			var k := clampf((now - float(o.t0)) / FALL_MS, 0.0, 1.0)
			if now < float(o.t0):
				continue
			var kf := clampf(k / 0.55, 0.0, 1.0)             # căderea pe hexagonul monstrului
			var kr := clampf((k - 0.55) / 0.45, 0.0, 1.0)    # rostogolirea, cu un mic salt
			var drop_y := FALL_HEIGHT * (1.0 - kf * kf) + 0.35 * sin(PI * kr)
			if k >= 1.0:
				o.state = "rest"
				o.ring.visible = true
				if not main.fx_mute:
					main.vfx.play("spark", o.rest, COLORS.get(String(o.orb.orb), Color.WHITE), 0.7)
			var at: Vector3 = o.start.lerp(o.rest, kr * kr * (3.0 - 2.0 * kr))
			node.position = at + Vector3(0, drop_y, 0)
			node.scale = Vector3.ONE * lerpf(0.4, 1.0, kf)
			continue
		var bob := 0.06 * sin(now / 320.0 + float(o.index) * 1.7)
		node.position = o.rest + Vector3(0, bob, 0)
		node.rotate_y(0.02)
		if o.state != "rest":
			continue
		if o.rival:
			continue
		if now >= float(o.retry) and _mine_reachable() and _near(main.avatar.position, o.rest):
			_collect(o, now)
	_drive_rival()
	var keep: Array = []
	for l in labels:
		var k2 := (now - float(l.t0)) / 1300.0
		if k2 >= 1.0:
			l.node.queue_free()
			continue
		l.node.position.y += 0.012
		l.node.modulate.a = 1.0 - k2 * k2
		keep.append(l)
	labels = keep
	orbs = orbs.filter(func(o): return o.state != "gone")


func _mine_reachable() -> bool:
	return main.avatar != null and main.avatar.visible and main.watch == null and main.state.phase in ["result"]


static func _near(a: Vector3, b: Vector3) -> bool:
	return Vector2(a.x - b.x, a.z - b.z).length() <= PICK_RADIUS


## Clicul dreapta: dacă e pe un glob al tău, însoțitorul merge acolo. Întoarce true dacă a prins clicul.
func right_click(screen: Vector2) -> bool:
	if not _mine_reachable():
		return false
	var best = null
	var best_d := CLICK_PX
	for o in live(false):
		if main.camera.is_position_behind(o.node.position):
			continue
		var d: float = main.camera.unproject_position(o.node.position).distance_to(screen)
		if d < best_d:
			best_d = d
			best = o
	if best == null:
		return false
	target = int(best.index)
	return main.walk_avatar_to(Vector2(best.rest.x, best.rest.z))


func _collect(o: Dictionary, now: float) -> void:
	o.state = "pending"
	collected += 1
	var bench_before: Array = main.state.bench.map(func(u): return null if u == null else u.id)
	var r: Dictionary = main.session.intent("collect_orb", {"index": int(o.index)})
	if r.ok or (main.session.is_online() and String(r.message) == ""):   # online: rezultatul vine prin snapshot
		_open(o, r, bench_before)
	elif String(r.message) == "Globul a fost deja cules.":
		_open(o, {}, bench_before)
	else:
		o.state = "rest"
		o.retry = now + RETRY_MS


## Deschide globul: efectul, conținutul care zboară spre destinație și, pentru unitatea vândută, eticheta „vândut”.
func _open(o: Dictionary, r: Dictionary, bench_before := []) -> void:
	o.state = "gone"
	opened += 1
	var at: Vector3 = o.node.position
	o.node.queue_free()
	o.ring.queue_free()
	var color: Color = COLORS.get(String(o.orb.orb), Color.WHITE)
	main.vfx.play("orb_open", at, color)
	var sold := String(r.get("message", "")).contains("vândut")
	main.vfx.bolt(at, _destination(o, bench_before), color, "bolt", "gold_orb" if o.orb.kind == "gold" or sold else "spark")
	main.sfx.play("coin" if o.orb.kind == "gold" or sold else "buy")
	if sold:
		_label(at, main.tr("vândut"))
	if not o.rival and not r.is_empty():
		main.after_orb(r)


func _destination(o: Dictionary, bench_before: Array) -> Vector3:
	if o.rival:
		var v = main.rivals.views.get(rival_id)
		return (v.position if v != null else o.rest) + Vector3(0, 0.8, 0)
	match String(o.orb.kind):
		"gold":
			return _screen_point(main.gold_label)
		"component":
			return _screen_point(main.inventory_panel)
	for slot in main.state.bench.size():
		var u = main.state.bench[slot]
		if u != null and (slot >= bench_before.size() or bench_before[slot] != u.id):
			return main.bench_pos(slot) + Vector3(0, 0.6, 0)
	return main.bench_pos(int(main.state.bench.size() / 2)) + Vector3(0, 0.6, 0)


## Punctul din lume, la adâncimea tablei, de sub centrul unui element de interfață.
func _screen_point(ctrl: Control) -> Vector3:
	var cam: Camera3D = main.camera
	var c: Vector2 = ctrl.get_global_rect().get_center() if ctrl != null and ctrl.is_visible_in_tree() else main.get_viewport().get_visible_rect().size * Vector2(0.5, 0.95)
	return cam.project_position(c, cam.global_position.distance_to(Vector3.ZERO) * 0.7)


func _label(at: Vector3, text: String) -> void:
	var l := Label3D.new()
	l.text = text
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.no_depth_test = true
	l.font_size = 40
	l.pixel_size = 0.006
	l.outline_size = 8
	l.modulate = Color(1.0, 0.85, 0.5)
	l.position = at + Vector3(0, 0.5, 0)
	main.add_child(l)
	labels.append({"node": l, "t0": float(Time.get_ticks_msec())})


## Însoțitorul rivalului vizitat merge, pe rând, la cel mai apropiat glob al lui și îl deschide când ajunge.
func _drive_rival() -> void:
	if rival_id < 0:
		return
	var v = main.rivals.views.get(rival_id)
	var mine := live(true).filter(func(o): return o.state == "rest")
	if v == null or not v.visible:
		return
	if mine.is_empty():
		if live(true).is_empty():
			main.rivals.collecting.erase(rival_id)
		return
	main.rivals.collecting[rival_id] = true
	var best = mine[0]
	for o in mine:
		if Vector2(o.rest.x - v.position.x, o.rest.z - v.position.z).length() < Vector2(best.rest.x - v.position.x, best.rest.z - v.position.z).length():
			best = o
	if _near(v.position, best.rest):
		_open(best, {})
		return
	main.rivals.set_goal(rival_id, Vector2(-best.rest.x, -best.rest.z))   # coordonatele rivalului sunt oglindite


## La „Continuă”: globurile tale rămase se deschid singure (regulile le culeg în `advance`).
func open_all() -> void:
	for o in live(false):
		if o.state != "gone":
			_open(o, {})
	target = -1


## Online: snapshotul cu globurile culese. Cele culese pe server, încă pe ecran, se deschid.
func sync(loot: Array) -> void:
	for o in live(false):
		var i := int(o.index)
		if i < loot.size() and bool(loot[i].get("taken", false)) and o.state == "rest":
			_open(o, {})


func clear_rival() -> void:
	for o in orbs:
		if o.rival and o.state != "gone":
			o.node.queue_free()
			o.ring.queue_free()
			o.state = "gone"
	if rival_id >= 0 and main.rivals != null:
		main.rivals.collecting.erase(rival_id)
	rival_id = -1
	orbs = orbs.filter(func(o): return o.state != "gone")


func clear() -> void:
	for o in orbs:
		if o.state != "gone":
			o.node.queue_free()
			o.ring.queue_free()
	orbs.clear()
	for l in labels:
		l.node.queue_free()
	labels.clear()
	rival_id = -1
	target = -1
