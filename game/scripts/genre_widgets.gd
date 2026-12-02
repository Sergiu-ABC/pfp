extends RefCounted
## L5: elementele de gen desenate direct (fără texturi noi): cronologia etapei și bara de timp (zona A), monedele de
## dobândă (F1) și bara de daune din rezumatul luptei. Datele vin din main.gd; aici e doar desenul.

const GOLD := Color(1.0, 0.81, 0.36)
const GOOD := Color(0.46, 0.9, 0.56)
const BAD := Color(1.0, 0.42, 0.36)
const MUTED := Color(0.62, 0.68, 0.76)
const TEXT := Color(0.93, 0.95, 0.98)
const TIME_GOOD := Color8(0x75, 0xE6, 0x8F)
const TIME_GOLD := Color8(0xFF, 0xCF, 0x5C)
const TIME_BAD := Color8(0xFF, 0x6B, 0x5C)


## Cronologia etapei (L5 §4.1): 6 casete de 22 la pasul 26. `rounds`: [{"kind": "fight"|"neutral"|"pve"|"market"|"pact",
## "outcome": "win"|"loss"|"draw"|"", "current": bool, "tip": String}]. Tooltipul casetei de sub cursor e al ei.
class Timeline extends Control:
	const BOX := 22.0
	const STEP := 26.0
	var rounds: Array = []:
		set(v):
			rounds = v
			custom_minimum_size = Vector2(maxf(0.0, rounds.size() * STEP - (STEP - BOX)), BOX)
			queue_redraw()

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP
		size_flags_vertical = Control.SIZE_SHRINK_CENTER

	func index_at(p: Vector2) -> int:
		var i := int(p.x / STEP)
		return i if i >= 0 and i < rounds.size() and p.x - i * STEP <= BOX else -1

	func _get_tooltip(at: Vector2) -> String:
		var i := index_at(at)
		return String(rounds[i].tip) if i >= 0 else ""

	func _draw() -> void:
		for i in rounds.size():
			var r: Dictionary = rounds[i]
			var o := Vector2(i * STEP, 0)
			var rect := Rect2(o, Vector2(BOX, BOX))
			var col: Color = {"win": GOOD, "loss": BAD, "draw": MUTED}.get(r.outcome, TEXT if r.current else MUTED)
			var bg := Color(0.09, 0.11, 0.15, 0.9)
			if r.outcome != "":
				bg = col.darkened(0.55)
			draw_rect(rect, bg)
			draw_rect(rect, GOLD if r.current else Color(0.2, 0.26, 0.34), false, 2.0 if r.current else 1.0)
			var ic := col if r.outcome != "" else (TEXT if r.current else MUTED)
			if r.kind == "market" or r.kind == "pact":
				ic = GOLD if r.outcome == "" and r.current else (ic if r.outcome != "" else GOLD.darkened(0.15))
			Glyphs.draw(self, r.kind, o + Vector2(BOX, BOX) * 0.5, 7.0, ic)


## Iconurile tipurilor de rundă: săbii (luptă), gheară (neutră), pălărie de ciupercă (monștri, A5), cerc (Târg), stea (Pact).
class Glyphs:
	static func draw(c: CanvasItem, kind: String, at: Vector2, r: float, col: Color) -> void:
		match kind:
			"neutral":
				for k in 3:
					var x := (k - 1) * r * 0.62
					c.draw_line(at + Vector2(x - r * 0.25, -r * 0.8), at + Vector2(x + r * 0.2, r * 0.8), col, 2.0, true)
			"pve":   # A5: pălăria de ciupercă a rundei cu monștri (v1)
				var cap := PackedVector2Array()
				for k in 9:
					var a := PI + PI * k / 8.0
					cap.append(at + Vector2(cos(a) * r * 0.95, sin(a) * r * 0.75 + r * 0.05))
				c.draw_colored_polygon(cap, col)
				c.draw_rect(Rect2(at + Vector2(-r * 0.28, r * 0.05), Vector2(r * 0.56, r * 0.75)), col)
			"market":
				c.draw_arc(at, r * 0.82, 0.0, TAU, 20, col, 2.0, true)
				c.draw_circle(at, r * 0.28, col)
			"pact":
				var pts := PackedVector2Array()
				for k in 10:
					var a := -PI / 2.0 + PI * k / 5.0
					pts.append(at + Vector2(cos(a), sin(a)) * (r if k % 2 == 0 else r * 0.45))
				c.draw_colored_polygon(pts, col)
			_:
				c.draw_line(at + Vector2(-r * 0.8, r * 0.8), at + Vector2(r * 0.8, -r * 0.8), col, 2.0, true)
				c.draw_line(at + Vector2(r * 0.8, r * 0.8), at + Vector2(-r * 0.8, -r * 0.8), col, 2.0, true)
				c.draw_line(at + Vector2(-r * 0.75, r * 0.2), at + Vector2(-r * 0.2, r * 0.75), col, 2.0, true)
				c.draw_line(at + Vector2(r * 0.75, r * 0.2), at + Vector2(r * 0.2, r * 0.75), col, 2.0, true)


## Un singur icon de rundă (A5: pălăria monștrilor pe discurile din lista de jucători).
class GlyphIcon extends Control:
	var kind := "pve"
	var color := GOLD

	func _init(k := "pve", c := GOLD, side := 12.0) -> void:
		kind = k
		color = c
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		custom_minimum_size = Vector2(side, side)
		size = custom_minimum_size

	func _draw() -> void:
		Glyphs.draw(self, kind, size * 0.5, size.x * 0.42, color)


## Bara de timp a fazei (L5 §4.2): 4 logic, verde peste 10 s, galben la 10–5 s, roșu sub 5 s.
class PhaseBar extends Control:
	var fraction := 0.0
	var seconds := -1

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		custom_minimum_size = Vector2(0, 4)

	static func color_for(sec: int) -> Color:
		return TIME_GOOD if sec > 10 else (TIME_GOLD if sec >= 5 else TIME_BAD)

	func set_time(f: float, sec: int) -> void:
		f = clampf(f, 0.0, 1.0)
		if is_equal_approx(f, fraction) and sec == seconds:
			return
		fraction = f
		seconds = sec
		queue_redraw()

	func _draw() -> void:
		draw_rect(Rect2(Vector2.ZERO, size), Color(0.02, 0.03, 0.05, 0.6))
		if seconds >= 0:
			draw_rect(Rect2(Vector2.ZERO, Vector2(size.x * fraction, size.y)), color_for(seconds))


## Monedele de dobândă (L5 §4.3): 5 de 10 lângă aur; `lit` aprinse din `cap`. La maxim, pline GOLD.
class InterestCoins extends Control:
	const D := 10.0
	const STEP := 12.0
	var lit := 0
	var cap := 5

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP
		size_flags_vertical = Control.SIZE_SHRINK_CENTER
		custom_minimum_size = Vector2(5 * STEP - (STEP - D), D)

	func set_coins(n: int, maximum: int) -> void:
		if n == lit and maximum == cap:
			return
		lit = n
		cap = maximum
		custom_minimum_size = Vector2(maxi(cap, 1) * STEP - (STEP - D), D)
		queue_redraw()

	func _draw() -> void:
		var full := lit >= cap and cap > 0
		for i in cap:
			var c := Vector2(i * STEP + D * 0.5, D * 0.5)
			if i < lit:
				c.y += 0.0
				draw_circle(c, D * 0.5, GOLD if full else GOLD.darkened(0.25))
				draw_arc(c, D * 0.5 - 0.5, 0.0, TAU, 16, GOLD.lightened(0.3), 1.0, true)
			else:
				draw_arc(c, D * 0.5 - 1.0, 0.0, TAU, 16, MUTED.darkened(0.3), 1.5, true)


## Bara de daune din rezumat (L5 §4.7): proporțională cu dauna celei mai mari din luptă, în culoarea echipei.
class DamageBar extends Control:
	var fraction := 0.0
	var color := TEXT

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		custom_minimum_size = Vector2(60, 10)
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		size_flags_vertical = Control.SIZE_SHRINK_CENTER

	func _draw() -> void:
		draw_rect(Rect2(Vector2.ZERO, size), Color(0.02, 0.03, 0.05, 0.55))
		draw_rect(Rect2(Vector2.ZERO, Vector2(maxf(2.0, size.x * fraction), size.y)), color)


## Portretul de 24 cu rama costului (rezumatul luptei).
class Portrait extends Control:
	var tex: Texture2D
	var ring := TEXT

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		custom_minimum_size = Vector2(24, 24)
		size_flags_vertical = Control.SIZE_SHRINK_CENTER

	func _draw() -> void:
		draw_rect(Rect2(Vector2.ZERO, size), Color(0.05, 0.07, 0.1))
		if tex != null:
			draw_texture_rect(tex, Rect2(Vector2(2, 2), size - Vector2(4, 4)), false)
		draw_rect(Rect2(Vector2(1, 1), size - Vector2(2, 2)), ring, false, 2.0)
