extends "res://tests/test_case.gd"
## Economy, workforce and construction. Scenario tests look for suitable tiles through the
## public GameSim API instead of assuming a map layout.

const GameSim := preload("res://scripts/sim/game_sim.gd")
const BasinGrid := preload("res://scripts/sim/basin_grid.gd")
const BuildingInstance := preload("res://scripts/sim/building_instance.gd")
const MapGenerator := preload("res://scripts/sim/map_generator.gd")
const ContentDB := preload("res://scripts/sim/content_db.gd")
const Town := preload("res://tests/test_economy_town.gd")

const NEIGHBORS: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]


# --- Helpers -------------------------------------------------------------------------------

## A campaign with the story subsystems switched off and no modifiers: the bare economy.
## Storage limits, spoilage and upkeep are switched off as well so a test can stock any
## amount and watch one mechanic at a time (tests/test_economy_storage.gd covers those).
func _bare_sim(seed_value: int = 7) -> GameSim:
	var sim := GameSim.new()
	sim.new_campaign(seed_value)
	sim.story_enabled = false
	sim.modifier_sources.clear()
	sim.refresh_hydrology()
	sim.balance = sim.balance.duplicate(true)  # never edit the shared ContentDB table
	sim.balance["storage"]["base"] = {}
	sim.balance["storage"]["barley_spoilage_per_year"] = 0.0
	sim.balance["upkeep"]["building_share_per_year"] = 0.0
	sim.balance["upkeep"]["canal_bitumen_per_tile_year"] = 0.0
	sim.balance["upkeep"]["sluice_bitumen_per_year"] = 0.0
	return sim


# Tuning numbers come from the data files so a rebalance does not break the tests.
func _def(type: StringName) -> Dictionary:
	return ContentDB.building(type)


func _cost(type: StringName, id: String = "mudbrick") -> float:
	return float(_def(type)["cost"].get(id, 0.0))


func _rate(type: StringName, id: String) -> float:
	return float(_def(type)["produces"][id])


func _level(type: StringName, level: int) -> Dictionary:
	return _def(type)["levels"][level - 1]


func _bal(section: String) -> Dictionary:
	return ContentDB.table("balance")[section]


func _start(sim: GameSim) -> Vector2i:
	return MapGenerator.start_tile(sim.grid)


## Spawns a finished building of `type` on the nearest valid site (no cost). null if none.
func _spawn(sim: GameSim, type: StringName, dry_only: bool = false) -> BuildingInstance:
	var spot := sim.find_build_spot(type, _start(sim), 64, 0, true, dry_only)
	if spot.x < 0 and dry_only:
		spot = sim.find_build_spot(type, _start(sim), 64, 0, true)
	if spot.x < 0:
		return null
	var b := sim.spawn_building(type, spot.x, spot.y, 0, true)
	sim.reallocate_workforce()
	return b


func _remove_all(sim: GameSim, type: StringName) -> void:
	for b: BuildingInstance in sim.buildings_of_type(type):
		sim.demolish(b.id)


func _stock(sim: GameSim, amounts: Dictionary) -> void:
	for id in amounts:
		sim.resources[StringName(id)] = float(amounts[id])


func _produced(sim: GameSim, id: String) -> float:
	return float(sim.production_report()[id]["produced"])


func _consumed(sim: GameSim, id: String) -> float:
	return float(sim.production_report()[id]["consumed"])


## A land tile next to the river where a canal may be dug, Vector2i(-1, -1) if none.
func _canal_site(sim: GameSim) -> Vector2i:
	_stock(sim, {"mudbrick": 500, "bitumen": 100})
	var start := _start(sim)
	var best := Vector2i(-1, -1)
	var best_d := 1 << 30
	for y in BasinGrid.SIZE:
		for x in BasinGrid.SIZE:
			if not sim.can_dig_canal(x, y)["ok"]:
				continue
			var by_river := false
			for n in NEIGHBORS:
				if BasinGrid.in_bounds(x + n.x, y + n.y) and sim.grid.is_river(x + n.x, y + n.y):
					by_river = true
			var d := absi(x - start.x) + absi(y - start.y)
			if by_river and d < best_d:
				best_d = d
				best = Vector2i(x, y)
	return best


# --- Starting state ------------------------------------------------------------------------

func test_starter_settlement() -> void:
	for map_id: StringName in MapGenerator.MAP_IDS:
		for seed_value in [1, 2, 3]:
			var sim := GameSim.new()
			sim.new_campaign(seed_value, &"enki", map_id)
			check(sim.population > 0, "citizens on %s" % map_id)
			check(sim.resource(&"barley") > 0.0, "barley on %s" % map_id)
			for b: BuildingInstance in sim.buildings.values():
				check(b.is_built(), "starter buildings are finished")
				var r := b.rect(b.definition())
				check_eq(sim.grid.building_at(r.position.x, r.position.y), b.id, "stamped on the grid")
			check(sim.workforce_assigned() + sim.workforce_builders() + sim.workforce_idle() == sim.workforce_total(), "workforce adds up")
	var sim := _bare_sim()
	check(sim.buildings_of_type(&"house").size() >= 1, "the default map has room for huts")
	check(sim.housing_capacity() >= sim.population, "everyone is housed at the start")
	check(sim.food_days() > 90.0, "a season of barley in store")


func test_do_nothing_leads_to_famine_within_about_two_years() -> void:
	var sim := _bare_sim()
	var famine_day := -1
	for i in GameSim.DAYS_PER_YEAR * 4:
		sim.step_day()
		if sim.starving:
			famine_day = sim.day
			break
	print("    idle town: famine on day %d (year %.1f)" % [famine_day, famine_day / 360.0])
	check(famine_day > 0, "an idle ruler runs out of barley")
	check(famine_day >= 240, "but not within the first months (day %d)" % famine_day)
	check(famine_day <= GameSim.DAYS_PER_YEAR * 3, "and within about two years (day %d)" % famine_day)


# --- Farming -------------------------------------------------------------------------------

func test_barley_formula_hand_computed() -> void:
	var sim := _bare_sim()
	_remove_all(sim, &"barley_terrace")
	var farm := _spawn(sim, &"barley_terrace")
	check(farm != null, "an irrigated site exists")
	if farm == null:
		return
	check_eq(farm.workers, 4, "terrace fully staffed")
	var r := farm.rect(farm.definition())
	# Synthetic soil: moisture 50, salinity 0.25 on all nine tiles.
	for ty in range(r.position.y, r.end.y):
		for tx in range(r.position.x, r.end.x):
			sim.grid.moisture[BasinGrid.idx(tx, ty)] = 50
			sim.grid.salinity[BasinGrid.idx(tx, ty)] = 0.25
	# 9 tiles * base_yield * (0.4 + 0.6 * 0.5) * (1 - 0.65 * 0.25^1.5) = 9 * base * 0.7 * 0.91875
	# (0.92610 for the GDD base yield of 0.16)
	var base := float(_def(&"barley_terrace")["farm"]["base_yield"])
	var balanced := 9.0 * base * 0.7 * 0.91875
	check_near(float(sim.building_report(farm.id)["produces"]["barley"]), balanced, 0.00001, "balanced")
	sim.set_farm_mode(farm.id, BasinGrid.FarmMode.INTENSIVE)
	check_near(float(sim.building_report(farm.id)["produces"]["barley"]), balanced * 1.3, 0.00001, "intensive")
	check_eq(sim.grid.farm_mode[BasinGrid.idx(r.position.x, r.position.y)], BasinGrid.FarmMode.INTENSIVE, "mode stamped")
	sim.set_farm_mode(farm.id, BasinGrid.FarmMode.FALLOW)
	check_near(float(sim.building_report(farm.id)["produces"]["barley"]), 0.0, 0.00001, "fallow")
	sim.set_farm_mode(farm.id, BasinGrid.FarmMode.BALANCED)
	sim.set_modifier_source(&"test", {"barley_yield_mult": 1.35})
	check_near(float(sim.building_report(farm.id)["produces"]["barley"]), balanced * 1.35, 0.00001, "yield modifier")
	sim.remove_modifier_source(&"test")
	# A tile no water reaches grows nothing: 8 tiles left.
	sim.grid.moisture[BasinGrid.idx(r.position.x, r.position.y)] = 0
	check_near(float(sim.building_report(farm.id)["produces"]["barley"]), balanced * 8.0 / 9.0, 0.00001, "dry tile")


func test_barley_production_matches_grid_after_a_day() -> void:
	var sim := _bare_sim()
	_remove_all(sim, &"barley_terrace")
	var farm := _spawn(sim, &"barley_terrace")
	if farm == null:
		check(false, "an irrigated site exists")
		return
	sim.step_day()
	var base := float(_def(&"barley_terrace")["farm"]["base_yield"])
	var r := farm.rect(farm.definition())
	var expected := 0.0
	for ty in range(r.position.y, r.end.y):
		for tx in range(r.position.x, r.end.x):
			var i := BasinGrid.idx(tx, ty)
			var f := float(sim.grid.moisture[i])
			var s: float = sim.grid.salinity[i]
			if f > 0.0:
				expected += base * 1.0 * (0.4 + 0.6 * f / 100.0) * (1.0 - 0.65 * pow(s, 1.5))
	check(expected > 0.0, "the terrace is watered")
	check_near(_produced(sim, "barley"), expected, 0.0001, "barley harvested in one day")
	var eaten := float(sim.population) * float(_bal("population")["ration"])
	check_near(_consumed(sim, "barley"), eaten, 0.0001, "rations eaten")
	check_near(sim.resource_rate(&"barley"), expected - eaten, 0.0001, "rate starts at the first day's net")


func test_salinity_advances_and_warns() -> void:
	var sim := _bare_sim()
	var farm: BuildingInstance = null
	for b: BuildingInstance in sim.buildings_of_type(&"barley_terrace"):
		farm = b
	if farm == null:
		farm = _spawn(sim, &"barley_terrace")
	if farm == null:
		check(false, "an irrigated site exists")
		return
	var notices: Array = []
	sim.notice.connect(func(kind: StringName, text: String) -> void: notices.append([kind, text]))
	var r := farm.rect(farm.definition())
	for ty in range(r.position.y, r.end.y):
		for tx in range(r.position.x, r.end.x):
			sim.grid.salinity[BasinGrid.idx(tx, ty)] = 0.6
	check_near(sim.Economy.salt_ruined_share(sim), 1.0, 0.0001, "all farmland ruined")
	var salt_factor := false
	for factor: Dictionary in sim.civic_factors():
		if factor["label"] == "Salt-ruined farmland":
			salt_factor = float(factor["unrest"]) > 0.0 and float(factor["devotion"]) < 0.0
	check(salt_factor, "salt is a civic factor")
	_stock(sim, {"barley": 5000})
	for i in 20:
		sim.step_day()
	var warned := false
	for n: Array in notices:
		if String(n[1]).contains("ruined by salt"):
			warned = true
	check(warned, "salt ruin notice")
	# Ruined soil grows only a share of the formula's harvest.
	var ruined_mult := float(_bal("farming")["ruined_yield_mult"])
	var fresh := _bare_sim()
	var twin: BuildingInstance = fresh.buildings_of_type(&"barley_terrace")[0] if not fresh.buildings_of_type(&"barley_terrace").is_empty() else null
	if twin != null and twin.x == farm.x and twin.y == farm.y:
		var healthy: float = fresh.Economy.farm_yield(fresh, twin)
		var rr := twin.rect(twin.definition())
		for ty in range(rr.position.y, rr.end.y):
			for tx in range(rr.position.x, rr.end.x):
				fresh.grid.salinity[BasinGrid.idx(tx, ty)] = float(_bal("farming")["salt_ruined"])
		var s := float(_bal("farming")["salt_ruined"])
		check_near(fresh.Economy.farm_yield(fresh, twin), healthy * (1.0 - 0.65 * pow(s, 1.5)) * ruined_mult, 0.02,
				"ruined soil: formula x ruined_yield_mult")


# --- Workforce -----------------------------------------------------------------------------

func test_staffing_and_priorities() -> void:
	var sim := _bare_sim()
	_remove_all(sim, &"barley_terrace")
	var farm := _spawn(sim, &"barley_terrace")
	var kiln := _spawn(sim, &"kiln", true)
	var yard := _spawn(sim, &"reed_yard", true)
	check(farm != null and kiln != null and yard != null, "sites for farm, kiln and reed yard")
	if farm == null or kiln == null or yard == null:
		return
	sim.population = 12
	sim.reallocate_workforce()
	check_eq(sim.workforce_total(), 6, "half the citizens work")
	check_eq(sim.get_job_priority(&"barley_terrace"), 3, "food first by default")
	check_eq(sim.get_job_priority(&"kiln"), 2, "default priority")
	check_eq([farm.workers, kiln.workers, yard.workers], [4, 2, 0], "priority, then building id")
	check_eq(sim.workforce_assigned(), 6)
	check_eq(sim.workforce_idle(), 0)

	sim.set_job_priority(&"reed_yard", 3)
	check_eq([farm.workers, kiln.workers, yard.workers], [4, 0, 2], "raised priority jumps the queue")
	sim.set_job_priority(&"barley_terrace", 0)
	check_eq([farm.workers, kiln.workers, yard.workers], [0, 3, 3], "priority 0 closes the workplace")
	check_eq(sim.building_report(farm.id)["status"], "closed")
	sim.set_job_priority(&"barley_terrace", 3)
	sim.set_job_priority(&"reed_yard", 2)

	# Output scales with staffing: the kiln has 2 of 4 workers.
	_stock(sim, {"barley": 500})
	sim.step_day()
	check_eq(kiln.workers, 2)
	check_near(_produced(sim, "mudbrick"), _rate(&"kiln", "mudbrick") * 0.5, 0.0001, "half-staffed kiln")
	sim.population = 100
	sim.set_modifier_source(&"test", {"kiln_output_mult": 1.25, "bitumen_output_mult": 2.0})
	sim.step_day()
	check_eq([farm.workers, kiln.workers, yard.workers], [4, 4, 3], "everyone employed")
	check_near(_produced(sim, "mudbrick"), _rate(&"kiln", "mudbrick") * 1.25, 0.0001, "full kiln with modifier")
	check_near(_produced(sim, "bitumen"), _rate(&"reed_yard", "bitumen") * 2.0, 0.0001, "reed yard with modifier")
	check_eq(sim.workforce_idle(), 50 - 11, "the rest are idle")


func test_priority_survives_save() -> void:
	var sim := _bare_sim()
	sim.set_job_priority(&"kiln", 1)
	var restored := GameSim.new()
	restored.from_dict(JSON.parse_string(JSON.stringify(sim.to_dict())))
	check_eq(restored.get_job_priority(&"kiln"), 1)
	check_eq(restored.get_job_priority(&"barley_terrace"), 3)


# --- Construction --------------------------------------------------------------------------

func test_construction_timing() -> void:
	var sim := _bare_sim()
	_stock(sim, {"barley": 5000, "mudbrick": 500})
	sim.devotion = 50.0
	var changed: Array = []
	sim.building_changed.connect(func(b: BuildingInstance) -> void: changed.append(b.id))
	var spot := sim.find_build_spot(&"kiln", _start(sim), 64, 0, false, true)
	check(spot.x >= 0, "a kiln fits somewhere")
	var before := sim.resource(&"mudbrick")
	var days := int(_def(&"kiln")["build_days"])
	check_eq(sim.building_cost(&"kiln"), {"mudbrick": _cost(&"kiln")}, "cost for the UI")
	var id := sim.place_building(&"kiln", spot.x, spot.y)
	check(id > 0)
	var kiln := sim.building(id)
	check_near(sim.resource(&"mudbrick"), before - _cost(&"kiln"), 0.0001, "cost charged")
	check_near(kiln.progress, 0.0, 0.0001, "starts as a site")
	check(not kiln.is_operational(), "not operational while building")
	check_eq(kiln.builders, 4, "idle workers become builders at once")
	check_eq(sim.building_report(id)["status"], "under_construction")
	for i in days - 1:
		sim.step_day()
	check(not kiln.is_built(), "%d build days: not done a day early" % days)
	check_eq(kiln.workers, 0, "no jobs on a building site")
	check(changed.is_empty(), "no building_changed while progress ticks")
	sim.step_day()
	check(kiln.is_built(), "done after build_days with a full crew")
	check_eq(changed, [id], "building_changed once on completion")
	check_eq(kiln.workers, 4, "staffed the day it opens")
	check_eq(kiln.builders, 0)

	# Half a crew builds at half speed.
	sim.population = 4  # 2 workers; both are held back as builders
	_remove_all(sim, &"barley_terrace")
	sim.set_job_priority(&"kiln", 0)
	var spot2 := sim.find_build_spot(&"kiln", _start(sim), 64, 0, false, true)
	var slow := sim.building(sim.place_building(&"kiln", spot2.x, spot2.y))
	check_eq(slow.builders, 2, "two builders")
	for i in days * 2 - 1:
		sim.step_day()
		_stock(sim, {"barley": 5000})
	check(not slow.is_built(), "half crew: not done a day before twice the time")
	sim.step_day()
	check(slow.is_built(), "half crew: done after twice the build days")


func test_construction_speed_modifiers() -> void:
	var sim := _bare_sim()
	sim.devotion = 50.0
	check_near(sim.Construction.speed(sim), 1.0)
	sim.devotion = 80.0
	check_near(sim.Construction.speed(sim), 1.15, 0.0001, "+15% at high Devotion")
	sim.set_modifier_source(&"corvee", {"construction_speed_mult": 1.25})
	check_near(sim.Construction.speed(sim), 1.15 * 1.25, 0.0001)
	sim.set_modifier_source(&"prices", {"building_cost_mult": 1.5})
	check_eq(sim.building_cost(&"house"), {"mudbrick": ceilf(_cost(&"house") * 1.5)}, "building_cost_mult")


func test_unaffordable_building_gives_reason() -> void:
	var sim := _bare_sim()
	var spot := sim.find_build_spot(&"house", _start(sim), 64)
	check(spot.x >= 0)
	_stock(sim, {"mudbrick": _cost(&"house") - 1.0})
	var result := sim.can_place(&"house", spot.x, spot.y)
	check(not result["ok"])
	check(String(result["reason"]).contains("Mudbrick"), "reason names the missing good: " + String(result["reason"]))
	check_eq(sim.place_building(&"house", spot.x, spot.y), 0)
	check_eq(sim.find_build_spot(&"house", _start(sim), 64).x, -1, "no affordable site")


func test_demolish_refunds_half_the_mudbrick() -> void:
	var sim := _bare_sim()
	_stock(sim, {"mudbrick": 100})
	var cost := _cost(&"kiln")
	var refund := floorf(cost * 0.5)
	var spot := sim.find_build_spot(&"kiln", _start(sim), 64)
	var id := sim.place_building(&"kiln", spot.x, spot.y)
	check_near(sim.resource(&"mudbrick"), 100.0 - cost)
	check_eq(sim.demolish_refund(id), {"mudbrick": refund})
	check(sim.demolish(id))
	check_near(sim.resource(&"mudbrick"), 100.0 - cost + refund, 0.0001, "50% of the mudbrick returned")
	check(not sim.demolish(id), "already gone")


func test_house_upgrades() -> void:
	var sim := _bare_sim()
	var hut := _level(&"house", 1)
	var brick := _level(&"house", 2)
	var palm := _level(&"house", 3)
	var brick_cost := float(brick["cost"]["mudbrick"])
	var palm_cost := float(palm["cost"]["mudbrick"])
	var palm_bitumen := float(palm["cost"]["bitumen"])
	check(int(hut["capacity"]) < int(brick["capacity"]) and int(brick["capacity"]) < int(palm["capacity"]), "capacity grows per tier")
	_stock(sim, {"barley": 5000, "mudbrick": brick_cost + 5.0, "bitumen": 0})
	var capacity_before := sim.housing_capacity()
	var house := _spawn(sim, &"house", true)
	check(house != null)
	check_eq(sim.housing_capacity(), capacity_before + int(hut["capacity"]), "reed hut capacity")
	check_eq(sim.upgrade_cost(house.id), {"mudbrick": brick_cost})
	check(sim.can_upgrade(house.id)["ok"])
	check(sim.upgrade_building(house.id))
	check_near(sim.resource(&"mudbrick"), 5.0, 0.0001, "upgrade cost charged")
	check(house.is_upgrading() and house.level == 1, "works at its old level meanwhile")
	check(house.is_operational())
	check_eq(sim.housing_capacity(), capacity_before + int(hut["capacity"]), "capacity unchanged during the upgrade")
	check(not sim.can_upgrade(house.id)["ok"], "one upgrade at a time")
	for i in int(brick["build_days"]) - 1:
		sim.step_day()
	check_eq(house.level, 1, "not done a day early")
	check(house.upgrade_progress > 0.8 and house.upgrade_progress < 1.0, "upgrade_progress runs 0..1")
	sim.step_day()
	check_eq(house.level, 2, "brick house")
	check_near(house.upgrade_progress, 0.0)
	check(not house.is_upgrading())
	check_eq(sim.housing_capacity(), capacity_before + int(brick["capacity"]), "brick house capacity")

	var blocked := sim.can_upgrade(house.id)
	check(not blocked["ok"] and String(blocked["reason"]).contains("Mudbrick"), "needs mudbrick")
	_stock(sim, {"mudbrick": palm_cost})
	blocked = sim.can_upgrade(house.id)
	check(not blocked["ok"] and String(blocked["reason"]).contains("Bitumen"), "needs bitumen")
	check(not sim.upgrade_building(house.id))
	_stock(sim, {"bitumen": palm_bitumen})
	check(sim.upgrade_building(house.id))
	check_near(sim.resource(&"mudbrick"), 0.0)
	check_near(sim.resource(&"bitumen"), 0.0)
	for i in int(palm["build_days"]):
		sim.step_day()
	check_eq(house.level, 3, "palm courtyard")
	check_eq(sim.housing_capacity(), capacity_before + int(palm["capacity"]))
	_stock(sim, {"mudbrick": 999, "bitumen": 999})
	check(not sim.can_upgrade(house.id)["ok"], "no fourth tier")
	check_eq(sim.demolish_refund(house.id), {"mudbrick": floorf((_cost(&"house") + brick_cost + palm_cost) * 0.5)}, "half of everything invested")
	var kiln := _spawn(sim, &"kiln", true)
	check(not sim.can_upgrade(kiln.id)["ok"], "kilns have no upgrades")
	check(not sim.can_upgrade(9999)["ok"], "unknown building")


## Site for the 6x6 ziggurat; levels a patch of land if the map has no flat one.
func _spawn_ziggurat(sim: GameSim) -> BuildingInstance:
	var b := _spawn(sim, &"ziggurat")
	if b != null:
		return b
	for y in range(0, BasinGrid.SIZE - 6, 3):
		for x in range(0, BasinGrid.SIZE - 6, 3):
			var free := true
			for ty in range(y, y + 6):
				for tx in range(x, x + 6):
					if sim.grid.is_channel(tx, ty) or sim.grid.building_at(tx, ty) != 0:
						free = false
			if not free:
				continue
			for ty in range(y, y + 6):
				for tx in range(x, x + 6):
					sim.grid.elevation[BasinGrid.idx(tx, ty)] = 3
			return _spawn(sim, &"ziggurat")
	return null


func test_ziggurat_tiers() -> void:
	var sim := _bare_sim()
	sim.population = 400
	var tier2 := _level(&"ziggurat", 2)
	var tier2_cost := float(tier2["cost"]["mudbrick"])
	_stock(sim, {"barley": 90000, "mudbrick": tier2_cost + 50.0})
	var zig := _spawn_ziggurat(sim)
	check(zig != null, "room for the ziggurat")
	if zig == null:
		return
	check_eq(sim.ziggurat_level(), 1)
	check(not sim.check_placement(&"ziggurat", 0, 0, 0, false)["ok"], "unique")
	check_eq(sim.upgrade_cost(zig.id), {"mudbrick": tier2_cost}, "tier 2 cost")
	sim.set_modifier_source(&"masons", {"ziggurat_cost_mult": 0.5})
	check_eq(sim.upgrade_cost(zig.id), {"mudbrick": ceilf(tier2_cost * 0.5)}, "ziggurat_cost_mult")
	sim.remove_modifier_source(&"masons")

	sim.set_modifier_source(&"piety", {"monument_devotion_mult": 2.0})
	check(sim.upgrade_building(zig.id), "tier 2 started")
	check_near(sim.resource(&"mudbrick"), 50.0, 0.0001, "tier cost spent")
	check_eq(zig.builders, int(_def(&"ziggurat")["build_crew"]), "full crew")
	var days := 0
	var devotion_before := sim.devotion
	var tier2_days := int(tier2["build_days"])
	var grant := float(tier2["devotion_grant"]) * 2.0
	while zig.level == 1 and days < tier2_days * 2:
		devotion_before = sim.devotion
		sim.step_day()
		days += 1
	check_eq(zig.level, 2, "tier 2 rises")
	check(days <= tier2_days and days >= int(tier2_days / 1.15) - 1, "%d build days (fewer with the Devotion bonus), took %d" % [tier2_days, days])
	check(sim.devotion - devotion_before > grant - 2.0, "tier grants Devotion x monument_devotion_mult (got %.2f of %.1f)" % [sim.devotion - devotion_before, grant])
	var chronicled := false
	for entry: Dictionary in sim.chronicle:
		if entry["kind"] == "monument":
			chronicled = true
	check(chronicled, "chronicle entry for the tier")
	sim.remove_modifier_source(&"piety")

	# Tier 4 needs cedar, bronze, silver and Devotion.
	_stock(sim, {"mudbrick": 90000, "bitumen": 9000})
	sim.devotion = 90.0
	check(sim.upgrade_building(zig.id), "tier 3 needs only mudbrick and bitumen")
	while zig.level == 2 and days < 400:
		sim.step_day()
		days += 1
	check_eq(zig.level, 3)
	var cost: Dictionary = sim.upgrade_cost(zig.id)
	check(cost.has("cedar") and cost.has("bronze") and cost.has("silver") and cost.has("bitumen"), "tier 4 materials")
	sim.devotion = 90.0
	var blocked := sim.can_upgrade(zig.id)
	check(not blocked["ok"] and String(blocked["reason"]).contains("Cedar"), "no cedar: " + String(blocked["reason"]))
	_stock(sim, {"cedar": 9000, "bronze": 9000, "silver": 9000})
	sim.devotion = 20.0
	blocked = sim.can_upgrade(zig.id)
	check(not blocked["ok"] and String(blocked["reason"]).contains("Devotion"), "low devotion: " + String(blocked["reason"]))
	check(not sim.upgrade_building(zig.id))

	# With faith and materials the remaining tiers can be raised to the top.
	sim.set_modifier_source(&"faith", {"devotion_base_add": 60})
	sim.devotion = 95.0
	var guard := 0
	while zig.level < 7 and guard < 2000:
		if not zig.is_upgrading():
			check(sim.upgrade_building(zig.id), "tier %d can start" % (zig.level + 1))
		sim.step_day()
		guard += 1
	check_eq(sim.ziggurat_level(), 7, "seven tiers")
	check(sim.flags.get("ziggurat_complete", false), "completion flag")
	check(not sim.can_upgrade(zig.id)["ok"], "nothing above the sanctuary")
	check_eq(sim.outcome, &"", "the campaign goes on (the timeline decides the ending)")


# --- Population ----------------------------------------------------------------------------

func test_population_grows_toward_housing() -> void:
	var sim := _bare_sim()
	_stock(sim, {"barley": 50000})
	var start_pop := sim.population
	check(_spawn(sim, &"house", true) != null)
	var capacity := sim.housing_capacity()
	check(capacity > start_pop)
	for i in GameSim.DAYS_PER_YEAR * 3:
		sim.step_day()
	check(sim.population > start_pop, "refugees arrive when there is food and room")
	check_eq(sim.population, capacity, "and stop at the housing capacity")
	# Act I draws refugees faster than later acts.
	var act1 := _bare_sim()
	var act2 := _bare_sim()
	act2.day = GameSim.DAYS_PER_YEAR * 10
	for s: GameSim in [act1, act2]:
		_stock(s, {"barley": 50000})
		for i in 8:
			_spawn(s, &"house", true)
		for i in 180:
			s.step_day()
			_stock(s, {"barley": 50000})
	check(act1.population > act2.population, "Act I %d > Act II %d" % [act1.population, act2.population])


func test_homelessness_raises_unrest() -> void:
	var sim := _bare_sim()
	_stock(sim, {"barley": 50000})
	var calm: float = sim.civic_targets()["unrest"]
	sim.apply_effects({"population": 40})
	var labels: Array = []
	for factor: Dictionary in sim.civic_factors():
		labels.append(factor["label"])
	check(labels.has("Homeless families"), "homeless factor listed")
	check(float(sim.civic_targets()["unrest"]) > calm + 10.0, "homelessness raises the unrest target")
	var before := sim.unrest
	for i in 30:
		sim.step_day()
	check(sim.unrest > before + 5.0, "unrest climbs while families sleep in the reeds")


func test_starvation_kills_and_ends_in_defeat_famine() -> void:
	var sim := _bare_sim()
	_remove_all(sim, &"barley_terrace")
	_stock(sim, {"barley": 0})
	var notices: Array = []
	sim.notice.connect(func(kind: StringName, text: String) -> void: notices.append(kind))
	var ended: Array = []
	sim.campaign_ended.connect(func(result: StringName) -> void: ended.append(result))
	var start_pop := sim.population
	for i in 20:
		sim.step_day()
	check(sim.starving, "famine flag")
	check_near(sim.hunger, 1.0, 0.0001, "nothing to eat")
	check(sim.population < start_pop, "starvation kills daily (%d -> %d)" % [start_pop, sim.population])
	check(notices.has(&"crisis"), "famine onset notice")
	check(float(sim.civic_targets()["unrest"]) > 60.0, "famine drives the unrest target")
	check(sim.unrest > 15.0, "unrest is rising")
	var guard := 0
	while sim.outcome == &"" and guard < 720:
		sim.step_day()
		guard += 1
	check_eq(sim.population, 0)
	check_eq(sim.outcome, &"defeat_famine")
	check_eq(ended, [&"defeat_famine"], "campaign_ended emitted once")
	print("    total famine empties the city in %d days" % sim.day)
	var day := sim.day
	sim.step_day()
	check_eq(sim.day, day, "a finished campaign no longer steps")


func test_infirmary_softens_famine() -> void:
	var with := _bare_sim()
	var without := _bare_sim()
	for sim: GameSim in [with, without]:
		sim.population = 150
		_remove_all(sim, &"barley_terrace")
		_stock(sim, {"barley": 0})
	check(_spawn(with, &"infirmary", true) != null)
	for i in 40:
		with.step_day()
		without.step_day()
	check(with.population > without.population, "healers save lives (%d vs %d)" % [with.population, without.population])


# --- Industry & trade ----------------------------------------------------------------------

func test_strike_halves_industry_output() -> void:
	var sim := _bare_sim()
	_stock(sim, {"barley": 50000})
	sim.population = 60
	var kiln := _spawn(sim, &"kiln", true)
	check(kiln != null)
	sim.step_day()
	check(not sim.is_striking())
	var normal := _produced(sim, "mudbrick")
	var barley_normal := _produced(sim, "barley")
	check_near(normal, _rate(&"kiln", "mudbrick"), 0.0001, "a staffed kiln")
	var notices: Array = []
	sim.notice.connect(func(kind: StringName, text: String) -> void: notices.append(text))
	sim.set_modifier_source(&"anger", {"unrest_base_add": 70})
	sim.unrest = 90.0
	sim.step_day()
	check(sim.is_striking(), "unrest >= 75 means strike")
	check_near(_produced(sim, "mudbrick"), normal * 0.5, 0.0001, "industry output halved")
	check_near(_produced(sim, "barley"), barley_normal, 0.01, "farmers keep working")
	check_eq(sim.building_report(kiln.id)["status"], "on_strike")
	var announced := false
	for text: String in notices:
		if text.contains("strike"):
			announced = true
	check(announced, "strike notice")
	sim.remove_modifier_source(&"anger")
	sim.unrest = 20.0
	sim.step_day()
	check_near(_produced(sim, "mudbrick"), normal, 0.0001, "back to work")


func test_foundry_needs_copper_and_tin() -> void:
	var sim := _bare_sim()
	_stock(sim, {"barley": 50000})
	sim.population = 60
	var foundry := _spawn(sim, &"foundry", true)
	check(foundry != null)
	var bronze := _rate(&"foundry", "bronze")
	var copper := float(_def(&"foundry")["consumes"]["copper"])
	var tin := float(_def(&"foundry")["consumes"]["tin"])
	check_near(copper, bronze, 0.0001, "1 copper per bronze")
	check_near(tin, bronze, 0.0001, "1 tin per bronze")
	sim.step_day()
	check_near(_produced(sim, "bronze"), 0.0, 0.0001, "idle without ore")
	check_eq(sim.building_report(foundry.id)["status"], "no_inputs")
	_stock(sim, {"copper": 10, "tin": 10})
	sim.set_modifier_source(&"alloy", {"bronze_output_mult": 1.5})
	sim.step_day()
	check_near(_produced(sim, "bronze"), bronze * 1.5, 0.0001, "bronze x modifier")
	check_near(sim.resource(&"copper"), 10.0 - copper, 0.0001, "copper smelted")
	check_near(sim.resource(&"tin"), 10.0 - tin, 0.0001, "tin smelted")
	check_near(sim.resource(&"bronze"), bronze * 1.5, 0.0001)
	_stock(sim, {"copper": 10, "tin": tin * 0.2})
	sim.step_day()
	check_near(_consumed(sim, "copper"), copper * 0.2, 0.0001, "limited by the scarcer input")
	check_near(sim.resource(&"tin"), 0.0, 0.0001)


func test_quay_silver_and_edubba_insight() -> void:
	var sim := _bare_sim()
	_stock(sim, {"barley": 50000})
	sim.population = 60
	var quay := _spawn(sim, &"quay")
	var school := _spawn(sim, &"edubba", true)
	check(quay != null and school != null, "sites for quay and edubba")
	if quay == null or school == null:
		return
	sim.set_modifier_source(&"test", {"silver_income_mult": 2.0, "insight_rate_mult": 3.0})
	sim.step_day()
	check_near(_produced(sim, "silver"), _rate(&"quay", "silver") * 2.0, 0.0001, "tolls")
	check_near(_produced(sim, "insight"), _rate(&"edubba", "insight") * 3.0, 0.0001, "insight")


func test_buy_resource() -> void:
	var sim := _bare_sim()
	var trade := _bal("trade")
	var prices: Dictionary = trade["prices"]
	var copper := float(prices["copper"])
	var tin := float(prices["tin"])
	var cedar := float(prices["cedar"])
	var copper_stock := float(trade["bazaar_stock_max"]["copper"])
	var copper_restock := float(trade["bazaar_restock_per_day"]["copper"])
	_stock(sim, {"silver": 1000})
	check_near(sim.market_price(&"copper"), copper)
	check_near(sim.market_price(&"tin"), tin)
	check_near(sim.market_price(&"barley"), 0.0, 0.0001, "not traded")
	check_near(sim.market_stock(&"copper"), copper_stock, 0.0001, "the bazaar starts full")
	check(not sim.buy_resource(&"copper", 5.0), "no quay, no trade")
	check(String(sim.can_buy_resource(&"copper", 5.0)["reason"]).contains("Quay"))
	var quay := _spawn(sim, &"quay")
	check(quay != null, "a river bank for the quay")
	if quay == null:
		return
	var silver := 1000.0
	check(sim.buy_resource(&"copper", 5.0))
	silver -= 5.0 * copper
	check_near(sim.resource(&"copper"), 5.0)
	check_near(sim.resource(&"silver"), silver)
	check_near(sim.market_stock(&"copper"), copper_stock - 5.0, 0.0001, "the stall empties")
	sim.set_modifier_source(&"charts", {"trade_yield_mult": 2.0})
	check_near(sim.market_price(&"tin"), tin / 2.0, 0.0001, "price / trade_yield_mult")
	check(sim.buy_resource(&"tin", 4.0))
	silver -= 4.0 * tin / 2.0
	check_near(sim.resource(&"tin"), 4.0)
	check_near(sim.resource(&"silver"), silver)
	sim.remove_modifier_source(&"charts")
	# A small stock that refills slowly: the bazaar is a convenience, not a supply line.
	var too_much: Dictionary = sim.can_buy_resource(&"copper", copper_stock)
	check(not too_much["ok"] and String(too_much["reason"]).contains("bazaar"), "volume cap: " + String(too_much["reason"]))
	check(sim.buy_resource(&"copper", copper_stock - 5.0), "the rest of the stock")
	check(not sim.buy_resource(&"copper", 1.0), "sold out")
	silver -= (copper_stock - 5.0) * copper
	for i in 10:
		sim.step_day()
	check_near(sim.market_stock(&"copper"), 10.0 * copper_restock, 0.0001, "restocks a little every day")
	silver = sim.resource(&"silver")
	check(copper_restock * 360.0 < 60.0, "a year of bazaar copper cannot keep a foundry busy")
	check(copper > 2.0 and tin > 2.5, "dearer than a voyage (about 1.7 and 2 Silver a unit)")
	sim.resources[&"silver"] = 1.0
	check(not sim.buy_resource(&"tin", 5.0), "cannot afford")
	check(String(sim.can_buy_resource(&"tin", 5.0)["reason"]).contains("Silver"))
	sim.resources[&"silver"] = 500.0
	silver = 500.0
	check(not sim.buy_resource(&"cedar", 1.0), "cedar route closed")
	sim.flags["cedar_route_open"] = true
	check(sim.buy_resource(&"cedar", 2.0), "cedar once the route is open")
	silver -= 2.0 * cedar
	check_near(sim.resource(&"cedar"), 2.0)
	check_near(sim.resource(&"silver"), silver)
	check(not sim.buy_resource(&"copper", 0.0), "nothing to buy")
	check(not sim.buy_resource(&"barley", 1.0), "barley is not for sale")
	quay.flooded = true
	check(not sim.buy_resource(&"cedar", 1.0), "a drowned quay cannot trade")
	check_near(sim.resource(&"silver"), silver, 0.0001, "failed purchases are free")
	# The stock survives a save.
	var restored := GameSim.new()
	restored.from_dict(JSON.parse_string(JSON.stringify(sim.to_dict())))
	check_near(restored.market_stock(&"cedar"), sim.market_stock(&"cedar"), 0.0001, "bazaar stock is saved")
	check_near(restored.market_stock(&"copper"), sim.market_stock(&"copper"), 0.0001)


func test_brewery_uses_only_surplus_barley() -> void:
	var sim := _bare_sim()
	sim.population = 60
	_remove_all(sim, &"barley_terrace")
	var brewery := _spawn(sim, &"brewery", true)
	check(brewery != null)
	# The brewery only touches barley above a reserve of `reserve_days` of rations.
	var rations := 60.0 * float(_bal("population")["ration"])
	var reserve := rations * float(_bal("brewery")["reserve_days"])
	var beer := float(_def(&"brewery")["brewery"]["barley_per_day"])
	_stock(sim, {"barley": reserve * 0.5})
	sim.step_day()
	check_near(_consumed(sim, "barley"), rations, 0.0001, "rations only: no beer below the reserve")
	check_near(sim.festival_level, 0.0)
	_stock(sim, {"barley": reserve * 5.0})
	var target_before: Dictionary = sim.civic_targets()
	for i in 40:
		sim.step_day()
	check_near(_consumed(sim, "barley"), rations + beer, 0.0001, "rations + the brewery's share")
	check(sim.festival_level > 0.9, "festivals reach the whole town")
	var target_after: Dictionary = sim.civic_targets()
	check(float(target_after["devotion"]) > float(target_before["devotion"]) + 5.0, "beer lifts Devotion")
	var labels: Array = []
	for factor: Dictionary in sim.civic_factors():
		labels.append(factor["label"])
	check(labels.has("Beer festivals"))


# --- Canals --------------------------------------------------------------------------------

func test_canal_and_sluice_costs() -> void:
	var sim := _bare_sim()
	var site := _canal_site(sim)
	check(site.x >= 0, "a canal can start somewhere on the bank")
	if site.x < 0:
		return
	var dig := float(_bal("canal")["cost"]["mudbrick"])
	var gate_brick := float(_bal("canal")["sluice_cost"]["mudbrick"])
	var gate_bitumen := float(_bal("canal")["sluice_cost"]["bitumen"])
	check(dig > 0.0 and gate_brick > 0.0 and gate_bitumen > 0.0, "canals cost mudbrick, sluices mudbrick + bitumen")
	_stock(sim, {"mudbrick": 100, "bitumen": 100})
	check_eq(sim.canal_cost(), {"mudbrick": dig})
	check_eq(sim.sluice_cost(), {"mudbrick": gate_brick, "bitumen": gate_bitumen})
	check(sim.dig_canal(site.x, site.y))
	check_near(sim.resource(&"mudbrick"), 100.0 - dig, 0.0001, "mudbrick per tile")
	check(not sim.dig_canal(site.x, site.y), "already a canal")
	check_near(sim.resource(&"mudbrick"), 100.0 - dig, 0.0001, "failed digs are free")
	check(sim.place_sluice(site.x, site.y))
	check_near(sim.resource(&"mudbrick"), 100.0 - dig - gate_brick, 0.0001, "sluice mudbrick")
	check_near(sim.resource(&"bitumen"), 100.0 - gate_bitumen, 0.0001, "sluice bitumen")
	check(not sim.place_sluice(site.x, site.y), "already a sluice")
	check(sim.toggle_sluice(site.x, site.y), "toggling is free")
	check_near(sim.resource(&"mudbrick"), 100.0 - dig - gate_brick)
	check(sim.fill_canal(site.x, site.y))

	sim.set_modifier_source(&"levees", {"canal_cost_mult": 2.0})
	check_eq(sim.canal_cost(), {"mudbrick": dig * 2.0}, "canal_cost_mult")
	_stock(sim, {"mudbrick": 100})
	check(sim.dig_canal(site.x, site.y))
	check_near(sim.resource(&"mudbrick"), 100.0 - dig * 2.0)
	_stock(sim, {"bitumen": gate_bitumen * 2.0 - 1.0})
	var no_bitumen := sim.can_place_sluice(site.x, site.y)
	check(not no_bitumen["ok"] and String(no_bitumen["reason"]).contains("Bitumen"), "sluice short of bitumen: " + String(no_bitumen["reason"]))
	check(not sim.place_sluice(site.x, site.y))
	sim.remove_modifier_source(&"levees")
	check(sim.fill_canal(site.x, site.y))
	_stock(sim, {"mudbrick": dig - 1.0})
	var broke := sim.can_dig_canal(site.x, site.y)
	check(not broke["ok"] and String(broke["reason"]).contains("Mudbrick"), "clear reason: " + String(broke["reason"]))
	check(not sim.dig_canal(site.x, site.y))
	check(not sim.grid.has_canal(site.x, site.y))
	check(not sim.can_place_sluice(site.x, site.y)["ok"], "sluices sit on canals")


# --- River & flooding ----------------------------------------------------------------------

func test_hydrology_is_not_refreshed_daily() -> void:
	var sim := _bare_sim()
	_stock(sim, {"barley": 50000})
	var counts := {"hydrology": 0}
	sim.grid.changed.connect(func(kind: StringName) -> void:
		if kind == &"hydrology":
			counts["hydrology"] += 1)
	for i in GameSim.DAYS_PER_YEAR:
		sim.step_day()
	print("    hydrology notifications in one year: %d" % counts["hydrology"])
	check(counts["hydrology"] >= GameSim.DAYS_PER_YEAR / 5, "salinity is published every few days")
	check(counts["hydrology"] <= 160, "but hydrology is not recomputed daily (%d)" % counts["hydrology"])
	check_near(sim.river_level, sim.Hydrology.seasonal_river_level(sim.day_of_year()), 0.0001, "river follows the season")
	sim.set_modifier_source(&"drought", {"river_level_mult": 0.7})
	sim.step_day()
	check_near(sim.river_level, sim.Hydrology.seasonal_river_level(sim.day_of_year()) * 0.7, 0.0001, "river_level_mult")
	check_near(sim.hydro_level, sim.river_level, 0.0001, "a drought triggers a hydrology pass")


func test_flooded_building_stops_producing() -> void:
	var sim := _bare_sim()
	_stock(sim, {"barley": 50000})
	sim.population = 60
	var kiln := _spawn(sim, &"kiln", true)
	check(kiln != null)
	var changed: Array = []
	sim.building_changed.connect(func(b: BuildingInstance) -> void: changed.append(b.id))
	sim.step_day()
	check_near(_produced(sim, "mudbrick"), _rate(&"kiln", "mudbrick"), 0.0001, "working before the flood")
	check(changed.is_empty(), "no building_changed on an ordinary day")
	var capacity := sim.housing_capacity()
	# Raise the water over everything.
	sim.grid.set_flood_level(float(BasinGrid.MAX_ELEVATION) + 0.5)
	sim.step_day()
	check(kiln.flooded, "footprint under water")
	check(not kiln.is_operational())
	check(changed.has(kiln.id), "building_changed on flooding")
	check_eq(sim.building_report(kiln.id)["status"], "flooded")
	sim.step_day()
	check_near(_produced(sim, "mudbrick"), 0.0, 0.0001, "a flooded kiln makes nothing")
	check_eq(kiln.workers, 0, "its workers leave")
	check(capacity > 0 and sim.housing_capacity() == 0, "flooded houses shelter nobody")
	var labels: Array = []
	for factor: Dictionary in sim.civic_factors():
		labels.append(factor["label"])
	check(labels.has("Flooded districts"), "flooding is a civic factor")
	check(not sim.can_upgrade(kiln.id)["ok"])
	# The water recedes.
	changed.clear()
	sim.grid.set_flood_level(BasinGrid.BASE_WATER_LEVEL)
	sim.step_day()
	check(not kiln.flooded, "dry again")
	check(changed.has(kiln.id), "building_changed when the water recedes")
	sim.step_day()
	check_near(_produced(sim, "mudbrick"), _rate(&"kiln", "mudbrick"), 0.0001, "production resumes")
	check_eq(sim.housing_capacity(), capacity)


# --- Whole-campaign behaviour --------------------------------------------------------------

func test_determinism_720_days() -> void:
	var dumps: Array = []
	for run in 2:
		var sim := GameSim.new()
		sim.new_campaign(1234)
		var town := Town.new(sim)
		for i in 720:
			town.play_day()
		dumps.append(JSON.stringify(sim.to_dict()))
		if run == 0:
			check_eq(sim.day, 720 if sim.outcome == &"" else sim.day)
			check(sim.buildings.size() > 4, "the scripted player built something")
	check(dumps[0] == dumps[1], "same seed + same actions -> identical state")
	var other := GameSim.new()
	other.new_campaign(1234)
	for i in 720:
		other.step_day()
	check(JSON.stringify(other.to_dict()) != dumps[0], "different actions -> different state")


func test_reasonable_town_survives_five_years() -> void:
	var sim := GameSim.new()
	sim.new_campaign(42)
	var start_pop := sim.population
	var town := Town.new(sim)
	var crises: Array = []
	sim.notice.connect(func(kind: StringName, text: String) -> void:
		if kind == &"crisis":
			crises.append(text))
	var worst_unrest := 0.0
	var hungry_days := 0
	for i in GameSim.DAYS_PER_YEAR * 5:
		town.play_day()
		worst_unrest = maxf(worst_unrest, sim.unrest)
		if sim.hunger > 0.0:
			hungry_days += 1
		if sim.outcome != &"":
			break
		if sim.day % 360 == 0:
			print("    year %d: pop %d/%d barley %.0f (%+.2f/day) mudbrick %.0f devotion %.0f unrest %.0f farms %d houses %d canals %d" % [
				sim.day / 360, sim.population, sim.housing_capacity(), sim.resource(&"barley"), sim.resource_rate(&"barley"),
				sim.resource(&"mudbrick"), sim.devotion, sim.unrest, sim.buildings_of_type(&"barley_terrace").size(),
				sim.buildings_of_type(&"house").size(), town.canal_tiles])
	for line: String in crises:
		print("    crisis: ", line)
	check_eq(sim.outcome, &"", "still ruling after five years")
	check_eq(sim.day, GameSim.DAYS_PER_YEAR * 5)
	check(town.canal_tiles >= 4, "the player dug a canal (%d tiles)" % town.canal_tiles)
	check(sim.buildings_of_type(&"barley_terrace").size() >= 3, "and planted terraces")
	var canal_farms := 0
	for farm: BuildingInstance in sim.buildings_of_type(&"barley_terrace"):
		var reach := farm.rect(farm.definition()).grow(3)
		for tile: Vector2i in town.canal:
			if reach.has_point(tile):
				canal_farms += 1
				break
	check(canal_farms >= 1, "at least one terrace drinks from the hand-dug canal (%d do)" % canal_farms)
	check(sim.population >= start_pop + 15, "the town grew (%d -> %d)" % [start_pop, sim.population])
	check(sim.food_days() > 30.0, "barley in store (%.0f days)" % sim.food_days())
	check(hungry_days < 30, "no lasting famine (%d hungry days)" % hungry_days)
	check(worst_unrest < 75.0, "never on strike (worst unrest %.0f)" % worst_unrest)
	check(sim.resource_rate(&"mudbrick") > 0.0, "the kiln is firing")


func test_performance_one_year_sixty_buildings() -> void:
	var sim := _bare_sim()
	sim.population = 400
	_stock(sim, {"barley": 500000, "mudbrick": 5000, "copper": 500, "tin": 500})
	var mix: Array[StringName] = [
		&"barley_terrace", &"house", &"house", &"kiln", &"barley_terrace", &"house", &"reed_yard",
		&"house", &"foundry", &"barley_terrace", &"house", &"edubba", &"quay", &"brewery", &"infirmary",
	]
	var guard := 0
	while sim.buildings.size() < 60 and guard < 200:
		_spawn(sim, mix[guard % mix.size()])
		guard += 1
	_spawn_ziggurat(sim)
	check(sim.buildings.size() >= 40, "placed %d buildings" % sim.buildings.size())
	var began := Time.get_ticks_usec()
	for i in GameSim.DAYS_PER_YEAR:
		sim.step_day()
	var per_day := float(Time.get_ticks_usec() - began) / float(GameSim.DAYS_PER_YEAR)
	print("    %d buildings: %.0f usec per simulated day (%.2f s per year)" % [sim.buildings.size(), per_day, per_day * 360.0 / 1000000.0])
	check_eq(sim.day, GameSim.DAYS_PER_YEAR)
	check(per_day < 8000.0, "a day must stay well under one clock tick (%.0f usec)" % per_day)
