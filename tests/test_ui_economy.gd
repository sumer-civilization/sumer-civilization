extends "res://tests/test_case.gd"
## Headless checks for the economy's HUD wording (economy_text.gd: Great Barge, stores,
## upkeep, bazaar) and for the building inspector driven without a scene tree: the Great
## Barge ledger, the launch question, the bazaar's stall.

const UIText := preload("res://scripts/ui/ui_text.gd")
const UIIcons := preload("res://scripts/ui/ui_icons.gd")
const EconomyText := preload("res://scripts/ui/economy_text.gd")
const InspectorPanel := preload("res://scripts/ui/inspector_panel.gd")
const ReignSummary := preload("res://scripts/ui/reign_summary.gd")
const GameSim := preload("res://scripts/sim/game_sim.gd")
const BuildingInstance := preload("res://scripts/sim/building_instance.gd")

const STAGES := ["Keel and ribs", "Planked hull", "Decks and roof"]


func _sim(population: int = 120) -> GameSim:
	var sim := GameSim.new()
	sim.new_campaign(5, &"enki")
	sim.story_enabled = false
	sim.population = population
	return sim


func _add_building(sim: GameSim, type: StringName, progress: float = 1.0) -> BuildingInstance:
	var b := BuildingInstance.new()
	b.id = 9000 + sim.buildings.size()
	b.type = type
	b.progress = progress
	sim.buildings[b.id] = b
	return b


func _stock(sim: GameSim, stock: Dictionary) -> void:
	for id: String in stock:
		sim.resources[StringName(id)] = float(stock[id])


## A finished Great Barge with the Deluge at her slip and stores for the launch.
func _afloat_sim() -> Array:
	var sim := _sim()
	sim.flags["ark_unlocked"] = true
	sim.flags["me_tablets"] = 3
	sim.flags["event_great_deluge"] = true
	_stock(sim, {"barley": 500, "bitumen": 140, "cedar": 60})
	var hull := _add_building(sim, &"great_barge")
	sim.grid.flood_level = maxf(sim.grid.flood_level, float(sim.grid.elevation_at(hull.x, hull.y)))
	hull.state["afloat"] = true
	return [sim, hull]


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


# --- Numbers ---------------------------------------------------------------------------------

func test_fine_rates_keep_small_numbers_readable() -> void:
	check_eq(EconomyText.fine_rate(0.0), "0")
	check_eq(EconomyText.fine_rate(-0.17), UIText.MINUS + "0.17")
	check_eq(EconomyText.fine_rate(-2.5), UIText.MINUS + "2.5")
	check_eq(EconomyText.fine_rate(3.0), "+3")
	check_eq(EconomyText.fine_rate(-14.4), UIText.MINUS + "14")


# --- The Great Barge -------------------------------------------------------------------------

func test_ark_chip_follows_the_project() -> void:
	check(not EconomyText.ark_chip({"unlocked": false})["visible"], "hidden before the teaching")
	var chip := EconomyText.ark_chip({"unlocked": true, "building_id": 0}, STAGES)
	check(chip["visible"] and String(chip["text"]).contains("choose a slip"), "unlocked: asks for a slip")
	var rising := {"unlocked": true, "building_id": 7, "progress": 0.45, "stage": 1, "stage_name": "Keel and ribs", "built": false}
	chip = EconomyText.ark_chip(rising, STAGES)
	check(String(chip["text"]).contains("Planked hull") and String(chip["text"]).contains("45%"), "names the stage in hand and the progress: " + String(chip["text"]))
	check_near(float(chip["progress"]), 0.45)
	check_eq(String(chip["tone"]), "")
	rising["stalled"] = true
	chip = EconomyText.ark_chip(rising, STAGES)
	check_eq(String(chip["tone"]), "warning", "a stalled hull warns")
	check(String(chip["text"]).contains("work has stopped"))
	check_eq(String(EconomyText.ark_chip(rising, STAGES, "flooded")["tone"]), "crisis", "an awash hull is a crisis")
	var dry := {"unlocked": true, "building_id": 7, "progress": 1.0, "stage": 3, "built": true}
	check(String(EconomyText.ark_chip(dry, STAGES)["text"]).contains("waiting for the flood"))
	dry["afloat"] = true
	chip = EconomyText.ark_chip(dry, STAGES)
	check_eq(String(chip["tone"]), "warning", "afloat without provisions warns")
	dry["can_launch"] = true
	chip = EconomyText.ark_chip(dry, STAGES)
	check_eq(String(chip["tone"]), "gold")
	check(String(chip["text"]).contains("afloat") and String(chip["text"]).contains("provision and launch"))
	dry["launched"] = true
	chip = EconomyText.ark_chip(dry, STAGES)
	check(String(chip["text"]).contains("launched") and String(chip["tone"]) == "good")
	# Without the stage names the status' own name is used.
	check(String(EconomyText.ark_chip({"unlocked": true, "building_id": 7, "progress": 0.1, "stage_name": "Keel and ribs"})["text"]).contains("Keel and ribs"))


func test_ark_stages_mark_done_now_and_todo() -> void:
	var stages := EconomyText.ark_stages({"building_id": 7, "stage": 1, "built": false}, STAGES)
	check_eq(stages.size(), 3)
	check_eq(String(stages[0]["state"]), "done")
	check_eq(String(stages[1]["state"]), "now")
	check_eq(String(stages[2]["state"]), "todo")
	for stage: Dictionary in EconomyText.ark_stages({"building_id": 7, "stage": 3, "built": true}, STAGES):
		check_eq(String(stage["state"]), "done")
	check_eq(EconomyText.ark_stage_now({"stage": 2}, STAGES), "Decks and roof")


func test_ark_rows_compare_provisions_with_the_stores() -> void:
	var status := {"passengers": 84, "provisions": {"barley": 252.0, "bitumen": 61.0}, "me_tablets": 3, "me_tablets_needed": 5}
	var rows := EconomyText.ark_rows(status, {"barley": 400.0, "bitumen": 30.0}, 120)
	check_eq(rows.size(), 4)
	check_eq(String(rows[0]["value"]), "84 of 120 citizens")
	check_eq(String(rows[0]["tone"]), "warning", "some stay behind")
	check(String(rows[1]["value"]).contains("252 needed") and String(rows[1]["value"]).contains("400 held"))
	check_eq(String(rows[1]["tone"]), "good")
	check_eq(String(rows[2]["tone"]), "crisis", "too little bitumen")
	check_eq(String(rows[3]["value"]), "3 of 5")
	check_eq(String(rows[3]["tone"]), "warning")
	status["launched"] = true
	check_eq(EconomyText.ark_rows(status, {}, 120).size(), 2, "after the launch the provisions are gone from the ledger")
	check(EconomyText.ark_tablet_note(status).contains("5 tablets"))
	status["me_tablets"] = 5
	check(EconomyText.ark_tablet_note(status).contains("kingship will outlast"))


func test_ark_confirmation_names_who_stays_behind() -> void:
	var status := {"passengers": 84, "provisions": {"barley": 252.0, "bitumen": 61.0}, "me_tablets": 3, "me_tablets_needed": 5}
	var text := EconomyText.ark_confirm_text(status, 120)
	check(text.contains("84 citizens") and text.contains("252 Barley") and text.contains("36 stay on the bank"), text)
	check(text.contains("3 of 5"), "the missing tablets are named")
	status["me_tablets"] = 5
	text = EconomyText.ark_confirm_text(status, 84)
	check(text.contains("no one is left") and not text.contains("Only"), text)


func test_materials_and_slip_hints() -> void:
	var left := {"cedar": 143.2, "bitumen": 220.0}
	var line := EconomyText.materials_line(left, {"cedar": 0.0, "bitumen": 90.0})
	check(line.begins_with("Still to draw: ") and line.contains("144 Sacred Cedar (0 in store)"), line)
	check_eq(EconomyText.materials_missing(left, {"cedar": 0.0, "bitumen": 90.0}), PackedStringArray(["Sacred Cedar"]))
	check_eq(EconomyText.materials_line({}, {}), "")
	check_eq(EconomyText.slip_hint({"unlocked": true}, 4), "", "a free bank needs no hint")
	check_eq(EconomyText.slip_hint({"unlocked": false}, 0), "", "nor does a locked hull")
	check_eq(EconomyText.slip_hint({"unlocked": true, "building_id": 3}, 0), "", "nor one already laid down")
	var hint := EconomyText.slip_hint({"unlocked": true}, 0, [6, 3])
	check(hint.contains("clear a level 6") and hint.contains("3 strip beside the river"), hint)


func test_slip_search_and_status_come_from_the_sim() -> void:
	var sim := _sim()
	check_eq(sim.ark_free_slips(), 0, "locked: no slips offered")
	sim.flags["ark_unlocked"] = true
	check(sim.ark_free_slips() > 0, "a fresh valley has a bank for the hull")
	var status: Dictionary = sim.ark_status()
	check(EconomyText.ark_chip(status)["visible"], "the chip shows once unlocked")
	check_eq(EconomyText.slip_hint(status, sim.ark_free_slips()), "")


# --- Stores ----------------------------------------------------------------------------------

func test_storage_rows_and_tones() -> void:
	var roomy := {"amount": 200.0, "capacity": 600.0, "limited": true, "fill": 0.33, "overflowing": false, "lost": 0.05, "spoilage": 0.05}
	check_eq(EconomyText.storage_tone(roomy), "")
	var rows := EconomyText.storage_rows(roomy)
	check_eq(rows.size(), 2, "store-room and spoilage")
	check_eq(String(rows[0]["value"]), "200 / 600")
	check_eq(String(rows[1]["text"]), "Spoiling per day")
	check_eq(EconomyText.storage_note("barley", roomy), "")
	var nearly := {"amount": 570.0, "capacity": 600.0, "limited": true, "fill": 0.95, "overflowing": false, "lost": 0.0, "spoilage": 0.0}
	check_eq(EconomyText.storage_tone(nearly), "gold")
	check(EconomyText.storage_note("mudbrick", nearly).contains("nearly full"))
	var over := {"amount": 900.0, "capacity": 600.0, "limited": true, "fill": 1.0, "overflowing": true, "lost": 12.4, "spoilage": 0.2}
	check_eq(EconomyText.storage_tone(over), "warning")
	rows = EconomyText.storage_rows(over)
	check_eq(rows.size(), 3)
	check_eq(String(rows[2]["text"]), "Lost yesterday")
	check_eq(String(rows[2]["value"]), UIText.MINUS + "12")
	check(EconomyText.storage_note("barley", over).contains("300 more") and EconomyText.storage_note("barley", over).contains("Granary"))
	var free := {"amount": 40.0, "capacity": 0.0, "limited": false, "fill": 0.0, "overflowing": false, "lost": 0.0, "spoilage": 0.0}
	check_eq(EconomyText.storage_rows(free).size(), 0, "unlimited goods have no store-room line")
	check_eq(EconomyText.storage_tone(free), "")


func test_storage_report_of_the_sim_reads_as_overflow() -> void:
	var sim := _sim()
	var capacity: float = sim.storage_capacity(&"barley")
	sim.resources[&"barley"] = capacity + 400.0
	var entry: Dictionary = sim.storage_report()["barley"]
	check_eq(EconomyText.storage_tone(entry), "warning")
	check(EconomyText.storage_note("barley", entry).contains("400 more"))
	check_eq(String(EconomyText.storage_rows(entry)[0]["text"]), "Store-room")


# --- Upkeep ----------------------------------------------------------------------------------

func test_upkeep_rows_notes_and_marks() -> void:
	var upkeep := {"mudbrick": 0.42, "bitumen": 0.08, "army": {"barley": 3.0, "silver": 0.6},
		"disrepair": 0.0, "canal_disrepair": 0.0, "canal_flow_penalty": 0.0, "army_unpaid_days": 0}
	check_eq(String(EconomyText.upkeep_rows("mudbrick", upkeep)[0]["text"]), "Building repairs per day")
	check_eq(String(EconomyText.upkeep_rows("mudbrick", upkeep)[0]["value"]), UIText.MINUS + "0.42")
	check_eq(String(EconomyText.upkeep_rows("bitumen", upkeep)[0]["text"]), "Canal upkeep per day")
	check_eq(String(EconomyText.upkeep_rows("barley", upkeep)[0]["text"]), "Army rations per day")
	check_eq(String(EconomyText.upkeep_rows("silver", upkeep)[0]["text"]), "Army pay per day")
	check_eq(EconomyText.upkeep_rows("copper", upkeep).size(), 0)
	check_eq(EconomyText.upkeep_notes("mudbrick", upkeep).size(), 0, "no arrears, no notes")
	check_eq(EconomyText.upkeep_tone("mudbrick", upkeep, 50.0), "")
	check_eq(EconomyText.army_arrears(upkeep), "")
	upkeep["disrepair"] = 0.42
	upkeep["canal_disrepair"] = 0.65
	upkeep["canal_flow_penalty"] = -13.0
	upkeep["army_unpaid_days"] = 6
	check(EconomyText.upkeep_notes("mudbrick", upkeep)[0].contains("42%"))
	var canals := EconomyText.upkeep_notes("bitumen", upkeep)[0]
	check(canals.contains("65%") and canals.contains("13 of the river's flow"), canals)
	check_eq(EconomyText.upkeep_tone("mudbrick", upkeep, 0.0), "warning")
	check_eq(EconomyText.upkeep_tone("bitumen", upkeep, 0.0), "crisis")
	check_eq(EconomyText.upkeep_tone("silver", upkeep, 0.0), "warning", "the unpaid good is marked")
	check_eq(EconomyText.upkeep_tone("barley", upkeep, 900.0), "", "the good the army did get is not")
	check(EconomyText.upkeep_notes("silver", upkeep)[0].contains("unpaid for 6 days"))
	check(EconomyText.army_arrears(upkeep).contains("6 days"))


func test_upkeep_report_of_the_sim_is_understood() -> void:
	var sim := _sim()
	_add_building(sim, &"house")
	var upkeep: Dictionary = sim.upkeep_report()
	check(upkeep.has("disrepair") and upkeep.has("army"), "the report has the keys the HUD reads")
	sim.disrepair = 0.5
	check_eq(EconomyText.upkeep_tone("mudbrick", sim.upkeep_report(), 0.0), "warning")


# --- Bazaar ----------------------------------------------------------------------------------

func test_bazaar_sells_what_the_stall_holds() -> void:
	check_eq(EconomyText.buy_amount(10.0, INF), 10)
	check_eq(EconomyText.buy_amount(10.0, 6.3), 6)
	check_eq(EconomyText.buy_amount(10.0, 0.4), 0)
	check_eq(EconomyText.buy_label(&"copper", 6, 4.0), "Buy 6 Copper for 24 Silver")
	check(EconomyText.buy_label(&"tin", 0, 5.0).contains("stall is empty"))
	check_eq(EconomyText.stall_label(INF), "")
	check_eq(EconomyText.stall_label(6.3), "6 left")
	check_eq(EconomyText.stall_label(0.4), "0 left")


func test_quay_inspector_buys_the_last_of_the_stall() -> void:
	var sim := _sim()
	var quay := _add_building(sim, &"quay")
	quay.workers = quay.job_slots()
	_stock(sim, {"silver": 300, "copper": 0, "tin": 0})
	sim.bazaar_stock["copper"] = 6.3
	sim.bazaar_stock["tin"] = 0.4
	var panel := InspectorPanel.new()
	panel.setup()
	panel.bind(sim)
	panel.open(quay.id)
	check(panel._trade_box.visible, "a working quay trades")
	var copper: Button = panel._trade_buttons[&"copper"]
	var tin: Button = panel._trade_buttons[&"tin"]
	check_eq(copper.text, EconomyText.buy_label(&"copper", 6, sim.market_price(&"copper")))
	check(not copper.disabled)
	check_eq((panel._trade_stock[&"copper"] as Label).text, "6 left")
	check(tin.disabled and tin.text.contains("stall is empty"), tin.text)
	check(panel._trade_reason.visible and panel._trade_reason.text.contains("The bazaar has only 0"), panel._trade_reason.text)
	copper.pressed.emit()
	check_near(sim.resource(&"copper"), 6.0, 0.001, "one press buys the six left")
	check(sim.market_stock(&"copper") < 1.0)
	check(copper.disabled, "then the copper stall is empty too")
	tin.pressed.emit()
	check_near(sim.resource(&"tin"), 0.0, 0.001, "an empty stall sells nothing")
	panel.free()


# --- Inspector: the Great Barge --------------------------------------------------------------

func test_inspector_shows_the_hull_on_the_slip() -> void:
	var sim := _sim()
	sim.flags["ark_unlocked"] = true
	_stock(sim, {"cedar": 0, "bitumen": 80})
	var hull := _add_building(sim, &"great_barge", 0.45)
	var panel := InspectorPanel.new()
	panel.setup()
	panel.bind(sim)
	panel.open(hull.id)
	check(panel._ark_box.visible, "the Great Barge ledger is shown")
	check(_has_text(panel._ark_box, "Passengers") and _has_text(panel._ark_box, "Me tablets"))
	check(_has_text(panel._ark_stage_row, "Planked hull"), "the hull stages are listed")
	check(panel._materials_label.visible and panel._materials_label.text.contains("Sacred Cedar"), panel._materials_label.text)
	check(panel._materials_label.text.contains("None in store: Sacred Cedar"), "missing materials are named")
	var launch: Button = panel._actions_box.find_child("Action_launch", true, false)
	check(launch != null and launch.disabled, "the launch order waits")
	check(_has_text(panel._actions_box, "not finished"), "and says why")
	hull.state["stalled"] = true
	panel.refresh()
	check(panel._status_label.text.contains("run out of materials"), panel._status_label.text)
	# Another building has no such ledger.
	var house := _add_building(sim, &"house")
	panel.open(house.id)
	check(not panel._ark_box.visible)
	panel.free()


func test_launch_is_asked_twice() -> void:
	var made := _afloat_sim()
	var sim: GameSim = made[0]
	var hull: BuildingInstance = made[1]
	var panel := InspectorPanel.new()
	panel.setup()
	panel.bind(sim)
	panel.open(hull.id)
	check(panel._status_label.text.contains("Afloat"), panel._status_label.text)
	var launch: Button = panel._actions_box.find_child("Action_launch", true, false)
	check(launch != null and not launch.disabled, "an afloat, provisioned barge can be launched: " + String(sim.ark_status().get("reason", "")))
	launch.pressed.emit()
	check_eq(panel.pending_action, "launch")
	check(not sim.flags.get("ark_launched", false), "the first press only asks")
	var yes: Button = panel._actions_box.find_child("ActionConfirm", true, false)
	var no: Button = panel._actions_box.find_child("ActionCancel", true, false)
	check(yes != null and no != null, "the question has both keys")
	check(_has_text(panel._actions_box, "Cast off?"), "the question is put in words")
	no.pressed.emit()
	check_eq(panel.pending_action, "")
	check(not sim.flags.get("ark_launched", false), "calling it off launches nothing")
	check(panel._actions_box.find_child("Action_launch", true, false) != null, "the order is offered again")
	panel._on_building_action("launch")
	panel.confirm_action()
	check(sim.flags.get("ark_launched", false) == true, "confirming launches her")
	check(panel._status_label.text.contains("Launched"), panel._status_label.text)
	check(not panel._demolish_button.get_parent().visible, "a launched barge cannot be pulled down")
	check(_has_text(panel._ark_box, "Aboard"))
	# The question does not survive closing the panel.
	panel.pending_action = "launch"
	panel.close()
	check_eq(panel.pending_action, "")
	panel.free()


func test_launch_question_lapses_when_the_stores_run_short() -> void:
	var made := _afloat_sim()
	var sim: GameSim = made[0]
	var hull: BuildingInstance = made[1]
	var panel := InspectorPanel.new()
	panel.setup()
	panel.bind(sim)
	panel.open(hull.id)
	panel._on_building_action("launch")
	check_eq(panel.pending_action, "launch")
	sim.resources[&"barley"] = 0.0
	panel.refresh()
	check_eq(panel.pending_action, "", "the question is withdrawn")
	panel.confirm_action()
	check(not sim.flags.get("ark_launched", false), "and nothing is launched")
	panel.free()


# --- Chronicle -------------------------------------------------------------------------------

func test_new_chronicle_kinds_have_labels_icons_and_weights() -> void:
	for kind: String in ["ark", "army"]:
		check(UIText.CHRONICLE_KINDS.has(kind), kind + " has a chronicle entry")
		check(UIText.chronicle_label(kind) != "", kind + " has a label")
		check(UIIcons.has_icon(UIText.chronicle_icon(kind)), kind + " has a drawable icon")
		check(ReignSummary.KIND_WEIGHT.has(kind), kind + " has a weight in the reign summary")
