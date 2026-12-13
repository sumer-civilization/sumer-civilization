extends RefCounted
## Generative score: instead of baked tracks, a seeded scheduler writes one short phrase at a
## time for lyre and frame drum, followed by a silence. Pure logic (no nodes, no clock): the
## music player asks for the next phrase and plays its events; the tests and the export tool
## call it directly. The same seed and the same sequence of calls give the same music.
##
## Modes:
##   &"menu"     slow open fifths and octaves, no drum
##   &"calm"     Act I: pentatonic phrases, long silences, a rare soft drum
##   &"settled"  Act II: the full seven-note scale, the odd fifth, a soft drum pulse
##   &"tense"    Act III, droughts and raids: an insistent drum figure with low lyre fragments
##   &"dark"     Act IV and the Deluge: slow low notes with the flat second over a drone
##   &"silent"   nothing (the reign has ended)
##
## A phrase is { "events": [{ "time": seconds from phrase start, "id": sound id,
## "gain": 0..1 }] sorted by time, "length": seconds the phrase lasts, "gap": seconds of
## silence after it }.

const SoundTable := preload("res://scripts/audio/sound_table.gd")

const MODES: Array[StringName] = [&"menu", &"calm", &"settled", &"tense", &"dark"]
const MODE_SILENT: StringName = &"silent"

## Scale degrees (see SoundTable.note_hz) each mode draws from; -1 is the flat second.
const POOLS := {
	&"menu": [0, 3, 4, 7, 8, 11],
	&"calm": [0, 1, 3, 4, 5, 7, 8, 10, 11],
	&"settled": [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11],
	&"tense": [0, 1, 2, 3, 4, 5, 6, 7],
	&"dark": [0, -1, 2, 3, 4, 7],
}
## Degrees a phrase may come to rest on: the tonic and the fifth.
const REST_DEGREES: Array[int] = [0, 4, 7, 11]
## Seconds per beat.
const BEATS := {&"menu": 0.8, &"calm": 0.62, &"settled": 0.56, &"tense": 0.32, &"dark": 1.2}
## [shortest, longest] silence after a phrase, seconds.
const GAPS := {
	&"menu": [7.0, 12.0], &"calm": [6.0, 11.0], &"settled": [5.0, 9.0], &"tense": [3.0, 6.0], &"dark": [4.0, 8.0],
}
## Eight-step drum figure of the tense mode: D = deep stroke, t = rim stroke, . = rest.
const TENSE_FIGURE := "D.t.DDt."

const DRUM_DUM: StringName = &"drum_dum"
const DRUM_TEK: StringName = &"drum_tek"
const DRUM_SOFT: StringName = &"drum_soft"

var _rng := RandomNumberGenerator.new()
var _position := 0          ## index into the current pool (the melody walks from here)
var _last_mode: StringName = &""
var _lyre_ids: Array[StringName] = []
var phrases_written := 0


func _init(seed_value: int = 0) -> void:
	_rng.seed = seed_value
	for degree in SoundTable.LYRE_NOTES:
		_lyre_ids.append(SoundTable.lyre_id(degree))


## Which mode fits the game right now. `context` keys (all optional): in_menu: bool,
## act: int 1..4, tension: bool (drought, raid warning or battle), deluge: bool, ended: bool.
static func mode_for(context: Dictionary) -> StringName:
	if bool(context.get("in_menu", false)):
		return &"menu"
	if bool(context.get("ended", false)):
		return MODE_SILENT
	var act := int(context.get("act", 1))
	if bool(context.get("deluge", false)) or act >= 4:
		return &"dark"
	if bool(context.get("tension", false)) or act == 3:
		return &"tense"
	if act == 2:
		return &"settled"
	return &"calm"


## Level (0..1) of the looping drone bed under a mode.
static func drone_level(mode: StringName) -> float:
	match mode:
		&"dark": return 1.0
		&"tense": return 0.25
	return 0.0


## Writes the next phrase. `thin` (the game is paused) drops the drum and shortens the
## melody; `speed` (1, 2 or 4) shortens the silences a little.
func next_phrase(mode: StringName, thin: bool = false, speed: int = 1) -> Dictionary:
	if not POOLS.has(mode):
		return {"events": [], "length": 0.0, "gap": 4.0}
	phrases_written += 1
	var pool: Array = POOLS[mode]
	if mode != _last_mode:
		_last_mode = mode
		_position = _rng.randi_range(0, pool.size() - 1)
	_position = clampi(_position, 0, pool.size() - 1)
	var beat: float = BEATS[mode]
	var events: Array[Dictionary] = []
	var length := 0.0
	match mode:
		&"menu":
			length = _menu(events, pool, beat)
		&"calm":
			length = _melody(events, pool, beat, _rng.randi_range(3, 6), 0.0, 0.25, thin)
		&"settled":
			length = _melody(events, pool, beat, _rng.randi_range(4, 7), 0.3, 0.6, thin)
		&"tense":
			length = _tense(events, pool, beat, thin)
		&"dark":
			length = _dark(events, pool, beat, thin)
	if thin:
		events = _thinned(events)
	events.sort_custom(_by_time)
	var range_s: Array = GAPS[mode]
	var gap := _rng.randf_range(float(range_s[0]), float(range_s[1]))
	if thin:
		gap *= 1.8
	elif speed >= 4:
		gap *= 0.8
	elif speed >= 2:
		gap *= 0.9
	return {"events": events, "length": length, "gap": gap}


# --- Phrase shapes -------------------------------------------------------------------------

## A walking melody of `notes` notes; `dyad_chance` adds a fifth above some notes,
## `drum_chance` opens the phrase with a soft drum (and sometimes repeats it half-way).
func _melody(events: Array[Dictionary], pool: Array, beat: float, notes: int, dyad_chance: float, drum_chance: float, thin: bool) -> float:
	var t := 0.0
	var with_drum := not thin and _rng.randf() < drum_chance
	if with_drum:
		_add(events, 0.0, DRUM_SOFT, 0.55)
	for i in notes:
		var last := i == notes - 1
		if last:
			_settle(pool)
		elif i > 0:
			_walk(pool)
		var degree: int = pool[_position]
		var gain := _rng.randf_range(0.55, 0.85)
		_add(events, t + _rng.randf_range(0.0, 0.02), _lyre(degree), gain)
		if not last and degree >= 0 and degree + 4 < SoundTable.LYRE_NOTES and _rng.randf() < dyad_chance:
			_add(events, t + 0.03, _lyre(degree + 4), gain * 0.6)
		var beats: float = [1.0, 1.0, 1.5, 2.0][_rng.randi_range(0, 3)]
		if with_drum and i == notes / 2 and _rng.randf() < 0.5:
			_add(events, t, DRUM_SOFT, 0.4)
		t += beat * beats
	return t + 1.0


## Menu: either a slow spread chord (tonic, fifth, octave) or three or four open notes.
func _menu(events: Array[Dictionary], pool: Array, beat: float) -> float:
	if _rng.randf() < 0.5:
		var chord: Array[int] = [0, 4, 7]
		if _rng.randf() >= 0.6:
			chord[2] = 8
		for i in chord.size():
			_add(events, 0.24 * i, _lyre(chord[i]), 0.6 + 0.05 * i)
		_position = pool.find(chord[chord.size() - 1])
		return 0.24 * chord.size() + 2.0
	return _melody(events, pool, beat, _rng.randi_range(3, 4), 0.0, 0.0, true)


## Two or three bars of the drum figure with a low lyre fragment on some of its steps.
func _tense(events: Array[Dictionary], pool: Array, beat: float, thin: bool) -> float:
	var bars := _rng.randi_range(2, 3)
	var steps := TENSE_FIGURE.length()
	if not thin:
		for bar in bars:
			for step in steps:
				var t := (bar * steps + step) * beat
				var accent := 1.0 if step == 0 else 0.8
				match TENSE_FIGURE[step]:
					"D":
						_add(events, t, DRUM_DUM, 0.7 * accent)
					"t":
						_add(events, t, DRUM_TEK, 0.5)
	var notes := _rng.randi_range(3, 5)
	var step_at := _rng.randi_range(0, 2)
	for i in notes:
		var last := i == notes - 1
		if last:
			_settle(pool)
		elif i > 0:
			_walk(pool)
		_add(events, step_at * beat + _rng.randf_range(0.0, 0.012), _lyre(pool[_position]), _rng.randf_range(0.55, 0.8))
		step_at += _rng.randi_range(2, 4)
		if step_at >= bars * steps:
			break
	return bars * steps * beat + 0.8


## A few slow low notes; most phrases also carry three or four slow deep drum strokes.
func _dark(events: Array[Dictionary], pool: Array, beat: float, thin: bool) -> float:
	var t := 0.0
	var notes := _rng.randi_range(2, 4)
	if not thin and _rng.randf() < 0.6:
		for i in _rng.randi_range(3, 4):
			_add(events, i * beat * 2.0, DRUM_DUM, 0.7 if i == 0 else 0.55)
	for i in notes:
		var last := i == notes - 1
		if last:
			_position = 0
		elif i > 0:
			_walk(pool)
		_add(events, t + beat * 0.5 + _rng.randf_range(0.0, 0.03), _lyre(pool[_position]), _rng.randf_range(0.5, 0.7))
		t += beat * float(_rng.randi_range(2, 3))
	return maxf(t, beat * 6.0) + 1.0


# --- Helpers -------------------------------------------------------------------------------

## Moves the melody by a small step, mostly to a neighbouring degree of the pool.
func _walk(pool: Array) -> void:
	var roll := _rng.randf()
	var step := 1
	if roll < 0.38:
		step = -1
	elif roll < 0.76:
		step = 1
	elif roll < 0.86:
		step = -2
	elif roll < 0.96:
		step = 2
	else:
		step = 0
	var next := _position + step
	if next < 0 or next >= pool.size():
		next = _position - step
	_position = clampi(next, 0, pool.size() - 1)


## Moves the melody to the nearest resting degree (tonic or fifth) of the pool.
func _settle(pool: Array) -> void:
	var best := _position
	var best_distance := 99
	for i in pool.size():
		if REST_DEGREES.has(int(pool[i])) and absi(i - _position) < best_distance:
			best = i
			best_distance = absi(i - _position)
	_position = best


func _lyre(degree: int) -> StringName:
	if degree < 0:
		return SoundTable.lyre_id(degree)
	return _lyre_ids[clampi(degree, 0, _lyre_ids.size() - 1)]


func _add(events: Array[Dictionary], time: float, id: StringName, gain: float) -> void:
	events.append({"time": time, "id": id, "gain": gain})


## Paused game: no drum, at most three lyre notes.
func _thinned(events: Array[Dictionary]) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for event in events:
		var id: StringName = event["id"]
		if id == DRUM_DUM or id == DRUM_TEK or id == DRUM_SOFT:
			continue
		if out.size() < 3:
			out.append(event)
	return out


static func _by_time(a: Dictionary, b: Dictionary) -> bool:
	return float(a["time"]) < float(b["time"])
