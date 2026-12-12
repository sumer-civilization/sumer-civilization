extends "res://tests/test_case.gd"

const GameSim := preload("res://scripts/sim/game_sim.gd")
const BasinGrid := preload("res://scripts/sim/basin_grid.gd")


func _new_sim() -> GameSim:
	var sim := GameSim.new()
	sim.new_campaign(7)
	return sim


func test_calendar() -> void:
	var sim := _new_sim()
	check_eq(sim.year(), 1)
	check_eq(sim.act(), 1)
	for i in GameSim.DAYS_PER_YEAR * 8:
		if i % 30 == 0:
			sim.resources[&"barley"] = 400.0  # an idle ruler is deposed long before Act II: keep the town fed
		sim.step_day()
	check_eq(sim.outcome, &"", "a fed town keeps its ruler")
	check_eq(sim.year(), 9)
	check_eq(sim.act(), 2)


func test_modifiers_multiply_and_add() -> void:
	var sim := _new_sim()
	check_near(sim.mod(&"kiln_output_mult"), 1.0)
	check_near(sim.mod(&"river_flow_add"), 0.0)
	sim.set_modifier_source(&"a", {"kiln_output_mult": 1.25, "river_flow_add": 25})
	sim.set_modifier_source(&"b", {&"kiln_output_mult": 2.0, &"river_flow_add": -10})
	check_near(sim.mod(&"kiln_output_mult"), 2.5)
	check_near(sim.mod(&"river_flow_add"), 15.0)
	sim.remove_modifier_source(&"a")
	check_near(sim.mod(&"kiln_output_mult"), 2.0)


func test_place_and_demolish_building() -> void:
	var sim := _new_sim()
	var spot := _find_spot(sim, &"house")
	check(spot.x >= 0, "a house should fit somewhere")
	var before := sim.resource(&"mudbrick")
	var id := sim.place_building(&"house", spot.x, spot.y)
	check(id > 0)
	check(sim.resource(&"mudbrick") < before, "cost charged")
	check_eq(sim.grid.building_at(spot.x + 1, spot.y + 1), id)
	check(not sim.can_place(&"house", spot.x, spot.y)["ok"], "occupied")
	check(sim.demolish(id))
	check_eq(sim.grid.building_at(spot.x, spot.y), 0)


func test_save_round_trip() -> void:
	var sim := _new_sim()
	var spot := _find_spot(sim, &"house")
	sim.place_building(&"house", spot.x, spot.y)
	for i in 30:
		sim.step_day()
	var json := JSON.stringify(sim.to_dict())
	var restored := GameSim.new()
	restored.from_dict(JSON.parse_string(json))
	check_eq(restored.day, sim.day)
	check_eq(restored.buildings.size(), sim.buildings.size())
	check_eq(restored.grid.elevation, sim.grid.elevation)
	check_eq(restored.grid.building, sim.grid.building)
	check_near(restored.resource(&"mudbrick"), sim.resource(&"mudbrick"))
	check_eq(JSON.stringify(restored.to_dict()), json, "second save identical")


func test_save_round_trip_with_economy_state() -> void:
	var sim := _new_sim()
	sim.story_enabled = false  # the economy alone; the story systems test their own saves
	sim.resources[&"mudbrick"] = 500.0
	sim.flags["tablets_found"] = 3          # whole numbers must survive JSON too
	sim.set_modifier_source(&"test", {"kiln_output_mult": 2, "river_flow_add": -5})
	sim.set_job_priority(&"kiln", 3)
	sim.add_chronicle(&"event", "A test was carved into clay.")
	var kiln_spot := _find_spot(sim, &"kiln")
	var kiln_id := sim.place_building(&"kiln", kiln_spot.x, kiln_spot.y)
	var house_spot := _find_spot(sim, &"house")
	var house_id := sim.place_building(&"house", house_spot.x, house_spot.y)
	for i in 20:
		sim.step_day()
	check(sim.building(house_id).is_built(), "house finished")
	check(sim.upgrade_building(house_id), "upgrade under way while saving")
	var site := _find_spot(sim, &"house")
	sim.place_building(&"house", site.x, site.y)  # a fresh building site
	for i in 3:
		sim.step_day()
	var json := JSON.stringify(sim.to_dict())
	var restored := GameSim.new()
	restored.from_dict(JSON.parse_string(json))
	check_eq(JSON.stringify(restored.to_dict()), json, "save -> load -> save is byte-identical")
	check_eq(restored.get_job_priority(&"kiln"), 3)
	check(restored.building(house_id).is_upgrading(), "upgrade restored")
	check_near(restored.building(house_id).upgrade_progress, sim.building(house_id).upgrade_progress)
	check_eq(restored.building(kiln_id).workers, sim.building(kiln_id).workers, "job assignment restored")
	check_eq(restored.workforce_idle(), sim.workforce_idle())
	check_near(restored.resource_rate(&"mudbrick"), sim.resource_rate(&"mudbrick"))
	check_near(restored.mod(&"kiln_output_mult"), 2.0)
	check_eq(int(restored.flags["tablets_found"]), 3)
	check_eq(restored.chronicle.size(), sim.chronicle.size())
	check_eq(typeof(restored.chronicle[0]["day"]), TYPE_INT, "chronicle days stay integers")
	# The loaded campaign plays on exactly like the original.
	for i in 60:
		sim.step_day()
		restored.step_day()
	check_eq(restored.population, sim.population)
	check_eq(restored.building(house_id).level, sim.building(house_id).level)
	for id in GameSim.RESOURCE_IDS:
		check_near(restored.resource(id), sim.resource(id), 0.000001, "%s after 60 more days" % id)
	check_near(restored.devotion, sim.devotion, 0.000001)
	check_near(restored.unrest, sim.unrest, 0.000001)
	check_eq(restored.grid.salinity, sim.grid.salinity, "salinity identical")
	check_eq(restored.grid.moisture, sim.grid.moisture, "moisture identical")


func test_new_campaign_resets_everything() -> void:
	var sim := _new_sim()
	var first := JSON.stringify(sim.to_dict())
	var spot := _find_spot(sim, &"house")
	sim.place_building(&"house", spot.x, spot.y)
	sim.set_job_priority(&"kiln", 0)
	sim.flags["x"] = true
	for i in 40:
		sim.step_day()
	sim.new_campaign(7)
	check_eq(JSON.stringify(sim.to_dict()), first, "new_campaign on a used sim equals a fresh one")


func test_effects_block() -> void:
	var sim := _new_sim()
	var before_barley := sim.resource(&"barley")
	var before_pop := sim.population
	var before_devotion := sim.devotion
	var pops: Array = []
	sim.population_changed.connect(func(p: int) -> void: pops.append(p))
	sim.apply_effects({
		"resources": {"barley": -50, "silver": 20}, "devotion": 5, "unrest": -3, "population": 10,
		"flags": {"spared_umma_refugees": true},
		"modifiers": {"decree_corvee": {"kiln_output_mult": 1.25, "unrest_base_add": 12}},
		"notice": "short", "chronicle": "line",
	})
	check_near(sim.resource(&"barley"), before_barley - 50.0)
	check_eq(sim.population, before_pop + 10)
	check_eq(pops, [before_pop + 10], "population_changed emitted")
	check_near(sim.devotion, before_devotion + 5.0)
	check(sim.flags["spared_umma_refugees"])
	check_near(sim.mod(&"kiln_output_mult"), 1.25 * _without(sim, &"decree_corvee", &"kiln_output_mult"))
	check_eq(sim.chronicle[sim.chronicle.size() - 1]["text"], "line")
	sim.apply_effects({"modifiers": {"decree_corvee": null}})
	check(not sim.modifier_sources.has(&"decree_corvee"), "null removes the source")


func _without(sim: GameSim, source: StringName, key: StringName) -> float:
	var saved: Dictionary = sim.modifier_sources[source]
	sim.remove_modifier_source(source)
	var value := sim.mod(key)
	sim.set_modifier_source(source, saved)
	return value


func _find_spot(sim: GameSim, type: StringName) -> Vector2i:
	for y in BasinGrid.SIZE:
		for x in BasinGrid.SIZE:
			if sim.can_place(type, x, y)["ok"]:
				return Vector2i(x, y)
	return Vector2i(-1, -1)
