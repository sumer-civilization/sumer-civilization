extends "res://tests/test_case.gd"
## Campaign timeline: deities, scheduled events, the drought, the Deluge curve and the endings.
## The story subsystems are driven directly (day by day) on a real GameSim so the tests do not
## depend on how the economy plays out.

const GameSim := preload("res://scripts/sim/game_sim.gd")
const BasinGrid := preload("res://scripts/sim/basin_grid.gd")
const BuildingInstance := preload("res://scripts/sim/building_instance.gd")
const CampaignTimeline := preload("res://scripts/sim/campaign_timeline.gd")
const Conditions := preload("res://scripts/sim/conditions.gd")
const Deities := preload("res://scripts/sim/deities.gd")
const StoryRaid := preload("res://scripts/sim/story_raid.gd")

const YEAR := 360
const DELUGE_START := 34 * YEAR
const FINAL_DAY := 40 * YEAR - 1

## JSON save of a campaign driven to the eve of the Deluge (built once, reused by the endings).
static var _deluge_eve_save := ""


func _new_sim(p_seed: int = 7, deity: StringName = &"inanna") -> GameSim:
	var sim := GameSim.new()
	sim.new_campaign(p_seed, deity)
	return sim


## Runs only the story subsystems, in the order the sim calls them.
func _advance(sim: GameSim, days: int) -> void:
	for i in days:
		if sim.outcome != &"":
			return
		sim.day += 1
		sim.timeline.on_day(sim)
		sim.decrees.on_day(sim)
		sim.techs.on_day(sim)
		sim.narrative.on_day(sim)


func _advance_to(sim: GameSim, day: int) -> void:
	_advance(sim, day - sim.day)


func _restore(json: String) -> GameSim:
	var sim := GameSim.new()
	sim.from_dict(JSON.parse_string(json))
	return sim


## A campaign on the last day before the waters start to rise (no petitions answered).
func _sim_at_deluge_eve() -> GameSim:
	if _deluge_eve_save == "":
		var sim := _new_sim(11)
		_advance_to(sim, DELUGE_START - 1)
		_deluge_eve_save = JSON.stringify(sim.to_dict())
	return _restore(_deluge_eve_save)


func _add_building(sim: GameSim, type: StringName, x: int, y: int, level: int = 1) -> BuildingInstance:
	var b := BuildingInstance.new()
	b.id = 9000 + sim.buildings.size()
	b.type = type
	b.x = x
	b.y = y
	b.level = level
	b.progress = 1.0
	sim.buildings[b.id] = b
	return b


func _tile_with_elevation(sim: GameSim, lowest: int, highest: int) -> Vector2i:
	for y in BasinGrid.SIZE:
		for x in BasinGrid.SIZE:
			var e := sim.grid.elevation_at(x, y)
			if e >= lowest and e <= highest and not sim.grid.is_channel(x, y):
				return Vector2i(x, y)
	return Vector2i(-1, -1)


func _chronicle_has(sim: GameSim, fragment: String) -> bool:
	for entry: Dictionary in sim.chronicle:
		if String(entry["text"]).contains(fragment):
			return true
	return false


# --- Deities -------------------------------------------------------------------------------

func test_deity_modifiers_applied() -> void:
	var expected := {
		"enki": [&"canal_cost_mult", 0.8], "inanna": [&"hero_power_mult", 1.15],
		"enlil": [&"ziggurat_cost_mult", 0.85], "utu": [&"trade_yield_mult", 1.2],
		"nanna": [&"omen_years", 1.0], "ningirsu": [&"phalanx_defense_mult", 1.12],
	}
	check_eq(Deities.all().size(), 6, "six patron deities")
	for id: String in expected:
		var sim := _new_sim(3, StringName(id))
		check_near(sim.mod(expected[id][0]), expected[id][1], 0.0001, "%s modifier" % id)
		check_eq(String(Deities.definition(StringName(id))["id"]), id)


func test_enki_starts_with_shaduf_lifts() -> void:
	var enki := _new_sim(3, &"enki")
	check(enki.techs.is_researched(&"shaduf_water_lifts"), "Enki starts with Shaduf Lifts")
	check_near(enki.mod(&"max_canal_elevation_add"), 1.0)
	check(Conditions.flag(enki, "tech_shaduf_water_lifts"))
	var enlil := _new_sim(3, &"enlil")
	check(not enlil.techs.is_researched(&"shaduf_water_lifts"))
	check_near(enlil.mod(&"max_canal_elevation_add"), 0.0)


func test_utu_start_effects() -> void:
	var utu := _new_sim(3, &"utu")
	var enlil := _new_sim(3, &"enlil")
	check_near(utu.resource(&"silver") - enlil.resource(&"silver"), 20.0, 0.001, "Utu starts with 20 more silver")


# --- Schedule ------------------------------------------------------------------------------

func test_schedule_is_seeded_and_within_windows() -> void:
	var a := _new_sim(21)
	var b := _new_sim(21)
	var c := _new_sim(22)
	check_eq(a.timeline.schedule, b.timeline.schedule, "same seed, same schedule")
	check(a.timeline.schedule != c.timeline.schedule, "different seed, different schedule")
	for def: Dictionary in CampaignTimeline.all_events():
		var start: Dictionary = def.get("start", {})
		if not start.has("year"):
			continue
		var years: Variant = start["year"]
		var first_year := int(years[0]) if years is Array else int(years)
		var last_year := int(years[1]) if years is Array else int(years)
		for sim: GameSim in [a, c]:
			var day: int = sim.timeline.start_day(StringName(def["id"]))
			check(day >= (first_year - 1) * YEAR and day < last_year * YEAR, "%s starts inside its window" % def["id"])


func test_opening_event_and_act_one() -> void:
	var sim := _new_sim()
	check(sim.timeline.is_active(&"receding_silt"), "The Receding Silt opens the campaign")
	check_near(sim.mod(&"barley_yield_mult"), 1.2, 0.0001, "fertile start")
	check(_chronicle_has(sim, "kingship descended from heaven"), "Act I chronicle line")
	var names: Array = []
	for event: Dictionary in sim.timeline.active_events():
		names.append(event["id"])
		check(event.has("name") and event.has("description"))
	check(names.has("receding_silt"))
	_advance_to(sim, 2 * YEAR + 1)
	check(not sim.timeline.is_active(&"receding_silt"))
	check_near(sim.mod(&"barley_yield_mult"), 1.0, 0.0001, "silt bonus ends after two years")


func test_act_transitions_and_story_flags() -> void:
	var sim := _new_sim()
	var acts: Array = []
	sim.timeline.act_started.connect(func(act: Dictionary) -> void: acts.append(act["act"]))
	_advance_to(sim, 4 * YEAR)
	check(Conditions.flag(sim, "dilmun_contact"), "First Dilmun Sail sets dilmun_contact by year 4")
	_advance_to(sim, 32 * YEAR + 30)
	check_eq(acts, [2, 3, 4], "act transitions announced")
	check(_chronicle_has(sim, "years of bronze and rivalry"))
	check(_chronicle_has(sim, "years of salt and wrath"))
	check(Conditions.flag(sim, "deluge_warned"), "Enki's whisper in year 33")
	check(sim.timeline.is_done(&"enki_whisper"))
	check(sim.timeline.is_done(&"white_harvest"))


# --- Drought -------------------------------------------------------------------------------

func test_drought_lowers_and_restores_river() -> void:
	var sim := _new_sim()
	var started: Array = []
	var ended: Array = []
	sim.timeline.event_started.connect(func(e: Dictionary) -> void: started.append(e["id"]))
	sim.timeline.event_ended.connect(func(e: Dictionary) -> void: ended.append(e["id"]))
	var start: int = sim.timeline.start_day(&"gu_edin_drought")
	check(start >= 11 * YEAR and start < 15 * YEAR, "drought begins in years 12-15")
	_advance_to(sim, start - 1)
	check_near(sim.mod(&"river_level_mult"), 1.0, 0.0001, "normal river before the drought")
	_advance(sim, 1)
	check_near(sim.mod(&"river_level_mult"), 0.7, 0.0001, "30% river drop")
	check(started.has("gu_edin_drought"))
	check(Conditions.holds(sim, {"events_active": ["gu_edin_drought"]}))
	_advance(sim, 2 * YEAR - 1)
	check_near(sim.mod(&"river_level_mult"), 0.7, 0.0001, "still dry on the last day")
	_advance(sim, 1)
	check_near(sim.mod(&"river_level_mult"), 1.0, 0.0001, "river restored after two years")
	check(ended.has("gu_edin_drought"))
	check(Conditions.holds(sim, {"events_done": ["gu_edin_drought"], "events_inactive": ["gu_edin_drought"]}))


func test_water_sharing_costs_flow_only_during_drought() -> void:
	var sim := _new_sim()
	sim.decrees.next_available_day = 0
	check(sim.decrees.enact(sim, &"water_crisis", &"sacred_water_sharing"))
	check_near(sim.mod(&"river_flow_add"), 0.0, 0.0001, "no penalty outside droughts")
	_advance_to(sim, sim.timeline.start_day(&"gu_edin_drought") + 1)
	check_near(sim.mod(&"river_flow_add"), -10.0, 0.0001, "-10 flow during the drought")
	_advance(sim, 2 * YEAR)
	check_near(sim.mod(&"river_flow_add"), 0.0, 0.0001, "penalty ends with the drought")


# --- Omens ---------------------------------------------------------------------------------

func test_forecast_needs_omens_and_clear_skies() -> void:
	var blind := _new_sim(5, &"inanna")
	var seer := _new_sim(5, &"nanna")
	var drought: int = seer.timeline.start_day(&"gu_edin_drought")
	_advance_to(blind, drought - 100)
	_advance_to(seer, drought - 100)
	check(blind.timeline.forecast(blind).is_empty(), "no forecast without omen_years")
	var ids: Array = []
	for omen: Dictionary in seer.timeline.forecast(seer):
		ids.append(omen["id"])
		check(int(omen["days_until"]) > 0 and int(omen["days_until"]) <= YEAR)
	check(ids.has("gu_edin_drought"), "the drought is foretold within a year")
	check(_chronicle_has(seer, "star-readers foretell"), "omen written to the chronicle")
	# During the Anzu Storm the star-readers are blind, until the bird is dealt with.
	_advance_to(seer, seer.timeline.start_day(&"anzu_storm") + 1)
	check(seer.timeline.is_active(&"anzu_storm"))
	seer.set_modifier_source(&"test_far_sight", {"omen_years": 20})
	check(seer.timeline.forecast(seer).is_empty(), "no omens during the Anzu Storm")
	seer.flags["anzu_slain"] = true
	_advance(seer, 1)
	check(not seer.timeline.is_active(&"anzu_storm"), "the storm ends when Anzu is slain")
	check(not seer.timeline.forecast(seer).is_empty(), "omens return")


# --- Deluge --------------------------------------------------------------------------------

func test_deluge_curve_milestones() -> void:
	var def := CampaignTimeline.event_def(&"great_deluge")
	var last := FINAL_DAY - DELUGE_START
	check_near(CampaignTimeline.flood_level_at(&"great_deluge", 0), BasinGrid.BASE_WATER_LEVEL, 0.0001, "starts at the base level")
	var previous := CampaignTimeline.flood_level_at(&"great_deluge", 0)
	var crossing := {0: -1, 1: -1, 2: -1}
	var monotonic := true
	var highest := previous
	for day in range(1, last + 1):
		var level := CampaignTimeline.flood_level_at(&"great_deluge", day)
		if level < previous - 0.00001:
			monotonic = false
		for elevation: int in crossing:
			if crossing[elevation] < 0 and level > float(elevation):
				crossing[elevation] = day
		highest = maxf(highest, level)
		previous = level
	check(monotonic, "the water never falls")
	check(crossing[0] > 0 and crossing[0] < YEAR, "elevation 0 drowns during year 35 (day %d)" % crossing[0])
	check(crossing[1] >= 3 * YEAR and crossing[1] < 4 * YEAR, "elevation 1 drowns in year 38 (day %d)" % crossing[1])
	check(crossing[2] >= 5 * YEAR and crossing[2] <= last, "elevation 2 drowns in the last year (day %d)" % crossing[2])
	check(highest < 3.0, "the peak stays below elevation 3")
	check(highest > 2.5, "the peak comes close to the high mounds")
	check_near(CampaignTimeline.flood_level_at(&"great_deluge", last), highest, 0.0001, "peak on the final day")
	var final_week := highest - CampaignTimeline.flood_level_at(&"great_deluge", last - 7)
	var week_before := CampaignTimeline.flood_level_at(&"great_deluge", last - 7) - CampaignTimeline.flood_level_at(&"great_deluge", last - 14)
	check(final_week > 0.3, "the Seven-Day Deluge is a surge")
	check(final_week > 10.0 * week_before, "much steeper than the weeks before")
	check_eq(int(def["flood_curve"][0]["day"]), 0)
	check_eq(DELUGE_START + int(def["duration_days"]), FINAL_DAY + 1, "the waters rise to the end of year 40")
	check_eq(CampaignTimeline.final_day(), FINAL_DAY)


func test_deluge_raises_the_water_day_by_day() -> void:
	var sim := _sim_at_deluge_eve()
	check_near(sim.grid.flood_level, BasinGrid.BASE_WATER_LEVEL, 0.0001, "no flood before year 35")
	check(not sim.timeline.is_active(&"great_deluge"))
	var previous: float = sim.grid.flood_level
	var monotonic := true
	var biggest_step := 0.0
	var started: Array = []  # lambdas capture locals by value, so collect into an Array
	sim.timeline.event_started.connect(func(e: Dictionary) -> void: started.append(e["id"]))
	while sim.outcome == &"" and sim.day < FINAL_DAY + 5:
		_advance(sim, 1)
		var level: float = sim.grid.flood_level
		if level < previous:
			monotonic = false
		if sim.day < FINAL_DAY - 7:
			biggest_step = maxf(biggest_step, level - previous)
		previous = level
		if sim.day == DELUGE_START + YEAR:
			check(sim.timeline.is_active(&"great_deluge"))
			check(sim.grid.flood_level > 0.0, "elevation 0 is under water after a year")
			check(sim.grid.flood_level < 1.0)
		if sim.day == DELUGE_START + 4 * YEAR:
			check(sim.grid.flood_level > 1.0 and sim.grid.flood_level < 2.0, "elevation 1 under water by year 39")
	check(monotonic, "flood level never drops")
	check(biggest_step < 0.01, "the water rises smoothly before the final surge")
	check(started.has("great_deluge"), "the Rising Waters are announced")
	check(started.has("seven_day_deluge"), "the Seven-Day Deluge is announced")
	check_eq(sim.day, FINAL_DAY, "the campaign ends on the last day of year 40")
	check(sim.grid.flood_level > 2.0, "elevation 2 is under water at the end")
	check(sim.grid.flood_level < 3.0, "elevation 3 stays dry")
	var high := _tile_with_elevation(sim, 3, 5)
	check(high.x >= 0 and not sim.grid.is_submerged(high.x, high.y), "high ground is not submerged")
	check_eq(sim.outcome, &"defeat_deluge", "nothing built: the city is washed away")
	check(_chronicle_has(sim, "no one who remembered its name"), "final chronicle line")
	check(_chronicle_has(sim, "King List"), "epithet line")
	sim.timeline.on_day(sim)
	check_eq(sim.outcome, &"defeat_deluge", "the ending is decided once")


# --- Endings -------------------------------------------------------------------------------

func _finish(sim: GameSim) -> void:
	_advance_to(sim, FINAL_DAY)


func test_ending_ziggurat_on_high_ground() -> void:
	var sim := _sim_at_deluge_eve()
	var high := _tile_with_elevation(sim, 3, 5)
	check(high.x >= 0, "the map has high ground")
	_add_building(sim, &"ziggurat", high.x, high.y, 7)
	check_eq(String(sim.timeline.pending_ending(sim)["outcome"]), "victory_ziggurat")
	_finish(sim)
	check_eq(sim.outcome, &"victory_ziggurat")
	check(_chronicle_has(sim, "seven terraces of brick"))


func test_ending_ziggurat_fails_when_low_or_unfinished() -> void:
	var low_sim := _sim_at_deluge_eve()
	var low := _tile_with_elevation(low_sim, 1, 2)
	check(low.x >= 0, "the map has low ground")
	_add_building(low_sim, &"ziggurat", low.x, low.y, 7)
	_finish(low_sim)
	check_eq(low_sim.outcome, &"defeat_deluge", "a tier-7 ziggurat on low ground drowns")

	var short_sim := _sim_at_deluge_eve()
	var high := _tile_with_elevation(short_sim, 3, 5)
	_add_building(short_sim, &"ziggurat", high.x, high.y, 6)
	_finish(short_sim)
	check_eq(short_sim.outcome, &"defeat_deluge", "six tiers are not enough")

	var flooded_sim := _sim_at_deluge_eve()
	var b := _add_building(flooded_sim, &"ziggurat", high.x, high.y, 7)
	b.flooded = true
	_finish(flooded_sim)
	check_eq(flooded_sim.outcome, &"defeat_deluge", "a flooded ziggurat does not count")


func test_ending_ark_needs_launch_and_five_tablets() -> void:
	var sim := _sim_at_deluge_eve()
	sim.flags["ark_launched"] = true
	Conditions.apply(sim, {"me_tablets": 5 - Conditions.me_tablets(sim)})
	check_eq(Conditions.me_tablets(sim), 5)
	_finish(sim)
	check_eq(sim.outcome, &"victory_ark")
	check(_chronicle_has(sim, "Great Barge rode the flood"))

	var few := _sim_at_deluge_eve()
	few.flags["ark_launched"] = true
	Conditions.apply(few, {"me_tablets": 4 - Conditions.me_tablets(few)})
	_finish(few)
	check_eq(few.outcome, &"defeat_deluge", "four tablets are not enough")

	var no_boat := _sim_at_deluge_eve()
	Conditions.apply(no_boat, {"me_tablets": 7})
	_finish(no_boat)
	check_eq(no_boat.outcome, &"defeat_deluge", "tablets without a barge drown")


# --- Raid formula --------------------------------------------------------------------------

func test_raid_formula_uses_walls_bronze_and_flags() -> void:
	var spec: Dictionary = CampaignTimeline.event_def(&"elamite_incursion")["effects_on_end"]["raid"]
	var weak := _new_sim()
	weak.resources[&"bronze"] = 0.0
	weak.resources[&"barley"] = 500.0
	weak.resources[&"silver"] = 100.0
	var people := weak.population
	var result := StoryRaid.resolve(weak, spec)
	check(not result["won"], "an unwalled city falls")
	check(weak.resource(&"barley") < 500.0, "granary plundered")
	check(weak.population < people, "citizens lost")
	check(Conditions.flag(weak, "walls_breached"))
	check(_chronicle_has(weak, "came over the wall"))

	var strong := _new_sim()
	strong.resources[&"bronze"] = 60.0
	var spot := _tile_with_elevation(strong, 2, 5)
	for i in 40:
		_add_building(strong, &"rampart", spot.x, spot.y)
	for i in 3:
		_add_building(strong, &"lapis_gate", spot.x, spot.y)
	var silver := strong.resource(&"silver")
	var assessment := StoryRaid.assess(strong, spec)
	check(assessment["defense"] > assessment["strength"], "40 ramparts, 3 gates and 60 bronze hold the wall")
	var won := StoryRaid.resolve(strong, spec)
	check(won["won"])
	check(strong.resource(&"silver") > silver, "spoils taken")
	check(strong.resource(&"bronze") < 60.0, "bronze spent in the fighting")
	check(Conditions.flag(strong, "raid_repelled"))

	var plain := _new_sim()
	var base: float = StoryRaid.assess(plain, spec)["ratio"]
	plain.flags["levy_raised"] = true
	plain.flags["flank_guarded"] = true
	plain.flags["gutians_bribed"] = true
	check(StoryRaid.assess(plain, spec)["ratio"] > base, "story flags improve the odds")


func test_incursion_ends_in_an_assault() -> void:
	var sim := _new_sim()
	_advance_to(sim, sim.timeline.start_day(&"elamite_incursion") + 151)
	check(sim.timeline.is_done(&"elamite_incursion"))
	check(Conditions.flag(sim, "walls_breached") or Conditions.flag(sim, "raid_repelled"), "the assault was resolved")


# --- Persistence ---------------------------------------------------------------------------

func test_save_load_mid_campaign_continues_identically() -> void:
	var sim := _new_sim(31)
	_advance_to(sim, sim.timeline.start_day(&"gu_edin_drought") + 200)
	var json := JSON.stringify(sim.to_dict())
	var restored := _restore(json)
	check_eq(JSON.stringify(restored.timeline.to_dict()), JSON.stringify(sim.timeline.to_dict()), "timeline state round-trips")
	check(restored.timeline.is_active(&"gu_edin_drought"))
	check_near(restored.mod(&"river_level_mult"), 0.7, 0.0001, "modifier source restored once, not doubled")
	_advance(sim, 3 * YEAR)
	_advance(restored, 3 * YEAR)
	check_eq(JSON.stringify(restored.timeline.to_dict()), JSON.stringify(sim.timeline.to_dict()), "same future after loading")
	check_near(restored.mod(&"river_level_mult"), 1.0, 0.0001)
	check_eq(restored.chronicle.size(), sim.chronicle.size(), "same chronicle after loading")

	var late := _sim_at_deluge_eve()
	_advance(late, 900)
	var copy := _restore(JSON.stringify(late.to_dict()))
	_advance(late, 300)
	_advance(copy, 300)
	check_near(copy.grid.flood_level, late.grid.flood_level, 0.00001, "flood continues from the saved level")
	check(copy.grid.flood_level > 0.6)
