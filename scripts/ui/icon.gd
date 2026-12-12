extends Control
## A procedurally drawn icon (see ui_icons.gd). Ignores the mouse; size via `pixel_size`.

const UIIcons := preload("res://scripts/ui/ui_icons.gd")
const UITheme := preload("res://scripts/ui/ui_theme.gd")

var icon_id: StringName = &"":
	set(value):
		if icon_id != value:
			icon_id = value
			queue_redraw()

## Colour of monochrome glyphs (citizen, pause, close, inspect).
var color: Color = UITheme.SALT:
	set(value):
		if color != value:
			color = value
			queue_redraw()

var pixel_size: int = 20:
	set(value):
		pixel_size = value
		custom_minimum_size = Vector2(value, value)


func _init(p_id: StringName = &"", p_size: int = 20, p_color: Color = UITheme.SALT) -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	icon_id = p_id
	color = p_color
	pixel_size = p_size
	size_flags_vertical = Control.SIZE_SHRINK_CENTER
	size_flags_horizontal = Control.SIZE_SHRINK_CENTER


func _draw() -> void:
	if icon_id != &"":
		UIIcons.draw(self, icon_id, Rect2(Vector2.ZERO, size), color)
