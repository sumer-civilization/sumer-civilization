extends "res://tests/test_case.gd"
## The shared conditions / effects vocabulary (conditions.gd) and its extensions: counters,
## Me tablets, start_event / end_event, raids fought through a petition, random outcome rolls.

const GameSim := preload("res://scripts/sim/game_sim.gd")
const BuildingInstance := preload("res://scripts/sim/building_instance.gd")
const Conditions := preload("res://scripts/sim/conditions.gd")

const YEAR := 360


func _new_sim(p_seed: int = 7, deity: StringName = &"inanna") -> GameSim:
	var sim := GameSim.new()
	sim.new_campaign(p_seed, deity)
	return sim


func _add_building(sim: GameSim, type: StringName, level: int = 1) -> BuildingInstance:
	var b := BuildingInstance.new()
	b.id = 9000 + sim.buildings.size()
	b.type = type
	b.x = 3
	b.y = 3
	b.level = level
	sim.buildings[b.id] = b
	return b


func test_conditions_on_calendar_deity_and_meters() -> void:
	var sim := _new_sim(7, &"utu")
	check(Conditions.holds(sim, {}), "an empty block always holds")
	check(Conditions.holds(sim, {"acts": [1], "max_year": 8, "deity": ["utu", "enki"]}))
	check(not Conditions.holds(sim, {"acts": [2, 3]}))
	check(not Conditions.holds(sim, {"min_year": 2}))
	check(not Conditions.holds(sim, {"deity": ["enki"]}))
	sim.day = 9 * YEAR
	check(Conditions.holds(sim, {"acts": [2], "min_year": 10, "max_year": 10}))
	sim.devotion = 60.0
	sim.unrest = 30.0
	sim.population = 50
	check(Conditions.holds(sim, {"min_devotion": 60, "max_devotion": 60, "min_unrest": 30, "max_unrest": 30, "min_population": 50, "max_population": 50}))
	check(not Conditions.holds(sim, {"min_devotion": 61}))
	check(not Conditions.holds(sim, {"max_unrest": 29}))
	check(not Conditions.holds(sim, {"min_population": 51}))
	sim.resources[&"barley"] = 59.0
	check(not Conditions.holds(sim, {"min_resources": {"barley": 60}}))
	check(Conditions.holds(sim, {"max_resources": {"barley": 60}}))
	check_eq(Conditions.explain(sim, {"min_resources": {"barley": 60}}), "Needs 60 Barley.")
	check_eq(Conditions.explain(sim, {"min_resources": {"barley": 50}}), "", "no reason when it holds")
	check(Conditions.explain(sim, {"techs_all": ["temple_medicine"]}).contains("Temple Medicine"))
	check(Conditions.explain(sim, {"min_counters": {"me_tablets": 5}}).contains("5 Sacred Me tablets"))
	check(Conditions.explain(sim, {"flags_all": ["no_such_flag"]}) != "")


func test_conditions_on_flags_and_buildings() -> void:
	var sim := _new_sim()
	sim.flags["a"] = true
	sim.flags["b"] = false
	sim.flags["c"] = "chosen"
	sim.flags["n"] = 3.0
	check(Conditions.holds(sim, {"flags_all": ["a", "c", "n"], "flags_none": ["b", "zzz"], "flags_any": ["b", "a"]}))
	check(not Conditions.holds(sim, {"flags_all": ["a", "b"]}))
	check(not Conditions.holds(sim, {"flags_any": ["b", "zzz"]}))
	check(not Conditions.holds(sim, {"flags_none": ["c"]}))
	check(Conditions.holds(sim, {"min_counters": {"n": 3}, "max_counters": {"n": 3}}))
	check(not Conditions.holds(sim, {"min_counters": {"n": 4}}))
	check(not Conditions.holds(sim, {"has_building": "foundry"}))
	check(Conditions.explain(sim, {"has_building": "foundry"}).contains("Bronze Foundry"), "reason names the building")
	var foundry := _add_building(sim, &"foundry")
	check(Conditions.holds(sim, {"has_building": "foundry"}))
	check(Conditions.holds(sim, {"has_building": {"type": "foundry", "min_count": 1}}))
	check(not Conditions.holds(sim, {"has_building": {"type": "foundry", "min_count": 2}}))
	check(not Conditions.holds(sim, {"has_building": {"type": "foundry", "min_level": 2}}))
	check(not Conditions.holds(sim, {"has_building": ["foundry", "infirmary"]}), "a list needs every building")
	foundry.progress = 0.5
	check(not Conditions.holds(sim, {"has_building": "foundry"}), "unfinished buildings do not count")
	foundry.progress = 1.0
	foundry.flooded = true
	check(Conditions.holds(sim, {"has_building": "foundry"}))
	check(not Conditions.holds(sim, {"has_building": {"type": "foundry", "dry": true}}), "dry excludes flooded buildings")


func test_effect_extensions() -> void:
	var sim := _new_sim()
	var notices: Array = []
	sim.notice.connect(func(kind: StringName, text: String) -> void: notices.append([kind, text]))
	var lines := sim.chronicle.size()
	Conditions.apply(sim, {
		"resources": {"cedar": 12}, "flags": {"x": true, "y": true}, "clear_flags": ["y"],
		"counters": {"omens_read": 2}, "me_tablets": 2,
		"modifiers": {"story_test": {"barley_yield_mult": 1.5}},
		"notice": "A test notice", "notice_kind": "crisis", "chronicle": "A test line",
	}, &"petition")
	check_near(sim.resource(&"cedar"), 12.0)
	check(Conditions.flag(sim, "x") and not sim.flags.has("y"), "flags set and cleared")
	check_eq(Conditions.counter(sim, "omens_read"), 2)
	check_eq(Conditions.me_tablets(sim), 2)
	check(sim.flags["me_tablets"] is float, "counters are stored as floats for JSON")
	check_near(sim.mod(&"barley_yield_mult"), 1.5 * 1.2, 0.0001, "modifier source registered (on top of the first silt)")
	check(notices.has([&"crisis", "A test notice"]), "notice with its kind")
	check_eq(sim.chronicle.size(), lines + 1)
	check_eq(String(sim.chronicle[lines]["kind"]), "petition")
	Conditions.apply(sim, {"me_tablets": -5})
	check_eq(Conditions.me_tablets(sim), 0, "counters never go below zero")
	# Events can be started and ended by effects.
	check(not sim.timeline.is_active(&"anzu_storm"))
	Conditions.apply(sim, {"start_event": "anzu_storm"})
	check(sim.timeline.is_active(&"anzu_storm"), "start_event")
	check(Conditions.flag(sim, "event_anzu_storm"))
	check(sim.mod(&"devotion_gain_mult") < 1.0, "event modifiers registered")
	Conditions.apply(sim, {"end_event": "anzu_storm"})
	check(not sim.timeline.is_active(&"anzu_storm") and sim.timeline.is_done(&"anzu_storm"), "end_event")
	check_near(sim.mod(&"devotion_gain_mult"), 1.0, 0.0001, "event modifiers removed")
	check(not sim.timeline.start_event(sim, &"anzu_storm"), "a finished event does not start again")
	check_eq(Conditions.merge_modifiers({"a_mult": 2.0, "b_add": 1.0}, {"a_mult": 1.5, "b_add": 2.0, "c_add": 4.0}), {"a_mult": 3.0, "b_add": 3.0, "c_add": 4.0})


func test_raid_fought_through_a_petition() -> void:
	var sim := _new_sim()
	sim.flags["downstream_hostile"] = true
	sim.resources[&"barley"] = 400.0
	sim.resources[&"silver"] = 10.0
	sim.resources[&"bronze"] = 0.0
	check(sim.narrative.is_eligible(sim, "downstream_river_raid"), "seizing the sluices brings war-barges")
	check(sim.narrative.raise_now(sim, "downstream_river_raid"))
	var options: Array = sim.narrative.active_petition["options"]
	check(options[0]["available"] and not options[1]["available"], "cannot buy them off without silver")
	var people := sim.population
	check(sim.narrative.resolve(sim, 0))
	check(Conditions.flag(sim, "quay_plundered") != Conditions.flag(sim, "river_raid_repelled"), "the raid was resolved one way or the other")
	if Conditions.flag(sim, "quay_plundered"):
		check(sim.resource(&"barley") < 400.0 and sim.population <= people, "an undefended quay is plundered")
	var battle := false
	for entry: Dictionary in sim.chronicle:
		if String(entry["kind"]) == "battle" and String(entry["text"]).contains("war-barges"):
			battle = true
	check(battle, "the battle is written into the chronicle")
	check(not sim.narrative.is_eligible(sim, "downstream_river_raid"), "repeatable petitions respect their cooldown")
	sim.day += 1260
	check(sim.narrative.is_eligible(sim, "downstream_river_raid"), "and return after it")


func test_rolls_are_seeded() -> void:
	var outcomes: Array = []
	for attempt in 2:
		var sim := _new_sim(99)
		sim.resources[&"bronze"] = 40.0
		sim.resources[&"barley"] = 300.0
		sim.narrative.raise_now(sim, "humbaba_cedar_road")
		check(sim.narrative.resolve(sim, 0))
		check_near(sim.resource(&"bronze"), 25.0, 0.0001, "the stake is paid either way")
		outcomes.append([Conditions.flag(sim, "cedar_route_open"), sim.resource(&"cedar"), sim.population])
	check_eq(outcomes[0], outcomes[1], "same seed, same fortune")
	# Over many seeds both fortunes occur.
	var wins := 0
	for s in 24:
		var sim := _new_sim(1000 + s)
		sim.resources[&"bronze"] = 40.0
		sim.resources[&"barley"] = 300.0
		sim.narrative.raise_now(sim, "humbaba_cedar_road")
		sim.narrative.resolve(sim, 0)
		if Conditions.flag(sim, "cedar_route_open"):
			wins += 1
			check(sim.resource(&"cedar") >= 60.0, "success brings cedar")
	check(wins >= 10 and wins < 24, "the expedition usually succeeds, not always (%d of 24)" % wins)
