extends Control
## The illustrated map of the Two Rivers, drawn as a pressed clay tablet in `_draw()` from
## `sim.region.map_layout()`: the Euphrates and the Tigris with their green banks, the Lower
## Sea, the Zagros, the player's city, the seven rival cities (stance colours, contract
## seals, weirs, raid warnings), the far destinations with their routes (greyed while they
## are closed) and a marker for every expedition under way. Hover highlights, click selects;
## the owner (region_screen.gd) keeps the selection and shows the matching side panel.
##
## Map positions are [x, y] in 0..1 with y growing south; `to_px()` maps them into the tablet.

const UITheme := preload("res://scripts/ui/ui_theme.gd")
const UIText := preload("res://scripts/ui/ui_text.gd")
const UIIcons := preload("res://scripts/ui/ui_icons.gd")
const StrategyText := preload("res://scripts/ui/strategy_text.gd")

const KIND_NONE := &""
const KIND_CITY := &"city"
const KIND_DESTINATION := &"destination"
const KIND_HOME := &"home"
const KIND_EXPEDITION := &"expedition"

const MARGIN := 26.0
const CITY_RADIUS := 22.0
const DEST_RADIUS := 22.0
const REDRAW_INTERVAL := 0.08

const C_CLAY := Color("#DDBD92")
const C_CLAY_LIGHT := Color("#E7CDA4")
const C_CLAY_DARK := Color("#C6A070")
const C_INK := Color("#2A1D13")
const C_INK_SOFT := Color("#6A4D35")
const C_RIVER := Color("#3D8F93")
const C_RIVER_EDGE := Color("#24595C")
const C_SEA := Color("#3F8E92")
const C_GREEN := Color("#8FA650")
const C_ROCK := Color("#9A6338")
const C_ROCK_LIGHT := Color("#C89258")

## destination id -> icon in its medallion (anything else: the marching standard)
const LABEL_NUDGES: Array[Vector2] = [
	Vector2(0, 0), Vector2(0, -34), Vector2(0, 34), Vector2(-64, 0), Vector2(64, 0), Vector2(0, -62), Vector2(0, 62),
	Vector2(-90, -34), Vector2(90, -34), Vector2(-90, 34), Vector2(90, 34), Vector2(-130, 0), Vector2(130, 0),
	Vector2(0, -96), Vector2(0, 96),
]
const DEST_ICONS := {
	"dilmun": &"copper", "elam": &"tin", "cedar_forest": &"cedar", "nippur_ekur": &"devotion",
}
const ROUTE_ICONS := {"water": &"quay", "land": &"expedition", "envoy": &"petition"}

signal city_selected(city_id: String)
signal destination_selected(destination_id: String)
signal home_selected

var sim
var selected_kind: StringName = KIND_NONE
var selected_id := ""

var _region: Object
var _layout: Dictionary = {}
var _cities: Array = []
var _destinations: Array = []     ## the authored ones (envoy destinations are the cities)
var _expeditions: Array = []
var _raids: Dictionary = {}       ## city id -> foretold raid
var _home: Dictionary = {}
var _hotspots: Array = []         ## [{ kind, id, pos, radius }]
var _hover_kind: StringName = KIND_NONE
var _hover_id := ""
var _pointer := Vector2.ZERO
var _time := 0.0
var _since_redraw := 0.0


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	mouse_default_cursor_shape = Control.CURSOR_ARROW
	custom_minimum_size = Vector2(700, 690)
	clip_contents = true
	set_process(false)


func bind(new_sim) -> void:
	sim = new_sim
	_region = new_sim.region if new_sim != null and new_sim.get("region") != null else null
	selected_kind = KIND_NONE
	selected_id = ""
	_hover_kind = KIND_NONE
	_hover_id = ""
	refresh()


func set_selection(kind: StringName, id: String) -> void:
	selected_kind = kind
	selected_id = id
	queue_redraw()


## Re-reads the region (call when relations, contracts, expeditions or raids changed).
func refresh() -> void:
	_cities = []
	_destinations = []
	_expeditions = []
	_raids = {}
	if sim != null and _region != null:
		_layout = _region.map_layout()
		_home = _region.home()
		_cities = _region.all_cities()
		var city_ids := {}
		for city: Dictionary in _cities:
			city_ids[String(city.get("id", ""))] = true
		for dest: Dictionary in _region.all_destinations(sim):
			if not city_ids.has(String(dest.get("id", ""))):
				_destinations.append(dest)
		_expeditions = _region.active_expeditions(sim)
		for raid: Dictionary in _region.foretold_raids(sim):
			_raids[String(raid.get("city", ""))] = raid
	set_process(is_visible_in_tree() and (not _raids.is_empty() or not _expeditions.is_empty()))
	queue_redraw()


func _notification(what: int) -> void:
	if what == NOTIFICATION_VISIBILITY_CHANGED:
		set_process(is_visible_in_tree() and (not _raids.is_empty() or not _expeditions.is_empty()))


func _process(delta: float) -> void:
	_time += delta
	_since_redraw += delta
	if _since_redraw >= REDRAW_INTERVAL:
		_since_redraw = 0.0
		queue_redraw()


# --- Geometry (pure, unit-tested) ------------------------------------------------------------

static func vec(p: Variant) -> Vector2:
	if p is Vector2:
		return p
	if p is Array and p.size() >= 2:
		return Vector2(float(p[0]), float(p[1]))
	return Vector2(0.5, 0.5)


## Map position (0..1) -> pixel inside a tablet of `size` with a margin all round.
static func map_to_px(p: Variant, extent: Vector2, margin: float = MARGIN) -> Vector2:
	var v := vec(p)
	return Vector2(margin + v.x * (extent.x - 2.0 * margin), margin + v.y * (extent.y - 2.0 * margin))


## Catmull-Rom smoothing of a polyline (`steps` points per segment); passes through every
## given point.
static func smooth(points: PackedVector2Array, steps: int = 8) -> PackedVector2Array:
	var n := points.size()
	if n < 3 or steps < 2:
		return points
	var out := PackedVector2Array()
	for i in n - 1:
		var p0 := points[maxi(i - 1, 0)]
		var p1 := points[i]
		var p2 := points[i + 1]
		var p3 := points[mini(i + 2, n - 1)]
		for s in steps:
			var t := float(s) / float(steps)
			out.append(0.5 * ((2.0 * p1) + (p2 - p0) * t + (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t * t + (3.0 * p1 - p0 - 3.0 * p2 + p3) * t * t * t))
	out.append(points[n - 1])
	return out


static func path_length(points: PackedVector2Array) -> float:
	var total := 0.0
	for i in range(1, points.size()):
		total += points[i - 1].distance_to(points[i])
	return total


## Point at distance `along` from the start of a polyline (clamped to its ends).
static func point_along(points: PackedVector2Array, along: float) -> Vector2:
	if points.is_empty():
		return Vector2.ZERO
	var left := maxf(0.0, along)
	for i in range(1, points.size()):
		var span := points[i - 1].distance_to(points[i])
		if left <= span and span > 0.0:
			return points[i - 1].lerp(points[i], left / span)
		left -= span
	return points[points.size() - 1]


## Evenly spaced points along a polyline, `spacing` apart, starting `offset` in.
static func dots_along(points: PackedVector2Array, spacing: float, offset: float = 0.0) -> PackedVector2Array:
	var out := PackedVector2Array()
	var total := path_length(points)
	if spacing <= 0.0 or total <= 0.0:
		return out
	var at := offset
	while at <= total:
		out.append(point_along(points, at))
		at += spacing
	return out


## The hotspot under `point`, nearest first: { kind, id } ({} when none).
static func pick(hotspots: Array, point: Vector2) -> Dictionary:
	var best := {}
	var best_distance := INF
	for spot: Dictionary in hotspots:
		var distance := (spot["pos"] as Vector2).distance_to(point)
		if distance <= float(spot["radius"]) and distance < best_distance:
			best = spot
			best_distance = distance
	return best


## Deterministic 0..1 noise for the tablet's speckles.
static func hash01(n: int) -> float:
	var x := sin(float(n) * 127.1 + 311.7) * 43758.5453
	return x - floorf(x)


func to_px(p: Variant) -> Vector2:
	return map_to_px(p, size)


func _polyline(key: String) -> PackedVector2Array:
	var out := PackedVector2Array()
	for p: Variant in _layout.get(key, []):
		out.append(to_px(p))
	return out


# --- Input ---------------------------------------------------------------------------------

func _gui_input(event: InputEvent) -> void:
	var motion := event as InputEventMouseMotion
	if motion != null:
		_pointer = motion.position
		_set_hover(pick(_hotspots, motion.position))
		return
	var mb := event as InputEventMouseButton
	if mb != null and mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
		click_at(mb.position)
		accept_event()


func _set_hover(spot: Dictionary) -> void:
	var kind: StringName = spot.get("kind", KIND_NONE)
	var id := String(spot.get("id", ""))
	if kind == _hover_kind and id == _hover_id:
		if kind != KIND_NONE:
			queue_redraw()  # the card follows the pointer
		return
	_hover_kind = kind
	_hover_id = id
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if kind != KIND_NONE and kind != KIND_EXPEDITION else Control.CURSOR_ARROW
	queue_redraw()


## Forces the hover highlight without a mouse (demo scene, tests).
func hover(kind: StringName, id: String) -> void:
	_hover_kind = kind
	_hover_id = id
	for spot: Dictionary in _hotspots:
		if spot["kind"] == kind and String(spot["id"]) == id:
			_pointer = spot["pos"]
	queue_redraw()


## Selects whatever lies under a point of the map. Returns { kind, id } ({} for empty clay).
func click_at(point: Vector2) -> Dictionary:
	var spot := pick(_hotspots, point)
	match spot.get("kind", KIND_NONE):
		KIND_CITY:
			city_selected.emit(String(spot["id"]))
		KIND_DESTINATION:
			destination_selected.emit(String(spot["id"]))
		KIND_HOME:
			home_selected.emit()
	return spot


func _mouse_exited_map() -> void:
	_set_hover({})


func _ready() -> void:
	mouse_exited.connect(_mouse_exited_map)
	resized.connect(queue_redraw)


# --- Drawing -------------------------------------------------------------------------------

func _draw() -> void:
	_hotspots = []
	_draw_tablet()
	if _layout.is_empty():
		return
	_draw_land()
	_draw_routes()
	_draw_labels()
	for dest: Dictionary in _destinations:
		_draw_destination(dest)
	for city: Dictionary in _cities:
		_draw_city(city)
	_draw_home()
	for expedition: Dictionary in _expeditions:
		_draw_expedition(expedition)
	_draw_legend()
	_draw_hover_card()


func _draw_tablet() -> void:
	var rect := Rect2(Vector2.ZERO, size)
	draw_rect(rect, C_CLAY)
	# Pressed, uneven clay: darker toward the rim, a scatter of grit.
	for i in 6:
		draw_rect(rect.grow(-float(i) * 3.0), Color(C_CLAY_DARK, 0.11), false, 3.0)
	for i in 260:
		var p := Vector2(hash01(i * 3 + 1) * size.x, hash01(i * 3 + 2) * size.y)
		var r := 0.6 + hash01(i * 3 + 3) * 1.3
		draw_circle(p, r, Color(C_CLAY_DARK if i % 3 != 0 else C_CLAY_LIGHT, 0.4))
	# Dunes of the western desert and the Arabian shelf.
	for i in 26:
		var p := Vector2(hash01(i * 7 + 500), hash01(i * 7 + 501))
		if p.x > 0.42 - p.y * 0.1 and p.y < 0.9:
			p.x *= 0.4
		if p.y < 0.45 and p.x > 0.05:
			p = Vector2(p.x * 0.5, 0.45 + p.y)
		var c := to_px(p)
		draw_arc(c, 9.0 + hash01(i + 900) * 6.0, PI * 1.15, PI * 1.85, 10, Color(C_CLAY_DARK, 0.75), 1.2, true)
	draw_rect(rect.grow(-1.0), UITheme.CLAY_EDGE, false, 2.0)
	draw_rect(rect.grow(-7.0), Color(UITheme.CLAY_EDGE, 0.45), false, 1.0)


func _draw_land() -> void:
	var euphrates := smooth(_polyline("euphrates"))
	var tigris := smooth(_polyline("tigris"))
	# Irrigated banks.
	for river: PackedVector2Array in [euphrates, tigris]:
		if river.size() >= 2:
			draw_polyline(river, Color(C_GREEN, 0.20), 54.0, true)
			draw_polyline(river, Color(C_GREEN, 0.26), 30.0, true)
	# Field furrows on the plain between the rivers.
	for i in 34:
		var p := Vector2(0.34 + hash01(i * 5 + 40) * 0.44, 0.24 + hash01(i * 5 + 41) * 0.56)
		var c := to_px(p)
		var a := -0.5 + hash01(i * 5 + 42) * 0.4
		var d := Vector2(cos(a), sin(a)) * 7.0
		for k in 3:
			var o := Vector2(-d.y, d.x).normalized() * (float(k) * 3.0)
			draw_line(c - d + o, c + d + o, Color(UITheme.GREEN.darkened(0.2), 0.32), 1.0, true)
	# The Lower Sea.
	var gulf := _polyline("gulf")
	if gulf.size() >= 3:
		draw_colored_polygon(gulf, C_SEA)
		var shore := gulf.duplicate()
		draw_polyline(shore, C_RIVER_EDGE, 1.6, true)
		for i in 16:
			var p := to_px(Vector2(0.76 + hash01(i * 9 + 70) * 0.22, 0.88 + hash01(i * 9 + 71) * 0.1))
			if Geometry2D.is_point_in_polygon(p, gulf):
				draw_arc(p, 5.0, PI * 0.1, PI * 0.9, 8, Color(UITheme.TEAL_LIGHT.lightened(0.25), 0.8), 1.1, true)
	# Reed marshes of the delta.
	for i in 22:
		var p := to_px(Vector2(0.60 + hash01(i * 11 + 20) * 0.2, 0.80 + hash01(i * 11 + 21) * 0.09))
		if gulf.size() >= 3 and Geometry2D.is_point_in_polygon(p, gulf):
			continue
		for k in 3:
			draw_line(p + Vector2((k - 1) * 2.5, 0), p + Vector2((k - 1) * 4.0, -7.0), Color(UITheme.GREEN.darkened(0.25), 0.85), 1.1, true)
	# The rivers themselves.
	for river: PackedVector2Array in [tigris, euphrates]:
		if river.size() >= 2:
			draw_polyline(river, C_RIVER_EDGE, 7.5, true)
			draw_polyline(river, C_RIVER, 5.0, true)
			draw_polyline(river, Color(UITheme.TEAL_LIGHT.lightened(0.2), 0.55), 1.2, true)
	# The Zagros: two ranks of peaks along the ridge line.
	var ridge := smooth(_polyline("zagros"), 6)
	for rank in 2:
		var peaks := dots_along(ridge, 30.0, 6.0 + rank * 15.0)
		for i in peaks.size():
			var base := peaks[i] + Vector2(18.0 * rank + 6.0, -6.0 * rank)
			var h := 17.0 + hash01(i + rank * 50) * 9.0
			var w := 15.0 + hash01(i + rank * 50 + 7) * 5.0
			draw_colored_polygon(PackedVector2Array([base + Vector2(-w, 0), base + Vector2(0, -h), base + Vector2(w, 0)]), C_ROCK)
			draw_colored_polygon(PackedVector2Array([base + Vector2(-w, 0), base + Vector2(0, -h), base + Vector2(-w * 0.15, 0)]), C_ROCK_LIGHT)
			draw_polyline(PackedVector2Array([base + Vector2(-w, 0), base + Vector2(0, -h), base + Vector2(w, 0)]), Color(C_INK, 0.7), 1.0, true)


func _draw_labels() -> void:
	var font := UITheme.caption()
	var obstacles := _label_obstacles()
	var bounds := Rect2(Vector2(MARGIN, MARGIN), size - Vector2(MARGIN, MARGIN) * 2.0)
	for entry: Dictionary in _layout.get("labels", []):
		var text := String(entry.get("text", "")).to_upper()
		var width := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x
		var at := place_label(to_px(entry.get("map_pos", [0.5, 0.5])), Vector2(width * 0.5 + 4.0, 9.0), obstacles, bounds)
		draw_string_outline(font, at + Vector2(-width * 0.5, 4.0), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, 3, Color(C_CLAY_LIGHT, 0.7))
		draw_string(font, at + Vector2(-width * 0.5, 4.0), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(C_INK_SOFT, 0.8))


## Where the cities, roads' ends and their names sit: the land's own labels keep clear.
func _label_obstacles() -> Array[Rect2]:
	var out: Array[Rect2] = []
	for city: Dictionary in _cities:
		out.append(Rect2(to_px(city.get("map_pos", [0.5, 0.5])) + Vector2(-44.0, -32.0), Vector2(88.0, 82.0)))
	for dest: Dictionary in _destinations:
		out.append(Rect2(to_px(dest.get("map_pos", [0.5, 0.5])) + Vector2(-74.0, -46.0), Vector2(148.0, 72.0)))
	out.append(Rect2(to_px(_home.get("map_pos", [0.5, 0.5])) + Vector2(-116.0, -30.0), Vector2(146.0, 60.0)))
	return out


## Centre for a label of `half` extents wanted at `at`: the nearest of a few nudges that
## touches no obstacle and stays inside `bounds` (the wanted place when none is free).
static func place_label(at: Vector2, half: Vector2, obstacles: Array[Rect2], bounds: Rect2) -> Vector2:
	for nudge: Vector2 in LABEL_NUDGES:
		var centre := at + nudge
		var rect := Rect2(centre - half, half * 2.0)
		if not bounds.encloses(rect):
			continue
		var free := true
		for obstacle: Rect2 in obstacles:
			if obstacle.intersects(rect):
				free = false
				break
		if free:
			return centre
	return at


func _route_points(dest: Dictionary) -> PackedVector2Array:
	var out := PackedVector2Array()
	for p: Variant in dest.get("path", []):
		out.append(to_px(p))
	return out


func _draw_routes() -> void:
	for dest: Dictionary in _destinations:
		var id := String(dest.get("id", ""))
		var lit := (selected_kind == KIND_DESTINATION and selected_id == id) or (_hover_kind == KIND_DESTINATION and _hover_id == id)
		_draw_route(_route_points(dest), String(dest.get("route", "")), bool(dest.get("available", false)), lit)
	# The road an envoy would take is only drawn for the city in hand.
	for city: Dictionary in _cities:
		var id := String(city.get("id", ""))
		if (selected_kind == KIND_CITY and selected_id == id) or (_hover_kind == KIND_CITY and _hover_id == id):
			_draw_route(PackedVector2Array([to_px(_home.get("map_pos", [0.5, 0.5])), to_px(city.get("map_pos", [0.5, 0.5]))]), "envoy", true, true)


func _draw_route(points: PackedVector2Array, route: String, open: bool, lit: bool) -> void:
	if points.size() < 2:
		return
	var path := smooth(points, 6)
	var color := C_RIVER_EDGE.darkened(0.25) if route == "water" else C_INK
	var alpha := (0.95 if lit else 0.6) if open else 0.25
	if route == "water":
		for p in dots_along(path, 9.0, 4.0):
			draw_circle(p, 2.0 if lit else 1.6, Color(color, alpha))
	else:
		var marks := dots_along(path, 6.0, 3.0)
		for i in range(0, marks.size() - 1, 2):
			draw_line(marks[i], marks[i + 1], Color(color, alpha), 2.0 if lit else 1.5, true)


func _lit(kind: StringName, id: String) -> int:
	if selected_kind == kind and selected_id == id:
		return 2
	if _hover_kind == kind and _hover_id == id:
		return 1
	return 0


func _draw_ring(center: Vector2, radius: float, lit: int) -> void:
	if lit == 2:
		draw_arc(center, radius, 0.0, TAU, 40, C_INK, 4.0, true)
		draw_arc(center, radius, 0.0, TAU, 40, UITheme.GOLD_BRIGHT, 2.4, true)
	elif lit == 1:
		draw_arc(center, radius, 0.0, TAU, 40, Color(C_INK, 0.8), 1.6, true)


## A stepped mudbrick town; `tiers` 2 for the rivals, 3 for the player's own city.
func _draw_town(center: Vector2, tiers: int, base: Color, top: Color) -> void:
	var w := 13.0 if tiers == 2 else 17.0
	var y := center.y + (8.0 if tiers == 2 else 11.0)
	for tier in tiers:
		var h := 7.0 if tier < tiers - 1 else 6.0
		var tw := w - float(tier) * (4.5 if tiers == 2 else 4.6)
		var rect := Rect2(center.x - tw, y - h, tw * 2.0, h)
		draw_rect(rect, top if tier == tiers - 1 else base.darkened(0.06 * float(tier)))
		draw_rect(rect, C_INK, false, 1.2)
		if tier == 0:
			draw_rect(Rect2(center.x - 1.6, y - 4.5, 3.2, 4.5), C_INK)
		y -= h


func _draw_city(city: Dictionary) -> void:
	var id := String(city.get("id", ""))
	var at := to_px(city.get("map_pos", [0.5, 0.5]))
	var stance := String(city.get("stance", "neutral"))
	var ink := StrategyText.stance_ink(stance)
	var lit := _lit(KIND_CITY, id)
	_hotspots.append({"kind": KIND_CITY, "id": id, "pos": at, "radius": CITY_RADIUS})

	# Raid warning: a red pulse around a city whose host is on the march.
	if _raids.has(id):
		var pulse := 0.5 + 0.5 * sin(_time * 4.0)
		draw_circle(at, CITY_RADIUS + 4.0 + pulse * 5.0, Color(UITheme.INK_RED, 0.16 + 0.14 * pulse))
		draw_arc(at, CITY_RADIUS + 4.0 + pulse * 5.0, 0.0, TAU, 40, Color(UITheme.INK_RED, 0.9), 1.6, true)
	draw_circle(at, 18.0, Color(C_CLAY_LIGHT, 0.85))
	draw_arc(at, 18.0, 0.0, TAU, 36, ink, 2.6, true)
	_draw_ring(at, CITY_RADIUS + 1.0, lit)
	_draw_town(at, 2, UITheme.MUDBRICK, UITheme.MUDBRICK.lightened(0.18))
	# Stance pennant.
	var pole := at + Vector2(11.0, -4.0)
	draw_line(pole + Vector2(0, 12.0), pole + Vector2(0, -10.0), C_INK, 1.2, true)
	draw_colored_polygon(PackedVector2Array([pole + Vector2(0.6, -10.0), pole + Vector2(9.5, -7.0), pole + Vector2(0.6, -4.0)]), ink)

	# Contract seals in a row above the roof.
	var seals: Array = city.get("contracts", [])
	for i in seals.size():
		var c := at + Vector2(-16.0 + float(i) * 11.0 - float(seals.size() - 1) * 2.0, -24.0)
		draw_circle(c, 5.2, C_INK)
		draw_circle(c, 4.2, UITheme.LAPIS)
		draw_circle(c, 1.6, UITheme.GOLD_BRIGHT)
	# A weir held against the player: stakes across the river beside the city.
	if bool(city.get("holds_weir", false)):
		var w := at + Vector2(-27.0, 2.0)
		draw_rect(Rect2(w.x - 8.0, w.y - 3.0, 16.0, 6.0), UITheme.INK_RED)
		for i in 4:
			draw_rect(Rect2(w.x - 7.0 + float(i) * 4.3, w.y - 6.0, 1.8, 12.0), C_INK)
	if _raids.has(id):
		UIIcons.draw(self, &"battle", Rect2(at + Vector2(-34.0, -30.0), Vector2(20, 20)))

	var font := UITheme.body(700)
	var title := String(city.get("name", id))
	var name_width := font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
	draw_string_outline(font, at + Vector2(-name_width * 0.5, 34.0), title, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, 3, Color(C_CLAY_LIGHT, 0.9))
	draw_string(font, at + Vector2(-name_width * 0.5, 34.0), title, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, C_INK)
	var tag := String(city.get("stance_name", stance.capitalize())).to_upper()
	if _raids.has(id):
		tag = "RAID IN %d D" % int(_raids[id].get("days_until", 0))
	var tag_font := UITheme.caption()
	var tag_width := tag_font.get_string_size(tag, HORIZONTAL_ALIGNMENT_LEFT, -1, 9).x
	draw_string_outline(tag_font, at + Vector2(-tag_width * 0.5, 45.0), tag, HORIZONTAL_ALIGNMENT_LEFT, -1, 9, 3, Color(C_CLAY_LIGHT, 0.9))
	draw_string(tag_font, at + Vector2(-tag_width * 0.5, 45.0), tag, HORIZONTAL_ALIGNMENT_LEFT, -1, 9, UITheme.INK_RED if _raids.has(id) else ink)


func _draw_home() -> void:
	var at := to_px(_home.get("map_pos", [0.5, 0.5]))
	_hotspots.append({"kind": KIND_HOME, "id": "home", "pos": at, "radius": CITY_RADIUS + 2.0})
	draw_circle(at, 22.0, Color(C_CLAY_LIGHT, 0.92))
	draw_arc(at, 22.0, 0.0, TAU, 40, C_INK, 3.6, true)
	draw_arc(at, 22.0, 0.0, TAU, 40, UITheme.GOLD, 2.2, true)
	_draw_ring(at, 27.0, _lit(KIND_HOME, "home"))
	_draw_town(at, 3, UITheme.MUDBRICK, UITheme.LAPIS_LIGHT)
	draw_circle(at + Vector2(0, -12.5), 2.2, UITheme.GOLD_BRIGHT)
	var font := UITheme.display(700)
	var title := String(_home.get("name", "Your city"))
	var width := font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
	var where := at + Vector2(-width - 28.0, 5.0)
	draw_string_outline(font, where, title, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, 4, Color(C_CLAY_LIGHT, 0.9))
	draw_string(font, where, title, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, C_INK)


func _draw_destination(dest: Dictionary) -> void:
	var id := String(dest.get("id", ""))
	var at := to_px(dest.get("map_pos", [0.5, 0.5]))
	var open := bool(dest.get("available", false))
	var lit := _lit(KIND_DESTINATION, id)
	_hotspots.append({"kind": KIND_DESTINATION, "id": id, "pos": at, "radius": DEST_RADIUS + 2.0})
	draw_circle(at, DEST_RADIUS - 2.0, C_CLAY_LIGHT)
	draw_arc(at, DEST_RADIUS - 2.0, 0.0, TAU, 40, C_INK if open else Color(C_INK_SOFT, 0.6), 2.0, true)
	draw_arc(at, DEST_RADIUS - 5.5, 0.0, TAU, 40, Color(UITheme.LAPIS, 0.9 if open else 0.3), 1.2, true)
	_draw_ring(at, DEST_RADIUS + 3.0, lit)
	UIIcons.draw(self, DEST_ICONS.get(id, &"expedition"), Rect2(at - Vector2(11, 11), Vector2(22, 22)))
	if not open:
		draw_circle(at, DEST_RADIUS - 3.0, Color(C_CLAY, 0.62))
		UIIcons.draw(self, &"lock", Rect2(at + Vector2(7, 5), Vector2(13, 13)), C_INK_SOFT)

	var font := UITheme.display(700)
	var title := String(dest.get("name", id))
	var width := font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
	var left := clampf(at.x - width * 0.5, 12.0, size.x - width - 12.0)
	var color := C_INK if open else Color(C_INK_SOFT, 0.85)
	draw_string_outline(font, Vector2(left, at.y - 27.0), title, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, 4, Color(C_CLAY_LIGHT, 0.9))
	draw_string(font, Vector2(left, at.y - 27.0), title, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, color)


func _draw_expedition(expedition: Dictionary) -> void:
	var at := to_px(expedition.get("map_pos", [0.5, 0.5]))
	var id := str(int(expedition.get("id", 0)))
	var bob := sin(_time * 2.2 + float(int(expedition.get("id", 0)))) * 1.5
	# Beside the road, so a barge moored at a city does not sit on its name.
	at += Vector2(17.0, -15.0 + bob)
	_hotspots.append({"kind": KIND_EXPEDITION, "id": id, "pos": at, "radius": 13.0})
	draw_circle(at + Vector2(0, 2.0 - bob), 10.0, Color(0, 0, 0, 0.18))
	draw_circle(at, 10.5, UITheme.GOLD_BRIGHT)
	draw_circle(at, 9.0, UITheme.LAPIS_DEEP)
	UIIcons.draw(self, ROUTE_ICONS.get(String(expedition.get("route", "")), &"expedition"), Rect2(at - Vector2(7, 7), Vector2(14, 14)))
	if _lit(KIND_EXPEDITION, id) > 0:
		draw_arc(at, 13.0, 0.0, TAU, 32, C_INK, 1.6, true)
	var font := UITheme.numeric(700)
	var text := "%d d" % int(expedition.get("days_left", 0))
	if bool(expedition.get("returning", false)):
		text = "home in " + text
	draw_string_outline(font, at + Vector2(13.0, 4.0), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, 3, Color(C_CLAY_LIGHT, 0.9))
	draw_string(font, at + Vector2(13.0, 4.0), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, UITheme.LAPIS)


## Stance colours, bottom-left corner of the tablet.
func _draw_legend() -> void:
	if _region == null:
		return
	var font := UITheme.caption()
	var x := 16.0
	var y := size.y - 16.0
	var stances: Array = _region.stances()
	for i in range(stances.size() - 1, -1, -1):
		var def: Dictionary = stances[i]
		var ink := StrategyText.stance_ink(String(def.get("id", "")))
		draw_circle(Vector2(x + 4.0, y - 3.5), 4.0, ink)
		var text := String(def.get("name", "")).to_upper()
		draw_string(font, Vector2(x + 12.0, y), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 9, C_INK_SOFT)
		x += 12.0 + font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 9).x + 14.0


# --- Hover card ----------------------------------------------------------------------------

## Title and lines of the card for whatever the pointer is on ([] when nothing).
func hover_lines() -> PackedStringArray:
	var out := PackedStringArray()
	match _hover_kind:
		KIND_CITY:
			for city: Dictionary in _cities:
				if String(city.get("id", "")) == _hover_id:
					out.append(String(city.get("name", "")))
					out.append("%s (%s)%s%s" % [String(city.get("stance_name", "")), StrategyText.signed(float(city.get("relation", 0.0))), UIText.DOT, String(city.get("ensi", ""))])
					if _raids.has(_hover_id):
						out.append("Its host will come within %s." % UIText.span_text(int(_raids[_hover_id].get("days_until", 0))))
					if bool(city.get("holds_weir", false)):
						out.append("Holds its weirs against you.")
					var seals: Array = city.get("contracts", [])
					if not seals.is_empty():
						out.append("%s sealed" % StrategyText.plural(seals.size(), "Clay Contract"))
					out.append("Click for diplomacy")
		KIND_DESTINATION:
			for dest: Dictionary in _destinations:
				if String(dest.get("id", "")) == _hover_id:
					out.append(String(dest.get("name", "")))
					out.append("%s%s%s there and back" % [String(dest.get("title", "")), UIText.DOT, UIText.span_text(int(dest.get("days", 0)))])
					if not bool(dest.get("available", false)):
						out.append(String(dest.get("unavailable_reason", "")))
					out.append("Click to dispatch")
		KIND_HOME:
			out.append(String(_home.get("name", "Your city")))
			out.append("Click for the overview of the land")
		KIND_EXPEDITION:
			for expedition: Dictionary in _expeditions:
				if str(int(expedition.get("id", 0))) == _hover_id:
					out.append(String(expedition.get("name", "")))
					out.append(StrategyText.expedition_status(expedition))
	return out


func _draw_hover_card() -> void:
	var lines := hover_lines()
	if lines.is_empty():
		return
	var title_font := UITheme.display(700)
	var body_font := UITheme.body(500)
	var max_width := 300.0
	var width := title_font.get_string_size(lines[0], HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
	var wrapped: Array = []   ## [text, font, size, color]
	wrapped.append([lines[0], title_font, 13, UITheme.GOLD_BRIGHT])
	for i in range(1, lines.size()):
		var last := i == lines.size() - 1 and (_hover_kind == KIND_CITY or _hover_kind == KIND_DESTINATION or _hover_kind == KIND_HOME)
		for piece in _wrap(lines[i], body_font, 11, max_width):
			wrapped.append([piece, body_font, 11, UITheme.GOLD_DIM.lightened(0.3) if last else UITheme.SALT])
			width = maxf(width, body_font.get_string_size(piece, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x)
	var card := Vector2(width + 20.0, 12.0 + 17.0 + float(wrapped.size() - 1) * 15.0)
	var pos := _pointer + Vector2(18.0, 14.0)
	pos.x = clampf(pos.x, 6.0, size.x - card.x - 6.0)
	if pos.y + card.y > size.y - 6.0:
		pos.y = _pointer.y - card.y - 14.0
	draw_rect(Rect2(pos + Vector2(0, 2), card), Color(0, 0, 0, 0.25))
	draw_rect(Rect2(pos, card), Color(UITheme.BASALT_PANEL, 0.97))
	draw_rect(Rect2(pos, card), UITheme.GOLD_DIM, false, 1.0)
	var y := pos.y + 19.0
	for entry: Array in wrapped:
		draw_string(entry[1], Vector2(pos.x + 10.0, y), entry[0], HORIZONTAL_ALIGNMENT_LEFT, -1, entry[2], entry[3])
		y += 15.0 if entry[2] <= 11 else 17.0


## Greedy word wrap for the hover card.
static func _wrap(text: String, font: Font, font_size: int, max_width: float) -> PackedStringArray:
	var out := PackedStringArray()
	var line := ""
	for word in text.split(" ", false):
		var trial := word if line == "" else line + " " + word
		if line != "" and font.get_string_size(trial, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x > max_width:
			out.append(line)
			line = word
		else:
			line = trial
	if line != "":
		out.append(line)
	return out
