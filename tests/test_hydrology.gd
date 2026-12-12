extends "res://tests/test_case.gd"
## Hydrology on small hand-made grids (independent of the map generator and of GameSim).
## Standard layout from `_basin()`: the river fills columns x = 0..2 over the full height at
## elevation 0, everything east of it is flat land at elevation 2.

const BasinGrid := preload("res://scripts/sim/basin_grid.gd")
const Hydrology := preload("res://scripts/sim/hydrology.gd")

const CANAL := BasinGrid.Canal.CANAL
const SLUICE_OPEN := BasinGrid.Canal.SLUICE_OPEN
const SLUICE_CLOSED := BasinGrid.Canal.SLUICE_CLOSED


func _blank(land_elevation: int = 2) -> BasinGrid:
	var g := BasinGrid.new()
	g.elevation.fill(land_elevation)
	g.river.fill(0)
	g.canal.fill(0)
	g.water_flow.fill(0)
	g.moisture.fill(0)
	g.salinity.fill(0.0)
	g.farm_mode.fill(0)
	g.building.fill(0)
	return g


func _basin(land_elevation: int = 2) -> BasinGrid:
	var g := _blank(land_elevation)
	for y in BasinGrid.SIZE:
		for x in 3:
			g.river[BasinGrid.idx(x, y)] = 1
			g.elevation[BasinGrid.idx(x, y)] = 0
	return g


func _dig(g: BasinGrid, x: int, y: int, kind: int = CANAL) -> void:
	g.canal[BasinGrid.idx(x, y)] = kind


## Canal along row `y` from x0 to x1 inclusive.
func _dig_row(g: BasinGrid, y: int, x0: int, x1: int) -> void:
	for x in range(x0, x1 + 1):
		_dig(g, x, y)


func _dig_col(g: BasinGrid, x: int, y0: int, y1: int) -> void:
	for y in range(y0, y1 + 1):
		_dig(g, x, y)


func _flow(g: BasinGrid, x: int, y: int) -> int:
	return g.water_flow[BasinGrid.idx(x, y)]


func _moist(g: BasinGrid, x: int, y: int) -> int:
	return g.moisture[BasinGrid.idx(x, y)]


func _set_elev(g: BasinGrid, rect: Rect2i, e: int) -> void:
	for y in range(rect.position.y, rect.end.y):
		for x in range(rect.position.x, rect.end.x):
			g.elevation[BasinGrid.idx(x, y)] = e


# --- river and canals ------------------------------------------------------------------------

func test_river_source_flow() -> void:
	var g := _basin()
	Hydrology.recompute(g)
	check_eq(_flow(g, 1, 30), 100, "default river flow")
	check_eq(_moist(g, 1, 30), 100, "river moisture equals its flow")
	check_eq(_flow(g, 10, 30), 0, "land carries no flow")
	Hydrology.recompute(g, 0.7)
	check_eq(_flow(g, 0, 0), 70, "drought level")
	Hydrology.recompute(g, 0.7, 2, 25.0)
	check_eq(_flow(g, 2, 63), 95, "flat bonus")
	Hydrology.recompute(g, 1.25, 2, 25.0)
	check_eq(_flow(g, 1, 1), 100, "clamped high")
	Hydrology.recompute(g, 0.1, 2, -40.0)
	check_eq(_flow(g, 1, 1), 0, "clamped low")
	Hydrology.recompute(g, 0.666)
	check_eq(_flow(g, 1, 1), 67, "rounded")
	check_eq(Hydrology.river_source_flow(0.666, 0.0), 67)


func test_connected_canal_gets_flow_disconnected_does_not() -> void:
	var g := _basin()
	_dig_row(g, 10, 3, 12)    # touches the river at x = 3
	_dig_row(g, 20, 5, 12)    # starts two tiles away from the bank
	Hydrology.recompute(g)
	check(_flow(g, 3, 10) > 0, "intake is wet")
	check(_flow(g, 12, 10) > 0, "end of the connected canal is wet")
	check_eq(_moist(g, 12, 10), _flow(g, 12, 10), "canal moisture equals its flow")
	check_eq(_flow(g, 5, 20), 0, "disconnected canal is dry")
	check_eq(_flow(g, 12, 20), 0, "disconnected canal is dry at its end")
	check_eq(_moist(g, 8, 20), 0, "dry canal has no moisture")
	check_eq(_moist(g, 8, 21), 0, "land beside a dry canal gets nothing")
	check(Hydrology.is_wet(g, 3, 10) and Hydrology.is_wet(g, 1, 10), "is_wet: canal and river")
	check(not Hydrology.is_wet(g, 5, 20) and not Hydrology.is_wet(g, 8, 11), "is_wet: dry canal, land")
	check_eq(Hydrology.wet_canal_count(g), 10)
	check_eq(Hydrology.canal_count(g), 18)
	# Closing the gap connects it.
	_dig_row(g, 20, 3, 4)
	Hydrology.recompute(g)
	check_eq(_flow(g, 12, 20), _flow(g, 12, 10), "now identical to the first canal")
	# Filling the intake dries it again (no stale values).
	_dig(g, 3, 20, BasinGrid.Canal.NONE)
	Hydrology.recompute(g)
	check_eq(_flow(g, 12, 20), 0, "dry again after the intake is filled in")
	check_eq(_flow(g, 3, 20), 0, "filled tile carries nothing")


func test_diagonal_contact_does_not_connect() -> void:
	var g := _basin()
	_dig(g, 3, 10)
	_dig(g, 4, 11)  # only touches (3,10) diagonally
	Hydrology.recompute(g)
	check(_flow(g, 3, 10) > 0)
	check_eq(_flow(g, 4, 11), 0, "water moves through edges, not corners")


func test_closed_sluice_blocks_and_reopening_restores() -> void:
	var g := _basin()
	_dig_row(g, 10, 3, 20)
	Hydrology.recompute(g)
	var plain := g.water_flow.duplicate()
	_dig(g, 8, 10, SLUICE_OPEN)
	Hydrology.recompute(g)
	check_eq(g.water_flow, plain, "an open sluice behaves exactly like a canal tile")
	_dig(g, 8, 10, SLUICE_CLOSED)
	Hydrology.recompute(g)
	check_eq(_flow(g, 7, 10), plain[BasinGrid.idx(7, 10)], "upstream of the gate is unaffected")
	check_eq(_flow(g, 8, 10), 0, "closed gate is dry")
	check_eq(_moist(g, 8, 10), 0, "closed gate shows no moisture")
	for x in range(9, 21):
		check_eq(_flow(g, x, 10), 0, "downstream dry at x=%d" % x)
	check_eq(_moist(g, 15, 11), 0, "fields downstream lose their water")
	check(_moist(g, 6, 11) > 0, "fields upstream keep it")
	check_eq(Hydrology.wet_canal_count(g), 5)
	_dig(g, 8, 10, SLUICE_OPEN)
	Hydrology.recompute(g)
	check_eq(g.water_flow, plain, "reopening restores every flow")
	check(_moist(g, 15, 11) > 0, "and the irrigation")


func test_closed_sluice_at_the_intake() -> void:
	var g := _basin()
	_dig_row(g, 10, 3, 9)
	_dig(g, 3, 10, SLUICE_CLOSED)
	Hydrology.recompute(g)
	check_eq(Hydrology.wet_canal_count(g), 0, "a closed head gate keeps the whole canal dry")
	_dig(g, 3, 10, SLUICE_OPEN)
	Hydrology.recompute(g)
	check_eq(Hydrology.wet_canal_count(g), 7)


func test_water_does_not_climb_from_the_river() -> void:
	var g := _basin(3)   # high bank: all land at elevation 3
	_dig_row(g, 10, 3, 10)
	Hydrology.recompute(g, 1.0, 2)
	for x in range(3, 11):
		check_eq(_flow(g, x, 10), 0, "elevation-3 canal stays dry with max 2 (x=%d)" % x)
	check_eq(_moist(g, 5, 11), 0)
	Hydrology.recompute(g, 1.0, 3)
	for x in range(3, 11):
		check(_flow(g, x, 10) > 0, "water lifts reach elevation 3 (x=%d)" % x)
	check(_moist(g, 5, 11) > 0)


func test_water_does_not_climb_along_a_canal() -> void:
	var g := _basin()
	_set_elev(g, Rect2i(8, 0, 4, 64), 1)    # a dip at x = 8..11
	_set_elev(g, Rect2i(16, 0, 48, 64), 3)  # a step up from x = 16
	_dig_row(g, 10, 3, 20)
	Hydrology.recompute(g, 1.0, 2)
	check(_flow(g, 7, 10) > 0, "elevation 2 before the dip")
	check(_flow(g, 8, 10) > 0 and _flow(g, 11, 10) > 0, "water runs down into the dip")
	check_eq(_flow(g, 12, 10), 0, "but not back up to elevation 2")
	check_eq(_flow(g, 15, 10), 0)
	# Even with lifts at the river the dip is a trap: a canal's head is its own elevation.
	Hydrology.recompute(g, 1.0, 5)
	check_eq(_flow(g, 12, 10), 0, "lifts at the river do not help past a dip")
	# A level bypass around the dip carries the water on, but never up the step at x = 16.
	g = _basin()
	_set_elev(g, Rect2i(8, 10, 4, 1), 1)
	_set_elev(g, Rect2i(16, 0, 48, 64), 3)
	_dig_row(g, 10, 3, 20)
	_dig_col(g, 7, 6, 9)
	_dig_row(g, 6, 8, 12)
	_dig_col(g, 12, 7, 9)
	Hydrology.recompute(g, 1.0, 2)
	check(_flow(g, 12, 10) > 0, "bypass feeds the far side of the dip")
	check_eq(_flow(g, 12, 10), Hydrology.flow_at_distance(100, 5 + 4 + 5 + 4), "along the bypass length")
	check(_flow(g, 15, 10) > 0)
	check_eq(_flow(g, 16, 10), 0, "the elevation-3 step stays dry")
	Hydrology.recompute(g, 1.0, 3)
	check_eq(_flow(g, 16, 10), 0, "still dry: the feeding canal sits at elevation 2")


func test_flow_decays_monotonically() -> void:
	var g := _basin()
	_dig_row(g, 10, 3, 62)
	Hydrology.recompute(g)
	check_eq(_flow(g, 3, 10), 99, "intake")
	var previous := 100
	for x in range(3, 63):
		var f := _flow(g, x, 10)
		check(f < previous or (f == Hydrology.MIN_WET_FLOW and previous == Hydrology.MIN_WET_FLOW), "strictly decreasing at x=%d" % x)
		check_eq(f, Hydrology.flow_at_distance(100, x - 2), "matches flow_at_distance at x=%d" % x)
		check(f >= 1, "wet tiles never drop to 0")
		previous = f
	var thirtieth := _flow(g, 32, 10)
	check_eq(thirtieth, 55, "30th canal tile")
	check(thirtieth >= 40, "a 30-tile canal is still clearly useful")
	check(_flow(g, 62, 10) < thirtieth / 2, "a 60-tile canal is much weaker")
	check_eq(Hydrology.flow_at_distance(100, 0), 100)
	check_eq(Hydrology.flow_at_distance(100, 500), 1, "floor of 1 on wet tiles")
	check_eq(Hydrology.flow_at_distance(0, 3), 0, "dry river, dry canal")


func test_best_route_wins() -> void:
	var g := _basin()
	# A long detour and a direct intake meet at (10, 10): the tile takes the stronger flow.
	_dig_row(g, 30, 3, 10)
	_dig_col(g, 10, 10, 29)
	Hydrology.recompute(g)
	check_eq(_flow(g, 10, 10), Hydrology.flow_at_distance(100, 8 + 20))
	_dig_row(g, 10, 3, 9)
	Hydrology.recompute(g)
	check_eq(_flow(g, 10, 10), Hydrology.flow_at_distance(100, 8), "direct route replaces the detour")
	check_eq(_flow(g, 10, 20), Hydrology.flow_at_distance(100, 18), "midway tile is fed from the nearer end")
	check_eq(_flow(g, 10, 21), Hydrology.flow_at_distance(100, 17))


func test_drought_lowers_flows() -> void:
	var g := _basin()
	_dig_row(g, 10, 3, 40)
	_dig_col(g, 20, 11, 30)
	Hydrology.recompute(g, 1.0)
	var normal_flow := g.water_flow.duplicate()
	var normal_moisture := g.moisture.duplicate()
	Hydrology.recompute(g, 0.7)
	check_eq(_flow(g, 1, 5), 70)
	var lower := 0
	for i in BasinGrid.TILE_COUNT:
		if normal_flow[i] > 0:
			check(g.water_flow[i] < normal_flow[i], "flow drops at tile %d" % i)
			check(g.water_flow[i] >= 1, "but the canal is still wet")
		if normal_moisture[i] > 0 and g.moisture[i] < normal_moisture[i]:
			lower += 1
		check(g.moisture[i] <= normal_moisture[i], "moisture never rises in a drought")
	check(lower > 300, "irrigation weakens broadly")
	check_eq(_flow(g, 32, 10), 25, "30th tile in a drought")
	Hydrology.recompute(g, 0.0)
	check_eq(Hydrology.wet_canal_count(g), 0, "a dry river feeds nothing")
	check_eq(_moist(g, 10, 11), 0)


# --- moisture --------------------------------------------------------------------------------

func test_moisture_falloff_from_a_single_canal_tile() -> void:
	var g := _basin()
	_dig(g, 3, 30)
	Hydrology.recompute(g)
	var f := _flow(g, 3, 30)
	check_eq(f, 99)
	check_eq(_moist(g, 4, 30), 99, "adjacent: full strength")
	check_eq(_moist(g, 4, 31), 99, "diagonal counts as adjacent")
	check_eq(_moist(g, 5, 30), 59, "distance 2: 60 %")
	check_eq(_moist(g, 5, 32), 59, "distance 2 corner")
	check_eq(_moist(g, 6, 30), 30, "distance 3: 30 %")
	check_eq(_moist(g, 6, 33), 30, "distance 3 corner")
	check_eq(_moist(g, 7, 30), 0, "distance 4: nothing")
	check_eq(_moist(g, 4, 34), 0)
	check_near(Hydrology.moisture_falloff(1), 1.0)
	check_near(Hydrology.moisture_falloff(2), 0.6)
	check_near(Hydrology.moisture_falloff(3), 0.3)
	check_near(Hydrology.moisture_falloff(4), 0.0)
	# The river itself does not water elevation-2 land.
	check_eq(_moist(g, 3, 10), 0, "elevation-2 bank far from the canal stays dry")


func test_moisture_takes_the_maximum_over_sources() -> void:
	var g := _basin()
	_dig_row(g, 30, 3, 30)
	Hydrology.recompute(g)
	# Beside a canal the strongest water tile within reach is the upstream diagonal neighbour.
	check_eq(_moist(g, 20, 31), _flow(g, 19, 30))
	check_eq(_moist(g, 20, 32), maxi(_moist(g, 20, 32), (_flow(g, 18, 30) * 60 + 50) / 100))
	check(_moist(g, 20, 31) > _moist(g, 20, 32) and _moist(g, 20, 32) > _moist(g, 20, 33), "falls off across the field")
	check_eq(_moist(g, 20, 34), 0)
	check(_moist(g, 10, 29) > _moist(g, 25, 29), "weaker further down the canal")
	# Two canals: the tile between them takes the better of the two.
	_dig_row(g, 34, 3, 30)
	Hydrology.recompute(g)
	check_eq(_moist(g, 20, 32), (_flow(g, 18, 30) * 60 + 50) / 100, "midway between two canals")


func test_irrigation_only_runs_downhill_or_level() -> void:
	var g := _basin()
	_set_elev(g, Rect2i(3, 20, 61, 1), 1)    # a trench at elevation 1 along row 20
	_set_elev(g, Rect2i(3, 21, 61, 6), 1)    # low ground south of it
	_set_elev(g, Rect2i(3, 24, 61, 3), 0)
	_dig_row(g, 20, 3, 30)
	Hydrology.recompute(g)
	check(_flow(g, 15, 20) > 0)
	check_eq(_moist(g, 15, 19), 0, "elevation-2 land above an elevation-1 canal stays dry")
	check_eq(_moist(g, 15, 18), 0)
	check(_moist(g, 15, 21) > 0, "level land is irrigated")
	check(_moist(g, 15, 22) > 0)
	check(_moist(g, 15, 23) > 0)
	# A canal on the terrace waters the terrace and everything below it.
	g = _basin()
	_set_elev(g, Rect2i(3, 21, 61, 43), 0)
	_set_elev(g, Rect2i(3, 0, 61, 20), 3)
	_dig_row(g, 20, 3, 30)
	Hydrology.recompute(g)
	check_eq(_moist(g, 15, 19), 0, "higher ground beside the canal stays dry")
	check(_moist(g, 15, 21) > 0, "lower ground is irrigated")


func test_river_irrigates_only_its_low_banks() -> void:
	var g := _basin()
	_set_elev(g, Rect2i(3, 0, 8, 20), 1)
	_set_elev(g, Rect2i(3, 0, 8, 10), 0)
	Hydrology.recompute(g)
	check_eq(_moist(g, 3, 5), 100, "marsh on the bank")
	check_eq(_moist(g, 4, 5), 60)
	check_eq(_moist(g, 5, 5), 30)
	check_eq(_moist(g, 6, 5), 0, "out of reach")
	check_eq(_moist(g, 3, 15), 100, "elevation 1 bank")
	check_eq(_moist(g, 5, 15), 30)
	check_eq(_moist(g, 3, 40), 0, "elevation 2 bank needs a canal")
	Hydrology.recompute(g, 0.8)
	check_eq(_moist(g, 3, 5), 80)
	check_eq(_moist(g, 4, 5), 48)
	check_eq(_moist(g, 5, 5), 24)


func test_submerged_tiles_are_saturated() -> void:
	var g := _basin()
	_set_elev(g, Rect2i(3, 0, 20, 64), 0)
	_set_elev(g, Rect2i(23, 0, 10, 64), 1)
	_dig_row(g, 10, 3, 40)
	g.flood_level = 0.5
	Hydrology.recompute(g)
	check_eq(_moist(g, 20, 40), 100, "flooded marsh")
	check_eq(_moist(g, 10, 10), 100, "flooded canal")
	check_eq(_moist(g, 1, 1), 100, "the river in flood")
	check_eq(_moist(g, 30, 40), 0, "elevation 1 is above a 0.5 flood")
	g.flood_level = 1.5
	Hydrology.recompute(g)
	check_eq(_moist(g, 30, 40), 100)
	check_eq(_moist(g, 50, 40), 0, "elevation 2 is above a 1.5 flood")
	g.flood_level = BasinGrid.BASE_WATER_LEVEL
	Hydrology.recompute(g)
	check_eq(_moist(g, 20, 40), 0, "back to normal once the water recedes")


## Independent, slow reference for the whole model, compared tile by tile on random networks.
func test_matches_reference_on_random_networks() -> void:
	var rng := RandomNumberGenerator.new()
	for round_index in 6:
		rng.seed = 1000 + round_index
		var g := _blank(2)
		# Blocky terraces 0..3.
		for by in 8:
			for bx in 8:
				_set_elev(g, Rect2i(bx * 8, by * 8, 8, 8), rng.randi_range(0, 3) if rng.randf() < 0.6 else 2)
		# An L-shaped river touching three edges.
		for y in BasinGrid.SIZE:
			for x in range(30, 33):
				g.river[BasinGrid.idx(x, y)] = 1
		for x in range(0, 31):
			for y in range(40, 42):
				g.river[BasinGrid.idx(x, y)] = 1
		for i in BasinGrid.TILE_COUNT:
			if g.river[i] != 0:
				g.elevation[i] = 0
		# Random canal walks starting on the banks, with a few gates.
		for walk in 45:
			var x := rng.randi_range(0, 63)
			var y := rng.randi_range(0, 63)
			if walk % 3 != 0:
				x = 29 if rng.randf() < 0.5 else 33
			for step in rng.randi_range(5, 45):
				if BasinGrid.in_bounds(x, y) and g.river[BasinGrid.idx(x, y)] == 0:
					var roll := rng.randf()
					_dig(g, x, y, SLUICE_CLOSED if roll < 0.02 else (SLUICE_OPEN if roll < 0.06 else CANAL))
				if rng.randf() < 0.7:
					x += 1 if rng.randf() < 0.5 else -1
				else:
					y += 1 if rng.randf() < 0.5 else -1
				x = clampi(x, 0, 63)
				y = clampi(y, 0, 63)
		var level := [1.0, 0.7, 1.2, 0.85, 1.0, 0.45][round_index] as float
		var max_elev := [2, 2, 3, 1, 5, 2][round_index] as int
		var add := [0.0, 10.0, 0.0, 0.0, -20.0, 0.0][round_index] as float
		if round_index == 4:
			g.flood_level = 0.5
		Hydrology.recompute(g, level, max_elev, add)
		var expected := _reference(g, level, max_elev, add)
		var flow_errors := 0
		var moisture_errors := 0
		for i in BasinGrid.TILE_COUNT:
			if g.water_flow[i] != expected[0][i]:
				flow_errors += 1
			if g.moisture[i] != expected[1][i]:
				moisture_errors += 1
		check_eq(flow_errors, 0, "round %d: water_flow mismatches" % round_index)
		check_eq(moisture_errors, 0, "round %d: moisture mismatches" % round_index)
		check(Hydrology.wet_canal_count(g) > 40, "round %d has a real network (%d wet)" % [round_index, Hydrology.wet_canal_count(g)])


## Returns [flow, moisture] computed the slow, obvious way.
func _reference(g: BasinGrid, river_level: float, max_elev: int, add: float) -> Array:
	var size := BasinGrid.SIZE
	var source := clampi(roundi(100.0 * river_level + add), 0, 100)
	var steps: Array[int] = []
	steps.resize(BasinGrid.TILE_COUNT)
	steps.fill(-1)
	var frontier: Array[Vector2i] = []
	if source > 0:
		for y in size:
			for x in size:
				if g.river[BasinGrid.idx(x, y)] != 0:
					steps[BasinGrid.idx(x, y)] = 0
					frontier.append(Vector2i(x, y))
	while not frontier.is_empty():
		var next: Array[Vector2i] = []
		for tile in frontier:
			var i := BasinGrid.idx(tile.x, tile.y)
			var head := max_elev if g.river[i] != 0 else int(g.elevation[i])
			for offset in [Vector2i.RIGHT, Vector2i.LEFT, Vector2i.DOWN, Vector2i.UP]:
				var n: Vector2i = tile + offset
				if not BasinGrid.in_bounds(n.x, n.y):
					continue
				var ni := BasinGrid.idx(n.x, n.y)
				if steps[ni] != -1 or g.river[ni] != 0:
					continue
				if g.canal[ni] == BasinGrid.Canal.NONE or g.canal[ni] == SLUICE_CLOSED:
					continue
				if int(g.elevation[ni]) > head:
					continue
				steps[ni] = steps[i] + 1
				next.append(n)
		frontier = next
	var flow := PackedByteArray()
	flow.resize(BasinGrid.TILE_COUNT)
	var moisture := PackedByteArray()
	moisture.resize(BasinGrid.TILE_COUNT)
	for i in BasinGrid.TILE_COUNT:
		flow[i] = 0
		if steps[i] == 0:
			flow[i] = source
		elif steps[i] > 0:
			flow[i] = maxi(1, source - int(floor(steps[i] * 1.5)))
	for y in size:
		for x in size:
			var i := BasinGrid.idx(x, y)
			var best := 0
			if g.river[i] != 0 or g.canal[i] != 0:
				best = flow[i]
			else:
				for dy in range(-3, 4):
					for dx in range(-3, 4):
						if not BasinGrid.in_bounds(x + dx, y + dy):
							continue
						var s := BasinGrid.idx(x + dx, y + dy)
						if flow[s] == 0:
							continue
						var limit := 1 if g.river[s] != 0 else int(g.elevation[s])
						if int(g.elevation[i]) > limit:
							continue
						var dist := maxi(absi(dx), absi(dy))
						var pct := 100 if dist <= 1 else (60 if dist == 2 else 30)
						best = maxi(best, (flow[s] * pct + 50) / 100)
			if g.flood_level > float(g.elevation[i]):
				best = 100
			moisture[i] = best
	return [flow, moisture]


func test_recompute_is_repeatable_and_grid_independent() -> void:
	var a := _basin()
	_dig_row(a, 10, 3, 30)
	var b := _blank()
	for x in BasinGrid.SIZE:
		b.river[BasinGrid.idx(x, 60)] = 1
		b.elevation[BasinGrid.idx(x, 60)] = 0
	_dig_col(b, 10, 40, 59)
	Hydrology.recompute(a)
	var first_flow := a.water_flow.duplicate()
	var first_moisture := a.moisture.duplicate()
	Hydrology.recompute(b)   # a different river in between must not leak into `a`
	check(_flow(b, 10, 59) == 99 and _flow(b, 10, 40) > 0, "second grid computed on its own river")
	check_eq(_flow(b, 1, 10), 0, "no river from the first grid")
	Hydrology.recompute(a)
	check_eq(a.water_flow, first_flow, "same result after another grid was processed")
	check_eq(a.moisture, first_moisture)
	check_eq(a.water_flow.size(), BasinGrid.TILE_COUNT)
	check_eq(a.moisture.size(), BasinGrid.TILE_COUNT)


func test_recompute_performance() -> void:
	# A dense late-game network: diagonal river with terrace banks, a comb of canals on both
	# sides (~700 canal tiles, far more than a real city digs).
	var g := _blank(2)
	for y in BasinGrid.SIZE:
		for x in BasinGrid.SIZE:
			if absi(x - y) <= 1:
				g.river[BasinGrid.idx(x, y)] = 1
				g.elevation[BasinGrid.idx(x, y)] = 0
	for k in range(4, 60, 5):
		for x in range(k + 2, mini(k + 34, 64)):
			_dig(g, x, k)
		for y in range(k + 2, mini(k + 34, 64)):
			_dig(g, k, y)
	Hydrology.recompute(g)   # warm up tables and the river memo
	var wet := Hydrology.wet_canal_count(g)
	check(wet > 500, "benchmark network is large (%d wet canal tiles)" % wet)
	var runs := 40
	var start := Time.get_ticks_usec()
	for i in runs:
		Hydrology.recompute(g, 0.9 + 0.005 * i, 2, 0.0)
	var per_call_ms := float(Time.get_ticks_usec() - start) / 1000.0 / runs
	# A light early-game network for comparison.
	var small := _basin()
	_dig_row(small, 10, 3, 30)
	_dig_col(small, 20, 11, 30)
	Hydrology.recompute(small)
	start = Time.get_ticks_usec()
	for i in runs:
		Hydrology.recompute(small, 1.0)
		Hydrology.recompute(g, 1.0)
	var alternating_ms := float(Time.get_ticks_usec() - start) / 1000.0 / (runs * 2)
	print("    hydrology recompute: %.3f ms per call with %d wet canal tiles (%.3f ms when alternating two grids)" % [per_call_ms, wet, alternating_ms])
	check(per_call_ms < 30.0, "recompute took %.2f ms" % per_call_ms)


# --- digging ---------------------------------------------------------------------------------

func test_can_dig_canal_reasons() -> void:
	var g := _basin()
	_set_elev(g, Rect2i(40, 0, 24, 64), 3)
	_set_elev(g, Rect2i(3, 50, 10, 10), 0)
	_dig(g, 5, 5)
	g.building[BasinGrid.idx(8, 8)] = 7
	var ok := Hydrology.can_dig_canal(g, 10, 10)
	check(ok["ok"], "free elevation-2 land")
	check_eq(ok["reason"], "")
	for bad in [Vector2i(-1, 5), Vector2i(5, -1), Vector2i(64, 5), Vector2i(5, 64)]:
		var out := Hydrology.can_dig_canal(g, bad.x, bad.y)
		check(not out["ok"] and String(out["reason"]).contains("Outside"), "out of bounds %s" % bad)
	var river := Hydrology.can_dig_canal(g, 1, 10)
	check(not river["ok"] and String(river["reason"]) != "", "river tile")
	var canal := Hydrology.can_dig_canal(g, 5, 5)
	check(not canal["ok"] and String(canal["reason"]).to_lower().contains("canal"), "existing canal")
	var occupied := Hydrology.can_dig_canal(g, 8, 8)
	check(not occupied["ok"] and String(occupied["reason"]).to_lower().contains("building"), "building")
	var high := Hydrology.can_dig_canal(g, 45, 10, 2)
	check(not high["ok"], "elevation 3 with max 2")
	check_eq(high["reason"], "Too high for canals. Research Shaduf Water Lifts.")
	check(Hydrology.can_dig_canal(g, 45, 10, 3)["ok"], "elevation 3 with lifts")
	check(Hydrology.can_dig_canal(g, 5, 55)["ok"], "dry marsh")
	g.flood_level = 0.5
	var flooded := Hydrology.can_dig_canal(g, 5, 55)
	check(not flooded["ok"] and String(flooded["reason"]).to_lower().contains("water"), "submerged ground")
	check(Hydrology.can_dig_canal(g, 10, 10)["ok"], "the terrace is above the flood")
	var reasons := {}
	for out in [river, canal, occupied, high, flooded, Hydrology.can_dig_canal(g, -1, 0)]:
		reasons[out["reason"]] = true
	check_eq(reasons.size(), 6, "every failure has its own message")


# --- yield and salinity ----------------------------------------------------------------------

func test_yield_factor() -> void:
	check_near(Hydrology.yield_factor(100.0, 0.0), 1.0)
	check_near(Hydrology.yield_factor(0.0, 0.0), 0.4)
	check_near(Hydrology.yield_factor(50.0, 0.0), 0.7)
	check_near(Hydrology.yield_factor(100.0, 1.0), 0.35)
	check_near(Hydrology.yield_factor(50.0, 0.25), 0.7 * (1.0 - 0.65 * 0.125))
	check_near(Hydrology.yield_factor(100.0, 0.5), 1.0 - 0.65 * pow(0.5, 1.5))
	check_near(Hydrology.yield_factor(250.0, -1.0), 1.0, 0.0001, "inputs are clamped")
	check_near(Hydrology.yield_factor(-20.0, 2.0), 0.4 * 0.35)
	check(Hydrology.yield_factor(80.0, 0.2) > Hydrology.yield_factor(80.0, 0.6), "salt hurts")
	check(Hydrology.yield_factor(80.0, 0.2) > Hydrology.yield_factor(40.0, 0.2), "water helps")


func _farm(g: BasinGrid, rect: Rect2i, mode: int) -> void:
	for y in range(rect.position.y, rect.end.y):
		for x in range(rect.position.x, rect.end.x):
			g.farm_mode[BasinGrid.idx(x, y)] = mode


func _sal(g: BasinGrid, x: int, y: int) -> float:
	return g.salinity[BasinGrid.idx(x, y)]


func test_salinity_rates_per_mode() -> void:
	var g := _basin()
	# Moisture is set by hand here so the rates can be checked exactly.
	_farm(g, Rect2i(10, 10, 3, 3), BasinGrid.FarmMode.INTENSIVE)
	_farm(g, Rect2i(20, 10, 3, 3), BasinGrid.FarmMode.BALANCED)
	_farm(g, Rect2i(30, 10, 3, 3), BasinGrid.FarmMode.FALLOW)
	for i in BasinGrid.TILE_COUNT:
		g.moisture[i] = 100
		g.salinity[i] = 0.5
	Hydrology.advance_salinity(g, 1.0)
	check_near(_sal(g, 11, 11), 0.525, 0.00001, "intensive +0.025 / year at full irrigation")
	check_near(_sal(g, 21, 11), 0.510, 0.00001, "balanced +0.010 / year")
	check_near(_sal(g, 31, 11), 0.420, 0.00001, "fallow flush -0.080 / year")
	check_near(_sal(g, 50, 50), 0.495, 0.00001, "unfarmed land recovers slowly")
	# Half moisture -> 75 % of the positive rates; dry -> 50 %.
	for i in BasinGrid.TILE_COUNT:
		g.salinity[i] = 0.5
		g.moisture[i] = 50
	g.moisture[BasinGrid.idx(12, 12)] = 0
	Hydrology.advance_salinity(g, 2.0)
	check_near(_sal(g, 11, 11), 0.5 + 2.0 * 0.025 * 0.75, 0.00001, "intensive at half moisture")
	check_near(_sal(g, 12, 12), 0.5 + 2.0 * 0.025 * 0.5, 0.00001, "intensive when dry")
	check_near(_sal(g, 21, 11), 0.5 + 2.0 * 0.010 * 0.75, 0.00001, "balanced at half moisture")
	check_near(_sal(g, 31, 11), 0.5 - 2.0 * 0.080, 0.00001, "fallow is not scaled by moisture")
	# rate_mult applies to salinization only.
	for i in BasinGrid.TILE_COUNT:
		g.salinity[i] = 0.5
		g.moisture[i] = 100
	Hydrology.advance_salinity(g, 1.0, 2.0)
	check_near(_sal(g, 11, 11), 0.55, 0.00001, "rate_mult doubles intensive")
	check_near(_sal(g, 21, 11), 0.52, 0.00001, "rate_mult doubles balanced")
	check_near(_sal(g, 31, 11), 0.42, 0.00001, "rate_mult leaves flushing alone")
	check_near(_sal(g, 50, 50), 0.495, 0.00001, "rate_mult leaves idle recovery alone")
	# Small daily steps add up to the yearly rate.
	for i in BasinGrid.TILE_COUNT:
		g.salinity[i] = 0.5
	for day in 360:
		Hydrology.advance_salinity(g, 1.0 / 360.0)
	check_near(_sal(g, 11, 11), 0.525, 0.0005, "360 daily steps = one year")
	check_near(_sal(g, 31, 11), 0.420, 0.0005)
	# salinity_rate() is the same rule.
	check_near(Hydrology.salinity_rate(BasinGrid.FarmMode.INTENSIVE, 100.0), 0.025)
	check_near(Hydrology.salinity_rate(BasinGrid.FarmMode.INTENSIVE, 0.0), 0.0125)
	check_near(Hydrology.salinity_rate(BasinGrid.FarmMode.BALANCED, 100.0, false, 1.5), 0.015)
	check_near(Hydrology.salinity_rate(BasinGrid.FarmMode.BALANCED, 100.0, true), 0.010, 0.0001, "drainage is off by default")
	check_near(Hydrology.salinity_rate(BasinGrid.FarmMode.BALANCED, 100.0, true, 1.0, Hydrology.DRAINAGE_FACTOR), 0.001)
	check_near(Hydrology.salinity_rate(BasinGrid.FarmMode.FALLOW, 30.0, false, 3.0), -0.08)
	check_near(Hydrology.salinity_rate(BasinGrid.FarmMode.FALLOW, 0.0), -0.02)
	check_near(Hydrology.salinity_rate(BasinGrid.FarmMode.NONE, 80.0), -0.005)


func test_salinity_is_clamped() -> void:
	var g := _basin()
	_farm(g, Rect2i(10, 10, 3, 3), BasinGrid.FarmMode.INTENSIVE)
	_farm(g, Rect2i(30, 10, 3, 3), BasinGrid.FarmMode.FALLOW)
	for i in BasinGrid.TILE_COUNT:
		g.moisture[i] = 100
	g.salinity[BasinGrid.idx(11, 11)] = 0.99
	g.salinity[BasinGrid.idx(31, 11)] = 0.03
	g.salinity[BasinGrid.idx(50, 50)] = 0.002
	Hydrology.advance_salinity(g, 1.0)
	check_near(_sal(g, 11, 11), 1.0, 0.000001, "capped at 1")
	check_near(_sal(g, 31, 11), 0.0, 0.000001, "floored at 0")
	check_near(_sal(g, 50, 50), 0.0, 0.000001, "idle recovery floors at 0")
	check_near(_sal(g, 40, 40), 0.0, 0.000001, "clean land stays clean")
	Hydrology.advance_salinity(g, 100.0)
	check_near(_sal(g, 10, 10), 1.0, 0.000001)
	Hydrology.advance_salinity(g, 0.0)
	check_near(_sal(g, 10, 10), 1.0, 0.000001, "zero time changes nothing")


func test_drainage_canals_protect_balanced_fields() -> void:
	var g := _basin()
	_dig_row(g, 10, 3, 30)                  # wet canal
	_dig_row(g, 40, 6, 30)                  # dry canal (not connected)
	_farm(g, Rect2i(10, 11, 3, 3), BasinGrid.FarmMode.BALANCED)   # rows 11..13 beside the wet canal
	_farm(g, Rect2i(20, 11, 3, 3), BasinGrid.FarmMode.INTENSIVE)
	_farm(g, Rect2i(10, 41, 3, 3), BasinGrid.FarmMode.BALANCED)   # beside the dry canal
	Hydrology.recompute(g)
	check(Hydrology.has_drainage(g, 11, 11), "adjacent to a wet canal")
	check(Hydrology.has_drainage(g, 11, 12), "two tiles from a wet canal")
	check(not Hydrology.has_drainage(g, 11, 13), "three tiles away is too far")
	check(not Hydrology.has_drainage(g, 11, 41), "a dry canal drains nothing")
	check(not Hydrology.has_drainage(g, 4, 30), "the river is not a drainage canal")
	check(not Hydrology.has_drainage(g, -1, 0))
	var before_far := _moist(g, 11, 13)
	# Without the drainage factor a field beside a wet canal salinizes at the full rate.
	var undrained := _basin()
	_dig_row(undrained, 10, 3, 30)
	_farm(undrained, Rect2i(10, 11, 3, 3), BasinGrid.FarmMode.BALANCED)
	Hydrology.recompute(undrained)
	Hydrology.advance_salinity(undrained, 10.0)
	check_near(_sal(undrained, 11, 11), 10.0 * 0.010 * (0.5 + 0.5 * _moist(undrained, 11, 11) / 100.0), 0.00001, "no drainage by default")
	Hydrology.advance_salinity(g, 10.0, 1.0, Hydrology.DRAINAGE_FACTOR)
	var near_rate := 0.010 * (0.5 + 0.5 * _moist(g, 11, 11) / 100.0)
	check_near(_sal(g, 11, 11), 10.0 * near_rate * 0.1, 0.00001, "drained balanced field: 10 % of the rate")
	check_near(_sal(g, 11, 12), 10.0 * 0.010 * (0.5 + 0.5 * _moist(g, 11, 12) / 100.0) * 0.1, 0.00001)
	check_near(_sal(g, 11, 13), 10.0 * 0.010 * (0.5 + 0.5 * before_far / 100.0), 0.00001, "undrained row: full rate")
	check_near(_sal(g, 11, 41), 10.0 * 0.010 * 0.5, 0.00001, "dry field by a dry canal: half rate, no drainage")
	check_near(_sal(g, 21, 11), 10.0 * 0.025 * (0.5 + 0.5 * _moist(g, 21, 11) / 100.0), 0.00001, "intensive is never drained")
	check(_sal(g, 11, 11) < 0.02, "balanced farming beside canals is close to sustainable")
	# Drainage on the map edge (bounds-checked path).
	var edge := _blank()
	for x in BasinGrid.SIZE:
		edge.river[BasinGrid.idx(x, 5)] = 1
		edge.elevation[BasinGrid.idx(x, 5)] = 0
	_dig_col(edge, 62, 0, 4)
	Hydrology.recompute(edge)
	check(Hydrology.has_drainage(edge, 63, 0), "edge tile next to a wet canal")
	check(Hydrology.has_drainage(edge, 60, 1))
	check(not Hydrology.has_drainage(edge, 59, 1))


func test_fallow_flush_needs_water() -> void:
	var g := _basin()
	_dig_row(g, 10, 3, 30)
	_farm(g, Rect2i(10, 11, 3, 3), BasinGrid.FarmMode.FALLOW)   # irrigated
	_farm(g, Rect2i(10, 40, 3, 3), BasinGrid.FarmMode.FALLOW)   # bone dry
	for i in BasinGrid.TILE_COUNT:
		g.salinity[i] = 0.6
	Hydrology.recompute(g)
	check(_moist(g, 11, 13) > 0 and _moist(g, 11, 41) == 0)
	Hydrology.advance_salinity(g, 2.0)
	check_near(_sal(g, 11, 11), 0.6 - 0.16, 0.00001, "watered fallow flushes at the full rate")
	check_near(_sal(g, 11, 13), 0.6 - 0.16, 0.00001, "any moisture is enough")
	check_near(_sal(g, 11, 41), 0.6 - 0.04, 0.00001, "dry fallow recovers at a quarter of the rate")
	check_near(_sal(g, 40, 40), 0.6 - 0.01, 0.00001, "abandoned land recovers slowest")
	# A ruined field comes back within a few years of flushing.
	g.salinity[BasinGrid.idx(11, 11)] = 0.5
	for year in 7:
		Hydrology.advance_salinity(g, 1.0)
	check_near(_sal(g, 11, 11), 0.0, 0.000001, "0.5 salinity flushed in under seven years")


# --- seasons ---------------------------------------------------------------------------------

func test_seasonal_river_level() -> void:
	var lowest := 10.0
	var highest := 0.0
	var lowest_day := -1
	var highest_day := -1
	var total := 0.0
	var biggest_step := 0.0
	for day in 360:
		var level := Hydrology.seasonal_river_level(day)
		total += level
		if level > highest:
			highest = level
			highest_day = day
		if level < lowest:
			lowest = level
			lowest_day = day
		biggest_step = maxf(biggest_step, absf(level - Hydrology.seasonal_river_level(day + 1)))
	check_near(highest, 1.25, 0.005, "spring flood peak")
	check(absi(highest_day - 105) <= 5, "peak near day 105 (got %d)" % highest_day)
	check_near(lowest, 0.8, 0.005, "late-summer low")
	check(absi(lowest_day - 285) <= 5, "low near day 285 (got %d)" % lowest_day)
	check_near(total / 360.0, 1.0, 0.01, "annual mean")
	check(biggest_step < 0.01, "smooth from day to day (max step %.4f)" % biggest_step)
	check_near(Hydrology.seasonal_river_level(360), Hydrology.seasonal_river_level(0), 0.000001, "wraps at the new year")
	check_near(Hydrology.seasonal_river_level(-75), Hydrology.seasonal_river_level(285), 0.000001, "negative days wrap")
	check_near(Hydrology.seasonal_river_level(105 + 720), 1.25, 0.000001)
	# Rising through the winter and spring, falling through the summer.
	check(Hydrology.seasonal_river_level(60) > Hydrology.seasonal_river_level(15))
	check(Hydrology.seasonal_river_level(200) < Hydrology.seasonal_river_level(150))
	check(Hydrology.seasonal_river_level(285) < Hydrology.seasonal_river_level(359))


# --- helpers ---------------------------------------------------------------------------------

func test_rect_helpers() -> void:
	var g := _basin()
	_dig_row(g, 10, 3, 30)
	Hydrology.recompute(g)
	var rect := Rect2i(12, 11, 3, 3)
	var total := 0
	for y in range(11, 14):
		for x in range(12, 15):
			total += _moist(g, x, y)
	check_near(Hydrology.farm_rect_flow(g, rect), total / 9.0, 0.0001, "average moisture of the footprint")
	check(Hydrology.farm_rect_flow(g, rect) > 40.0 and Hydrology.farm_rect_flow(g, rect) < 90.0)
	check_near(Hydrology.farm_rect_flow(g, Rect2i(40, 40, 3, 3)), 0.0, 0.0001, "dry field")
	check_near(Hydrology.farm_rect_flow(g, Rect2i(0, 0, 0, 0)), 0.0, 0.0001, "empty rect")
	check_near(Hydrology.farm_rect_flow(g, Rect2i(80, 80, 3, 3)), 0.0, 0.0001, "rect outside the basin")
	check_near(Hydrology.farm_rect_flow(g, Rect2i(-2, 0, 3, 1)), 100.0, 0.0001, "clipped to the basin (river column)")
	for y in range(11, 14):
		for x in range(12, 15):
			g.salinity[BasinGrid.idx(x, y)] = 0.1 * (y - 10)
	check_near(Hydrology.rect_salinity(g, rect), 0.2, 0.0001)
	var expected := 0.0
	for y in range(11, 14):
		for x in range(12, 15):
			expected += Hydrology.yield_factor(_moist(g, x, y), _sal(g, x, y))
	check_near(Hydrology.rect_yield_factor(g, rect), expected / 9.0, 0.0001)
	check(Hydrology.rect_yield_factor(g, rect) < Hydrology.yield_factor(Hydrology.farm_rect_flow(g, rect), 0.0), "salt lowers the footprint yield")
	check_near(Hydrology.rect_yield_factor(g, Rect2i(40, 40, 3, 3)), 0.4, 0.0001, "dry clean field: rain-fed floor")
