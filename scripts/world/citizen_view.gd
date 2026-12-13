extends Node3D
## The living city (GDD 2.2 "Living Micro-Citizens"): a few hundred chunky voxel villagers
## walking between the real buildings, plus the garrison on the walls and the river traffic.
##
## * One MultiMesh for every villager (all body variants and carried items live in one mesh,
##   see scripts/voxel/citizen_mesh.gd). An instance stores a *segment* (from, to, start
##   time, duration); citizen_walk.gdshader moves, turns and animates the figure, so the
##   per-frame GDScript pass only compares 400 end times and rewrites the handful of
##   instances whose segment just ended. No per-frame allocations.
## * Count follows `sim.population`; roles follow the sim's workforce: farmers between houses
##   and terraces with sheaves, brick haulers from kilns to building sites, reed carriers,
##   water carriers along the canals, builders on construction sites, scribes at the edubba,
##   revellers on the brewery plaza, idlers and children around the houses. Strikes gather
##   the workers in knots at the plaza / ziggurat, famine empties and slows the streets, a
##   flood sends everyone to the ziggurat, the Great Barge or the highest dry ground.
## * Movement is cosmetic (no softlocks): walks follow tile paths over the terraces, round
##   buildings and through the gates (scripts/world/citizen_logic.gd, an AStarGrid2D rebuilt
##   with the town); where no dry route exists a villager slips indoors and reappears at
##   the destination.
## * Animation time is scaled by `SimClock.speed` and frozen while the sim is paused.
##
## Only reads the sim. Bind with `setup(sim)`.

const BasinGrid := preload("res://scripts/sim/basin_grid.gd")
const WorldSpace := preload("res://scripts/world/world_space.gd")
const VoxelLibrary := preload("res://scripts/voxel/voxel_library.gd")
const VoxelModel := preload("res://scripts/voxel/voxel_model.gd")
const CitizenMesh := preload("res://scripts/voxel/citizen_mesh.gd")
const Citizens := preload("res://scripts/voxel/models/citizens.gd")
const Logic := preload("res://scripts/world/citizen_logic.gd")
const TrafficView := preload("res://scripts/world/traffic_view.gd")

## Waypoints kept per agent for its current walk.
const MAX_WAYPOINTS := 48
const STRIDE := CitizenMesh.STRIDE
## Frame deltas above this are clamped (hitches, software rendering).
const MAX_DELTA := 0.25
## Planning new walks stops for the frame once this much time went into the update.
const PLAN_BUDGET_USEC := 700
## Seconds between rebuilds of the role assignment (bursts of sim changes are coalesced).
const REBUILD_COOLDOWN := 0.4
## Animation time is rebased when it passes this, to keep float precision.
const REBASE_AT := 2048.0
const STARVING_PACE := 0.55
const STARVING_INDOORS := 50      ## percent of errands replaced by staying home
const UNREST_KNOTS := 90.0        ## unrest at which the streets fill with knots anyway
const FLOOD_ALARM := 0.05         ## flood_level above which everyone seeks high ground
const LIFT := 0.012
const GUARD_SCALE := 0.78

enum { ST_DWELL, ST_WALK }

## Infantry units shown as spearmen, with their tunic tints.
const GARRISON_UNITS := {
	&"levy": CitizenMesh.TINT_OCHRE, &"phalanx": CitizenMesh.TINT_RED,
	&"archer": CitizenMesh.TINT_GREEN, &"sapper": CitizenMesh.TINT_GREY,
	&"retinue": CitizenMesh.TINT_LAPIS,
}

## Most villagers ever shown (set before `setup`, or call `set_max_citizens`).
var max_citizens := 400
## Most spearmen shown on gates and walls.
var max_garrison := 40
## Share of the soldiers under arms that stand guard in view.
var garrison_share := 0.5
## Set >= 0 to drive the animation at this speed instead of SimClock (demos, tests).
var time_scale_override := -1.0

var sim
var traffic: TrafficView
## Microseconds the last / average frame update took (agents, garrison, traffic).
var last_update_usec := 0
var avg_update_usec := 0.0
## Microseconds the last role / garrison rebuild took (coalesced, not every frame).
var last_rebuild_usec := 0
## Walks planned and rebuilds done since setup (profiling).
var plans_total := 0
var rebuilds_total := 0

var _town: Logic.Town
var _leg := Logic.Leg.new()
var _route := Logic.Route.new()
var _clock: Node
var _material: ShaderMaterial
var _node: MultiMeshInstance3D
var _mm: MultiMesh
var _buf := PackedFloat32Array()
var _dirty := false
var _count := 0
var _cap := 0
var _time := 0.0
var _mood := 0
var _mood_epoch := 0
var _pace := 1.0
var _rebuild_pending := false
var _check_pending := false
var _cooldown := 0.0
var _signature := -1
var _flood_timer := 0.0
var _flood_dirty := false
var _frame_start := 0
var _frame_plans := 0
var _plan_budget := PLAN_BUDGET_USEC

# per agent
var _role := PackedByteArray()
var _work := PackedInt32Array()
var _home := PackedInt32Array()
var _phase := PackedInt32Array()
var _trip := PackedInt32Array()
var _seed := PackedInt32Array()
var _state := PackedByteArray()
var _epoch := PackedInt32Array()
var _wp_i := PackedByteArray()
var _wp_n := PackedByteArray()
var _tele := PackedByteArray()
var _hidden := PackedByteArray()
var _carry := PackedByteArray()
var _variant := PackedByteArray()
var _tint := PackedByteArray()
var _pose := PackedByteArray()
var _hide := PackedByteArray()
var _scale := PackedFloat32Array()
var _speed := PackedFloat32Array()
var _walk_speed := PackedFloat32Array()
var _dwell := PackedFloat32Array()
var _face := PackedFloat32Array()
var _yaw := PackedFloat32Array()
var _stride := PackedFloat32Array()
var _end := PackedFloat32Array()
var _pos := PackedVector3Array()
var _wps := PackedVector3Array()

# garrison
var _guard_node: MultiMeshInstance3D
var _guard_mm: MultiMesh
var _guards := 0
var _roster_key := ""
var _carts: Array[MeshInstance3D] = []


# --- Public API ----------------------------------------------------------------------------

## Binds to a GameSim (or anything exposing the same `buildings`, `grid`, `population` and
## signals). Safe to call again with a new sim (new campaign, loaded save).
func setup(p_sim) -> void:
	_unbind()
	sim = p_sim
	_ensure_nodes()
	traffic.setup(sim)
	if sim == null:
		_set_count(0)
		return
	for name: StringName in [&"building_added", &"building_removed"]:
		if sim.has_signal(name):
			sim.connect(name, _on_building_event)
	if sim.has_signal(&"building_changed"):
		sim.building_changed.connect(_on_building_changed)
	if sim.has_signal(&"workforce_changed"):
		sim.workforce_changed.connect(_on_workforce_changed)
	if sim.has_signal(&"population_changed"):
		sim.population_changed.connect(_on_population_changed)
	if sim.has_signal(&"day_advanced"):
		sim.day_advanced.connect(_on_day)
	sim.grid.changed.connect(_on_grid_changed)
	var military = sim.get(&"military")
	if military != null and military.has_signal(&"roster_changed"):
		military.roster_changed.connect(_on_roster_changed)
	_time = 0.0
	_count = 0
	_mood = _read_mood()
	_pace = STARVING_PACE if (_mood & Logic.MOOD_STARVING) != 0 else 1.0
	_material.set_shader_parameter(&"sim_time", _time)
	_rebuild()


## Changes the cap on visible villagers.
func set_max_citizens(value: int) -> void:
	max_citizens = maxi(value, 0)
	if sim != null:
		_rebuild()


## Villagers currently shown.
func citizen_count() -> int:
	return _count


## Spearmen currently standing guard.
func garrison_count() -> int:
	return _guards


## Role name -> number of villagers assigned to it (before mood overrides).
func role_counts() -> Dictionary:
	return Logic.role_counts(_role, _count)


## Current world position of villager `index` (evaluated like the shader does).
func agent_position(index: int) -> Vector3:
	var o := index * STRIDE
	var a := Vector3(_buf[o + 3], _buf[o + 7], _buf[o + 11])
	var d := Vector3(_buf[o], _buf[o + 4], _buf[o + 8])
	var u := clampf((_time - _buf[o + 1]) / maxf(_buf[o + 5], 0.0001), 0.0, 1.0)
	var uy := smoothstep(0.0, 0.55, u) if d.y > 0.0 else smoothstep(0.45, 1.0, u)
	return a + Vector3(d.x * u, d.y * uy, d.z * u)


## True while villager `index` is drawn (not indoors).
func agent_visible(index: int) -> bool:
	return _hidden[index] == 0


## Role the villager currently plays, mood overrides included (Logic.Role).
func agent_role(index: int) -> int:
	return Logic.effective_role(_role[index], _mood, _seed[index])


## Animation clock in seconds (advances with the game speed, frozen while paused).
func animation_time() -> float:
	return _time


## MOOD_* flags currently in effect (Logic.MOOD_STRIKE / MOOD_STARVING / MOOD_DELUGE).
func mood() -> int:
	return _mood


## Advances the animation by `seconds` at once (tests, demos, warm-up before a screenshot).
func fast_forward(seconds: float, step: float = 0.2) -> void:
	var left := seconds
	_plan_budget = 1 << 40
	while left > 0.0:
		var dt := minf(step, left)
		left -= dt
		_advance_time(dt, dt)
	_plan_budget = PLAN_BUDGET_USEC
	if _dirty:
		_upload()


# --- Frame loop ----------------------------------------------------------------------------

func _ready() -> void:
	_clock = get_node_or_null(^"/root/SimClock")


func _process(delta: float) -> void:
	if sim == null:
		return
	_frame_start = Time.get_ticks_usec()
	var speed := _clock_speed()
	var dt := minf(delta, MAX_DELTA) * speed
	_cooldown -= delta
	if (_rebuild_pending or _check_pending) and _cooldown <= 0.0:
		_run_pending()
		_frame_start = Time.get_ticks_usec()
	if _flood_dirty:
		_flood_timer -= delta
		if _flood_timer <= 0.0:
			_flood_dirty = false
			_flood_timer = 1.0
			if _town != null:
				Logic.refresh_refuge(_town, sim.grid)
	_advance_time(dt, delta)
	if _dirty:
		_upload()
	last_update_usec = Time.get_ticks_usec() - _frame_start
	avg_update_usec = lerpf(avg_update_usec, float(last_update_usec), 0.05)


func _clock_speed() -> float:
	if time_scale_override >= 0.0:
		return time_scale_override
	if _clock == null:
		return 1.0
	return 0.0 if _clock.paused else float(_clock.speed)


func _advance_time(dt: float, real_delta: float) -> void:
	traffic.advance(dt, real_delta)
	if dt <= 0.0:
		return
	_time += dt * _pace
	if _time > REBASE_AT:
		_rebase()
	_material.set_shader_parameter(&"sim_time", _time)
	_frame_plans = 0
	var now := _time
	for i in _count:
		if _end[i] <= now:
			_advance(i)


func _upload() -> void:
	_dirty = false
	if _cap > 0:
		_mm.buffer = _buf


## Keeps the animation clock small: shifts every stored time back.
func _rebase() -> void:
	var shift := REBASE_AT * 0.5
	_time -= shift
	for i in _cap:
		_end[i] -= shift
		_buf[i * STRIDE + 1] -= shift
	_dirty = true


# --- Agents --------------------------------------------------------------------------------

## The segment of agent `i` ended: next waypoint, start dwelling, or plan the next errand.
func _advance(i: int) -> void:
	if _state[i] == ST_WALK:
		if _epoch[i] != _mood_epoch and _tele[i] == 0:
			# the city's mood changed mid-walk: drop the errand where we stand
			_end[i] = _time
			_plan(i)
		elif _wp_i[i] < _wp_n[i]:
			_next_segment(i, _end[i])
		else:
			_begin_dwell(i, _end[i])
	else:
		_plan(i)


func _next_segment(i: int, t0: float) -> void:
	var base := i * MAX_WAYPOINTS
	var k := _wp_i[i]
	var a := _pos[i]
	var flags := 0.0
	if _tele[i] != 0:
		a = _wps[base + k]
		k += 1
		_tele[i] = 0
		flags = CitizenMesh.FLAG_FADE_IN
	elif _hidden[i] != 0:
		flags = CitizenMesh.FLAG_FADE_IN
	_hidden[i] = 0
	var b := _wps[base + k]
	var d := b - a
	var run := sqrt(d.x * d.x + d.z * d.z)
	if run > 0.01:
		_yaw[i] = atan2(d.x, d.z)
	var duration := maxf(run / _walk_speed[i], 0.16 if absf(d.y) > 0.01 else 0.02)
	CitizenMesh.write_segment(_buf, i, a, d, t0, duration, _scale[i], _yaw[i], flags, _stride[i], _carry[i], _variant[i], CitizenMesh.Pose.NORMAL, _tint[i])
	_pos[i] = b
	_end[i] = t0 + duration
	_wp_i[i] = k + 1
	_dirty = true


func _begin_dwell(i: int, t0: float) -> void:
	var flags := CitizenMesh.FLAG_VANISH if _hide[i] != 0 else 0.0
	_hidden[i] = _hide[i]
	_state[i] = ST_DWELL
	CitizenMesh.write_segment(_buf, i, _pos[i], Vector3.ZERO, t0, 1.0, _scale[i], _face[i], flags, _stride[i], _carry[i], _variant[i], _pose[i], _tint[i])
	_end[i] = t0 + _dwell[i]
	_dirty = true


## Plans the next errand of agent `i` and starts walking. Defers (keeps standing a moment
## longer) when this frame's planning budget is spent.
func _plan(i: int) -> void:
	if _frame_plans > 0 and Time.get_ticks_usec() - _frame_start > _plan_budget:
		_end[i] = _time + 0.08 + float(_seed[i] & 0xFF) / 1024.0
		return
	_frame_plans += 1
	plans_total += 1
	var grid: BasinGrid = sim.grid
	var here := _pos[i]
	var from := Vector2i(clampi(int(floor(here.x)), 0, BasinGrid.SIZE - 1), clampi(int(floor(here.z)), 0, BasinGrid.SIZE - 1))
	var role := Logic.effective_role(_role[i], _mood, _seed[i])
	var trip := _trip[i] + 1
	_trip[i] = trip
	_epoch[i] = _mood_epoch
	var leg := _leg
	if (_mood & Logic.MOOD_STARVING) != 0 and role != Logic.Role.REFUGEE and VoxelModel.hash3(_seed[i], trip, 91, 3) % 100 < STARVING_INDOORS:
		# famine: half the errands are not run, people keep to their houses
		leg.carry = Citizens.Carry.NONE
		leg.pose = CitizenMesh.Pose.NORMAL
		leg.speed = 1.0
		leg.hide = false
		Logic.plan_rest(_town, grid, Logic.home_site(_town, _home[i], _work[i]), from, _seed[i] + trip, leg)
		leg.dwell = 7.0 + float(trip % 7)
		leg.next_phase = _phase[i]
	else:
		Logic.plan_leg(_town, grid, role, _work[i], _home[i], _phase[i], _seed[i], trip, from, leg)
	_phase[i] = leg.next_phase
	_carry[i] = leg.carry
	_pose[i] = leg.pose
	_hide[i] = 1 if leg.hide else 0
	_dwell[i] = leg.dwell
	_face[i] = leg.face
	_walk_speed[i] = _speed[i] * leg.speed
	var goal := leg.goal + Vector3(0.0, LIFT, 0.0)
	var flat := Vector2(goal.x - here.x, goal.z - here.z)
	if flat.length_squared() < 0.02:
		# already there
		if _hidden[i] != 0 and leg.hide:
			# ... and indoors: stay in
			_state[i] = ST_DWELL
			_end[i] = _time + leg.dwell
		else:
			_begin_dwell(i, _time)
		return
	var base := i * MAX_WAYPOINTS
	var n := -1
	Logic.find_route(_town, grid, from, leg.access, _route)
	if not _route.blocked:
		var s := _seed[i]
		var offset := Vector2(float((s >> 3) & 0xFF) / 255.0 - 0.5, float((s >> 11) & 0xFF) / 255.0 - 0.5) * 0.56
		n = Logic.expand_route(_town, grid, _route, goal, offset, _wps, base, MAX_WAYPOINTS)
	_state[i] = ST_WALK
	_wp_i[i] = 0
	if n < 0:
		# no dry way there: slip out of sight and reappear at the destination
		_wps[base] = Vector3(leg.access.x + 0.5, Logic.walk_height(_town, grid, leg.access.x, leg.access.y) + LIFT, leg.access.y + 0.5)
		_wps[base + 1] = goal
		_wp_n[i] = 2
		_tele[i] = 1
		if _hidden[i] == 0:
			CitizenMesh.write_segment(_buf, i, here, Vector3.ZERO, _time, 1.0, _scale[i], _yaw[i], CitizenMesh.FLAG_VANISH, _stride[i], _carry[i], _variant[i], CitizenMesh.Pose.NORMAL, _tint[i])
			_hidden[i] = 1
			_end[i] = _time + 0.4
			_dirty = true
		else:
			_next_segment(i, _time)
		return
	_wp_n[i] = n
	_tele[i] = 0
	_next_segment(i, _time)


## Puts a new agent somewhere along its role's loop, standing (or indoors).
func _spawn(i: int) -> void:
	var grid: BasinGrid = sim.grid
	var seed_value := VoxelModel.hash3(i, 17, 0, 4409)
	_seed[i] = seed_value
	_trip[i] = seed_value & 0xFF
	_stride[i] = float((seed_value >> 8) & 0xFF) / 256.0
	_speed[i] = Logic.BASE_SPEED * (0.85 + 0.3 * float((seed_value >> 16) & 0xFF) / 255.0)
	_apply_look(i)
	var role := Logic.effective_role(_role[i], _mood, seed_value)
	var home: Logic.Site = Logic.home_site(_town, _home[i], _work[i])
	var from := home.center_tile() if home != null else _town.center
	Logic.plan_leg(_town, grid, role, _work[i], _home[i], seed_value % 4, seed_value, _trip[i], from, _leg)
	_phase[i] = _leg.next_phase
	_pos[i] = _leg.goal + Vector3(0.0, LIFT, 0.0)
	_carry[i] = _leg.carry
	_pose[i] = _leg.pose
	_hide[i] = 1 if _leg.hide else 0
	_hidden[i] = _hide[i]
	_face[i] = _leg.face
	_yaw[i] = _leg.face
	_dwell[i] = _leg.dwell
	_walk_speed[i] = _speed[i]
	_state[i] = ST_DWELL
	_epoch[i] = _mood_epoch
	_tele[i] = 0
	_wp_i[i] = 0
	_wp_n[i] = 0
	# staggered first departure
	_end[i] = _time + float((seed_value >> 4) & 0x3FF) / 1023.0 * minf(_leg.dwell + 2.0, 8.0)
	var flags := CitizenMesh.FLAG_HIDDEN if _leg.hide else 0.0
	CitizenMesh.write_segment(_buf, i, _pos[i], Vector3.ZERO, _time, 1.0, _scale[i], _face[i], flags, _stride[i], _carry[i], _variant[i], _pose[i], _tint[i])


func _apply_look(i: int) -> void:
	var look := Logic.look_of(_role[i], _seed[i])
	_variant[i] = look.x
	_tint[i] = look.y
	_scale[i] = look.z / 100.0


# --- Assignment ----------------------------------------------------------------------------

func _run_pending() -> void:
	_cooldown = REBUILD_COOLDOWN
	if _check_pending and not _rebuild_pending:
		_check_pending = false
		if Logic.signature_of(sim.buildings) == _signature and _roster_text() == _roster_key:
			return
	_rebuild()


## Re-reads the town and hands out roles. Existing villagers keep walking; a changed role
## takes effect at their next errand.
func _rebuild() -> void:
	var started := Time.get_ticks_usec()
	_rebuild_pending = false
	_check_pending = false
	rebuilds_total += 1
	_signature = Logic.signature_of(sim.buildings)
	_town = Logic.survey(sim.grid, sim.buildings)
	var population = sim.get(&"population")
	var count := Logic.target_count(int(population) if population != null else 0, max_citizens)
	if _town.ordered.is_empty():
		count = 0
	_reserve(count)
	var assignment := Logic.assign_roles(_town, count)
	var roles: PackedByteArray = assignment["role"]
	var work: PackedInt32Array = assignment["work"]
	var home: PackedInt32Array = assignment["home"]
	for i in count:
		var fresh := i >= _count
		var changed := fresh or roles[i] != _role[i] or work[i] != _work[i] or home[i] != _home[i]
		if not changed:
			continue
		var role_changed := fresh or roles[i] != _role[i]
		_role[i] = roles[i]
		_work[i] = work[i]
		_home[i] = home[i]
		if fresh:
			_spawn(i)
		elif role_changed:
			_phase[i] = 0
			_apply_look(i)
	_set_count(count)
	_dirty = true
	_rebuild_garrison()
	last_rebuild_usec = Time.get_ticks_usec() - started


func _set_count(count: int) -> void:
	_count = count
	if _mm != null:
		_mm.visible_instance_count = count
		_node.visible = count > 0


## Grows the per-agent arrays (never shrinks: indices stay valid).
func _reserve(count: int) -> void:
	if count <= _cap:
		return
	_cap = count
	_role.resize(count)
	_state.resize(count)
	_wp_i.resize(count)
	_wp_n.resize(count)
	_tele.resize(count)
	_hidden.resize(count)
	_carry.resize(count)
	_variant.resize(count)
	_tint.resize(count)
	_pose.resize(count)
	_hide.resize(count)
	_work.resize(count)
	_home.resize(count)
	_phase.resize(count)
	_trip.resize(count)
	_seed.resize(count)
	_epoch.resize(count)
	_scale.resize(count)
	_speed.resize(count)
	_walk_speed.resize(count)
	_dwell.resize(count)
	_face.resize(count)
	_yaw.resize(count)
	_stride.resize(count)
	_end.resize(count)
	_pos.resize(count)
	_wps.resize(count * MAX_WAYPOINTS)
	_buf.resize(count * STRIDE)
	_mm.instance_count = 0
	_mm.instance_count = count


func _ensure_nodes() -> void:
	if _node != null:
		return
	_material = CitizenMesh.material()
	_mm = MultiMesh.new()
	_mm.transform_format = MultiMesh.TRANSFORM_3D
	_mm.use_custom_data = true
	_mm.mesh = CitizenMesh.citizen_mesh()
	_node = MultiMeshInstance3D.new()
	_node.name = "Citizens"
	_node.multimesh = _mm
	# instances are placed by the shader: one box for the whole basin, no per-frame AABB
	_node.custom_aabb = AABB(Vector3(-2, -2, -2), Vector3(BasinGrid.SIZE + 4, 12, BasinGrid.SIZE + 4))
	add_child(_node)
	_guard_mm = MultiMesh.new()
	_guard_mm.transform_format = MultiMesh.TRANSFORM_3D
	_guard_mm.use_custom_data = true
	_guard_mm.mesh = CitizenMesh.spearman_mesh()
	_guard_node = MultiMeshInstance3D.new()
	_guard_node.name = "Garrison"
	_guard_node.multimesh = _guard_mm
	_guard_node.custom_aabb = _node.custom_aabb
	_guard_node.visible = false
	add_child(_guard_node)
	traffic = TrafficView.new()
	traffic.name = "Traffic"
	add_child(traffic)


func _unbind() -> void:
	if sim == null:
		return
	for name: StringName in [&"building_added", &"building_removed"]:
		if sim.has_signal(name) and sim.is_connected(name, _on_building_event):
			sim.disconnect(name, _on_building_event)
	if sim.has_signal(&"building_changed") and sim.building_changed.is_connected(_on_building_changed):
		sim.building_changed.disconnect(_on_building_changed)
	if sim.has_signal(&"workforce_changed") and sim.workforce_changed.is_connected(_on_workforce_changed):
		sim.workforce_changed.disconnect(_on_workforce_changed)
	if sim.has_signal(&"population_changed") and sim.population_changed.is_connected(_on_population_changed):
		sim.population_changed.disconnect(_on_population_changed)
	if sim.has_signal(&"day_advanced") and sim.day_advanced.is_connected(_on_day):
		sim.day_advanced.disconnect(_on_day)
	if sim.grid != null and sim.grid.changed.is_connected(_on_grid_changed):
		sim.grid.changed.disconnect(_on_grid_changed)
	var military = sim.get(&"military")
	if military != null and military.has_signal(&"roster_changed") and military.roster_changed.is_connected(_on_roster_changed):
		military.roster_changed.disconnect(_on_roster_changed)
	sim = null


# --- Sim events ----------------------------------------------------------------------------

func _on_building_event(_b) -> void:
	_rebuild_pending = true


func _on_building_changed(_b) -> void:
	_check_pending = true


func _on_workforce_changed() -> void:
	_check_pending = true


func _on_population_changed(_population: int) -> void:
	var population = sim.get(&"population")
	if Logic.target_count(int(population) if population != null else 0, max_citizens) != _count:
		_rebuild_pending = true


func _on_roster_changed() -> void:
	_check_pending = true


func _on_day(_day: int) -> void:
	_check_pending = true
	_refresh_mood()


func _on_grid_changed(kind: StringName) -> void:
	match kind:
		&"terrain":
			_rebuild_pending = true
		&"flood":
			_flood_dirty = true
			_refresh_mood()


## MOOD_* flags from the sim (defensive: demo sims may lack the fields).
func _read_mood() -> int:
	var flags := 0
	var unrest = sim.get(&"unrest")
	if (sim.has_method(&"is_striking") and sim.is_striking()) or (unrest != null and float(unrest) >= UNREST_KNOTS):
		flags |= Logic.MOOD_STRIKE
	if sim.get(&"starving") == true:
		flags |= Logic.MOOD_STARVING
	if sim.grid.flood_level > FLOOD_ALARM:
		flags |= Logic.MOOD_DELUGE
	return flags


func _refresh_mood() -> void:
	var flags := _read_mood()
	if flags == _mood:
		return
	var errands_changed := (flags & (Logic.MOOD_STRIKE | Logic.MOOD_DELUGE)) != (_mood & (Logic.MOOD_STRIKE | Logic.MOOD_DELUGE))
	_mood = flags
	_pace = STARVING_PACE if (flags & Logic.MOOD_STARVING) != 0 else 1.0
	if not errands_changed:
		return
	_mood_epoch += 1
	if _town != null:
		Logic.refresh_refuge(_town, sim.grid)
	# whoever is standing around reacts within a moment (walkers at their next waypoint)
	for i in _count:
		if _state[i] == ST_DWELL:
			_end[i] = minf(_end[i], _time + float(_seed[i] & 0xFF) / 160.0)


# --- Garrison ------------------------------------------------------------------------------

func _roster() -> Dictionary:
	var military = sim.get(&"military") if sim != null else null
	if military == null:
		return {}
	# fit units only: { unit id: count }
	var roster = military.garrison() if military.has_method(&"garrison") else military.get(&"roster")
	return roster if roster is Dictionary else {}


func _roster_text() -> String:
	var roster := _roster()
	return "" if roster.is_empty() else str(roster)


## Stands the visible part of the garrison on its posts (gates, wall walk, parade ground).
func _rebuild_garrison() -> void:
	var roster := _roster()
	_roster_key = _roster_text()
	var tints := PackedByteArray()
	var infantry := 0
	for unit: StringName in GARRISON_UNITS:
		var n := int(roster.get(unit, roster.get(String(unit), 0)))
		infantry += n
		for k in n:
			if tints.size() < max_garrison * 4:
				tints.append(GARRISON_UNITS[unit])
	var want := 0
	if infantry > 0:
		want = clampi(int(ceil(infantry * garrison_share)), 1, max_garrison)
	var posts := Logic.garrison_posts(_town, sim.grid, want) if want > 0 else PackedFloat32Array()
	_guards = posts.size() / 4
	_guard_node.visible = _guards > 0
	if _guards > 0:
		var buffer := PackedFloat32Array()
		buffer.resize(_guards * STRIDE)
		for g in _guards:
			var p := Vector3(posts[g * 4], posts[g * 4 + 1] + LIFT, posts[g * 4 + 2])
			# spread the unit colours evenly over the posts
			var tint := tints[(g * tints.size()) / _guards]
			var phase := VoxelModel.rand3(g, 5, 0, 4409)
			CitizenMesh.write_segment(buffer, g, p, Vector3.ZERO, 0.0, 1.0, GUARD_SCALE, posts[g * 4 + 3], 0.0, phase, 0, 0, CitizenMesh.Pose.NORMAL, tint)
		if _guard_mm.instance_count != _guards:
			_guard_mm.instance_count = _guards
		_guard_mm.buffer = buffer
	# Kunga battle-carts wait by the ziggurat forecourt (two at most)
	var carts := mini(int(roster.get(&"battle_cart", roster.get("battle_cart", 0))), 2)
	while _carts.size() < carts:
		var node := MeshInstance3D.new()
		node.name = "BattleCart%d" % _carts.size()
		node.mesh = VoxelLibrary.mesh(&"battle_cart")
		add_child(node)
		_carts.append(node)
	for k in _carts.size():
		var node := _carts[k]
		node.visible = k < carts
		if not node.visible:
			continue
		var spot := _cart_spot(k)
		node.visible = spot.x >= 0.0
		node.position = spot + Vector3(0.0, LIFT, 0.0)
		node.rotation.y = PI * 0.5 * float(k)


## A free 3-tile strip near the first gate (or the town centre) for a parked cart.
func _cart_spot(k: int) -> Vector3:
	var grid: BasinGrid = sim.grid
	var anchor := _town.center
	var gate: Logic.Site = _town.first(&"lapis_gate")
	if gate != null:
		anchor = gate.rect.position
	for radius in range(2, 9):
		for step in 16:
			var h := VoxelModel.hash3(k, radius, step, 4409)
			var x := anchor.x + (h % (radius * 2 + 1)) - radius
			var y := anchor.y + ((h >> 8) % (radius * 2 + 1)) - radius
			var ok := true
			for dx in range(-1, 2):
				for dy in range(-1, 2):
					if not Logic.is_free(_town, grid, x + dx, y + dy) or _town.walk[(y + dy) * BasinGrid.SIZE + x + dx] != Logic.Walk.OPEN or grid.elevation_at(x + dx, y + dy) != grid.elevation_at(x, y):
						ok = false
			if ok:
				return Vector3(x + 0.5, WorldSpace.surface_y(grid.elevation_at(x, y)), y + 0.5)
	return Vector3(-1.0, 0.0, -1.0)
