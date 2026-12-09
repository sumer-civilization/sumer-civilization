extends Node
## Fixed-step simulation clock (autoload "SimClock").
## Real time is converted into deterministic ticks; rendering is never blocked by it.
## 4 ticks/sec at 1x, 3 ticks per in-game day, 360 days per year -> 4.5 min per year at 1x.

signal tick(tick_index: int)
signal day_elapsed
signal speed_changed(speed: int)
signal paused_changed(paused: bool)

const TICKS_PER_SECOND := 4.0
const TICKS_PER_DAY := 3
const SPEEDS: Array[int] = [1, 2, 4]
const MAX_TICKS_PER_FRAME := 12

var speed: int = 1
var paused: bool = true
var tick_index: int = 0

var _accumulator := 0.0


func _process(delta: float) -> void:
	if paused:
		return
	_accumulator += delta * TICKS_PER_SECOND * speed
	var budget := MAX_TICKS_PER_FRAME
	while _accumulator >= 1.0 and budget > 0:
		_accumulator -= 1.0
		budget -= 1
		_advance_tick()
	if budget == 0:
		_accumulator = 0.0


func _advance_tick() -> void:
	tick_index += 1
	tick.emit(tick_index)
	if tick_index % TICKS_PER_DAY == 0:
		day_elapsed.emit()


func set_speed(new_speed: int) -> void:
	if not SPEEDS.has(new_speed):
		return
	if speed != new_speed:
		speed = new_speed
		speed_changed.emit(speed)
	set_paused(false)


func set_paused(value: bool) -> void:
	if paused == value:
		return
	paused = value
	paused_changed.emit(paused)


func toggle_paused() -> void:
	set_paused(not paused)


## Fraction (0..1) of the current day that has elapsed; for smooth visual interpolation.
func day_fraction() -> float:
	return (float(tick_index % TICKS_PER_DAY) + clampf(_accumulator, 0.0, 1.0)) / TICKS_PER_DAY


func reset() -> void:
	tick_index = 0
	_accumulator = 0.0
	set_paused(true)
