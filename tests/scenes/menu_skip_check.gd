extends Node
## Scene-tree check for the main menu's launch rules (needs autoloads):
##   godot --headless --path . res://tests/scenes/menu_skip_check.tscn
## Screenshot / dev launches must start a campaign at once and head for the world scene;
## a plain launch (or `--menu`) must build the menu. The menus here are told not to switch
## scenes, so the check can look at what they decided.

const MainMenu := preload("res://scripts/ui/main_menu.gd")
const NewReignFlow := preload("res://scripts/ui/new_reign_flow.gd")
const UISession := preload("res://scripts/ui/ui_session.gd")

var _ok := true


func _ready() -> void:
	KingList.path = "user://king_list_selftest_menu.json"
	KingList.reload()

	# tools/shot.sh "" out.png 40 --days=2160 --ruler
	var shot := _menu(["--shot=/tmp/out.png", "--frames=40", "--days=2160", "--ruler"])
	_expect(shot.skipped, "a screenshot launch skips the menu")
	_expect(shot.pending_scene == UISession.WORLD_SCENE, "and heads for the world scene")
	_expect(shot.root == null and shot.backdrop == null, "without building the menu")
	_expect(CampaignState.sim != null and CampaignState.sim.deity_id == &"enki" and int(CampaignState.sim.seed_value) == 1, "with the default campaign ready at once")
	_expect(int(CampaignState.sim.day) == 0 and CampaignState.sim.buildings.size() > 0, "the campaign is a fresh, founded valley")
	shot.queue_free()

	var chosen := _menu(["--skip-menu", "--deity=ningirsu", "--map=twin_forks_of_kish", "--seed=314"])
	var sim = CampaignState.sim
	_expect(chosen.skipped and sim.deity_id == &"ningirsu" and sim.map_id == &"twin_forks_of_kish" and int(sim.seed_value) == 314, "--deity, --map and --seed choose the campaign")
	chosen.queue_free()

	# --menu keeps a screenshot run on the menu; so does a plain launch.
	for args: Array in [["--shot=/tmp/out.png", "--menu"], []]:
		var stay := _menu(args)
		_expect(not stay.skipped and stay.pending_scene == "", "the menu stays for %s" % [args])
		_expect(stay.root != null and stay.entries.has(&"new_reign") and stay.entries.has(&"quit"), "and is built for %s" % [args])
		_expect(SimClock.paused, "time stands still in the menu")
		stay.free()

	# The menu itself: screens open, Esc steps back, the seal starts the chosen reign.
	var menu := _menu([])
	_expect(menu.top_screen() == null, "no screen is open at first")
	menu.open_screen(MainMenu.SCREEN_KING_LIST)
	_expect(menu.king_list.is_open() and menu.top_screen() == menu.king_list, "the King List opens")
	menu.top_screen().handle_cancel()
	_expect(not menu.king_list.is_open(), "cancel closes it")
	menu.open_screen(MainMenu.SCREEN_LOAD)
	_expect(menu.load_screen.is_open(), "the load screen opens")
	menu.load_screen.close()
	menu.open_screen(MainMenu.SCREEN_NEW_REIGN)
	var flow: NewReignFlow = menu.new_reign
	_expect(flow.is_open() and flow.step == NewReignFlow.STEP_PATRON, "New Reign opens on the patron")
	flow.select_deity(&"inanna")
	flow.select_deity(&"nobody")
	_expect(flow.deity_id == &"inanna", "unknown patrons are ignored")
	flow.set_step(NewReignFlow.STEP_VALLEY)
	flow.select_map(&"marshes_of_eridu")
	flow.set_seed(4242)
	await get_tree().process_frame
	await get_tree().process_frame
	_expect(flow._map_previews[&"marshes_of_eridu"].texture != null, "the valley previews are painted")
	flow.reroll()
	_expect(flow.seed_value >= 1 and flow.seed_value <= NewReignFlow.MAX_SEED, "rerolling picks a seed in range")
	flow.set_seed(4242)
	flow.set_step(NewReignFlow.STEP_SEAL)
	_expect(flow.handle_cancel() and flow.step == NewReignFlow.STEP_VALLEY and flow.is_open(), "cancel steps back one page")
	flow.set_step(NewReignFlow.STEP_SEAL)
	await get_tree().process_frame
	flow.seal()
	flow.seal()
	for i in 40:
		await get_tree().process_frame
		if menu.pending_scene != "":
			break
	sim = CampaignState.sim
	_expect(menu.pending_scene == UISession.WORLD_SCENE, "the seal heads for the world scene")
	_expect(sim.deity_id == &"inanna" and sim.map_id == &"marshes_of_eridu" and int(sim.seed_value) == 4242, "with the reign that was chosen")
	menu.queue_free()

	# Arriving from the stele with "begin a new reign".
	UISession.menu_entry = MainMenu.SCREEN_NEW_REIGN
	var again := _menu([])
	_expect(again.new_reign.is_open(), "the stele's new reign lands on the New Reign screen")
	_expect(UISession.menu_entry == &"", "the entry is consumed")
	again.queue_free()

	if FileAccess.file_exists(KingList.path):
		DirAccess.remove_absolute(KingList.path)
	KingList.path = KingList.DEFAULT_PATH
	KingList.reload()
	print("Menu skip check: ", "PASS" if _ok else "FAIL")
	get_tree().quit(0 if _ok else 1)


func _menu(args: Array) -> MainMenu:
	var menu := MainMenu.new()
	menu.launch_args = PackedStringArray(args)
	menu.switch_scenes = false
	menu.with_backdrop = false
	add_child(menu)
	return menu


func _expect(condition: bool, label: String) -> void:
	if not condition:
		_ok = false
		print("  FAILED: ", label)
