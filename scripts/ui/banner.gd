extends PanelContainer
## Centre-screen announcement on a basalt band that fades in, holds and fades out (act changes).

const UITheme := preload("res://scripts/ui/ui_theme.gd")
const UIText := preload("res://scripts/ui/ui_text.gd")

var _kicker: Label
var _title: Label
var _tween: Tween


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false
	var band := UITheme.flat(Color(UITheme.BASALT, 0.86), UITheme.GOLD_DIM, 0, 0, 56.0, 12.0)
	band.border_width_top = 1
	band.border_width_bottom = 1
	band.shadow_color = Color(0, 0, 0, 0.35)
	band.shadow_size = 10
	add_theme_stylebox_override(&"panel", band)
	var box := VBoxContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override(&"separation", 2)
	add_child(box)
	_kicker = UITheme.label("", 15, UITheme.GOLD, UITheme.caption())
	_kicker.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_kicker)
	var rule := Control.new()
	rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rule.custom_minimum_size = Vector2(420, 9)
	rule.draw.connect(_draw_rule.bind(rule))
	box.add_child(rule)
	_title = UITheme.label("", 34, UITheme.SALT, UITheme.display(700))
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_title)


func _draw_rule(rule: Control) -> void:
	var y := rule.size.y * 0.5
	var mid := rule.size.x * 0.5
	rule.draw_line(Vector2(0, y), Vector2(mid - 10.0, y), UITheme.GOLD, 1.0, true)
	rule.draw_line(Vector2(mid + 10.0, y), Vector2(rule.size.x, y), UITheme.GOLD, 1.0, true)
	rule.draw_colored_polygon(PackedVector2Array([Vector2(mid, y - 4.0), Vector2(mid + 4.0, y), Vector2(mid, y + 4.0), Vector2(mid - 4.0, y)]), UITheme.GOLD)


func show_act(act: int) -> void:
	announce("Act %s" % UIText.roman(act), UIText.act_name(act))


func announce(kicker: String, title: String, hold: float = 4.0) -> void:
	_kicker.text = kicker.to_upper()
	_title.text = title
	visible = true
	modulate.a = 0.0
	if _tween != null and _tween.is_valid():
		_tween.kill()
	_tween = create_tween()
	_tween.tween_property(self, "modulate:a", 1.0, 0.6)
	_tween.tween_interval(hold)
	_tween.tween_property(self, "modulate:a", 0.0, 1.2)
	_tween.tween_callback(hide)
