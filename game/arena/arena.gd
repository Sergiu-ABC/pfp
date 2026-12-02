class_name Arena
extends Node3D
## Arena plutitoare (pasul A1, docs/ARENA.md): o platformă de piatră sculptată deasupra unei mări de nori, cu podiumul
## tablei, pervazul băncii, inelul de mers, insule în straturi, cascade, cristale, felinare, păsări și ceață de adâncime.
## Tabla, banca, avatarul și camera rămân la coordonatele de azi. Insula G2 s-a scos (calea „a” din fișă).
## Surse CC0 (game/LIMITE.md): texturi Poly Haven (pavaj, ramă, stâncă), vegetație Quaternius Stylized Nature MegaKit,
## piese Quaternius Ultimate Modular Ruins. Static, decorul se unește pe material (SurfaceTool) și pe model (MultiMesh).
## Low: silueta întreagă, ceața de adâncime și textura care curge pe cascade; fără particule, ceață volumetrică, lumini
## punctiforme, păsări, umbre de decor, hărți de normale, legănare și mișcarea norilor-puf.

const SKY := ["res://arena/sky/kloofendal_48d_partly_cloudy_puresky_1k.hdr", "res://arena/sky/venice_sunset_1k.hdr"]
const TEX := "res://arena/textures/"
const NATURE := "res://arena/nature/"
const RUINS := "res://arena/ruins/"
const SWAY_SHADER := preload("res://arena/shaders/sway.gdshader")
const FALL_SHADER := preload("res://arena/shaders/waterfall.gdshader")
const GROUND_Y := -0.32
const P_CENTER := Vector3(0, 0, 1.0)
const P_HALF := Vector2(11.4, 10.6)     # semiaxele platformei (superelipsă de ordin 3); inelul de mers e în interior
const CLOUD_Y := -16.0
## Lumina și cerul (din G2): soare, contralumină, ambient, rotația cerului.
const VARIANTS := [
	{"sun": Color(1.0, 0.93, 0.84), "sun_e": 1.35, "rim": Color(0.6, 0.74, 1.0), "amb": Color(0.52, 0.6, 0.78), "amb_e": 0.5,
		"sky_rot": 0.0, "sky_e": 1.0},
	{"sun": Color(1.0, 0.66, 0.42), "sun_e": 1.2, "rim": Color(0.55, 0.5, 0.9), "amb": Color(0.62, 0.52, 0.72), "amb_e": 0.55,
		"sky_rot": 2.4, "sky_e": 0.9},
]
## Paleta din fișă (zi, amurg). Culorile texturate se împart la luminozitatea medie a texturii (TEX_MEAN).
const PAL := [
	{"paving": Color("#C2B59E"), "trim": Color("#8C8785"), "bed": Color("#4D4A4F"), "rock": Color("#998778"), "rock_low": Color("#666173"),
		"moss": Color("#5C8F47"), "wood": Color(0.48, 0.33, 0.2), "cloud": Color("#F2F7FF"), "cloud_dark": Color("#ADC4E6"),
		"fog": Color("#B8CFF0"), "far": Color(0.62, 0.7, 0.84), "crystal": Color("#73E0FF"), "crystal_e": 0.7, "lantern": Color("#FFC773"),
		"lantern_e": 0.3, "fall": Color(0.62, 0.82, 1.0, 0.72), "bird": Color(0.2, 0.2, 0.24), "foliage": Color(1, 1, 1), "light_e": 0.0},
	{"paving": Color("#949AB3"), "trim": Color("#707085"), "bed": Color("#423D4D"), "rock": Color("#8F7575"), "rock_low": Color("#524766"),
		"moss": Color("#4D754D"), "wood": Color(0.44, 0.29, 0.2), "cloud": Color("#FFCCAD"), "cloud_dark": Color("#947AA8"),
		"fog": Color("#A88AAD"), "far": Color(0.5, 0.42, 0.6), "crystal": Color("#8CCCFF"), "crystal_e": 2.4, "lantern": Color("#FFB35C"),
		"lantern_e": 3.2, "fall": Color(0.78, 0.74, 0.95, 0.72), "bird": Color(0.16, 0.13, 0.2), "foliage": Color(0.84, 0.8, 0.92), "light_e": 1.0},
]
const TEX_MEAN := 0.79
## Insulele apropiate: poziția (vârful), raza, ce poartă. Toate stau mai jos decât platforma, ca să se vadă din unghiul de 55°.
const NEAR := [
	{"pos": Vector3(-18.5, -2.8, 0.5), "r": 3.4, "trees": ["CommonTree_1", "Pine_1"], "fall": true},
	{"pos": Vector3(18.0, -1.8, -3.5), "r": 3.0, "ruin": true},
	{"pos": Vector3(-5.0, -6.5, -19.0), "r": 4.2, "trees": ["TwistedTree_3", "Pine_5", "CommonTree_3"], "fall": true},
	{"pos": Vector3(13.0, -8.5, -16.0), "r": 2.6, "crystal": true, "trees": ["Pine_5"]},
	{"pos": Vector3(-17.0, -9.0, 15.0), "r": 2.3, "trees": ["CommonTree_3"]},
	{"pos": Vector3(18.0, -10.5, 13.0), "r": 2.0, "crystal": true},
]
## Insulele îndepărtate: se văd la zoomul depărtat, estompate de ceață.
const FAR := [
	{"pos": Vector3(-40, -9.0, -30), "r": 8.0}, {"pos": Vector3(32, -11.0, -44), "r": 10.0}, {"pos": Vector3(2, -12.0, -62), "r": 12.0},
	{"pos": Vector3(-58, -10.0, 4), "r": 9.0}, {"pos": Vector3(54, -9.5, -6), "r": 8.5}, {"pos": Vector3(-26, -13.0, -58), "r": 7.0},
]
## Modelele care se leagănă (Medium/High).
const SWAYING := ["CommonTree_1", "CommonTree_3", "Pine_1", "Pine_5", "TwistedTree_3", "Bush_Common", "Bush_Common_Flowers",
	"Grass_Wispy_Short", "Grass_Common_Tall", "Flower_3_Group", "Fern_1"]

var level := 0
var variant := -1
var stage := 0
var forced := -1                  # --arena=0|1 (probe)
var env: Environment
var sun: DirectionalLight3D
var rim: DirectionalLight3D
var meshes: Array[GeometryInstance3D] = []   # decorul static: umbrele depind de nivel

var _headless := false
var _mat_cache := {}
var _sky_cache := {}
var _tinted: Array = []          # [material, cheie, texturat] recolorate la schimbarea variantei
var _stone: Array[StandardMaterial3D] = []   # materialele cu hartă de normale (Medium/High)
var _batch := {}                 # id material + umbră → [SurfaceTool, material, umbră]
var _props := {}                 # cale model → [Transform3D]
var _foliage: Array = []         # [MultiMeshInstance3D, plasa de bază, plasa cu legănare]
var _foliage_mats: Array = []    # materialele vegetației (copii), nuanțate la amurg
var _cloud_ramp: Gradient
var _sea_mat: StandardMaterial3D
var _falls: Array[ShaderMaterial] = []
var _splash: Array[GPUParticles3D] = []
var _lights: Array[OmniLight3D] = []   # cristale și felinare (Medium/High)
var _fog_vols: Array[FogVolume] = []
var _fog_mat: FogMaterial
var _puffs: MultiMesh
var _puff_base: Array = []       # [unghi, distanța, înălțimea, scara, viteza]
var _bobbing: Array = []         # [nod, înălțimea de bază, faza]
var _birds: Array = []           # [nod, raza, înălțimea, viteza, faza]
var _t := 0.0


## `bench_center` și `bench_len`: poziția și lungimea băncii, ca pervazul să-i stea dedesubt.
func setup(p_env: Environment, p_sun: DirectionalLight3D, p_rim: DirectionalLight3D, bench_center: Vector3, bench_len: float, p_level: int) -> void:
	env = p_env
	sun = p_sun
	rim = p_rim
	level = p_level
	_headless = DisplayServer.get_name() == "headless"
	_build_island()
	_build_water()
	_build_bridge(bench_center, bench_len)
	_scatter()
	_flush()
	set_level(p_level)
	set_variant(maxi(forced, 0))


# ───────────────────────── Materiale ─────────────────────────

## Material recolorat după variantă. `tex` = numele texturii Poly Haven (fără sufix), cu hartă de normale la Medium/High.
## `scale` = repetiția texturii pe unitate; `planar` = UV-urile plasei (pavajul), altfel triplanar în coordonate de lume.
func _tm(key: String, tex := "", scale := 0.3, planar := false, emit := false, unshaded := false) -> StandardMaterial3D:
	var sig := "%s|%s|%s|%s|%s|%s" % [key, tex, scale, planar, emit, unshaded]
	if _mat_cache.has(sig):   # același material → același lot (mai puține apeluri de desenare)
		return _mat_cache[sig]
	var m := StandardMaterial3D.new()
	_mat_cache[sig] = m
	m.roughness = 0.92
	if tex != "":
		m.albedo_texture = load(TEX + tex + "_diff.jpg")
		m.normal_texture = load(TEX + tex + "_nor_gl.jpg")
		m.normal_scale = 0.8
		m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
		if planar:
			m.uv1_scale = Vector3(scale, scale, 1)
		else:
			m.uv1_triplanar = true
			m.uv1_world_triplanar = true
			m.uv1_triplanar_sharpness = 4.0
			m.uv1_scale = Vector3.ONE * scale
		_stone.append(m)
	if emit:
		m.emission_enabled = true
	if unshaded:
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_tinted.append([m, key, tex != ""])
	_tint(m, key, tex != "", PAL[maxi(variant, 0)])   # și materialele create după setup (rama din build_dais)
	return m


func _tint(m: StandardMaterial3D, key: String, textured: bool, d: Dictionary) -> void:
	var c: Color = d[key]
	if textured:
		c = Color(minf(c.r / TEX_MEAN, 1.0), minf(c.g / TEX_MEAN, 1.0), minf(c.b / TEX_MEAN, 1.0))
	m.albedo_color = c
	if m.emission_enabled:
		m.emission = Color(c.r, c.g, c.b)
		m.emission_energy_multiplier = d.lantern_e if key == "lantern" else (d.crystal_e if key == "crystal" else 0.25)


## Textură de zgomot procedurală (norii, apa cascadelor, mușchiul); `lo` = cât de închise sunt golurile.
func _noise_tex(freq: float, seamless := false, lo := 0.62) -> NoiseTexture2D:
	var n := FastNoiseLite.new()
	n.frequency = freq
	var tex := NoiseTexture2D.new()
	tex.noise = n
	tex.width = 256
	tex.height = 256
	tex.seamless = seamless
	var ramp := Gradient.new()
	ramp.set_color(0, Color(lo, lo, lo))
	ramp.set_color(1, Color.WHITE)
	tex.color_ramp = ramp
	return tex


# ───────────────────────── Plase unite ─────────────────────────

## Adaugă o plasă statică la lotul materialului ei. Loturile devin câte un MeshInstance3D la `_flush`.
func _put(mesh: Mesh, mat: Material, xf := Transform3D.IDENTITY, shadow := true) -> void:
	var key := mat.get_instance_id() * 2 + (1 if shadow else 0)
	if not _batch.has(key):
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		_batch[key] = [st, mat, shadow]
	(_batch[key][0] as SurfaceTool).append_from(mesh, 0, xf)


func _at(pos: Vector3, yaw := 0.0, s := Vector3.ONE) -> Transform3D:
	return Transform3D(Basis(Vector3.UP, yaw).scaled(s), pos)


## Un model (glTF sau FBX) pus în decor; toate copiile unui model devin un singur MultiMesh.
func _prop(path: String, xf: Transform3D) -> void:
	if not _props.has(path):
		_props[path] = []
	_props[path].append(xf)


func _flush() -> void:
	for key in _batch:
		var e: Array = _batch[key]
		var mi := MeshInstance3D.new()
		mi.mesh = (e[0] as SurfaceTool).commit()
		mi.material_override = e[1]
		if not e[2]:
			mi.set_meta("no_shadow", true)
		add_child(mi)
		meshes.append(mi)
	_batch.clear()
	for path in _props:
		var scene := (load(path) as PackedScene).instantiate() as Node3D
		var name := String(path).get_file().get_basename()
		_flush_model(scene, Transform3D.IDENTITY, _props[path], name in SWAYING, path.begins_with(NATURE))
		scene.free()
	_props.clear()
	set_level(level)


func _flush_model(node: Node, parent: Transform3D, xfs: Array, swaying: bool, nature: bool) -> void:
	var local := parent * (node as Node3D).transform if node is Node3D else parent
	if node is MeshInstance3D and (node as MeshInstance3D).mesh != null:
		var base := ((node as MeshInstance3D).mesh as Mesh).duplicate() as Mesh
		var sway_mesh: Mesh = null
		if nature:
			for si in base.get_surface_count():
				var orig := base.surface_get_material(si) as StandardMaterial3D
				if orig == null:
					continue
				var copy := orig.duplicate() as StandardMaterial3D
				copy.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
				base.surface_set_material(si, copy)
				_foliage_mats.append(copy)
			if swaying and not _headless:
				sway_mesh = base.duplicate() as Mesh
				for si in sway_mesh.get_surface_count():
					var orig := base.surface_get_material(si) as StandardMaterial3D
					if orig == null:
						continue
					var sm := ShaderMaterial.new()
					sm.shader = SWAY_SHADER
					sm.set_shader_parameter("albedo", orig.albedo_color)
					sm.set_shader_parameter("scissor", orig.alpha_scissor_threshold if orig.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR else 0.0)
					if orig.albedo_texture != null:
						sm.set_shader_parameter("albedo_tex", orig.albedo_texture)
					sway_mesh.surface_set_material(si, sm)
					_foliage_mats.append(sm)
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = base
		mm.instance_count = xfs.size()
		for i in xfs.size():
			mm.set_instance_transform(i, (xfs[i] as Transform3D) * local)
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		add_child(mmi)
		meshes.append(mmi)
		if sway_mesh != null:
			_foliage.append([mmi, base, sway_mesh])
	for c in node.get_children():
		_flush_model(c, local, xfs, swaying, nature)


## Termină o plasă construită cu SurfaceTool: normale plate, tangente (pentru hărțile de normale) și indici.
func _finish(st: SurfaceTool) -> ArrayMesh:
	st.generate_normals()
	st.generate_tangents()
	st.index()
	return st.commit()


# ───────────────────────── Forme ─────────────────────────

## Inel de superelipsă (x, z) cu marginea neregulată după `wob`; `seed_a` schimbă forma neregularității.
func _ring(half: Vector2, n: int, wob: float, seed_a: float) -> Array:
	var out := []
	for i in n:
		var a := TAU * i / n
		var c := cos(a)
		var s := sin(a)
		var k := 1.0 / pow(pow(absf(c), 3.0) + pow(absf(s), 3.0), 1.0 / 3.0)
		var w := 1.0 + wob * (sin(a * 5.0 + seed_a) * 0.6 + sin(a * 11.0 + seed_a * 2.3) * 0.4)
		out.append(Vector2(c * k * half.x * w, s * k * half.y * w))
	return out


## Trunchi între inelul scalat cu `s_top` la `y_top` și cel scalat cu `s_bot` la `y_bot`, cu capac sus. Fețe plate.
## UV-urile sunt în unități de lume: capacul pe (x, z), pereții pe (lungimea marginii, y).
func _frustum(ring: Array, center: Vector3, y_top: float, y_bot: float, s_top: float, s_bot: float, cap := true) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(-1)
	var n := ring.size()
	var top := Vector3(center.x, y_top, center.z)
	var run := 0.0
	for i in n:
		var a: Vector2 = ring[i]
		var b: Vector2 = ring[(i + 1) % n]
		var pa := Vector3(center.x + a.x * s_top, y_top, center.z + a.y * s_top)
		var pb := Vector3(center.x + b.x * s_top, y_top, center.z + b.y * s_top)
		var qa := Vector3(center.x + a.x * s_bot, y_bot, center.z + a.y * s_bot)
		var qb := Vector3(center.x + b.x * s_bot, y_bot, center.z + b.y * s_bot)
		if cap:
			for v in [top, pa, pb]:
				st.set_uv(Vector2(v.x, v.z))
				st.add_vertex(v)
		var len := pa.distance_to(pb)
		var uv := {pa: Vector2(run, -pa.y), pb: Vector2(run + len, -pb.y), qa: Vector2(run, -qa.y), qb: Vector2(run + len, -qb.y)}
		for v in [pa, qb, pb, pa, qa, qb]:
			st.set_uv(uv[v])
			st.add_vertex(v)
		run += len
	return _finish(st)


## Stâncă plutitoare: vârful plat la `top`, apoi straturi care se îngustează în jos până la un colț.
func _floating_rock(top: Vector3, half: Vector2, depth: float, seed_a: float, m_top: Material, m_low: Material) -> void:
	var ring := _ring(half, 16, 0.09, seed_a)
	var layers := [[0.0, 0.18, 1.0, 0.92, m_top], [0.18, 0.45, 0.92, 0.6, m_top], [0.45, 0.75, 0.6, 0.28, m_low], [0.75, 1.0, 0.28, 0.03, m_low]]
	for l in layers:
		_put(_frustum(ring, top, top.y - depth * float(l[0]), top.y - depth * float(l[1]), float(l[2]), float(l[3]), l[0] == 0.0), l[4])


## Placă dreptunghiulară cu colțuri rotunjite (capac + perete), centrată în origine.
func _rounded_slab(half: Vector2, corner: float, y_top: float, y_bot: float) -> ArrayMesh:
	var ring := _rr_points(half, corner)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(-1)
	var n := ring.size()
	var top := Vector3(0, y_top, 0)
	for i in n:
		var a: Vector2 = ring[i]
		var b: Vector2 = ring[(i + 1) % n]
		var pa := Vector3(a.x, y_top, a.y)
		var pb := Vector3(b.x, y_top, b.y)
		var qa := Vector3(a.x, y_bot, a.y)
		var qb := Vector3(b.x, y_bot, b.y)
		for v in [top, pa, pb, pa, qb, pb, pa, qa, qb]:
			st.set_uv(Vector2(v.x, v.z))
			st.add_vertex(v)
	return _finish(st)


## Inel cu colțuri rotunjite între `outer` și `inner` (capac + perete exterior + perete interior).
func _rounded_ring(outer: Vector2, inner: Vector2, corner: float, y_top: float, y_bot: float) -> ArrayMesh:
	var ro := _rr_points(outer, corner)
	var ri := _rr_points(inner, maxf(0.1, corner - (outer.x - inner.x)))
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(-1)
	var n := ro.size()
	for i in n:
		var j := (i + 1) % n
		var oa := Vector3(ro[i].x, y_top, ro[i].y)
		var ob := Vector3(ro[j].x, y_top, ro[j].y)
		var ia := Vector3(ri[i].x, y_top, ri[i].y)
		var ib := Vector3(ri[j].x, y_top, ri[j].y)
		var oa2 := Vector3(oa.x, y_bot, oa.z)
		var ob2 := Vector3(ob.x, y_bot, ob.z)
		var ia2 := Vector3(ia.x, y_bot, ia.z)
		var ib2 := Vector3(ib.x, y_bot, ib.z)
		for v in [ia, oa, ob, ia, ob, ib, oa, ob2, ob, oa, oa2, ob2, ia, ib, ib2, ia, ib2, ia2]:
			st.set_uv(Vector2(v.x, v.z))
			st.add_vertex(v)
	return _finish(st)


func _rr_points(half: Vector2, corner: float) -> Array:
	var out := []
	var centers := [Vector2(half.x - corner, half.y - corner), Vector2(-half.x + corner, half.y - corner),
		Vector2(-half.x + corner, -half.y + corner), Vector2(half.x - corner, -half.y + corner)]
	for q in 4:
		for i in 7:
			var a := PI / 2.0 * q + PI / 2.0 * i / 6.0
			out.append(Vector2(centers[q].x + cos(a) * corner, centers[q].y + sin(a) * corner))
	return out


func _box(size: Vector3) -> BoxMesh:
	var b := BoxMesh.new()
	b.size = size
	return b


func _cyl(top: float, bottom: float, height: float, seg := 8) -> CylinderMesh:
	var c := CylinderMesh.new()
	c.top_radius = top
	c.bottom_radius = bottom
	c.height = height
	c.radial_segments = seg
	c.rings = 1
	return c


# ───────────────────────── Platforma ─────────────────────────

## Platforma: pavaj de dale (Embedded Rock Floor), o bordură de cărămidă, peretele stâncos (Rock Face 03) și partea de
## dedesubt în patru straturi, cu stalactite.
func _build_island() -> void:
	var paving := _ring(P_HALF, 72, 0.0, 0.0)
	_put(_frustum(paving, P_CENTER, GROUND_Y, GROUND_Y - 0.3, 1.0, 1.0), _tm("paving", "embedded_rock_floor", 1.0 / 3.2, true))
	var trim := _tm("trim", "stone_brick_wall_001", 0.45)
	_put(_frustum(paving, P_CENTER, GROUND_Y - 0.06, GROUND_Y - 1.0, 1.025, 1.03), trim)
	var rocky := _ring(P_HALF, 30, 0.05, 1.7)
	var rock := _tm("rock", "rock_face_03", 0.14)
	var rock_low := _tm("rock_low", "rock_face_03", 0.1)
	for l in [[-1.0, -2.8, 1.02, 0.95, rock], [-2.8, -5.6, 0.95, 0.66, rock], [-5.6, -9.4, 0.66, 0.32, rock_low], [-9.4, -13.5, 0.32, 0.03, rock_low]]:
		_put(_frustum(rocky, P_CENTER, l[0], l[1], l[2], l[3], false), l[4])
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for i in 9:
		var a := TAU * i / 9.0 + rng.randf() * 0.4
		var h := rng.randf_range(3.0, 6.0)
		_put(_cyl(rng.randf_range(0.9, 1.6), 0.02, h, 6), rock_low, _at(P_CENTER + Vector3(cos(a) * 7.0, -5.6 - h * 0.5, sin(a) * 6.5), a))


## Podiumul tablei: rama sculptată (cărămidă) peste un soclu în trepte, patul de ardezie dintre dale, crestăturile de pe
## laturile lungi și 4 pietre de colț. `half` = semiaxele (x, z) ale tablei, cu marginea inclusă.
func build_dais(half: Vector2) -> void:
	var trim := _tm("trim", "stone_brick_wall_001", 0.45)
	var bed := _tm("bed")
	_put(_rounded_ring(half + Vector2(1.05, 1.05), half + Vector2(0.55, 0.55), 1.3, GROUND_Y + 0.1, GROUND_Y - 0.05), trim)   # treapta
	_put(_rounded_ring(half + Vector2(0.6, 0.6), half + Vector2(0.05, 0.05), 1.0, GROUND_Y + 0.26, GROUND_Y - 0.05), trim)
	_put(_rounded_slab(half, 0.7, GROUND_Y + 0.17, GROUND_Y + 0.0), bed)
	var notch := _box(Vector3(0.16, 0.05, 0.3))
	var count := 11
	for i in count:
		var x := lerpf(-half.x + 0.6, half.x - 0.6, float(i) / (count - 1))
		_put(notch, bed, _at(Vector3(x, GROUND_Y + 0.27, -half.y - 0.33)))
		_put(notch, bed, _at(Vector3(x, GROUND_Y + 0.27, half.y + 0.33)))
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			var h := 0.5 if sz > 0.0 else 0.9
			var at := Vector3(sx * (half.x + 0.32), GROUND_Y, sz * (half.y + 0.32))
			_put(_cyl(0.42, 0.5, h), trim, _at(at + Vector3(0, h * 0.5, 0), PI / 8.0))
			_put(_cyl(0.3, 0.44, 0.14), bed, _at(at + Vector3(0, h + 0.07, 0), PI / 8.0))
	_flush()


## Pervazul băncii: o treaptă de piatră cu o fâșie de lemn deasupra și o buză închisă în față, pe care stau suporturile.
func _build_bridge(c: Vector3, length: float) -> void:
	var depth := 1.9
	var trim := _tm("trim", "stone_brick_wall_001", 0.45)
	_put(_box(Vector3(length + 0.7, 0.36, depth + 0.3)), trim, _at(Vector3(c.x, -0.3, c.z)))
	_put(_box(Vector3(length + 0.1, 0.06, depth - 0.3)), _tm("wood"), _at(Vector3(c.x, -0.1, c.z)))
	_put(_box(Vector3(length + 0.9, 0.1, 0.18)), _tm("bed"), _at(Vector3(c.x, -0.17, c.z + depth / 2.0 + 0.16)))
	for sx in [-1.0, 1.0]:   # capete sculptate
		_put(_box(Vector3(0.5, 0.5, depth + 0.4)), trim, _at(Vector3(c.x + sx * (length / 2.0 + 0.45), -0.25, c.z)))


# ───────────────────────── Dedesubt: nori, cascade, insule îndepărtate ─────────────────────────

func _build_water() -> void:
	_cloud_ramp = Gradient.new()
	var tex := _noise_tex(0.012, true, 0.0)
	tex.color_ramp = _cloud_ramp
	var sea := PlaneMesh.new()
	sea.size = Vector2(420, 420)
	_sea_mat = StandardMaterial3D.new()
	_sea_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_sea_mat.albedo_texture = tex
	_sea_mat.uv1_scale = Vector3(5, 5, 1)
	var mi := MeshInstance3D.new()
	mi.mesh = sea
	mi.material_override = _sea_mat
	mi.position = Vector3(0, CLOUD_Y, 0)
	mi.set_meta("no_shadow", true)
	add_child(mi)
	meshes.append(mi)
	# Norii-puf: un MultiMesh; de la Medium se rotesc încet pe orbite.
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var s := SphereMesh.new()
	s.radius = 1.0
	s.height = 2.0
	s.radial_segments = 12
	s.rings = 6
	s.material = _tm("cloud")
	_puffs = MultiMesh.new()
	_puffs.transform_format = MultiMesh.TRANSFORM_3D
	_puffs.mesh = s
	_puffs.instance_count = 70
	for i in 70:
		_puff_base.append([rng.randf() * TAU, lerpf(12.0, 95.0, sqrt(rng.randf())), CLOUD_Y + rng.randf_range(-0.5, 1.8),
			rng.randf_range(2.5, 7.5), rng.randf_range(0.004, 0.012)])
	_place_puffs()
	var pm := MultiMeshInstance3D.new()
	pm.multimesh = _puffs
	pm.set_meta("no_shadow", true)
	add_child(pm)
	meshes.append(pm)
	for w in [[0.42, 1.5], [2.9, 1.3], [-1.2, 1.1]]:   # dreapta-față, stânga, dreapta-spate
		_waterfall(_edge(P_CENTER, P_HALF, w[0]) - Vector3(cos(w[0]), 0, sin(w[0])) * 0.3, w[0], GROUND_Y - CLOUD_Y, w[1])
	var far := _tm("far")
	for f in FAR:
		var r: float = f.r
		_floating_rock(f.pos, Vector2(r, r * 0.8), r * 1.4, r, far, far)
	var big: Dictionary = FAR[0]
	_waterfall(_edge(big.pos, Vector2(big.r, big.r * 0.8), 0.9), 0.9, big.pos.y - CLOUD_Y, 1.8)


func _place_puffs() -> void:
	for i in _puff_base.size():
		var p: Array = _puff_base[i]
		var a: float = float(p[0]) + _t * float(p[4])
		var sc: float = p[3]
		_puffs.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3(sc, sc * 0.38, sc)),
			Vector3(cos(a) * float(p[1]), float(p[2]), sin(a) * float(p[1]) + 1.0)))


## Punctul de pe marginea unei superelipse (`half`) centrate în `c`, în direcția `yaw`.
func _edge(c: Vector3, half: Vector2, yaw: float) -> Vector3:
	var dx := cos(yaw) / half.x
	var dz := sin(yaw) / half.y
	var t := 1.0 / pow(pow(absf(dx), 3.0) + pow(absf(dz), 3.0), 1.0 / 3.0)
	return c + Vector3(cos(yaw), 0, sin(yaw)) * t


## O cascadă: o coloană transparentă cu apă care curge (se vede la fel din orice unghi), o gură de piatră pe margine,
## un nor de stropi la bază și, de la Medium, particule de stropi.
func _waterfall(edge: Vector3, yaw: float, height: float, width: float) -> void:
	var m := ShaderMaterial.new()
	m.shader = FALL_SHADER
	m.set_shader_parameter("flow_tex", _noise_tex(0.05, true))
	_falls.append(m)
	var col := CylinderMesh.new()
	col.top_radius = width * 0.5
	col.bottom_radius = width * 0.8
	col.height = height
	col.radial_segments = 12
	col.cap_top = false
	col.cap_bottom = false
	var out := Vector3(cos(yaw), 0, sin(yaw))
	var base := edge + out * (width * 0.5 + 0.35)
	var mi := MeshInstance3D.new()
	mi.mesh = col
	mi.material_override = m
	mi.position = base + Vector3(0, -height * 0.5 + 0.1, 0)
	mi.set_meta("no_shadow", true)
	add_child(mi)
	meshes.append(mi)
	var spout_basis := Basis(Vector3.UP, -yaw + PI / 2.0)
	_put(_box(Vector3(width + 0.4, 0.3, 1.0)), _tm("trim", "stone_brick_wall_001", 0.45), Transform3D(spout_basis, edge + Vector3(0, 0.05, 0)))
	var mist := SphereMesh.new()
	mist.radius = width * 1.4
	mist.height = width * 1.6
	mist.radial_segments = 10
	mist.rings = 5
	_put(mist, _tm("cloud"), _at(edge + out * 0.6 + Vector3(0, -height + 0.3, 0)), false)
	if not _headless:
		_splash.append(_spray(base + Vector3(0, -height + 0.6, 0), width))


func _spray(at: Vector3, width: float) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.amount = 24
	p.lifetime = 1.4
	p.position = at
	p.visibility_aabb = AABB(Vector3(-6, -2, -6), Vector3(12, 8, 12))
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = width * 0.6
	pm.direction = Vector3.UP
	pm.spread = 55.0
	pm.initial_velocity_min = 2.0
	pm.initial_velocity_max = 4.0
	pm.gravity = Vector3(0, -5.0, 0)
	pm.scale_min = 0.6
	pm.scale_max = 1.3
	var fade := Gradient.new()
	fade.set_color(0, Color(1, 1, 1, 0.8))
	fade.set_color(1, Color(1, 1, 1, 0.0))
	var ft := GradientTexture1D.new()
	ft.gradient = fade
	pm.color_ramp = ft
	p.process_material = pm
	var q := QuadMesh.new()
	q.size = Vector2(0.9, 0.9)
	var qm := StandardMaterial3D.new()
	qm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	qm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	qm.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	qm.vertex_color_use_as_albedo = true
	var dot := GradientTexture2D.new()
	dot.fill = GradientTexture2D.FILL_RADIAL
	dot.fill_from = Vector2(0.5, 0.5)
	dot.fill_to = Vector2(1.0, 0.5)
	var g := Gradient.new()
	g.set_color(0, Color(1, 1, 1, 1))
	g.set_color(1, Color(1, 1, 1, 0))
	dot.gradient = g
	qm.albedo_texture = dot
	q.material = qm
	p.draw_pass_1 = q
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(p)
	return p


# ───────────────────────── Decorul ─────────────────────────

## Insulele apropiate, colțurile platformei (stâlpi, balustradă, felinare), vegetația de pe margini, pietrele de trecere,
## cristalele și păsările.
func _scatter() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 2026
	var rock := _tm("rock", "rock_face_03", 0.14)
	var rock_low := _tm("rock_low", "rock_face_03", 0.1)
	var moss := _tm("moss")
	moss.albedo_texture = _noise_tex(0.08, false, 0.75)
	moss.uv1_triplanar = true
	moss.uv1_world_triplanar = true
	moss.uv1_scale = Vector3.ONE * 0.3
	var trim := _tm("trim", "stone_brick_wall_001", 0.45)
	for isle in NEAR:
		var p: Vector3 = isle.pos
		var r: float = isle.r
		_floating_rock(p, Vector2(r, r * 0.85), r * 2.2, p.x * 0.3, rock, rock_low)
		_put(_cyl(r * 0.86, r * 0.9, 0.16, 14), moss, _at(p + Vector3(0, 0.06, 0)))
		var trees: Array = isle.get("trees", [])
		for t in trees.size():
			var a := TAU * t / maxf(trees.size(), 1.0) + rng.randf() * 0.8
			var tree: String = trees[t]
			var sc := 0.42 if tree == "TwistedTree_3" else rng.randf_range(0.36, 0.5)
			_prop(NATURE + tree + ".gltf", _at(p + Vector3(cos(a), 0.12, sin(a)) * Vector3(r * 0.45, 1, r * 0.45), rng.randf() * TAU, Vector3.ONE * sc))
		for k in 3:   # tufe și iarbă la marginea fiecărei insule
			var a := rng.randf() * TAU
			var kind: String = ["Bush_Common", "Grass_Wispy_Short", "Bush_Common_Flowers"][k]
			_prop(NATURE + kind + ".gltf", _at(p + Vector3(cos(a) * r * 0.7, 0.12, sin(a) * r * 0.6), rng.randf() * TAU, Vector3.ONE * rng.randf_range(0.5, 0.8)))
		_prop(NATURE + "Rock_Medium_%d.gltf" % (1 + rng.randi() % 3), _at(p + Vector3(r * 0.6, 0.0, -r * 0.3), rng.randf() * TAU, Vector3.ONE * 0.45))
		if isle.get("ruin", false):
			_ruin(p)
		if isle.get("crystal", false):
			_crystal(p + Vector3(0, 2.2, 0), 0.8)
		if isle.get("fall", false):
			var yaw := atan2(0.8, signf(p.x) * 0.6)
			_waterfall(_edge(p, Vector2(r, r * 0.85), yaw) - Vector3(cos(yaw), 0, sin(yaw)) * 0.9, yaw, p.y - CLOUD_Y, 1.0)
	# Stâlpi sculptați în colțurile din spate (soclu, fus octogonal, capitel), cu un cristal deasupra.
	for sx in [-1.0, 1.0]:
		var at := Vector3(sx * 10.0, GROUND_Y, -8.4)
		_put(_box(Vector3(1.3, 0.45, 1.3)), trim, _at(at + Vector3(0, 0.22, 0)))
		_put(_cyl(0.4, 0.46, 2.3, 8), trim, _at(at + Vector3(0, 1.6, 0), PI / 8.0))
		_put(_box(Vector3(1.2, 0.3, 1.2)), trim, _at(at + Vector3(0, 2.9, 0)))
		_put(_cyl(0.3, 0.5, 0.25, 8), trim, _at(at + Vector3(0, 3.17, 0), PI / 8.0))
		_crystal(Vector3(sx * 10.0, 3.8, -8.4), 0.6)
		_lantern(Vector3(sx * 10.3, GROUND_Y, 9.9))
	# Balustrada din spate (Ruins: Rail_Straight) pe un brâu de piatră, între stâlpi.
	_put(_box(Vector3(17.6, 0.22, 0.7)), trim, _at(Vector3(0, GROUND_Y + 0.11, -9.3)))
	for i in 8:
		_prop(RUINS + "Rail_Straight.fbx", _at(Vector3(-7.0 + i * 2.0, GROUND_Y + 0.22, -9.3), PI / 2.0))
	# Vegetație joasă și pietre pe margini, în afara zonei de mers; în față doar plante joase, ca să nu acopere banca.
	for i in 16:
		var a := TAU * i / 16.0 + 0.3
		var c := cos(a)
		var s := sin(a)
		var k := 1.0 / pow(pow(absf(c), 3.0) + pow(absf(s), 3.0), 1.0 / 3.0)
		var pos := P_CENTER + Vector3(c * k * P_HALF.x * 0.92, GROUND_Y, s * k * P_HALF.y * 0.92)
		if absf(pos.x) < 9.8 and pos.z > -8.2 and pos.z < 10.1:
			continue
		var front := pos.z > 9.0
		var picks: Array = ["Plant_7_Big", "Grass_Wispy_Short", "Flower_3_Group"] if front else ["Bush_Common_Flowers", "Rock_Medium_2", "Fern_1", "Grass_Common_Tall", "Rock_Medium_1"]
		var pick: String = picks[rng.randi() % picks.size()]
		var sc := 0.32 if pick.begins_with("Rock") or pick == "Fern_1" else (0.45 if front else 0.6)
		_prop(NATURE + pick + ".gltf", _at(pos, rng.randf() * TAU, Vector3.ONE * sc))
		var a2 := a + 0.12   # un smoc de iarbă alături
		_prop(NATURE + "Grass_Wispy_Short.gltf", _at(pos + Vector3(cos(a2), 0, sin(a2)) * 0.6 - Vector3(cos(a), 0, sin(a)) * 0.4, rng.randf() * TAU, Vector3.ONE * 0.4))
	# Pietre de trecere spre insula din dreapta (ruina).
	for i in 4:
		var f := (i + 1) / 5.0
		var at := Vector3(11.9, GROUND_Y - 0.2, -1.4).lerp(Vector3(15.6, -1.9, -3.2), f)
		_put(_cyl(0.7, 0.35, 0.35, 7), trim, _at(at + Vector3(0, sin(f * PI) * 0.3, 0), f * 2.0))
	# Păsări (Medium/High): un „V” din două lame, pe orbite joase în jurul platformei.
	var bird_mat := _tm("bird")
	for i in 6:
		var b := Node3D.new()
		for side in [-1.0, 1.0]:
			var w := MeshInstance3D.new()
			w.mesh = _box(Vector3(0.45, 0.03, 0.12))
			w.material_override = bird_mat
			w.position = Vector3(side * 0.2, 0.06, 0)
			w.rotation.z = side * 0.45
			w.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			b.add_child(w)
		add_child(b)
		_birds.append([b, rng.randf_range(15.0, 22.0), rng.randf_range(0.5, 3.5), rng.randf_range(0.08, 0.16) * (1.0 if i % 2 == 0 else -1.0), rng.randf() * TAU])


## Ruina de pe insula din dreapta: un arc (Ruins: Wall_ArchRound), un zid prăbușit și statuia unei vulpi.
func _ruin(at: Vector3) -> void:
	_prop(RUINS + "Wall_ArchRound.fbx", _at(at + Vector3(-0.2, 0.1, -0.6), 0.35, Vector3.ONE * 0.62))
	_prop(RUINS + "Wall_Double_Broken.fbx", _at(at + Vector3(1.4, 0.1, 0.9), -0.9, Vector3.ONE * 0.7))
	_prop(RUINS + "Statue_Fox.fbx", _at(at + Vector3(-1.5, 0.1, 1.0), -0.6, Vector3.ONE * 0.55))


func _crystal(at: Vector3, size: float) -> void:
	var s := SphereMesh.new()
	s.radius = size * 0.5
	s.height = size * 1.6
	s.radial_segments = 4
	s.rings = 1
	var mi := MeshInstance3D.new()
	mi.mesh = s
	mi.material_override = _tm("crystal", "", 0.1, false, true)
	mi.position = at
	mi.set_meta("no_shadow", true)
	add_child(mi)
	meshes.append(mi)
	_bobbing.append([mi, at.y, at.x * 0.7])
	_light(at, "crystal", 6.0)


## Felinar de piatră: soclu, stâlp, lanterna (emisivă) și un acoperiș în patru ape.
func _lantern(at: Vector3) -> void:
	var trim := _tm("trim", "stone_brick_wall_001", 0.45)
	_put(_box(Vector3(0.5, 0.3, 0.5)), trim, _at(at + Vector3(0, 0.15, 0)))
	_put(_cyl(0.09, 0.12, 1.45, 6), _tm("bed"), _at(at + Vector3(0, 1.0, 0)))
	_put(_cyl(0.17, 0.13, 0.42, 4), _tm("lantern", "", 0.1, false, true), _at(at + Vector3(0, 1.93, 0), PI / 4.0), false)
	_put(_cyl(0.02, 0.32, 0.26, 4), _tm("bed"), _at(at + Vector3(0, 2.27, 0), PI / 4.0))
	_light(at + Vector3(0, 1.93, 0), "lantern", 5.0)


## Lumină punctiformă fără umbre (Medium/High), colorată după variantă.
func _light(at: Vector3, key: String, rng: float) -> void:
	var l := OmniLight3D.new()
	l.position = at
	l.omni_range = rng
	l.shadow_enabled = false
	l.set_meta("key", key)
	add_child(l)
	_lights.append(l)


# ───────────────────────── Animație, nivel, variantă ─────────────────────────

func _process(delta: float) -> void:
	if _headless:
		return
	_t += delta
	_sea_mat.uv1_offset.x = _t * 0.004
	for e in _bobbing:
		var n := e[0] as Node3D
		n.position.y = float(e[1]) + sin(_t * 1.3 + float(e[2])) * 0.18
		n.rotation.y = _t * 0.6
	if level < 1:
		return
	_place_puffs()
	for l in _lights:
		if l.get_meta("key") == "lantern":
			l.light_energy = float(l.get_meta("e", 1.0)) * (0.9 + 0.1 * sin(_t * 11.0 + l.position.x) * sin(_t * 7.3))
	for e in _birds:
		var b := e[0] as Node3D
		var a: float = float(e[4]) + _t * float(e[3])
		b.position = Vector3(cos(a) * float(e[1]), float(e[2]) + sin(_t * 0.9 + float(e[4])) * 0.4, sin(a) * float(e[1]) * 0.85 + 1.0)
		b.rotation.y = -a + (PI if float(e[3]) > 0.0 else 0.0)
		for w in b.get_children():
			(w as Node3D).rotation.z = signf((w as Node3D).position.x) * (0.45 + sin(_t * 7.0 + float(e[4])) * 0.35)


## Nivelul de calitate (0 Low … 2 High).
func set_level(p_level: int) -> void:
	level = p_level
	var rich := level >= 1
	for mi in meshes:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if (rich and not mi.has_meta("no_shadow")) \
			else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for m in _stone:
		m.normal_enabled = rich
	for e in _foliage:
		((e[0] as MultiMeshInstance3D).multimesh as MultiMesh).mesh = e[2] if rich else e[1]
	for m in _falls:
		m.set_shader_parameter("foam", 1.0 if rich else 0.0)
	for p in _splash:
		p.visible = rich
		p.emitting = rich
	for l in _lights:
		l.visible = rich
	for e in _birds:
		(e[0] as Node3D).visible = rich
	_update_fog_volumes()


## Ceața volumetrică de sub platformă (Medium/High, doar Forward+): straturi de ceață între platformă și nori.
func _update_fog_volumes() -> void:
	var rich := level >= 1 and not _headless
	if rich and _fog_vols.is_empty():
		_fog_mat = FogMaterial.new()
		_fog_mat.density = 0.05
		_fog_mat.height_falloff = 0.15
		_fog_mat.edge_fade = 0.6
		for f in [[Vector3(0, -9.0, 1.0), Vector3(70, 9.0, 70)], [Vector3(0, -14.0, -20.0), Vector3(140, 5.0, 90)]]:
			var v := FogVolume.new()
			v.shape = RenderingServer.FOG_VOLUME_SHAPE_ELLIPSOID
			v.size = f[1]
			v.position = f[0]
			v.material = _fog_mat
			add_child(v)
			_fog_vols.append(v)
	for v in _fog_vols:
		v.visible = rich
	if _fog_mat != null and variant >= 0:
		_fog_mat.albedo = PAL[variant].fog


## Varianta după etapă: zi în etapele 1–3, amurg de la 4. `forced` (--arena=) o fixează.
func set_stage(p_stage: int) -> void:
	stage = p_stage
	if forced < 0:
		set_variant(0 if stage <= 3 else 1)


func set_variant(v: int) -> void:
	if v == variant or env == null:
		return
	variant = v
	var d: Dictionary = VARIANTS[v]
	if not _sky_cache.has(v):
		var pano := PanoramaSkyMaterial.new()
		pano.panorama = load(SKY[v])
		var sky := Sky.new()
		sky.sky_material = pano
		sky.radiance_size = Sky.RADIANCE_SIZE_64
		_sky_cache[v] = sky
	env.background_mode = Environment.BG_SKY
	env.sky = _sky_cache[v]
	env.sky_rotation = Vector3(0, d.sky_rot, 0)
	env.background_energy_multiplier = d.sky_e * 0.3
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = d.amb
	env.ambient_light_energy = d.amb_e
	sun.light_color = d.sun
	sun.light_energy = d.sun_e
	rim.light_color = d.rim
	var p: Dictionary = PAL[v]
	for e in _tinted:
		_tint(e[0], e[1], e[2], p)
	_cloud_ramp.set_color(0, p.cloud_dark)
	_cloud_ramp.set_color(1, p.cloud)
	for m in _falls:
		m.set_shader_parameter("water", p.fall)
	for m in _foliage_mats:
		if m is StandardMaterial3D:
			(m as StandardMaterial3D).albedo_color = p.foliage
		else:
			(m as ShaderMaterial).set_shader_parameter("albedo", p.foliage)
	for l in _lights:
		var key: String = l.get_meta("key")
		l.light_color = p[key]
		var e := (0.6 + 1.6 * float(p.light_e)) if key == "lantern" else (0.4 + 0.9 * float(p.light_e))
		l.set_meta("e", e)
		l.light_energy = e
	# Ceața de adâncime (merge și pe Mobile/Low): începe după tablă, ca unitățile să rămână curate.
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_DEPTH
	env.fog_light_color = p.fog
	env.fog_light_energy = 1.0
	env.fog_density = 1.0
	env.fog_depth_begin = 34.0
	env.fog_depth_end = 150.0
	env.fog_depth_curve = 1.4
	env.fog_sky_affect = 0.0
	env.fog_height = -9.0
	env.fog_height_density = 0.12
	_update_fog_volumes()
