extends Node3D
## Visual test bed for the world rendering (terrain, water, atmosphere, camera) with its own
## hand-decorated grid; independent of GameSim and campaign state.
##
##   tools/shot.sh res://tests/visual/world_demo.tscn .shots/world.png 30 [args]
##
## User args:
##   --map=<id> --seed=<n>       map handed to MapGenerator.generate
##   --mood=golden|drought|storm atmosphere mood (applied instantly)
##   --flood=<level>             grid.flood_level in elevation units (e.g. 1.6)
##   --lens=hydrology|elevation  terrain lens
##   --view=yaw,pitch,distance   camera orbit
##   --focus=x,z                 camera focus in tiles (default: the decorated area)
##   --cursor=x,y,w,h            tile cursor rect (default: none; "auto" = over a cliff)
##   --lightning=<0..1>          hold a lightning flash at this brightness
##   --plain=1                   skip the hand decoration (raw generator output)
##   --bench=1                   print rebuild timings and triangle counts
##   --edit=1                    dig a canal a few frames in (exercises incremental rebuilds)
##   --sweep=1                   slowly raise the flood level (smooth water animation)
##   --blendto=<mood>            start a 3 s blend to this mood a few frames in (run with
##                               `godot --fixed-fps 30` and --frames=50 to capture it half way)
##   --event=<id>                bind Atmosphere to a stub sim with this active timeline event
##                               (great_deluge, gu_edin_drought) to exercise the automatic mood
##   --selftest=1                drive the camera with synthetic input and the stub sim, print
##                               the results and quit (works with --headless)

const BasinGrid := preload("res://scripts/sim/basin_grid.gd")
const MapGenerator := preload("res://scripts/sim/map_generator.gd")
const Hydrology := preload("res://scripts/sim/hydrology.gd")
const WorldSpace := preload("res://scripts/world/world_space.gd")
const BasinView := preload("res://scripts/world/basin_view.gd")
const Atmosphere := preload("res://scripts/world/atmosphere.gd")
const IsoCamera := preload("res://scripts/world/iso_camera.gd")

const NEIGHBORS: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]

var grid: BasinGrid
var basin_view: BasinView
var atmosphere: Atmosphere
var camera_rig: IsoCamera

## Minimal stand-in for GameSim: just what Atmosphere.setup() reads.
class StubTimeline extends RefCounted:
	var events: Array = []

	func active_events() -> Array:
		return events


class StubSim extends RefCounted:
	signal day_advanced(day: int)
	var grid: BasinGrid
	var timeline := StubTimeline.new()


var _args := {}
var _stub: StubSim
var _canals: Array = []          # Array of Array[Vector2i], river end first
var _frame := 0
var _sweep := false


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--") and arg.contains("="):
			var parts := arg.trim_prefix("--").split("=", true, 1)
			_args[parts[0]] = parts[1]

	grid = BasinGrid.new()
	MapGenerator.generate(grid, StringName(_args.get("map", "bend_of_uruk")), int(_args.get("seed", "1")))
	var decorate := not _args.has("plain")
	if decorate:
		_dig_canals()
	Hydrology.recompute(grid)
	if decorate:
		_force_coverage()

	atmosphere = Atmosphere.new()
	atmosphere.name = "Atmosphere"
	add_child(atmosphere)
	if _args.has("event") or _args.has("selftest"):
		_stub = StubSim.new()
		_stub.grid = grid
		if _args.has("event"):
			_stub.timeline.events = [{"id": String(_args["event"]), "name": "", "description": ""}]
	atmosphere.setup(_stub)
	if _args.has("mood"):
		atmosphere.set_mood(StringName(_args["mood"]), 0.0)
	if _args.has("lightning"):
		atmosphere.lightning_hold = float(_args["lightning"])

	basin_view = BasinView.new()
	basin_view.name = "BasinView"
	add_child(basin_view)
	basin_view.setup(grid)

	camera_rig = IsoCamera.new()
	camera_rig.name = "CameraRig"
	add_child(camera_rig)
	camera_rig.focus_on(_default_focus())
	if _args.has("focus"):
		var f := String(_args["focus"]).split_floats(",")
		camera_rig.focus_on(Vector3(f[0], 0.0, f[1]), true)
	if _args.has("view"):
		var v := String(_args["view"]).split_floats(",")
		camera_rig.set_view(v[0], v[1], v[2])

	if _args.has("flood"):
		grid.set_flood_level(float(_args["flood"]))
		basin_view.snap_water_level()
	if _args.has("lens"):
		basin_view.set_lens(StringName(_args["lens"]))
	if _args.has("cursor"):
		_show_cursor(String(_args["cursor"]))
	_sweep = _args.has("sweep")

	var stats := basin_view.get_stats()
	print("world_demo: %d terrain+water triangles in %d chunks, first build %.1f ms" % [stats["triangles"], stats["chunks"], stats["last_rebuild_msec"]])
	if _args.has("selftest"):
		_selftest()
	if _args.has("bench"):
		_bench()
		for tiles: Array in _canals:
			print("world_demo: canal from ", tiles[0], " to ", tiles[tiles.size() - 1])


func _process(delta: float) -> void:
	_frame += 1
	if _sweep:
		grid.set_flood_level(minf(grid.flood_level + delta * 0.25, 3.0))
	if _args.has("blendto") and _frame == 4:
		atmosphere.set_mood(StringName(_args["blendto"]), 3.0)
	if _args.has("edit") and _frame == 4:
		_edit_canal()
	if _args.has("edit") and _frame == 8:
		print("world_demo: canal edit rebuilt %d chunk(s) in %.2f ms" % [basin_view.last_rebuild_chunks, basin_view.last_rebuild_msec])


# --- test content -------------------------------------------------------------------------

## Digs a few canals straight away from the river, whatever the generated map looks like.
func _dig_canals() -> void:
	var starts: Array[Vector2i] = []
	var dirs: Array[Vector2i] = []
	var centre := Vector2(BasinGrid.SIZE * 0.5, BasinGrid.SIZE * 0.5)
	var candidates: Array = []
	for y in range(6, BasinGrid.SIZE - 6):
		for x in range(6, BasinGrid.SIZE - 6):
			if grid.is_river(x, y):
				continue
			for n in NEIGHBORS:
				if grid.is_river(x - n.x, y - n.y) and _run_length(x, y, n) >= 7:
					candidates.append([Vector2(x, y).distance_to(centre), Vector2i(x, y), n])
	candidates.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	for cand: Array in candidates:
		var p: Vector2i = cand[1]
		var ok := true
		for s in starts:
			if maxi(absi(s.x - p.x), absi(s.y - p.y)) < 9:
				ok = false
				break
		if ok:
			starts.append(p)
			dirs.append(cand[2])
		if starts.size() >= 4:
			break

	var farm_specs := [
		# [farm mode, salinity, moisture] for the two patches along each canal
		[[BasinGrid.FarmMode.BALANCED, 0.0, 95], [BasinGrid.FarmMode.INTENSIVE, 0.05, 90]],
		[[BasinGrid.FarmMode.BALANCED, 0.32, 85], [BasinGrid.FarmMode.INTENSIVE, 0.55, 80]],
		[[BasinGrid.FarmMode.FALLOW, 0.45, 90], [BasinGrid.FarmMode.INTENSIVE, 0.85, 70]],
		[[BasinGrid.FarmMode.BALANCED, 0.0, 4], [BasinGrid.FarmMode.INTENSIVE, 1.0, 40]],
	]
	var next_id := 1
	for c in starts.size():
		var tiles: Array[Vector2i] = []
		var p := starts[c]
		var d := dirs[c]
		var length := mini(_run_length(p.x, p.y, d), 11)
		for k in length:
			var t := p + d * k
			grid.canal[BasinGrid.idx(t.x, t.y)] = BasinGrid.Canal.CANAL
			tiles.append(t)
		# A side branch on the first canal.
		var side := Vector2i(-d.y, d.x)
		if c == 0 and length >= 6:
			for k in range(1, 5):
				var t := p + d * 5 + side * k
				if BasinGrid.in_bounds(t.x, t.y) and not grid.is_river(t.x, t.y):
					grid.canal[BasinGrid.idx(t.x, t.y)] = BasinGrid.Canal.CANAL
		# Sluices: open on the second canal, closed on the third (everything behind it dry).
		if c == 1 and length > 2:
			grid.canal[BasinGrid.idx(tiles[1].x, tiles[1].y)] = BasinGrid.Canal.SLUICE_OPEN
		if c == 2 and length > 2:
			grid.canal[BasinGrid.idx(tiles[2].x, tiles[2].y)] = BasinGrid.Canal.SLUICE_CLOSED
		_canals.append(tiles)
		# Two 3 x 3 farm plots beside the canal, on the side away from the branch.
		for f in 2:
			var along := 2 + f * 4
			if along >= length:
				continue
			var centre_tile: Vector2i = p + d * along - side * 2
			var spec: Array = farm_specs[c][f]
			for dy in range(-1, 2):
				for dx in range(-1, 2):
					var t := centre_tile + Vector2i(dx, dy)
					if not BasinGrid.in_bounds(t.x, t.y) or grid.is_channel(t.x, t.y):
						continue
					var i := BasinGrid.idx(t.x, t.y)
					grid.farm_mode[i] = spec[0]
					grid.salinity[i] = spec[1]
					grid.building[i] = next_id
			next_id += 1


## Land tiles in a straight line from (x, y) along `d` before hitting river or the map edge.
func _run_length(x: int, y: int, d: Vector2i) -> int:
	var count := 0
	while count < 14:
		var t := Vector2i(x, y) + d * count
		if not BasinGrid.in_bounds(t.x, t.y) or grid.is_river(t.x, t.y) or grid.has_canal(t.x, t.y):
			break
		count += 1
	return count


## After the real hydrology pass: guarantee the states the demo wants to show regardless of
## the hydrology rules (running canals 0/1/3, a dry trench behind the closed sluice, plots
## with known moisture).
func _force_coverage() -> void:
	for c in _canals.size():
		var tiles: Array = _canals[c]
		var blocked := false
		for k in tiles.size():
			var t: Vector2i = tiles[k]
			var i := BasinGrid.idx(t.x, t.y)
			if grid.canal[i] == BasinGrid.Canal.SLUICE_CLOSED:
				blocked = true
			var flow := 0 if blocked else maxi(grid.water_flow[i], 90 - k * 5)
			grid.water_flow[i] = flow
			grid.moisture[i] = flow
			if flow > 0:
				_irrigate_around(t, flow)
	var moisture_by_plot := {1: 95, 2: 90, 3: 85, 4: 80, 5: 90, 6: 70, 7: 4, 8: 40}
	for i in BasinGrid.TILE_COUNT:
		if grid.farm_mode[i] != 0:
			grid.moisture[i] = moisture_by_plot.get(grid.building[i], 60)
	# A salty wasteland patch of bare ground to show the crust without crops.
	if not _canals.is_empty() and not (_canals[0] as Array).is_empty():
		var tiles: Array = _canals[0]
		var last: Vector2i = tiles[tiles.size() - 1]
		for dy in range(-2, 3):
			for dx in range(-2, 3):
				var t := last + Vector2i(dx, dy)
				if BasinGrid.in_bounds(t.x, t.y) and not grid.is_channel(t.x, t.y) and grid.farm_mode[BasinGrid.idx(t.x, t.y)] == 0:
					grid.salinity[BasinGrid.idx(t.x, t.y)] = clampf(0.9 - 0.2 * maxi(absi(dx), absi(dy)), 0.0, 1.0)


## Same reach and falloff as Hydrology (100 / 60 / 30 % at Chebyshev distance 1 / 2 / 3, never
## uphill) for the canals whose flow the demo forces.
func _irrigate_around(tile: Vector2i, flow: int) -> void:
	var h := grid.elevation_at(tile.x, tile.y)
	for dy in range(-Hydrology.IRRIGATION_REACH, Hydrology.IRRIGATION_REACH + 1):
		for dx in range(-Hydrology.IRRIGATION_REACH, Hydrology.IRRIGATION_REACH + 1):
			var t := tile + Vector2i(dx, dy)
			if not BasinGrid.in_bounds(t.x, t.y) or grid.is_channel(t.x, t.y) or grid.elevation_at(t.x, t.y) > h:
				continue
			var i := BasinGrid.idx(t.x, t.y)
			var value := int(flow * Hydrology.moisture_falloff(maxi(absi(dx), absi(dy))))
			grid.moisture[i] = maxi(grid.moisture[i], value)


func _default_focus() -> Vector3:
	if _canals.is_empty() or (_canals[0] as Array).is_empty():
		var s := MapGenerator.start_tile(grid)
		return WorldSpace.tile_center(s.x, s.y, grid.elevation_at(s.x, s.y))
	var sum := Vector2.ZERO
	var count := 0
	for tiles: Array in _canals:
		for t: Vector2i in tiles:
			sum += Vector2(t)
			count += 1
	var mean := sum / maxf(count, 1.0)
	return Vector3(mean.x + 0.5, 0.0, mean.y + 0.5)


func _show_cursor(spec: String) -> void:
	var rect := Rect2i(0, 0, 3, 3)
	if spec == "auto":
		# First 3 x 3 spot that spans more than one elevation.
		for y in range(8, BasinGrid.SIZE - 8):
			for x in range(8, BasinGrid.SIZE - 8):
				var lo := 99
				var hi := -1
				for dy in 3:
					for dx in 3:
						lo = mini(lo, grid.elevation_at(x + dx, y + dy))
						hi = maxi(hi, grid.elevation_at(x + dx, y + dy))
				if hi > lo and Vector2(x, y).distance_to(Vector2(camera_rig.get_focus().x, camera_rig.get_focus().z)) < 10.0:
					rect.position = Vector2i(x, y)
					basin_view.show_cursor(rect, Color("#D9A441"))
					if not _args.has("focus"):
						camera_rig.focus_on(Vector3(x + 1.5, 0.0, y + 1.5), true)
					return
	else:
		var v := spec.split_floats(",")
		rect = Rect2i(int(v[0]), int(v[1]), int(v[2]), int(v[3]))
	basin_view.show_cursor(rect, Color("#D9A441"))


func _edit_canal() -> void:
	# Extend the first canal by two tiles through the grid API, as GameSim would.
	if _canals.is_empty():
		return
	var tiles: Array = _canals[0]
	if tiles.size() < 2:
		return
	var last: Vector2i = tiles[tiles.size() - 1]
	var d: Vector2i = last - (tiles[tiles.size() - 2] as Vector2i)
	for k in range(1, 3):
		var t := last + d * k
		if BasinGrid.in_bounds(t.x, t.y) and not grid.is_river(t.x, t.y):
			var i := BasinGrid.idx(t.x, t.y)
			grid.canal[i] = BasinGrid.Canal.CANAL
			grid.water_flow[i] = 40
			grid.moisture[i] = 40
	grid.notify_changed(&"terrain")


func _bench() -> void:
	var best := INF
	var total := 0.0
	for k in 5:
		var ms := basin_view.rebuild_all()
		best = minf(best, ms)
		total += ms
	var stats := basin_view.get_stats()
	print("world_demo bench: full rebuild avg %.1f ms, best %.1f ms; %d triangles" % [total / 5.0, best, stats["triangles"]])
	var started := Time.get_ticks_usec()
	for k in 20:
		grid.to_data_image()
		grid.to_layout_image()
	print("world_demo bench: data texture images %.2f ms per update" % ((Time.get_ticks_usec() - started) / 20000.0))


# --- self test (camera input + automatic moods) -------------------------------------------

func _selftest() -> void:
	var ok := true
	var report := func(label: String, passed: bool, detail: String) -> void:
		print("selftest %s: %s  %s" % ["ok  " if passed else "FAIL", label, detail])

	# Automatic mood selection.
	ok = _expect(report, "mood golden by default", atmosphere.mood == &"golden", str(atmosphere.mood)) and ok
	_stub.timeline.events = [{"id": "gu_edin_drought", "name": "", "description": ""}]
	_stub.day_advanced.emit(1)
	ok = _expect(report, "drought event -> drought", atmosphere.mood == &"drought", str(atmosphere.mood)) and ok
	_stub.timeline.events = [{"id": "great_deluge", "name": "", "description": ""}]
	_stub.day_advanced.emit(2)
	ok = _expect(report, "deluge event -> storm", atmosphere.mood == &"storm", str(atmosphere.mood)) and ok
	_stub.timeline.events = []
	grid.set_flood_level(BasinGrid.BASE_WATER_LEVEL + 0.5)
	_stub.day_advanced.emit(3)
	ok = _expect(report, "raised flood -> storm", atmosphere.mood == &"storm", str(atmosphere.mood)) and ok
	for i in 30:
		await get_tree().process_frame
	ok = _expect(report, "storm blends in and reaches the view", atmosphere.storm_amount > 0.0 and is_equal_approx(basin_view.storm, atmosphere.storm_amount),
			"atmosphere %.3f view %.3f" % [atmosphere.storm_amount, basin_view.storm]) and ok
	ok = _expect(report, "water eases towards the flood level", basin_view.get_water_y() > WorldSpace.water_y(BasinGrid.BASE_WATER_LEVEL),
			"%.3f" % basin_view.get_water_y()) and ok
	grid.set_flood_level(BasinGrid.BASE_WATER_LEVEL)
	_stub.day_advanced.emit(4)
	ok = _expect(report, "calm again -> golden", atmosphere.mood == &"golden", str(atmosphere.mood)) and ok

	# Camera: wheel zoom, key orbit / pan, middle-drag orbit, clamping.
	camera_rig.focus_on(Vector3(32.0, 0.0, 32.0), true)
	camera_rig.set_view(45.0, 42.0, 46.0)
	for i in 3:
		var wheel := InputEventMouseButton.new()
		wheel.button_index = MOUSE_BUTTON_WHEEL_UP
		wheel.pressed = true
		Input.parse_input_event(wheel)
	await _frames(40)
	ok = _expect(report, "wheel zooms in", camera_rig.get_distance() < 40.0, "distance %.2f" % camera_rig.get_distance()) and ok
	Input.action_press(&"cam_orbit_right")
	await _frames(20)
	Input.action_release(&"cam_orbit_right")
	await _frames(20)
	ok = _expect(report, "orbit key turns the view", absf(camera_rig.get_yaw() - 45.0) > 5.0, "yaw %.1f" % camera_rig.get_yaw()) and ok
	var before := camera_rig.get_focus()
	Input.action_press(&"cam_pan_right")
	await _frames(20)
	Input.action_release(&"cam_pan_right")
	await _frames(20)
	var moved := camera_rig.get_focus() - before
	var right := camera_rig.camera.global_transform.basis.x
	ok = _expect(report, "pan right moves along the camera's right", moved.length() > 0.5 and moved.normalized().dot(Vector3(right.x, 0.0, right.z).normalized()) > 0.95,
			"moved %s" % moved) and ok
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_MIDDLE
	press.pressed = true
	Input.parse_input_event(press)
	var drag := InputEventMouseMotion.new()
	drag.button_mask = MOUSE_BUTTON_MASK_MIDDLE
	drag.relative = Vector2(60.0, 400.0)
	Input.parse_input_event(drag)
	var release := InputEventMouseButton.new()
	release.button_index = MOUSE_BUTTON_MIDDLE
	release.pressed = false
	Input.parse_input_event(release)
	var yaw_before := camera_rig.get_yaw()
	await _frames(40)
	ok = _expect(report, "middle drag orbits and pitch is clamped", absf(camera_rig.get_yaw() - yaw_before) > 5.0 and camera_rig.get_pitch() <= camera_rig.max_pitch + 0.01,
			"yaw %.1f pitch %.1f" % [camera_rig.get_yaw(), camera_rig.get_pitch()]) and ok
	camera_rig.focus_on(Vector3(500.0, 0.0, -500.0))
	camera_rig.set_view(0.0, 10.0, 500.0)
	await _frames(60)
	var f := camera_rig.get_focus()
	ok = _expect(report, "focus, pitch and distance are clamped", f.x <= 64.01 and f.z >= -0.01 and camera_rig.get_pitch() >= camera_rig.min_pitch - 0.01 and camera_rig.get_distance() <= camera_rig.max_distance + 0.01,
			"focus %s pitch %.1f distance %.1f" % [f, camera_rig.get_pitch(), camera_rig.get_distance()]) and ok
	# Picking through the camera matches the tile under the screen centre.
	camera_rig.focus_on(Vector3(20.5, 0.0, 44.5), true)
	camera_rig.set_view(45.0, 60.0, 30.0)
	await _frames(2)
	var centre := get_viewport().get_visible_rect().size * 0.5
	var picked := basin_view.pick_tile(camera_rig.camera, centre)
	var expected := BasinView.pick_tile_ray(grid, camera_rig.camera.global_position, -camera_rig.camera.global_transform.basis.z)
	ok = _expect(report, "pick_tile at the screen centre", picked == expected and picked != Vector2i(-1, -1), "%s vs %s" % [picked, expected]) and ok
	print("selftest result: ", "PASSED" if ok else "FAILED")
	get_tree().quit(0 if ok else 1)


func _expect(report: Callable, label: String, passed: bool, detail: String) -> bool:
	report.call(label, passed, detail)
	return passed


func _frames(count: int) -> void:
	for i in count:
		await get_tree().process_frame
