extends RefCounted
## Deterministic campaign simulation: one step = one in-game day. Pure logic (no nodes, no
## autoloads) so it can be unit-tested headlessly and serialised to a save file.
## Views observe it through signals and read its public fields; all mutations go through
## the methods below.

const BasinGrid := preload("res://scripts/sim/basin_grid.gd")
const BuildingInstance := preload("res://scripts/sim/building_instance.gd")
const ContentDB := preload("res://scripts/sim/content_db.gd")
const MapGenerator := preload("res://scripts/sim/map_generator.gd")
const Hydrology := preload("res://scripts/sim/hydrology.gd")
const NarrativeDirector := preload("res://scripts/sim/narrative_director.gd")
const Decrees := preload("res://scripts/sim/decrees.gd")
const Techs := preload("res://scripts/sim/techs.gd")
const CampaignTimeline := preload("res://scripts/sim/campaign_timeline.gd")

const DAYS_PER_YEAR := 360
const CAMPAIGN_YEARS := 40
const ACT_FIRST_YEAR: Array[int] = [1, 9, 21, 33]  ## first year of Acts I..IV
const RESOURCE_IDS: Array[StringName] = [
	&"barley", &"mudbrick", &"bitumen", &"copper", &"tin", &"bronze", &"silver", &"cedar", &"insight",
]

signal day_advanced(day: int)
signal year_advanced(year: int)
signal act_changed(act: int)
signal resources_changed
signal building_added(b: BuildingInstance)
signal building_changed(b: BuildingInstance)
signal building_removed(b: BuildingInstance)
## Short message for the player. kind: &"info" | &"good" | &"warning" | &"crisis"
signal notice(kind: StringName, text: String)
signal chronicle_added(entry: Dictionary)
signal campaign_ended(outcome: StringName)

var grid: BasinGrid
var rng := RandomNumberGenerator.new()
var seed_value: int = 0
var deity_id: StringName = &"enki"
var map_id: StringName = &"bend_of_uruk"

var day: int = 0                 ## days elapsed since the campaign began
var resources: Dictionary = {}   ## StringName -> float
var population: int = 0
var devotion: float = 50.0       ## 0..100
var unrest: float = 10.0         ## 0..100
var river_level: float = 1.0     ## multiplier on Euphrates flow (seasons, drought, decrees)
var outcome: StringName = &""    ## "" while running; e.g. &"victory_ziggurat", &"defeat_unrest"

var buildings: Dictionary = {}   ## int id -> BuildingInstance
var next_building_id: int = 1

## Persistent story flags set by petitions, decrees and events.
var flags: Dictionary = {}
## Clay Chronicle: [{ "day": int, "kind": String, "text": String }]
var chronicle: Array = []
## Modifier sources: source id -> { modifier key -> value }. Read through mod().
var modifier_sources: Dictionary = {}

var narrative: NarrativeDirector
var decrees: Decrees
var techs: Techs
var timeline: CampaignTimeline


# --- Lifecycle -----------------------------------------------------------------------------

func new_campaign(p_seed: int = 0, p_deity: StringName = &"enki", p_map: StringName = &"bend_of_uruk") -> void:
	seed_value = p_seed
	deity_id = p_deity
	map_id = p_map
	rng.seed = p_seed
	grid = BasinGrid.new()
	MapGenerator.generate(grid, map_id, seed_value)
	for id in RESOURCE_IDS:
		resources[id] = 0.0
	resources[&"barley"] = 300.0
	resources[&"mudbrick"] = 200.0
	resources[&"bitumen"] = 40.0
	resources[&"silver"] = 30.0
	population = 40
	_create_subsystems()
	for system in _subsystems():
		system.on_new_campaign(self)
	refresh_hydrology()


func _create_subsystems() -> void:
	narrative = NarrativeDirector.new()
	decrees = Decrees.new()
	techs = Techs.new()
	timeline = CampaignTimeline.new()


func _subsystems() -> Array:
	return [timeline, decrees, techs, narrative]


## Advances the simulation by exactly one day.
func step_day() -> void:
	if outcome != &"":
		return
	var prev_year := year()
	var prev_act := act()
	day += 1
	for system in _subsystems():
		system.on_day(self)
	day_advanced.emit(day)
	if year() != prev_year:
		year_advanced.emit(year())
	if act() != prev_act:
		act_changed.emit(act())


# --- Calendar ------------------------------------------------------------------------------

func year() -> int:
	return day / DAYS_PER_YEAR + 1


func day_of_year() -> int:
	return day % DAYS_PER_YEAR


func act() -> int:
	var y := year()
	var result := 1
	for i in ACT_FIRST_YEAR.size():
		if y >= ACT_FIRST_YEAR[i]:
			result = i + 1
	return result


# --- Modifiers -----------------------------------------------------------------------------
# Deities, decrees, techs and events register modifier sources. Keys ending in "_mult" are
# multiplied together (default 1.0); every other key is summed (default 0.0).
# Canonical keys are listed in CLAUDE.md ("Modifier keys").

func set_modifier_source(source_id: StringName, values: Dictionary) -> void:
	modifier_sources[source_id] = values


func remove_modifier_source(source_id: StringName) -> void:
	modifier_sources.erase(source_id)


func mod(key: StringName) -> float:
	var is_mult := String(key).ends_with("_mult")
	var value := 1.0 if is_mult else 0.0
	for source: Dictionary in modifier_sources.values():
		if not source.has(key) and not source.has(String(key)):
			continue
		var v := float(source.get(key, source.get(String(key), 0.0)))
		if is_mult:
			value *= v
		else:
			value += v
	return value


# --- Resources & generic effects -----------------------------------------------------------

func resource(id: StringName) -> float:
	return resources.get(id, 0.0)


func add_resource(id: StringName, amount: float) -> void:
	resources[id] = maxf(0.0, resource(id) + amount)
	resources_changed.emit()


func can_afford(cost: Dictionary) -> bool:
	for id in cost:
		if resource(StringName(id)) < float(cost[id]):
			return false
	return true


func spend(cost: Dictionary) -> bool:
	if not can_afford(cost):
		return false
	for id in cost:
		resources[StringName(id)] = resource(StringName(id)) - float(cost[id])
	resources_changed.emit()
	return true


## Applies a data-authored effects block (used by petitions, decrees, events, techs):
## {
##   "resources": { "barley": -50, "silver": 20 },   deltas
##   "devotion": 5, "unrest": -3, "population": 10,    deltas
##   "flags": { "spared_umma_refugees": true },
##   "modifiers": { "<source id>": { "kiln_output_mult": 1.25 } },   null value removes source
##   "notice": "text", "chronicle": "text"
## }
func apply_effects(effects: Dictionary) -> void:
	var res: Dictionary = effects.get("resources", {})
	for id in res:
		resources[StringName(id)] = maxf(0.0, resource(StringName(id)) + float(res[id]))
	if not res.is_empty():
		resources_changed.emit()
	devotion = clampf(devotion + float(effects.get("devotion", 0.0)), 0.0, 100.0)
	unrest = clampf(unrest + float(effects.get("unrest", 0.0)), 0.0, 100.0)
	population = maxi(0, population + int(effects.get("population", 0)))
	var new_flags: Dictionary = effects.get("flags", {})
	for flag in new_flags:
		flags[String(flag)] = new_flags[flag]
	var mods: Dictionary = effects.get("modifiers", {})
	for source_id in mods:
		if mods[source_id] == null:
			remove_modifier_source(StringName(source_id))
		else:
			set_modifier_source(StringName(source_id), mods[source_id])
	if effects.has("notice"):
		notice.emit(&"info", String(effects["notice"]))
	if effects.has("chronicle"):
		add_chronicle(&"event", String(effects["chronicle"]))


func add_chronicle(kind: StringName, text: String) -> void:
	var entry := {"day": day, "kind": String(kind), "text": text}
	chronicle.append(entry)
	chronicle_added.emit(entry)


func end_campaign(p_outcome: StringName) -> void:
	if outcome != &"":
		return
	outcome = p_outcome
	campaign_ended.emit(outcome)


# --- Buildings -----------------------------------------------------------------------------

## { "ok": bool, "reason": String } — reason is player-facing text when ok is false.
func can_place(type: StringName, x: int, y: int, rot: int = 0) -> Dictionary:
	var def := ContentDB.building(type)
	if def.is_empty():
		return _fail("Unknown building.")
	var size := BuildingInstance.rotated_footprint(def, rot)
	var placement: Dictionary = def.get("placement", {})
	var base_elev := -1
	var touches_river := false
	var irrigated := false
	for ty in range(y, y + size.y):
		for tx in range(x, x + size.x):
			if not BasinGrid.in_bounds(tx, ty):
				return _fail("Outside the basin.")
			if grid.is_channel(tx, ty):
				return _fail("Cannot build on water.")
			if grid.building_at(tx, ty) != 0:
				return _fail("Tile is occupied.")
			if grid.is_submerged(tx, ty):
				return _fail("Ground is flooded.")
			var e := grid.elevation_at(tx, ty)
			if base_elev == -1:
				base_elev = e
			elif e != base_elev:
				return _fail("Ground must be level.")
			if grid.moisture[BasinGrid.idx(tx, ty)] > 0:
				irrigated = true
			for n: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				if BasinGrid.in_bounds(tx + n.x, ty + n.y) and grid.is_river(tx + n.x, ty + n.y):
					touches_river = true
	if base_elev < int(placement.get("min_elevation", 0)):
		return _fail("Ground is too low.")
	if base_elev > int(placement.get("max_elevation", BasinGrid.MAX_ELEVATION)):
		return _fail("Ground is too high.")
	if placement.get("needs_river_adjacent", false) and not touches_river:
		return _fail("Must touch the Euphrates.")
	if placement.get("needs_irrigation", false) and not irrigated:
		return _fail("Needs water: dig a canal nearby.")
	if def.get("unique", false) and not buildings_of_type(type).is_empty():
		return _fail("Only one may be built.")
	if not can_afford(def.get("cost", {})):
		return _fail("Not enough resources.")
	return {"ok": true, "reason": ""}


## Places a building (charging its cost). Returns the new instance id, or 0 on failure.
func place_building(type: StringName, x: int, y: int, rot: int = 0) -> int:
	if not can_place(type, x, y, rot)["ok"]:
		return 0
	var def := ContentDB.building(type)
	spend(def.get("cost", {}))
	var b := BuildingInstance.new()
	b.id = next_building_id
	next_building_id += 1
	b.type = type
	b.x = x
	b.y = y
	b.rot = rot
	buildings[b.id] = b
	_stamp_building(b, b.id)
	building_added.emit(b)
	return b.id


func demolish(building_id: int) -> bool:
	var b: BuildingInstance = buildings.get(building_id)
	if b == null:
		return false
	_stamp_building(b, 0)
	buildings.erase(building_id)
	building_removed.emit(b)
	return true


func building(building_id: int) -> BuildingInstance:
	return buildings.get(building_id)


func buildings_of_type(type: StringName) -> Array:
	var out: Array = []
	for b: BuildingInstance in buildings.values():
		if b.type == type:
			out.append(b)
	return out


## Sets the farming mode (BasinGrid.FarmMode) of a farmland building.
func set_farm_mode(building_id: int, mode: int) -> void:
	var b: BuildingInstance = buildings.get(building_id)
	if b == null:
		return
	b.farm_mode = mode
	_stamp_building(b, b.id)
	grid.notify_changed(&"hydrology")
	building_changed.emit(b)


func _stamp_building(b: BuildingInstance, id_value: int) -> void:
	var def := ContentDB.building(b.type)
	var r := b.rect(def)
	var is_farm: bool = def.get("placement", {}).get("needs_irrigation", false)
	for ty in range(r.position.y, r.end.y):
		for tx in range(r.position.x, r.end.x):
			var i := BasinGrid.idx(tx, ty)
			grid.building[i] = id_value
			grid.farm_mode[i] = b.farm_mode if (is_farm and id_value != 0) else BasinGrid.FarmMode.NONE


# --- Canals --------------------------------------------------------------------------------

func can_dig_canal(x: int, y: int) -> Dictionary:
	return Hydrology.can_dig_canal(grid, x, y, max_canal_elevation())


func dig_canal(x: int, y: int) -> bool:
	if not can_dig_canal(x, y)["ok"]:
		return false
	grid.canal[BasinGrid.idx(x, y)] = BasinGrid.Canal.CANAL
	_canals_changed()
	return true


func fill_canal(x: int, y: int) -> bool:
	if not BasinGrid.in_bounds(x, y) or not grid.has_canal(x, y):
		return false
	grid.canal[BasinGrid.idx(x, y)] = BasinGrid.Canal.NONE
	_canals_changed()
	return true


## Turns an existing canal tile into an (open) sluice gate.
func place_sluice(x: int, y: int) -> bool:
	if not BasinGrid.in_bounds(x, y) or grid.canal[BasinGrid.idx(x, y)] != BasinGrid.Canal.CANAL:
		return false
	grid.canal[BasinGrid.idx(x, y)] = BasinGrid.Canal.SLUICE_OPEN
	_canals_changed()
	return true


func toggle_sluice(x: int, y: int) -> bool:
	if not BasinGrid.in_bounds(x, y):
		return false
	var i := BasinGrid.idx(x, y)
	if grid.canal[i] == BasinGrid.Canal.SLUICE_OPEN:
		grid.canal[i] = BasinGrid.Canal.SLUICE_CLOSED
	elif grid.canal[i] == BasinGrid.Canal.SLUICE_CLOSED:
		grid.canal[i] = BasinGrid.Canal.SLUICE_OPEN
	else:
		return false
	_canals_changed()
	return true


## Highest elevation a canal can carry water to (raised by Shaduf Water Lifts etc.).
func max_canal_elevation() -> int:
	return 2 + int(mod(&"max_canal_elevation_add"))


func refresh_hydrology() -> void:
	Hydrology.recompute(grid, river_level, max_canal_elevation(), mod(&"river_flow_add"))
	grid.notify_changed(&"hydrology")


func _canals_changed() -> void:
	Hydrology.recompute(grid, river_level, max_canal_elevation(), mod(&"river_flow_add"))
	grid.notify_changed(&"terrain")


# --- Queries -------------------------------------------------------------------------------

## Everything a tooltip needs about one tile.
func tile_info(x: int, y: int) -> Dictionary:
	if not BasinGrid.in_bounds(x, y):
		return {}
	var i := BasinGrid.idx(x, y)
	return {
		"x": x, "y": y,
		"elevation": grid.elevation[i],
		"is_river": grid.river[i] != 0,
		"canal": grid.canal[i],
		"water_flow": grid.water_flow[i],
		"moisture": grid.moisture[i],
		"salinity": grid.salinity[i],
		"farm_mode": grid.farm_mode[i],
		"flood_depth": grid.flood_depth(x, y),
		"building_id": grid.building[i],
	}


# --- Persistence ---------------------------------------------------------------------------

func to_dict() -> Dictionary:
	var blds: Array = []
	for b: BuildingInstance in buildings.values():
		blds.append(b.to_dict())
	var res := {}
	for id in resources:
		res[String(id)] = resources[id]
	var mods := {}
	for source_id in modifier_sources:
		mods[String(source_id)] = modifier_sources[source_id]
	return {
		"version": 1,
		"seed": seed_value, "rng_state": str(rng.state),
		"deity": String(deity_id), "map": String(map_id),
		"day": day, "resources": res, "population": population,
		"devotion": devotion, "unrest": unrest, "river_level": river_level,
		"outcome": String(outcome),
		"grid": grid.to_dict(), "buildings": blds, "next_building_id": next_building_id,
		"flags": flags, "chronicle": chronicle, "modifier_sources": mods,
		"narrative": narrative.to_dict(), "decrees": decrees.to_dict(),
		"techs": techs.to_dict(), "timeline": timeline.to_dict(),
	}


func from_dict(data: Dictionary) -> void:
	seed_value = int(data.get("seed", 0))
	rng.seed = seed_value
	rng.state = int(data.get("rng_state", "0"))
	deity_id = StringName(data.get("deity", "enki"))
	map_id = StringName(data.get("map", "bend_of_uruk"))
	day = int(data.get("day", 0))
	resources.clear()
	for id in RESOURCE_IDS:
		resources[id] = 0.0
	var res: Dictionary = data.get("resources", {})
	for id in res:
		resources[StringName(id)] = float(res[id])
	population = int(data.get("population", 0))
	devotion = float(data.get("devotion", 50.0))
	unrest = float(data.get("unrest", 0.0))
	river_level = float(data.get("river_level", 1.0))
	outcome = StringName(data.get("outcome", ""))
	grid = BasinGrid.new()
	grid.from_dict(data["grid"])
	buildings.clear()
	for entry: Dictionary in data.get("buildings", []):
		var b := BuildingInstance.new()
		b.from_dict(entry)
		buildings[b.id] = b
	next_building_id = int(data.get("next_building_id", 1))
	flags = data.get("flags", {})
	chronicle = data.get("chronicle", [])
	modifier_sources.clear()
	var mods: Dictionary = data.get("modifier_sources", {})
	for source_id in mods:
		modifier_sources[StringName(source_id)] = mods[source_id]
	_create_subsystems()
	narrative.from_dict(data.get("narrative", {}))
	decrees.from_dict(data.get("decrees", {}))
	techs.from_dict(data.get("techs", {}))
	timeline.from_dict(data.get("timeline", {}))


func _fail(reason: String) -> Dictionary:
	return {"ok": false, "reason": reason}
