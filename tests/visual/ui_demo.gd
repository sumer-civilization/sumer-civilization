extends Node
## Visual demo of the in-game UI: runs the real world scene and forces UI states that cannot
## be reached by hand in a screenshot run. States are picked with user args (comma-separated):
##
##   tools/shot.sh res://tests/visual/ui_demo.tscn .shots/ui_build.png 30 --state=build
##   ... --state=petition            ... --state=inspector,toasts,lens
##
##   build | build_invalid | canal | sluice | farm | demolish   tool selected, pointer forced
##   inspector | inspector_farm | inspector_quay | inspector_ziggurat | confirm
##   toasts | banner | petition | victory | defeat
##   lens | lens_elevation | running | low_food | unrest
##   hover_building | hover_tool | hover_barley | hover_devotion | hover_people | hover_date
##   icons                                                      icon + portrait sheet
## Other args: --build=<building id> (default house), --pointer=x,y (screen position).

const WorldScene := preload("res://scenes/world_basin.tscn")
const ContentDB := preload("res://scripts/sim/content_db.gd")
const BasinGrid := preload("res://scripts/sim/basin_grid.gd")
const MapGenerator := preload("res://scripts/sim/map_generator.gd")
const UITheme := preload("res://scripts/ui/ui_theme.gd")
const UIIcons := preload("res://scripts/ui/ui_icons.gd")
const Icon := preload("res://scripts/ui/icon.gd")
const Portrait := preload("res://scripts/ui/portrait.gd")
const ToolController := preload("res://scripts/ui/tool_controller.gd")

const FAKE_PETITION := {
	"id": "demo_refugee_barge",
	"title": "The Barge from Umma",
	"speaker": "sukkal",
	"body": "Lugal, a reed barge has grounded below the quay. Forty souls from Umma, driven out when their canals ran dry. They beg for barley and a place inside the walls. The priests say the gods watch how a king treats the stranger; the granary scribes say we have barely enough for our own.",
	"options": [
		{"label": "Open the granary and house them.", "hint": "−60 Barley, +40 Citizens, +6 Devotion"},
		{"label": "Give them barley for the road and send them on.", "hint": "−25 Barley, +2 Unrest"},
		{"label": "Put them to work on the ziggurat ramps.", "hint": "+25% construction for a season, +8 Unrest", "available": false, "unavailable_reason": "Requires a Great Ziggurat under construction."},
	],
}

var world
var ui
var sim
var states: PackedStringArray = []
var build_type := "house"
var pointer := Vector2(-1, -1)


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--state="):
			states = arg.trim_prefix("--state=").split(",", false)
		elif arg.begins_with("--build="):
			build_type = arg.trim_prefix("--build=")
		elif arg.begins_with("--pointer="):
			var parts := arg.trim_prefix("--pointer=").split(",")
			if parts.size() == 2:
				pointer = Vector2(float(parts[0]), float(parts[1]))
	world = WorldScene.instantiate()
	add_child(world)
	await get_tree().process_frame
	await get_tree().process_frame
	ui = world.ui
	sim = world.sim
	if pointer.x < 0.0:
		pointer = get_viewport().get_visible_rect().size * Vector2(0.5, 0.52)
	# Keep the world tools quiet (no stray pointer tooltip) unless a state asks for one.
	ui.tools.set_enabled(false)
	for state in states:
		_apply(state)


func _apply(state: String) -> void:
	match state:
		"build":
			_use_tool(ToolController.BUILD, StringName(build_type))
		"build_invalid":
			_use_tool(ToolController.BUILD, &"quay")
		"canal":
			_use_tool(ToolController.CANAL)
			var tile := _tile_at(pointer)
			for i in 5:
				ui.tools.click_tile(tile + Vector2i(i + 1, 0))
		"sluice":
			_use_tool(ToolController.SLUICE)
		"farm":
			_use_tool(ToolController.FARM)
		"demolish":
			_use_tool(ToolController.DEMOLISH)
			var b = _first_building(&"")
			if b != null:
				_point_at_tile(Vector2i(b.x, b.y))
		"inspector":
			_inspect(&"house")
		"inspector_farm":
			_inspect(&"barley_terrace")
		"inspector_quay":
			_inspect(&"quay")
		"inspector_ziggurat":
			_inspect(&"ziggurat")
		"confirm":
			ui.inspector._on_demolish_pressed()
		"toasts":
			sim.notice.emit(&"info", "A caravan from Nippur has arrived at the gate.")
			sim.notice.emit(&"good", "The Brick Kiln is complete.")
			sim.notice.emit(&"warning", "The granary holds only nine days of barley.")
			sim.notice.emit(&"crisis", "The eastern terraces are salt-crusted. Flush them fallow or lose the harvest.")
		"banner":
			ui.banner.show_act(2)
		"petition":
			ui.show_petition(FAKE_PETITION)
		"victory":
			ui.show_campaign_end(&"victory_ziggurat")
		"defeat":
			ui.show_campaign_end(&"defeat_unrest")
		"lens":
			ui.set_lens(&"hydrology")
		"lens_elevation":
			ui.set_lens(&"elevation")
		"running":
			SimClock.set_speed(2)
		"low_food":
			sim.add_resource(&"barley", -sim.resource(&"barley") + 35.0)
		"unrest":
			sim.apply_effects({"unrest": 70, "devotion": 30})
		"hover_building":
			ui.dock.show_card_for(build_type)
		"hover_tool":
			ui.dock.show_card_for("canal")
		"hover_barley":
			ui.top_bar.show_card_for(&"barley")
		"hover_devotion":
			ui.top_bar.show_card_for(&"devotion")
		"hover_people":
			ui.top_bar.show_card_for(&"people")
		"hover_date":
			ui.top_bar.show_card_for(&"date")
		"icons":
			_icon_sheet()
		_:
			push_warning("ui_demo: unknown state '%s'" % state)


func _use_tool(tool: StringName, type: StringName = &"") -> void:
	ui.tools.set_enabled(true)
	ui.tools.set_tool(tool, type)
	ui.tools.pointer_override = pointer


func _tile_at(screen_pos: Vector2) -> Vector2i:
	return world.basin_view.pick_tile(world.camera_rig.camera, screen_pos)


func _point_at_tile(tile: Vector2i) -> void:
	var e: int = sim.grid.elevation_at(tile.x, tile.y)
	var world_pos := Vector3(tile.x + 0.5, e * 0.5, tile.y + 0.5)
	pointer = world.camera_rig.camera.unproject_position(world_pos)
	ui.tools.set_enabled(true)
	ui.tools.pointer_override = pointer


func _first_building(type: StringName):
	for b in sim.buildings.values():
		if type == &"" or b.type == type:
			return b
	return null


## Opens the inspector on a building of `type`, spawning one near the start if none exists.
func _inspect(type: StringName) -> void:
	var b = _first_building(type)
	if b == null:
		var spot := _find_spot(type)
		if spot.x >= 0:
			if sim.has_method(&"spawn_building"):
				b = sim.spawn_building(type, spot.x, spot.y, 0, true)
			else:
				b = sim.building(sim.place_building(type, spot.x, spot.y, 0))
	if b == null:
		push_warning("ui_demo: no building of type %s to inspect" % type)
		return
	ui.inspect_building(b.id)


func _find_spot(type: StringName) -> Vector2i:
	var start := MapGenerator.start_tile(sim.grid)
	for radius in range(1, 30):
		for y in range(start.y - radius, start.y + radius + 1):
			for x in range(start.x - radius, start.x + radius + 1):
				var verdict: Dictionary
				if sim.has_method(&"check_placement"):
					verdict = sim.check_placement(type, x, y, 0, false)
				else:
					verdict = sim.can_place(type, x, y, 0)
				if verdict.get("ok", false):
					return Vector2i(x, y)
	return Vector2i(-1, -1)


## Every icon at two sizes plus the speaker portraits, on a basalt panel.
func _icon_sheet() -> void:
	var panel := PanelContainer.new()
	panel.position = Vector2(60, 70)
	ui.hud.add_child(panel)
	var column := VBoxContainer.new()
	column.add_theme_constant_override(&"separation", 14)
	panel.add_child(column)
	var grid := GridContainer.new()
	grid.columns = 14
	grid.add_theme_constant_override(&"h_separation", 18)
	grid.add_theme_constant_override(&"v_separation", 10)
	column.add_child(grid)
	for id in UIIcons.IDS:
		var cell := VBoxContainer.new()
		cell.alignment = BoxContainer.ALIGNMENT_CENTER
		var row := HBoxContainer.new()
		row.alignment = BoxContainer.ALIGNMENT_CENTER
		row.add_child(Icon.new(id, 48))
		row.add_child(Icon.new(id, 22))
		cell.add_child(row)
		var caption := UITheme.label(String(id), 10, UITheme.TEXT_DIM)
		caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		cell.add_child(caption)
		grid.add_child(cell)
	var portraits := HBoxContainer.new()
	portraits.add_theme_constant_override(&"separation", 16)
	column.add_child(portraits)
	for speaker in ["sukkal", "priest", "engineer", "sailor", "envoy", "unknown"]:
		var cell := VBoxContainer.new()
		cell.add_child(Portrait.new(speaker))
		var caption := UITheme.label(speaker, 11, UITheme.TEXT_DIM)
		caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		cell.add_child(caption)
		portraits.add_child(cell)
