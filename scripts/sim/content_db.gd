extends RefCounted
## Loads the data-driven content tables in res://data/*.json once and caches them.
## All tables are plain Dictionaries / Arrays so content can be authored without code changes.

const DATA_DIR := "res://data/"

static var _cache: Dictionary = {}


## Parsed JSON of res://data/<name>.json (cached). Returns null if missing or invalid.
static func table(name: String) -> Variant:
	if _cache.has(name):
		return _cache[name]
	var path := DATA_DIR + name + ".json"
	var parsed: Variant = null
	if FileAccess.file_exists(path):
		var json := JSON.new()
		var err := json.parse(FileAccess.get_file_as_string(path))
		if err == OK:
			parsed = json.data
		else:
			push_error("ContentDB: %s line %d: %s" % [path, json.get_error_line(), json.get_error_message()])
	else:
		push_error("ContentDB: missing " + path)
	_cache[name] = parsed
	return parsed


## Every *.json in res://data/<subdir>/ concatenated (each file holds an Array of entries).
static func table_dir(subdir: String) -> Array:
	var key := subdir + "/*"
	if _cache.has(key):
		return _cache[key]
	var out: Array = []
	var dir := DirAccess.open(DATA_DIR + subdir)
	if dir != null:
		var files := Array(dir.get_files())
		files.sort()
		for file: String in files:
			if not file.ends_with(".json"):
				continue
			var entries: Variant = table(subdir + "/" + file.trim_suffix(".json"))
			if entries is Array:
				out.append_array(entries)
	_cache[key] = out
	return out


## Building definitions keyed by id: { "ziggurat": {...}, ... }
static func buildings() -> Dictionary:
	var key := "buildings#by_id"
	if not _cache.has(key):
		_cache[key] = _index_by_id(table("buildings"))
	return _cache[key]


static func building(type: StringName) -> Dictionary:
	return buildings().get(String(type), {})


static func building_ids() -> Array:
	var ids: Array = []
	var list: Variant = table("buildings")
	if list is Array:
		for def: Dictionary in list:
			ids.append(StringName(def["id"]))
	return ids


static func _index_by_id(list: Variant) -> Dictionary:
	var out := {}
	if list is Array:
		for entry: Dictionary in list:
			out[String(entry["id"])] = entry
	return out


static func clear_cache() -> void:
	_cache.clear()
