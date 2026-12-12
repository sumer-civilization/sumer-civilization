extends RefCounted
## Small pieces of UI state that must survive a scene change (the HUD is rebuilt whenever the
## world scene reloads), plus the launch-argument rules shared by the main menu and tests.

const Deities := preload("res://scripts/sim/deities.gd")
const MapGenerator := preload("res://scripts/sim/map_generator.gd")

const WORLD_SCENE := "res://scenes/world_basin.tscn"
const MENU_SCENE := "res://scenes/main_menu.tscn"

## Notices to show as toasts once the next HUD exists: [[kind: StringName, text: String]].
static var pending_toasts: Array = []
## Screen the main menu should open on arrival (&"new_reign" | &"load" | &"king_list" | &"").
static var menu_entry: StringName = &""


static func push_toast(kind: StringName, text: String) -> void:
	if pending_toasts.size() < 6:
		pending_toasts.append([kind, text])


static func take_toasts() -> Array:
	var out := pending_toasts
	pending_toasts = []
	return out


static func take_menu_entry() -> StringName:
	var entry := menu_entry
	menu_entry = &""
	return entry


## What the user args (after "--") ask the main menu to do.
##   --skip-menu            start a campaign at once and enter the world
##   --shot=...             (screenshot runs) implies --skip-menu unless --menu is given
##   --menu                 stay on the menu even in a screenshot run
##   --deity= --map= --seed=  campaign to start when skipping (defaults: enki, first map, 1)
## Returns { skip_menu: bool, deity: StringName, map: StringName, seed: int }.
static func parse_launch_args(args: PackedStringArray) -> Dictionary:
	var out := {"skip_menu": false, "deity": &"enki", "map": MapGenerator.MAP_IDS[0], "seed": 1}
	var shot := false
	var stay := false
	for arg in args:
		if arg == "--skip-menu":
			out["skip_menu"] = true
		elif arg == "--menu":
			stay = true
		elif arg.begins_with("--shot="):
			shot = true
		elif arg.begins_with("--deity="):
			var deity := StringName(arg.trim_prefix("--deity="))
			if Deities.ids().has(deity):
				out["deity"] = deity
		elif arg.begins_with("--map="):
			var map := StringName(arg.trim_prefix("--map="))
			if MapGenerator.MAP_IDS.has(map):
				out["map"] = map
		elif arg.begins_with("--seed="):
			out["seed"] = int(arg.trim_prefix("--seed="))
	if shot and not stay:
		out["skip_menu"] = true
	return out
