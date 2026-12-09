extends RefCounted
## Fills a BasinGrid with terrain for a named starting map.
## PLACEHOLDER implementation: a straight diagonal river and distance-based elevation.

const BasinGrid := preload("res://scripts/sim/basin_grid.gd")

const MAP_IDS: Array[StringName] = [&"bend_of_uruk", &"marshes_of_eridu", &"twin_forks_of_kish"]


## Writes elevation / river into `grid` (all other layers reset to zero). Deterministic for
## a given (map_id, seed_value).
static func generate(grid: BasinGrid, _map_id: StringName = &"bend_of_uruk", _seed_value: int = 0) -> void:
	for y in BasinGrid.SIZE:
		for x in BasinGrid.SIZE:
			var i := BasinGrid.idx(x, y)
			var d := absi(x - y)  # distance from the NW -> SE diagonal
			grid.river[i] = 1 if d <= 1 else 0
			grid.elevation[i] = 0 if d <= 1 else clampi((d - 2) / 6, 0, BasinGrid.MAX_ELEVATION)
			grid.canal[i] = 0
			grid.water_flow[i] = 0
			grid.moisture[i] = 0
			grid.salinity[i] = 0.0
			grid.farm_mode[i] = 0
			grid.building[i] = 0
	grid.flood_level = BasinGrid.BASE_WATER_LEVEL


## Suggested tile for the camera to look at / the first settlement, for the generated map.
static func start_tile(_grid: BasinGrid) -> Vector2i:
	return Vector2i(36, 28)
