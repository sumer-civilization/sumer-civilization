extends Node3D
## River traffic: a few crewed reed barges drifting down the Euphrates (north-west to
## south-east along the river tiles' course) and trade barges that come up from the gulf,
## moor beside an operational River Quay and leave again.
##
## Trade barges follow real voyages when the regional layer reports them
## (`sim.region.active_expeditions(sim)`, `expedition_departed` / `expedition_returned`;
## only records whose `route` is "water", leaving up- or downstream by their `river_side`);
## without voyages there is occasional ambient traffic. Boats float at the current water
## height (`grid.flood_level`). Purely cosmetic; never touches the sim.
##
## Owned and driven by citizen_view.gd: it calls `advance(anim_delta, real_delta)` once per
## frame, with `anim_delta` already scaled by the game speed (0 while paused).

const BasinGrid := preload("res://scripts/sim/basin_grid.gd")
const WorldSpace := preload("res://scripts/world/world_space.gd")
const VoxelLibrary := preload("res://scripts/voxel/voxel_library.gd")
const VoxelModel := preload("res://scripts/voxel/voxel_model.gd")
const TrafficLogic := preload("res://scripts/world/traffic_logic.gd")
const CitizenLogic := preload("res://scripts/world/citizen_logic.gd")

const DRIFT_SPEED := 0.5           ## tiles per second at 1x
const TRADE_SPEED := 0.85
const SLIDE_TIME := 3.5            ## seconds to warp between mid-channel and the berth
const FADE_SPAN := 2.5             ## tiles over which boats appear / vanish at the map edge
const BERTH_OUT := 1.8             ## berth distance from the quay (outside its moored barge)
const WATER_FOLLOW := 2.5
const DRAFT := WorldSpace.VOXEL_SIZE * 1.2

enum Kind { DRIFT, TRADE }
enum State { CRUISE, INBOUND, DOCKING, MOORED, UNDOCKING, OUTBOUND, DONE }


class Boat:
	extends RefCounted
	var node: MeshInstance3D
	var kind := 0
	var state := 0
	var s := 0.0                 ## arc length along the river course
	var dir := 1.0               ## +1 downstream, -1 upstream
	var speed := 0.5
	var pos := Vector2.ZERO
	var yaw := 0.0
	var size := 1.0
	var timer := 0.0
	var phase := 0.0
	var berth := Vector2.ZERO
	var berth_yaw := 0.0
	var berth_s := 0.0
	var has_berth := false
	var leaves := true           ## sails away again after mooring
	var exit_dir := 1.0
	var from_pos := Vector2.ZERO
	var from_yaw := 0.0


## Number of barges drifting with the current.
var drifters := 3
## Most trade barges under way at once.
var max_traders := 3
## Seconds (game-speed scaled) between ambient trade arrivals; x and y are min and max.
var ambient_interval := Vector2(16.0, 34.0)

var sim
var _boats: Array[Boat] = []
var _course := PackedVector2Array()
var _lengths := PackedFloat32Array()
var _total := 0.0
var _course_dirty := true
var _water_y := 0.0
var _time := 0.0
var _ambient_timer := 6.0
var _known: Dictionary = {}          ## expedition id -> true
var _signal_day := -1
var _spawned := 0


func setup(p_sim) -> void:
	_unbind()
	sim = p_sim
	if sim == null:
		return
	sim.grid.changed.connect(_on_grid_changed)
	if sim.has_signal(&"day_advanced"):
		sim.day_advanced.connect(_on_day)
	var region = sim.get(&"region")
	if region != null:
		if region.has_signal(&"expedition_departed"):
			region.expedition_departed.connect(_on_departed)
		if region.has_signal(&"expedition_returned"):
			region.expedition_returned.connect(_on_returned)
	for expedition in _expeditions():
		if _by_water(expedition):
			_known[_id_of(expedition)] = true
	_water_y = WorldSpace.water_y(sim.grid.flood_level)
	_course_dirty = true
	_ensure_course()


func _unbind() -> void:
	if sim != null:
		if sim.grid.changed.is_connected(_on_grid_changed):
			sim.grid.changed.disconnect(_on_grid_changed)
		if sim.has_signal(&"day_advanced") and sim.day_advanced.is_connected(_on_day):
			sim.day_advanced.disconnect(_on_day)
		var region = sim.get(&"region")
		if region != null:
			if region.has_signal(&"expedition_departed") and region.expedition_departed.is_connected(_on_departed):
				region.expedition_departed.disconnect(_on_departed)
			if region.has_signal(&"expedition_returned") and region.expedition_returned.is_connected(_on_returned):
				region.expedition_returned.disconnect(_on_returned)
	for boat in _boats:
		boat.node.queue_free()
	_boats.clear()
	_known.clear()
	sim = null


## Boats currently on the water.
func boat_count() -> int:
	return _boats.size()


## Trade barges currently under way or moored.
func trader_count() -> int:
	var n := 0
	for boat in _boats:
		if boat.kind == Kind.TRADE:
			n += 1
	return n


## The river course the boats follow (tile space, upstream end first).
func course() -> PackedVector2Array:
	_ensure_course()
	return _course


## World position of boat `index` (for tests and the demo camera).
func boat_position(index: int) -> Vector3:
	return _boats[index].node.position if index >= 0 and index < _boats.size() else Vector3.ZERO


## Sends a trade barge to (arriving = true) or away from a quay. `quay_id` 0 picks an
## operational quay; returns false when there is none or the river is too busy.
func dispatch_trader(arriving: bool, quay_id: int = 0, downstream: bool = true, leaves: bool = true) -> bool:
	_ensure_course()
	if sim == null or _course.size() < 2 or trader_count() >= max_traders:
		return false
	var quay = _pick_quay(quay_id)
	if quay == null:
		return false
	var rect: Rect2i = CitizenLogic.rect_of(quay)
	var spot := TrafficLogic.berth(sim.grid, rect, quay.rot, BERTH_OUT)
	var boat := _new_boat(Kind.TRADE, 2 + (_spawned % 2))
	boat.speed = TRADE_SPEED
	boat.exit_dir = 1.0 if downstream else -1.0
	boat.leaves = leaves
	var c := Vector2(rect.position) + Vector2(rect.size) * 0.5
	boat.berth_s = TrafficLogic.nearest_s(_course, _lengths, c)
	boat.has_berth = spot != TrafficLogic.NO_BERTH and sim.grid.is_river(clampi(int(spot.x), 0, BasinGrid.SIZE - 1), clampi(int(spot.z), 0, BasinGrid.SIZE - 1))
	if boat.has_berth:
		boat.berth = Vector2(spot.x, spot.z)
		boat.berth_yaw = spot.y
	if arriving:
		boat.state = State.INBOUND
		boat.s = _total if downstream else 0.0
		boat.dir = -1.0 if downstream else 1.0
		_follow_course(boat, 0.0, true)
	else:
		boat.state = State.MOORED
		boat.timer = 2.5
		boat.size = 0.0
		boat.s = boat.berth_s
		boat.pos = boat.berth if boat.has_berth else TrafficLogic.point_at(_course, _lengths, boat.s)
		boat.yaw = boat.berth_yaw if boat.has_berth else 0.0
	_apply(boat)
	return true


## Advances every boat. `anim_delta` is game-speed scaled (0 while paused).
func advance(anim_delta: float, real_delta: float) -> void:
	if sim == null:
		return
	var target := WorldSpace.water_y(sim.grid.flood_level)
	_water_y = lerpf(_water_y, target, 1.0 - exp(-WATER_FOLLOW * real_delta))
	_ensure_course()
	if _course.size() < 2:
		return
	if anim_delta <= 0.0:
		# paused: keep the boats on the (possibly still settling) water surface
		for boat in _boats:
			boat.node.position.y = _water_y - DRAFT + sin(_time * 1.1 + boat.phase) * 0.012
		return
	_time += anim_delta
	_ambient_timer -= anim_delta
	if _ambient_timer <= 0.0:
		var r := VoxelModel.rand3(_spawned, 3, 1, 5501)
		_ambient_timer = lerpf(ambient_interval.x, ambient_interval.y, r) * (2.0 if not _known.is_empty() else 1.0)
		dispatch_trader(true, 0, true, true)
	var finished := false
	for boat in _boats:
		_step(boat, anim_delta)
		_apply(boat)
		if boat.state == State.DONE:
			finished = true
	if finished:
		for i in range(_boats.size() - 1, -1, -1):
			if _boats[i].state == State.DONE:
				_boats[i].node.queue_free()
				_boats.remove_at(i)


func _step(boat: Boat, dt: float) -> void:
	match boat.state:
		State.CRUISE:
			_follow_course(boat, dt, false)
			if boat.s >= _total:
				boat.s = 0.0
				_follow_course(boat, 0.0, true)
			boat.size = _edge_fade(boat.s)
		State.INBOUND:
			_follow_course(boat, dt, false)
			boat.size = _edge_fade(boat.s)
			if (boat.dir < 0.0 and boat.s <= boat.berth_s) or (boat.dir > 0.0 and boat.s >= boat.berth_s):
				boat.s = boat.berth_s
				_begin_slide(boat, State.DOCKING)
		State.DOCKING:
			boat.timer += dt
			var t := smoothstep(0.0, 1.0, boat.timer / SLIDE_TIME)
			if boat.has_berth:
				boat.pos = boat.from_pos.lerp(boat.berth, t)
				boat.yaw = lerp_angle(boat.from_yaw, _nearest_axis(boat.berth_yaw, boat.from_yaw), t)
			if boat.timer >= SLIDE_TIME:
				boat.state = State.MOORED
				boat.timer = 7.0 + boat.phase
		State.MOORED:
			boat.timer -= dt
			boat.size = minf(1.0, boat.size + dt * 2.5)
			if boat.timer <= 0.0:
				if boat.leaves:
					boat.dir = boat.exit_dir
					_begin_slide(boat, State.UNDOCKING)
				else:
					boat.state = State.OUTBOUND
					boat.speed = 0.0
					boat.timer = -1.0
		State.UNDOCKING:
			boat.timer += dt
			var t := smoothstep(0.0, 1.0, boat.timer / SLIDE_TIME)
			var mid := TrafficLogic.point_at(_course, _lengths, boat.s)
			if boat.has_berth:
				boat.pos = boat.from_pos.lerp(mid, t)
			boat.yaw = lerp_angle(boat.from_yaw, _course_yaw(boat.s, boat.dir), t)
			if boat.timer >= SLIDE_TIME:
				boat.state = State.OUTBOUND
		State.OUTBOUND:
			if boat.speed <= 0.0:
				# unloaded and done: fade out at the berth
				boat.size = maxf(0.0, boat.size - dt * 1.5)
				if boat.size <= 0.0:
					boat.state = State.DONE
				return
			_follow_course(boat, dt, false)
			boat.size = _edge_fade(boat.s)
			if boat.s <= 0.0 or boat.s >= _total:
				boat.state = State.DONE


func _begin_slide(boat: Boat, state: int) -> void:
	boat.state = state
	boat.timer = 0.0
	boat.from_pos = boat.pos
	boat.from_yaw = boat.yaw


## The berth axis (yaw or yaw + PI) closest to the boat's current heading.
func _nearest_axis(axis_yaw: float, current: float) -> float:
	return axis_yaw if absf(angle_difference(current, axis_yaw)) <= PI * 0.5 else axis_yaw + PI


func _follow_course(boat: Boat, dt: float, snap: bool) -> void:
	boat.s = clampf(boat.s + boat.dir * boat.speed * dt, 0.0, _total)
	boat.pos = TrafficLogic.point_at(_course, _lengths, boat.s)
	var want := _course_yaw(boat.s, boat.dir)
	boat.yaw = want if snap else lerp_angle(boat.yaw, want, minf(1.0, dt * 2.5))


## Yaw that points a barge model (bow at -X) along the course at `s`.
func _course_yaw(s: float, dir: float) -> float:
	var a := TrafficLogic.point_at(_course, _lengths, maxf(s - 0.6, 0.0))
	var b := TrafficLogic.point_at(_course, _lengths, minf(s + 0.6, _total))
	var tangent := (b - a) * dir
	if tangent.length_squared() < 0.000001:
		return 0.0
	return atan2(tangent.y, -tangent.x)


func _edge_fade(s: float) -> float:
	return clampf(minf(s, _total - s) / FADE_SPAN, 0.0, 1.0)


func _apply(boat: Boat) -> void:
	var node := boat.node
	var bob := sin(_time * 1.1 + boat.phase) * 0.012
	node.position = Vector3(boat.pos.x, _water_y - DRAFT + bob, boat.pos.y)
	node.rotation = Vector3(0.0, boat.yaw, sin(_time * 0.8 + boat.phase) * 0.018)
	var size := maxf(boat.size, 0.001)
	node.scale = Vector3(size, size, size)
	node.visible = boat.size > 0.01


func _new_boat(kind: int, variant: int) -> Boat:
	var boat := Boat.new()
	boat.kind = kind
	boat.node = MeshInstance3D.new()
	boat.node.name = "%s%d" % ["Drifter" if kind == Kind.DRIFT else "Trader", _spawned]
	boat.node.mesh = VoxelLibrary.mesh(&"barge", 1, variant)
	boat.phase = VoxelModel.rand3(_spawned, 1, kind, 5501) * 6.0
	add_child(boat.node)
	_boats.append(boat)
	_spawned += 1
	return boat


func _ensure_course() -> void:
	if not _course_dirty or sim == null:
		return
	_course_dirty = false
	var fresh := TrafficLogic.river_course(sim.grid)
	if fresh == _course and not _boats.is_empty():
		return
	_course = fresh
	_lengths = TrafficLogic.arc_lengths(_course)
	_total = _lengths[_lengths.size() - 1] if not _lengths.is_empty() else 0.0
	# (re)seed the drifters along the new course; traders in flight are dropped
	for boat in _boats:
		boat.node.queue_free()
	_boats.clear()
	if _course.size() < 2 or _total < 6.0:
		return
	for k in drifters:
		var boat := _new_boat(Kind.DRIFT, 2 + (k % 2))
		boat.state = State.CRUISE
		boat.speed = DRIFT_SPEED * (0.85 + 0.3 * VoxelModel.rand3(k, 2, 0, 5501))
		boat.s = _total * (float(k) + 0.25 + 0.5 * VoxelModel.rand3(k, 4, 0, 5501)) / float(drifters)
		_follow_course(boat, 0.0, true)
		boat.size = _edge_fade(boat.s)
		_apply(boat)


func _pick_quay(quay_id: int):
	if quay_id != 0:
		var named = sim.buildings.get(quay_id)
		return named if named != null and named.type == &"quay" else null
	var quays: Array = []
	for b in sim.buildings.values():
		if b.type == &"quay" and b.is_operational():
			quays.append(b)
	if quays.is_empty():
		return null
	quays.sort_custom(func(a, b): return a.id < b.id)
	return quays[_spawned % quays.size()]


# --- Voyages -------------------------------------------------------------------------------

func _expeditions() -> Array:
	if sim == null:
		return []
	var region = sim.get(&"region")
	if region == null or not region.has_method(&"active_expeditions"):
		return []
	var list = region.active_expeditions(sim)
	return list if list is Array else []


static func _id_of(expedition) -> int:
	if expedition is Dictionary:
		return int(expedition.get("id", expedition.get("expedition_id", 0)))
	return 0


func _today() -> int:
	var day = sim.get(&"day")
	return int(day) if day != null else 0


## Only voyages by water put a barge on the river; overland caravans and envoys (route
## "land" / "envoy") are not shown here. Records without a route count as voyages.
static func _by_water(expedition) -> bool:
	if expedition is Dictionary:
		return String(expedition.get("route", "water")) == "water"
	return false


func _on_departed(expedition) -> void:
	if not _by_water(expedition):
		return
	_signal_day = _today()
	var id := _id_of(expedition)
	if id != 0:
		_known[id] = true
	dispatch_trader(false, 0, _goes_downstream(expedition))


func _on_returned(report) -> void:
	if not _by_water(report):
		return
	_signal_day = _today()
	var id := _id_of(report)
	if id != 0:
		_known.erase(id)
	dispatch_trader(true, 0, _goes_downstream(report), false)


static func _goes_downstream(expedition) -> bool:
	if expedition is Dictionary:
		return String(expedition.get("river_side", "downstream")) != "upstream"
	return true


## Daily: notice voyages that began or ended without a signal.
func _on_day(_day: int) -> void:
	var seen := {}
	var started: Array = []
	for expedition in _expeditions():
		var id := _id_of(expedition)
		if id == 0 or not _by_water(expedition):
			continue
		seen[id] = true
		if not _known.has(id):
			started.append(expedition)
	var quiet := _signal_day != _today()
	for id in _known.keys():
		if not seen.has(id):
			_known.erase(id)
			if quiet:
				dispatch_trader(true, 0, true, false)
	for expedition in started:
		_known[_id_of(expedition)] = true
		if quiet:
			dispatch_trader(false, 0, _goes_downstream(expedition))


func _on_grid_changed(kind: StringName) -> void:
	if kind == &"terrain":
		_course_dirty = true
