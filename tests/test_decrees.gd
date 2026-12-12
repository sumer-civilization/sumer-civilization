extends "res://tests/test_case.gd"
## Book of Royal Decrees: pacing, irreversibility, conditions, effects and persistence.

const GameSim := preload("res://scripts/sim/game_sim.gd")
const BuildingInstance := preload("res://scripts/sim/building_instance.gd")
const Decrees := preload("res://scripts/sim/decrees.gd")
const Conditions := preload("res://scripts/sim/conditions.gd")

const YEAR := 360


func _new_sim(p_seed: int = 7, deity: StringName = &"inanna") -> GameSim:
	var sim := GameSim.new()
	sim.new_campaign(p_seed, deity)
	return sim


func _advance(sim: GameSim, days: int) -> void:
	for i in days:
		sim.day += 1
		sim.timeline.on_day(sim)
		sim.decrees.on_day(sim)
		sim.techs.on_day(sim)
		sim.narrative.on_day(sim)


func _option(sim: GameSim, dilemma: StringName, option: StringName) -> Dictionary:
	return sim.decrees.option(dilemma, option)


func test_first_decree_from_year_two() -> void:
	var sim := _new_sim()
	check(sim.decrees.all_dilemmas().size() >= 8, "at least eight dilemmas")
	check(not sim.decrees.can_enact(sim), "no decree in year 1")
	check_eq(sim.decrees.days_until_next(sim), YEAR)
	check(not sim.decrees.enact(sim, &"labor_mandate", &"corvee_shift_law"), "enact refused in year 1")
	check(sim.decrees.enacted.is_empty())
	var notices: Array = []
	sim.notice.connect(func(_kind: StringName, text: String) -> void: notices.append(text))
	_advance(sim, YEAR - 1)
	check(not sim.decrees.can_enact(sim), "still locked on the last day of year 1")
	_advance(sim, 1)
	check(sim.decrees.can_enact(sim), "first decree from year 2")
	check_eq(sim.decrees.days_until_next(sim), 0)
	var announced := false
	for text: String in notices:
		if text.contains("Royal Decree"):
			announced = true
	check(announced, "the player is told a decree may be carved")


func test_enact_applies_effects_modifiers_flags_and_chronicle() -> void:
	var sim := _new_sim()
	_advance(sim, YEAR)
	var unrest := sim.unrest
	var enacted: Array = []
	sim.decrees.decree_enacted.connect(func(d: StringName, o: StringName) -> void: enacted.append([d, o]))
	check(sim.decrees.enact(sim, &"labor_mandate", &"corvee_shift_law"))
	check_eq(enacted, [[&"labor_mandate", &"corvee_shift_law"]], "signal emitted")
	check_eq(sim.decrees.enacted, {"labor_mandate": "corvee_shift_law"})
	check_eq(sim.decrees.chosen(&"labor_mandate"), &"corvee_shift_law")
	check_near(sim.mod(&"kiln_output_mult"), 1.25, 0.0001, "+25% kiln output")
	check_near(sim.mod(&"construction_speed_mult"), 1.25, 0.0001, "+25% construction")
	check_near(sim.mod(&"unrest_base_add"), 12.0, 0.0001, "+12 permanent unrest")
	check_near(sim.unrest, minf(100.0, unrest + 12.0), 0.0001, "immediate unrest")
	check_eq(String(sim.flags.get("decree_labor_mandate", "")), "corvee_shift_law", "flag records the choice")
	check(Conditions.holds(sim, {"decrees_all": ["labor_mandate:corvee_shift_law"]}))
	check(not Conditions.holds(sim, {"decrees_all": ["labor_mandate:temple_guild_wages"]}))
	check(Conditions.holds(sim, {"decrees_none": ["labor_mandate:temple_guild_wages", "water_crisis"]}))
	var last: Dictionary = sim.chronicle[sim.chronicle.size() - 1]
	check_eq(String(last["kind"]), "decree")
	check(String(last["text"]).contains("Corvée Shift Law"), "chronicle names the decree")


func test_decrees_are_irreversible_and_paced() -> void:
	var sim := _new_sim()
	_advance(sim, YEAR)
	check(sim.decrees.enact(sim, &"salinity_policy", &"enkis_fallow_ordinance"))
	check_near(sim.mod(&"salinity_rate_mult"), 0.5 * 0.6, 0.0001, "fallow ordinance halves salt (on top of the first silt)")
	check(not sim.decrees.can_enact(sim), "the clay must dry before the next decree")
	var wait: int = sim.decrees.days_until_next(sim)
	check(wait >= 2 * YEAR and wait <= 3 * YEAR, "next decree in 2-3 years (%d days)" % wait)
	check(not sim.decrees.enact(sim, &"labor_mandate", &"corvee_shift_law"), "cooldown blocks other dilemmas")
	_advance(sim, wait - 1)
	check(not sim.decrees.can_enact(sim))
	_advance(sim, 1)
	check(sim.decrees.can_enact(sim), "available again after the cooldown")
	check(not sim.decrees.enact(sim, &"salinity_policy", &"double_crop_extraction"), "a carved dilemma cannot be re-decided")
	check(not sim.decrees.enact(sim, &"salinity_policy", &"enkis_fallow_ordinance"), "nor repeated")
	check(not sim.decrees.enact(sim, &"salinity_policy", &"no_such_option"))
	check(not sim.decrees.enact(sim, &"no_such_dilemma", &"x"))
	check_eq(sim.decrees.enacted.size(), 1)
	check(sim.decrees.why_not(sim, &"salinity_policy", &"double_crop_extraction").contains("cannot be undone"))
	check(sim.decrees.enact(sim, &"labor_mandate", &"temple_guild_wages"), "a second dilemma after the wait")
	check_near(sim.mod(&"devotion_base_add"), 10.0, 0.0001)
	check_near(sim.mod(&"bronze_output_mult"), 1.15, 0.0001)
	check_eq(sim.decrees.history.size(), 2)
	for def: Dictionary in sim.decrees.available_dilemmas(sim):
		check(not sim.decrees.is_enacted(StringName(def["id"])), "available dilemmas exclude carved ones")


func test_conditional_dilemmas() -> void:
	var sim := _new_sim()
	sim.decrees.next_available_day = 0
	var ids: Array = []
	for def: Dictionary in sim.decrees.available_dilemmas(sim):
		ids.append(def["id"])
	check(not ids.has("deluge_preparation"), "Deluge Preparation hidden before the warning")
	check(not ids.has("foreign_quarter"), "foreign quarter needs Dilmun contact")
	check(not sim.decrees.enact(sim, &"deluge_preparation", &"barge_of_all_reeds"))
	sim.flags["deluge_warned"] = true
	sim.flags["dilmun_contact"] = true
	ids.clear()
	for def: Dictionary in sim.decrees.available_dilemmas(sim):
		ids.append(def["id"])
	check(ids.has("deluge_preparation") and ids.has("foreign_quarter"))
	check(sim.decrees.enact(sim, &"deluge_preparation", &"barge_of_all_reeds"))
	check_near(sim.mod(&"ark_cost_mult"), 1.6, 0.0001, "+60% ark cost")

	# Scribal schooling needs a standing Edubba.
	var has_edubba := not sim.buildings_of_type(&"edubba").is_empty()
	if not has_edubba:
		check(sim.decrees.why_not(sim, &"scribal_schooling", &"open_edubba") != "")
		var b := BuildingInstance.new()
		b.id = 9001
		b.type = &"edubba"
		b.x = 1
		b.y = 1
		sim.buildings[b.id] = b
	sim.decrees.next_available_day = 0
	check_eq(sim.decrees.why_not(sim, &"scribal_schooling", &"open_edubba"), "")

	# Options with a price need the silver in the treasury.
	sim.resources[&"silver"] = 10.0
	check(not sim.decrees.can_enact_option(sim, &"debt_justice", &"amargi"), "Amargi needs 40 silver")
	check(sim.decrees.why_not(sim, &"debt_justice", &"amargi").contains("Silver"))
	sim.resources[&"silver"] = 50.0
	check(sim.decrees.enact(sim, &"debt_justice", &"amargi"))
	check_near(sim.resource(&"silver"), 10.0, 0.0001, "silver paid")


func test_gdd_decrees_have_the_specified_numbers() -> void:
	var sim := _new_sim()
	var d := sim.decrees
	var corvee: Dictionary = _option(sim, &"labor_mandate", &"corvee_shift_law")["modifiers"]
	check_near(corvee["construction_speed_mult"], 1.25)
	check_near(corvee["kiln_output_mult"], 1.25)
	check_near(corvee["unrest_base_add"], 12.0)
	var wages: Dictionary = _option(sim, &"labor_mandate", &"temple_guild_wages")["modifiers"]
	check_near(wages["devotion_base_add"], 10.0)
	check_near(wages["bronze_output_mult"], 1.15)
	check(float(wages["ration_mult"]) > 1.0, "guild wages cost extra rations")
	var seizure: Dictionary = _option(sim, &"water_crisis", &"upstream_sluice_seizure")
	check_near(seizure["modifiers"]["river_flow_add"], 25.0)
	check(seizure["effects"]["flags"].get("downstream_hostile", false), "rivals turn hostile")
	var sharing: Dictionary = _option(sim, &"water_crisis", &"sacred_water_sharing")
	check(float(sharing["effects"]["resources"]["silver"]) > 0.0 and float(sharing["effects"]["resources"]["copper"]) > 0.0, "tribute")
	var double_crop: Dictionary = _option(sim, &"salinity_policy", &"double_crop_extraction")["modifiers"]
	check_near(double_crop["barley_yield_mult"], 1.35)
	check_near(double_crop["salinity_rate_mult"], 1.5)
	var fallow: Dictionary = _option(sim, &"salinity_policy", &"enkis_fallow_ordinance")["modifiers"]
	check_near(fallow["salinity_rate_mult"], 0.5)
	check(float(fallow["barley_yield_mult"]) < 1.0)
	var chosen: Dictionary = _option(sim, &"deluge_preparation", &"ark_of_the_chosen")
	check(float(chosen["modifiers"]["ark_cost_mult"]) < 1.0, "cheaper ark")
	check(float(chosen["effects"]["unrest"]) >= 20.0, "huge unrest spike")
	var all_reeds: Dictionary = _option(sim, &"deluge_preparation", &"barge_of_all_reeds")
	check_near(all_reeds["modifiers"]["ark_cost_mult"], 1.6)
	check(float(all_reeds["effects"]["devotion"]) >= 15.0, "soaring devotion")
	check_eq(d.dilemma(&"deluge_preparation")["conditions"]["flags_all"], ["deluge_warned"])


func test_sluice_seizure_adds_flow_at_once() -> void:
	var sim := _new_sim()
	sim.decrees.next_available_day = 0
	check(sim.decrees.enact(sim, &"water_crisis", &"upstream_sluice_seizure"))
	check_near(sim.mod(&"river_flow_add"), 25.0, 0.0001)
	check(Conditions.flag(sim, "downstream_hostile"))


func test_save_load_round_trip() -> void:
	var sim := _new_sim()
	_advance(sim, YEAR)
	check(sim.decrees.enact(sim, &"granary_tithe", &"palace_granary"))
	_advance(sim, 100)
	var json := JSON.stringify(sim.to_dict())
	var restored := GameSim.new()
	restored.from_dict(JSON.parse_string(json))
	check_eq(JSON.stringify(restored.decrees.to_dict()), JSON.stringify(sim.decrees.to_dict()), "decree state round-trips")
	check_eq(restored.decrees.enacted, sim.decrees.enacted)
	check_eq(restored.decrees.days_until_next(restored), sim.decrees.days_until_next(sim))
	check_near(restored.mod(&"ration_mult"), 0.9, 0.0001, "modifier restored once, not doubled")
	check(not restored.decrees.enact(restored, &"granary_tithe", &"temple_tithe"), "still irreversible after loading")
	check(not restored.decrees.can_enact(restored), "cooldown survives loading")
