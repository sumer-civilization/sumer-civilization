extends "res://tests/test_case.gd"
## The four-phase battle resolver (GDD 3.5): each phase's rule, the casualty curve, Enki's
## Mercy, monotonicity and determinism. Pure: no sim involved.

const CombatResolver := preload("res://scripts/sim/combat_resolver.gd")

const UNIT_IDS: Array[String] = ["levy", "phalanx", "archer", "battle_cart", "war_barge", "sapper", "retinue"]
const TERRAINS: Array[String] = ["plain", "marsh", "river"]


func _side(name: String, units: Dictionary, modifiers: Dictionary = {}) -> Dictionary:
	return {"name": name, "units": units, "modifiers": modifiers}


func _fight(att: Dictionary, def: Dictionary, context: Dictionary = {}, seed_value: int = -1) -> Dictionary:
	var rng: RandomNumberGenerator = null
	if seed_value >= 0:
		rng = RandomNumberGenerator.new()
		rng.seed = seed_value
	return CombatResolver.resolve(_side("Umma", att), _side("Lagash", def), context, rng)


func _phase(report: Dictionary, id: String) -> Dictionary:
	for phase: Dictionary in report["phases"]:
		if String(phase["id"]) == id:
			return phase
	return {}


func _random_army(rng: RandomNumberGenerator) -> Dictionary:
	var units := {}
	for id: String in UNIT_IDS:
		if rng.randf() < 0.6:
			units[id] = rng.randi_range(1, 30)
	if units.is_empty():
		units["levy"] = rng.randi_range(1, 30)
	return units


# --- Data ----------------------------------------------------------------------------------

func test_seven_units_are_defined() -> void:
	var ids: Array[String] = []
	for def: Dictionary in CombatResolver.unit_list():
		ids.append(String(def["id"]))
		for key: String in ["name", "sumerian", "class", "role", "men", "stats", "cost", "upkeep", "training_days", "requires", "terrain", "counters"]:
			check(def.has(key), "%s has %s" % [def["id"], key])
		check(["infantry", "ranged", "shock", "naval", "siege", "elite"].has(String(def["class"])), "%s class" % def["id"])
		check(int(def["men"]) >= 1)
		for other: String in def["counters"]:
			check(not CombatResolver.unit_def(other).get("stats", {}).is_empty(), "%s counters a real unit (%s)" % [def["id"], other])
	check_eq(ids, UNIT_IDS, "the seven units of the GDD in muster order")
	check_near(float(CombatResolver.unit_def("battle_cart")["terrain"]["marsh"]), 0.6, 0.0001, "carts bogged in marsh")
	check(float(CombatResolver.unit_def("levy")["terrain"]["marsh"]) > 1.0, "the levy is at home in the marsh")
	check_eq(CombatResolver.unit_men("battle_cart"), 2)
	check_eq(CombatResolver.men_in({"battle_cart": 3, "levy": 4}), 10)
	check_eq(String(CombatResolver.unit_def("gutian_axeman")["name"]), "Gutian Axeman", "unknown ids fight as plain line troops")


# --- Phase 1 -------------------------------------------------------------------------------

func test_skirmish_volley_archers_and_towers() -> void:
	var none := _phase(_fight({"phalanx": 20}, {"phalanx": 20}), "skirmish")
	check_near(float(none["attacker_power"]), 0.0, 0.0001)
	check_near(float(none["defender_hit"]), 0.0, 0.0001, "no archers, no volley")
	var bows := _phase(_fight({"phalanx": 20, "archer": 5}, {"phalanx": 20}), "skirmish")
	check_near(float(bows["attacker_power"]), 5 * 1.2, 0.0001, "five archers loose 1.2 each")
	check_near(float(bows["defender_hit"]), 6.0, 0.0001, "and knock that much out of the other line")
	var capped := _phase(_fight({"archer": 200}, {"phalanx": 10}), "skirmish")
	var volley_cap := float(CombatResolver.tuning()["volley_cap"])
	check(volley_cap > 0.0 and volley_cap < 0.5)
	check_near(float(capped["defender_hit"]), volley_cap * 26.0, 0.0001, "a volley alone only thins a line so far")

	var open := _fight({"levy": 60}, {"archer": 10, "phalanx": 10})
	var walled := _fight({"levy": 60}, {"archer": 10, "phalanx": 10}, {"ramparts": 40, "gates": 2})
	check_near(float(_phase(open, "skirmish")["tower_volley"]), 0.0, 0.0001)
	check(float(_phase(walled, "skirmish")["tower_volley"]) > 0.0, "rampart towers shoot")
	check(float(_phase(walled, "skirmish")["defender_power"]) > float(_phase(open, "skirmish")["defender_power"]) + float(_phase(walled, "skirmish")["tower_volley"]),
			"and archers shoot better from the parapet")
	var shot_at_open := _phase(_fight({"archer": 10}, {"phalanx": 40}), "skirmish")
	var shot_at_wall := _phase(_fight({"archer": 10}, {"phalanx": 40}, {"ramparts": 40}), "skirmish")
	check(float(shot_at_wall["defender_hit"]) < float(shot_at_open["defender_hit"]), "walls shelter the defenders from arrows")


# --- Phase 2 -------------------------------------------------------------------------------

func test_shock_marsh_penalty_is_forty_percent() -> void:
	var plain := _phase(_fight({"battle_cart": 5}, {"levy": 100}, {"terrain": "plain"}), "shock")
	var marsh := _phase(_fight({"battle_cart": 5}, {"levy": 100}, {"terrain": "marsh"}), "shock")
	check_near(float(plain["attacker_power"]), 5 * 4.0, 0.0001, "five carts charge at 4.0 each")
	check_near(float(marsh["attacker_power"]), float(plain["attacker_power"]) * 0.6, 0.0001, "-40% in marsh")
	check_near(float(marsh["defender_hit"]), float(plain["defender_hit"]) * 0.6, 0.0001)
	check(bool(marsh["marsh"]) and not bool(plain["marsh"]))
	check_near(CombatResolver.MARSH_SHOCK_MULT, 0.6)


func test_shock_is_blunted_at_35_percent_phalanx() -> void:
	# Defence strengths: phalanx 2.6, levy 1.0. 7 phalanx = 18.2.
	var above := _phase(_fight({"battle_cart": 4}, {"phalanx": 7, "levy": 33}), "shock")   # 18.2 / 51.2 = 35.5%
	var below := _phase(_fight({"battle_cart": 4}, {"phalanx": 7, "levy": 34}), "shock")   # 18.2 / 52.2 = 34.9%
	var exact := _phase(_fight({"battle_cart": 4}, {"phalanx": 35, "levy": 169}), "shock")  # 91 / 260 = 35.0%
	var none := _phase(_fight({"battle_cart": 4}, {"levy": 40}), "shock")
	check(float(above["defender_phalanx_share"]) >= 0.35 and bool(above["attacker_charge_blunted"]), "35.5% blunts")
	check(float(below["defender_phalanx_share"]) < 0.35 and not bool(below["attacker_charge_blunted"]), "34.9% does not")
	check_near(float(exact["defender_phalanx_share"]), 0.35, 0.000001)
	check(bool(exact["attacker_charge_blunted"]), "exactly 35% blunts")
	check_near(CombatResolver.PHALANX_BLUNT_SHARE, 0.35)
	var shock := 4 * 4.0
	check_near(float(above["defender_hit"]), 0.4 * shock, 0.0001, "a blunted charge lands at 40%")
	check(float(below["defender_hit"]) > float(above["defender_hit"]), "below the threshold the carts ride down what the wall cannot cover")
	var shock_cap := float(CombatResolver.tuning()["shock_cap"])
	check_near(float(none["defender_hit"]), minf(shock, shock_cap * 40.0), 0.0001, "an unshielded line takes the whole charge (up to the cap)")
	var wide := _phase(_fight({"battle_cart": 4}, {"levy": 200}), "shock")
	check_near(float(wide["defender_hit"]), shock, 0.0001, "all of it when the line is long enough")
	check(not bool(none["attacker_charge_blunted"]))
	# The defender's own carts are blunted by the attacker's phalanx in the same way.
	var sally := _phase(_fight({"phalanx": 20}, {"battle_cart": 3, "levy": 10}), "shock")
	check(bool(sally["defender_charge_blunted"]))
	check_near(float(sally["attacker_hit"]), 0.4 * 3 * 4.0, 0.0001)
	# Carts cannot charge a rampart.
	var walled := _phase(_fight({"battle_cart": 4}, {"levy": 40}, {"ramparts": 60, "gates": 4}), "shock")
	check(float(walled["attacker_power"]) < 0.5 * shock, "walls stop most of a charge")


# --- Phase 3 -------------------------------------------------------------------------------

func test_counter_matrix_is_135_and_075() -> void:
	check_near(CombatResolver.COUNTER_BONUS, 1.35)
	check_near(CombatResolver.COUNTER_PENALTY, 0.75)
	# Phalanx counters the levy: a pure predator / prey meeting, predators the stronger side.
	var clash := _phase(_fight({"phalanx": 20}, {"levy": 30}), "clash")
	check_near(float(clash["attacker_matchups"]["phalanx"]), 1.35, 0.0001, "phalanx facing only its prey")
	check_near(float(clash["defender_matchups"]["levy"]), 0.75, 0.0001, "levy pinned by what counters it")
	check_near(float(clash["attacker_melee"]), 20 * 2.0 * 1.35, 0.0001)
	check_near(float(clash["defender_melee"]), 30 * 1.0 * 0.75, 0.0001)
	# The same from the other side of the field.
	var held := _phase(_fight({"levy": 40}, {"phalanx": 20}), "clash")
	check_near(float(held["defender_matchups"]["phalanx"]), 1.35, 0.0001)
	check_near(float(held["attacker_matchups"]["levy"]), 0.75, 0.0001)
	# Even, neutral lines fight at 1.0.
	var mirror := _phase(_fight({"retinue": 10}, {"retinue": 10}), "clash")
	check_near(float(mirror["attacker_matchups"]["retinue"]), 1.0, 0.0001)
	check_near(float(mirror["defender_matchups"]["retinue"]), 1.0, 0.0001)
	# The cycle of the GDD: phalanx blunts carts, carts ride down archers, archers shred phalanx.
	check_near(float(_phase(_fight({"battle_cart": 2}, {"phalanx": 10}), "clash")["attacker_matchups"]["battle_cart"]), 0.75, 0.0001)
	check_near(float(_phase(_fight({"battle_cart": 10}, {"archer": 10}), "clash")["attacker_matchups"]["battle_cart"]), 1.35, 0.0001)
	check_near(float(_phase(_fight({"archer": 30}, {"phalanx": 5}), "clash")["attacker_matchups"]["archer"]), 1.35, 0.0001)
	# Mixed lines land between the two.
	var mixed := _phase(_fight({"phalanx": 10, "levy": 10}, {"archer": 10, "levy": 20}), "clash")
	var f := float(mixed["attacker_matchups"]["phalanx"])
	check(f > 0.75 and f < 1.35, "partly pinned, partly free: %s" % f)


func test_siege_breaches_ramparts() -> void:
	var context := {"ramparts": 40, "gates": 3}
	var open := _fight({"phalanx": 40}, {"phalanx": 20})
	var walled := _fight({"phalanx": 40}, {"phalanx": 20}, context)
	var rammed := _fight({"phalanx": 40, "sapper": 8}, {"phalanx": 20}, context)
	check(float(walled["defender_power"]) > float(open["defender_power"]) * 1.3, "ramparts multiply and add to the defenders")
	check_near(float(walled["walls"]["integrity"]), 1.0, 0.0001)
	check(float(walled["walls"]["cover"]) > 0.5 and float(walled["walls"]["cover"]) < 1.0)
	var clash := _phase(rammed, "clash")
	check(float(clash["breach"]) > 0.0 and float(clash["wall_integrity"]) < 1.0, "sappers breach the wall")
	check(float(clash["wall_power"]) < float(_phase(walled, "clash")["wall_power"]), "a breached wall is worth less")
	check(float(clash["breach"]) <= 0.8 + 0.0001, "some wall always stands")
	# Diminishing returns.
	var first := CombatResolver.wall_cover(20, 0)
	var second := CombatResolver.wall_cover(40, 0) - first
	check(first > second and second > 0.0, "the second twenty ramparts add less than the first")
	check(CombatResolver.wall_cover(10, 1) > CombatResolver.wall_cover(10, 0), "gates count")
	check_near(CombatResolver.wall_cover(0, 0), 0.0)


# --- Phase 4 -------------------------------------------------------------------------------

func test_casualty_curve_values() -> void:
	check_near(CombatResolver.loser_loss(1.0), 0.30, 0.000001)
	check_near(CombatResolver.winner_loss(1.0), 0.30, 0.000001)
	check_near(CombatResolver.loser_loss(2.0), 0.30 + 0.55 * (1.0 - pow(2.0, -0.85)), 0.000001)
	check_near(CombatResolver.loser_loss(2.0), 0.5449, 0.0005)
	check_near(CombatResolver.winner_loss(2.0), 0.1177, 0.0005)
	check_near(CombatResolver.loser_loss(4.0), 0.6807, 0.0005)
	check_near(CombatResolver.winner_loss(4.0), 0.0462, 0.0005)
	check(CombatResolver.loser_loss(1000000.0) <= 0.85 and CombatResolver.loser_loss(1000000.0) > 0.849, "the loser never loses more than 85%")
	var last_loser := 0.0
	var last_winner := 1.0
	for i in 40:
		var r := 1.0 + i * 0.25
		check(CombatResolver.loser_loss(r) >= last_loser and CombatResolver.winner_loss(r) <= last_winner, "curves are monotonic at R=%s" % r)
		last_loser = CombatResolver.loser_loss(r)
		last_winner = CombatResolver.winner_loss(r)


func test_resolution_applies_the_curve() -> void:
	var report := _fight({"phalanx": 300}, {"phalanx": 100})
	check(bool(report["attacker_won"]) and bool(report["won"]))
	check_eq(String(report["winner"]), "attacker")
	var r := float(report["power_ratio"])
	check_near(r, float(report["attacker_power"]) / float(report["defender_power"]), 0.0001)
	check_near(float(report["attacker"]["loss_share"]), 0.30 * pow(r, -1.35), 0.000001)
	check_near(float(report["defender"]["loss_share"]), minf(0.85, 0.30 + 0.55 * (1.0 - pow(r, -0.85))), 0.000001)
	check_eq(int(report["attacker_losses"]["phalanx"]), int(roundf(300 * float(report["attacker"]["loss_share"]))))
	check_eq(int(report["defender_losses"]["phalanx"]), int(roundf(100 * float(report["defender"]["loss_share"]))))
	check_eq(int(report["defender"]["survivors"]["phalanx"]), 100 - int(report["defender_losses"]["phalanx"]))
	# The defender's point of view, and a tie goes to the defender.
	var held := CombatResolver.resolve(_side("A", {"retinue": 10}), _side("B", {"retinue": 10}), {"perspective": "defender"})
	check_near(float(held["attacker_power"]), float(held["defender_power"]), 0.0000001)
	check(not bool(held["attacker_won"]) and bool(held["won"]), "equal lines: the defender holds")
	var empty := _fight({"levy": 10}, {})
	check(bool(empty["attacker_won"]))
	check_near(float(empty["power_ratio"]), CombatResolver.RATIO_MAX, 0.0001, "nobody to fight")
	check_eq(int(empty["defender"]["men_lost"]), 0)


func test_enkis_mercy_returns_40_to_60_percent() -> void:
	for seed_value in 40:
		var report := _fight({"phalanx": 200, "archer": 100, "battle_cart": 30}, {"phalanx": 150, "levy": 200, "archer": 50}, {}, seed_value)
		for side: String in ["attacker", "defender"]:
			var mercy := float(report[side]["mercy_share"])
			check(mercy >= 0.40 and mercy <= 0.60, "mercy share %s" % mercy)
			var losses: Dictionary = report[side]["losses"]
			for id: String in losses:
				var lost := int(losses[id])
				var alive := int(report[side]["wounded"][id])
				check_eq(int(report[side]["dead"][id]), lost - alive)
				if lost >= 5:
					check(alive >= ceili(0.4 * lost - 0.001) and alive <= floori(0.6 * lost + 0.001), "%s: %d of %d fallen live" % [id, alive, lost])
			check_eq(int(report[side]["men_dead"]), int(report[side]["men_lost"]) - int(report[side]["men_wounded"]))
	var calm := _fight({"phalanx": 100}, {"phalanx": 100})
	check_near(float(calm["attacker"]["mercy_share"]), 0.5, 0.0001, "without an RNG half of the fallen live")


func test_report_has_four_phases_for_the_stele() -> void:
	var report := _fight({"phalanx": 30, "archer": 15, "battle_cart": 4, "sapper": 3}, {"phalanx": 20, "archer": 10, "levy": 20}, {"ramparts": 30, "gates": 2}, 5)
	var ids: Array[String] = []
	var att_men := 0
	var def_men := 0
	for phase: Dictionary in report["phases"]:
		ids.append(String(phase["id"]))
		for key: String in ["name", "attacker_power", "defender_power", "attacker_losses", "defender_losses", "attacker_hit", "defender_hit", "text"]:
			check(phase.has(key), "%s has %s" % [phase["id"], key])
		check(String(phase["text"]) != "")
		check(int(phase["attacker_losses"]) >= 0 and int(phase["defender_losses"]) >= 0)
		att_men += int(phase["attacker_losses"])
		def_men += int(phase["defender_losses"])
	var expected: Array[String] = ["skirmish", "shock", "clash", "resolution"]
	check_eq(ids, expected)
	check_eq(String(report["phases"][1]["name"]), "Kunga Battle-Cart Shock")
	check_eq(att_men, int(report["attacker"]["men_lost"]), "phase losses add up to the attacker's fallen")
	check_eq(def_men, int(report["defender"]["men_lost"]), "phase losses add up to the defender's fallen")
	check_eq((report["rounds"] as Array).size(), 4)
	check(String(report["text"]).contains("Umma") and String(report["text"]).contains("Lagash"))
	for key: String in ["won", "attacker", "defender", "attacker_losses", "defender_losses", "attacker_wounded", "defender_wounded", "walls", "terrain", "margin"]:
		check(report.has(key), "report has %s" % key)
	check_eq(int(report["attacker"]["men"]), 30 + 15 + 8 + 9)
	check(JSON.stringify(report) != "", "the report is plain data")


# --- Properties ----------------------------------------------------------------------------

func test_more_troops_never_make_the_outcome_worse() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 20260
	var cases := 0
	for trial in 120:
		var att := _random_army(rng)
		var def := _random_army(rng)
		var context := {"terrain": TERRAINS[trial % 3]}
		if trial % 2 == 0:
			context["ramparts"] = rng.randi_range(0, 80)
			context["gates"] = rng.randi_range(0, 5)
		var seed_value := trial if trial % 4 != 0 else -1
		var base := _fight(att, def, context, seed_value)
		var margin := float(base["margin"])
		for id: String in UNIT_IDS:
			var more_att := att.duplicate()
			more_att[id] = int(more_att.get(id, 0)) + rng.randi_range(1, 12)
			var stronger := _fight(more_att, def, context, seed_value)
			check(float(stronger["margin"]) >= margin - 0.000001,
					"trial %d: adding %s to the attacker lowered its margin %s -> %s" % [trial, id, margin, stronger["margin"]])
			check(bool(stronger["attacker_won"]) or not bool(base["attacker_won"]), "trial %d: more attackers turned a win into a loss" % trial)
			var more_def := def.duplicate()
			more_def[id] = int(more_def.get(id, 0)) + rng.randi_range(1, 12)
			var sturdier := _fight(att, more_def, context, seed_value)
			check(float(sturdier["margin"]) <= margin + 0.000001,
					"trial %d: adding %s to the defender raised the attacker's margin %s -> %s" % [trial, id, margin, sturdier["margin"]])
			check(not bool(sturdier["attacker_won"]) or bool(base["attacker_won"]), "trial %d: more defenders turned a hold into a loss" % trial)
			cases += 2
	check(cases >= 1600)


func test_better_troops_and_walls_never_make_the_outcome_worse() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 404
	for trial in 60:
		var att := _random_army(rng)
		var def := _random_army(rng)
		var context := {"terrain": TERRAINS[trial % 3], "ramparts": rng.randi_range(0, 50), "gates": rng.randi_range(0, 3)}
		var base := CombatResolver.resolve(_side("A", att), _side("D", def), context)
		var margin := float(base["margin"])
		var id := UNIT_IDS[trial % UNIT_IDS.size()]
		var drilled := CombatResolver.resolve(_side("A", att, {"unit_mult": {id: 1.3}}), _side("D", def), context)
		check(float(drilled["margin"]) >= margin - 0.000001, "trial %d: better %s lowered the attacker's margin" % [trial, id])
		var veteran := CombatResolver.resolve(_side("A", att, {"power_mult": 1.2}), _side("D", def), context)
		check(float(veteran["margin"]) >= margin - 0.000001, "trial %d: a stronger host did worse" % trial)
		var guarded := CombatResolver.resolve(_side("A", att), _side("D", def, {"unit_mult": {id: 1.3}}), context)
		check(float(guarded["margin"]) <= margin + 0.000001, "trial %d: better %s hurt the defender" % [trial, id])
		var allied := CombatResolver.resolve(_side("A", att), _side("D", def, {"bonus_power": 15.0}), context)
		check(float(allied["margin"]) <= margin + 0.000001, "trial %d: allies hurt the defender" % trial)
		var more_wall := context.duplicate()
		more_wall["ramparts"] = int(context["ramparts"]) + 10
		check(float(CombatResolver.resolve(_side("A", att), _side("D", def), more_wall)["margin"]) <= margin + 0.000001, "trial %d: more ramparts hurt the defender" % trial)
		var more_gates := context.duplicate()
		more_gates["gates"] = int(context["gates"]) + 1
		check(float(CombatResolver.resolve(_side("A", att), _side("D", def), more_gates)["margin"]) <= margin + 0.000001, "trial %d: another gate hurt the defender" % trial)
		var blessed := context.duplicate()
		blessed["rampart_mult"] = 1.15
		check(float(CombatResolver.resolve(_side("A", att), _side("D", def), blessed)["margin"]) <= margin + 0.000001, "trial %d: stronger ramparts hurt the defender" % trial)


func test_same_seed_same_battle() -> void:
	var att := {"phalanx": 40, "archer": 20, "battle_cart": 6}
	var def := {"phalanx": 30, "levy": 40, "archer": 15}
	var context := {"terrain": "plain", "ramparts": 25, "gates": 1}
	var first := _fight(att, def, context, 77)
	var again := _fight(att, def, context, 77)
	check_eq(JSON.stringify(first), JSON.stringify(again), "same seed, same report")
	var different := false
	for seed_value in 12:
		var other := _fight(att, def, context, 1000 + seed_value)
		if JSON.stringify(other) != JSON.stringify(first):
			different = true
		check(absf(float(other["attacker"]["fortune"]) - 1.0) <= 0.05 + 0.000001, "fortune is bounded to 5%")
		check(absf(float(other["defender"]["fortune"]) - 1.0) <= 0.05 + 0.000001)
	check(different, "the seed matters")
	# Dictionary order never matters, and the RNG is always advanced by the same four draws.
	var reordered := _fight({"battle_cart": 6, "archer": 20, "phalanx": 40}, {"archer": 15, "levy": 40, "phalanx": 30}, context, 77)
	check_eq(JSON.stringify(reordered["phases"]), JSON.stringify(first["phases"]))
	var a := RandomNumberGenerator.new()
	var b := RandomNumberGenerator.new()
	a.seed = 9
	b.seed = 9
	CombatResolver.resolve(_side("A", att), _side("D", def), context, a)
	CombatResolver.resolve(_side("A", {"levy": 1}), _side("D", {}), {}, b)
	check_eq(a.state, b.state, "every battle draws the same number of rolls")


func test_force_of_strength_and_nominal_power() -> void:
	check_near(CombatResolver.nominal_power({"phalanx": 10}, "attack"), 20.0, 0.0001)
	check_near(CombatResolver.nominal_power({"phalanx": 10}, "defence"), 26.0, 0.0001)
	check_near(CombatResolver.nominal_power({"battle_cart": 2}, "attack", "plain"), 2 * (3.0 + 0.5 + 4.0), 0.0001)
	check_near(CombatResolver.nominal_power({"battle_cart": 2}, "attack", "marsh"), 2 * (3.0 * 0.6 + 0.5 * 0.6 + 4.0 * 0.6), 0.0001)
	check(CombatResolver.nominal_power({"levy": 10}, "attack", "marsh") > CombatResolver.nominal_power({"levy": 10}, "attack", "plain"), "levy strong in marsh")
	check(CombatResolver.nominal_power({"war_barge": 2}, "attack", "river") > CombatResolver.nominal_power({"war_barge": 2}, "attack", "plain") * 2.0, "barges belong on the river")
	check_near(CombatResolver.siege_power({"sapper": 3}), 18.0, 0.0001)
	for strength: float in [20.0, 45.0, 100.0, 170.0]:
		var host := CombatResolver.force_of_strength(strength)
		check_near(CombatResolver.nominal_power(host["units"], "attack", "plain", host["modifiers"]), strength, 0.001, "a host of %s" % strength)
		check(absf(float(host["modifiers"]["power_mult"]) - 1.0) < 0.35, "whole units come close to the strength asked for")
		for id: String in host["units"]:
			check(int(host["units"][id]) > 0 and typeof(host["units"][id]) == TYPE_INT)
	var barges := CombatResolver.force_of_strength(60.0, {"war_barge": 0.7, "archer": 0.3}, "river")
	check(barges["units"].has("war_barge") and barges["units"].has("archer") and not barges["units"].has("levy"))
	check_near(CombatResolver.nominal_power(barges["units"], "attack", "river", barges["modifiers"]), 60.0, 0.001, "rated on the ground it fights on")
	var bigger := _fight(CombatResolver.force_of_strength(120.0)["units"], {"phalanx": 30})
	var smaller := _fight(CombatResolver.force_of_strength(60.0)["units"], {"phalanx": 30})
	check(float(bigger["margin"]) > float(smaller["margin"]))
