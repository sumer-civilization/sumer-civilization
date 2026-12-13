extends RefCounted
## Procedural HUD icons: resources, civic meters, tools, lenses and the twelve buildings.
## Everything is drawn with CanvasItem primitives in a 24 x 24 design grid and scaled to the
## requested rect, so icons stay crisp at any size and need no external art.
##
## `UIIcons.draw(canvas_item, &"barley", Rect2(...))` from inside a `_draw()` callback, or use
## the ready-made control in scripts/ui/icon.gd.

const UITheme := preload("res://scripts/ui/ui_theme.gd")

const GRID := 24.0

const C_GRAIN := Color("#E8C158")
const C_STEM := Color("#A8B84E")
const C_BRICK := Color("#C89258")
const C_BRICK_DARK := Color("#9A6338")
const C_BRICK_LIGHT := Color("#E2B57E")
const C_PITCH := Color("#2A2320")
const C_PITCH_EDGE := Color("#B39368")
const C_COPPER := Color("#CC7740")
const C_COPPER_LIGHT := Color("#EDA36A")
const C_TIN := Color("#AEB8BF")
const C_TIN_LIGHT := Color("#DCE3E7")
const C_BRONZE := Color("#D39A45")
const C_BRONZE_DARK := Color("#8A6A2E")
const C_SILVER := Color("#D9DEE3")
const C_CEDAR := Color("#4B8054")
const C_CEDAR_DARK := Color("#35603E")
const C_WOOD := Color("#A8733E")
const C_WOOD_DARK := Color("#6E4726")
const C_TABLET := Color("#D7B285")
const C_INK := Color("#5A3C24")
const C_WATER := Color("#4FA3A5")
const C_WATER_LIGHT := Color("#8FD0D0")
const C_FIRE := Color("#F08A2C")
const C_FIRE_LIGHT := Color("#FFD27A")
const C_STONE := Color("#B9B2A6")
const C_SMOKE := Color("#A99D89")
const C_SOIL := Color("#7A5230")
const C_DOOR := Color("#3A2416")
const C_LAPIS := Color("#3B6FD4")
const C_LAPIS_DARK := Color("#1D3E8A")

## Every id `draw()` understands (used by the icon sheet in the UI demo and by tests).
const IDS: Array[StringName] = [
	&"barley", &"mudbrick", &"bitumen", &"copper", &"tin", &"bronze", &"silver", &"cedar", &"insight",
	&"citizen", &"devotion", &"unrest", &"water", &"salt", &"river", &"elevation",
	&"pause", &"close", &"info", &"good", &"warning", &"crisis",
	&"inspect", &"canal", &"sluice", &"fill", &"farm", &"demolish",
	&"ziggurat", &"barley_terrace", &"house", &"kiln", &"reed_yard", &"foundry", &"quay",
	&"edubba", &"rampart", &"lapis_gate", &"infirmary", &"brewery", &"granary", &"great_barge",
	&"decree", &"chronicle", &"menu", &"act", &"event", &"omen", &"ending", &"petition", &"battle",
	&"diplomacy", &"expedition",
	&"lock", &"check", &"seal", &"drought", &"deluge", &"storm", &"crown",
	&"deity_enki", &"deity_inanna", &"deity_enlil", &"deity_utu", &"deity_nanna", &"deity_ningirsu",
	&"muster", &"region", &"weir",
	&"unit_levy", &"unit_phalanx", &"unit_archer", &"unit_battle_cart", &"unit_war_barge", &"unit_sapper",
	&"unit_retinue", &"unit_citizen_levy",
]


static func has_icon(id: StringName) -> bool:
	return IDS.has(id)


## Draws icon `id` fitted (square, centred) into `rect`. `color` is used by the monochrome
## glyphs (citizen, pause, close, inspect); coloured icons ignore it.
static func draw(ci: CanvasItem, id: StringName, rect: Rect2, color: Color = UITheme.SALT) -> void:
	var side := minf(rect.size.x, rect.size.y)
	if side <= 0.0:
		return
	var origin := rect.position + (rect.size - Vector2(side, side)) * 0.5
	ci.draw_set_transform(origin, 0.0, Vector2(side, side) / GRID)
	_dispatch(ci, id, color)
	ci.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


static func _dispatch(ci: CanvasItem, id: StringName, color: Color) -> void:
	match id:
		&"barley":
			_barley(ci)
		&"mudbrick":
			_mudbrick(ci)
		&"bitumen":
			_bitumen(ci)
		&"copper":
			_copper(ci)
		&"tin":
			_tin(ci)
		&"bronze":
			_bronze(ci)
		&"silver":
			_silver(ci)
		&"cedar":
			_cedar(ci)
		&"insight":
			_tablet(ci, 4.0)
		&"citizen":
			_citizen(ci, color)
		&"devotion":
			_devotion(ci)
		&"unrest":
			_unrest(ci)
		&"water":
			_drop(ci, Vector2(12, 14.5), 6.5, 2.5, C_WATER, C_WATER_LIGHT)
		&"salt":
			_salt(ci)
		&"river":
			_river(ci)
		&"elevation":
			_elevation(ci)
		&"pause":
			_rect(ci, 7, 5, 3.6, 14, color)
			_rect(ci, 13.4, 5, 3.6, 14, color)
		&"close":
			_line(ci, Vector2(6.5, 6.5), Vector2(17.5, 17.5), color, 2.0)
			_line(ci, Vector2(17.5, 6.5), Vector2(6.5, 17.5), color, 2.0)
		&"info":
			_notice_dot(ci, UITheme.LAPIS_PALE, false)
		&"good":
			_notice_good(ci)
		&"warning":
			_notice_triangle(ci, UITheme.WARNING)
		&"crisis":
			_notice_triangle(ci, UITheme.CRISIS)
		&"inspect":
			_inspect(ci, color)
		&"canal":
			_canal(ci)
		&"sluice":
			_sluice(ci)
		&"fill":
			_fill(ci)
		&"farm":
			_farm(ci)
		&"demolish":
			_demolish(ci)
		&"ziggurat":
			_ziggurat(ci)
		&"barley_terrace":
			_terrace(ci)
		&"kiln":
			_kiln(ci)
		&"reed_yard":
			_reed_yard(ci)
		&"foundry":
			_foundry(ci)
		&"quay":
			_quay(ci)
		&"edubba":
			_edubba(ci)
		&"rampart":
			_rampart(ci)
		&"lapis_gate":
			_lapis_gate(ci)
		&"infirmary":
			_infirmary(ci)
		&"brewery":
			_brewery(ci)
		&"granary":
			_granary(ci)
		&"great_barge":
			_great_barge(ci)
		&"decree":
			_decree(ci)
		&"chronicle":
			_chronicle(ci)
		&"menu":
			for i in 3:
				_rect(ci, 4.5, 6.0 + i * 5.0, 15.0, 2.2, color)
		&"act":
			_act(ci)
		&"event":
			_event(ci)
		&"omen":
			_omen(ci)
		&"ending":
			_ending(ci)
		&"petition":
			_petition(ci)
		&"battle":
			_battle(ci)
		&"diplomacy":
			_diplomacy(ci)
		&"expedition":
			_expedition(ci)
		&"lock":
			_lock(ci, color)
		&"check":
			ci.draw_polyline(PackedVector2Array([Vector2(5, 12.5), Vector2(10, 17.5), Vector2(19.5, 6.5)]), color, 2.4, true)
		&"seal":
			_seal(ci)
		&"drought":
			_sun(ci, C_FIRE, C_FIRE_LIGHT, true)
		&"deluge":
			_deluge(ci)
		&"storm":
			_storm(ci)
		&"crown":
			_crown(ci)
		&"deity_enki":
			_deity_enki(ci)
		&"deity_inanna":
			_deity_inanna(ci)
		&"deity_enlil":
			_deity_enlil(ci)
		&"deity_utu":
			_sun(ci, UITheme.GOLD, UITheme.GOLD_BRIGHT, false)
		&"deity_nanna":
			_deity_nanna(ci)
		&"deity_ningirsu":
			_deity_ningirsu(ci)
		&"muster":
			_muster(ci)
		&"region":
			_region(ci)
		&"weir":
			_weir(ci)
		&"unit_levy":
			_unit_levy(ci)
		&"unit_phalanx":
			_unit_phalanx(ci)
		&"unit_archer":
			_unit_archer(ci)
		&"unit_battle_cart":
			_unit_battle_cart(ci)
		&"unit_war_barge":
			_unit_war_barge(ci)
		&"unit_sapper":
			_unit_sapper(ci)
		&"unit_retinue":
			_unit_retinue(ci)
		&"unit_citizen_levy":
			_unit_citizen_levy(ci, color)
		_:
			_house(ci)


# --- Primitives ----------------------------------------------------------------------------

static func _poly(ci: CanvasItem, points: Array, color: Color) -> void:
	var pts := PackedVector2Array(points)
	ci.draw_colored_polygon(pts, color)
	pts.append(pts[0])
	ci.draw_polyline(pts, color, 0.5, true)


static func _rect(ci: CanvasItem, x: float, y: float, w: float, h: float, color: Color) -> void:
	ci.draw_rect(Rect2(x, y, w, h), color)


static func _line(ci: CanvasItem, a: Vector2, b: Vector2, color: Color, width: float = 1.2) -> void:
	ci.draw_line(a, b, color, width, true)


static func _dot(ci: CanvasItem, center: Vector2, radius: float, color: Color) -> void:
	ci.draw_circle(center, radius, color, true, -1.0, true)


static func _ring(ci: CanvasItem, center: Vector2, radius: float, color: Color, width: float, from: float = 0.0, to: float = TAU) -> void:
	ci.draw_arc(center, radius, from, to, 28, color, width, true)


## Teardrop: round belly at `center`, tip at y = `tip_y`.
static func _drop(ci: CanvasItem, center: Vector2, radius: float, tip_y: float, fill: Color, shine: Color) -> void:
	var pts: Array = [Vector2(center.x, tip_y)]
	var steps := 14
	for i in steps + 1:
		var a := deg_to_rad(-40.0 + 260.0 * float(i) / steps)
		pts.append(center + Vector2(cos(a), sin(a)) * radius)
	_poly(ci, pts, fill)
	_ring(ci, center, radius * 0.58, shine, 1.2, deg_to_rad(150.0), deg_to_rad(225.0))


# --- Resources -----------------------------------------------------------------------------

static func _barley(ci: CanvasItem) -> void:
	_line(ci, Vector2(12, 22.5), Vector2(12, 6), C_STEM, 1.3)
	for i in 4:
		var y := 9.0 + i * 3.3
		_line(ci, Vector2(11.6, y + 1.6), Vector2(7.2, y - 2.2), C_GRAIN, 2.4)
		_line(ci, Vector2(12.4, y + 1.6), Vector2(16.8, y - 2.2), C_GRAIN, 2.4)
	_line(ci, Vector2(12, 7.5), Vector2(12, 2.2), C_GRAIN, 2.4)
	_line(ci, Vector2(7.2, 6.8), Vector2(5.4, 3.6), C_GRAIN, 0.8)
	_line(ci, Vector2(16.8, 6.8), Vector2(18.6, 3.6), C_GRAIN, 0.8)


static func _brick(ci: CanvasItem, x: float, y: float, w: float, h: float) -> void:
	_rect(ci, x, y, w, h, C_BRICK)
	_rect(ci, x, y, w, 1.4, C_BRICK_LIGHT)
	_rect(ci, x, y + h - 1.4, w, 1.4, C_BRICK_DARK)


static func _mudbrick(ci: CanvasItem) -> void:
	_brick(ci, 2, 13, 9.5, 7.5)
	_brick(ci, 12.5, 13, 9.5, 7.5)
	_brick(ci, 7.2, 4.5, 9.6, 7.5)


static func _bitumen(ci: CanvasItem) -> void:
	# reed stalk behind the drop
	_line(ci, Vector2(19.5, 21.5), Vector2(18.6, 6), C_STEM, 1.2)
	_line(ci, Vector2(18.7, 8.5), Vector2(18.4, 3), C_WOOD, 2.4)
	var pts: Array = [Vector2(10, 2.5)]
	for i in 15:
		var a := deg_to_rad(-40.0 + 260.0 * float(i) / 14.0)
		pts.append(Vector2(10, 14.5) + Vector2(cos(a), sin(a)) * 6.5)
	_poly(ci, pts, C_PITCH)
	pts.append(pts[0])
	ci.draw_polyline(PackedVector2Array(pts), C_PITCH_EDGE, 1.1, true)
	_ring(ci, Vector2(10, 14.5), 3.6, C_PITCH_EDGE, 1.2, deg_to_rad(150.0), deg_to_rad(225.0))


static func _copper(ci: CanvasItem) -> void:
	# Bronze Age "oxhide" ingot
	_poly(ci, [
		Vector2(3.5, 5.5), Vector2(8, 7.5), Vector2(16, 7.5), Vector2(20.5, 5.5), Vector2(18.6, 12),
		Vector2(20.5, 18.5), Vector2(16, 16.5), Vector2(8, 16.5), Vector2(3.5, 18.5), Vector2(5.4, 12),
	], C_COPPER)
	_line(ci, Vector2(8, 9.4), Vector2(16, 9.4), C_COPPER_LIGHT, 1.2)


static func _tin(ci: CanvasItem) -> void:
	_poly(ci, [Vector2(2.5, 18.5), Vector2(21.5, 18.5), Vector2(18.2, 10), Vector2(5.8, 10)], C_TIN)
	_poly(ci, [Vector2(5.8, 10), Vector2(18.2, 10), Vector2(16.4, 6.5), Vector2(7.6, 6.5)], C_TIN_LIGHT)
	_line(ci, Vector2(2.5, 18.5), Vector2(21.5, 18.5), Color("#7F8A92"), 1.2)


static func _bronze(ci: CanvasItem) -> void:
	# leaf-bladed dagger
	_poly(ci, [Vector2(12, 1.5), Vector2(15.4, 10.5), Vector2(14, 15.8), Vector2(10, 15.8), Vector2(8.6, 10.5)], C_BRONZE)
	_line(ci, Vector2(12, 3.5), Vector2(12, 15), UITheme.GOLD_BRIGHT, 0.9)
	_rect(ci, 7.5, 15.6, 9, 1.9, C_BRONZE_DARK)
	_rect(ci, 10.9, 17.5, 2.2, 3.6, C_WOOD)
	_dot(ci, Vector2(12, 21.6), 1.5, C_BRONZE_DARK)


static func _silver(ci: CanvasItem) -> void:
	_ring(ci, Vector2(12, 12), 7.0, C_SILVER, 3.2)
	_ring(ci, Vector2(12, 12), 7.8, Color.WHITE, 1.0, deg_to_rad(195.0), deg_to_rad(280.0))


static func _cedar(ci: CanvasItem) -> void:
	_rect(ci, 10.9, 18.5, 2.2, 4, C_WOOD_DARK)
	_poly(ci, [Vector2(12, 9.5), Vector2(20.5, 19), Vector2(3.5, 19)], C_CEDAR_DARK)
	_poly(ci, [Vector2(12, 5.5), Vector2(18.5, 14), Vector2(5.5, 14)], C_CEDAR)
	_poly(ci, [Vector2(12, 1.5), Vector2(16.5, 9), Vector2(7.5, 9)], C_CEDAR.lightened(0.12))


## Clay tablet with wedge marks; `left` is the x of its left edge (width 15).
static func _tablet(ci: CanvasItem, left: float) -> void:
	var r := left + 15.5
	_poly(ci, [
		Vector2(left + 1, 3), Vector2(r - 1, 3), Vector2(r, 4), Vector2(r, 20), Vector2(r - 1, 21),
		Vector2(left + 1, 21), Vector2(left, 20), Vector2(left, 4),
	], C_TABLET)
	for row in 4:
		var y := 6.5 + row * 3.8
		for col in 3:
			var x := left + 2.6 + col * 4.2 + (1.2 if row % 2 == 1 else 0.0)
			_line(ci, Vector2(x, y), Vector2(x + 2.4, y), C_INK, 0.9)
			_line(ci, Vector2(x, y - 1.2), Vector2(x, y + 1.2), C_INK, 0.9)


static func _citizen(ci: CanvasItem, color: Color) -> void:
	_dot(ci, Vector2(12, 7.2), 4.2, color)
	_poly(ci, [
		Vector2(4, 21.5), Vector2(4.8, 16.2), Vector2(8.4, 13.4), Vector2(15.6, 13.4), Vector2(19.2, 16.2), Vector2(20, 21.5),
	], color)


static func _devotion(ci: CanvasItem) -> void:
	# eight-pointed star of the heavens
	var pts: Array = []
	for i in 16:
		var a := -PI / 2.0 + TAU * float(i) / 16.0
		var radius := 10.5 if i % 2 == 0 else 4.4
		pts.append(Vector2(12, 12) + Vector2(cos(a), sin(a)) * radius)
	_poly(ci, pts, UITheme.GOLD)
	_dot(ci, Vector2(12, 12), 2.3, UITheme.GOLD_BRIGHT)


static func _unrest(ci: CanvasItem) -> void:
	# raised fist
	var skin := UITheme.CRISIS
	var shade := skin.darkened(0.35)
	_rect(ci, 9.2, 15, 6.4, 7.5, skin.darkened(0.15))
	_poly(ci, [
		Vector2(6.5, 7.2), Vector2(7.6, 5.8), Vector2(17.4, 5.8), Vector2(18.5, 7.2), Vector2(18.5, 14.6),
		Vector2(16.8, 16.2), Vector2(8.2, 16.2), Vector2(6.5, 14.6),
	], skin)
	for i in 3:
		var x := 9.6 + i * 2.9
		_line(ci, Vector2(x, 6.2), Vector2(x, 10.4), shade, 0.9)
	_poly(ci, [Vector2(5.2, 10.6), Vector2(13.6, 10.6), Vector2(13.6, 13.8), Vector2(6.4, 13.8)], skin.lightened(0.18))
	_line(ci, Vector2(5.2, 10.6), Vector2(13.6, 10.6), shade, 0.8)


static func _salt(ci: CanvasItem) -> void:
	var salt := UITheme.SALT
	var facet := Color("#B9AF9C")
	_poly(ci, [Vector2(10, 3), Vector2(16.5, 12.5), Vector2(10, 21.5), Vector2(3.5, 12.5)], salt)
	_line(ci, Vector2(10, 3), Vector2(10, 21.5), facet, 0.9)
	_line(ci, Vector2(3.5, 12.5), Vector2(16.5, 12.5), facet, 0.9)
	_poly(ci, [Vector2(18.5, 11), Vector2(22, 16), Vector2(18.5, 21), Vector2(15, 16)], salt.darkened(0.08))
	_line(ci, Vector2(18.5, 11), Vector2(18.5, 21), facet, 0.8)


static func _wave(ci: CanvasItem, y: float, color: Color, width: float, from_x: float = 2.5, to_x: float = 21.5) -> void:
	var pts := PackedVector2Array()
	var steps := 18
	for i in steps + 1:
		var t := float(i) / steps
		pts.append(Vector2(lerpf(from_x, to_x, t), y + sin(t * TAU * 1.5) * 1.5))
	ci.draw_polyline(pts, color, width, true)


static func _river(ci: CanvasItem) -> void:
	_wave(ci, 6.5, C_WATER_LIGHT, 1.8)
	_wave(ci, 12, C_WATER, 1.8)
	_wave(ci, 17.5, C_WATER_LIGHT, 1.8)


static func _elevation(ci: CanvasItem) -> void:
	_rect(ci, 2.5, 16, 19, 4.5, C_BRICK_DARK)
	_rect(ci, 7, 11.5, 14.5, 4.5, C_BRICK)
	_rect(ci, 12, 7, 9.5, 4.5, C_BRICK_LIGHT)
	_line(ci, Vector2(2.5, 20.8), Vector2(21.5, 20.8), C_WATER, 1.4)


# --- Notices -------------------------------------------------------------------------------

static func _notice_dot(ci: CanvasItem, color: Color, _filled: bool) -> void:
	_ring(ci, Vector2(12, 12), 8.0, color, 1.8)
	_dot(ci, Vector2(12, 7.6), 1.4, color)
	_rect(ci, 11.0, 10.4, 2.0, 7.0, color)


static func _notice_good(ci: CanvasItem) -> void:
	var color := UITheme.GOOD
	_ring(ci, Vector2(12, 12), 8.0, color, 1.8)
	ci.draw_polyline(PackedVector2Array([Vector2(7.8, 12.4), Vector2(10.8, 15.4), Vector2(16.4, 8.8)]), color, 2.0, true)


static func _notice_triangle(ci: CanvasItem, color: Color) -> void:
	var pts := PackedVector2Array([Vector2(12, 3.5), Vector2(21.5, 20), Vector2(2.5, 20), Vector2(12, 3.5)])
	ci.draw_polyline(pts, color, 1.9, true)
	_rect(ci, 11.0, 9.2, 2.0, 5.8, color)
	_dot(ci, Vector2(12, 17.3), 1.3, color)


# --- Tools ---------------------------------------------------------------------------------

static func _inspect(ci: CanvasItem, color: Color) -> void:
	_line(ci, Vector2(14.6, 14.6), Vector2(20.8, 20.8), UITheme.GOLD, 2.8)
	_ring(ci, Vector2(10.2, 10.2), 6.0, color, 2.0)
	_ring(ci, Vector2(10.2, 10.2), 3.4, Color(color, 0.45), 1.0, deg_to_rad(180.0), deg_to_rad(270.0))


static func _canal(ci: CanvasItem) -> void:
	# cross-section of a dug channel carrying water
	_poly(ci, [Vector2(1.5, 8), Vector2(7.5, 8), Vector2(10, 18), Vector2(1.5, 18)], C_BRICK)
	_poly(ci, [Vector2(22.5, 8), Vector2(16.5, 8), Vector2(14, 18), Vector2(22.5, 18)], C_BRICK)
	_rect(ci, 1.5, 17.6, 21, 3.4, C_BRICK_DARK)
	_poly(ci, [Vector2(8.2, 11), Vector2(15.8, 11), Vector2(14, 17.8), Vector2(10, 17.8)], C_WATER)
	_line(ci, Vector2(8.6, 11.2), Vector2(15.4, 11.2), C_WATER_LIGHT, 1.2)
	_line(ci, Vector2(1.5, 8), Vector2(7.5, 8), C_STEM, 1.4)
	_line(ci, Vector2(16.5, 8), Vector2(22.5, 8), C_STEM, 1.4)


static func _sluice(ci: CanvasItem) -> void:
	_rect(ci, 7, 15.5, 10, 5.5, C_WATER)
	_line(ci, Vector2(7, 15.8), Vector2(17, 15.8), C_WATER_LIGHT, 1.0)
	_rect(ci, 7, 6, 10, 7.6, C_WOOD)
	_line(ci, Vector2(10.3, 6), Vector2(10.3, 13.6), C_WOOD_DARK, 0.8)
	_line(ci, Vector2(13.7, 6), Vector2(13.7, 13.6), C_WOOD_DARK, 0.8)
	_rect(ci, 3.5, 4, 3.5, 17, C_BRICK)
	_rect(ci, 17, 4, 3.5, 17, C_BRICK)
	_rect(ci, 2.5, 2.5, 19, 2.6, C_BRICK_LIGHT)


static func _arrow_down(ci: CanvasItem, x: float, top: float, bottom: float, color: Color) -> void:
	_line(ci, Vector2(x, top), Vector2(x, bottom - 2.0), color, 1.8)
	_poly(ci, [Vector2(x - 3.2, bottom - 3.6), Vector2(x + 3.2, bottom - 3.6), Vector2(x, bottom)], color)


static func _fill(ci: CanvasItem) -> void:
	_poly(ci, [
		Vector2(2.5, 21), Vector2(4.5, 16.5), Vector2(8.5, 13.6), Vector2(15.5, 13.6), Vector2(19.5, 16.5), Vector2(21.5, 21),
	], C_BRICK)
	_line(ci, Vector2(2.5, 21), Vector2(21.5, 21), C_BRICK_DARK, 1.4)
	_arrow_down(ci, 12, 2, 11.5, UITheme.GOLD)


static func _farm(ci: CanvasItem) -> void:
	_line(ci, Vector2(3, 20.5), Vector2(21, 20.5), C_SOIL, 2.2)
	_line(ci, Vector2(12, 20), Vector2(12, 9.5), UITheme.GREEN, 1.6)
	_poly(ci, [Vector2(12, 13.5), Vector2(6.5, 12.5), Vector2(3.5, 7), Vector2(9.5, 8.2)], UITheme.GREEN_LIGHT)
	_poly(ci, [Vector2(12, 10.5), Vector2(17.5, 9.5), Vector2(20.5, 3.5), Vector2(14.5, 5)], UITheme.GREEN)


static func _demolish(ci: CanvasItem) -> void:
	_line(ci, Vector2(4.5, 20.5), Vector2(14.5, 8.5), C_WOOD, 2.4)
	_poly(ci, [Vector2(10.2, 6.6), Vector2(14.4, 2.4), Vector2(21, 9), Vector2(16.8, 13.2)], C_STONE)
	_line(ci, Vector2(10.2, 6.6), Vector2(14.4, 2.4), Color.WHITE, 0.8)
	_rect(ci, 16.5, 17.5, 3, 3, UITheme.CRISIS)
	_rect(ci, 20, 14.5, 2.2, 2.2, UITheme.CRISIS.darkened(0.2))
	_rect(ci, 12.5, 19.5, 2, 2, UITheme.CRISIS.darkened(0.2))


# --- Buildings -----------------------------------------------------------------------------

static func _ziggurat(ci: CanvasItem) -> void:
	_rect(ci, 1.5, 17, 21, 4.5, C_BRICK_DARK)
	_rect(ci, 4.5, 12.8, 15, 4.2, C_BRICK)
	_rect(ci, 7.5, 8.6, 9, 4.2, C_BRICK_LIGHT)
	_rect(ci, 10, 4.6, 4, 4, C_LAPIS)
	_rect(ci, 11, 12.8, 2, 8.7, Color("#F0D2A2"))
	_dot(ci, Vector2(12, 3), 1.4, UITheme.GOLD_BRIGHT)


static func _terrace(ci: CanvasItem) -> void:
	_rect(ci, 1.5, 16.5, 21, 3.5, C_SOIL)
	_rect(ci, 1.5, 20, 21, 2, C_WATER)
	for i in 4:
		var x := 4.5 + i * 5.0
		_line(ci, Vector2(x, 16.5), Vector2(x, 8), UITheme.GREEN_LIGHT, 1.3)
		_line(ci, Vector2(x, 9.5), Vector2(x, 3.5), C_GRAIN, 2.4)


static func _house(ci: CanvasItem) -> void:
	_rect(ci, 4, 10, 16, 11.5, C_BRICK)
	_rect(ci, 2.8, 7.6, 18.4, 2.6, C_BRICK_LIGHT)
	_rect(ci, 14, 4.2, 4.6, 3.4, C_BRICK)
	_rect(ci, 10, 14.5, 4, 7, C_DOOR)
	_rect(ci, 6, 12.6, 2.4, 2.4, C_DOOR)
	_rect(ci, 15.6, 12.6, 2.4, 2.4, C_DOOR)


static func _kiln(ci: CanvasItem) -> void:
	_dot(ci, Vector2(13.5, 4.2), 2.0, Color(C_SMOKE, 0.8))
	_dot(ci, Vector2(17, 2.6), 1.4, Color(C_SMOKE, 0.6))
	_poly(ci, [
		Vector2(3.5, 21.5), Vector2(3.5, 14.5), Vector2(5.5, 10), Vector2(9, 7.4), Vector2(15, 7.4),
		Vector2(18.5, 10), Vector2(20.5, 14.5), Vector2(20.5, 21.5),
	], C_BRICK)
	_poly(ci, [Vector2(9.2, 21.5), Vector2(9.2, 16.2), Vector2(12, 13.8), Vector2(14.8, 16.2), Vector2(14.8, 21.5)], C_FIRE)
	_poly(ci, [Vector2(10.8, 21.5), Vector2(10.8, 17.6), Vector2(12, 16.4), Vector2(13.2, 17.6), Vector2(13.2, 21.5)], C_FIRE_LIGHT)


static func _reed_yard(ci: CanvasItem) -> void:
	_line(ci, Vector2(2, 21), Vector2(22, 21), C_WATER, 1.6)
	for i in 3:
		var x := 4.5 + i * 3.8
		var top := 5.0 + (2.0 if i == 1 else 0.0)
		_line(ci, Vector2(x, 21), Vector2(x, top), C_STEM, 1.3)
		_line(ci, Vector2(x, top + 4.5), Vector2(x, top - 1.5), C_WOOD, 2.6)
	var center := Vector2(18, 15.5)
	var pts: Array = [Vector2(18, 7.5)]
	for i in 13:
		var a := deg_to_rad(-40.0 + 260.0 * float(i) / 12.0)
		pts.append(center + Vector2(cos(a), sin(a)) * 4.0)
	_poly(ci, pts, C_PITCH)
	pts.append(pts[0])
	ci.draw_polyline(PackedVector2Array(pts), C_PITCH_EDGE, 1.0, true)


static func _foundry(ci: CanvasItem) -> void:
	_poly(ci, [Vector2(12, 1.5), Vector2(15.2, 6.6), Vector2(12, 9), Vector2(8.8, 6.6)], C_FIRE)
	_poly(ci, [Vector2(4, 21.5), Vector2(6.8, 9), Vector2(17.2, 9), Vector2(20, 21.5)], C_BRICK_DARK)
	_line(ci, Vector2(6.8, 9), Vector2(17.2, 9), C_BRICK_LIGHT, 1.4)
	_rect(ci, 9, 13.5, 6, 8, C_FIRE)
	_rect(ci, 10.4, 15.6, 3.2, 5.9, C_FIRE_LIGHT)


static func _quay(ci: CanvasItem) -> void:
	_line(ci, Vector2(12, 14.5), Vector2(12, 2.5), Color("#D9C9A8"), 1.3)
	_poly(ci, [Vector2(13, 3.5), Vector2(19.5, 12.5), Vector2(13, 12.5)], UITheme.SALT)
	_poly(ci, [Vector2(1.5, 14), Vector2(22.5, 14), Vector2(18.5, 19.5), Vector2(5.5, 19.5)], C_WOOD)
	_line(ci, Vector2(1.5, 14), Vector2(22.5, 14), C_WOOD_DARK, 1.2)
	_wave(ci, 21.6, C_WATER, 1.5, 1.5, 22.5)


## Two raised brick silos with a heap of barley at the hatch.
static func _granary(ci: CanvasItem) -> void:
	for i in 2:
		var x := 2.5 + i * 10.0
		_poly(ci, [
			Vector2(x, 21.5), Vector2(x, 11.5), Vector2(x + 1.6, 7.6), Vector2(x + 4.5, 5.8),
			Vector2(x + 7.4, 7.6), Vector2(x + 9.0, 11.5), Vector2(x + 9.0, 21.5),
		], C_BRICK if i == 0 else C_BRICK_LIGHT)
		_line(ci, Vector2(x, 14.2), Vector2(x + 9.0, 14.2), C_BRICK_DARK, 0.9)
		_line(ci, Vector2(x, 17.8), Vector2(x + 9.0, 17.8), C_BRICK_DARK, 0.9)
		_rect(ci, x + 3.2, 9.2, 2.6, 2.6, C_DOOR)
	_poly(ci, [Vector2(7.5, 21.5), Vector2(12, 16.6), Vector2(16.5, 21.5)], C_GRAIN)
	_line(ci, Vector2(1.5, 21.6), Vector2(22.5, 21.6), C_BRICK_DARK, 1.2)


## The Great Barge: a deep pitched hull with a reed cabin, riding the flood.
static func _great_barge(ci: CanvasItem) -> void:
	_rect(ci, 7.5, 5.2, 9.0, 5.4, C_TABLET)
	_poly(ci, [Vector2(6.3, 5.4), Vector2(12, 2.2), Vector2(17.7, 5.4)], C_STEM)
	_rect(ci, 10.8, 7.0, 2.4, 3.6, C_DOOR)
	_poly(ci, [
		Vector2(1.2, 10.2), Vector2(3.4, 8.4), Vector2(5.0, 10.6), Vector2(19.0, 10.6), Vector2(20.6, 8.4),
		Vector2(22.8, 10.2), Vector2(19.6, 18.6), Vector2(4.4, 18.6),
	], C_PITCH)
	_line(ci, Vector2(3.6, 12.6), Vector2(20.4, 12.6), C_PITCH_EDGE, 1.0)
	_line(ci, Vector2(4.6, 15.4), Vector2(19.4, 15.4), C_WOOD, 0.9)
	_wave(ci, 21.2, C_LAPIS, 1.5, 1.5, 22.5)


static func _edubba(ci: CanvasItem) -> void:
	_tablet(ci, 2.0)
	_rect(ci, 2.4, 3.2, 14.7, 2.0, C_LAPIS)
	_line(ci, Vector2(15.5, 20.5), Vector2(21.5, 4.5), C_LAPIS, 2.2)
	_line(ci, Vector2(15.5, 20.5), Vector2(16.6, 17.6), UITheme.GOLD_BRIGHT, 2.2)


static func _rampart(ci: CanvasItem) -> void:
	_rect(ci, 1.5, 10, 21, 11.5, C_BRICK)
	for i in 3:
		_rect(ci, 1.5 + i * 8.25, 5.5, 4.5, 4.6, C_BRICK)
		_rect(ci, 1.5 + i * 8.25, 5.5, 4.5, 1.2, C_BRICK_LIGHT)
	_line(ci, Vector2(1.5, 14), Vector2(22.5, 14), C_BRICK_DARK, 0.9)
	_line(ci, Vector2(1.5, 17.8), Vector2(22.5, 17.8), C_BRICK_DARK, 0.9)
	for i in 3:
		_line(ci, Vector2(5.5 + i * 6.5, 14), Vector2(5.5 + i * 6.5, 17.8), C_BRICK_DARK, 0.9)
		_line(ci, Vector2(8.5 + i * 6.0, 17.8), Vector2(8.5 + i * 6.0, 21.5), C_BRICK_DARK, 0.9)


static func _lapis_gate(ci: CanvasItem) -> void:
	_rect(ci, 4.5, 7, 15, 14.5, C_LAPIS)
	for i in 3:
		_rect(ci, 4.5 + i * 5.5, 3, 4, 4.2, C_LAPIS)
	_rect(ci, 4.5, 8.4, 15, 1.4, UITheme.GOLD)
	_poly(ci, [
		Vector2(8.6, 21.5), Vector2(8.6, 15), Vector2(10, 12.8), Vector2(12, 12), Vector2(14, 12.8), Vector2(15.4, 15), Vector2(15.4, 21.5),
	], Color("#0F1524"))


static func _infirmary(ci: CanvasItem) -> void:
	_line(ci, Vector2(12, 12), Vector2(12, 3.5), UITheme.GREEN, 1.4)
	_poly(ci, [Vector2(12, 9), Vector2(7, 8), Vector2(8.2, 3.8)], UITheme.GREEN_LIGHT)
	_poly(ci, [Vector2(12, 7), Vector2(17, 6), Vector2(15.8, 1.8)], UITheme.GREEN_LIGHT)
	_poly(ci, [Vector2(3.5, 12), Vector2(20.5, 12), Vector2(18.4, 17), Vector2(15, 19.6), Vector2(9, 19.6), Vector2(5.6, 17)], C_TABLET)
	_line(ci, Vector2(3.5, 12), Vector2(20.5, 12), C_BRICK_DARK, 1.2)
	_rect(ci, 8.6, 19.6, 6.8, 2, C_BRICK_DARK)


static func _brewery(ci: CanvasItem) -> void:
	_line(ci, Vector2(12.5, 6), Vector2(20, 1.5), UITheme.GOLD_BRIGHT, 1.3)
	_poly(ci, [
		Vector2(9, 4.5), Vector2(15, 4.5), Vector2(14.4, 7.4), Vector2(18.5, 11.5), Vector2(18.5, 17),
		Vector2(15.6, 21.5), Vector2(8.4, 21.5), Vector2(5.5, 17), Vector2(5.5, 11.5), Vector2(9.6, 7.4),
	], C_BRICK)
	_rect(ci, 8.2, 3, 7.6, 1.9, C_BRICK_LIGHT)
	_line(ci, Vector2(5.8, 13), Vector2(18.2, 13), C_BRICK_DARK, 1.1)
	_line(ci, Vector2(6.2, 15.6), Vector2(17.8, 15.6), C_BRICK_DARK, 1.1)


# --- Court, chronicle and omens --------------------------------------------------------------

## Royal decree: a clay tablet stamped with a lapis seal.
static func _decree(ci: CanvasItem) -> void:
	_tablet(ci, 3.0)
	_dot(ci, Vector2(16.5, 16.5), 5.2, C_LAPIS_DARK)
	_dot(ci, Vector2(16.5, 16.5), 3.8, C_LAPIS)
	_dot(ci, Vector2(16.5, 16.5), 1.3, UITheme.GOLD_BRIGHT)


## Clay Chronicle: a stack of tablets.
static func _chronicle(ci: CanvasItem) -> void:
	_poly(ci, [Vector2(3, 17.5), Vector2(21, 17.5), Vector2(21, 21.5), Vector2(3, 21.5)], C_TABLET.darkened(0.3))
	_poly(ci, [Vector2(4.5, 12.5), Vector2(19.5, 12.5), Vector2(19.5, 16.8), Vector2(4.5, 16.8)], C_TABLET.darkened(0.15))
	_poly(ci, [Vector2(5.5, 3), Vector2(18.5, 3), Vector2(18.5, 11.8), Vector2(5.5, 11.8)], C_TABLET)
	for row in 2:
		for col in 3:
			var x := 7.4 + col * 3.6
			var y := 5.8 + row * 3.4
			_line(ci, Vector2(x, y), Vector2(x + 2.0, y), C_INK, 0.9)
			_line(ci, Vector2(x, y - 1.0), Vector2(x, y + 1.0), C_INK, 0.9)


## A new act: the sun rising over the mound.
static func _act(ci: CanvasItem) -> void:
	for i in 5:
		var a := PI + PI * float(i + 0.5) / 5.0
		_line(ci, Vector2(12, 15) + Vector2(cos(a), sin(a)) * 7.5, Vector2(12, 15) + Vector2(cos(a), sin(a)) * 11.0, UITheme.GOLD, 1.5)
	var pts: Array = []
	for i in 13:
		var a := PI + PI * float(i) / 12.0
		pts.append(Vector2(12, 15) + Vector2(cos(a), sin(a)) * 5.6)
	_poly(ci, pts, UITheme.GOLD_BRIGHT)
	_rect(ci, 2.5, 15, 19, 2.2, C_BRICK)
	_rect(ci, 5, 17.2, 14, 2.2, C_BRICK_DARK)


## World event: a ram's horn sounded over the city.
static func _event(ci: CanvasItem) -> void:
	_poly(ci, [Vector2(3.5, 10.5), Vector2(13, 7.5), Vector2(20.5, 3.5), Vector2(20.5, 20.5), Vector2(13, 16.5), Vector2(3.5, 13.5)], UITheme.GOLD)
	_poly(ci, [Vector2(13, 7.5), Vector2(20.5, 3.5), Vector2(20.5, 20.5), Vector2(13, 16.5)], UITheme.GOLD_BRIGHT)
	_rect(ci, 6.2, 13.6, 2.6, 6.0, C_BRONZE_DARK)


## Omen: crescent moon with a star.
static func _omen(ci: CanvasItem) -> void:
	_moon(ci, Vector2(10.5, 13), 8.0, UITheme.LAPIS_PALE)
	var pts: Array = []
	for i in 8:
		var a := -PI / 2.0 + TAU * float(i) / 8.0
		var radius := 3.6 if i % 2 == 0 else 1.4
		pts.append(Vector2(17.5, 6.5) + Vector2(cos(a), sin(a)) * radius)
	_poly(ci, pts, UITheme.GOLD_BRIGHT)


static func _moon(ci: CanvasItem, center: Vector2, radius: float, color: Color) -> void:
	ci.draw_colored_polygon(moon_points(center, radius), color)


## Outline of a crescent opening to the right: the disc of `radius` with a smaller disc bitten
## out of it. The two arcs meet exactly at the horns, so the outline never crosses itself.
static func moon_points(center: Vector2, radius: float) -> PackedVector2Array:
	var bite_offset := radius * 0.42
	var bite_radius := radius * 0.78
	var horn_x := (radius * radius - bite_radius * bite_radius + bite_offset * bite_offset) / (2.0 * bite_offset)
	var horn_y := sqrt(maxf(radius * radius - horn_x * horn_x, 0.0))
	var outer := atan2(horn_y, horn_x)
	var inner := atan2(horn_y, horn_x - bite_offset)
	var pts := PackedVector2Array()
	var steps := 18
	for i in steps + 1:
		var a := lerpf(outer, TAU - outer, float(i) / steps)
		pts.append(center + Vector2(cos(a), sin(a)) * radius)
	for i in range(1, steps):   # the horns themselves are already in the outer arc
		var a := lerpf(TAU - inner, inner, float(i) / steps)
		pts.append(center + Vector2(bite_offset, 0.0) + Vector2(cos(a), sin(a)) * bite_radius)
	return pts


## The ending: a round-topped stele.
static func _ending(ci: CanvasItem) -> void:
	var pts: Array = [Vector2(6, 21.5), Vector2(6, 9)]
	for i in 9:
		var a := PI + PI * float(i) / 8.0
		pts.append(Vector2(12, 9) + Vector2(cos(a), sin(a)) * 6.0)
	pts.append(Vector2(18, 21.5))
	_poly(ci, pts, C_STONE)
	for row in 3:
		_line(ci, Vector2(8.5, 10.5 + row * 3.4), Vector2(15.5, 10.5 + row * 3.4), C_STONE.darkened(0.4), 1.0)
	_rect(ci, 4, 20.5, 16, 2, C_STONE.darkened(0.3))


## Court petition: an open hand raised before the throne.
static func _petition(ci: CanvasItem) -> void:
	var skin := Color("#C28A5A")
	_poly(ci, [Vector2(7, 21.5), Vector2(7, 13), Vector2(17, 13), Vector2(17, 21.5)], skin)
	for i in 4:
		var x := 7.0 + i * 2.6
		var top := 5.5 if i == 1 or i == 2 else 7.0
		_rect(ci, x, top, 2.1, 8.5, skin)
		_dot(ci, Vector2(x + 1.05, top), 1.05, skin)
	_poly(ci, [Vector2(17, 14), Vector2(20.5, 10.5), Vector2(21.6, 12), Vector2(18.2, 17.5), Vector2(17, 17.5)], skin)
	_line(ci, Vector2(8.5, 17), Vector2(15.5, 17), skin.darkened(0.3), 0.9)


## Battle: crossed bronze spears.
static func _battle(ci: CanvasItem) -> void:
	_line(ci, Vector2(4.5, 20.5), Vector2(17, 6.5), C_WOOD, 1.6)
	_line(ci, Vector2(19.5, 20.5), Vector2(7, 6.5), C_WOOD, 1.6)
	_poly(ci, [Vector2(20.5, 2.5), Vector2(18.8, 8.2), Vector2(15.4, 4.9)], C_BRONZE)
	_poly(ci, [Vector2(3.5, 2.5), Vector2(5.2, 8.2), Vector2(8.6, 4.9)], C_BRONZE)
	_dot(ci, Vector2(12, 13.6), 3.2, C_BRONZE_DARK)
	_dot(ci, Vector2(12, 13.6), 1.4, UITheme.GOLD_BRIGHT)


## Diplomacy: a treaty tablet sealed by both cities (a lapis seal and a bronze one).
static func _diplomacy(ci: CanvasItem) -> void:
	_poly(ci, [
		Vector2(3.5, 3), Vector2(20.5, 3), Vector2(21.5, 4), Vector2(21.5, 15), Vector2(20.5, 16),
		Vector2(3.5, 16), Vector2(2.5, 15), Vector2(2.5, 4),
	], C_TABLET)
	for row in 2:
		var y := 6.6 + row * 3.6
		for col in 4:
			var x := 4.6 + col * 4.1 + (1.1 if row == 1 else 0.0)
			_line(ci, Vector2(x, y), Vector2(x + 2.2, y), C_INK, 0.9)
			_line(ci, Vector2(x, y - 1.1), Vector2(x, y + 1.1), C_INK, 0.9)
	_line(ci, Vector2(8, 14), Vector2(8, 17), C_LAPIS_DARK, 1.4)
	_line(ci, Vector2(16, 14), Vector2(16, 17), C_BRONZE_DARK, 1.4)
	_dot(ci, Vector2(8, 18.2), 3.8, C_LAPIS_DARK)
	_dot(ci, Vector2(8, 18.2), 2.6, C_LAPIS)
	_dot(ci, Vector2(8, 18.2), 0.9, UITheme.GOLD_BRIGHT)
	_dot(ci, Vector2(16, 18.2), 3.8, C_BRONZE_DARK)
	_dot(ci, Vector2(16, 18.2), 2.6, C_BRONZE)
	_dot(ci, Vector2(16, 18.2), 0.9, UITheme.GOLD_BRIGHT)


## Expedition: a marching standard with a lapis pennant, leaving the mound for the far hills.
static func _expedition(ci: CanvasItem) -> void:
	_poly(ci, [Vector2(11, 21.5), Vector2(15.5, 14), Vector2(18, 16.5), Vector2(20, 13.5), Vector2(22, 21.5)], C_STONE.darkened(0.25))
	_poly(ci, [Vector2(2, 21.5), Vector2(6.5, 17.5), Vector2(13.5, 21.5)], C_BRICK_DARK)
	_line(ci, Vector2(7.5, 21.5), Vector2(7.5, 3.5), C_WOOD, 1.6)
	_poly(ci, [Vector2(8.3, 4.5), Vector2(18.5, 7.2), Vector2(8.3, 10.6)], C_LAPIS)
	_poly(ci, [Vector2(8.3, 4.5), Vector2(13, 5.8), Vector2(8.3, 7.6)], C_LAPIS_DARK)
	_dot(ci, Vector2(7.5, 3.2), 1.7, UITheme.GOLD_BRIGHT)
	_line(ci, Vector2(5.3, 11.8), Vector2(9.7, 11.8), C_BRONZE, 1.4)


static func _lock(ci: CanvasItem, color: Color) -> void:
	_ring(ci, Vector2(12, 9.5), 4.6, color, 2.0, PI, TAU)
	_line(ci, Vector2(7.4, 9.5), Vector2(7.4, 12), color, 2.0)
	_line(ci, Vector2(16.6, 9.5), Vector2(16.6, 12), color, 2.0)
	_rect(ci, 5.5, 11.5, 13, 9.5, color)
	_dot(ci, Vector2(12, 15.4), 1.5, UITheme.BASALT)
	_rect(ci, 11.3, 15.4, 1.4, 3.2, UITheme.BASALT)


## Cylinder-seal impression: a lapis roundel with a star.
static func _seal(ci: CanvasItem) -> void:
	_dot(ci, Vector2(12, 12), 10.0, C_LAPIS_DARK)
	_ring(ci, Vector2(12, 12), 8.2, UITheme.GOLD, 1.0)
	var pts: Array = []
	for i in 16:
		var a := -PI / 2.0 + TAU * float(i) / 16.0
		var radius := 6.4 if i % 2 == 0 else 2.6
		pts.append(Vector2(12, 12) + Vector2(cos(a), sin(a)) * radius)
	_poly(ci, pts, UITheme.GOLD_BRIGHT)


## Sun disc with rays. `harsh` draws long straight rays (drought); otherwise the wavy-rayed
## disc of Utu.
static func _sun(ci: CanvasItem, color: Color, light: Color, harsh: bool) -> void:
	var rays := 12 if harsh else 8
	for i in rays:
		var a := TAU * float(i) / rays
		var dir := Vector2(cos(a), sin(a))
		if harsh:
			_line(ci, Vector2(12, 12) + dir * 6.5, Vector2(12, 12) + dir * 10.5, color, 1.4)
		else:
			var side := Vector2(-dir.y, dir.x)
			_poly(ci, [Vector2(12, 12) + dir * 10.8, Vector2(12, 12) + dir * 5.0 + side * 2.0, Vector2(12, 12) + dir * 5.0 - side * 2.0], color)
	_dot(ci, Vector2(12, 12), 5.4, color)
	_dot(ci, Vector2(12, 12), 3.2, light)


static func _deluge(ci: CanvasItem) -> void:
	_poly(ci, [Vector2(8, 13), Vector2(12, 4), Vector2(16, 13)], C_BRICK)
	_rect(ci, 6, 13, 12, 3, C_BRICK_DARK)
	_wave(ci, 14.5, C_LAPIS, 2.2)
	_wave(ci, 18, C_WATER, 2.0)
	_wave(ci, 21, C_WATER_LIGHT, 1.6)


static func _storm(ci: CanvasItem) -> void:
	_dot(ci, Vector2(8.5, 9.5), 4.5, C_SMOKE)
	_dot(ci, Vector2(14, 8), 5.5, C_SMOKE)
	_rect(ci, 5, 9.5, 14.5, 4.5, C_SMOKE)
	_poly(ci, [Vector2(13.5, 12.5), Vector2(9, 18), Vector2(11.8, 18), Vector2(10, 22.5), Vector2(15.8, 16), Vector2(12.8, 16), Vector2(15, 12.5)], UITheme.GOLD_BRIGHT)


## Horned crown of kingship.
static func _crown(ci: CanvasItem) -> void:
	_poly(ci, [Vector2(4, 19.5), Vector2(4, 8), Vector2(8, 13), Vector2(12, 5), Vector2(16, 13), Vector2(20, 8), Vector2(20, 19.5)], UITheme.GOLD)
	_rect(ci, 4, 17, 16, 3, UITheme.GOLD_BRIGHT)
	_dot(ci, Vector2(12, 14.2), 1.5, C_LAPIS)


# --- Patron deities --------------------------------------------------------------------------

## Enki: the vase from which the two rivers flow.
static func _deity_enki(ci: CanvasItem) -> void:
	_poly(ci, [Vector2(9, 9), Vector2(15, 9), Vector2(16.2, 13), Vector2(15, 17.5), Vector2(9, 17.5), Vector2(7.8, 13)], UITheme.GOLD)
	_rect(ci, 9.4, 6.8, 5.2, 2.4, UITheme.GOLD_BRIGHT)
	for side: float in [-1.0, 1.0]:
		var pts := PackedVector2Array()
		var inner := PackedVector2Array()
		for i in 9:
			var t := float(i) / 8.0
			var p := Vector2(12.0 + side * (1.2 + t * 8.2), 6.8 - sin(t * PI) * 4.0 + t * 15.0)
			pts.append(p)
			inner.append(p + Vector2(side * 1.8, -1.2))
		ci.draw_polyline(pts, C_WATER, 1.7, true)
		ci.draw_polyline(inner, C_WATER_LIGHT, 1.1, true)
	_dot(ci, Vector2(12, 13.2), 1.6, C_LAPIS_DARK)


## Inanna: the eight-pointed star in a lapis ring.
static func _deity_inanna(ci: CanvasItem) -> void:
	_dot(ci, Vector2(12, 12), 10.5, C_LAPIS_DARK)
	var pts: Array = []
	for i in 16:
		var a := -PI / 2.0 + TAU * float(i) / 16.0
		var radius := 9.4 if i % 2 == 0 else 3.4
		pts.append(Vector2(12, 12) + Vector2(cos(a), sin(a)) * radius)
	_poly(ci, pts, UITheme.GOLD_BRIGHT)
	_dot(ci, Vector2(12, 12), 2.0, UITheme.CRISIS)


## Enlil: the horned crown on its altar, with the wind beneath.
static func _deity_enlil(ci: CanvasItem) -> void:
	_poly(ci, [Vector2(7, 14), Vector2(8, 6.5), Vector2(12, 3.5), Vector2(16, 6.5), Vector2(17, 14)], UITheme.GOLD)
	for i in 3:
		var y := 6.8 + i * 2.6
		ci.draw_arc(Vector2(12, y + 2.6), 6.2 - i * 0.2, deg_to_rad(200.0), deg_to_rad(340.0), 12, UITheme.GOLD_BRIGHT, 1.3, true)
	_rect(ci, 5, 14, 14, 2.4, C_STONE)
	_wave(ci, 19, UITheme.SALT, 1.3, 3.0, 21.0)
	_wave(ci, 21.8, C_SMOKE, 1.1, 6.0, 18.0)


## Nanna: the crescent boat of the moon.
static func _deity_nanna(ci: CanvasItem) -> void:
	_dot(ci, Vector2(12, 12), 10.5, C_LAPIS_DARK)
	var pts: Array = []
	var steps := 18
	for i in steps + 1:
		var a := deg_to_rad(15.0 + 150.0 * float(i) / steps)
		pts.append(Vector2(12, 9.5) + Vector2(cos(a), sin(a)) * 8.4)
	for i in steps + 1:
		var a := deg_to_rad(165.0 - 150.0 * float(i) / steps)
		pts.append(Vector2(12, 7.0) + Vector2(cos(a), sin(a)) * 7.6)
	ci.draw_colored_polygon(PackedVector2Array(pts), UITheme.SALT)
	_dot(ci, Vector2(12, 7.2), 1.3, UITheme.GOLD_BRIGHT)


## Ningirsu: the spear and the thunderbolt.
static func _deity_ningirsu(ci: CanvasItem) -> void:
	_line(ci, Vector2(8, 22), Vector2(8, 7), C_WOOD, 1.7)
	_poly(ci, [Vector2(8, 1.5), Vector2(10.6, 8), Vector2(5.4, 8)], C_BRONZE)
	_poly(ci, [Vector2(17.5, 3), Vector2(12.5, 12.2), Vector2(15.6, 12.2), Vector2(13, 21), Vector2(20.5, 10), Vector2(17.2, 10), Vector2(19.8, 3)], UITheme.GOLD_BRIGHT)


# --- Army and the region -------------------------------------------------------------------

## Muster: a bronze helmet with cheek guards beside a planted spear.
static func _muster(ci: CanvasItem) -> void:
	_line(ci, Vector2(20, 21.5), Vector2(20, 6.5), C_WOOD, 1.5)
	_poly(ci, [Vector2(20, 1.5), Vector2(21.8, 6.8), Vector2(18.2, 6.8)], C_BRONZE)
	var dome: Array = []
	for i in 13:
		var a := PI + PI * float(i) / 12.0
		dome.append(Vector2(9.5, 12.5) + Vector2(cos(a), sin(a)) * 7.0)
	_poly(ci, dome, C_BRONZE)
	_poly(ci, [Vector2(3, 15), Vector2(7.2, 15), Vector2(6.4, 20.5), Vector2(4, 19)], C_BRONZE_DARK)
	_poly(ci, [Vector2(11.8, 15), Vector2(16, 15), Vector2(15, 19), Vector2(12.6, 20.5)], C_BRONZE_DARK)
	_rect(ci, 2.2, 12.5, 14.6, 2.6, UITheme.GOLD_BRIGHT)
	_ring(ci, Vector2(9.5, 12.5), 4.6, Color("#F0C987"), 1.0, deg_to_rad(200.0), deg_to_rad(262.0))
	_dot(ci, Vector2(9.5, 5.2), 1.4, UITheme.GOLD_BRIGHT)


## Regional map: a clay tablet with the two rivers, the gulf and the cities pressed into it.
static func _region(ci: CanvasItem) -> void:
	_poly(ci, [Vector2(3, 3.5), Vector2(20.5, 2.5), Vector2(22, 20), Vector2(2.5, 21.5)], C_TABLET)
	_poly(ci, [Vector2(14.5, 20.6), Vector2(22, 20), Vector2(21.7, 15.5), Vector2(17.5, 17.5)], C_WATER)
	ci.draw_polyline(PackedVector2Array([Vector2(6, 3.4), Vector2(8, 8), Vector2(11, 12), Vector2(12.5, 16.5), Vector2(16.5, 19.2)]), C_WATER, 1.7, true)
	ci.draw_polyline(PackedVector2Array([Vector2(13, 3), Vector2(15.8, 8), Vector2(18, 13), Vector2(18.6, 17.2)]), C_WATER, 1.5, true)
	_dot(ci, Vector2(7.2, 7.2), 1.3, C_BRICK_DARK)
	_dot(ci, Vector2(15.4, 10.4), 1.3, C_BRICK_DARK)
	_dot(ci, Vector2(8.6, 16.5), 1.3, C_BRICK_DARK)
	_dot(ci, Vector2(11.2, 12), 2.5, C_INK)
	_dot(ci, Vector2(11.2, 12), 1.7, UITheme.GOLD_BRIGHT)


## A weir of stakes and brick across the river.
static func _weir(ci: CanvasItem) -> void:
	_wave(ci, 7, C_WATER, 1.8)
	_wave(ci, 18.5, C_WATER_LIGHT, 1.2, 6.0, 18.0)
	_rect(ci, 2.5, 11, 19, 4.2, C_BRICK_DARK)
	_rect(ci, 2.5, 11, 19, 1.3, C_BRICK)
	for i in 5:
		_rect(ci, 3.6 + i * 4.1, 8.6, 1.5, 8.6, C_WOOD_DARK)


## Reed-Shield Levy: a round woven shield and a light spear.
static func _unit_levy(ci: CanvasItem) -> void:
	_line(ci, Vector2(18.5, 22), Vector2(18.5, 6), C_WOOD, 1.4)
	_poly(ci, [Vector2(18.5, 1.5), Vector2(20.1, 6.2), Vector2(16.9, 6.2)], C_COPPER)
	_dot(ci, Vector2(10, 13.5), 7.6, C_WOOD_DARK)
	_dot(ci, Vector2(10, 13.5), 6.8, C_GRAIN.darkened(0.12))
	_ring(ci, Vector2(10, 13.5), 4.6, C_WOOD, 0.9)
	_ring(ci, Vector2(10, 13.5), 2.4, C_WOOD, 0.9)
	for i in 4:
		var a := PI * float(i) / 4.0
		var d := Vector2(cos(a), sin(a)) * 6.6
		_line(ci, Vector2(10, 13.5) - d, Vector2(10, 13.5) + d, Color(C_WOOD_DARK, 0.55), 0.6)
	_dot(ci, Vector2(10, 13.5), 1.2, C_WOOD_DARK)


## Phalanx Spearman: the great bossed shield of the Stele of the Vultures and a long spear.
static func _unit_phalanx(ci: CanvasItem) -> void:
	_line(ci, Vector2(19.5, 22), Vector2(19.5, 5.5), C_WOOD, 1.5)
	_poly(ci, [Vector2(19.5, 1), Vector2(21.2, 6), Vector2(17.8, 6)], C_BRONZE)
	_poly(ci, [Vector2(3, 5), Vector2(15.5, 5), Vector2(16.5, 6), Vector2(16.5, 20.5), Vector2(15.5, 21.5), Vector2(3, 21.5), Vector2(2, 20.5), Vector2(2, 6)], C_BRONZE_DARK)
	_rect(ci, 3.2, 6.2, 12.1, 14.1, C_BRONZE)
	for row in 3:
		for col in 2:
			_dot(ci, Vector2(6.3 + col * 5.9, 8.9 + row * 4.4), 1.5, UITheme.GOLD_BRIGHT)
			_dot(ci, Vector2(6.3 + col * 5.9, 8.9 + row * 4.4), 0.6, C_BRONZE_DARK)


## Slinger & Composite Archer: a strung recurve bow with a nocked arrow.
static func _unit_archer(ci: CanvasItem) -> void:
	_ring(ci, Vector2(14.5, 12), 9.2, C_WOOD, 1.9, deg_to_rad(112.0), deg_to_rad(248.0))
	var top := Vector2(14.5, 12) + Vector2(cos(deg_to_rad(248.0)), sin(deg_to_rad(248.0))) * 9.2
	var bottom := Vector2(14.5, 12) + Vector2(cos(deg_to_rad(112.0)), sin(deg_to_rad(112.0))) * 9.2
	_line(ci, top, Vector2(13.5, 12), Color("#D9C9A8"), 0.8)
	_line(ci, bottom, Vector2(13.5, 12), Color("#D9C9A8"), 0.8)
	_line(ci, Vector2(2.5, 12), Vector2(19.5, 12), C_WOOD_DARK, 1.2)
	_poly(ci, [Vector2(22.5, 12), Vector2(18.6, 10), Vector2(18.6, 14)], C_BRONZE)
	_line(ci, Vector2(2.5, 12), Vector2(4.5, 10), C_SILVER, 0.9)
	_line(ci, Vector2(2.5, 12), Vector2(4.5, 14), C_SILVER, 0.9)


## Kunga Battle-Cart: a solid three-plank wheel under a high-fronted car.
static func _unit_battle_cart(ci: CanvasItem) -> void:
	_poly(ci, [Vector2(6, 4), Vector2(9.5, 4), Vector2(9.5, 9.5), Vector2(19.5, 9.5), Vector2(19.5, 13.5), Vector2(6, 13.5)], C_WOOD)
	_rect(ci, 6, 4, 3.5, 1.4, C_BRONZE)
	_line(ci, Vector2(6, 12.5), Vector2(1.5, 9), C_WOOD_DARK, 1.4)
	_dot(ci, Vector2(13, 15.5), 6.4, C_WOOD_DARK)
	_dot(ci, Vector2(13, 15.5), 5.4, C_BRICK_LIGHT.darkened(0.15))
	_line(ci, Vector2(10.6, 10.8), Vector2(10.6, 20.2), C_WOOD_DARK, 0.9)
	_line(ci, Vector2(15.4, 10.8), Vector2(15.4, 20.2), C_WOOD_DARK, 0.9)
	_dot(ci, Vector2(13, 15.5), 1.6, C_BRONZE)
	_line(ci, Vector2(17, 4.5), Vector2(17, 9.5), C_WOOD_DARK, 1.0)
	_poly(ci, [Vector2(17, 1.2), Vector2(18.2, 4.8), Vector2(15.8, 4.8)], C_BRONZE)


## River War-Barge: a high-prowed black hull with a row of shields along the rail.
static func _unit_war_barge(ci: CanvasItem) -> void:
	_poly(ci, [Vector2(1.5, 8), Vector2(4, 13), Vector2(20, 13), Vector2(22.5, 8), Vector2(21, 16), Vector2(17.5, 19), Vector2(6.5, 19), Vector2(3, 16)], C_PITCH)
	_line(ci, Vector2(1.5, 8), Vector2(4, 13), C_PITCH_EDGE, 1.0)
	_line(ci, Vector2(22.5, 8), Vector2(20, 13), C_PITCH_EDGE, 1.0)
	_line(ci, Vector2(4, 13), Vector2(20, 13), C_PITCH_EDGE, 1.0)
	for i in 4:
		_dot(ci, Vector2(6.6 + i * 3.6, 12.6), 1.7, C_BRONZE)
		_dot(ci, Vector2(6.6 + i * 3.6, 12.6), 0.6, C_BRONZE_DARK)
	_line(ci, Vector2(8.4, 10.5), Vector2(8.4, 3), C_WOOD, 1.0)
	_line(ci, Vector2(15.6, 10.5), Vector2(15.6, 3), C_WOOD, 1.0)
	_poly(ci, [Vector2(8.4, 1), Vector2(9.5, 3.8), Vector2(7.3, 3.8)], C_BRONZE)
	_poly(ci, [Vector2(15.6, 1), Vector2(16.7, 3.8), Vector2(14.5, 3.8)], C_BRONZE)
	_wave(ci, 21.6, C_WATER, 1.5, 1.5, 22.5)


## Sapper & Siege Ram: a bronze-headed ram slung under a hide roof on wheels.
static func _unit_sapper(ci: CanvasItem) -> void:
	_poly(ci, [Vector2(3, 12.5), Vector2(11, 4), Vector2(19, 12.5)], C_WOOD_DARK)
	_poly(ci, [Vector2(5.2, 12), Vector2(11, 5.8), Vector2(16.8, 12)], C_BRICK_DARK)
	_line(ci, Vector2(4, 15), Vector2(18, 15), C_WOOD, 2.8)
	_poly(ci, [Vector2(17.5, 12.6), Vector2(22.5, 15), Vector2(17.5, 17.4)], C_BRONZE)
	_line(ci, Vector2(7, 12.3), Vector2(7, 15), C_PITCH_EDGE, 0.8)
	_line(ci, Vector2(15, 12.3), Vector2(15, 15), C_PITCH_EDGE, 0.8)
	_dot(ci, Vector2(7, 19.5), 2.4, C_WOOD_DARK)
	_dot(ci, Vector2(15, 19.5), 2.4, C_WOOD_DARK)
	_dot(ci, Vector2(7, 19.5), 0.9, C_BRONZE)
	_dot(ci, Vector2(15, 19.5), 0.9, C_BRONZE)


## Sacred Temple Retinue: a lapis shield with the star of heaven, and a gilded spear.
static func _unit_retinue(ci: CanvasItem) -> void:
	_line(ci, Vector2(19.5, 22), Vector2(19.5, 5.5), UITheme.GOLD_DIM, 1.5)
	_poly(ci, [Vector2(19.5, 1), Vector2(21.3, 6), Vector2(17.7, 6)], UITheme.GOLD_BRIGHT)
	_dot(ci, Vector2(9.5, 13), 8.0, UITheme.GOLD)
	_dot(ci, Vector2(9.5, 13), 6.9, C_LAPIS_DARK)
	var pts: Array = []
	for i in 16:
		var a := -PI / 2.0 + TAU * float(i) / 16.0
		pts.append(Vector2(9.5, 13) + Vector2(cos(a), sin(a)) * (5.6 if i % 2 == 0 else 2.1))
	_poly(ci, pts, UITheme.GOLD_BRIGHT)
	_dot(ci, Vector2(9.5, 13), 1.2, C_LAPIS_DARK)


## Citizen Levy: a townsman handed a spear.
static func _unit_citizen_levy(ci: CanvasItem, color: Color) -> void:
	_dot(ci, Vector2(9.5, 7.2), 3.8, color)
	_poly(ci, [Vector2(2.5, 21.5), Vector2(3.3, 16.2), Vector2(6.4, 13.4), Vector2(12.6, 13.4), Vector2(15.7, 16.2), Vector2(16.5, 21.5)], color)
	_line(ci, Vector2(20, 22), Vector2(20, 6), C_WOOD, 1.4)
	_poly(ci, [Vector2(20, 1.8), Vector2(21.5, 6.2), Vector2(18.5, 6.2)], C_COPPER)
