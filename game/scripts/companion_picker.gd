extends VBoxContainer
## Ecranul de alegere a însoțitorului (C2): șase cartonașe, fiecare cu o previzualizare 3D animată într-un SubViewport propriu
## (se desenează doar cât e vizibil), numele, felul și butonul „Alege”. Doar cosmetic.

signal chosen(index: int)
signal closed

const AvatarView := preload("res://scripts/avatar_view.gd")
const GOLD := Color(1.0, 0.81, 0.36)
const MUTED := Color(0.62, 0.68, 0.76)
const PREVIEW := Vector2i(250, 168)

var selected := 0
var cards: Array = []      # {panel, view, button, viewport}
var _title: Label
var _close: Button


func build() -> void:
	add_theme_constant_override("separation", 8)
	_title = Label.new()
	_title.text = "Alege-ți însoțitorul"
	_title.add_theme_font_size_override("font_size", 22)
	_title.add_theme_color_override("font_color", GOLD)
	add_child(_title)
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 10)
	add_child(grid)
	for i in AvatarView.KINDS.size():
		grid.add_child(_card(i))
	_close = Button.new()
	_close.text = "Închide · Esc"
	_close.add_theme_font_size_override("font_size", 14)
	_close.pressed.connect(func(): closed.emit())
	add_child(_close)


func _card(i: int) -> Control:
	var panel := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.1, 0.13, 0.18, 0.95)
	sb.border_color = Color(0.35, 0.42, 0.52)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(8)
	sb.set_content_margin_all(6)
	panel.add_theme_stylebox_override("panel", sb)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 3)
	panel.add_child(col)
	var vpc := SubViewportContainer.new()
	vpc.stretch = true
	vpc.custom_minimum_size = Vector2(PREVIEW)
	vpc.mouse_filter = Control.MOUSE_FILTER_PASS
	col.add_child(vpc)
	var vp := SubViewport.new()
	vp.size = PREVIEW
	vp.own_world_3d = true
	vp.transparent_bg = true
	vp.msaa_3d = Viewport.MSAA_4X
	vp.render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE
	vpc.add_child(vp)
	var view: Node3D = AvatarView.new()
	view.preview = true
	vp.add_child(view)
	view.setup(i)
	_stage(vp, float(AvatarView.catalog().companions[AvatarView.KINDS[i].id].height))
	var name_label := Label.new()
	name_label.text = tr(AvatarView.kind_name(i))
	name_label.add_theme_font_size_override("font_size", 16)
	name_label.add_theme_color_override("font_color", GOLD)
	name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(name_label)
	var type_label := Label.new()
	type_label.text = tr(AvatarView.kind_type(i))
	type_label.add_theme_font_size_override("font_size", 13)
	type_label.add_theme_color_override("font_color", MUTED)
	type_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(type_label)
	var button := Button.new()
	button.add_theme_font_size_override("font_size", 14)
	button.pressed.connect(func(): chosen.emit(i))
	col.add_child(button)
	vpc.mouse_entered.connect(func(): view.play("greet"))
	vpc.mouse_exited.connect(func(): view.play("idle"))
	cards.append({"panel": panel, "view": view, "button": button, "viewport": vp, "name": name_label, "type": type_label, "style": sb})
	return panel


func _stage(vp: SubViewport, height: float) -> void:
	var cam := Camera3D.new()
	cam.fov = 30.0
	var dist := (height + 0.7) * 1.9
	cam.position = Vector3(0, height * 0.5 + dist * 0.12, dist)
	vp.add_child(cam)
	cam.look_at(Vector3(0, height * 0.46, 0))
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-40, 25, 0)
	sun.light_energy = 1.3
	vp.add_child(sun)
	var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.7, 0.75, 0.85)
	env.ambient_light_energy = 0.8
	var we := WorldEnvironment.new()
	we.environment = env
	vp.add_child(we)


## Marchează însoțitorul ales și retraduce textele (apelat la deschidere și la schimbarea limbii).
func refresh(index: int) -> void:
	selected = AvatarView.kind_index(index)
	_title.text = tr("Alege-ți însoțitorul")
	_close.text = tr("Închide · Esc")
	for i in cards.size():
		var c: Dictionary = cards[i]
		var on: bool = i == selected
		c.name.text = tr(AvatarView.kind_name(i))
		c.type.text = tr(AvatarView.kind_type(i))
		c.button.text = tr("Ales") if on else tr("Alege")
		c.button.disabled = on
		c.style.border_color = GOLD if on else Color(0.35, 0.42, 0.52)
