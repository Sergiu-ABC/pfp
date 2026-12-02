extends RefCounted
## Calculează rezumatul din instantaneul participanților și jurnalul luptei.


static func build(battle: Dictionary) -> Dictionary:
	var units := {"home": [], "away": []}
	var by_id := {}
	for actor in battle.actors:
		var row := {"id": actor.id, "name": actor.name, "side": actor.side, "tile": actor.tile, "damage": 0}
		units[actor.side].append(row)
		by_id[actor.id] = row

	var first_death := {}
	for event in battle.events:
		var source: Dictionary = by_id.get(event.get("source"), {})
		match event.type:
			"damage":
				# amount este pierderea de PV după scut și limitarea la PV rămase.
				if not source.is_empty():
					source.damage += int(event.amount)
			"death":
				if first_death.is_empty():
					first_death = {"victim": by_id[event.id], "source": source, "tick": event.t}
	for side in units:
		units[side].sort_custom(func(a, b): return a.damage > b.damage if a.damage != b.damage else a.tile < b.tile)
	return {"units": units, "first_death": first_death}
