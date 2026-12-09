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
		sim.step_day()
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


func _find_spot(sim: GameSim, type: StringName) -> Vector2i:
	for y in BasinGrid.SIZE:
		for x in BasinGrid.SIZE:
			if sim.can_place(type, x, y)["ok"]:
				return Vector2i(x, y)
	return Vector2i(-1, -1)
