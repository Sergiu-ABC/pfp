extends RefCounted
## Zona de mers a însoțitorului (C3, A3): toată platforma A1, cu tabla cu tot. În afara ei rămân golul și decorul înalt de pe
## margini; înăuntru se ocolesc doar cele 4 pietre de colț ale podiumului. Prin unități se trece. Pur geometrie (2D, x și z),
## ca să se poată testa fără scenă. Drumul ocolește pietrele prin colțurile lor, ca într-un graf de vizibilitate.

## Platforma (`arena.gd`): superelipsă de ordin 3. Marginea `EDGE` ține însoțitorul de-a întregul pe piatră.
const PLATFORM_CENTER := Vector2(0.0, 1.0)
const PLATFORM_HALF := Vector2(11.4, 10.6)
const EDGE := 0.3
## Dreptunghiul fără decor înalt: stâlpii și balustrada din spate, felinarele din față, vegetația de pe laturi.
const FREE := Rect2(-9.5, -7.7, 19.0, 17.5)
## Pietrele de colț ale podiumului (`arena.build_dais`): centrul (±x, ±z) și jumătatea laturii ocolite.
const STONE := Vector2(7.74, 6.8)
const STONE_HALF := 0.55
const GAP := 0.01            # cât în afara unei pietre trece drumul

## Înălțimile podiumului (`arena.build_dais`, `arena._build_bridge`) pe care calcă însoțitorul.
const GROUND := -0.32        # pavajul inelului (`Arena.GROUND_Y`)
const TILES := Vector2(7.15, 6.1)       # semiaxele dalelor (fața de sus la 0)
const FRAME := Vector2(8.02, 7.08)      # rama sculptată
const FRAME_Y := -0.06
const STEP := Vector2(8.47, 7.53)       # treapta
const STEP_Y := -0.22
const BENCH_Z := 7.975                  # mijlocul pervazului băncii
const LEDGE := Vector2(7.89, 1.1)       # piatra pervazului (semiaxe)
const LEDGE_Y := -0.12
const WOOD := Vector2(7.59, 0.8)        # fâșia de lemn
const WOOD_Y := -0.07

## Zona standard, aceeași pe client și pe server: serverul validează `companion_move` cu ea, iar `main.gd` o folosește la plimbare.
static var _standard = null


static func standard():
	if _standard != null:
		return _standard
	var stones: Array = []
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			stones.append(Rect2(Vector2(sx, sz) * STONE - Vector2.ONE * STONE_HALF, Vector2.ONE * STONE_HALF * 2.0))
	_standard = load("res://scripts/walk_area.gd").new(FREE, stones, PLATFORM_CENTER, PLATFORM_HALF - Vector2.ONE * EDGE)
	return _standard


## Înălțimea suprafeței de sub `p`: cea mai de sus dintre pavaj, treaptă, ramă, dale și pervazul băncii.
static func height(p: Vector2) -> float:
	var a := p.abs()
	var y := GROUND
	if a.x <= TILES.x and a.y <= TILES.y:
		y = 0.0
	elif a.x <= FRAME.x and a.y <= FRAME.y:
		y = FRAME_Y
	elif a.x <= STEP.x and a.y <= STEP.y:
		y = STEP_Y
	var b := Vector2(a.x, absf(p.y - BENCH_Z))
	if b.x <= WOOD.x and b.y <= WOOD.y:
		y = maxf(y, WOOD_Y)
	elif b.x <= LEDGE.x and b.y <= LEDGE.y:
		y = maxf(y, LEDGE_Y)
	return y


# ───────────────────────── inelul Târgului ─────────────────────────

## La Târg se merge pe un inel în jurul unităților (centrul tablei): raza dintre `r_in` și `r_out`.
static func ring_clamp(p: Vector2, r_in: float, r_out: float) -> Vector2:
	if p.length() < 0.001:
		return Vector2(-r_in, 0.0)
	return p.normalized() * clampf(p.length(), r_in, r_out)


## Drumul pe inel de la `from` la `to`: drept dacă nu taie cercul din mijloc, altfel pe arcul mai scurt, la raza `r_via`.
static func ring_path(from: Vector2, to: Vector2, r_in: float, r_via: float) -> Array:
	var near := Geometry2D.get_closest_point_to_segment(Vector2.ZERO, from, to)
	if near.length() >= r_in - 0.05:
		return [to]
	var turn := wrapf(to.angle() - from.angle(), -PI, PI)
	var steps := maxi(1, int(ceil(absf(turn) / (PI / 8.0))))
	var out: Array = []
	for i in steps + 1:
		out.append(Vector2.from_angle(from.angle() + turn * i / steps) * r_via)
	out.append(to)
	return out


# ───────────────────────── zona ─────────────────────────

var outer: Rect2                 # dreptunghiul zonei (x, z)
var blocks: Array                # Rect2: obstacolele din ea
var center := Vector2.ZERO       # platforma: superelipsa cu semiaxele `semi` (zero = fără limită)
var semi := Vector2.ZERO


func _init(outer_rect: Rect2, block_rects: Array = [], ellipse_center := Vector2.ZERO, ellipse_semi := Vector2.ZERO) -> void:
	outer = outer_rect
	blocks = block_rects
	center = ellipse_center
	semi = ellipse_semi


## 1 pe marginea platformei, sub 1 înăuntru.
func _rim(p: Vector2) -> float:
	if semi == Vector2.ZERO:
		return 0.0
	var d := ((p - center) / semi).abs()
	return pow(d.x, 3.0) + pow(d.y, 3.0)


func contains(p: Vector2) -> bool:
	if not outer.grow(0.0001).has_point(p) or _rim(p) > 1.0001:
		return false
	for b in blocks:
		if b.has_point(p):
			return false
	return true


## Cel mai apropiat punct de mers: în zonă rămâne, în afara ei se taie, dintr-o piatră iese pe latura cea mai apropiată.
func nearest(p: Vector2) -> Vector2:
	var q := Vector2(clampf(p.x, outer.position.x, outer.end.x - 0.001), clampf(p.y, outer.position.y, outer.end.y - 0.001))
	var rim := _rim(q)
	if rim > 1.0:
		q = center + (q - center) * pow(rim, -1.0 / 3.0) * 0.9999
	for b in blocks:
		if not b.has_point(q):
			continue
		var r: Rect2 = b.grow(GAP)
		var sides: Array = [Vector2(r.position.x, q.y), Vector2(r.end.x, q.y), Vector2(q.x, r.position.y), Vector2(q.x, r.end.y)]
		var from := q
		sides.sort_custom(func(x: Vector2, y: Vector2): return from.distance_squared_to(x) < from.distance_squared_to(y))
		for s in sides:
			if contains(s):
				q = s
				break
	return q


## Segmentul a→b taie o piatră?
func blocked(a: Vector2, b: Vector2) -> bool:
	for block in blocks:
		if _cuts(block.grow(GAP * 0.2), a, b):
			return true
	return false


static func _cuts(inner: Rect2, a: Vector2, b: Vector2) -> bool:
	if inner.has_point(a) or inner.has_point(b):
		return true
	var t0 := 0.0
	var t1 := 1.0
	var d := b - a
	for axis in 2:
		var lo: float = inner.position[axis]
		var hi: float = inner.end[axis]
		if absf(d[axis]) < 1e-9:
			if a[axis] < lo or a[axis] > hi:
				return false
		else:
			var u := (lo - a[axis]) / d[axis]
			var v := (hi - a[axis]) / d[axis]
			t0 = maxf(t0, minf(u, v))
			t1 = minf(t1, maxf(u, v))
			if t0 > t1:
				return false
	return t0 < t1


## Drumul de la `from` la `to` (ambele în zonă): lista punctelor de trecut, fără `from`, cu `to` la sfârșit.
func path(from: Vector2, to: Vector2) -> Array:
	if not blocked(from, to):
		return [to]
	var nodes: Array = [from, to]
	for block in blocks:
		var r: Rect2 = block.grow(GAP)
		for corner in [r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)]:
			if contains(corner):
				nodes.append(corner)
	var n := nodes.size()
	var dist := []
	var prev := []
	var done := []
	for i in n:
		dist.append(INF)
		prev.append(-1)
		done.append(false)
	dist[0] = 0.0
	for _step in n:
		var u := -1
		for i in n:
			if not done[i] and (u < 0 or dist[i] < dist[u]):
				u = i
		if u < 0 or dist[u] == INF:
			break
		done[u] = true
		for v in n:
			if v != u and not done[v] and not blocked(nodes[u], nodes[v]):
				var nd: float = dist[u] + nodes[u].distance_to(nodes[v])
				if nd < dist[v]:
					dist[v] = nd
					prev[v] = u
	if dist[1] == INF:
		return [to]
	var out: Array = []
	var k := 1
	while k != 0 and k >= 0:
		out.push_front(nodes[k])
		k = prev[k]
	return out


static func length(from: Vector2, pts: Array) -> float:
	var total := 0.0
	var cur := from
	for p in pts:
		total += cur.distance_to(p)
		cur = p
	return total
