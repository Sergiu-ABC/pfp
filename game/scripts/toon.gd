class_name Toon
extends RefCounted
## Shaderele stilizate (pasul G3): unități (trepte moi + rim în culoarea echipei), contur la hover/selecție,
## hexagoane. Fiecare are varianta ieftină pentru Low (`cheap` = nivelul de calitate 0): același cod cu `#define CHEAP`.

const UNIT := "res://shaders/unit.gdshader"
const OUTLINE := "res://shaders/outline.gdshader"
const HEX := "res://shaders/hex.gdshader"

static var _shaders := {}


## Rendererul fals (--headless, testele) nu compilează shadere: materialele devin simple StandardMaterial3D,
## iar `param` nu face nimic pe ele.
static func headless() -> bool:
	return DisplayServer.get_name() == "headless"


static func param(m: Material, key: String, value) -> void:
	if m is ShaderMaterial:
		m.set_shader_parameter(key, value)


## Shaderul `path`; varianta ieftină e aceeași sursă cu `#define CHEAP` în față, compilată o singură dată.
static func shader(path: String, cheap: bool) -> Shader:
	var key := path + ("#cheap" if cheap else "")
	if not _shaders.has(key):
		var src: Shader = load(path)
		if cheap:
			var s := Shader.new()
			s.code = "#define CHEAP\n" + src.code
			_shaders[key] = s
		else:
			_shaders[key] = src
	return _shaders[key]


static func outline_material(color: Color, cheap: bool, width := 2.5) -> Material:
	if headless():
		return StandardMaterial3D.new()
	var m := ShaderMaterial.new()
	m.shader = shader(OUTLINE, cheap)
	m.set_shader_parameter("color", color)
	m.set_shader_parameter("width", width)
	return m


## Înlocuiește materialele fiecărei suprafețe cu shaderul de unitate, păstrând culoarea (cu tint-ul din models.json
## deja înmulțit) și textura. Întoarce materialele noi, ca să li se poată pune conturul. Suprafețele fără
## material de bază rămân neatinse.
static func apply_unit(model: Node, team: Color, cheap: bool) -> Array:
	var out: Array = []
	if headless():
		return out
	var meshes := model.find_children("*", "MeshInstance3D", true, false)
	if model is MeshInstance3D:
		meshes.append(model)
	var sh := shader(UNIT, cheap)
	for mi in meshes:
		if mi.mesh == null:
			continue
		for i in mi.mesh.get_surface_count():
			var src := mi.get_active_material(i) as BaseMaterial3D
			if src == null:
				continue
			var m := ShaderMaterial.new()
			m.shader = sh
			m.set_shader_parameter("albedo", src.albedo_color)
			if src.albedo_texture != null:
				m.set_shader_parameter("albedo_tex", src.albedo_texture)
			m.set_shader_parameter("use_vcol", src.vertex_color_use_as_albedo)
			m.set_shader_parameter("team", team)
			mi.set_surface_override_material(i, m)
			out.append(m)
	return out


## Apa arenei: ShaderMaterial, sau StandardMaterial3D în headless.
static func water_material(cheap: bool) -> Material:
	return StandardMaterial3D.new() if headless() else ShaderMaterial.new()


## Material de hexagon (sau de plăcuță rotundă): `radius` e raza hexagonului în unități de model.
static func hex_material(base: Color, radius: float, enemy: bool, cheap: bool, circle := false) -> Material:
	if headless():
		return StandardMaterial3D.new()
	var m := ShaderMaterial.new()
	m.shader = shader(HEX, cheap)
	m.set_shader_parameter("base", base)
	m.set_shader_parameter("radius", radius)
	m.set_shader_parameter("enemy", 1.0 if enemy else 0.0)
	m.set_shader_parameter("circle", 1.0 if circle else 0.0)
	return m
