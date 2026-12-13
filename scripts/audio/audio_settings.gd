extends RefCounted
## Volume settings: one linear 0..1 volume per bus and a master mute, stored in the
## `[audio]` section of a ConfigFile (user://settings.cfg in the game). Other sections of the
## file are left alone, so further settings can share it.

const SoundTable := preload("res://scripts/audio/sound_table.gd")

const SECTION := "audio"
const DEFAULT_PATH := "user://settings.cfg"
## Conservative defaults: nobody has heard the mix yet, so it starts on the quiet side.
const DEFAULT_VOLUMES := {
	&"Master": 0.7, &"Music": 0.7, &"Ambience": 0.6, &"SFX": 0.8, &"UI": 0.7,
}
## Volumes at or below this are treated as silence.
const SILENT := 0.001
const SILENT_DB := -80.0

var volumes: Dictionary = DEFAULT_VOLUMES.duplicate()
var muted := false


func volume(bus: StringName) -> float:
	return float(volumes.get(bus, 1.0))


## Returns true when the stored value changed. Unknown buses are ignored.
func set_volume(bus: StringName, linear: float) -> bool:
	if not volumes.has(bus):
		return false
	var value := clampf(linear, 0.0, 1.0)
	if is_equal_approx(value, float(volumes[bus])):
		return false
	volumes[bus] = value
	return true


func reset() -> void:
	volumes = DEFAULT_VOLUMES.duplicate()
	muted = false


## Bus volume in dB for a linear setting (amplitude scale; silence below SILENT).
static func to_db(linear: float) -> float:
	if linear <= SILENT:
		return SILENT_DB
	return 20.0 * log(linear) / log(10.0)


## Reads the `[audio]` section; missing keys keep their defaults. Returns false when the
## file does not exist or cannot be parsed (the defaults stay).
func load_from(path: String = DEFAULT_PATH) -> bool:
	var config := ConfigFile.new()
	if config.load(path) != OK:
		return false
	for bus: StringName in DEFAULT_VOLUMES:
		var key := _key(bus)
		if config.has_section_key(SECTION, key):
			var value: Variant = config.get_value(SECTION, key)
			if value is float or value is int:
				volumes[bus] = clampf(float(value), 0.0, 1.0)
	var stored: Variant = config.get_value(SECTION, "muted", false)
	muted = stored if stored is bool else false
	return true


## Writes the `[audio]` section, keeping whatever else the file holds.
func save_to(path: String = DEFAULT_PATH) -> Error:
	var config := ConfigFile.new()
	config.load(path)   # a missing file just means an empty config
	for bus: StringName in DEFAULT_VOLUMES:
		config.set_value(SECTION, _key(bus), snappedf(volume(bus), 0.001))
	config.set_value(SECTION, "muted", muted)
	return config.save(path)


static func _key(bus: StringName) -> String:
	return String(bus).to_lower()
