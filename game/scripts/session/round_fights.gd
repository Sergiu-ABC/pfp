extends RefCounted
## A4: luptele rundei curente, pentru vizita în luptă (scouting). Doar citește starea: aceleași perechi, aceleași echipe
## și aceeași funcție `combat` ca decontarea (`Logic.resolve_fights`), deci rezultatul e cel care se va deconta. Se apelează
## între `begin_battle` (boții și-au făcut pregătirea) și decontare; regulile nu se schimbă.

const Logic := preload("res://scripts/game_logic.gd")


## Luptele rundei: loc → {side, foe, battle}, ca `state.fightLogs`. `known` (loc → intrare) dă luptele deja jucate, care se
## copiază; o pereche în care `skip(id)` e adevărat pentru gazdă sau oaspete (online: un om, a cărui luptă e deja în
## `state.fightLogs`) se sare, ca în `resolve_fights`.
static func compute(state: Dictionary, skip = null, known := {}) -> Dictionary:
	var out := {}
	if Logic.is_neutral(state.round):
		var foe := Logic.neutral_team(state.round)
		for player in Logic.alive(state):
			var id := int(player.id)
			if known.has(id):
				out[id] = known[id]
			elif skip == null or not skip.call(id):
				out[id] = {"side": "home", "foe": -1, "battle": Logic.combat(Logic.team_of(state, player), foe)}
		return out
	for pair in Logic.matchups(state):
		var home := int(pair.home.id)
		var away := int(pair.away.id)
		var ghost: bool = pair.ghost
		if known.has(home):
			out[home] = known[home]
			if not ghost and known.has(away):
				out[away] = known[away]
			continue
		if skip != null and (skip.call(home) or (not ghost and skip.call(away))):
			continue
		var battle := Logic.combat(Logic.team_of(state, pair.home), Logic.team_of(state, pair.away))
		out[home] = {"side": "home", "foe": away, "battle": battle}
		if not ghost:
			out[away] = {"side": "away", "foe": home, "battle": battle}
	return out


## Jurnalul orientat cu locul vizitat pe partea „away” (sus, ca la vizita din pregătire). Pentru adversarul tău e chiar lupta ta.
static func as_visited(entry: Dictionary) -> Dictionary:
	return entry.battle.duplicate(true) if entry.side == "away" else flip(entry.battle)


## Lupta văzută de pe partea cealaltă: hexagoanele oglindite, părțile și învingătorul schimbate.
static func flip(b: Dictionary) -> Dictionary:
	var top: int = Logic.field_size - 1
	var flipped: Dictionary = b.duplicate(true)
	for list_name in ["actors", "final"]:
		for a in flipped.get(list_name, []):
			a.side = "away" if a.side == "home" else "home"
			a.tile = top - int(a.tile)
	for e in flipped.events:
		match e.type:
			"move":
				e["from"] = top - int(e["from"])
				e["to"] = top - int(e["to"])
			"wait":
				e["tile"] = top - int(e["tile"])
			"end":
				e["winner"] = other_side(e.winner)
	flipped.winner = other_side(b.winner)
	if b.has("homeAlive"):
		flipped.homeAlive = b.get("awayAlive", 0)
		flipped.awayAlive = b.get("homeAlive", 0)
	return flipped


static func other_side(side):
	if side == null:
		return null
	return "away" if side == "home" else "home"
