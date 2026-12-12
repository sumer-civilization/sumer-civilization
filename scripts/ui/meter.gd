extends Control
## Slim 0..100 meter with a marked threshold (Devotion / Unrest in the top bar, soil readings
## in the inspector). Drawn directly; no child nodes.

const UITheme := preload("res://scripts/ui/ui_theme.gd")

var value: float = 0.0:
	set(v):
		v = clampf(v, 0.0, max_value)
		if not is_equal_approx(v, value):
			value = v
			queue_redraw()

var max_value: float = 100.0
## Value at which the meter changes character; drawn as a gold tick. < 0 hides it.
var threshold: float = 75.0
var fill_color: Color = UITheme.GOLD
## Fill colour once `value` >= `threshold`.
var over_color: Color = UITheme.GOLD_BRIGHT
## Optional marker (e.g. the value the meter is drifting toward). < 0 hides it.
var target: float = -1.0:
	set(v):
		if not is_equal_approx(v, target):
			target = v
			queue_redraw()


func _init(width: float = 64.0, height: float = 8.0) -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = Vector2(width, height + 4.0)
	size_flags_vertical = Control.SIZE_SHRINK_CENTER


func _draw() -> void:
	var bar := Rect2(0.0, 2.0, size.x, size.y - 4.0)
	draw_rect(bar, UITheme.BASALT)
	var frac := value / maxf(max_value, 0.001)
	var over := threshold >= 0.0 and value >= threshold
	if frac > 0.0:
		draw_rect(Rect2(bar.position, Vector2(bar.size.x * frac, bar.size.y)), over_color if over else fill_color)
	draw_rect(bar, UITheme.BASALT_EDGE, false, 1.0)
	if threshold >= 0.0:
		var x := roundf(bar.size.x * threshold / max_value)
		draw_line(Vector2(x, 0.0), Vector2(x, size.y), UITheme.GOLD_BRIGHT if over else UITheme.GOLD_DIM.lightened(0.2), 1.0)
	if target >= 0.0:
		var tx := clampf(bar.size.x * target / max_value, 2.0, bar.size.x - 2.0)
		var top := bar.end.y
		draw_colored_polygon(PackedVector2Array([Vector2(tx, top - 3.0), Vector2(tx + 3.0, top + 2.0), Vector2(tx - 3.0, top + 2.0)]), UITheme.SALT)
