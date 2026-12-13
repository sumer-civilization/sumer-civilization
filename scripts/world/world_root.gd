extends Node3D
## Root of the in-game scene: assembles the 3D views and the UI around the current campaign.
## Children are created in code so each subsystem owns exactly one script.

const BasinView := preload("res://scripts/world/basin_view.gd")
const Atmosphere := preload("res://scripts/world/atmosphere.gd")
const IsoCamera := preload("res://scripts/world/iso_camera.gd")
const BuildingView := preload("res://scripts/world/building_view.gd")
const SceneryView := preload("res://scripts/world/scenery_view.gd")
const CitizenView := preload("res://scripts/world/citizen_view.gd")
const GameUI := preload("res://scripts/ui/game_ui.gd")
const UISession := preload("res://scripts/ui/ui_session.gd")
const MapGenerator := preload("res://scripts/sim/map_generator.gd")
const WorldSpace := preload("res://scripts/world/world_space.gd")

var sim                       ## scripts/sim/game_sim.gd instance
var basin_view: BasinView
var atmosphere: Atmosphere
var camera_rig: IsoCamera
var building_view: BuildingView
var scenery_view: SceneryView
var citizen_view: CitizenView
var ui: GameUI


func _ready() -> void:
	sim = CampaignState.sim
	if sim == null:
		var launch := UISession.parse_launch_args(OS.get_cmdline_user_args())
		sim = CampaignState.new_campaign(int(launch["seed"]), launch["deity"], launch["map"])

	atmosphere = Atmosphere.new()
	atmosphere.name = "Atmosphere"
	add_child(atmosphere)
	atmosphere.setup(sim)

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

	citizen_view = CitizenView.new()
	citizen_view.name = "CitizenView"
	add_child(citizen_view)
	citizen_view.setup(sim)

	# Storm darkness lights the braziers and windows.
	atmosphere.storm_changed.connect(building_view.set_light_boost)
	building_view.set_light_boost(atmosphere.storm_amount)

	camera_rig = IsoCamera.new()
	camera_rig.name = "CameraRig"
	add_child(camera_rig)
	var start := MapGenerator.start_tile(sim.grid)
	camera_rig.focus_on(WorldSpace.tile_center(start.x, start.y, sim.grid.elevation_at(start.x, start.y)))

	ui = GameUI.new()
	ui.name = "GameUI"
	add_child(ui)
	ui.setup(self)

