extends RefCounted
## Painted overview of a starting valley for the New Reign screen: one BasinGrid rendered to
## a small Image in the palette colours (lapis river, teal marsh, green terraces, mudbrick
## high ground), with soft hill shading, the start tile and the ziggurat mound marked.
## Pure (no nodes): `render()` is unit-tested; `texture_for()` caches per map and seed.

const BasinGrid := preload("res://scripts/sim/basin_grid.gd")
const MapGenerator := preload("res://scripts/sim/map_generator.gd")

const LEVEL_COLORS: Array[Color] = [
	Color("#2E6F73"), Color("#4FA3A5"), Color("#8EA646"), Color("#C89258"), Color("#B07A48"), Color("#E8DFCE"),
]
const RIVER := Color("#1D3E8A")
const RIVER_BANK := Color("#3B6FD4")
const START := Color("#F2C76B")
const ZIGGURAT := Color("#D9A441")
const INK := Color("#161310")
const CACHE_LIMIT := 24

static var _cache: Dictionary = {}       ## "map|seed|scale" -> ImageTexture
static var _cache_order: Array[String] = []


## Renders `grid` at `scale` pixels per tile.
static func render(grid: BasinGrid, scale: int = 4, markers: bool = true) -> Image:
	var size := BasinGrid.SIZE
	var image := Image.create(size * scale, size * scale, false, Image.FORMAT_RGBA8)
	for y in size:
		for x in size:
			var color := tile_color(grid, x, y)
			image.fill_rect(Rect2i(x * scale, y * scale, scale, scale), color)
	if markers:
		var site := MapGenerator.ziggurat_site(grid)
		if site.size.x > 0:
			_outline(image, Rect2i(site.position * scale, site.size * scale), ZIGGURAT, maxi(1, scale / 3))
		var start := MapGenerator.start_tile(grid)
		var half := maxi(2, scale)
		var centre := Vector2i(start.x * scale + scale / 2, start.y * scale + scale / 2)
		image.fill_rect(Rect2i(centre - Vector2i(half + 1, half + 1), Vector2i(half * 2 + 2, half * 2 + 2)).intersection(Rect2i(Vector2i.ZERO, image.get_size())), INK)
		image.fill_rect(Rect2i(centre - Vector2i(half, half), Vector2i(half * 2, half * 2)).intersection(Rect2i(Vector2i.ZERO, image.get_size())), START)
	return image


## Colour of one tile: its level, lit from the north-west so terraces read as steps.
static func tile_color(grid: BasinGrid, x: int, y: int) -> Color:
	if grid.is_river(x, y):
		for offset: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var nx := x + offset.x
			var ny := y + offset.y
			if BasinGrid.in_bounds(nx, ny) and not grid.is_river(nx, ny):
				return RIVER.lerp(RIVER_BANK, 0.45)
		return RIVER
	var level := grid.elevation_at(x, y)
	var color: Color = LEVEL_COLORS[clampi(level, 0, LEVEL_COLORS.size() - 1)]
	var lit := 0.0
	if BasinGrid.in_bounds(x - 1, y - 1) and not grid.is_river(x - 1, y - 1):
		lit += float(level - grid.elevation_at(x - 1, y - 1))
	if BasinGrid.in_bounds(x + 1, y + 1) and not grid.is_river(x + 1, y + 1):
		lit -= float(level - grid.elevation_at(x + 1, y + 1))
	if lit > 0.0:
		color = color.lightened(minf(0.22, 0.11 * lit))
	elif lit < 0.0:
		color = color.darkened(minf(0.3, 0.15 * -lit))
	# A little tooth so flat plains are not dead flat.
	if (x * 7 + y * 13) % 5 == 0:
		color = color.darkened(0.035)
	return color


## Generates (or reuses) the preview of a map and seed.
static func texture_for(map_id: StringName, seed_value: int, scale: int = 4) -> ImageTexture:
	var key := "%s|%d|%d" % [map_id, seed_value, scale]
	if _cache.has(key):
		return _cache[key]
	var grid := BasinGrid.new()
	MapGenerator.generate(grid, map_id, seed_value)
	var texture := ImageTexture.create_from_image(render(grid, scale))
	_cache[key] = texture
	_cache_order.append(key)
	while _cache_order.size() > CACHE_LIMIT:
		_cache.erase(_cache_order.pop_front())
	return texture


## Shares of the valley by kind, for the map cards: { marsh, terrace, high, river } in 0..1.
static func shares(grid: BasinGrid) -> Dictionary:
	var counts := {"marsh": 0, "terrace": 0, "high": 0, "river": 0}
	for y in BasinGrid.SIZE:
		for x in BasinGrid.SIZE:
			if grid.is_river(x, y):
				counts["river"] += 1
			else:
				var level := grid.elevation_at(x, y)
				if level <= MapGenerator.MARSH_MAX_ELEVATION:
					counts["marsh"] += 1
				elif level == MapGenerator.TERRACE_ELEVATION:
					counts["terrace"] += 1
				else:
					counts["high"] += 1
	var out := {}
	for kind: String in counts:
		out[kind] = float(counts[kind]) / float(BasinGrid.TILE_COUNT)
	return out


static func _outline(image: Image, rect: Rect2i, color: Color, width: int) -> void:
	var bounds := Rect2i(Vector2i.ZERO, image.get_size())
	image.fill_rect(Rect2i(rect.position, Vector2i(rect.size.x, width)).intersection(bounds), color)
	image.fill_rect(Rect2i(rect.position + Vector2i(0, rect.size.y - width), Vector2i(rect.size.x, width)).intersection(bounds), color)
	image.fill_rect(Rect2i(rect.position, Vector2i(width, rect.size.y)).intersection(bounds), color)
	image.fill_rect(Rect2i(rect.position + Vector2i(rect.size.x - width, 0), Vector2i(width, rect.size.y)).intersection(bounds), color)
