extends "res://tests/test_case.gd"
## Ray -> tile picking on the stepped terrain (scripts/world/terrain_picking.gd).

const BasinGrid := preload("res://scripts/sim/basin_grid.gd")
const WorldSpace := preload("res://scripts/world/world_space.gd")
const TerrainPicking := preload("res://scripts/world/terrain_picking.gd")
const BasinView := preload("res://scripts/world/basin_view.gd")

const NONE := Vector2i(-1, -1)

var grid: BasinGrid


## Flat elevation-0 map with a 4 x 4 plateau of elevation 3 at tiles (20..23, 20..23), a
## single elevation-5 tower at (40, 40) and a river column at x = 10.
func before_each() -> void:
	grid = BasinGrid.new()
	for y in range(20, 24):
		for x in range(20, 24):
			grid.elevation[BasinGrid.idx(x, y)] = 3
	grid.elevation[BasinGrid.idx(40, 40)] = 5
	for y in BasinGrid.SIZE:
		grid.river[BasinGrid.idx(10, y)] = 1


func _pick(origin: Vector3, target: Vector3) -> Vector2i:
	return TerrainPicking.pick_tile_ray(grid, origin, (target - origin).normalized())


func test_straight_down_hits_tile_under_origin() -> void:
	check_eq(TerrainPicking.pick_tile_ray(grid, Vector3(5.5, 30.0, 7.5), Vector3.DOWN), Vector2i(5, 7))
	check_eq(TerrainPicking.pick_tile_ray(grid, Vector3(21.2, 30.0, 22.9), Vector3.DOWN), Vector2i(21, 22))
	check_eq(TerrainPicking.pick_tile_ray(grid, Vector3(0.01, 30.0, 63.99), Vector3.DOWN), Vector2i(0, 63))


func test_oblique_ray_hits_ground_tile() -> void:
	# Aim at the centre of the top of flat tiles from a typical camera position.
	for tile: Vector2i in [Vector2i(30, 30), Vector2i(2, 50), Vector2i(60, 5), Vector2i(33, 12)]:
		var target := WorldSpace.tile_center(tile.x, tile.y, 0.0)
		check_eq(_pick(target + Vector3(26.0, 30.0, 26.0), target), tile, "tile %s" % tile)
		check_eq(_pick(target + Vector3(-40.0, 22.0, 9.0), target), tile, "tile %s from the west" % tile)


func test_plateau_top_is_picked_at_its_own_height() -> void:
	var target := WorldSpace.tile_center(22, 21, 3.0)
	check_eq(_pick(target + Vector3(20.0, 25.0, 20.0), target), Vector2i(22, 21))
	# The same screen ray extended to the ground plane would land on another tile.
	var origin := target + Vector3(20.0, 25.0, 20.0)
	var dir := (target - origin).normalized()
	var ground_hit := origin + dir * (-origin.y / dir.y)
	check(WorldSpace.world_to_tile(ground_hit) != Vector2i(22, 21), "plane picking would be wrong here")


func test_cliff_occludes_tiles_behind_it() -> void:
	# Low ray from the south-east aimed at the ground just behind (north-west of) the
	# plateau: it must stop at the plateau's cliff instead.
	var behind := Vector3(19.5, 0.0, 19.5)
	var origin := behind + Vector3(30.0, 6.0, 30.0)
	var hit := _pick(origin, behind)
	check(hit.x >= 20 and hit.x <= 23 and hit.y >= 20 and hit.y <= 23, "expected a plateau tile, got %s" % hit)
	check_eq(hit, Vector2i(23, 23), "the first plateau tile along the ray")
	# A steep ray clears the cliff and reaches the tile behind.
	check_eq(_pick(behind + Vector3(3.0, 40.0, 3.0), behind), Vector2i(19, 19))


func test_tower_side_picks_tower() -> void:
	# Aim at the middle of the tower's south face from the south.
	var face := Vector3(40.5, 1.2, 41.0)
	check_eq(_pick(face + Vector3(0.0, 4.0, 12.0), face), Vector2i(40, 40))
	# Just above the tower top the ray passes over and lands behind it.
	var over := Vector3(40.5, 3.0, 41.0)
	var hit := _pick(over + Vector3(0.0, 4.0, 12.0), over)
	check(hit != Vector2i(40, 40) and hit.x == 40 and hit.y < 40, "expected a tile north of the tower, got %s" % hit)


func test_river_tile_picks_at_water_surface() -> void:
	check_near(TerrainPicking.tile_top_y(grid, 10, 30), WorldSpace.water_y(BasinGrid.BASE_WATER_LEVEL))
	check_near(TerrainPicking.tile_top_y(grid, 22, 22), 1.5)
	var target := Vector3(10.5, WorldSpace.water_y(BasinGrid.BASE_WATER_LEVEL), 30.5)
	check_eq(_pick(target + Vector3(26.0, 30.0, 26.0), target), Vector2i(10, 30))
	# A grazing ray from the east crosses the bank tile (11, 30) above ground, then dips
	# below the water surface inside the river tile.
	check_eq(_pick(Vector3(13.0, 0.3, 30.5), Vector3(10.2, -0.12, 30.5)), Vector2i(10, 30))


func test_misses() -> void:
	# Pointing away from the map, upwards, or past its corner.
	check_eq(TerrainPicking.pick_tile_ray(grid, Vector3(32.0, 20.0, 32.0), Vector3.UP), NONE)
	check_eq(TerrainPicking.pick_tile_ray(grid, Vector3(-10.0, 20.0, 32.0), Vector3(-1.0, -1.0, 0.0).normalized()), NONE)
	check_eq(TerrainPicking.pick_tile_ray(grid, Vector3(80.0, 20.0, 80.0), Vector3.DOWN), NONE)
	check_eq(TerrainPicking.pick_tile_ray(grid, Vector3(70.0, 30.0, -5.0), Vector3(1.0, -1.0, -1.0).normalized()), NONE)
	# Horizontal ray above everything.
	check_eq(TerrainPicking.pick_tile_ray(grid, Vector3(-5.0, 4.0, 32.5), Vector3.RIGHT), NONE)
	# Ray that crosses the map's airspace but only reaches ground level outside it.
	check_eq(_pick(Vector3(60.0, 10.0, 32.5), Vector3(70.0, 0.0, 32.5)), NONE)


func test_ray_from_outside_enters_through_the_edge() -> void:
	# Camera outside the slab looking in: first tile is on the border, hit is further in.
	var target := WorldSpace.tile_center(3, 32, 0.0)
	check_eq(_pick(Vector3(-20.0, 15.0, 32.5), target), Vector2i(3, 32))
	# Hitting the slab's side wall below the surface picks the border tile.
	check_eq(_pick(Vector3(-10.0, 1.0, 32.5), Vector3(0.0, -1.0, 32.5)), Vector2i(0, 32))
	# Horizontal ray at plateau height from outside runs into the plateau.
	check_eq(TerrainPicking.pick_tile_ray(grid, Vector3(-5.0, 1.0, 21.5), Vector3.RIGHT), Vector2i(20, 21))


func test_axis_aligned_and_diagonal_rays() -> void:
	# Exactly along tile boundaries / diagonals must not skip or crash.
	var hit := TerrainPicking.pick_tile_ray(grid, Vector3(30.0, 5.0, 30.0), Vector3(-1.0, -1.0, -1.0).normalized())
	check(hit.x >= 23 and hit.x <= 25 and hit.x == hit.y or hit == Vector2i(24, 25) or hit == Vector2i(25, 24), "diagonal hit %s" % hit)
	check_eq(TerrainPicking.pick_tile_ray(grid, Vector3(50.5, 2.0, 50.5), Vector3(0.0, -1.0, -1.0).normalized()), Vector2i(50, 48))


func test_pick_point_lies_on_the_picked_tile() -> void:
	var target := Vector3(22.3, 1.5, 21.7)
	var origin := target + Vector3(20.0, 25.0, 20.0)
	var point := TerrainPicking.pick_point_ray(grid, origin, (target - origin).normalized())
	check(point.distance_to(target) < 0.001, "hit point %s" % point)
	check_eq(TerrainPicking.pick_point_ray(grid, Vector3(32.0, 20.0, 32.0), Vector3.UP), Vector3.INF)


func test_basin_view_wrapper_matches() -> void:
	var target := WorldSpace.tile_center(22, 21, 3.0)
	var origin := target + Vector3(20.0, 25.0, 20.0)
	var dir := (target - origin).normalized()
	check_eq(BasinView.pick_tile_ray(grid, origin, dir), TerrainPicking.pick_tile_ray(grid, origin, dir))
