extends RefCounted
## Fills a BasinGrid with terrain for a named starting map (GDD 4.3).
##
## Every map is an authored layout (river centre lines, marshes, terraces, mounds) rasterised
## onto the 64 x 64 grid; the seed only jitters control points and the noise that wobbles the
## terrace edges. Terrain is terraced: broad flat plateaus separated by single-level steps.
##
## Guarantees (checked by `validate`, enforced by `generate`):
## - river tiles have river = 1 and elevation 0 and form one 4-connected body touching at
##   least two map edges;
## - neighbouring land tiles (8 directions) differ by at most one level. River banks are the
##   one authored exception: where a terrace or a bluff reaches the water the bank drops
##   straight into the river (those cut banks are where canal intakes and quays go);
## - no isolated single-tile bumps or pits, no tiny hollows or knolls;
## - a flat 6 x 6 site at elevation >= 3 within ZIGGURAT_MAX_DISTANCE tiles of the start tile;
## - a large flat elevation-2 plain around the start tile with elevation-2 river frontage
##   nearby (canals can only leave the river at or below `max_canal_elevation`, and never
##   climb, so terrace canals must start on such a bank);
## - a substantial marsh (elevation 0-1) touching the river.

const BasinGrid := preload("res://scripts/sim/basin_grid.gd")

const MAP_IDS: Array[StringName] = [&"bend_of_uruk", &"marshes_of_eridu", &"twin_forks_of_kish"]

## Footprint of the Great Ziggurat and how far from the start tile its site may be.
const ZIGGURAT_SIZE := 6
const ZIGGURAT_MIN_ELEVATION := 3
const ZIGGURAT_MAX_DISTANCE := 20.0
## Elevation of the alluvial terraces (prime farmland, default canal ceiling).
const TERRACE_ELEVATION := 2
## Highest elevation that counts as marsh / lowland.
const MARSH_MAX_ELEVATION := 1
## Level regions smaller than this that sit in a hollow or on a knoll are merged away.
const MIN_REGION_TILES := 8
## Land touching the river (8 directions) is never higher than this: a bluff, reachable with
## one level of water lifts.
const MAX_BANK_ELEVATION := 3
## Natural salinity of the wettest marsh soil (elevation 0), upper bound.
const MARSH_SALINITY_MAX := 0.04
## Seed detail levels tried in order until the map validates (0 = the pure authored layout).
const DETAIL_STEPS: Array[float] = [1.0, 0.5, 0.0]

## start_tile() insists on a ziggurat site within this (chamfer) distance when one exists;
## kept below ZIGGURAT_MAX_DISTANCE because the chamfer metric can undershoot by ~6 %.
const SITE_SEARCH_DISTANCE := 18.5
## Half-size of the square around the start tile searched for elevation-2 river frontage.
const FRONTAGE_SEARCH_RADIUS := 14
## Half-size of the square around the start tile in which terrace land is counted.
const PLAIN_RADIUS := 10
const _SIZE := BasinGrid.SIZE
const _COUNT := BasinGrid.TILE_COUNT
const _FAR := 1.0e6


## Writes elevation / river into `grid` and resets every other layer (canal, water_flow,
## moisture, farm_mode, building = 0; salinity 0 apart from a trace <= MARSH_SALINITY_MAX in
## the wettest marsh; flood_level = BASE_WATER_LEVEL). Deterministic for a given
## (map_id, seed_value); unknown ids fall back to the first map. Does not emit grid.changed.
static func generate(grid: BasinGrid, map_id: StringName = &"bend_of_uruk", seed_value: int = 0) -> void:
	var id := map_id if MAP_IDS.has(map_id) else MAP_IDS[0]
	for detail in DETAIL_STEPS:
		build(grid, id, seed_value, detail)
		if validate(grid).is_empty():
			return


## One generation attempt with the seed-driven variation scaled by `detail` (0..1). Used by
## `generate`; exposed for tests and tools. Does not check the guarantees.
static func build(grid: BasinGrid, map_id: StringName, seed_value: int, detail: float) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = _mix_seed(map_id, seed_value)
	var layout := _layout(map_id, rng, clampf(detail, 0.0, 1.0))
	layout["detail"] = clampf(detail, 0.0, 1.0)
	var river := _rasterize_river(layout, rng)
	var dist := _chamfer(river)
	var coarse := _noise_field(rng, 15.0)
	var fine := _noise_field(rng, 6.5)
	var salt := _noise_field(rng, 5.0)
	var lv := _levels(layout, river, dist, coarse, fine, clampf(detail, 0.0, 1.0))
	_median_filter(lv, river)
	_cap_banks(lv, river)
	_limit_steps(lv, river)
	_merge_small_regions(lv, river)
	for i in _COUNT:
		var is_river := river[i] != 0
		grid.river[i] = 1 if is_river else 0
		grid.elevation[i] = 0 if is_river else lv[i]
		grid.salinity[i] = 0.0
		if not is_river and lv[i] == 0:
			grid.salinity[i] = MARSH_SALINITY_MAX * (0.5 + 0.5 * salt[i])
	grid.canal.fill(0)
	grid.water_flow.fill(0)
	grid.moisture.fill(0)
	grid.farm_mode.fill(0)
	grid.building.fill(0)
	grid.flood_level = BasinGrid.BASE_WATER_LEVEL


## Suggested tile for the camera to look at / the first settlement: the centre of a flat
## 7 x 7 block of elevation-2 land, as close as possible to a usable stretch of elevation-2
## river bank (canal intakes, quay), to a ziggurat site and to the middle of a broad terrace.
## Computed from the terrain only (buildings and canals are ignored), so it stays the same
## for the whole campaign.
static func start_tile(grid: BasinGrid) -> Vector2i:
	var elev := grid.elevation
	var river := grid.river
	var frontage := _frontage_mask(grid, TERRACE_ELEVATION)
	var stretches := _dense_mask(frontage, 2, 4)
	var d_water: PackedFloat32Array
	if stretches.count(1) > 0:
		d_water = _chamfer(stretches)
	elif frontage.count(1) > 0:
		d_water = _chamfer(frontage)
	else:
		d_water = _chamfer(river)
	var squares := _flat_squares(grid)
	var d_site := _chamfer(_site_centre_mask(grid, squares, ZIGGURAT_SIZE, ZIGGURAT_MIN_ELEVATION))
	# Summed-area table of terrace tiles: how much plain surrounds a candidate.
	var stride := _SIZE + 1
	var sums := PackedInt32Array()
	sums.resize(stride * stride)
	sums.fill(0)
	for y in _SIZE:
		var run := 0
		for x in _SIZE:
			var i := y * _SIZE + x
			if river[i] == 0 and elev[i] == TERRACE_ELEVATION:
				run += 1
			sums[(y + 1) * stride + x + 1] = sums[y * stride + x + 1] + run
	for half in [3, 2, 1, 0]:
		var side: int = half * 2 + 1
		var best := -1
		var best_cost := INF
		for y in range(half, _SIZE - half):
			for x in range(half, _SIZE - half):
				var i := y * _SIZE + x
				if elev[i] != TERRACE_ELEVATION or river[i] != 0:
					continue
				if squares[(y + half) * _SIZE + x + half] < side:
					continue
				var water := d_water[i]
				var site := d_site[i]
				var cost := absf(water - 7.0) * (1.0 if water >= 7.0 else 2.0)
				cost += maxf(site - 9.0, 0.0) * 0.7
				if site > SITE_SEARCH_DISTANCE:
					cost += 100.0
				var x0 := maxi(0, x - PLAIN_RADIUS)
				var y0 := maxi(0, y - PLAIN_RADIUS)
				var x1 := mini(_SIZE, x + PLAIN_RADIUS + 1)
				var y1 := mini(_SIZE, y + PLAIN_RADIUS + 1)
				var plain := sums[y1 * stride + x1] - sums[y0 * stride + x1] - sums[y1 * stride + x0] + sums[y0 * stride + x0]
				cost -= 0.045 * plain
				cost += 0.05 * Vector2(x - 31.5, y - 31.5).length()
				if cost < best_cost:
					best_cost = cost
					best = i
		if best != -1:
			return Vector2i(best % _SIZE, best / _SIZE)
	return Vector2i(_SIZE / 2, _SIZE / 2)


## The flat ZIGGURAT_SIZE square at elevation >= 3 nearest to the start tile (centre to tile
## distance), ignoring buildings. Rect2i() with zero size when the map has none.
static func ziggurat_site(grid: BasinGrid) -> Rect2i:
	var start := start_tile(grid)
	var squares := _flat_squares(grid)
	var best := Rect2i()
	var best_d := INF
	for y in _SIZE:
		for x in _SIZE:
			var i := y * _SIZE + x
			if squares[i] < ZIGGURAT_SIZE or grid.elevation[i] < ZIGGURAT_MIN_ELEVATION:
				continue
			var corner := Vector2i(x - ZIGGURAT_SIZE + 1, y - ZIGGURAT_SIZE + 1)
			var d := (Vector2(corner) + Vector2(ZIGGURAT_SIZE, ZIGGURAT_SIZE) * 0.5 - Vector2(start) - Vector2(0.5, 0.5)).length()
			if d < best_d:
				best_d = d
				best = Rect2i(corner, Vector2i(ZIGGURAT_SIZE, ZIGGURAT_SIZE))
	return best


## Top-left tile of the flat, river-free and building-free `size` footprint whose elevation is
## within [min_elevation, max_elevation] and whose centre is nearest to `near`; Vector2i(-1, -1)
## when there is none within `max_distance` tiles (negative = anywhere).
static func find_flat_site(grid: BasinGrid, size: Vector2i, min_elevation: int, max_elevation: int, near: Vector2i, max_distance: float = -1.0) -> Vector2i:
	var best := Vector2i(-1, -1)
	var best_d := INF if max_distance < 0.0 else max_distance + 0.0001
	var target := Vector2(near) + Vector2(0.5, 0.5)
	for y in range(0, _SIZE - size.y + 1):
		for x in range(0, _SIZE - size.x + 1):
			var d := (Vector2(x, y) + Vector2(size) * 0.5 - target).length()
			if d >= best_d:
				continue
			var e := grid.elevation[y * _SIZE + x]
			if e < min_elevation or e > max_elevation:
				continue
			var flat := true
			for ty in range(y, y + size.y):
				for tx in range(x, x + size.x):
					var i := ty * _SIZE + tx
					if grid.elevation[i] != e or grid.river[i] != 0 or grid.building[i] != 0:
						flat = false
						break
				if not flat:
					break
			if flat:
				best_d = d
				best = Vector2i(x, y)
	return best


## Land tiles of exactly `elevation` that touch the river (4 directions): where canal intakes
## for that level and River Quays can go. Returned as tile coordinates.
static func river_frontage(grid: BasinGrid, elevation: int = TERRACE_ELEVATION) -> Array[Vector2i]:
	var mask := _frontage_mask(grid, elevation)
	var out: Array[Vector2i] = []
	for i in _COUNT:
		if mask[i] != 0:
			out.append(Vector2i(i % _SIZE, i / _SIZE))
	return out


## Terrain statistics of a grid (any grid, not only generated ones):
## river_tiles, land_tiles, level_tiles[0..5], level_share[0..5] (of land), marsh_share,
## terrace_share, high_share, river_edges (how many map edges the river touches),
## river_connected, max_land_step (largest difference between 8-adjacent land tiles),
## bumps (single tiles higher or lower than all their 4 land neighbours),
## marsh_on_river (marsh tiles in regions that touch the river), reed_sites (flat 2 x 2
## positions in that marsh), frontage[0..5] (land tiles per level touching the river).
static func analyze(grid: BasinGrid) -> Dictionary:
	var elev := grid.elevation
	var river := grid.river
	var level_tiles: Array[int] = [0, 0, 0, 0, 0, 0]
	var frontage: Array[int] = [0, 0, 0, 0, 0, 0]
	var river_tiles := 0
	var max_step := 0
	var bumps := 0
	var edges := 0
	for y in _SIZE:
		for x in _SIZE:
			var i := y * _SIZE + x
			if river[i] != 0:
				river_tiles += 1
				if y == 0:
					edges |= 1
				if y == _SIZE - 1:
					edges |= 2
				if x == 0:
					edges |= 4
				if x == _SIZE - 1:
					edges |= 8
				continue
			var e := elev[i]
			level_tiles[mini(e, 5)] += 1
			var higher := 0
			var lower := 0
			var land_neighbours := 0
			var touches_river := false
			for dy in range(-1, 2):
				for dx in range(-1, 2):
					if dx == 0 and dy == 0:
						continue
					var nx := x + dx
					var ny := y + dy
					if nx < 0 or ny < 0 or nx >= _SIZE or ny >= _SIZE:
						continue
					var n := ny * _SIZE + nx
					var orthogonal := dx == 0 or dy == 0
					if river[n] != 0:
						if orthogonal:
							touches_river = true
						continue
					max_step = maxi(max_step, absi(elev[n] - e))
					if orthogonal:
						land_neighbours += 1
						if elev[n] > e:
							higher += 1
						elif elev[n] < e:
							lower += 1
			if land_neighbours > 0 and (higher == land_neighbours or lower == land_neighbours):
				bumps += 1
			if touches_river:
				frontage[mini(e, 5)] += 1
	var land := _COUNT - river_tiles
	var shares: Array[float] = []
	for count in level_tiles:
		shares.append(float(count) / maxf(1.0, land))
	var marsh := _marsh_on_river(grid)
	var reed_sites := 0
	for y in _SIZE - 1:
		for x in _SIZE - 1:
			var i := y * _SIZE + x
			if marsh[i] != 0 and marsh[i + 1] != 0 and marsh[i + _SIZE] != 0 and marsh[i + _SIZE + 1] != 0:
				if elev[i] == elev[i + 1] and elev[i] == elev[i + _SIZE] and elev[i] == elev[i + _SIZE + 1]:
					reed_sites += 1
	return {
		"river_tiles": river_tiles,
		"land_tiles": land,
		"level_tiles": level_tiles,
		"level_share": shares,
		"marsh_share": shares[0] + shares[1],
		"terrace_share": shares[2],
		"high_share": shares[3] + shares[4] + shares[5],
		"river_edges": int((edges & 1) != 0) + int((edges & 2) != 0) + int((edges & 4) != 0) + int((edges & 8) != 0),
		"river_connected": _river_connected(river, river_tiles),
		"max_land_step": max_step,
		"bumps": bumps,
		"marsh_on_river": marsh.count(1),
		"reed_sites": reed_sites,
		"frontage": frontage,
	}


## Checks the generator's guarantees on a grid. Returns a list of problems (empty = valid).
static func validate(grid: BasinGrid) -> Array[String]:
	var problems: Array[String] = []
	var stats := analyze(grid)
	if stats["river_tiles"] < 100:
		problems.append("river is too small (%d tiles)" % stats["river_tiles"])
	if not stats["river_connected"]:
		problems.append("river is not one 4-connected body")
	if stats["river_edges"] < 2:
		problems.append("river touches %d map edge(s), needs 2" % stats["river_edges"])
	for i in _COUNT:
		if grid.river[i] != 0 and grid.elevation[i] != 0:
			problems.append("river tile above elevation 0")
			break
		if grid.elevation[i] > BasinGrid.MAX_ELEVATION:
			problems.append("elevation above the maximum")
			break
	if stats["max_land_step"] > 1:
		problems.append("land step of %d levels" % stats["max_land_step"])
	if stats["bumps"] > 0:
		problems.append("%d single-tile bumps or pits" % stats["bumps"])
	if stats["marsh_on_river"] < 150:
		problems.append("marsh on the river is too small (%d tiles)" % stats["marsh_on_river"])
	if stats["reed_sites"] < 40:
		problems.append("too few flat 2x2 marsh sites (%d)" % stats["reed_sites"])
	if stats["level_tiles"][TERRACE_ELEVATION] < 600:
		problems.append("too little terrace land (%d tiles)" % stats["level_tiles"][TERRACE_ELEVATION])
	var start := start_tile(grid)
	var si := start.y * _SIZE + start.x
	if grid.river[si] != 0 or grid.elevation[si] != TERRACE_ELEVATION:
		problems.append("start tile is not terrace land")
	else:
		if not _is_flat(grid, Rect2i(start.x - 3, start.y - 3, 7, 7), TERRACE_ELEVATION):
			problems.append("no flat 7x7 terrace around the start tile")
		if find_flat_site(grid, Vector2i(10, 10), TERRACE_ELEVATION, TERRACE_ELEVATION, start, 10.0).x < 0:
			problems.append("no flat 10x10 terrace near the start tile")
		var plain := 0
		for y in range(maxi(0, start.y - PLAIN_RADIUS), mini(_SIZE, start.y + PLAIN_RADIUS + 1)):
			for x in range(maxi(0, start.x - PLAIN_RADIUS), mini(_SIZE, start.x + PLAIN_RADIUS + 1)):
				if grid.river[y * _SIZE + x] == 0 and grid.elevation[y * _SIZE + x] == TERRACE_ELEVATION:
					plain += 1
		if plain < 220:
			problems.append("terrace around the start tile is too small (%d of 441 tiles)" % plain)
		var d_river := _chamfer(grid.river)[si]
		if d_river > 16.0:
			problems.append("start tile is %.1f tiles from the river" % d_river)
		var frontage := _frontage_mask(grid, TERRACE_ELEVATION)
		var near_frontage := 0
		for y in range(maxi(0, start.y - FRONTAGE_SEARCH_RADIUS), mini(_SIZE, start.y + FRONTAGE_SEARCH_RADIUS + 1)):
			for x in range(maxi(0, start.x - FRONTAGE_SEARCH_RADIUS), mini(_SIZE, start.x + FRONTAGE_SEARCH_RADIUS + 1)):
				near_frontage += frontage[y * _SIZE + x]
		if near_frontage < 6:
			problems.append("too little terrace river frontage near the start tile (%d tiles)" % near_frontage)
		var site := ziggurat_site(grid)
		if site.size.x == 0:
			problems.append("no flat 6x6 site at elevation >= 3")
		else:
			var d := (Vector2(site.position) + Vector2(site.size) * 0.5 - Vector2(start) - Vector2(0.5, 0.5)).length()
			if d > ZIGGURAT_MAX_DISTANCE:
				problems.append("ziggurat site is %.1f tiles from the start tile" % d)
	return problems


# --- authored layouts ------------------------------------------------------------------------
# A layout is a Dictionary:
#   channels  Array of { points: PackedVector2Array, radius, wobble }  river centre lines
#   lagoons   Array of [cx, cy, rx, ry, rot_deg]                       extra open water
#   bands     5 ascending river distances where the base terrain steps up to level 1..5
#   warp      how far (tiles) noise pushes those steps around
#   warp_near share of that push that still applies right at the river bank
#   warp_fine share of the push that comes from the small-scale noise (ragged marsh edges)
#   features  Array of shapes applied in order, see _cap() and _raise()

static func _layout(map_id: StringName, rng: RandomNumberGenerator, detail: float) -> Dictionary:
	match map_id:
		&"marshes_of_eridu":
			return _layout_eridu(rng, detail)
		&"twin_forks_of_kish":
			return _layout_kish(rng, detail)
	return _layout_uruk(rng, detail)


## The Bend of Uruk: the Euphrates enters in the north-west, runs east along the city's
## terrace waterfront, swings through one great bend around a marshy point bar and leaves in
## the south-east. High ground: a tell beside the plain, a bluff on the upstream bank, the
## western escarpment and the north-east heights.
static func _layout_uruk(rng: RandomNumberGenerator, detail: float) -> Dictionary:
	var j := 1.4 * detail
	var points := PackedVector2Array([
		Vector2(-5, 8), Vector2(5, 10.5),
		_jit(rng, Vector2(17, 13), j), _jit(rng, Vector2(30, 13), j), _jit(rng, Vector2(42, 15.5), j),
		_jit(rng, Vector2(51, 23), j), _jit(rng, Vector2(53.5, 33), j), _jit(rng, Vector2(48, 42), j),
		_jit(rng, Vector2(40, 47), j), _jit(rng, Vector2(38, 54), j),
		Vector2(44, 60.5), Vector2(52, 69),
	])
	return {
		"channels": [{"points": points, "radius": 1.75, "wobble": 0.22}],
		"lagoons": [],
		"bands": PackedFloat32Array([1.6, 4.0, 26.0, 31.0, 36.0]),
		"warp": 2.4,
		"warp_near": 0.3,
		"warp_fine": 0.28,
		"features": [
			# Point bar marsh inside the great bend, reed beds on the lower river and upstream.
			_cap(_jit(rng, Vector2(45.5, 31), j), Vector2(6.5, 9.5), 10.0, 0, 1, 0.55),
			_cap(_jit(rng, Vector2(31, 51), j), Vector2(7.5, 4.5), -15.0, 0, 1, 0.5),
			_cap(_jit(rng, Vector2(22, 7), j), Vector2(9.0, 4.0), 5.0, 0, 1, 0.5),
			# The city waterfront: the terrace runs right up to the south bank.
			_raise(_jit(rng, Vector2(22, 17.5), j * 0.5), Vector2(17.0, 5.0), 4.0, 2, 2),
			# Cut bank on the outside of the bend.
			_raise(_jit(rng, Vector2(58, 27), j * 0.5), Vector2(6.0, 9.0), 0.0, 2, 2),
			# The tell that will carry the ziggurat.
			_raise(_jit(rng, Vector2(23, 33), j), Vector2(6.8, 6.2), 0.0, 3, 3),
			# Bluff over the upstream bank (elevation 3 on the water for Shaduf lifts).
			_raise(_jit(rng, Vector2(8, 19.5), j * 0.5), Vector2(8.5, 7.0), 12.0, 3, 4),
			# Western escarpment and the north-east heights.
			_raise(_jit(rng, Vector2(3, 47), j), Vector2(11.5, 16.0), 0.0, 3, 5),
			_raise(_jit(rng, Vector2(60, 5), j), Vector2(12.0, 8.5), -20.0, 3, 5),
			_raise(_jit(rng, Vector2(61, 50), j), Vector2(8.0, 9.0), 0.0, 3, 4),
		],
	}


## The Marshes of Eridu: a meandering river with lagoons and a slough in a broad reed marsh.
## Terraces lie far back; one natural levee carries elevation-2 ground to the water. High
## ground only in the far corners.
static func _layout_eridu(rng: RandomNumberGenerator, detail: float) -> Dictionary:
	var j := 1.5 * detail
	var points := PackedVector2Array([
		Vector2(-5, 4), Vector2(5, 7.5),
		_jit(rng, Vector2(16, 10), j), _jit(rng, Vector2(25, 17), j), _jit(rng, Vector2(22, 27), j),
		_jit(rng, Vector2(14, 34), j), _jit(rng, Vector2(18, 43), j), _jit(rng, Vector2(29, 45), j),
		_jit(rng, Vector2(38, 38), j), _jit(rng, Vector2(47, 39), j), _jit(rng, Vector2(51, 48), j),
		Vector2(57, 56), Vector2(68, 64),
	])
	# A dead-end slough winding off into the reeds.
	var slough := PackedVector2Array([
		points[6], _jit(rng, Vector2(12.5, 46), j * 0.5), _jit(rng, Vector2(8.5, 43), j * 0.5), Vector2(5.5, 39.5),
	])
	return {
		"channels": [
			{"points": points, "radius": 1.9, "wobble": 0.3},
			{"points": slough, "radius": 1.15, "wobble": 0.0},
		],
		"lagoons": [
			[_jit(rng, Vector2(18.5, 30.5), j * 0.5), Vector2(4.6, 3.0), -35.0],
			[_jit(rng, Vector2(43, 36.5), j * 0.5), Vector2(4.2, 2.6), 10.0],
		],
		"bands": PackedFloat32Array([2.6, 7.5, 21.0, 26.0, 31.0]),
		"warp": 3.4,
		"warp_near": 0.85,
		"warp_fine": 0.5,
		"features": [
			# Reed pools: the wettest ground spreads far from the channel in places.
			_cap(_jit(rng, Vector2(9, 14), j), Vector2(7.0, 4.5), 15.0, 0, 1, 0.7),
			_cap(_jit(rng, Vector2(27, 38.5), j), Vector2(6.0, 4.0), -20.0, 0, 1, 0.7),
			_cap(_jit(rng, Vector2(44, 46), j), Vector2(5.0, 6.5), 20.0, 0, 1, 0.7),
			_cap(_jit(rng, Vector2(56, 47), j), Vector2(5.0, 6.0), -30.0, 0, 1, 0.65),
			_cap(_jit(rng, Vector2(8, 41), j), Vector2(6.0, 5.0), 0.0, 0, 1, 0.6),
			# Dry hummocks in the marsh.
			_raise(_jit(rng, Vector2(8, 23), j), Vector2(4.6, 3.6), 20.0, 1, 2),
			_raise(_jit(rng, Vector2(33, 54), j), Vector2(5.2, 3.8), -10.0, 1, 2),
			_raise(_jit(rng, Vector2(30, 31), j * 0.5), Vector2(4.2, 3.6), 0.0, 1, 2),
			# The natural levee: terrace ground reaching the river, broad at the bank.
			_raise(_jit(rng, Vector2(34, 22.5), j * 0.5), Vector2(13.5, 6.0), -8.0, 2, 2),
			_raise(_jit(rng, Vector2(29, 22), j * 0.5), Vector2(4.5, 7.5), 8.0, 2, 2),
			# The only high ground: the north-east ridge with a bench at its foot, and a lone
			# south-west mound.
			_raise(_jit(rng, Vector2(57.5, 6.5), j), Vector2(9.5, 8.0), -25.0, 3, 4),
			_raise(_jit(rng, Vector2(47.5, 13.5), j * 0.5), Vector2(6.6, 6.0), -25.0, 3, 3),
			_raise(_jit(rng, Vector2(4.5, 59.5), j), Vector2(7.5, 7.0), 0.0, 3, 4),
		],
	}


## The Twin Forks of Kish: the river splits around a long central island and rejoins. The
## island is a terrace plain with a tell and marshy tips; high mounds stand on both outer
## flanks, one of them a bluff on the water.
static func _layout_kish(rng: RandomNumberGenerator, detail: float) -> Dictionary:
	var j := 1.3 * detail
	var split := Vector2(11, 11)
	var join := Vector2(54, 54)
	var north := PackedVector2Array([
		Vector2(-5, -5), Vector2(4, 4), split,
		_jit(rng, Vector2(20, 9.5), j), _jit(rng, Vector2(32, 11), j), _jit(rng, Vector2(44, 17.5), j),
		_jit(rng, Vector2(51.5, 29), j), _jit(rng, Vector2(54, 42), j),
		join, Vector2(60, 60), Vector2(69, 69),
	])
	var south := PackedVector2Array([
		Vector2(4, 4), split,
		_jit(rng, Vector2(9.5, 20), j), _jit(rng, Vector2(11, 32), j), _jit(rng, Vector2(17.5, 44), j),
		_jit(rng, Vector2(29, 51.5), j), _jit(rng, Vector2(42, 54), j),
		join, Vector2(60, 60),
	])
	var trunk_in := PackedVector2Array([Vector2(-5, -5), Vector2(4, 4), split])
	var trunk_out := PackedVector2Array([join, Vector2(60, 60), Vector2(69, 69)])
	return {
		"channels": [
			{"points": north, "radius": 1.6, "wobble": 0.15},
			{"points": south, "radius": 1.6, "wobble": 0.15},
			{"points": trunk_in, "radius": 2.1, "wobble": 0.0},
			{"points": trunk_out, "radius": 2.1, "wobble": 0.0},
		],
		"lagoons": [],
		"bands": PackedFloat32Array([1.6, 3.8, 15.5, 20.0, 25.0]),
		"warp": 2.2,
		"warp_near": 0.3,
		"warp_fine": 0.28,
		"features": [
			# Marshy tips of the island and reed beds on the outer banks.
			_cap(_jit(rng, Vector2(18, 18), j), Vector2(7.5, 5.5), 45.0, 0, 1, 0.55),
			_cap(_jit(rng, Vector2(47, 47), j), Vector2(7.5, 5.5), 45.0, 0, 1, 0.55),
			_cap(_jit(rng, Vector2(5, 30), j), Vector2(5.0, 8.0), 0.0, 0, 1, 0.5),
			_cap(_jit(rng, Vector2(36, 58), j), Vector2(8.0, 4.5), 0.0, 0, 1, 0.5),
			# Island waterfronts where the terrace meets both channels.
			_raise(_jit(rng, Vector2(40, 23.5), j * 0.5), Vector2(8.5, 5.5), 35.0, 2, 2),
			_raise(_jit(rng, Vector2(20, 38), j * 0.5), Vector2(5.5, 7.5), -20.0, 2, 2),
			# The tell of Kish on the island.
			_raise(_jit(rng, Vector2(25.5, 27.5), j), Vector2(6.6, 6.6), 0.0, 3, 3),
			# Outer flanks: the eastern bluff on the water, the northern and south-western mounds.
			_raise(_jit(rng, Vector2(58, 26), j * 0.5), Vector2(6.5, 9.0), 0.0, 2, 2),
			_raise(_jit(rng, Vector2(59.5, 33), j * 0.5), Vector2(6.0, 7.0), 0.0, 3, 4),
			_raise(_jit(rng, Vector2(52, 6), j), Vector2(13.0, 8.0), -15.0, 3, 5),
			_raise(_jit(rng, Vector2(8, 54), j), Vector2(10.0, 12.0), 15.0, 3, 5),
		],
	}


## Lowering shape: inside the ellipse the terrain is capped to `rim_level`, and to
## `core_level` inside the inner `core` fraction of the radius (marsh: 0 / 1).
static func _cap(centre: Vector2, radius: Vector2, rot_deg: float, core_level: int, rim_level: int, core: float) -> Dictionary:
	return {"raise": false, "centre": centre, "radius": radius, "rot": deg_to_rad(rot_deg), "low": core_level, "high": rim_level, "core": core}


## Raising shape: inside the ellipse the terrain is lifted to at least `base_level`, stepping
## up in concentric terraces to `peak_level` at the centre (base == peak: a flat plateau).
static func _raise(centre: Vector2, radius: Vector2, rot_deg: float, base_level: int, peak_level: int) -> Dictionary:
	return {"raise": true, "centre": centre, "radius": radius, "rot": deg_to_rad(rot_deg), "low": base_level, "high": peak_level, "core": 0.0}


static func _jit(rng: RandomNumberGenerator, point: Vector2, amount: float) -> Vector2:
	# Always draws two numbers so the random sequence does not depend on `amount`.
	var dx := rng.randf_range(-1.0, 1.0)
	var dy := rng.randf_range(-1.0, 1.0)
	return point + Vector2(dx, dy) * amount


static func _mix_seed(map_id: StringName, seed_value: int) -> int:
	var map_index := maxi(0, MAP_IDS.find(map_id))
	return (seed_value * 2654435761 + (map_index + 1) * 40503 + 977) & 0x7FFFFFFFFFFF


# --- rasterisation -----------------------------------------------------------------------------

static func _rasterize_river(layout: Dictionary, rng: RandomNumberGenerator) -> PackedByteArray:
	var river := PackedByteArray()
	river.resize(_COUNT)
	river.fill(0)
	for channel: Dictionary in layout["channels"]:
		var points: PackedVector2Array = channel["points"]
		var radius: float = channel["radius"]
		var wobble: float = channel["wobble"]
		var phase: float = rng.randf_range(0.0, TAU) * float(layout["detail"])
		var travelled := 0.0
		var count := points.size()
		for s in count - 1:
			var p0 := points[maxi(s - 1, 0)]
			var p1 := points[s]
			var p2 := points[s + 1]
			var p3 := points[mini(s + 2, count - 1)]
			var length := p1.distance_to(p2)
			var steps := maxi(4, ceili(length * 4.0))
			for k in steps + 1:
				var t := float(k) / float(steps)
				var p := p1.cubic_interpolate(p2, p0, p3, t)
				_stamp_disc(river, p, radius + wobble * sin(phase + (travelled + t * length) * 0.33))
			travelled += length
	for lagoon: Array in layout["lagoons"]:
		var centre: Vector2 = lagoon[0]
		var size: Vector2 = lagoon[1]
		var rot := deg_to_rad(lagoon[2])
		var reach := ceili(maxf(size.x, size.y)) + 1
		for y in range(maxi(0, int(centre.y) - reach), mini(_SIZE, int(centre.y) + reach + 1)):
			for x in range(maxi(0, int(centre.x) - reach), mini(_SIZE, int(centre.x) + reach + 1)):
				var local := (Vector2(x + 0.5, y + 0.5) - centre).rotated(-rot) / size
				if local.length_squared() <= 1.0:
					river[y * _SIZE + x] = 1
	return river


static func _stamp_disc(river: PackedByteArray, centre: Vector2, radius: float) -> void:
	var r2 := radius * radius
	for y in range(maxi(0, floori(centre.y - radius)), mini(_SIZE, ceili(centre.y + radius))):
		for x in range(maxi(0, floori(centre.x - radius)), mini(_SIZE, ceili(centre.x + radius))):
			var dx := x + 0.5 - centre.x
			var dy := y + 0.5 - centre.y
			if dx * dx + dy * dy <= r2:
				river[y * _SIZE + x] = 1


## Base terrain from the warped river distance, then the authored shapes in order.
static func _levels(layout: Dictionary, river: PackedByteArray, dist: PackedFloat32Array, coarse: PackedFloat32Array, fine: PackedFloat32Array, detail: float) -> PackedByteArray:
	var lv := PackedByteArray()
	lv.resize(_COUNT)
	var bands: PackedFloat32Array = layout["bands"]
	var warp: float = layout["warp"] * detail
	var warp_near: float = layout["warp_near"]
	var warp_fine: float = layout["warp_fine"]
	for i in _COUNT:
		if river[i] != 0:
			lv[i] = 0
			continue
		var d := dist[i]
		var dw := d + warp * ((1.0 - warp_fine) * coarse[i] + warp_fine * fine[i]) * clampf(d / 6.0, warp_near, 1.0)
		var level := 0
		for b in bands:
			if dw >= b:
				level += 1
		lv[i] = level
	for shape: Dictionary in layout["features"]:
		var centre: Vector2 = shape["centre"]
		var radius: Vector2 = shape["radius"]
		var rot: float = shape["rot"]
		var raise: bool = shape["raise"]
		var low: int = shape["low"]
		var high: int = shape["high"]
		var core: float = shape["core"]
		var reach := ceili(maxf(radius.x, radius.y) * 1.3) + 1
		for y in range(maxi(0, int(centre.y) - reach), mini(_SIZE, int(centre.y) + reach + 1)):
			for x in range(maxi(0, int(centre.x) - reach), mini(_SIZE, int(centre.x) + reach + 1)):
				var i := y * _SIZE + x
				if river[i] != 0:
					continue
				var local := (Vector2(x + 0.5, y + 0.5) - centre).rotated(-rot) / radius
				var q := local.length() + 0.16 * detail * fine[i]
				if q >= 1.0:
					continue
				if raise:
					# Concentric terraces with a broad top: level = low + floor((1 - q^1.4) * steps).
					var steps := high - low + 1
					var target := mini(high, low + int((1.0 - pow(maxf(q, 0.0), 1.4)) * steps))
					if lv[i] < target:
						lv[i] = target
				else:
					var limit := low if q < core else high
					if lv[i] > limit:
						lv[i] = limit
	return lv


# --- clean-up passes -----------------------------------------------------------------------------

## 3 x 3 median over land tiles: rounds ragged contour lines and removes speckle.
static func _median_filter(lv: PackedByteArray, river: PackedByteArray) -> void:
	var src := lv.duplicate()
	var hist := PackedInt32Array([0, 0, 0, 0, 0, 0])
	for y in _SIZE:
		for x in _SIZE:
			var i := y * _SIZE + x
			if river[i] != 0:
				continue
			hist.fill(0)
			var total := 0
			for ny in range(maxi(0, y - 1), mini(_SIZE, y + 2)):
				for nx in range(maxi(0, x - 1), mini(_SIZE, x + 2)):
					var n := ny * _SIZE + nx
					if river[n] == 0:
						hist[src[n]] += 1
						total += 1
			var need := (total + 1) / 2
			var seen := 0
			for level in 6:
				seen += hist[level]
				if seen >= need:
					lv[i] = level
					break


## Caps the land tiles that touch the river (8 directions) at MAX_BANK_ELEVATION.
static func _cap_banks(lv: PackedByteArray, river: PackedByteArray) -> void:
	for y in _SIZE:
		for x in _SIZE:
			var i := y * _SIZE + x
			if river[i] != 0 or lv[i] <= MAX_BANK_ELEVATION:
				continue
			var on_bank := false
			for ny in range(maxi(0, y - 1), mini(_SIZE, y + 2)):
				for nx in range(maxi(0, x - 1), mini(_SIZE, x + 2)):
					if river[ny * _SIZE + nx] != 0:
						on_bank = true
			if on_bank:
				lv[i] = MAX_BANK_ELEVATION


## Lowers land until 8-adjacent land tiles differ by at most one level (rivers are ignored:
## banks may drop straight into the water).
static func _limit_steps(lv: PackedByteArray, river: PackedByteArray) -> void:
	for pass_index in 8:
		var changed := false
		for y in _SIZE:
			for x in _SIZE:
				var i := y * _SIZE + x
				if river[i] != 0:
					continue
				var m := lv[i] - 1
				if x > 0 and river[i - 1] == 0 and lv[i - 1] < m:
					m = lv[i - 1]
				if y > 0:
					if river[i - _SIZE] == 0 and lv[i - _SIZE] < m:
						m = lv[i - _SIZE]
					if x > 0 and river[i - _SIZE - 1] == 0 and lv[i - _SIZE - 1] < m:
						m = lv[i - _SIZE - 1]
					if x < _SIZE - 1 and river[i - _SIZE + 1] == 0 and lv[i - _SIZE + 1] < m:
						m = lv[i - _SIZE + 1]
				if m + 1 < lv[i]:
					lv[i] = m + 1
					changed = true
		for y in range(_SIZE - 1, -1, -1):
			for x in range(_SIZE - 1, -1, -1):
				var i := y * _SIZE + x
				if river[i] != 0:
					continue
				var m := lv[i] - 1
				if x < _SIZE - 1 and river[i + 1] == 0 and lv[i + 1] < m:
					m = lv[i + 1]
				if y < _SIZE - 1:
					if river[i + _SIZE] == 0 and lv[i + _SIZE] < m:
						m = lv[i + _SIZE]
					if x < _SIZE - 1 and river[i + _SIZE + 1] == 0 and lv[i + _SIZE + 1] < m:
						m = lv[i + _SIZE + 1]
					if x > 0 and river[i + _SIZE - 1] == 0 and lv[i + _SIZE - 1] < m:
						m = lv[i + _SIZE - 1]
				if m + 1 < lv[i]:
					lv[i] = m + 1
					changed = true
		if not changed:
			return


## Merges every level region smaller than MIN_REGION_TILES whose land neighbours are all
## higher (a hollow) or all lower (a knoll) into its surroundings. Keeps the one-level rule:
## such a region's neighbours are exactly one level away.
static func _merge_small_regions(lv: PackedByteArray, river: PackedByteArray) -> void:
	var label := PackedInt32Array()
	label.resize(_COUNT)
	var stack := PackedInt32Array()
	stack.resize(_COUNT)
	var members := PackedInt32Array()
	members.resize(_COUNT)
	for pass_index in 6:
		var changed := false
		label.fill(0)
		var next_label := 0
		for start in _COUNT:
			if river[start] != 0 or label[start] != 0:
				continue
			next_label += 1
			var level := lv[start]
			var top := 0
			var size := 0
			stack[0] = start
			top = 1
			label[start] = next_label
			var higher := 0
			var lower := 0
			var same_other := 0
			while top > 0:
				top -= 1
				var i := stack[top]
				if size < MIN_REGION_TILES:
					members[size] = i
				size += 1
				var x := i % _SIZE
				for k in 4:
					var n := i
					if k == 0:
						if x == _SIZE - 1:
							continue
						n = i + 1
					elif k == 1:
						if x == 0:
							continue
						n = i - 1
					elif k == 2:
						if i >= _COUNT - _SIZE:
							continue
						n = i + _SIZE
					else:
						if i < _SIZE:
							continue
						n = i - _SIZE
					if river[n] != 0:
						continue
					if lv[n] == level:
						if label[n] == 0:
							label[n] = next_label
							stack[top] = n
							top += 1
						elif label[n] != next_label:
							same_other += 1
					elif lv[n] > level:
						higher += 1
					else:
						lower += 1
			if size >= MIN_REGION_TILES or same_other > 0:
				continue
			var target := -1
			if higher > 0 and lower == 0:
				target = level + 1
			elif lower > 0 and higher == 0:
				target = level - 1
			if target < 0:
				continue
			for m in size:
				lv[members[m]] = target
			changed = true
		if not changed:
			return


# --- grid analysis helpers -------------------------------------------------------------------

## Distance in tiles (3-4 chamfer, close to Euclidean) from every tile to the nearest tile
## whose mask value is non-zero.
static func _chamfer(mask: PackedByteArray) -> PackedFloat32Array:
	var d := PackedFloat32Array()
	d.resize(_COUNT)
	var diagonal := 4.0 / 3.0
	for y in _SIZE:
		for x in _SIZE:
			var i := y * _SIZE + x
			if mask[i] != 0:
				d[i] = 0.0
				continue
			var best := _FAR
			if x > 0:
				best = minf(best, d[i - 1] + 1.0)
			if y > 0:
				best = minf(best, d[i - _SIZE] + 1.0)
				if x > 0:
					best = minf(best, d[i - _SIZE - 1] + diagonal)
				if x < _SIZE - 1:
					best = minf(best, d[i - _SIZE + 1] + diagonal)
			d[i] = best
	for y in range(_SIZE - 1, -1, -1):
		for x in range(_SIZE - 1, -1, -1):
			var i := y * _SIZE + x
			var best := d[i]
			if best == 0.0:
				continue
			if x < _SIZE - 1:
				best = minf(best, d[i + 1] + 1.0)
			if y < _SIZE - 1:
				best = minf(best, d[i + _SIZE] + 1.0)
				if x < _SIZE - 1:
					best = minf(best, d[i + _SIZE + 1] + diagonal)
				if x > 0:
					best = minf(best, d[i + _SIZE - 1] + diagonal)
			d[i] = best
	return d


## Smooth value noise in [-1, 1] with features about `cell` tiles across.
static func _noise_field(rng: RandomNumberGenerator, cell: float) -> PackedFloat32Array:
	var n := ceili(_SIZE / cell) + 2
	var lattice := PackedFloat32Array()
	lattice.resize(n * n)
	for i in n * n:
		lattice[i] = rng.randf_range(-1.0, 1.0)
	var out := PackedFloat32Array()
	out.resize(_COUNT)
	for y in _SIZE:
		var fy := (y + 0.5) / cell
		var y0 := int(fy)
		var ty := fy - y0
		ty = ty * ty * (3.0 - 2.0 * ty)
		for x in _SIZE:
			var fx := (x + 0.5) / cell
			var x0 := int(fx)
			var tx := fx - x0
			tx = tx * tx * (3.0 - 2.0 * tx)
			var a := lattice[y0 * n + x0]
			var b := lattice[y0 * n + x0 + 1]
			var c := lattice[(y0 + 1) * n + x0]
			var e := lattice[(y0 + 1) * n + x0 + 1]
			out[y * _SIZE + x] = lerpf(lerpf(a, b, tx), lerpf(c, e, tx), ty)
	return out


## Side of the largest flat (one elevation, no river) square whose bottom-right corner is the
## tile, capped at 255.
static func _flat_squares(grid: BasinGrid) -> PackedByteArray:
	var elev := grid.elevation
	var river := grid.river
	var sq := PackedByteArray()
	sq.resize(_COUNT)
	for y in _SIZE:
		for x in _SIZE:
			var i := y * _SIZE + x
			if river[i] != 0:
				sq[i] = 0
				continue
			var side := 1
			if x > 0 and y > 0:
				var e := elev[i]
				var left := i - 1
				var up := i - _SIZE
				var corner := i - _SIZE - 1
				if sq[left] > 0 and sq[up] > 0 and sq[corner] > 0 and elev[left] == e and elev[up] == e and elev[corner] == e:
					side = mini(mini(sq[left], sq[up]), sq[corner]) + 1
			sq[i] = mini(side, 255)
	return sq


## Marks the tile at the centre of every flat `side` square at elevation >= `min_elevation`.
static func _site_centre_mask(grid: BasinGrid, squares: PackedByteArray, side: int, min_elevation: int) -> PackedByteArray:
	var mask := PackedByteArray()
	mask.resize(_COUNT)
	mask.fill(0)
	var back := side / 2 - 1 if side % 2 == 0 else side / 2
	for i in _COUNT:
		if squares[i] >= side and grid.elevation[i] >= min_elevation:
			mask[i - back * _SIZE - back] = 1
	return mask


static func _frontage_mask(grid: BasinGrid, elevation: int) -> PackedByteArray:
	var elev := grid.elevation
	var river := grid.river
	var mask := PackedByteArray()
	mask.resize(_COUNT)
	mask.fill(0)
	for y in _SIZE:
		for x in _SIZE:
			var i := y * _SIZE + x
			if river[i] != 0 or elev[i] != elevation:
				continue
			if (x > 0 and river[i - 1] != 0) or (x < _SIZE - 1 and river[i + 1] != 0) or (y > 0 and river[i - _SIZE] != 0) or (y < _SIZE - 1 and river[i + _SIZE] != 0):
				mask[i] = 1
	return mask


## Keeps the mask tiles that have at least `need` mask tiles (themselves included) within
## Chebyshev distance `radius`: drops stray single tiles from a mask.
static func _dense_mask(mask: PackedByteArray, radius: int, need: int) -> PackedByteArray:
	var out := PackedByteArray()
	out.resize(_COUNT)
	out.fill(0)
	var i := mask.find(1)
	while i != -1:
		var x := i % _SIZE
		var y := i / _SIZE
		var found := 0
		for ny in range(maxi(0, y - radius), mini(_SIZE, y + radius + 1)):
			for nx in range(maxi(0, x - radius), mini(_SIZE, x + radius + 1)):
				found += mask[ny * _SIZE + nx]
		if found >= need:
			out[i] = 1
		i = mask.find(1, i + 1)
	return out


static func _is_flat(grid: BasinGrid, rect: Rect2i, elevation: int) -> bool:
	if rect.position.x < 0 or rect.position.y < 0 or rect.end.x > _SIZE or rect.end.y > _SIZE:
		return false
	for y in range(rect.position.y, rect.end.y):
		for x in range(rect.position.x, rect.end.x):
			var i := y * _SIZE + x
			if grid.river[i] != 0 or grid.elevation[i] != elevation:
				return false
	return true


## Mask of marsh tiles (land at elevation <= MARSH_MAX_ELEVATION) in regions that touch the
## river (4-connected).
static func _marsh_on_river(grid: BasinGrid) -> PackedByteArray:
	var elev := grid.elevation
	var river := grid.river
	var mask := PackedByteArray()
	mask.resize(_COUNT)
	mask.fill(0)
	var stack := PackedInt32Array()
	stack.resize(_COUNT)
	var top := 0
	for i in _COUNT:
		if river[i] != 0:
			stack[top] = i
			top += 1
	while top > 0:
		top -= 1
		var i := stack[top]
		var x := i % _SIZE
		for k in 4:
			var n := i
			if k == 0:
				if x == _SIZE - 1:
					continue
				n = i + 1
			elif k == 1:
				if x == 0:
					continue
				n = i - 1
			elif k == 2:
				if i >= _COUNT - _SIZE:
					continue
				n = i + _SIZE
			else:
				if i < _SIZE:
					continue
				n = i - _SIZE
			if river[n] != 0 or mask[n] != 0 or elev[n] > MARSH_MAX_ELEVATION:
				continue
			mask[n] = 1
			stack[top] = n
			top += 1
	return mask


static func _river_connected(river: PackedByteArray, river_tiles: int) -> bool:
	if river_tiles == 0:
		return false
	var seen := PackedByteArray()
	seen.resize(_COUNT)
	seen.fill(0)
	var stack := PackedInt32Array()
	stack.resize(_COUNT)
	var first := 0
	while river[first] == 0:
		first += 1
	stack[0] = first
	seen[first] = 1
	var top := 1
	var reached := 0
	while top > 0:
		top -= 1
		var i := stack[top]
		reached += 1
		var x := i % _SIZE
		if x < _SIZE - 1 and river[i + 1] != 0 and seen[i + 1] == 0:
			seen[i + 1] = 1
			stack[top] = i + 1
			top += 1
		if x > 0 and river[i - 1] != 0 and seen[i - 1] == 0:
			seen[i - 1] = 1
			stack[top] = i - 1
			top += 1
		if i < _COUNT - _SIZE and river[i + _SIZE] != 0 and seen[i + _SIZE] == 0:
			seen[i + _SIZE] = 1
			stack[top] = i + _SIZE
			top += 1
		if i >= _SIZE and river[i - _SIZE] != 0 and seen[i - _SIZE] == 0:
			seen[i - _SIZE] = 1
			stack[top] = i - _SIZE
			top += 1
	return reached == river_tiles
