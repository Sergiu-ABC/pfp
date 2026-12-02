extends Control
## Simbolul seriei (pasul T5), desenat din poligoane ca să nu depindă de fontul sistemului:
## flacără pentru victorii la rând, fulg pentru înfrângeri la rând.

const WIN_COLOR := Color(1.0, 0.62, 0.2)
const LOSS_COLOR := Color(0.55, 0.82, 1.0)

var streak := 0:
	set(value):
		streak = value
		queue_redraw()


## Seria arătată: 2 sau mai multe victorii sau înfrângeri la rând.
static func shown(value: int) -> bool:
	return absi(value) >= 2


func _init(icon_size := 22.0) -> void:
	custom_minimum_size = Vector2(icon_size, icon_size)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _draw() -> void:
	var s := minf(size.x, size.y)
	var c := size * 0.5
	if streak >= 2:
		var outer := PackedVector2Array([c + Vector2(0, -0.5) * s, c + Vector2(0.2, -0.22) * s, c + Vector2(0.38, 0.05) * s,
			c + Vector2(0.3, 0.34) * s, c + Vector2(0, 0.5) * s, c + Vector2(-0.3, 0.34) * s, c + Vector2(-0.38, 0.0) * s,
			c + Vector2(-0.2, -0.12) * s])
		draw_colored_polygon(outer, WIN_COLOR)
		var inner := PackedVector2Array([c + Vector2(0, -0.08) * s, c + Vector2(0.17, 0.2) * s, c + Vector2(0, 0.42) * s,
			c + Vector2(-0.17, 0.2) * s])
		draw_colored_polygon(inner, Color(1.0, 0.9, 0.5))
	elif streak <= -2:
		for k in 3:
			var a := PI / 3.0 * k
			var d := Vector2(cos(a), sin(a)) * 0.46 * s
			draw_line(c - d, c + d, LOSS_COLOR, maxf(1.5, s * 0.09), true)
			var tip := Vector2(cos(a), sin(a)) * 0.46 * s
			for sign in [-1.0, 1.0]:
				var base: Vector2 = c + tip * 0.62 * sign
				for off in [-1.0, 1.0]:
					draw_line(base, base + (tip * 0.34 * sign).rotated(off * 0.9), LOSS_COLOR, maxf(1.0, s * 0.06), true)
