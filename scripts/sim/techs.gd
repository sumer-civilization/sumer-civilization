extends RefCounted
## Edubba cuneiform tech tree (data/techs.json): 4 schools x 4 tiers. The player picks the
## tablet being studied (`current`); every day the city's Insight is drained into it until
## its cost is met.
##
## Tech: { id, name, school, tier, cost, description, hint, modifiers: { key: value },
##         effects: { effects block }, requires: [tech ids] (default: the previous tier of
##         the same school), conditions: { ... } }
## A finished tech registers its `modifiers` as source "tech_<id>" and sets
## flags["tech_<id>"] = true.

const ContentDB := preload("res://scripts/sim/content_db.gd")
const Conditions := preload("res://scripts/sim/conditions.gd")
const Deities := preload("res://scripts/sim/deities.gd")

signal tech_researched(tech_id: StringName)
signal research_started(tech_id: StringName)

## tech id -> true
var researched: Dictionary = {}
## Tech currently being studied, &"" when idle.
var current: StringName = &""
## tech id -> Insight already invested (kept when the player switches to another tablet)
var invested: Dictionary = {}


# --- Content -------------------------------------------------------------------------------

static func content() -> Dictionary:
	var table: Variant = ContentDB.table("techs")
	return table if table is Dictionary else {}


## Every tech definition (data/techs.json).
func all_techs() -> Array:
	return content().get("techs", [])


## School definitions: [{ id, name, patron, description }]
func schools() -> Array:
	return content().get("schools", [])


func tech(tech_id: StringName) -> Dictionary:
	for def: Dictionary in all_techs():
		if String(def.get("id", "")) == String(tech_id):
			return def
	return {}


## school id -> tech definitions ordered by tier (the columns of the Edubba screen).
func techs_by_school() -> Dictionary:
	var out := {}
	for school: Dictionary in schools():
		out[String(school["id"])] = []
	for def: Dictionary in all_techs():
		var school_id := String(def.get("school", ""))
		if not out.has(school_id):
			out[school_id] = []
		out[school_id].append(def)
	for school_id: String in out:
		out[school_id].sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a.get("tier", 0)) < int(b.get("tier", 0)))
	return out


## Insight needed to finish the tech.
func cost(tech_id: StringName) -> float:
	return float(tech(tech_id).get("cost", 0.0))


## Research progress 0..1 (1 when researched).
func progress(tech_id: StringName) -> float:
	if is_researched(tech_id):
		return 1.0
	var total := cost(tech_id)
	if total <= 0.0:
		return 0.0
	return clampf(float(invested.get(String(tech_id), 0.0)) / total, 0.0, 1.0)


## Tech ids that must be researched first: explicit "requires", otherwise the previous tier
## of the same school.
func prerequisites(tech_id: StringName) -> Array[String]:
	var out: Array[String] = []
	var def := tech(tech_id)
	if def.has("requires"):
		for id: Variant in def["requires"]:
			out.append(String(id))
		return out
	var tier := int(def.get("tier", 1))
	for other: Dictionary in all_techs():
		if String(other.get("school", "")) == String(def.get("school", "")) and int(other.get("tier", 0)) == tier - 1:
			out.append(String(other["id"]))
	return out


func is_researched(tech_id: StringName) -> bool:
	return researched.has(String(tech_id))


func can_research(sim, tech_id: StringName) -> bool:
	return locked_reason(sim, tech_id) == ""


## Player-facing reason the tech cannot be studied now; "" when it can.
func locked_reason(sim, tech_id: StringName) -> String:
	var def := tech(tech_id)
	if def.is_empty():
		return "No such teaching."
	if is_researched(tech_id):
		return "Already inscribed."
	for id: String in prerequisites(tech_id):
		if not researched.has(id):
			return "Requires %s." % String(tech(StringName(id)).get("name", id))
	return Conditions.explain(sim, def.get("conditions", {}))


# --- Lifecycle -----------------------------------------------------------------------------

func on_new_campaign(sim) -> void:
	researched.clear()
	invested.clear()
	current = &""
	for id: Variant in Deities.start_techs(sim.deity_id):
		grant(sim, StringName(id), true)


func on_day(sim) -> void:
	if current == &"":
		return
	if is_researched(current) or tech(current).is_empty():
		current = &""
		return
	var id := String(current)
	var remaining := cost(current) - float(invested.get(id, 0.0))
	var take := minf(float(sim.resource(&"insight")), remaining)
	var cap := float(content().get("settings", {}).get("max_insight_per_day", 0.0))
	if cap > 0.0:
		take = minf(take, cap)
	if take > 0.0:
		sim.apply_effects({"resources": {"insight": -take}})
		invested[id] = float(invested.get(id, 0.0)) + take
	if float(invested.get(id, 0.0)) >= cost(current) - 0.0001:
		_complete(sim, current, false)


## Chooses the tablet to study. Insight already invested in other tablets is kept.
func start_research(sim, tech_id: StringName) -> bool:
	if not can_research(sim, tech_id):
		return false
	current = tech_id
	research_started.emit(tech_id)
	return true


func cancel_research() -> void:
	current = &""


## Completes a tech at once without cost or prerequisites (deity gifts, story rewards).
## `quiet` skips the notice and chronicle line.
func grant(sim, tech_id: StringName, quiet: bool = false) -> bool:
	if tech(tech_id).is_empty() or is_researched(tech_id):
		return false
	_complete(sim, tech_id, quiet)
	return true


func _complete(sim, tech_id: StringName, quiet: bool) -> void:
	var def := tech(tech_id)
	var id := String(tech_id)
	researched[id] = true
	invested.erase(id)
	if current == tech_id:
		current = &""
	sim.flags[Conditions.tech_flag(id)] = true
	var mods: Dictionary = def.get("modifiers", {})
	if not mods.is_empty():
		sim.set_modifier_source(StringName(Conditions.tech_flag(id)), mods.duplicate())
	Conditions.apply(sim, def.get("effects", {}), &"tech")
	if Conditions.touches_hydrology(mods):
		sim.refresh_hydrology()
	if not quiet:
		var name := String(def.get("name", id))
		sim.add_chronicle(&"tech", "The scribes of the Edubba inscribed the teaching of %s." % name)
		sim.notice.emit(&"good", "Teaching inscribed: %s." % name)
	tech_researched.emit(tech_id)


# --- Persistence ---------------------------------------------------------------------------

func to_dict() -> Dictionary:
	return {"researched": researched.duplicate(), "current": String(current), "invested": invested.duplicate()}


func from_dict(data: Dictionary) -> void:
	researched.clear()
	var saved: Dictionary = data.get("researched", {})
	for id: Variant in saved:
		researched[String(id)] = true
	current = StringName(data.get("current", ""))
	invested.clear()
	var saved_invested: Dictionary = data.get("invested", {})
	for id: Variant in saved_invested:
		invested[String(id)] = float(saved_invested[id])
