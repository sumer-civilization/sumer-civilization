extends RefCounted
## Regional layer (GDD 3.6, 4.3): rival city-states, Clay Contracts, trade voyages and
## expeditions on the Mesopotamia map. PLACEHOLDER: no cities, nothing can be sent.

signal relation_changed(city_id: StringName)
signal contract_changed(city_id: StringName, kind: StringName)
signal expedition_departed(expedition: Dictionary)
## Emitted when a voyage / expedition comes home, with what it brought and what happened.
signal expedition_returned(report: Dictionary)


func on_new_campaign(_sim) -> void:
	pass


func on_day(_sim) -> void:
	pass


## Rival city-state definitions merged with live state:
## [{ id, name, ensi, map_pos: [x, y] (0..1), river_side: "upstream" | "downstream" | "",
##    relation: float -100..100, stance: String, contracts: [kind, ...] }]
func all_cities() -> Array:
	return []


## Places expeditions can go: [{ id, name, kind, map_pos: [x, y], description, available: bool,
##   unavailable_reason: String }]
func all_destinations(_sim) -> Array:
	return []


## -100 (blood feud) .. 100 (sworn ally)
func relation(_city_id: StringName) -> float:
	return 0.0


## Contract kinds on offer: &"water_sharing", &"non_aggression", &"trade_charter", &"tribute".
func can_propose(_sim, _city_id: StringName, _kind: StringName) -> Dictionary:
	return {"ok": false, "reason": "No envoys yet."}


func propose_contract(_sim, _city_id: StringName, _kind: StringName) -> bool:
	return false


func break_contract(_sim, _city_id: StringName, _kind: StringName) -> bool:
	return false


## { "ok": bool, "reason": String }. options: { "cargo": { resource: amount }, "escort": { unit id: count } }
func can_send_expedition(_sim, _destination_id: StringName, _options: Dictionary = {}) -> Dictionary:
	return {"ok": false, "reason": "No routes are open."}


## Dispatches a voyage or expedition. Returns its id, or 0 on failure.
func send_expedition(_sim, _destination_id: StringName, _options: Dictionary = {}) -> int:
	return 0


## [{ id, destination, name, day_departed, day_due, progress: 0..1, returning: bool }]
func active_expeditions(_sim) -> Array:
	return []


func to_dict() -> Dictionary:
	return {}


func from_dict(_data: Dictionary) -> void:
	pass
