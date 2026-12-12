extends "res://tests/test_case.gd"
## Map generation guarantees for the three starting maps. Uses only BasinGrid, MapGenerator
## and (for the playability checks) Hydrology. Most checks re-derive the property with their
## own loops instead of trusting MapGenerator.analyze / validate.

const BasinGrid := preload("res://scripts/sim/basin_grid.gd")
const MapGenerator := preload("res://scripts/sim/map_generator.gd")
const Hydrology := preload("res://scripts/sim/hydrology.gd")

const SIZE := BasinGrid.SIZE
const SEEDS: Array[int] = [0, 1, 2, 3, 7, 42, 1234, 987654321]
const URUK := &"bend_of_uruk"
const ERIDU := &"marshes_of_eridu"
const KISH := &"twin_forks_of_kish"

## Generated grids shared by all tests in this file (tests never modify them; `_copy` first).
static var _cache := {}


func _map(map_id: StringName, seed_value: int) -> BasinGrid:
	var key := "%s/%d" % [map_id, seed_value]
	if not _cache.has(key):
		var grid := BasinGrid.new()
		MapGenerator.generate(grid, map_id, seed_value)
		_cache[key] = grid
	return _cache[key]


func _copy(source: BasinGrid) -> BasinGrid:
	var grid := BasinGrid.new()
	grid.from_dict(source.to_dict())
	return grid


func _each_map(body: Callable) -> void:
	for map_id in MapGenerator.MAP_IDS:
		for seed_value in SEEDS:
			body.call(_map(map_id, seed_value), "%s seed %d" % [map_id, seed_value])


func _land_shares(grid: BasinGrid) -> Array[float]:
	var counts: Array[float] = [0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
	var land := 0.0
	for i in BasinGrid.TILE_COUNT:
		if grid.river[i] == 0:
			counts[grid.elevation[i]] += 1.0
			land += 1.0
	for level in 6:
		counts[level] /= land
	return counts


## Manhattan distance (in tiles) from every tile to the nearest river tile, by BFS.
func _river_distance(grid: BasinGrid) -> PackedInt32Array:
	var dist := PackedInt32Array()
	dist.resize(BasinGrid.TILE_COUNT)
	dist.fill(-1)
	var queue: Array[int] = []
	for i in BasinGrid.TILE_COUNT:
		if grid.river[i] != 0:
			dist[i] = 0
			queue.append(i)
	var head := 0
	while head < queue.size():
		var i := queue[head]
		head += 1
		var x := i % SIZE
		var y := i / SIZE
		for offset in [Vector2i.RIGHT, Vector2i.LEFT, Vector2i.DOWN, Vector2i.UP]:
			var nx: int = x + offset.x
			var ny: int = y + offset.y
			if BasinGrid.in_bounds(nx, ny) and dist[BasinGrid.idx(nx, ny)] == -1:
				dist[BasinGrid.idx(nx, ny)] = dist[i] + 1
				queue.append(BasinGrid.idx(nx, ny))
	return dist


func _is_flat(grid: BasinGrid, rect: Rect2i) -> bool:
	if rect.position.x < 0 or rect.position.y < 0 or rect.end.x > SIZE or rect.end.y > SIZE:
		return false
	var e := grid.elevation_at(rect.position.x, rect.position.y)
	for y in range(rect.position.y, rect.end.y):
		for x in range(rect.position.x, rect.end.x):
			if grid.is_river(x, y) or grid.elevation_at(x, y) != e:
				return false
	return true


# --- determinism and reset ---------------------------------------------------------------------

func test_map_ids() -> void:
	check_eq(MapGenerator.MAP_IDS.size(), 3)
	check(MapGenerator.MAP_IDS.has(URUK) and MapGenerator.MAP_IDS.has(ERIDU) and MapGenerator.MAP_IDS.has(KISH))
	check_eq(MapGenerator.MAP_IDS[0], URUK, "the Bend of Uruk is the default map")


func test_deterministic_per_map_and_seed() -> void:
	for map_id in MapGenerator.MAP_IDS:
		var a := BasinGrid.new()
		var b := BasinGrid.new()
		MapGenerator.generate(a, map_id, 77)
		MapGenerator.generate(b, map_id, 77)
		check_eq(a.elevation, b.elevation, "%s: same elevation for the same seed" % map_id)
		check_eq(a.river, b.river, "%s: same river" % map_id)
		check_eq(a.salinity, b.salinity, "%s: same salinity" % map_id)
		check_eq(MapGenerator.start_tile(a), MapGenerator.start_tile(b), "%s: same start tile" % map_id)
		# Regenerating over a used grid gives the same map again.
		MapGenerator.generate(b, MapGenerator.MAP_IDS[(MapGenerator.MAP_IDS.find(map_id) + 1) % 3], 5)
		MapGenerator.generate(b, map_id, 77)
		check_eq(a.elevation, b.elevation, "%s: independent of what the grid held before" % map_id)
		var other := BasinGrid.new()
		MapGenerator.generate(other, map_id, 78)
		check(other.elevation != a.elevation, "%s: another seed changes the details" % map_id)


func test_seed_only_perturbs_details() -> void:
	# The authored layout dominates: two seeds of one map agree on most tiles, two maps do not.
	for map_id in MapGenerator.MAP_IDS:
		var a := _map(map_id, 0)
		for seed_value in [1, 42, 987654321]:
			var b := _map(map_id, seed_value)
			var same := 0
			var same_river := 0
			var river_tiles := 0
			for i in BasinGrid.TILE_COUNT:
				if a.elevation[i] == b.elevation[i] and a.river[i] == b.river[i]:
					same += 1
				if a.river[i] != 0:
					river_tiles += 1
					if b.river[i] != 0:
						same_river += 1
			check(same > BasinGrid.TILE_COUNT * 0.7, "%s seeds 0/%d share the layout (%d tiles equal)" % [map_id, seed_value, same])
			check(same < BasinGrid.TILE_COUNT, "%s seeds 0/%d are not identical" % [map_id, seed_value])
			check(same_river > river_tiles * 0.6, "%s seeds 0/%d: the river keeps its course" % [map_id, seed_value])
	var uruk := _map(URUK, 0)
	for other_id in [ERIDU, KISH]:
		var other := _map(other_id, 0)
		var same_river := 0
		for i in BasinGrid.TILE_COUNT:
			if uruk.river[i] != 0 and other.river[i] != 0:
				same_river += 1
		check(same_river < 200, "%s has its own river course (%d shared tiles)" % [other_id, same_river])


func test_unknown_map_falls_back_to_default() -> void:
	var a := BasinGrid.new()
	MapGenerator.generate(a, &"no_such_map", 3)
	check_eq(a.elevation, _map(URUK, 3).elevation)
	check_eq(a.river, _map(URUK, 3).river)
	var b := BasinGrid.new()
	MapGenerator.generate(b)
	check_eq(b.elevation, _map(URUK, 0).elevation, "default arguments: Bend of Uruk, seed 0")


func test_other_layers_are_reset() -> void:
	for map_id in MapGenerator.MAP_IDS:
		var grid := BasinGrid.new()
		grid.canal.fill(BasinGrid.Canal.CANAL)
		grid.water_flow.fill(55)
		grid.moisture.fill(66)
		grid.salinity.fill(0.9)
		grid.farm_mode.fill(BasinGrid.FarmMode.INTENSIVE)
		grid.building.fill(12)
		grid.river.fill(1)
		grid.elevation.fill(5)
		grid.flood_level = 3.0
		MapGenerator.generate(grid, map_id, 9)
		check_eq(grid.canal.count(0), BasinGrid.TILE_COUNT, "%s: canals cleared" % map_id)
		check_eq(grid.water_flow.count(0), BasinGrid.TILE_COUNT, "%s: flow cleared" % map_id)
		check_eq(grid.moisture.count(0), BasinGrid.TILE_COUNT, "%s: moisture cleared" % map_id)
		check_eq(grid.farm_mode.count(0), BasinGrid.TILE_COUNT, "%s: farm modes cleared" % map_id)
		check_eq(grid.building.count(0), BasinGrid.TILE_COUNT, "%s: buildings cleared" % map_id)
		check_near(grid.flood_level, BasinGrid.BASE_WATER_LEVEL, 0.0001, "%s: flood level reset" % map_id)
		var worst := 0.0
		var misplaced := 0
		var salty := 0
		for i in BasinGrid.TILE_COUNT:
			worst = maxf(worst, grid.salinity[i])
			if grid.salinity[i] > 0.0:
				salty += 1
				if grid.river[i] != 0 or grid.elevation[i] > 1:
					misplaced += 1
			if grid.salinity[i] < 0.0:
				misplaced += 1
		check(worst <= 0.05, "%s: natural salinity stays tiny (max %.3f)" % [map_id, worst])
		check_eq(misplaced, 0, "%s: only marsh soil carries natural salt" % map_id)
		check(salty < BasinGrid.TILE_COUNT / 2, "%s: most land starts clean" % map_id)
		check_eq(grid.elevation.size(), BasinGrid.TILE_COUNT)
		check_eq(grid.river.size(), BasinGrid.TILE_COUNT)


# --- river -------------------------------------------------------------------------------------

func test_river_is_one_body_touching_two_edges() -> void:
	_each_map(func(grid: BasinGrid, label: String) -> void:
		var tiles := 0
		var first := -1
		var bad_values := 0
		var raised := 0
		var edges := {}
		for y in SIZE:
			for x in SIZE:
				var i := BasinGrid.idx(x, y)
				if grid.river[i] == 0:
					continue
				if grid.river[i] != 1:
					bad_values += 1
				if grid.elevation[i] != 0:
					raised += 1
				tiles += 1
				if first == -1:
					first = i
				if x == 0:
					edges["west"] = true
				if x == SIZE - 1:
					edges["east"] = true
				if y == 0:
					edges["north"] = true
				if y == SIZE - 1:
					edges["south"] = true
		check_eq(bad_values, 0, "%s: river flag is 0 or 1" % label)
		check_eq(raised, 0, "%s: river tiles sit at elevation 0" % label)
		check(tiles >= 250 and tiles <= 800, "%s: river size is sane (%d tiles)" % [label, tiles])
		check(edges.size() >= 2, "%s: river touches two map edges (%s)" % [label, edges.keys()])
		# 4-connected flood fill from the first river tile must reach every river tile.
		var seen := {first: true}
		var queue: Array[int] = [first]
		var head := 0
		while head < queue.size():
			var i := queue[head]
			head += 1
			var x := i % SIZE
			var y := i / SIZE
			for offset in [Vector2i.RIGHT, Vector2i.LEFT, Vector2i.DOWN, Vector2i.UP]:
				var nx: int = x + offset.x
				var ny: int = y + offset.y
				if not BasinGrid.in_bounds(nx, ny):
					continue
				var n := BasinGrid.idx(nx, ny)
				if grid.river[n] != 0 and not seen.has(n):
					seen[n] = true
					queue.append(n)
		check_eq(seen.size(), tiles, "%s: river is one 4-connected body" % label)
	)


func test_river_flows_north_west_to_south_east() -> void:
	_each_map(func(grid: BasinGrid, label: String) -> void:
		var enters := false
		var leaves := false
		for k in SIZE:
			# North-west: on the west edge in its upper half, or on the north edge in its left half.
			if k < SIZE / 2 and (grid.is_river(0, k) or grid.is_river(k, 0)):
				enters = true
			# South-east: on the east edge in its lower half, or on the south edge in its right half.
			if k >= SIZE / 2 and (grid.is_river(SIZE - 1, k) or grid.is_river(k, SIZE - 1)):
				leaves = true
		check(enters, "%s: river enters at the north-west" % label)
		check(leaves, "%s: river leaves at the south-east" % label)
	)


func test_uruk_river_width_and_bend() -> void:
	for seed_value in SEEDS:
		var grid := _map(URUK, seed_value)
		# Upstream reach: the river runs roughly west-east, so its width is the run per column.
		var widths: Array[int] = []
		for x in range(6, 30):
			var run := 0
			for y in SIZE:
				if grid.is_river(x, y):
					run += 1
			widths.append(run)
		widths.sort()
		var median := widths[widths.size() / 2]
		check(median == 3 or median == 4, "uruk seed %d: river is 3-4 tiles wide (median %d)" % [seed_value, median])
		check(widths[0] >= 3 and widths[widths.size() - 1] <= 5, "uruk seed %d: width stays between 3 and 5 (%d..%d)" % [seed_value, widths[0], widths[widths.size() - 1]])
		# The bend: the river reaches far east in the middle of the map and comes back west
		# before it leaves at the bottom.
		var east_most := 0
		var east_most_y := 0
		var exit_x := 0
		for y in SIZE:
			for x in SIZE:
				if grid.is_river(x, y) and x > east_most:
					east_most = x
					east_most_y = y
		for x in SIZE:
			if grid.is_river(x, SIZE - 1):
				exit_x = maxi(exit_x, x)
		var west_most_below := SIZE
		for y in range(east_most_y, SIZE):
			for x in SIZE:
				if grid.is_river(x, y):
					west_most_below = mini(west_most_below, x)
					break
		check(east_most >= 50, "uruk seed %d: the bend swings far east (x=%d)" % [seed_value, east_most])
		check(east_most_y > 16 and east_most_y < 48, "uruk seed %d: the bend is mid-map (y=%d)" % [seed_value, east_most_y])
		check(east_most - west_most_below >= 12, "uruk seed %d: the river doubles back by %d tiles" % [seed_value, east_most - west_most_below])


func test_kish_river_forks_around_an_island() -> void:
	for seed_value in SEEDS:
		var grid := _map(KISH, seed_value)
		# Along the anti-diagonal through the map centre there are two separate channels with
		# land between them.
		var crossings := 0
		var inside := false
		var island_run := 0
		var longest_island := 0
		for k in SIZE:
			var wet := grid.is_river(k, SIZE - 1 - k)
			if wet and not inside:
				crossings += 1
				if crossings == 2:
					longest_island = island_run
			if not wet and crossings == 1:
				island_run += 1
			inside = wet
		check_eq(crossings, 2, "kish seed %d: two channels across the middle" % seed_value)
		check(longest_island >= 20, "kish seed %d: a broad island between them (%d tiles across)" % [seed_value, longest_island])
		# The island is enclosed: land at the map centre cannot reach the map border by land.
		var start := BasinGrid.idx(SIZE / 2, SIZE / 2)
		check(grid.river[start] == 0, "kish seed %d: map centre is land" % seed_value)
		var seen := {start: true}
		var queue: Array[int] = [start]
		var head := 0
		var touches_border := false
		while head < queue.size():
			var i := queue[head]
			head += 1
			var x := i % SIZE
			var y := i / SIZE
			if x == 0 or y == 0 or x == SIZE - 1 or y == SIZE - 1:
				touches_border = true
			for offset in [Vector2i.RIGHT, Vector2i.LEFT, Vector2i.DOWN, Vector2i.UP]:
				var nx: int = x + offset.x
				var ny: int = y + offset.y
				if BasinGrid.in_bounds(nx, ny) and grid.river[BasinGrid.idx(nx, ny)] == 0 and not seen.has(BasinGrid.idx(nx, ny)):
					seen[BasinGrid.idx(nx, ny)] = true
					queue.append(BasinGrid.idx(nx, ny))
		check(not touches_border, "kish seed %d: the island is surrounded by water" % seed_value)
		check(seen.size() >= 600, "kish seed %d: the island is large (%d tiles)" % [seed_value, seen.size()])
		# High mounds on both outer flanks (north-east and south-west of the island).
		var north_east := 0
		var south_west := 0
		for y in SIZE:
			for x in SIZE:
				if grid.elevation_at(x, y) >= 4 and not seen.has(BasinGrid.idx(x, y)):
					if x > y:
						north_east += 1
					else:
						south_west += 1
		check(north_east >= 40 and south_west >= 40, "kish seed %d: high mounds on both flanks (%d / %d tiles)" % [seed_value, north_east, south_west])


# --- elevation bands and terraces --------------------------------------------------------------

func test_band_shares() -> void:
	for seed_value in SEEDS:
		var uruk := _land_shares(_map(URUK, seed_value))
		var eridu := _land_shares(_map(ERIDU, seed_value))
		var kish := _land_shares(_map(KISH, seed_value))
		for entry in [["uruk", uruk], ["kish", kish]]:
			var name: String = entry[0]
			var shares: Array[float] = entry[1]
			var marsh := shares[0] + shares[1]
			var high := shares[3] + shares[4] + shares[5]
			check(marsh >= 0.15 and marsh <= 0.42, "%s seed %d: marsh share %.2f" % [name, seed_value, marsh])
			check(shares[2] >= 0.33 and shares[2] <= 0.60, "%s seed %d: terrace share %.2f" % [name, seed_value, shares[2]])
			check(high >= 0.15 and high <= 0.40, "%s seed %d: high ground share %.2f" % [name, seed_value, high])
			for level in [0, 1, 3, 4, 5]:
				check(shares[2] > shares[level], "%s seed %d: terraces are the largest band (level %d has %.2f)" % [name, seed_value, level, shares[level]])
			check(shares[5] > 0.01, "%s seed %d: the peaks reach elevation 5" % [name, seed_value])
		var eridu_marsh := eridu[0] + eridu[1]
		var eridu_high := eridu[3] + eridu[4] + eridu[5]
		check(eridu_marsh >= 0.38 and eridu_marsh <= 0.62, "eridu seed %d: marsh share %.2f" % [seed_value, eridu_marsh])
		check(eridu[0] >= 0.12, "eridu seed %d: lots of elevation 0 (%.2f)" % [seed_value, eridu[0]])
		check(eridu[2] >= 0.25 and eridu[2] <= 0.50, "eridu seed %d: terrace share %.2f" % [seed_value, eridu[2]])
		check(eridu_high >= 0.06 and eridu_high <= 0.20, "eridu seed %d: high ground is scarce (%.2f)" % [seed_value, eridu_high])
		check(eridu_marsh > uruk[0] + uruk[1] + 0.1, "eridu seed %d: far marshier than Uruk" % seed_value)
		check(eridu_high < uruk[3] + uruk[4] + uruk[5], "eridu seed %d: less high ground than Uruk" % seed_value)


func test_eridu_high_ground_is_far_from_the_river() -> void:
	for seed_value in SEEDS:
		var eridu := _map(ERIDU, seed_value)
		var dist := _river_distance(eridu)
		var nearest := 999
		for i in BasinGrid.TILE_COUNT:
			if eridu.river[i] == 0 and eridu.elevation[i] >= 3:
				nearest = mini(nearest, dist[i])
		check(nearest >= 12, "eridu seed %d: no high ground within 12 tiles of the river (nearest %d)" % [seed_value, nearest])
		# Uruk, by contrast, has a bluff right on the water.
		var uruk := _map(URUK, seed_value)
		var uruk_dist := _river_distance(uruk)
		var uruk_nearest := 999
		for i in BasinGrid.TILE_COUNT:
			if uruk.river[i] == 0 and uruk.elevation[i] >= 3:
				uruk_nearest = mini(uruk_nearest, uruk_dist[i])
		check(uruk_nearest <= 2, "uruk seed %d: high ground near the river (nearest %d)" % [seed_value, uruk_nearest])


func test_marsh_hugs_the_river() -> void:
	_each_map(func(grid: BasinGrid, label: String) -> void:
		var dist := _river_distance(grid)
		var bank := 0
		var bank_marsh := 0
		var marsh_distance := 0.0
		var marsh := 0
		var terrace_distance := 0.0
		var terrace := 0
		for i in BasinGrid.TILE_COUNT:
			if grid.river[i] != 0:
				continue
			if dist[i] == 1:
				bank += 1
				if grid.elevation[i] <= 1:
					bank_marsh += 1
			if grid.elevation[i] <= 1:
				marsh += 1
				marsh_distance += dist[i]
			elif grid.elevation[i] == 2:
				terrace += 1
				terrace_distance += dist[i]
		check(bank_marsh > bank * 0.6, "%s: most of the bank is marsh (%d of %d tiles)" % [label, bank_marsh, bank])
		check(bank_marsh < bank, "%s: but not all of it" % label)
		check(marsh_distance / marsh < terrace_distance / terrace, "%s: marsh lies closer to the river than the terraces" % label)
	)


func test_land_steps_are_at_most_one_level() -> void:
	_each_map(func(grid: BasinGrid, label: String) -> void:
		var worst := 0
		var levels := {}
		for y in SIZE:
			for x in SIZE:
				if grid.is_river(x, y):
					continue
				var e := grid.elevation_at(x, y)
				levels[e] = true
				for offset in [Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1), Vector2i(-1, 1)]:
					var nx: int = x + offset.x
					var ny: int = y + offset.y
					if BasinGrid.in_bounds(nx, ny) and not grid.is_river(nx, ny):
						worst = maxi(worst, absi(grid.elevation_at(nx, ny) - e))
		check_eq(worst, 1, "%s: neighbouring land tiles (8 directions) differ by at most one level" % label)
		check_eq(levels.size(), 6, "%s: all six elevations 0..5 occur" % label)
	)


func test_river_banks_are_the_only_escarpments() -> void:
	# Cut banks: terrace (and on Uruk / Kish bluff) tiles drop straight into the river.
	_each_map(func(grid: BasinGrid, label: String) -> void:
		var highest_bank := 0
		for y in SIZE:
			for x in SIZE:
				if grid.is_river(x, y):
					continue
				for offset in [Vector2i.RIGHT, Vector2i.LEFT, Vector2i.DOWN, Vector2i.UP]:
					var nx: int = x + offset.x
					var ny: int = y + offset.y
					if BasinGrid.in_bounds(nx, ny) and grid.is_river(nx, ny):
						highest_bank = maxi(highest_bank, grid.elevation_at(x, y))
		check(highest_bank >= 2, "%s: the terrace reaches the water somewhere" % label)
		check(highest_bank <= 3, "%s: banks are never higher than a bluff (elevation %d)" % [label, highest_bank])
	)


func test_no_isolated_bumps_or_pits() -> void:
	_each_map(func(grid: BasinGrid, label: String) -> void:
		var bumps := 0
		var pits := 0
		var lonely := 0
		for y in SIZE:
			for x in SIZE:
				if grid.is_river(x, y):
					continue
				var e := grid.elevation_at(x, y)
				var neighbours := 0
				var higher := 0
				var lower := 0
				var same := 0
				for offset in [Vector2i.RIGHT, Vector2i.LEFT, Vector2i.DOWN, Vector2i.UP]:
					var nx: int = x + offset.x
					var ny: int = y + offset.y
					if not BasinGrid.in_bounds(nx, ny) or grid.is_river(nx, ny):
						continue
					neighbours += 1
					var n := grid.elevation_at(nx, ny)
					if n > e:
						higher += 1
					elif n < e:
						lower += 1
					else:
						same += 1
				if neighbours == 0:
					continue
				if lower == neighbours:
					bumps += 1
				if higher == neighbours:
					pits += 1
				if same == 0 and neighbours >= 3:
					lonely += 1
		check_eq(bumps, 0, "%s: no single-tile bumps" % label)
		check_eq(pits, 0, "%s: no single-tile pits" % label)
		check(lonely <= 6, "%s: next to no tiles without a level neighbour (%d)" % [label, lonely])
	)


func test_plateaus_are_broad() -> void:
	# Terraced, not speckled: the bulk of every band lies in large level regions, and most
	# land tiles sit in the interior of a plateau (all four neighbours level with them).
	_each_map(func(grid: BasinGrid, label: String) -> void:
		var interior := 0
		var land := 0
		for y in SIZE:
			for x in SIZE:
				if grid.is_river(x, y):
					continue
				land += 1
				var e := grid.elevation_at(x, y)
				var level := true
				for offset in [Vector2i.RIGHT, Vector2i.LEFT, Vector2i.DOWN, Vector2i.UP]:
					var nx: int = x + offset.x
					var ny: int = y + offset.y
					if BasinGrid.in_bounds(nx, ny) and not grid.is_river(nx, ny) and grid.elevation_at(nx, ny) != e:
						level = false
				if level:
					interior += 1
		check(interior > land * 0.7, "%s: %d of %d land tiles are plateau interior" % [label, interior, land])
		# Level regions (4-connected): count the tiles that sit in regions smaller than 8.
		var seen := PackedByteArray()
		seen.resize(BasinGrid.TILE_COUNT)
		seen.fill(0)
		var in_small_regions := 0
		var regions := 0
		for start in BasinGrid.TILE_COUNT:
			if seen[start] != 0 or grid.river[start] != 0:
				continue
			regions += 1
			var queue: Array[int] = [start]
			seen[start] = 1
			var head := 0
			while head < queue.size():
				var i := queue[head]
				head += 1
				var x := i % SIZE
				var y := i / SIZE
				for offset in [Vector2i.RIGHT, Vector2i.LEFT, Vector2i.DOWN, Vector2i.UP]:
					var nx: int = x + offset.x
					var ny: int = y + offset.y
					if not BasinGrid.in_bounds(nx, ny):
						continue
					var n := BasinGrid.idx(nx, ny)
					if seen[n] == 0 and grid.river[n] == 0 and grid.elevation[n] == grid.elevation[start]:
						seen[n] = 1
						queue.append(n)
			if queue.size() < 8:
				in_small_regions += queue.size()
		check(in_small_regions <= 40, "%s: almost no land in tiny level regions (%d tiles)" % [label, in_small_regions])
		check(regions <= 60, "%s: few, large plateaus (%d level regions)" % [label, regions])
	)


# --- start tile, ziggurat site, plain, marsh ---------------------------------------------------

func test_start_tile_is_valid() -> void:
	var starts := {}
	_each_map(func(grid: BasinGrid, label: String) -> void:
		var start := MapGenerator.start_tile(grid)
		starts[label.split(" ")[0] + str(start)] = true
		check(BasinGrid.in_bounds(start.x, start.y), "%s: start tile in bounds" % label)
		check(start.x >= 6 and start.y >= 6 and start.x < SIZE - 6 and start.y < SIZE - 6, "%s: start tile %s is away from the map border" % [label, start])
		check(not grid.is_river(start.x, start.y), "%s: start tile is land" % label)
		check_eq(grid.elevation_at(start.x, start.y), 2, "%s: start tile is on the terrace" % label)
		check(_is_flat(grid, Rect2i(start.x - 3, start.y - 3, 7, 7)), "%s: flat 7x7 around the start tile" % label)
		check(_river_distance(grid)[BasinGrid.idx(start.x, start.y)] <= 18, "%s: start tile is close to the river" % label)
		check_eq(MapGenerator.start_tile(grid), start, "%s: start tile is stable" % label)
	)
	check(starts.size() >= 6, "start tiles are computed from the terrain, not constant (%d distinct)" % starts.size())
	var per_map := {}
	for map_id in MapGenerator.MAP_IDS:
		per_map[MapGenerator.start_tile(_map(map_id, 0))] = true
	check_eq(per_map.size(), 3, "each map has its own start tile")


func test_start_tile_ignores_buildings_and_canals() -> void:
	var grid := _copy(_map(URUK, 0))
	var start := MapGenerator.start_tile(grid)
	grid.building.fill(3)
	grid.canal.fill(BasinGrid.Canal.CANAL)
	grid.farm_mode.fill(BasinGrid.FarmMode.BALANCED)
	check_eq(MapGenerator.start_tile(grid), start, "same start tile mid-campaign")


func test_start_tile_on_hand_made_terrain() -> void:
	# A vertical river on the west, a terrace, a plateau in the east: the start tile lands on
	# the terrace between them. On a featureless grid it still returns an in-bounds tile.
	var grid := BasinGrid.new()
	for y in SIZE:
		for x in SIZE:
			var i := BasinGrid.idx(x, y)
			grid.river[i] = 1 if x < 3 else 0
			grid.elevation[i] = 0 if x < 3 else (3 if x >= 30 else 2)
	var start := MapGenerator.start_tile(grid)
	check_eq(grid.elevation_at(start.x, start.y), 2)
	check(start.x >= 6 and start.x < 30, "between river and plateau (x=%d)" % start.x)
	check(start.x >= 8 and start.x <= 14, "about seven tiles from the bank (x=%d)" % start.x)
	var site := MapGenerator.ziggurat_site(grid)
	check_eq(site.size, Vector2i(6, 6))
	check(site.position.x >= 30, "ziggurat site on the plateau")
	var blank := BasinGrid.new()
	var fallback := MapGenerator.start_tile(blank)
	check(BasinGrid.in_bounds(fallback.x, fallback.y), "featureless grid still yields a tile")
	check_eq(MapGenerator.ziggurat_site(blank).size, Vector2i.ZERO, "no site on a featureless grid")


func test_ziggurat_site_near_start() -> void:
	_each_map(func(grid: BasinGrid, label: String) -> void:
		var start := MapGenerator.start_tile(grid)
		var site := MapGenerator.ziggurat_site(grid)
		check_eq(site.size, Vector2i(6, 6), "%s: a ziggurat site exists" % label)
		check(_is_flat(grid, site), "%s: ziggurat site %s is flat and dry" % [label, site])
		check(grid.elevation_at(site.position.x, site.position.y) >= 3, "%s: ziggurat site is at elevation >= 3" % label)
		var centre := Vector2(site.position) + Vector2(3, 3)
		var d := centre.distance_to(Vector2(start) + Vector2(0.5, 0.5))
		check(d <= 20.0, "%s: ziggurat site is %.1f tiles from the start tile" % [label, d])
		check(not site.has_point(start), "%s: the start tile is not on the site" % label)
		# Independent brute-force search agrees that such a site exists within range.
		var found := false
		for y in range(maxi(0, start.y - 23), mini(SIZE - 5, start.y + 18)):
			for x in range(maxi(0, start.x - 23), mini(SIZE - 5, start.x + 18)):
				if grid.elevation_at(x, y) >= 3 and _is_flat(grid, Rect2i(x, y, 6, 6)):
					if (Vector2(x + 3, y + 3) - Vector2(start) - Vector2(0.5, 0.5)).length() <= 20.0:
						found = true
		check(found, "%s: brute-force search finds a flat 6x6 at elevation >= 3 within 20 tiles" % label)
		check_eq(MapGenerator.find_flat_site(grid, Vector2i(6, 6), 3, 5, start, 20.0), site.position, "%s: find_flat_site agrees" % label)
	)


func test_terrace_plain_near_start_and_river() -> void:
	_each_map(func(grid: BasinGrid, label: String) -> void:
		var start := MapGenerator.start_tile(grid)
		var plain := MapGenerator.find_flat_site(grid, Vector2i(10, 10), 2, 2, start, 10.0)
		check(plain.x >= 0, "%s: a flat 10x10 terrace within 10 tiles of the start tile" % label)
		if plain.x >= 0:
			check(_is_flat(grid, Rect2i(plain, Vector2i(10, 10))), "%s: that plain is really flat" % label)
		var around := 0
		for y in range(start.y - 10, start.y + 11):
			for x in range(start.x - 10, start.x + 11):
				if BasinGrid.in_bounds(x, y) and not grid.is_river(x, y) and grid.elevation_at(x, y) == 2:
					around += 1
		check(around >= 220, "%s: %d of the 441 tiles around the start are terrace" % [label, around])
		# Terrace river frontage (canal intakes, quays) near the start tile.
		var frontage := MapGenerator.river_frontage(grid, 2)
		var near := 0
		for tile in frontage:
			check(grid.elevation_at(tile.x, tile.y) == 2 and not grid.is_river(tile.x, tile.y), "%s: frontage tile %s is terrace land" % [label, tile])
			if maxi(absi(tile.x - start.x), absi(tile.y - start.y)) <= 14:
				near += 1
		check(frontage.size() >= 8, "%s: %d terrace tiles on the river" % [label, frontage.size()])
		check(near >= 6, "%s: %d of them within 14 tiles of the start" % [label, near])
		# A 3 x 2 quay footprint fits on the terrace waterfront.
		var quay := false
		for tile in frontage:
			for size in [Vector2i(3, 2), Vector2i(2, 3)]:
				for oy in range(-size.y + 1, 1):
					for ox in range(-size.x + 1, 1):
						if _is_flat(grid, Rect2i(tile + Vector2i(ox, oy), size)):
							quay = true
		check(quay, "%s: a flat 3x2 site on the terrace waterfront" % label)
	)


func test_marsh_on_the_river() -> void:
	_each_map(func(grid: BasinGrid, label: String) -> void:
		var stats := MapGenerator.analyze(grid)
		check(stats["marsh_on_river"] >= 300, "%s: marsh touching the river is substantial (%d tiles)" % [label, stats["marsh_on_river"]])
		check(stats["reed_sites"] >= 100, "%s: plenty of flat 2x2 marsh sites (%d)" % [label, stats["reed_sites"]])
		# A Reed Yard site (flat 2 x 2 at elevation 0-1) within reach of the settlement.
		var start := MapGenerator.start_tile(grid)
		var yard := MapGenerator.find_flat_site(grid, Vector2i(2, 2), 0, 1, start, 22.0)
		check(yard.x >= 0, "%s: a reed yard site within 22 tiles of the start" % label)
		if yard.x >= 0:
			check(_is_flat(grid, Rect2i(yard, Vector2i(2, 2))) and grid.elevation_at(yard.x, yard.y) <= 1, "%s: reed yard site is flat marsh" % label)
		# The largest marsh blob is contiguous with the river: count marsh tiles next to water.
		var beside_water := 0
		for y in SIZE:
			for x in SIZE:
				if grid.is_river(x, y) or grid.elevation_at(x, y) > 1:
					continue
				for offset in [Vector2i.RIGHT, Vector2i.LEFT, Vector2i.DOWN, Vector2i.UP]:
					var nx: int = x + offset.x
					var ny: int = y + offset.y
					if BasinGrid.in_bounds(nx, ny) and grid.is_river(nx, ny):
						beside_water += 1
						break
		check(beside_water >= 100, "%s: %d marsh tiles border the river" % [label, beside_water])
	)


# --- validation --------------------------------------------------------------------------------

func test_generated_maps_validate() -> void:
	_each_map(func(grid: BasinGrid, label: String) -> void:
		var problems := MapGenerator.validate(grid)
		check(problems.is_empty(), "%s: %s" % [label, problems])
		var stats := MapGenerator.analyze(grid)
		check(stats["river_connected"], "%s: analyze agrees the river is connected" % label)
		check_eq(stats["max_land_step"], 1, "%s: analyze max step" % label)
		check_eq(stats["bumps"], 0, "%s: analyze bumps" % label)
		check_eq(stats["land_tiles"] + stats["river_tiles"], BasinGrid.TILE_COUNT)
		check_near(stats["marsh_share"] + stats["terrace_share"] + stats["high_share"], 1.0, 0.0001)
	)


func test_authored_layouts_validate_without_seed_detail() -> void:
	# The fallback of generate(): the pure authored layout must always satisfy the guarantees.
	for map_id in MapGenerator.MAP_IDS:
		var a := BasinGrid.new()
		var b := BasinGrid.new()
		MapGenerator.build(a, map_id, 5, 0.0)
		MapGenerator.build(b, map_id, 99, 0.0)
		check(MapGenerator.validate(a).is_empty(), "%s authored layout: %s" % [map_id, MapGenerator.validate(a)])
		check_eq(a.elevation, b.elevation, "%s: zero detail ignores the seed" % map_id)
		check_eq(a.river, b.river)


func test_many_seeds_validate() -> void:
	# A wider sweep with the generator's own validator (the detailed checks above cover SEEDS).
	var grid := BasinGrid.new()
	var total_ms := 0.0
	var count := 0
	for map_id in MapGenerator.MAP_IDS:
		for seed_value in range(100, 112):
			var t0 := Time.get_ticks_usec()
			MapGenerator.generate(grid, map_id, seed_value)
			total_ms += (Time.get_ticks_usec() - t0) / 1000.0
			count += 1
			var problems := MapGenerator.validate(grid)
			check(problems.is_empty(), "%s seed %d: %s" % [map_id, seed_value, problems])
	for seed_value in [-1, -987654321, 9223372036854775807, 1 << 40]:
		MapGenerator.generate(grid, URUK, seed_value)
		check(MapGenerator.validate(grid).is_empty(), "extreme seed %d validates" % seed_value)
	print("    map generation: %.1f ms per map on average" % (total_ms / count))
	check(total_ms / count < 500.0, "generation took %.1f ms per map" % (total_ms / count))


func test_validate_reports_broken_terrain() -> void:
	var grid := _copy(_map(URUK, 0))
	check(MapGenerator.validate(grid).is_empty())
	# A spike on the plain.
	var start := MapGenerator.start_tile(grid)
	grid.elevation[BasinGrid.idx(start.x + 1, start.y)] = 5
	var spike := MapGenerator.validate(grid)
	check(not spike.is_empty(), "a 3-level spike is reported")
	check(", ".join(spike).contains("step"), "as a land step: %s" % [spike])
	check(", ".join(spike).contains("bump"), "and as a bump: %s" % [spike])
	# A dam across the river.
	grid = _copy(_map(URUK, 0))
	for y in SIZE:
		for x in range(20, 22):
			grid.river[BasinGrid.idx(x, y)] = 0
			grid.elevation[BasinGrid.idx(x, y)] = 2
	check(", ".join(MapGenerator.validate(grid)).contains("connected"), "a severed river is reported")
	# No high ground at all.
	grid = _copy(_map(URUK, 0))
	for i in BasinGrid.TILE_COUNT:
		if grid.elevation[i] > 2:
			grid.elevation[i] = 2
	check(", ".join(MapGenerator.validate(grid)).contains("6x6"), "a missing ziggurat site is reported")
	# A raised river tile.
	grid = _copy(_map(URUK, 0))
	grid.elevation[grid.river.find(1)] = 1
	check(", ".join(MapGenerator.validate(grid)).contains("river tile"), "a river tile above elevation 0 is reported")


# --- helpers and playability -------------------------------------------------------------------

func test_find_flat_site() -> void:
	var grid := _copy(_map(URUK, 0))
	var start := MapGenerator.start_tile(grid)
	var house := MapGenerator.find_flat_site(grid, Vector2i(2, 2), 2, 2, start)
	check(house.x >= 0 and _is_flat(grid, Rect2i(house, Vector2i(2, 2))), "a 2x2 site on the terrace")
	check((Vector2(house) + Vector2(1, 1)).distance_to(Vector2(start) + Vector2(0.5, 0.5)) <= 1.0, "right at the start tile")
	# Buildings block sites.
	for y in range(start.y - 5, start.y + 6):
		for x in range(start.x - 5, start.x + 6):
			grid.building[BasinGrid.idx(x, y)] = 1
	var moved := MapGenerator.find_flat_site(grid, Vector2i(2, 2), 2, 2, start)
	check(moved.x >= 0 and moved != house, "occupied tiles are skipped")
	for y in range(moved.y, moved.y + 2):
		for x in range(moved.x, moved.x + 2):
			check_eq(grid.building_at(x, y), 0, "returned site is free")
	check_eq(MapGenerator.find_flat_site(grid, Vector2i(2, 2), 2, 2, start, 2.0), Vector2i(-1, -1), "nothing free within 2 tiles")
	check_eq(MapGenerator.find_flat_site(grid, Vector2i(70, 2), 0, 5, start), Vector2i(-1, -1), "oversized footprint")
	var non_square := MapGenerator.find_flat_site(grid, Vector2i(3, 2), 0, 1, start)
	check(non_square.x >= 0 and _is_flat(grid, Rect2i(non_square, Vector2i(3, 2))), "non-square footprints work")


func test_terraces_can_be_irrigated_from_the_waterfront() -> void:
	# End to end with the hydrology rules: a canal dug from the terrace waterfront to the
	# start tile carries water, so the generated maps are playable without water lifts.
	_each_map(func(source: BasinGrid, label: String) -> void:
		var grid := _copy(source)
		var start := MapGenerator.start_tile(grid)
		# Breadth-first over terrace land from every waterfront tile to the start tile.
		var parent := {}
		var queue: Array[Vector2i] = []
		for tile in MapGenerator.river_frontage(grid, 2):
			parent[tile] = tile
			queue.append(tile)
		var head := 0
		while head < queue.size() and not parent.has(start):
			var tile := queue[head]
			head += 1
			for offset in [Vector2i.RIGHT, Vector2i.LEFT, Vector2i.DOWN, Vector2i.UP]:
				var n: Vector2i = tile + offset
				if BasinGrid.in_bounds(n.x, n.y) and not parent.has(n) and not grid.is_river(n.x, n.y) and grid.elevation_at(n.x, n.y) == 2:
					parent[n] = tile
					queue.append(n)
		check(parent.has(start), "%s: terrace land connects the waterfront to the start tile" % label)
		if not parent.has(start):
			return
		var length := 0
		var tile := start
		while true:
			check(Hydrology.can_dig_canal(grid, tile.x, tile.y)["ok"], "%s: canal can be dug at %s" % [label, tile])
			grid.canal[BasinGrid.idx(tile.x, tile.y)] = BasinGrid.Canal.CANAL
			length += 1
			if parent[tile] == tile:
				break
			tile = parent[tile]
		Hydrology.recompute(grid)
		var flow := grid.water_flow[BasinGrid.idx(start.x, start.y)]
		check_eq(flow, Hydrology.flow_at_distance(100, length), "%s: water reaches the start tile through a %d-tile canal" % [label, length])
		check(flow >= 60, "%s: with a strong flow (%d)" % [label, flow])
		check(length <= 22, "%s: the waterfront is at most 22 canal tiles away (%d)" % [label, length])
		check(Hydrology.farm_rect_flow(grid, Rect2i(start.x + 1, start.y - 1, 3, 3)) > 40.0, "%s: a field beside that canal is irrigated" % label)
		# The marsh on the bank is watered by the river itself.
		var wet_marsh := 0
		for i in BasinGrid.TILE_COUNT:
			if grid.river[i] == 0 and grid.elevation[i] <= 1 and grid.moisture[i] > 0:
				wet_marsh += 1
		check(wet_marsh >= 150, "%s: the river waters its marsh banks (%d tiles)" % [label, wet_marsh])
	)


func test_bluffs_for_water_lifts() -> void:
	# Uruk and Kish have elevation-3 ground on the water: canals there need max elevation 3.
	for map_id in [URUK, KISH]:
		for seed_value in SEEDS:
			var grid := _copy(_map(map_id, seed_value))
			var bluff := MapGenerator.river_frontage(grid, 3)
			check(bluff.size() >= 3, "%s seed %d: elevation-3 river frontage (%d tiles)" % [map_id, seed_value, bluff.size()])
			if bluff.is_empty():
				continue
			var tile := bluff[bluff.size() / 2]
			check(not Hydrology.can_dig_canal(grid, tile.x, tile.y, 2)["ok"], "%s seed %d: too high without lifts" % [map_id, seed_value])
			check(Hydrology.can_dig_canal(grid, tile.x, tile.y, 3)["ok"], "%s seed %d: diggable with lifts" % [map_id, seed_value])
			grid.canal[BasinGrid.idx(tile.x, tile.y)] = BasinGrid.Canal.CANAL
			Hydrology.recompute(grid, 1.0, 2)
			check_eq(grid.water_flow[BasinGrid.idx(tile.x, tile.y)], 0, "%s seed %d: dry at max elevation 2" % [map_id, seed_value])
			Hydrology.recompute(grid, 1.0, 3)
			check_eq(grid.water_flow[BasinGrid.idx(tile.x, tile.y)], 99, "%s seed %d: wet at max elevation 3" % [map_id, seed_value])
