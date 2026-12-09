extends RefCounted
## Book of Royal Decrees. PLACEHOLDER: no dilemmas.

signal decree_enacted(dilemma_id: StringName, option_id: StringName)

## dilemma id -> chosen option id
var enacted: Dictionary = {}


func on_new_campaign(_sim) -> void:
	pass


func on_day(_sim) -> void:
	pass


## Every dilemma definition (data/decrees.json).
func all_dilemmas() -> Array:
	return []


## True when the player may carve a new decree now.
func can_enact(_sim) -> bool:
	return false


func enact(_sim, _dilemma_id: StringName, _option_id: StringName) -> bool:
	return false


func to_dict() -> Dictionary:
	return {"enacted": enacted}


func from_dict(data: Dictionary) -> void:
	enacted = data.get("enacted", {})
