extends Node3D
## Însoțitorul jucătorului (C2, urmașul avatarului din T5): unul din cei 6 din `companions.json` (om, animal sau om călare),
## animat cu clipurile modelului în loc de tweenuri. Stă lângă bancă, se mută la comandă, sărbătorește la victorie, se
## prăbușește la înfrângere și primește proiectilele unităților rămase ale adversarului. Doar vizual: nu schimbă nicio regulă.

signal shot(from: Vector3, to: Vector3)   # un proiectil pornește spre însoțitor (îl desenează `main.gd`)

const Companions := preload("res://scripts/companion_catalog.gd")

## Ordinea e cea din fișa C0. Indexul merge online (`hello.avatar`), deci serverul îl validează (`Room.AVATARS`).
const KINDS := [
	{"id": "strajera", "name": "Străjera Ferigilor", "type": "îmblânzitoare"},
	{"id": "fluierar", "name": "Fluierarul Furtunii", "type": "îmblânzitor"},
	{"id": "spuza", "name": "Vulpița Spuză", "type": "animal"},
	{"id": "lanuta", "name": "Lânuța de Nor", "type": "animal"},
	{"id": "hoinara", "name": "Hoinara de Lut", "type": "călăreață"},
	{"id": "vestitor", "name": "Vestitorul Mareei", "type": "călăreț"},
]
const WALK_SPEED := 4.5
const RUN_FROM := 4.0         # drum mai lung de atât: clipul Run
const CLIMB_SPEED := 2.5      # cât de repede ajunge la înălțimea terenului (unități pe secundă)
const SHOT_GAP := 0.2         # secunde între proiectile
const SHOT_FLIGHT := 0.3
const CHEER_TIME := 2.0
const SLUMP_TIME := 2.4
const BLEND := 0.15
const EMOTES := {"greet": 1.8, "dance": 3.2, "anger": 1.4, "jump": 1.1}   # animația → cât durează (secunde)
const REST_YAW := PI          # modelul privește spre -Z la yaw 0; în repaus stă cu fața spre cameră

static var _catalog = null

var kind := 0
var preview := false         # în cartonașul de alegere: fără bară de PV
var home := Vector3.ZERO     # locul de odihnă ales (se mută cu clic dreapta)
var hp_max := 100.0
var hp_shown := 100.0        # cât arată bara acum (scade animat)
var hp_target := 100.0
var mode := "idle"           # idle | walk | cheer | slump | away
var mode_t0 := 0.0
var jumps := 0               # câte sărituri s-au făcut (teste)
var departures := 0          # câte plecări s-au făcut (teste)
var hits_taken := 0          # câte proiectile au lovit (teste)
var emote_after_return := ""   # emoția de jucat când ajunge la capătul unui `return_to` (Târg: săritura după alegere)
var emote_id := ""          # emoția în curs (mode == "emote")
var emotes_played := 0       # câte emoții s-au jucat (teste)
var current := ""            # animația logică în curs (teste, capturi)

var body: Node3D
var bar_root: Node3D
var bar_fill: MeshInstance3D
var bar_label: Label3D
var _goal := Vector3.ZERO
var _path: Array = []        # punctele de trecut până la _goal (drumul ocolește tabla)
var can_step := Callable()   # (Vector3) -> bool: poziția următoare e permisă (în zonă și în cadru); altfel se oprește la margine
var stopped_at_edge := 0     # de câte ori s-a oprit la marginea cadrului (teste)
var ground := Callable()     # (Vector3) -> float: înălțimea terenului de sub el (A3); fără ea, poziția rămâne cum e dată
var _queue: Array = []       # {t, kind: "shoot"|"hit"|"leave", from, dmg}
var rest_yaw := REST_YAW      # direcția de odihnă (spre cameră; la Târg, spre centrul inelului)
var _yaw := REST_YAW
var _leave_dir := 1.0
var _clips := {}
var _built := {}
var _player: AnimationPlayer
var _rider: AnimationPlayer
var _height := 1.7
var _idle_t := 0.0
var _in_variant := false
var _alternate := {}         # animație -> de câte ori s-a jucat (alternarea clip/variante)
var _then := ""              # clipul care urmează când se termină cel curent


static func catalog():
	if _catalog == null:
		_catalog = Companions.load_file()
	return _catalog


static func kind_index(value) -> int:
	if typeof(value) != TYPE_INT and typeof(value) != TYPE_FLOAT:
		return 0
	return clampi(int(value), 0, KINDS.size() - 1)


## Alegerea se păstrează în settings.cfg, secțiunea „general”, cheia `avatar`, ca id text. Valorile vechi (numerele de la T5:
## lămpaș, ghindă…) și cele străine dau însoțitorul implicit (primul); o cheie lipsă dă `fallback`.
static func load_kind(cf: ConfigFile, fallback := 0) -> int:
	if not cf.has_section_key("general", "avatar"):
		return kind_index(fallback)
	var v = cf.get_value("general", "avatar")
	if typeof(v) == TYPE_STRING:
		for i in KINDS.size():
			if KINDS[i].id == v:
				return i
	return 0


static func save_kind(cf: ConfigFile, value: int) -> void:
	cf.set_value("general", "avatar", KINDS[kind_index(value)].id)


static func kind_name(index: int) -> String:
	return String(KINDS[kind_index(index)].name)


static func kind_type(index: int) -> String:
	return String(KINDS[kind_index(index)].type)


func setup(kind_value: int) -> void:
	kind = kind_index(kind_value)
	for c in get_children():
		remove_child(c)
		c.queue_free()
	_queue.clear()
	_alternate.clear()
	current = ""
	_then = ""
	_built = catalog().build(KINDS[kind].id)
	_clips = _built.clips
	_height = float(_built.height)
	_player = _built.player
	_rider = _built.rider_player
	body = Node3D.new()
	body.add_child(_built.node)
	add_child(body)
	if _player != null:
		_player.animation_finished.connect(_on_finished)
	if _rider != null:
		_prepare_arms()
	var shadow := MeshInstance3D.new()
	var disc := CylinderMesh.new()
	var r := 0.5 if _built.kind == "human" else (0.75 if _built.kind == "animal" else 1.0)
	disc.top_radius = r
	disc.bottom_radius = r
	disc.height = 0.02
	shadow.mesh = disc
	shadow.material_override = _mat(Color(0, 0, 0, 0.35), true, true)
	shadow.position.y = 0.02
	add_child(shadow)
	if not preview:
		_build_bar()
	set_hp(int(hp_target), true)
	mode = "idle"
	_idle_t = 0.0
	scale = Vector3.ONE
	visible = true
	_set_state("idle")


func _mat(color: Color, unshaded := false, alpha := false) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	if unshaded:
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	if alpha or color.a < 1.0:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return m


# ───────────────────────── animații ─────────────────────────

func _bone_of(path: NodePath) -> String:
	return String(path.get_concatenated_subnames())


## Călărețul: pentru fiecare clip „arms” se face o animație în care brațele și trunchiul fac clipul, iar restul oaselor
## rămân în poza de călare (nu există un AnimationTree cu filtru care să meargă pe un singur player).
func _prepare_arms() -> void:
	var bones: Array = _built.arm_bones
	var lib := _rider.get_animation_library("")
	if lib == null:
		return
	for anim in Companions.ANIMATIONS:
		var c: Dictionary = _clips[anim]
		if not c.has("arms") or not c.has("rider"):
			continue
		var key := "arms|%s|%s" % [c.rider, c.arms]
		if _rider.has_animation(key):
			continue
		var src := _rider.get_animation(str(c.arms))
		var base := _rider.get_animation(str(c.rider))
		var merged := Animation.new()
		merged.length = src.length
		for i in src.get_track_count():
			if bones.has(_bone_of(src.track_get_path(i))):
				src.copy_track(i, merged)
		for i in base.get_track_count():
			if not bones.has(_bone_of(base.track_get_path(i))):
				base.copy_track(i, merged)
		lib.add_animation(key, merged)


func _rider_clip(c: Dictionary) -> String:
	if not c.has("rider"):
		return ""
	if c.has("arms"):
		return "arms|%s|%s" % [c.rider, c.arms]
	return str(c.rider)


func _pick_clip(anim: String, c: Dictionary) -> String:
	var variants: Array = c.get("variants", [])
	if bool(c.get("alternate", false)) and not variants.is_empty():
		var n: int = _alternate.get(anim, 0)
		_alternate[anim] = n + 1
		var all: Array = [c.clip] + variants
		return str(all[n % all.size()])
	return str(c.clip)


## Pornește animația logică `anim` (idle, walk, run, jump, victory, defeat, hit…) pe clipurile din catalog.
func play(anim: String, clip_override := "") -> void:
	current = anim
	_then = ""
	_in_variant = clip_override != ""
	var c: Dictionary = _clips.get(anim, {})
	if _player != null and c.has("clip"):
		var name := clip_override if clip_override != "" else _pick_clip(anim, c)
		_player.play(name, BLEND)
		if c.has("then_clip"):
			_then = str(c.then_clip)
	if _rider != null:
		var rc := _rider_clip(c)
		if rc != "" and _rider.has_animation(rc):
			_rider.play(rc, BLEND)


func _set_state(anim: String) -> void:
	if current != anim:
		play(anim)


func _on_finished(_name: StringName) -> void:
	if _then != "" and _player != null:
		var nxt := _then
		_then = ""
		_player.play(nxt, BLEND)
		return
	if mode == "emote" and emote_id == "dance" and current == "dance":   # dansul se reia (clipurile scurte, alternând picioarele)
		play("dance")
		return
	if mode == "idle" and (_in_variant or current == "hit"):   # o variantă de odihnă sau o lovitură s-a încheiat: înapoi la Idle
		_in_variant = false
		current = ""
		_set_state("idle")


func _idle_variant() -> void:
	var c: Dictionary = _clips.get("idle", {})
	var variants: Array = c.get("variants", [])
	if variants.is_empty() or _player == null:
		return
	play("idle", str(variants[randi() % variants.size()]))


# ───────────────────────── bara de PV ─────────────────────────

func _build_bar() -> void:
	bar_root = Node3D.new()
	bar_root.position = Vector3(0, _height + 0.3, 0)
	add_child(bar_root)
	var quad := QuadMesh.new()
	quad.size = Vector2(1.0, 0.13)
	var back := MeshInstance3D.new()
	back.mesh = quad
	back.material_override = _bar_mat(Color(0.05, 0.06, 0.08, 0.9), 0)
	bar_root.add_child(back)
	bar_fill = MeshInstance3D.new()
	bar_fill.mesh = quad
	bar_fill.material_override = _bar_mat(Color(0.46, 0.9, 0.56), 1)
	bar_fill.position.z = 0.002
	bar_root.add_child(bar_fill)
	bar_label = Label3D.new()
	bar_label.font = Label3DFont.get_font()
	bar_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	bar_label.no_depth_test = true
	bar_label.font_size = 40
	bar_label.pixel_size = 0.0045
	bar_label.outline_size = 10
	bar_label.position = Vector3(0, 0.2, 0)
	bar_label.render_priority = 3
	bar_root.add_child(bar_label)


func _bar_mat(color: Color, priority: int) -> StandardMaterial3D:
	var m := _mat(color, true, true)
	m.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	m.no_depth_test = true
	m.render_priority = priority
	return m


## PV-ul afișat: `instant` îl pune pe loc, altfel bara alunecă spre valoare.
func set_hp(value: int, instant := false) -> void:
	hp_target = float(value)
	if instant:
		hp_shown = hp_target
	_paint_bar()


func _paint_bar() -> void:
	if bar_fill == null:
		return
	var frac := clampf(hp_shown / hp_max, 0.0, 1.0)
	bar_fill.scale.x = maxf(frac, 0.001)
	bar_fill.position.x = -(1.0 - frac) * 0.5
	var color := Color(0.46, 0.9, 0.56).lerp(Color(1.0, 0.42, 0.36), 1.0 - clampf(frac * 1.6, 0.0, 1.0))
	(bar_fill.material_override as StandardMaterial3D).albedo_color = color
	bar_label.text = str(int(ceil(hp_shown)))


# ───────────────────────── comenzi ─────────────────────────

func now() -> float:
	return Time.get_ticks_msec() / 1000.0


## `via`: punctele de trecut până la `pos` (de la `WalkArea.path`); fără ele, linie dreaptă.
func walk_to(pos: Vector3, via: Array = []) -> void:
	if mode == "away" or mode == "slump":
		return
	home = pos
	walk_path(pos, via)


## Ca `walk_to`, dar „acasă” rămâne unde era (plimbarea pe inelul Târgului).
func walk_path(pos: Vector3, via: Array = []) -> void:
	if mode == "away" or mode == "slump":
		return
	emote_after_return = ""
	_goal = pos
	_path = via.duplicate() if not via.is_empty() else [pos]
	var total := 0.0
	var cur := position
	for q in _path:
		total += Vector2(cur.x, cur.z).distance_to(Vector2(q.x, q.z))
		cur = q
	if total > 0.05:
		mode = "walk"
		mode_t0 = now()
		_idle_t = 0.0
		play("run" if total > RUN_FROM else "walk")
	else:
		mode = "idle"


## Destinația plimbării în curs.
func goal() -> Vector3:
	return _goal


## Pune însoțitorul pe teren, fără tranziție.
func snap_ground() -> void:
	if ground.is_valid():
		position.y = ground.call(position)


func place(pos: Vector3) -> void:
	position = pos
	snap_ground()
	home = position
	_goal = position
	mode = "idle"
	visible = true
	scale = Vector3.ONE
	_set_state("idle")


## Emoție sau reacție scurtă (greet, dance, anger, jump) din odihnă; întoarce false dacă nu stă pe loc.
func emote(id: String) -> bool:
	if mode != "idle" or not EMOTES.has(id):
		return false
	mode = "emote"
	mode_t0 = now()
	emote_id = id
	emotes_played += 1
	play(id)
	return true


## Mută însoțitorul pe loc, fără drum și fără să schimbe „acasă” (Târgul îl scoate pe margine și îl aduce înapoi).
func teleport(pos: Vector3) -> void:
	position = pos
	snap_ground()
	_goal = pos
	_path.clear()
	mode = "idle"
	visible = true
	scale = Vector3.ONE
	_yaw = rest_yaw
	_idle_t = 0.0
	_set_state("idle")


## Se uită spre `point` în repaus (Târg: spre centrul inelului).
func face(point: Vector3) -> void:
	var d := point - position
	rest_yaw = atan2(-d.x, -d.z)
	_yaw = rest_yaw


## Aleargă spre `pos` fără să schimbe „acasă” și fără limita zonei de mers (Târg: spre o unitate care se rotește). Se poate reapela în fiecare cadru.
func run_to(pos: Vector3) -> void:
	if mode == "away" or mode == "slump":
		return
	_goal = pos
	_path = [pos]
	emote_after_return = ""
	mode = "walk"
	mode_t0 = now()
	_set_state("run")


## Se întoarce la `pos` mergând (fără să schimbe „acasă”).
func return_to(pos: Vector3) -> void:
	_goal = pos
	_path = [pos]
	mode = "walk"
	mode_t0 = now()
	_set_state("run" if position.distance_to(pos) > RUN_FROM else "walk")


## Rivalul a pierdut lupta: se oprește și rămâne în clipul de înfrângere (fără să plece), până la următoarea comandă.
func lose_pose() -> void:
	if mode in ["idle", "walk", "emote"]:
		_path.clear()
		_goal = position
		mode = "idle"
		_idle_t = 0.0
		play("defeat")


## Oprește mersul pe loc (o emoție primită îl întrerupe).
func stop() -> void:
	if mode == "walk":
		_path.clear()
		_goal = position
		mode = "idle"
		_idle_t = 0.0
		_set_state("idle")


func cheer() -> void:
	if mode == "away" or mode == "slump":
		return
	mode = "cheer"
	mode_t0 = now()
	jumps += 1
	play("victory")


## Înfrângere: unitățile rămase trimit câte un proiectil (`sources` = pozițiile lor), PV-ul scade cu `damage` în total,
## apoi însoțitorul pleacă. `hp_after` e PV-ul de după lovituri.
func take_defeat(sources: Array, damage: int, hp_after: int, leaves := true) -> void:
	hp_target = float(hp_after)
	hp_shown = float(hp_after + damage)
	_paint_bar()
	_queue.clear()
	var n := maxi(1, sources.size())
	var left := damage
	var t := now() + 0.15
	for i in n:
		var share := damage / n if i < n - 1 else left
		left -= share
		var from: Vector3 = sources[i] if i < sources.size() else position + Vector3(0, 1.0, -6.0)
		_queue.append({"t": t + i * SHOT_GAP, "kind": "shoot", "from": from, "dmg": share})
	if leaves:
		_queue.append({"t": t + n * SHOT_GAP + SHOT_FLIGHT + 0.35, "kind": "leave"})


func return_home() -> void:
	_queue.clear()
	hp_shown = hp_target
	_paint_bar()
	if mode == "away" or mode == "slump":
		position = home
		snap_ground()
		visible = true
		mode = "idle"
		mode_t0 = now()
		scale = Vector3.ONE * 0.01   # reapare crescând
		_yaw = REST_YAW
		current = ""
		_set_state("idle")
	elif mode != "walk":
		mode = "idle"
		_set_state("idle")


func is_away() -> bool:
	return mode == "away"


# ───────────────────────── cadru cu cadru ─────────────────────────

func _process(delta: float) -> void:
	if body == null:
		return
	var t := now()
	_run_queue(t)
	if hp_shown > hp_target + 0.01 and _queue.is_empty():
		hp_shown = maxf(hp_target, hp_shown - 40.0 * delta)
		_paint_bar()
	elif hp_shown < hp_target:
		hp_shown = hp_target
		_paint_bar()
	var bob := 0.0
	match mode:
		"idle":
			_yaw = lerp_angle(_yaw, rest_yaw, minf(1.0, delta * 8.0))
			_idle_t += delta
			var after := float(_clips.get("idle", {}).get("after", 8.0))
			if _idle_t >= after and current == "idle" and not _in_variant:
				_idle_t = 0.0
				_idle_variant()
		"walk":
			var target: Vector3 = _path[0] if not _path.is_empty() else _goal
			if ground.is_valid():
				target.y = position.y   # înălțimea vine de la teren, mai jos
			var to := target - position
			to.y = 0
			var step := (WALK_SPEED * 1.5 if current == "run" else WALK_SPEED) * delta
			var next: Vector3 = target if to.length() <= step else position + to.normalized() * step
			if can_step.is_valid() and not can_step.call(next):
				stopped_at_edge += 1
				_path.clear()
				_goal = position
				home = position
				mode = "idle"
				_idle_t = 0.0
				_set_state("idle")
			elif to.length() <= step:
				position = target
				if not _path.is_empty():
					_path.pop_front()
				if _path.is_empty():
					mode = "idle"
					_idle_t = 0.0
					_set_state("idle")
					if emote_after_return != "":
						var e := emote_after_return
						emote_after_return = ""
						emote(e)
			else:
				position = next
				_yaw = lerp_angle(_yaw, atan2(-to.x, -to.z), minf(1.0, delta * 12.0))
		"cheer":
			var k := (t - mode_t0) / CHEER_TIME
			if k >= 1.0:
				mode = "idle"
				_yaw = rest_yaw
				_idle_t = 0.0
				_set_state("idle")
			else:
				var proc := str(_clips.get("victory", {}).get("procedural", ""))
				if proc == "jump_arc":
					bob = absf(sin(k * PI * 3.0)) * 0.6
				elif proc == "spin360":
					_yaw = rest_yaw + k * TAU
		"emote":
			var k := (t - mode_t0) / float(EMOTES[emote_id])
			if k >= 1.0:
				mode = "idle"
				_yaw = rest_yaw
				_idle_t = 0.0
				emote_id = ""
				_set_state("idle")
			else:
				var proc := str(_clips.get(emote_id, {}).get("procedural", ""))
				if proc == "jump_arc":
					bob = absf(sin(k * PI * 2.0)) * 0.5
				elif proc == "spin" or proc == "dance_kicks":
					_yaw = rest_yaw + k * TAU * (2.0 if proc == "spin" else 1.0)
		"slump":
			var k := (t - mode_t0) / SLUMP_TIME
			var lies := bool(_clips.get("defeat", {}).get("hold", false))
			if k < 0.45 or lies:
				_yaw = lerp_angle(_yaw, rest_yaw, minf(1.0, delta * 8.0))
			else:   # cine nu se culcă pleacă pe jos
				_set_state_walk_away()
				var dir := Vector3(_leave_dir, 0, 0.35).normalized()
				position += dir * 2.2 * delta
				_yaw = lerp_angle(_yaw, atan2(-dir.x, -dir.z), minf(1.0, delta * 8.0))
			var fade := 1.0 - clampf((k - 0.75) / 0.25, 0.0, 1.0)
			scale = Vector3.ONE * maxf(fade, 0.01)
			if k >= 1.0:
				mode = "away"
				visible = false
		"away":
			pass
	if ground.is_valid() and mode != "away":
		position.y = move_toward(position.y, ground.call(position), CLIMB_SPEED * delta)   # urcă și coboară treptele lin
	if mode != "slump" and scale.x < 0.999:
		scale = Vector3.ONE * minf(1.0, scale.x + delta * 3.0)   # reapariția
	body.position.y = bob
	body.rotation = Vector3(0, _yaw, 0)


func _set_state_walk_away() -> void:
	if current != "walk":
		play("walk")


func _run_queue(t: float) -> void:
	while not _queue.is_empty() and float(_queue[0].t) <= t:
		var e: Dictionary = _queue.pop_front()
		match e.kind:
			"shoot":
				shot.emit(e.from, position + Vector3(0, _height * 0.55, 0))
				_queue.append({"t": t + SHOT_FLIGHT, "kind": "hit", "dmg": e.dmg})
				_queue.sort_custom(func(a, b): return a.t < b.t)
			"hit":
				hits_taken += 1
				hp_shown = maxf(hp_target, hp_shown - float(e.dmg))
				_paint_bar()
				if mode == "idle":
					play("hit")
			"leave":
				mode = "slump"
				mode_t0 = t
				departures += 1
				_leave_dir = -1.0 if position.x > 4.0 else 1.0
				play("defeat")
