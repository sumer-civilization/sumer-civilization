extends RefCounted
## Player-facing explanations: cautions for placements that are legal but unwise, and why a
## dug canal stays dry. Static functions operating on a GameSim (`sim` is typed loosely).

const BasinGrid := preload("res://scripts/sim/basin_grid.gd")
const BuildingInstance := preload("res://scripts/sim/building_instance.gd")
const ContentDB := preload("res://scripts/sim/content_db.gd")
const Hydrology := preload("res://scripts/sim/hydrology.gd")
const CampaignTimeline := preload("res://scripts/sim/campaign_timeline.gd")

const NEIGHBORS: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
const DELUGE := &"great_deluge"
const DAYS_PER_YEAR := 360


# --- The Deluge ----------------------------------------------------------------------------

## Campaign day on which the Deluge first stands above `level` (elevation units); 0 when it
## never climbs that high. Read from the flood curve in data/events.json.
static func deluge_day(level: float) -> int:
	var def := CampaignTimeline.event_def(DELUGE)
	var points: Array = def.get("flood_curve", [])
	if points.is_empty():
		return 0
	var start: Dictionary = def.get("start", {})
	var first_year: Variant = start.get("year", 1)
	var first_doy: Variant = start.get("day_of_year", 0)
	var start_day := (int(first_year[0] if first_year is Array else first_year) - 1) * DAYS_PER_YEAR \
			+ int(first_doy[0] if first_doy is Array else first_doy)
	var previous: Dictionary = points[0]
	if float(previous["level"]) > level:
		return maxi(1, start_day + int(previous["day"]))
	for i in range(1, points.size()):
		var point: Dictionary = points[i]
		if float(point["level"]) > level:
			var span := float(point["level"]) - float(previous["level"])
			var t := 1.0 if span <= 0.0 else (level - float(previous["level"])) / span
			var day := lerpf(float(previous["day"]), float(point["day"]), t)
			return maxi(1, start_day + int(ceilf(day)))
		previous = point
	return 0


## Campaign year (1-based) of deluge_day(); 0 when the water never climbs above `level`.
static func deluge_year(level: float) -> int:
	var day := deluge_day(level)
	return 0 if day <= 0 else day / DAYS_PER_YEAR + 1


# --- Placement cautions --------------------------------------------------------------------

## "" when the site is sound; otherwise one sentence of advice. Never blocks the placement.
static func placement_warning(sim, type: StringName, x: int, y: int, rot: int = 0) -> String:
	var def := ContentDB.building(type)
	if def.is_empty():
		return ""
	var size := BuildingInstance.rotated_footprint(def, rot)
	if x < 0 or y < 0 or x + size.x > BasinGrid.SIZE or y + size.y > BasinGrid.SIZE:
		return ""
	var grid: BasinGrid = sim.grid
	var lowest := BasinGrid.MAX_ELEVATION
	var salt := 0.0
	for ty in range(y, y + size.y):
		for tx in range(x, x + size.x):
			lowest = mini(lowest, grid.elevation_at(tx, ty))
			salt += grid.salinity[BasinGrid.idx(tx, ty)]
	var limits: Dictionary = sim.balance.get("warnings", {})
	if type == &"ziggurat":
		var need := int(limits.get("ziggurat_min_elevation", 3))
		if lowest < need:
			return "The Deluge will drown a ziggurat this low. Build on a high mound (elevation %d+)." % need
		return ""
	var drowns := deluge_year(float(lowest))
	if def.get("floats", false):
		var ark: Dictionary = sim.balance.get("ark", {})
		var floats := deluge_year(float(lowest) - float(ark.get("float_freeboard", 0.0)) - 0.0001)
		var last := CampaignTimeline.campaign_years()
		# A slip the water covers within a year of the first rise leaves no time to finish.
		var begins := deluge_day(-1000.0)
		var covered := deluge_day(float(lowest))
		if covered > 0 and begins > 0 and covered - begins < DAYS_PER_YEAR:
			return "The water takes this low slip as soon as the Deluge begins (year %d): the hull must be finished before then. A slip one terrace higher gives the shipwrights more time." % drowns
		if floats >= last:
			return "A high slip: the water only lifts the barge in the last months of the Deluge (year %d). A slip one terrace lower can be launched sooner." % floats
		if drowns > 0:
			return "The Deluge lifts a finished barge from this slip in year %d; an unfinished hull is lost when the slip floods in year %d." % [floats, drowns]
		return ""
	if def.has("farm"):
		var mean := salt / float(size.x * size.y)
		if mean >= float(sim.balance["farming"]["salt_ruined"]):
			return "This soil is ruined by salt: it grows less than half a harvest until it is rested with Fallow Flush."
		if mean >= float(sim.balance["farming"]["salt_warning"]):
			return "This soil is already salty: expect a thinner harvest."
	if def.get("category", "") == "defense":
		return ""
	if drowns > 0 and lowest <= int(limits.get("low_ground_elevation", 1)):
		var what := String(def.get("name", "building"))
		if lowest <= 0:
			return "Marsh ground floods first: the Deluge drowns this %s in year %d." % [what, drowns]
		return "Low ground: the Deluge drowns this %s in year %d. The high terraces last longer." % [what, drowns]
	# Once the Deluge is foretold every site it will reach gets a caution (stores, homes and
	# workshops belong on the high mounds by then).
	if drowns > 0 and sim.flags.get("deluge_warned", false):
		var safe := int(limits.get("ziggurat_min_elevation", 3))
		return "The Deluge reaches this terrace in year %d. Only the high mounds (elevation %d+) stay dry." % [drowns, safe]
	return ""


# --- Dry canals ----------------------------------------------------------------------------

## Why the canal tile at (x, y) has no water: "" when it is wet or not a canal.
static func canal_dry_reason(sim, x: int, y: int) -> String:
	if not BasinGrid.in_bounds(x, y):
		return ""
	var grid: BasinGrid = sim.grid
	var here := BasinGrid.idx(x, y)
	if grid.canal[here] == BasinGrid.Canal.NONE or grid.water_flow[here] > 0:
		return ""
	if grid.canal[here] == BasinGrid.Canal.SLUICE_CLOSED:
		return "This sluice gate is closed."
	if Hydrology.river_source_flow(sim.river_level, sim.mod(&"river_flow_add")) <= 0:
		return "The river is too low."
	# The dry stretch this tile belongs to (closed sluices included).
	var stretch := {here: true}
	var queue: Array[int] = [here]
	var river_head: int = sim.max_canal_elevation()
	var fed := {}          # tiles of the stretch that a wet neighbour could fill if no gate were shut
	var touches_water := false
	while not queue.is_empty():
		var i: int = queue.pop_back()
		var tx := i % BasinGrid.SIZE
		var ty := i / BasinGrid.SIZE
		for n in NEIGHBORS:
			var nx := tx + n.x
			var ny := ty + n.y
			if not BasinGrid.in_bounds(nx, ny):
				continue
			var j := BasinGrid.idx(nx, ny)
			var wet_river := grid.river[j] != 0
			var wet_canal := grid.canal[j] != BasinGrid.Canal.NONE and grid.water_flow[j] > 0
			if wet_river or wet_canal:
				touches_water = true
				var head := river_head if wet_river else int(grid.elevation[j])
				if int(grid.elevation[i]) <= head:
					fed[i] = true
			elif grid.canal[j] != BasinGrid.Canal.NONE and not stretch.has(j):
				stretch[j] = true
				queue.append(j)
	if not touches_water:
		return "Not connected to the river or a wet canal."
	# Let the water run through the stretch as if every gate stood open.
	var reached := fed.duplicate()
	queue.assign(fed.keys())
	while not queue.is_empty():
		var i: int = queue.pop_back()
		if i == here:
			break
		var tx := i % BasinGrid.SIZE
		var ty := i / BasinGrid.SIZE
		for n in NEIGHBORS:
			if not BasinGrid.in_bounds(tx + n.x, ty + n.y):
				continue
			var j := BasinGrid.idx(tx + n.x, ty + n.y)
			if stretch.has(j) and not reached.has(j) and grid.elevation[j] <= grid.elevation[i]:
				reached[j] = true
				queue.append(j)
	if reached.has(here):
		return "Closed sluice upstream."
	return "Water cannot climb: this stretch is higher than the canal feeding it."
