class_name Label3DFont
## Fontul comun al textelor 3D (Label3D): Nunito, cel din tema G6 (game/ui/theme.tres). Un singur punct de aplicare.

static var _font: Font


static func get_font() -> Font:
	if _font == null:
		var th = ThemeDB.get_project_theme()
		if th != null and th.has_default_font():
			_font = th.default_font
		else:
			_font = load("res://fonts/Nunito-Variable.ttf")
	return _font
