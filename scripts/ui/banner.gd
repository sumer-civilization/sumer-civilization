extends PanelContainer
## Centre-screen announcement on a basalt band that fades in, holds and fades out: act
## changes and the great world events (drought, White Harvest, Enki's Whisper, the Deluge).

const UITheme := preload("res://scripts/ui/ui_theme.gd")
const UIText := preload("res://scripts/ui/ui_text.gd")

const TONES := {
	&"gold": [UITheme.GOLD, UITheme.GOLD_DIM, UITheme.SALT],
	&"crisis": [Color("#F08C74"), UITheme.CRISIS, Color("#F6E2DA")],
	&"lapis": [UITheme.LAPIS_PALE, UITheme.LAPIS_LIGHT, UITheme.SALT],
}

var _kicker: Label
var _title: Label
var _subtitle: Label
var _rule: Control
var _band: StyleBoxFlat
var _accent: Color = UITheme.GOLD
var _tween: Tween


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false
	_band = UITheme.flat(Color(UITheme.BASALT, 0.86), UITheme.GOLD_DIM, 0, 0, 56.0, 12.0)
	_band.border_width_top = 1
	_band.border_width_bottom = 1
	_band.shadow_color = Color(0, 0, 0, 0.35)
	_band.shadow_size = 10
	add_theme_stylebox_override(&"panel", _band)
	var box := VBoxContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override(&"separation", 2)
	add_child(box)
	_kicker = UITheme.label("", 15, UITheme.GOLD, UITheme.caption())
	_kicker.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_kicker)
	_rule = Control.new()
	_rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rule.custom_minimum_size = Vector2(420, 9)
	_rule.draw.connect(_draw_rule.bind(_rule))
	box.add_child(_rule)
	_title = UITheme.label("", 34, UITheme.SALT, UITheme.display(700))
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_title)
	_subtitle = UITheme.label("", UITheme.FONT_BODY, UITheme.TEXT_DIM, UITheme.body(500))
	_subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_subtitle.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_subtitle.custom_minimum_size = Vector2(760, 0)
	_subtitle.visible = false
	box.add_child(_subtitle)


func _draw_rule(rule: Control) -> void:
	var y := rule.size.y * 0.5
	var mid := rule.size.x * 0.5
	rule.draw_line(Vector2(0, y), Vector2(mid - 10.0, y), _accent, 1.0, true)
	rule.draw_line(Vector2(mid + 10.0, y), Vector2(rule.size.x, y), _accent, 1.0, true)
	rule.draw_colored_polygon(PackedVector2Array([Vector2(mid, y - 4.0), Vector2(mid + 4.0, y), Vector2(mid, y + 4.0), Vector2(mid - 4.0, y)]), _accent)


func show_act(act: int, description: String = "") -> void:
	announce("Act %s" % UIText.roman(act), UIText.act_name(act), 4.0, description)


## A great world event has begun (`event` is a CampaignTimeline public event dictionary).
func show_event(event: Dictionary) -> void:
	var id := String(event.get("id", ""))
	var entry: Array = UIText.MAJOR_EVENTS.get(id, ["The valley stirs", &"gold"])
	announce(String(entry[0]), String(event.get("name", id)), 6.0, String(event.get("description", "")), entry[1])


## `tone`: &"gold" (acts) | &"crisis" (drought, salt, war) | &"lapis" (omens, the Deluge).
func announce(kicker: String, title: String, hold: float = 4.0, subtitle: String = "", tone: StringName = &"gold") -> void:
	var colors: Array = TONES.get(tone, TONES[&"gold"])
	_accent = colors[0]
	_band.border_color = colors[1]
	_band.set_border_width_all(0)
	_band.border_width_top = 1 if tone == &"gold" else 2
	_band.border_width_bottom = _band.border_width_top
	_kicker.text = kicker.to_upper()
	_kicker.add_theme_color_override(&"font_color", colors[0])
	_title.text = title
	_title.add_theme_color_override(&"font_color", colors[2])
	_subtitle.text = subtitle
	_subtitle.visible = subtitle != ""
	_rule.queue_redraw()
	visible = true
	size = Vector2.ZERO
	modulate.a = 0.0
	if _tween != null and _tween.is_valid():
		_tween.kill()
	_tween = create_tween()
	_tween.tween_property(self, "modulate:a", 1.0, 0.6)
	_tween.tween_interval(hold)
	_tween.tween_property(self, "modulate:a", 0.0, 1.2)
	_tween.tween_callback(hide)
