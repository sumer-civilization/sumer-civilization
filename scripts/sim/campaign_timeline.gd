extends RefCounted
## Four-act world events (drought, White Harvest, Great Deluge...). PLACEHOLDER: no events.

signal event_started(event: Dictionary)
signal event_ended(event: Dictionary)


func on_new_campaign(_sim) -> void:
	pass


func on_day(_sim) -> void:
	pass


## Events currently in effect: [{ "id": String, "name": String, "description": String }]
func active_events() -> Array:
	return []


func to_dict() -> Dictionary:
	return {}


func from_dict(_data: Dictionary) -> void:
	pass
