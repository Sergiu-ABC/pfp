extends RefCounted
## Panoul de sinergii (pasul T1, profilul v1; L3 îl comprimă: zona C a fișei). Fiecare rând arată iconul sinergiei,
## numărul de familii și treptele ca puncte (● atinsă, ○ neatinsă; treapta activă aurie). Se arată doar sinergiile
## active și cele cărora le lipsește o familie; restul intră în rândul „+n”, cu lista în sfat. Hover pe un rând deschide
## fișa cu numele, efectele fiecărei trepte și familiile care dau sinergia (cele de pe tablă aprinse, restul estompate).
## Se folosește și la inspectarea unui rival (aceeași formă, alte unități, cu titlul lui). Doar citește regulile din `Logic`.

const Logic := preload("res://scripts/game_logic.gd")

const GOLD := Color(1.0, 0.81, 0.36)
const TEXT := Color(0.93, 0.95, 0.98)
const MUTED := Color(0.62, 0.68, 0.76)
const GOOD := Color(0.46, 0.9, 0.56)
const PANEL_BG := Color(0.065, 0.085, 0.115, 0.93)
const PANEL_LINE := Color(0.2, 0.26, 0.34)
const ACTIVE_BG := Color8(0x1F, 0x29, 0x1F)
const MAX_ROWS := 14   # rânduri de 26 la pasul 29, de la y 6 până la y 440 (fișa, zona C)


## Treptele unei sinergii ca puncte: ● atinsă, ○ neatinsă; treapta activă GOLD, cele trecute TEXT, cele viitoare MUTED.
class Dots extends Control:
	var count := 0
	var active := -1
	var steps: Array = []

	func _init(tiers: Array, have: int, idx: int) -> void:
		steps = tiers.map(func(t): return int(t.count))
		count = have
		active = idx
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		custom_minimum_size = Vector2(steps.size() * 11, 14)
		size_flags_vertical = Control.SIZE_SHRINK_CENTER

	func _draw() -> void:
		for i in steps.size():
			var c := Vector2(5.5 + i * 11, size.y * 0.5)
			var col: Color = GOLD if i == active else (TEXT if i < active else MUTED)
			if count >= steps[i]:
				draw_circle(c, 3.5, col)
			else:
				draw_arc(c, 3.0, 0.0, TAU, 16, col, 1.2, true)


var root: PanelContainer
var title: Label
var rows_box: VBoxContainer
var detail: PanelContainer
var detail_box: VBoxContainer
var rows := {}   # cheia sinergiei -> rândul (pentru scenarii și teste)
var extra: Array = []   # sinergiile strânse în rândul „+n”
var more_row: Control
var detail_key := ""
var _sig := ""
var _counts := {}
var _board_lines := {}
var growing := {}   # L5 §4.9: sinergiile care ar crește cu cardul de sub cursor


## `ui` e rădăcina interfeței; `top` e marginea de sus (zona C pornește din colțul stânga sus și crește în jos).
func build(ui: Control, top: float) -> void:
	root = PanelContainer.new()
	root.name = "SynergyPanel"
	root.add_theme_stylebox_override("panel", _box(PANEL_BG, PANEL_LINE, 1, 6))
	root.anchor_left = 0.0
	root.anchor_right = 0.0
	root.anchor_top = 0.0
	root.anchor_bottom = 0.0
	root.offset_left = 8
	root.offset_right = 176
	root.offset_top = top
	root.offset_bottom = top
	root.grow_vertical = Control.GROW_DIRECTION_END
	root.mouse_filter = Control.MOUSE_FILTER_PASS
	ui.add_child(root)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 3)
	root.add_child(col)
	title = _label("", 12, MUTED)   # doar la vizitarea unui rival: a cui e tabla
	title.clip_text = true
	title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	title.visible = false
	col.add_child(title)
	rows_box = VBoxContainer.new()
	rows_box.add_theme_constant_override("separation", 3)
	col.add_child(rows_box)
	detail = PanelContainer.new()
	detail.name = "SynergyDetail"
	detail.add_theme_stylebox_override("panel", _box(Color(0.05, 0.07, 0.1, 0.97), Color(0.4, 0.5, 0.62), 1, 6))
	detail.mouse_filter = Control.MOUSE_FILTER_IGNORE
	detail_box = VBoxContainer.new()
	detail_box.add_theme_constant_override("separation", 2)
	detail.add_child(detail_box)
	detail.visible = false
	ui.add_child(detail)
	root.visible = false


func _box(bg: Color, border: Color, width: int, radius: int) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(width)
	s.set_corner_radius_all(radius)
	s.content_margin_left = 5
	s.content_margin_right = 5
	s.content_margin_top = 3
	s.content_margin_bottom = 3
	return s


func _label(text: String, size: int, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


## Treapta activă pentru `count` familii: indexul în `tiers` sau -1.
static func active_index(key: String, count: int) -> int:
	var idx := -1
	var tiers := Logic.trait_tiers(key)
	for i in tiers.size():
		if count >= int(tiers[i].count):
			idx = i
	return idx


## Câte familii mai lipsesc până la următoarea treaptă; -1 dacă e atinsă ultima.
static func missing_for_next(key: String, count: int) -> int:
	for tier in Logic.trait_tiers(key):
		if count < int(tier.count):
			return int(tier.count) - count
	return -1


## Iconul sinergiei: elementul (el_*) sau rolul (rol_*) din game/ui/icons; null dacă lipsește.
static func icon(key: String) -> Texture2D:
	var kind: String = Logic.traits[key].get("kind", "role")
	var path := "res://ui/icons/%s_%s.svg" % ["el" if kind == "element" else "rol", key]
	return load(path) if ResourceLoader.exists(path) else null


## `units`: unitățile de pe tablă (proprii sau ale rivalului). `heading`: titlul, arătat doar când nu e gol (rivalul).
## `preview`: linia cardului de sub cursor (L5 §4.9). Sinergiile care ar crește cu ea primesc conturul TEXT și „+1”;
## una nouă apare temporar în listă. O linie deja pe tablă nu schimbă nimic (familiile se numără o dată).
func refresh(units: Array, heading: String, bonus := {}, preview := "") -> void:
	if not Logic.v1_active:
		root.visible = false
		return
	var counts := Logic.trait_counts(units, bonus)   # `bonus`: „Inimă de Element” (T4)
	var lines := {}
	for u in units:
		lines[u.line] = true
	growing.clear()
	if preview != "" and not lines.has(preview):
		var after := Logic.trait_counts(units + [{"line": preview, "rank": 0}], bonus)
		for key in after:
			if int(after[key]) > int(counts[key]):
				growing[key] = true
	var sig := JSON.stringify([counts, lines.keys(), heading, TranslationServer.get_locale(), growing.keys()])
	root.visible = true
	if sig == _sig:
		return
	_sig = sig
	_counts = counts
	_board_lines = lines
	title.text = heading
	title.visible = heading != ""
	for c in rows_box.get_children():
		rows_box.remove_child(c)
		c.queue_free()
	rows.clear()
	extra.clear()
	more_row = null
	hide_detail()
	var active: Array = []
	var close: Array = []
	var fresh: Array = []   # sinergii noi, aduse doar de cardul de sub cursor
	for key in Logic.traits:
		if counts[key] <= 0:
			if growing.has(key):
				fresh.append(key)
			continue
		if active_index(key, counts[key]) >= 0:
			active.append(key)
		elif missing_for_next(key, counts[key]) == 1:
			close.append(key)
		else:
			extra.append(key)
	for key in extra.duplicate():   # o sinergie care ar crește urcă din „+n” în listă, ca să se vadă
		if growing.has(key):
			extra.erase(key)
			close.append(key)
	var shown: Array = active + close + fresh
	var room := MAX_ROWS - (1 if title.visible else 0)
	if shown.size() + (0 if extra.is_empty() else 1) > room:
		extra = shown.slice(room - 1) + extra
		shown = shown.slice(0, room - 1)
	for key in shown:
		_add_row(key, counts[key])
	if not extra.is_empty():
		_add_more_row()
	if shown.is_empty() and extra.is_empty():
		rows_box.add_child(_label(tr("Tabla este goală."), 13, MUTED))


func _add_row(key: String, count: int) -> void:
	var idx := active_index(key, count)
	var row := PanelContainer.new()
	row.name = "Syn_" + key
	row.mouse_filter = Control.MOUSE_FILTER_STOP
	row.custom_minimum_size = Vector2(0, 26)
	row.add_theme_stylebox_override("panel", _box(ACTIVE_BG if idx >= 0 else Color(0.09, 0.11, 0.15, 0.7),
		GOLD if idx >= 0 else PANEL_LINE, 1, 4))
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 6)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(h)
	var ic := TextureRect.new()
	ic.texture = icon(key)
	ic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ic.custom_minimum_size = Vector2(20, 20)
	ic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	ic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	ic.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(ic)
	var n := _label(str(count), 15, GOLD if idx >= 0 else TEXT)
	n.custom_minimum_size = Vector2(16, 0)
	n.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	h.add_child(n)
	h.add_child(Dots.new(Logic.trait_tiers(key), count, idx))
	if growing.has(key):   # L5 §4.9: „+1” fantomă și conturul TEXT
		h.add_child(_label("+1", 13, Color(TEXT, 0.6)))
		row.add_theme_stylebox_override("panel", _box(ACTIVE_BG if idx >= 0 else Color(0.09, 0.11, 0.15, 0.7), TEXT, 2, 4))
		row.modulate.a = 1.0 if count > 0 else 0.7
	row.mouse_entered.connect(show_detail.bind(key))
	row.mouse_exited.connect(func(): if detail_key == key: hide_detail())
	rows_box.add_child(row)
	rows[key] = row


## Rândul „+n”: sinergiile care nu sunt active și nici la o familie de prag; lista lor e în sfat.
func _add_more_row() -> void:
	var row := PanelContainer.new()
	row.name = "SynMore"
	row.mouse_filter = Control.MOUSE_FILTER_STOP
	row.add_theme_stylebox_override("panel", _box(Color(0.09, 0.11, 0.15, 0.55), PANEL_LINE, 1, 4))
	var tips: Array = []
	for key in extra:
		var miss := missing_for_next(key, _counts[key])
		tips.append("%s %d%s" % [tr(Logic.traits[key].label), _counts[key], ("  ·  " + tr("mai lipsesc %d") % miss) if miss > 0 else ""])
	row.tooltip_text = "\n".join(tips)
	row.add_child(_label("+%d" % extra.size(), 14, MUTED))
	rows_box.add_child(row)
	more_row = row


## Fișa unei sinergii: numele, efectul fiecărei trepte și familiile care o dau (cele de pe tablă aprinse, restul estompate).
func show_detail(key: String) -> void:
	detail_key = key
	for c in detail_box.get_children():
		detail_box.remove_child(c)
		c.queue_free()
	var def: Dictionary = Logic.traits[key]
	var count: int = _counts.get(key, 0)
	var idx := active_index(key, count)
	detail_box.add_child(_label("%s · %d" % [tr(def.label), count], 16, GOLD))
	var missing := missing_for_next(key, count)
	detail_box.add_child(_label(tr("mai lipsesc %d") % missing if missing > 0 else tr("treaptă maximă"), 12, MUTED if missing > 0 else GOOD))
	var tiers := Logic.trait_tiers(key)
	for i in tiers.size():
		var color := GOLD if i == idx else (TEXT if i < idx else MUTED)
		detail_box.add_child(_label("%s%s" % ["▶ " if i == idx else "   ", tr("%d familii: %s") % [int(tiers[i].count), tr(tiers[i].description)]], 13, color))
	detail_box.add_child(_label(tr("Familii care dau sinergia"), 12, MUTED))
	for line in Logic.trait_lines(key):
		var on: bool = _board_lines.has(line)
		var l := _label("%s %s" % ["●" if on else "○", tr(Logic.species[line].names[0])], 13, TEXT)
		l.name = "Line_" + line
		l.modulate = Color(1, 1, 1, 1.0 if on else 0.38)
		detail_box.add_child(l)
	detail.reset_size()
	detail.visible = true
	var row: Control = rows.get(key)
	if row != null:
		var size := detail.get_combined_minimum_size()
		var vp := root.get_viewport_rect().size
		var pos := Vector2(row.global_position.x + row.size.x + 14, row.global_position.y)
		pos.y = clampf(pos.y, 4.0, maxf(4.0, vp.y - size.y - 4.0))
		detail.position = pos


func hide_detail() -> void:
	detail_key = ""
	detail.visible = false


## Ce se aprinde în fișă pentru o sinergie, pentru teste: {linie: pe tablă?}.
func detail_lines(key: String) -> Dictionary:
	var out := {}
	for line in Logic.trait_lines(key):
		out[line] = _board_lines.has(line)
	return out
