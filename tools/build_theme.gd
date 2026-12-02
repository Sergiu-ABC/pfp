extends SceneTree
## Construiește game/ui/theme.tres (pasul G6): font Nunito, panouri 9-slice cu ramă după raritate, butoane cu stări,
## tooltipuri cu chenar. Rulare (după un import al proiectului):
##   Godot_v4.7.2-stable_win64_console.exe --headless --path game --script res://../tools/build_theme.gd
## Alternativ, din dosarul proiectului: --script ../tools/build_theme.gd

const OUT := "res://ui/theme.tres"
const M := 10   # marginea de tăiere 9-slice, în pixeli ai texturii de 32×32

const BG := Color(0.065, 0.085, 0.115, 0.95)
const LINE := Color(0.2, 0.26, 0.34)
const GOLD := Color(1.0, 0.81, 0.36)
const CostColors := preload("res://scripts/cost_colors.gd")   # sursa unică a culorii costului (L1)
const TIER := CostColors.COLORS


## Textură 32×32: colț rotunjit, ramă de 2 px, umplere cu un gradient fin, linie de lumină sus.
static func frame(fill: Color, border: Color, glow := 0.0) -> ImageTexture:
	var n := 32
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	var r := 7.0
	for y in n:
		for x in n:
			var px := Vector2(x + 0.5, y + 0.5)
			var half := Vector2(n, n) * 0.5
			var q := (px - half).abs() - (half - Vector2(r, r))
			var d := Vector2(maxf(q.x, 0.0), maxf(q.y, 0.0)).length() + minf(maxf(q.x, q.y), 0.0) - r   # distanța semnată
			var a := clampf(0.5 - d, 0.0, 1.0)
			if a <= 0.0:
				continue
			var inside := clampf(-d - 1.5, 0.0, 1.0)   # 0 pe ramă, 1 în interior
			var base := fill.lerp(fill.lightened(0.06), 1.0 - float(y) / n)
			var col := border.lerp(base, inside)
			if glow > 0.0 and d > -6.0:
				col = col.lerp(border, glow * clampf((d + 6.0) / 4.0, 0.0, 1.0) * 0.5)
			if y == 3 and inside > 0.9:
				col = col.lightened(0.08)
			img.set_pixel(x, y, Color(col.r, col.g, col.b, col.a * a))
	return ImageTexture.create_from_image(img)


static func slice(fill: Color, border: Color, glow := 0.0, pad := Vector4(10, 6, 10, 6)) -> StyleBoxTexture:
	var s := StyleBoxTexture.new()
	s.texture = frame(fill, border, glow)
	s.texture_margin_left = M
	s.texture_margin_right = M
	s.texture_margin_top = M
	s.texture_margin_bottom = M
	s.content_margin_left = pad.x
	s.content_margin_top = pad.y
	s.content_margin_right = pad.z
	s.content_margin_bottom = pad.w
	return s


func _initialize() -> void:
	var th := Theme.new()
	var base: Font = load("res://fonts/Nunito-Variable.ttf")
	var fv := FontVariation.new()
	fv.base_font = base
	fv.variation_opentype = {TextServerManager.get_primary_interface().name_to_tag("wght"): 600}
	th.default_font = fv
	th.default_font_size = 15

	th.set_stylebox("panel", "PanelContainer", slice(BG, LINE))
	th.set_stylebox("panel", "Panel", slice(BG, LINE))
	# panouri cu ramă după raritate: PanelRarity1..5 (variații ale lui PanelContainer)
	for tier in TIER:
		var name := "PanelRarity%d" % tier
		th.set_type_variation(name, "PanelContainer")
		th.set_stylebox("panel", name, slice(BG, TIER[tier], 0.5 if tier >= 4 else 0.0))
		# carduri din magazin: butoane cu aceeași ramă
		var card := "CardButton%d" % tier
		th.set_type_variation(card, "Button")
		th.set_stylebox("normal", card, slice(CostColors.card_fill(tier), TIER[tier], 0.3 if tier >= 4 else 0.0))
		th.set_stylebox("hover", card, slice(CostColors.card_fill_hover(tier), CostColors.hover_border(tier), 0.5))
		th.set_stylebox("pressed", card, slice(Color(0.1, 0.13, 0.18), GOLD))
		th.set_stylebox("disabled", card, slice(CostColors.card_fill_disabled(tier), TIER[tier]))   # rama rămâne plină (contrast ≥ 3:1)
	# butoane cu stări
	th.set_stylebox("normal", "Button", slice(Color(0.13, 0.17, 0.23), Color(0.27, 0.34, 0.44)))
	th.set_stylebox("hover", "Button", slice(Color(0.19, 0.25, 0.33), Color(0.55, 0.66, 0.8)))
	th.set_stylebox("pressed", "Button", slice(Color(0.1, 0.13, 0.18), GOLD))
	th.set_stylebox("disabled", "Button", slice(Color(0.09, 0.11, 0.14), Color(0.16, 0.2, 0.26)))
	var focus := StyleBoxFlat.new()   # focus vizibil: chenar auriu gros
	focus.bg_color = Color(0, 0, 0, 0)
	focus.draw_center = false
	focus.border_color = Color(1.0, 0.9, 0.45)
	focus.set_border_width_all(3)
	focus.set_corner_radius_all(7)
	focus.set_expand_margin_all(3)
	for cls in ["Button", "OptionButton", "HSlider"]:
		th.set_stylebox("focus", cls, focus)
	th.set_color("font_color", "Button", Color(0.93, 0.95, 0.98))
	th.set_color("font_hover_color", "Button", Color.WHITE)
	th.set_color("font_disabled_color", "Button", Color(0.45, 0.5, 0.56))
	th.set_color("font_shadow_color", "Label", Color(0, 0, 0, 0.55))
	th.set_constant("shadow_offset_x", "Label", 1)
	th.set_constant("shadow_offset_y", "Label", 1)
	# tooltip: titlu pe primul rând, descriere dedesubt (primul rând al textului e titlul; vezi main.gd/_tooltip_title)
	th.set_stylebox("panel", "TooltipPanel", slice(Color(0.05, 0.07, 0.1, 0.97), Color(0.4, 0.5, 0.62), 0.0, Vector4(10, 7, 10, 7)))
	th.set_color("font_color", "TooltipLabel", Color(0.93, 0.95, 0.98))
	th.set_font_size("font_size", "TooltipLabel", 14)
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.04, 0.05, 0.07)
	bg.set_corner_radius_all(3)
	var fill := StyleBoxFlat.new()
	fill.bg_color = Color(0.55, 0.72, 1.0)
	fill.set_corner_radius_all(3)
	th.set_stylebox("background", "ProgressBar", bg)
	th.set_stylebox("fill", "ProgressBar", fill)
	var err := ResourceSaver.save(th, OUT)
	print("THEME ", OUT, " err=", err)
	quit(0 if err == OK else 1)
