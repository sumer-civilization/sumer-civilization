extends RefCounted
## Pure helpers for the river traffic: the course of the Euphrates as a smooth polyline
## (upstream north-west end first) and berths beside quays.

const BasinGrid := preload("res://scripts/sim/basin_grid.gd")

const NO_BERTH := Vector3(-1.0, 0.0, -1.0)


## Centre line of the river from its upstream (north-west) end to its downstream (south-east)
## end as tile-space points (x, y) with (0.5, 0.5) = centre of tile (0, 0). Follows the
## river tiles' course, keeping to mid-channel. Empty when the grid has no river.
static func river_course(grid: BasinGrid) -> PackedVector2Array:
	var size := BasinGrid.SIZE
	var river := grid.river
	# distance to the bank (1 = touching land), capped; the map edge is not a bank
	var depth := PackedByteArray()
	depth.resize(BasinGrid.TILE_COUNT)
	var frontier := PackedInt32Array()
	var source := -1
	var sink := -1
	var any := -1
	for y in size:
		for x in size:
			var i := y * size + x
			if river[i] == 0:
				continue
			any = i
			var border := x == 0 or y == 0 or x == size - 1 or y == size - 1
			if border:
				if source < 0 or x + y < (source % size) + (source / size):
					source = i
				if sink < 0 or x + y > (sink % size) + (sink / size):
					sink = i
			var bank := (x > 0 and river[i - 1] == 0) or (x < size - 1 and river[i + 1] == 0) or (y > 0 and river[i - size] == 0) or (y < size - 1 and river[i + size] == 0)
			if bank:
				depth[i] = 1
				frontier.append(i)
	if any < 0:
		return PackedVector2Array()
	if source < 0 or sink < 0 or source == sink:
		# a lake or a river that does not reach the edge: use its extreme tiles
		source = -1
		sink = -1
		for i in BasinGrid.TILE_COUNT:
			if river[i] == 0:
				continue
			var s := (i % size) + (i / size)
			if source < 0 or s < (source % size) + (source / size):
				source = i
			if sink < 0 or s > (sink % size) + (sink / size):
				sink = i
	var d := 1
	while not frontier.is_empty() and d < 4:
		d += 1
		var next := PackedInt32Array()
		for i in frontier:
			var x := i % size
			for n: int in [i - 1 if x > 0 else -1, i + 1 if x < size - 1 else -1, i - size, i + size]:
				if n < 0 or n >= BasinGrid.TILE_COUNT or river[n] == 0 or depth[n] != 0:
					continue
				depth[n] = d
				next.append(n)
		frontier = next
	for i in BasinGrid.TILE_COUNT:
		if river[i] != 0 and depth[i] == 0:
			depth[i] = 4
	# Dial's shortest path over river tiles; stepping onto a tile costs more near the bank
	var step_cost: Array[int] = [16, 16, 9, 7, 6]
	var buckets: Array = []
	for k in 17:
		buckets.append(PackedInt32Array())
	var dist := PackedInt32Array()
	dist.resize(BasinGrid.TILE_COUNT)
	dist.fill(0x3FFFFFFF)
	var prev := PackedInt32Array()
	prev.resize(BasinGrid.TILE_COUNT)
	prev.fill(-1)
	dist[source] = 0
	buckets[0] = PackedInt32Array([source])
	var pending := 1
	var current := 0
	var guard := 0
	while pending > 0 and guard < 400000:
		guard += 1
		var bucket: PackedInt32Array = buckets[current % 17]
		if bucket.is_empty():
			current += 1
			continue
		buckets[current % 17] = PackedInt32Array()
		for i in bucket:
			pending -= 1
			if dist[i] != current:
				continue
			if i == sink:
				pending = 0
				break
			var x := i % size
			for n: int in [i - 1 if x > 0 else -1, i + 1 if x < size - 1 else -1, i - size, i + size]:
				if n < 0 or n >= BasinGrid.TILE_COUNT or river[n] == 0:
					continue
				var nd := current + step_cost[depth[n]]
				if nd < dist[n]:
					dist[n] = nd
					prev[n] = i
					var b: PackedInt32Array = buckets[nd % 17]
					b.append(n)
					buckets[nd % 17] = b
					pending += 1
	if prev[sink] < 0 and sink != source:
		return PackedVector2Array()
	var tiles := PackedInt32Array()
	var at := sink
	while at >= 0:
		tiles.append(at)
		at = prev[at]
	tiles.reverse()
	var points := PackedVector2Array()
	for i in tiles:
		points.append(Vector2(i % size + 0.5, i / size + 0.5))
	return smooth(points, 3)


## Moving-average smoothing that keeps the end points.
static func smooth(points: PackedVector2Array, passes: int = 2) -> PackedVector2Array:
	var out := points
	for pass_index in passes:
		var src := out
		out = PackedVector2Array()
		out.resize(src.size())
		for i in src.size():
			if i == 0 or i == src.size() - 1:
				out[i] = src[i]
			else:
				var a := src[maxi(i - 2, 0)]
				var b := src[i - 1]
				var c := src[i + 1]
				var e := src[mini(i + 2, src.size() - 1)]
				out[i] = (a + b * 2.0 + src[i] * 2.0 + c * 2.0 + e) / 8.0
	return out


## Cumulative length along a polyline (same size as `points`, first entry 0).
static func arc_lengths(points: PackedVector2Array) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(points.size())
	var total := 0.0
	for i in points.size():
		if i > 0:
			total += points[i].distance_to(points[i - 1])
		out[i] = total
	return out


## Point at arc length `s` on the polyline.
static func point_at(points: PackedVector2Array, lengths: PackedFloat32Array, s: float) -> Vector2:
	var n := points.size()
	if n == 0:
		return Vector2.ZERO
	if s <= 0.0 or n == 1:
		return points[0]
	if s >= lengths[n - 1]:
		return points[n - 1]
	var lo := 0
	var hi := n - 1
	while hi - lo > 1:
		var mid := (lo + hi) / 2
		if lengths[mid] <= s:
			lo = mid
		else:
			hi = mid
	var span := lengths[hi] - lengths[lo]
	return points[lo].lerp(points[hi], (s - lengths[lo]) / span if span > 0.0 else 0.0)


## Arc length of the polyline point nearest to `p`.
static func nearest_s(points: PackedVector2Array, lengths: PackedFloat32Array, p: Vector2) -> float:
	var best := 0
	var best_d := 1.0e18
	for i in points.size():
		var d := points[i].distance_squared_to(p)
		if d < best_d:
			best_d = d
			best = i
	return lengths[best] if not points.is_empty() else 0.0


## Berth beside a building rect on the side with the most river tiles: Vector3(x, heading
## yaw of a boat lying alongside, z) in tile space, `out` tiles away from the footprint.
## Returns NO_BERTH when no side touches the river.
static func berth(grid: BasinGrid, rect: Rect2i, front_rot: int, out: float) -> Vector3:
	var best_side := -1
	var best_count := 0
	for k: int in [0, 2, 1, 3]:
		var side := (posmod(front_rot, 4) + k) % 4
		var count := 0
		if side % 2 == 0:
			var y := rect.end.y if side == 0 else rect.position.y - 1
			for x in range(rect.position.x, rect.end.x):
				if BasinGrid.in_bounds(x, y) and grid.is_river(x, y):
					count += 1
		else:
			var x := rect.position.x - 1 if side == 1 else rect.end.x
			for y in range(rect.position.y, rect.end.y):
				if BasinGrid.in_bounds(x, y) and grid.is_river(x, y):
					count += 1
		if count > best_count:
			best_count = count
			best_side = side
	if best_side < 0:
		return NO_BERTH
	var c := Vector2(rect.position) + Vector2(rect.size) * 0.5
	match best_side:
		0: c.y = rect.end.y + out
		1: c.x = rect.position.x - out
		2: c.y = rect.position.y - out
		_: c.x = rect.end.x + out
	return Vector3(c.x, 0.0 if best_side % 2 == 0 else PI * 0.5, c.y)
