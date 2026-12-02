extends RefCounted
## Interfața Pactelor (pasul T4, profilul v1). Un ecran peste tablă, cu 3 cărți (nume, tip, efect), butonul de reroll și
## cronometrul; jos, pactele deja alese ca pictograme mici. Doar citește starea (`state.pact` local, sau oferta proprie
## din vedere online); alegerea trece prin `main.act_pact_pick`, reroll-ul prin `main.act_pact_reroll`.
## Pictogramele pactelor alese (`chip`) se folosesc și în lista de jucători și la inspectarea unui rival.

const Logic := preload("res://scripts/game_logic.gd")

const PANEL_BG := Color(0.065, 0.085, 0.115, 0.96)
const PANEL_LINE := Color(0.2, 0.26, 0.34)
const GOLD := Color(1.0, 0.81, 0.36)
const GOOD := Color(0.46, 0.9, 0.56)
const MUTED := Color(0.62, 0.68, 0.76)
const TEXT := Color(0.93, 0.95, 0.98)

var main: Node3D
var active := false
var root: Control
var panel: PanelContainer
var title: Label
var timer: Label
var cards_box: HBoxContainer
var reroll_btn: Button
var reroll_row: HBoxContainer   # T7: câte un reroll sub fiecare card (`rerollMode: "each"`)
var note: Label
var chosen_row: HBoxContainer
var _sig := ""
var _cards: Array = []


func build(game: Node3D) -> void:
	main = game
	root = Control.new()
	root.name = "PactScreen"
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_STOP
	root.visible = false
	root.gui_input.connect(_on_backdrop_input)
	var dim := ColorRect.new()
	dim.color = Color(0.02, 0.03, 0.05, 0.6)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(dim)
	panel = PanelContainer.new()
	panel.add_theme_stylebox_override("panel", _box(PANEL_BG, PANEL_LINE, 2, 10))
	panel.anchor_left = 0.5
	panel.anchor_right = 0.5
	panel.anchor_top = 0.5
	panel.anchor_bottom = 0.5
	panel.offset_left = -380   # L3: 760 × 400, ca bara de sus (A) și jucătorii (E) să rămână la vedere
	panel.offset_right = 380
	panel.offset_top = -200
	panel.offset_bottom = 200
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	root.add_child(panel)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 10)
	panel.add_child(col)
	var head := HBoxContainer.new()
	col.add_child(head)
	title = _label("", 22, GOLD)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	timer = _label("", 18, TEXT)
	head.add_child(timer)
	cards_box = HBoxContainer.new()
	cards_box.alignment = BoxContainer.ALIGNMENT_CENTER
	cards_box.add_theme_constant_override("separation", 14)
	col.add_child(cards_box)
	reroll_row = HBoxContainer.new()
	reroll_row.alignment = BoxContainer.ALIGNMENT_CENTER
	reroll_row.add_theme_constant_override("separation", 14)
	col.add_child(reroll_row)
	var foot := HBoxContainer.new()
	foot.add_theme_constant_override("separation", 12)
	col.add_child(foot)
	reroll_btn = main._button("", main.act_pact_reroll, 15)
	reroll_btn.name = "PactReroll"
	foot.add_child(reroll_btn)
	note = _label("", 15, MUTED)
	note.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	foot.add_child(note)
	foot.add_child(_label("Pactele tale", 14, MUTED))
	chosen_row = HBoxContainer.new()
	chosen_row.add_theme_constant_override("separation", 4)
	foot.add_child(chosen_row)
	main.ui.add_child(root)


func _box(bg: Color, border: Color, width := 1, radius := 6) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(width)
	s.set_corner_radius_all(radius)
	s.content_margin_left = 14
	s.content_margin_right = 14
	s.content_margin_top = 10
	s.content_margin_bottom = 10
	return s


func _label(text: String, size := 14, color := TEXT) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


# ───────────────────────── date și pictograme (folosite și în alte panouri) ─────────────────────────

static func type_color(type: String) -> Color:
	return Color.html(Logic.pact_cfg.get("types", {}).get(type, {}).get("color", "#9aa7b8"))


## Numele afișat al unui pact ales sau oferit; „Inimă de Element” primește elementul tras (ex. „Inimă de Val”).
static func pact_name(pact: Dictionary, tr_fn: Callable) -> String:
	var def: Dictionary = Logic.pact_cfg.list[pact.id]
	if pact.has("element"):
		return String(tr_fn.call("Inimă de %s")) % String(tr_fn.call(Logic.traits[pact.element].label))
	return String(tr_fn.call(def.label))


static func pact_text(pact: Dictionary, tr_fn: Callable) -> String:
	var def: Dictionary = Logic.pact_cfg.list[pact.id]
	if pact.has("element"):
		return String(tr_fn.call("+1 la numărarea elementului %s")) % String(tr_fn.call(Logic.traits[pact.element].label))
	return String(tr_fn.call(def.description))


## O pictogramă mică (glif pe fundal colorat după tip), cu numele și efectul în sfat.
func chip(pact: Dictionary, size := 22) -> Control:
	var def: Dictionary = Logic.pact_cfg.list[pact.id]
	var c := PanelContainer.new()
	var color := type_color(def.type)
	var sb := StyleBoxFlat.new()
	sb.bg_color = color.darkened(0.55)
	sb.border_color = color
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(4)
	sb.content_margin_left = 3
	sb.content_margin_right = 3
	sb.content_margin_top = 0
	sb.content_margin_bottom = 0
	c.add_theme_stylebox_override("panel", sb)
	c.custom_minimum_size = Vector2(size, size)
	c.mouse_filter = Control.MOUSE_FILTER_PASS   # sfatul se vede, iar clicul ajunge la butonul jucătorului
	c.add_child(_kind_icon(def, size - 6))
	c.tooltip_text = "%s · %s\n%s" % [pact_name(pact, main.tr), main.tr(def.type), pact_text(pact, main.tr)]
	c.set_meta("pact", pact.id)
	return c


## Rândul de pictograme ale unui deținător (jucător sau rival); gol dacă n-are pacte.
func chips_row(pacts: Array, size := 18) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 3)
	row.name = "PactChips"
	for pact in pacts:
		row.add_child(chip(pact, size))
	return row


# ───────────────────────── sincronizare ─────────────────────────

## Oferta locului tău: local `state.pact.offers[0]`, online vederea proprie (`state.pact` e chiar oferta).
func offer() -> Dictionary:
	var p = main.state.get("pact")
	if p == null:
		return {}
	if p.has("offers"):
		return p.offers.get(0, {})
	return p


## Potrivește interfața cu faza din stare. Întoarce "entered", "left" sau "".
func sync(_instant := false) -> String:
	var open: bool = main.state.phase == "pact" and not offer().is_empty()
	if open and not active:
		active = true
		_sig = ""
		root.visible = true
		refresh()
		return "entered"
	if not open and active:
		active = false
		root.visible = false
		return "left"
	if active:
		refresh()
	return ""


func reset() -> void:
	active = false
	root.visible = false
	_sig = ""


func refresh() -> void:
	var o := offer()
	if o.is_empty():
		return
	var mine: Array = main.state.get("pacts", [])
	var sig := JSON.stringify([o.options, o.picked, o.rerolled, o.get("rerolls"), mine, TranslationServer.get_locale(), main.state.round])
	if sig == _sig:
		return
	_sig = sig
	title.text = main.tr("Etapa %s · Alege un pact") % main._label()
	for c in cards_box.get_children():
		cards_box.remove_child(c)
		c.queue_free()
	_cards.clear()
	for i in o.options.size():
		var card := _card(i, {"id": o.options[i]}, int(o.picked))
		cards_box.add_child(card)
		_cards.append(card)
	for c in reroll_row.get_children():
		reroll_row.remove_child(c)
		c.queue_free()
	var each: bool = o.has("rerolls")
	reroll_btn.visible = not each
	reroll_row.visible = each
	if each:
		for i in o.options.size():
			var used: bool = o.rerolls[i]
			var at: int = i
			var b: Button = main._button(main.tr("Schimbat") if used else main.tr("Schimbă pactul"), func(): main.act_pact_reroll(at), 15)
			b.name = "PactReroll%d" % (i + 1)
			b.custom_minimum_size = Vector2(250, 0)
			b.disabled = used or int(o.picked) >= 0
			b.tooltip_text = main.tr("Schimbă doar acest pact, o singură dată.")
			reroll_row.add_child(b)
	reroll_btn.text = main.tr("Reroll pacte · D") if not o.rerolled else main.tr("Reroll folosit")
	reroll_btn.disabled = o.rerolled or int(o.picked) >= 0
	reroll_btn.tooltip_text = main.tr("Schimbă toate cele 3 pacte, o singură dată.")
	note.text = main.tr("Ai ales. Se așteaptă ceilalți jucători.") if int(o.picked) >= 0 else main.tr("Click sau 1–3 pentru a alege. La expirare se alege primul.")
	for c in chosen_row.get_children():
		chosen_row.remove_child(c)
		c.queue_free()
	for pact in mine:
		chosen_row.add_child(chip(pact, 24))


func _card(index: int, pact: Dictionary, picked: int) -> Button:
	var def: Dictionary = Logic.pact_cfg.list[pact.id]
	var color := type_color(def.type)
	var b := Button.new()
	b.name = "PactCard%d" % (index + 1)
	b.custom_minimum_size = Vector2(250, 300)
	b.focus_mode = Control.FOCUS_ALL
	b.disabled = picked >= 0
	var normal := _box(Color(0.1, 0.13, 0.18), color.darkened(0.3), 2, 8)
	var hover := _box(Color(0.15, 0.2, 0.28), color, 3, 8)
	if picked == index:
		normal = _box(Color(0.16, 0.22, 0.16), GOOD, 3, 8)
	b.add_theme_stylebox_override("normal", normal)
	b.add_theme_stylebox_override("hover", hover)
	b.add_theme_stylebox_override("pressed", hover)
	b.add_theme_stylebox_override("disabled", normal if picked == index else _box(Color(0.07, 0.09, 0.12), Color(0.13, 0.16, 0.2), 1, 8))
	b.pressed.connect(func(): main.act_pact_pick(index))
	var col := VBoxContainer.new()
	col.set_anchors_preset(Control.PRESET_FULL_RECT)
	col.offset_left = 14
	col.offset_right = -14
	col.offset_top = 12
	col.offset_bottom = -12
	col.add_theme_constant_override("separation", 8)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(col)
	var kind := _label(main.tr(def.type).to_upper(), 13, color)
	col.add_child(kind)
	col.add_child(_kind_icon(def, 64))
	var name_label := _label(pact_name(pact, main.tr), 21, TEXT)
	name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(name_label)
	var text := _label(pact_text(pact, main.tr), 16, MUTED)
	text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	text.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(text)
	var key := _label(("✓ " if picked == index else "") + "[%d]" % (index + 1), 14, GOOD if picked == index else GOLD)
	key.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(key)
	return b


## A3: ecranul Pactelor acoperă terenul, deci clicul dreapta din afara panoului trece de aici la plimbarea însoțitorului.
func _on_backdrop_input(e: InputEvent) -> void:
	if e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_RIGHT and e.pressed:
		main._move_avatar_to(e.global_position)
		root.accept_event()


## Cronometrul: secundele rămase din ceasul sesiunii (online, al serverului).
func process(now: float) -> void:
	if not active:
		return
	var left: int = main.session.seconds_left(now)
	timer.text = main.tr("%d s rămase") % left if left >= 0 else ""


## Tastele 1–3 aleg, D schimbă pactele. Întoarce true dacă tasta a fost folosită.
func key(code: int) -> bool:
	var o := offer()
	if not active or o.is_empty() or int(o.picked) >= 0:
		return false
	if code >= KEY_1 and code <= KEY_9 and code - KEY_1 < o.options.size():
		main.act_pact_pick(code - KEY_1)
		return true
	if code == KEY_D:
		if o.has("rerolls"):   # T7: D schimbă primul pact încă neschimbat
			var i: int = o.rerolls.find(false)
			if i >= 0:
				main.act_pact_reroll(i)
		else:
			main.act_pact_reroll()
		return true
	return false


## Iconul felului de pact (economie, luptă, sinergie), generat de tools/generate_ui_icons.py (G6).
func _kind_icon(def: Dictionary, size: int) -> TextureRect:
	var name := "pact_" + String(def.type).replace("ă", "a")
	var t := TextureRect.new()
	t.texture = main._icon(name)
	t.custom_minimum_size = Vector2(size, size)
	t.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	t.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	t.mouse_filter = Control.MOUSE_FILTER_IGNORE
	t.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	return t
