extends RefCounted
## Turns a sound id from sound_table.gd into finished audio: runs the recipe with a seed
## derived from the id, removes DC, fades the edges (one-shots) or widens to stereo (looping
## beds), normalises to the table's level and wraps the result in an AudioStreamWAV.
## Pure and thread-safe: the director renders in a background thread, the tests and the
## export tool call it directly.

const Synth := preload("res://scripts/audio/synth.gd")
const SoundTable := preload("res://scripts/audio/sound_table.gd")
const SoundRecipes := preload("res://scripts/audio/sound_recipes.gd")

## Fade-in applied to every one-shot: short enough to keep a drum's attack, long enough
## that the first sample is exactly zero.
const FADE_IN := 0.0015


## Finished PCM for `id`: mono for one-shots, interleaved stereo for looping beds
## (`entry["stereo"]`). Empty when the id is unknown.
static func render(id: StringName) -> PackedFloat32Array:
	var entry := SoundTable.entry(id)
	if entry.is_empty():
		return PackedFloat32Array()
	var rng := RandomNumberGenerator.new()
	rng.seed = String(id).hash()
	var buf := SoundRecipes.render(entry["recipe"], int(entry["arg"]), rng)
	if buf.is_empty():
		return buf
	Synth.remove_dc(buf)
	if bool(entry["loop"]):
		buf = Synth.widen_loop(buf)
		return Synth.normalize_level(buf, float(entry["level_db"]), float(entry["ceiling_db"]), 0.0)
	var seconds := float(buf.size()) / Synth.SR
	Synth.fade(buf, FADE_IN, clampf(seconds * 0.25, 0.004, 0.12))
	return Synth.normalize_level(buf, float(entry["level_db"]), float(entry["ceiling_db"]))


## Stream for `id` (null when unknown).
static func build(id: StringName) -> AudioStreamWAV:
	var buf := render(id)
	if buf.is_empty():
		return null
	return stream_from(id, buf)


## Wraps an already rendered buffer of `id`.
static func stream_from(id: StringName, buf: PackedFloat32Array) -> AudioStreamWAV:
	var entry := SoundTable.entry(id)
	return Synth.to_stream(buf, bool(entry.get("stereo", false)), bool(entry.get("loop", false)))


## Channel count of the buffer render() returns for `id`.
static func channels(id: StringName) -> int:
	return 2 if bool(SoundTable.entry(id).get("stereo", false)) else 1


## Seconds of audio in a rendered buffer of `id`.
static func seconds_of(id: StringName, buf: PackedFloat32Array) -> float:
	return float(buf.size()) / (Synth.SR * channels(id))
