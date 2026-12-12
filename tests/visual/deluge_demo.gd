extends Node3D
## Visual test bed for the Great Deluge (GDD pillar 5, section 5.4 item 5): a real GameSim
## town built by the scripted ruler plus a few landmark buildings, with the flood set to the
## levels of the real Deluge curve (data/events.json, event `great_deluge`) under the storm.
##
##   tools/shot.sh res://tests/visual/deluge_demo.tscn .shots/deluge_3.png 30 --stage=3
##
## User args:
##   --stage=<0..6>       0 = before the flood (golden hour), 1..6 = end of year 35, 36, 38, 39,
##                        mid year 40 and the final day (see STAGE_DAYS)
##   --level=<f>          explicit flood level instead of a stage
##   --years=<n>          years the scripted ruler plays before the shot (default 6)
##   --seed=<n> --map=<id>
##   --mood=golden|drought|storm   override the mood of the stage
##   --view=yaw,pitch,distance  --focus=x,z   camera (default: the town)
##   --lightning=<0..1>   hold a lightning flash at this brightness
##   --ease=1             start one stage earlier and let the water ease up to the stage
##                        (run with `godot --fixed-fps 30` and several --frames values to
##                        capture the transition)
##   --plain=1            skip the landmark buildings (ruler town only)
##   --sheet=<out.png> --inputs=<a.png,b.png,...> [--columns=3]
##                        compose a contact sheet from existing shots and quit (works headless)

const GameSim := preload("res://scripts/sim/game_sim.gd")
const BasinGrid := preload("res://scripts/sim/basin_grid.gd")
const BuildingInstance := preload("res://scripts/sim/building_instance.gd")
const MapGenerator := preload("res://scripts/sim/map_generator.gd")
const CampaignTimeline := preload("res://scripts/sim/campaign_timeline.gd")
const WorldSpace := preload("res://scripts/world/world_space.gd")
const BasinView := preload("res://scripts/world/basin_view.gd")
const Atmosphere := preload("res://scripts/world/atmosphere.gd")
const IsoCamera := preload("res://scripts/world/iso_camera.gd")
const BuildingView := preload("res://scripts/world/building_view.gd")
const SceneryView := preload("res://scripts/world/scenery_view.gd")

const DELUGE := &"great_deluge"
## Days since the Deluge began (year 35, day 0) for stages 1..6.
const STAGE_DAYS: Array[int] = [-1, 359, 719, 1439, 1799, 1980, 2159]
const STAGE_NAMES: Array[String] = ["before", "year 35", "year 36", "year 38", "year 39", "mid year 40", "final day"]

var sim: GameSim
var basin_view: BasinView
var atmosphere: Atmosphere
var camera_rig: IsoCamera
var building_view: BuildingView
var scenery_view: SceneryView

var _args := {}
var _frame := 0
var _ease_target := NAN


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--") and arg.contains("="):
			var parts := arg.trim_prefix("--").split("=", true, 1)
			_args[parts[0]] = parts[1]
	if _args.has("sheet"):
		_compose_sheet()
		return

	sim = GameSim.new()
	sim.new_campaign(int(_args.get("seed", "1")), &"enki", StringName(_args.get("map", "bend_of_uruk")))
	var ruler = load("res://tests/test_economy_town.gd").new(sim)
	for i in int(_args.get("years", "6")) * GameSim.DAYS_PER_YEAR:
		ruler.play_day()
	if not _args.has("plain"):
		_add_landmarks()

	var stage := clampi(int(_args.get("stage", "0")), 0, STAGE_DAYS.size() - 1)
	var level := stage_level(stage)
	if _args.has("level"):
		level = float(_args["level"])
	var storm := stage > 0 or level > BasinGrid.BASE_WATER_LEVEL + 0.05

	atmosphere = Atmosphere.new()
	atmosphere.name = "Atmosphere"
	atmosphere.auto_mood = false
	add_child(atmosphere)
	atmosphere.set_mood(StringName(_args.get("mood", "storm" if storm else "golden")), 0.0)
	atmosphere.lightning_enabled = false
	if _args.has("lightning"):
		atmosphere.lightning_hold = float(_args["lightning"])

	basin_view = BasinView.new()
	basin_view.name = "BasinView"
	add_child(basin_view)
	basin_view.setup(sim.grid)

	building_view = BuildingView.new()
	building_view.name = "BuildingView"
	add_child(building_view)
	building_view.setup(sim)

	scenery_view = SceneryView.new()
	scenery_view.name = "SceneryView"
	add_child(scenery_view)
	scenery_view.setup(sim)

	atmosphere.storm_changed.connect(building_view.set_light_boost)
	building_view.set_light_boost(atmosphere.storm_amount)

	camera_rig = IsoCamera.new()
	camera_rig.name = "CameraRig"
	add_child(camera_rig)
	var start := MapGenerator.start_tile(sim.grid)
	camera_rig.focus_on(WorldSpace.tile_center(start.x, start.y, sim.grid.elevation_at(start.x, start.y)), true)
	if _args.has("focus"):
		var f := String(_args["focus"]).split_floats(",")
		camera_rig.focus_on(Vector3(f[0], 0.0, f[1]), true)
	if _args.has("view"):
		var v := String(_args["view"]).split_floats(",")
		camera_rig.set_view(v[0], v[1], v[2])

	if _args.has("ease") and stage > 0:
		_set_flood(stage_level(stage - 1))
		basin_view.snap_water_level()
		_ease_target = level
	else:
		_set_flood(level)
		basin_view.snap_water_level()
	var flooded := 0
	for b: BuildingInstance in sim.buildings.values():
		if b.flooded:
			flooded += 1
	print("deluge_demo: stage %d (%s), flood level %.2f, %d buildings (%d flooded), population %d, start tile %s" % [
		stage, STAGE_NAMES[stage], level, sim.buildings.size(), flooded, sim.population, start])


func _process(_delta: float) -> void:
	_frame += 1
	if _frame == 3 and not is_nan(_ease_target):
		_set_flood(_ease_target)
		_ease_target = NAN


## Flood level of a stage, straight from the event's curve.
static func stage_level(stage: int) -> float:
	if stage <= 0:
		return BasinGrid.BASE_WATER_LEVEL
	return maxf(CampaignTimeline.flood_level_at(DELUGE, STAGE_DAYS[stage]), BasinGrid.BASE_WATER_LEVEL)


## What a day of the Deluge does to the sim, without the rest of the day: new level, soaked
## ground, flooded buildings.
func _set_flood(level: float) -> void:
	sim.grid.set_flood_level(level)
	sim.refresh_hydrology()
	sim._step_flooding()


## A ziggurat on the high ground, homes and stores on every level and a stretch of rampart,
## so each stage has something to drown and something that stays dry.
func _add_landmarks() -> void:
	var grid := sim.grid
	var start := MapGenerator.start_tile(grid)
	var site := MapGenerator.ziggurat_site(grid)
	if site.size.x > 0 and _area_free(site):
		var zig := sim.spawn_building(&"ziggurat", site.position.x, site.position.y)
		zig.level = 7
		sim.building_changed.emit(zig)
	# [type, min elevation, max elevation, count]
	var wanted := [
		[&"house", 0, 0, 2], [&"house", 1, 1, 4], [&"granary", 1, 1, 1], [&"kiln", 1, 1, 1],
		[&"house", 2, 2, 5], [&"edubba", 2, 2, 1], [&"infirmary", 2, 2, 1], [&"granary", 2, 2, 1],
		[&"house", 3, 5, 5], [&"granary", 3, 5, 1], [&"foundry", 3, 5, 1],
	]
	for spec: Array in wanted:
		for n in int(spec[3]):
			var size := BuildingInstance.new()
			size.type = spec[0]
			var footprint: Vector2i = size.rect(size.definition()).size
			var spot := MapGenerator.find_flat_site(grid, footprint + Vector2i(1, 1), spec[1], spec[2], start, 26.0)
			if spot.x < 0:
				break
			var b := sim.spawn_building(spec[0], spot.x, spot.y)
			if spec[0] == &"house":
				b.level = 1 + (n % 3)
				sim.building_changed.emit(b)
	# A rampart with a gate along the terrace north of the town.
	var wall_y := start.y - 5
	for x in range(start.x - 6, start.x + 7):
		if not BasinGrid.in_bounds(x, wall_y) or grid.is_channel(x, wall_y) or grid.building_at(x, wall_y) != 0:
			continue
		sim.spawn_building(&"lapis_gate" if x == start.x else &"rampart", x, wall_y)
	sim.reallocate_workforce()


func _area_free(rect: Rect2i) -> bool:
	for y in range(rect.position.y, rect.end.y):
		for x in range(rect.position.x, rect.end.x):
			if sim.grid.building_at(x, y) != 0 or sim.grid.is_channel(x, y):
				return false
	return true


## Loads the --inputs PNGs, scales each to a cell and saves them as one grid image.
func _compose_sheet() -> void:
	var inputs := String(_args.get("inputs", "")).split(",", false)
	var columns := maxi(int(_args.get("columns", "3")), 1)
	var cell := Vector2i(800, 450)
	var rows := int(ceil(inputs.size() / float(columns)))
	var sheet := Image.create(cell.x * columns, cell.y * maxi(rows, 1), false, Image.FORMAT_RGB8)
	sheet.fill(Color("#161310"))
	for i in inputs.size():
		var image := Image.load_from_file(inputs[i])
		if image == null:
			push_error("deluge_demo: cannot load %s" % inputs[i])
			continue
		image.convert(Image.FORMAT_RGB8)
		image.resize(cell.x - 4, cell.y - 4, Image.INTERPOLATE_LANCZOS)
		sheet.blit_rect(image, Rect2i(Vector2i.ZERO, image.get_size()), Vector2i((i % columns) * cell.x + 2, (i / columns) * cell.y + 2))
	var err := sheet.save_png(String(_args["sheet"]))
	print("deluge_demo: contact sheet %s (%d shots), error %d" % [_args["sheet"], inputs.size(), err])
	get_tree().quit(0 if err == OK else 1)
