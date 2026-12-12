extends PanelContainer
## Compact tooltip that follows the pointer over the 3D basin: tile facts in Inspect mode,
## the reason a placement is invalid for the other tools. Lines are pooled labels, so showing
## it every frame allocates nothing.

const UITheme := preload("res://scripts/ui/ui_theme.gd")

const MAX_LINES := 7
const OFFSET := Vector2(20, 22)

var _labels: Array[Label] = []
var _signature: int = 0


func _init() -> void:
	theme_type_variation = &"TipPanel"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false
	z_index = 10
	var box := VBoxContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_theme_constant_override(&"separation", 1)
	add_child(box)
	for i in MAX_LINES:
		var l := UITheme.label("", UITheme.FONT_SMALL, UITheme.SALT)
		l.visible = false
		box.add_child(l)
		_labels.append(l)
	_labels[0].add_theme_font_override(&"font", UITheme.body(700))
	_labels[0].add_theme_font_size_override(&"font_size", UITheme.FONT_SMALL + 1)


## `lines` is an Array of [text: String, color: Color]; the first line is the heading.
func show_lines(pointer: Vector2, lines: Array) -> void:
	if lines.is_empty():
		hide_tip()
		return
	var signature := lines.hash()
	if signature != _signature:
		_signature = signature
		for i in MAX_LINES:
			var l := _labels[i]
			if i < lines.size():
				l.text = String(lines[i][0])
				l.add_theme_color_override(&"font_color", lines[i][1])
				l.visible = true
			else:
				l.visible = false
	visible = true
	size = Vector2.ZERO
	var view := get_viewport_rect().size
	var pos := pointer + OFFSET
	if pos.x + size.x > view.x - 8.0:
		pos.x = pointer.x - size.x - 12.0
	if pos.y + size.y > view.y - 8.0:
		pos.y = pointer.y - size.y - 12.0
	position = pos.round()


func hide_tip() -> void:
	visible = false
