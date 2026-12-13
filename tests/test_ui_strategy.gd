extends "res://tests/test_case.gd"
## Headless checks for the military and regional screens: the pure wording helpers
## (strategy_text.gd), the map geometry (region_map.gd), the new icons and court keys, the
## omens strip's raid and Disfavor chips, and the screens themselves driven without a scene
## tree (the Muster, the battle stele, the diplomacy and dispatch panels).

const UIText := preload("res://scripts/ui/ui_text.gd")
const UIIcons := preload("res://scripts/ui/ui_icons.gd")
const StrategyText := preload("res://scripts/ui/strategy_text.gd")
const RegionMap := preload("res://scripts/ui/region_map.gd")
const CourtPanel := preload("res://scripts/ui/court_panel.gd")
const EventsStrip := preload("res://scripts/ui/events_strip.gd")
const MusterScreen := preload("res://scripts/ui/muster_screen.gd")
const BattleStele := preload("res://scripts/ui/battle_stele.gd")
const DiplomacyPanel := preload("res://scripts/ui/diplomacy_panel.gd")
const DispatchPanel := preload("res://scripts/ui/dispatch_panel.gd")
const AmountSlider := preload("res://scripts/ui/amount_slider.gd")
const GameSim := preload("res://scripts/sim/game_sim.gd")
const BuildingInstance := preload("res://scripts/sim/building_instance.gd")
const CombatResolver := preload("res://scripts/sim/combat_resolver.gd")

const WAR_TECHS: Array[StringName] = [
	&"copper_spearheads", &"close_order_phalanx_drill", &"tin_bronze_alloying", &"kunga_hybrid_breeding",
	&"votive_battle_steles", &"clay_contract_law",
]


func _add_building(sim: GameSim, type: StringName, count: int = 1) -> void:
	for i in count:
		var b := BuildingInstance.new()
		b.id = 9000 + sim.buildings.size()
		b.type = type
		b.progress = 1.0
		sim.buildings[b.id] = b


## A city that can muster everything and trade everywhere, in year 5.
func _armed_sim(population: int = 300) -> GameSim:
	var sim := GameSim.new()
	sim.new_campaign(5, &"enki")
	sim.story_enabled = false
	sim.population = population
	sim.day = 4 * 360 + 20
	for tech: StringName in WAR_TECHS:
		sim.techs.grant(sim, tech, true)
	_add_building(sim, &"lapis_gate")
	_add_building(sim, &"rampart", 2)
	_add_building(sim, &"quay")
	sim.devotion = 70.0
	sim.flags["dilmun_contact"] = true
	for id: String in {"barley": 2000, "bronze": 300, "silver": 500, "cedar": 200, "bitumen": 200, "mudbrick": 500}:
		sim.resources[StringName(id)] = float({"barley": 2000, "bronze": 300, "silver": 500, "cedar": 200, "bitumen": 200, "mudbrick": 500}[id])
	return sim


func _garrison(sim: GameSim) -> void:
	sim.military.roster = {"levy": 20, "phalanx": 10, "archer": 8, "war_barge": 2}
	sim.military.roster_changed.emit()


func _fight(sim: GameSim, ratio: float) -> Dictionary:
	var strength := maxf(12.0, float(sim.military.defense_strength(sim)) * ratio)
	return sim.military.defend_raid(sim, {"id": "test_raid", "name": "The battle-carts of Kish", "strength": strength, "terrain": "plain"})


func _json(value: Variant) -> Variant:
	return JSON.parse_string(JSON.stringify(value))


func _labels(node: Node, out: PackedStringArray = PackedStringArray()) -> PackedStringArray:
	if node is Label:
		out.append((node as Label).text)
	elif node is Button and (node as Button).text != "":
		out.append((node as Button).text)
	for child in node.get_children():
		_labels(child, out)
	return out


func _has_text(node: Node, needle: String) -> bool:
	for text: String in _labels(node):
		if text.contains(needle):
			return true
	return false


# --- Numbers and goods -----------------------------------------------------------------------

func test_spliced_names_are_lowered_mid_sentence() -> void:
	check_eq(StrategyText.mid_sentence("The host loosed arrows worth 19; The city answered with 23."), "The host loosed arrows worth 19; the city answered with 23.")
	check_eq(StrategyText.mid_sentence("They drove at The city. The city held."), "They drove at the city. The city held.")
	check_eq(StrategyText.mid_sentence("Year 3: The walls held"), "Year 3: The walls held")
	check_eq(StrategyText.phase_view({"text": "X broke The battle-carts of Kish"})["text"], "X broke the battle-carts of Kish")


func test_numbers_are_short_and_signed() -> void:
	check_eq(StrategyText.fine(2.0), "2")
	check_eq(StrategyText.fine(2.6), "2.6")
	check_eq(StrategyText.fine(0.03), "0.03")
	check_eq(StrategyText.fine(0.008), "0.008")
	check_eq(StrategyText.fine(12.34), "12.3")
	check_eq(StrategyText.fine(-0.5), UIText.MINUS + "0.5")
	check_eq(StrategyText.signed(12.4), "+12")
	check_eq(StrategyText.signed(-30.0), UIText.MINUS + "30")
	check_eq(StrategyText.signed(0.2), "0")
	check_eq(StrategyText.percent(0.164), "16%")
	check_eq(StrategyText.percent(3.0), "100%", "chances are clamped")
	check_eq(StrategyText.plural(1, "soldier"), "1 soldier")
	check_eq(StrategyText.plural(3, "soldier"), "3 soldiers")
	check_eq(StrategyText.plural(2, "man", "men"), "2 men")


func test_goods_read_in_ledger_order_whatever_the_key_type() -> void:
	check_eq(StrategyText.goods({"silver": 2, "barley": 5}), "5 Barley, 2 Silver", "barley is listed first, as in the ledger")
	check_eq(StrategyText.goods({&"bronze": 2.0}), "2 Bronze", "StringName keys work")
	check_eq(StrategyText.goods({}), "")
	check_eq(StrategyText.goods({"silver": 0.0}), "", "zero amounts are left out")
	check_eq(StrategyText.goods({"barley": 0.02, "silver": 0.006}, true), "0.02 Barley, 0.006 Silver", "upkeep keeps its decimals")
	check_eq(StrategyText.count({"levy": 3.0}, "levy"), 3, "floats from a save file count as whole numbers")
	check_eq(StrategyText.count({&"levy": 4}, "levy"), 4)
	check_eq(StrategyText.count(null, "levy"), 0)


# --- Units -----------------------------------------------------------------------------------

func test_every_unit_has_an_icon_a_subtitle_and_stats() -> void:
	var units: Array = CombatResolver.unit_list()
	check(units.size() >= 7, "the muster lists every unit of the design")
	for def: Dictionary in units:
		var id := String(def["id"])
		check(UIIcons.has_icon(StrategyText.unit_icon(id)), "unit %s has an icon" % id)
		check(StrategyText.unit_subtitle(def).contains(UIText.DOT), "unit %s has a Sumerian name and a class" % id)
		check_eq(StrategyText.stat_cells(def).size(), 5, "five stats for %s" % id)
		check(StrategyText.stat_line(def) != "", "unit %s has some strength" % id)
		check(StrategyText.unit_short(def) != "", "unit %s has a short name" % id)
		check(StrategyText.cost_line(def.get("cost", {}), int(def.get("training_days", 0))).contains("drill"), "unit %s shows its drill time" % id)
	check(UIIcons.has_icon(StrategyText.unit_icon(CombatResolver.EMERGENCY_LEVY_ID)), "the citizen levy has an icon")
	for id: StringName in [&"muster", &"region", &"weir"]:
		check(UIIcons.has_icon(id), "icon %s exists" % id)
	for phase: String in ["skirmish", "shock", "clash", "resolution", "unknown"]:
		check(UIIcons.has_icon(StrategyText.phase_icon(phase)), "phase %s has an icon" % phase)


func test_counters_read_both_ways() -> void:
	var units: Array = CombatResolver.unit_list()
	var by_id := {}
	for def: Dictionary in units:
		by_id[String(def["id"])] = def
	for def: Dictionary in units:
		for other: String in StrategyText.beats(def, units):
			check(other != "", "a countered unit has a name")
		for target: Variant in def.get("counters", []):
			if by_id.has(String(target)):
				check(StrategyText.fears(by_id[String(target)], units).has(StrategyText.unit_short(def)),
					"%s fears %s" % [String(target), String(def["id"])])
	check_eq(StrategyText.name_list(PackedStringArray()), "no one")
	check_eq(StrategyText.name_list(PackedStringArray(["Levy", "Archers"])), "Levy, Archers")


func test_badges_training_and_defence_rows() -> void:
	var badges := StrategyText.count_badges({"fit": 12, "wounded": 3, "training": 5, "training_days_left": 12})
	check_eq(badges.size(), 3)
	check_eq(String(badges[0][0]), "12 ready")
	check_eq(String(badges[1][0]), "3 wounded")
	check(String(badges[2][0]).begins_with("5 drilling"), "the drill badge says how many")
	check_eq(StrategyText.count_badges({"fit": 0}).size(), 1, "an empty unit still shows its count")
	var rows := StrategyText.training_rows([{"unit": "archer", "count": 5, "days_left": 30}, {"unit": "levy", "count": 2, "days_left": 3}], CombatResolver.unit_list())
	check_eq(String(rows[0]["unit"]), "levy", "the batch that is ready soonest comes first")
	check_eq(int(rows[1]["count"]), 5)
	var open := StrategyText.defence_rows({"garrison_men": 10, "garrison_power": 40.4, "levy_men": 20, "levy_power": 9.0})
	check_eq(open.size(), 4)
	check(String(open[2]["detail"]).contains("No rampart"), "a city without walls is told so")
	var walled := StrategyText.defence_rows({"ramparts": 3, "gates": 1, "wall_cover": 0.12, "wall_multiplier": 1.07, "wall_power": 9.0, "tower_volley": 3.0})
	check(String(walled[2]["detail"]).contains("3 ramparts, 1 gate"), "walls are counted")
	check(String(walled[2]["value"]).contains("1.07"), "the wall multiplier is shown")
	for row: Dictionary in walled:
		check(UIIcons.has_icon(row["icon"]), "defence row %s has an icon" % row["label"])
	check_eq(StrategyText.raid_outlook(100.0, 50.0)[1], &"good")
	check_eq(StrategyText.raid_outlook(50.0, 50.0)[1], &"warning")
	check_eq(StrategyText.raid_outlook(20.0, 50.0)[1], &"crisis")
	check_eq(StrategyText.raid_outlook(20.0, 0.0)[1], &"info")


# --- Battles ---------------------------------------------------------------------------------

func test_battle_report_wording_survives_a_save_file() -> void:
	var sim := _armed_sim()
	_garrison(sim)
	var report := _fight(sim, 0.7)
	check(bool(report["won"]), "the garrison holds against a weaker host")
	# After a load every whole number is a float: the wording must not change.
	var loaded: Dictionary = _json(report)
	for version: Dictionary in [report, loaded, sim.military.last_battle]:
		check_eq(StrategyText.battle_title(version), "The city held against the battle-carts of Kish")
		check(StrategyText.battle_byline(version).contains("on the open plain") or StrategyText.battle_byline(version).contains("fought"), "the byline says where")
		check(not StrategyText.battle_byline(version).contains("."), "no decimals in the byline: %s" % StrategyText.battle_byline(version))
		check(not StrategyText.battle_summary(version).contains("."), "no decimals in the summary: %s" % StrategyText.battle_summary(version))
		check_eq((version["phases"] as Array).size(), 4, "four phases")
		for phase: Dictionary in version["phases"]:
			var view := StrategyText.phase_view(phase)
			check(String(view["name"]) != "", "a phase has a name")
			check(float(view["share"]) >= 0.0 and float(view["share"]) <= 1.0, "the bar share is a fraction")
			check(view["attacker"] is int and view["attacker_losses"] is int, "phase figures are whole numbers")
		for side_id: String in ["attacker", "defender"]:
			var rows := StrategyText.side_rows(version[side_id], CombatResolver.unit_list())
			check(not rows.is_empty(), "%s fielded someone" % side_id)
			for row: Dictionary in rows:
				check(row["fielded"] is int and int(row["fielded"]) > 0, "strips count whole units")
				check(int(row["dead"]) + int(row["wounded"]) == int(row["fallen"]), "dead and wounded add up to the fallen")
			check(StrategyText.side_total(version[side_id]).contains("men") or StrategyText.side_total(version[side_id]).contains("man"), "a side has a total")
		check(StrategyText.walls_line(version["walls"]).contains("rampart"), "the walls are told")
		var ledger := StrategyText.battle_ledger(version)
		check(ledger.size() >= 2, "the ledger has the dead and the spoils")
		for cell: Array in ledger:
			check(not String(cell[1]).contains(".0"), "no float leaks into the ledger: %s" % String(cell[1]))
	check_eq(StrategyText.side_rows(loaded["defender"], CombatResolver.unit_list()), StrategyText.side_rows(report["defender"], CombatResolver.unit_list()), "strips are the same after a load")
	check(StrategyText.log_line(sim.military.battle_log[-1]).contains("held"), "the battle list says how it ended")
	check(StrategyText.log_line(_json(sim.military.battle_log[-1])).begins_with("Year 5"), "and when, also from a save file")


func test_lost_battle_names_the_plunder() -> void:
	var sim := _armed_sim()
	sim.military.roster = {"levy": 4}
	var report := _fight(sim, 3.0)
	check(not bool(report["won"]), "a tiny garrison loses to a host three times its strength")
	check_eq(StrategyText.battle_title(report), "The battle-carts of Kish broke into the city")
	check(StrategyText.battle_summary(report).contains("plundered"), "the summary names the plunder")
	check(StrategyText.battle_dead_line(report) != "none", "the dead are told by who they were")
	var tones := {}
	for cell: Array in StrategyText.battle_ledger(report):
		tones[cell[2]] = true
	check(tones.has(&"crisis"), "a lost battle has a crisis line in its ledger")
	check_eq(StrategyText.fate_text(3, 2), "3 dead, 2 wounded")
	check_eq(StrategyText.fate_text(0, 2), "2 wounded")
	check_eq(StrategyText.fate_text(0, 0), "unhurt")
	check_eq(StrategyText.lower_first("The phalanx of Lagash"), "the phalanx of Lagash")
	check_eq(StrategyText.lower_first("Raiders"), "Raiders")


func test_battle_stele_reveals_phase_by_phase() -> void:
	var sim := _armed_sim()
	_garrison(sim)
	var report := _fight(sim, 0.7)
	var stele := BattleStele.new()
	stele.pauses = false
	stele.report = report
	stele._build()
	check_eq(stele._panels.size(), 4, "one panel per phase")
	stele.reveal_to(2)
	check_eq(stele.revealed, 2)
	check(float((stele._panels[1]["root"] as Control).modulate.a) > 0.9 and float((stele._panels[2]["root"] as Control).modulate.a) < 0.1, "later phases stay hidden")
	check(not stele._verdict_box.visible or stele._verdict_box.modulate.a < 0.1, "the verdict waits for the end")
	check(_has_text(stele, "came against the city"), "before the end the title does not give the outcome away")
	stele.reveal_all()
	check_eq(stele.revealed, 4)
	check(_has_text(stele, "The city held against the battle-carts of Kish"), "the title names the outcome")
	check(_has_text(stele, String(report["text"])), "the chronicle line is on the stele")
	# The same stele from a loaded save.
	stele.report = sim.military.last_battle
	stele._build()
	stele.reveal_all()
	check(_has_text(stele, "The city held against the battle-carts of Kish"), "a loaded report reads the same")
	for text: String in _labels(stele):
		check(not text.contains(".0 "), "no float in the stele: %s" % text)
	stele.free()


# --- The Muster ------------------------------------------------------------------------------

func test_muster_screen_recruits_and_disbands_through_the_sim() -> void:
	var sim := _armed_sim()
	var muster := MusterScreen.new()
	muster.pauses = false
	muster.bind(sim)
	muster.refresh()
	check_eq(muster._cards.size(), sim.military.all_units().size(), "one card per unit")
	check(_has_text(muster, "Citizen Levy"), "the emergency levy has its card")
	check(muster.recruit("phalanx", 5), "five phalanx can be recruited")
	check_eq(sim.military.in_training(&"phalanx"), 5)
	muster.refresh()
	check(_has_text(muster, "5 drilling"), "the card shows the recruits in the yard")
	check(muster.disband("phalanx", 1), "a recruit can be sent home")
	check_eq(sim.military.in_training(&"phalanx"), 4)
	# A blocked unit says why and its keys are off.
	var bare := GameSim.new()
	bare.new_campaign(6, &"enki")
	muster.bind(bare)
	muster.refresh()
	var refs: Dictionary = muster._cards["phalanx"]
	check((refs["recruit"] as Button).disabled, "phalanx cannot be recruited without the drill")
	check_eq((refs["status"] as Label).text, String(bare.military.can_recruit(bare, &"phalanx", 1)["reason"]), "the card gives the sim's reason")
	check(not muster.recruit("phalanx", 1), "and the screen does not recruit")
	check((refs["disband"] as Button).disabled, "nobody to disband")
	muster.bind(null)
	muster.free()


# --- Diplomacy -------------------------------------------------------------------------------

func test_stance_bands_cover_the_whole_bar() -> void:
	var sim := _armed_sim()
	var stances: Array = sim.region.stances()
	var bands := StrategyText.stance_bands(stances)
	check_eq(bands.size(), stances.size())
	check_near(float(bands[0]["from"]), 0.0, 0.0001, "the bar starts at -100")
	check_near(float(bands[-1]["to"]), 1.0, 0.0001, "and ends at +100")
	for i in range(1, bands.size()):
		check_near(float(bands[i]["from"]), float(bands[i - 1]["to"]), 0.0001, "bands touch")
	check_eq(String(bands[0]["id"]), "hostile", "hostile is the left end")
	check_near(StrategyText.relation_fraction(0.0), 0.5)
	check_near(StrategyText.relation_fraction(-250.0), 0.0)
	for def: Dictionary in stances:
		check_eq(StrategyText.stance_name_for(float(def["min"]) + 1.0, stances), String(def["name"]), "stance of %s" % def["id"])
		check(StrategyText.stance_color(String(def["id"])).a > 0.0)
	check_eq(StrategyText.drift_text(10.0, 10.2, stances)[1], &"info", "a steady relation says so")
	check_eq(StrategyText.drift_text(10.0, 40.0, stances)[1], &"good")
	check(String(StrategyText.drift_text(10.0, 40.0, stances)[0]).contains("Friendly"), "warming names the stance ahead")
	check_eq(StrategyText.drift_text(10.0, -50.0, stances)[1], &"warning")
	check_eq(StrategyText.days_left_text(-1), "no term: it stands until it is broken")
	check(StrategyText.days_left_text(400).ends_with("left"))


func test_contract_terms_and_disfavor_warning() -> void:
	var sim := _armed_sim()
	for city: Dictionary in sim.region.all_cities():
		check(StrategyText.city_byline(city).contains("Ensi"), "city %s has a byline" % city["id"])
		for kind: Dictionary in sim.region.contract_kinds():
			var terms: Dictionary = sim.region.contract_terms(sim, StringName(String(city["id"])), StringName(String(kind["id"])))
			var facts := StrategyText.terms_facts(terms)
			check_eq(facts.size(), 3, "three facts for %s with %s" % [kind["id"], city["id"]])
			check(facts[1].begins_with("Term"), "the term is the second fact")
	var pay := StrategyText.terms_facts({"pay": {"silver": 12}, "every_days": 90, "duration_days": 1080, "min_relation": -100})
	check_eq(pay[0], "Pay 12 Silver every 90 days")
	var warning := StrategyText.disfavor_warning({"name": "Utu's Disfavor", "modifiers": {"trade_yield_mult": 0.8}, "relation_city": -50, "relation_others": -12}, 720, "Uruk")
	check(warning.contains("20%") and warning.contains("Uruk") and warning.contains(UIText.MINUS + "50") and warning.contains(UIText.MINUS + "12"), "the warning spells out the price: %s" % warning)


func test_diplomacy_panel_proposes_asks_before_breaking_and_breaks() -> void:
	var sim := _armed_sim()
	sim.region.relations["uruk"] = 45.0
	var panel := DiplomacyPanel.new()
	panel.bind(sim)
	panel.show_city("uruk")
	check(_has_text(panel, "Uruk"), "the city is named")
	check(_has_text(panel, "No tablet is sealed"), "no contract yet")
	var propose: Button = panel.find_child("Propose_non_aggression", true, false)
	check(propose != null and not propose.disabled, "a pact can be proposed to a friendly city")
	var silver_before := float(sim.resource(&"silver"))
	check(panel.propose("non_aggression"), "the pact is sealed through the panel")
	check(sim.region.has_contract(&"uruk", &"non_aggression"))
	check(float(sim.resource(&"silver")) < silver_before, "the sealing gift was paid")
	panel.refresh()
	check(panel.find_child("Propose_non_aggression", true, false) == null, "a sealed contract is no longer offered")
	check(panel.find_child("Break_non_aggression", true, false) != null, "it can be broken instead")
	# A proposal the city would refuse shows the sim's reason.
	sim.region.relations["kish"] = -70.0
	panel.show_city("kish")
	var refused: Button = panel.find_child("Propose_trade_charter", true, false)
	check(refused != null and refused.disabled, "a hostile city is not offered a charter")
	check(_has_text(panel, String(sim.region.can_propose(sim, &"kish", &"trade_charter")["reason"])), "the reason is on the panel")
	# Breaking asks first and explains Utu's Disfavor.
	panel.show_city("uruk")
	panel.ask_break("non_aggression")
	check(panel.find_child("ConfirmBreak", true, false) != null, "the first press only asks")
	check(_has_text(panel, "Utu's Disfavor"), "the question names the price")
	check(sim.region.has_contract(&"uruk", &"non_aggression"), "nothing is broken yet")
	panel.cancel_break()
	check(panel.find_child("ConfirmBreak", true, false) == null and sim.region.has_contract(&"uruk", &"non_aggression"), "keeping the oath changes nothing")
	panel.ask_break("non_aggression")
	check(panel.confirm_break(), "the second press breaks the tablet")
	check(not sim.region.has_contract(&"uruk", &"non_aggression"))
	check(sim.region.disfavor_days_left(sim) > 0, "Utu's Disfavor begins")
	check(_has_text(panel, "Utu's Disfavor lies on your scales"), "and the panel counts it down")
	# Releasing a city from tribute is free and announced by the panel itself.
	var notices: Array = []
	panel.notice.connect(func(kind: StringName, text: String) -> void: notices.append([kind, text]))
	sim.region.grant_contract(sim, &"lagash", &"tribute_demand")
	var until := int(sim.region.disfavor_until)
	panel.show_city("lagash")
	panel.ask_break("tribute_demand")
	check(_has_text(panel, "No oath is broken"), "a release is not an oath-breaking")
	check(panel.confirm_break() and not sim.region.has_contract(&"lagash", &"tribute_demand"))
	check_eq(int(sim.region.disfavor_until), until, "no new Disfavor for a release")
	check_eq(notices.size(), 1, "the release raises one notice")
	var asked: Array = []
	panel.envoy_requested.connect(func(id: String) -> void: asked.append(id))
	(panel.find_child("Envoy", true, false) as Button).pressed.emit()
	check_eq(asked, ["lagash"], "the envoy key asks for the dispatch of that city")
	panel.free()


# --- Expeditions -----------------------------------------------------------------------------

func test_cargo_sliders_snap_and_default_sensibly() -> void:
	check_near(StrategyText.cargo_step(90.0), 5.0)
	check_near(StrategyText.cargo_step(300.0), 10.0)
	var spec := {"min": 10.0, "max": 80.0}
	check_near(StrategyText.snap_cargo(3.0, spec, 5.0, true), 10.0, 0.001, "rising out of zero jumps to the least amount")
	check_near(StrategyText.snap_cargo(7.0, spec, 5.0, false), 0.0, 0.001, "falling below the least amount drops to zero")
	check_near(StrategyText.snap_cargo(500.0, spec, 5.0, true), 80.0, 0.001, "never above the limit")
	check_near(StrategyText.snap_cargo(42.0, spec, 5.0, true), 40.0, 0.001, "on the grid")
	check_near(StrategyText.default_cargo({"max": 90.0}, 500.0, 5.0), 45.0, 0.001, "half a load by default")
	check_near(StrategyText.default_cargo({"max": 90.0}, 22.0, 5.0), 20.0, 0.001, "never more than the stores hold")
	check_near(StrategyText.default_cargo(spec, 4.0, 5.0), 0.0, 0.001, "nothing when even the least cannot be paid")
	check_near(StrategyText.default_cargo(spec, 12.0, 5.0), 10.0, 0.001)
	var slider := AmountSlider.new()
	slider.setup(80.0, 10.0, 5.0, 30.0, 0.0)
	var seen: Array = []
	slider.value_changed.connect(func(v: float) -> void: seen.append(v))
	slider.nudge(1)
	check_near(slider.value, 10.0, 0.001, "the first step up lands on the least amount")
	slider.nudge(1)
	check_near(slider.value, 15.0)
	slider.nudge(-1)
	slider.nudge(-1)
	check_near(slider.value, 0.0, 0.001, "stepping down from the least amount empties the load")
	slider.set_value(200.0)
	check_near(slider.value, 80.0)
	check_eq(seen.size(), 5, "every change is announced once")
	slider.free()


func test_expedition_wording() -> void:
	check_eq(StrategyText.slot_text("water", {"used": 1, "max": 2}), "Barges 1 of 2 away")
	check(StrategyText.slot_text("water", {"used": 0, "max": 0}).ends_with("none"))
	check_eq(StrategyText.risk_text(0.0)[1], &"good")
	check_eq(StrategyText.risk_text(0.2)[1], &"warning")
	check_eq(StrategyText.risk_text(0.6)[1], &"crisis")
	check_eq(StrategyText.expected_text({"kind": "trade", "expected": 36.0, "expected_label": "Copper"}), "about 36 Copper")
	check_eq(StrategyText.expected_text({"kind": "envoy", "expected": 12.2, "expected_label": "relation with Kish"}), "about +12 relation with Kish")
	check_eq(StrategyText.units_text({"war_barge": 2.0, "levy": 10}), "10 Levy, 2 War-Barges")
	check_eq(StrategyText.units_text({}), "")
	check(StrategyText.expedition_status({"returning": true, "days_left": 4}).begins_with("homeward"))
	var report := {"name": "Copper voyage to Dilmun", "gained": {"copper": 36.0}, "lost": {"silver": 8.0}, "effects": {"devotion": 0.0, "relations": {}}, "escort": {"fallen": {"war_barge": 1.0}, "wounded": {}}}
	check_eq(StrategyText.report_summary(report), "Copper voyage to Dilmun is home: +36 Copper, 8 Silver lost on the way")
	check_eq(StrategyText.report_escort_line(report), "1 fell, 0 came home wounded")
	check_eq(StrategyText.report_gains({"effects": {"relations": {"kish": 12.0}, "me_tablets": 1.0}}), "relations +12 with Kish, a Sacred Me tablet")
	check_eq(StrategyText.report_gains({}), "nothing to show for it")
	var progress := StrategyText.ekur_progress({"offered": 64.0, "next_threshold": 100.0, "tablets_granted": 0, "tablets_total": 3})
	check_near(float(progress["fraction"]), 0.64)
	check(String(progress["text"]).contains("64 of 100"))
	check_near(float(StrategyText.ekur_progress({"offered": 900.0, "next_threshold": -1.0, "tablets_granted": 3, "tablets_total": 3})["fraction"]), 1.0)


func test_dispatch_panel_previews_and_sends() -> void:
	var sim := _armed_sim()
	_garrison(sim)
	var panel := DispatchPanel.new()
	panel.bind(sim)
	panel.show_destination("dilmun")
	check(panel.cargo.has("silver"), "a first load is chosen: %s" % str(panel.cargo))
	check(bool(panel.preview.get("ok", false)), "the default order can be sent: %s" % String(panel.preview.get("reason", "")))
	check(not (panel.find_child("Send", true, false) as Button).disabled)
	check(panel.find_child("Escort_war_barge", true, false) != null, "the voyage offers its escort")
	var expected := float(panel.preview["expected"])
	panel.set_cargo("silver", 90.0)
	check_near(float(panel.cargo["silver"]), 90.0)
	check(float(panel.preview["expected"]) > expected, "more silver, more copper expected")
	var risk := float(panel.preview["risk"])
	panel.set_escort("war_barge", 2)
	check_eq(int(panel.escort["war_barge"]), 2)
	check(float(panel.preview["risk"]) < risk, "an escort lowers the risk")
	panel.set_escort("war_barge", 9)
	check_eq(int(panel.escort["war_barge"]), 2, "no more escorts than the garrison has ready")
	check_eq(panel.options()["cargo"], panel.cargo, "the order is what the sliders show")
	# An order the stores cannot pay names the sim's reason and locks the key.
	sim.resources[&"silver"] = 20.0
	panel.refresh()
	check((panel.find_child("Send", true, false) as Button).disabled, "the key is off when the silver is missing")
	check_eq((panel.find_child("Reason", true, false) as Label).text, String(sim.region.can_send_expedition(sim, &"dilmun", panel.options())["reason"]), "with the sim's reason")
	check_eq(panel.send(), 0, "and nothing leaves")
	sim.resources[&"silver"] = 500.0
	panel.refresh()
	var sent: Array = []
	panel.sent.connect(func(id: int) -> void: sent.append(id))
	var id := panel.send()
	check(id > 0 and sent == [id], "the voyage leaves")
	check_eq(sim.region.active_expeditions(sim).size(), 1)
	check_eq(sim.military.fit(&"war_barge"), 0, "the escort left with it")
	check(not bool(panel.preview.get("ok", true)), "the quay is now empty: no second voyage")
	check(_has_text(panel, "Copper voyage to Dilmun"), "the journey under way is listed")
	# Home again: the report is listed with a key to read it.
	sim.region.expeditions[0]["day_due"] = int(sim.day)
	sim.region.on_day(sim)
	panel.refresh()
	check_eq(sim.region.recent_reports().size(), 1)
	var asked: Array = []
	panel.report_requested.connect(func(report_id: int) -> void: asked.append(report_id))
	var block: Control = panel.journeys_block("dilmun")
	check(block != null and _has_text(block, "Read"), "the homecoming can be read")
	if block != null:
		block.free()
	# The Ekur shows the way to the next tablet; an envoy has the city's id.
	panel.show_destination("nippur_ekur")
	check(_has_text(panel, "Sacred Me"), "the Ekur shows its tablets")
	check(panel.find_child("Escort_levy", true, false) == null, "an offering takes no escort")
	panel.show_destination("umma")
	check(_has_text(panel, "Umma"), "the envoy's panel names the city")
	check(String(panel.preview.get("expected_label", "")).contains("Umma"), "and expects a better relation")
	panel.free()


# --- The map ---------------------------------------------------------------------------------

func test_map_geometry() -> void:
	check_eq(RegionMap.vec([0.25, 0.5]), Vector2(0.25, 0.5))
	check_eq(RegionMap.vec(Vector2(1, 2)), Vector2(1, 2))
	var extent := Vector2(700, 690)
	check_eq(RegionMap.map_to_px([0.0, 0.0], extent, 26.0), Vector2(26, 26))
	check_eq(RegionMap.map_to_px([1.0, 1.0], extent, 26.0), Vector2(674, 664))
	var line := PackedVector2Array([Vector2(0, 0), Vector2(100, 0), Vector2(100, 50)])
	check_near(RegionMap.path_length(line), 150.0)
	check_eq(RegionMap.point_along(line, 50.0), Vector2(50, 0))
	check_eq(RegionMap.point_along(line, 125.0), Vector2(100, 25))
	check_eq(RegionMap.point_along(line, 999.0), Vector2(100, 50), "past the end is the end")
	check_eq(RegionMap.dots_along(line, 50.0).size(), 4, "a dot every 50 px")
	var curve := RegionMap.smooth(line, 8)
	check(curve.size() > line.size(), "smoothing adds points")
	check_eq(curve[0], line[0])
	check_eq(curve[-1], line[-1])
	check(RegionMap.hash01(7) >= 0.0 and RegionMap.hash01(7) < 1.0 and RegionMap.hash01(7) == RegionMap.hash01(7), "the grit is stable")
	var spots := [{"kind": &"city", "id": "kish", "pos": Vector2(100, 100), "radius": 20.0}, {"kind": &"expedition", "id": "3", "pos": Vector2(110, 100), "radius": 12.0}]
	check_eq(String(RegionMap.pick(spots, Vector2(111, 101)).get("id", "")), "3", "the nearest hotspot under the pointer wins")
	check_eq(String(RegionMap.pick(spots, Vector2(85, 100)).get("id", "")), "kish")
	check(RegionMap.pick(spots, Vector2(300, 300)).is_empty(), "nothing far from every hotspot")
	var bounds := Rect2(0, 0, 700, 690)
	var blocked: Array[Rect2] = [Rect2(80, 80, 60, 60)]
	check_eq(RegionMap.place_label(Vector2(300, 300), Vector2(30, 9), blocked, bounds), Vector2(300, 300), "a free label stays put")
	var moved := RegionMap.place_label(Vector2(110, 110), Vector2(30, 9), blocked, bounds)
	check(not Rect2(moved - Vector2(30, 9), Vector2(60, 18)).intersects(blocked[0]), "a label on a city is nudged clear")


func test_map_reads_the_region_and_selects() -> void:
	var sim := _armed_sim()
	var map := RegionMap.new()
	map.size = Vector2(700, 690)
	map.bind(sim)
	map.refresh()
	check_eq(map._cities.size(), sim.region.all_cities().size())
	check_eq(map._destinations.size(), sim.region.all_destinations(sim).size() - sim.region.all_cities().size(), "envoy destinations are the cities themselves")
	for dest: Dictionary in map._destinations:
		check(UIIcons.has_icon(RegionMap.DEST_ICONS.get(String(dest["id"]), &"expedition")), "destination %s has an icon" % dest["id"])
	map.hover(RegionMap.KIND_CITY, "kish")
	var lines := map.hover_lines()
	check(lines.size() >= 3 and lines[0] == "Kish", "hovering a city names it")
	map.hover(RegionMap.KIND_DESTINATION, "elam")
	check(map.hover_lines()[0] == "Elam")
	map.set_selection(RegionMap.KIND_CITY, "uruk")
	check_eq(map.selected_id, "uruk")
	map.free()


# --- HUD -------------------------------------------------------------------------------------

func test_court_has_muster_and_region_keys() -> void:
	var ids := {}
	for entry: Dictionary in CourtPanel.KEYS:
		ids[entry["id"]] = entry
	check(ids.has(CourtPanel.MUSTER) and ids.has(CourtPanel.REGION), "the court has the two new keys")
	check_eq(ids[CourtPanel.MUSTER]["key"], KEY_F4)
	check_eq(ids[CourtPanel.REGION]["key"], KEY_F6, "F5 stays the quick-save")
	check_eq(CourtPanel.KEYS.size() % CourtPanel.COLUMNS, 0, "the keys fill whole rows")


func test_events_strip_shows_raids_and_disfavor() -> void:
	var sim := _armed_sim()
	check_eq(EventsStrip.region_entries(sim).size(), 0, "a quiet land adds nothing to the strip")
	sim.region.raids["kish"] = {"due_day": int(sim.day) + 18, "warned": true}
	sim.region.disfavor_until = int(sim.day) + 400
	var entries := EventsStrip.region_entries(sim)
	check_eq(entries.size(), 2)
	check_eq(String(entries[0]["kind"]), "raid")
	check_eq(String(entries[0]["key"]), "raid:kish")
	check_eq(String(entries[1]["kind"]), "disfavor")
	var seen := {}
	for entry: Dictionary in EventsStrip.entries_for(sim):
		seen[String(entry["key"])] = true
		check(UIIcons.has_icon(entry["icon"]), "strip entry %s has an icon" % entry["key"])
		check(entry.has("title") and entry.has("detail") and entry.has("tone") and entry.has("description"), "strip entry %s is complete" % entry["key"])
	check(seen.has("raid:kish") and seen.has("disfavor"), "both reach the strip")
	sim.outcome = &"defeat_unrest"
	check_eq(EventsStrip.region_entries(sim).size(), 0, "nothing is foretold once the reign is over")
