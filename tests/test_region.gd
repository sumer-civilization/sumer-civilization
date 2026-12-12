extends "res://tests/test_case.gd"
## Regional layer: rival city-states, relation drift and story reactions, Clay Contracts and
## Utu's Disfavor, raids by hostile cities, the content vocabulary and persistence.

const GameSim := preload("res://scripts/sim/game_sim.gd")
const Region := preload("res://scripts/sim/region.gd")
const RegionData := preload("res://scripts/sim/region_data.gd")
const Conditions := preload("res://scripts/sim/conditions.gd")
const ContentDB := preload("res://scripts/sim/content_db.gd")
const Expeditions := preload("res://scripts/sim/expedition_rules.gd")

const YEAR := 360
const CITY_IDS: Array[String] = ["kish", "nippur", "lagash", "umma", "uruk", "ur", "eridu"]
const KIND_IDS: Array[String] = ["water_sharing", "non_aggression", "trade_charter", "tribute", "tribute_demand"]


## A military that fights nothing, like the placeholder the regional layer was written against.
class StubMilitary extends "res://scripts/sim/military.gd":
	var calls: Array = []
	var rated: float = 0.0

	func defense_strength(_sim) -> float:
		return rated

	func defend_raid(_sim, spec: Dictionary) -> Dictionary:
		calls.append(spec)
		return {"won": false, "text": ""}


## Enlil's own city is Nippur, which never raids: a quiet patron for most tests.
func _new_sim(p_seed: int = 11, deity: StringName = &"enlil") -> GameSim:
	var sim := GameSim.new()
	sim.new_campaign(p_seed, deity)
	return sim


## Advances the calendar with only the regional layer running.
func _days(sim: GameSim, days: int) -> void:
	for i in days:
		sim.day += 1
		sim.region.on_day(sim)


func _silver(sim: GameSim, amount: float) -> void:
	sim.resources[&"silver"] = amount


func _set_relation(sim: GameSim, city: StringName, value: float) -> void:
	sim.region.change_relation(sim, city, value - sim.region.relation(city))


## Saves are written with full float precision (SaveManager does the same).
func _json(value: Variant) -> String:
	return JSON.stringify(value, "", true, true)


func _chronicle_has(sim: GameSim, needle: String) -> bool:
	for entry: Dictionary in sim.chronicle:
		if String(entry["text"]).contains(needle):
			return true
	return false


# --- Data ----------------------------------------------------------------------------------

func test_seven_cities_on_a_sensible_map() -> void:
	var sim := _new_sim()
	var cities: Array = sim.region.all_cities()
	var ids: Array[String] = []
	var points := {"home": sim.region.home()["map_pos"]}
	for c: Dictionary in cities:
		var id := String(c["id"])
		ids.append(id)
		for key: String in ["name", "ensi", "deity", "deity_name", "character"]:
			check(String(c.get(key, "")) != "", "%s: %s" % [id, key])
		check(["upstream", "downstream", ""].has(String(c["river_side"])), "%s: river_side" % id)
		check(float(c["relation"]) >= -100.0 and float(c["relation"]) <= 100.0, "%s: relation in range" % id)
		check(["hostile", "wary", "neutral", "friendly", "allied"].has(String(c["stance"])), "%s: stance" % id)
		check(c["contracts"] is Array and c["contracts"].is_empty(), "%s: no contracts at the start" % id)
		for key: String in ["water", "greed", "respect", "aggression"]:
			check(c["temperament"].has(key), "%s: temperament.%s" % [id, key])
		points[id] = c["map_pos"]
	ids.sort()
	var expected := CITY_IDS.duplicate()
	expected.sort()
	check_eq(ids, expected, "the seven cities of the design document")
	var by_id := {}
	for c: Dictionary in cities:
		by_id[c["id"]] = c
	var home: Array = sim.region.home()["map_pos"]
	for id: String in ["kish", "nippur"]:
		check(float(by_id[id]["map_pos"][1]) < float(home[1]) and by_id[id]["river_side"] == "upstream", "%s lies upstream, to the north" % id)
	for id: String in ["ur", "eridu"]:
		check(float(by_id[id]["map_pos"][1]) > float(home[1]) and by_id[id]["river_side"] == "downstream", "%s lies downstream, to the south" % id)
	for id: String in ["lagash", "umma"]:
		check(float(by_id[id]["map_pos"][0]) > float(home[0]), "%s lies to the east" % id)
	check(float(by_id["kish"]["map_pos"][1]) < float(by_id["nippur"]["map_pos"][1]), "Kish is the northernmost")

	var destinations: Array = sim.region.all_destinations(sim)
	var dest_ids: Array[String] = []
	for d: Dictionary in destinations:
		dest_ids.append(String(d["id"]))
		for key: String in ["name", "kind", "route", "description"]:
			check(String(d.get(key, "")) != "", "destination %s: %s" % [d["id"], key])
		check(int(d["days"]) > 0, "destination %s: travel time" % d["id"])
		check(d.has("available") and d.has("unavailable_reason") and d["notes"] is Array, "destination %s: availability" % d["id"])
		check(["water", "land", "envoy"].has(String(d["route"])), "destination %s: route" % d["id"])
		if not CITY_IDS.has(String(d["id"])):
			points[String(d["id"])] = d["map_pos"]
		else:
			check_eq(d["map_pos"], by_id[d["id"]]["map_pos"], "an envoy goes to the city itself")
			check_eq(String(d["kind"]), "envoy")
	for id: String in ["dilmun", "elam", "cedar_forest", "nippur_ekur"] + CITY_IDS:
		check(dest_ids.has(id), "destination %s" % id)
	check(float(points["dilmun"][0]) > 0.7 and float(points["dilmun"][1]) > 0.8, "Dilmun lies in the Gulf to the south-east")
	check(float(points["elam"][0]) > 0.8 and float(points["elam"][1]) < 0.5, "Elam lies east in the Zagros")
	check(float(points["cedar_forest"][1]) < 0.2, "the Cedar Forest lies in the far north")
	var names: Array = points.keys()
	for i in names.size():
		var a: Array = points[names[i]]
		check(a.size() == 2 and float(a[0]) >= 0.0 and float(a[0]) <= 1.0 and float(a[1]) >= 0.0 and float(a[1]) <= 1.0, "%s: map_pos in 0..1" % names[i])
		for j in range(i + 1, names.size()):
			check(RegionData.distance(a, points[names[j]]) >= 0.05, "%s and %s do not overlap on the map" % [names[i], names[j]])
	check_eq(names.size(), 12, "home, seven cities and four far destinations")


func test_region_data_uses_known_vocabulary() -> void:
	var table: Dictionary = ContentDB.table("region")
	var units: Array[String] = []
	var unit_table: Variant = ContentDB.table("units") if FileAccess.file_exists("res://data/units.json") else null
	if unit_table is Dictionary:
		for u: Dictionary in unit_table.get("units", []):
			units.append(String(u["id"]))
	var kinds: Array[String] = []
	for kind: Dictionary in table["contracts"]["kinds"]:
		kinds.append(String(kind["id"]))
		check(String(kind.get("name", "")) != "" and String(kind.get("description", "")) != "", "%s: text" % kind["id"])
		check(int(kind.get("duration_days", 0)) >= 360, "%s: a term of at least a year" % kind["id"])
		var blocks: Array = [kind.get("modifiers", {})]
		for side: String in kind.get("sides", {}):
			blocks.append(kind["sides"][side].get("modifiers", {}))
		for mods: Dictionary in blocks:
			for key: String in mods:
				check(Conditions.MODIFIER_KEYS.has(key), "%s: modifier key %s" % [kind["id"], key])
		if kind.has("requires_tech"):
			check(Conditions.tech_name(String(kind["requires_tech"])) == "Clay Contract Law", "%s needs Clay Contract Law" % kind["id"])
	check_eq(kinds, KIND_IDS)
	check_near(float(table["contracts"]["disfavor"]["modifiers"]["trade_yield_mult"]), 0.8, 0.0001, "Utu's Disfavor: -20% trade returns")
	check(table["reactions"].size() >= 10, "story reactions")
	for reaction: Dictionary in table["reactions"]:
		var label := "reaction %s" % reaction["id"]
		var whens: Array = reaction.get("when_any", []).duplicate()
		if reaction.has("when"):
			whens.append(reaction["when"])
		check(not whens.is_empty(), label + ": has conditions")
		for cond: Dictionary in whens:
			for key: String in cond:
				check(Conditions.CONDITION_KEYS.has(key), "%s: condition key %s" % [label, key])
		var selector: Variant = reaction.get("cities", [])
		if selector is Array:
			for id: String in selector:
				check(CITY_IDS.has(id), "%s: city %s" % [label, id])
		else:
			check(["all", "upstream", "downstream"].has(String(selector)), label + ": city group")
		for grant: Dictionary in reaction.get("contracts", []):
			check(kinds.has(String(grant["kind"])), "%s: contract kind" % label)
			for id: String in grant["cities"]:
				check(CITY_IDS.has(id), "%s: contract city %s" % [label, id])
		for kind: String in reaction.get("breaks", []):
			check(kinds.has(kind), "%s: breaks a known kind" % label)
	for dest: Dictionary in table["destinations"]:
		var label := "destination %s" % dest["id"]
		for block: Dictionary in dest.get("requires", []):
			check(String(block.get("text", "")) != "", label + ": requirement text")
			for key: String in block["conditions"]:
				check(Conditions.CONDITION_KEYS.has(key), "%s: condition key %s" % [label, key])
		for res: String in dest.get("cargo", {}):
			check(Conditions.RESOURCE_NAMES.has(res), "%s: cargo %s" % [label, res])
		for res: String in dest.get("provisions", {}):
			check(Conditions.RESOURCE_NAMES.has(res), "%s: provisions %s" % [label, res])
		if dest.has("returns"):
			check(Conditions.RESOURCE_NAMES.has(String(dest["returns"])), label + ": returns a resource")
		if dest.has("yield_mod"):
			check(Conditions.MODIFIER_KEYS.has(String(dest["yield_mod"])), label + ": yield modifier")
		for id: String in dest.get("gate_cities", []):
			check(CITY_IDS.has(id), "%s: gate city %s" % [label, id])
		for id: String in dest.get("escort_units", []):
			check(units.is_empty() or units.has(id), "%s: escort unit %s exists" % [label, id])
		var hazard_ids: Array[String] = []
		for hazard: Dictionary in dest.get("hazards", []):
			hazard_ids.append(String(hazard["id"]))
			check(float(hazard["chance"]) > 0.0 and float(hazard["chance"]) < 0.5, "%s: hazard chance" % label)
			check(float(hazard["loss"][1]) <= 0.85 and String(hazard.get("text", "")) != "", "%s: hazard %s" % [label, hazard["id"]])
		if dest.get("gate", {}).has("hostile_hazard"):
			check(hazard_ids.has(String(dest["gate"]["hostile_hazard"])), label + ": gate hazard exists")
	for city: Dictionary in table["cities"]:
		for res: String in city.get("tribute_goods", {}):
			check(Conditions.RESOURCE_NAMES.has(res), "%s: tribute good %s" % [city["id"], res])
		for id: String in city.get("raid_mix", {}):
			check(units.is_empty() or units.has(id), "%s: raid unit %s exists" % [city["id"], id])
		for kind: String in city.get("refuses", []):
			check(kinds.has(kind), "%s: refuses a known kind" % city["id"])


func test_region_petitions_reference_real_cities_and_contracts() -> void:
	var list: Variant = ContentDB.table("petitions/region") if FileAccess.file_exists("res://data/petitions/region.json") else []
	check(list is Array, "petitions/region.json is a list")
	var uses := 0
	var groups: Array[String] = ["all", "upstream", "downstream"]
	for p: Dictionary in list:
		var blocks: Array = [p.get("conditions", {})]
		var effects: Array = []
		for opt: Dictionary in p["options"]:
			blocks.append(opt.get("requires", {}))
			effects.append(opt.get("effects", {}))
			for roll: Dictionary in opt.get("rolls", []):
				blocks.append(roll.get("conditions", {}))
				effects.append(roll.get("effects", {}))
		for cond: Dictionary in blocks:
			for key: String in ["min_relation", "max_relation"]:
				for id: String in cond.get(key, {}):
					uses += 1
					check(CITY_IDS.has(id), "%s: %s names a city" % [p["id"], key])
			for key: String in ["contracts_all", "contracts_none"]:
				for pair: String in cond.get(key, []):
					uses += 1
					check(CITY_IDS.has(pair.get_slice(":", 0)) and KIND_IDS.has(pair.get_slice(":", 1)), "%s: %s '%s'" % [p["id"], key, pair])
		for eff: Dictionary in effects:
			for id: String in eff.get("relations", {}):
				uses += 1
				check(CITY_IDS.has(id) or groups.has(id), "%s: relations names a city" % p["id"])
				check(absf(float(eff["relations"][id])) <= 40.0 and float(eff["relations"][id]) != 0.0, "%s: relation delta" % p["id"])
			var specs: Variant = eff.get("contract", [])
			for spec: Dictionary in (specs if specs is Array else [specs]):
				uses += 1
				for key: String in spec:
					check(Conditions.CONTRACT_EFFECT_KEYS.has(key), "%s: contract key %s" % [p["id"], key])
				check(CITY_IDS.has(String(spec["city"])) and KIND_IDS.has(String(spec["kind"])), "%s: contract effect" % p["id"])
	check(list.is_empty() or uses >= 6, "the regional petitions use the regional vocabulary (%d uses)" % uses)


# --- Relations -----------------------------------------------------------------------------

func test_starting_relations_stances_and_kinship() -> void:
	var sim := _new_sim()
	var region: Region = sim.region
	check_near(region.relation(&"kish"), 0.0)
	check_near(region.relation(&"ur"), 0.0)
	check_near(region.relation(&"nippur"), 35.0, 0.0001, "Enlil's own city favours his chosen Ensi (+20)")
	check_eq(region.stance(&"nippur"), &"friendly")
	check_eq(region.stance(&"umma"), &"neutral")
	check_near(_new_sim(11, &"nanna").region.relation(&"ur"), 20.0, 0.0001, "Nanna's kinship with Ur")
	check_near(_new_sim(11, &"nanna").region.relation(&"nippur"), 15.0)
	check_eq(RegionData.stance_for(-100.0), "hostile")
	check_eq(RegionData.stance_for(-41.0), "hostile")
	check_eq(RegionData.stance_for(-40.0), "wary")
	check_eq(RegionData.stance_for(-10.0), "neutral")
	check_eq(RegionData.stance_for(29.9), "neutral")
	check_eq(RegionData.stance_for(30.0), "friendly")
	check_eq(RegionData.stance_for(70.0), "allied")
	check_near(region.relation_target(sim, &"nippur"), 35.0, 0.0001, "the target includes the kinship")
	check(region.relation_factors(sim, &"nippur").size() == 2, "old dealings and the shared patron")
	check_near(region.relation(&"atlantis"), 0.0, 0.0001, "unknown cities are indifferent")
	check(region.city(&"atlantis").is_empty())


func test_a_quiet_reign_keeps_the_region_still_and_draws_no_dice() -> void:
	var sim := _new_sim()
	var before: Dictionary = sim.region.relations.duplicate()
	var state := sim.rng.state
	var changes: Array = []
	sim.region.relation_changed.connect(func(id: StringName) -> void: changes.append(id))
	var started := Time.get_ticks_usec()
	_days(sim, 2 * YEAR)
	print("    region: %d usec per quiet day" % int((Time.get_ticks_usec() - started) / (2.0 * YEAR)))
	check_eq(sim.region.relations, before, "nothing moves without cause")
	check_eq(sim.rng.state, state, "the regional layer consumes no randomness while nothing happens")
	check(changes.is_empty(), "and emits nothing")
	check(sim.region.active_contracts(sim).is_empty() and sim.region.active_expeditions(sim).is_empty())


func test_sluice_seizure_turns_the_downstream_cities() -> void:
	var sim := _new_sim()
	var region: Region = sim.region
	var changed: Array = []
	var stances: Array = []
	region.relation_changed.connect(func(id: StringName) -> void: changed.append(id))
	region.stance_changed.connect(func(id: StringName, s: StringName) -> void: stances.append([id, s]))
	sim.flags[Conditions.decree_flag("water_crisis")] = "upstream_sluice_seizure"
	_days(sim, 1)
	check_near(region.relation(&"ur"), -45.0, 0.1, "Ur loses 45 at once")
	check_eq(region.stance(&"ur"), &"hostile")
	check_near(region.relation(&"eridu"), 10.0 - 45.0 * 0.8, 0.1, "Eridu's reaction is scaled by its temperament")
	check_near(region.relation(&"uruk"), 5.0 - 45.0 * 0.5, 0.1)
	check_near(region.relation(&"kish"), 0.0, 0.0001, "upstream Kish does not care")
	check_near(region.relation(&"lagash"), -5.0, 0.0001, "nor does Lagash on its own canals")
	check(changed.has(&"ur") and changed.has(&"eridu") and not changed.has(&"kish"), "relation_changed for the downstream cities")
	check(stances.has([&"ur", &"hostile"]), "stance_changed")
	check_near(region.relation_target(sim, &"ur"), -60.0, 0.0001, "and the target sinks")
	_days(sim, 200)
	check(region.relation(&"ur") < -50.0, "the anger deepens with time (%f)" % region.relation(&"ur"))
	check(region.relation(&"ur") >= -60.0)
	check(_chronicle_has(sim, "Below the great weir"), "the chronicle records it")
	# The same through the story flag alone.
	var other := _new_sim()
	other.flags["downstream_hostile"] = true
	_days(other, 1)
	check_eq(other.region.stance(&"ur"), &"hostile", "downstream_hostile has the same effect")


func test_enacting_the_decree_reaches_the_region() -> void:
	var sim := _new_sim()
	sim.day = YEAR
	sim.decrees.on_day(sim)
	check(sim.decrees.enact(sim, &"water_crisis", &"sacred_water_sharing"), "the decree is carved")
	var before_ur := sim.region.relation(&"ur")
	var flow := float(sim.mod(&"river_flow_add"))
	_days(sim, 1)
	var region: Region = sim.region
	check_near(region.relation(&"ur"), before_ur + 15.0, 0.1, "Ur warms at once")
	check(region.relation(&"eridu") > 10.0 and region.relation(&"uruk") > 5.0)
	check_near(region.relation(&"kish"), 0.0)
	for id: StringName in [&"ur", &"eridu", &"lagash"]:
		check(region.has_contract(id, &"water_sharing"), "the accord is sealed with %s" % id)
		check(region.has_contract(id, &"non_aggression"), "and the peace sworn with %s" % id)
		check(region.is_protected(id))
	check(not region.has_contract(&"kish", &"water_sharing"))
	check_near(float(sim.mod(&"river_flow_add")), flow, 0.0001, "the decree's accords cost no extra water")
	var accord: Dictionary = {}
	for rec: Dictionary in region.active_contracts(sim):
		if rec["city"] == "ur" and rec["kind"] == "water_sharing":
			accord = rec
	check_eq(int(accord["day_ends"]), -1, "they stand for good")
	check_eq(int(accord["days_left"]), -1)
	check_eq(String(accord["source"]), "story")
	_days(sim, 3 * YEAR)
	check(region.relation(&"ur") >= 30.0, "shared water makes a friend of Ur (%f)" % region.relation(&"ur"))
	check_eq(region.stance(&"ur"), &"friendly")
	check(region.has_contract(&"ur", &"water_sharing"), "perpetual accords do not lapse")


func test_drought_sours_the_downstream_cities_unless_water_is_shared() -> void:
	var sim := _new_sim()
	sim.flags[Conditions.event_flag("gu_edin_drought")] = true
	_days(sim, 1)
	check_near(sim.region.relation(&"ur"), -8.0, 0.1, "the low river is held against the city upstream")
	_days(sim, 300)
	check(sim.region.relation(&"ur") < -20.0, "and more with every dry month (%f)" % sim.region.relation(&"ur"))
	check_near(sim.region.relation(&"kish"), 0.0)
	sim.flags.erase(Conditions.event_flag("gu_edin_drought"))
	_days(sim, 400)
	check(sim.region.relation(&"ur") > -15.0, "the grudge fades after the drought (%f)" % sim.region.relation(&"ur"))

	var sharing := _new_sim()
	sharing.flags[Conditions.event_flag("gu_edin_drought")] = true
	sharing.flags["shared_water_with_ur"] = true
	_days(sharing, 1)
	check_eq(sharing.region.stance(&"ur"), &"friendly", "sharing water with Ur makes a friend")
	check(sharing.region.relation(&"eridu") > 10.0, "Eridu hears of it")
	_days(sharing, 300)
	check_eq(sharing.region.stance(&"ur"), &"friendly", "and the friendship lasts through the drought")


func test_story_flags_set_relations() -> void:
	var sim := _new_sim()
	var region: Region = sim.region
	sim.flags["ur_embittered"] = true
	sim.flags["kish_alliance"] = true
	sim.flags["seized_me"] = true
	sim.flags["nippur_favor"] = true
	sim.flags["spared_umma_refugees"] = true
	region.refresh(sim)
	check_eq(region.stance(&"ur"), &"hostile", "ur_embittered")
	check_eq(region.stance(&"kish"), &"allied", "kish_alliance")
	check(region.has_contract(&"kish", &"non_aggression"), "an ally does not raid")
	check_eq(region.stance(&"uruk"), &"hostile", "seized_me")
	check_near(region.relation(&"nippur"), 55.0, 0.0001, "nippur_favor")
	check_near(region.relation(&"umma"), 15.0, 0.0001, "spared_umma_refugees")
	check_near(region.relation(&"lagash"), -5.0, 0.0001, "the others are unmoved")
	check(_chronicle_has(sim, "Ur wrote your city's name"))
	_days(sim, 2 * YEAR)
	check_eq(region.stance(&"ur"), &"hostile", "the feud lasts while the flag stands")
	check_eq(region.stance(&"kish"), &"allied")
	check_eq(region.stance(&"uruk"), &"hostile")
	# The petition "Ur Closes the Gulf" clears the flag by setting it false.
	sim.flags["ur_embittered"] = false
	sim.flags["defended_nippur"] = true
	_days(sim, 1)
	check(region.stance(&"ur") != &"hostile", "silver bought peace with Ur (%f)" % region.relation(&"ur"))
	check_eq(region.stance(&"nippur"), &"allied", "defended_nippur")
	_days(sim, 3 * YEAR)
	check(region.relation(&"ur") > -15.0, "and the relation heals (%f)" % region.relation(&"ur"))


func test_hostile_upstream_city_raises_its_weirs() -> void:
	var sim := _new_sim()
	var flow := float(sim.mod(&"river_flow_add"))
	var notices: Array = []
	sim.notice.connect(func(_kind: StringName, text: String) -> void: notices.append(text))
	_set_relation(sim, &"kish", -70.0)
	_days(sim, 1)
	check_near(float(sim.mod(&"river_flow_add")), flow - 6.0, 0.0001, "Kish holds back water")
	check(sim.region.city(&"kish")["holds_weir"])
	check(notices.any(func(text: String) -> bool: return text.contains("weirs")), "the player is told")
	_days(sim, 10)
	check_near(float(sim.mod(&"river_flow_add")), flow - 6.0, 0.0001, "registered once")
	_set_relation(sim, &"kish", 0.0)
	_days(sim, 1)
	check_near(float(sim.mod(&"river_flow_add")), flow, 0.0001, "and lets it go when the quarrel ends")
	_set_relation(sim, &"ur", -70.0)
	_days(sim, 1)
	check_near(float(sim.mod(&"river_flow_add")), flow, 0.0001, "a downstream city has no weir to raise")


# --- Clay Contracts ------------------------------------------------------------------------

func test_proposals_fail_with_clear_reasons() -> void:
	var sim := _new_sim()
	var region: Region = sim.region
	_silver(sim, 10.0)
	check_eq(region.can_propose(sim, &"atlantis", &"non_aggression")["reason"], "No such city.")
	check_eq(region.can_propose(sim, &"ur", &"marriage")["reason"], "No such contract.")
	var reason: String = region.can_propose(sim, &"nippur", &"trade_charter")["reason"]
	check(reason.contains("Clay Contract Law"), "advanced kinds need the tech: " + reason)
	check(String(region.can_propose(sim, &"uruk", &"tribute_demand")["reason"]).contains("Clay Contract Law"))
	sim.techs.grant(sim, &"clay_contract_law", true)
	reason = region.can_propose(sim, &"ur", &"trade_charter")["reason"]
	check(reason.contains("too low") and reason.contains("20"), "relation too low: " + reason)
	reason = region.can_propose(sim, &"ur", &"non_aggression")["reason"]
	check(reason.contains("25 Silver"), "a silver gift is required: " + reason)
	check(not region.propose_contract(sim, &"ur", &"non_aggression"), "and nothing is sealed without it")
	check(not region.has_contract(&"ur", &"non_aggression"))
	reason = region.can_propose(sim, &"lagash", &"water_sharing")["reason"]
	check(reason.contains("does not drink"), "no shared river: " + reason)
	reason = region.can_propose(sim, &"nippur", &"tribute")["reason"]
	check(reason.contains("neither pays nor takes tribute"), "the holy city: " + reason)
	reason = region.can_propose(sim, &"kish", &"tribute_demand")["reason"]
	check(reason.contains("neither loves you enough") and reason.contains("fears"), "tribute needs love or fear: " + reason)
	_silver(sim, 100.0)
	check(region.can_propose(sim, &"ur", &"non_aggression")["ok"])
	check(region.propose_contract(sim, &"ur", &"non_aggression"))
	check_near(sim.resource(&"silver"), 75.0, 0.0001, "the gift is paid")
	reason = region.can_propose(sim, &"ur", &"non_aggression")["reason"]
	check(reason.contains("already sealed"), "already active: " + reason)
	_set_relation(sim, &"umma", -60.0)
	reason = region.can_propose(sim, &"umma", &"non_aggression")["reason"]
	check(reason.contains("too low") and reason.contains("envoy"), "a hostile city will not hear of peace: " + reason)
	check(region.can_propose(sim, &"umma", &"tribute")["ok"], "but any city takes tribute")
	check(region.propose_contract(sim, &"umma", &"tribute"))
	reason = region.can_propose(sim, &"umma", &"tribute_demand")["reason"]
	check(reason.contains("Tribute Paid"), "one cannot pay and exact tribute at once: " + reason)
	sim.outcome = &"defeat_unrest"
	check_eq(region.can_propose(sim, &"kish", &"non_aggression")["reason"], "The reign has ended.")


func test_water_sharing_accord_costs_flow_and_runs_its_term() -> void:
	var sim := _new_sim()
	var region: Region = sim.region
	_silver(sim, 100.0)
	var flow := float(sim.mod(&"river_flow_add"))
	var devotion := sim.devotion
	var signals: Array = []
	region.contract_changed.connect(func(city: StringName, kind: StringName) -> void: signals.append([city, kind]))
	var terms: Dictionary = region.contract_terms(sim, &"ur", &"water_sharing")
	check_eq(terms["gift"], {"silver": 15.0})
	check_eq(int(terms["duration_days"]), 4 * YEAR)
	check(String(terms["hint"]).contains("Ur"), "the hint names the city")
	check(region.propose_contract(sim, &"ur", &"water_sharing"))
	check_near(sim.resource(&"silver"), 85.0)
	check_near(float(sim.mod(&"river_flow_add")), flow - 3.0, 0.0001, "a little less water for the player")
	check_eq(signals, [[&"ur", &"water_sharing"]])
	check(region.is_protected(&"ur"), "Ur will not raid while the accord holds")
	check_eq(region.city(&"ur")["contracts"], ["water_sharing"])
	check_near(region.relation_target(sim, &"ur"), 20.0, 0.0001, "the accord lifts the relation target")
	check(_chronicle_has(sim, "Water-Sharing Accord was sealed"))
	# With an upstream city the water flows the other way.
	check_eq(region.contract_terms(sim, &"kish", &"water_sharing")["modifiers"], {"river_flow_add": 4.0})
	check_eq(region.contract_terms(sim, &"kish", &"water_sharing")["gift"], {"silver": 40.0})
	_days(sim, 2 * YEAR)
	check(region.relation(&"ur") > 15.0, "relations improve while it is honoured (%f)" % region.relation(&"ur"))
	var notices: Array = []
	sim.notice.connect(func(_kind: StringName, text: String) -> void: notices.append(text))
	_days(sim, 2 * YEAR - 1)
	check(region.has_contract(&"ur", &"water_sharing"), "in force until the last day")
	check(notices.any(func(text: String) -> bool: return text.contains("lapses in 60 days")), "a notice before it lapses")
	_days(sim, 1)
	check(not region.has_contract(&"ur", &"water_sharing"), "then it has run its term")
	check_near(float(sim.mod(&"river_flow_add")), flow, 0.0001, "and the water is the player's again")
	check_near(float(region.trust["ur"]), 6.0, 0.0001, "an honoured contract is remembered")
	check_near(sim.devotion, devotion + 2.0, 0.0001, "and raises Devotion")
	check(not region.is_protected(&"ur"))
	check_eq(signals.size(), 2, "contract_changed on sealing and on expiry")
	check_eq(region.disfavor_days_left(sim), 0, "an expired contract is no broken oath")
	check_near(region.relation_target(sim, &"ur"), 6.0, 0.0001, "the trust stays in the target")


func test_non_aggression_pact_and_renewal() -> void:
	var sim := _new_sim()
	var region: Region = sim.region
	_silver(sim, 100.0)
	check(region.propose_contract(sim, &"lagash", &"non_aggression"))
	check(region.is_protected(&"lagash"))
	check(not region.is_protected(&"umma"))
	var reason: String = region.can_renew(sim, &"lagash", &"non_aggression")["reason"]
	check(reason.contains("Too early"), "renewal only near the end: " + reason)
	check(not region.renew_contract(sim, &"lagash", &"non_aggression"))
	check_eq(region.can_renew(sim, &"umma", &"non_aggression")["reason"], "No such contract is in force.")
	_days(sim, 3 * YEAR - 100)
	check(region.can_renew(sim, &"lagash", &"non_aggression")["ok"])
	_silver(sim, 5.0)
	check(String(region.can_renew(sim, &"lagash", &"non_aggression")["reason"]).contains("13 Silver"), "half the gift again")
	_silver(sim, 20.0)
	check(region.renew_contract(sim, &"lagash", &"non_aggression"))
	check_near(sim.resource(&"silver"), 7.0)
	_days(sim, 200)
	check(region.has_contract(&"lagash", &"non_aggression"), "the renewed pact runs on")
	check_eq(int(region.active_contracts(sim)[0]["days_left"]), 3 * YEAR - 100)
	_days(sim, 3 * YEAR)
	check(not region.has_contract(&"lagash", &"non_aggression"), "until its second term ends")
	check_near(float(region.trust["lagash"]), 4.0)


func test_trade_charter_improves_trade() -> void:
	var sim := _new_sim()
	var region: Region = sim.region
	_silver(sim, 200.0)
	sim.techs.grant(sim, &"clay_contract_law", true)
	_set_relation(sim, &"ur", 25.0)
	var trade := float(sim.mod(&"trade_yield_mult"))
	var dilmun := RegionData.destination("dilmun")
	var route: float = Expeditions.yield_mult(region, sim, dilmun)
	check(region.propose_contract(sim, &"ur", &"trade_charter"))
	check_near(sim.resource(&"silver"), 160.0)
	check_near(float(sim.mod(&"trade_yield_mult")), trade * 1.05, 0.0001, "+5% trade yields")
	check_near(Expeditions.yield_mult(region, sim, dilmun), route * 1.05 * 1.1, 0.0001, "and better returns on the route past Ur")
	check(not region.is_protected(&"ur"), "a charter is no peace treaty")
	# At most three charters.
	for id: StringName in [&"eridu", &"uruk"]:
		_set_relation(sim, id, 25.0)
		check(region.propose_contract(sim, id, &"trade_charter"))
	_set_relation(sim, &"kish", 25.0)
	check(String(region.can_propose(sim, &"kish", &"trade_charter")["reason"]).contains("Only 3"))
	check(region.break_contract(sim, &"ur", &"trade_charter"))
	check_near(float(sim.mod(&"trade_yield_mult")), trade * 1.05 * 1.05 * 0.8, 0.0001, "the charter's bonus is gone and Utu frowns")


func test_tribute_is_paid_each_season_and_default_breaks_the_oath() -> void:
	var sim := _new_sim()
	var region: Region = sim.region
	_silver(sim, 100.0)
	_set_relation(sim, &"kish", -70.0)
	var terms: Dictionary = region.contract_terms(sim, &"kish", &"tribute")
	check_eq(terms["pay"], {"silver": 15.0}, "Kish is greedy: 12 x 1.2, rounded up")
	check_eq(int(terms["every_days"]), 90)
	check(region.propose_contract(sim, &"kish", &"tribute"))
	check_near(sim.resource(&"silver"), 85.0, 0.0001, "the first season is paid on sealing")
	check(region.is_protected(&"kish"), "tribute buys peace")
	_days(sim, 1)
	check(not region.city(&"kish")["holds_weir"], "and keeps the weirs open")
	_days(sim, 89)
	check_near(sim.resource(&"silver"), 70.0, 0.0001, "the second season after 90 days")
	check(region.has_contract(&"kish", &"tribute"), "a paid-up tribute survives the hostility")
	check(region.relation(&"kish") > -68.0, "and the anger cools (%f)" % region.relation(&"kish"))
	_days(sim, 90)
	check_near(sim.resource(&"silver"), 55.0)
	_silver(sim, 3.0)
	var notices: Array = []
	sim.notice.connect(func(_kind: StringName, text: String) -> void: notices.append(text))
	var trade := float(sim.mod(&"trade_yield_mult"))
	_days(sim, 90)
	check(region.has_contract(&"kish", &"tribute"), "an empty treasury gets a grace period")
	check(notices.any(func(text: String) -> bool: return text.contains("days' grace")), "with a warning")
	_days(sim, 10)
	_silver(sim, 40.0)
	_days(sim, 1)
	check_near(sim.resource(&"silver"), 25.0, 0.0001, "paying within the grace period keeps the oath")
	check_eq(region.disfavor_days_left(sim), 0)
	_silver(sim, 0.0)
	_days(sim, 90 + 25)
	check(not region.has_contract(&"kish", &"tribute"), "unpaid past the grace period, the contract falls")
	check(region.disfavor_days_left(sim) > 0, "and that is a broken oath")
	check_near(float(sim.mod(&"trade_yield_mult")), trade * 0.8, 0.0001)
	check(_chronicle_has(sim, "went unpaid"))


func test_tribute_exacted_brings_goods_and_can_be_released() -> void:
	var sim := _new_sim()
	var region: Region = sim.region
	sim.techs.grant(sim, &"clay_contract_law", true)
	_set_relation(sim, &"ur", 50.0)
	_silver(sim, 0.0)
	var copper := sim.resource(&"copper")
	check(region.can_propose(sim, &"ur", &"tribute_demand")["ok"], "a friend pays without a gift")
	check(region.propose_contract(sim, &"ur", &"tribute_demand"))
	check_eq(region.contract_terms(sim, &"ur", &"tribute_demand")["receive"], {"copper": 6.0})
	_days(sim, 89)
	check_near(sim.resource(&"copper"), copper)
	_days(sim, 1)
	check_near(sim.resource(&"copper"), copper + 6.0, 0.0001, "Ur sends copper each season")
	_days(sim, 90)
	check_near(sim.resource(&"copper"), copper + 12.0)
	check(region.relation(&"ur") < 50.0, "the yoke is resented (%f)" % region.relation(&"ur"))
	var before := region.relation(&"ur")
	check(region.break_contract(sim, &"ur", &"tribute_demand"))
	check_eq(region.disfavor_days_left(sim), 0, "releasing a tributary is no broken oath")
	check_near(region.relation(&"ur"), before + 5.0, 0.0001)
	# Fear works as well as love.
	var feared := _new_sim()
	feared.techs.grant(feared, &"clay_contract_law", true)
	var stub := StubMilitary.new()
	stub.rated = 500.0
	feared.military = stub
	check(feared.region.can_propose(feared, &"kish", &"tribute_demand")["ok"], "an overwhelming army exacts tribute from an indifferent Kish")
	check(not feared.region.can_propose(feared, &"nippur", &"tribute_demand")["ok"], "but never from Nippur")


func test_breaking_a_contract_brings_utus_disfavor() -> void:
	var sim := _new_sim()
	var region: Region = sim.region
	_silver(sim, 100.0)
	check(not region.break_contract(sim, &"ur", &"non_aggression"), "nothing to break yet")
	check(region.propose_contract(sim, &"ur", &"non_aggression"))
	var trade := float(sim.mod(&"trade_yield_mult"))
	var devotion := sim.devotion
	var before: Dictionary = region.relations.duplicate()
	var events: Array = []
	region.disfavor_changed.connect(func(active: bool) -> void: events.append(active))
	_days(sim, 30)
	before = region.relations.duplicate()
	check(region.break_contract(sim, &"ur", &"non_aggression"))
	check(not region.has_contract(&"ur", &"non_aggression"))
	check_near(float(sim.mod(&"trade_yield_mult")), trade * 0.8, 0.0001, "Utu's Disfavor: -20% trade returns")
	check(sim.modifier_sources.has(&"utus_disfavor"), "as a modifier source")
	check_near(region.relation(&"ur"), float(before["ur"]) - 50.0, 0.0001, "the wronged city")
	for id: String in ["kish", "lagash", "umma", "uruk", "eridu", "nippur"]:
		check_near(region.relation(StringName(id)), float(before[id]) - 12.0, 0.0001, "%s hears of it" % id)
	check_eq(region.stance(&"ur"), &"hostile")
	check_near(float(region.trust["ur"]), -20.0)
	check_near(sim.devotion, devotion - 4.0, 0.0001)
	check_eq(region.disfavor_days_left(sim), 720)
	check(_chronicle_has(sim, "You broke the Non-Aggression Pact with Ur"), "the chronicle remembers")
	check_eq(events, [true])
	var reason: String = region.can_propose(sim, &"nippur", &"non_aggression")["reason"]
	check(reason.contains("Utu's Disfavor") and reason.contains("oath-breaker"), "no one seals with an oath-breaker: " + reason)
	check(region.relation_factors(sim, &"kish").any(func(f: Dictionary) -> bool: return f["label"] == "Utu's Disfavor"))
	_days(sim, 719)
	check_near(float(sim.mod(&"trade_yield_mult")), trade * 0.8, 0.0001, "for two full years")
	_days(sim, 1)
	check_near(float(sim.mod(&"trade_yield_mult")), trade, 0.0001, "then it lifts")
	check(not sim.modifier_sources.has(&"utus_disfavor"))
	check_eq(events, [true, false])
	check_eq(region.disfavor_days_left(sim), 0)
	check(region.relation(&"ur") < float(before["ur"]) - 15.0, "but Ur does not forget (%f)" % region.relation(&"ur"))


func test_seizing_the_sluices_breaks_a_water_accord() -> void:
	var sim := _new_sim()
	_silver(sim, 100.0)
	check(sim.region.propose_contract(sim, &"ur", &"water_sharing"))
	check(sim.region.propose_contract(sim, &"ur", &"non_aggression"))
	sim.flags["downstream_hostile"] = true
	_days(sim, 1)
	check(not sim.region.has_contract(&"ur", &"water_sharing"), "the accord is broken by the weir")
	check(sim.region.disfavor_days_left(sim) > 0, "and Utu saw it")
	check(sim.region.relation(&"ur") <= -90.0, "Ur is beside itself (%f)" % sim.region.relation(&"ur"))
	check(not sim.region.has_contract(&"ur", &"non_aggression"), "and repudiates what was left")
	check(_chronicle_has(sim, "broke its seal"))


func test_utu_strengthens_contracts() -> void:
	var sim := _new_sim(11, &"utu")
	var region: Region = sim.region
	_silver(sim, 100.0)
	check_eq(region.contract_terms(sim, &"ur", &"non_aggression")["gift"], {"silver": 19.0}, "a quarter off the gift")
	check_near(float(region.contract_terms(sim, &"ur", &"non_aggression")["standing"]), 15.0, 0.0001, "half again the goodwill")
	check_near(float(region.contract_terms(sim, &"ur", &"trade_charter")["min_relation"]), 10.0)
	check(region.propose_contract(sim, &"ur", &"non_aggression"))
	check(region.break_contract(sim, &"ur", &"non_aggression"))
	check_eq(region.disfavor_days_left(sim), 1080, "and a heavier judgement on his own chosen")


# --- Raids ---------------------------------------------------------------------------------

func _raid_setup(deity: StringName) -> GameSim:
	var sim := _new_sim(11, deity)
	sim.day = 5 * YEAR
	sim.flags["ur_embittered"] = true
	return sim


func test_hostile_city_raids_through_the_military() -> void:
	var sim := _raid_setup(&"enlil")
	var battles: Array = []
	var raids: Array = []
	var foretold: Array = []
	sim.military.battle_fought.connect(func(report: Dictionary) -> void: battles.append(report))
	sim.region.raid_resolved.connect(func(raid: Dictionary) -> void: raids.append([sim.day, raid]))
	sim.region.raid_foretold.connect(func(raid: Dictionary) -> void: foretold.append(raid))
	_days(sim, 1)
	check(sim.region.raids.has("ur"), "Ur begins to muster")
	check(not sim.region.raids.has("kish") and not sim.region.raids.has("nippur"))
	var due := int(sim.region.raids["ur"]["due_day"])
	check(due - sim.day >= 240 and due - sim.day <= 620, "within the muster window (%d days)" % (due - sim.day))
	_days(sim, due - sim.day - 1)
	check(raids.is_empty(), "not before the day")
	_days(sim, 1)
	check_eq(raids.size(), 1, "the raid comes")
	var raid: Dictionary = raids[0][1]
	check_eq(String(raid["city"]), "ur")
	check_eq(String(raid["terrain"]), "river", "a downstream city comes by river")
	check(String(raid["name"]).contains("Ur") and String(raid["text"]) != "", "a report with text")
	check(float(raid["strength"]) > 45.0 * 0.6 * 0.84 and float(raid["strength"]) < 45.0 * 0.6 * 1.16, "scaled for Act I (%f)" % float(raid["strength"]))
	check_eq(battles.size(), 1, "fought by the military")
	check_eq(String(battles[0]["id"]), "raid_ur_%d" % sim.day)
	check(foretold.is_empty(), "no warning without star-readers")
	check(int(sim.region.raids["ur"]["due_day"]) - sim.day >= 420, "Ur needs time to regroup")
	var chronicled := false
	for entry: Dictionary in sim.chronicle:
		if entry["kind"] == "battle" and String(entry["text"]).contains("Ur"):
			chronicled = true
	check(chronicled, "the battle is in the chronicle")
	# Later acts bring stronger hosts.
	var late := _raid_setup(&"enlil")
	late.day = 22 * YEAR
	var strengths: Array = []
	late.region.raid_resolved.connect(func(r: Dictionary) -> void: strengths.append(float(r["strength"])))
	_days(late, 700)
	check(strengths.size() >= 1 and float(strengths[0]) > 45.0 * 1.35 * 0.84, "Act III raids are stronger")


func test_raids_are_foretold_when_omens_are_read() -> void:
	var sim := _raid_setup(&"nanna")
	check(float(sim.mod(&"omen_years")) > 0.0, "Nanna's priests read omens")
	var log: Array = []
	sim.notice.connect(func(kind: StringName, text: String) -> void:
		if text.contains("star-readers warn"):
			log.append(["warning", sim.day, kind]))
	sim.region.raid_resolved.connect(func(_raid: Dictionary) -> void: log.append(["raid", sim.day]))
	sim.region.raid_foretold.connect(func(raid: Dictionary) -> void: log.append(["signal", sim.day, raid["days_until"]]))
	check_eq(sim.region.stance(&"ur"), &"neutral", "kin of Nanna, until the flag is seen")
	_days(sim, 700)
	check(log.size() >= 3, "a warning, its signal and the raid (%d entries)" % log.size())
	var first_raid := -1
	var warned := -1
	for entry: Array in log:
		if entry[0] == "raid" and first_raid < 0:
			first_raid = int(entry[1])
		if entry[0] == "warning" and warned < 0:
			warned = int(entry[1])
			check_eq(entry[2], &"warning")
	check(warned > 0 and first_raid > warned, "the warning comes first")
	check_eq(first_raid - warned, 25, "25 days ahead")
	check(sim.region.foretold_raids(sim).is_empty(), "nothing foretold once it is fought")
	var omen := false
	for entry: Dictionary in sim.chronicle:
		if entry["kind"] == "omen" and String(entry["text"]).contains("war-barges of Ur"):
			omen = true
	check(omen, "the omen is chronicled")


func test_contracts_and_peace_stop_raids() -> void:
	var sim := _raid_setup(&"enlil")
	_silver(sim, 200.0)
	var raids: Array = []
	sim.region.raid_resolved.connect(func(raid: Dictionary) -> void: raids.append(raid))
	_days(sim, 1)
	check(sim.region.raids.has("ur"))
	check(sim.region.propose_contract(sim, &"ur", &"tribute"), "tribute buys off the raid")
	_days(sim, 700)
	check(raids.is_empty(), "no raid while tribute is paid")
	check(not sim.region.raids.has("ur"), "the muster is abandoned")
	# Nippur never raids, whatever it thinks of the player.
	_set_relation(sim, &"nippur", -90.0)
	_days(sim, 5)
	check(not sim.region.raids.has("nippur"))
	# No raids in the first years.
	var early := _new_sim()
	early.flags["ur_embittered"] = true
	_days(early, 3 * YEAR - 2)
	check(early.region.raids.is_empty(), "the young city is left alone")
	_days(early, 3)
	check(early.region.raids.has("ur"), "from year 4 it is not")


func test_raids_work_with_a_placeholder_military() -> void:
	var sim := _raid_setup(&"enlil")
	var stub := StubMilitary.new()
	sim.military = stub
	var raids: Array = []
	sim.region.raid_resolved.connect(func(raid: Dictionary) -> void: raids.append(raid))
	var barley := sim.resource(&"barley")
	_days(sim, 650)
	check_eq(stub.calls.size(), 1, "the military is asked to defend")
	var spec: Dictionary = stub.calls[0]
	check(spec.has("id") and spec.has("name") and spec.has("strength") and spec.has("terrain"), "with the agreed spec")
	check_eq(String(spec["terrain"]), "river")
	check_eq(raids.size(), 1)
	check(String(raids[0]["text"]).contains("war-barges of Ur"), "the stand-in formula wrote the report: " + String(raids[0]["text"]))
	check(not raids[0]["deterred"])
	if not raids[0]["won"]:
		check(sim.resource(&"barley") < barley, "a lost raid costs barley")
	var chronicled := false
	for entry: Dictionary in sim.chronicle:
		if entry["kind"] == "battle":
			chronicled = true
	check(chronicled, "and the chronicle line")
	# A city that is plainly too strong is not attacked at all.
	var strong := _raid_setup(&"enlil")
	var wall := StubMilitary.new()
	wall.rated = 1000.0
	strong.military = wall
	var turned: Array = []
	strong.region.raid_resolved.connect(func(raid: Dictionary) -> void: turned.append(raid))
	_days(strong, 651)
	check_eq(turned.size(), 1)
	check(turned[0]["deterred"] and wall.calls.is_empty(), "strength deters: no battle is fought")
	check(strong.region.relation_factors(strong, &"ur").any(func(f: Dictionary) -> bool: return f["label"] == "Respect for your spears"), "and earns respect")


# --- Content vocabulary --------------------------------------------------------------------

func test_conditions_and_effects_speak_of_the_region() -> void:
	var sim := _new_sim()
	var region: Region = sim.region
	check(Conditions.holds(sim, {"min_relation": {"nippur": 30}}))
	check(not Conditions.holds(sim, {"min_relation": {"nippur": 30, "ur": 10}}))
	check(Conditions.holds(sim, {"max_relation": {"ur": 0, "umma": -5}}))
	check(not Conditions.holds(sim, {"max_relation": {"nippur": 0}}))
	check(Conditions.explain(sim, {"min_relation": {"ur": 10}}).contains("Ur"))
	check(Conditions.holds(sim, {"contracts_none": ["kish:non_aggression"]}))
	check(not Conditions.holds(sim, {"contracts_all": ["kish:non_aggression"]}))
	var changed: Array = []
	region.relation_changed.connect(func(id: StringName) -> void: changed.append(id))
	Conditions.apply(sim, {"relations": {"ur": -15, "kish": 10}})
	check_near(region.relation(&"ur"), -15.0)
	check_near(region.relation(&"kish"), 10.0)
	check_eq(changed, [&"ur", &"kish"])
	Conditions.apply(sim, {"relations": {"downstream": 5}})
	check_near(region.relation(&"ur"), -10.0)
	check_near(region.relation(&"eridu"), 15.0)
	check_near(region.relation(&"kish"), 10.0, 0.0001, "groups reach only their members")
	Conditions.apply(sim, {"contract": {"city": "kish", "kind": "non_aggression"}})
	check(Conditions.holds(sim, {"contracts_all": ["kish:non_aggression"]}))
	check(not Conditions.holds(sim, {"contracts_none": ["kish:non_aggression"]}))
	check_eq(int(region.active_contracts(sim)[0]["days_left"]), 3 * YEAR, "the usual term by default")
	# Story contracts skip the checks (no tech, no gift) but carry their modifier.
	var trade := float(sim.mod(&"trade_yield_mult"))
	var silver := sim.resource(&"silver")
	Conditions.apply(sim, {"contract": [{"city": "eridu", "kind": "trade_charter", "days": 720}, {"city": "ur", "kind": "water_sharing", "days": -1, "free": true}]})
	check(region.has_contract(&"eridu", &"trade_charter") and region.has_contract(&"ur", &"water_sharing"))
	check_near(float(sim.mod(&"trade_yield_mult")), trade * 1.05, 0.0001)
	check_near(sim.resource(&"silver"), silver)
	check_near(float(sim.mod(&"river_flow_add")), 0.0, 0.0001, "a free accord costs no water")
	for key: String in ["min_relation", "max_relation", "contracts_all", "contracts_none"]:
		check(Conditions.CONDITION_KEYS.has(key), "condition key %s is registered" % key)
	for key: String in ["relations", "contract"]:
		check(Conditions.EXTENDED_EFFECT_KEYS.has(key), "effect key %s is registered" % key)


func test_regional_petitions_apply_their_effects() -> void:
	if not FileAccess.file_exists("res://data/petitions/region.json"):
		check(true, "no regional petitions")
		return
	var sim := _new_sim()
	sim.day = 10 * YEAR
	_silver(sim, 200.0)
	check(sim.narrative.is_eligible(sim, "kish_measuring_rod"), "Kish demands tribute in Act II")
	check(sim.narrative.raise_now(sim, "kish_measuring_rod"))
	check(sim.narrative.resolve(sim, 0), "pay the tribute")
	check(sim.region.has_contract(&"kish", &"tribute"), "the petition sealed a tribute contract")
	check(sim.region.is_protected(&"kish"))
	check(not sim.narrative.is_eligible(sim, "kish_measuring_rod"))
	check(sim.narrative.raise_now(sim, "gu_edin_boundary_stone"))
	var lagash := sim.region.relation(&"lagash")
	var umma := sim.region.relation(&"umma")
	check(sim.narrative.resolve(sim, 0), "witness for Lagash")
	check(sim.region.relation(&"lagash") > lagash and sim.region.relation(&"umma") < umma, "one friend made, one lost")
	_set_relation(sim, &"ur", -60.0)
	check(not sim.narrative.is_eligible(sim, "seal_of_ur"), "a hostile Ur offers no accord")
	_set_relation(sim, &"ur", 0.0)
	check(sim.narrative.is_eligible(sim, "seal_of_ur"))
	check(sim.narrative.raise_now(sim, "seal_of_ur"))
	check(sim.narrative.resolve(sim, 0))
	check(sim.region.has_contract(&"ur", &"water_sharing"))
	check(not sim.narrative.is_eligible(sim, "seal_of_ur"), "not offered twice")


# --- Persistence ---------------------------------------------------------------------------

func test_region_state_survives_a_save() -> void:
	var sim := _raid_setup(&"nanna")
	var region: Region = sim.region
	_silver(sim, 300.0)
	sim.flags["kish_alliance"] = true
	_days(sim, 1)
	check(region.propose_contract(sim, &"lagash", &"non_aggression"))
	check(region.propose_contract(sim, &"umma", &"tribute"))
	check(region.propose_contract(sim, &"eridu", &"water_sharing"))
	check(region.break_contract(sim, &"eridu", &"water_sharing"))
	check(region.send_expedition(sim, &"nippur_ekur", {"cargo": {"silver": 120}}) > 0)
	_days(sim, 30)
	check(region.send_expedition(sim, &"uruk", {"cargo": {"silver": 20}}) > 0)
	_days(sim, 5)
	check_eq(region.recent_reports().size(), 1)
	var saved: Dictionary = JSON.parse_string(_json(region.to_dict()))
	var copy := Region.new()
	copy.from_dict(saved)
	check_eq(_json(copy.to_dict()), _json(region.to_dict()), "to_dict -> JSON -> from_dict -> to_dict is stable")
	check_eq(copy.relations, region.relations)
	check_eq(copy.contracts, region.contracts)
	check_eq(copy.raids, region.raids)
	check_eq(copy.expeditions, region.expeditions)
	check_eq(copy.disfavor_until, region.disfavor_until)
	check_eq(copy.tablets_granted, 1)
	check(copy.raids["ur"]["due_day"] is int and copy.expeditions[0]["day_due"] is int, "whole numbers are ints again")
	check_eq(copy.stance(&"kish"), region.stance(&"kish"))
	check_eq(copy.stance(&"ur"), &"hostile")
	check(copy.has_contract(&"umma", &"tribute") and copy.is_protected(&"lagash"))


func test_a_loaded_campaign_plays_out_identically() -> void:
	var sim := _raid_setup(&"nanna")
	_silver(sim, 300.0)
	_days(sim, 1)
	check(sim.region.propose_contract(sim, &"lagash", &"non_aggression"))
	check(sim.region.propose_contract(sim, &"eridu", &"water_sharing"))
	_days(sim, 100)
	var loaded := GameSim.new()
	loaded.from_dict(JSON.parse_string(_json(sim.to_dict())))
	check_eq(_json(loaded.region.to_dict()), _json(sim.region.to_dict()))
	check_near(float(loaded.mod(&"river_flow_add")), float(sim.mod(&"river_flow_add")), 0.0001, "modifier sources came back with the sim, once")
	check_eq(loaded.modifier_sources.size(), sim.modifier_sources.size())
	var reports_a: Array = []
	var reports_b: Array = []
	sim.region.raid_resolved.connect(func(raid: Dictionary) -> void: reports_a.append([sim.day, raid["won"], raid["strength"]]))
	loaded.region.raid_resolved.connect(func(raid: Dictionary) -> void: reports_b.append([loaded.day, raid["won"], raid["strength"]]))
	check(sim.region.break_contract(sim, &"lagash", &"non_aggression"))
	check(loaded.region.break_contract(loaded, &"lagash", &"non_aggression"))
	_days(sim, 800)
	_days(loaded, 800)
	check(reports_a.size() >= 1, "Ur raided in both worlds")
	check_eq(reports_b, reports_a, "on the same day, with the same host and the same end")
	check_eq(loaded.region.relations, sim.region.relations)
	check_eq(_json(loaded.region.to_dict()), _json(sim.region.to_dict()))
	check_near(float(loaded.mod(&"trade_yield_mult")), float(sim.mod(&"trade_yield_mult")))
	check_eq(loaded.population, sim.population)
