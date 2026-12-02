extends SceneTree
## Generează modelul de probă riggat și animat (un Skeleton3D cu două oase, o plasă cu skin, clipurile idle, attack, death)
## și îl exportă ca GLB. Rulare (o dată; fișierul rezultat se comite):
##   godot --headless --path game --script res://tests/make_fixture.gd
## apoi: godot --headless --path game --import   (creează fișierul .import)

const OUT := "res://tests/fixtures/rigged.glb"


func _initialize() -> void:
	var root := Node3D.new()
	root.name = "Rigged"
	var skeleton := Skeleton3D.new()
	skeleton.name = "Skeleton3D"
	root.add_child(skeleton)
	skeleton.add_bone("root")
	skeleton.add_bone("spine")
	skeleton.set_bone_parent(1, 0)
	skeleton.set_bone_rest(0, Transform3D.IDENTITY)
	skeleton.set_bone_rest(1, Transform3D(Basis.IDENTITY, Vector3(0, 1, 0)))
	skeleton.reset_bone_poses()

	# O cutie înaltă de 2, cu originea la tălpi; jumătatea de sus urmează osul „spine”.
	var box := BoxMesh.new()
	box.size = Vector3(0.8, 2.0, 0.5)
	box.subdivide_height = 4
	var arrays := box.get_mesh_arrays()
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var bones := PackedInt32Array()
	var weights := PackedFloat32Array()
	for i in verts.size():
		verts[i].y += 1.0
		var w := clampf((verts[i].y - 0.5) / 1.0, 0.0, 1.0)
		bones.append_array(PackedInt32Array([0, 1, 0, 0]))
		weights.append_array(PackedFloat32Array([1.0 - w, w, 0.0, 0.0]))
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_BONES] = bones
	arrays[Mesh.ARRAY_WEIGHTS] = weights
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var skin := Skin.new()
	skin.add_bind(0, Transform3D.IDENTITY)
	skin.add_bind(1, Transform3D(Basis.IDENTITY, Vector3(0, -1, 0)))
	var mi := MeshInstance3D.new()
	mi.name = "Body"
	mi.mesh = mesh
	mi.skin = skin
	skeleton.add_child(mi)
	mi.skeleton = NodePath("..")

	var player := AnimationPlayer.new()
	player.name = "AnimationPlayer"
	root.add_child(player)
	var lib := AnimationLibrary.new()
	lib.add_animation("idle", _clip(1.0, [["Skeleton3D:spine", [[0.0, Vector3.ZERO], [0.5, Vector3(0, 0, 0.12)], [1.0, Vector3.ZERO]]]]))
	lib.add_animation("attack", _clip(0.4, [["Skeleton3D:spine", [[0.0, Vector3.ZERO], [0.2, Vector3(0.7, 0, 0)], [0.4, Vector3.ZERO]]]]))
	lib.add_animation("death", _clip(0.6, [["Skeleton3D:root", [[0.0, Vector3.ZERO], [0.6, Vector3(-PI / 2, 0, 0)]]]]))
	player.add_animation_library("", lib)

	_own(root, root)
	var state := GLTFState.new()
	var doc := GLTFDocument.new()
	var err := doc.append_from_scene(root, state)
	if err == OK:
		err = doc.write_to_filesystem(state, ProjectSettings.globalize_path(OUT))
	print("export %s: %s" % [OUT, "OK" if err == OK else "eroare %d" % err])
	root.free()
	quit(0 if err == OK else 1)


## Un clip cu piste de rotație: tracks = [[cale, [[timp, euler], ...]], ...]
func _clip(length: float, tracks: Array) -> Animation:
	var a := Animation.new()
	a.length = length
	for t in tracks:
		var idx := a.add_track(Animation.TYPE_ROTATION_3D)
		a.track_set_path(idx, NodePath(t[0]))
		for k in t[1]:
			a.rotation_track_insert_key(idx, k[0], Quaternion.from_euler(k[1]))
	return a


func _own(node: Node, owner_node: Node) -> void:
	for c in node.get_children():
		c.owner = owner_node
		_own(c, owner_node)
