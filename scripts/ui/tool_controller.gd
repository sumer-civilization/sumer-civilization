extends Node
## Player tools on the 3D basin: Inspect, building placement, canal digging / filling, sluice
## gates, the farming-mode brush and demolition.
##
## Each frame the hovered tile is picked through `basin_view.pick_tile` unless the pointer is
## over a Control. Feedback goes through the views' public API (`show_ghost`, `show_cursor`)
## and a small pointer tooltip. Mouse buttons arrive through `_unhandled_input`, so clicks on
## HUD controls never reach the world. Keyboard shortcuts are routed here by game_ui.gd.

const BasinGrid := preload("res://scripts/sim/basin_grid.gd")
const BuildingInstance := preload("res://scripts/sim/building_instance.gd")
const ContentDB := preload("res://scripts/sim/content_db.gd")
const UITheme := preload("res://scripts/ui/ui_theme.gd")
const UIText := preload("res://scripts/ui/ui_text.gd")
const UIUtil := preload("res://scripts/ui/ui_util.gd")

const INSPECT := &"inspect"
const BUILD := &"build"
const CANAL := &"canal"
const SLUICE := &"sluice"
const FILL := &"fill"
const FARM := &"farm"
const DEMOLISH := &"demolish"

const NO_TILE := Vector2i(-1, -1)
const NO_POINTER := Vector2(-1, -1)

const COLOR_VALID := Color("#B5D45A")
const COLOR_INVALID := Color("#E0533A")
const COLOR_WATER := Color("#5FC4C6")
const COLOR_HOVER := Color("#F2C76B")
const COLOR_NEUTRAL := Color("#E8DFCE")
const FARM_COLORS: Array[Color] = [Color("#E8DFCE"), Color("#E8C158"), Color("#A8B84E"), Color("#6FA8E0")]

## Emitted whenever the active tool (or the building type of the build tool) changes.
signal tool_changed(tool: StringName, build_type: StringName)
## Inspect click: id of the clicked building, 0 when empty ground was clicked.
signal building_picked(building_id: int)
## Right click / cancel while already in Inspect (the HUD closes its inspector).
signal dismiss_requested
signal farm_mode_changed(mode: int)

var world                      ## WorldRoot
var sim                        ## GameSim
var tip                        ## scripts/ui/tile_tip.gd instance

var tool: StringName = INSPECT
var build_type: StringName = &""
var rot: int = 0
var farm_mode: int = BasinGrid.FarmMode.BALANCED
## Building outlined while in Inspect mode (the one shown in the inspector), 0 = none.
var selected_building: int = 0
## Demo / test hook: when set (x >= 0) this screen position replaces the mouse and the
## "pointer over UI" check is skipped.
var pointer_override := NO_POINTER

var _enabled := true
var _hover := NO_TILE
var _dirty := true
var _tip_lines: Array = []
var _stroke := false           ## LMB held in a drag-capable tool
var _stroke_last := NO_TILE
var _rmb_down := NO_POINTER
var _ghost_key: Array = []
var _cursor_key: Array = []
var _grid: BasinGrid


func setup(p_world, p_tip) -> void:
	world = p_world
	tip = p_tip


func bind(new_sim) -> void:
	var handlers := {
		&"resources_changed": _mark_dirty,
		&"building_added": _mark_dirty_1,
		&"building_removed": _mark_dirty_1,
		&"building_changed": _mark_dirty_1,
		&"day_advanced": _mark_dirty_1,
	}
	UIUtil.swap_signals(sim, new_sim, handlers)
	var new_grid: BasinGrid = new_sim.grid if new_sim != null else null
	UIUtil.swap_signals(_grid, new_grid, {&"changed": _mark_dirty_1})
	sim = new_sim
	_grid = new_grid
	selected_building = 0
	set_tool(INSPECT)


# --- Public API ----------------------------------------------------------------------------

func set_tool(new_tool: StringName, type: StringName = &"") -> void:
	if new_tool == BUILD and ContentDB.building(type).is_empty():
		new_tool = INSPECT
	if new_tool != BUILD:
		type = &""
	if new_tool == tool and type == build_type:
		return
	if type != build_type:
		rot = 0
	tool = new_tool
	build_type = type
	_stroke = false
	_clear_feedback()
	_dirty = true
	tool_changed.emit(tool, build_type)


func set_farm_mode(mode: int) -> void:
	mode = clampi(mode, BasinGrid.FarmMode.INTENSIVE, BasinGrid.FarmMode.FALLOW)
	if mode == farm_mode:
		return
	farm_mode = mode
	_dirty = true
	farm_mode_changed.emit(farm_mode)


func rotate_tool() -> void:
	if tool == BUILD:
		rot = (rot + 1) % 4
		_dirty = true


## Returns to Inspect; when already inspecting, asks the HUD to dismiss its selection.
func cancel() -> void:
	if tool != INSPECT:
		set_tool(INSPECT)
	else:
		dismiss_requested.emit()


## Disabled while a modal is open: no hover feedback, no clicks.
func set_enabled(value: bool) -> void:
	if _enabled == value:
		return
	_enabled = value
	_stroke = false
	_dirty = true
	if not value:
		_hover = NO_TILE
		_clear_feedback()


func set_selected_building(building_id: int) -> void:
	if selected_building != building_id:
		selected_building = building_id
		_dirty = true


func hovered_tile() -> Vector2i:
	return _hover


# --- Pure helpers (unit-tested) --------------------------------------------------------------

## North-west tile of a footprint of `size` centred on the cursor tile.
static func footprint_origin(tile: Vector2i, size: Vector2i) -> Vector2i:
	return tile - Vector2i((size.x - 1) / 2, (size.y - 1) / 2)


## 4-connected tile path from `from` (excluded) to `to` (included): what a drag paints
## between two pointer samples, without diagonal gaps that would break a canal.
static func tile_path(from: Vector2i, to: Vector2i) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var dx := absi(to.x - from.x)
	var dy := absi(to.y - from.y)
	var sx := signi(to.x - from.x)
	var sy := signi(to.y - from.y)
	var ix := 0
	var iy := 0
	var p := from
	while ix < dx or iy < dy:
		if (1 + 2 * ix) * dy < (1 + 2 * iy) * dx:
			p.x += sx
			ix += 1
		else:
			p.y += sy
			iy += 1
		out.append(p)
	return out


## Tooltip lines ([text, color]) describing one tile in plain language. `info` is
## GameSim.tile_info(); `building_name` is "" when the tile is empty.
static func describe_tile(info: Dictionary, building_name: String = "") -> Array:
	var lines: Array = []
	if info.is_empty():
		return lines
	var elevation := int(info.get("elevation", 0))
	var canal := int(info.get("canal", 0))
	var is_water: bool = info.get("is_river", false) or canal != 0
	if info.get("is_river", false):
		lines.append(["The Euphrates", UITheme.GOLD_BRIGHT])
	elif canal == BasinGrid.Canal.SLUICE_OPEN:
		lines.append(["Sluice gate, open", UITheme.GOLD_BRIGHT])
	elif canal == BasinGrid.Canal.SLUICE_CLOSED:
		lines.append(["Sluice gate, closed", UITheme.GOLD_BRIGHT])
	elif canal != 0:
		lines.append(["Canal", UITheme.GOLD_BRIGHT])
	else:
		lines.append([UIText.elevation_name(elevation), UITheme.GOLD_BRIGHT])
	if is_water:
		var flow := float(info.get("water_flow", 0))
		lines.append(["Water: " + UIText.flow_phrase(flow), UITheme.TEAL_LIGHT.lightened(0.25) if flow > 0.0 else UITheme.TEXT_DIM])
		if not info.get("is_river", false):
			lines.append(["Elevation %d" % elevation, UITheme.TEXT_DIM])
			# A dug canal that stays dry: the sim says why (optional "dry_reason").
			var dry_reason := String(info.get("dry_reason", ""))
			if dry_reason != "" and flow <= 0.0:
				lines.append([dry_reason, UITheme.WARNING])
	else:
		lines.append(["Elevation %d%s%s" % [elevation, UIText.DOT, UIText.elevation_note(elevation)], UITheme.TEXT_DIM])
		var moisture := float(info.get("moisture", 0))
		lines.append([UIText.moisture_phrase(moisture), UITheme.TEAL_LIGHT.lightened(0.25) if moisture > 0.0 else UITheme.TEXT_DIM])
		var salinity := float(info.get("salinity", 0.0))
		var farm := int(info.get("farm_mode", 0))
		if salinity >= 0.01 or farm != 0:
			var severity := UIText.salinity_severity(salinity)
			var salt_color: Color = [UITheme.SALT, UITheme.WARNING, UITheme.CRISIS][severity]
			lines.append([UIText.salinity_phrase(salinity), salt_color])
		if farm > 0 and farm < UIText.FARM_MODE_NAMES.size():
			lines.append(["Farmed: " + UIText.FARM_MODE_NAMES[farm], FARM_COLORS[farm]])
		var depth := float(info.get("flood_depth", 0.0))
		if depth > 0.0:
			lines.append(["Flooded, %.1f levels deep" % depth, UITheme.LAPIS_PALE])
	if building_name != "":
		lines.append([building_name + UIText.DOT + "click to inspect", UITheme.SALT])
	return lines


## Advice from the sim about a legal but unwise placement ("" when there is none, or when
## the sim does not offer `placement_warning`).
static func placement_warning_text(p_sim, type: StringName, x: int, y: int, rotation: int) -> String:
	if p_sim == null or not p_sim.has_method(&"placement_warning"):
		return ""
	var warning: Variant = p_sim.placement_warning(type, x, y, rotation)
	return String(warning) if warning != null else ""


# --- Frame update --------------------------------------------------------------------------

func _process(_delta: float) -> void:
	if sim == null or world == null or not _enabled:
		return
	if _stroke and pointer_override.x < 0.0 and not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		_stroke = false
	var tile := _pick()
	if tile != _hover:
		var previous := _hover
		_hover = tile
		_dirty = true
		if _stroke and tile != NO_TILE:
			_continue_stroke(previous, tile)
	if _dirty:
		_dirty = false
		_update_feedback()
	if tip != null:
		if _tip_lines.is_empty() or _hover == NO_TILE:
			tip.hide_tip()
		else:
			tip.show_lines(_pointer(), _tip_lines)


func _pointer() -> Vector2:
	if pointer_override.x >= 0.0:
		return pointer_override
	return get_viewport().get_mouse_position()


func _pick() -> Vector2i:
	var viewport := get_viewport()
	var pos := _pointer()
	if pointer_override.x < 0.0:
		if viewport.gui_get_hovered_control() != null:
			return NO_TILE
		if not viewport.get_visible_rect().has_point(pos):
			return NO_TILE
	var camera := _camera()
	var view = world.basin_view
	if camera == null or view == null or not is_instance_valid(view) or not view.has_method("pick_tile"):
		return NO_TILE
	var tile: Vector2i = view.pick_tile(camera, pos)
	return tile if BasinGrid.in_bounds(tile.x, tile.y) else NO_TILE


func _camera() -> Camera3D:
	var rig = world.camera_rig
	if rig != null and is_instance_valid(rig) and rig.get("camera") != null:
		return rig.camera
	return get_viewport().get_camera_3d()


func _mark_dirty() -> void:
	_dirty = true
	_ghost_key = []
	_cursor_key = []


func _mark_dirty_1(_arg: Variant = null) -> void:
	_mark_dirty()


# --- Feedback ------------------------------------------------------------------------------

func _update_feedback() -> void:
	_tip_lines = []
	if _hover == NO_TILE:
		_hide_ghost()
		if tool == INSPECT and _selected_rect().size != Vector2i.ZERO:
			_show_cursor(_selected_rect(), COLOR_HOVER)
		else:
			_hide_cursor()
		return
	var x := _hover.x
	var y := _hover.y
	match tool:
		BUILD:
			var def := ContentDB.building(build_type)
			var size := BuildingInstance.rotated_footprint(def, rot)
			var origin := footprint_origin(_hover, size)
			var verdict: Dictionary = sim.can_place(build_type, origin.x, origin.y, rot)
			var ok: bool = verdict.get("ok", false)
			_show_ghost(build_type, origin, rot, ok)
			_show_cursor(Rect2i(origin, size), COLOR_VALID if ok else COLOR_INVALID)
			if not ok:
				_tip_lines.append([String(verdict.get("reason", "Cannot build here.")), COLOR_INVALID.lightened(0.3)])
			else:
				# Legal but unwise (dry terrace, salt, flood reach): say so, do not block.
				var warning := placement_warning_text(sim, build_type, origin.x, origin.y, rot)
				if warning != "":
					_tip_lines.append([warning, UITheme.WARNING])
		CANAL:
			_hide_ghost()
			var verdict: Dictionary = sim.can_dig_canal(x, y)
			var ok: bool = verdict.get("ok", false)
			_show_cursor(Rect2i(_hover, Vector2i.ONE), COLOR_WATER if ok else COLOR_INVALID)
			if not ok:
				_tip_lines.append([String(verdict.get("reason", "Cannot dig here.")), COLOR_INVALID.lightened(0.3)])
		SLUICE:
			_hide_ghost()
			var kind: int = _grid.canal[BasinGrid.idx(x, y)]
			var ok := kind != BasinGrid.Canal.NONE
			_show_cursor(Rect2i(_hover, Vector2i.ONE), COLOR_WATER if ok else COLOR_INVALID)
			match kind:
				BasinGrid.Canal.CANAL:
					_tip_lines.append(["Place a sluice gate", COLOR_NEUTRAL])
				BasinGrid.Canal.SLUICE_OPEN:
					_tip_lines.append(["Gate is open" + UIText.DOT + "click to close", COLOR_NEUTRAL])
				BasinGrid.Canal.SLUICE_CLOSED:
					_tip_lines.append(["Gate is closed" + UIText.DOT + "click to open", COLOR_NEUTRAL])
				_:
					_tip_lines.append(["Sluice gates sit on canal tiles.", COLOR_INVALID.lightened(0.3)])
		FILL:
			_hide_ghost()
			var ok: bool = _grid.has_canal(x, y)
			_show_cursor(Rect2i(_hover, Vector2i.ONE), COLOR_VALID if ok else COLOR_INVALID)
			if not ok:
				_tip_lines.append(["No canal here to fill.", COLOR_INVALID.lightened(0.3)])
		DEMOLISH:
			_hide_ghost()
			var b: BuildingInstance = sim.building(_grid.building_at(x, y))
			if b != null:
				var def := ContentDB.building(b.type)
				_show_cursor(b.rect(def), COLOR_INVALID)
				_tip_lines.append(["Demolish " + String(def.get("name", b.type)), COLOR_INVALID.lightened(0.3)])
			else:
				_show_cursor(Rect2i(_hover, Vector2i.ONE), COLOR_NEUTRAL)
		FARM:
			_hide_ghost()
			var b: BuildingInstance = sim.building(_grid.building_at(x, y))
			if b != null and _is_farm(b):
				_show_cursor(b.rect(ContentDB.building(b.type)), FARM_COLORS[farm_mode])
				if b.farm_mode == farm_mode:
					_tip_lines.append(["Already " + UIText.FARM_MODE_NAMES[farm_mode], UITheme.TEXT_DIM])
				else:
					_tip_lines.append(["Set to " + UIText.FARM_MODE_NAMES[farm_mode], FARM_COLORS[farm_mode]])
			else:
				_show_cursor(Rect2i(_hover, Vector2i.ONE), COLOR_NEUTRAL)
				if b != null:
					_tip_lines.append(["Farming modes apply to barley terraces.", UITheme.TEXT_DIM])
		_:
			_hide_ghost()
			var info: Dictionary = sim.tile_info(x, y)
			var b: BuildingInstance = sim.building(int(info.get("building_id", 0)))
			var building_name := ""
			if b != null:
				var def := ContentDB.building(b.type)
				building_name = String(def.get("name", b.type))
				_show_cursor(b.rect(def), COLOR_HOVER)
			elif _selected_rect().size != Vector2i.ZERO:
				_show_cursor(_selected_rect(), COLOR_HOVER)
			else:
				_show_cursor(Rect2i(_hover, Vector2i.ONE), Color(COLOR_NEUTRAL, 0.6))
			_tip_lines = describe_tile(info, building_name)


func _is_farm(b: BuildingInstance) -> bool:
	return ContentDB.building(b.type).get("placement", {}).get("needs_irrigation", false)


func _selected_rect() -> Rect2i:
	if selected_building == 0 or sim == null:
		return Rect2i()
	var b: BuildingInstance = sim.building(selected_building)
	if b == null:
		return Rect2i()
	return b.rect(ContentDB.building(b.type))


func _show_ghost(type: StringName, origin: Vector2i, rotation: int, valid: bool) -> void:
	var key := [type, origin, rotation, valid]
	if key == _ghost_key:
		return
	_ghost_key = key
	var view = world.building_view
	if view != null and is_instance_valid(view) and view.has_method("show_ghost"):
		view.show_ghost(type, origin.x, origin.y, rotation, valid)


func _hide_ghost() -> void:
	if _ghost_key.is_empty():
		return
	_ghost_key = []
	var view = world.building_view
	if view != null and is_instance_valid(view) and view.has_method("hide_ghost"):
		view.hide_ghost()


func _show_cursor(rect: Rect2i, color: Color) -> void:
	var key := [rect, color]
	if key == _cursor_key:
		return
	_cursor_key = key
	var view = world.basin_view
	if view != null and is_instance_valid(view) and view.has_method("show_cursor"):
		view.show_cursor(rect, color)


func _hide_cursor() -> void:
	if _cursor_key.is_empty():
		return
	_cursor_key = []
	var view = world.basin_view
	if view != null and is_instance_valid(view) and view.has_method("hide_cursor"):
		view.hide_cursor()


func _clear_feedback() -> void:
	_tip_lines = []
	# Force the hide calls through even if nothing is cached as shown.
	_ghost_key = [null]
	_cursor_key = [null]
	if world != null:
		_hide_ghost()
		_hide_cursor()
	if tip != null:
		tip.hide_tip()


# --- Input ---------------------------------------------------------------------------------

func _unhandled_input(event: InputEvent) -> void:
	if not _enabled or sim == null or world == null:
		return
	var mb := event as InputEventMouseButton
	if mb == null:
		return
	if mb.button_index == MOUSE_BUTTON_LEFT:
		if mb.pressed:
			_hover = _pick()
			_dirty = true
			if _hover != NO_TILE and _primary(_hover):
				get_viewport().set_input_as_handled()
		else:
			_stroke = false
	elif mb.button_index == MOUSE_BUTTON_RIGHT:
		if mb.pressed:
			_rmb_down = mb.position
		elif _rmb_down.x >= 0.0:
			# A right *click* cancels; a right drag is left to the camera.
			var was_click := _rmb_down.distance_to(mb.position) < 8.0
			_rmb_down = NO_POINTER
			if was_click:
				if tool != INSPECT:
					get_viewport().set_input_as_handled()
				cancel()


## Demo / test hook: performs the primary (left-click) action on a tile.
func click_tile(tile: Vector2i) -> bool:
	return _primary(tile)


## Primary action on `tile`. Returns true when the click was meant for the tool.
func _primary(tile: Vector2i) -> bool:
	match tool:
		BUILD:
			var def := ContentDB.building(build_type)
			var size := BuildingInstance.rotated_footprint(def, rot)
			_apply_at(tile)
			if size == Vector2i.ONE:
				_begin_stroke(tile)
			return true
		CANAL, FILL, FARM:
			_apply_at(tile)
			_begin_stroke(tile)
			return true
		SLUICE, DEMOLISH:
			_apply_at(tile)
			return true
		_:
			var building_id: int = _grid.building_at(tile.x, tile.y)
			building_picked.emit(building_id)
			return building_id != 0


func _begin_stroke(tile: Vector2i) -> void:
	_stroke = true
	_stroke_last = tile


func _continue_stroke(previous: Vector2i, tile: Vector2i) -> void:
	var from := _stroke_last if _stroke_last != NO_TILE else previous
	if from == NO_TILE:
		from = tile
	# Building strokes may hop (walls around a corner); canal strokes stay 4-connected.
	for step in tile_path(from, tile):
		_apply_at(step)
	_stroke_last = tile


## Applies the active tool to one tile (shared by clicks and drag strokes).
func _apply_at(tile: Vector2i) -> void:
	var x := tile.x
	var y := tile.y
	match tool:
		BUILD:
			var size := BuildingInstance.rotated_footprint(ContentDB.building(build_type), rot)
			var origin := footprint_origin(tile, size)
			sim.place_building(build_type, origin.x, origin.y, rot)
		CANAL:
			sim.dig_canal(x, y)
		FILL:
			sim.fill_canal(x, y)
		SLUICE:
			var kind: int = _grid.canal[BasinGrid.idx(x, y)]
			if kind == BasinGrid.Canal.CANAL:
				sim.place_sluice(x, y)
			elif kind != BasinGrid.Canal.NONE:
				sim.toggle_sluice(x, y)
		DEMOLISH:
			var building_id: int = _grid.building_at(x, y)
			if building_id != 0:
				sim.demolish(building_id)
		FARM:
			var b: BuildingInstance = sim.building(_grid.building_at(x, y))
			if b != null and _is_farm(b) and b.farm_mode != farm_mode:
				sim.set_farm_mode(b.id, farm_mode)
	_mark_dirty()
