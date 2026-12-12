extends Control
## Reusable narrative modal: a clay tablet with a title, the speaker's portrait and name,
## body text and option strips with hint lines. Opening it pauses SimClock and dims the
## world; closing restores the pause state that was active before it opened (through the
## shared PauseLock, so it stacks with the strategy screens in any order).
##
## open() data (every key optional):
##   kicker: String        small caption above the title ("Court Petition")
##   title: String
##   speaker: String       portrait id ("sukkal", "priest", "engineer", "sailor", "envoy"); "" hides it
##   speaker_name: String  defaults to a readable name for the speaker id
##   body: String
##   stats: Array          [[label, value], ...] shown as a small ledger under the body
##   options: Array        [{ label, hint, available (default true), unavailable_reason }]
##   dismiss: String       label of a quiet "not now" link under the options; "" hides it
## The modal never closes itself: the owner reacts to `option_chosen` and calls close().

const UITheme := preload("res://scripts/ui/ui_theme.gd")
const UIText := preload("res://scripts/ui/ui_text.gd")
const Portrait := preload("res://scripts/ui/portrait.gd")
const ClayOption := preload("res://scripts/ui/clay_option.gd")
const PauseLock := preload("res://scripts/ui/pause_lock.gd")

const PANEL_WIDTH := 660.0

signal option_chosen(index: int)
## The quiet "not now" link was used (see `dismiss`).
signal dismissed
signal opened
signal closed

var _dim: ColorRect
var _panel: PanelContainer
var _kicker: Label
var _title: Label
var _speaker_box: VBoxContainer
var _portrait: Portrait
var _speaker_name: Label
var _body: Label
var _stats: GridContainer
var _options: VBoxContainer
var _dismiss: Button
var _open := false
var _locked := false


func _init() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	z_index = 50

	_dim = ColorRect.new()
	_dim.color = Color(0.04, 0.03, 0.02, 0.62)
	_dim.mouse_filter = Control.MOUSE_FILTER_STOP
	_dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_dim)

	var center := CenterContainer.new()
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)

	_panel = PanelContainer.new()
	_panel.theme_type_variation = &"ClayPanel"
	_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_panel.custom_minimum_size = Vector2(PANEL_WIDTH, 0)
	center.add_child(_panel)

	var box := VBoxContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_theme_constant_override(&"separation", 10)
	_panel.add_child(box)

	_kicker = UITheme.label("", UITheme.FONT_SMALL, UITheme.LAPIS, UITheme.caption())
	box.add_child(_kicker)
	_title = UITheme.label("", UITheme.FONT_TITLE, UITheme.INK, UITheme.display(700))
	_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_title)
	box.add_child(_wedge_rule())

	var middle := HBoxContainer.new()
	middle.mouse_filter = Control.MOUSE_FILTER_IGNORE
	middle.add_theme_constant_override(&"separation", 18)
	box.add_child(middle)

	_speaker_box = VBoxContainer.new()
	_speaker_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_speaker_box.add_theme_constant_override(&"separation", 5)
	_speaker_box.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_portrait = Portrait.new()
	_portrait.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_speaker_box.add_child(_portrait)
	_speaker_name = UITheme.label("", UITheme.FONT_SMALL, UITheme.LAPIS, UITheme.body(700))
	_speaker_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_speaker_name.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_speaker_name.custom_minimum_size = Vector2(112, 0)
	_speaker_box.add_child(_speaker_name)
	middle.add_child(_speaker_box)

	var text_column := VBoxContainer.new()
	text_column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	text_column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text_column.add_theme_constant_override(&"separation", 12)
	middle.add_child(text_column)
	_body = UITheme.label("", 15, UITheme.INK, UITheme.body(500))
	_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_body.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	_body.add_theme_constant_override(&"line_spacing", 4)
	text_column.add_child(_body)
	_stats = GridContainer.new()
	_stats.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stats.columns = 4
	_stats.add_theme_constant_override(&"h_separation", 14)
	_stats.add_theme_constant_override(&"v_separation", 4)
	text_column.add_child(_stats)

	_options = VBoxContainer.new()
	_options.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_options.add_theme_constant_override(&"separation", 7)
	box.add_child(_options)

	_dismiss = Button.new()
	_dismiss.flat = true
	_dismiss.size_flags_horizontal = Control.SIZE_SHRINK_END
	_dismiss.add_theme_font_override(&"font", UITheme.body(600))
	_dismiss.add_theme_font_size_override(&"font_size", UITheme.FONT_SMALL + 1)
	for state: StringName in [&"font_color", &"font_focus_color"]:
		_dismiss.add_theme_color_override(state, UITheme.INK_DIM)
	for state: StringName in [&"font_hover_color", &"font_pressed_color", &"font_hover_pressed_color"]:
		_dismiss.add_theme_color_override(state, UITheme.LAPIS)
	for state: StringName in [&"normal", &"hover", &"pressed", &"disabled"]:
		_dismiss.add_theme_stylebox_override(state, StyleBoxEmpty.new())
	_dismiss.add_theme_stylebox_override(&"focus", UITheme.focus_style(UITheme.LAPIS_LIGHT, 3))
	_dismiss.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_dismiss.pressed.connect(_on_dismiss_pressed)
	box.add_child(_dismiss)


## Horizontal rule of pressed cuneiform wedges.
func _wedge_rule() -> Control:
	var rule := Control.new()
	rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rule.custom_minimum_size = Vector2(0, 10)
	rule.draw.connect(_draw_wedges.bind(rule))
	return rule


func _draw_wedges(rule: Control) -> void:
	var y := rule.size.y * 0.5
	rule.draw_line(Vector2(0, y), Vector2(rule.size.x, y), Color(UITheme.CLAY_EDGE, 0.55), 1.0)
	var x := 6.0
	var i := 0
	while x < rule.size.x - 6.0:
		var color := UITheme.LAPIS if i % 7 == 3 else UITheme.CLAY_EDGE
		rule.draw_colored_polygon(PackedVector2Array([Vector2(x - 3.0, y - 3.5), Vector2(x + 3.0, y - 3.5), Vector2(x, y + 3.5)]), color)
		x += 22.0
		i += 1


func is_open() -> bool:
	return _open


func open(data: Dictionary) -> void:
	_locked = false
	_kicker.text = String(data.get("kicker", "")).to_upper()
	_kicker.visible = _kicker.text != ""
	_title.text = String(data.get("title", ""))
	var speaker := String(data.get("speaker", ""))
	_speaker_box.visible = speaker != ""
	if speaker != "":
		_portrait.speaker = speaker
		_speaker_name.text = String(data.get("speaker_name", UIText.speaker_name(speaker)))
	_body.text = String(data.get("body", ""))
	_body.visible = _body.text != ""

	for child in _stats.get_children():
		_stats.remove_child(child)
		child.queue_free()
	var stats: Array = data.get("stats", [])
	_stats.visible = not stats.is_empty()
	for entry: Array in stats:
		_stats.add_child(UITheme.label(String(entry[0]), UITheme.FONT_SMALL, UITheme.INK_DIM, UITheme.body(600)))
		var value := UITheme.label(String(entry[1]), UITheme.FONT_BODY, UITheme.INK, UITheme.numeric(700))
		value.custom_minimum_size = Vector2(70, 0)
		_stats.add_child(value)

	for child in _options.get_children():
		_options.remove_child(child)
		child.queue_free()
	var options: Array = data.get("options", [])
	for i in options.size():
		var option: Dictionary = options[i]
		var strip := ClayOption.new()
		strip.configure(
			UIText.roman(i + 1),
			String(option.get("label", "")),
			String(option.get("hint", "")),
			bool(option.get("available", true)),
			String(option.get("unavailable_reason", "")),
		)
		strip.pressed.connect(_on_option_pressed.bind(i))
		_options.add_child(strip)

	_dismiss.text = String(data.get("dismiss", ""))
	_dismiss.visible = _dismiss.text != ""

	if not _open:
		_open = true
		PauseLock.acquire(self)
		visible = true
		modulate.a = 0.0
		var fade := create_tween()
		fade.tween_property(self, "modulate:a", 1.0, 0.2)
		opened.emit()


## Closes the modal. `restore_pause` = false leaves the clock paused (campaign over).
func close(restore_pause: bool = true) -> void:
	if not _open:
		return
	_open = false
	visible = false
	PauseLock.release(self, restore_pause)
	closed.emit()


func _exit_tree() -> void:
	PauseLock.forget(self)


func _on_dismiss_pressed() -> void:
	if _locked or not _open:
		return
	dismissed.emit()


## Esc on the tablet: the same as its dismiss key. Returns false when the tablet demands an
## answer (no dismiss key shown).
func try_dismiss() -> bool:
	if not _open or _locked or not _dismiss.visible:
		return false
	dismissed.emit()
	return true


func _on_option_pressed(index: int) -> void:
	if _locked or not _open:
		return
	_locked = true
	option_chosen.emit(index)
