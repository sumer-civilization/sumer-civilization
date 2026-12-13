extends Node
## Visual demo of the in-game UI: runs the real world scene and forces UI states that cannot
## be reached by hand in a screenshot run. States are picked with user args (comma-separated):
##
##   tools/shot.sh res://tests/visual/ui_demo.tscn .shots/ui_build.png 30 --state=build
##   ... --state=petition            ... --state=inspector,toasts,lens
##
##   build | build_invalid | canal | sluice | farm | demolish   tool selected, pointer forced
##   inspector | inspector_farm | inspector_quay | inspector_ziggurat | inspector_barge |
##   inspector_granary | confirm
##   toasts | banner | banner_event | petition
##   decrees | decrees_confirm | decrees_enacted               Book of Royal Decrees
##   edubba | edubba_studying | chronicle | chronicle_kinds    (use --days=N --ruler for content)
##   menu | menu_save | menu_load | menu_leave                 system menu pages
##   events | hover_event | hover_research | hover_court       omens strip and court keys
##   victory | defeat | stele_aside                            end-of-campaign stele
##   petition_over_book                                        tablet stacked on a screen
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
const CourtPanel := preload("res://scripts/ui/court_panel.gd")
const SystemMenu := preload("res://scripts/ui/system_menu.gd")
const SteleScreen := preload("res://scripts/ui/stele_screen.gd")
const EdubbaScreen := preload("res://scripts/ui/edubba_screen.gd")
const PauseLock := preload("res://scripts/ui/pause_lock.gd")

## The demo never writes into the player's King List.
const DEMO_KING_LIST := "user://king_list_demo.json"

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
	KingList.path = DEMO_KING_LIST
	KingList.reload()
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
	# A real petition raised during --days would sit on top of every screen state.
	if ui.modal.is_open() and not states.has("selftest"):
		ui._on_modal_dismissed()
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
		"inspector_barge":
			sim.flags["ark_unlocked"] = true   # the demo skips the Ark Hull Waterproofing teaching
			_inspect(&"great_barge")
		"inspector_granary":
			_inspect(&"granary")
		"confirm":
			ui.inspector._on_demolish_pressed()
		"toasts":
			sim.notice.emit(&"info", "A caravan from Nippur has arrived at the gate.")
			sim.notice.emit(&"good", "The Brick Kiln is complete.")
			sim.notice.emit(&"warning", "The granary holds only nine days of barley.")
			sim.notice.emit(&"crisis", "The eastern terraces are salt-crusted. Flush them fallow or lose the harvest.")
		"banner":
			ui.banner.show_act(2)
		"banner_event":
			ui.banner.show_event(_event_public(&"gu_edin_drought"))
		"petition":
			ui.show_petition(FAKE_PETITION)
		"decrees":
			_wet_the_clay()
			ui.open_screen(CourtPanel.DECREES)
		"decrees_confirm":
			_wet_the_clay()
			ui.open_screen(CourtPanel.DECREES)
			var options: Array = sim.decrees.dilemma(StringName(ui.decree_book.selected)).get("options", [])
			if not options.is_empty():
				ui.decree_book.request_carve(String(options[0].get("id", "")))
		"decrees_enacted":
			_wet_the_clay()
			var carved := _carve_first()
			ui.decree_book.open_on(carved)
		"edubba":
			sim.add_resource(&"insight", 40.0)
			ui.open_screen(CourtPanel.EDUBBA)
		"edubba_studying":
			sim.add_resource(&"insight", 40.0)
			_study_first()
			for i in 30:
				sim.step_day()
			if ui.modal.is_open():
				ui._on_modal_dismissed()   # a real petition arrived meanwhile: let the court wait
			ui.open_screen(CourtPanel.EDUBBA)
		"chronicle":
			ui.open_screen(CourtPanel.CHRONICLE)
		"chronicle_kinds":
			# One line of every kind the region, expedition, economy and military code writes.
			sim.add_chronicle(&"diplomacy", "A water-sharing pact was sealed in clay with Ur-Zababa of Kish and sworn before Utu.")
			sim.add_chronicle(&"expedition", "The Cedar Forest: forty men went up the Euphrates with axes and came home with nine great logs.")
			sim.add_chronicle(&"battle", "Raiders of Umma were thrown back from the rampart. Six of the levy fell.")
			sim.add_chronicle(&"monument", "Year %d: tier 2 of the Great Ziggurat rose above the city." % sim.year())
			sim.add_chronicle(&"famine", "Year %d: famine came to the city; the granaries stood empty." % sim.year())
			sim.add_chronicle(&"army", "Year %d: unpaid and unfed, soldiers slipped away from the wall by night." % sim.year())
			sim.add_chronicle(&"ark", "Year %d: the keel of the Great Barge was laid on the slip." % sim.year())
			ui.open_screen(CourtPanel.CHRONICLE)
		"menu":
			ui.open_screen(CourtPanel.MENU)
		"menu_save":
			ui.open_screen(CourtPanel.MENU)
			ui.system_menu.show_page(SystemMenu.PAGE_SAVE)
		"menu_load":
			ui.open_screen(CourtPanel.MENU)
			ui.system_menu.show_page(SystemMenu.PAGE_LOAD)
		"menu_leave":
			ui.open_screen(CourtPanel.MENU)
			ui.system_menu._ask_leave(true)
		"events":
			_wet_the_clay()
			sim.add_resource(&"insight", 20.0)
			sim.timeline.start_event(sim, &"gu_edin_drought")
			ui.events_strip.refresh()
			ui.court.refresh()
		"hover_event":
			ui.events_strip.refresh()
			ui.events_strip.show_card_for("event:gu_edin_drought")
		"hover_research":
			ui.events_strip.refresh()
			ui.events_strip.show_card_for("research")
		"hover_court":
			ui.court.show_card_for(CourtPanel.DECREES)
		"victory":
			sim.end_campaign(&"victory_ziggurat")
		"defeat":
			sim.end_campaign(&"defeat_unrest")
		"stele_aside":
			sim.end_campaign(&"defeat_unrest")
			ui.stele.handle_cancel()
		"petition_over_book":
			_wet_the_clay()
			ui.open_screen(CourtPanel.DECREES)
			ui.show_petition(FAKE_PETITION)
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


## Makes a decree carvable today (the demo may reach into the sim; the UI never does).
func _wet_the_clay() -> void:
	sim.decrees.next_available_day = mini(sim.decrees.next_available_day, int(sim.day))
	ui.court.refresh()


## Carves the first option that can be carved today. Returns the dilemma id ("" if none).
func _carve_first() -> String:
	for def: Dictionary in sim.decrees.all_dilemmas():
		var id := String(def.get("id", ""))
		for option: Dictionary in def.get("options", []):
			var option_id := String(option.get("id", ""))
			if sim.decrees.why_not(sim, StringName(id), StringName(option_id)) == "":
				if ui.decree_book.confirm_carve(id, option_id):
					return id
	return ""


## Starts studying the first tablet that can be studied. Returns its id ("" if none).
func _study_first() -> String:
	for def: Dictionary in sim.techs.all_techs():
		var id := StringName(String(def.get("id", "")))
		if sim.techs.can_research(sim, id) and sim.techs.start_research(sim, id):
			return String(id)
	return ""


func _event_public(event_id: StringName) -> Dictionary:
	var def: Dictionary = sim.timeline.event_def(event_id)
	return {"id": String(event_id), "name": String(def.get("name", event_id)), "description": String(def.get("description", ""))}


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

	await _selftest_screens()

	if _failures.is_empty():
		print("ui_demo selftest: OK")
	else:
		print("ui_demo selftest: FAILED (%d)" % _failures.size())
		for failure in _failures:
			print("  ", failure)
	get_tree().quit(0 if _failures.is_empty() else 1)


## Strategy screens, the system menu, stacking with the tablet, and the stele.
func _selftest_screens() -> void:
	ui.tools.set_tool(ToolController.INSPECT)
	ui.inspector.close()
	SimClock.set_speed(2)
	_expect(not SimClock.paused and not ui.overlay_open(), "the clock runs before any screen opens")

	# Book of Royal Decrees: attention, two-step carving, cancel order.
	_expect(not ui.court.has_attention(CourtPanel.DECREES), "the decree key is quiet while the clay is dry")
	_wet_the_clay()
	_expect(ui.court.has_attention(CourtPanel.DECREES), "the decree key asks for attention when a decree can be carved")
	ui.open_screen(CourtPanel.DECREES)
	await _frames()
	_expect(ui.decree_book.is_open() and SimClock.paused, "the book opens and pauses the clock")
	_expect(not ui.tools._enabled, "world tools are off under a screen")
	for def: Dictionary in sim.decrees.all_dilemmas():
		ui.decree_book.select(String(def.get("id", "")))
		await _frames(1)
	var before: int = sim.decrees.history.size()
	var target := ""
	var target_option := ""
	for def: Dictionary in sim.decrees.all_dilemmas():
		for option: Dictionary in def.get("options", []):
			if target == "" and sim.decrees.why_not(sim, StringName(String(def["id"])), StringName(String(option["id"]))) == "":
				target = String(def["id"])
				target_option = String(option["id"])
	_expect(target != "", "some decree can be carved")
	ui.decree_book.select(target)
	ui.decree_book.request_carve(target_option)
	await _frames(1)
	_expect(sim.decrees.history.size() == before, "the first press only asks for confirmation")
	_expect(ui.handle_cancel() and ui.decree_book.is_open(), "Esc withdraws the confirmation, not the book")
	ui.decree_book.request_carve(target_option)
	_expect(ui.decree_book.confirm_carve(target, target_option), "the second press carves the decree")
	_expect(sim.decrees.history.size() == before + 1 and String(sim.decrees.chosen(StringName(target))) == target_option, "the decree is in the book's history")
	_expect(not ui.court.has_attention(CourtPanel.DECREES), "attention clears once the decree is carved")
	await _frames()

	# A petition arriving over the open book must not disturb the pause state.
	ui.show_petition(FAKE_PETITION)
	_expect(ui.modal.is_open() and ui.decree_book.is_open() and SimClock.paused, "the tablet stacks on the book")
	_expect(ui.handle_cancel() and ui.system_menu.is_open(), "Esc on a tablet that demands an answer opens the archive")
	_expect(ui.handle_cancel() and not ui.system_menu.is_open(), "Esc closes the archive again")
	ui._on_modal_option(1)
	_expect(not ui.modal.is_open() and ui.decree_book.is_open() and SimClock.paused, "answering leaves the book open and the clock stopped")
	_expect(ui.handle_cancel() and not ui.decree_book.is_open(), "Esc closes the book")
	_expect(not SimClock.paused, "closing the last overlay restores the running clock")

	# Reverse order: screen closed first, tablet second.
	ui.open_screen(CourtPanel.CHRONICLE)
	ui.show_petition(FAKE_PETITION)
	ui.chronicle.close()
	_expect(SimClock.paused, "the clock stays stopped while the tablet is still open")
	ui._on_modal_option(1)
	_expect(not SimClock.paused and not ui.overlay_open(), "the clock resumes when the tablet closes last")

	# Edubba: study, switch, set aside.
	sim.add_resource(&"insight", 30.0)
	ui.open_screen(CourtPanel.EDUBBA)
	await _frames()
	_expect(ui.edubba.is_open() and SimClock.paused, "the Edubba opens and pauses")
	var ready := ""
	for def: Dictionary in sim.techs.all_techs():
		var id := String(def.get("id", ""))
		ui.edubba.select(id)
		if ready == "" and ui.edubba.state_of(id) == EdubbaScreen.READY:
			ready = id
	await _frames(1)
	_expect(ready != "", "some tablet is ready to study")
	ui.edubba.select(ready)
	ui.edubba.act_on_selected()
	_expect(String(sim.techs.current) == ready and ui.edubba.state_of(ready) == EdubbaScreen.STUDYING, "the selected tablet is being studied")
	ui.events_strip.refresh()
	_expect(ui.events_strip._keys.has("research"), "the HUD shows the current research chip")
	ui.edubba.act_on_selected()
	_expect(String(sim.techs.current) == "", "pressing again sets the tablet aside")
	ui.edubba.act_on_selected()
	ui.open_screen(CourtPanel.CHRONICLE)
	_expect(ui.chronicle.is_open() and not ui.edubba.is_open(), "strategy screens replace one another")
	sim.add_chronicle(&"event", "Self-test line for the chronicle.")
	await _frames()
	ui.open_screen(CourtPanel.CHRONICLE)
	_expect(not ui.chronicle.is_open() and not SimClock.paused, "the same key closes the screen and time resumes")

	# Omens strip and the banner for a great event.
	sim.timeline.start_event(sim, &"gu_edin_drought")
	ui.events_strip.refresh()
	_expect(ui.events_strip._keys.has("event:gu_edin_drought"), "an active event shows in the strip")
	ui.events_strip.show_card_for("event:gu_edin_drought")
	ui.events_strip.show_card_for("research")
	_expect(ui.banner.visible, "a great event raises the banner")
	await _frames()
	ui.hover.hide_card()

	# System menu: pages, a named save, Esc order; Esc with nothing selected opens it.
	_expect(ui.handle_cancel() and ui.system_menu.is_open() and SimClock.paused, "Esc with nothing selected opens the system menu")
	for page in [SystemMenu.PAGE_SAVE, SystemMenu.PAGE_LOAD, SystemMenu.PAGE_MAIN]:
		ui.system_menu.show_page(page)
		await _frames(1)
	ui.system_menu.show_page(SystemMenu.PAGE_SAVE)
	var toasts_before: int = ui.toasts.get_child_count()
	_expect(ui.system_menu.save_to("selftest_slot"), "saving to a named slot succeeds")
	_expect(SaveManager.has_slot("selftest_slot"), "the slot exists on disk")
	_expect(ui.toasts.get_child_count() > toasts_before, "saving raises a toast")
	SaveManager.delete_slot("selftest_slot")
	ui.system_menu._ask_leave(true)
	_expect(ui.handle_cancel() and ui.system_menu.is_open() and ui.system_menu.page == SystemMenu.PAGE_MAIN, "Esc steps back to the menu's first page")
	_expect(ui.handle_cancel() and not ui.system_menu.is_open() and not SimClock.paused, "Esc closes the menu and time resumes")
	ui.tools.set_tool(ToolController.CANAL)
	_expect(ui.handle_cancel() and ui.tools.tool == ToolController.INSPECT and not ui.system_menu.is_open(), "Esc cancels the tool before opening the menu")

	# A new campaign while a screen is open: everything closes and rebinds.
	ui.open_screen(CourtPanel.DECREES)
	var again = CampaignState.new_campaign(12)
	await _frames()
	sim = again
	_expect(not ui.overlay_open() and ui.decree_book.sim == again and ui.edubba.sim == again and ui.chronicle.sim == again and ui.events_strip.sim == again and ui.court.sim == again, "screens rebind to the new campaign")
	_expect(SimClock.paused and not PauseLock.is_held(), "a new campaign starts paused with no pause lock left behind")

	# Campaign end: the stele, the King List, staying to survey.
	for i in 40:
		sim.step_day()
	var list_before: int = KingList.size()
	SimClock.set_speed(1)
	sim.end_campaign(&"defeat_unrest")
	await _frames()
	_expect(ui.stele.is_open() and SimClock.paused, "the stele opens when the campaign ends")
	_expect(KingList.size() == list_before + 1, "the reign is engraved into the King List")
	_expect(String(ui.stele.summary.get("outcome", "")) == "defeat_unrest" and int(ui.stele.summary.get("years", 0)) == 1, "the stele shows the reign's summary")
	ui.open_screen(CourtPanel.DECREES)
	_expect(not ui.decree_book.is_open(), "no screen opens over the stele")
	_expect(ui.handle_cancel() and not ui.stele.is_open() and SimClock.paused, "staying puts the stele aside and leaves the clock paused")
	_expect(ui._stele_chip.visible, "a chip offers the stele again")
	ui._on_stele_chip_pressed()
	await _frames()
	_expect(ui.stele.is_open() and KingList.size() == list_before + 1, "reading the stele again does not engrave it twice")
	ui.stele.handle_cancel()
	KingList.clear()
	await _frames()
