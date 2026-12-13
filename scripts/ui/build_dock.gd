extends VBoxContainer
## Bottom build dock: the six player tools and every building of data/buildings.json (grouped by the
## `category` in data/buildings.json), each with a hover card, plus a hint strip above the
## dock that explains the active tool and hosts the farming-mode brush options.

const UITheme := preload("res://scripts/ui/ui_theme.gd")
const UIText := preload("res://scripts/ui/ui_text.gd")
const UIUtil := preload("res://scripts/ui/ui_util.gd")
const Icon := preload("res://scripts/ui/icon.gd")
const ContentDB := preload("res://scripts/sim/content_db.gd")
const ToolController := preload("res://scripts/ui/tool_controller.gd")
const EconomyText := preload("res://scripts/ui/economy_text.gd")

const BUTTON_SIZE := 44
## Hover cards open above the whole dock panel, not just above the button.
const CARD_GAP := 34.0

## Player tools, in dock order. `key` is the default physical key (skipped when taken).
const TOOLS: Array[Dictionary] = [
	{"tool": &"inspect", "name": "Inspect", "sumerian": "", "key": KEY_Q,
		"body": "Hover any tile to read its water, salt and height. Click a building to open its ledger.",
		"hint": ""},
	{"tool": &"canal", "name": "Dig Canal", "sumerian": "Pa", "key": KEY_C,
		"body": "Drag to carve a canal. Water runs inland from the Euphrates or from any wet canal.",
		"hint": "Drag to dig"},
	{"tool": &"sluice", "name": "Sluice Gate", "sumerian": "Pa-gal", "key": KEY_G,
		"body": "Click a canal tile to fit a gate. Click a gate to open or close it and steer the flow.",
		"hint": "Click a canal to fit a gate, click a gate to open or close it"},
	{"tool": &"fill", "name": "Fill Canal", "sumerian": "", "key": KEY_F,
		"body": "Drag over canal tiles to fill them back in.",
		"hint": "Drag over canals to fill them in"},
	{"tool": &"farm", "name": "Farming Mode", "sumerian": "", "key": KEY_M,
		"body": "Paint barley terraces Intensive, Balanced or Fallow Flush. Press the hotkey again to cycle the mode.",
		"hint": "Click a barley terrace to set it to"},
	{"tool": &"demolish", "name": "Demolish", "sumerian": "", "key": KEY_DELETE,
		"body": "Click a building to pull it down. Part of its mudbrick returns to the stores.",
		"hint": "Click a building to pull it down"},
]

## Default physical keys for the building tools (skipped when another action owns the key).
const BUILDING_KEYS := {
	"barley_terrace": KEY_T, "house": KEY_U, "kiln": KEY_K, "reed_yard": KEY_Y, "foundry": KEY_B,
	"quay": KEY_P, "edubba": KEY_I, "rampart": KEY_L, "lapis_gate": KEY_O, "infirmary": KEY_N,
	"brewery": KEY_V, "ziggurat": KEY_J, "granary": KEY_4, "great_barge": KEY_5,
}

var sim
var hover                      ## hover_card.gd
var tools: ToolController

var _tool_buttons: Dictionary = {}      ## tool id -> Button
var _building_buttons: Dictionary = {}  ## building id (String) -> Button
var _building_icons: Dictionary = {}    ## building id (String) -> Icon
var _keys: Dictionary = {}              ## action name -> Key actually bound
var _hint_panel: PanelContainer
var _hint_title: Label
var _hint_text: Label
var _mode_box: HBoxContainer
var _mode_buttons: Array[Button] = []
var _dirty := true
## Why the selected building cannot be placed anywhere right now ("" when it can): worked out
## once when the tool is picked (the Great Barge's slip search scans the whole map).
var site_warning := ""


func setup(p_hover, p_tools: ToolController) -> void:
	hover = p_hover
	tools = p_tools
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	alignment = BoxContainer.ALIGNMENT_END
	add_theme_constant_override(&"separation", 6)
	_register_actions()
	_build_hint_strip()
	_build_dock()
	tools.tool_changed.connect(_on_tool_changed)
	tools.farm_mode_changed.connect(_on_farm_mode_changed)
	_on_tool_changed(tools.tool, tools.build_type)


func bind(new_sim) -> void:
	UIUtil.swap_signals(sim, new_sim, {
		&"resources_changed": mark_dirty,
		&"building_added": _on_sim_event,
		&"building_removed": _on_sim_event,
	})
	sim = new_sim
	_dirty = true
	if tools != null:
		_on_tool_changed(tools.tool, tools.build_type)


func mark_dirty() -> void:
	_dirty = true


func _on_sim_event(_arg: Variant = null) -> void:
	_dirty = true


func _process(_delta: float) -> void:
	if _dirty:
		_dirty = false
		_refresh_affordability()


# --- Hotkeys -------------------------------------------------------------------------------

static func tool_action(tool_id: StringName) -> StringName:
	return StringName("tool_" + String(tool_id))


static func build_action(building_id: String) -> StringName:
	return StringName("build_" + building_id)


func _register_actions() -> void:
	for entry in TOOLS:
		var action := tool_action(entry["tool"])
		_keys[action] = UIUtil.ensure_key_action(action, entry["key"])
	for id: StringName in ContentDB.building_ids():
		var action := build_action(String(id))
		_keys[action] = UIUtil.ensure_key_action(action, BUILDING_KEYS.get(String(id), KEY_NONE))


## Handles the dock's tool / building hotkeys. Returns true when the event was used.
func handle_key(event: InputEvent) -> bool:
	for entry in TOOLS:
		var tool_id: StringName = entry["tool"]
		if event.is_action_pressed(tool_action(tool_id)):
			if tool_id == ToolController.FARM and tools.tool == ToolController.FARM:
				tools.set_farm_mode(tools.farm_mode % 3 + 1)
			else:
				tools.set_tool(tool_id)
			return true
	for id: String in _building_buttons:
		if event.is_action_pressed(build_action(id)):
			_select_building(id)
			return true
	return false


func _key_text(action: StringName) -> String:
	return UIText.key_label(_keys.get(action, KEY_NONE))


# --- Construction --------------------------------------------------------------------------

func _build_hint_strip() -> void:
	_hint_panel = PanelContainer.new()
	_hint_panel.theme_type_variation = &"PillPanel"
	_hint_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_hint_panel.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override(&"separation", 10)
	_hint_panel.add_child(row)
	_hint_title = UITheme.label("", UITheme.FONT_SMALL, UITheme.GOLD_BRIGHT, UITheme.caption())
	row.add_child(_hint_title)
	_hint_text = UITheme.label("", UITheme.FONT_SMALL, UITheme.TEXT_DIM)
	row.add_child(_hint_text)
	_mode_box = HBoxContainer.new()
	_mode_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_mode_box.add_theme_constant_override(&"separation", 3)
	row.add_child(_mode_box)
	for mode in range(1, 4):
		var button := Button.new()
		button.text = UIText.FARM_MODE_NAMES[mode]
		button.toggle_mode = true
		button.focus_mode = Control.FOCUS_NONE
		button.add_theme_font_size_override(&"font_size", UITheme.FONT_SMALL)
		button.add_theme_color_override(&"font_pressed_color", ToolController.FARM_COLORS[mode])
		button.add_theme_color_override(&"font_hover_pressed_color", ToolController.FARM_COLORS[mode])
		button.pressed.connect(_on_mode_pressed.bind(mode))
		hover.attach(button, _mode_card.bind(mode), SIDE_TOP)
		_mode_box.add_child(button)
		_mode_buttons.append(button)
	add_child(_hint_panel)


func _build_dock() -> void:
	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	panel.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	panel.add_theme_stylebox_override(&"panel", UITheme.panel_style(10.0, 6.0))
	add_child(panel)
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override(&"separation", 0)
	panel.add_child(row)

	var tool_group := _group("Tools")
	for entry in TOOLS:
		var tool_id: StringName = entry["tool"]
		var button := _dock_button(tool_id, _key_text(tool_action(tool_id)))
		button.pressed.connect(_on_tool_pressed.bind(tool_id))
		hover.attach(button, _tool_card.bind(entry), SIDE_TOP, CARD_GAP)
		tool_group.add_child(button)
		_tool_buttons[tool_id] = button
	row.add_child(tool_group.get_parent())

	# Buildings grouped by category, in a stable order.
	var by_category: Dictionary = {}
	var categories: Array[String] = []
	for category in UIText.CATEGORY_ORDER:
		categories.append(category)
	for id: StringName in ContentDB.building_ids():
		var def := ContentDB.building(id)
		var category := String(def.get("category", "other"))
		if not by_category.has(category):
			by_category[category] = []
			if not categories.has(category):
				categories.append(category)
		by_category[category].append(String(id))
	for category in categories:
		if not by_category.has(category):
			continue
		row.add_child(UITheme.v_rule(UITheme.BASALT_EDGE, 44))
		var group := _group(UIText.category_label(category))
		for id: String in by_category[category]:
			var button := _dock_button(StringName(id), _key_text(build_action(id)))
			button.pressed.connect(_select_building.bind(id))
			hover.attach(button, _building_card.bind(id), SIDE_TOP, CARD_GAP)
			group.add_child(button)
			_building_buttons[id] = button
			_building_icons[id] = button.get_child(0)
		row.add_child(group.get_parent())


## Returns the button row of a captioned group (its parent is the group root).
func _group(caption: String) -> HBoxContainer:
	var root := VBoxContainer.new()
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_theme_constant_override(&"separation", 2)
	var label := UITheme.label(caption.to_upper(), 9, UITheme.TEXT_DIM, UITheme.caption())
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	root.add_child(label)
	var buttons := HBoxContainer.new()
	buttons.mouse_filter = Control.MOUSE_FILTER_IGNORE
	buttons.add_theme_constant_override(&"separation", 3)
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	root.add_child(buttons)
	return buttons


func _dock_button(icon_id: StringName, key_text: String) -> Button:
	var button := Button.new()
	button.theme_type_variation = &"DockButton"
	button.toggle_mode = true
	button.focus_mode = Control.FOCUS_NONE
	button.custom_minimum_size = Vector2(BUTTON_SIZE, BUTTON_SIZE)
	var icon := Icon.new(icon_id, 28)
	icon.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	icon.offset_left = 7
	icon.offset_top = 4
	icon.offset_right = -7
	icon.offset_bottom = -10
	button.add_child(icon)
	if key_text != "":
		var key := UITheme.label(key_text, 9, UITheme.TEXT_DIM, UITheme.body(700))
		key.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		key.offset_right = -4
		key.offset_bottom = -1
		key.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		key.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
		button.add_child(key)
	return button


# --- Interaction ---------------------------------------------------------------------------

func _on_tool_pressed(tool_id: StringName) -> void:
	tools.set_tool(tool_id)
	_sync_buttons()


func _select_building(id: String) -> void:
	if tools.tool == ToolController.BUILD and tools.build_type == StringName(id):
		tools.set_tool(ToolController.INSPECT)
	else:
		tools.set_tool(ToolController.BUILD, StringName(id))
	_sync_buttons()


func _on_mode_pressed(mode: int) -> void:
	tools.set_farm_mode(mode)
	_sync_modes()


func _on_tool_changed(_tool: StringName, _type: StringName) -> void:
	site_warning = _site_warning()
	_sync_buttons()
	_sync_hint()


## The Great Barge needs a level bank beside the river; when every such bank is built over,
## canalled or flooded the player has to clear one. Called once per tool selection.
func _site_warning() -> String:
	if sim == null or tools.tool != ToolController.BUILD or tools.build_type != &"great_barge":
		return ""
	if not (sim.has_method(&"ark_status") and sim.has_method(&"ark_free_slips")):
		return ""
	var status: Dictionary = sim.ark_status()
	if not bool(status.get("unlocked", false)) or int(status.get("building_id", 0)) != 0 or bool(status.get("launched", false)):
		return ""
	var footprint: Array = ContentDB.building(tools.build_type).get("footprint", [6, 3])
	return EconomyText.slip_hint(status, int(sim.ark_free_slips()), footprint)


func _on_farm_mode_changed(_mode: int) -> void:
	_sync_modes()


func _sync_buttons() -> void:
	for tool_id: StringName in _tool_buttons:
		(_tool_buttons[tool_id] as Button).set_pressed_no_signal(tools.tool == tool_id)
	for id: String in _building_buttons:
		(_building_buttons[id] as Button).set_pressed_no_signal(tools.tool == ToolController.BUILD and tools.build_type == StringName(id))


func _sync_modes() -> void:
	for i in _mode_buttons.size():
		_mode_buttons[i].set_pressed_no_signal(tools.farm_mode == i + 1)


func _sync_hint() -> void:
	var cancel := "Right-click or Esc to finish"
	_mode_box.visible = tools.tool == ToolController.FARM
	_sync_modes()
	if tools.tool == ToolController.INSPECT:
		_hint_panel.visible = false
		return
	_hint_panel.visible = true
	if tools.tool == ToolController.BUILD:
		var def := ContentDB.building(tools.build_type)
		var fp: Array = def.get("footprint", [1, 1])
		var single := int(fp[0]) == 1 and int(fp[1]) == 1
		_hint_title.text = String(def.get("name", tools.build_type)).to_upper()
		_hint_text.add_theme_color_override(&"font_color", UITheme.WARNING if site_warning != "" else UITheme.TEXT_DIM)
		if site_warning != "":
			_hint_text.text = site_warning + UIText.DOT + cancel
			return
		var parts := PackedStringArray(["Click or drag to place" if single else "Click to place"])
		if int(fp[0]) != int(fp[1]):
			parts.append("R rotates")
		parts.append(cancel)
		_hint_text.text = UIText.DOT.join(parts)
		return
	_hint_text.add_theme_color_override(&"font_color", UITheme.TEXT_DIM)
	for entry in TOOLS:
		if entry["tool"] == tools.tool:
			_hint_title.text = String(entry["name"]).to_upper()
			if tools.tool == ToolController.FARM:
				_hint_text.text = String(entry["hint"])
			else:
				_hint_text.text = String(entry["hint"]) + UIText.DOT + cancel
			return


func _refresh_affordability() -> void:
	if sim == null:
		return
	for id: String in _building_buttons:
		var affordable: bool = sim.can_afford(_cost(id))
		var blocked := _unique_built(id)
		(_building_icons[id] as Control).modulate = Color(1, 1, 1, 1.0 if (affordable and not blocked) else 0.4)
	hover.refresh()


func _cost(id: String) -> Dictionary:
	if sim != null and sim.has_method(&"building_cost"):
		return sim.building_cost(StringName(id))
	return ContentDB.building(StringName(id)).get("cost", {})


func _unique_built(id: String) -> bool:
	var def := ContentDB.building(StringName(id))
	if not def.get("unique", false) or sim == null:
		return false
	return not sim.buildings_of_type(StringName(id)).is_empty()


# --- Hover cards ---------------------------------------------------------------------------

## Opens the hover card of a dock entry without the mouse (demo scene, tutorials).
## `id` is a tool id ("canal") or a building id ("house").
func show_card_for(id: String) -> void:
	if _building_buttons.has(id):
		hover.show_for(_building_buttons[id], _building_card.bind(id), SIDE_TOP, CARD_GAP)
		return
	for entry in TOOLS:
		if String(entry["tool"]) == id:
			hover.show_for(_tool_buttons[entry["tool"]], _tool_card.bind(entry), SIDE_TOP, CARD_GAP)


func _cost_rows(cost: Dictionary) -> Array:
	var rows: Array = []
	for res_id in cost:
		var need := float(cost[res_id])
		if need <= 0.0:
			continue
		var have: float = sim.resource(StringName(res_id)) if sim != null else 0.0
		var enough := have >= need
		rows.append({
			"icon": StringName(res_id),
			"text": UIText.resource_name(StringName(res_id)),
			"value": UIText.amount(need) if enough else "%s  (have %s)" % [UIText.amount(need), UIText.amount(have)],
			"color": UITheme.SALT if enough else UITheme.CRISIS,
		})
	return rows


func _building_card(id: String) -> Dictionary:
	var def := ContentDB.building(StringName(id))
	if def.is_empty():
		return {}
	var notes := UIText.placement_hints(def)
	var workers := int(def.get("workers", 0))
	if workers > 0:
		notes.append("Employs %d workers." % workers)
	var build_days := int(def.get("build_days", 0))
	if build_days > 0:
		notes.append("Takes about %d days to raise." % build_days)
	if int(def.get("max_level", 1)) > 1:
		notes.append("Can be upgraded to level %d." % int(def.get("max_level", 1)))
	var rows := _cost_rows(_cost(id))
	# Materials the builders draw from the stores while it rises (the Great Barge).
	var materials: Dictionary = sim.building_materials(StringName(id)) if sim != null and sim.has_method(&"building_materials") else {}
	if not materials.is_empty():
		notes.append("Drawn from the stores as it rises: %s." % UIText.cost_text(materials))
	if _unique_built(id):
		if int(def.get("max_level", 1)) > 1:
			notes.append("Already standing: select it with Inspect to raise the next tier.")
		else:
			notes.append("Already standing: select it with Inspect.")
	var footer_parts := PackedStringArray()
	var key := _key_text(build_action(id))
	if key != "":
		footer_parts.append("Hotkey: " + key)
	var fp: Array = def.get("footprint", [1, 1])
	if int(fp[0]) != int(fp[1]):
		footer_parts.append("R rotates")
	footer_parts.append("Right-click cancels")
	return {
		"title": String(def.get("name", id)),
		"subtitle": String(def.get("sumerian", "")),
		"tag": UIText.category_label(String(def.get("category", ""))),
		"body": String(def.get("description", "")),
		"rows": rows,
		"notes": notes,
		"footer": UIText.DOT.join(footer_parts),
	}


func _tool_card(entry: Dictionary) -> Dictionary:
	var tool_id: StringName = entry["tool"]
	var rows: Array = []
	var notes := PackedStringArray()
	if sim != null:
		if tool_id == ToolController.CANAL and sim.has_method(&"canal_cost"):
			rows = _cost_rows(sim.canal_cost())
			notes.append("Cost is per tile dug.")
		elif tool_id == ToolController.SLUICE and sim.has_method(&"sluice_cost"):
			rows = _cost_rows(sim.sluice_cost())
		elif tool_id == ToolController.CANAL:
			notes.append("Canals cannot climb above the terraces without water lifts.")
	if tool_id == ToolController.FARM:
		for mode in range(1, 4):
			notes.append("%s: %s" % [UIText.FARM_MODE_NAMES[mode], UIText.FARM_MODE_HINTS[mode]])
	var key := _key_text(tool_action(tool_id))
	return {
		"title": String(entry["name"]),
		"subtitle": String(entry["sumerian"]),
		"tag": "Tool",
		"body": String(entry["body"]),
		"rows": rows,
		"notes": notes,
		"footer": ("Hotkey: " + key) if key != "" else "",
	}


func _mode_card(mode: int) -> Dictionary:
	return {"title": UIText.FARM_MODE_NAMES[mode], "tag": "Farming mode", "body": UIText.FARM_MODE_HINTS[mode]}
