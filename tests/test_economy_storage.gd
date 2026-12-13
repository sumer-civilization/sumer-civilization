extends "res://tests/test_case.gd"
## Storehouses, spoilage, overflow, upkeep (buildings, canals, army) and the workforce the
## army takes. Numbers are read from the data files so a rebalance does not break the tests.

const GameSim := preload("res://scripts/sim/game_sim.gd")
const BasinGrid := preload("res://scripts/sim/basin_grid.gd")
const BuildingInstance := preload("res://scripts/sim/building_instance.gd")
const MapGenerator := preload("res://scripts/sim/map_generator.gd")
const ContentDB := preload("res://scripts/sim/content_db.gd")
const Military := preload("res://scripts/sim/military.gd")
const Town := preload("res://tests/test_economy_town.gd")

const NEIGHBORS: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]


## Stand-in army: a fixed number of soldiers with a daily bill.
class FakeArmy extends Military:
	var men: int = 0
	var bill: Dictionary = {}
	var deserted: int = 0

	func soldiers_total() -> int:
		return men

	func daily_upkeep(_sim) -> Dictionary:
		return bill if men > 0 else {}

	func desert(_sim, count: int) -> int:
		var gone := mini(count, men)
		men -= gone
		deserted += gone
		return gone


## The live economy with the story switched off (real storage limits, spoilage and upkeep).
func _sim(seed_value: int = 7) -> GameSim:
	var sim := GameSim.new()
	sim.new_campaign(seed_value)
	sim.story_enabled = false
	sim.modifier_sources.clear()
	sim.refresh_hydrology()
	return sim


func _bal(section: String) -> Dictionary:
	return ContentDB.table("balance")[section]


func _spawn(sim: GameSim, type: StringName) -> BuildingInstance:
	var start := MapGenerator.start_tile(sim.grid)
	var spot := sim.find_build_spot(type, start, 64, 0, true, true)
	if spot.x < 0:
		spot = sim.find_build_spot(type, start, 64, 0, true)
	if spot.x < 0:
		return null
	var b := sim.spawn_building(type, spot.x, spot.y, 0, true)
	sim.reallocate_workforce()
	return b


func _stored(type: StringName, id: String, level: int = 1) -> float:
	var def := ContentDB.building(type)
	var levels: Array = def.get("levels", [])
	var entry: Dictionary = levels[level - 1] if level <= levels.size() else {}
	return float(entry.get("storage", def.get("storage", {})).get(id, 0.0)) \
			+ float(def.get("storage_per_level", {}).get(id, 0.0)) * level


func _canal_site(sim: GameSim) -> Vector2i:
	for y in BasinGrid.SIZE:
		for x in BasinGrid.SIZE:
			if not sim.can_dig_canal(x, y)["ok"]:
				continue
			for n in NEIGHBORS:
				if BasinGrid.in_bounds(x + n.x, y + n.y) and sim.grid.is_river(x + n.x, y + n.y):
					return Vector2i(x, y)
	return Vector2i(-1, -1)


# --- Capacity ------------------------------------------------------------------------------

func test_capacity_is_base_plus_operational_buildings() -> void:
	var sim := _sim()
	var base: Dictionary = _bal("storage")["base"]
	check(base.has("barley") and base.has("mudbrick") and base.has("bitumen"), "the three bulk goods are limited")
	var huts := sim.buildings_of_type(&"house").size()
	check_near(sim.storage_capacity(&"barley"), float(base["barley"]) + huts * _stored(&"house", "barley"), 0.0001, "base + reed huts")
	check_near(sim.storage_capacity(&"mudbrick"), float(base["mudbrick"]), 0.0001, "nothing stores mudbrick yet")
	check(is_inf(sim.storage_capacity(&"silver")), "silver is never limited")
	check(is_inf(sim.storage_capacity(&"cedar")) and is_inf(sim.storage_capacity(&"insight")))
	var start: Dictionary = _bal("start")["resources"]
	for id: String in base:
		check(float(start.get(id, 0.0)) <= sim.storage_capacity(StringName(id)), "the starting %s fits in the stores" % id)

	var before := sim.storage_capacity(&"barley")
	var granary := _spawn(sim, &"granary")
	check(granary != null, "room for a granary")
	if granary == null:
		return
	check(_stored(&"granary", "barley") >= 300.0, "a granary is worth building")
	check_near(sim.storage_capacity(&"barley"), before + _stored(&"granary", "barley"), 0.0001, "the granary adds its room")
	check_eq(sim.building_report(granary.id).get("storage", {}), {"barley": _stored(&"granary", "barley")}, "shown in the building report")
	granary.flooded = true
	check_near(sim.storage_capacity(&"barley"), before, 0.0001, "a drowned granary stores nothing")
	granary.flooded = false
	granary.progress = 0.5
	check_near(sim.storage_capacity(&"barley"), before, 0.0001, "nor does an unfinished one")
	granary.progress = 1.0

	var kiln := _spawn(sim, &"kiln")
	check(kiln != null)
	check_near(sim.storage_capacity(&"mudbrick"), float(base["mudbrick"]) + _stored(&"kiln", "mudbrick"), 0.0001, "kiln yard")
	# Houses store more as they are raised; the ziggurat's yards grow with every tier.
	var house: BuildingInstance = sim.buildings_of_type(&"house")[0]
	var with_hut := sim.storage_capacity(&"barley")
	house.level = 3
	check_near(sim.storage_capacity(&"barley"), with_hut - _stored(&"house", "barley", 1) + _stored(&"house", "barley", 3), 0.0001)

	var report: Dictionary = sim.storage_report()
	for id: StringName in GameSim.RESOURCE_IDS:
		check(report.has(String(id)), "report covers %s" % id)
	var barley: Dictionary = report["barley"]
	check(barley["limited"] and float(barley["capacity"]) == sim.storage_capacity(&"barley"))
	check_near(float(barley["fill"]), sim.resource(&"barley") / sim.storage_capacity(&"barley"), 0.0001)
	check(not barley["overflowing"])
	check(not report["silver"]["limited"] and float(report["silver"]["capacity"]) == 0.0, "unlimited goods report capacity 0")


func test_every_cost_fits_in_the_stores() -> void:
	var sim := _sim()
	var base: Dictionary = _bal("storage")["base"]
	# Worst cost multipliers the content can stack on a building.
	sim.set_modifier_source(&"dear", {"ark_cost_mult": 1.6})
	for id: StringName in ContentDB.building_ids():
		var cost: Dictionary = sim.building_cost(id)
		for res: String in cost:
			if base.has(res):
				check(float(cost[res]) <= float(base[res]), "%s: %d %s fits the bare stores (%d)" % [id, int(cost[res]), res, int(base[res])])
	# Every ziggurat tier must be affordable from what the tier below can store.
	var zig := sim.spawn_building(&"ziggurat", 0, 0, 0, true)
	var max_level := int(ContentDB.building(&"ziggurat")["max_level"])
	for level in range(1, max_level):
		zig.level = level
		var cost: Dictionary = sim.upgrade_cost(zig.id)
		check(not cost.is_empty(), "tier %d has a cost" % (level + 1))
		for res: String in cost:
			if base.has(res):
				check(float(cost[res]) <= sim.storage_capacity(StringName(res)),
						"tier %d: %d %s fits the stores of tier %d (%d)" % [level + 1, int(cost[res]), res, level, int(sim.storage_capacity(StringName(res)))])
	# House tiers.
	var house: BuildingInstance = sim.buildings_of_type(&"house")[0]
	for level in [1, 2]:
		house.level = level
		for res: String in sim.upgrade_cost(house.id):
			if base.has(res):
				check(float(sim.upgrade_cost(house.id)[res]) <= float(base[res]))


# --- Overflow and spoilage -----------------------------------------------------------------

func test_overflow_fades_with_a_throttled_notice() -> void:
	var sim := _sim()
	var decay := float(_bal("storage")["overflow_decay"])
	check(decay > 0.0 and decay < 0.5, "overflow fades over days, it does not vanish at once")
	var notices: Array = []
	sim.notice.connect(func(_kind: StringName, text: String) -> void:
		if text.contains("full"):
			notices.append(text))
	var room := sim.storage_capacity(&"mudbrick")
	sim.resources[&"mudbrick"] = room + 500.0
	check(sim.storage_report()["mudbrick"]["overflowing"])
	sim.step_day()
	var upkeep := float(sim.upkeep_report()["mudbrick"])
	var lost := float(sim.day_lost.get("mudbrick", 0.0))
	check_near(lost, (500.0 - upkeep) * decay, 0.01, "a share of the excess is lost each day")
	check_near(sim.resource(&"mudbrick"), room + 500.0 - upkeep - lost, 0.0001)
	check_near(float(sim.production_report()["mudbrick"]["consumed"]), upkeep + lost, 0.0001, "losses count as consumption (honest rates)")
	check_near(float(sim.storage_report()["mudbrick"]["lost"]), lost, 0.0001)
	check_eq(notices.size(), 1, "one notice")
	for i in 150:
		sim.resources[&"barley"] = 300.0
		sim.step_day()
	check(sim.resource(&"mudbrick") <= room + 0.0001, "the stack is back inside the yard (%.1f / %.0f)" % [sim.resource(&"mudbrick"), room])
	check_eq(notices.size(), 1, "the notice is throttled")
	# Unlimited goods never overflow.
	sim.resources[&"silver"] = 99999.0
	sim.step_day()
	check_near(sim.resource(&"silver"), 99999.0, 0.0001)


func test_barley_spoils_less_in_granaries_and_with_ledgers() -> void:
	var sim := _sim()
	var bal := _bal("storage")
	var rate := float(bal["barley_spoilage_per_year"])
	check(rate > 0.0 and rate <= 0.2, "a small yearly share")
	sim.resources[&"barley"] = 500.0
	var open_air: float = sim.Storage.spoilage_today(sim)
	check_near(open_air, 500.0 * rate / 360.0, 0.000001, "stock x yearly rate / 360")
	check_near(float(sim.storage_report()["barley"]["spoilage"]), open_air, 0.000001)
	var before := sim.resource(&"barley")
	sim.step_day()
	var eaten := float(sim.population) * float(_bal("population")["ration"])
	var grown := float(sim.production_report()["barley"]["produced"])
	check_near(sim.resource(&"barley"), before + grown - eaten - float(sim.day_lost.get("barley", 0.0)), 0.0001)
	check(float(sim.day_lost.get("barley", 0.0)) > 0.0, "some barley spoiled")

	var granary := _spawn(sim, &"granary")
	check(granary != null)
	if granary == null:
		return
	var protects := float(ContentDB.building(&"granary")["granary"]["protects"])
	var share := float(bal["granary_spoilage_mult"])
	sim.resources[&"barley"] = protects + 200.0
	check_near(sim.Storage.spoilage_today(sim), (200.0 + protects * share) * rate / 360.0, 0.000001, "granary barley spoils at a fraction")
	var ledgers := float(bal["spoilage_tech_mult"]["granary_ledgers"])
	check(ledgers < 1.0, "Granary Ledgers cut spoilage")
	sim.techs.grant(sim, &"granary_ledgers", true)
	check_near(sim.Storage.spoilage_rate(sim), rate * ledgers, 0.000001, "ledgers multiply the rate")


# --- Upkeep --------------------------------------------------------------------------------

func test_buildings_need_mudbrick_upkeep() -> void:
	var sim := _sim()
	var bal := _bal("upkeep")
	var share := float(bal["building_share_per_year"])
	check(share > 0.0 and share <= 0.06, "light upkeep")
	var invested := 0.0
	for b: BuildingInstance in sim.buildings.values():
		invested += float(b.definition().get("cost", {}).get("mudbrick", 0.0))
	check_near(float(sim.upkeep_report()["mudbrick"]), invested * share / 360.0, 0.000001, "share of the mudbrick invested, per day")
	var house: BuildingInstance = sim.buildings_of_type(&"house")[0]
	var before := float(sim.upkeep_report()["mudbrick"])
	house.level = 2
	var tier := float(ContentDB.building(&"house")["levels"][1]["cost"]["mudbrick"])
	check_near(float(sim.upkeep_report()["mudbrick"]), before + tier * share / 360.0, 0.000001, "raised tiers count")

	sim.resources[&"mudbrick"] = 100.0
	sim.step_day()
	check_near(sim.resource(&"mudbrick"), 100.0 - float(sim.upkeep_report()["mudbrick"]), 0.0001, "paid from the stores")
	check_near(sim.disrepair, 0.0)
	# Without bricks the town decays, the people grumble, and repairs put it right again.
	sim.resources[&"mudbrick"] = 0.0
	var days := int(bal["disrepair_days"])
	for i in days / 2:
		sim.resources[&"barley"] = 400.0
		sim.step_day()
	check_near(sim.disrepair, 0.5, 0.02, "half-way to ruin after half of disrepair_days")
	var crumbling := false
	for factor: Dictionary in sim.civic_factors():
		if factor["label"] == "Crumbling walls":
			crumbling = float(factor["unrest"]) > 0.0
	check(crumbling, "disrepair is a civic factor")
	sim.resources[&"mudbrick"] = 200.0
	for i in days / 2:
		sim.resources[&"barley"] = 400.0
		sim.step_day()
	check_near(sim.disrepair, 0.0, 0.0001, "repaired faster than it decayed")


func test_canals_need_bitumen_or_they_leak() -> void:
	var sim := _sim()
	var bal := _bal("upkeep")
	var site := _canal_site(sim)
	check(site.x >= 0, "a canal can start on the bank")
	if site.x < 0:
		return
	check_near(float(sim.upkeep_report()["bitumen"]), 0.0, 0.0001, "no canals, no upkeep")
	sim.resources[&"mudbrick"] = 200.0
	sim.resources[&"bitumen"] = 50.0
	check(sim.dig_canal(site.x, site.y))
	var per_tile := float(bal["canal_bitumen_per_tile_year"]) / 360.0
	check_near(float(sim.upkeep_report()["bitumen"]), per_tile, 0.000001, "one tile")
	check(sim.place_sluice(site.x, site.y))
	var per_gate := float(bal["sluice_bitumen_per_year"]) / 360.0
	check_near(float(sim.upkeep_report()["bitumen"]), per_gate, 0.000001, "a sluice gate costs more")
	var bitumen := sim.resource(&"bitumen")
	sim.step_day()
	check_near(sim.resource(&"bitumen"), bitumen - per_gate, 0.0001, "paid daily")
	check(not sim.modifier_sources.has(&"upkeep_canals"))

	sim.resources[&"bitumen"] = 0.0
	var flow_before: float = sim.mod(&"river_flow_add")
	for i in int(bal["disrepair_days"]):
		sim.resources[&"barley"] = 400.0
		sim.resources[&"mudbrick"] = 100.0
		sim.step_day()
	check_near(sim.canal_disrepair, 1.0, 0.0001, "a year without bitumen")
	check_near(sim.mod(&"river_flow_add") - flow_before, float(bal["canal_disrepair_flow"]), 0.0001, "leaking canals carry less water")
	check_near(float(sim.upkeep_report()["canal_flow_penalty"]), float(bal["canal_disrepair_flow"]), 0.0001)
	check_near(sim.hydro_flow_add, sim.mod(&"river_flow_add"), 0.0001, "hydrology follows the leak")
	sim.resources[&"bitumen"] = 50.0
	for i in int(bal["disrepair_days"]):
		sim.resources[&"barley"] = 400.0
		sim.resources[&"mudbrick"] = 100.0
		sim.step_day()
	check_near(sim.canal_disrepair, 0.0, 0.0001, "caulked again")
	check(not sim.modifier_sources.has(&"upkeep_canals"), "the penalty is lifted")


func test_army_takes_workers_and_upkeep() -> void:
	var sim := _sim()
	var bal := _bal("upkeep")
	var army := FakeArmy.new()
	sim.military = army
	var share := float(_bal("workforce")["share"])
	var civilians := int(floor(sim.population * share))
	check_eq(sim.workforce_total(), civilians, "no soldiers: everyone of working age works")
	army.men = 6
	army.bill = {"barley": 1.5, "silver": 0.5}
	sim.reallocate_workforce()
	check_eq(sim.workforce_total(), civilians - 6, "soldiers do not work")
	check(sim.workforce_assigned() + sim.workforce_builders() + sim.workforce_idle() == sim.workforce_total(), "workforce adds up")
	army.men = 1000
	check_eq(sim.workforce_total(), 0, "never negative")
	# The real army announces roster changes; the workforce follows at once, even when paused.
	var real := GameSim.new()
	real.new_campaign(7)
	check(real.military.has_signal(&"roster_changed") and real.military.roster_changed.is_connected(real.reallocate_workforce),
			"roster_changed is wired to reallocate_workforce")
	var restored := GameSim.new()
	restored.from_dict(JSON.parse_string(JSON.stringify(real.to_dict())))
	check(restored.military.roster_changed.is_connected(restored.reallocate_workforce), "also after a load")
	army.men = 6
	check_eq(sim.upkeep_report()["army"], {"barley": 1.5, "silver": 0.5})

	sim.resources[&"silver"] = 10.0
	sim.resources[&"barley"] = 400.0
	sim.step_day()
	check_near(sim.resource(&"silver"), 9.5, 0.0001, "pay")
	check(float(sim.production_report()["barley"]["consumed"]) >= 1.5 + sim.ration_need() - 0.0001, "rations for the army on top of the city's")
	check_eq(sim.army_unpaid_days, 0)

	# No silver: warnings, an unrest factor, then desertion.
	var notices: Array = []
	sim.notice.connect(func(kind: StringName, text: String) -> void: notices.append([kind, text]))
	sim.resources[&"silver"] = 0.0
	var grace := int(bal["army_grace_days"])
	for i in grace:
		sim.resources[&"barley"] = 400.0
		sim.step_day()
	check_eq(sim.army_unpaid_days, grace)
	check_eq(army.deserted, 0, "the grace period holds them")
	var factor_found := false
	for factor: Dictionary in sim.civic_factors():
		if factor["label"] == "Unpaid soldiers":
			factor_found = float(factor["unrest"]) > 0.0
	check(factor_found, "unpaid soldiers stir unrest")
	for i in int(bal["army_desert_every_days"]):
		sim.resources[&"barley"] = 400.0
		sim.step_day()
	check(army.deserted >= 1, "soldiers desert")
	var warned := false
	var crisis := false
	for n: Array in notices:
		warned = warned or String(n[1]).contains("not been paid")
		crisis = crisis or (n[0] == &"crisis" and String(n[1]).contains("deserted"))
	check(warned and crisis, "warning first, then the desertion notice")
	# Paid again: the arrears are forgotten.
	sim.resources[&"silver"] = 500.0
	for i in 30:
		sim.resources[&"barley"] = 400.0
		sim.step_day()
	check_eq(sim.army_unpaid_days, 0)


# --- Persistence ---------------------------------------------------------------------------

## Structural comparison of two parsed saves. Godot's JSON number parser is not exact to the
## last bit for every double, so numbers are compared to a relative 1e-9; keys, order of
## arrays, strings and booleans must match exactly. Returns the first difference ("" = same).
func _difference(a: Variant, b: Variant, path: String = "") -> String:
	if a is Dictionary and b is Dictionary:
		for key: Variant in a:
			if not b.has(key):
				return "%s/%s missing after load" % [path, key]
			var inner := _difference(a[key], b[key], "%s/%s" % [path, key])
			if inner != "":
				return inner
		for key: Variant in b:
			if not a.has(key):
				return "%s/%s appeared after load" % [path, key]
		return ""
	if a is Array and b is Array:
		if a.size() != b.size():
			return "%s: %d entries became %d" % [path, a.size(), b.size()]
		for i in a.size():
			var inner := _difference(a[i], b[i], "%s/%d" % [path, i])
			if inner != "":
				return inner
		return ""
	if (a is float or a is int) and (b is float or b is int):
		var scale := maxf(1.0, maxf(absf(float(a)), absf(float(b))))
		return "" if absf(float(a) - float(b)) <= 1e-9 * scale else "%s: %s became %s" % [path, a, b]
	if typeof(a) != typeof(b) or a != b:
		return "%s: %s became %s" % [path, str(a).left(40), str(b).left(40)]
	return ""


func test_new_state_survives_save_and_load() -> void:
	var sim := GameSim.new()
	sim.new_campaign(99)
	var town := Town.new(sim)
	for i in 500:
		town.play_day()
	# Exercise every new piece of state: bazaar stock, a half-built barge, arrears, hunger.
	sim.resources[&"silver"] = 200.0
	sim.techs.grant(sim, &"ark_hull_waterproofing", true)
	var quay_spot := sim.find_build_spot(&"quay", MapGenerator.start_tile(sim.grid), 64, 0, true)
	if quay_spot.x >= 0:
		sim.spawn_building(&"quay", quay_spot.x, quay_spot.y, 0, true)
		check(sim.buy_resource(&"copper", 3.0), "the bazaar sells a little copper")
	var slip := sim.find_build_spot(&"great_barge", MapGenerator.start_tile(sim.grid), 64, 0, true)
	if slip.x >= 0:
		var barge := sim.spawn_building(&"great_barge", slip.x, slip.y, 0, false)
		barge.progress = 0.4
	# Forty lean days: no workshops, the fields at rest, empty stores.
	for type: StringName in [&"kiln", &"reed_yard"]:
		for b: BuildingInstance in sim.buildings_of_type(type):
			sim.demolish(b.id)
	for b: BuildingInstance in sim.buildings_of_type(&"barley_terrace"):
		sim.set_farm_mode(b.id, BasinGrid.FarmMode.FALLOW)
	for i in 40:
		sim.resources[&"mudbrick"] = 0.0
		sim.resources[&"bitumen"] = 0.0
		sim.resources[&"barley"] = 0.0
		sim.step_day()
	check(sim.disrepair > 0.0, "building arrears to save")
	check(sim.canal_disrepair > 0.0 or sim.grid.canal.count(1) == 0, "canal arrears to save")
	check(sim.famine_memory > 0.0 and sim.want_memory > 0.0, "hunger to remember")
	check(sim.market_stock(&"copper") < float(_bal("trade")["bazaar_stock_max"]["copper"]) or quay_spot.x < 0, "a depleted bazaar to save")

	var text := JSON.stringify(sim.to_dict(), "", true, true)
	var restored := GameSim.new()
	restored.from_dict(JSON.parse_string(text))
	var again := JSON.stringify(restored.to_dict(), "", true, true)
	check_eq(_difference(JSON.parse_string(text), JSON.parse_string(again)), "", "save -> load -> save keeps every value")
	check_near(restored.disrepair, sim.disrepair, 1e-9)
	check_near(restored.canal_disrepair, sim.canal_disrepair, 1e-9)
	check_near(restored.famine_memory, sim.famine_memory, 1e-9)
	check_near(restored.want_memory, sim.want_memory, 1e-9)
	check_eq(restored.army_unpaid_days, sim.army_unpaid_days)
	check_near(restored.market_stock(&"copper"), sim.market_stock(&"copper"), 1e-9)
	check_near(restored.storage_capacity(&"barley"), sim.storage_capacity(&"barley"), 1e-9)
	check_eq(JSON.stringify(restored.upkeep_report()).length() > 0, true)
	check_eq(JSON.stringify(restored.ark_status().keys()), JSON.stringify(sim.ark_status().keys()), "the barge is restored")
	# ...and both copies play on the same way.
	for i in 60:
		sim.step_day()
		restored.step_day()
	check_eq(restored.population, sim.population, "same population 60 days later")
	check_eq(restored.outcome, sim.outcome)
	for id: StringName in GameSim.RESOURCE_IDS:
		check_near(restored.resource(id), sim.resource(id), 1e-6, "same %s 60 days later" % id)
	check_near(restored.unrest, sim.unrest, 1e-6)
	check_near(restored.disrepair, sim.disrepair, 1e-6)


func test_settled_state_saves_byte_for_byte() -> void:
	# The cheap exact check: a fresh campaign with the new state at round values.
	var sim := _sim(3)
	sim.disrepair = 0.25
	sim.canal_disrepair = 0.5
	sim.army_unpaid_days = 4
	sim.famine_memory = 12.0
	sim.want_memory = 7.5
	sim.bazaar_stock = {"copper": 2.5}
	sim.day_lost = {"barley": 1.5}
	check_eq(sim.peak_population, sim.population, "the peak starts at the first settlers")
	sim.peak_population = sim.population + 25
	var text := JSON.stringify(sim.to_dict())
	var restored := GameSim.new()
	restored.from_dict(JSON.parse_string(text))
	check_eq(JSON.stringify(restored.to_dict()), text, "save -> load -> save is byte-identical")
	check_near(restored.disrepair, 0.25)
	check_near(restored.canal_disrepair, 0.5)
	check_eq(restored.army_unpaid_days, 4)
	check_near(restored.famine_memory, 12.0)
	check_near(restored.want_memory, 7.5)
	check_near(restored.market_stock(&"copper"), 2.5)
	check_eq(restored.peak_population, sim.population + 25, "the peak population is saved")
	# It follows growth (also from effects) and never falls.
	restored.apply_effects({"population": 40})
	check_eq(restored.peak_population, restored.population)
	restored.apply_effects({"population": -30})
	restored.resources[&"barley"] = 400.0
	restored.step_day()
	check_eq(restored.peak_population, sim.population + 40, "losses do not lower the peak")
	var old_save: Dictionary = JSON.parse_string(text)
	old_save.erase("peak_population")
	var legacy := GameSim.new()
	legacy.from_dict(old_save)
	check_eq(legacy.peak_population, legacy.population, "older saves start from the current population")
	sim.new_campaign(3)
	check_near(sim.disrepair, 0.0)
	check_near(sim.famine_memory, 0.0)
	check_eq(sim.army_unpaid_days, 0)
	check_eq(sim.bazaar_stock, {}, "a new campaign resets the new state")
