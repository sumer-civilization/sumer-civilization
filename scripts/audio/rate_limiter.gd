extends RefCounted
## Keeps one-shots from machine-gunning: each sound id has a minimum gap between plays, and
## no more than `burst_limit` sounds of any kind may start within `burst_window_ms`. Time is
## passed in (milliseconds), so the logic is testable without a clock; the director feeds it
## real time, which is what matters to the ear whatever the game speed.

var burst_limit := 4
var burst_window_ms := 120

var _last: Dictionary = {}                 ## id -> msec of the last accepted play
var _recent := PackedInt64Array()          ## start times of the last `burst_limit` plays
var _recent_next := 0
var accepted := 0
var rejected := 0


func _init(p_burst_limit: int = 4, p_burst_window_ms: int = 120) -> void:
	burst_limit = maxi(1, p_burst_limit)
	burst_window_ms = p_burst_window_ms
	_recent.resize(burst_limit)
	_recent.fill(-1000000000)


## True (and the play is recorded) when `id` may start at `now_ms`: at least `gap_seconds`
## since its last accepted play and the burst limit is not exhausted.
func allow(id: StringName, now_ms: int, gap_seconds: float) -> bool:
	var last: int = _last.get(id, -1000000000)
	if now_ms - last < int(gap_seconds * 1000.0):
		rejected += 1
		return false
	# The oldest of the last `burst_limit` plays must have left the window.
	if now_ms - _recent[_recent_next] < burst_window_ms:
		rejected += 1
		return false
	_last[id] = now_ms
	_recent[_recent_next] = now_ms
	_recent_next = (_recent_next + 1) % burst_limit
	accepted += 1
	return true


## Seconds until `id` may play again (0 when it may play now); ignores the burst limit.
func wait_for(id: StringName, now_ms: int, gap_seconds: float) -> float:
	var last: int = _last.get(id, -1000000000)
	return maxf(0.0, gap_seconds - float(now_ms - last) / 1000.0)


func reset() -> void:
	_last.clear()
	_recent.fill(-1000000000)
	_recent_next = 0
