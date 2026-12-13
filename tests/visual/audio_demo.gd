extends Node
## Audio demo. Two uses:
##
## 1. Export and report (always in a headless run, or with `--export`): renders every sound
##    of scripts/audio/sound_table.gd, writes it as a .wav file and prints its measurements,
##    then renders offline previews of the generative music (the note scheduler mixed down),
##    so the whole set can be auditioned and analysed without the game.
##
##      godot --headless --path . res://tests/visual/audio_demo.tscn -- --export=.shots/audio
##
##    --export=<dir>   output directory (default .shots/audio in the project)
##    --only=<text>    only sound ids containing <text>
##    --music=<secs>   length of each music preview (default 60, 0 = none)
##    --no-wav         measure only, write nothing
##
##    Columns: seconds, peak dBFS, overall RMS dBFS, loudest 50 ms dBFS, DC offset, spectral
##    centroid Hz, render time ms.
##
## 2. Soundboard (a windowed run with an audio device): a button per sound, the bus volume
##    sliders, and switches that put the ambience and the music into each of their states.
##
##      godot --path . res://tests/visual/audio_demo.tscn

const Synth := preload("res://scripts/audio/synth.gd")
const Analysis := preload("res://scripts/audio/audio_analysis.gd")
const SoundTable := preload("res://scripts/audio/sound_table.gd")
const SoundBank := preload("res://scripts/audio/sound_bank.gd")
const MusicScheduler := preload("res://scripts/audio/music_scheduler.gd")

const DEFAULT_DIR := "res://.shots/audio"
const BITUMEN := Color("#161310")
const BASALT := Color("#1F1B17")
const SALT := Color("#E8DFCE")
const GOLD := Color("#D9A441")
const TEAL := Color("#4FA3A5")

## Ambience / music situations of the soundboard: label -> context for the director.
const SCENES := [
	["Silence", {"scene": &""}],
	["Main menu", {"scene": &"menu", "music": &"menu"}],
	["River, Act I", {"scene": &"world", "mood": &"golden", "population": 60, "music": &"calm"}],
	["City, Act II", {"scene": &"world", "mood": &"golden", "population": 400, "music": &"settled"}],
	["Paused", {"scene": &"world", "mood": &"golden", "population": 400, "music": &"settled", "paused": true}],
	["Strike", {"scene": &"world", "mood": &"golden", "population": 400, "strike": true, "music": &"settled"}],
	["Drought", {"scene": &"world", "mood": &"drought", "population": 250, "music": &"tense"}],
	["Raid, Act III", {"scene": &"world", "mood": &"golden", "population": 400, "music": &"tense"}],
	["Storm", {"scene": &"world", "mood": &"storm", "storm": 1.0, "population": 300, "music": &"dark"}],
	["Ambience only", {"scene": &"world", "mood": &"golden", "population": 400}],
]

var _status: Label
var _sliders: Dictionary = {}


func _ready() -> void:
	var dir := ""
	var only := ""
	var music_seconds := 60.0
	var write := true
	var export := DisplayServer.get_name() == "headless"
	for arg: String in OS.get_cmdline_user_args():
		if arg == "--export":
			export = true
		elif arg.begins_with("--export="):
			export = true
			dir = arg.trim_prefix("--export=")
		elif arg.begins_with("--only="):
			only = arg.trim_prefix("--only=")
		elif arg.begins_with("--music="):
			music_seconds = float(arg.trim_prefix("--music="))
		elif arg == "--no-wav":
			write = false
	if export:
		_export(dir, only, music_seconds, write)
		get_tree().quit(0)
		return
	_build_soundboard()


# --- Export and report ---------------------------------------------------------------------

func _export(dir: String, only: String, music_seconds: float, write: bool) -> void:
	var out_dir := ProjectSettings.globalize_path(DEFAULT_DIR)
	if dir != "":
		out_dir = ProjectSettings.globalize_path(dir) if dir.begins_with("res://") or dir.begins_with("user://") else dir
		if out_dir.is_relative_path():
			out_dir = ProjectSettings.globalize_path("res://").path_join(out_dir)
	if write:
		DirAccess.make_dir_recursive_absolute(out_dir)

	print("%-18s %-9s %6s %7s %7s %7s %8s %6s %6s  %s" % ["id", "category", "sec", "peak", "rms", "loud", "dc", "centr", "ms", "description"])
	var total_ms := 0.0
	var buffers := {}
	for id in SoundTable.ids():
		if only != "" and not String(id).contains(only):
			continue
		var entry := SoundTable.entry(id)
		var t0 := Time.get_ticks_usec()
		var buf := SoundBank.render(id)
		var ms := (Time.get_ticks_usec() - t0) / 1000.0
		total_ms += ms
		buffers[id] = buf
		var channels := SoundBank.channels(id)
		var mono := buf if channels == 1 else Analysis.channel_of(buf, channels, 0)
		var info := Analysis.describe(buf, channels)
		print("%-18s %-9s %6.2f %7.1f %7.1f %7.1f %8.5f %6.0f %6.1f  %s" % [
			id, entry["category"], info["seconds"], info["peak_db"], info["rms_db"], info["loudness_db"],
			info["dc"], Analysis.centroid(mono), ms, entry["description"],
		])
		if write:
			var err := SoundBank.stream_from(id, buf).save_to_wav(out_dir.path_join(String(id) + ".wav"))
			if err != OK:
				push_error("audio_demo: could not write %s.wav (error %d)" % [id, err])
	print("rendered %d sounds in %.0f ms" % [buffers.size(), total_ms])

	if music_seconds > 0.0 and only == "":
		for mode in MusicScheduler.MODES:
			var mix := _music_preview(mode, music_seconds, buffers)
			var info := Analysis.describe(mix)
			print("music_preview_%-5s %-9s %6.2f %7.1f %7.1f %7.1f %8.5f" % [mode, "preview", info["seconds"], info["peak_db"], info["rms_db"], info["loudness_db"], info["dc"]])
			if write:
				Synth.to_stream(mix).save_to_wav(out_dir.path_join("music_preview_%s.wav" % mode))
	if write:
		print("wrote .wav files to ", out_dir)


## Mixes what the music player would play in `mode` for `seconds`: scheduler phrases, their
## gaps, and the drone bed where the mode has one. Levels as in the game before bus gains.
func _music_preview(mode: StringName, seconds: float, buffers: Dictionary) -> PackedFloat32Array:
	var scheduler := MusicScheduler.new(2024)
	var mix := Synth.silence(seconds)
	var t := 1.0
	while t < seconds:
		var phrase := scheduler.next_phrase(mode, false, 1)
		for event: Dictionary in phrase["events"]:
			var at := t + float(event["time"])
			var id: StringName = event["id"]
			if at >= seconds or not buffers.has(id):
				continue
			var note: PackedFloat32Array = buffers[id]
			var room := mini(note.size(), mix.size() - int(at * Synth.SR))
			if room > 0:
				Synth.mix(mix, note.slice(0, room), at, float(event["gain"]))
		t += float(phrase["length"]) + float(phrase["gap"])
	var drone_gain := MusicScheduler.drone_level(mode)
	if drone_gain > 0.0 and buffers.has(&"music_drone"):
		var drone := Analysis.channel_of(buffers[&"music_drone"], 2, 0)
		for i in mix.size():
			mix[i] += drone[i % drone.size()] * drone_gain
	return Synth.fade(mix, 0.01, 0.5)


# --- Soundboard ----------------------------------------------------------------------------

func _build_soundboard() -> void:
	AudioDirector.set_synthesis_enabled(true)
	AudioDirector.set_context_override(SCENES[0][1])

	var layer := CanvasLayer.new()
	add_child(layer)
	var backdrop := ColorRect.new()
	backdrop.color = BITUMEN
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	layer.add_child(backdrop)
	var scroll := ScrollContainer.new()
	scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 24)
	layer.add_child(scroll)
	var column := VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.add_theme_constant_override("separation", 10)
	scroll.add_child(column)

	column.add_child(_label("SUMER audio soundboard", 26, GOLD))
	_status = _label("", 14, SALT)
	column.add_child(_status)

	# Bus volumes.
	column.add_child(_label("Volumes", 18, TEAL))
	var volumes := HBoxContainer.new()
	volumes.add_theme_constant_override("separation", 18)
	column.add_child(volumes)
	for bus in SoundTable.BUSES:
		var box := VBoxContainer.new()
		box.add_child(_label(String(bus), 14, SALT))
		var slider := HSlider.new()
		slider.min_value = 0.0
		slider.max_value = 1.0
		slider.step = 0.01
		slider.value = AudioDirector.bus_volume(bus)
		slider.custom_minimum_size = Vector2(180, 24)
		slider.value_changed.connect(_on_volume_changed.bind(bus))
		box.add_child(slider)
		_sliders[bus] = slider
		volumes.add_child(box)
	var mute := CheckBox.new()
	mute.text = "Mute"
	mute.button_pressed = AudioDirector.is_muted()
	mute.set_meta(&"audio_silent", true)
	mute.toggled.connect(AudioDirector.set_muted)
	volumes.add_child(mute)
	var reset := _button("Reset", "Back to the default volumes")
	reset.pressed.connect(_on_reset_pressed)
	volumes.add_child(reset)

	# Ambience and music situations.
	column.add_child(_label("Ambience and music", 18, TEAL))
	var scenes := HFlowContainer.new()
	column.add_child(scenes)
	for scene: Array in SCENES:
		var b := _button(scene[0], str(scene[1]))
		b.pressed.connect(AudioDirector.set_context_override.bind(scene[1]))
		scenes.add_child(b)

	# One button per one-shot, by category.
	for category: StringName in SoundTable.CATEGORIES:
		if bool(SoundTable.CATEGORIES[category]["loop"]):
			continue
		column.add_child(_label(String(category).capitalize(), 18, TEAL))
		var flow := HFlowContainer.new()
		column.add_child(flow)
		for id in SoundTable.ids_in(category):
			var entry := SoundTable.entry(id)
			var b := _button(String(id), "%s  (%.0f dBFS)" % [entry["description"], float(entry["level_db"])])
			b.pressed.connect(_on_sound_pressed.bind(id))
			flow.add_child(b)
	set_process(true)


func _process(_delta: float) -> void:
	if _status == null:
		return
	_status.text = "%d of %d sounds rendered (%.0f ms)   driver: %s   music: %s, %d notes played   context: %s" % [
		AudioDirector.sounds_ready(), SoundTable.count(), AudioDirector.synthesis_ms, AudioServer.get_driver_name(),
		AudioDirector.music.mode, AudioDirector.music.notes_played, AudioDirector.scene_kind(),
	]


func _label(text: String, size: int, color: Color) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", color)
	return label


## The soundboard's own buttons stay silent, so only the chosen sound is heard.
func _button(text: String, tip: String) -> Button:
	var b := Button.new()
	b.text = text
	b.tooltip_text = tip
	b.set_meta(&"audio_silent", true)
	return b


func _on_sound_pressed(id: StringName) -> void:
	AudioDirector.play(id)


func _on_volume_changed(value: float, bus: StringName) -> void:
	AudioDirector.set_bus_volume(bus, value)


func _on_reset_pressed() -> void:
	AudioDirector.reset_volumes()
	for bus: StringName in _sliders:
		(_sliders[bus] as HSlider).set_value_no_signal(AudioDirector.bus_volume(bus))
