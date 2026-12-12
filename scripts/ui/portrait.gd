extends Control
## Procedurally drawn speaker portrait for narrative modals: a flat bust in a clay niche,
## varied by speaker id (robe colour, beard, headgear). Placeholder art, no assets.

const UITheme := preload("res://scripts/ui/ui_theme.gd")

const GRID := Vector2(100, 116)

## speaker id -> { robe, trim, skin, beard (0 none, 1 short, 2 long), hat }
const STYLES := {
	"sukkal": {"robe": Color("#1D3E8A"), "trim": Color("#D9A441"), "skin": Color("#B07A4E"), "beard": 2, "hat": "cap"},
	"priest": {"robe": Color("#E8DFCE"), "trim": Color("#D9A441"), "skin": Color("#B98558"), "beard": 0, "hat": "none"},
	"engineer": {"robe": Color("#9A6338"), "trim": Color("#4FA3A5"), "skin": Color("#A8724A"), "beard": 1, "hat": "band"},
	"sailor": {"robe": Color("#2E6F73"), "trim": Color("#E8DFCE"), "skin": Color("#9C6A45"), "beard": 1, "hat": "cloth"},
	"envoy": {"robe": Color("#8E2F25"), "trim": Color("#D9A441"), "skin": Color("#B98558"), "beard": 2, "hat": "cone"},
}
const DEFAULT_STYLE := {"robe": Color("#6E6557"), "trim": Color("#D9A441"), "skin": Color("#B07A4E"), "beard": 1, "hat": "band"}

var speaker: String = "sukkal":
	set(value):
		if speaker != value:
			speaker = value
			queue_redraw()


func _init(p_speaker: String = "sukkal") -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = Vector2(92, 108)
	speaker = p_speaker


func _draw() -> void:
	var style: Dictionary = STYLES.get(speaker, DEFAULT_STYLE)
	var scale_factor := minf(size.x / GRID.x, size.y / GRID.y)
	var origin := (size - GRID * scale_factor) * 0.5
	draw_set_transform(origin, 0.0, Vector2(scale_factor, scale_factor))

	# Niche
	draw_rect(Rect2(Vector2.ZERO, GRID), UITheme.CLAY_SHADE)
	draw_rect(Rect2(4, 4, GRID.x - 8, GRID.y - 4), UITheme.CLAY_SHADE.darkened(0.12))
	var skin: Color = style["skin"]
	var robe: Color = style["robe"]
	var trim: Color = style["trim"]
	var hair := Color("#231710")

	# Shoulders and robe
	_poly([Vector2(8, 116), Vector2(13, 90), Vector2(34, 76), Vector2(66, 76), Vector2(87, 90), Vector2(92, 116)], robe)
	draw_polyline(PackedVector2Array([Vector2(36, 77), Vector2(50, 92), Vector2(64, 77)]), trim, 2.5, true)
	if speaker == "sailor":
		# bare shoulder
		_poly([Vector2(8, 116), Vector2(13, 90), Vector2(34, 76), Vector2(44, 84), Vector2(30, 116)], skin.darkened(0.08))
	if speaker == "engineer":
		draw_line(Vector2(80, 60), Vector2(88, 116), Color("#D9C9A8"), 3.0, true)

	# Neck and head
	draw_rect(Rect2(43, 58, 14, 22), skin.darkened(0.15))
	var head := PackedVector2Array()
	for i in 24:
		var a := TAU * float(i) / 24.0
		head.append(Vector2(50, 44) + Vector2(cos(a) * 18.0, sin(a) * 21.5))
	draw_colored_polygon(head, skin)
	head.append(head[0])
	draw_polyline(head, skin, 0.8, true)
	# ears
	draw_circle(Vector2(31.5, 45), 3.2, skin.darkened(0.08), true, -1.0, true)
	draw_circle(Vector2(68.5, 45), 3.2, skin.darkened(0.08), true, -1.0, true)

	# Beard
	var beard := int(style["beard"])
	if beard > 0:
		var tip := 74.0 if beard == 1 else 90.0
		_poly([
			Vector2(32, 44), Vector2(34, 58), Vector2(40, 68), Vector2(46, tip - 2.0), Vector2(50, tip), Vector2(54, tip - 2.0),
			Vector2(60, 68), Vector2(66, 58), Vector2(68, 44), Vector2(62, 52), Vector2(56, 55), Vector2(50, 53), Vector2(44, 55), Vector2(38, 52),
		], hair)
		if beard == 2:
			for i in 3:
				draw_line(Vector2(42 + i * 8, 70), Vector2(43 + i * 7, tip - 5.0), hair.lightened(0.2), 1.2, true)
		draw_line(Vector2(45, 58), Vector2(55, 58), skin.darkened(0.3), 1.6, true)
	else:
		draw_line(Vector2(45, 57), Vector2(55, 57), skin.darkened(0.35), 1.6, true)

	# Face
	draw_circle(Vector2(42.5, 43), 2.3, hair, true, -1.0, true)
	draw_circle(Vector2(57.5, 43), 2.3, hair, true, -1.0, true)
	draw_line(Vector2(38, 38), Vector2(47, 37.5), hair, 2.0, true)
	draw_line(Vector2(53, 37.5), Vector2(62, 38), hair, 2.0, true)
	draw_line(Vector2(50, 42), Vector2(48.5, 50), skin.darkened(0.25), 1.6, true)

	# Headgear
	match String(style["hat"]):
		"cap":
			_poly([Vector2(31, 35), Vector2(33, 24), Vector2(42, 17), Vector2(58, 17), Vector2(67, 24), Vector2(69, 35)], UITheme.SALT)
			draw_rect(Rect2(28, 31, 44, 5.5), trim)
		"band":
			_poly([Vector2(32, 36), Vector2(33, 26), Vector2(41, 20), Vector2(59, 20), Vector2(67, 26), Vector2(68, 36)], hair)
			draw_rect(Rect2(31, 30, 38, 5), trim)
		"cloth":
			_poly([Vector2(30, 37), Vector2(32, 24), Vector2(42, 17), Vector2(58, 17), Vector2(68, 24), Vector2(70, 37)], trim)
			_poly([Vector2(66, 30), Vector2(74, 36), Vector2(76, 58), Vector2(70, 56)], trim.darkened(0.1))
			draw_line(Vector2(30, 34), Vector2(70, 34), robe, 2.0, true)
		"cone":
			_poly([Vector2(31, 34), Vector2(44, 6), Vector2(56, 6), Vector2(69, 34)], trim)
			draw_rect(Rect2(29, 30, 42, 5.5), robe)
			draw_line(Vector2(40, 18), Vector2(60, 18), robe, 2.0, true)
		_:
			# shaved head with a painted brow mark
			draw_circle(Vector2(50, 31), 2.0, trim, true, -1.0, true)

	# Niche frame on top
	draw_rect(Rect2(Vector2.ZERO, GRID), UITheme.CLAY_EDGE, false, 3.0)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _poly(points: Array, color: Color) -> void:
	var pts := PackedVector2Array(points)
	draw_colored_polygon(pts, color)
	pts.append(pts[0])
	draw_polyline(pts, color, 0.8, true)
