extends VBoxContainer
## Lens toggles (Hydrology / Elevation) with a small legend above them while a lens is on.
## Legend colours mirror the terrain shader's lens palette (assets/shaders).

const UITheme := preload("res://scripts/ui/ui_theme.gd")
const UIText := preload("res://scripts/ui/ui_text.gd")
const UIUtil := preload("res://scripts/ui/ui_util.gd")
const Icon := preload("res://scripts/ui/icon.gd")

const HYDRO_DRY := Color(0.60, 0.59, 0.57)
const HYDRO_MOIST := Color(0.62, 0.78, 0.92)
const HYDRO_WET := Color(0.16, 0.42, 0.86)
const HYDRO_SALT := Color(1.0, 0.97, 0.92)
const HYDRO_SALT_BAD := Color(0.86, 0.16, 0.12)
const HYDRO_CANAL := Color(0.30, 0.86, 0.96)
const HYDRO_CANAL_DRY := Color(0.30, 0.27, 0.25)
const HYDRO_SLUICE_SHUT := Color(0.95, 0.45, 0.10)
const FLOOD := Color(0.16, 0.32, 0.78)
const ELEVATION_BANDS: Array[Color] = [
	Color(0.33, 0.55, 0.38), Color(0.62, 0.74, 0.35), Color(0.90, 0.82, 0.42),
	Color(0.88, 0.62, 0.26), Color(0.76, 0.40, 0.22), Color(0.52, 0.22, 0.20),
]

signal lens_requested(lens: StringName)

var _buttons: Dictionary = {}   ## lens id -> Button
var _legends: Dictionary = {}   ## lens id -> Control
var _legend_panel: PanelContainer


func setup(hover) -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	alignment = BoxContainer.ALIGNMENT_END
	add_theme_constant_override(&"separation", 6)

	_legend_panel = PanelContainer.new()
	_legend_panel.theme_type_variation = &"TipPanel"
	_legend_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_legend_panel.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_legend_panel.visible = false
	add_child(_legend_panel)
	var holder := VBoxContainer.new()
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_legend_panel.add_child(holder)
	_legends[&"hydrology"] = _hydrology_legend()
	_legends[&"elevation"] = _elevation_legend()
	for lens: StringName in _legends:
		holder.add_child(_legends[lens])

	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	panel.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	panel.add_theme_stylebox_override(&"panel", UITheme.panel_style(6.0, 5.0))
	add_child(panel)
	var column := VBoxContainer.new()
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_theme_constant_override(&"separation", 2)
	panel.add_child(column)
	var caption := UITheme.label("LENSES", 9, UITheme.TEXT_DIM, UITheme.caption())
	caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(caption)
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override(&"separation", 3)
	column.add_child(row)
	row.add_child(_lens_button(hover, &"hydrology", &"water", &"lens_hydrology", "Hydrology Lens",
		"Colours the basin by water and salt: where canals reach, which soil is drying out, which fields are salting up."))
	row.add_child(_lens_button(hover, &"elevation", &"elevation", &"lens_elevation", "Elevation Lens",
		"Colours the basin by height: plan canals downhill and see which ground the Deluge takes first."))


func set_active(lens: StringName) -> void:
	for id: StringName in _buttons:
		(_buttons[id] as Button).set_pressed_no_signal(id == lens)
	_legend_panel.visible = _legends.has(lens)
	for id: StringName in _legends:
		(_legends[id] as Control).visible = id == lens


func _lens_button(hover, lens: StringName, icon_id: StringName, action: StringName, title: String, body: String) -> Button:
	var button := Button.new()
	button.theme_type_variation = &"DockButton"
	button.toggle_mode = true
	button.focus_mode = Control.FOCUS_NONE
	button.custom_minimum_size = Vector2(40, 40)
	var icon := Icon.new(icon_id, 24)
	icon.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	icon.offset_left = 7
	icon.offset_top = 4
	icon.offset_right = -7
	icon.offset_bottom = -10
	button.add_child(icon)
	var key_text := UIText.key_label(UIUtil.action_key(action))
	if key_text != "":
		var key := UITheme.label(key_text, 9, UITheme.TEXT_DIM, UITheme.body(700))
		key.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		key.offset_right = -4
		key.offset_bottom = -1
		key.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		key.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
		button.add_child(key)
	button.pressed.connect(_on_pressed.bind(lens))
	var footer := ("Hotkey: " + key_text) if key_text != "" else ""
	hover.attach(button, _card.bind(title, body, footer), SIDE_TOP, 28.0)
	_buttons[lens] = button
	return button


func _card(title: String, body: String, footer: String) -> Dictionary:
	return {"title": title, "tag": "Lens", "body": body, "footer": footer}


func _on_pressed(lens: StringName) -> void:
	lens_requested.emit(lens)


# --- Legends -------------------------------------------------------------------------------

func _legend_box(caption: String) -> VBoxContainer:
	var box := VBoxContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_theme_constant_override(&"separation", 4)
	box.add_child(UITheme.label(caption.to_upper(), UITheme.FONT_TINY, UITheme.GOLD_BRIGHT, UITheme.caption()))
	return box


func _legend_row(colors: Array, text: String, hatched: bool = false) -> Control:
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override(&"separation", 8)
	var swatch := Control.new()
	swatch.mouse_filter = Control.MOUSE_FILTER_IGNORE
	swatch.custom_minimum_size = Vector2(54, 12)
	swatch.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	swatch.draw.connect(_draw_swatch.bind(swatch, colors, hatched))
	row.add_child(swatch)
	row.add_child(UITheme.label(text, UITheme.FONT_SMALL, UITheme.SALT))
	return row


## Draws a left-to-right ramp through `colors` (one colour = flat swatch).
func _draw_swatch(swatch: Control, colors: Array, hatched: bool) -> void:
	var w := swatch.size.x
	var h := swatch.size.y
	var steps := 18 if colors.size() > 1 else 1
	for i in steps:
		var t := float(i) / maxf(1.0, steps - 1.0)
		var scaled := t * (colors.size() - 1)
		var index := mini(int(scaled), maxi(colors.size() - 2, 0))
		var color: Color = colors[index]
		if colors.size() > 1:
			color = color.lerp(colors[index + 1], scaled - index)
		swatch.draw_rect(Rect2(w * i / steps, 0, w / steps + 0.5, h), color)
	if hatched:
		var x := -h
		while x < w:
			swatch.draw_line(Vector2(maxf(x, 0.0), h if x >= 0.0 else h + x), Vector2(minf(x + h, w), 0.0 if x + h <= w else x + h - w), Color(UITheme.BASALT, 0.55), 2.0)
			x += 7.0
	swatch.draw_rect(Rect2(0, 0, w, h), Color(0, 0, 0, 0.5), false, 1.0)


func _hydrology_legend() -> Control:
	var box := _legend_box("Hydrology lens")
	box.add_child(_legend_row([HYDRO_DRY, HYDRO_MOIST, HYDRO_WET], "Dry soil to well watered"))
	box.add_child(_legend_row([HYDRO_SALT, HYDRO_SALT_BAD], "Salt in the soil: white, then red", true))
	box.add_child(_legend_row([HYDRO_CANAL], "Canal carrying water"))
	box.add_child(_legend_row([HYDRO_CANAL_DRY], "Dry canal"))
	box.add_child(_legend_row([HYDRO_SLUICE_SHUT], "Closed sluice gate"))
	return box


func _elevation_legend() -> Control:
	var box := _legend_box("Elevation lens")
	var bands := HBoxContainer.new()
	bands.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bands.add_theme_constant_override(&"separation", 3)
	for level in ELEVATION_BANDS.size():
		var cell := VBoxContainer.new()
		cell.mouse_filter = Control.MOUSE_FILTER_IGNORE
		cell.add_theme_constant_override(&"separation", 0)
		var swatch := Control.new()
		swatch.mouse_filter = Control.MOUSE_FILTER_IGNORE
		swatch.custom_minimum_size = Vector2(30, 12)
		swatch.draw.connect(_draw_swatch.bind(swatch, [ELEVATION_BANDS[level]], false))
		cell.add_child(swatch)
		var number := UITheme.label(str(level), UITheme.FONT_TINY + 1, UITheme.TEXT_DIM, UITheme.numeric(600))
		number.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		cell.add_child(number)
		bands.add_child(cell)
	box.add_child(bands)
	box.add_child(UITheme.label("0–1 marsh: drowns first", UITheme.FONT_SMALL, UITheme.SALT))
	box.add_child(UITheme.label("2 terrace: prime farmland, floods late", UITheme.FONT_SMALL, UITheme.SALT))
	box.add_child(UITheme.label("3–5 mounds: dry through the Deluge", UITheme.FONT_SMALL, UITheme.SALT))
	box.add_child(_legend_row([FLOOD], "Under water now", true))
	return box
