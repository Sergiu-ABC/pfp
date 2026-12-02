extends RefCounted
## Grila rețetelor (pasul T2, profilul v1): 5×5, componentă pe rând × componentă pe coloană, cu obiectul complet din
## fiecare celulă. Se deschide cu tasta R sau cu butonul din inventar. Trecerea cu mouse-ul peste o celulă arată
## rețeta și efectul; cu o componentă aleasă din inventar, rândul și coloana ei sunt evidențiate. L2: componentele pe care
## le ai au chenarul verde și numărul (×n), iar rețetele pe care le poți face acum au celula verde. Doar citește `Logic`.

const Logic := preload("res://scripts/game_logic.gd")

const GOLD := Color(1.0, 0.81, 0.36)
const TEXT := Color(0.93, 0.95, 0.98)
const MUTED := Color(0.62, 0.68, 0.76)
const PANEL_BG := Color(0.065, 0.085, 0.115, 0.97)
const PANEL_LINE := Color(0.4, 0.5, 0.62)
const OWNED := Color(0.46, 0.9, 0.56)   # GOOD din main.gd: ce ai în inventar

var root: PanelContainer
var grid: GridContainer
var detail: Label
var cells := {}      # „a+b” -> celula (pentru scenarii și teste)
var headers := {}    # cheia componentei -> antetele (rând, coloană)
var _picked := ""
var _owned := {}     # L2: cheia componentei -> câte ai în inventar
var _hint := ""


## `ui` e rădăcina interfeței; panoul stă în centru, deasupra restului.
func build(ui: Control) -> void:
	root = PanelContainer.new()
	root.name = "RecipePanel"
	root.add_theme_stylebox_override("panel", _box(PANEL_BG, PANEL_LINE, 2, 8, 12))
	root.anchor_left = 0.5
	root.anchor_right = 0.5
	root.anchor_top = 0.5
	root.anchor_bottom = 0.5
	root.grow_horizontal = Control.GROW_DIRECTION_BOTH
	root.grow_vertical = Control.GROW_DIRECTION_BOTH
	root.mouse_filter = Control.MOUSE_FILTER_STOP
	root.visible = false
	ui.add_child(root)


func is_open() -> bool:
	return root != null and root.visible


func toggle(picked := "", owned := {}) -> void:
	if is_open():
		root.visible = false
	else:
		open(picked, owned)


func open(picked := "", owned := {}) -> void:
	if not Logic.v1_active:
		return
	_picked = picked
	_owned = owned
	_fill()
	root.visible = true


func close() -> void:
	if root != null:
		root.visible = false


## Cu un obiect ales din inventar deschis deja: reevidențiază rândul și coloana.
func set_picked(picked: String) -> void:
	if is_open() and picked != _picked:
		_picked = picked
		_fill()


func _fill() -> void:
	for c in root.get_children():
		root.remove_child(c)
		c.queue_free()
	cells.clear()
	headers.clear()
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 6)
	root.add_child(col)
	var top := HBoxContainer.new()
	col.add_child(top)
	var title := _label(tr("Rețete"), 18, TEXT)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(title)
	var close_btn := Button.new()
	close_btn.text = "×"
	close_btn.focus_mode = Control.FOCUS_NONE
	close_btn.pressed.connect(close)
	top.add_child(close_btn)
	_hint = tr("Două componente pe aceeași unitate se combină într-un obiect complet. Cel mult 3 obiecte pe unitate.")
	var keys: Array = Logic.components.keys()
	grid = GridContainer.new()
	grid.columns = keys.size() + 1
	grid.add_theme_constant_override("h_separation", 4)
	grid.add_theme_constant_override("v_separation", 4)
	col.add_child(grid)
	grid.add_child(Control.new())
	for b in keys:
		grid.add_child(_header(b))
	for a in keys:
		grid.add_child(_header(a))
		for b in keys:
			grid.add_child(_cell(a, b))
	detail = _label(_hint, 13, MUTED)
	detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	detail.custom_minimum_size = Vector2(620, 40)
	col.add_child(detail)
	col.add_child(_label(tr("R sau Esc închide"), 11, MUTED))


func _header(key: String) -> PanelContainer:
	var def: Dictionary = Logic.components[key]
	var lit := key == _picked
	var have: int = _owned.get(key, 0)
	var p := PanelContainer.new()
	p.name = "Head_" + key
	p.add_theme_stylebox_override("panel", _box(Color(0.1, 0.13, 0.18), GOLD if lit else (OWNED if have > 0 else Color(0.2, 0.26, 0.34)), 2 if lit or have > 0 else 1, 5, 4))
	p.tooltip_text = tr(def.label) + ": " + tr(def.description)
	var l := _label("%s %s%s" % [def.glyph, tr(def.label), (" ×%d" % have) if have > 0 else ""], 12, Color.html(def.color))
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.custom_minimum_size = Vector2(112, 0)
	p.add_child(l)
	headers[key] = headers.get(key, []) + [p]
	return p


func _cell(a: String, b: String) -> PanelContainer:
	var made: String = Logic.recipe_for(a, b)
	var def: Dictionary = Logic.items[made]
	var lit := _picked != "" and (a == _picked or b == _picked)
	var ready := can_make(a, b)
	var p := PanelContainer.new()
	p.name = "Cell_%s_%s" % [a, b]
	var bg := Color(0.12, 0.16, 0.22) if lit else (Color(0.08, 0.17, 0.11) if ready else Color(0.08, 0.1, 0.14))
	p.add_theme_stylebox_override("panel", _box(bg, GOLD if lit else (OWNED if ready else Color(0.2, 0.26, 0.34)), 2 if lit or ready else 1, 5, 4))
	p.mouse_filter = Control.MOUSE_FILTER_STOP
	var l := _label("%s %s" % [def.glyph, tr(def.label)], 12, Color.html(def.color))
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.custom_minimum_size = Vector2(112, 0)
	p.add_child(l)
	var text := "%s + %s → %s: %s" % [tr(Logic.components[a].label), tr(Logic.components[b].label), tr(def.label), tr(def.description)]
	p.mouse_entered.connect(func(): detail.text = text)
	p.mouse_exited.connect(func(): detail.text = _hint)
	cells[a + "+" + b] = p
	cells[b + "+" + a] = p
	return p


## Poți face rețeta acum: ai ambele componente (două, dacă e aceeași).
func can_make(a: String, b: String) -> bool:
	return _owned.get(a, 0) >= (2 if a == b else 1) and _owned.get(b, 0) >= 1


## Textul rețetei unei celule (pentru teste și previzualizări).
static func recipe_text(a: String, b: String) -> String:
	var made: String = Logic.recipe_for(a, b)
	return "%s + %s → %s" % [Logic.components[a].label, Logic.components[b].label, Logic.items[made].label]


func _box(bg: Color, border: Color, width: int, radius: int, margin: int) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(width)
	s.set_corner_radius_all(radius)
	s.content_margin_left = margin
	s.content_margin_right = margin
	s.content_margin_top = margin / 2
	s.content_margin_bottom = margin / 2
	return s


func _label(text: String, size: int, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l
