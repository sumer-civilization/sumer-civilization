extends "res://tests/test_case.gd"
## Balance guard rails: an idle ruler is deposed in a few years while a competent start stays
## comfortable, refugees shun a starving city, salt ruins a field that is never rested, the
## bazaar stays a poor substitute for a voyage, and the advice the UI shows for unwise
## placements and dry canals. Thresholds are read from the data files; the campaign-length
## tables live in the harness (tests/visual/balance_run.gd).

const GameSim := preload("res://scripts/sim/game_sim.gd")
const BasinGrid := preload("res://scripts/sim/basin_grid.gd")
const BuildingInstance := preload("res://scripts/sim/building_instance.gd")
const ContentDB := preload("res://scripts/sim/content_db.gd")
const MapGenerator := preload("res://scripts/sim/map_generator.gd")
const Advice := preload("res://scripts/sim/economy_advice.gd")
const Town := preload("res://tests/test_economy_town.gd")
const Ruler := preload("res://tests/visual/balance_ruler.gd")

const NEIGHBORS: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
const DAYS_PER_YEAR := 360


func _sim(seed_value: int = 5) -> GameSim:
	var sim := GameSim.new()
	sim.new_campaign(seed_value)
	sim.story_enabled = false
	sim.modifier_sources.clear()
	sim.refresh_hydrology()
	return sim


func _bal(section: String) -> Dictionary:
	return ContentDB.table("balance")[section]


## Sets a block of ground to one elevation (test geometry) and returns its top-left tile.
func _level_block(sim: GameSim, x: int, y: int, w: int, h: int, elevation: int) -> Vector2i:
	for ty in range(y, y + h):
		for tx in range(x, x + w):
			sim.grid.elevation[BasinGrid.idx(tx, ty)] = elevation
	return Vector2i(x, y)


# --- Failing rulers --------------------------------------------------------------------------

func test_an_idle_ruler_is_deposed_within_a_few_years() -> void:
	for seed_value in [1, 2]:
		for map_id: StringName in [&"bend_of_uruk", &"marshes_of_eridu"]:
			var sim := GameSim.new()
			sim.new_campaign(seed_value, &"enki", map_id)
			var ruler := Ruler.new(sim)
			ruler.skill = &"idle"
			var first_hunger := 0
			var limit := 6 * DAYS_PER_YEAR
			while sim.outcome == &"" and sim.day < limit:
				ruler.play_day()
				if first_hunger == 0 and sim.hunger > 0.0:
					first_hunger = sim.day
			var years := float(sim.day) / DAYS_PER_YEAR
			var label := "seed %d %s" % [seed_value, map_id]
			check(sim.outcome == &"defeat_unrest" or sim.outcome == &"defeat_famine", "%s: the reign ends (%s)" % [label, sim.outcome])
			check(years >= 1.5, "%s: not before the player could react (year %.1f)" % [label, years])
			check(years <= 5.5, "%s: within roughly 3-5 years (year %.1f)" % [label, years])
			check(first_hunger > 180, "%s: the starting stores last the first seasons (hunger on day %d)" % [label, first_hunger])


func test_a_competent_start_is_forgiving() -> void:
	var sim := GameSim.new()
	sim.new_campaign(4)
	var town := Town.new(sim)
	var hungry := 0
	var worst_unrest := 0.0
	for i in 3 * DAYS_PER_YEAR:
		town.play_day()
		if sim.hunger > 0.0:
			hungry += 1
		worst_unrest = maxf(worst_unrest, sim.unrest)
	check_eq(sim.outcome, &"", "still ruling after three years")
	check_eq(hungry, 0, "nobody went hungry")
	check_near(sim.famine_memory, 0.0)
	check(worst_unrest < float(_bal("civic")["strike_threshold"]), "never near a strike (worst unrest %.0f)" % worst_unrest)
	check(sim.population > int(_bal("start")["population"]), "the town grew (%d)" % sim.population)
	check(sim.disrepair < 0.05 and sim.canal_disrepair < 0.05, "upkeep is affordable early")


func test_refugees_shun_a_city_known_for_famine() -> void:
	var pop_bal := _bal("population")
	check(float(pop_bal["refugees_per_day"][0]) > 0.0, "refugees come in Act I")
	var gains: Array[int] = []
	for famine in [false, true]:
		var sim := _sim()
		var start := MapGenerator.start_tile(sim.grid)
		for i in 4:
			var spot := sim.find_build_spot(&"house", start, 40, 0, true, true)
			if spot.x >= 0:
				sim.spawn_building(&"house", spot.x, spot.y, 0, true)
		var before := sim.population
		check(sim.housing_capacity() >= before + 10, "room to grow")
		for i in 120:
			sim.resources[&"barley"] = 500.0
			if famine:
				sim.famine_memory = float(pop_bal["famine_memory_cap"])
			sim.step_day()
		gains.append(sim.population - before)
	var births := int(ceilf(float(_bal("start")["population"]) * float(pop_bal["birth_rate"]) * 120.0)) + 1
	check(gains[0] >= 3, "a fed city draws refugees (+%d)" % gains[0])
	check(gains[1] <= births, "a city that remembers famine grows by births only (+%d)" % gains[1])
	check(gains[1] < gains[0])

	# The memory fades: a season of plenty per `famine_memory_decay`.
	var sim := _sim()
	sim.famine_memory = 10.0
	sim.resources[&"barley"] = 500.0
	sim.step_day()
	check_near(sim.famine_memory, 10.0 - float(pop_bal["famine_memory_decay"]), 0.0001)
	var seen := false
	for factor: Dictionary in sim.civic_factors():
		seen = seen or String(factor["label"]).contains("famine is not forgotten")
	check(seen, "the famine is a civic factor while it is remembered")


func test_unclamped_targets_let_misery_pile_up() -> void:
	var sim := _sim()
	sim.famine_memory = float(_bal("population")["famine_memory_cap"])
	sim.want_memory = float(_bal("population")["want_memory_cap"])
	sim.resources[&"barley"] = 0.0
	var raw: Dictionary = sim.Civic.raw_targets(sim)
	var shown: Dictionary = sim.civic_targets()
	check(float(raw["unrest"]) > 100.0, "the raw unrest target exceeds 100 (%.0f)" % float(raw["unrest"]))
	check_near(float(shown["unrest"]), 100.0, 0.0001, "the displayed target is clamped")
	check(float(shown["devotion"]) >= 0.0)


func test_no_crowd_gathers_once_the_deluge_covers_the_terraces() -> void:
	var limit := int(_bal("civic")["ultimatum_days"])
	var crest := float(_bal("warnings")["ziggurat_min_elevation"]) - 1.0
	var flag := "event_" + String(_bal("ark")["launch_event"])
	# An ordinary flood, or the Deluge still below the terraces, does not stay the mob.
	for case: Array in [[crest, false], [crest - 0.5, true]]:
		var sim := _sim()
		sim.grid.flood_level = float(case[0])
		if case[1]:
			sim.flags[flag] = true
		sim.unrest = 100.0
		sim.unrest_ultimatum_days = limit - 1
		sim.Civic.check_defeat(sim)
		check_eq(sim.outcome, &"defeat_unrest", "deposed (level %.1f, deluge %s)" % [case[0], case[1]])
	var last := _sim()
	last.flags[flag] = true
	last.grid.flood_level = crest
	last.unrest = 100.0
	last.unrest_ultimatum_days = limit - 1
	last.Civic.check_defeat(last)
	check_eq(last.outcome, &"", "the flood decides the ending in its last phase")
	check_eq(last.unrest_ultimatum_days, 0)
	last.population = 0
	last.Civic.check_defeat(last)
	check_eq(last.outcome, &"defeat_famine", "an empty city is still lost")


# --- Salt ------------------------------------------------------------------------------------

func test_a_field_that_is_never_rested_is_ruined_in_time() -> void:
	var farming := _bal("farming")
	var ruined := float(farming["salt_ruined"])
	var warning := float(farming["salt_warning"])
	check(warning < ruined and ruined <= 0.5, "warning before ruin")
	check(float(farming["ruined_yield_mult"]) <= 0.5, "ruin costs at least half the harvest")
	check(float(farming["mode_mult"]["1"]) > float(farming["mode_mult"]["2"]), "Intensive is the best choice on fresh soil")
	# Rates live in hydrology.gd: Intensive +0.025 / year on wet soil, Balanced +0.010, Fallow -0.080.
	var sim := _sim()
	var farm := _terrace(sim)
	if farm == null:
		check(false, "room for a terrace")
		return
	sim.set_farm_mode(farm.id, BasinGrid.FarmMode.INTENSIVE)
	var fresh: float = sim.Economy.farm_yield(sim, farm)
	check(fresh > 0.0, "the starter terrace grows barley")
	var year_ruined := 0
	var year_warned := 0
	for year in range(1, 41):
		sim.grid.salinity = _salinate(sim, farm, BasinGrid.FarmMode.INTENSIVE)
		var mean: float = sim.Economy.mean_salinity(sim, farm)
		if year_warned == 0 and mean >= warning:
			year_warned = year
		if year_ruined == 0 and mean >= ruined:
			year_ruined = year
	check(year_warned >= 6 and year_warned <= 20, "the salt shows in Act I-II (year %d)" % year_warned)
	check(year_ruined >= 12 and year_ruined <= 32, "never-rested Intensive land is ruined by Act II-III (year %d)" % year_ruined)
	check(year_ruined > year_warned + 3, "years of warning before the ruin")
	check(sim.Economy.farm_yield(sim, farm) < fresh * 0.5, "the ruined field grows less than half")
	check_near(sim.Economy.salt_ruined_share(sim), 1.0, 0.0001, "the only terrace is ruined")
	var factor_unrest := 0.0
	for factor: Dictionary in sim.civic_factors():
		if factor["label"] == "Salt-ruined farmland":
			factor_unrest = float(factor["unrest"])
	check_near(factor_unrest, float(_bal("civic")["factors"]["salt"]["unrest"]), 0.0001, "the full salt factor applies")

	# Balanced with a Fallow year now and then holds the line for the whole campaign.
	var steady := _sim()
	var field := _terrace(steady)
	for year in range(1, 41):
		var mode: int = BasinGrid.FarmMode.FALLOW if year % 8 == 0 else BasinGrid.FarmMode.BALANCED
		steady.grid.salinity = _salinate(steady, field, mode)
	check(steady.Economy.mean_salinity(steady, field) < warning, "Balanced + occasional Fallow stays below the warning (%.2f)" % steady.Economy.mean_salinity(steady, field))


## The starter terrace, or a new one on the best irrigated ground near the start.
func _terrace(sim: GameSim) -> BuildingInstance:
	var existing: Array = sim.buildings_of_type(&"barley_terrace")
	if not existing.is_empty():
		return existing[0]
	var spot := sim.find_farm_spot(MapGenerator.start_tile(sim.grid), 30, true)
	if spot.x < 0:
		return null
	var b := sim.spawn_building(&"barley_terrace", spot.x, spot.y, 0, true)
	sim.reallocate_workforce()
	return b


## One year of salinization on the tiles of `farm` in `mode`, through the real hydrology step.
func _salinate(sim: GameSim, farm: BuildingInstance, mode: int) -> PackedFloat32Array:
	sim.set_farm_mode(farm.id, mode)
	for i in DAYS_PER_YEAR:
		sim.Hydrology.advance_salinity(sim.grid, 1.0 / DAYS_PER_YEAR, sim.mod(&"salinity_rate_mult"), sim.mod(&"drainage_salinity_mult"))
	return sim.grid.salinity


# --- The bazaar ------------------------------------------------------------------------------

func test_the_bazaar_is_dear_and_shallow() -> void:
	var trade := _bal("trade")
	var prices: Dictionary = trade["prices"]
	for id: String in prices:
		var stock := float(trade["bazaar_stock_max"][id])
		var yearly := float(trade["bazaar_restock_per_day"][id]) * DAYS_PER_YEAR
		check(stock <= 20.0, "%s: a pedlar's stock, not a cargo (%d)" % [id, int(stock)])
		check(yearly <= 30.0, "%s: a trickle per year (%.0f)" % [id, yearly])
	# A voyage must always be the better deal (data/region.json, when the region ships it).
	var file := FileAccess.open("res://data/region.json", FileAccess.READ)
	if file == null:
		return
	var region: Variant = JSON.parse_string(file.get_as_text())
	if not (region is Dictionary):
		return
	var compared := 0
	for destination: Variant in region.get("destinations", []):
		if not (destination is Dictionary):
			continue
		var good := String(destination.get("returns", ""))
		var cargo: Variant = destination.get("cargo", {})
		if not prices.has(good) or not (cargo is Dictionary) or not (cargo.get("silver") is Dictionary):
			continue
		var per_silver := float(cargo["silver"].get("yield", 0.0))
		if per_silver <= 0.0:
			continue
		compared += 1
		check(float(prices[good]) >= 1.5 / per_silver, "%s: bazaar %.1f silver each, voyage %.1f" % [good, float(prices[good]), 1.0 / per_silver])
	check(compared > 0 or region.get("destinations", []).is_empty(), "compared against the voyages")


# --- Placement cautions ----------------------------------------------------------------------

func test_placement_warnings() -> void:
	var sim := _sim()
	var need := int(_bal("warnings")["ziggurat_min_elevation"])
	check_eq(need, 3, "the Deluge spares elevation 3")
	check(Advice.deluge_year(float(need)) == 0, "the flood curve never tops elevation %d" % need)
	var years: Array[int] = []
	for level in need:
		years.append(Advice.deluge_year(float(level)))
		check(years[level] > 0, "elevation %d drowns" % level)
		if level > 0:
			check(years[level] >= years[level - 1], "higher ground drowns later")
	check(years[0] >= 33, "the Deluge belongs to Act IV (year %d)" % years[0])

	var low := _level_block(sim, 2, 2, 6, 6, need - 1)
	var high := _level_block(sim, 10, 2, 6, 6, need)
	check_eq(sim.placement_warning(&"ziggurat", low.x, low.y),
			"The Deluge will drown a ziggurat this low. Build on a high mound (elevation %d+)." % need)
	check_eq(sim.placement_warning(&"ziggurat", high.x, high.y), "", "a high mound is sound")
	# One low corner is enough to drown it.
	sim.grid.elevation[BasinGrid.idx(high.x + 5, high.y + 5)] = 0
	check(sim.placement_warning(&"ziggurat", high.x, high.y) != "")
	sim.grid.elevation[BasinGrid.idx(high.x + 5, high.y + 5)] = need

	var limit := int(_bal("warnings")["low_ground_elevation"])
	for type: StringName in [&"house", &"reed_yard", &"kiln", &"granary"]:
		var marsh := _level_block(sim, 2, 10, 4, 4, 0)
		var text := sim.placement_warning(type, marsh.x, marsh.y)
		check(text.contains("year %d" % years[0]) and text.contains("Marsh"), "%s on marsh ground: %s" % [type, text])
		_level_block(sim, 2, 10, 4, 4, limit)
		text = sim.placement_warning(type, marsh.x, marsh.y)
		check(text.contains("year %d" % years[limit]), "%s on low ground: %s" % [type, text])
		_level_block(sim, 2, 10, 4, 4, limit + 1)
		check_eq(sim.placement_warning(type, marsh.x, marsh.y), "", "%s on the terraces needs no caution" % type)
	# Once the Deluge is foretold, every terrace it will reach gets a caution.
	_level_block(sim, 2, 10, 4, 4, need - 1)
	sim.flags["deluge_warned"] = true
	var foretold := sim.placement_warning(&"granary", 2, 10)
	check(foretold.contains("year %d" % years[need - 1]) and foretold.contains("elevation %d+" % need), "foretold: %s" % foretold)
	_level_block(sim, 2, 10, 4, 4, need)
	check_eq(sim.placement_warning(&"granary", 2, 10), "", "the high mound stays dry")
	sim.flags.erase("deluge_warned")
	_level_block(sim, 2, 10, 4, 4, 0)
	check_eq(sim.placement_warning(&"rampart", 2, 10), "", "walls belong on low ground")
	check_eq(sim.placement_warning(&"house", -3, 10), "", "outside the basin")
	check_eq(sim.placement_warning(&"no_such_building", 2, 10), "")
	check(sim.can_place(&"house", 2, 10)["ok"] or sim.can_place(&"house", 2, 10)["reason"] != sim.placement_warning(&"house", 2, 10),
			"a warning never blocks the placement")

	# Salty soil under a new terrace.
	var farming := _bal("farming")
	var plot := _level_block(sim, 20, 2, 4, 4, 2)
	check_eq(sim.placement_warning(&"barley_terrace", plot.x, plot.y), "")
	for ty in range(plot.y, plot.y + 4):
		for tx in range(plot.x, plot.x + 4):
			sim.grid.salinity[BasinGrid.idx(tx, ty)] = float(farming["salt_warning"]) + 0.01
	check(sim.placement_warning(&"barley_terrace", plot.x, plot.y).contains("salty"))
	for ty in range(plot.y, plot.y + 4):
		for tx in range(plot.x, plot.x + 4):
			sim.grid.salinity[BasinGrid.idx(tx, ty)] = float(farming["salt_ruined"]) + 0.01
	check(sim.placement_warning(&"barley_terrace", plot.x, plot.y).contains("ruined"))

	# The Great Barge: every slip height has its own trade-off, and says so with a year.
	var texts := {}
	for level in 3:
		var slip := _level_block(sim, 30, 2, 6, 3, level)
		texts[level] = sim.placement_warning(&"great_barge", slip.x, slip.y)
	check(String(texts[0]).contains("low slip") and String(texts[0]).contains("year %d" % years[0]), texts[0])
	check(String(texts[2]).contains("high slip"), texts[2])
	check(texts[1] != texts[0] and texts[1] != texts[2], "the middle slip differs: %s" % texts[1])


# --- Dry canals ------------------------------------------------------------------------------

## A straight run of five tiles from the bank inland, levelled to elevation 1: [bank, ..., end].
func _canal_run(sim: GameSim) -> Array[Vector2i]:
	for y in range(6, BasinGrid.SIZE - 6):
		for x in range(6, BasinGrid.SIZE - 6):
			if sim.grid.is_river(x, y) or sim.grid.building_at(x, y) != 0:
				continue
			for d in NEIGHBORS:
				if not sim.grid.is_river(x - d.x, y - d.y):
					continue
				var run: Array[Vector2i] = []
				for k in 5:
					var t := Vector2i(x + d.x * k, y + d.y * k)
					var clear := not sim.grid.is_channel(t.x, t.y) and sim.grid.building_at(t.x, t.y) == 0
					# Only the bank tile may touch the river; nothing may touch another canal.
					for n in NEIGHBORS:
						var other := t + n
						if sim.grid.is_river(other.x, other.y) and k > 0:
							clear = false
						if sim.grid.is_channel(other.x, other.y) and not sim.grid.is_river(other.x, other.y):
							clear = false
					if not clear:
						break
					run.append(t)
				if run.size() == 5:
					for t in run:
						sim.grid.elevation[BasinGrid.idx(t.x, t.y)] = 1
					return run
	return []


func _set_canal(sim: GameSim, tiles: Array[Vector2i], kind: int = BasinGrid.Canal.CANAL) -> void:
	for t in tiles:
		sim.grid.canal[BasinGrid.idx(t.x, t.y)] = kind
	sim.refresh_hydrology()


func test_canal_dry_reasons() -> void:
	var sim := _sim()
	var run := _canal_run(sim)
	check_eq(run.size(), 5, "a straight canal run from the bank")
	if run.size() < 5:
		return
	check_eq(sim.canal_dry_reason(run[0].x, run[0].y), "", "not a canal yet")
	check_eq(sim.canal_dry_reason(-1, 0), "", "outside the basin")
	_set_canal(sim, run)
	for t in run:
		check(sim.grid.water_flow[BasinGrid.idx(t.x, t.y)] > 0, "the level canal runs wet")
		check_eq(sim.canal_dry_reason(t.x, t.y), "")
		check_eq(sim.tile_info(t.x, t.y)["dry_reason"], "")

	# A closed gate, and the stretch behind it.
	_set_canal(sim, [run[2]], BasinGrid.Canal.SLUICE_CLOSED)
	check_eq(sim.canal_dry_reason(run[1].x, run[1].y), "", "wet up to the gate")
	check_eq(sim.canal_dry_reason(run[2].x, run[2].y), "This sluice gate is closed.")
	check_eq(sim.canal_dry_reason(run[3].x, run[3].y), "Closed sluice upstream.")
	check_eq(sim.canal_dry_reason(run[4].x, run[4].y), "Closed sluice upstream.")
	check_eq(sim.tile_info(run[4].x, run[4].y)["dry_reason"], "Closed sluice upstream.", "tile_info carries the reason")
	_set_canal(sim, [run[2]], BasinGrid.Canal.SLUICE_OPEN)
	check_eq(sim.canal_dry_reason(run[4].x, run[4].y), "", "the open gate lets the water through")

	# Water never climbs.
	for t in [run[3], run[4]]:
		sim.grid.elevation[BasinGrid.idx(t.x, t.y)] = 3
	sim.refresh_hydrology()
	var climb := "Water cannot climb: this stretch is higher than the canal feeding it."
	check_eq(sim.canal_dry_reason(run[3].x, run[3].y), climb)
	check_eq(sim.canal_dry_reason(run[4].x, run[4].y), climb)
	check_eq(sim.canal_dry_reason(run[2].x, run[2].y), "", "the low stretch stays wet")
	# ...not even from the river when the bank is above the reach of the intake.
	sim.grid.elevation[BasinGrid.idx(run[0].x, run[0].y)] = sim.max_canal_elevation() + 1
	sim.refresh_hydrology()
	check_eq(sim.canal_dry_reason(run[0].x, run[0].y), climb, "an intake above the river's reach")
	check_eq(sim.canal_dry_reason(run[1].x, run[1].y), climb, "and everything behind it")
	for t in run:
		sim.grid.elevation[BasinGrid.idx(t.x, t.y)] = 1

	# A canal that touches nothing.
	_set_canal(sim, [run[1]], BasinGrid.Canal.NONE)
	check_eq(sim.canal_dry_reason(run[0].x, run[0].y), "", "the intake is still wet")
	for t in [run[2], run[3], run[4]]:
		check_eq(sim.canal_dry_reason(t.x, t.y), "Not connected to the river or a wet canal.")
	_set_canal(sim, [run[1]])

	# Drought so deep that the river itself gives nothing.
	sim.set_modifier_source(&"test_drought", {"river_flow_add": -1000.0})
	sim.refresh_hydrology()
	if sim.grid.water_flow[BasinGrid.idx(run[0].x, run[0].y)] == 0:
		check_eq(sim.canal_dry_reason(run[0].x, run[0].y), "The river is too low.")
		check_eq(sim.canal_dry_reason(run[4].x, run[4].y), "The river is too low.")
	else:
		check(sim.canal_dry_reason(run[0].x, run[0].y) == "", "hydrology keeps a trickle in the river")
