extends "res://tests/test_case.gd"
## Voyages and expeditions of the regional layer: Dilmun copper, Elamite tin, the Cedar
## Forest and Humbaba, offerings to the Ekur, envoys, escorts, caps, reports and saves.

const GameSim := preload("res://scripts/sim/game_sim.gd")
const BuildingInstance := preload("res://scripts/sim/building_instance.gd")
const MapGenerator := preload("res://scripts/sim/map_generator.gd")
const Region := preload("res://scripts/sim/region.gd")
const RegionData := preload("res://scripts/sim/region_data.gd")
const Conditions := preload("res://scripts/sim/conditions.gd")
const Expeditions := preload("res://scripts/sim/expedition_rules.gd")
const CombatResolver := preload("res://scripts/sim/combat_resolver.gd")

const YEAR := 360


func _new_sim(p_seed: int = 11, deity: StringName = &"enlil") -> GameSim:
	var sim := GameSim.new()
	sim.new_campaign(p_seed, deity)
	return sim


## Advances the calendar with only the regional layer running.
func _days(sim: GameSim, days: int) -> void:
	for i in days:
		sim.day += 1
		sim.region.on_day(sim)


func _stock(sim: GameSim, amounts: Dictionary) -> void:
	for id: String in amounts:
		sim.resources[StringName(id)] = float(amounts[id])


func _set_relation(sim: GameSim, city: StringName, value: float) -> void:
	sim.region.change_relation(sim, city, value - sim.region.relation(city))


func _json(value: Variant) -> String:
	return JSON.stringify(value, "", true, true)


func _chronicle_has(sim: GameSim, needle: String) -> bool:
	for entry: Dictionary in sim.chronicle:
		if String(entry["text"]).contains(needle):
			return true
	return false


## A finished River Quay on the nearest bank (anywhere at all if the bank is full).
func _quay(sim: GameSim) -> BuildingInstance:
	var spot := sim.find_build_spot(&"quay", MapGenerator.start_tile(sim.grid), 64, 0, true)
	if spot.x < 0:
		spot = Vector2i(1 + 4 * sim.buildings_of_type(&"quay").size(), 1)
	return sim.spawn_building(&"quay", spot.x, spot.y, 0, true)


## The sea-road to Dilmun is known and a quay stands on the river.
func _open_sea(sim: GameSim) -> BuildingInstance:
	sim.flags["dilmun_contact"] = true
	return _quay(sim)


## Puts fit soldiers on the roster (they are citizens too).
func _troops(sim: GameSim, units: Dictionary) -> void:
	for id: String in units:
		sim.military.roster[id] = int(units[id])
	sim.population = maxi(sim.population, 400)


func _sum(counts: Dictionary) -> int:
	var total := 0
	for id: Variant in counts:
		total += int(counts[id])
	return total


func _hazard(preview: Dictionary, id: String) -> float:
	for hazard: Dictionary in preview.get("hazards", []):
		if String(hazard["id"]) == id:
			return float(hazard["chance"])
	return -1.0


func _reason(sim: GameSim, destination: StringName, options: Dictionary = {}) -> String:
	var result: Dictionary = sim.region.can_send_expedition(sim, destination, options)
	return "" if result["ok"] else String(result["reason"])


func _record(sim: GameSim, destination: String, cargo: Dictionary, escort: Dictionary = {}) -> Dictionary:
	var def := RegionData.destination(destination)
	return {
		"id": 900, "destination": destination, "name": String(def.get("expedition_name", destination)),
		"kind": String(def["kind"]), "route": String(def["route"]),
		"day_departed": sim.day - 10, "day_due": sim.day, "cargo": cargo, "escort": escort,
	}


# --- Destinations --------------------------------------------------------------------------

func test_destinations_are_listed_with_their_state() -> void:
	var sim := _new_sim()
	var all: Array = sim.region.all_destinations(sim)
	var by_id := {}
	for d: Dictionary in all:
		by_id[String(d["id"])] = d
		for key: String in ["name", "kind", "route", "description"]:
			check(String(d.get(key, "")) != "", "%s: %s" % [d["id"], key])
		check(int(d["days"]) > 0, "%s: days" % d["id"])
		check(d["path"] is Array and d["path"].size() >= 2, "%s: a route to draw" % d["id"])
		check(d["map_pos"] is Array and d["map_pos"].size() == 2, "%s: a place on the map" % d["id"])
		check(d.has("available") and d.has("unavailable_reason") and d.has("notes"), "%s: live state" % d["id"])
		check(["trade", "cedar", "offering", "envoy"].has(String(d["kind"])), "%s: known kind" % d["id"])
		check(["water", "land", "envoy"].has(String(d["route"])), "%s: known route" % d["id"])
		check_eq(d["path"][0], sim.region.home()["map_pos"], "%s: routes start at home" % d["id"])
	for id: String in ["dilmun", "elam", "cedar_forest", "nippur_ekur", "kish", "nippur", "lagash", "umma", "uruk", "ur", "eridu"]:
		check(by_id.has(id), "destination %s" % id)
	check_eq(all.size(), 11)
	check_eq(String(by_id["dilmun"]["returns"]), "copper")
	check_eq(String(by_id["elam"]["returns"]), "tin")
	check_eq(String(by_id["cedar_forest"]["returns"]), "cedar")
	check_eq(String(by_id["ur"]["kind"]), "envoy")
	check_eq(String(by_id["ur"]["city"]), "ur")
	check_eq(String(by_id["nippur_ekur"]["city"]), "nippur")
	check_eq(String(by_id["cedar_forest"]["river_side"]), "upstream")
	check_eq(String(by_id["kish"]["river_side"]), "upstream")
	check_eq(String(by_id["eridu"]["river_side"]), "downstream")
	# A new city knows no sea-road, no tin road and has no quay.
	check(not by_id["dilmun"]["available"] and String(by_id["dilmun"]["unavailable_reason"]).contains("sea-road"))
	check(not by_id["elam"]["available"] and String(by_id["elam"]["unavailable_reason"]).contains("year 4"))
	check_eq(String(by_id["cedar_forest"]["unavailable_reason"]), "Needs a working River Quay.")
	check(by_id["nippur_ekur"]["available"] and by_id["ur"]["available"], "envoys can always walk")
	check_eq(sim.region.destination(sim, &"atlantis"), {})
	check_eq(_reason(sim, &"atlantis"), "No such destination.")
	# Nearer courts are reached sooner.
	check(int(by_id["umma"]["days"]) < int(by_id["kish"]["days"]))
	check_eq(int(by_id["ur"]["days"]), 26)


# --- Dilmun --------------------------------------------------------------------------------

func test_dilmun_voyage_out_and_home() -> void:
	var sim := _new_sim()
	_open_sea(sim)
	_stock(sim, {"silver": 100, "barley": 200, "copper": 0})
	var departed: Array = []
	var returned: Array = []
	sim.region.expedition_departed.connect(func(e: Dictionary) -> void: departed.append(e))
	sim.region.expedition_returned.connect(func(r: Dictionary) -> void: returned.append(r))
	var order := {"cargo": {"silver": 50}}
	var preview: Dictionary = sim.region.expedition_preview(sim, &"dilmun", order)
	check(preview["ok"], String(preview["reason"]))
	check_eq(int(preview["days"]), 48)
	check_eq(preview["cost"], {"silver": 50.0, "barley": 20.0}, "cargo and provisions")
	check_eq(String(preview["returns"]), "copper")
	check_eq(String(preview["expected_label"]), "Copper")
	check_near(float(preview["expected"]), 30.0, 0.0001, "0.6 copper per shekel")
	check_near(_hazard(preview, "storm"), 0.10)
	check_near(_hazard(preview, "pirates"), 0.16)
	check_near(float(preview["risk"]), 1.0 - 0.9 * 0.84, 0.0001)
	check_near(float(preview["boss_chance"]), 0.0)
	check_near(float(preview["escort_power"]), 0.0)
	var id: int = sim.region.send_expedition(sim, &"dilmun", order)
	check(id > 0, "the barge sails")
	check_near(sim.resource(&"silver"), 50.0)
	check_near(sim.resource(&"barley"), 180.0)
	check_eq(departed.size(), 1)
	check_eq(int(departed[0]["id"]), id)
	var away: Array = sim.region.active_expeditions(sim)
	check_eq(away.size(), 1)
	check_eq(String(away[0]["destination"]), "dilmun")
	check_eq(String(away[0]["name"]), "Copper voyage to Dilmun")
	check_eq(String(away[0]["route"]), "water")
	check_eq(String(away[0]["river_side"]), "downstream", "the river view sends its barge the right way")
	check_near(float(away[0]["progress"]), 0.0)
	check(not away[0]["returning"])
	check_eq(int(away[0]["days_left"]), 48)
	check_near(float(away[0]["map_pos"][0]), 0.5)
	check_near(float(away[0]["map_pos"][1]), 0.5)
	check_eq(sim.region.expedition_slots(sim)["water"], {"used": 1, "max": 1})
	_days(sim, 12)
	away = sim.region.active_expeditions(sim)
	check_near(float(away[0]["progress"]), 0.25)
	check(float(away[0]["map_pos"][1]) > 0.5 and float(away[0]["map_pos"][1]) < 0.93, "on its way down the river")
	_days(sim, 12)
	away = sim.region.active_expeditions(sim)
	check_near(float(away[0]["progress"]), 0.5)
	check(away[0]["returning"], "turning for home")
	check_near(float(away[0]["map_pos"][0]), 0.90, 0.0001, "at Dilmun")
	check_near(float(away[0]["map_pos"][1]), 0.93, 0.0001)
	_days(sim, 23)
	check_eq(returned.size(), 0, "not before the day")
	check_eq(int(sim.region.active_expeditions(sim)[0]["days_left"]), 1)
	_days(sim, 1)
	check_eq(returned.size(), 1, "home on the 48th day")
	var report: Dictionary = returned[0]
	check_eq(int(report["id"]), id)
	check_eq(String(report["destination"]), "dilmun")
	check_eq(int(report["day"]), sim.day)
	check_eq(String(report["route"]), "water")
	check_eq(String(report["river_side"]), "downstream")
	var gained := int(report["gained"].get("copper", 0))
	var lost := int(report["lost"].get("copper", 0))
	check_eq(gained + lost, 30, "what was promised, less what the sea took")
	check(gained >= 4, "never everything (%d)" % gained)
	check_near(sim.resource(&"copper"), float(gained))
	check(String(report["text"]).contains("came home with %d Copper" % gained), String(report["text"]))
	check(_chronicle_has(sim, "Copper voyage to Dilmun came home"), "written in the chronicle")
	check_eq(String(sim.chronicle[-1]["kind"]), "expedition")
	check(sim.region.active_expeditions(sim).is_empty())
	check_eq(sim.region.expedition_slots(sim)["water"], {"used": 0, "max": 1})
	check_eq(sim.region.recent_reports().size(), 1)
	check_eq(int(sim.region.recent_reports()[0]["id"]), id)


func test_dilmun_refusals_say_why() -> void:
	var sim := _new_sim()
	_stock(sim, {"silver": 100, "barley": 200})
	var order := {"cargo": {"silver": 50}}
	check(_reason(sim, &"dilmun", order).contains("sea-road"), _reason(sim, &"dilmun", order))
	sim.flags["dilmun_contact"] = true
	check_eq(_reason(sim, &"dilmun", order), "Needs a working River Quay.")
	check_eq(sim.region.send_expedition(sim, &"dilmun", order), 0)
	var quay := _quay(sim)
	check_eq(_reason(sim, &"dilmun", order), "")
	quay.flooded = true
	check_eq(_reason(sim, &"dilmun", order), "Needs a working River Quay.", "a drowned quay launches nothing")
	quay.flooded = false
	check_eq(_reason(sim, &"dilmun", {}), "Too little to be worth the journey: load more silver or barley.")
	check_eq(_reason(sim, &"dilmun", {"cargo": {"silver": 5}}), "Too little to be worth the journey: load more silver or barley.")
	check_eq(_reason(sim, &"dilmun", {"cargo": {"copper": 10}}), "Dilmun has no use for Copper.")
	check_eq(_reason(sim, &"dilmun", {"cargo": {"silver": 91}}), "At most 90 Silver can be carried.")
	check_eq(_reason(sim, &"dilmun", {"cargo": {"silver": 50}, "escort": {"phalanx": 2}}), "Phalanx Spearman cannot escort this journey.")
	check_eq(_reason(sim, &"dilmun", {"cargo": {"silver": 50}, "escort": {"war_barge": 1}}), "Only 0 River War-Barge fit for duty (asked for 1).")
	_stock(sim, {"silver": 20, "barley": 200})
	check_eq(_reason(sim, &"dilmun", order), "Needs 50 Silver (cargo).")
	_stock(sim, {"silver": 100, "barley": 10})
	check_eq(_reason(sim, &"dilmun", order), "Needs 20 Barley (provisions).")
	_stock(sim, {"silver": 100, "barley": 110})
	check_eq(_reason(sim, &"dilmun", {"cargo": {"barley": 100}}), "Needs 120 Barley (cargo and provisions).")
	check_eq(sim.region.send_expedition(sim, &"dilmun", {"cargo": {"barley": 100}}), 0)
	check_near(sim.resource(&"barley"), 110.0, 0.0001, "a refused order costs nothing")
	check(sim.region.active_expeditions(sim).is_empty())
	# The preview carries the same verdict, with the numbers the panel needs.
	var preview: Dictionary = sim.region.expedition_preview(sim, &"dilmun", {"cargo": {"barley": 100}})
	check(not preview["ok"] and String(preview["reason"]).contains("Needs 120 Barley"))
	check_near(float(preview["expected"]), 20.0, 0.0001, "0.2 copper per barley")
	sim.outcome = &"defeat_unrest"
	check_eq(_reason(sim, &"dilmun", order), "The reign has ended.")


func test_trade_yields_follow_patron_techs_flags_and_charters() -> void:
	var order := {"cargo": {"silver": 50}}
	var sim := _new_sim()
	_open_sea(sim)
	_stock(sim, {"silver": 100, "barley": 200})
	var dilmun := RegionData.destination("dilmun")
	check_near(Expeditions.yield_mult(sim.region, sim, dilmun), 1.0)
	sim.flags["tech_standardized_shekel_weights"] = true
	check_near(float(sim.region.expedition_preview(sim, &"dilmun", order)["expected"]), 33.0, 0.0001, "honest weights +10%")
	sim.flags.erase("tech_standardized_shekel_weights")
	sim.flags["dilmun_charter"] = true
	check_near(Expeditions.yield_mult(sim.region, sim, dilmun), 1.15)
	check_near(float(sim.region.expedition_preview(sim, &"dilmun", order)["expected"]), 34.0, 0.0001, "whole ingots only")
	sim.flags.erase("dilmun_charter")
	sim.flags["dilmun_wary"] = true
	check_near(Expeditions.yield_mult(sim.region, sim, dilmun), 0.85)
	sim.flags.erase("dilmun_wary")
	# Navigation charts: a shorter voyage and fewer storms.
	sim.flags["tech_dilmun_navigation_charts"] = true
	var charted: Dictionary = sim.region.expedition_preview(sim, &"dilmun", order)
	check_eq(int(charted["days"]), 39)
	check_near(_hazard(charted, "storm"), 0.05)
	check_near(_hazard(charted, "pirates"), 0.16)
	check_eq(int(sim.region.destination(sim, &"dilmun")["days"]), 39)
	sim.flags.erase("tech_dilmun_navigation_charts")
	# A Trade Charter with a city on the route: its own +5% and help at the gate.
	check(sim.region.grant_contract(sim, &"eridu", &"trade_charter"))
	check_near(Expeditions.yield_mult(sim.region, sim, dilmun), 1.05 * 1.1, 0.0001)
	var chartered: Dictionary = sim.region.expedition_preview(sim, &"dilmun", order)
	check_near(float(chartered["expected"]), 34.0, 0.0001)
	check(" ".join(chartered["notes"]).contains("Trade Charter with Eridu"), str(chartered["notes"]))
	# Utu's merchants do better everywhere.
	var utu := _new_sim(11, &"utu")
	_open_sea(utu)
	_stock(utu, {"silver": 100, "barley": 200})
	check_near(float(utu.region.expedition_preview(utu, &"dilmun", order)["expected"]), 36.0, 0.0001, "Utu +20%")


func test_hostile_gate_cities_take_their_toll() -> void:
	var sim := _new_sim()
	_open_sea(sim)
	_stock(sim, {"silver": 100, "barley": 200, "copper": 0})
	var order := {"cargo": {"silver": 50}}
	_set_relation(sim, &"ur", -60.0)
	var preview: Dictionary = sim.region.expedition_preview(sim, &"dilmun", order)
	check_near(float(preview["expected"]), 22.0, 0.0001, "Ur takes a quarter")
	check_near(_hazard(preview, "pirates"), 0.26, 0.0001, "and looks away from the pirates")
	check_near(_hazard(preview, "storm"), 0.10)
	check(" ".join(preview["notes"]).contains("Ur is hostile"), str(preview["notes"]))
	check(" ".join(sim.region.destination(sim, &"dilmun")["notes"]).contains("Ur is hostile"))
	check(sim.region.send_expedition(sim, &"dilmun", order) > 0)
	_days(sim, 48)
	var report: Dictionary = sim.region.recent_reports()[0]
	check_eq(int(report["gained"].get("copper", 0)) + int(report["lost"].get("copper", 0)), 22)
	check(" ".join(report["events"]).contains("Ur took a toll on every ingot"), str(report["events"]))
	_set_relation(sim, &"eridu", -60.0)
	_set_relation(sim, &"ur", -60.0)
	preview = sim.region.expedition_preview(sim, &"dilmun", order)
	check_near(float(preview["expected"]), 16.0, 0.0001, "two tolls")
	check_near(_hazard(preview, "pirates"), 0.36, 0.0001)
	# War-barges frighten pirates, never storms.
	_troops(sim, {"war_barge": 3})
	var guarded: Dictionary = sim.region.expedition_preview(sim, &"dilmun", {"cargo": {"silver": 50}, "escort": {"war_barge": 3}})
	check(float(guarded["escort_power"]) >= 24.0, "three barges cover the pirates (%f)" % float(guarded["escort_power"]))
	check_near(_hazard(guarded, "pirates"), 0.36 * 0.4, 0.0001)
	check_near(_hazard(guarded, "storm"), 0.10)
	check(float(guarded["risk"]) < float(preview["risk"]))


# --- Elam ----------------------------------------------------------------------------------

func test_elam_caravans() -> void:
	var sim := _new_sim()
	_stock(sim, {"silver": 200, "barley": 400, "tin": 0})
	var order := {"cargo": {"silver": 60}}
	check(_reason(sim, &"elam", order).contains("year 4"), _reason(sim, &"elam", order))
	sim.day = 4 * YEAR
	check_eq(_reason(sim, &"elam", order), "", "caravans need no quay")
	var preview: Dictionary = sim.region.expedition_preview(sim, &"elam", order)
	check_eq(int(preview["days"]), 64)
	check_eq(preview["cost"], {"silver": 60.0, "barley": 30.0})
	check_eq(String(preview["returns"]), "tin")
	check_near(float(preview["expected"]), 30.0, 0.0001)
	check_near(_hazard(preview, "rockfall"), 0.06)
	check_near(_hazard(preview, "raiders"), 0.26)
	# A wronged Elam trades hard and raids harder.
	sim.flags["elam_wronged"] = true
	var wronged: Dictionary = sim.region.expedition_preview(sim, &"elam", order)
	check_near(float(wronged["expected"]), 24.0, 0.0001)
	check_near(_hazard(wronged, "raiders"), 0.41, 0.0001)
	sim.flags.erase("elam_wronged")
	# Lagash and Umma sit on the road east.
	_set_relation(sim, &"lagash", -60.0)
	var tolled: Dictionary = sim.region.expedition_preview(sim, &"elam", order)
	check_near(float(tolled["expected"]), 25.0, 0.0001, "30 x 0.85, whole ingots")
	check_near(_hazard(tolled, "raiders"), 0.34, 0.0001)
	check(" ".join(tolled["notes"]).contains("Lagash is hostile"))
	_set_relation(sim, &"lagash", 0.0)
	# A guard of spearmen keeps the raiders on the ridges.
	_troops(sim, {"phalanx": 10})
	var guarded: Dictionary = sim.region.expedition_preview(sim, &"elam", {"cargo": {"silver": 60}, "escort": {"phalanx": 10}})
	var power := float(guarded["escort_power"])
	check_near(power, float(sim.military.expedition_power(sim, {"phalanx": 10})), 0.0001, "the military rates the escort")
	check(power > 0.0)
	check_near(_hazard(guarded, "raiders"), 0.26 * (1.0 - 0.6 * minf(1.0, power / 26.0)), 0.0001)
	check_near(_hazard(guarded, "rockfall"), 0.06, 0.0001, "spears do not stop a flood")
	check_eq(_reason(sim, &"elam", {"cargo": {"silver": 60}, "escort": {"war_barge": 1}}), "River War-Barge cannot escort this journey.")
	# One caravan at a time.
	check(sim.region.send_expedition(sim, &"elam", order) > 0)
	check_eq(_reason(sim, &"elam", order), "The caravan is still on the road.")
	check(not sim.region.destination(sim, &"elam")["available"])
	_days(sim, 64)
	check_eq(sim.region.recent_reports().size(), 1)
	var report: Dictionary = sim.region.recent_reports()[0]
	check_eq(int(report["gained"].get("tin", 0)) + int(report["lost"].get("tin", 0)), 30)
	check_near(sim.resource(&"tin"), float(int(report["gained"].get("tin", 0))))
	check_eq(_reason(sim, &"elam", order), "")
	# No caravan crosses a war.
	check(sim.timeline.start_event(sim, &"elamite_incursion"), "the incursion begins")
	check(_reason(sim, &"elam", order).contains("incursion"), _reason(sim, &"elam", order))


# --- Escorts and risk ----------------------------------------------------------------------

func test_escorts_march_out_and_come_home() -> void:
	var sim := _new_sim()
	sim.day = 4 * YEAR
	_stock(sim, {"silver": 200, "barley": 400})
	_troops(sim, {"phalanx": 10, "levy": 5})
	var people := sim.population
	check_eq(_reason(sim, &"elam", {"cargo": {"silver": 60}, "escort": {"phalanx": 11}}), "Only 10 Phalanx Spearman fit for duty (asked for 11).")
	var escort := {"phalanx": 8, "levy": 5}
	var men := 8 * CombatResolver.unit_men("phalanx") + 5 * CombatResolver.unit_men("levy")
	check(sim.region.send_expedition(sim, &"elam", {"cargo": {"silver": 60}, "escort": escort}) > 0)
	check_eq(sim.military.fit(&"phalanx"), 2, "the escort has left the garrison")
	check_eq(sim.military.fit(&"levy"), 0)
	check_eq(sim.population, people - men, "and the city")
	check_eq(sim.region.active_expeditions(sim)[0]["escort"], {"phalanx": 8, "levy": 5})
	check_eq(_reason(sim, &"ur", {"cargo": {"silver": 20}, "escort": {"phalanx": 1}}), "This journey takes no escort.")
	_days(sim, 64)
	var report: Dictionary = sim.region.recent_reports()[0]
	var back: Dictionary = report["escort"]
	for id: String in escort:
		var returned := int(back["returned"].get(id, 0))
		var wounded := int(back["wounded"].get(id, 0))
		var fallen := int(back["fallen"].get(id, 0))
		check_eq(returned + wounded + fallen, int(escort[id]), "%s: every man accounted for" % id)
		check_eq(sim.military.fit(StringName(id)), (2 if id == "phalanx" else 0) + returned)
		check_eq(sim.military.wounded_count(StringName(id)), wounded)
	var dead := int(back["fallen"].get("phalanx", 0)) * CombatResolver.unit_men("phalanx") + int(back["fallen"].get("levy", 0)) * CombatResolver.unit_men("levy")
	check_eq(sim.population, people - dead, "the living are citizens again")


func test_escorts_cut_losses_on_the_same_dice() -> void:
	var sim := _new_sim()
	sim.day = 4 * YEAR
	var region: Region = sim.region
	var guard := {"phalanx": 13}
	_troops(sim, guard)
	var power := float(sim.military.expedition_power(sim, guard))
	check(power >= 26.0, "13 spearmen cover the foothill raiders (%f)" % power)
	var plain_lost := 0
	var guarded_lost := 0
	var half_lost := 0
	var plain_mishaps := 0
	var guarded_mishaps := 0
	var never_worse := true
	var least := 1000
	var always_told := true
	var casualties := 0
	var runs := 300
	for s in range(1, runs + 1):
		sim.rng.seed = s
		var plain: Dictionary = Expeditions.resolve(region, sim, _record(sim, "elam", {"silver": 80.0}))
		sim.military.roster["phalanx"] = 13
		sim.military.wounded.clear()
		sim.population = 400
		check(sim.military.detach(sim, guard))
		sim.rng.seed = s
		var guarded: Dictionary = Expeditions.resolve(region, sim, _record(sim, "elam", {"silver": 80.0}, guard.duplicate()))
		sim.military.roster["phalanx"] = 6
		sim.military.wounded.clear()
		check(sim.military.detach(sim, {"phalanx": 6}))
		sim.rng.seed = s
		var half: Dictionary = Expeditions.resolve(region, sim, _record(sim, "elam", {"silver": 80.0}, {"phalanx": 6}))
		var a := int(plain["lost"].get("tin", 0))
		var b := int(guarded["lost"].get("tin", 0))
		var c := int(half["lost"].get("tin", 0))
		plain_lost += a
		guarded_lost += b
		half_lost += c
		plain_mishaps += 1 if a > 0 else 0
		guarded_mishaps += 1 if b > 0 else 0
		never_worse = never_worse and b <= c and c <= a
		least = mini(least, int(plain["gained"].get("tin", 0)))
		always_told = always_told and String(plain["text"]) != "" and String(guarded["text"]) != ""
		always_told = always_told and int(plain["gained"].get("tin", 0)) + a == 40 and int(guarded["gained"].get("tin", 0)) + b == 40
		casualties += _sum(half["escort"]["wounded"]) + _sum(half["escort"]["fallen"])
		check_eq(_sum(half["escort"]["returned"]) + _sum(half["escort"]["wounded"]) + _sum(half["escort"]["fallen"]), 6)
	check(never_worse, "on the same dice an escort never loses more")
	check(plain_mishaps > runs / 6 and plain_mishaps < runs / 2, "unescorted caravans meet trouble about three times in ten (%d of %d)" % [plain_mishaps, runs])
	check(guarded_mishaps * 3 < plain_mishaps, "a full guard meets far less (%d against %d)" % [guarded_mishaps, plain_mishaps])
	check(guarded_lost * 4 < plain_lost, "and loses far less tin (%d against %d)" % [guarded_lost, plain_lost])
	check(half_lost < plain_lost and half_lost > guarded_lost, "half a guard helps half as much (%d)" % half_lost)
	check(least >= 6, "the worst homecoming still brought %d of 40 tin" % least)
	check(always_told, "every expedition reports, and its sums add up")
	check(casualties > 0, "an outmatched guard bleeds for the cargo")
	check(plain_lost > 0)


# --- The Cedar Forest ----------------------------------------------------------------------

func test_cedar_forest_needs_an_escort_until_the_road_is_open() -> void:
	var sim := _new_sim()
	_quay(sim)
	_stock(sim, {"silver": 200, "barley": 500, "cedar": 0})
	var view: Dictionary = sim.region.destination(sim, &"cedar_forest")
	check(view["available"], String(view["unavailable_reason"]))
	var notes := " ".join(view["notes"])
	check(notes.contains("cedar road is closed") and notes.contains("Humbaba"), notes)
	var cargo := {"silver": 40}
	check_eq(_reason(sim, &"cedar_forest", {"cargo": cargo}), "The cedar road is closed: send an escort strong enough to force it (power 0 of 24).")
	_troops(sim, {"phalanx": 12, "levy": 4})
	var weak: String = _reason(sim, &"cedar_forest", {"cargo": cargo, "escort": {"levy": 4}})
	check(weak.contains("cedar road is closed") and weak.contains("of 24"), weak)
	check_eq(_reason(sim, &"cedar_forest", {"cargo": cargo, "escort": {"war_barge": 1}}), "River War-Barge cannot escort this journey.")
	var order := {"cargo": cargo, "escort": {"phalanx": 12}}
	var preview: Dictionary = sim.region.expedition_preview(sim, &"cedar_forest", order)
	check(preview["ok"], String(preview["reason"]))
	var power := float(preview["escort_power"])
	check(power >= 24.0, "twelve spearmen force the road (%f)" % power)
	check_eq(int(preview["days"]), 96)
	check_eq(preview["cost"], {"silver": 40.0, "barley": 50.0})
	check_near(float(preview["boss_chance"]), 0.65, 0.0001, "Humbaba waits")
	var reward := float(sim.mod(&"expedition_reward_mult"))
	check_near(float(preview["expected"]), floorf((40.0 * 0.5 + minf(25.0, power * 0.5)) * reward + 0.0001), 0.0001, "bought timber plus what the escort fells")
	check_eq(_reason(sim, &"cedar_forest", {"escort": {"phalanx": 12}}), "", "axes alone are cargo enough")
	# The whole journey: the escort leaves, the rafts come home, every man is accounted for.
	var id: int = sim.region.send_expedition(sim, &"cedar_forest", order)
	check(id > 0)
	check_eq(sim.military.fit(&"phalanx"), 0)
	_days(sim, 95)
	check(sim.region.recent_reports().is_empty())
	_days(sim, 1)
	var report: Dictionary = sim.region.recent_reports()[0]
	check_eq(String(report["kind"]), "cedar")
	var back: Dictionary = report["escort"]
	check_eq(_sum(back["returned"]) + _sum(back["wounded"]) + _sum(back["fallen"]), 12)
	check_eq(sim.military.fit(&"phalanx"), _sum(back["returned"]))
	check_near(sim.resource(&"cedar"), float(int(report["gained"].get("cedar", 0))))
	check_eq(Conditions.flag(sim, "cedar_route_open"), report["effects"].get("flags", []).has("cedar_route_open"))
	# Once the road is open and the guardian dead, timber is a matter of silver.
	sim.flags["cedar_route_open"] = true
	sim.flags["humbaba_felled"] = true
	var open: Dictionary = sim.region.expedition_preview(sim, &"cedar_forest", {"cargo": cargo})
	check(open["ok"], String(open["reason"]))
	check_near(float(open["boss_chance"]), 0.0)
	check_near(float(open["expected"]), floorf(20.0 * reward + 0.0001))
	check(sim.region.destination(sim, &"cedar_forest")["notes"].is_empty())
	sim.flags.erase("humbaba_felled")
	check_near(float(sim.region.expedition_preview(sim, &"cedar_forest", {"cargo": cargo})["boss_chance"]), 0.3, 0.0001, "an open road still passes his grove")
	# Kish holds the river above the city.
	_set_relation(sim, &"kish", -60.0)
	var tolled: Dictionary = sim.region.expedition_preview(sim, &"cedar_forest", {"cargo": cargo})
	check_near(float(tolled["expected"]), floorf(20.0 * 0.8 * reward + 0.0001))
	check_near(_hazard(tolled, "hill_tribes"), 0.22, 0.0001)


func test_humbaba_can_be_felled_or_can_break_the_expedition() -> void:
	var sim := _new_sim()
	var region: Region = sim.region
	var guard := {"phalanx": 12}
	var saw_win := false
	var saw_loss := false
	var saw_quiet := false
	var reward := float(sim.mod(&"expedition_reward_mult"))
	for s in range(1, 81):
		sim.flags.erase("cedar_route_open")
		sim.flags.erase("humbaba_felled")
		sim.military.roster["phalanx"] = 12
		sim.military.wounded.clear()
		sim.population = 400
		sim.devotion = 50.0
		_stock(sim, {"cedar": 0})
		check(sim.military.detach(sim, guard))
		sim.rng.seed = s
		var report: Dictionary = Expeditions.resolve(region, sim, _record(sim, "cedar_forest", {"silver": 40.0}, guard.duplicate()))
		var flags: Array = report["effects"].get("flags", [])
		var events := " ".join(report["events"])
		var hurt := _sum(report["escort"]["wounded"]) + _sum(report["escort"]["fallen"])
		check_eq(_sum(report["escort"]["returned"]) + hurt, 12)
		check(int(report["gained"].get("cedar", 0)) >= 1, "some timber always comes home")
		check_near(sim.resource(&"cedar"), float(int(report["gained"].get("cedar", 0))))
		if flags.has("humbaba_felled"):
			saw_win = true
			check(Conditions.flag(sim, "humbaba_felled") and Conditions.flag(sim, "cedar_route_open"), "felling him opens the road")
			check(events.contains("Humbaba is felled"), events)
			check_near(float(report["effects"]["devotion"]), 4.0)
			check_near(sim.devotion, 50.0 + 4.0 * float(sim.mod(&"devotion_gain_mult")), 0.01)
			check(int(report["gained"].get("cedar", 0)) + int(report["lost"].get("cedar", 0)) >= int(floorf(62.0 * reward)), "his grove is worth 30 trunks more")
			check(_chronicle_has(sim, "Humbaba, guardian of the Cedar Forest, was felled"))
		elif events.contains("The party ran"):
			saw_loss = true
			check(not report["success"], "a rout is no success")
			check(not Conditions.flag(sim, "cedar_route_open") and not Conditions.flag(sim, "humbaba_felled"), "the road stays closed")
			check_near(float(report["effects"]["devotion"]), -2.0)
			check(sim.devotion < 50.0)
			check(hurt >= 4, "the forest takes a third of the escort at least (%d)" % hurt)
			check(int(report["lost"].get("cedar", 0)) > int(report["gained"].get("cedar", 0)))
		else:
			saw_quiet = true
			check(flags.has("cedar_route_open") and Conditions.flag(sim, "cedar_route_open"), "an unbroken escort opens the road")
			check(not Conditions.flag(sim, "humbaba_felled"))
			check(events.contains("road to the cedars lies open"), events)
	check(saw_win, "some expedition fells Humbaba")
	check(saw_loss, "some expedition is broken by him")
	check(saw_quiet, "some expedition never meets him")


# --- Nippur --------------------------------------------------------------------------------

func test_offerings_to_the_ekur_earn_me_tablets() -> void:
	var sim := _new_sim()
	_stock(sim, {"silver": 600, "barley": 100})
	sim.devotion = 40.0
	var gain := float(sim.mod(&"devotion_gain_mult"))
	var tablets := Conditions.me_tablets(sim)
	var relation: float = sim.region.relation(&"nippur")
	check_near(relation, 35.0, 0.0001, "Enlil's own city starts as kin")
	check_eq(_reason(sim, &"nippur_ekur"), "No one goes to The Ekur of Nippur empty-handed: send silver.")
	check_eq(_reason(sim, &"nippur_ekur", {"cargo": {"silver": 5}}), "Send at least 10 Silver.")
	check_eq(_reason(sim, &"nippur_ekur", {"cargo": {"silver": 130}}), "At most 120 Silver can be carried.")
	check_eq(_reason(sim, &"nippur_ekur", {"cargo": {"barley": 60}}), "The Ekur of Nippur has no use for Barley.")
	check_eq(_reason(sim, &"nippur_ekur", {"cargo": {"silver": 50}, "escort": {"levy": 1}}), "This journey takes no escort.")
	var order := {"cargo": {"silver": 100}}
	var preview: Dictionary = sim.region.expedition_preview(sim, &"nippur_ekur", order)
	check(preview["ok"], String(preview["reason"]))
	check_eq(int(preview["days"]), 24)
	check_eq(String(preview["expected_label"]), "Devotion")
	check_near(float(preview["expected"]), 10.0 * gain, 0.0001)
	check(preview["hazards"].is_empty() and float(preview["risk"]) == 0.0, "the road to Nippur is safe")
	check_eq(sim.region.ekur_standing(), {"offered": 0.0, "tablets_granted": 0, "tablets_total": 3, "next_threshold": 100.0})
	check(sim.region.send_expedition(sim, &"nippur_ekur", order) > 0)
	check_near(sim.resource(&"silver"), 500.0)
	check_eq(_reason(sim, &"ur", {"cargo": {"silver": 20}}), "Your envoy has not yet returned.", "the same envoy carries the offering")
	_days(sim, 24)
	var report: Dictionary = sim.region.recent_reports()[0]
	check_eq(String(report["kind"]), "offering")
	check(report["success"])
	check_near(sim.devotion, 40.0 + 10.0 * gain, 0.001)
	check_near(sim.region.relation(&"nippur"), relation + 20.0, 0.0001, "Nippur remembers the gift")
	check_eq(Conditions.me_tablets(sim), tablets + 1, "a hundred shekels earn the first Me")
	check_eq(int(report["effects"]["me_tablets"]), 1)
	check(String(report["text"]).contains("Sacred Me"), String(report["text"]))
	check(_chronicle_has(sim, "Offering to the Ekur was received"))
	check_eq(sim.region.ekur_standing(), {"offered": 100.0, "tablets_granted": 1, "tablets_total": 3, "next_threshold": 260.0})
	# The second tablet asks for more.
	check(sim.region.send_expedition(sim, &"nippur_ekur", order) > 0)
	_days(sim, 24)
	check_eq(Conditions.me_tablets(sim), tablets + 1, "200 of 260")
	check(not sim.region.recent_reports()[1]["effects"].has("me_tablets"))
	check(sim.region.send_expedition(sim, &"nippur_ekur", {"cargo": {"silver": 60}}) > 0)
	_days(sim, 24)
	check_eq(Conditions.me_tablets(sim), tablets + 2, "260 reached")
	check_near(float(sim.region.ekur_standing()["next_threshold"]), 520.0)
	# The devotion of a single offering is capped.
	check_near(float(sim.region.expedition_preview(sim, &"nippur_ekur", {"cargo": {"silver": 120}})["expected"]), 12.0 * gain, 0.0001)
	# A city in Nippur's favour is heard sooner.
	var favoured := _new_sim()
	_stock(favoured, {"silver": 200})
	favoured.flags["nippur_favor"] = true
	check_near(float(favoured.region.expedition_preview(favoured, &"nippur_ekur", {"cargo": {"silver": 80}})["expected"]), 10.0 * gain, 0.0001)
	check(favoured.region.send_expedition(favoured, &"nippur_ekur", {"cargo": {"silver": 80}}) > 0)
	_days(favoured, 24)
	check_eq(Conditions.me_tablets(favoured), tablets + 1, "80 shekels weigh as 100")
	# An enemy of Nippur finds the gates shut.
	var shunned := _new_sim()
	_stock(shunned, {"silver": 200})
	_set_relation(shunned, &"nippur", -50.0)
	check_eq(_reason(shunned, &"nippur_ekur", order), "The gates of the Ekur are closed to you while Nippur counts you an enemy.")


# --- Envoys --------------------------------------------------------------------------------

func test_envoys_carry_gifts_to_rival_courts() -> void:
	var sim := _new_sim()
	_stock(sim, {"silver": 300, "barley": 600})
	check_near(sim.region.relation(&"ur"), 0.0)
	check_eq(_reason(sim, &"ur"), "No one goes to Ur empty-handed: send silver or barley.")
	check_eq(_reason(sim, &"ur", {"cargo": {"silver": 5}}), "Send at least 10 Silver.")
	check_eq(_reason(sim, &"ur", {"cargo": {"barley": 20}}), "Send at least 50 Barley.")
	check_eq(_reason(sim, &"ur", {"cargo": {"silver": 81}}), "At most 80 Silver can be carried.")
	var order := {"cargo": {"silver": 40}}
	var preview: Dictionary = sim.region.expedition_preview(sim, &"ur", order)
	check(preview["ok"], String(preview["reason"]))
	check_eq(int(preview["days"]), 26)
	check_eq(String(preview["kind"]), "envoy")
	check_eq(String(preview["expected_label"]), "relation with Ur")
	check_near(float(preview["expected"]), 40.0 * 0.3 * 1.1, 0.0001, "Ur's greed 1.1")
	check_eq(preview["cost"], {"silver": 40.0}, "envoys feed themselves")
	check_near(float(sim.region.expedition_preview(sim, &"ur", {"cargo": {"barley": 100}})["expected"]), 100.0 * 0.04 * 1.1, 0.0001)
	check_near(float(sim.region.expedition_preview(sim, &"nippur", order)["expected"]), 40.0 * 0.3 * 0.8, 0.0001, "priests are harder to buy")
	check(sim.region.send_expedition(sim, &"ur", order) > 0)
	check_eq(String(sim.region.active_expeditions(sim)[0]["name"]), "Envoy to Ur")
	check_eq(_reason(sim, &"kish", order), "Your envoy has not yet returned.")
	_days(sim, 26)
	check_near(sim.region.relation(&"ur"), 13.2, 0.001)
	var report: Dictionary = sim.region.recent_reports()[0]
	check_eq(String(report["kind"]), "envoy")
	check_near(float(report["effects"]["relations"]["ur"]), 13.2, 0.0001)
	check(String(report["text"]).contains("Mesannepada of Ur received your envoy") and String(report["text"]).contains("+13"), String(report["text"]))
	# Gifts pressed on the same court too often are worth less.
	check_near(float(sim.region.expedition_preview(sim, &"ur", order)["expected"]), 13.2 * 0.35, 0.0001, "the day after")
	check_near(float(sim.region.expedition_preview(sim, &"uruk", order)["expected"]), 40.0 * 0.3 * 1.0, 0.0001, "another court is fresh")
	_days(sim, 180)
	check_near(float(sim.region.expedition_preview(sim, &"ur", order)["expected"]), 13.2 * 0.5, 0.0001, "half a year on")
	_days(sim, 180)
	check_near(float(sim.region.expedition_preview(sim, &"ur", order)["expected"]), 13.2, 0.0001, "a year on")
	# A hostile court takes the gifts coldly.
	var cold := _new_sim()
	_stock(cold, {"silver": 300})
	_set_relation(cold, &"ur", -60.0)
	check_near(float(cold.region.expedition_preview(cold, &"ur", order)["expected"]), 13.2 * 0.6, 0.0001)
	check(cold.region.send_expedition(cold, &"ur", order) > 0)
	_days(cold, 26)
	var cold_report: Dictionary = cold.region.recent_reports()[0]
	check(String(cold_report["text"]).contains("kept your envoy waiting"), String(cold_report["text"]))
	check_near(cold.region.relation(&"ur"), -60.0 + 26.0 * 0.03 + 13.2 * 0.6, 0.01, "thawing a little all the same")


# --- Caps, reports, endings ----------------------------------------------------------------

func test_one_barge_per_quay_one_caravan_one_envoy() -> void:
	var sim := _new_sim()
	sim.day = 4 * YEAR
	_open_sea(sim)
	sim.flags["cedar_route_open"] = true
	_stock(sim, {"silver": 600, "barley": 900})
	var order := {"cargo": {"silver": 50}}
	check_eq(sim.region.expedition_slots(sim), {"water": {"used": 0, "max": 1}, "land": {"used": 0, "max": 1}, "envoy": {"used": 0, "max": 1}})
	check(sim.region.send_expedition(sim, &"dilmun", order) > 0)
	check_eq(_reason(sim, &"dilmun", order), "Every quay already has a barge away (1 of 1).")
	check_eq(_reason(sim, &"cedar_forest", order), "Every quay already has a barge away (1 of 1).", "rafts need a quay too")
	var second := _quay(sim)
	check_eq(sim.region.expedition_slots(sim)["water"], {"used": 1, "max": 2})
	check(sim.region.send_expedition(sim, &"cedar_forest", order) > 0, "a second quay, a second barge")
	check_eq(_reason(sim, &"dilmun", order), "Every quay already has a barge away (2 of 2).")
	second.flooded = true
	check_eq(sim.region.expedition_slots(sim)["water"], {"used": 2, "max": 1}, "a drowned quay launches nothing more")
	var unbuilt := _quay(sim)
	unbuilt.progress = 0.5
	check_eq(int(sim.region.expedition_slots(sim)["water"]["max"]), 1, "nor does a building site")
	# The caravan and the envoy are their own people.
	check(sim.region.send_expedition(sim, &"elam", order) > 0)
	check(sim.region.send_expedition(sim, &"uruk", {"cargo": {"silver": 20}}) > 0)
	check_eq(sim.region.expedition_slots(sim), {"water": {"used": 2, "max": 1}, "land": {"used": 1, "max": 1}, "envoy": {"used": 1, "max": 1}})
	check_eq(sim.region.active_expeditions(sim).size(), 4)
	var ids := {}
	for e: Dictionary in sim.region.active_expeditions(sim):
		ids[int(e["id"])] = true
	check_eq(ids.size(), 4, "each has its own id")
	_days(sim, 96)
	check_eq(sim.region.active_expeditions(sim).size(), 0, "all home")
	check_eq(sim.region.recent_reports().size(), 4)
	var order_home: Array[String] = []
	for r: Dictionary in sim.region.recent_reports():
		order_home.append(String(r["destination"]))
	check_eq(order_home, ["uruk", "dilmun", "elam", "cedar_forest"] as Array[String], "nearest first")


func test_only_the_latest_reports_are_kept() -> void:
	var sim := _new_sim()
	var region: Region = sim.region
	for i in 15:
		var record := _record(sim, "uruk", {"silver": 10.0})
		record["id"] = 100 + i
		record["day_due"] = sim.day + 1 + i
		region.expeditions.append(record)
	_days(sim, 15)
	var reports: Array = region.recent_reports()
	check_eq(reports.size(), 12)
	check_eq(int(reports[0]["id"]), 103)
	check_eq(int(reports[-1]["id"]), 114)
	check(region.active_expeditions(sim).is_empty())


func test_the_end_of_the_reign_strands_expeditions() -> void:
	var sim := _new_sim()
	_open_sea(sim)
	_stock(sim, {"silver": 100, "barley": 200, "copper": 0})
	check(sim.region.send_expedition(sim, &"dilmun", {"cargo": {"silver": 50}}) > 0)
	_days(sim, 20)
	sim.outcome = &"defeat_unrest"
	_days(sim, 60)
	check_eq(sim.region.active_expeditions(sim).size(), 1, "never resolved")
	check(sim.region.recent_reports().is_empty())
	check_near(sim.resource(&"copper"), 0.0)
	for d: Dictionary in sim.region.all_destinations(sim):
		check(not d["available"] and String(d["unavailable_reason"]) == "The reign has ended.", String(d["id"]))


# --- Determinism and saves -----------------------------------------------------------------

func _orders(sim: GameSim) -> void:
	sim.day = 4 * YEAR
	_open_sea(sim)
	_stock(sim, {"silver": 400, "barley": 600, "copper": 0, "tin": 0})
	_troops(sim, {"phalanx": 6})
	check(sim.region.send_expedition(sim, &"dilmun", {"cargo": {"silver": 60, "barley": 100}}) > 0)
	check(sim.region.send_expedition(sim, &"elam", {"cargo": {"silver": 70}, "escort": {"phalanx": 6}}) > 0)
	check(sim.region.send_expedition(sim, &"nippur_ekur", {"cargo": {"silver": 100}}) > 0)


func test_same_seed_and_orders_give_the_same_homecomings() -> void:
	var a := _new_sim(7)
	var b := _new_sim(7)
	_orders(a)
	_orders(b)
	_days(a, 70)
	_days(b, 70)
	check_eq(a.region.recent_reports().size(), 3)
	check_eq(_json(b.region.recent_reports()), _json(a.region.recent_reports()))
	check_eq(b.rng.state, a.rng.state)
	check_near(b.resource(&"copper"), a.resource(&"copper"))
	check_near(b.resource(&"tin"), a.resource(&"tin"))
	# Nothing is rolled until a journey ends, and then only for its own hazards.
	var c := _new_sim(7)
	var before := c.rng.state
	_orders(c)
	_days(c, 23)
	check_eq(c.rng.state, before, "no dice while everyone is on the road")
	_days(c, 1)
	check_eq(c.rng.state, before, "an offering rolls nothing")
	_days(c, 24)
	check(c.rng.state != before, "the sea rolls for the barge")


func test_expeditions_survive_a_save_and_come_home_the_same() -> void:
	var sim := _new_sim(23)
	_orders(sim)
	_days(sim, 10)
	var loaded := GameSim.new()
	loaded.from_dict(JSON.parse_string(_json(sim.to_dict())))
	check_eq(_json(loaded.region.active_expeditions(loaded)), _json(sim.region.active_expeditions(sim)))
	check_eq(loaded.region.active_expeditions(loaded).size(), 3)
	var away: Dictionary = loaded.region.active_expeditions(loaded)[1]
	check(away["id"] is int and away["day_due"] is int and away["escort"]["phalanx"] is int, "whole numbers are ints again")
	check_eq(loaded.region.next_expedition_id, sim.region.next_expedition_id)
	check_eq(loaded.region.expedition_slots(loaded), sim.region.expedition_slots(sim))
	check_eq(loaded.military.fit(&"phalanx"), 0, "the escort is still away")
	var home_a: Array = []
	var home_b: Array = []
	sim.region.expedition_returned.connect(func(r: Dictionary) -> void: home_a.append([sim.day, r["destination"]]))
	loaded.region.expedition_returned.connect(func(r: Dictionary) -> void: home_b.append([loaded.day, r["destination"]]))
	_days(sim, 60)
	_days(loaded, 60)
	check_eq(home_a.size(), 3)
	check_eq(home_b, home_a, "home on the same days")
	check_eq(_json(loaded.region.recent_reports()), _json(sim.region.recent_reports()), "with the same cargo and the same tale")
	check_eq(_json(loaded.region.to_dict()), _json(sim.region.to_dict()))
	check_eq(loaded.rng.state, sim.rng.state)
	for id: StringName in [&"copper", &"tin", &"silver", &"barley"]:
		check_near(loaded.resource(id), sim.resource(id), 0.0001, String(id))
	check_eq(loaded.military.fit(&"phalanx"), sim.military.fit(&"phalanx"))
	check_eq(loaded.population, sim.population)
	check_near(loaded.devotion, sim.devotion, 0.0001)
	# Reports themselves survive a second save.
	var again := GameSim.new()
	again.from_dict(JSON.parse_string(_json(loaded.to_dict())))
	check_eq(_json(again.region.recent_reports()), _json(loaded.region.recent_reports()))
	check_eq(again.region.ekur_standing(), loaded.region.ekur_standing())


func test_a_full_campaign_day_brings_expeditions_home() -> void:
	# The same journey with the whole simulation running (GameSim.step_day), saved midway.
	var sim := _new_sim(5)
	_open_sea(sim)
	_stock(sim, {"silver": 200, "barley": 400})
	check(sim.region.send_expedition(sim, &"dilmun", {"cargo": {"silver": 50}}) > 0)
	check(sim.region.send_expedition(sim, &"ur", {"cargo": {"silver": 40}}) > 0)
	for i in 10:
		sim.step_day()
	var loaded := GameSim.new()
	loaded.from_dict(JSON.parse_string(_json(sim.to_dict())))
	for i in 45:
		sim.step_day()
		loaded.step_day()
	check_eq(sim.region.recent_reports().size(), 2, "both came home during ordinary days")
	check(sim.region.active_expeditions(sim).is_empty())
	check_eq(_json(loaded.region.recent_reports()), _json(sim.region.recent_reports()), "and the loaded campaign saw the same")
	check(sim.region.relation(&"ur") > 10.0, "the envoy's gift landed (%f)" % sim.region.relation(&"ur"))
