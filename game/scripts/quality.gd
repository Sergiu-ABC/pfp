class_name Quality
extends RefCounted
## Presetările de calitate grafică (pasul G1): 0 = Low (Mobile), 1 = Medium, 2 = High (Forward+).
## Rendererul se schimbă doar la pornire: alegerea scrie `override.cfg`, iar jocul oferă o repornire.
## Orice efect nou din pașii G are o ramură pentru `level` 0 (ieftină) și una pentru 1–2.

const NAMES := ["Scăzută", "Medie", "Înaltă"]   # chei de traducere (Low / Medium / High)
const MOBILE := "mobile"
const FORWARD := "forward_plus"


## Rendererul care rulează acum.
static func running_renderer() -> String:
	return String(ProjectSettings.get_setting("rendering/renderer/rendering_method", MOBILE))


static func is_forward() -> bool:
	return running_renderer() == FORWARD


## Rendererul cerut de o presetare.
static func renderer_for(preset: int) -> String:
	return FORWARD if preset >= 1 else MOBILE


## Presetarea implicită: Medium pe un GPU dedicat, Low în rest (iGPU, GPU software, necunoscut).
static func auto_preset() -> int:
	return 1 if is_dedicated_gpu(RenderingServer.get_video_adapter_type(), RenderingServer.get_video_adapter_name(),
			RenderingServer.get_video_adapter_vendor()) else 0


static func is_dedicated_gpu(type: int, adapter: String, vendor: String) -> bool:
	if type == RenderingDevice.DEVICE_TYPE_DISCRETE_GPU:
		return true
	if type == RenderingDevice.DEVICE_TYPE_INTEGRATED_GPU or type == RenderingDevice.DEVICE_TYPE_CPU or type == RenderingDevice.DEVICE_TYPE_VIRTUAL_GPU:
		return false
	var s := (adapter + " " + vendor).to_lower()   # tip necunoscut (OTHER): după nume
	if s.contains("intel") or s.contains("llvmpipe") or s.contains("software") or s.contains("microsoft basic"):
		return false
	return s.contains("geforce") or s.contains("rtx") or s.contains("gtx") or s.contains("radeon rx") or s.contains("radeon pro") \
		or s.contains("nvidia") or s.contains("arc a")


## Nivelul care se poate reda de fapt: fără Forward+, Medium și High cad la Low până la repornire.
static func effective(preset: int) -> int:
	return preset if is_forward() else 0


static func override_path() -> String:
	var dir := OS.get_executable_path().get_base_dir() if OS.has_feature("template") else ProjectSettings.globalize_path("res://")
	return dir.path_join("override.cfg")


## Scrie rendering_method în override.cfg (păstrează restul cheilor). Întoarce true dacă s-a scris.
static func write_override(preset: int) -> bool:
	var cf := ConfigFile.new()
	var path := override_path()
	cf.load(path)   # lipsa fișierului nu e o eroare
	cf.set_value("rendering", "renderer/rendering_method", renderer_for(preset))
	cf.set_value("rendering", "renderer/rendering_method.mobile", renderer_for(preset))
	return cf.save(path) == OK


## Rendererul din override.cfg e deja cel cerut?
static func override_matches(preset: int) -> bool:
	var cf := ConfigFile.new()
	var want := renderer_for(preset)
	if cf.load(override_path()) == OK:
		return String(cf.get_value("rendering", "renderer/rendering_method", running_renderer())) == want
	return running_renderer() == want


## Aplică presetarea pe mediu, soare și viewport. `glow` e intensitatea de bază a străluciri (înainte de scara efectelor).
static func apply(preset: int, env: Environment, sun: DirectionalLight3D, vp: Viewport) -> Dictionary:
	var level := effective(preset)
	var fwd := level >= 1
	# Anti-aliasing: MSAA 2× la Low; FXAA la Medium, TAA (+FXAA) la High; MSAA nu se cumulează cu ele.
	vp.msaa_3d = Viewport.MSAA_DISABLED if fwd else Viewport.MSAA_2X
	vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA if fwd else Viewport.SCREEN_SPACE_AA_DISABLED
	vp.use_taa = level >= 2
	# Umbre: dure la Low; moi la Medium; PCSS (distanță unghiulară) la High.
	RenderingServer.directional_soft_shadow_filter_set_quality(
		[RenderingServer.SHADOW_QUALITY_HARD, RenderingServer.SHADOW_QUALITY_SOFT_MEDIUM, RenderingServer.SHADOW_QUALITY_SOFT_HIGH][level])
	# G9: umbre mai moi (blur 1,6 → 2,2 la Medium, PCSS 0,7° → 1,1° la High) și mai dense (opacitate 1, SSAO pe lumina directă).
	sun.shadow_blur = [1.0, 2.2, 1.2][level]
	sun.light_angular_distance = 1.1 if level >= 2 else 0.0
	sun.directional_shadow_max_distance = 45.0
	# Efectele de ecran (Forward+).
	env.ssao_enabled = fwd
	env.ssao_radius = 1.4
	env.ssao_intensity = 1.8
	env.ssao_power = 1.6
	env.ssao_light_affect = 0.25 if fwd else 0.0   # G9: AO-ul se vede și în lumină, nu doar în umbră (contrast de diorama)
	env.ssao_detail = 0.6
	env.ssil_enabled = level >= 2
	env.ssil_radius = 4.0
	env.ssil_intensity = 0.8
	env.volumetric_fog_enabled = fwd
	env.volumetric_fog_density = 0.012 if level == 1 else 0.016
	env.volumetric_fog_albedo = Color(0.62, 0.7, 0.86)
	env.volumetric_fog_emission = Color(0.04, 0.06, 0.1)
	env.volumetric_fog_emission_energy = 0.4
	env.volumetric_fog_length = 40.0
	env.volumetric_fog_gi_inject = 0.0
	sun.light_volumetric_fog_energy = 1.0 if fwd else 0.0
	# Glow: mai larg și mai discret în Forward+ (nivele multiple, cu bloom mic).
	env.glow_enabled = true
	env.glow_hdr_threshold = 1.1
	env.glow_bloom = 0.04 if fwd else 0.0
	env.glow_hdr_luminance_cap = 6.0
	# G9: corecția de culoare (contrast și saturație ușor mai mari), doar în Forward+; Low rămâne ca înainte.
	env.adjustment_enabled = fwd
	env.adjustment_brightness = 1.0
	env.adjustment_contrast = 1.07
	env.adjustment_saturation = 1.1
	return {"level": level, "base_glow": 0.62 if fwd else 0.55}
