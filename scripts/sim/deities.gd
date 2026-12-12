extends RefCounted
## Patron deities (data/deities.json). Static accessors for the UI's deity picker and the
## campaign start: the chosen deity's `modifiers` become the modifier source `deity`.
##
## Definition: { id, name, title, city, description, bonuses: [player-facing lines],
##               modifiers: { key: value }, start_techs: [tech ids], start_effects: { effects } }

const ContentDB := preload("res://scripts/sim/content_db.gd")
const Conditions := preload("res://scripts/sim/conditions.gd")

const MODIFIER_SOURCE := &"deity"


## Every deity definition, in display order.
static func all() -> Array:
	var table: Variant = ContentDB.table("deities")
	return table if table is Array else []


static func ids() -> Array[StringName]:
	var out: Array[StringName] = []
	for def: Dictionary in all():
		out.append(StringName(def["id"]))
	return out


## Definition of one deity, {} when unknown.
static func definition(deity_id: StringName) -> Dictionary:
	for def: Dictionary in all():
		if String(def.get("id", "")) == String(deity_id):
			return def
	return {}


static func display_name(deity_id: StringName) -> String:
	return String(definition(deity_id).get("name", String(deity_id).capitalize()))


## Techs the deity grants at campaign start (applied by techs.gd).
static func start_techs(deity_id: StringName) -> Array:
	return definition(deity_id).get("start_techs", [])


## Registers the patron's modifiers and applies its start effects. Called once per campaign
## by the timeline's on_new_campaign.
static func apply(sim) -> void:
	var def := definition(sim.deity_id)
	if def.is_empty():
		push_warning("Deities: unknown deity '%s'" % String(sim.deity_id))
		return
	sim.set_modifier_source(MODIFIER_SOURCE, def.get("modifiers", {}).duplicate())
	Conditions.apply(sim, def.get("start_effects", {}))
	if Conditions.touches_hydrology(def.get("modifiers", {})):
		sim.refresh_hydrology()
