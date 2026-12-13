extends HBoxContainer
## A carved amount slider with stepper keys: [-] track [+] value. Used for expedition cargo
## and escorts. The track marks what the stores hold (`stock`): amounts beyond it can be set,
## but show in the warning colour, so the dispatch panel can say what is missing.
##
## `least` is the smallest amount that may be sent at all: the value jumps over the band
## between zero and it (see StrategyText.snap_cargo).

const UITheme := preload("res://scripts/ui/ui_theme.gd")
const UIText := preload("res://scripts/ui/ui_text.gd")
const StrategyText := preload("res://scripts/ui/strategy_text.gd")

signal value_changed(value: float)

var value := 0.0
var max_value := 100.0
var least := 0.0
var step := 5.0
var stock := -1.0               ## amount at hand; < 0 hides the marker

var _track: Control
var _minus: Button
var _plus: Button
var _number: Label
var _dragging := false


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_theme_constant_override(&"separation", 5)
	_minus = _key(UIText.MINUS, -1)
	add_child(_minus)
	_track = Control.new()
	_track.name = "Track"
	_track.mouse_filter = Control.MOUSE_FILTER_STOP
	_track.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_track.custom_minimum_size = Vector2(120, 22)
	_track.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_track.draw.connect(_draw_track)
	_track.gui_input.connect(_on_track_input)
	add_child(_track)
	_plus = _key("+", 1)
	add_child(_plus)
	_number = UITheme.label("0", UITheme.FONT_BODY, UITheme.SALT, UITheme.numeric(700))
	_number.custom_minimum_size = Vector2(38, 0)
	_number.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	add_child(_number)


func _key(text: String, direction: int) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(24, 22)
	b.add_theme_font_override(&"font", UITheme.numeric(700))
	b.pressed.connect(nudge.bind(direction))
	return b


## Sets the range. `p_stock` < 0 hides the "in store" marker.
func setup(p_max: float, p_least: float, p_step: float, p_stock: float, initial: float) -> void:
	max_value = maxf(0.0, p_max)
	least = maxf(0.0, p_least)
	step = maxf(1.0, p_step)
	stock = p_stock
	value = clampf(initial, 0.0, max_value)
	_refresh()


func set_stock(p_stock: float) -> void:
	if not is_equal_approx(stock, p_stock):
		stock = p_stock
		_refresh()


## Sets the amount (snapped to the step; `rising` decides which way the forbidden band
## below `least` resolves). Emits value_changed when it moved.
func set_value(new_value: float, rising: bool = true) -> void:
	var snapped_value := StrategyText.snap_cargo(new_value, {"max": max_value, "min": least}, step, rising)
	if is_equal_approx(snapped_value, value):
		return
	value = snapped_value
	_refresh()
	value_changed.emit(value)


## One step up (1) or down (-1).
func nudge(direction: int) -> void:
	if direction > 0 and value <= 0.0 and least > 0.0:
		set_value(least, true)
	elif direction < 0 and value <= least and least > 0.0:
		set_value(0.0, false)
	else:
		set_value(value + step * float(direction), direction > 0)


func _refresh() -> void:
	_number.text = UIText.amount(value)
	var short := stock >= 0.0 and value > stock + 0.001
	_number.add_theme_color_override(&"font_color", UITheme.WARNING if short else (UITheme.SALT if value > 0.0 else UITheme.TEXT_FAINT))
	_minus.disabled = value <= 0.0
	_plus.disabled = value >= max_value
	_track.queue_redraw()


func _on_track_input(event: InputEvent) -> void:
	var mb := event as InputEventMouseButton
	if mb != null and mb.button_index == MOUSE_BUTTON_LEFT:
		_dragging = mb.pressed
		if mb.pressed:
			_set_from_x(mb.position.x)
		_track.accept_event()
		return
	var motion := event as InputEventMouseMotion
	if motion != null and _dragging:
		_set_from_x(motion.position.x)


func _set_from_x(x: float) -> void:
	var usable := maxf(1.0, _track.size.x - 12.0)
	var target := clampf((x - 6.0) / usable, 0.0, 1.0) * max_value
	set_value(target, target > value)


func _draw_track() -> void:
	var w := _track.size.x
	var mid := _track.size.y * 0.5
	var usable := maxf(1.0, w - 12.0)
	var groove := Rect2(6.0, mid - 3.0, usable, 6.0)
	_track.draw_rect(groove, UITheme.BASALT)
	_track.draw_rect(groove, UITheme.BASALT_EDGE, false, 1.0)
	var fraction := 0.0 if max_value <= 0.0 else clampf(value / max_value, 0.0, 1.0)
	var short := stock >= 0.0 and value > stock + 0.001
	_track.draw_rect(Rect2(groove.position, Vector2(usable * fraction, 6.0)), UITheme.WARNING if short else UITheme.GOLD)
	if least > 0.0 and max_value > 0.0:
		var lx := 6.0 + usable * clampf(least / max_value, 0.0, 1.0)
		_track.draw_line(Vector2(lx, mid - 6.0), Vector2(lx, mid + 6.0), UITheme.TEXT_FAINT, 1.0)
	if stock >= 0.0 and max_value > 0.0 and stock < max_value:
		var sx := 6.0 + usable * clampf(stock / max_value, 0.0, 1.0)
		_track.draw_line(Vector2(sx, mid - 8.0), Vector2(sx, mid + 8.0), UITheme.TEAL_LIGHT, 2.0)
	var knob := Vector2(6.0 + usable * fraction, mid)
	_track.draw_colored_polygon(PackedVector2Array([knob + Vector2(0, -8), knob + Vector2(6, 0), knob + Vector2(0, 8), knob + Vector2(-6, 0)]), UITheme.BASALT)
	_track.draw_colored_polygon(PackedVector2Array([knob + Vector2(0, -6.5), knob + Vector2(4.8, 0), knob + Vector2(0, 6.5), knob + Vector2(-4.8, 0)]), UITheme.GOLD_BRIGHT if not short else UITheme.WARNING)
