extends Control
## Bijuteria costului pe cardurile din magazin (hexagon + cifră); desenul e în cost_colors.gd.

const CostColors := preload("res://scripts/cost_colors.gd")

var cost := 1:
	set(v):
		cost = v
		queue_redraw()


func _init() -> void:
	custom_minimum_size = Vector2(18, 18)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _draw() -> void:
	CostColors.draw_gem(self, size / 2.0, 8.0, cost, get_theme_default_font())
