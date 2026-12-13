extends SceneTree
## Audio export and report: renders every sound in scripts/audio/sound_table.gd, writes it as
## a .wav file and prints its measurements, then renders offline previews of the generative
## music (the note scheduler mixed down) so the score can be auditioned without the game.
##
##   godot --headless --path . --script res://tests/visual/audio_demo.gd -- [options]
##
## Options:
##   --export=<dir>   output directory (default res://.shots/audio)
##   --only=<text>    only sound ids containing <text>
##   --music=<secs>   length of each music preview (default 60, 0 = none)
##   --no-wav         measure only, write nothing
##
## Columns: seconds, peak dBFS, overall RMS dBFS, loudest 50 ms dBFS, DC offset, spectral
## centroid Hz, render time ms.

const Synth := preload("res://scripts/audio/synth.gd")
const Analysis := preload("res://scripts/audio/audio_analysis.gd")
const SoundTable := preload("res://scripts/audio/sound_table.gd")
const SoundBank := preload("res://scripts/audio/sound_bank.gd")
const MusicScheduler := preload("res://scripts/audio/music_scheduler.gd")


func _initialize() -> void:
	var dir := "res://.shots/audio"
	var only := ""
	var music_seconds := 60.0
	var write := true
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--export="):
			dir = arg.trim_prefix("--export=")
		elif arg.begins_with("--only="):
			only = arg.trim_prefix("--only=")
		elif arg.begins_with("--music="):
			music_seconds = float(arg.trim_prefix("--music="))
		elif arg == "--no-wav":
			write = false
	var out_dir := ProjectSettings.globalize_path(dir) if dir.begins_with("res://") or dir.begins_with("user://") else dir
	if write:
		DirAccess.make_dir_recursive_absolute(out_dir)

	print("%-18s %-9s %6s %7s %7s %7s %8s %6s %6s" % ["id", "category", "sec", "peak", "rms", "loud", "dc", "centr", "ms"])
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
		print("%-18s %-9s %6.2f %7.1f %7.1f %7.1f %8.5f %6.0f %6.1f" % [
			id, entry["category"], info["seconds"], info["peak_db"], info["rms_db"], info["loudness_db"],
			info["dc"], Analysis.centroid(mono), ms,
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
			print("music_%-12s %-9s %6.2f %7.1f %7.1f %7.1f %8.5f" % [mode, "preview", info["seconds"], info["peak_db"], info["rms_db"], info["loudness_db"], info["dc"]])
			if write:
				Synth.to_stream(mix).save_to_wav(out_dir.path_join("music_preview_%s.wav" % mode))
	if write:
		print("wrote .wav files to ", out_dir)
	quit(0)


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
