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
##   petition_wait                                              petition put aside: reminder chip
##   icons                                                      icon + portrait sheet
##   selftest          drives every tool, panel and modal, steps the sim, rebinds to a new
##                     campaign, prints "ui_demo selftest: OK" and quits (run it headless:
##                     godot --headless --path . res://tests/visual/ui_demo.tscn -- --state=selftest)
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
		"petition_wait":
			ui.show_petition(FAKE_PETITION)
			ui._on_modal_dismissed()
		"icons":
			_icon_sheet()
		"selftest":
			_selftest()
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
	for speaker in ["sukkal", "priest", "engineer", "sailor", "envoy", "priestess", "farmer", "widow", "soldier", "scribe", "merchant", "elder", "unknown"]:
		var cell := VBoxContainer.new()
		cell.add_child(Portrait.new(speaker))
		var caption := UITheme.label(speaker, 11, UITheme.TEXT_DIM)
		caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		cell.add_child(caption)
		portraits.add_child(cell)


# --- Self test -----------------------------------------------------------------------------

func _frames(count: int = 2) -> void:
	for i in count:
		await get_tree().process_frame


func _expect(condition: bool, what: String) -> void:
	if not condition:
		_failures.append(what)
		push_error("ui_demo selftest: " + what)


var _failures: PackedStringArray = []


## Drives the whole UI without a mouse so runtime errors surface in a headless run.
func _selftest() -> void:
	var tools: ToolController = ui.tools
	tools.set_enabled(true)
	tools.pointer_override = pointer
	var centre := _tile_at(pointer)
	_expect(centre.x >= 0, "the pointer picks a tile")

	# Every building tool: ghost, rotate, a placement attempt.
	for id in ContentDB.building_ids():
		tools.set_tool(ToolController.BUILD, id)
		await _frames(1)
		tools.rotate_tool()
		await _frames(1)
		tools.click_tile(centre + Vector2i(6, 6))
	_expect(tools.tool == ToolController.BUILD, "build tool stays selected after placing")

	# Canals, sluices, filling.
	tools.set_tool(ToolController.CANAL)
	var canal_row := centre + Vector2i(-2, 9)
	for step in ToolController.tile_path(canal_row, canal_row + Vector2i(6, 0)):
		tools.click_tile(step)
	await _frames()
	tools.set_tool(ToolController.SLUICE)
	tools.click_tile(canal_row + Vector2i(3, 0))
	tools.click_tile(canal_row + Vector2i(3, 0))
	tools.click_tile(centre)
	await _frames()
	tools.set_tool(ToolController.FILL)
	tools.click_tile(canal_row + Vector2i(6, 0))
	await _frames()

	# Farm brush and the inspector on every building that exists.
	tools.set_tool(ToolController.FARM)
	for b in sim.buildings.values():
		tools.set_farm_mode(1)
		tools.click_tile(Vector2i(b.x, b.y))
	tools.set_farm_mode(3)
	tools.set_farm_mode(2)
	await _frames()
	for b in sim.buildings.values():
		ui.inspect_building(b.id)
		_expect(ui.inspector.is_open(), "inspector opens on %s" % b.type)
		await _frames(1)
		ui.inspector._on_priority(1)
		ui.inspector._on_priority(3)
		ui.inspector._on_farm_mode(2)
		ui.inspector._on_upgrade()
		ui.inspector._on_buy(&"copper")
		ui.inspector._on_demolish_pressed()
		await _frames(1)
		ui.inspector._on_demolish_cancelled()
	tools.cancel()
	_expect(not ui.inspector.is_open(), "cancel closes the inspector")

	# Hover cards, lenses, notices, banner.
	for id in ContentDB.building_ids():
		ui.dock.show_card_for(String(id))
		await _frames(1)
	for id in ["inspect", "canal", "sluice", "fill", "farm", "demolish"]:
		ui.dock.show_card_for(id)
		await _frames(1)
	for what in [&"barley", &"mudbrick", &"bitumen", &"copper", &"tin", &"bronze", &"silver", &"cedar", &"insight", &"people", &"devotion", &"unrest", &"date", &"river"]:
		ui.top_bar.show_card_for(what)
		await _frames(1)
	ui.hover.hide_card()
	ui.toggle_lens(&"hydrology")
	ui.toggle_lens(&"elevation")
	ui.toggle_lens(&"elevation")
	_expect(ui.lens == &"none", "toggling a lens twice turns it off")
	for kind in [&"info", &"good", &"warning", &"crisis", &"mystery"]:
		sim.notice.emit(kind, "Self-test notice of kind %s." % kind)
	sim.notice.emit(&"info", "Self-test notice of kind info.")
	ui.banner.show_act(3)
	await _frames()

	# Demolish through the tool.
	tools.set_tool(ToolController.DEMOLISH)
	var victim = _first_building(&"house")
	if victim != null:
		var count: int = sim.buildings.size()
		tools.click_tile(Vector2i(victim.x, victim.y))
		_expect(sim.buildings.size() == count - 1, "demolish tool removes the building")
	tools.set_tool(ToolController.INSPECT)

	# Petition modal: pause, put aside, reopen, answer.
	SimClock.set_speed(2)
	ui.show_petition(FAKE_PETITION)
	_expect(ui.modal.is_open() and SimClock.paused, "petition opens and pauses the clock")
	await _frames()
	ui._on_modal_dismissed()
	_expect(not ui.modal.is_open() and not SimClock.paused, "putting it aside restores the running clock")
	_expect(ui._petition_chip.visible, "a reminder chip shows while the petition waits")
	ui._on_petition_chip_pressed()
	_expect(ui.modal.is_open(), "the chip reopens the petition")
	ui._on_modal_option(1)
	_expect(not ui.modal.is_open() and not SimClock.paused, "answering closes the tablet and resumes")

	# Let the real campaign run under the UI (notices, petitions, construction).
	for i in 500:
		sim.step_day()
		if ui.modal.is_open():
			ui._on_modal_option(0)
			if ui.modal.is_open():
				ui._on_modal_dismissed()
		if i % 50 == 0:
			await _frames(1)
	await _frames()
	SimClock.set_paused(true)

	# A new campaign replaces the sim: everything must rebind.
	var replaced = CampaignState.new_campaign(11)
	await _frames()
	_expect(ui.sim == replaced and ui.top_bar.sim == replaced and ui.dock.sim == replaced and ui.tools.sim == replaced and ui.inspector.sim == replaced, "all pieces rebound to the new campaign")
	sim = replaced
	sim.step_day()
	sim.notice.emit(&"good", "Notices reach the HUD after a rebind.")
	await _frames()
	_expect(ui.toasts.get_child_count() > 0, "notices arrive from the new campaign")

	# Campaign end.
	sim.end_campaign(&"defeat_unrest")
	_expect(ui.modal.is_open(), "the end summary opens")
	await _frames()
	ui._on_modal_option(1)
	_expect(not ui.modal.is_open() and SimClock.paused, "staying leaves the clock paused")
	await _frames()

	if _failures.is_empty():
		print("ui_demo selftest: OK")
	else:
		print("ui_demo selftest: FAILED (%d)" % _failures.size())
		for failure in _failures:
			print("  ", failure)
	get_tree().quit(0 if _failures.is_empty() else 1)
