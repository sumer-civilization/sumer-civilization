extends RefCounted
## Court Petitions and story flags. PLACEHOLDER: raises nothing.

signal petition_raised(petition: Dictionary)
signal petition_resolved(petition: Dictionary, option_index: int)

## The petition awaiting the player's judgement, or {} when none.
var active_petition: Dictionary = {}


func on_new_campaign(_sim) -> void:
	pass


func on_day(_sim) -> void:
	pass


## Resolves the active petition with the chosen option index.
func resolve(_sim, _option_index: int) -> void:
	active_petition = {}


func to_dict() -> Dictionary:
	return {}


func from_dict(_data: Dictionary) -> void:
	pass
