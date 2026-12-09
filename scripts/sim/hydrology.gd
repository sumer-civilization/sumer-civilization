extends RefCounted
## Canal hydrology and soil salinity on a BasinGrid. Static, pure functions.
## PLACEHOLDER implementation: flood-fill from the river through canals, no elevation rules.

const BasinGrid := preload("res://scripts/sim/basin_grid.gd")

const NEIGHBORS: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]


## Recomputes grid.water_flow and grid.moisture from the river through open canals.
## Does not emit grid.changed (callers do).
## River tiles carry clamp(100 * river_level + flow_add, 0, 100).
static func recompute(grid: BasinGrid, river_level: float = 1.0, _max_canal_elevation: int = 2, flow_add: float = 0.0) -> void:
	var size := BasinGrid.SIZE
	var source := clampi(int(round(100.0 * river_level + flow_add)), 0, 100)
	var queue: Array[int] = []
	for i in BasinGrid.TILE_COUNT:
		grid.water_flow[i] = source if grid.river[i] != 0 else 0
		grid.moisture[i] = grid.water_flow[i]
		if grid.river[i] != 0:
			queue.append(i)
	var head := 0
	while head < queue.size():
		var i := queue[head]
		head += 1
		var x := i % size
		var y := i / size
		for n in NEIGHBORS:
			var nx := x + n.x
			var ny := y + n.y
			if not BasinGrid.in_bounds(nx, ny):
				continue
			var ni := BasinGrid.idx(nx, ny)
			var c := grid.canal[ni]
			if c == BasinGrid.Canal.NONE or c == BasinGrid.Canal.SLUICE_CLOSED or grid.water_flow[ni] != 0:
				continue
			grid.water_flow[ni] = maxi(1, grid.water_flow[i] - 2)
			grid.moisture[ni] = grid.water_flow[ni]
			queue.append(ni)
	# Irrigation reach: land within 2 tiles of flowing water.
	for y in size:
		for x in size:
			var i := BasinGrid.idx(x, y)
			if grid.water_flow[i] != 0 or grid.river[i] != 0 or grid.canal[i] != 0:
				continue
			var best := 0
			for dy in range(-2, 3):
				for dx in range(-2, 3):
					if not BasinGrid.in_bounds(x + dx, y + dy):
						continue
					var f := grid.water_flow[BasinGrid.idx(x + dx, y + dy)]
					var dist := maxi(absi(dx), absi(dy))
					best = maxi(best, f if dist <= 1 else int(f * 0.6))
			grid.moisture[i] = best


## { "ok": bool, "reason": String }
static func can_dig_canal(grid: BasinGrid, x: int, y: int, _max_canal_elevation: int = 2) -> Dictionary:
	if not BasinGrid.in_bounds(x, y):
		return {"ok": false, "reason": "Outside the basin."}
	if grid.is_channel(x, y):
		return {"ok": false, "reason": "Already water."}
	if grid.building_at(x, y) != 0:
		return {"ok": false, "reason": "Tile is occupied."}
	return {"ok": true, "reason": ""}


## Barley yield factor of one farm tile (GDD 3.3), excluding base yield and farming mode:
## (0.4 + 0.6 * F / 100) * (1 - 0.65 * S^1.5)
static func yield_factor(flow: float, salinity: float) -> float:
	return (0.4 + 0.6 * clampf(flow, 0.0, 100.0) / 100.0) * (1.0 - 0.65 * pow(clampf(salinity, 0.0, 1.0), 1.5))


## Advances soil salinity by `dt_years` (per-mode yearly rates, scaled by `rate_mult`).
static func advance_salinity(grid: BasinGrid, dt_years: float, rate_mult: float = 1.0) -> void:
	for i in BasinGrid.TILE_COUNT:
		var delta := 0.0
		match grid.farm_mode[i]:
			BasinGrid.FarmMode.INTENSIVE:
				delta = 0.025 * rate_mult
			BasinGrid.FarmMode.BALANCED:
				delta = 0.010 * rate_mult
			BasinGrid.FarmMode.FALLOW:
				delta = -0.080
		if delta != 0.0:
			grid.salinity[i] = clampf(grid.salinity[i] + delta * dt_years, 0.0, 1.0)


## Seasonal multiplier on Euphrates flow for a day of the 360-day year (spring flood, autumn low).
static func seasonal_river_level(_day_of_year: int) -> float:
	return 1.0
