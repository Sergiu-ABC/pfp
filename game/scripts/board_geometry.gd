extends RefCounted
## Geometria tablei (hexagoane „odd-r”, rând pe rând), comună redării din main.gd și testelor de orientare online (pasul O3).

## Poziția în lume a centrului unui hexagon de rază `radius`, pe o tablă cu `cols` coloane și `rows` rânduri.
static func tile_pos(tile: int, cols: int, rows: int, radius: float) -> Vector3:
	var w := 1.7320508 * radius
	var row := tile / cols
	var col := tile % cols
	return Vector3(w * (col + 0.5 * (row & 1)) - w * (cols - 0.5) / 2.0, 0, 1.5 * radius * row - 1.5 * radius * (rows - 1) / 2.0)
