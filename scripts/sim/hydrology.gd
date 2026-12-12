extends RefCounted
## Canal hydrology and soil salinity on a BasinGrid. Static, pure functions (no nodes, no
## randomness). The only state kept between calls is a memo of the river outline, keyed on the
## contents of `grid.river`, plus scratch queues that are fully rewritten by every call.
##
## Water model (GDD 2.2 / 3.3)
## - River tiles carry `river_source_flow(river_level, flow_add)` (0..100).
## - Every wet tile has a *head*: the river's head is `max_canal_elevation` (2 by default, water
##   lifts raise it); a wet canal tile's head is its own elevation. Water enters a canal tile
##   from a 4-adjacent wet tile when the canal tile is not a closed sluice and its elevation is
##   <= the head of the tile feeding it. Canals therefore never run uphill.
## - Flow decays by FLOW_LOSS_NUM / FLOW_LOSS_DEN (1.5) per canal tile travelled from the river
##   along the shortest legal route, and never drops below 1 on a wet tile.
## - Land within Chebyshev distance 3 of wet water is irrigated (`moisture`): 100 % of the
##   source's flow when adjacent (diagonals count), 60 % at distance 2, 30 % at distance 3,
##   maximum over all sources. A canal only irrigates land at or below its own elevation; the
##   river only irrigates land of elevation <= RIVER_IRRIGATION_MAX_ELEVATION.

const BasinGrid := preload("res://scripts/sim/basin_grid.gd")

const NEIGHBORS: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]

## Elevation canals can reach without water lifts.
const DEFAULT_MAX_CANAL_ELEVATION := 2
## Flow lost per canal tile = FLOW_LOSS_NUM / FLOW_LOSS_DEN (integer maths: 1.5 per tile).
const FLOW_LOSS_NUM := 3
const FLOW_LOSS_DEN := 2
## Flow of any canal tile that water reaches at all.
const MIN_WET_FLOW := 1
## How far (Chebyshev tiles) water irrigates the land beside it.
const IRRIGATION_REACH := 3
## Share of the source's flow that reaches land at distance 1 / 2 / 3, in percent.
const MOISTURE_PCT_NEAR := 100
const MOISTURE_PCT_MID := 60
const MOISTURE_PCT_FAR := 30
## The river only waters its own low banks; anything higher needs a canal.
const RIVER_IRRIGATION_MAX_ELEVATION := 1

## Salinity change per year by farming mode (GDD 3.3).
const SALINITY_INTENSIVE_PER_YEAR := 0.025
const SALINITY_BALANCED_PER_YEAR := 0.010
const SALINITY_FALLOW_PER_YEAR := -0.080
## Land that is not farmed slowly leaches its salt.
const SALINITY_IDLE_PER_YEAR := -0.005
## With drainage (Deep Drainage Channels), a Balanced field with a wet canal within
## DRAINAGE_REACH salinizes at this share of the rate. Irrigated farms always sit next to a wet
## canal, so drainage is off by default (factor 1.0) and enabled through `drainage_factor`.
const DRAINAGE_FACTOR := 0.1
const DRAINAGE_REACH := 2
## A Fallow field with no water at all only flushes at this share of the rate.
const DRY_FALLOW_FACTOR := 0.25
## Salinization scales with irrigation: rate * (BASE + (1 - BASE) * moisture / 100).
const SALINITY_MOISTURE_BASE := 0.5

## Seasonal curve of the 360-day year.
const DAYS_PER_YEAR := 360
const FLOOD_PEAK_DAY := 105
const FLOOD_PEAK_LEVEL := 1.25
const SUMMER_LOW_LEVEL := 0.8

const _SIZE := BasinGrid.SIZE
const _COUNT := BasinGrid.TILE_COUNT
const _FROM_RIVER := 4

# Memo of the river outline (the river never moves during a campaign).
static var _geo_river := PackedByteArray()
static var _geo_tiles := PackedInt32Array()   # river tile indices
static var _geo_bank := PackedInt32Array()    # non-river tiles 4-adjacent to the river
static var _geo_ring1 := PackedInt32Array()   # non-river tiles at Chebyshev distance 1 / 2 / 3
static var _geo_ring2 := PackedInt32Array()
static var _geo_ring3 := PackedInt32Array()

# Scratch queues and offset tables, built once.
static var _queue := PackedInt32Array()
static var _qdir := PackedByteArray()
static var _spread: Array[PackedInt32Array] = []
static var _drain_offsets := PackedInt32Array()
static var _drain_dx := PackedInt32Array()
static var _drain_dy := PackedInt32Array()


## Recomputes grid.water_flow and grid.moisture from the river through open canals.
## Does not emit grid.changed (callers do).
## River tiles carry clamp(round(100 * river_level + flow_add), 0, 100).
## Channel tiles end with moisture == water_flow (0 on dry canals and closed sluices); submerged
## tiles (`grid.is_submerged`) end with moisture 100 whatever they are.
static func recompute(grid: BasinGrid, river_level: float = 1.0, max_canal_elevation: int = 2, flow_add: float = 0.0) -> void:
	var source := river_source_flow(river_level, flow_add)
	var flow := grid.water_flow
	var moist := grid.moisture
	var elev := grid.elevation
	var canal := grid.canal
	flow.fill(0)
	moist.fill(0)
	if _spread.is_empty():
		_build_tables()
	if _geo_river != grid.river:
		_build_river_geometry(grid.river)
	var tail := 0
	if source > 0:
		# River and the low banks it waters directly.
		for i in _geo_tiles:
			flow[i] = source
			moist[i] = source
		var mid := (source * MOISTURE_PCT_MID + 50) / 100
		var far := (source * MOISTURE_PCT_FAR + 50) / 100
		for i in _geo_ring1:
			if elev[i] <= RIVER_IRRIGATION_MAX_ELEVATION:
				moist[i] = source
		for i in _geo_ring2:
			if elev[i] <= RIVER_IRRIGATION_MAX_ELEVATION:
				moist[i] = mid
		for i in _geo_ring3:
			if elev[i] <= RIVER_IRRIGATION_MAX_ELEVATION:
				moist[i] = far
		# Intakes: canal tiles on the bank, at or below the river's head.
		var queue := _queue
		var qdir := _qdir
		var f := flow_at_distance(source, 1)
		for i in _geo_bank:
			var c := canal[i]
			if c != 0 and c != BasinGrid.Canal.SLUICE_CLOSED and elev[i] <= max_canal_elevation:
				flow[i] = f
				queue[tail] = i
				qdir[tail] = _FROM_RIVER
				tail += 1
		# Breadth-first by canal distance: every tile is first reached along its shortest legal
		# route, which is also its strongest because the loss per tile is uniform.
		var head := 0
		var depth := 1
		while head < tail:
			var level_end := tail
			depth += 1
			f = maxi(MIN_WET_FLOW, source - (depth * FLOW_LOSS_NUM) / FLOW_LOSS_DEN)
			while head < level_end:
				var i := queue[head]
				head += 1
				var e := elev[i]
				var x := i & 63
				if x < 63:
					var n := i + 1
					var c := canal[n]
					if c != 0 and c != 3 and flow[n] == 0 and elev[n] <= e:
						flow[n] = f
						queue[tail] = n
						qdir[tail] = 0
						tail += 1
				if x > 0:
					var n := i - 1
					var c := canal[n]
					if c != 0 and c != 3 and flow[n] == 0 and elev[n] <= e:
						flow[n] = f
						queue[tail] = n
						qdir[tail] = 1
						tail += 1
				if i < 4032:
					var n := i + 64
					var c := canal[n]
					if c != 0 and c != 3 and flow[n] == 0 and elev[n] <= e:
						flow[n] = f
						queue[tail] = n
						qdir[tail] = 2
						tail += 1
				if i >= 64:
					var n := i - 64
					var c := canal[n]
					if c != 0 and c != 3 and flow[n] == 0 and elev[n] <= e:
						flow[n] = f
						queue[tail] = n
						qdir[tail] = 3
						tail += 1
		# Irrigation from wet canals. A canal tile fed by another canal tile only has to cover
		# the tiles that are strictly closer to it than to its feeder: everywhere else the
		# feeder (more flow, same or higher elevation) already wrote a value at least as large.
		for q in tail:
			var i := queue[q]
			var v1 := flow[i]
			var v2 := (v1 * MOISTURE_PCT_MID + 50) / 100
			var v3 := (v1 * MOISTURE_PCT_FAR + 50) / 100
			var h := elev[i]
			var x := i & 63
			var y := i >> 6
			if x >= 3 and x <= 60 and y >= 3 and y <= 60:
				var d := qdir[q]
				var offsets := _spread[d]
				var n1 := 8
				var n2 := 24
				var n3 := 48
				if d != _FROM_RIVER:
					n1 = 3
					n2 = 8
					n3 = 15
				for k in n1:
					var t := i + offsets[k]
					if moist[t] < v1 and elev[t] <= h:
						moist[t] = v1
				for k in range(n1, n2):
					var t := i + offsets[k]
					if moist[t] < v2 and elev[t] <= h:
						moist[t] = v2
				for k in range(n2, n3):
					var t := i + offsets[k]
					if moist[t] < v3 and elev[t] <= h:
						moist[t] = v3
			else:
				for dy in range(-3, 4):
					var ty := y + dy
					if ty < 0 or ty > 63:
						continue
					for dx in range(-3, 4):
						var tx := x + dx
						if tx < 0 or tx > 63:
							continue
						var dist := maxi(absi(dx), absi(dy))
						var v := v1 if dist <= 1 else (v2 if dist == 2 else v3)
						var t := ty * 64 + tx
						if moist[t] < v and elev[t] <= h:
							moist[t] = v
	# Channel tiles show their own flow (dry canals and closed sluices: 0).
	for kind in range(1, 4):
		var i := canal.find(kind)
		while i != -1:
			moist[i] = flow[i]
			i = canal.find(kind, i + 1)
	# Standing flood water soaks everything it covers.
	var level := grid.flood_level
	if level > 0.0:
		for i in _COUNT:
			if level > elev[i]:
				moist[i] = 100
	grid.water_flow = flow
	grid.moisture = moist


## Flow (0..100) carried by every river tile for a river level multiplier and a flat bonus.
static func river_source_flow(river_level: float = 1.0, flow_add: float = 0.0) -> int:
	return clampi(roundi(100.0 * river_level + flow_add), 0, 100)


## Flow of a wet canal tile that is `canal_tiles` steps from the river (1 = the intake tile on
## the bank) when the river carries `source_flow`. 0 when the river is dry.
static func flow_at_distance(source_flow: int, canal_tiles: int) -> int:
	if source_flow <= 0:
		return 0
	if canal_tiles <= 0:
		return source_flow
	return maxi(MIN_WET_FLOW, source_flow - (canal_tiles * FLOW_LOSS_NUM) / FLOW_LOSS_DEN)


## Share (0..1) of a water tile's flow that reaches land `distance` tiles away (Chebyshev).
static func moisture_falloff(distance: int) -> float:
	match distance:
		0, 1:
			return MOISTURE_PCT_NEAR / 100.0
		2:
			return MOISTURE_PCT_MID / 100.0
		3:
			return MOISTURE_PCT_FAR / 100.0
	return 0.0


## { "ok": bool, "reason": String } — `reason` is a short player-facing sentence when not ok.
static func can_dig_canal(grid: BasinGrid, x: int, y: int, max_canal_elevation: int = 2) -> Dictionary:
	if not BasinGrid.in_bounds(x, y):
		return {"ok": false, "reason": "Outside the basin."}
	var i := BasinGrid.idx(x, y)
	if grid.river[i] != 0:
		return {"ok": false, "reason": "The Euphrates already flows here."}
	if grid.canal[i] != BasinGrid.Canal.NONE:
		return {"ok": false, "reason": "A canal already runs here."}
	if grid.building[i] != 0:
		return {"ok": false, "reason": "A building stands here. Demolish it first."}
	if grid.is_submerged(x, y):
		return {"ok": false, "reason": "The ground is under water."}
	if grid.elevation[i] > max_canal_elevation:
		if max_canal_elevation <= DEFAULT_MAX_CANAL_ELEVATION:
			return {"ok": false, "reason": "Too high for canals. Research Shaduf Water Lifts."}
		return {"ok": false, "reason": "Too high for canals, even with water lifts."}
	return {"ok": true, "reason": ""}


## True when the tile is a river tile or a canal / open sluice that water currently reaches.
static func is_wet(grid: BasinGrid, x: int, y: int) -> bool:
	if not BasinGrid.in_bounds(x, y):
		return false
	var i := BasinGrid.idx(x, y)
	return grid.water_flow[i] > 0 and (grid.river[i] != 0 or grid.canal[i] != BasinGrid.Canal.NONE)


## Barley yield factor of one farm tile (GDD 3.3), excluding base yield and farming mode:
## (0.4 + 0.6 * F / 100) * (1 - 0.65 * S^1.5)
static func yield_factor(flow: float, salinity: float) -> float:
	return (0.4 + 0.6 * clampf(flow, 0.0, 100.0) / 100.0) * (1.0 - 0.65 * pow(clampf(salinity, 0.0, 1.0), 1.5))


## Average irrigation (moisture, 0..100) over the in-bounds tiles of `rect`: the `F` of a farm
## occupying that footprint. 0 for an empty rect.
static func farm_rect_flow(grid: BasinGrid, rect: Rect2i) -> float:
	var r := rect.intersection(Rect2i(0, 0, _SIZE, _SIZE))
	if r.size.x <= 0 or r.size.y <= 0:
		return 0.0
	var total := 0
	for y in range(r.position.y, r.end.y):
		var row := y * _SIZE
		for x in range(r.position.x, r.end.x):
			total += grid.moisture[row + x]
	return float(total) / float(r.size.x * r.size.y)


## Average soil salinity (0..1) over the in-bounds tiles of `rect`.
static func rect_salinity(grid: BasinGrid, rect: Rect2i) -> float:
	var r := rect.intersection(Rect2i(0, 0, _SIZE, _SIZE))
	if r.size.x <= 0 or r.size.y <= 0:
		return 0.0
	var total := 0.0
	for y in range(r.position.y, r.end.y):
		var row := y * _SIZE
		for x in range(r.position.x, r.end.x):
			total += grid.salinity[row + x]
	return total / float(r.size.x * r.size.y)


## Mean per-tile `yield_factor(moisture, salinity)` over the in-bounds tiles of `rect`: multiply
## by the farm's base yield and farming-mode multiplier to get barley per day.
static func rect_yield_factor(grid: BasinGrid, rect: Rect2i) -> float:
	var r := rect.intersection(Rect2i(0, 0, _SIZE, _SIZE))
	if r.size.x <= 0 or r.size.y <= 0:
		return 0.0
	var total := 0.0
	for y in range(r.position.y, r.end.y):
		var row := y * _SIZE
		for x in range(r.position.x, r.end.x):
			total += yield_factor(grid.moisture[row + x], grid.salinity[row + x])
	return total / float(r.size.x * r.size.y)


## Number of canal / sluice tiles of any state.
static func canal_count(grid: BasinGrid) -> int:
	return _COUNT - grid.canal.count(BasinGrid.Canal.NONE)


## Number of canal / open-sluice tiles that currently carry water.
static func wet_canal_count(grid: BasinGrid) -> int:
	var canal := grid.canal
	var flow := grid.water_flow
	var total := 0
	for kind in [BasinGrid.Canal.CANAL, BasinGrid.Canal.SLUICE_OPEN]:
		var i := canal.find(kind)
		while i != -1:
			if flow[i] > 0:
				total += 1
			i = canal.find(kind, i + 1)
	return total


## True when a wet canal tile lies within DRAINAGE_REACH (Chebyshev) of the tile: Balanced
## fields there drain their salt (GDD 3.3 "adjacent Drainage Canals").
static func has_drainage(grid: BasinGrid, x: int, y: int) -> bool:
	if not BasinGrid.in_bounds(x, y):
		return false
	if _spread.is_empty():
		_build_tables()
	return _drained(grid.canal, grid.water_flow, BasinGrid.idx(x, y))


## Salinity change per year of one tile, before clamping: the rule `advance_salinity` applies.
## `mode` is a BasinGrid.FarmMode, `moisture` 0..100, `drained` see `has_drainage`;
## `drainage_factor` is what a drained Balanced field keeps of its rate (1.0 = no drainage).
static func salinity_rate(mode: int, moisture: float, drained: bool = false, rate_mult: float = 1.0, drainage_factor: float = 1.0) -> float:
	var wet := SALINITY_MOISTURE_BASE + (1.0 - SALINITY_MOISTURE_BASE) * clampf(moisture, 0.0, 100.0) / 100.0
	match mode:
		BasinGrid.FarmMode.INTENSIVE:
			return SALINITY_INTENSIVE_PER_YEAR * wet * rate_mult
		BasinGrid.FarmMode.BALANCED:
			return SALINITY_BALANCED_PER_YEAR * wet * rate_mult * (drainage_factor if drained else 1.0)
		BasinGrid.FarmMode.FALLOW:
			return SALINITY_FALLOW_PER_YEAR * (1.0 if moisture > 0.0 else DRY_FALLOW_FACTOR)
	return SALINITY_IDLE_PER_YEAR


## Advances soil salinity by `dt_years` using grid.farm_mode and the current grid.moisture /
## grid.water_flow (call `recompute` first when canals changed). Per year:
## Intensive +0.025 and Balanced +0.010, both scaled by (0.5 + 0.5 * moisture / 100) and by
## `rate_mult`; Balanced is further multiplied by `drainage_factor` next to a wet canal (1.0 =
## no drainage, DRAINAGE_FACTOR once drains are dug deep); Fallow Flush -0.080 with water, a
## quarter of that when bone dry; unfarmed land -0.005. Result clamped to 0..1.
## Does not emit grid.changed.
static func advance_salinity(grid: BasinGrid, dt_years: float, rate_mult: float = 1.0, drainage_factor: float = 1.0) -> void:
	if dt_years == 0.0:
		return
	if _spread.is_empty():
		_build_tables()
	var sal := grid.salinity
	var farm := grid.farm_mode
	var moist := grid.moisture
	var canal := grid.canal
	var flow := grid.water_flow
	var idle := SALINITY_IDLE_PER_YEAR * dt_years
	var gain := dt_years * rate_mult
	for i in _COUNT:
		var mode := farm[i]
		if mode == 0:
			var s := sal[i]
			if s > 0.0:
				sal[i] = clampf(s + idle, 0.0, 1.0)
			continue
		var delta := 0.0
		if mode == BasinGrid.FarmMode.INTENSIVE:
			delta = SALINITY_INTENSIVE_PER_YEAR * gain * (SALINITY_MOISTURE_BASE + (1.0 - SALINITY_MOISTURE_BASE) * moist[i] / 100.0)
		elif mode == BasinGrid.FarmMode.BALANCED:
			delta = SALINITY_BALANCED_PER_YEAR * gain * (SALINITY_MOISTURE_BASE + (1.0 - SALINITY_MOISTURE_BASE) * moist[i] / 100.0)
			if drainage_factor != 1.0 and _drained(canal, flow, i):
				delta *= drainage_factor
		elif mode == BasinGrid.FarmMode.FALLOW:
			delta = SALINITY_FALLOW_PER_YEAR * dt_years
			if moist[i] == 0:
				delta *= DRY_FALLOW_FACTOR
		else:
			delta = idle
		sal[i] = clampf(sal[i] + delta, 0.0, 1.0)
	grid.salinity = sal


## Seasonal multiplier on Euphrates flow for a day of the 360-day year: a smooth curve with
## the spring flood peak (1.25) on day 105, the late-summer low (0.8) on day 285 and an annual
## mean of exactly 1.0. Any integer day is accepted (wraps every 360 days).
static func seasonal_river_level(day_of_year: int) -> float:
	var theta := TAU * float(posmod(day_of_year - FLOOD_PEAK_DAY, DAYS_PER_YEAR)) / float(DAYS_PER_YEAR)
	var swing := (FLOOD_PEAK_LEVEL - SUMMER_LOW_LEVEL) * 0.5
	var skew := (FLOOD_PEAK_LEVEL + SUMMER_LOW_LEVEL) * 0.5 - 1.0
	return 1.0 + swing * cos(theta) + skew * cos(2.0 * theta)


# --- internals -----------------------------------------------------------------------------

static func _drained(canal: PackedByteArray, flow: PackedByteArray, i: int) -> bool:
	var x := i & 63
	var y := i >> 6
	if x >= 2 and x <= 61 and y >= 2 and y <= 61:
		for o in _drain_offsets:
			var t := i + o
			if flow[t] != 0 and canal[t] != 0:
				return true
		return false
	for k in _drain_dx.size():
		var tx := x + _drain_dx[k]
		var ty := y + _drain_dy[k]
		if tx < 0 or ty < 0 or tx > 63 or ty > 63:
			continue
		var t := ty * 64 + tx
		if flow[t] != 0 and canal[t] != 0:
			return true
	return false


static func _build_tables() -> void:
	_queue.resize(_COUNT)
	_qdir.resize(_COUNT)
	# Irrigation offsets, nearest ring first. Entry 0..3: only the tiles strictly closer to a
	# canal tile than to the neighbour that feeds it (flow direction +x, -x, +y, -y);
	# entry 4: the full 7 x 7 neighbourhood.
	_spread.clear()
	for dir in 5:
		var offsets := PackedInt32Array()
		for ring in range(1, IRRIGATION_REACH + 1):
			for dy in range(-IRRIGATION_REACH, IRRIGATION_REACH + 1):
				for dx in range(-IRRIGATION_REACH, IRRIGATION_REACH + 1):
					if maxi(absi(dx), absi(dy)) != ring:
						continue
					var keep := true
					match dir:
						0: keep = dx >= 1 and absi(dy) <= dx
						1: keep = dx <= -1 and absi(dy) <= -dx
						2: keep = dy >= 1 and absi(dx) <= dy
						3: keep = dy <= -1 and absi(dx) <= -dy
					if keep:
						offsets.append(dy * _SIZE + dx)
		_spread.append(offsets)
	_drain_offsets.clear()
	_drain_dx.clear()
	_drain_dy.clear()
	for ring in range(1, DRAINAGE_REACH + 1):
		for dy in range(-DRAINAGE_REACH, DRAINAGE_REACH + 1):
			for dx in range(-DRAINAGE_REACH, DRAINAGE_REACH + 1):
				if maxi(absi(dx), absi(dy)) == ring:
					_drain_offsets.append(dy * _SIZE + dx)
					_drain_dx.append(dx)
					_drain_dy.append(dy)


static func _build_river_geometry(river: PackedByteArray) -> void:
	_geo_river = river.duplicate()
	_geo_tiles.clear()
	_geo_bank.clear()
	_geo_ring1.clear()
	_geo_ring2.clear()
	_geo_ring3.clear()
	var seen := PackedByteArray()
	seen.resize(_COUNT)
	seen.fill(0)
	for i in _COUNT:
		if river[i] != 0:
			_geo_tiles.append(i)
			seen[i] = 1
	for i in _geo_tiles:
		var x := i & 63
		var y := i >> 6
		for n in NEIGHBORS:
			var nx := x + n.x
			var ny := y + n.y
			if nx < 0 or ny < 0 or nx > 63 or ny > 63:
				continue
			var t := ny * 64 + nx
			if seen[t] == 0:
				seen[t] = 2
				_geo_bank.append(t)
	seen.fill(0)
	for i in _geo_tiles:
		seen[i] = 1
	_grow_ring(_geo_tiles, _geo_ring1, seen)
	_grow_ring(_geo_ring1, _geo_ring2, seen)
	_grow_ring(_geo_ring2, _geo_ring3, seen)


static func _grow_ring(from: PackedInt32Array, into: PackedInt32Array, seen: PackedByteArray) -> void:
	for i in from:
		var x := i & 63
		var y := i >> 6
		for dy in range(-1, 2):
			var ny := y + dy
			if ny < 0 or ny > 63:
				continue
			for dx in range(-1, 2):
				var nx := x + dx
				if nx < 0 or nx > 63:
					continue
				var t := ny * 64 + nx
				if seen[t] == 0:
					seen[t] = 1
					into.append(t)
