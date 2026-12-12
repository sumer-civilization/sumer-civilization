extends RefCounted
## Ray -> tile picking against the stepped heightfield of a BasinGrid. Pure static functions,
## no nodes, so it can be unit-tested headlessly (tests/test_picking.gd).

const BasinGrid := preload("res://scripts/sim/basin_grid.gd")
const WorldSpace := preload("res://scripts/world/world_space.gd")

const NO_TILE := Vector2i(-1, -1)


## World Y of the surface a pick ray lands on for a tile: the ground for land and canal tiles,
## the resting water surface for river tiles.
static func tile_top_y(grid: BasinGrid, x: int, y: int) -> float:
	var i := y * BasinGrid.SIZE + x
	if grid.river[i] != 0:
		return WorldSpace.water_y(BasinGrid.BASE_WATER_LEVEL)
	return WorldSpace.surface_y(grid.elevation[i])


## First tile whose top surface the ray passes below, walking tile by tile along the ray
## (2D DDA over XZ), so a cliff in front occludes lower tiles behind it. A ray that enters the
## slab through its side below the surface picks that border tile.
## Returns Vector2i(-1, -1) when the ray never reaches the terrain.
static func pick_tile_ray(grid: BasinGrid, origin: Vector3, dir: Vector3) -> Vector2i:
	var size := BasinGrid.SIZE
	var fsize := float(size)
	# Clip the ray to the slab's XZ extent.
	var t0 := 0.0
	var t1 := INF
	if absf(dir.x) < 1e-9:
		if origin.x < 0.0 or origin.x >= fsize:
			return NO_TILE
	else:
		var ta := -origin.x / dir.x
		var tb := (fsize - origin.x) / dir.x
		t0 = maxf(t0, minf(ta, tb))
		t1 = minf(t1, maxf(ta, tb))
	if absf(dir.z) < 1e-9:
		if origin.z < 0.0 or origin.z >= fsize:
			return NO_TILE
	else:
		var ta := -origin.z / dir.z
		var tb := (fsize - origin.z) / dir.z
		t0 = maxf(t0, minf(ta, tb))
		t1 = minf(t1, maxf(ta, tb))
	if t0 > t1:
		return NO_TILE

	var start := origin + dir * t0
	var x := clampi(floori(start.x), 0, size - 1)
	var y := clampi(floori(start.z), 0, size - 1)
	var step_x := 1 if dir.x > 0.0 else -1
	var step_y := 1 if dir.z > 0.0 else -1
	var t_delta_x := INF
	var t_delta_y := INF
	var t_max_x := INF
	var t_max_y := INF
	if absf(dir.x) >= 1e-9:
		t_delta_x = absf(1.0 / dir.x)
		t_max_x = ((x + (1 if dir.x > 0.0 else 0)) - origin.x) / dir.x
	if absf(dir.z) >= 1e-9:
		t_delta_y = absf(1.0 / dir.z)
		t_max_y = ((y + (1 if dir.z > 0.0 else 0)) - origin.z) / dir.z

	var t := t0
	while true:
		var t_exit := minf(minf(t_max_x, t_max_y), t1)
		var y_in := origin.y + dir.y * t
		var y_out := y_in
		if dir.y != 0.0:
			y_out = origin.y + dir.y * t_exit
		if minf(y_in, y_out) <= tile_top_y(grid, x, y):
			return Vector2i(x, y)
		if t_exit >= t1:
			break
		if t_max_x < t_max_y:
			x += step_x
			t = t_max_x
			t_max_x += t_delta_x
		else:
			y += step_y
			t = t_max_y
			t_max_y += t_delta_y
		if x < 0 or y < 0 or x >= size or y >= size:
			break
	return NO_TILE


## World-space point where the ray meets the picked tile's top plane (clamped into the tile),
## or Vector3.INF when nothing is hit. Handy for placing effects under the mouse.
static func pick_point_ray(grid: BasinGrid, origin: Vector3, dir: Vector3) -> Vector3:
	var tile := pick_tile_ray(grid, origin, dir)
	if tile == NO_TILE:
		return Vector3.INF
	var top := tile_top_y(grid, tile.x, tile.y)
	var p := Vector3(tile.x + 0.5, top, tile.y + 0.5)
	if absf(dir.y) > 1e-9:
		var hit := origin + dir * ((top - origin.y) / dir.y)
		p.x = clampf(hit.x, tile.x, tile.x + 1.0)
		p.z = clampf(hit.z, tile.y, tile.y + 1.0)
	return p
