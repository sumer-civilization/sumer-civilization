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
const Military := preload("res://scripts/sim/military.gd")
const Region := preload("res://scripts/sim/region.gd")
const Workforce := preload("res://scripts/sim/workforce.gd")
const Construction := preload("res://scripts/sim/construction.gd")
const Economy := preload("res://scripts/sim/economy.gd")
const Civic := preload("res://scripts/sim/civic.gd")
const Storage := preload("res://scripts/sim/storage.gd")
const Upkeep := preload("res://scripts/sim/economy_upkeep.gd")
const Advice := preload("res://scripts/sim/economy_advice.gd")
const Ark := preload("res://scripts/sim/ark.gd")

## Daily step order (step_day): story subsystems -> river level -> hydrology refresh when
## the level moved -> salinity -> construction -> workforce -> production -> upkeep ->
## rations and population -> storage losses -> civic meters -> flooding of buildings ->
## defeat checks -> signals.
## The economy lives in helper scripts (workforce.gd, construction.gd, economy.gd,
## economy_upkeep.gd, storage.gd, civic.gd, ark.gd, economy_advice.gd); tuning numbers in
## data/balance.json and data/buildings.json.

const DAYS_PER_YEAR := 360
const CAMPAIGN_YEARS := 40
const ACT_FIRST_YEAR: Array[int] = [1, 9, 21, 33]  ## first year of Acts I..IV
const RESOURCE_IDS: Array[StringName] = [
	&"barley", &"mudbrick", &"bitumen", &"copper", &"tin", &"bronze", &"silver", &"cedar", &"insight",
]
## The river level must move this far from the last hydrology pass to trigger a new one.
const HYDROLOGY_REFRESH_DELTA := 0.02
## Salinity changes slowly: views are told about it only every this many days.
const SALINITY_NOTIFY_DAYS := 5

signal day_advanced(day: int)
signal year_advanced(year: int)
signal act_changed(act: int)
signal resources_changed
signal population_changed(population: int)
## Job / builder assignments changed (b.workers, b.builders, workforce_*()).
signal workforce_changed
signal building_added(b: BuildingInstance)
## Material change only: construction or upgrade finished, upgrade started, flooded / dry
## again, farm mode. Not emitted for daily progress or worker counts.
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
var peak_population: int = 0     ## most citizens the city has ever held (for the end-of-reign stele)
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
var military: Military
var region: Region
## When false, step_day() skips the story subsystems' on_day hooks (sandbox / unit tests).
var story_enabled: bool = true

## Tuning table (data/balance.json).
var balance: Dictionary = ContentDB.table("balance")

# Workforce. Read through workforce_*(); set priorities with set_job_priority().
var job_priority: Dictionary = {}   ## building type -> 0..3 (0 = closed); missing = data default
var workers_assigned: int = 0       ## citizens in job slots
var builders_active: int = 0        ## citizens on construction sites

# Economy.
var hunger: float = 0.0             ## share of yesterday's rations that was missing, 0..1
var starving: bool = false          ## a famine is under way
var festival_level: float = 0.0     ## 0..1 share of citizens reached by brewery festivals
var growth_acc: float = 0.0         ## fractional citizens waiting to arrive
var death_acc: float = 0.0          ## fractional starvation deaths
var rates: Dictionary = {}          ## resource id -> smoothed net change per day
var day_produced: Dictionary = {}   ## resource id -> amount produced during the last day
var day_consumed: Dictionary = {}   ## resource id -> amount consumed during the last day (upkeep and losses included)
var day_lost: Dictionary = {}       ## resource id -> part of day_consumed that spoiled or overflowed the stores
var famine_memory: float = 0.0      ## hungry days remembered (fades slowly; see Economy._remember_hunger)
var want_memory: float = 0.0        ## days of thin stores remembered
var bazaar_stock: Dictionary = {}   ## resource id -> units left at the quay bazaar (missing = full)

# Upkeep (economy_upkeep.gd).
var disrepair: float = 0.0          ## 0..1, buildings going without mudbrick repairs
var canal_disrepair: float = 0.0    ## 0..1, canals going without bitumen
var army_unpaid_days: int = 0       ## days the army went without full pay and rations

# Civic.
var unrest_ultimatum_days: int = 0  ## consecutive days at Unrest 100 (defeat at balance "ultimatum_days")
var strike_active: bool = false     ## workshops were striking at the end of the last day

## notice key -> day it was last emitted (see notify_throttled).
var notice_days: Dictionary = {}

# Inputs of the last hydrology pass (a new pass runs when they move).
var hydro_level: float = -1.0
var hydro_flow_add: float = 0.0
var hydro_max_elevation: int = -1
var _hydrology_notified: bool = false


# --- Lifecycle -----------------------------------------------------------------------------

func new_campaign(p_seed: int = 0, p_deity: StringName = &"enki", p_map: StringName = &"bend_of_uruk") -> void:
	seed_value = p_seed
	deity_id = p_deity
	map_id = p_map
	rng.seed = p_seed
	_reset_state()
	grid = BasinGrid.new()
	MapGenerator.generate(grid, map_id, seed_value)
	var start: Dictionary = balance["start"]
	var stock: Dictionary = start["resources"]
	for id in stock:
		resources[StringName(id)] = float(stock[id])
	population = int(start["population"])
	peak_population = population
	devotion = float(start["devotion"])
	unrest = float(start["unrest"])
	_create_subsystems()
	river_level = Hydrology.seasonal_river_level(day_of_year())
	refresh_hydrology()  # the starter terrace needs to know where water reaches
	Construction.place_starter_settlement(self, MapGenerator.start_tile(grid))
	for system in _subsystems():
		system.on_new_campaign(self)
	river_level = Hydrology.seasonal_river_level(day_of_year()) * mod(&"river_level_mult")
	refresh_hydrology()
	reallocate_workforce()


func _reset_state() -> void:
	day = 0
	outcome = &""
	resources.clear()
	for id in RESOURCE_IDS:
		resources[id] = 0.0
	buildings.clear()
	next_building_id = 1
	flags = {}
	chronicle = []
	modifier_sources.clear()
	job_priority = {}
	workers_assigned = 0
	builders_active = 0
	hunger = 0.0
	starving = false
	festival_level = 0.0
	growth_acc = 0.0
	death_acc = 0.0
	rates = {}
	day_produced = {}
	day_consumed = {}
	day_lost = {}
	famine_memory = 0.0
	want_memory = 0.0
	bazaar_stock = {}
	disrepair = 0.0
	canal_disrepair = 0.0
	army_unpaid_days = 0
	unrest_ultimatum_days = 0
	strike_active = false
	notice_days = {}


func _create_subsystems() -> void:
	narrative = NarrativeDirector.new()
	decrees = Decrees.new()
	techs = Techs.new()
	timeline = CampaignTimeline.new()
	military = Military.new()
	region = Region.new()
	# Recruits and deserters change who is free to work, also while the clock is paused.
	if military.has_signal(&"roster_changed"):
		military.roster_changed.connect(reallocate_workforce)


func _subsystems() -> Array:
	return [timeline, decrees, techs, region, military, narrative]


## Advances the simulation by exactly one day.
func step_day() -> void:
	if outcome != &"":
		return
	var prev_year := year()
	var prev_act := act()
	day += 1
	Economy.begin_day(self)
	if story_enabled:
		for system in _subsystems():
			system.on_day(self)
	_step_river()
	_step_construction()
	reallocate_workforce()
	Economy.produce(self)
	Upkeep.step(self)
	Economy.feed_population(self)
	Storage.step(self)
	Ark.on_day(self)
	Economy.finish_day(self)
	Civic.step(self)
	_step_flooding()
	Civic.check_defeat(self)
	peak_population = maxi(peak_population, population)
	resources_changed.emit()
	day_advanced.emit(day)
	if year() != prev_year:
		year_advanced.emit(year())
	if act() != prev_act:
		act_changed.emit(act())


## Seasonal river level, a hydrology pass when it (or a flow modifier) moved, daily salinity.
func _step_river() -> void:
	_hydrology_notified = false
	river_level = Hydrology.seasonal_river_level(day_of_year()) * mod(&"river_level_mult")
	if absf(river_level - hydro_level) > HYDROLOGY_REFRESH_DELTA \
			or not is_equal_approx(mod(&"river_flow_add"), hydro_flow_add) \
			or max_canal_elevation() != hydro_max_elevation:
		refresh_hydrology()
	Hydrology.advance_salinity(grid, 1.0 / DAYS_PER_YEAR, mod(&"salinity_rate_mult"), mod(&"drainage_salinity_mult"))
	if day % SALINITY_NOTIFY_DAYS == 0 and not _hydrology_notified:
		grid.notify_changed(&"hydrology")


func _step_construction() -> void:
	for b: BuildingInstance in Construction.advance(self):
		Construction.on_finished(self, b)


func _step_flooding() -> void:
	var changed := Construction.update_flooding(self)
	if changed.is_empty():
		return
	var drowned := 0
	for b: BuildingInstance in changed:
		if b.flooded:
			drowned += 1
		building_changed.emit(b)
	if drowned > 0:
		var b: BuildingInstance = changed[0]
		var what := String(b.definition().get("name", "A building")) if drowned == 1 else "%d buildings" % drowned
		notify_throttled("flooded", &"crisis", "The waters have swallowed %s!" % what, 5)
	reallocate_workforce()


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
	effects = Ark.filter_effects(self, effects)
	var res: Dictionary = effects.get("resources", {})
	for id in res:
		resources[StringName(id)] = maxf(0.0, resource(StringName(id)) + float(res[id]))
	if not res.is_empty():
		resources_changed.emit()
	devotion = clampf(devotion + float(effects.get("devotion", 0.0)), 0.0, 100.0)
	unrest = clampf(unrest + float(effects.get("unrest", 0.0)), 0.0, 100.0)
	if int(effects.get("population", 0)) != 0:
		population = maxi(0, population + int(effects.get("population", 0)))
		peak_population = maxi(peak_population, population)
		population_changed.emit(population)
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


## Emits `notice` unless the same `key` already fired within `cooldown_days`.
## Returns true when the notice went out.
func notify_throttled(key: String, kind: StringName, text: String, cooldown_days: int) -> bool:
	if not throttle(key, cooldown_days):
		return false
	notice.emit(kind, text)
	return true


## True (and remembers today) when `key` has not passed within the last `cooldown_days`.
func throttle(key: String, cooldown_days: int) -> bool:
	if notice_days.has(key) and day - int(notice_days[key]) < cooldown_days:
		return false
	notice_days[key] = day
	return true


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
	return check_placement(type, x, y, rot, true)


## can_place() with the affordability test optional (site searches, free starter buildings).
func check_placement(type: StringName, x: int, y: int, rot: int = 0, check_cost: bool = true) -> Dictionary:
	var def := ContentDB.building(type)
	if def.is_empty():
		return _fail("Unknown building.")
	var size := BuildingInstance.rotated_footprint(def, rot)
	var placement: Dictionary = def.get("placement", {})
	var gate := String(placement.get("requires_flag", ""))
	if gate != "" and not flags.get(gate, false):
		return _fail(String(placement.get("requires_text", "Not available yet.")))
	if type == Ark.TYPE and Ark.is_launched(self):
		return _fail("The Great Barge is already afloat.")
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
	if check_cost:
		var reason := Construction.afford_reason(self, building_cost(type))
		if reason != "":
			return _fail(reason)
	return {"ok": true, "reason": ""}


## Cost of placing `type` after modifiers: { resource id: amount }.
func building_cost(type: StringName) -> Dictionary:
	return Construction.building_cost(self, type)


## Materials the builders of `type` draw from the stores while it rises, after modifiers
## ({} for ordinary buildings; the Great Barge needs Sacred Cedar and Bitumen).
func building_materials(type: StringName) -> Dictionary:
	return Construction.building_materials(self, type)


## "" when the site is sound, else a player-facing caution for a placement that is allowed
## but unwise: a ziggurat below elevation 3, anything on ground the Deluge takes early, a
## Great Barge slip the water reaches too soon or too late, a terrace on salty soil.
func placement_warning(type: StringName, x: int, y: int, rot: int = 0) -> String:
	return Advice.placement_warning(self, type, x, y, rot)


## Things the player can do at one building beyond upgrading and demolishing it:
## [{ "id": String, "label": String, "hint": String, "enabled": bool, "reason": String }]
## (`reason` says why a disabled action cannot be taken). The Great Barge offers "launch".
func building_actions(building_id: int) -> Array:
	var b: BuildingInstance = buildings.get(building_id)
	if b == null:
		return []
	if b.type == Ark.TYPE:
		return Ark.actions(self, b)
	return []


## Performs one of building_actions(). Returns false when it is unknown or not enabled.
func perform_building_action(building_id: int, action_id: StringName) -> bool:
	var b: BuildingInstance = buildings.get(building_id)
	if b == null or outcome != &"":
		return false
	if b.type == Ark.TYPE and Ark.perform(self, b, action_id):
		resources_changed.emit()
		return true
	return false


## State of the Great Barge project for the HUD (see Ark.status).
func ark_status() -> Dictionary:
	return Ark.status(self)


## Number of sites (position x rotation) where the Great Barge could be laid down now, cost
## aside; 0 once it exists or before it is unlocked. A full map scan: call it on demand (when
## the barge is selected in the build menu), not every frame.
func ark_free_slips() -> int:
	return Ark.free_slips(self)


## Places a building (charging its cost). It starts as a construction site (progress 0) that
## idle workers raise over `build_days`. Returns the new instance id, or 0 on failure.
func place_building(type: StringName, x: int, y: int, rot: int = 0) -> int:
	if not can_place(type, x, y, rot)["ok"]:
		return 0
	spend(building_cost(type))
	var b := spawn_building(type, x, y, rot, false)
	reallocate_workforce()
	return b.id


## Creates a building without any checks or cost (starter settlement, events, tests).
## `built` = false leaves it as a construction site at progress 0.
func spawn_building(type: StringName, x: int, y: int, rot: int = 0, built: bool = true) -> BuildingInstance:
	var b := BuildingInstance.new()
	b.id = next_building_id
	next_building_id += 1
	b.type = type
	b.x = x
	b.y = y
	b.rot = rot
	b.progress = 1.0 if built else 0.0
	buildings[b.id] = b
	_stamp_building(b, b.id)
	building_added.emit(b)
	return b


## Removes a building and hands back part of the mudbrick invested (see demolish_refund).
func demolish(building_id: int) -> bool:
	var b: BuildingInstance = buildings.get(building_id)
	if b == null:
		return false
	if b.type == Ark.TYPE and Ark.is_launched(self):
		notice.emit(&"warning", "The Great Barge has sailed: there is nothing left on the slip to pull down.")
		return false
	var refund := demolish_refund(building_id)
	_stamp_building(b, 0)
	buildings.erase(building_id)
	for id in refund:
		resources[StringName(id)] = resource(StringName(id)) + float(refund[id])
	if not refund.is_empty():
		resources_changed.emit()
	building_removed.emit(b)
	reallocate_workforce()
	return true


## What demolish() would return to the stores: { "mudbrick": amount } or {}.
func demolish_refund(building_id: int) -> Dictionary:
	var b: BuildingInstance = buildings.get(building_id)
	return {} if b == null else Construction.demolish_refund(self, b)


## { "ok": bool, "reason": String }: may this building start its next level now?
func can_upgrade(building_id: int) -> Dictionary:
	return Construction.can_upgrade(self, buildings.get(building_id))


## Cost of the next level after modifiers ({} when there is none).
func upgrade_cost(building_id: int) -> Dictionary:
	var b: BuildingInstance = buildings.get(building_id)
	return {} if b == null else Construction.upgrade_cost(self, b)


## Starts the next level (house tier, ziggurat tier), charging its cost. The building keeps
## working at its current level while upgrade_progress runs 0 -> 1.
func upgrade_building(building_id: int) -> bool:
	var b: BuildingInstance = buildings.get(building_id)
	if b == null or not Construction.start_upgrade(self, b):
		return false
	building_changed.emit(b)
	reallocate_workforce()
	return true


## Best-yielding site for a barley terrace within `max_radius` of `near` (Vector2i(-1, -1)
## if nothing there would grow at least `min_yield` barley per day).
func find_farm_spot(near: Vector2i, max_radius: int = 12, ignore_cost: bool = false, min_yield: float = 0.0) -> Vector2i:
	return Construction.find_farm_spot(self, &"barley_terrace", near, max_radius, ignore_cost, 0, min_yield)


## Barley per day a fully staffed, Balanced terrace would grow with its north-west corner on
## (x, y) right now (0.0 off the map). For placement previews.
func estimate_farm_yield(x: int, y: int, rot: int = 0) -> float:
	var def := ContentDB.building(&"barley_terrace")
	var size := BuildingInstance.rotated_footprint(def, rot)
	if x < 0 or y < 0 or x + size.x > BasinGrid.SIZE or y + size.y > BasinGrid.SIZE:
		return 0.0
	return Economy.rect_yield(self, def, Rect2i(x, y, size.x, size.y), BasinGrid.FarmMode.BALANCED)


## Completed tiers of the Great Ziggurat (0 when it is not built yet).
func ziggurat_level() -> int:
	for b: BuildingInstance in buildings.values():
		if b.type == &"ziggurat" and b.is_built():
			return b.level
	return 0


## Nearest tile to `near` where `type` can be placed right now (Vector2i(-1, -1) if none).
## dry_only skips irrigated ground (keeps houses and workshops off farmland).
func find_build_spot(type: StringName, near: Vector2i, max_radius: int = 20, rot: int = 0,
		ignore_cost: bool = false, dry_only: bool = false) -> Vector2i:
	return Construction.find_spot(self, type, near, max_radius, rot, ignore_cost, 0, dry_only)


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
	if b == null or b.farm_mode == mode:
		return
	b.farm_mode = clampi(mode, BasinGrid.FarmMode.INTENSIVE, BasinGrid.FarmMode.FALLOW)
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

## { "ok": bool, "reason": String } — terrain rules (Hydrology) and affordability.
func can_dig_canal(x: int, y: int) -> Dictionary:
	var result := Hydrology.can_dig_canal(grid, x, y, max_canal_elevation())
	if not result.get("ok", false):
		return result
	var reason := Construction.afford_reason(self, canal_cost())
	if reason != "":
		return _fail(reason)
	return {"ok": true, "reason": ""}


## Cost of one canal tile after modifiers.
func canal_cost() -> Dictionary:
	return Construction.scaled_cost(balance["canal"]["cost"], mod(&"canal_cost_mult"))


## Cost of fitting a sluice gate after modifiers.
func sluice_cost() -> Dictionary:
	return Construction.scaled_cost(balance["canal"]["sluice_cost"], mod(&"canal_cost_mult"))


func dig_canal(x: int, y: int) -> bool:
	if not can_dig_canal(x, y)["ok"]:
		return false
	spend(canal_cost())
	grid.canal[BasinGrid.idx(x, y)] = BasinGrid.Canal.CANAL
	_canals_changed()
	return true


func fill_canal(x: int, y: int) -> bool:
	if not BasinGrid.in_bounds(x, y) or not grid.has_canal(x, y):
		return false
	grid.canal[BasinGrid.idx(x, y)] = BasinGrid.Canal.NONE
	_canals_changed()
	return true


## { "ok": bool, "reason": String }: can the canal tile at (x, y) be fitted with a sluice?
func can_place_sluice(x: int, y: int) -> Dictionary:
	if not BasinGrid.in_bounds(x, y):
		return _fail("Outside the basin.")
	var kind := grid.canal[BasinGrid.idx(x, y)]
	if kind == BasinGrid.Canal.SLUICE_OPEN or kind == BasinGrid.Canal.SLUICE_CLOSED:
		return _fail("Already a sluice gate.")
	if kind != BasinGrid.Canal.CANAL:
		return _fail("Sluice gates sit on canals.")
	var reason := Construction.afford_reason(self, sluice_cost())
	if reason != "":
		return _fail(reason)
	return {"ok": true, "reason": ""}


## Turns an existing canal tile into an (open) sluice gate, charging sluice_cost().
func place_sluice(x: int, y: int) -> bool:
	if not can_place_sluice(x, y)["ok"]:
		return false
	spend(sluice_cost())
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


## Why the canal tile at (x, y) carries no water, as a short player-facing sentence:
## "This sluice gate is closed." / "Closed sluice upstream." / "Water cannot climb: this
## stretch is higher than the canal feeding it." / "Not connected to the river or a wet
## canal." / "The river is too low." Empty when the tile is wet or not a canal.
func canal_dry_reason(x: int, y: int) -> String:
	return Advice.canal_dry_reason(self, x, y)


func refresh_hydrology() -> void:
	_recompute_hydrology()
	grid.notify_changed(&"hydrology")
	_hydrology_notified = true


func _canals_changed() -> void:
	_recompute_hydrology()
	grid.notify_changed(&"terrain")


func _recompute_hydrology() -> void:
	hydro_level = river_level
	hydro_flow_add = mod(&"river_flow_add")
	hydro_max_elevation = max_canal_elevation()
	Hydrology.recompute(grid, river_level, hydro_max_elevation, hydro_flow_add)


# --- Workforce -----------------------------------------------------------------------------

## Citizens of working age.
func workforce_total() -> int:
	return Workforce.total(self)


## Workers holding a job slot in a building.
func workforce_assigned() -> int:
	return workers_assigned


## Workers raising buildings and upgrades.
func workforce_builders() -> int:
	return builders_active


## Workers with nothing to do.
func workforce_idle() -> int:
	return maxi(0, workforce_total() - workers_assigned - builders_active)


## Priority of a building type's jobs: 0 = closed, 1 low .. 3 high. Higher priorities fill
## first, ties by building id.
func set_job_priority(type: StringName, value: int) -> void:
	job_priority[String(type)] = clampi(value, 0, 3)
	reallocate_workforce()


func get_job_priority(type: StringName) -> int:
	return Workforce.priority(self, type)


## Re-runs the (deterministic) job allocation now. Called every day and after anything that
## changes jobs, so paused UI stays current.
func reallocate_workforce() -> void:
	if Workforce.allocate(self):
		workforce_changed.emit()


# --- Economy & civic queries ---------------------------------------------------------------

## Smoothed net production minus consumption of a resource, per day (HUD trend).
func resource_rate(id: StringName) -> float:
	return float(rates.get(String(id), 0.0))


## resource id -> { "produced": float, "consumed": float } for the last simulated day.
func production_report() -> Dictionary:
	return Economy.production_report(self)


## Live status of one building for tooltips (see Economy.building_report), {} if unknown.
func building_report(building_id: int) -> Dictionary:
	var b: BuildingInstance = buildings.get(building_id)
	return {} if b == null else Economy.building_report(self, b)


## Citizens that operational houses can shelter.
func housing_capacity() -> int:
	return Economy.housing_capacity(self)


## Days of barley left at the current ration.
func food_days() -> float:
	return Economy.food_days(self)


## Barley eaten per day by the whole city.
func ration_need() -> float:
	return Economy.ration_need(self)


## Share (0..1) of the citizens that staffed Temple Infirmaries can care for.
func infirmary_coverage() -> float:
	return Economy.infirmary_coverage(self)


## Workshops strike (industry output halved) while Unrest is at or above the threshold.
func is_striking() -> bool:
	return unrest >= float(balance["civic"]["strike_threshold"])


## Named contributions to the Devotion / Unrest targets, for a tooltip:
## [{ "label": String, "devotion": float, "unrest": float }]
func civic_factors() -> Array:
	return Civic.factors(self)


## Where the meters are drifting: { "devotion": float, "unrest": float }.
func civic_targets() -> Dictionary:
	return Civic.targets(self)


## How much of a resource the city can keep (INF for goods without a limit: copper, tin,
## bronze, silver, cedar, insight). Base stores plus what operational buildings add.
func storage_capacity(resource_id: StringName) -> float:
	return Storage.capacity(self, resource_id)


## resource id -> { "amount", "capacity" (0 when unlimited), "limited": bool, "fill": 0..1,
## "overflowing": bool, "lost": lost yesterday to spoilage and overflow, "spoilage": barley
## spoiling per day }.
func storage_report() -> Dictionary:
	return Storage.report(self)


## Daily upkeep and its arrears: { "mudbrick", "bitumen": per day, "army": { id: per day },
## "disrepair", "canal_disrepair": 0..1, "canal_flow_penalty": <= 0, "army_unpaid_days" }.
func upkeep_report() -> Dictionary:
	return Upkeep.report(self)


## Silver per unit of an imported good at the quay bazaar (0.0 = never for sale).
func market_price(resource_id: StringName) -> float:
	return Economy.market_price(self, resource_id)


## Units of a good the bazaar can sell right now (INF = not rationed). It restocks slowly.
func market_stock(resource_id: StringName) -> float:
	return Economy.market_stock(self, resource_id)


## { "ok": bool, "reason": String } for buy_resource().
func can_buy_resource(resource_id: StringName, amount: float) -> Dictionary:
	return Economy.can_buy(self, resource_id, amount)


## Buys `amount` of copper / tin (cedar once flags.cedar_route_open) for silver at the quay
## bazaar: dear and never more than market_stock(). Needs an operational River Quay.
func buy_resource(resource_id: StringName, amount: float) -> bool:
	return Economy.buy(self, resource_id, amount)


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
		"dry_reason": Advice.canal_dry_reason(self, x, y),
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
		"day": day, "resources": res, "population": population, "peak_population": peak_population,
		"devotion": devotion, "unrest": unrest, "river_level": river_level,
		"outcome": String(outcome),
		"grid": grid.to_dict(), "buildings": blds, "next_building_id": next_building_id,
		"flags": _json_safe(flags), "chronicle": chronicle, "modifier_sources": _json_safe(mods),
		"story_enabled": story_enabled,
		"workforce": {
			"job_priority": job_priority.duplicate(),
			"assigned": workers_assigned, "builders": builders_active,
		},
		"economy": {
			"hunger": hunger, "starving": starving, "festival_level": festival_level,
			"growth_acc": growth_acc, "death_acc": death_acc,
			"rates": rates.duplicate(), "produced": day_produced.duplicate(), "consumed": day_consumed.duplicate(),
			"lost": day_lost.duplicate(), "famine_memory": famine_memory, "want_memory": want_memory,
			"bazaar_stock": bazaar_stock.duplicate(),
		},
		"upkeep": {"disrepair": disrepair, "canal_disrepair": canal_disrepair, "army_unpaid_days": army_unpaid_days},
		"civic": {"unrest_ultimatum_days": unrest_ultimatum_days, "strike_active": strike_active},
		"hydro": {"level": hydro_level, "flow_add": hydro_flow_add, "max_elevation": hydro_max_elevation},
		"notice_days": notice_days.duplicate(),
		"narrative": narrative.to_dict(), "decrees": decrees.to_dict(),
		"techs": techs.to_dict(), "timeline": timeline.to_dict(),
		"military": military.to_dict(), "region": region.to_dict(),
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
	peak_population = maxi(population, int(data.get("peak_population", population)))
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
	chronicle = []
	for entry: Dictionary in data.get("chronicle", []):
		var line := entry.duplicate()
		line["day"] = int(line.get("day", 0))  # JSON turns ints into floats
		chronicle.append(line)
	modifier_sources.clear()
	var mods: Dictionary = data.get("modifier_sources", {})
	for source_id in mods:
		modifier_sources[StringName(source_id)] = mods[source_id]
	_create_subsystems()
	narrative.from_dict(data.get("narrative", {}))
	decrees.from_dict(data.get("decrees", {}))
	techs.from_dict(data.get("techs", {}))
	timeline.from_dict(data.get("timeline", {}))
	military.from_dict(data.get("military", {}))
	region.from_dict(data.get("region", {}))
	story_enabled = bool(data.get("story_enabled", true))
	var work: Dictionary = data.get("workforce", {})
	job_priority = {}
	var priorities: Dictionary = work.get("job_priority", {})
	for type in priorities:
		job_priority[String(type)] = int(priorities[type])
	workers_assigned = int(work.get("assigned", 0))
	builders_active = int(work.get("builders", 0))
	var eco: Dictionary = data.get("economy", {})
	hunger = float(eco.get("hunger", 0.0))
	starving = bool(eco.get("starving", false))
	festival_level = float(eco.get("festival_level", 0.0))
	growth_acc = float(eco.get("growth_acc", 0.0))
	death_acc = float(eco.get("death_acc", 0.0))
	rates = eco.get("rates", {})
	day_produced = eco.get("produced", {})
	day_consumed = eco.get("consumed", {})
	day_lost = eco.get("lost", {})
	famine_memory = float(eco.get("famine_memory", 0.0))
	want_memory = float(eco.get("want_memory", 0.0))
	bazaar_stock = eco.get("bazaar_stock", {})
	var upkeep: Dictionary = data.get("upkeep", {})
	disrepair = float(upkeep.get("disrepair", 0.0))
	canal_disrepair = float(upkeep.get("canal_disrepair", 0.0))
	army_unpaid_days = int(upkeep.get("army_unpaid_days", 0))
	var civ: Dictionary = data.get("civic", {})
	unrest_ultimatum_days = int(civ.get("unrest_ultimatum_days", 0))
	strike_active = bool(civ.get("strike_active", false))
	var hydro: Dictionary = data.get("hydro", {})
	hydro_level = float(hydro.get("level", river_level))
	hydro_flow_add = float(hydro.get("flow_add", 0.0))
	hydro_max_elevation = int(hydro.get("max_elevation", 2))
	notice_days = {}
	var noted: Dictionary = data.get("notice_days", {})
	for key in noted:
		notice_days[String(key)] = int(noted[key])


## Copy of `value` that survives a JSON round trip unchanged: String keys, and whole numbers
## stored as floats (JSON parsing returns every number as a float).
static func _json_safe(value: Variant) -> Variant:
	match typeof(value):
		TYPE_INT:
			return float(value)
		TYPE_STRING_NAME:
			return String(value)
		TYPE_DICTIONARY:
			var out := {}
			for key in value:
				out[String(key)] = _json_safe(value[key])
			return out
		TYPE_ARRAY:
			var list: Array = []
			for item in value:
				list.append(_json_safe(item))
			return list
	return value


func _fail(reason: String) -> Dictionary:
	return {"ok": false, "reason": reason}
