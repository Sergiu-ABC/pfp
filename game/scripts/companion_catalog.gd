extends RefCounted
## Catalogul însoțitorilor (pasul C1): fiecare din cei 6 are un model (sau un cal cu un om pe el), o scară, o paletă pe materiale,
## accesorii prinse de oase și harta celor 11 animații logice pe clipurile din fișier. Formatul: DESIGN.md, secțiunea „Însoțitorii (pasul C1)”.
## Doar cosmetic: nu atinge regulile jocului.

const PATH := "res://data/companions.json"
const KINDS := ["human", "animal", "rider"]
const ANIMATIONS := ["idle", "walk", "run", "jump", "victory", "defeat", "hit", "greet", "dance", "anger", "leave"]
const PROCEDURAL := ["jump_arc", "spin", "spin360", "dance_kicks", "shrink"]
const CLIP_KEYS := ["clip", "variants", "rider", "arms", "moving", "then_clip", "hold", "repeat", "procedural", "after", "alternate"]
const ATTACH_KEYS := ["file", "bone", "offset", "rotation", "scale"]
const FORMATS := ["glb", "gltf"]
const NUMBER_TYPES := [TYPE_INT, TYPE_FLOAT]
const HEIGHT_TOLERANCE := 0.12

var folder := "res://models/insotitori"
var companions := {}
var parse_errors: Array = []
var _scenes := {}


static func load_file(path := PATH):
	var catalog = new()
	var text := FileAccess.get_file_as_string(path)
	if text.is_empty():
		catalog.parse_errors.append("Fișierul de însoțitori '%s' lipsește sau e gol." % path)
		return catalog
	var json := JSON.new()
	if json.parse(text) != OK or typeof(json.data) != TYPE_DICTIONARY:
		catalog.parse_errors.append("Fișierul '%s' nu e JSON valid (rândul %d: %s)." % [path, json.get_error_line(), json.get_error_message()])
		return catalog
	catalog.read(json.data)
	return catalog


static func from_dict(data: Dictionary):
	var catalog = new()
	catalog.read(data)
	return catalog


func read(data: Dictionary) -> void:
	folder = str(data.get("folder", folder)).trim_suffix("/")
	var all = data.get("companions", {})
	if typeof(all) != TYPE_DICTIONARY:
		parse_errors.append("Câmpul 'companions' trebuie să fie un obiect {id: intrare}.")
		return
	for key in all:
		if typeof(all[key]) == TYPE_DICTIONARY:
			companions[key] = all[key]
		else:
			parse_errors.append("Însoțitorul '%s': intrarea trebuie să fie un obiect." % key)


func ids() -> Array:
	return companions.keys()


func path_of(file: String) -> String:
	return file if file.begins_with("res://") else folder.path_join(file)


func _scene(path: String) -> PackedScene:
	if not _scenes.has(path):
		_scenes[path] = load(path) as PackedScene
	return _scenes[path]


# ───────────────────────── validare ─────────────────────────

## Lista erorilor de date (goală = totul în regulă). `required`: id-urile care trebuie să existe.
func validate(required: Array = []) -> Array:
	var errs: Array = parse_errors.duplicate()
	for id in required:
		if not companions.has(id):
			errs.append("Însoțitorul '%s' nu are intrare în companions.json." % id)
	for id in companions:
		errs.append_array(_entry_errors(id, companions[id]))
	return errs


func _is_number(v) -> bool:
	return typeof(v) in NUMBER_TYPES


func _vec_ok(v) -> bool:
	return typeof(v) == TYPE_ARRAY and v.size() == 3 and not v.any(func(x): return typeof(x) not in NUMBER_TYPES)


func _entry_errors(id: String, e: Dictionary) -> Array:
	var errs: Array = []
	var who := "Însoțitorul '%s': " % id
	var kind := str(e.get("kind", ""))
	if not kind in KINDS:
		errs.append(who + "'kind' trebuie să fie unul din %s." % ", ".join(KINDS))
	if not (_is_number(e.get("scale", null)) and e.scale > 0):
		errs.append(who + "'scale' trebuie să fie un număr pozitiv.")
	if not (_is_number(e.get("height", null)) and e.height > 0):
		errs.append(who + "'height' trebuie să fie un număr pozitiv (înălțimea din fișă, în unități de lume).")
	if e.has("rotationY") and not _is_number(e.rotationY):
		errs.append(who + "'rotationY' trebuie să fie un număr (grade).")
	if e.has("offset") and not _vec_ok(e.offset):
		errs.append(who + "'offset' trebuie să fie o listă de trei numere.")
	var model_path := path_of(str(e.get("model", "")))
	if str(e.get("model", "")).is_empty() or not str(e.model).get_extension().to_lower() in FORMATS:
		errs.append(who + "'model' lipsește sau are format neacceptat (acceptate: %s)." % ", ".join(FORMATS))
		return errs
	if not ResourceLoader.exists(model_path):
		errs.append(who + "fișierul '%s' lipsește sau Godot nu l-a importat." % model_path)
		return errs
	var node: Node = _scene(model_path).instantiate()
	errs.append_array(_part_errors(who, e, node, e.get("clips", {}), false))
	if e.has("pose") and (_player_of(node) == null or not _player_of(node).has_animation(str(e.pose))):
		errs.append(who + "'pose' (clipul de referință pentru accesorii) '%s' nu există în model." % e.pose)
	var rider_node: Node = null
	if kind == "rider":
		var r = e.get("rider", null)
		if typeof(r) != TYPE_DICTIONARY:
			errs.append(who + "un călăreț cere câmpul 'rider' (obiect).")
		else:
			errs.append_array(_rider_errors(who, e, r, node))
			var rp := path_of(str(r.get("model", "")))
			if ResourceLoader.exists(rp):
				rider_node = _scene(rp).instantiate()
	elif e.has("rider"):
		errs.append(who + "'rider' e permis doar la kind \"rider\".")
	var clips = e.get("clips", {})
	if typeof(clips) != TYPE_DICTIONARY:
		errs.append(who + "'clips' trebuie să fie un obiect {animație: intrare}.")
	else:
		errs.append_array(_clip_errors(who, clips, node, rider_node))
	node.free()
	if rider_node != null:
		rider_node.free()
	return errs


func _material_names(node: Node) -> Array:
	var names: Array = []
	for mi in node.find_children("*", "MeshInstance3D", true, false):
		if mi.mesh == null:
			continue
		for i in mi.mesh.get_surface_count():
			var m: Material = mi.mesh.surface_get_material(i)
			if m != null and not m.resource_name in names:
				names.append(m.resource_name)
	return names


## Paleta, nodurile ascunse și accesoriile unui model (al însoțitorului sau al călărețului).
func _part_errors(who: String, e: Dictionary, node: Node, _clips, is_rider: bool) -> Array:
	var errs: Array = []
	var pal = e.get("palette", {})
	if typeof(pal) != TYPE_DICTIONARY:
		errs.append(who + "'palette' trebuie să fie un obiect {material: culoare}.")
	else:
		var have := _material_names(node)
		for mat in pal:
			if not mat in have:
				errs.append(who + "materialul '%s' din paletă nu există în model; materiale: %s." % [mat, ", ".join(have)])
			if not (typeof(pal[mat]) == TYPE_STRING and Color.html_is_valid(pal[mat])):
				errs.append(who + "paleta, '%s': culoarea trebuie să fie hexazecimală." % mat)
	var hide = e.get("hide", [])
	if typeof(hide) != TYPE_ARRAY:
		errs.append(who + "'hide' trebuie să fie o listă de nume de noduri.")
	else:
		for n in hide:
			if node.find_child(str(n), true, false) == null:
				errs.append(who + "nodul '%s' din 'hide' nu există în model." % n)
	var sk := node.find_children("*", "Skeleton3D", true, false)
	var skeleton: Skeleton3D = sk[0] if sk.size() else null
	var list = e.get("attachments", [])
	if typeof(list) != TYPE_ARRAY:
		return errs + [who + "'attachments' trebuie să fie o listă de obiecte."]
	for i in list.size():
		var a = list[i]
		var w := who + ("(călăreț) " if is_rider else "") + "atașamentul %d: " % (i + 1)
		if typeof(a) != TYPE_DICTIONARY:
			errs.append(w + "trebuie să fie un obiect.")
			continue
		for k in a:
			if not k in ATTACH_KEYS:
				errs.append(w + "câmp necunoscut '%s' (acceptate: %s)." % [k, ", ".join(ATTACH_KEYS)])
		var file := str(a.get("file", ""))
		if file.is_empty() or not file.get_extension().to_lower() in FORMATS:
			errs.append(w + "'file' lipsește sau are format neacceptat.")
		elif not ResourceLoader.exists(path_of(file)):
			errs.append(w + "fișierul '%s' lipsește sau Godot nu l-a importat." % path_of(file))
		for k in ["offset", "rotation"]:
			if a.has(k) and not _vec_ok(a[k]):
				errs.append(w + "'%s' trebuie să fie o listă de trei numere." % k)
		if a.has("scale") and not (_is_number(a.scale) and a.scale > 0):
			errs.append(w + "'scale' trebuie să fie un număr pozitiv.")
		var bone := str(a.get("bone", ""))
		if bone.is_empty():
			errs.append(w + "'bone' lipsește (accesoriile merg pe un os).")
		elif skeleton == null:
			errs.append(w + "modelul nu are schelet.")
		elif skeleton.find_bone(bone) < 0:
			errs.append(w + "osul '%s' nu există; oase disponibile: %s." % [bone, ", ".join(Array(skeleton.get_concatenated_bone_names().split(",")))])
	return errs


func _rider_errors(who: String, e: Dictionary, r: Dictionary, mount: Node) -> Array:
	var errs: Array = []
	var w := who + "(călăreț) "
	var rp := path_of(str(r.get("model", "")))
	if not ResourceLoader.exists(rp):
		return [w + "modelul '%s' lipsește sau Godot nu l-a importat." % rp]
	if not (_is_number(r.get("scale", null)) and r.scale > 0):
		errs.append(w + "'scale' trebuie să fie un număr pozitiv.")
	if not _vec_ok(r.get("saddle", null)):
		errs.append(w + "'saddle' trebuie să fie o listă de trei numere (punctul șezutului față de osul calului, în unități de lume).")
	var node: Node = _scene(rp).instantiate()
	errs.append_array(_part_errors(who, r, node, {}, true))
	var msk := mount.find_children("*", "Skeleton3D", true, false)
	if msk.is_empty() or msk[0].find_bone(str(r.get("bone", ""))) < 0:
		errs.append(w + "osul calului '%s' nu există." % r.get("bone", ""))
	var rsk := node.find_children("*", "Skeleton3D", true, false)
	var player := _player_of(node)
	if rsk.is_empty() or player == null:
		errs.append(w + "modelul călărețului nu are schelet sau AnimationPlayer.")
	else:
		var hip := str(r.get("hips", "Hips"))
		if rsk[0].find_bone(hip) < 0:
			errs.append(w + "osul '%s' (șold) nu există." % hip)
		if not player.has_animation(str(r.get("pose", ""))):
			errs.append(w + "poza '%s' nu există în model (rulează tools/generate_companions.py)." % r.get("pose", ""))
		var arms = r.get("arm_bones", [])
		if typeof(arms) != TYPE_ARRAY or arms.is_empty():
			errs.append(w + "'arm_bones' trebuie să fie lista oaselor brațelor și ale trunchiului (filtrul pentru clipurile de pe brațe).")
		else:
			for b in arms:
				if rsk.size() and rsk[0].find_bone(str(b)) < 0:
					errs.append(w + "osul '%s' din 'arm_bones' nu există." % b)
	node.free()
	return errs


func _clip_errors(who: String, clips: Dictionary, node: Node, rider_node: Node) -> Array:
	var errs: Array = []
	var player := _player_of(node)
	var rider_player := _player_of(rider_node) if rider_node != null else null
	for a in clips:
		if not a in ANIMATIONS:
			errs.append(who + "animație necunoscută '%s' (acceptate: %s)." % [a, ", ".join(ANIMATIONS)])
	for a in ANIMATIONS:
		if not clips.has(a):
			errs.append(who + "animația '%s' nu are intrare în 'clips'." % a)
			continue
		var c = clips[a]
		var w := who + "animația '%s': " % a
		if typeof(c) != TYPE_DICTIONARY:
			errs.append(w + "trebuie să fie un obiect.")
			continue
		for k in c:
			if not k in CLIP_KEYS:
				errs.append(w + "câmp necunoscut '%s' (acceptate: %s)." % [k, ", ".join(CLIP_KEYS)])
		if c.has("procedural") and not str(c.procedural) in PROCEDURAL:
			errs.append(w + "'procedural' trebuie să fie unul din %s." % ", ".join(PROCEDURAL))
		if not c.has("clip") and not c.has("procedural"):
			errs.append(w + "cere 'clip' sau 'procedural'.")
		for k in ["after"]:
			if c.has(k) and not (_is_number(c[k]) and c[k] > 0):
				errs.append(w + "'after' trebuie să fie un număr pozitiv (secunde).")
		if c.has("repeat") and not (_is_number(c.repeat) and c.repeat >= 1 and c.repeat == int(c.repeat)):
			errs.append(w + "'repeat' trebuie să fie un număr întreg ≥ 1.")
		for k in ["hold", "alternate"]:
			if c.has(k) and typeof(c[k]) != TYPE_BOOL:
				errs.append(w + "'%s' trebuie să fie true sau false." % k)
		var names: Array = []
		for k in ["clip", "moving", "then_clip"]:
			if c.has(k):
				names.append(c[k])
		if c.has("variants"):
			if typeof(c.variants) != TYPE_ARRAY:
				errs.append(w + "'variants' trebuie să fie o listă de clipuri.")
			else:
				names.append_array(c.variants)
		for n in names:
			if player == null or not player.has_animation(str(n)):
				errs.append(w + "clipul '%s' nu există în model; clipuri: %s." % [n, ", ".join(Array(player.get_animation_list())) if player else "niciunul"])
		for k in ["rider", "arms"]:
			if c.has(k):
				if rider_player == null:
					errs.append(w + "'%s' cere un călăreț." % k)
				elif not rider_player.has_animation(str(c[k])):
					errs.append(w + "clipul '%s' nu există în modelul călărețului." % c[k])
		if rider_node != null and not c.has("rider"):
			errs.append(w + "la un călăreț fiecare animație spune și ce face omul ('rider').")
	return errs


static func _player_of(node: Node) -> AnimationPlayer:
	var found := node.find_children("*", "AnimationPlayer", true, false)
	return found[0] if found.size() else null


# ───────────────────────── construcție ─────────────────────────

## Materialele cu numele din `palette` primesc culoarea dată. Copii pe instanță (override pe suprafață): scena partajată rămâne neatinsă.
static func apply_palette(model: Node, palette: Dictionary) -> void:
	for mi in model.find_children("*", "MeshInstance3D", true, false):
		if mi.mesh == null:
			continue
		for i in mi.mesh.get_surface_count():
			var base: Material = mi.mesh.surface_get_material(i)
			if base != null and palette.has(base.resource_name) and base is BaseMaterial3D:
				var copy: BaseMaterial3D = base.duplicate()
				copy.albedo_color = Color.html(str(palette[base.resource_name]))
				mi.set_surface_override_material(i, copy)


## Piesele numite „glow …” strălucesc cu culoarea lor.
static func apply_glow(piece: Node, energy := 1.6) -> void:
	for mi in piece.find_children("glow*", "MeshInstance3D", true, false):
		if mi.mesh == null:
			continue
		for i in mi.mesh.get_surface_count():
			var base: Material = mi.mesh.surface_get_material(i)
			if base is BaseMaterial3D:
				var copy: BaseMaterial3D = base.duplicate()
				copy.emission_enabled = true
				copy.emission = copy.albedo_color
				copy.emission_energy_multiplier = energy
				mi.set_surface_override_material(i, copy)


## Transformarea scheletului față de rădăcina modelului (lanțul de noduri dintre ele), fără ca modelul să fie în arbore.
static func skeleton_to_root(model: Node, skeleton: Skeleton3D) -> Transform3D:
	var x := Transform3D.IDENTITY
	var p: Node = skeleton
	while p != model and p is Node3D:
		x = p.transform * x
		p = p.get_parent()
	return x


## Poziția de repaus a unui os în spațiul rădăcinii modelului (unități native).
static func bone_rest_in_root(model: Node, skeleton: Skeleton3D, bone: String) -> Transform3D:
	return skeleton_to_root(model, skeleton) * skeleton.get_bone_global_rest(skeleton.find_bone(bone))


## Atașează o piesă de un os. `offset` (unități de lume, axele modelului), `rotation` (grade) și `scale` (mărimea piesei în unități de lume)
## sunt față de poza osului în clipul „pose” al modelului (altfel, în repaus); piesa urmează apoi animația osului. `s` e scara modelului (nativ → lume).
func attach(model: Node3D, skeleton: Skeleton3D, a: Dictionary, s: float, posed := false) -> Node3D:
	var piece: Node3D = _scene(path_of(str(a.file))).instantiate()
	var rv := Vector3.ZERO
	if a.has("rotation"):
		rv = Vector3(float(a.rotation[0]), float(a.rotation[1]), float(a.rotation[2]))
	var off := Vector3.ZERO
	if a.has("offset"):
		off = Vector3(float(a.offset[0]), float(a.offset[1]), float(a.offset[2]))
	var k := float(a.get("scale", 1.0))
	var idx := skeleton.find_bone(str(a.bone))
	var ref: Transform3D = skeleton.get_bone_global_pose(idx) if posed else skeleton.get_bone_global_rest(idx)   # poza de referință: clipul „pose”
	var rest: Transform3D = skeleton_to_root(model, skeleton) * ref
	var want := Transform3D(Basis.from_euler(Vector3(deg_to_rad(rv.x), deg_to_rad(rv.y), deg_to_rad(rv.z))) * Basis.from_scale(Vector3.ONE * (k / s)), rest.origin + off / s)
	piece.transform = rest.affine_inverse() * want
	var ba := BoneAttachment3D.new()
	ba.bone_name = str(a.bone)
	skeleton.add_child(ba)
	ba.add_child(piece)
	piece.set_meta("accessory", true)
	apply_glow(piece)
	return piece


func _dress(model: Node3D, e: Dictionary, s: float) -> void:
	var posed := false
	var pl := _player_of(model)
	if e.has("pose") and pl != null and pl.has_animation(str(e.pose)):
		pl.autoplay = ""
		pl.play(str(e.pose))
		pl.advance(0.0)
		posed = true
	if e.has("palette"):
		apply_palette(model, e.palette)
	for n in e.get("hide", []):
		var h := model.find_child(str(n), true, false)
		if h is Node3D:
			h.visible = false
	var sk := model.find_children("*", "Skeleton3D", true, false)
	if sk.is_empty():
		return
	for a in e.get("attachments", []):
		if typeof(a) == TYPE_DICTIONARY and ResourceLoader.exists(path_of(str(a.get("file", "")))):
			attach(model, sk[0], a, s, posed)


## Construiește însoțitorul: {"node" (originea la tălpi, cu fața spre +Z înainte de rotationY), "player" (modelul sau calul),
## "rider_player" (omul de pe cal sau null), "rider_skeleton", "arm_bones", "clips", "height", "kind"}.
func build(id: String) -> Dictionary:
	var e: Dictionary = companions.get(id, {})
	var outer := Node3D.new()
	var path := path_of(str(e.get("model", ""))) if companions.has(id) else ""
	if path.is_empty() or not ResourceLoader.exists(path):
		var mi := MeshInstance3D.new()
		var cap := CapsuleMesh.new()
		cap.radius = 0.35
		cap.height = 1.6
		mi.mesh = cap
		mi.position.y = 0.8
		outer.add_child(mi)
		return {"node": outer, "player": null, "rider_player": null, "clips": {}, "height": 1.6, "kind": "human"}
	var s := float(e.scale)
	var model: Node3D = _scene(path).instantiate()
	_dress(model, e, s)
	var player := _player_of(model)   # înainte de atașarea călărețului, ca să nu-l găsească pe al lui
	var rider_player: AnimationPlayer = null
	var rider_skeleton: Skeleton3D = null
	var arm_bones: Array = []
	if e.get("kind", "") == "rider" and typeof(e.get("rider", null)) == TYPE_DICTIONARY:
		var r: Dictionary = e.rider
		var rp := path_of(str(r.model))
		var mount_sk: Skeleton3D = model.find_children("*", "Skeleton3D", true, false)[0]
		var rs := float(r.scale)
		var rider: Node3D = _scene(rp).instantiate()
		_dress(rider, r, rs)   # „pose” = poza de călare: accesoriile se așază față de ea
		rider_player = _player_of(rider)
		rider_skeleton = rider.find_children("*", "Skeleton3D", true, false)[0]
		arm_bones = r.get("arm_bones", [])
		# omul ia poza de călare și se așază cu șoldul în punctul șezutului, în spațiul nativ al calului
		rider_player.autoplay = ""
		rider_player.play(str(r.pose))
		rider_player.advance(0.0)
		var hips := str(r.get("hips", "Hips"))
		var hip_pose: Transform3D = skeleton_to_root(rider, rider_skeleton) * rider_skeleton.get_bone_global_pose(rider_skeleton.find_bone(hips))
		var rel := rs / s
		var saddle := Vector3(float(r.saddle[0]), float(r.saddle[1]), float(r.saddle[2]))
		var bone_rest := bone_rest_in_root(model, mount_sk, str(r.bone))
		var want := Transform3D(Basis.from_scale(Vector3.ONE * rel), bone_rest.origin + saddle / s - hip_pose.origin * rel)
		var holder := BoneAttachment3D.new()
		holder.bone_name = str(r.bone)
		mount_sk.add_child(holder)
		rider.transform = (skeleton_to_root(model, mount_sk) * mount_sk.get_bone_global_rest(mount_sk.find_bone(str(r.bone)))).affine_inverse() * want
		holder.add_child(rider)
		rider.set_meta("rider", true)
	var rot := deg_to_rad(float(e.get("rotationY", 0.0)))
	var wrap := Node3D.new()
	wrap.basis = Basis(Vector3.UP, rot).scaled(Vector3.ONE * s)
	var off := Vector3.ZERO
	if e.has("offset"):
		off = Vector3(float(e.offset[0]), float(e.offset[1]), float(e.offset[2]))
	wrap.position = off
	outer.add_child(wrap)
	wrap.add_child(model)
	if player != null:
		player.autoplay = ""
		var looped: Array = []
		for a in ["idle", "walk", "run"]:
			looped.append(e.clips[a].clip)
		for c in e.clips.values():
			for k in ["clip", "moving", "then_clip"]:
				if c.has(k) and player.has_animation(str(c[k])):
					player.get_animation(str(c[k])).loop_mode = Animation.LOOP_LINEAR if c[k] in looped else Animation.LOOP_NONE
			for v in c.get("variants", []):
				if player.has_animation(str(v)):
					player.get_animation(str(v)).loop_mode = Animation.LOOP_NONE
	if rider_player != null:
		rider_player.get_animation(str(e.rider.pose)).loop_mode = Animation.LOOP_LINEAR
	return {"node": outer, "player": player, "rider_player": rider_player, "rider_skeleton": rider_skeleton, "arm_bones": arm_bones,
		"clips": e.clips, "height": float(e.height), "kind": str(e.kind)}
