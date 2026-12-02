class_name Vfx
extends Node3D
## Efectele vizuale ale luptei (pasul G4): GPUParticles3D dintr-un bazin pre-creat, câte unul pe tipul de abilitate
## (direct, splash, shield, drain, grove_guard, tidal_splash) și pe efectele T1/T2 (shieldStart, manaStart, thorns,
## lifesteal), plus scântei, evoluție, orbi de aur și final de luptă. Nimic nu simulează: main.gd le cheamă din jurnal.
## Low (nivel 0) folosește cel mult jumătate din particule (`amount_ratio`), iar `intensity` (setarea Efecte) le scalează.

# Definițiile: n = particule, life = secunde, shape = sphere|ring|box|point, size = raza/semiaxa formei,
# vel = [min, max] (radial pentru ring), grav = Vector3, quad = mărimea unei particule, pool = câte instanțe.
const DEFS := {
	"spark":      {"n": 10, "life": 0.35, "shape": "sphere", "size": 0.08, "vel": [2.0, 4.0], "grav": Vector3(0, -6, 0), "quad": 0.13, "pool": 24},
	"hit_big":    {"n": 22, "life": 0.5, "shape": "sphere", "size": 0.1, "vel": [3.0, 6.0], "grav": Vector3(0, -5, 0), "quad": 0.2, "pool": 10},
	"bolt":       {"n": 18, "life": 0.28, "shape": "sphere", "size": 0.06, "vel": [0.2, 0.8], "grav": Vector3.ZERO, "quad": 0.22, "pool": 8, "loop": true},
	"splash":     {"n": 44, "life": 0.55, "shape": "ring", "size": 0.25, "vel": [3.5, 4.5], "grav": Vector3.ZERO, "quad": 0.2, "pool": 6, "flat": true},
	"tidal":      {"n": 70, "life": 0.7, "shape": "ring", "size": 0.3, "vel": [5.0, 6.5], "grav": Vector3.ZERO, "quad": 0.24, "pool": 4, "flat": true},
	"droplets":   {"n": 36, "life": 0.8, "shape": "sphere", "size": 0.4, "vel": [3.0, 6.0], "grav": Vector3(0, -12, 0), "quad": 0.14, "pool": 4, "up": true},
	"shield":     {"n": 30, "life": 0.9, "shape": "sphere", "size": 0.8, "vel": [0.1, 0.5], "grav": Vector3(0, 0.6, 0), "quad": 0.2, "pool": 8, "shell": true},
	"grove":      {"n": 40, "life": 1.1, "shape": "ring", "size": 1.3, "vel": [0.0, 0.4], "grav": Vector3(0, 1.8, 0), "quad": 0.2, "pool": 6, "flat": true},
	"drain":      {"n": 16, "life": 0.3, "shape": "sphere", "size": 0.05, "vel": [0.1, 0.5], "grav": Vector3.ZERO, "quad": 0.2, "pool": 6, "loop": true},
	"heal":       {"n": 14, "life": 0.8, "shape": "sphere", "size": 0.4, "vel": [0.2, 0.6], "grav": Vector3(0, 2.0, 0), "quad": 0.16, "pool": 10},
	"mana":       {"n": 24, "life": 1.0, "shape": "ring", "size": 0.6, "vel": [0.0, 0.3], "grav": Vector3(0, 2.6, 0), "quad": 0.15, "pool": 12, "flat": true},
	"thorns":     {"n": 16, "life": 0.4, "shape": "sphere", "size": 0.1, "vel": [4.0, 7.0], "grav": Vector3(0, -4, 0), "quad": 0.1, "pool": 6},
	"pillar":     {"n": 44, "life": 1.0, "shape": "ring", "size": 0.5, "vel": [0.0, 0.3], "grav": Vector3(0, 7.0, 0), "quad": 0.26, "pool": 4, "flat": true},
	"evo_ring":   {"n": 40, "life": 0.9, "shape": "ring", "size": 0.3, "vel": [3.0, 3.6], "grav": Vector3(0, 0.8, 0), "quad": 0.2, "pool": 4, "flat": true},
	"orb_open":   {"n": 26, "life": 0.6, "shape": "sphere", "size": 0.12, "vel": [2.0, 4.2], "grav": Vector3(0, -3.0, 0), "quad": 0.17, "pool": 6},   # A6: globul de pradă se deschide
	"gold_orb":   {"n": 14, "life": 1.2, "shape": "sphere", "size": 0.5, "vel": [1.5, 3.0], "grav": Vector3(0, -2.0, 0), "quad": 0.3, "pool": 6, "up": true},
	"end_win":    {"n": 90, "life": 2.2, "shape": "box", "size": 4.0, "vel": [0.2, 1.2], "grav": Vector3(0, -2.6, 0), "quad": 0.2, "pool": 3},
	"end_lose":   {"n": 40, "life": 2.2, "shape": "box", "size": 4.0, "vel": [0.0, 0.4], "grav": Vector3(0, -1.2, 0), "quad": 0.2, "pool": 3},
}

var budget := 1.0        # 0.5 la Low
var intensity := 1.0     # setarea Efecte (0…1)
var speed := 1.0         # viteza redării (1×, 2×, 4×)
var plays := 0           # câte efecte au pornit (teste)
var counts: Dictionary = {}   # pe tip, de la ultima resetare (teste și capturi)
var pool: Dictionary = {}   # tip -> [{node, until}]
var travel: Array = []      # proiectile în zbor
var _quad: QuadMesh
var _mat: StandardMaterial3D
var _fade: GradientTexture1D


func setup(quality_level: int) -> void:
	budget = 0.5 if quality_level <= 0 else 1.0
	_mat = StandardMaterial3D.new()
	_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_mat.vertex_color_use_as_albedo = true
	_mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	_mat.albedo_texture = _dot_texture()
	_mat.disable_receive_shadows = true
	_fade = GradientTexture1D.new()
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.25, 1.0])
	g.colors = PackedColorArray([Color(1, 1, 1, 0.0), Color(1, 1, 1, 1.0), Color(1, 1, 1, 0.0)])
	_fade.gradient = g
	_quad = QuadMesh.new()
	_quad.size = Vector2.ONE
	_quad.material = _mat
	for kind in DEFS:
		var def: Dictionary = DEFS[kind]
		var list := []
		for i in int(def.pool):
			list.append({"node": _make(def), "until": 0.0})
		pool[kind] = list
	set_process(false)


func _dot_texture() -> Texture2D:
	var t := GradientTexture2D.new()
	t.fill = GradientTexture2D.FILL_RADIAL
	t.fill_from = Vector2(0.5, 0.5)
	t.fill_to = Vector2(1.0, 0.5)
	t.width = 32
	t.height = 32
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.5, 1.0])
	g.colors = PackedColorArray([Color(1, 1, 1, 1), Color(1, 1, 1, 0.55), Color(1, 1, 1, 0)])
	t.gradient = g
	return t


func _make(def: Dictionary) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.amount = int(def.n)
	p.lifetime = float(def.life)
	p.one_shot = not def.get("loop", false)
	p.explosiveness = 0.0 if def.get("loop", false) else 0.9
	p.emitting = false
	p.local_coords = false
	p.fixed_fps = 30
	p.visibility_aabb = AABB(Vector3(-5, -3, -5), Vector3(10, 8, 10))
	p.draw_order = GPUParticles3D.DRAW_ORDER_INDEX
	var m := ParticleProcessMaterial.new()
	match def.shape:
		"ring":
			m.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
			m.emission_ring_axis = Vector3.UP
			m.emission_ring_radius = float(def.size)
			m.emission_ring_inner_radius = float(def.size) * 0.85
			m.emission_ring_height = 0.05
		"box":
			m.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
			m.emission_box_extents = Vector3(float(def.size), 0.1, float(def.size) * 0.6)
		"sphere":
			m.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE_SURFACE if def.get("shell", false) else ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
			m.emission_sphere_radius = float(def.size)
	if def.shape == "ring":
		m.direction = Vector3.UP if not def.get("flat", false) else Vector3.ZERO
		m.radial_velocity_min = float(def.vel[0])
		m.radial_velocity_max = float(def.vel[1])
		m.initial_velocity_min = 0.0
		m.initial_velocity_max = 0.0
	else:
		m.direction = Vector3.UP if def.get("up", false) else Vector3(0, 0, 0)
		m.spread = 35.0 if def.get("up", false) else 180.0
		m.initial_velocity_min = float(def.vel[0])
		m.initial_velocity_max = float(def.vel[1])
	m.gravity = def.grav
	m.scale_min = float(def.quad) * 0.7
	m.scale_max = float(def.quad) * 1.3
	m.color_ramp = _fade
	p.process_material = m
	p.draw_pass_1 = _quad
	add_child(p)
	return p


## Ia o instanță liberă (sau cea mai veche) din bazinul unui tip.
func _take(kind: String) -> Dictionary:
	var now := Time.get_ticks_msec()
	var best: Dictionary = pool[kind][0]
	for e in pool[kind]:
		if now >= e.until:
			best = e
			break
		if e.until < best.until:
			best = e
	var def: Dictionary = DEFS[kind]
	best.until = now + (float(def.life) / maxf(0.1, _scale()) + 0.15) * 1000.0
	return best


func _scale() -> float:
	return clampf(speed, 1.0, 3.0)


## Pornește un efect la `pos`. `color` se amplifică peste 1 ca să intre în glow. `scale_k` mărește forma.
func play(kind: String, pos: Vector3, color: Color, scale_k := 1.0) -> void:
	if intensity <= 0.0 or not pool.has(kind) or DEFS[kind].get("loop", false):
		return
	var e := _take(kind)
	var p: GPUParticles3D = e.node
	var m: ParticleProcessMaterial = p.process_material
	m.color = Color(color.r * 1.5, color.g * 1.5, color.b * 1.5, 1.0)
	p.global_position = pos
	p.scale = Vector3.ONE * scale_k
	p.speed_scale = _scale()
	p.amount_ratio = clampf(budget * lerpf(0.4, 1.0, intensity), 0.1, 1.0)
	p.restart()
	p.emitting = true
	plays += 1
	counts[kind] = int(counts.get(kind, 0)) + 1


## Proiectil: un emițător continuu care zboară de la `from` la `to` (în 200 ms la 1×), apoi `on_arrive` (tip, culoare).
func bolt(from: Vector3, to: Vector3, color: Color, kind := "bolt", arrive := "spark") -> void:
	if intensity <= 0.0:
		return
	var e := _take(kind)
	var p: GPUParticles3D = e.node
	var m: ParticleProcessMaterial = p.process_material
	m.color = Color(color.r * 1.8, color.g * 1.8, color.b * 1.8, 1.0)
	p.global_position = from
	p.speed_scale = _scale()
	p.amount_ratio = clampf(budget * lerpf(0.4, 1.0, intensity), 0.1, 1.0)
	p.restart()
	p.emitting = true
	e.until = Time.get_ticks_msec() + 2000.0
	travel.append({"e": e, "from": from, "to": to, "t0": Time.get_ticks_msec(), "dur": 200.0 / _scale(), "color": color, "arrive": arrive})
	plays += 1
	counts[kind] = int(counts.get(kind, 0)) + 1
	set_process(true)


func _process(_d: float) -> void:
	var now := Time.get_ticks_msec()
	var keep := []
	for t in travel:
		var k := clampf((now - t.t0) / t.dur, 0.0, 1.0)
		var p: GPUParticles3D = t.e.node
		p.global_position = t.from.lerp(t.to, k) + Vector3(0, 0.5 * sin(PI * k), 0)
		if k >= 1.0:
			p.emitting = false
			t.e.until = now + 400.0
			if t.arrive != "":
				play(t.arrive, t.to, t.color)
				if t.arrive == "tidal":
					play("droplets", t.to, t.color)
		else:
			keep.append(t)
	travel = keep
	if travel.is_empty():
		set_process(false)


func set_speed(s: float) -> void:
	speed = s


## Oprește tot (sărit, rundă nouă): niciun efect rămas în urmă.
func clear() -> void:
	travel.clear()
	for kind in pool:
		for e in pool[kind]:
			e.node.emitting = false
			e.node.restart()
			e.node.emitting = false
			e.until = 0.0
	set_process(false)


## Compilează toate variantele înainte de prima luptă: fiecare tip emite o dată, sub tablă, într-un cadru.
func prewarm(at: Vector3) -> void:
	var saved := intensity
	intensity = 1.0
	for kind in DEFS:
		if DEFS[kind].get("loop", false):
			bolt(at, at + Vector3(0.1, 0, 0), Color(0.1, 0.1, 0.1), kind, "")
		else:
			play(kind, at, Color(0.1, 0.1, 0.1), 0.3)
	intensity = saved
	plays = 0
	counts.clear()
