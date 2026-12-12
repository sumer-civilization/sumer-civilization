extends Node
## Scene-tree check for the KingList autoload (needs autoloads, so it is not part of
## tools/test.sh): godot --headless --path . res://tests/scenes/king_list_check.tscn
## Persistence round trip, de-duplication, a missing file, a corrupt file, and the peak
## population kept for the reign in progress. Works on its own file, never the player's.

const ReignSummary := preload("res://scripts/ui/reign_summary.gd")

const PATH := "user://king_list_selftest.json"
const CORRUPT := "user://king_list_selftest.corrupt.json"

var _ok := true


func _ready() -> void:
	_remove(PATH)
	_remove(CORRUPT)
	KingList.path = PATH
	KingList.reload()

	# A missing file is an empty list.
	_expect(KingList.size() == 0 and KingList.entries().is_empty(), "a missing file is an empty list")
	_expect(not KingList.add_entry({}), "an empty entry is refused")

	# Two finished reigns.
	var first := _finished_reign(11, &"enki", &"defeat_unrest", 60)
	var second := _finished_reign(12, &"utu", &"victory_ziggurat", 400)
	var changes := [0]
	var on_changed := func() -> void: changes[0] += 1
	KingList.changed.connect(on_changed)
	_expect(KingList.add_entry(first), "the first reign is engraved")
	_expect(KingList.add_entry(second), "the second reign is engraved")
	_expect(not KingList.add_entry(first.duplicate(true)), "the same reign is not engraved twice")
	_expect(changes[0] == 2, "changed is emitted once per new entry")
	_expect(KingList.size() == 2, "two entries")
	_expect(KingList.has_entry(String(first["id"])) and not KingList.has_entry("nobody"), "has_entry finds by id")
	var listed := KingList.entries()
	_expect(String(listed[0]["id"]) == String(second["id"]), "entries are newest first")
	_expect(int(listed[0].get("finished_at", 0)) > 0, "entries are stamped with the time they ended")
	_expect(FileAccess.file_exists(PATH), "the archive is written to disk")

	# Round trip through the file.
	KingList.reload()
	listed = KingList.entries()
	_expect(listed.size() == 2, "both entries survive a reload")
	var restored: Dictionary = listed[1]
	_expect(String(restored["id"]) == String(first["id"]), "ids survive")
	_expect(String(restored["deity_name"]) == "Enki" and String(restored["outcome"]) == "defeat_unrest", "fields survive")
	_expect(int(restored["years"]) == int(first["years"]) and int(restored["population"]) == int(first["population"]), "numbers survive")
	_expect((restored["text"] as Array).size() == (first["text"] as Array).size(), "the closing lines survive")
	_expect(bool(listed[0]["victory"]) and not bool(restored["victory"]), "victory and defeat are told apart")
	_expect(not KingList.add_entry(second.duplicate(true)), "de-duplication survives a reload")

	# Peak population of the reign in progress.
	var sim = CampaignState.new_campaign(77, &"nanna")
	var start_population := int(sim.population)
	_expect(KingList.peak_population(sim) == start_population, "a new reign starts at its own population")
	sim.apply_effects({"population": 25})
	sim.apply_effects({"population": -40})
	_expect(int(sim.population) < start_population + 25, "the population fell again")
	_expect(KingList.peak_population(sim) == start_population + 25, "the peak is remembered (%d)" % KingList.peak_population(sim))
	_expect(ReignSummary.build(sim, KingList.peak_population(sim))["peak_population"] == start_population + 25, "the stele shows the peak")
	_expect(KingList.peak_population(null) == 0, "no reign, no peak")

	# Clear.
	KingList.clear()
	_expect(KingList.size() == 0, "clear empties the list")
	KingList.reload()
	_expect(KingList.size() == 0, "the cleared list is what is on disk")

	# A corrupt file is set aside and the list starts afresh.
	for garbage in ["{ this is not json", "[1, 2, 3]", "{\"entries\": 5}", ""]:
		_remove(CORRUPT)
		var file := FileAccess.open(PATH, FileAccess.WRITE)
		file.store_string(garbage)
		file.close()
		KingList.reload()
		_expect(KingList.size() == 0, "a corrupt file reads as an empty list (%s)" % garbage.left(12))
		_expect(FileAccess.file_exists(CORRUPT), "the corrupt file is set aside (%s)" % garbage.left(12))
		_expect(KingList.add_entry(first.duplicate(true)), "the list works again after a corrupt file")
		KingList.reload()
		_expect(KingList.size() == 1, "and is saved cleanly")

	# Odd entries inside an otherwise good file are skipped.
	var mixed := FileAccess.open(PATH, FileAccess.WRITE)
	mixed.store_string(JSON.stringify({"version": 1, "entries": [first, 7, {}, "x", second], "reigns": "nonsense"}))
	mixed.close()
	KingList.reload()
	_expect(KingList.size() == 2, "non-dictionary entries are skipped")

	KingList.changed.disconnect(on_changed)
	_remove(PATH)
	_remove(CORRUPT)
	KingList.path = KingList.DEFAULT_PATH
	KingList.reload()
	print("KingList check: ", "PASS" if _ok else "FAIL")
	get_tree().quit(0 if _ok else 1)


func _finished_reign(seed_value: int, deity: StringName, outcome: StringName, days: int) -> Dictionary:
	var sim = CampaignState.new_campaign(seed_value, deity)
	for i in days:
		sim.step_day()
	sim.end_campaign(outcome)
	return ReignSummary.build(sim, KingList.peak_population(sim))


func _remove(path: String) -> void:
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(path)


func _expect(condition: bool, label: String) -> void:
	if not condition:
		_ok = false
		print("  FAILED: ", label)
