extends PanelContainer
## Building inspector: opened by clicking a building with the Inspect tool. Shows what the
## building is doing in plain words and hosts its controls (farming mode, job priority,
## upgrade, quay purchases, building orders such as launching the Great Barge, demolish).
## Rows are created once; refresh() only updates text, colours and visibility (the Great
## Barge ledger and the orders are rebuilt when their content changes).

const UITheme := preload("res://scripts/ui/ui_theme.gd")
const UIText := preload("res://scripts/ui/ui_text.gd")
const UIUtil := preload("res://scripts/ui/ui_util.gd")
const Icon := preload("res://scripts/ui/icon.gd")
const Meter := preload("res://scripts/ui/meter.gd")
const BasinGrid := preload("res://scripts/sim/basin_grid.gd")
const BuildingInstance := preload("res://scripts/sim/building_instance.gd")
const ContentDB := preload("res://scripts/sim/content_db.gd")
const ToolController := preload("res://scripts/ui/tool_controller.gd")
const EconomyText := preload("res://scripts/ui/economy_text.gd")

const PANEL_WIDTH := 304.0
const REFRESH_INTERVAL := 0.2
const BUY_AMOUNT := 10.0
const TRADE_GOODS: Array[StringName] = [&"copper", &"tin", &"cedar"]
const ARK_TYPE := &"great_barge"
## Building orders that cannot be undone: asked twice. id -> [yes, no].
const CONFIRM_ACTIONS := {"launch": ["Cast off", "Not yet"]}

const STATUS_TEXT := {
	"under_construction": ["Under construction", "warning"],
	"no_materials": ["Work has stopped: the stores have run out of materials", "warning"],
	"afloat": ["Afloat on her slip: provision and launch her", "gold"],
	"launched": ["Launched: she rides the flood", "good"],
	"flooded": ["Flooded: nothing works under water", "crisis"],
	"closed": ["Closed: job priority is Off", "dim"],
	"unstaffed": ["No workers: every hand is busy elsewhere", "warning"],
	"fallow": ["Lying fallow, flushing out salt", "info"],
	"dry": ["Dry: no water reaches the field", "warning"],
	"no_inputs": ["Waiting for materials", "warning"],
	"on_strike": ["On strike: Unrest is too high", "crisis"],
	"upgrading": ["Working while builders raise the next level", "good"],
	"working": ["Working", "good"],
	"idle": ["", "dim"],
}

signal closed
signal opened(building_id: int)

var sim
var building_id: int = 0

var _dirty := false
var _cooldown := 0.0
var _confirming := false
var pending_action := ""          ## building order waiting for its "are you sure"

var _icon: Icon
var _name_label: Label
var _sumerian_label: Label
var _level_label: Label
var _status_label: Label
var _progress_box: VBoxContainer
var _progress_caption: Label
var _progress_bar: ProgressBar
var _materials_label: Label
var _workers_row: HBoxContainer
var _workers_label: Label
var _production_label: Label
var _farm_box: VBoxContainer
var _farm_buttons: Array[Button] = []
var _salt_meter: Meter
var _salt_label: Label
var _water_meter: Meter
var _water_label: Label
var _yield_label: Label
var _priority_box: VBoxContainer
var _priority_caption: Label
var _priority_buttons: Array[Button] = []
var _trade_box: VBoxContainer
var _trade_buttons: Dictionary = {}   ## resource id -> Button
var _trade_rows: Dictionary = {}      ## resource id -> HBoxContainer
var _trade_stock: Dictionary = {}     ## resource id -> Label
var _trade_reason: Label
var _ark_box: VBoxContainer
var _ark_stage_row: HBoxContainer
var _ark_grid: GridContainer
var _ark_note: Label
var _ark_key := ""                ## signature of the ledger currently built
var _upgrade_box: VBoxContainer
var _upgrade_button: Button
var _upgrade_cost: Label
var _upgrade_reason: Label
var _actions_box: VBoxContainer
var _actions_key := ""            ## signature of the action list currently built
var _demolish_button: Button
var _confirm_box: VBoxContainer
var _confirm_label: Label


func setup() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	custom_minimum_size = Vector2(PANEL_WIDTH, 0)
	visible = false
	var box := VBoxContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_theme_constant_override(&"separation", 7)
	add_child(box)

	# Header
	var head := HBoxContainer.new()
	head.mouse_filter = Control.MOUSE_FILTER_IGNORE
	head.add_theme_constant_override(&"separation", 10)
	_icon = Icon.new(&"house", 34)
	_icon.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	head.add_child(_icon)
	var names := VBoxContainer.new()
	names.mouse_filter = Control.MOUSE_FILTER_IGNORE
	names.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	names.add_theme_constant_override(&"separation", -1)
	_name_label = UITheme.label("", 15, UITheme.GOLD_BRIGHT, UITheme.display(700))
	_name_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	names.add_child(_name_label)
	_sumerian_label = UITheme.label("", UITheme.FONT_SMALL, UITheme.TEXT_DIM, UITheme.body_italic())
	names.add_child(_sumerian_label)
	head.add_child(names)
	var close_button := Button.new()
	close_button.theme_type_variation = &"HudButton"
	close_button.focus_mode = Control.FOCUS_NONE
	close_button.custom_minimum_size = Vector2(26, 26)
	close_button.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	var close_icon := Icon.new(&"close", 14, UITheme.TEXT_DIM)
	close_icon.position = Vector2(6, 6)
	close_icon.size = Vector2(14, 14)
	close_button.add_child(close_icon)
	close_button.pressed.connect(close)
	head.add_child(close_button)
	box.add_child(head)

	_level_label = UITheme.label("", UITheme.FONT_SMALL, UITheme.TEXT_DIM, UITheme.body(600))
	box.add_child(_level_label)
	box.add_child(UITheme.h_rule(UITheme.GOLD_DIM))

	_status_label = UITheme.label("", UITheme.FONT_BODY - 1, UITheme.SALT, UITheme.body(600))
	_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_status_label)

	_progress_box = VBoxContainer.new()
	_progress_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_progress_box.add_theme_constant_override(&"separation", 3)
	_progress_caption = UITheme.label("", UITheme.FONT_SMALL, UITheme.TEXT_DIM)
	_progress_box.add_child(_progress_caption)
	_progress_bar = ProgressBar.new()
	_progress_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_progress_bar.show_percentage = false
	_progress_bar.max_value = 1.0
	_progress_bar.step = 0.001
	_progress_bar.custom_minimum_size = Vector2(0, 8)
	_progress_box.add_child(_progress_bar)
	_materials_label = UITheme.label("", UITheme.FONT_SMALL, UITheme.TEXT_DIM)
	_materials_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_progress_box.add_child(_materials_label)
	box.add_child(_progress_box)

	_workers_row = HBoxContainer.new()
	_workers_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_workers_row.add_child(Icon.new(&"citizen", 16))
	_workers_label = UITheme.label("", UITheme.FONT_BODY - 1, UITheme.SALT, UITheme.numeric(600))
	_workers_row.add_child(_workers_label)
	box.add_child(_workers_row)

	_production_label = UITheme.label("", UITheme.FONT_BODY - 1, UITheme.SALT)
	_production_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_production_label)

	_build_farm_section(box)
	_build_priority_section(box)
	_build_trade_section(box)
	_build_upgrade_section(box)
	_build_ark_section(box)
	_actions_box = _section(box, "Orders")
	_actions_box.visible = false
	_build_demolish_section(box)


func _section(parent: Control, caption: String) -> VBoxContainer:
	var section := VBoxContainer.new()
	section.mouse_filter = Control.MOUSE_FILTER_IGNORE
	section.add_theme_constant_override(&"separation", 5)
	section.add_child(UITheme.h_rule())
	if caption != "":
		section.add_child(UITheme.label(caption.to_upper(), UITheme.FONT_TINY, UITheme.TEXT_DIM, UITheme.caption()))
	parent.add_child(section)
	return section


func _segmented(parent: Control, texts: Array, handler: Callable, first_value: int) -> Array[Button]:
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override(&"separation", 3)
	var buttons: Array[Button] = []
	for i in texts.size():
		var button := Button.new()
		button.text = String(texts[i])
		button.toggle_mode = true
		button.focus_mode = Control.FOCUS_NONE
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.add_theme_font_size_override(&"font_size", UITheme.FONT_SMALL)
		button.pressed.connect(handler.bind(first_value + i))
		row.add_child(button)
		buttons.append(button)
	parent.add_child(row)
	return buttons


func _reading(parent: Control, caption: String, color: Color) -> Array:
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override(&"separation", 8)
	var name_label := UITheme.label(caption, UITheme.FONT_SMALL, UITheme.TEXT_DIM)
	name_label.custom_minimum_size = Vector2(64, 0)
	row.add_child(name_label)
	var meter := Meter.new(96.0, 6.0)
	meter.threshold = -1.0
	meter.fill_color = color
	meter.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(meter)
	var value := UITheme.label("", UITheme.FONT_SMALL, UITheme.SALT, UITheme.numeric(600))
	value.custom_minimum_size = Vector2(34, 0)
	value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(value)
	parent.add_child(row)
	return [meter, value]


func _build_farm_section(box: Control) -> void:
	_farm_box = _section(box, "Farming mode")
	_farm_buttons = _segmented(_farm_box, ["Intensive", "Balanced", "Fallow Flush"], _on_farm_mode, 1)
	for i in _farm_buttons.size():
		_farm_buttons[i].add_theme_color_override(&"font_pressed_color", ToolController.FARM_COLORS[i + 1])
		_farm_buttons[i].add_theme_color_override(&"font_hover_pressed_color", ToolController.FARM_COLORS[i + 1])
	var salt := _reading(_farm_box, "Soil salt", UITheme.SALT)
	_salt_meter = salt[0]
	_salt_meter.threshold = 25.0
	_salt_meter.over_color = UITheme.CRISIS
	_salt_label = salt[1]
	var water := _reading(_farm_box, "Water", UITheme.TEAL_LIGHT)
	_water_meter = water[0]
	_water_label = water[1]
	_yield_label = UITheme.label("", UITheme.FONT_SMALL, UITheme.TEXT_DIM)
	_yield_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_farm_box.add_child(_yield_label)


func _build_priority_section(box: Control) -> void:
	_priority_box = _section(box, "")
	_priority_caption = UITheme.label("", UITheme.FONT_TINY, UITheme.TEXT_DIM, UITheme.caption())
	_priority_box.add_child(_priority_caption)
	_priority_buttons = _segmented(_priority_box, UIText.PRIORITY_NAMES, _on_priority, 0)


func _build_trade_section(box: Control) -> void:
	_trade_box = _section(box, "Buy from the barges")
	for id in TRADE_GOODS:
		var row := HBoxContainer.new()
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_theme_constant_override(&"separation", 8)
		var button := Button.new()
		button.name = "Buy_" + String(id)
		button.focus_mode = Control.FOCUS_NONE
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.add_theme_font_size_override(&"font_size", UITheme.FONT_SMALL)
		button.pressed.connect(_on_buy.bind(id))
		row.add_child(button)
		# What the stall still holds: the bazaar sells little and restocks slowly.
		var stock := UITheme.label("", UITheme.FONT_SMALL, UITheme.TEXT_DIM, UITheme.numeric(600))
		stock.name = "Stock"
		stock.custom_minimum_size = Vector2(44, 0)
		stock.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		row.add_child(stock)
		_trade_box.add_child(row)
		_trade_rows[id] = row
		_trade_buttons[id] = button
		_trade_stock[id] = stock
	_trade_reason = UITheme.label("", UITheme.FONT_SMALL, UITheme.WARNING)
	_trade_reason.name = "Reason"
	_trade_reason.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_trade_box.add_child(_trade_reason)


## The Great Barge: hull stages, who and what goes aboard, the tablets of the Me.
func _build_ark_section(box: Control) -> void:
	_ark_box = _section(box, "The Great Barge")
	_ark_box.visible = false
	_ark_stage_row = HBoxContainer.new()
	_ark_stage_row.name = "Stages"
	_ark_stage_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ark_stage_row.add_theme_constant_override(&"separation", 5)
	_ark_box.add_child(_ark_stage_row)
	_ark_grid = GridContainer.new()
	_ark_grid.name = "Ledger"
	_ark_grid.columns = 2
	_ark_grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ark_grid.add_theme_constant_override(&"h_separation", 10)
	_ark_grid.add_theme_constant_override(&"v_separation", 2)
	_ark_box.add_child(_ark_grid)
	_ark_note = UITheme.label("", UITheme.FONT_SMALL, UITheme.TEXT_DIM)
	_ark_note.name = "Note"
	_ark_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_ark_box.add_child(_ark_note)


func _build_upgrade_section(box: Control) -> void:
	_upgrade_box = _section(box, "")
	_upgrade_button = Button.new()
	_upgrade_button.theme_type_variation = &"LapisButton"
	_upgrade_button.focus_mode = Control.FOCUS_NONE
	_upgrade_button.pressed.connect(_on_upgrade)
	_upgrade_box.add_child(_upgrade_button)
	_upgrade_cost = UITheme.label("", UITheme.FONT_SMALL, UITheme.TEXT_DIM)
	_upgrade_cost.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_upgrade_box.add_child(_upgrade_cost)
	_upgrade_reason = UITheme.label("", UITheme.FONT_SMALL, UITheme.WARNING)
	_upgrade_reason.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_upgrade_box.add_child(_upgrade_reason)


func _build_demolish_section(box: Control) -> void:
	var section := _section(box, "")
	_demolish_button = Button.new()
	_demolish_button.text = "Demolish"
	_demolish_button.theme_type_variation = &"DangerButton"
	_demolish_button.focus_mode = Control.FOCUS_NONE
	_demolish_button.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_demolish_button.pressed.connect(_on_demolish_pressed)
	section.add_child(_demolish_button)
	_confirm_box = VBoxContainer.new()
	_confirm_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_confirm_box.visible = false
	_confirm_label = UITheme.label("", UITheme.FONT_SMALL, UITheme.SALT)
	_confirm_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_confirm_box.add_child(_confirm_label)
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var yes := Button.new()
	yes.text = "Pull it down"
	yes.theme_type_variation = &"DangerButton"
	yes.focus_mode = Control.FOCUS_NONE
	yes.pressed.connect(_on_demolish_confirmed)
	row.add_child(yes)
	var no := Button.new()
	no.text = "Keep it"
	no.focus_mode = Control.FOCUS_NONE
	no.pressed.connect(_on_demolish_cancelled)
	row.add_child(no)
	_confirm_box.add_child(row)
	section.add_child(_confirm_box)


# --- Binding -------------------------------------------------------------------------------

func bind(new_sim) -> void:
	UIUtil.swap_signals(sim, new_sim, {
		&"resources_changed": mark_dirty,
		&"workforce_changed": mark_dirty,
		&"day_advanced": _on_sim_event,
		&"building_changed": _on_sim_event,
		&"building_removed": _on_building_removed,
	})
	sim = new_sim
	close()


func mark_dirty() -> void:
	_dirty = true


func _on_sim_event(_arg: Variant = null) -> void:
	_dirty = true


func _on_building_removed(b: Variant) -> void:
	if b != null and b.id == building_id:
		close()


func _process(delta: float) -> void:
	_cooldown -= delta
	if visible and _dirty and _cooldown <= 0.0:
		refresh()


# --- Public API ----------------------------------------------------------------------------

func is_open() -> bool:
	return visible and building_id != 0


func open(p_building_id: int) -> void:
	if sim == null or sim.building(p_building_id) == null:
		close()
		return
	building_id = p_building_id
	_confirming = false
	pending_action = ""
	visible = true
	refresh()
	opened.emit(building_id)


func close() -> void:
	var was_open := building_id != 0
	building_id = 0
	visible = false
	_confirming = false
	pending_action = ""
	if was_open:
		closed.emit()


# --- Refresh -------------------------------------------------------------------------------

func _has(method: StringName) -> bool:
	return sim != null and sim.has_method(method)


func refresh() -> void:
	_dirty = false
	_cooldown = REFRESH_INTERVAL
	if sim == null or building_id == 0:
		return
	var b: BuildingInstance = sim.building(building_id)
	if b == null:
		close()
		return
	var def := ContentDB.building(b.type)
	var report: Dictionary = sim.building_report(building_id) if _has(&"building_report") else {}
	var max_level := int(def.get("max_level", 1))
	var levels: Array = def.get("levels", [])
	var upgrading: bool = b.get("upgrading") == true or (b.upgrade_progress > 0.0 and b.upgrade_progress < 1.0)

	_icon.icon_id = b.type
	_name_label.text = String(def.get("name", b.type))
	_sumerian_label.text = String(def.get("sumerian", ""))
	var level_name := _level_name(levels, b.level)
	if max_level > 1:
		_level_label.text = "%s%sLevel %d of %d" % [level_name, UIText.DOT if level_name != "" else "", b.level, max_level]
	else:
		_level_label.text = UIText.category_label(String(def.get("category", "")))

	# Status line
	var status := String(report.get("status", ""))
	if status == "":
		status = "under_construction" if not b.is_built() else ("flooded" if b.flooded else "idle")
	var status_entry: Array = STATUS_TEXT.get(status, [status.capitalize(), "dim"])
	if b.type == ARK_TYPE and status == "idle":
		status_entry = ["Finished: she waits on her slip for the flood", "info"]
	_status_label.text = status_entry[0]
	_status_label.visible = _status_label.text != ""
	match String(status_entry[1]):
		"good":
			_status_label.add_theme_color_override(&"font_color", UITheme.GOOD)
		"warning":
			_status_label.add_theme_color_override(&"font_color", UITheme.WARNING)
		"crisis":
			_status_label.add_theme_color_override(&"font_color", UITheme.CRISIS)
		"info":
			_status_label.add_theme_color_override(&"font_color", UITheme.LAPIS_PALE)
		"gold":
			_status_label.add_theme_color_override(&"font_color", UITheme.GOLD_BRIGHT)
		_:
			_status_label.add_theme_color_override(&"font_color", UITheme.TEXT_DIM)

	# Construction / upgrade progress
	var builders := int(report.get("builders", b.get("builders") if b.get("builders") != null else 0))
	var crew := (UIText.DOT + "%d builders at work" % builders) if builders > 0 else (UIText.DOT + "waiting for free hands")
	if not b.is_built():
		_progress_box.visible = true
		_progress_bar.value = b.progress
		_progress_caption.text = "Raised %d%%%s" % [int(b.progress * 100.0), crew]
	elif upgrading:
		_progress_box.visible = true
		_progress_bar.value = b.upgrade_progress
		var next_name := _level_name(levels, b.level + 1)
		_progress_caption.text = "%s %d%%%s" % [next_name if next_name != "" else "Next level", int(b.upgrade_progress * 100.0), crew]
	else:
		_progress_box.visible = false
	# Materials the builders still draw from the stores (the Great Barge's cedar and bitumen).
	var materials: Dictionary = report.get("materials_left", {})
	var held := _held(materials)
	_materials_label.text = EconomyText.materials_line(materials, held)
	_materials_label.visible = _materials_label.text != "" and not b.is_built()
	if _materials_label.visible:
		var missing := EconomyText.materials_missing(materials, held)
		if not missing.is_empty():
			_materials_label.text += "\nNone in store: %s." % ", ".join(missing)
		_materials_label.add_theme_color_override(&"font_color", UITheme.TEXT_DIM if missing.is_empty() else UITheme.WARNING)

	# Workers
	var slots := int(report.get("slots", def.get("workers", 0)))
	_workers_row.visible = slots > 0
	if slots > 0:
		_workers_label.text = "%d / %d workers" % [b.workers, slots]
		_workers_label.add_theme_color_override(&"font_color", UITheme.SALT if b.workers >= slots else UITheme.WARNING)

	# Production summary
	var summary := _production_text(report)
	_production_label.text = summary
	_production_label.visible = summary != ""

	_refresh_farm(b, def)
	_refresh_priority(b, def, slots)
	_refresh_trade(b, def)
	_refresh_upgrade(b, def, levels, max_level, upgrading)
	_refresh_ark(b, status)
	_refresh_actions()

	# Demolish (a launched barge is beyond the builders' reach)
	_demolish_button.get_parent().visible = status != "launched"
	_demolish_button.visible = not _confirming
	_confirm_box.visible = _confirming
	if _confirming:
		var refund: Dictionary = sim.demolish_refund(building_id) if _has(&"demolish_refund") else {}
		_confirm_label.text = "Pull down this building?" + ((" Returns " + UIText.cost_text(refund) + ".") if not refund.is_empty() else "")


func _level_name(levels: Array, level: int) -> String:
	if level >= 1 and level <= levels.size() and levels[level - 1] is Dictionary:
		return String(levels[level - 1].get("name", ""))
	return ""


func _production_text(report: Dictionary) -> String:
	var parts := PackedStringArray()
	var produces: Dictionary = report.get("produces", {})
	for id in produces:
		if float(produces[id]) > 0.0005:
			parts.append("%s %s" % [_fine_rate(float(produces[id])), UIText.resource_name(StringName(id))])
	var consumes: Dictionary = report.get("consumes", {})
	for id in consumes:
		if float(consumes[id]) > 0.0005:
			parts.append("%s %s" % [_fine_rate(-float(consumes[id])), UIText.resource_name(StringName(id))])
	var text := ""
	if parts.size() > 0:
		text = ", ".join(parts) + " per day"
	var capacity := int(report.get("capacity", 0))
	if capacity > 0:
		text += ("\n" if text != "" else "") + "Shelters %d citizens" % capacity
	var storage: Dictionary = report.get("storage", {})
	if not storage.is_empty():
		text += ("\n" if text != "" else "") + "Store-room for " + UIText.cost_text(storage)
	return text


## What the stores hold of each resource in `wanted`: { id (String): amount }.
func _held(wanted: Dictionary) -> Dictionary:
	var out := {}
	for id: Variant in wanted:
		out[String(id)] = float(sim.resource(StringName(String(id))))
	return out


## Like UIText.rate but keeps two decimals for the small per-building numbers.
func _fine_rate(value: float) -> String:
	var magnitude := absf(value)
	var text := ("%.2f" % magnitude) if magnitude < 1.0 else ("%.1f" % magnitude)
	return ("+" if value > 0.0 else UIText.MINUS) + text


func _refresh_farm(b: BuildingInstance, def: Dictionary) -> void:
	var is_farm: bool = def.get("placement", {}).get("needs_irrigation", false)
	_farm_box.visible = is_farm
	if not is_farm:
		return
	for i in _farm_buttons.size():
		_farm_buttons[i].set_pressed_no_signal(b.farm_mode == i + 1)
	var grid: BasinGrid = sim.grid
	var rect := b.rect(def)
	var salt := 0.0
	var water := 0.0
	var strength := 0.0
	var count := 0
	for ty in range(rect.position.y, rect.end.y):
		for tx in range(rect.position.x, rect.end.x):
			if not BasinGrid.in_bounds(tx, ty):
				continue
			var i := BasinGrid.idx(tx, ty)
			salt += grid.salinity[i]
			water += grid.moisture[i]
			strength += UIText.yield_factor(grid.moisture[i], grid.salinity[i])
			count += 1
	if count > 0:
		salt /= count
		water /= count
		strength /= count
	_salt_meter.value = salt * 100.0
	_salt_label.text = UIText.percent(salt)
	_salt_label.add_theme_color_override(&"font_color", [UITheme.SALT, UITheme.WARNING, UITheme.CRISIS][UIText.salinity_severity(salt)])
	_water_meter.value = water
	_water_label.text = "%d%%" % int(round(water))
	_water_label.add_theme_color_override(&"font_color", UITheme.SALT if water > 0.0 else UITheme.WARNING)
	var advice := "Harvest strength %s." % UIText.percent(strength)
	if water <= 0.0:
		advice += " No water reaches these fields: extend a canal."
	elif salt >= 0.5:
		advice += " The soil is salt-crusted: flush it fallow."
	elif salt >= 0.25:
		advice += " Salt is building up: rest the soil or drain it."
	_yield_label.text = advice


func _refresh_priority(b: BuildingInstance, def: Dictionary, slots: int) -> void:
	var available := slots > 0 and _has(&"set_job_priority")
	_priority_box.visible = available
	if not available:
		return
	var priority := 2
	if _has(&"get_job_priority"):
		priority = int(sim.get_job_priority(b.type))
	else:
		var table: Variant = sim.get("job_priority")
		if table is Dictionary:
			priority = int(table.get(b.type, table.get(String(b.type), 2)))
	_priority_caption.text = ("Job priority" + UIText.DOT + "every " + String(def.get("name", b.type))).to_upper()
	for i in _priority_buttons.size():
		_priority_buttons[i].set_pressed_no_signal(priority == i)


func _refresh_trade(b: BuildingInstance, def: Dictionary) -> void:
	var trades: bool = def.get("enables_trade", false) and _has(&"market_price") and _has(&"buy_resource") and b.is_operational()
	_trade_box.visible = trades
	if not trades:
		return
	var any := false
	var reasons := PackedStringArray()
	for id in TRADE_GOODS:
		var button: Button = _trade_buttons[id]
		var price: float = sim.market_price(id)
		(_trade_rows[id] as Control).visible = price > 0.0
		if price <= 0.0:
			continue
		any = true
		# One press buys the usual lot, or whatever the stall has left.
		var stock: float = sim.market_stock(id) if _has(&"market_stock") else INF
		var amount := EconomyText.buy_amount(BUY_AMOUNT, stock)
		button.text = EconomyText.buy_label(id, amount, price)
		var stock_label: Label = _trade_stock[id]
		stock_label.text = EconomyText.stall_label(stock)
		stock_label.visible = stock_label.text != ""
		stock_label.add_theme_color_override(&"font_color", UITheme.WARNING if amount <= 0 else UITheme.TEXT_DIM)
		var verdict: Dictionary = sim.can_buy_resource(id, float(maxi(amount, 1))) if _has(&"can_buy_resource") else {"ok": true}
		var ok: bool = verdict.get("ok", true)
		button.disabled = not ok
		var reason := String(verdict.get("reason", ""))
		if not ok and reason != "" and not reasons.has(reason):
			reasons.append(reason)
	_trade_box.visible = any
	_trade_reason.text = "\n".join(reasons)
	_trade_reason.visible = not reasons.is_empty()


## Ledger of the Great Barge (sim.ark_status()): hull stages, passengers, provisions needed
## against what the stores hold, the tablets of the Me. Why she cannot launch yet stands
## under the launch order below.
func _refresh_ark(b: BuildingInstance, status: String) -> void:
	var shown: bool = b.type == ARK_TYPE and _has(&"ark_status")
	_ark_box.visible = shown
	if not shown:
		return
	var ark: Dictionary = sim.ark_status()
	var names: Array = []
	var balance: Variant = sim.get("balance")
	if balance is Dictionary:
		names = (balance as Dictionary).get("ark", {}).get("stage_names", [])
	var rows := EconomyText.ark_rows(ark, _held(ark.get("provisions", {})), int(sim.population))
	var stages := EconomyText.ark_stages(ark, names)
	# Once she can be launched the order's own hint says what the tablets mean.
	var note := "" if status == "launched" or bool(ark.get("can_launch", false)) else EconomyText.ark_tablet_note(ark)
	var key := JSON.stringify([stages, rows, note])
	if key == _ark_key:
		return
	_ark_key = key
	for child in _ark_stage_row.get_children():
		_ark_stage_row.remove_child(child)
		child.queue_free()
	for i in stages.size():
		var stage: Dictionary = stages[i]
		if i > 0:
			_ark_stage_row.add_child(UITheme.label("›", UITheme.FONT_SMALL, UITheme.TEXT_FAINT))
		var color := UITheme.TEXT_FAINT
		match String(stage["state"]):
			"done":
				color = UITheme.GOOD
			"now":
				color = UITheme.GOLD_BRIGHT
		var stage_label := UITheme.label(String(stage["name"]), UITheme.FONT_TINY + 1, color, UITheme.body(600))
		stage_label.name = "Stage%d" % (i + 1)
		_ark_stage_row.add_child(stage_label)
	_ark_stage_row.visible = not stages.is_empty()
	for child in _ark_grid.get_children():
		_ark_grid.remove_child(child)
		child.queue_free()
	for row: Dictionary in rows:
		_ark_grid.add_child(UITheme.label(String(row["label"]), UITheme.FONT_SMALL, UITheme.TEXT_DIM))
		var value := UITheme.label(String(row["value"]), UITheme.FONT_SMALL, _tone_color(String(row["tone"])), UITheme.numeric(600))
		value.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		_ark_grid.add_child(value)
	_ark_note.text = note
	_ark_note.visible = note != ""


func _tone_color(tone: String) -> Color:
	match tone:
		"good":
			return UITheme.GOOD
		"gold":
			return UITheme.GOLD_BRIGHT
		"warning":
			return UITheme.WARNING
		"crisis":
			return UITheme.CRISIS
		"dim":
			return UITheme.TEXT_DIM
	return UITheme.SALT


## Building-specific orders offered by the sim (optional `building_actions(building_id)`:
## [{ id, label, hint, enabled, reason }]), carried out with `perform_building_action`.
func _refresh_actions() -> void:
	var actions: Array = []
	if _has(&"building_actions") and _has(&"perform_building_action"):
		var offered: Variant = sim.building_actions(building_id)
		if offered is Array:
			for action: Variant in offered:
				if action is Dictionary and String(action.get("id", "")) != "":
					actions.append(action)
	_actions_box.visible = not actions.is_empty()
	var key := str(building_id) + "|" + pending_action + "|" + JSON.stringify(actions)
	if key == _actions_key:
		return
	_actions_key = key
	# Keep the section's rule and caption (the first two children), rebuild the rest.
	for i in range(_actions_box.get_child_count() - 1, 1, -1):
		var stale := _actions_box.get_child(i)
		_actions_box.remove_child(stale)
		stale.queue_free()
	var asked := false
	for action: Dictionary in actions:
		var enabled := bool(action.get("enabled", true))
		if enabled and pending_action != "" and String(action.get("id", "")) == pending_action:
			asked = true
			_add_action_question(action)
			continue
		var button := Button.new()
		button.name = "Action_" + String(action.get("id", ""))
		button.focus_mode = Control.FOCUS_NONE
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.text = String(action.get("label", String(action.get("id", "")).capitalize()))
		button.disabled = not enabled
		button.pressed.connect(_on_building_action.bind(String(action.get("id", ""))))
		_actions_box.add_child(button)
		var note := String(action.get("hint", "")) if enabled else String(action.get("reason", action.get("hint", "")))
		if note != "":
			var note_label := UITheme.label(note, UITheme.FONT_SMALL, UITheme.TEXT_DIM if enabled else UITheme.WARNING)
			note_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			_actions_box.add_child(note_label)
	if not asked:
		# The order asked about is gone or no longer possible.
		pending_action = ""


## The "are you sure" of an order that cannot be undone, in place of its button.
func _add_action_question(action: Dictionary) -> void:
	var id := String(action.get("id", ""))
	var words: Array = CONFIRM_ACTIONS.get(id, ["Do it", "Not yet"])
	var question := String(action.get("label", id.capitalize())) + "?"
	if id == "launch" and _has(&"ark_status"):
		question = EconomyText.ark_confirm_text(sim.ark_status(), int(sim.population))
	var box := VBoxContainer.new()
	box.name = "ActionQuestion"
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_theme_constant_override(&"separation", 5)
	var label := UITheme.label(question, UITheme.FONT_SMALL, UITheme.SALT)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(label)
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var yes := Button.new()
	yes.name = "ActionConfirm"
	yes.text = String(words[0])
	yes.theme_type_variation = &"LapisButton"
	yes.focus_mode = Control.FOCUS_NONE
	yes.pressed.connect(confirm_action)
	row.add_child(yes)
	var no := Button.new()
	no.name = "ActionCancel"
	no.text = String(words[1])
	no.focus_mode = Control.FOCUS_NONE
	no.pressed.connect(cancel_action)
	row.add_child(no)
	box.add_child(row)
	_actions_box.add_child(box)


## A pressed order: carried out at once, or asked about first when it cannot be undone.
func _on_building_action(action_id: String) -> void:
	if CONFIRM_ACTIONS.has(action_id):
		pending_action = action_id
		refresh()
		return
	_perform_action(action_id)


func confirm_action() -> void:
	var action_id := pending_action
	pending_action = ""
	if action_id != "":
		_perform_action(action_id)


func cancel_action() -> void:
	pending_action = ""
	refresh()


func _perform_action(action_id: String) -> void:
	if _has(&"perform_building_action") and building_id != 0:
		sim.perform_building_action(building_id, StringName(action_id))
	_actions_key = ""
	refresh()


func _refresh_upgrade(b: BuildingInstance, _def: Dictionary, levels: Array, max_level: int, upgrading: bool) -> void:
	var can_show := max_level > 1 and b.level < max_level and _has(&"can_upgrade") and _has(&"upgrade_building") and b.is_built() and not upgrading
	_upgrade_box.visible = can_show
	if not can_show:
		return
	var next_name := _level_name(levels, b.level + 1)
	_upgrade_button.text = ("Raise the %s" % next_name) if next_name != "" else ("Upgrade to level %d" % (b.level + 1))
	var verdict: Dictionary = sim.can_upgrade(building_id)
	var ok: bool = verdict.get("ok", false)
	_upgrade_button.disabled = not ok
	var cost: Dictionary = {}
	if _has(&"upgrade_cost"):
		cost = sim.upgrade_cost(building_id)
	elif verdict.has("cost"):
		cost = verdict["cost"]
	_upgrade_cost.text = "Cost: " + UIText.cost_text(cost)
	_upgrade_cost.visible = not cost.is_empty()
	_upgrade_cost.add_theme_color_override(&"font_color", UITheme.TEXT_DIM if sim.can_afford(cost) else UITheme.CRISIS)
	_upgrade_reason.text = String(verdict.get("reason", ""))
	_upgrade_reason.visible = not ok and _upgrade_reason.text != ""


# --- Actions -------------------------------------------------------------------------------

func _on_farm_mode(mode: int) -> void:
	if sim != null and building_id != 0:
		sim.set_farm_mode(building_id, mode)
	refresh()


func _on_priority(value: int) -> void:
	if sim == null or building_id == 0:
		return
	var b: BuildingInstance = sim.building(building_id)
	if b != null and _has(&"set_job_priority"):
		sim.set_job_priority(b.type, value)
	refresh()


func _on_buy(id: StringName) -> void:
	if _has(&"buy_resource"):
		var stock: float = sim.market_stock(id) if _has(&"market_stock") else INF
		var amount := EconomyText.buy_amount(BUY_AMOUNT, stock)
		if amount > 0:
			sim.buy_resource(id, float(amount))
	refresh()


func _on_upgrade() -> void:
	if _has(&"upgrade_building") and building_id != 0:
		sim.upgrade_building(building_id)
	refresh()


func _on_demolish_pressed() -> void:
	_confirming = true
	refresh()


func _on_demolish_cancelled() -> void:
	_confirming = false
	refresh()


func _on_demolish_confirmed() -> void:
	var id := building_id
	_confirming = false
	if sim != null and id != 0:
		sim.demolish(id)
	if building_id == id:
		close()
