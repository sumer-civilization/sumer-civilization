extends Node3D
## The living backdrop of the main menu: a valley at golden dawn with its founding
## settlement, palms and reeds, and a camera that circles it slowly. Built from a throwaway
## GameSim that is never stepped and never installed in CampaignState.

const GameSim := preload("res://scripts/sim/game_sim.gd")
const MapGenerator := preload("res://scripts/sim/map_generator.gd")
const WorldSpace := preload("res://scripts/world/world_space.gd")
const BasinView := preload("res://scripts/world/basin_view.gd")
const Atmosphere := preload("res://scripts/world/atmosphere.gd")
const BuildingView := preload("res://scripts/world/building_view.gd")
const SceneryView := preload("res://scripts/world/scenery_view.gd")

const FOV := 29.0
const PITCH_DEG := 27.0
const DISTANCE := 44.0
## Degrees of orbit per second.
const ORBIT_SPEED := 1.6

var sim: GameSim
var camera: Camera3D
var yaw_deg := 38.0
var orbiting := true

var _focus := Vector3(32, 1, 32)
var _time := 0.0


func setup(map_id: StringName = &"bend_of_uruk", seed_value: int = 7, deity_id: StringName = &"enki") -> void:
	sim = GameSim.new()
	sim.new_campaign(seed_value, deity_id, map_id)

	var atmosphere := Atmosphere.new()
	atmosphere.name = "Atmosphere"
	add_child(atmosphere)
	atmosphere.setup(sim)

	var basin := BasinView.new()
	basin.name = "BasinView"
	add_child(basin)
	basin.setup(sim.grid)

	var buildings := BuildingView.new()
	buildings.name = "BuildingView"
	add_child(buildings)
	buildings.setup(sim)

	var scenery := SceneryView.new()
	scenery.name = "SceneryView"
	add_child(scenery)
	scenery.setup(sim)

	var start := MapGenerator.start_tile(sim.grid)
	var town := WorldSpace.tile_center(start.x, start.y, sim.grid.elevation_at(start.x, start.y))
	# Look between the founding settlement and the middle of the valley, so the river shows.
	_focus = town.lerp(Vector3(32.0, town.y, 32.0), 0.35)

	camera = Camera3D.new()
	camera.name = "Camera"
	camera.fov = FOV
	camera.far = 400.0
	add_child(camera)
	camera.make_current()
	_apply()


func _process(delta: float) -> void:
	if camera == null:
		return
	_time += delta
	if orbiting:
		yaw_deg = fmod(yaw_deg + ORBIT_SPEED * delta, 360.0)
	_apply()


func _apply() -> void:
	var yaw := deg_to_rad(yaw_deg)
	# A slow breath in and out keeps the view from feeling mechanical.
	var pitch := deg_to_rad(PITCH_DEG + sin(_time * 0.11) * 1.5)
	var distance := DISTANCE + sin(_time * 0.07) * 2.0
	var offset := Vector3(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch)) * distance
	camera.position = _focus + offset
	camera.basis = Basis.looking_at(-offset, Vector3.UP)
	camera.near = 1.0
