extends "res://tests/visual/models_demo.gd"
## Visual demo and benchmark for the living city: villagers, garrison and river traffic
## (scripts/world/citizen_view.gd) on the mock settlement of models_demo.gd, or on the real
## world scene.
##
##   tools/shot.sh res://tests/visual/citizens_demo.tscn .shots/citizens.png 30 [args]
##   godot --headless --path . res://tests/visual/citizens_demo.tscn -- --bench=600
##
## Args (plus --night, --view=, --focus=, --level= of models_demo.gd):
##   --population=<n>    people in the mock town (default 420)
##   --cap=<n>           cap on visible villagers (default 400)
##   --strike            the workforce is on strike (knots at the plaza and the ziggurat)
##   --starving          famine: sparse, slow streets
##   --flood=<level>     flood level in elevation units (Deluge: everyone to high ground)
##   --soldiers=<n>      spearmen in the roster (levy / phalanx / archer / retinue mix)
##   --carts=<n>         Kunga battle-carts in the roster
##   --ark=<progress>    Great Barge on its slipway at this construction progress (0..1)
##   --traders=<n>       trade barges dispatched to the quay at start
##   --warp=<seconds>    advance the animation this far before the first frame (default 40)
##   --timescale=<x>     animation speed (default 1; 0 freezes)
##   --bench=<frames>    time `frames` simulated 60 Hz updates at 1x / 2x / 4x, print, quit
##   --main              the real world scene instead of the mock town (use with DevCapture's
##                       --days=2160 --ruler); adds a CitizenView unless the world has one

const CitizenView := preload("res://scripts/world/citizen_view.gd")
const CitizenLogic := preload("res://scripts/world/citizen_logic.gd")
const WORLD_SCENE := "res://scenes/world_basin.tscn"


class DemoMilitary:
	extends RefCounted
	signal roster_changed
	var roster: Dictionary = {}


## MockSim plus the campaign facts the citizens read.
class DemoSim:
	extends MockSim
	signal workforce_changed
	signal population_changed(population)
	signal day_advanced(day)
	var population := 420
	var unrest := 12.0
	var starving := false
	var striking := false
	var day := 0
	var military := DemoMilitary.new()

	func is_striking() -> bool:
		return striking


var citizen_view: CitizenView
var _world: Node
var _demo: DemoSim
var _frames := 0


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg == "--main":
			_start_main()
			return
	_demo = DemoSim.new()
	_mock = _demo
	_args["city"] = ""
	super._ready()
	_dress_town()
	citizen_view = CitizenView.new()
	citizen_view.name = "CitizenView"
	citizen_view.max_citizens = int(_args.get("cap", "400"))
	citizen_view.time_scale_override = float(_args.get("timescale", "1"))
	add_child(citizen_view)
	citizen_view.setup(_demo)
	for k in int(_args.get("traders", "1")):
		citizen_view.traffic.dispatch_trader(k % 2 == 0)
	if _args.has("bench"):
		_bench(int(_args["bench"]))
		return
	citizen_view.fast_forward(float(_args.get("warp", "40")))
	_report()


func _process(_delta: float) -> void:
	_frames += 1
	if _world != null and _frames == 3:
		_frame_main()


## Mock campaign state from the args, and the buildings the base city lacks.
func _dress_town() -> void:
	var grid := _demo.grid
	_demo.population = int(_args.get("population", "420"))
	_demo.striking = _args.has("strike")
	_demo.starving = _args.has("starving")
	if _demo.striking:
		_demo.unrest = 85.0
	_demo.place(&"granary", 25, 30)
	# building sites: a house and a granary going up, the ziggurat raising its next tier
	var site := _demo.place(&"house", 33, 31, 0, 1, 0.35)
	site.builders = 4
	site = _demo.place(&"granary", 36, 30, 0, 1, 0.6)
	site.builders = 3
	for b: BuildingInstance in _demo.buildings.values():
		if b.type == &"ziggurat" and not _args.has("noupgrade"):
			b.upgrading = true
			b.upgrade_progress = 0.4
			b.builders = 8
			_demo.building_changed.emit(b)
		if b.progress < 1.0:
			b.workers = 0
			if b.builders == 0:
				b.builders = 3
	if _args.has("ark"):
		# on the bank east of the fields, long side to the river
		var bank := 99
		for x in range(55, 61):
			bank = mini(bank, 41 + int(round(sin(x * 0.21) * 1.6)))
		var ark := _demo.place(&"great_barge", 55, bank - 3, 0, 1, clampf(float(_args["ark"]), 0.02, 1.0))
		ark.workers = 0
		ark.builders = 12 if ark.progress < 1.0 else 0
		_demo.building_changed.emit(ark)
	var soldiers := int(_args.get("soldiers", "0"))
	if soldiers > 0:
		_demo.military.roster = {
			"levy": soldiers - soldiers / 2 - soldiers / 4 - soldiers / 8,
			"phalanx": soldiers / 2, "archer": soldiers / 4, "retinue": soldiers / 8,
		}
	if _args.has("carts"):
		_demo.military.roster["battle_cart"] = int(_args["carts"])
	if _args.has("flood"):
		_flood(float(_args["flood"]))
	_grow_bounds(AABB(Vector3(12, 1.0, 10), Vector3(40, 5, 36)))


func _flood(level: float) -> void:
	var grid := _demo.grid
	grid.flood_level = level
	for b: BuildingInstance in _demo.buildings.values():
		var r := CitizenLogic.rect_of(b)
		var wet := false
		for ty in range(r.position.y, r.end.y):
			for tx in range(r.position.x, r.end.x):
				wet = wet or grid.is_submerged(tx, ty)
		if wet != b.flooded:
			b.flooded = wet
			_demo.building_changed.emit(b)
	grid.notify_changed(&"flood")
	var sheet := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(BasinGrid.SIZE, BasinGrid.SIZE)
	sheet.mesh = plane
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.25, 0.56, 0.57, 0.82)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.roughness = 0.2
	sheet.material_override = mat
	sheet.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	sheet.position = Vector3(BasinGrid.SIZE * 0.5, WorldSpace.water_y(level), BasinGrid.SIZE * 0.5)
	add_child(sheet)


func _report() -> void:
	print("citizens_demo: %d villagers, %d guards, %d boats, roles %s" % [
		citizen_view.citizen_count(), citizen_view.garrison_count(), citizen_view.traffic.boat_count(), citizen_view.role_counts()])
	print("citizens_demo: rebuild %d usec, %d walks planned, mood %d" % [citizen_view.last_rebuild_usec, citizen_view.plans_total, citizen_view.mood()])


# --- Benchmark -----------------------------------------------------------------------------

## Calls the view's frame update `frames` times with a 60 Hz delta at each game speed and
## prints the cost per update. Run headless.
func _bench(frames: int) -> void:
	citizen_view.set_process(false)
	citizen_view.fast_forward(30.0)
	_report()
	for speed: float in [1.0, 2.0, 4.0]:
		citizen_view.time_scale_override = speed
		var total := 0
		var costs := PackedInt32Array()
		var plans := citizen_view.plans_total
		for f in frames:
			citizen_view._process(1.0 / 60.0)
			total += citizen_view.last_update_usec
			costs.append(citizen_view.last_update_usec)
		costs.sort()
		print("citizens_demo bench: %d villagers at %dx: avg %.1f usec/frame, median %d, p99 %d, worst %d, %.2f walks planned/frame" % [
			citizen_view.citizen_count(), int(speed), float(total) / float(frames), costs[frames / 2], costs[(frames * 99) / 100], costs[frames - 1],
			float(citizen_view.plans_total - plans) / float(frames)])
	var started := Time.get_ticks_usec()
	for k in 20:
		citizen_view._rebuild()
	print("citizens_demo bench: full rebuild (survey + roles + garrison) %.0f usec" % (float(Time.get_ticks_usec() - started) / 20.0))
	get_tree().quit()


# --- Real world scene ------------------------------------------------------------------------

func _start_main() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--"):
			var parts := arg.trim_prefix("--").split("=", true, 1)
			_args[parts[0]] = parts[1] if parts.size() > 1 else ""
	_world = (load(WORLD_SCENE) as PackedScene).instantiate()
	add_child(_world)
	var existing = _world.get(&"citizen_view")
	if existing != null:
		citizen_view = existing
	else:
		citizen_view = CitizenView.new()
		citizen_view.name = "CitizenView"
		_world.add_child(citizen_view)
		citizen_view.setup(_world.sim)
	if _args.has("cap"):
		citizen_view.set_max_citizens(int(_args["cap"]))


## After DevCapture's --days ran: aim the camera at the town and let the streets settle.
func _frame_main() -> void:
	var sim = _world.sim
	var sum := Vector3.ZERO
	var n := 0
	for b in sim.buildings.values():
		if b.type == &"house" or b.type == &"ziggurat":
			var r := CitizenLogic.rect_of(b)
			sum += Vector3(r.position.x + r.size.x * 0.5, WorldSpace.surface_y(sim.grid.elevation_at(b.x, b.y)), r.position.y + r.size.y * 0.5)
			n += 1
	var rig = _world.get(&"camera_rig")
	if rig != null:
		var focus: Vector3 = sum / float(n) if n > 0 else rig.get_focus()
		if _args.has("focus"):
			var f := String(_args["focus"]).split(",")
			if f.size() >= 3:
				focus = Vector3(float(f[0]), float(f[1]), float(f[2]))
		rig.focus_on(focus, true)
		if _args.has("view"):
			var v := String(_args["view"]).split(",")
			if v.size() >= 3:
				rig.set_view(float(v[0]), float(v[1]), float(v[2]))
	citizen_view._run_pending()
	if _args.has("soldiers") and citizen_view.garrison_count() == 0:
		push_warning("citizens_demo: --soldiers only applies to the mock town")
	citizen_view.fast_forward(float(_args.get("warp", "40")))
	_report()
	print("citizens_demo: population %d, buildings %d, focus %s" % [int(sim.population), sim.buildings.size(), sum / float(maxi(n, 1))])
