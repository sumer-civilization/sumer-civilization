extends RefCounted
## Support script for the economy / civic tests (it has no test_* methods of its own): a
## simple scripted ruler that plays a campaign through the public GameSim API only. It digs a
## canal inland from the river, farms along it, fires a kiln and keeps the town housed, and
## looks for every site with can_dig_canal / find_build_spot so it works on any map.

const GameSim := preload("res://scripts/sim/game_sim.gd")
const BasinGrid := preload("res://scripts/sim/basin_grid.gd")
const BuildingInstance := preload("res://scripts/sim/building_instance.gd")
const MapGenerator := preload("res://scripts/sim/map_generator.gd")

const NEIGHBORS: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]

var sim: GameSim
var start := Vector2i.ZERO
var canal: Array[Vector2i] = []     ## every canal tile dug so far
var head := Vector2i(-1, -1)        ## end of the canal being extended
var canal_dir := Vector2i.ZERO
var canal_tiles: int = 0
## Tiles that stayed dry when dug (water cannot climb there): never tried again.
var dry_tiles: Dictionary = {}
## Extra buildings (brewery, reed yard, house upgrades) once the basics stand.
var ambitious: bool = true
## Farm until the terraces grow this many times what the town eats.
var harvest_margin: float = 1.25


func _init(p_sim: GameSim = null) -> void:
	if p_sim != null:
		sim = p_sim
		start = MapGenerator.start_tile(sim.grid)


## Answers petitions, takes decisions every fifth day and advances the sim one day.
func play_day() -> void:
	if sim.outcome != &"":
		return
	if not sim.narrative.active_petition.is_empty():
		sim.narrative.resolve(sim, 0)
	if sim.day % 5 == 0:
		decide()
	sim.step_day()


func decide() -> void:
	var pop := sim.population
	if canal_tiles < 5:
		extend_canal(5 - canal_tiles)

	# Farm until the terraces grow a quarter more than the town eats.
	if _harvest() < sim.ration_need() * harvest_margin + 0.3 and _sites() < 2:
		if not _build_farm(0.6):
			if not (extend_canal(3) and _build_farm(0.6)):
				_build_farm(0.25)
	var farms := sim.buildings_of_type(&"barley_terrace").size()

	if farms >= 2 and sim.buildings_of_type(&"kiln").is_empty():
		build(&"kiln", start, 24, true)

	var pending := 0
	for b: BuildingInstance in sim.buildings_of_type(&"house"):
		if not b.is_built():
			pending += 10
	var fed: bool = sim.food_days() > 60.0 or sim.resource_rate(&"barley") > 0.0
	if fed and sim.housing_capacity() + pending - pop <= 4:
		build(&"house", start, 24, true)

	if not ambitious:
		return
	if pop >= 50 and sim.buildings_of_type(&"reed_yard").is_empty():
		build(&"reed_yard", start, 30, true)
	if pop >= 60 and sim.food_days() > 150.0 and sim.buildings_of_type(&"brewery").is_empty():
		build(&"brewery", start, 24, true)
	if sim.resource(&"mudbrick") > 150.0:
		for b: BuildingInstance in sim.buildings_of_type(&"house"):
			if sim.can_upgrade(b.id)["ok"]:
				sim.upgrade_building(b.id)
				break


## Places `type` on the nearest valid (affordable) site. Returns the building id or 0.
func build(type: StringName, near: Vector2i, radius: int, dry_only: bool = false) -> int:
	var spot := sim.find_build_spot(type, near, radius, 0, false, dry_only)
	if spot.x < 0 and dry_only:
		spot = sim.find_build_spot(type, near, radius)
	if spot.x < 0:
		return 0
	return sim.place_building(type, spot.x, spot.y)


## Plants a terrace on the best plot near the canal or the village that would grow at least
## `min_yield` barley a day.
func _build_farm(min_yield: float) -> bool:
	var anchors: Array[Vector2i] = [start]
	if not canal.is_empty():
		anchors.push_front(canal[canal.size() / 2])
		anchors.push_front(canal[canal.size() - 1])
	var best := Vector2i(-1, -1)
	var best_yield := min_yield
	for anchor in anchors:
		var spot := sim.find_farm_spot(anchor, 8, false, best_yield)
		if spot.x >= 0 and sim.estimate_farm_yield(spot.x, spot.y) > best_yield:
			best = spot
			best_yield = sim.estimate_farm_yield(spot.x, spot.y)
	if best.x < 0:
		return false
	return sim.place_building(&"barley_terrace", best.x, best.y) > 0


## Barley per day the terraces grow (those still being built counted at a typical yield).
func _harvest() -> float:
	var total := 0.0
	for b: BuildingInstance in sim.buildings_of_type(&"barley_terrace"):
		if b.is_built():
			total += float(sim.building_report(b.id)["produces"].get("barley", 0.0))
		else:
			total += sim.estimate_farm_yield(b.x, b.y)
	return total


func _sites() -> int:
	var count := 0
	for b: BuildingInstance in sim.buildings.values():
		if not b.is_built():
			count += 1
	return count


## Digs up to `count` more canal tiles, opening a new intake when the current canal cannot
## go on. Returns true when at least one tile was dug.
func extend_canal(count: int) -> bool:
	var dug := false
	for n in count:
		if not ((head.x >= 0 and _dig_next()) or _start_canal()):
			break
		dug = true
	return dug


## Opens a canal at the river bank. Farms need level, watered ground and canals never climb,
## so the best intake is the one with the longest level run inland, near the village.
func _start_canal() -> bool:
	var best := Vector2i(-1, -1)
	var best_dir := Vector2i.ZERO
	var best_score := -INF
	for y in BasinGrid.SIZE:
		for x in BasinGrid.SIZE:
			if dry_tiles.has(Vector2i(x, y)) or not sim.can_dig_canal(x, y)["ok"]:
				continue
			for n in NEIGHBORS:
				var rx := x - n.x
				var ry := y - n.y
				if not BasinGrid.in_bounds(rx, ry) or not sim.tile_info(rx, ry)["is_river"]:
					continue
				var run := _level_run(Vector2i(x, y), n, 10)
				if run < 3:
					continue
				var score := float(run) * 3.0 - 0.5 * float(absi(x - start.x) + absi(y - start.y))
				if score > best_score:
					best_score = score
					best = Vector2i(x, y)
					best_dir = n
	if best.x < 0:
		return false
	return _dig(best, best_dir)


## Number of consecutive diggable tiles of equal elevation from `from` along `dir`.
func _level_run(from: Vector2i, dir: Vector2i, limit: int) -> int:
	var elevation: int = sim.tile_info(from.x, from.y)["elevation"]
	var run := 1
	var tile := from + dir
	while run < limit and BasinGrid.in_bounds(tile.x, tile.y) and sim.can_dig_canal(tile.x, tile.y)["ok"] \
			and int(sim.tile_info(tile.x, tile.y)["elevation"]) == elevation:
		run += 1
		tile += dir
	return run


func _dig_next() -> bool:
	var head_elevation: int = sim.tile_info(head.x, head.y)["elevation"]
	for dir: Vector2i in [canal_dir, Vector2i(canal_dir.y, canal_dir.x), Vector2i(-canal_dir.y, -canal_dir.x)]:
		var next := head + dir
		if not BasinGrid.in_bounds(next.x, next.y):
			continue
		if dry_tiles.has(next) or int(sim.tile_info(next.x, next.y)["elevation"]) > head_elevation:
			continue  # water does not run uphill
		if _dig(next, dir):
			return true
	return false


func _dig(tile: Vector2i, dir: Vector2i) -> bool:
	if not sim.dig_canal(tile.x, tile.y):
		return false
	if int(sim.tile_info(tile.x, tile.y)["water_flow"]) <= 0:
		sim.fill_canal(tile.x, tile.y)  # no water reaches it: give the tile back
		dry_tiles[tile] = true
		return false
	canal.append(tile)
	head = tile
	canal_dir = dir
	canal_tiles += 1
	return true
