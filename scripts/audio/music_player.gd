extends Node
## Plays the generative score: asks MusicScheduler for one phrase at a time, starts its lyre
## and drum notes on a small pool of players when their time comes, waits out the silence
## and asks again. A looping drone sits under the darker modes, and the whole Music bus
## steps back ("ducks") while a stinger plays. Created by the AudioDirector.
##
## Per frame this only advances a clock and compares it with the next event time; a new
## phrase (one small array) is written every several seconds.

const MusicScheduler := preload("res://scripts/audio/music_scheduler.gd")
const AudioSettings := preload("res://scripts/audio/audio_settings.gd")

const VOICES := 12
const DRONE_ID: StringName = &"music_drone"
## Seconds for the drone to fade in or out.
const DRONE_FADE := 6.0
## Seconds for the bus to step back under a stinger / to come back afterwards.
const DUCK_ATTACK := 0.12
const DUCK_RELEASE := 1.6
## Silence before the first phrase after the mode's first use.
const FIRST_WAIT := 2.5

## &"menu" | &"calm" | &"settled" | &"tense" | &"dark" | &"silent". Set by the director;
## takes effect with the next phrase.
var mode: StringName = MusicScheduler.MODE_SILENT
## The simulation is paused: fewer notes, no drum, longer silences.
var thin := false
## SimClock speed (1, 2, 4).
var speed := 1
var phrases_played := 0
var notes_played := 0

var _scheduler := MusicScheduler.new(1)
var _streams: Callable            ## func(id: StringName) -> AudioStream or null
var _voices: Array[AudioStreamPlayer] = []
var _next_voice := 0
var _drone: AudioStreamPlayer
var _drone_level := 0.0
var _drone_applied := -1.0
var _duck_effect: AudioEffectAmplify
var _duck_db := 0.0               ## current attenuation (0 or negative)
var _duck_target := 0.0
var _duck_hold := 0.0

var _events: Array[Dictionary] = []
var _cursor := 0
var _clock := 0.0                 ## seconds since the phrase began
var _phrase_end := 0.0            ## phrase length + gap
var _waiting := FIRST_WAIT


## `streams` returns the rendered stream of a sound id (or null while it is not ready);
## `duck_effect` is the amplifier on the Music bus used for ducking (may be null).
func setup(bus: StringName, streams: Callable, duck_effect: AudioEffectAmplify) -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_streams = streams
	_duck_effect = duck_effect
	for i in VOICES:
		var player := AudioStreamPlayer.new()
		player.name = "Voice%d" % i
		player.bus = bus
		add_child(player)
		_voices.append(player)
	_drone = AudioStreamPlayer.new()
	_drone.name = "Drone"
	_drone.bus = bus
	_drone.volume_db = AudioSettings.SILENT_DB
	add_child(_drone)


## Restarts the score from a seed (a new campaign has its own, reproducible music).
func reseed(seed_value: int) -> void:
	_scheduler = MusicScheduler.new(seed_value)
	_events = []
	_cursor = 0
	_clock = 0.0
	_phrase_end = 0.0
	_waiting = FIRST_WAIT


## Drops the rest of the current phrase and stays silent for `seconds` (the reign ended).
func hush(seconds: float) -> void:
	_events = []
	_cursor = 0
	_clock = 0.0
	_phrase_end = 0.0
	_waiting = maxf(_waiting, seconds)


## Steps the Music bus back by `db` for `seconds` (a stinger is playing).
func duck(db: float, seconds: float) -> void:
	if db <= 0.0:
		return
	_duck_target = minf(_duck_target, -db)
	_duck_hold = maxf(_duck_hold, seconds)


## Current ducking in dB (0 = none, negative while a stinger plays).
func duck_db() -> float:
	return _duck_db


func drone_level() -> float:
	return _drone_level


func _process(delta: float) -> void:
	_update_duck(delta)
	_update_drone(delta)
	if _waiting > 0.0:
		_waiting -= delta
		return
	if _cursor >= _events.size() and _clock >= _phrase_end:
		_begin_phrase()
		return
	_clock += delta
	while _cursor < _events.size() and float(_events[_cursor]["time"]) <= _clock:
		var event := _events[_cursor]
		_cursor += 1
		_play(event["id"], float(event["gain"]))


func _begin_phrase() -> void:
	if mode == MusicScheduler.MODE_SILENT or not MusicScheduler.POOLS.has(mode):
		_waiting = 1.0
		return
	var phrase := _scheduler.next_phrase(mode, thin, speed)
	_events = phrase["events"]
	_cursor = 0
	_clock = 0.0
	_phrase_end = float(phrase["length"]) + float(phrase["gap"])
	phrases_played += 1


func _play(id: StringName, gain: float) -> void:
	var stream: AudioStream = _streams.call(id) if _streams.is_valid() else null
	if stream == null:
		return   # not rendered yet: the note is simply left out
	var player := _voices[_next_voice]
	_next_voice = (_next_voice + 1) % VOICES
	player.stream = stream
	player.volume_db = AudioSettings.to_db(gain)
	player.play()
	notes_played += 1


func _update_duck(delta: float) -> void:
	if _duck_hold > 0.0:
		_duck_hold -= delta
		if _duck_hold <= 0.0:
			_duck_target = 0.0
	if is_equal_approx(_duck_db, _duck_target):
		return
	var rate := 24.0 / (DUCK_ATTACK if _duck_target < _duck_db else DUCK_RELEASE)
	_duck_db = move_toward(_duck_db, _duck_target, rate * delta)
	if _duck_effect != null:
		_duck_effect.volume_db = _duck_db


func _update_drone(delta: float) -> void:
	var target := MusicScheduler.drone_level(mode)
	_drone_level = move_toward(_drone_level, target, delta / DRONE_FADE)
	if absf(_drone_level - _drone_applied) > 0.0005:
		_drone_applied = _drone_level
		_drone.volume_db = AudioSettings.to_db(_drone_level)
	if _drone_level > AudioSettings.SILENT:
		if not _drone.playing:
			if _drone.stream == null and _streams.is_valid():
				_drone.stream = _streams.call(DRONE_ID)
			if _drone.stream != null:
				_drone.play()
	elif _drone.playing:
		_drone.stop()


func stop_all() -> void:
	for player in _voices:
		player.stop()
	_drone.stop()
