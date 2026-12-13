extends Node
## Autoload "SaveManager": JSON save slots in user://saves/, quick-save / quick-load and
## autosave at the start of every in-game year. A save file is the full GameSim.to_dict()
## plus a small header so slots can be listed without parsing the whole simulation.

signal saved(slot: String)
## Emitted instead of `saved` for the silent yearly autosave.
signal autosaved(slot: String)
signal loaded(slot: String)
signal failed(message: String)

const SAVE_DIR := "user://saves/"
const SAVE_VERSION := 1
const QUICK_SLOT := "quicksave"
const AUTO_SLOT := "autosave"
const WORLD_SCENE := "res://scenes/world_basin.tscn"

var autosave_enabled := true


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	CampaignState.campaign_started.connect(_on_campaign_started)
	if CampaignState.sim != null:
		_on_campaign_started(CampaignState.sim)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"quick_save"):
		quick_save()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed(&"quick_load"):
		quick_load()
		get_viewport().set_input_as_handled()


func quick_save() -> bool:
	return save_slot(QUICK_SLOT)


func quick_load() -> bool:
	return load_slot(QUICK_SLOT)


func slot_path(slot: String) -> String:
	return SAVE_DIR + slot.validate_filename() + ".json"


func has_slot(slot: String) -> bool:
	return FileAccess.file_exists(slot_path(slot))


## Writes the running campaign to a slot. Returns false (and emits `failed`) on error.
## `quiet` saves emit `autosaved` instead of `saved`, so the HUD does not announce them.
func save_slot(slot: String, quiet: bool = false) -> bool:
	var sim = CampaignState.sim
	if sim == null:
		return _fail("No campaign to save.")
	DirAccess.make_dir_recursive_absolute(SAVE_DIR)
	var payload := {
		"version": SAVE_VERSION,
		"meta": {
			"slot": slot,
			"saved_at": int(Time.get_unix_time_from_system()),
			"year": sim.year(),
			"day_of_year": sim.day_of_year(),
			"act": sim.act(),
			"deity": String(sim.deity_id),
			"map": String(sim.map_id),
			"population": sim.population,
			"outcome": String(sim.outcome),
		},
		"sim": sim.to_dict(),
	}
	var file := FileAccess.open(slot_path(slot), FileAccess.WRITE)
	if file == null:
		return _fail("Could not write save file (error %d)." % FileAccess.get_open_error())
	file.store_string(JSON.stringify(payload, "", true, true))
	file.close()
	if quiet:
		autosaved.emit(slot)
	else:
		saved.emit(slot)
	return true


## Parsed save payload for a slot, or {} when missing / unreadable / from a newer version.
func read_slot(slot: String) -> Dictionary:
	if not has_slot(slot):
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(slot_path(slot)))
	if not (parsed is Dictionary) or not parsed.has("sim"):
		return {}
	if int(parsed.get("version", 0)) > SAVE_VERSION:
		return {}
	return parsed


## Replaces the running campaign with a slot and (re)enters the world scene.
func load_slot(slot: String) -> bool:
	var payload := read_slot(slot)
	if payload.is_empty():
		return _fail("No readable save in slot \"%s\"." % slot)
	CampaignState.load_from_dict(payload["sim"])
	loaded.emit(slot)
	var tree := get_tree()
	if tree.current_scene != null and tree.current_scene.scene_file_path == WORLD_SCENE:
		tree.reload_current_scene()
	else:
		tree.change_scene_to_file(WORLD_SCENE)
	return true


## Slot headers sorted newest first: [{ slot, saved_at, year, act, deity, map, population, outcome }]
func list_slots() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var dir := DirAccess.open(SAVE_DIR)
	if dir == null:
		return out
	for file in dir.get_files():
		if not file.ends_with(".json"):
			continue
		var payload := read_slot(file.trim_suffix(".json"))
		if payload.is_empty():
			continue
		var meta: Dictionary = payload.get("meta", {})
		meta["slot"] = file.trim_suffix(".json")
		out.append(meta)
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(a.get("saved_at", 0)) > int(b.get("saved_at", 0)))
	return out


func delete_slot(slot: String) -> void:
	if has_slot(slot):
		DirAccess.remove_absolute(slot_path(slot))


func _on_campaign_started(sim) -> void:
	if not sim.year_advanced.is_connected(_on_year_advanced):
		sim.year_advanced.connect(_on_year_advanced)


func _on_year_advanced(_year: int) -> void:
	if autosave_enabled:
		save_slot(AUTO_SLOT, true)


func _fail(message: String) -> bool:
	failed.emit(message)
	return false
