extends "res://tests/test_case.gd"
## The Great Barge as a building: placement gate, cost, materials drawn while it rises,
## flooding, launch conditions, provisions, building actions, the stopgap petition guard and
## persistence. Numbers come from data/buildings.json and data/balance.json "ark".

const GameSim := preload("res://scripts/sim/game_sim.gd")
const BasinGrid := preload("res://scripts/sim/basin_grid.gd")
const BuildingInstance := preload("res://scripts/sim/building_instance.gd")
const ContentDB := preload("res://scripts/sim/content_db.gd")
const Ark := preload("res://scripts/sim/ark.gd")
const Construction := preload("res://scripts/sim/construction.gd")

const BARGE := &"great_barge"


func _sim(seed_value: int = 11) -> GameSim:
	var sim := GameSim.new()
	sim.new_campaign(seed_value)
	sim.story_enabled = false
	sim.modifier_sources.clear()
	sim.refresh_hydrology()
	return sim


func _def() -> Dictionary:
	return ContentDB.building(BARGE)


func _bal() -> Dictionary:
	return ContentDB.table("balance")["ark"]


## [x, y, rot] of a legal slip (cost ignored) on ground of `elevation` (-1 = any), [] if none.
func _slip(sim: GameSim, elevation: int = -1) -> Array:
	for rot in 2:
		for y in BasinGrid.SIZE:
			for x in BasinGrid.SIZE:
				if elevation >= 0 and sim.grid.elevation_at(x, y) != elevation:
					continue
				if sim.check_placement(BARGE, x, y, rot, false)["ok"]:
					return [x, y, rot]
	return []


func _stock(sim: GameSim, extra: float = 0.0) -> void:
	for source: Dictionary in [sim.building_cost(BARGE), sim.building_materials(BARGE)]:
		for id: String in source:
			sim.resources[StringName(id)] = sim.resource(StringName(id)) + float(source[id]) + extra


## A barge on its slip: unlocked, laid down for free, finished when `built`.
func _barge(sim: GameSim, built: bool, elevation: int = -1) -> BuildingInstance:
	sim.flags["ark_unlocked"] = true
	var slip := _slip(sim, elevation)
	if slip.is_empty():
		slip = _slip(sim)
	if slip.is_empty():
		return null
	return sim.spawn_building(BARGE, slip[0], slip[1], slip[2], built)


func _begin_deluge(sim: GameSim, b: BuildingInstance, reach_slip: bool) -> void:
	sim.flags["event_" + String(_bal()["launch_event"])] = true
	var lift: float = Ark.float_level(sim, sim.grid.elevation_at(b.x, b.y))
	sim.grid.flood_level = lift if reach_slip else lift - 0.2


func _provision(sim: GameSim) -> void:
	var need: Dictionary = Ark.provisions(sim)
	for id: String in need:
		sim.resources[StringName(id)] = float(need[id]) + 5.0


# --- Definition and placement ----------------------------------------------------------------

func test_definition() -> void:
	var def := _def()
	check(not def.is_empty(), "great_barge is a building")
	check_eq(BuildingInstance.rotated_footprint(def, 0), Vector2i(6, 3), "footprint 6 x 3")
	check(def.get("unique", false), "unique")
	check(def.get("floats", false), "floats")
	var placement: Dictionary = def["placement"]
	check(placement.get("needs_river_adjacent", false), "stands on the bank")
	check_eq(int(placement["max_elevation"]), 2, "elevation 2 at most")
	check_eq(String(placement["requires_flag"]), "ark_unlocked")
	check(String(placement.get("requires_text", "")) != "", "says what is missing")
	check_eq(String(def.get("cost_mod", "")), "ark_cost_mult")
	for id in ["cedar", "bitumen"]:
		check(float(def["cost"].get(id, 0.0)) > 0.0, "%s to lay the keel" % id)
		check(float(def["materials"].get(id, 0.0)) > float(def["cost"].get(id, 0.0)), "most of the %s goes in while she rises" % id)
	check(float(def["build_days"]) >= 360.0, "a long build")
	check(int(def["build_crew"]) >= 20, "a large crew")
	check_eq((_bal()["stage_names"] as Array).size(), 3, "three hull stages")


func test_placement_needs_the_teaching_a_bank_and_low_ground() -> void:
	var sim := _sim()
	sim.flags["ark_unlocked"] = true
	var slip := _slip(sim)
	check(not slip.is_empty(), "the map has a slip for the barge")
	if slip.is_empty():
		return
	var x: int = slip[0]
	var y: int = slip[1]
	var rot: int = slip[2]
	check(sim.grid.elevation_at(x, y) <= 2, "slips are low")

	check(sim.ark_free_slips() > 0, "free slips are counted for the build menu")
	sim.flags.erase("ark_unlocked")
	check_eq(sim.ark_free_slips(), 0, "none before the teaching")
	var locked: Dictionary = sim.check_placement(BARGE, x, y, rot, false)
	check(not locked["ok"], "not before Ark Hull Waterproofing")
	check_eq(locked["reason"], String(_def()["placement"]["requires_text"]))
	check_eq(sim.place_building(BARGE, x, y, rot), 0)

	# The tech sets the flag.
	sim.techs.grant(sim, &"ark_hull_waterproofing", true)
	check(sim.flags.get("ark_unlocked", false), "the tech unlocks the barge")
	check(sim.check_placement(BARGE, x, y, rot, false)["ok"])
	for id: String in sim.building_cost(BARGE):
		sim.resources[StringName(id)] = 0.0
	check(not sim.can_place(BARGE, x, y, rot)["ok"], "the keel must be paid for")

	# Away from the river, and on high ground.
	var inland := false
	var high := false
	for ty in BasinGrid.SIZE:
		for tx in BasinGrid.SIZE:
			var reason := String(sim.check_placement(BARGE, tx, ty, 0, false)["reason"])
			inland = inland or reason == "Must touch the Euphrates."
			high = high or reason == "Ground is too high."
	check(inland, "refused away from the Euphrates")
	check(high, "refused above elevation 2")

	_stock(sim)
	var cost: Dictionary = sim.building_cost(BARGE)
	var before := {}
	for id: String in cost:
		before[id] = sim.resource(StringName(id))
	var id_value := sim.place_building(BARGE, x, y, rot)
	check(id_value > 0, "laid down")
	for id: String in cost:
		check_near(sim.resource(StringName(id)), float(before[id]) - float(cost[id]), 0.0001, "%s paid" % id)
	var b: BuildingInstance = sim.building(id_value)
	check(not b.is_built() and b.progress == 0.0, "starts as a bare slip")
	check_eq(Ark.barge(sim), b)
	var again := _slip(sim)
	check(again.is_empty(), "only one barge")
	check_eq(sim.ark_free_slips(), 0, "no slip is wanted once she is laid down")
	_stock(sim)
	var second: Dictionary = sim.can_place(BARGE, x + 8, y, rot) if x + 14 < BasinGrid.SIZE else {"ok": false}
	check(not second["ok"])


func test_ark_cost_mult_scales_cost_and_materials() -> void:
	var sim := _sim()
	var def := _def()
	for id: String in def["cost"]:
		check_near(float(sim.building_cost(BARGE)[id]), float(def["cost"][id]), 0.0001)
	for id: String in def["materials"]:
		check_near(float(sim.building_materials(BARGE)[id]), float(def["materials"][id]), 0.0001)
	sim.set_modifier_source(&"shipwrights", {"ark_cost_mult": 0.5})
	for id: String in def["cost"]:
		check_near(float(sim.building_cost(BARGE)[id]), ceilf(float(def["cost"][id]) * 0.5), 1.0, "cost follows ark_cost_mult")
	for id: String in def["materials"]:
		check_near(float(sim.building_materials(BARGE)[id]), ceilf(float(def["materials"][id]) * 0.5), 1.0, "materials follow ark_cost_mult")
	check_eq(sim.building_materials(&"house"), {}, "ordinary buildings draw nothing")
	# The ziggurat keeps its own modifier.
	var plain := float(sim.building_cost(&"ziggurat")["mudbrick"])
	sim.set_modifier_source(&"masons", {"ziggurat_cost_mult": 2.0})
	check_near(float(sim.building_cost(&"ziggurat")["mudbrick"]), plain * 2.0, 0.0001)


# --- Construction ----------------------------------------------------------------------------

func test_the_crew_draws_materials_and_stops_without_them() -> void:
	var sim := _sim()
	var b := _barge(sim, false)
	check(b != null, "slip found")
	if b == null:
		return
	var materials: Dictionary = sim.building_materials(BARGE)
	var crew := int(_def()["build_crew"])
	var days := float(_def()["build_days"])
	for id: String in materials:
		sim.resources[StringName(id)] = float(materials[id])
	check_eq(sim.building_report(b.id)["materials_left"], materials, "everything still to come")

	b.builders = crew
	var day_step: float = Construction.speed(sim) / days
	Construction.advance(sim)
	check_near(b.progress, day_step, 0.0000001, "a full crew advances 1 / build_days")
	for id: String in materials:
		check_near(sim.resource(StringName(id)), float(materials[id]) * (1.0 - day_step), 0.0001, "%s drawn in step with the work" % id)
	b.builders = crew / 2
	var before := b.progress
	Construction.advance(sim)
	check_near(b.progress - before, day_step * float(crew / 2) / float(crew), 0.0000001, "half a crew, half the pace")

	# No cedar: the work stops and says so.
	var notices: Array = []
	sim.notice.connect(func(_kind: StringName, text: String) -> void: notices.append(text))
	b.builders = crew
	var cedar := sim.resource(&"cedar")
	sim.resources[&"cedar"] = 0.0
	before = b.progress
	var bitumen := sim.resource(&"bitumen")
	Construction.advance(sim)
	check_near(b.progress, before, 0.0000001, "no progress without cedar")
	check_near(sim.resource(&"bitumen"), bitumen, 0.0001, "and no bitumen wasted")
	check(b.state.get("stalled", false), "marked stalled")
	check_eq(sim.building_report(b.id)["status"], "no_materials")
	check(sim.ark_status()["stalled"])
	check(notices.size() == 1 and String(notices[0]).contains("stopped"), "one notice: %s" % [notices])
	# A little cedar buys a little progress.
	sim.resources[&"cedar"] = float(materials["cedar"]) * day_step * 0.25
	Construction.advance(sim)
	check_near(b.progress - before, day_step * 0.25, 0.0000001, "short stores slow the work")
	check_near(sim.resource(&"cedar"), 0.0, 0.0001)
	sim.resources[&"cedar"] = cedar
	Construction.advance(sim)
	check(not b.state.get("stalled", false), "work resumes")
	check_eq(sim.building_report(b.id)["status"], "under_construction")

	# To the end: the whole build takes exactly the listed materials.
	b.progress = 0.0
	for id: String in materials:
		sim.resources[StringName(id)] = float(materials[id]) + 1.0
	var guard := 0
	var finished: Array = []
	while finished.is_empty() and guard < 5000:
		b.builders = crew
		finished = Construction.advance(sim)
		guard += 1
	check(b.is_built(), "finished after %d days" % guard)
	check_near(float(guard), days / Construction.speed(sim), 2.0, "build_days with a full crew")
	for id: String in materials:
		check_near(sim.resource(StringName(id)), 1.0, 0.01, "all the %s went into the hull" % id)
	check_eq(sim.building_report(b.id).get("materials_left", {}), {})


func test_real_days_raise_the_hull_through_its_stages() -> void:
	var sim := _sim()
	sim.population = 200
	var b := _barge(sim, false)
	if b == null:
		check(false, "slip found")
		return
	_stock(sim)
	var notices: Array = []
	sim.notice.connect(func(_kind: StringName, text: String) -> void:
		if text.begins_with("Great Barge"):
			notices.append(text))
	check_eq(Ark.stage(b), 0)
	check_eq(sim.ark_status()["stage"], 0)
	var consumed := 0.0
	for i in 20:
		sim.resources[&"barley"] = 2000.0
		sim.step_day()
		consumed += float(sim.production_report()["cedar"]["consumed"])
	check(b.builders > 0, "the workforce mans the slip (%d builders)" % b.builders)
	check(b.progress > 0.0, "progress after 20 days")
	check_near(consumed, float(sim.building_materials(BARGE)["cedar"]) * b.progress, 0.01, "cedar shows up as consumption")
	b.progress = 0.34
	sim.step_day()
	check_eq(Ark.stage(b), 1)
	check_eq(notices, ["Great Barge: %s complete." % _bal()["stage_names"][0]])
	check_eq(sim.ark_status()["stage_name"], String(_bal()["stage_names"][0]))
	b.progress = 0.67
	sim.step_day()
	check_eq(notices.size(), 2)
	sim.step_day()
	check_eq(notices.size(), 2, "each stage is announced once")
	b.progress = 0.99999
	var chronicle := sim.chronicle.size()
	for i in 3:
		sim.resources[&"barley"] = 2000.0
		sim.step_day()
	check(b.is_built(), "finished")
	check_eq(Ark.stage(b), 3)
	check(sim.chronicle.size() > chronicle, "the finished hull enters the Chronicle")
	check(sim.ark_status()["built"] and not sim.ark_status()["can_launch"])


func test_water_drowns_an_unfinished_hull_but_floats_a_finished_one() -> void:
	var sim := _sim()
	var b := _barge(sim, false)
	if b == null:
		check(false, "slip found")
		return
	var ground := float(sim.grid.elevation_at(b.x, b.y))
	b.progress = 0.5
	sim.grid.flood_level = ground + 0.1
	Construction.update_flooding(sim)
	check(b.flooded, "the unfinished hull is awash")
	check(Ark.launch_reason(sim, b).contains("awash"))
	check_eq(sim.building_report(b.id)["status"], "flooded")
	b.builders = int(_def()["build_crew"])
	var before := b.progress
	Construction.advance(sim)
	check_near(b.progress, before, 0.0000001, "no work under water")
	var crisis: Array = []
	sim.notice.connect(func(kind: StringName, text: String) -> void:
		if kind == &"crisis":
			crisis.append(text))
	Ark.on_day(sim)
	Ark.on_day(sim)
	check_eq(crisis.size(), 1, "one throttled crisis notice")

	b.progress = 1.0
	Construction.update_flooding(sim)
	check(not b.flooded, "a finished barge floats")
	check(b.is_operational())
	# Other buildings on the same ground do drown.
	var hut := sim.spawn_building(&"house", 0, 0, 0, true)
	sim.grid.flood_level = float(sim.grid.elevation_at(0, 0)) + 0.1
	Construction.update_flooding(sim)
	check(hut.flooded)


# --- Launch ----------------------------------------------------------------------------------

func test_launch_needs_a_hull_the_deluge_the_water_and_provisions() -> void:
	var sim := _sim()
	sim.population = 120
	var b := _barge(sim, false)
	if b == null:
		check(false, "slip found")
		return
	check_eq(sim.building_actions(9999), [], "unknown building")
	check_eq(sim.building_actions((sim.buildings_of_type(&"house")[0] as BuildingInstance).id), [], "houses have no actions")
	b.progress = 0.4
	var actions: Array = sim.building_actions(b.id)
	check_eq(actions.size(), 1)
	var action: Dictionary = actions[0]
	for key in ["id", "label", "hint", "enabled", "reason"]:
		check(action.has(key), "action has %s" % key)
	check_eq(action["id"], "launch")
	check(not action["enabled"] and String(action["reason"]).contains("not finished"), action["reason"])
	check(not sim.perform_building_action(b.id, &"launch"))

	b.progress = 1.0
	_provision(sim)
	check(String(sim.building_actions(b.id)[0]["reason"]).contains("Deluge has not begun"))
	check(not sim.perform_building_action(b.id, &"launch"))
	# Water at the slip without the Deluge (a spring flood) is not enough either.
	sim.grid.flood_level = float(sim.grid.elevation_at(b.x, b.y))
	check(not sim.building_actions(b.id)[0]["enabled"])

	_begin_deluge(sim, b, false)
	check(String(sim.building_actions(b.id)[0]["reason"]).contains("not reached the slip"))
	check(not sim.ark_status()["afloat"])
	_begin_deluge(sim, b, true)
	check(sim.ark_status()["afloat"])
	sim.resources[&"barley"] = 0.0
	var short: Dictionary = sim.building_actions(b.id)[0]
	check(not short["enabled"] and String(short["reason"]) != "", "provisions are required: %s" % short["reason"])
	check(not sim.perform_building_action(b.id, &"launch"))
	check(not sim.flags.get("ark_launched", false))

	_provision(sim)
	var ready: Dictionary = sim.building_actions(b.id)[0]
	check(ready["enabled"] and ready["reason"] == "", "ready")
	check(sim.ark_status()["can_launch"])
	check(String(ready["hint"]).contains(str(Ark.passengers(sim))), "the hint names the passengers")
	check(String(ready["hint"]).contains("Me tablets"), "and the Me tablets")
	check(not sim.perform_building_action(b.id, &"scuttle"), "unknown action")

	var need: Dictionary = Ark.provisions(sim)
	var aboard: int = Ark.passengers(sim)
	var barley := sim.resource(&"barley")
	var bitumen := sim.resource(&"bitumen")
	var devotion := sim.devotion
	var lines := sim.chronicle.size()
	var notices: Array = []
	sim.notice.connect(func(kind: StringName, text: String) -> void: notices.append([kind, text]))
	var changed: Array = []
	sim.building_changed.connect(func(which: BuildingInstance) -> void: changed.append(which))
	check(sim.perform_building_action(b.id, &"launch"), "launched")
	check_eq(sim.flags.get("ark_launched"), true)
	check_near(float(sim.flags.get("ark_passengers", 0.0)), float(aboard))
	check_near(sim.resource(&"barley"), barley - float(need["barley"]), 0.0001, "barley aboard")
	check_near(sim.resource(&"bitumen"), bitumen - float(need["bitumen"]), 0.0001, "bitumen aboard")
	check_near(sim.devotion, minf(100.0, devotion + float(_bal()["launch_devotion"])), 0.0001)
	check_eq(sim.chronicle.size(), lines + 1)
	check_eq(StringName(sim.chronicle[-1]["kind"]), &"ark")
	check(notices.size() == 1 and notices[0][0] == &"good" and String(notices[0][1]).contains("launched"), "a good notice")
	check(changed.has(b), "the view is told")
	check_eq(sim.building_report(b.id)["status"], "launched")
	check(sim.ark_status()["launched"])

	# Once only.
	var after: Dictionary = sim.building_actions(b.id)[0]
	check(not after["enabled"] and String(after["reason"]).contains("already"))
	_provision(sim)
	barley = sim.resource(&"barley")
	check(not sim.perform_building_action(b.id, &"launch"))
	check_near(sim.resource(&"barley"), barley, 0.0001, "no second charge")
	# The crowd cannot depose a ruler whose people have sailed.
	sim.unrest = 100.0
	sim.unrest_ultimatum_days = int(ContentDB.table("balance")["civic"]["ultimatum_days"]) + 5
	sim.Civic.check_defeat(sim)
	check_eq(sim.outcome, &"", "no unrest defeat after the launch")


func test_passengers_and_provisions_follow_the_decree() -> void:
	var sim := _sim()
	sim.population = 200
	var bal := _bal()
	var shares: Dictionary = bal["passenger_share"]
	check(float(shares["barge_of_all_reeds"]) == 1.0, "the Barge of All Reeds takes everyone")
	check(float(shares["ark_of_the_chosen"]) < float(shares["default"]) and float(shares["default"]) < 1.0, "the chosen are few")
	for option: String in ["barge_of_all_reeds", "ark_of_the_chosen"]:
		check(not sim.decrees.option(&"deluge_preparation", StringName(option)).is_empty(), "%s is a real decree option" % option)

	check_near(Ark.passenger_share(sim), float(shares["default"]))
	check_eq(Ark.passengers(sim), int(ceilf(200.0 * float(shares["default"]))))
	var expected := {}
	for option: String in ["barge_of_all_reeds", "ark_of_the_chosen"]:
		sim.decrees.enacted["deluge_preparation"] = option
		var aboard := int(ceilf(200.0 * float(shares[option])))
		check_eq(Ark.passengers(sim), aboard, option)
		var need: Dictionary = Ark.provisions(sim)
		check_near(float(need["barley"]), ceilf(aboard * float(bal["barley_per_passenger"])), 1.0, "barley per passenger")
		check_near(float(need["bitumen"]), ceilf(float(bal["bitumen_base"]) + aboard * float(bal["bitumen_per_passenger"])), 1.0, "bitumen: hull plus passengers")
		expected[option] = need
		check_eq(sim.ark_status()["passengers"], aboard)
		check_eq(sim.ark_status()["provisions"], need)
	check(float(expected["barge_of_all_reeds"]["barley"]) > float(expected["ark_of_the_chosen"]["barley"]), "everyone costs more than the chosen")

	# The chosen sail, the rest stay on the bank (and the Chronicle says so).
	var b := _barge(sim, true)
	if b == null:
		check(false, "slip found")
		return
	_begin_deluge(sim, b, true)
	_provision(sim)
	check(sim.perform_building_action(b.id, &"launch"))
	var aboard := int(ceilf(200.0 * float(shares["ark_of_the_chosen"])))
	check_near(float(sim.flags["ark_passengers"]), float(aboard))
	check(String(sim.chronicle[-1]["text"]).contains("%d were left" % (200 - aboard)), sim.chronicle[-1]["text"])


func test_the_finished_barge_is_announced_afloat_once() -> void:
	var sim := _sim()
	var b := _barge(sim, true)
	if b == null:
		check(false, "slip found")
		return
	var notices: Array = []
	sim.notice.connect(func(_kind: StringName, text: String) -> void:
		if text.contains("afloat"):
			notices.append(text))
	Ark.on_day(sim)
	check_eq(notices.size(), 0, "dry on her slip")
	check_eq(sim.building_report(b.id)["status"] in ["afloat", "launched"], false)
	_begin_deluge(sim, b, true)
	Ark.on_day(sim)
	Ark.on_day(sim)
	check_eq(notices.size(), 1, "announced once")
	check_eq(sim.building_report(b.id)["status"], "afloat")
	Construction.update_flooding(sim)
	check(not b.flooded)


# --- The old launch petition -----------------------------------------------------------------

func test_petition_shortcut_is_dropped_once_a_hull_exists() -> void:
	var shortcut := {"resources": {"cedar": -100, "bitumen": -120, "barley": -150}, "devotion": 5,
			"flags": {"ark_launched": true, "shipwrights_heard": true}}
	# No hull: the petition still works as it did.
	var plain := _sim()
	plain.flags["ark_unlocked"] = true
	for id in [&"cedar", &"bitumen", &"barley"]:
		plain.resources[id] = 500.0
	plain.apply_effects(shortcut)
	check_eq(plain.flags.get("ark_launched"), true, "without a hull the petition launches")
	check_near(plain.resource(&"cedar"), 400.0)
	var slip := _slip(plain)
	check(slip.is_empty(), "no barge can be laid down after that")
	var refused := false
	for y in BasinGrid.SIZE:
		for x in BasinGrid.SIZE:
			refused = refused or String(plain.check_placement(BARGE, x, y, 0, false)["reason"]) == "The Great Barge is already afloat."
	check(refused, "and the build menu says why")

	# A hull on the slip: no charge, no flag, a pointer to the slip.
	var sim := _sim()
	var b := _barge(sim, false)
	if b == null:
		check(false, "slip found")
		return
	for id in [&"cedar", &"bitumen", &"barley"]:
		sim.resources[id] = 500.0
	var devotion := sim.devotion
	var notices: Array = []
	sim.notice.connect(func(_kind: StringName, text: String) -> void: notices.append(text))
	sim.apply_effects(shortcut)
	check(not sim.flags.get("ark_launched", false), "the shortcut does not launch")
	check_eq(sim.flags.get("shipwrights_heard"), true, "other flags still apply")
	for id in [&"cedar", &"bitumen", &"barley"]:
		check_near(sim.resource(id), 500.0, 0.0001, "%s not charged" % id)
	check_near(sim.devotion, devotion, 0.0001)
	check(notices.size() == 1 and String(notices[0]).contains("slip"), "the player is pointed to the slip")
	check_eq(shortcut["flags"].get("ark_launched"), true, "the content data is not modified")
	# Unrelated effects pass through untouched.
	sim.apply_effects({"resources": {"barley": -50}, "flags": {"other": true}})
	check_near(sim.resource(&"barley"), 450.0)
	# After a launch from the slip the petition's own conditions (flags_none ark_launched) hide it;
	# if its effects ran anyway they would apply normally.
	b.progress = 1.0
	_begin_deluge(sim, b, true)
	_provision(sim)
	check(sim.perform_building_action(b.id, &"launch"))


# --- Persistence -----------------------------------------------------------------------------

func test_barge_state_survives_save_and_load() -> void:
	var sim := _sim()
	sim.population = 150
	var b := _barge(sim, false)
	if b == null:
		check(false, "slip found")
		return
	_stock(sim)
	b.progress = 0.5
	sim.resources[&"cedar"] = 0.0
	for i in 3:
		sim.step_day()
	check(b.state.get("stalled", false))
	var text := JSON.stringify(sim.to_dict())
	var restored := GameSim.new()
	restored.from_dict(JSON.parse_string(text))
	check_eq(JSON.stringify(restored.to_dict()), text, "save -> load -> save is byte-identical")
	check_eq(JSON.stringify(restored.ark_status()), JSON.stringify(sim.ark_status()), "same status after loading")
	check_eq(restored.building_report(b.id)["status"], "no_materials")

	b.progress = 1.0
	_begin_deluge(sim, b, true)
	_provision(sim)
	check(sim.perform_building_action(b.id, &"launch"))
	var launched := GameSim.new()
	launched.from_dict(JSON.parse_string(JSON.stringify(sim.to_dict())))
	check(launched.ark_status()["launched"])
	check_eq(launched.building_report(b.id)["status"], "launched")
	check(not launched.perform_building_action(b.id, &"launch"))
