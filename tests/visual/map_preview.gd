extends SceneTree
## Dev helper: renders every starting map to a scaled-up PNG in .shots/ and prints its
## statistics. Run with:
##   godot --headless --path . --script res://tests/visual/map_preview.gd -- [seed ...]
## Colours: lapis = river, teal = marsh 0 / 1, green = terrace 2, mudbrick to cream = 3..5.
## White square = start tile, gold outline = ziggurat site, light dots = elevation-2 (and
## red dots = elevation-3) river frontage.

const BasinGrid := preload("res://scripts/sim/basin_grid.gd")
const MapGenerator := preload("res://scripts/sim/map_generator.gd")

const SCALE := 10
const LEVEL_COLORS: Array[Color] = [
	Color("2E6F73"), Color("4FA3A5"), Color("8EA646"), Color("C89258"), Color("9A6338"), Color("E8DFCE"),
]
const RIVER_COLOR := Color("1D3E8A")

## --raw: render the full-detail attempt even when it fails validation (no fallback).
var raw := false


func _initialize() -> void:
	var seeds: Array[int] = []
	for arg in OS.get_cmdline_user_args():
		if arg.is_valid_int():
			seeds.append(int(arg))
		elif arg == "--raw":
			raw = true
		elif arg.begins_with("--survey="):
			_survey(int(arg.trim_prefix("--survey=")))
			quit(0)
			return
	if seeds.is_empty():
		seeds.append(0)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://.shots"))
	for map_id in MapGenerator.MAP_IDS:
		for seed_value in seeds:
			var grid := BasinGrid.new()
			var t0 := Time.get_ticks_usec()
			if raw:
				MapGenerator.build(grid, map_id, seed_value, 1.0)
			else:
				MapGenerator.generate(grid, map_id, seed_value)
			var ms := (Time.get_ticks_usec() - t0) / 1000.0
			var path := "res://.shots/map_%s_%d.png" % [map_id, seed_value]
			_render(grid).save_png(path)
			var stats := MapGenerator.analyze(grid)
			var full := BasinGrid.new()
			MapGenerator.build(full, map_id, seed_value, 1.0)
			print("%s seed %d  (%.1f ms)  start %s  ziggurat %s" % [map_id, seed_value, ms, MapGenerator.start_tile(grid), MapGenerator.ziggurat_site(grid)])
			print("   shares %s  marsh %.2f terrace %.2f high %.2f" % [_fmt(stats["level_share"]), stats["marsh_share"], stats["terrace_share"], stats["high_share"]])
			print("   river %d tiles, edges %d, connected %s, max step %d, bumps %d, marsh on river %d, reed sites %d, frontage %s" % [stats["river_tiles"], stats["river_edges"], stats["river_connected"], stats["max_land_step"], stats["bumps"], stats["marsh_on_river"], stats["reed_sites"], stats["frontage"]])
			print("   problems at full detail: %s   final: %s" % [MapGenerator.validate(full), MapGenerator.validate(grid)])
	quit(0)


## Prints, per map, how many of the first `count` seeds need a reduced-detail fallback and why.
func _survey(count: int) -> void:
	for map_id in MapGenerator.MAP_IDS:
		var reasons := {}
		var fallbacks := 0
		var invalid := 0
		var starts := {}
		var failing: Array[int] = []
		var grid := BasinGrid.new()
		for seed_value in count:
			MapGenerator.build(grid, map_id, seed_value, 1.0)
			var problems := MapGenerator.validate(grid)
			if not problems.is_empty():
				fallbacks += 1
				failing.append(seed_value)
				for problem in problems:
					var key: String = problem.split("(")[0]
					reasons[key] = int(reasons.get(key, 0)) + 1
			MapGenerator.generate(grid, map_id, seed_value)
			if not MapGenerator.validate(grid).is_empty():
				invalid += 1
			starts[MapGenerator.start_tile(grid)] = true
		print("%s: %d / %d seeds fall back, %d invalid after fallback, %d distinct start tiles, reasons %s" % [map_id, fallbacks, count, invalid, starts.size(), reasons])
		print("   seeds needing the fallback: %s" % [failing])


func _fmt(values: Array) -> String:
	var parts: PackedStringArray = []
	for v in values:
		parts.append("%.2f" % v)
	return "[" + ", ".join(parts) + "]"


func _render(grid: BasinGrid) -> Image:
	var size := BasinGrid.SIZE
	var image := Image.create(size * SCALE, size * SCALE, false, Image.FORMAT_RGB8)
	for y in size:
		for x in size:
			var i := BasinGrid.idx(x, y)
			var color := RIVER_COLOR if grid.river[i] != 0 else LEVEL_COLORS[grid.elevation[i]]
			image.fill_rect(Rect2i(x * SCALE, y * SCALE, SCALE, SCALE), color)
			# Faint tile grid.
			image.fill_rect(Rect2i(x * SCALE, y * SCALE, SCALE, 1), color.darkened(0.08))
			image.fill_rect(Rect2i(x * SCALE, y * SCALE, 1, SCALE), color.darkened(0.08))
	# Terrace steps: darker line on the lower side of every level change.
	for y in size:
		for x in size:
			var i := BasinGrid.idx(x, y)
			if grid.river[i] != 0:
				continue
			var e := grid.elevation[i]
			if x + 1 < size and grid.river[i + 1] == 0 and grid.elevation[i + 1] != e:
				image.fill_rect(Rect2i((x + 1) * SCALE - 1, y * SCALE, 2, SCALE), Color(0, 0, 0, 1).lerp(LEVEL_COLORS[e], 0.55))
			if y + 1 < size and grid.river[i + size] == 0 and grid.elevation[i + size] != e:
				image.fill_rect(Rect2i(x * SCALE, (y + 1) * SCALE - 1, SCALE, 2), Color(0, 0, 0, 1).lerp(LEVEL_COLORS[e], 0.55))
	for tile in MapGenerator.river_frontage(grid, 2):
		image.fill_rect(Rect2i(tile.x * SCALE + 3, tile.y * SCALE + 3, 4, 4), Color("F2F2D0"))
	for tile in MapGenerator.river_frontage(grid, 3):
		image.fill_rect(Rect2i(tile.x * SCALE + 3, tile.y * SCALE + 3, 4, 4), Color("E0503A"))
	var site := MapGenerator.ziggurat_site(grid)
	if site.size.x > 0:
		_outline(image, Rect2i(site.position * SCALE, site.size * SCALE), Color("D9A441"), 3)
	var start := MapGenerator.start_tile(grid)
	_outline(image, Rect2i((start - Vector2i(3, 3)) * SCALE, Vector2i(7, 7) * SCALE), Color(1, 1, 1), 1)
	image.fill_rect(Rect2i(start * SCALE + Vector2i(1, 1), Vector2i(SCALE - 2, SCALE - 2)), Color(1, 1, 1))
	return image


func _outline(image: Image, rect: Rect2i, color: Color, width: int) -> void:
	image.fill_rect(Rect2i(rect.position, Vector2i(rect.size.x, width)), color)
	image.fill_rect(Rect2i(rect.position + Vector2i(0, rect.size.y - width), Vector2i(rect.size.x, width)), color)
	image.fill_rect(Rect2i(rect.position, Vector2i(width, rect.size.y)), color)
	image.fill_rect(Rect2i(rect.position + Vector2i(rect.size.x - width, 0), Vector2i(width, rect.size.y)), color)
