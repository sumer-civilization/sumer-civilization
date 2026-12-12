extends Node
## Autoload "KingList": the Sumerian King List archive. Every finished campaign, victory or
## ruin, is engraved into user://king_list.json and can be browsed from the main menu.
##
##   KingList.add_entry({ id, deity, map, seed, outcome, epithet, years, population, ... })
##   KingList.entries() -> Array[Dictionary]   newest first
##   KingList.clear()
##
## Entries are the dictionaries built by scripts/ui/reign_summary.gd; `add_entry` stamps
## "finished_at" (unix seconds) and ignores an entry whose "id" is already engraved. A
## missing file is an empty list; a corrupt one is set aside as king_list.corrupt.json and
## the list starts afresh.
##
## The archive also keeps one small running record per reign in progress (peak population),
## because the simulation itself does not remember its high-water marks.

signal changed

const DEFAULT_PATH := "user://king_list.json"
const VERSION := 1
const MAX_ENTRIES := 200
const MAX_REIGNS := 24

## File the archive lives in (tests point it elsewhere).
var path := DEFAULT_PATH

var _entries: Array = []          ## oldest first
var _reigns: Dictionary = {}      ## reign key -> { "peak_population": int, "day": int }
var _loaded := false
var _sim


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var campaign := get_node_or_null(^"/root/CampaignState")
	if campaign != null:
		campaign.campaign_started.connect(_on_campaign_started)
		if campaign.sim != null:
			_on_campaign_started(campaign.sim)


# --- Archive -------------------------------------------------------------------------------

## Finished reigns, newest first. The array is a copy; the dictionaries are not.
func entries() -> Array:
	_ensure_loaded()
	var out := _entries.duplicate()
	out.reverse()
	return out


func size() -> int:
	_ensure_loaded()
	return _entries.size()


## Engraves a finished campaign. Returns false when it was already there (same "id") or
## the entry is empty.
func add_entry(entry: Dictionary) -> bool:
	_ensure_loaded()
	if entry.is_empty():
		return false
	var id := String(entry.get("id", ""))
	if id != "" and has_entry(id):
		return false
	var record := entry.duplicate(true)
	if not record.has("finished_at"):
		record["finished_at"] = int(Time.get_unix_time_from_system())
	_entries.append(record)
	while _entries.size() > MAX_ENTRIES:
		_entries.pop_front()
	_save()
	changed.emit()
	return true


func has_entry(id: String) -> bool:
	_ensure_loaded()
	for entry: Dictionary in _entries:
		if String(entry.get("id", "")) == id:
			return true
	return false


func clear() -> void:
	_ensure_loaded()
	_entries.clear()
	_save()
	changed.emit()


## Forgets what is in memory and reads the file again.
func reload() -> void:
	_loaded = false
	_ensure_loaded()
	changed.emit()


# --- Reigns in progress --------------------------------------------------------------------

## Highest population the reign of `sim` has reached while this archive was watching.
func peak_population(sim) -> int:
	if sim == null:
		return 0
	_ensure_loaded()
	var record: Dictionary = _reigns.get(_reign_key(sim), {})
	return maxi(int(record.get("peak_population", 0)), int(sim.population))


func _on_campaign_started(sim) -> void:
	_ensure_loaded()
	_sim = sim
	if sim == null:
		return
	var key := _reign_key(sim)
	if int(sim.day) == 0 or not _reigns.has(key):
		_reigns[key] = {"peak_population": int(sim.population), "day": int(sim.day)}
	_note_population(int(sim.population))
	if not sim.population_changed.is_connected(_note_population):
		sim.population_changed.connect(_note_population)
	if not sim.year_advanced.is_connected(_on_year_advanced):
		sim.year_advanced.connect(_on_year_advanced)
	if not sim.campaign_ended.is_connected(_on_campaign_ended):
		sim.campaign_ended.connect(_on_campaign_ended)


func _note_population(population: int) -> void:
	if _sim == null:
		return
	var key := _reign_key(_sim)
	var record: Dictionary = _reigns.get(key, {})
	record["peak_population"] = maxi(int(record.get("peak_population", 0)), population)
	record["day"] = int(_sim.day)
	_reigns[key] = record


func _on_year_advanced(_year: int) -> void:
	_save()


func _on_campaign_ended(_outcome: StringName) -> void:
	_save()


static func _reign_key(sim) -> String:
	return "%d|%s|%s" % [int(sim.seed_value), String(sim.deity_id), String(sim.map_id)]


# --- File ----------------------------------------------------------------------------------

func _ensure_loaded() -> void:
	if _loaded:
		return
	_loaded = true
	_entries = []
	_reigns = {}
	if not FileAccess.file_exists(path):
		return
	# JSON.new().parse() reports failure quietly; JSON.parse_string() would log an engine error.
	var json := JSON.new()
	var parsed: Variant = json.data if json.parse(FileAccess.get_file_as_string(path)) == OK else null
	if not (parsed is Dictionary) or not (parsed.get("entries", []) is Array):
		_set_aside_corrupt()
		return
	for entry: Variant in parsed.get("entries", []):
		if entry is Dictionary and not (entry as Dictionary).is_empty():
			_entries.append(entry)
	var reigns: Variant = parsed.get("reigns", {})
	if reigns is Dictionary:
		for key: Variant in reigns:
			if reigns[key] is Dictionary:
				_reigns[String(key)] = reigns[key]


func _set_aside_corrupt() -> void:
	var aside := path.get_basename() + ".corrupt.json"
	var dir := DirAccess.open(path.get_base_dir())
	if dir != null:
		if dir.file_exists(aside.get_file()):
			dir.remove(aside.get_file())
		dir.rename(path.get_file(), aside.get_file())
	push_warning("KingList: %s was unreadable and has been set aside as %s." % [path, aside])


func _save() -> void:
	# Keep only the most recently touched reigns in progress.
	while _reigns.size() > MAX_REIGNS:
		_reigns.erase(_reigns.keys()[0])
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		push_warning("KingList: could not write %s (error %d)." % [path, FileAccess.get_open_error()])
		return
	file.store_string(JSON.stringify({"version": VERSION, "entries": _entries, "reigns": _reigns}, "\t"))
	file.close()
