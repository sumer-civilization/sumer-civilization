extends "res://tests/test_case.gd"
## Court Petitions: scheduling, payload, judging, timeouts, chains, determinism, persistence.

const GameSim := preload("res://scripts/sim/game_sim.gd")
const BasinGrid := preload("res://scripts/sim/basin_grid.gd")
const BuildingInstance := preload("res://scripts/sim/building_instance.gd")
const NarrativeDirector := preload("res://scripts/sim/narrative_director.gd")
const Conditions := preload("res://scripts/sim/conditions.gd")

const YEAR := 360


func _new_sim(p_seed: int = 7, deity: StringName = &"inanna") -> GameSim:
	var sim := GameSim.new()
	sim.new_campaign(p_seed, deity)
	return sim


func _tick(sim: GameSim) -> void:
	sim.day += 1
	sim.timeline.on_day(sim)
	sim.decrees.on_day(sim)
	sim.techs.on_day(sim)
	sim.narrative.on_day(sim)


## Drives the story subsystems without answering petitions.
func _advance(sim: GameSim, days: int) -> void:
	for i in days:
		if sim.outcome != &"":
			return
		_tick(sim)


## Drives the story subsystems, answering every petition at once with its first available option.
func _play(sim: GameSim, days: int) -> void:
	for i in days:
		if sim.outcome != &"":
			return
		_tick(sim)
		_answer(sim)


func _answer(sim: GameSim) -> void:
	if sim.narrative.active_petition.is_empty():
		return
	var options: Array = sim.narrative.active_petition["options"]
	for i in options.size():
		if options[i]["available"]:
			sim.narrative.resolve(sim, i)
			return


func _history_ids(sim: GameSim) -> Array:
	var out: Array = []
	for entry: Dictionary in sim.narrative.history:
		out.append("%s:%d@%d" % [entry["id"], entry["option"], entry["day"]])
	return out


func _add_building(sim: GameSim, type: StringName) -> void:
	var b := BuildingInstance.new()
	b.id = 9000 + sim.buildings.size()
	b.type = type
	b.x = 2
	b.y = 2
	sim.buildings[b.id] = b


func test_first_petition_after_grace_then_every_90_to_200_days() -> void:
	var sim := _new_sim()
	var raised: Array = []
	sim.narrative.petition_raised.connect(func(p: Dictionary) -> void: raised.append([p["id"], p["day_raised"], p["urgent"]]))
	_play(sim, 24)
	check(raised.is_empty(), "grace period at the start")
	_play(sim, 8 * YEAR)
	check(raised.size() >= 8, "petitions keep coming (%d in 8 years)" % raised.size())
	check(int(raised[0][1]) >= 25 and int(raised[0][1]) <= 70, "first petition after the grace period (day %d)" % raised[0][1])
	var last_regular := -1
	for entry: Array in raised:
		if entry[2]:
			continue  # urgent petitions follow world events, not the regular rhythm
		if last_regular >= 0:
			var gap: int = int(entry[1]) - last_regular
			check(gap >= 90, "regular petitions are at least 90 days apart (%d)" % gap)
		last_regular = int(entry[1])
	check(sim.narrative.active_petition.is_empty() or sim.narrative.has_active())


func test_payload_shape_and_availability() -> void:
	var sim := _new_sim()
	sim.resources[&"barley"] = 30.0
	check(sim.narrative.raise_now(sim, "umma_refugee_barge"))
	var p: Dictionary = sim.narrative.active_petition
	for key: String in ["id", "title", "speaker", "body", "options"]:
		check(p.has(key), "payload has %s" % key)
	check_eq(String(p["id"]), "umma_refugee_barge")
	check_eq(String(p["title"]), "The Barge from Umma")
	check_eq(String(p["speaker"]), "sukkal")
	check(String(p["speaker_name"]) != "")
	var options: Array = p["options"]
	check_eq(options.size(), 3)
	for opt: Dictionary in options:
		check(opt.has("label") and opt.has("hint") and opt.has("available") and opt.has("unavailable_reason"))
		check(not opt.has("effects"), "raw effects are not leaked to the UI")
	check(not options[0]["available"], "60 barley needed, 30 in store")
	check(String(options[0]["unavailable_reason"]).contains("60 Barley"))
	check(options[1]["available"], "20 barley option is affordable")
	check_eq(String(options[1]["unavailable_reason"]), "")
	check(options[2]["available"])
	check(not sim.narrative.raise_now(sim, "false_weights"), "only one petition at a time")
	# Availability follows the granary.
	var updates: Array = []
	sim.narrative.petition_updated.connect(func(_p: Dictionary) -> void: updates.append(_p["id"]))
	sim.resources[&"barley"] = 100.0
	_advance(sim, 1)
	check(sim.narrative.active_petition["options"][0]["available"], "availability refreshed daily")
	check_eq(updates.size(), 1)


func test_resolve_rejects_unavailable_and_applies_effects() -> void:
	var sim := _new_sim()
	sim.resources[&"barley"] = 30.0
	sim.narrative.raise_now(sim, "umma_refugee_barge")
	var resolved: Array = []
	sim.narrative.petition_resolved.connect(func(p: Dictionary, i: int) -> void: resolved.append([p["id"], i, p["outcome"]]))
	check(not sim.narrative.resolve(sim, 0), "unavailable option rejected")
	check(not sim.narrative.resolve(sim, 7), "out of range rejected")
	check(not sim.narrative.resolve(sim, -1))
	check(sim.narrative.has_active(), "petition still waiting")
	check(resolved.is_empty())
	sim.resources[&"barley"] = 200.0
	var people := sim.population
	var devotion := sim.devotion
	var lines := sim.chronicle.size()
	check(sim.narrative.resolve(sim, 0))
	check_near(sim.resource(&"barley"), 140.0, 0.0001, "-60 barley")
	check_eq(sim.population, people + 12, "+12 citizens")
	check_near(sim.devotion, minf(100.0, devotion + 6.0), 0.0001, "+6 devotion")
	check(Conditions.flag(sim, "spared_umma_refugees"), "story flag set")
	check(sim.narrative.active_petition.is_empty())
	check_eq(sim.chronicle.size(), lines + 1, "outcome appended to the chronicle")
	check(String(sim.chronicle[lines]["text"]).begins_with("The Barge from Umma"))
	check_eq(resolved.size(), 1)
	check_eq(resolved[0][0], "umma_refugee_barge")
	check_eq(resolved[0][1], 0)
	check_eq(sim.narrative.history, [{"id": "umma_refugee_barge", "option": 0, "day": sim.day}])
	check_eq(sim.narrative.choice_made("umma_refugee_barge"), 0)
	check(not sim.narrative.resolve(sim, 0), "nothing to resolve any more")
	check(not sim.narrative.is_eligible(sim, "umma_refugee_barge"), "once-only petitions do not return")


func test_unanswered_petition_resolves_itself_with_its_default() -> void:
	var sim := _new_sim()
	sim.narrative.raise_now(sim, "umma_refugee_barge")
	var deadline: int = sim.narrative.active_petition["deadline_day"]
	check_eq(deadline - sim.day, int(NarrativeDirector.settings()["timeout_days"]), "data-defined timeout")
	check_eq(sim.narrative.days_left(sim), deadline - sim.day)
	var notices: Array = []
	sim.notice.connect(func(kind: StringName, text: String) -> void: notices.append([kind, text]))
	var resolved: Array = []
	sim.narrative.petition_resolved.connect(func(p: Dictionary, i: int) -> void: resolved.append([i, p["timed_out"]]))
	_advance(sim, deadline - sim.day - 1)
	check(sim.narrative.has_active(), "still waiting on the last day")
	_advance(sim, 1)
	check(not sim.narrative.has_active(), "resolved itself at the deadline")
	check_eq(resolved, [[2, true]], "the default option was applied")
	check(Conditions.flag(sim, "turned_away_umma"), "default option effects applied")
	var warned := false
	for n: Array in notices:
		if n[0] == &"warning" and String(n[1]).contains("waited in vain"):
			warned = true
	check(warned, "the player is told")


func test_unanswered_petition_without_default_costs_the_court() -> void:
	var sim := _new_sim()
	sim.devotion = 50.0
	sim.unrest = 20.0
	sim.narrative.raise_now(sim, "reed_cutters_quarrel")
	var resolved: Array = []
	sim.narrative.petition_resolved.connect(func(_p: Dictionary, i: int) -> void: resolved.append(i))
	_advance(sim, int(NarrativeDirector.settings()["timeout_days"]))
	check_eq(resolved, [-1], "no option chosen")
	var penalty: Dictionary = NarrativeDirector.settings()["timeout_penalty"]["effects"]
	check_near(sim.unrest, 20.0 + float(penalty["unrest"]), 0.0001, "generic penalty: unrest")
	check_near(sim.devotion, 50.0 + float(penalty["devotion"]), 0.0001, "generic penalty: devotion")
	check_eq(sim.narrative.choice_made("reed_cutters_quarrel"), -1)
	check(String(sim.chronicle[sim.chronicle.size() - 1]["text"]).contains("waited in vain"))


func test_chain_follow_up_only_appears_with_its_flag() -> void:
	var spared := _new_sim(9)
	var turned := _new_sim(9)
	spared.flags["spared_umma_refugees"] = true
	turned.flags["turned_away_umma"] = true
	for sim: GameSim in [spared, turned]:
		sim.narrative.last_seen["umma_refugee_barge"] = 0  # the barge was judged long ago
		sim.resources[&"barley"] = 5000.0
	check(not spared.narrative.is_eligible(spared, "umma_flank_warning"), "not before the incursion")
	var start: int = spared.timeline.start_day(&"elamite_incursion")
	var seen_spared: Array = []
	var seen_turned: Array = []
	spared.narrative.petition_raised.connect(func(p: Dictionary) -> void: seen_spared.append(p["id"]))
	turned.narrative.petition_raised.connect(func(p: Dictionary) -> void: seen_turned.append(p["id"]))
	_play(spared, start + 140)
	_play(turned, start + 140)
	check(seen_spared.has("dust_on_the_eastern_road") and seen_turned.has("dust_on_the_eastern_road"), "the incursion petition reaches both")
	check(seen_spared.has("umma_flank_warning"), "the refugees you spared warn of the flank attack")
	check(not seen_turned.has("umma_flank_warning"), "no warning if you turned them away")
	check(Conditions.flag(spared, "flank_guarded"), "the warning was acted on before the assault")
	# The Act IV payoff: the same refugees help to seal the Ark hull.
	spared.techs.grant(spared, &"ark_hull_waterproofing")
	turned.techs.grant(turned, &"ark_hull_waterproofing")
	_play(spared, 33 * YEAR - spared.day)
	_play(turned, 33 * YEAR - turned.day)
	check(seen_spared.has("umma_caulkers"), "Umma hands for the hull in Act IV")
	check(not seen_turned.has("umma_caulkers"))
	check_near(spared.mod(&"ark_cost_mult"), 0.8, 0.0001, "their caulking makes the barge cheaper")


func test_scheduling_is_deterministic_for_a_seed() -> void:
	var a := _new_sim(41)
	var b := _new_sim(41)
	var c := _new_sim(42)
	_play(a, 12 * YEAR)
	_play(b, 12 * YEAR)
	_play(c, 12 * YEAR)
	check(a.narrative.history.size() >= 12, "a dozen petitions in twelve years")
	check_eq(_history_ids(a), _history_ids(b), "same seed, same petitions on the same days")
	check(_history_ids(a) != _history_ids(c), "another seed tells another story")


func test_save_load_mid_campaign_draws_the_same_petitions() -> void:
	var sim := _new_sim(53)
	_play(sim, 9 * YEAR + 77)
	# Save with a petition waiting at court if possible.
	for i in 400:
		if sim.narrative.has_active():
			break
		_tick(sim)
	check(sim.narrative.has_active(), "a petition is waiting when the game is saved")
	var json := JSON.stringify(sim.to_dict())
	var restored := GameSim.new()
	restored.from_dict(JSON.parse_string(json))
	check_eq(restored.narrative.active_petition, sim.narrative.active_petition, "the waiting petition survives the save")
	check_eq(JSON.stringify(restored.narrative.to_dict()), JSON.stringify(sim.narrative.to_dict()), "director state round-trips")
	check_eq(JSON.stringify(restored.to_dict()), json, "second save identical")
	var before := sim.narrative.history.size()
	_answer(sim)
	_answer(restored)
	_play(sim, 10 * YEAR)
	_play(restored, 10 * YEAR)
	check(sim.narrative.history.size() >= before + 10, "the story went on")
	check_eq(_history_ids(restored), _history_ids(sim), "same petitions, same choices, same days after loading")
	check_eq(restored.flags, sim.flags, "same story flags after loading")
	check_eq(restored.chronicle.size(), sim.chronicle.size())


func test_great_barge_can_be_launched_in_act_four() -> void:
	var sim := _new_sim(5)
	sim.flags["deluge_warned"] = true
	sim.techs.grant(sim, &"ark_hull_waterproofing")
	if sim.buildings_of_type(&"quay").is_empty():
		_add_building(sim, &"quay")
	check(not sim.narrative.is_eligible(sim, "great_barge_launch"), "not before Act IV")
	sim.day = 35 * YEAR + 10
	sim.narrative.next_draw_day = sim.day + 5000
	sim.set_modifier_source(&"test_ark", {"ark_cost_mult": 1.5})
	sim.resources[&"cedar"] = 0.0
	sim.resources[&"bitumen"] = 500.0
	sim.resources[&"barley"] = 500.0
	check(sim.narrative.is_eligible(sim, "great_barge_launch"), "eligible from year 36 with the Ark tech")
	for i in 400:
		if sim.narrative.has_active() and sim.narrative.active_petition["id"] == "great_barge_launch":
			break
		_tick(sim)
		if sim.narrative.has_active() and sim.narrative.active_petition["id"] != "great_barge_launch":
			_answer(sim)
	check_eq(String(sim.narrative.active_petition.get("id", "")), "great_barge_launch", "the shipwrights come to court")
	if String(sim.narrative.active_petition.get("id", "")) != "great_barge_launch":
		return
	var launch: Dictionary = sim.narrative.active_petition["options"][0]
	check(not launch["available"], "no cedar, no barge")
	check(String(launch["unavailable_reason"]).contains("150 Cedar"), "cost scaled by ark_cost_mult (100 x 1.5)")
	check(String(launch["hint"]).contains("−150 Cedar") and String(launch["hint"]).contains("−180 Bitumen"), "hint shows the scaled cost")
	check(not sim.narrative.resolve(sim, 0))
	check(sim.narrative.resolve(sim, 1), "not yet")
	check(not Conditions.flag(sim, "ark_launched"))
	# The shipwrights ask again once the cedar is in.
	sim.resources[&"cedar"] = 200.0
	sim.resources[&"bitumen"] = 500.0
	sim.resources[&"barley"] = 500.0
	for i in 400:
		if sim.narrative.has_active() and sim.narrative.active_petition["id"] == "great_barge_launch":
			break
		_tick(sim)
		if sim.narrative.has_active() and sim.narrative.active_petition["id"] != "great_barge_launch":
			_answer(sim)
	check_eq(String(sim.narrative.active_petition.get("id", "")), "great_barge_launch", "the petition returns")
	var cedar := sim.resource(&"cedar")
	var bitumen := sim.resource(&"bitumen")
	check(sim.narrative.resolve(sim, 0), "launch")
	check(Conditions.flag(sim, "ark_launched"), "ark_launched set")
	check_near(cedar - sim.resource(&"cedar"), 150.0, 0.0001, "scaled cedar paid")
	check_near(bitumen - sim.resource(&"bitumen"), 180.0, 0.0001, "scaled bitumen paid")
	check(not sim.narrative.is_eligible(sim, "great_barge_launch"), "launched only once")


func test_deity_petitions_follow_the_patron() -> void:
	var sim := _new_sim(3, &"enki")
	sim.day = 4 * YEAR
	check(sim.narrative.is_eligible(sim, "enki_sweet_water"))
	check(not sim.narrative.is_eligible(sim, "enlil_wind_that_commands"))
	var enlil := _new_sim(3, &"enlil")
	enlil.day = 4 * YEAR
	check(enlil.narrative.is_eligible(enlil, "enlil_wind_that_commands"))
	check(not enlil.narrative.is_eligible(enlil, "enki_sweet_water"))


func test_full_campaign_tells_a_story_in_every_act() -> void:
	var sim := _new_sim(77)
	sim.resources[&"barley"] = 5000.0
	sim.resources[&"silver"] = 3000.0
	sim.resources[&"bronze"] = 500.0
	sim.resources[&"mudbrick"] = 3000.0
	sim.techs.grant(sim, &"ark_hull_waterproofing")
	if sim.buildings_of_type(&"quay").is_empty():
		_add_building(sim, &"quay")
	_play(sim, 40 * YEAR)
	check_eq(sim.day, 40 * YEAR - 1, "the campaign runs to the end of year 40")
	check(sim.outcome != &"", "an ending was decided")
	var per_act := {1: 0, 2: 0, 3: 0, 4: 0}
	var seen := {}
	var repeats_ok := true
	for entry: Dictionary in sim.narrative.history:
		var year: int = int(entry["day"]) / YEAR + 1
		var act := 1 if year < 9 else (2 if year < 21 else (3 if year < 33 else 4))
		per_act[act] += 1
		var id := String(entry["id"])
		if seen.has(id) and NarrativeDirector.petition_def(id).get("once", true):
			repeats_ok = false
		seen[id] = true
	for act: int in per_act:
		check(per_act[act] >= 6, "at least six petitions judged in act %d (%d)" % [act, per_act[act]])
	check(repeats_ok, "once-only petitions never repeat")
	check(sim.narrative.history.size() >= 60, "a full campaign has 60+ petitions (%d)" % sim.narrative.history.size())
	check(Conditions.me_tablets(sim) >= 1, "Me tablets were gathered along the way")
	check(seen.has("great_barge_launch"), "the Great Barge petition appears when the Ark is unlocked")
	check(Conditions.flag(sim, "ark_launched"), "a rich city can launch the barge")
	check(Conditions.flag(sim, "cedar_route_open"), "the cedar road was opened")


func test_real_sim_steps_with_the_story_running() -> void:
	var sim := _new_sim(13)
	var raised: Array = []
	sim.narrative.petition_raised.connect(func(p: Dictionary) -> void: raised.append(p["id"]))
	for i in 200:
		sim.step_day()
		_answer(sim)
	check_eq(sim.day, 200, "the real day loop runs with the story subsystems attached")
	check(raised.size() >= 1, "a petition reached the court through GameSim.step_day()")
	check(sim.timeline.is_active(&"receding_silt"))
