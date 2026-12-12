extends "res://tests/test_case.gd"
## Edubba tech tree: structure, prerequisites, insight drain, completion effects, persistence.

const GameSim := preload("res://scripts/sim/game_sim.gd")
const Conditions := preload("res://scripts/sim/conditions.gd")

const GDD_TREE := {
	"hydraulics": ["Shaduf Water Lifts", "Baked-Brick Levees", "Deep Drainage Channels", "Ark Hull Waterproofing"],
	"metallurgy": ["Copper Spearheads", "Close-Order Phalanx Drill", "Tin-Bronze Alloying", "Kunga Hybrid Breeding"],
	"statecraft": ["Standardized Shekel Weights", "Granary Ledgers", "Dilmun Navigation Charts", "Clay Contract Law"],
	"divination": ["Star-Chart Weather Omens", "Temple Medicine", "Votive Battle Steles", "Mastery of the Me"],
}


func _new_sim(deity: StringName = &"inanna") -> GameSim:
	var sim := GameSim.new()
	sim.new_campaign(7, deity)
	sim.resources[&"insight"] = 0.0
	return sim


## Only the tech subsystem runs, so Insight changes only through the test and the drain.
func _study(sim: GameSim, days: int) -> void:
	for i in days:
		sim.day += 1
		sim.techs.on_day(sim)


func test_tree_matches_the_design_document() -> void:
	var sim := _new_sim()
	check_eq(sim.techs.all_techs().size(), 16, "16 techs")
	var by_school: Dictionary = sim.techs.techs_by_school()
	check_eq(by_school.size(), 4, "4 schools")
	for school: String in GDD_TREE:
		check(by_school.has(school), "school %s" % school)
		var column: Array = by_school.get(school, [])
		check_eq(column.size(), 4, "%s has 4 tiers" % school)
		var previous_cost := 0.0
		for i in column.size():
			var def: Dictionary = column[i]
			check_eq(String(def["name"]), GDD_TREE[school][i], "tier %d of %s" % [i + 1, school])
			check_eq(int(def["tier"]), i + 1)
			check(sim.techs.cost(StringName(def["id"])) > previous_cost, "%s costs more than the tier below" % def["id"])
			previous_cost = sim.techs.cost(StringName(def["id"]))
			var expected_prereq: Array[String] = []
			if i > 0:
				expected_prereq.append(String(column[i - 1]["id"]))
			check_eq(sim.techs.prerequisites(StringName(def["id"])), expected_prereq, "%s prerequisite" % def["id"])


func test_prerequisites_gate_research() -> void:
	var sim := _new_sim()
	check(sim.techs.can_research(sim, &"shaduf_water_lifts"))
	check(not sim.techs.can_research(sim, &"baked_brick_levees"), "tier 2 needs tier 1")
	check(not sim.techs.can_research(sim, &"ark_hull_waterproofing"))
	check(not sim.techs.can_research(sim, &"no_such_tech"))
	check(not sim.techs.start_research(sim, &"baked_brick_levees"))
	check_eq(sim.techs.current, &"")
	check(sim.techs.locked_reason(sim, &"baked_brick_levees").contains("Shaduf Water Lifts"))
	check(sim.techs.start_research(sim, &"shaduf_water_lifts"))
	check_eq(sim.techs.current, &"shaduf_water_lifts")


func test_insight_is_drained_until_the_cost_is_met() -> void:
	var sim := _new_sim()
	var cost: float = sim.techs.cost(&"shaduf_water_lifts")
	check(cost > 0.0)
	var done: Array = []
	sim.techs.tech_researched.connect(func(id: StringName) -> void: done.append(id))
	sim.resources[&"insight"] = cost * 0.5
	_study(sim, 1)
	check_near(sim.resource(&"insight"), cost * 0.5, 0.0001, "nothing drained while idle")
	check(sim.techs.start_research(sim, &"shaduf_water_lifts"))
	_study(sim, 1)
	check_near(sim.resource(&"insight"), 0.0, 0.0001, "available insight drained")
	check_near(sim.techs.progress(&"shaduf_water_lifts"), 0.5, 0.0001, "half way")
	check(not sim.techs.is_researched(&"shaduf_water_lifts"))
	_study(sim, 5)
	check_near(sim.techs.progress(&"shaduf_water_lifts"), 0.5, 0.0001, "no insight, no progress")
	sim.resources[&"insight"] = cost
	_study(sim, 1)
	check(sim.techs.is_researched(&"shaduf_water_lifts"), "completed when the cost is met")
	check_near(sim.resource(&"insight"), cost * 0.5, 0.0001, "only the missing half was taken")
	check_near(sim.techs.progress(&"shaduf_water_lifts"), 1.0)
	check_eq(done, [&"shaduf_water_lifts"], "signal emitted once")
	check_eq(sim.techs.current, &"", "idle after completion")
	check_near(sim.mod(&"max_canal_elevation_add"), 1.0, 0.0001, "Shaduf Lifts raise canals one elevation")
	check(Conditions.flag(sim, "tech_shaduf_water_lifts"), "tech flag set")
	check(Conditions.holds(sim, {"techs_all": ["shaduf_water_lifts"]}))
	check(not Conditions.holds(sim, {"techs_none": ["shaduf_water_lifts"]}))
	var last: Dictionary = sim.chronicle[sim.chronicle.size() - 1]
	check(String(last["text"]).contains("Shaduf Water Lifts"), "chronicle line")
	check(not sim.techs.can_research(sim, &"shaduf_water_lifts"), "cannot research twice")
	check(sim.techs.can_research(sim, &"baked_brick_levees"), "next tier unlocked")
	_study(sim, 3)
	check_near(sim.resource(&"insight"), cost * 0.5, 0.0001, "idle scribes spend nothing")


func test_switching_keeps_invested_insight() -> void:
	var sim := _new_sim()
	sim.resources[&"insight"] = 20.0
	sim.techs.start_research(sim, &"copper_spearheads")
	_study(sim, 1)
	var before: float = sim.techs.progress(&"copper_spearheads")
	check(before > 0.0 and before < 1.0)
	check(sim.techs.start_research(sim, &"star_chart_weather_omens"))
	sim.resources[&"insight"] = 10.0
	_study(sim, 1)
	check_near(sim.techs.progress(&"copper_spearheads"), before, 0.0001, "earlier progress is kept")
	check(sim.techs.progress(&"star_chart_weather_omens") > 0.0)
	sim.techs.cancel_research()
	sim.resources[&"insight"] = 10.0
	_study(sim, 2)
	check_near(sim.resource(&"insight"), 10.0, 0.0001, "nothing drained after cancelling")


func test_key_techs_use_canonical_modifiers() -> void:
	var sim := _new_sim()
	sim.techs.grant(sim, &"star_chart_weather_omens")
	check_near(sim.mod(&"omen_years"), 1.0, 0.0001, "omens one year early")
	var salt: float = sim.mod(&"salinity_rate_mult")
	sim.techs.grant(sim, &"deep_drainage_channels")
	check(sim.mod(&"salinity_rate_mult") < salt, "deep drainage slows salinization")
	check_near(sim.mod(&"drainage_salinity_mult"), 0.1, 0.0001, "deep drainage protects fields beside canals")
	check(not Conditions.flag(sim, "ark_unlocked"))
	sim.techs.grant(sim, &"ark_hull_waterproofing")
	check(Conditions.flag(sim, "ark_unlocked"), "Ark Hull Waterproofing enables the Ark")
	var tablets := Conditions.me_tablets(sim)
	sim.techs.grant(sim, &"mastery_of_the_me")
	check_eq(Conditions.me_tablets(sim), tablets + 1, "Mastery of the Me yields a tablet")
	check(not sim.techs.grant(sim, &"mastery_of_the_me"), "granting twice does nothing")
	check_eq(Conditions.me_tablets(sim), tablets + 1)
	for def: Dictionary in sim.techs.all_techs():
		for key: String in def.get("modifiers", {}):
			check(Conditions.MODIFIER_KEYS.has(key), "%s uses canonical key %s" % [def["id"], key])


func test_grant_tech_effect() -> void:
	var sim := _new_sim()
	Conditions.apply(sim, {"grant_tech": "granary_ledgers"})
	check(sim.techs.is_researched(&"granary_ledgers"), "story rewards can grant techs")
	check_near(sim.mod(&"ration_mult"), 0.9, 0.0001)


func test_save_load_round_trip() -> void:
	var sim := _new_sim(&"enki")
	sim.resources[&"insight"] = 50.0
	check(sim.techs.start_research(sim, &"baked_brick_levees"), "Enki already has tier 1")
	_study(sim, 1)
	var json := JSON.stringify(sim.to_dict())
	var restored := GameSim.new()
	restored.from_dict(JSON.parse_string(json))
	check_eq(JSON.stringify(restored.techs.to_dict()), JSON.stringify(sim.techs.to_dict()), "tech state round-trips")
	check_eq(restored.techs.current, &"baked_brick_levees")
	check(restored.techs.is_researched(&"shaduf_water_lifts"))
	check_near(restored.techs.progress(&"baked_brick_levees"), sim.techs.progress(&"baked_brick_levees"), 0.0001)
	check_near(restored.mod(&"max_canal_elevation_add"), 1.0, 0.0001, "modifier restored once, not doubled")
	var remaining: float = sim.techs.cost(&"baked_brick_levees") * (1.0 - sim.techs.progress(&"baked_brick_levees"))
	restored.resources[&"insight"] = remaining + 5.0
	_study(restored, 1)
	check(restored.techs.is_researched(&"baked_brick_levees"), "research continues after loading")
	check_near(restored.resource(&"insight"), 5.0, 0.001)
