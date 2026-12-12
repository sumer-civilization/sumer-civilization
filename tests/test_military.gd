extends "res://tests/test_case.gd"
## Army roster, recruitment, upkeep, the wounded, city defence, raids fought through story
## content, detachments and persistence, on a real GameSim.

const GameSim := preload("res://scripts/sim/game_sim.gd")
const BuildingInstance := preload("res://scripts/sim/building_instance.gd")
const CampaignTimeline := preload("res://scripts/sim/campaign_timeline.gd")
const CombatResolver := preload("res://scripts/sim/combat_resolver.gd")
const Conditions := preload("res://scripts/sim/conditions.gd")
const StoryRaid := preload("res://scripts/sim/story_raid.gd")

const ALL_TECHS: Array[StringName] = [
	&"copper_spearheads", &"close_order_phalanx_drill", &"tin_bronze_alloying", &"kunga_hybrid_breeding", &"votive_battle_steles",
]


func _new_sim(p_seed: int = 5, population: int = 200, deity: StringName = &"enki") -> GameSim:
	var sim := GameSim.new()
	sim.new_campaign(p_seed, deity)
	sim.story_enabled = false
	sim.population = population
	return sim


func _grant(sim: GameSim, stock: Dictionary) -> void:
	for id: String in stock:
		sim.resources[StringName(id)] = float(stock[id])


func _add_building(sim: GameSim, type: StringName, count: int = 1, workers: int = 0) -> void:
	for i in count:
		var b := BuildingInstance.new()
		b.id = 9000 + sim.buildings.size()
		b.type = type
		b.progress = 1.0
		b.workers = workers
		sim.buildings[b.id] = b


## A military that fights nothing (what the placeholder used to be).
class IdleMilitary extends "res://scripts/sim/military.gd":
	var calls: int = 0

	func defend_raid(_sim, _spec: Dictionary) -> Dictionary:
		calls += 1
		return {"won": false, "text": ""}


## A city that can muster everything: all war techs, a gate, a quay, plenty in store.
func _armed_sim(p_seed: int = 5, population: int = 200) -> GameSim:
	var sim := _new_sim(p_seed, population)
	for tech: StringName in ALL_TECHS:
		sim.techs.grant(sim, tech, true)
	_add_building(sim, &"lapis_gate")
	_add_building(sim, &"quay")
	sim.devotion = 70.0
	_grant(sim, {"barley": 2000, "bronze": 300, "silver": 500, "cedar": 200, "bitumen": 200, "mudbrick": 500})
	return sim


func _days(sim: GameSim, days: int) -> void:
	for i in days:
		sim.day += 1
		sim.military.on_day(sim)


func _restore(sim: GameSim) -> GameSim:
	var copy := GameSim.new()
	copy.from_dict(JSON.parse_string(JSON.stringify(sim.to_dict())))
	return copy


func _battles(sim: GameSim) -> int:
	var count := 0
	for entry: Dictionary in sim.chronicle:
		if String(entry["kind"]) == "battle":
			count += 1
	return count


# --- Units and requirements ----------------------------------------------------------------

func test_units_are_listed_for_the_muster() -> void:
	var sim := _new_sim()
	var ids: Array[String] = []
	for def: Dictionary in sim.military.all_units():
		ids.append(String(def["id"]))
	var expected: Array[String] = ["levy", "phalanx", "archer", "battle_cart", "war_barge", "sapper", "retinue"]
	check_eq(ids, expected)
	check_eq(String(sim.military.unit(&"phalanx")["sumerian"]), "Shukergallum")
	check(sim.military.unit(&"nobody").is_empty())
	var status: Dictionary = sim.military.unit_status(sim, &"phalanx")
	check(not status["can_recruit"] and String(status["reason"]) != "", "the panel gets the reason")
	check_eq(int(status["fit"]), 0)
	for techs_needed: Array in [["phalanx", "close_order_phalanx_drill"], ["archer", "copper_spearheads"], ["sapper", "tin_bronze_alloying"],
			["battle_cart", "kunga_hybrid_breeding"], ["retinue", "votive_battle_steles"]]:
		check((sim.military.unit(StringName(techs_needed[0]))["requires"]["techs"] as Array).has(techs_needed[1]), "%s needs %s" % techs_needed)
	for def: Dictionary in sim.military.all_units():
		for tech: String in def["requires"].get("techs", []):
			check(not sim.techs.tech(StringName(tech)).is_empty(), "%s requires a real tech (%s)" % [def["id"], tech])
		for res: String in def["cost"]:
			check(GameSim.RESOURCE_IDS.has(StringName(res)), "%s costs a real resource (%s)" % [def["id"], res])
		for res: String in def["upkeep"]:
			check(["barley", "silver"].has(res), "%s upkeep is barley and silver" % def["id"])
	check(sim.military.unit(&"phalanx")["cost"].has("bronze") and sim.military.unit(&"battle_cart")["cost"].has("bronze") and sim.military.unit(&"retinue")["cost"].has("bronze"))
	check(sim.military.unit(&"battle_cart")["cost"].has("cedar") and sim.military.unit(&"war_barge")["cost"].has("cedar"))


func test_requirements_fail_with_reasons() -> void:
	var sim := _new_sim()
	_grant(sim, {"barley": 500, "bronze": 0, "silver": 0})
	check(sim.military.can_recruit(sim, &"levy")["ok"], "the levy needs no gate and no teaching")
	check_eq(String(sim.military.can_recruit(sim, &"chariot_of_fire")["reason"]), "Unknown unit.")
	check(not sim.military.can_recruit(sim, &"levy", 0)["ok"])

	var check_phalanx: Dictionary = sim.military.can_recruit(sim, &"phalanx")
	check(not check_phalanx["ok"])
	check_eq(String(check_phalanx["reason"]), "Requires the teaching of Close-Order Phalanx Drill.")
	check(not sim.military.recruit(sim, &"phalanx"), "recruit refuses too")
	sim.techs.grant(sim, &"close_order_phalanx_drill", true)
	check(String(sim.military.can_recruit(sim, &"phalanx")["reason"]).contains("muster at the city gates"), "no gate, no muster")
	_add_building(sim, &"rampart")
	check_eq(String(sim.military.can_recruit(sim, &"phalanx")["reason"]), "Needs 2 Bronze.")
	check_eq(String(sim.military.can_recruit(sim, &"phalanx", 5)["reason"]), "Needs 10 Bronze.")
	_grant(sim, {"bronze": 10})
	check(sim.military.can_recruit(sim, &"phalanx", 5)["ok"])
	_grant(sim, {"bronze": 10, "barley": 20})
	check_eq(String(sim.military.can_recruit(sim, &"phalanx", 5)["reason"]), "Needs 30 Barley.")

	# An unfinished or flooded gate does not count.
	var other := _new_sim()
	other.techs.grant(other, &"copper_spearheads", true)
	_grant(other, {"barley": 500, "silver": 50})
	_add_building(other, &"lapis_gate")
	var gate: BuildingInstance = other.buildings_of_type(&"lapis_gate")[0]
	gate.progress = 0.5
	check(not other.military.can_recruit(other, &"archer")["ok"], "a gate still being built musters nobody")
	gate.progress = 1.0
	check(other.military.can_recruit(other, &"archer")["ok"])

	# War-barges need a quay, the retinue the god's favour.
	var armed := _armed_sim()
	for b: BuildingInstance in armed.buildings_of_type(&"quay"):
		armed.buildings.erase(b.id)
	check(String(armed.military.can_recruit(armed, &"war_barge")["reason"]).contains("River Quay"))
	_add_building(armed, &"quay")
	check(armed.military.can_recruit(armed, &"war_barge")["ok"])
	armed.devotion = 40.0
	check(String(armed.military.can_recruit(armed, &"retinue")["reason"]).begins_with("Needs Devotion 60"))
	armed.devotion = 60.0
	check(armed.military.can_recruit(armed, &"retinue")["ok"])


# --- Roster --------------------------------------------------------------------------------

func test_recruit_train_disband_and_population() -> void:
	var sim := _armed_sim(5, 100)
	var changes: Array = []
	sim.military.roster_changed.connect(func() -> void: changes.append(1))
	var barley := sim.resource(&"barley")
	var workers := sim.workforce_total()
	check_eq(sim.military.max_soldiers(sim), 25, "a quarter of the city may bear arms")
	check_eq(sim.military.free_citizens(sim), 25)
	check(sim.military.recruit(sim, &"levy", 5))
	check_near(sim.resource(&"barley"), barley - 20.0, 0.0001, "5 levies cost 4 barley each")
	check_eq(sim.population, 100, "recruits stay citizens")
	check_eq(sim.military.soldiers_total(), 5, "but count as soldiers from the day they are called")
	check_eq(sim.military.fit(&"levy"), 0)
	check_eq(sim.military.in_training(&"levy"), 5)
	check_eq(sim.military.training_days_left(&"levy"), 5)
	check(sim.workforce_total() < workers, "soldiers leave the workforce")
	check_eq(changes.size(), 1, "roster_changed")
	_days(sim, 4)
	check_eq(sim.military.fit(&"levy"), 0, "still drilling")
	_days(sim, 1)
	check_eq(sim.military.fit(&"levy"), 5, "fit after their training days")
	check_eq(sim.military.in_training(&"levy"), 0)
	check_eq(int(sim.military.roster["levy"]), 5)
	check_eq(int(sim.military.roster.get(&"levy", 0)), 5, "String and StringName keys both find a unit")
	check_eq(sim.military.soldiers_total(), 5)

	# Carts and barges take more than one citizen each.
	check(sim.military.recruit(sim, &"battle_cart", 2))
	check_eq(sim.military.soldiers_total(), 9)
	check(sim.military.recruit(sim, &"war_barge", 1))
	check_eq(sim.military.soldiers_total(), 15)
	check_eq(sim.military.free_citizens(sim), 10)
	var refused: Dictionary = sim.military.can_recruit(sim, &"phalanx", 11)
	check(not refused["ok"] and String(refused["reason"]).contains("only 10 can be spared"), "the fields keep their share: %s" % refused["reason"])
	check(not sim.military.recruit(sim, &"phalanx", 11))
	check(sim.military.recruit(sim, &"phalanx", 10))
	check(String(sim.military.can_recruit(sim, &"levy")["reason"]).begins_with("No citizens can be spared"))
	check_eq(sim.military.soldiers_total(), 25)
	check_eq(sim.population, 100)

	# Disbanding sends them back to work: fit first, then recruits.
	var before := sim.workforce_total()
	check(sim.military.disband(sim, &"levy", 3))
	check_eq(sim.military.fit(&"levy"), 2)
	check_eq(sim.military.soldiers_total(), 22)
	check_eq(sim.population, 100)
	check(sim.workforce_total() > before, "and they pick up their tools again")
	check(not sim.military.disband(sim, &"levy", 3), "cannot disband more than there are")
	check_eq(sim.military.fit(&"levy"), 2)
	check(sim.military.disband(sim, &"phalanx", 4), "recruits can be sent home too")
	check_eq(sim.military.in_training(&"phalanx"), 6)
	check(not sim.military.disband(sim, &"retinue", 1))
	_days(sim, 60)
	check_eq(sim.military.fit(&"phalanx"), 6)
	check_eq(sim.military.fit(&"battle_cart"), 2)
	check_eq(sim.military.fit(&"war_barge"), 1)
	check_eq(sim.military.garrison(), {"levy": 2, "phalanx": 6, "battle_cart": 2, "war_barge": 1})
	check_eq(sim.military.soldiers_fit(), 2 + 6 + 4 + 6)


func test_upkeep_is_reported_not_charged() -> void:
	var sim := _armed_sim()
	check(sim.military.daily_upkeep(sim).is_empty(), "no army, no upkeep")
	sim.military.roster = {"phalanx": 10, "archer": 5}
	sim.military.wounded = {"battle_cart": 1}
	check(sim.military.recruit(sim, &"levy", 4))
	var upkeep: Dictionary = sim.military.daily_upkeep(sim)
	check_near(float(upkeep["barley"]), 10 * 0.03 + 5 * 0.025 + 0.08 + 4 * 0.02, 0.000001, "barley for fit, wounded and recruits")
	check_near(float(upkeep["silver"]), 10 * 0.008 + 5 * 0.006 + 0.03, 0.000001, "silver for the paid troops")
	check_eq(upkeep.size(), 2)
	var barley := sim.resource(&"barley")
	var silver := sim.resource(&"silver")
	_days(sim, 3)
	check_near(sim.resource(&"barley"), barley, 0.000001, "the military itself deducts nothing")
	check_near(sim.resource(&"silver"), silver, 0.000001)
	# Unpaid soldiers can be made to desert by the economy.
	check_eq(sim.military.desert(sim, 3), 3)
	check_eq(sim.military.soldiers_total(), 10 + 5 + 2 + 4 - 3)
	check_eq(sim.military.desert(sim, 1000), 16, "only those who can walk away do: the wounded stay")
	check_eq(sim.military.soldiers_total(), 2)


func test_wounded_recover_faster_and_live_with_an_infirmary() -> void:
	var untended := _new_sim(5, 100)
	untended.military.wounded = {"phalanx": 30}
	check_near(untended.infirmary_coverage(), 0.0, 0.0001)
	var untended_days := 0
	while not untended.military.wounded.is_empty() and untended_days < 2000:
		_days(untended, 1)
		untended_days += 1
	var died := 100 - untended.population
	check(died >= 5 and died <= 15, "about a third of untended wounded die (%d of 30)" % died)
	check_eq(untended.military.fit(&"phalanx"), 30 - died, "the rest return to the roster")
	check_eq(untended.military.soldiers_total(), 30 - died)

	var tended := _new_sim(5, 100)
	_add_building(tended, &"infirmary", 1, 3)
	check_near(tended.infirmary_coverage(), 1.0, 0.0001)
	tended.military.wounded = {"phalanx": 30}
	var tended_days := 0
	while not tended.military.wounded.is_empty() and tended_days < 2000:
		_days(tended, 1)
		tended_days += 1
	check_eq(tended.population, 100, "nobody dies in a staffed infirmary")
	check_eq(tended.military.fit(&"phalanx"), 30)
	check(tended_days * 3 < untended_days * 2, "and they mend much faster (%d against %d days)" % [tended_days, untended_days])

	var blessed := _new_sim(5, 100)
	_add_building(blessed, &"infirmary", 1, 3)
	blessed.set_modifier_source(&"test_medicine", {"infirmary_recovery_mult": 1.5})
	blessed.military.wounded = {"phalanx": 30}
	var blessed_days := 0
	while not blessed.military.wounded.is_empty() and blessed_days < 2000:
		_days(blessed, 1)
		blessed_days += 1
	check(blessed_days < tended_days, "infirmary_recovery_mult speeds recovery (%d against %d days)" % [blessed_days, tended_days])

	# A wounded cart crew is two citizens.
	var carts := _new_sim(5, 100)
	carts.military.wounded = {"battle_cart": 9}
	_days(carts, 2000)
	var lost_carts := 9 - carts.military.fit(&"battle_cart")
	check(lost_carts > 0)
	check_eq(carts.population, 100 - 2 * lost_carts)


# --- City defence --------------------------------------------------------------------------

func test_defend_raid_lost_is_plundered() -> void:
	var sim := _new_sim(5, 200)
	_grant(sim, {"barley": 800, "silver": 100, "bronze": 20})
	var reports: Array = []
	sim.military.battle_fought.connect(func(report: Dictionary) -> void: reports.append(report))
	var unrest := sim.unrest
	var devotion := sim.devotion
	var before := _battles(sim)
	var report: Dictionary = sim.military.defend_raid(sim, {"id": "raid_test", "name": "The spearmen of Umma", "strength": 70.0})
	check(not report["won"], "an unwalled city with no army falls")
	check(float(report["ratio"]) < 1.0)
	check(sim.resource(&"barley") < 800.0 and sim.resource(&"silver") < 100.0, "the stores are plundered")
	check_eq(int(report["lost"]["barley"]), int(roundf(800.0 - sim.resource(&"barley"))))
	check(sim.population < 200, "citizens are killed or carried off")
	check_eq(sim.population, 200 - int(report["dead"]))
	check(int(report["civilians_lost"]) > 0 and int(report["levy_dead"]) > 0, "levy and bystanders both")
	check_eq(int(report["dead"]), int(report["soldiers_dead"]) + int(report["levy_dead"]) + int(report["civilians_lost"]))
	check_eq(int(report["soldiers_dead"]), 0, "there was no garrison to lose")
	check(sim.unrest > unrest, "unrest rises")
	check(sim.devotion < devotion, "devotion falls")
	check_eq(_battles(sim), before + 1, "a battle line in the chronicle")
	check(String(sim.chronicle[sim.chronicle.size() - 1]["text"]).contains("The spearmen of Umma"))
	check_eq(reports.size(), 1, "battle_fought")
	check_eq(String(reports[0]["id"]), "raid_test")
	check_eq((reports[0]["phases"] as Array).size(), 4, "the full report rides on the signal")
	check_eq(sim.military.battles_lost, 1)
	check_eq(String(sim.military.last_battle["name"]), "The spearmen of Umma")
	check_eq((sim.military.battle_log as Array).size(), 1)
	# The citizen levy stood in the breach.
	check(int(report["defender"]["units"]["citizen_levy"]) == 30, "15% of the city took up spears")
	check_eq(int(report["attacker"]["units"].size()) > 0, true)
	check_near(float(report["strength"]), 70.0, 0.0001)
	for key: String in ["won", "text", "defense", "strength", "ratio", "dead", "lost", "spoils", "wounded", "phases", "attacker", "defender", "day", "kind"]:
		check(report.has(key), "report has %s" % key)
	check(sim.population >= 1)


func test_defend_raid_won_takes_spoils_and_counts_the_fallen() -> void:
	var sim := _new_sim(5, 300, &"ningirsu")  # +25% raid spoils
	_add_building(sim, &"rampart", 30)
	_add_building(sim, &"lapis_gate", 2)
	sim.military.roster = {"phalanx": 30, "archer": 12, "battle_cart": 3}
	_grant(sim, {"barley": 800, "silver": 50})
	var devotion := sim.devotion
	var soldiers := sim.military.soldiers_total()
	var report: Dictionary = sim.military.defend_raid(sim, {"id": "raid_kish", "name": "The battle-carts of Kish", "strength": 220.0,
			"mix": {"battle_cart": 0.4, "levy": 0.3, "archer": 0.3}})
	check(report["won"], "garrison and walls throw the raid back")
	check(float(report["ratio"]) > 1.0)
	check_eq(int(report["spoils"]), int(roundf(220.0 * 0.4 * 1.25)), "spoils scale with the host and raid_spoils_mult")
	check_near(sim.resource(&"silver"), 50.0 + float(report["spoils"]), 0.0001)
	check_near(sim.resource(&"barley"), 800.0, 0.0001, "nothing is plundered")
	check(sim.devotion > devotion, "a victory lifts devotion")
	check(report["attacker"]["units"].has("battle_cart"), "the host is made up as asked")
	# Every soldier is accounted for: unhurt, wounded in the infirmary, or dead and gone.
	var losses: Dictionary = report["defender"]["losses"]
	var hurt: Dictionary = report["defender"]["wounded"]
	var men_lost := 0
	for id: String in ["phalanx", "archer", "battle_cart"]:
		var start := 30 if id == "phalanx" else (12 if id == "archer" else 3)
		check_eq(sim.military.fit(StringName(id)), start - int(losses.get(id, 0)), "%s fit" % id)
		check_eq(sim.military.wounded_count(StringName(id)), int(hurt.get(id, 0)), "%s wounded" % id)
		men_lost += int(losses.get(id, 0)) * CombatResolver.unit_men(id)
	check(men_lost > 0, "even a victory costs men")
	check_eq(sim.population, 300 - int(report["dead"]))
	check_eq(int(report["civilians_lost"]), 0)
	check_eq(sim.military.soldiers_total(), soldiers - int(report["soldiers_dead"]), "only the dead leave the army")
	check_eq(int(report["wounded"]), sim.military.soldiers_total() - sim.military.soldiers_fit())
	check_eq(sim.military.battles_won, 1)
	check(String(report["text"]).contains("The battle-carts of Kish"))

	# An explicit host instead of a strength.
	var again: Dictionary = sim.military.defend_raid(sim, {"id": "raid_small", "name": "Reed-boat thieves", "units": {"levy": 12, "archer": 4}, "terrain": "marsh"})
	check(again["won"])
	check_eq(int(again["attacker"]["units"]["levy"]), 12)
	check_eq(String(again["terrain"]), "marsh")
	check_near(float(again["strength"]), CombatResolver.nominal_power({"levy": 12, "archer": 4}, "attack", "marsh"), 0.0001)


func test_walls_garrison_and_modifiers_improve_the_defence() -> void:
	var spec := {"id": "probe", "name": "Raiders", "strength": 60.0}
	var sim := _new_sim(5, 200)
	sim.military.roster = {"phalanx": 10, "retinue": 2}
	var rng_state := sim.rng.state
	var bare: float = sim.military.assess_raid(sim, spec)["ratio"]
	var bare_strength: float = sim.military.defense_strength(sim)
	check_eq(sim.rng.state, rng_state, "assessing is free of luck and side effects")
	check_eq(sim.population, 200)
	_add_building(sim, &"rampart", 20)
	var walled: float = sim.military.assess_raid(sim, spec)["ratio"]
	var walled_strength: float = sim.military.defense_strength(sim)
	check(walled > bare, "ramparts improve the outcome (%s -> %s)" % [bare, walled])
	check(walled_strength > bare_strength)
	_add_building(sim, &"rampart", 20)
	var long_wall: float = sim.military.assess_raid(sim, spec)["ratio"]
	check(long_wall > walled, "more ramparts, better still")
	check(long_wall - walled < walled - bare, "with diminishing returns")
	_add_building(sim, &"lapis_gate", 2)
	var gated: float = sim.military.assess_raid(sim, spec)["ratio"]
	check(gated > long_wall, "gates count")
	var unfinished := BuildingInstance.new()
	unfinished.id = 9999
	unfinished.type = &"rampart"
	unfinished.progress = 0.3
	sim.buildings[unfinished.id] = unfinished
	check_near(float(sim.military.assess_raid(sim, spec)["ratio"]), gated, 0.000001, "only built ramparts count")
	check_eq(int(sim.military.assess_raid(sim, spec)["ramparts"]), 40)
	check_eq(int(sim.military.assess_raid(sim, spec)["gates"]), 2)

	sim.set_modifier_source(&"test_enlil", {"rampart_defense_mult": 1.15})
	var blessed: float = sim.military.assess_raid(sim, spec)["ratio"]
	check(blessed > gated, "rampart_defense_mult")
	sim.set_modifier_source(&"test_drill", {"phalanx_defense_mult": 1.25})
	var drilled: float = sim.military.assess_raid(sim, spec)["ratio"]
	check(drilled > blessed, "phalanx_defense_mult")
	sim.set_modifier_source(&"test_hero", {"hero_power_mult": 1.3})
	var heroic: float = sim.military.assess_raid(sim, spec)["ratio"]
	check(heroic > drilled, "hero_power_mult strengthens the retinue")
	sim.military.roster["phalanx"] = 25
	check(float(sim.military.assess_raid(sim, spec)["ratio"]) > heroic, "a bigger garrison")

	var breakdown: Dictionary = sim.military.defense_breakdown(sim)
	check_eq(int(breakdown["ramparts"]), 40)
	check(float(breakdown["garrison_power"]) > 0.0 and float(breakdown["wall_power"]) > 0.0 and float(breakdown["wall_cover"]) > 0.0)
	check_near(float(breakdown["total"]), sim.military.defense_strength(sim), 0.0001)
	# defense_strength is the raid the city can just hold.
	var holds: float = sim.military.defense_strength(sim)
	check(float(sim.military.assess_raid(sim, {"strength": holds * 0.9})["ratio"]) >= 1.0)
	check(float(sim.military.assess_raid(sim, {"strength": holds * 1.1})["ratio"]) < 1.0)


func test_emergency_levy_fills_a_small_garrison() -> void:
	var sim := _new_sim(5, 200)
	check_eq(sim.military.emergency_levy(sim), 30, "15% of an unguarded city")
	sim.military.roster = {"phalanx": 12}
	check_eq(sim.military.emergency_levy(sim), 18)
	sim.military.roster = {"phalanx": 40}
	check_eq(sim.military.emergency_levy(sim), 0, "a real garrison needs no levy")
	var report: Dictionary = sim.military.assess_raid(sim, {"strength": 30.0})["report"]
	check(not report["defender"]["units"].has("citizen_levy"))
	# An empty city gets a (bad) outcome, not an error.
	var empty := _new_sim(5, 3)
	var result: Dictionary = empty.military.defend_raid(empty, {"id": "x", "name": "Wolves", "strength": 20.0})
	check(not result["won"])
	check(empty.population >= 1, "somebody always survives to tell of it")
	check_near(empty.military.defense_strength(empty), 0.0, 1.0)
	var bigger := _new_sim(5, 200)
	bigger.military.roster = {"phalanx": 10}
	var stronger := _new_sim(5, 200)
	stronger.military.roster = {"phalanx": 30}
	check(stronger.military.defense_strength(stronger) > bigger.military.defense_strength(bigger))


func test_story_raids_are_fought_by_the_military() -> void:
	var spec: Dictionary = CampaignTimeline.event_def(&"elamite_incursion")["effects_on_end"]["raid"]
	var weak := _new_sim(7, 150, &"inanna")
	_grant(weak, {"barley": 500, "silver": 100, "bronze": 0})
	var reports: Array = []
	weak.military.battle_fought.connect(func(report: Dictionary) -> void: reports.append(report))
	var seen := StoryRaid.assess(weak, spec)
	for key: String in ["defense", "strength", "ratio", "ramparts", "gates", "bronze_counted"]:
		check(seen.has(key), "assess keeps %s" % key)
	check_near(float(seen["strength"]), 100.0, 0.0001)
	check_near(float(seen["defense"]) / float(seen["strength"]), float(seen["ratio"]), 0.000001)
	check_eq(reports.size(), 0, "assessing fights nothing")
	var lost := StoryRaid.resolve(weak, spec)
	for key: String in ["won", "defense", "strength", "ratio", "dead", "lost", "spoils", "text"]:
		check(lost.has(key), "resolve keeps %s" % key)
	check(not lost["won"])
	check(int(lost["dead"]) > 0 and weak.population == 150 - int(lost["dead"]))
	check(int(lost["lost"]["barley"]) > 0 and weak.resource(&"barley") < 500.0)
	check_eq(int(lost["spoils"]), 0)
	check(Conditions.flag(weak, "walls_breached"))
	check(String(lost["text"]).contains("came over the wall"), "the story's own chronicle line")
	check_eq(reports.size(), 1, "the battle went through military.defend_raid")
	check_eq((lost["report"]["phases"] as Array).size(), 4)

	# The same raid against an army behind walls, through the effects extension.
	var strong := _new_sim(7, 300, &"inanna")
	_add_building(strong, &"rampart", 40)
	_add_building(strong, &"lapis_gate", 3)
	strong.military.roster = {"phalanx": 25, "archer": 10}
	_grant(strong, {"silver": 10, "bronze": 60})
	check(float(StoryRaid.assess(strong, spec)["ratio"]) > 1.2)
	var outcome: Dictionary = Conditions.apply(strong, {"raid": spec})
	check(outcome["raid"]["won"])
	check(strong.resource(&"silver") > 10.0 and int(outcome["raid"]["spoils"]) > 0)
	check_near(strong.resource(&"bronze"), 45.0, 0.0001, "a quarter of the armoury bronze is spent")
	check(Conditions.flag(strong, "raid_repelled"))
	check(strong.military.fit(&"phalanx") <= 25)
	check_eq(strong.population, 300 - int(outcome["raid"]["dead"]))
	# Story flags still move the odds.
	var plain := _new_sim(7, 150, &"inanna")
	var base: float = StoryRaid.assess(plain, spec)["ratio"]
	plain.flags["flank_guarded"] = true
	var guarded: float = StoryRaid.assess(plain, spec)["ratio"]
	plain.flags["gutians_bribed"] = true
	check(guarded > base and float(StoryRaid.assess(plain, spec)["ratio"]) > guarded)
	check_near(float(StoryRaid.assess(plain, spec)["strength"]), 65.0, 0.0001)


func test_story_raids_fall_back_to_the_formula_without_a_fighting_military() -> void:
	var spec: Dictionary = CampaignTimeline.event_def(&"elamite_incursion")["effects_on_end"]["raid"]
	var idle := _new_sim(7, 150, &"inanna")
	var stub := IdleMilitary.new()
	idle.military = stub
	_grant(idle, {"barley": 500, "silver": 100, "bronze": 0})
	var result := StoryRaid.resolve(idle, spec)
	check_eq(stub.calls, 1, "the military is asked once")
	for key: String in ["won", "defense", "strength", "ratio", "dead", "lost", "spoils", "text"]:
		check(result.has(key), "the formula keeps %s" % key)
	check(not result["won"] and idle.resource(&"barley") < 500.0 and Conditions.flag(idle, "walls_breached"))
	var none := _new_sim(7, 150, &"inanna")
	none.military = null
	_grant(none, {"barley": 500, "silver": 100, "bronze": 0})
	check_near(float(StoryRaid.assess(none, spec)["defense"]), 10.0 + 150 * 0.05, 0.0001, "no military: the old formula")
	check(not StoryRaid.resolve(none, spec)["won"])
	check(Conditions.flag(none, "walls_breached"))


# --- Detachments ---------------------------------------------------------------------------

func test_detachments_leave_and_return() -> void:
	var sim := _new_sim(5, 200, &"inanna")  # +15% hero power
	sim.military.roster = {"phalanx": 10, "retinue": 3, "sapper": 2}
	check_near(sim.military.expedition_power(sim, {"phalanx": 4}), 8.0, 0.0001)
	check_near(sim.military.expedition_power(sim, {"retinue": 2}), 2 * (4.2 + 0.3 + 0.25) * 1.15, 0.0001, "hero_power_mult and half the siege strength")
	check_near(sim.military.expedition_power(sim, {"sapper": 1}), 1.5 + 3.0, 0.0001)
	check_near(sim.military.expedition_power(sim, {}), 0.0, 0.0001)
	check(not sim.military.detach(sim, {"phalanx": 11}), "cannot send more than are fit")
	check(String(sim.military.can_detach(sim, {"phalanx": 11})["reason"]).contains("Only 10"))
	check(not sim.military.detach(sim, {}))
	check_eq(sim.military.fit(&"phalanx"), 10)
	check(sim.military.detach(sim, {"phalanx": 4, "sapper": 1}))
	check_eq(sim.military.fit(&"phalanx"), 6)
	check_eq(sim.military.fit(&"sapper"), 1)
	check_eq(sim.population, 200 - 4 - 3, "the detachment has left the city")
	check_eq(sim.military.soldiers_total(), 6 + 3 + 3)
	# Two come home fit, one wounded, one phalanx and the ram crew are dead.
	sim.military.return_detachment(sim, {"phalanx": 2}, {"phalanx": 1})
	check_eq(sim.military.fit(&"phalanx"), 8)
	check_eq(sim.military.wounded_count(&"phalanx"), 1)
	check_eq(sim.population, 200 - 4 - 3 + 3, "survivors are citizens again; the dead never return")
	check_eq(sim.military.soldiers_total(), 8 + 1 + 3 + 3)
	sim.military.return_detachment(sim, {})
	check_eq(sim.population, 196)


# --- Persistence and determinism -----------------------------------------------------------

func test_save_load_round_trip_mid_training() -> void:
	var sim := _armed_sim(9, 200)
	_add_building(sim, &"rampart", 12)
	check(sim.military.recruit(sim, &"phalanx", 8))
	check(sim.military.recruit(sim, &"levy", 6))
	_days(sim, 3)
	check(sim.military.recruit(sim, &"battle_cart", 2))
	sim.military.roster["archer"] = 9
	sim.military.wounded = {"phalanx": 4, "archer": 2}
	_days(sim, 4)
	sim.military.defend_raid(sim, {"id": "raid_a", "name": "Raiders of the dry plain", "strength": 25.0})
	var saved := JSON.stringify(sim.military.to_dict())
	var copy := _restore(sim)
	check_eq(JSON.stringify(copy.military.to_dict()), saved, "the military round-trips through JSON unchanged")
	check_eq(copy.military.in_training(&"phalanx"), 8)
	check_eq(copy.military.training_days_left(&"phalanx"), 30 - 7)
	check_eq(copy.military.in_training(&"battle_cart"), 2)
	check_eq(copy.military.fit(&"levy"), sim.military.fit(&"levy"))
	check_eq(typeof(copy.military.roster["levy"]), TYPE_INT, "counts come back as whole numbers")
	check_eq(typeof(copy.military.training[0]["days_left"]), TYPE_INT)
	check_eq(copy.military.soldiers_total(), sim.military.soldiers_total())
	check_eq(copy.military.battles_won + copy.military.battles_lost, 1)
	check_eq(String(copy.military.last_battle["id"]), "raid_a")
	check_eq((copy.military.last_battle["phases"] as Array).size(), 4, "the last battle can be replayed after loading")
	# Both continue identically: training, recovery, and the next battle.
	for s: GameSim in [sim, copy]:
		_days(s, 40)
		s.military.defend_raid(s, {"id": "raid_b", "name": "The host of Umma", "strength": 90.0})
		_days(s, 30)
	check_eq(JSON.stringify(copy.military.to_dict()), JSON.stringify(sim.military.to_dict()), "same future after loading")
	check_eq(copy.population, sim.population)
	check_eq(copy.military.fit(&"phalanx") + copy.military.wounded_count(&"phalanx") > 0, true)
	# An old save without a military block loads as an empty army.
	var blank: Dictionary = JSON.parse_string(JSON.stringify(sim.to_dict()))
	blank.erase("military")
	var old := GameSim.new()
	old.from_dict(blank)
	check_eq(old.military.soldiers_total(), 0)
	check(old.military.training.is_empty() and old.military.last_battle.is_empty())


func test_same_seed_and_actions_give_the_same_battles() -> void:
	var texts: Array[String] = []
	for attempt in 2:
		var sim := _armed_sim(21, 250)
		_add_building(sim, &"rampart", 18)
		sim.military.recruit(sim, &"phalanx", 12)
		sim.military.recruit(sim, &"archer", 8)
		_days(sim, 35)
		var first: Dictionary = sim.military.defend_raid(sim, {"id": "a", "name": "Raiders", "strength": 50.0})
		_days(sim, 20)
		var second: Dictionary = sim.military.defend_raid(sim, {"id": "b", "name": "Raiders", "strength": 75.0})
		texts.append(JSON.stringify([first, second, sim.military.to_dict(), sim.population]))
	check_eq(texts[0], texts[1], "same seed, same actions, same battles")
	var other := _armed_sim(22, 250)
	_add_building(other, &"rampart", 18)
	other.military.recruit(other, &"phalanx", 12)
	other.military.recruit(other, &"archer", 8)
	_days(other, 35)
	var differs: Dictionary = other.military.defend_raid(other, {"id": "a", "name": "Raiders", "strength": 50.0})
	check(JSON.stringify(differs) != JSON.stringify(JSON.parse_string(texts[0])[0]), "another seed, another day's luck")


func test_daily_hook_runs_inside_the_campaign() -> void:
	var sim := _armed_sim(3, 120)
	sim.story_enabled = true
	check(sim.military.recruit(sim, &"levy", 4))
	for i in 6:
		sim.step_day()
	check_eq(sim.military.fit(&"levy"), 4, "step_day drills the recruits")
	check(sim.military.soldiers_total() == 4)
