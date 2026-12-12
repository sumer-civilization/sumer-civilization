extends Node
## Visual demo of the main menu: runs the real menu (scripts/ui/main_menu.gd) and opens the
## state asked for with a user arg, with sample saves and King List entries where a screen
## needs content. Nothing here touches the player's King List; the sample saves are named
## "demo_*" and removed again when the demo exits.
##
##   tools/shot.sh res://tests/visual/menu_demo.tscn .shots/menu_title.png 30 --state=title
##
##   title                               the title screen
##   new_reign | new_reign_valley | new_reign_seal        the three New Reign steps
##   load | load_empty                   the Load screen (with sample saves / as found)
##   king_list | king_list_defeat | king_list_empty        the King List archive
## Other args: --deity=<id> --map=<id> --seed=<n> preselect the New Reign choices.

const MainMenu := preload("res://scripts/ui/main_menu.gd")
const NewReignFlow := preload("res://scripts/ui/new_reign_flow.gd")
const ReignSummary := preload("res://scripts/ui/reign_summary.gd")
const GameSim := preload("res://scripts/sim/game_sim.gd")

const DEMO_KING_LIST := "user://king_list_demo.json"
const DEMO_SLOTS: Array[String] = ["demo_Enki_year_7", "demo_Inanna_year_3"]

var menu: MainMenu
var state := "title"
var deity: StringName = &"enki"
var map: StringName = &"bend_of_uruk"
var seed_value := 2024


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--state="):
			state = arg.trim_prefix("--state=")
		elif arg.begins_with("--deity="):
			deity = StringName(arg.trim_prefix("--deity="))
		elif arg.begins_with("--map="):
			map = StringName(arg.trim_prefix("--map="))
		elif arg.begins_with("--seed="):
			seed_value = int(arg.trim_prefix("--seed="))
	KingList.path = DEMO_KING_LIST
	KingList.reload()
	KingList.clear()
	SaveManager.autosave_enabled = false
	if state.begins_with("king_list") and state != "king_list_empty":
		_seed_king_list()
	if state == "load":
		_seed_saves()

	menu = MainMenu.new()
	menu.name = "MainMenu"
	menu.launch_args = PackedStringArray(["--menu"])
	add_child(menu)
	await get_tree().process_frame
	_apply()


func _exit_tree() -> void:
	for slot in DEMO_SLOTS:
		SaveManager.delete_slot(slot)
	KingList.clear()
	KingList.path = KingList.DEFAULT_PATH


func _apply() -> void:
	var flow: NewReignFlow = menu.new_reign
	match state:
		"title":
			pass
		"new_reign", "new_reign_valley", "new_reign_seal":
			menu.open_screen(MainMenu.SCREEN_NEW_REIGN)
			flow.select_deity(deity)
			flow.select_map(map)
			flow.set_seed(seed_value)
			if state == "new_reign_valley":
				flow.set_step(NewReignFlow.STEP_VALLEY)
			elif state == "new_reign_seal":
				flow.set_step(NewReignFlow.STEP_SEAL)
		"load", "load_empty":
			menu.open_screen(MainMenu.SCREEN_LOAD)
		"king_list", "king_list_empty":
			menu.open_screen(MainMenu.SCREEN_KING_LIST)
		"king_list_defeat":
			menu.open_screen(MainMenu.SCREEN_KING_LIST)
			menu.king_list.select(1)
		_:
			push_warning("menu_demo: unknown state '%s'" % state)


## A reign played by the scripted test ruler for `days`, with the first decrees carved.
func _played(seed_number: int, deity_id: StringName, map_id: StringName, days: int) -> GameSim:
	var sim := GameSim.new()
	sim.new_campaign(seed_number, deity_id, map_id)
	var ruler = load("res://tests/test_economy_town.gd").new(sim)
	for i in days:
		if sim.outcome != &"":
			break
		ruler.play_day()
		if sim.decrees.can_enact(sim):
			_carve(sim, i)
	return sim


func _carve(sim: GameSim, salt: int) -> void:
	for def: Dictionary in sim.decrees.all_dilemmas():
		var options: Array = def.get("options", [])
		for k in options.size():
			var option: Dictionary = options[(k + salt) % options.size()]
			if sim.decrees.enact(sim, StringName(String(def["id"])), StringName(String(option["id"]))):
				return


func _seed_king_list() -> void:
	var reigns: Array = [
		[4, &"utu", &"twin_forks_of_kish", 700, &"defeat_population"],
		[9, &"inanna", &"marshes_of_eridu", 1900, &"defeat_unrest"],
		[2024, &"enki", &"bend_of_uruk", 3300, &"victory_ziggurat"],
	]
	for reign: Array in reigns:
		var sim := _played(reign[0], reign[1], reign[2], reign[3])
		var peak := int(sim.population) + 35
		if sim.outcome == &"":
			sim.end_campaign(reign[4])
		KingList.add_entry(ReignSummary.build(sim, peak))


func _seed_saves() -> void:
	var specs: Array = [[DEMO_SLOTS[1], 31, &"inanna", &"marshes_of_eridu", 900], [DEMO_SLOTS[0], 2024, &"enki", &"bend_of_uruk", 2300]]
	for spec: Array in specs:
		var sim := _played(spec[1], spec[2], spec[3], spec[4])
		CampaignState.load_from_dict(sim.to_dict())
		SaveManager.save_slot(spec[0])
