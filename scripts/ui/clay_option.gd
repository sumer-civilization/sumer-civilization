extends PanelContainer
## One choice on a clay-tablet modal: a pressed-clay strip with a bold label and a quieter
## hint line (effects summary, or the reason the option is unavailable). Behaves like a
## button: hover / pressed / focus / disabled styles, mouse and keyboard activation.

const UITheme := preload("res://scripts/ui/ui_theme.gd")

signal pressed

var disabled := false

var _label: Label
var _hint: Label
var _marker: Label
var _hovered := false
var _down := false

var _style_normal: StyleBoxFlat
var _style_hover: StyleBoxFlat
var _style_pressed: StyleBoxFlat
var _style_disabled: StyleBoxFlat
var _style_focus: StyleBoxFlat


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	focus_mode = Control.FOCUS_ALL
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_style_normal = UITheme.flat(UITheme.CLAY_LIGHT, UITheme.CLAY_EDGE, 1, 4, 14.0, 9.0)
	_style_hover = UITheme.flat(Color("#F3E0BE"), UITheme.LAPIS, 2, 4, 13.0, 8.0)
	_style_pressed = UITheme.flat(UITheme.CLAY_SHADE, UITheme.LAPIS, 2, 4, 13.0, 8.0)
	_style_disabled = UITheme.flat(Color(UITheme.CLAY_SHADE, 0.55), Color(UITheme.CLAY_EDGE, 0.45), 1, 4, 14.0, 9.0)
	_style_focus = UITheme.focus_style(UITheme.LAPIS_LIGHT, 4)

	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override(&"separation", 12)
	add_child(row)
	_marker = UITheme.label("", 15, UITheme.LAPIS, UITheme.display(700))
	_marker.custom_minimum_size = Vector2(18, 0)
	_marker.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	row.add_child(_marker)
	var column := VBoxContainer.new()
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.add_theme_constant_override(&"separation", 1)
	row.add_child(column)
	_label = UITheme.label("", 15, UITheme.INK, UITheme.body(700))
	_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(_label)
	_hint = UITheme.label("", UITheme.FONT_SMALL + 1, UITheme.INK_DIM, UITheme.body(500))
	_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(_hint)

	mouse_entered.connect(_on_hover.bind(true))
	mouse_exited.connect(_on_hover.bind(false))
	focus_entered.connect(queue_redraw)
	focus_exited.connect(queue_redraw)
	_restyle()


## `marker` is a short ordinal shown at the left ("I", "II"...).
func configure(marker: String, label: String, hint: String, available: bool, unavailable_reason: String) -> void:
	disabled = not available
	_marker.text = marker
	_label.text = label
	if available:
		_hint.text = hint
		_hint.add_theme_color_override(&"font_color", UITheme.INK_DIM)
	else:
		_hint.text = unavailable_reason if unavailable_reason != "" else "Not possible right now."
		_hint.add_theme_color_override(&"font_color", UITheme.INK_RED)
	_hint.visible = _hint.text != ""
	_label.add_theme_color_override(&"font_color", UITheme.INK if available else Color(UITheme.INK_DIM, 0.8))
	_marker.add_theme_color_override(&"font_color", UITheme.LAPIS if available else Color(UITheme.INK_DIM, 0.6))
	focus_mode = Control.FOCUS_ALL if available else Control.FOCUS_NONE
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if available else Control.CURSOR_ARROW
	_restyle()


func _on_hover(value: bool) -> void:
	_hovered = value
	if not value:
		_down = false
	_restyle()


func _restyle() -> void:
	var style := _style_normal
	if disabled:
		style = _style_disabled
	elif _down:
		style = _style_pressed
	elif _hovered:
		style = _style_hover
	add_theme_stylebox_override(&"panel", style)


func _draw() -> void:
	if has_focus() and not disabled:
		draw_style_box(_style_focus, Rect2(Vector2.ZERO, size))


func _gui_input(event: InputEvent) -> void:
	if disabled:
		return
	var mb := event as InputEventMouseButton
	if mb != null and mb.button_index == MOUSE_BUTTON_LEFT:
		if mb.pressed:
			_down = true
			_restyle()
		elif _down:
			_down = false
			_restyle()
			if Rect2(Vector2.ZERO, size).has_point(mb.position):
				pressed.emit()
		accept_event()
	elif event.is_action_pressed(&"ui_accept") and has_focus():
		accept_event()
		pressed.emit()
