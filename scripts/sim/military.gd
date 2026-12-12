extends RefCounted
## Army roster, recruitment and battles (GDD 3.5). PLACEHOLDER: no units, raids always lost.
## Soldiers are citizens (they stay in sim.population and eat rations) but do not work.

signal roster_changed
## Emitted after every resolved battle with its full report (see defend_raid).
signal battle_fought(report: Dictionary)

## unit id -> soldiers fit for duty
var roster: Dictionary = {}
## unit id -> soldiers recovering in the Temple Infirmary
var wounded: Dictionary = {}


func on_new_campaign(_sim) -> void:
	pass


func on_day(_sim) -> void:
	pass


## Unit definitions (data/units.json).
func all_units() -> Array:
	return []


## Citizens under arms (fit + wounded). The workforce excludes them.
func soldiers_total() -> int:
	var total := 0
	for id in roster:
		total += int(roster[id])
	for id in wounded:
		total += int(wounded[id])
	return total


## { "ok": bool, "reason": String }
func can_recruit(_sim, _unit_id: StringName, _count: int = 1) -> Dictionary:
	return {"ok": false, "reason": "No barracks yet."}


func recruit(_sim, _unit_id: StringName, _count: int = 1) -> bool:
	return false


func disband(_sim, _unit_id: StringName, _count: int = 1) -> bool:
	return false


## Overall strength of the city's defence right now (garrison, ramparts, modifiers).
func defense_strength(_sim) -> float:
	return 0.0


## Resolves an attack on the city and applies its consequences to the sim.
## spec: { "id": String, "name": String, "strength": float, "units": { unit id: count } (optional),
##         "terrain": "plain" | "marsh" | "river" (optional) }
## Returns the battle report; at minimum { "won": bool, "text": String }.
func defend_raid(_sim, _spec: Dictionary) -> Dictionary:
	return {"won": false, "text": ""}


## Fighting power of a detachment sent away on an expedition: { unit id: count } -> strength.
func expedition_power(_sim, _units: Dictionary) -> float:
	return 0.0


func to_dict() -> Dictionary:
	return {"roster": roster, "wounded": wounded}


func from_dict(data: Dictionary) -> void:
	roster = data.get("roster", {})
	wounded = data.get("wounded", {})
