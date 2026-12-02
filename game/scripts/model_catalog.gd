extends RefCounted
## Catalogul modelelor de unități (pasul 08a): fiecare formă din date primește un fișier 3D (GLB, glTF sau FBX),
## o scară, o rotație, un decalaj și o hartă de animații. Formatul și pașii pentru un model nou: DESIGN.md.

const PATH := "res://data/models.json"
const EVENTS := ["idle", "move", "attack", "cast", "hit", "death", "evolve"]
const LOOPING := ["idle", "move"]
const FORMATS := ["glb", "gltf", "fbx"]
const NUMBER_TYPES := [TYPE_INT, TYPE_FLOAT]
const ATTACH_KEYS := ["file", "bone", "node", "offset", "rotation", "scale"]

var folder := "res://models"
var fit := {"height": 1.6, "width": 1.9}   # încadrarea automată: înălțime și lățime maxime, în unități de model
var forms := {}                              # cheia formei -> intrarea din fișier
var parse_errors: Array = []
var _scenes := {}


static func load_file(path := PATH):
	var catalog = new()
	var text := FileAccess.get_file_as_string(path)
	if text.is_empty():
		catalog.parse_errors.append("Fișierul de modele '%s' lipsește sau e gol." % path)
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
	var f = data.get("fit", {})
	if typeof(f) == TYPE_DICTIONARY:
		for k in ["height", "width"]:
			if f.has(k) and typeof(f[k]) in NUMBER_TYPES and f[k] > 0:
				fit[k] = float(f[k])
	var all = data.get("forms", {})
	if typeof(all) != TYPE_DICTIONARY:
		parse_errors.append("Câmpul 'forms' din fișierul de modele trebuie să fie un obiect {formă: intrare}.")
		return
	for key in all:
		if typeof(all[key]) == TYPE_DICTIONARY:
			forms[key] = all[key]
		else:
			parse_errors.append("Forma '%s': intrarea trebuie să fie un obiect." % key)


func path_of(key: String) -> String:
	var m := str(forms[key].get("model", ""))
	return m if m.begins_with("res://") else folder.path_join(m)


## Lista erorilor de date (goală = totul în regulă). `form_keys`: formele din reguli, fiecare cu intrare obligatorie.
func validate(form_keys: Array) -> Array:
	var errs: Array = parse_errors.duplicate()
	for key in form_keys:
		if not forms.has(key):
			errs.append("Forma '%s' nu are intrare în models.json." % key)
	for key in forms:
		errs.append_array(_entry_errors(key, forms[key]))
	return errs


func _entry_errors(key: String, e: Dictionary) -> Array:
	var errs: Array = []
	var who := "Forma '%s': " % key
	var model := str(e.get("model", ""))
	if model.is_empty():
		return [who + "câmpul 'model' lipsește."]
	var ext := model.get_extension().to_lower()
	if not ext in FORMATS:
		errs.append(who + "format neacceptat '.%s' (acceptate: %s)." % [ext, ", ".join(FORMATS)])
	for k in ["scale", "barHeight"]:
		if e.has(k) and not (typeof(e[k]) in NUMBER_TYPES and e[k] > 0):
			errs.append(who + "'%s' trebuie să fie un număr pozitiv." % k)
	if e.has("rotationY") and typeof(e.rotationY) not in NUMBER_TYPES:
		errs.append(who + "'rotationY' trebuie să fie un număr (grade).")
	if e.has("offset"):
		var o = e.offset
		if typeof(o) != TYPE_ARRAY or o.size() != 3 or o.any(func(x): return typeof(x) not in NUMBER_TYPES):
			errs.append(who + "'offset' trebuie să fie o listă de trei numere [x, y, z].")
	if e.has("ground") and typeof(e.ground) != TYPE_BOOL:
		errs.append(who + "'ground' trebuie să fie true sau false.")
	if e.has("tint") and not (typeof(e.tint) == TYPE_STRING and Color.html_is_valid(e.tint)):
		errs.append(who + "'tint' trebuie să fie o culoare hexazecimală, de exemplu \"#a8ffa0\".")
	var anims = e.get("animations", {})
	if typeof(anims) != TYPE_DICTIONARY:
		return errs + [who + "'animations' trebuie să fie un obiect {eveniment: nume de clip}."]
	errs.append_array(_attachment_errors(key, e))
	for ev in anims:
		if not ev in EVENTS:
			errs.append(who + "eveniment de animație necunoscut '%s' (acceptate: %s)." % [ev, ", ".join(EVENTS)])
		elif typeof(anims[ev]) != TYPE_STRING or anims[ev].is_empty():
			errs.append(who + "animația pentru '%s' trebuie să fie numele unui clip." % ev)
	var path := path_of(key)
	if not ResourceLoader.exists(path):
		errs.append(who + "fișierul '%s' lipsește sau Godot nu l-a importat (deschide proiectul o dată în editor sau rulează `godot --headless --path game --import`)." % path)
		return errs
	if not anims.is_empty() and errs.is_empty():
		var node: Node = _scene(path).instantiate()
		var player := _player_of(node)
		if player == null:
			errs.append(who + "'animations' cere clipuri, dar modelul nu are AnimationPlayer.")
		else:
			var have := Array(player.get_animation_list())
			for ev in anims:
				if not player.has_animation(anims[ev]):
					errs.append(who + "clipul '%s' (pentru '%s') nu există în fișier; clipuri disponibile: %s." % [anims[ev], ev, ", ".join(have) if have.size() else "niciunul"])
		node.free()
	return errs


## Verifică câmpul `attachments` (G5): listă de {file, bone | node, offset, rotation, scale}. Forma erorii: "Forma 'x': atașamentul 2: …".
func _attachment_errors(key: String, e: Dictionary) -> Array:
	var errs: Array = []
	if not e.has("attachments"):
		return errs
	var list = e.attachments
	var who := "Forma '%s': " % key
	if typeof(list) != TYPE_ARRAY:
		return [who + "'attachments' trebuie să fie o listă de obiecte."]
	var skeleton: Skeleton3D = null
	var model_node: Node = null
	var model_path := path_of(key)
	if ResourceLoader.exists(model_path):
		model_node = _scene(model_path).instantiate()
		var sk := model_node.find_children("*", "Skeleton3D", true, false)
		skeleton = sk[0] if sk.size() else null
	for i in list.size():
		var a = list[i]
		var w := who + "atașamentul %d: " % (i + 1)
		if typeof(a) != TYPE_DICTIONARY:
			errs.append(w + "trebuie să fie un obiect.")
			continue
		for k in a:
			if not k in ATTACH_KEYS:
				errs.append(w + "câmp necunoscut '%s' (acceptate: %s)." % [k, ", ".join(ATTACH_KEYS)])
		var file := str(a.get("file", ""))
		if file.is_empty():
			errs.append(w + "câmpul 'file' lipsește.")
		elif not file.get_extension().to_lower() in FORMATS:
			errs.append(w + "format neacceptat '.%s' (acceptate: %s)." % [file.get_extension().to_lower(), ", ".join(FORMATS)])
		elif not ResourceLoader.exists(attachment_path(file)):
			errs.append(w + "fișierul '%s' lipsește sau Godot nu l-a importat." % attachment_path(file))
		for k in ["offset", "rotation"]:
			if a.has(k):
				var o = a[k]
				if typeof(o) != TYPE_ARRAY or o.size() != 3 or o.any(func(x): return typeof(x) not in NUMBER_TYPES):
					errs.append(w + "'%s' trebuie să fie o listă de trei numere [x, y, z]." % k)
		if a.has("scale") and not (typeof(a.scale) in NUMBER_TYPES and a.scale > 0):
			errs.append(w + "'scale' trebuie să fie un număr pozitiv.")
		if a.has("bone") and a.has("node"):
			errs.append(w + "'bone' și 'node' se exclud (alege unul).")
		elif a.has("bone"):
			if typeof(a.bone) != TYPE_STRING or str(a.bone).is_empty():
				errs.append(w + "'bone' trebuie să fie numele unui os.")
			elif model_node != null and skeleton == null:
				errs.append(w + "cere osul '%s', dar modelul nu are schelet (scoate 'bone' ca să meargă de rădăcină)." % a.bone)
			elif skeleton != null and skeleton.find_bone(str(a.bone)) < 0:
				errs.append(w + "osul '%s' nu există; oase disponibile: %s." % [a.bone, ", ".join(Array(skeleton.get_concatenated_bone_names().split(",")))])
		elif a.has("node"):
			if typeof(a.node) != TYPE_STRING or str(a.node).is_empty():
				errs.append(w + "'node' trebuie să fie numele unui nod.")
			elif model_node != null and model_node.find_child(str(a.node), true, false) == null:
				errs.append(w + "nodul '%s' nu există în model." % a.node)
	if model_node != null:
		model_node.free()
	return errs


## Calea unui accesoriu: relativă la `folder` sau `res://…` întreagă.
func attachment_path(file: String) -> String:
	return file if file.begins_with("res://") else folder.path_join(file)


## Atașează accesoriile formei. `offset`, `rotation` și `scale` sunt în cadrul jocului (x dreapta, y sus, z spre adversar) și în
## unitățile de după scara formei; metoda le convertește în cadrul modelului (rotationY și scara formei). Fără `bone`/`node`
## accesoriul merge de rădăcina modelului; cu `bone`, printr-un BoneAttachment3D, deci urmează animația.
func _attach_all(model: Node3D, e: Dictionary, rot: float, s: float) -> void:
	var list = e.get("attachments", [])
	if typeof(list) != TYPE_ARRAY:
		return
	var skeleton: Skeleton3D = null
	var sk := model.find_children("*", "Skeleton3D", true, false)
	if sk.size():
		skeleton = sk[0]
	var undo := Basis(Vector3.UP, -rot)
	for a in list:
		if typeof(a) != TYPE_DICTIONARY or not ResourceLoader.exists(attachment_path(str(a.get("file", "")))):
			continue
		var piece: Node3D = _scene(attachment_path(str(a.file))).instantiate()
		var off := Vector3.ZERO
		if a.has("offset") and a.offset is Array and a.offset.size() == 3:
			off = Vector3(float(a.offset[0]), float(a.offset[1]), float(a.offset[2]))
		var rv := Vector3.ZERO
		if a.has("rotation") and a.rotation is Array and a.rotation.size() == 3:
			rv = Vector3(float(a.rotation[0]), float(a.rotation[1]), float(a.rotation[2]))
		var k := float(a.get("scale", 1.0))
		var euler := Basis.from_euler(Vector3(deg_to_rad(rv.x), deg_to_rad(rv.y), deg_to_rad(rv.z)))
		piece.basis = undo * euler * Basis.from_scale(Vector3.ONE * (k / s))
		piece.position = undo * off / s
		var parent: Node = model
		if a.has("bone") and skeleton != null and skeleton.find_bone(str(a.bone)) >= 0:
			var ba := BoneAttachment3D.new()
			ba.bone_name = str(a.bone)
			skeleton.add_child(ba)
			parent = ba
		elif a.has("node"):
			var n := model.find_child(str(a.node), true, false)
			if n != null:
				parent = n
		parent.add_child(piece)
		piece.set_meta("accessory", true)


func _scene(path: String) -> PackedScene:
	if not _scenes.has(path):
		_scenes[path] = load(path) as PackedScene
	return _scenes[path]


static func _player_of(node: Node) -> AnimationPlayer:
	var found := node.find_children("*", "AnimationPlayer", true, false)
	return found[0] if found.size() else null


## Înmulțește albedo-ul fiecărui material cu `tint`. Materialele se copiază pe instanță (override pe suprafață),
## ca scena încărcată, partajată între instanțe, să rămână neatinsă. Plasă fără material: material nou cu culoarea.
static func apply_tint(model: Node, tint: Color) -> void:
	var meshes := model.find_children("*", "MeshInstance3D", true, false)
	if model is MeshInstance3D:
		meshes.append(model)
	for mi in meshes:
		if mi.mesh == null:
			continue
		for i in mi.mesh.get_surface_count():
			var mat: Material = mi.get_active_material(i)
			var copy: BaseMaterial3D
			if mat is BaseMaterial3D:
				copy = mat.duplicate()
				copy.albedo_color = copy.albedo_color * tint
			else:
				copy = StandardMaterial3D.new()
				copy.albedo_color = tint
			mi.set_surface_override_material(i, copy)


## Cutia modelului în spațiul rotit al modelului, calculată fără ca nodul să fie în arbore.
static func measure(model: Node3D, rot_y: float) -> AABB:
	var rot := Transform3D(Basis(Vector3.UP, rot_y), Vector3.ZERO)
	var box := AABB()
	var first := true
	var meshes := model.find_children("*", "MeshInstance3D", true, false)
	if model is MeshInstance3D:
		meshes.append(model)
	for mi in meshes:
		var x := Transform3D.IDENTITY
		var p: Node = mi
		while p != model and p is Node3D:
			x = p.transform * x
			p = p.get_parent()
		var b: AABB = rot * x * mi.get_aabb()
		box = b if first else box.merge(b)
		first = false
	return box


## Construiește modelul unei forme, încadrat și cu originea la tălpi (dacă `ground`). Rezultat:
## {"node", "height" (unități de model, fără mărirea din joc), "player", "clips" {eveniment: clip}}.
## O formă invalidă primește o capsulă, ca jocul să nu cadă (eroarea e raportată de `validate`).
func build(key: String) -> Dictionary:
	var e: Dictionary = forms.get(key, {})
	var path := path_of(key) if forms.has(key) else ""
	var scene: PackedScene = _scene(path) if not path.is_empty() and ResourceLoader.exists(path) else null
	var outer := Node3D.new()
	if scene == null:
		var mi := MeshInstance3D.new()
		var cap := CapsuleMesh.new()
		cap.radius = 0.45
		cap.height = 1.4
		mi.mesh = cap
		mi.position.y = 0.7
		outer.add_child(mi)
		return {"node": outer, "height": 1.4, "player": null, "clips": {}}
	var model: Node3D = scene.instantiate()
	if e.has("tint") and typeof(e.tint) == TYPE_STRING and Color.html_is_valid(e.tint):
		apply_tint(model, Color.html(e.tint))
	var rot := deg_to_rad(float(e.get("rotationY", 0.0)))
	var box := measure(model, rot)
	var s := 1.0
	if e.has("scale"):
		s = float(e.scale)
	else:
		var wide := maxf(box.size.x, box.size.z)
		var limits: Array = []
		if box.size.y > 0.0001:
			limits.append(fit.height / box.size.y)
		if wide > 0.0001:
			limits.append(fit.width / wide)
		s = limits.min() if limits.size() else 1.0
	_attach_all(model, e, rot, s)
	var shift := Vector3.ZERO
	if e.get("ground", true):
		shift = -Vector3(box.position.x + box.size.x * 0.5, box.position.y, box.position.z + box.size.z * 0.5)
	var off := Vector3.ZERO
	if e.has("offset"):
		off = Vector3(float(e.offset[0]), float(e.offset[1]), float(e.offset[2]))
	var wrap := Node3D.new()
	wrap.basis = Basis(Vector3.UP, rot).scaled(Vector3.ONE * s)
	wrap.position = shift * s + off
	outer.add_child(wrap)
	wrap.add_child(model)
	var height: float = float(e.barHeight) if e.has("barHeight") else (box.end.y + shift.y) * s + off.y
	var player := _player_of(model)
	var clips := {}
	if player != null:
		player.autoplay = ""
		var wanted = e.get("animations", {})
		for ev in wanted:
			if player.has_animation(wanted[ev]):
				clips[ev] = wanted[ev]
				player.get_animation(wanted[ev]).loop_mode = Animation.LOOP_LINEAR if ev in LOOPING else Animation.LOOP_NONE
	return {"node": outer, "height": height, "player": player if clips.size() else null, "clips": clips}
