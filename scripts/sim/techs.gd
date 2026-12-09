extends RefCounted
## Edubba tech tree. PLACEHOLDER: nothing to research.

signal tech_researched(tech_id: StringName)

## tech id -> true
var researched: Dictionary = {}
## Tech currently being studied, &"" when idle.
var current: StringName = &""


func on_new_campaign(_sim) -> void:
	pass


func on_day(_sim) -> void:
	pass


func all_techs() -> Array:
	return []


func is_researched(tech_id: StringName) -> bool:
	return researched.has(String(tech_id))


func can_research(_sim, _tech_id: StringName) -> bool:
	return false


func start_research(_sim, _tech_id: StringName) -> bool:
	return false


func to_dict() -> Dictionary:
	return {"researched": researched, "current": String(current)}


func from_dict(data: Dictionary) -> void:
	researched = data.get("researched", {})
	current = StringName(data.get("current", ""))
