extends RefCounted
## Sursa unică a culorii costului (pasul L1, docs/UI-LIZIBILITATE.md §2.1): 1 gri, 2 verde, 3 albastru, 4 mov, 5 galben.
## O folosesc main.gd (carduri, fișă, tooltip, bare), market_view.gd (Târg) și tools/build_theme.gd (CardButton1–5,
## PanelRarity1–5). Valorile hex sunt cele din fișă; contrastul ≥ 3:1 pe panou, card, card la hover și fundalul barei.

const COLORS := {
	1: Color("A3ADBD"),   # comun, gri
	2: Color("4FD27A"),   # neobișnuit, verde
	3: Color("4A7DFF"),   # rar, albastru (indigo, departe de HOME)
	4: Color("B57BFF"),   # epic, mov
	5: Color("FFC83D"),   # legendar, galben
}
const NAMES := {1: "Comună", 2: "Neobișnuită", 3: "Rară", 4: "Epică", 5: "Legendară"}   # chei de traducere
const CARD_FILL := Color("1F2633")
const CARD_FILL_HOVER := Color("2E3B4C")
const GEM_INK := Color("0D121A")
const OUTLINE := Color(0.02, 0.03, 0.05, 0.9)


static func color(cost: int) -> Color:
	return COLORS[clampi(cost, 1, 5)]


## Fundalul cardului: baza amestecată 14 % cu culoarea costului.
static func card_fill(cost: int) -> Color:
	return CARD_FILL.lerp(color(cost), 0.14)


static func card_fill_hover(cost: int) -> Color:
	return CARD_FILL_HOVER.lerp(color(cost), 0.14)


## Interiorul cardului de necumpărat; rama rămâne în culoarea plină.
static func card_fill_disabled(cost: int) -> Color:
	return card_fill(cost).darkened(0.4)


static func hover_border(cost: int) -> Color:
	return color(cost).lightened(0.35)


## Bijuteria costului: hexagon în culoarea costului, cu cifra în mijloc. `c` = centrul, `r` = raza.
static func draw_gem(ci: CanvasItem, c: Vector2, r: float, cost: int, font: Font) -> void:
	var pts := PackedVector2Array()
	var big := PackedVector2Array()
	for i in 6:
		var a := PI / 6.0 + TAU * i / 6.0
		pts.append(c + Vector2(cos(a), sin(a)) * r)
		big.append(c + Vector2(cos(a), sin(a)) * (r + 1.2))
	ci.draw_colored_polygon(big, OUTLINE)
	ci.draw_colored_polygon(pts, color(cost))
	var size := maxi(int(round(r * 1.5)), 8)
	var s := str(cost)
	var w := font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	ci.draw_string(font, c + Vector2(-w / 2.0, size * 0.36), s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, GEM_INK)
