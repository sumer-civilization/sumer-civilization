extends Node
## Looping ambience beds, cross-faded towards the levels AmbienceLogic asks for. One
## AudioStreamPlayer per bed; a bed only plays while it is audible. Created by the
## AudioDirector, which also hands over the streams as they finish rendering.

const AmbienceLogic := preload("res://scripts/audio/ambience_logic.gd")
const AudioSettings := preload("res://scripts/audio/audio_settings.gd")

## Seconds for a bed to fade all the way in or out.
const FADE_SECONDS := 4.0
## The same right after a scene change, when there is nothing to cross-fade from.
const QUICK_FADE_SECONDS := 0.5

## Target level (0..1) of each bed, in AmbienceLogic.BEDS order. Written by the director.
var targets := PackedFloat32Array()

var _players: Array[AudioStreamPlayer] = []
var _levels := PackedFloat32Array()
var _applied := PackedFloat32Array()
var _quick := 0.0


func setup(bus: StringName) -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var count := AmbienceLogic.BEDS.size()
	targets.resize(count)
	targets.fill(0.0)
	_levels.resize(count)
	_levels.fill(0.0)
	_applied.resize(count)
	_applied.fill(-1.0)
	for id in AmbienceLogic.BEDS:
		var player := AudioStreamPlayer.new()
		player.name = String(id)
		player.bus = bus
		player.volume_db = AudioSettings.SILENT_DB
		add_child(player)
		_players.append(player)


## Gives a bed its stream (called when the director has rendered it).
func set_stream(id: StringName, stream: AudioStream) -> void:
	var index := AmbienceLogic.BEDS.find(id)
	if index >= 0:
		_players[index].stream = stream


func has_stream(id: StringName) -> bool:
	var index := AmbienceLogic.BEDS.find(id)
	return index >= 0 and _players[index].stream != null


## Current (faded) level of a bed, 0..1.
func level(id: StringName) -> float:
	var index := AmbienceLogic.BEDS.find(id)
	return 0.0 if index < 0 else _levels[index]


## Jumps every bed to its target at once.
func snap() -> void:
	for i in _levels.size():
		_levels[i] = targets[i]
	_apply()


## Fades quickly for the next moment (a new scene has appeared).
func hurry() -> void:
	_quick = QUICK_FADE_SECONDS * 2.0


func _process(delta: float) -> void:
	var step := delta / FADE_SECONDS
	if _quick > 0.0:
		_quick -= delta
		step = delta / QUICK_FADE_SECONDS
	for i in _levels.size():
		_levels[i] = move_toward(_levels[i], targets[i], step)
	_apply()


func _apply() -> void:
	for i in _levels.size():
		var value := _levels[i]
		var player := _players[i]
		if absf(value - _applied[i]) > 0.0005:
			_applied[i] = value
			player.volume_db = AudioSettings.to_db(value)
		if value > AudioSettings.SILENT:
			if not player.playing and player.stream != null:
				player.play()
		elif player.playing:
			player.stop()


func stop_all() -> void:
	for player in _players:
		player.stop()
