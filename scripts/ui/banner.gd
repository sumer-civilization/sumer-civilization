extends VBoxContainer
## Centre-screen announcement that fades in, holds and fades out (act changes).

const UITheme := preload("res://scripts/ui/ui_theme.gd")
const UIText := preload("res://scripts/ui/ui_text.gd")

var _kicker: Label
var _title: Label
var _tween: Tween


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false
	alignment = BoxContainer.ALIGNMENT_CENTER
	add_theme_constant_override(&"separation", 2)
	_kicker = UITheme.label("", 16, UITheme.GOLD, UITheme.caption())
	_kicker.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_shadow(_kicker)
	add_child(_kicker)
	var rule := Control.new()
	rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rule.custom_minimum_size = Vector2(420, 9)
	rule.draw.connect(_draw_rule.bind(rule))
	add_child(rule)
	_title = UITheme.label("", 38, UITheme.SALT, UITheme.display(700))
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_shadow(_title)
	add_child(_title)


func _shadow(label: Label) -> void:
	label.add_theme_color_override(&"font_shadow_color", Color(0, 0, 0, 0.75))
	label.add_theme_constant_override(&"shadow_offset_x", 0)
	label.add_theme_constant_override(&"shadow_offset_y", 2)
	label.add_theme_constant_override(&"shadow_outline_size", 8)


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
