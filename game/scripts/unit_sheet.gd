extends RefCounted
## L5 §4.6, zona H: fișa unității, în dreapta jos, deasupra HUD-ului (308 lățime, cel mult 286 înălțime, apoi
## derulează). Aceeași fișă servește tabla, banca, magazinul (detaliile ofertei) și Târgul; conținutul îl dă main.gd.

const Logic := preload("res://scripts/game_logic.gd")
const CostColors := preload("res://scripts/cost_colors.gd")
const CostGem := preload("res://scripts/cost_gem.gd")
const SynergyPanel := preload("res://scripts/synergy_panel.gd")

const W := 308.0
const MAX_H := 286.0
const BOTTOM := -128.0   # marginea de sus a HUD-ului (−120) și 8 de aer; zona H crește în sus
const INNER := W - 28.0   # marginile (2 × 8) și locul barei de derulare
const HOME := Color(0.30, 0.64, 1.0)
const AWAY := Color(1.0, 0.36, 0.30)
const GOLD := Color(1.0, 0.81, 0.36)
const TEXT := Color(0.93, 0.95, 0.98)
const MUTED := Color(0.62, 0.68, 0.76)
const BAD := Color(1.0, 0.42, 0.36)
const BAR_COLORS := {"hp": Color(0.46, 0.9, 0.56), "attack": Color(1.0, 0.62, 0.36), "power": Color(0.62, 0.55, 1.0)}

static var _max := {}   # statistica cea mai mare din set (forma finală), ca barele să fie comparabile între unități

var main
var panel: PanelContainer
var scroll: ScrollContainer
var frame: PanelContainer
var portrait: TextureRect
var gem
var name_label: Label
var stars: Label
var team: Label
var close_btn: Button
var elems: HBoxContainer
var role_label: Label
var bars := {}           # "hp" | "attack" | "power" -> {"bar": ProgressBar, "value": Label}
var extra_stats: Label   # rază și cadență
var ability_name: Label
var ability_desc: Label
var progress: Label      # doar la oferte: copiile ★, evoluția, motivul de refuz
var body: Label          # ținta, previzualizarea obiectului, tipurile, îndemnul
var items: HFlowContainer
var syn: HFlowContainer
var foot: Label          # stocul și prețul de vânzare
var line_key := ""


func build(game, node_name: String, closable := false) -> RefCounted:
	main = game
	panel = PanelContainer.new()
	panel.name = node_name
	panel.mouse_filter = Control.MOUSE_FILTER_STOP if closable else Control.MOUSE_FILTER_IGNORE
	panel.anchor_left = 1.0
	panel.anchor_right = 1.0
	panel.anchor_top = 1.0
	panel.anchor_bottom = 1.0
	panel.offset_left = -W - 8.0
	panel.offset_right = -8.0
	panel.offset_bottom = BOTTOM
	panel.offset_top = BOTTOM - 120.0
	panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	scroll = ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	scroll.mouse_filter = Control.MOUSE_FILTER_PASS if closable else Control.MOUSE_FILTER_IGNORE
	panel.add_child(scroll)
	var box := VBoxContainer.new()
	box.name = "SheetBox"
	box.add_theme_constant_override("separation", 3)
	box.custom_minimum_size.x = INNER
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	scroll.add_child(box)

	# Antet: portretul de 56 cu rama costului și bijuteria, numele, stelele și ▲/■; dedesubt elementele și rolul.
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 8)
	head.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(head)
	frame = PanelContainer.new()
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.custom_minimum_size = Vector2(56, 56)
	head.add_child(frame)
	portrait = TextureRect.new()
	portrait.mouse_filter = Control.MOUSE_FILTER_IGNORE
	portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	frame.add_child(portrait)
	gem = CostGem.new()
	gem.position = Vector2(38, 38)
	frame.add_child(gem)
	var titles := VBoxContainer.new()
	titles.add_theme_constant_override("separation", 1)
	titles.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	titles.mouse_filter = Control.MOUSE_FILTER_IGNORE
	head.add_child(titles)
	var name_row := HBoxContainer.new()
	name_row.add_theme_constant_override("separation", 6)
	name_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	titles.add_child(name_row)
	team = _label("", 15, HOME)
	name_row.add_child(team)
	name_label = _label("", 17, TEXT)
	name_label.clip_text = true
	name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_row.add_child(name_label)
	if closable:
		close_btn = Button.new()
		close_btn.text = "×"
		close_btn.custom_minimum_size = Vector2(22, 22)
		close_btn.focus_mode = Control.FOCUS_NONE
		close_btn.add_theme_font_size_override("font_size", 14)
		name_row.add_child(close_btn)
	stars = _label("", 14, GOLD)
	name_row.add_child(stars)
	if close_btn != null:
		name_row.move_child(close_btn, -1)
	var kind_row := HBoxContainer.new()
	kind_row.add_theme_constant_override("separation", 4)
	kind_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	kind_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	titles.add_child(kind_row)
	elems = HBoxContainer.new()
	elems.add_theme_constant_override("separation", 2)
	elems.mouse_filter = Control.MOUSE_FILTER_IGNORE
	kind_row.add_child(elems)
	role_label = _label("", 12, MUTED)
	kind_row.add_child(role_label)
	extra_stats = _label("", 12, MUTED)   # rază și cadență, pe rândul rolului
	extra_stats.clip_text = true
	extra_stats.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	extra_stats.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	kind_row.add_child(extra_stats)

	# PV, atac și putere: bare scurte cu cifre.
	for key in ["hp", "attack", "power"]:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 6)
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		box.add_child(row)
		var caption := _label({"hp": "PV", "attack": "Atac", "power": "Putere"}[key], 12, MUTED)
		caption.custom_minimum_size.x = 52
		row.add_child(caption)
		var bar := ProgressBar.new()
		bar.show_percentage = false
		bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bar.custom_minimum_size = Vector2(150, 7)
		bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		var fill := StyleBoxFlat.new()
		fill.bg_color = BAR_COLORS[key]
		fill.set_corner_radius_all(2)
		var bg := StyleBoxFlat.new()
		bg.bg_color = Color(0.02, 0.03, 0.05, 0.7)
		bg.set_corner_radius_all(2)
		bar.add_theme_stylebox_override("fill", fill)
		bar.add_theme_stylebox_override("background", bg)
		row.add_child(bar)
		var value := _label("", 13, TEXT)
		value.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		row.add_child(value)
		bars[key] = {"bar": bar, "value": value}

	# Abilitatea: numele și un rând.
	ability_name = _label("", 14, GOLD)
	box.add_child(ability_name)
	ability_desc = _wrap(_label("", 13, TEXT))
	box.add_child(ability_desc)
	progress = _wrap(_label("", 13, TEXT))
	box.add_child(progress)
	body = _wrap(_label("", 12, MUTED))
	box.add_child(body)
	items = HFlowContainer.new()   # cele 3 locuri de obiecte (L2)
	items.name = "SheetItems"
	items.add_theme_constant_override("h_separation", 10)
	items.add_theme_constant_override("v_separation", 2)
	items.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(items)
	syn = HFlowContainer.new()   # sinergiile unității: icon și numărul de pe tabla arătată în C
	syn.name = "SheetTraits"
	syn.add_theme_constant_override("h_separation", 8)
	syn.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(syn)
	foot = _label("", 12, MUTED)
	box.add_child(foot)
	panel.visible = false
	return self


func _label(text: String, size: int, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


func _wrap(l: Label) -> Label:
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size.x = INNER
	return l


static func stat_max(stat: String) -> float:
	if _max.is_empty():
		for s in ["hp", "attack", "power"]:
			_max[s] = 1.0
		for line in Logic.species:
			var spec: Dictionary = Logic.species[line]
			var d := Logic.describe({"line": line, "rank": spec.forms.size() - 1})
			for s in ["hp", "attack", "power"]:
				_max[s] = maxf(_max[s], float(d[s]))
	return _max[stat]


## `data`: line, rank, hp, max_hp, side ("home" | "away" | ""), lines (rândurile din `body`), progress (doar la oferte),
## foot. Obiectele le umple main.gd în `items` (același rând ca în L2).
func fill(data: Dictionary) -> void:
	line_key = data.line
	var rank: int = data.get("rank", 0)
	var monster := Logic.is_monster(line_key)   # A5: un monstru are o singură formă, fără cost și fără sinergii
	var form_count: int = 1 if monster else Logic.species[line_key].forms.size()
	var d := Logic.describe({"line": line_key, "rank": rank, "stage": int(data.get("stage", 2))})
	var cost := int(d.cost)
	var tier: Color = Color.html(Logic.MONSTERS.color) if monster else CostColors.color(cost)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.05, 0.07, 0.1, 0.95)
	sb.border_color = tier
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(6)
	sb.set_content_margin_all(8)
	panel.add_theme_stylebox_override("panel", sb)
	var fr := StyleBoxFlat.new()
	fr.bg_color = Color(0.07, 0.09, 0.12)
	fr.border_color = tier
	fr.set_border_width_all(2)
	fr.set_corner_radius_all(4)
	fr.set_content_margin_all(2)
	frame.add_theme_stylebox_override("panel", fr)
	portrait.texture = main.portraits.get_portrait(line_key) if main.portraits != null else null
	gem.cost = cost
	gem.visible = not monster
	name_label.text = main.tr(d.name)
	stars.text = "" if monster else "★".repeat(rank + 1) + "☆".repeat(form_count - rank - 1)   # raritatea e în titlul ofertei
	var side: String = data.get("side", "")
	team.visible = side != ""
	team.text = "▲" if side == "home" else "■"
	team.add_theme_color_override("font_color", HOME if side == "home" else AWAY)
	for c in elems.get_children():
		elems.remove_child(c)
		c.queue_free()
	for t in d.types:
		elems.add_child(_icon("res://ui/icons/el_%s.svg" % t, 16))
	elems.add_child(_icon("res://ui/icons/rol_%s.svg" % d.role, 16))
	role_label.text = main.tr(Logic.traits[d.role].label) if Logic.traits.has(d.role) else ""
	var values := {"hp": [int(data.get("hp", d.hp)), int(data.get("max_hp", d.hp))], "attack": [int(d.attack), 0], "power": [int(d.power), 0]}
	for key in bars:
		var b: Dictionary = bars[key]
		var v: Array = values[key]
		b.bar.max_value = stat_max(key)
		b.bar.value = v[0]
		b.value.text = "%d/%d" % [v[0], v[1]] if key == "hp" else str(v[0])
	bars.hp.bar.max_value = maxf(stat_max("hp"), float(values.hp[1]))
	extra_stats.text = main.tr("rază %d · cadență %d") % [int(d.reach), int(d.cadence)]
	var ability: Dictionary = Logic.abilities[d.effect]
	ability_name.text = "%s · %s" % [main.tr(d.move), main.tr(Logic.types[d.types[0]].label)]
	ability_desc.text = main.tr(ability.description)
	if monster and Logic.monsters[line_key].has("passiveDescription"):
		ability_desc.text += "
" + main.tr(Logic.monsters[line_key].passiveDescription)
	var prog: Array = data.get("progress", [])
	progress.text = "\n".join(prog)
	progress.visible = not prog.is_empty()
	var lines: Array = data.get("lines", [])
	body.text = "\n".join(lines)
	body.visible = not lines.is_empty()
	for c in syn.get_children():
		syn.remove_child(c)
		c.queue_free()
	var counts: Dictionary = data.get("counts", {})
	for key in ([] if monster else [d.role] + Array(d.types)):
		if not Logic.traits.has(key):
			continue
		var cell := HBoxContainer.new()
		cell.add_theme_constant_override("separation", 3)
		cell.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var tex := SynergyPanel.icon(key)
		if tex != null:
			var ic := _icon("", 16)
			ic.texture = tex
			cell.add_child(ic)
		var n := int(counts.get(key, 0))
		var active := SynergyPanel.active_index(key, n) >= 0
		cell.add_child(_label("%s %d" % [main.tr(Logic.traits[key].label), n], 12, GOLD if active else TEXT))
		syn.add_child(cell)
	syn.visible = syn.get_child_count() > 0
	foot.text = data.get("foot", "")
	foot.visible = foot.text != ""


func _icon(path: String, size: int) -> TextureRect:
	var r := TextureRect.new()
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	r.custom_minimum_size = Vector2(size, size)
	r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	r.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	r.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	if path != "" and ResourceLoader.exists(path):
		r.texture = load(path)
	return r


## Înălțimea: conținutul, cel mult 286 (apoi derulează); marginea de jos rămâne la −128.
func place() -> void:
	var content: float = scroll.get_child(0).get_combined_minimum_size().y
	var h := minf(content + 16.0, MAX_H)
	scroll.custom_minimum_size.y = h - 16.0
	panel.offset_top = BOTTOM - h
	panel.offset_bottom = BOTTOM
