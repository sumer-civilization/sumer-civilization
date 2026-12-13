extends "res://tests/test_case.gd"
## Devotion / Unrest: named factors, drift toward the target, strikes, ultimatum and defeat.

const GameSim := preload("res://scripts/sim/game_sim.gd")
const BasinGrid := preload("res://scripts/sim/basin_grid.gd")
const BuildingInstance := preload("res://scripts/sim/building_instance.gd")
const ContentDB := preload("res://scripts/sim/content_db.gd")
const MapGenerator := preload("res://scripts/sim/map_generator.gd")


## A fed campaign with the story subsystems off and no modifiers.
func _bare_sim(seed_value: int = 7) -> GameSim:
	var sim := GameSim.new()
	sim.new_campaign(seed_value)
	sim.story_enabled = false
	sim.modifier_sources.clear()
	sim.refresh_hydrology()
	# Unlimited stores and no upkeep: these tests are about the civic meters alone.
	sim.balance = sim.balance.duplicate(true)  # never edit the shared ContentDB table
	sim.balance["storage"]["base"] = {}
	sim.balance["storage"]["barley_spoilage_per_year"] = 0.0
	sim.balance["upkeep"]["building_share_per_year"] = 0.0
	sim.balance["upkeep"]["canal_bitumen_per_tile_year"] = 0.0
	sim.balance["upkeep"]["sluice_bitumen_per_year"] = 0.0
	sim.resources[&"barley"] = 100000.0
	return sim


func _civic() -> Dictionary:
	return ContentDB.table("balance")["civic"]


func _factor(sim: GameSim, label: String) -> Dictionary:
	for factor: Dictionary in sim.civic_factors():
		if factor["label"] == label:
			return factor
	return {}


func _settle(sim: GameSim, days: int = 400) -> void:
	for i in days:
		sim.step_day()


func test_factors_have_labels_and_sum_to_the_targets() -> void:
	var sim := _bare_sim()
	var factors := sim.civic_factors()
	check(factors.size() >= 2, "at least the base and the granaries")
	var devotion := 0.0
	var unrest := 0.0
	for factor: Dictionary in factors:
		check(factor.has("label") and factor.has("devotion") and factor.has("unrest"), "factor shape")
		check(String(factor["label"]) != "", "factors are named")
		devotion += float(factor["devotion"])
		unrest += float(factor["unrest"])
	var targets := sim.civic_targets()
	check_near(float(targets["devotion"]), clampf(devotion, 0.0, 100.0), 0.0001, "devotion target = sum of factors")
	check_near(float(targets["unrest"]), clampf(unrest, 0.0, 100.0), 0.0001, "unrest target = sum of factors")
	check_eq(factors[0]["label"], "Royal authority", "the base comes first")
	check_near(float(factors[0]["devotion"]), float(_civic()["devotion_base"]))
	check_near(float(factors[0]["unrest"]), float(_civic()["unrest_base"]))
	check(not _factor(sim, "Full granaries").is_empty(), "plenty of barley is a factor")
	check(float(_factor(sim, "Full granaries")["unrest"]) < 0.0)


func test_base_add_modifiers_shift_the_targets() -> void:
	var sim := _bare_sim()
	var before := sim.civic_targets()
	check(_factor(sim, "Patron deity and decrees").is_empty(), "no line without modifiers")
	sim.set_modifier_source(&"decree_corvee", {"unrest_base_add": 12})
	sim.set_modifier_source(&"deity", {"devotion_base_add": 8})
	var after := sim.civic_targets()
	check_near(float(after["unrest"]) - float(before["unrest"]), 12.0, 0.0001, "unrest_base_add")
	check_near(float(after["devotion"]) - float(before["devotion"]), 8.0, 0.0001, "devotion_base_add")
	var line := _factor(sim, "Patron deity and decrees")
	check_near(float(line.get("unrest", 0.0)), 12.0)
	check_near(float(line.get("devotion", 0.0)), 8.0)


func test_meters_drift_toward_the_targets() -> void:
	var sim := _bare_sim()
	sim.devotion = 95.0
	sim.unrest = 70.0
	sim.step_day()
	check(sim.devotion < 95.0, "devotion starts to fall toward its target")
	check(sim.unrest < 70.0, "unrest starts to fall toward its target")
	_settle(sim)
	var targets := sim.civic_targets()
	check_near(sim.devotion, float(targets["devotion"]), 1.0, "devotion settles on its target")
	check_near(sim.unrest, float(targets["unrest"]), 1.0, "unrest settles on its target")
	check(sim.devotion >= 0.0 and sim.devotion <= 100.0 and sim.unrest >= 0.0 and sim.unrest <= 100.0, "0..100")
	# ...and from below.
	sim.devotion = 0.0
	sim.unrest = 0.0
	sim.step_day()
	check(sim.devotion > 0.0 and sim.unrest > 0.0, "both rise from zero")


func test_instant_effects_fade_back() -> void:
	var sim := _bare_sim()
	_settle(sim)
	var rest_devotion := sim.devotion
	var rest_unrest := sim.unrest
	sim.apply_effects({"devotion": 20, "unrest": 25})
	check_near(sim.devotion, rest_devotion + 20.0, 0.0001, "petition delta applies at once")
	check_near(sim.unrest, rest_unrest + 25.0, 0.0001)
	_settle(sim, 20)
	check(sim.devotion > rest_devotion + 8.0, "most of the gift is still felt after 20 days")
	check(sim.devotion < rest_devotion + 20.0, "but it is fading")
	check(sim.unrest > rest_unrest + 8.0 and sim.unrest < rest_unrest + 25.0)
	_settle(sim, 500)
	check_near(sim.devotion, float(sim.civic_targets()["devotion"]), 1.0, "back at the target")
	check_near(sim.unrest, float(sim.civic_targets()["unrest"]), 1.0)


func test_gain_multipliers_scale_gains_only() -> void:
	var plain := _bare_sim()
	var blessed := _bare_sim()
	blessed.set_modifier_source(&"deity", {"devotion_gain_mult": 2.0, "unrest_gain_mult": 0.5})
	for sim: GameSim in [plain, blessed]:
		sim.devotion = 10.0
		sim.unrest = 0.0
		sim.step_day()
	check_near(blessed.devotion - 10.0, (plain.devotion - 10.0) * 2.0, 0.0001, "devotion_gain_mult doubles the gain")
	check_near(blessed.unrest, plain.unrest * 0.5, 0.0001, "unrest_gain_mult halves the growth")
	for sim: GameSim in [plain, blessed]:
		sim.devotion = 95.0
		sim.unrest = 70.0
		sim.step_day()
	check_near(blessed.unrest, plain.unrest, 0.2, "falling unrest ignores unrest_gain_mult")
	check_near(blessed.devotion, plain.devotion, 0.2, "falling devotion ignores devotion_gain_mult")


func test_famine_and_ziggurat_factors() -> void:
	var sim := _bare_sim()
	check(_factor(sim, "Famine").is_empty())
	sim.resources[&"barley"] = 0.0
	for b: BuildingInstance in sim.buildings_of_type(&"barley_terrace"):
		sim.demolish(b.id)
	sim.step_day()
	var famine := _factor(sim, "Famine")
	check(float(famine.get("unrest", 0.0)) > 20.0, "famine drives unrest")
	check(float(famine.get("devotion", 0.0)) < 0.0, "and shakes devotion")
	check(float(_factor(sim, "Granaries running low").get("unrest", 0.0)) > 10.0, "empty granaries too")

	var temple := _bare_sim()
	temple.population = 200
	var spot := temple.find_build_spot(&"ziggurat", MapGenerator.start_tile(temple.grid), 64, 0, true)
	if spot.x < 0:
		# No level 6x6 plot on this map: make one on free land.
		spot = Vector2i(-1, -1)
		for y in range(0, BasinGrid.SIZE - 6, 3):
			for x in range(0, BasinGrid.SIZE - 6, 3):
				var free := spot.x < 0
				for ty in range(y, y + 6):
					for tx in range(x, x + 6):
						if temple.grid.is_channel(tx, ty) or temple.grid.building_at(tx, ty) != 0:
							free = false
				if free:
					spot = Vector2i(x, y)
		if spot.x >= 0:
			for ty in range(spot.y, spot.y + 6):
				for tx in range(spot.x, spot.x + 6):
					temple.grid.elevation[BasinGrid.idx(tx, ty)] = 3
	check(spot.x >= 0, "room for a ziggurat")
	if spot.x < 0:
		return
	check(_factor(temple, "The Great Ziggurat").is_empty(), "no ziggurat, no factor")
	var zig := temple.spawn_building(&"ziggurat", spot.x, spot.y, 0, true)
	temple.reallocate_workforce()
	var per_tier := float(_civic()["factors"]["ziggurat_per_tier"]["devotion"])
	check_near(float(_factor(temple, "The Great Ziggurat")["devotion"]), per_tier, 0.0001, "one staffed tier")
	zig.level = 5
	check_near(float(_factor(temple, "The Great Ziggurat")["devotion"]), per_tier * 5.0, 0.0001, "five tiers")
	temple.set_job_priority(&"ziggurat", 0)
	check_near(float(_factor(temple, "The Great Ziggurat")["devotion"]), per_tier * 2.5, 0.0001, "half without priests")


func test_strike_is_announced_once() -> void:
	var sim := _bare_sim()
	var strikes: Array = []
	sim.notice.connect(func(kind: StringName, text: String) -> void:
		if text.contains("strike"):
			strikes.append(kind))
	sim.set_modifier_source(&"anger", {"unrest_base_add": 70})
	check(not sim.is_striking())
	_settle(sim, 200)
	check(sim.is_striking(), "unrest climbed past the strike threshold")
	check(sim.unrest >= float(_civic()["strike_threshold"]))
	check_eq(strikes, [&"crisis"], "one strike notice while it lasts")
	check(not _factor(sim, "Workshops on strike").is_empty(), "strike is a civic factor")
	check(sim.unrest < 99.0, "an angry town is not yet a revolt")
	check_eq(sim.unrest_ultimatum_days, 0)
	check_eq(sim.outcome, &"")


func test_sustained_unrest_ends_in_defeat() -> void:
	var sim := _bare_sim()
	var limit := int(_civic()["ultimatum_days"])
	check_eq(limit, 15, "GDD: 15 consecutive days")
	var crises: Array = []
	sim.notice.connect(func(kind: StringName, text: String) -> void:
		if kind == &"crisis" and text.contains("Ultimatum"):
			crises.append(text))
	var ended: Array = []
	sim.campaign_ended.connect(func(result: StringName) -> void: ended.append(result))
	sim.set_modifier_source(&"revolt", {"unrest_base_add": 200})
	var guard := 0
	while sim.unrest_ultimatum_days == 0 and guard < 400:
		sim.step_day()
		guard += 1
	check_near(sim.unrest, 100.0, 0.05, "unrest at 100")
	check_eq(sim.unrest_ultimatum_days, 1, "countdown starts on the first day at 100")
	check_eq(crises.size(), 1, "ultimatum notice when the countdown starts")
	var first_day := sim.day
	for i in limit - 2:
		sim.step_day()
	check_eq(sim.unrest_ultimatum_days, limit - 1)
	check_eq(sim.outcome, &"", "day 14: still on the throne")
	sim.step_day()
	check_eq(sim.outcome, &"defeat_unrest", "day 15: deposed")
	check_eq(sim.day, first_day + limit - 1, "exactly 15 consecutive days at 100")
	check_eq(ended, [&"defeat_unrest"])
	check_eq(crises.size(), 1, "the ultimatum is announced once")


func test_ultimatum_resets_when_order_returns() -> void:
	var sim := _bare_sim()
	var good: Array = []
	sim.notice.connect(func(kind: StringName, text: String) -> void:
		if kind == &"good":
			good.append(text))
	sim.set_modifier_source(&"revolt", {"unrest_base_add": 200})
	var guard := 0
	while sim.unrest_ultimatum_days < 6 and guard < 400:
		sim.step_day()
		guard += 1
	check_eq(sim.unrest_ultimatum_days, 6)
	sim.remove_modifier_source(&"revolt")
	sim.apply_effects({"unrest": -30})
	sim.step_day()
	check_eq(sim.unrest_ultimatum_days, 0, "the countdown resets below 100")
	check(good.size() >= 1, "relief notice")
	_settle(sim, 60)
	check_eq(sim.outcome, &"", "no defeat")


func test_ultimatum_survives_save_and_load() -> void:
	var sim := _bare_sim()
	sim.set_modifier_source(&"revolt", {"unrest_base_add": 200})
	var guard := 0
	while sim.unrest_ultimatum_days < 7 and guard < 400:
		sim.step_day()
		guard += 1
	var restored := GameSim.new()
	restored.from_dict(JSON.parse_string(JSON.stringify(sim.to_dict())))
	check_eq(restored.unrest_ultimatum_days, 7)
	check(not restored.story_enabled, "sandbox flag restored")
	for i in 7:
		restored.step_day()
	check_eq(restored.outcome, &"", "seven more days: day 14")
	restored.step_day()
	check_eq(restored.outcome, &"defeat_unrest", "the countdown carried on after loading")
