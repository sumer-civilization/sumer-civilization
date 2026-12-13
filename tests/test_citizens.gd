extends "res://tests/test_case.gd"
## Living citizens: visible counts, role assignment from the building list, simple routes
## (gates, canals, river, terraces), flood refuge, garrison posts, river course and the
## CitizenView bound to a mock sim (no autoloads, no scene tree).

const BasinGrid := preload("res://scripts/sim/basin_grid.gd")
const BuildingInstance := preload("res://scripts/sim/building_instance.gd")
const ContentDB := preload("res://scripts/sim/content_db.gd")
const WorldSpace := preload("res://scripts/world/world_space.gd")
const Logic := preload("res://scripts/world/citizen_logic.gd")
const TrafficLogic := preload("res://scripts/world/traffic_logic.gd")
const CitizenView := preload("res://scripts/world/citizen_view.gd")
const CitizenMesh := preload("res://scripts/voxel/citizen_mesh.gd")
const Citizens := preload("res://scripts/voxel/models/citizens.gd")

const RIVER_TOP := 40
const WALL := Rect2i(16, 12, 27, 18)   ## rampart ring: x 16..42, y 12..29


class Military:
	extends RefCounted
	signal roster_changed
	var roster: Dictionary = {}


class Region:
	extends RefCounted
	signal expedition_departed(expedition)
	signal expedition_returned(report)
	var active: Array = []

	func active_expeditions(_sim) -> Array:
		return active


## The slice of GameSim the citizens read.
class TownSim:
	extends RefCounted
	signal building_added(b)
	signal building_changed(b)
	signal building_removed(b)
	signal workforce_changed
	signal population_changed(population)
	signal day_advanced(day)
	var grid: BasinGrid = BasinGrid.new()
	var buildings: Dictionary = {}
	var next_id := 1
	var population := 200
	var unrest := 10.0
	var starving := false
	var striking := false
	var day := 0
	var military := Military.new()
	var region := Region.new()

	func is_striking() -> bool:
		return striking

	func place(type: StringName, x: int, y: int, rot: int = 0, workers: int = -1) -> BuildingInstance:
		var b := BuildingInstance.new()
		b.id = next_id
		next_id += 1
		b.type = type
		b.x = x
		b.y = y
		b.rot = rot
		b.workers = int(ContentDB.building(type).get("workers", 0)) if workers < 0 else workers
		buildings[b.id] = b
		building_added.emit(b)
		return b

	func remove(b: BuildingInstance) -> void:
		buildings.erase(b.id)
		building_removed.emit(b)


## A walled town on the second terrace, fields along a canal on the first, the river to the
## south (rows 40..43) with a quay and a reed yard on its bank.
func _town(with_walls: bool = true) -> TownSim:
	var sim := TownSim.new()
	var grid := sim.grid
	for y in BasinGrid.SIZE:
		for x in BasinGrid.SIZE:
			var i := BasinGrid.idx(x, y)
			grid.elevation[i] = 3 if y < 8 else (2 if y < 30 else 1)
			if y >= RIVER_TOP and y < RIVER_TOP + 4:
				grid.river[i] = 1
				grid.elevation[i] = 0
	for y in range(31, RIVER_TOP):
		grid.canal[BasinGrid.idx(14, y)] = BasinGrid.Canal.CANAL
	sim.place(&"ziggurat", 27, 18)
	for spot: Array in [[21, 20], [21, 23], [35, 20], [35, 23], [23, 26], [32, 26], [20, 15], [37, 15]]:
		sim.place(&"house", spot[0], spot[1], (spot[0] + spot[1]) % 4).level = 1 + (spot[0] % 3)
	sim.place(&"kiln", 18, 26)
	sim.place(&"edubba", 34, 14)
	sim.place(&"brewery", 27, 32)
	sim.place(&"granary", 23, 32)
	sim.place(&"barley_terrace", 9, 32)
	sim.place(&"barley_terrace", 16, 32)
	sim.place(&"barley_terrace", 9, 36)
	sim.place(&"quay", 30, RIVER_TOP - 2)
	sim.place(&"reed_yard", 22, RIVER_TOP - 2)
	var site := sim.place(&"house", 34, 32, 0, 0)
	site.progress = 0.4
	site.builders = 4
	if with_walls:
		for x in range(WALL.position.x, WALL.end.x):
			for y: int in [WALL.position.y, WALL.end.y - 1]:
				var gate := y == WALL.end.y - 1 and (x == 22 or x == 36)
				sim.place(&"lapis_gate" if gate else &"rampart", x, y)
		for y in range(WALL.position.y + 1, WALL.end.y - 1):
			sim.place(&"lapis_gate" if y == 22 else &"rampart", WALL.position.x, y)
			sim.place(&"rampart", WALL.end.x - 1, y)
	return sim


func _class_at(town: Logic.Town, tile: Vector2i) -> int:
	return town.walk[tile.y * BasinGrid.SIZE + tile.x]


func _worst_class(town: Logic.Town, route: Logic.Route) -> int:
	var worst := 0
	var tiles := Logic.route_tiles(route)
	for k in range(1, tiles.size()):
		worst = maxi(worst, _class_at(town, tiles[k]))
	return worst


# --- Counts and roles ------------------------------------------------------------------------

func test_target_count_follows_population() -> void:
	check_eq(Logic.target_count(0), 0, "nobody")
	check_eq(Logic.target_count(-5), 0, "negative population")
	check_eq(Logic.target_count(4), 4, "a handful are all shown")
	check_eq(Logic.target_count(100), 75, "three quarters of the people are in the streets")
	check_eq(Logic.target_count(1000), Logic.DEFAULT_CAP, "capped at 400 by default")
	check_eq(Logic.target_count(1000, 120), 120, "configurable cap")
	check_eq(Logic.target_count(1000, 0), 0, "cap 0 hides everyone")
	var previous := 0
	for population in range(0, 700, 7):
		var n := Logic.target_count(population)
		check(n >= previous and n <= population, "monotonic and never more than the population (%d -> %d)" % [population, n])
		previous = n


func test_roles_follow_the_buildings() -> void:
	var sim := _town()
	var town := Logic.survey(sim.grid, sim.buildings)
	check_eq(town.of_type(&"house").size(), 9, "survey lists the houses")
	check_eq(town.gate_columns.size(), 3, "gate columns: %s" % town.gate_columns)
	check(town.has_channels)
	var count := 200
	var plan := Logic.assign_roles(town, count)
	var roles: PackedByteArray = plan["role"]
	var work: PackedInt32Array = plan["work"]
	var home: PackedInt32Array = plan["home"]
	check_eq(roles.size(), count)
	var counts := Logic.role_counts(roles)
	var total := 0
	for key: String in counts:
		total += int(counts[key])
	check_eq(total, count, "everyone has a role")
	check_eq(int(counts.get("farmer", 0)), 9, "3 terraces x 4 workers x 0.75: %s" % counts)
	check_eq(int(counts.get("brick_hauler", 0)), 3, "kiln workers haul bricks")
	check(int(counts.get("builder", 0)) >= 3, "builders follow the site's crew")
	check(int(counts.get("reed_carrier", 0)) >= 2 and int(counts.get("scribe", 0)) >= 2)
	check(int(counts.get("festival", 0)) >= 3, "the working brewery draws a crowd")
	check(int(counts.get("water_carrier", 0)) >= 1, "canals bring water carriers")
	check(int(counts.get("idle", 0)) > int(counts.get("child", 0)) and int(counts.get("child", 0)) > 10, "the rest idle around the houses")
	var expected := {
		Logic.Role.FARMER: &"barley_terrace", Logic.Role.BRICK_HAULER: &"kiln", Logic.Role.REED_CARRIER: &"reed_yard",
		Logic.Role.SCRIBE: &"edubba", Logic.Role.PRIEST: &"ziggurat", Logic.Role.FESTIVAL: &"brewery",
	}
	for i in count:
		var site: Logic.Site = town.site(work[i])
		if expected.has(int(roles[i])):
			check(site != null and site.type == expected[int(roles[i])], "%s works at a %s" % [Logic.ROLE_NAMES[roles[i]], expected[int(roles[i])]])
		elif roles[i] == Logic.Role.BUILDER:
			check(site != null and site.construction, "builders are bound to a building site")
		var house: Logic.Site = town.site(home[i])
		check(house != null and house.type == &"house", "everyone lives in a house")
	# a strike-bound brewery or an unstaffed kiln sends nobody
	for b: BuildingInstance in sim.buildings.values():
		if b.type == &"kiln" or b.type == &"brewery":
			b.workers = 0
	var quiet := Logic.role_counts(Logic.assign_roles(Logic.survey(sim.grid, sim.buildings), count)["role"])
	check(not quiet.has("brick_hauler") and not quiet.has("festival"), "no workers, no errands: %s" % quiet)
	# a small population still spreads over the jobs instead of filling the first building
	var few := Logic.role_counts(Logic.assign_roles(town, 12)["role"])
	check(few.size() >= 4, "12 villagers cover several roles: %s" % few)
	# nothing built: nobody to show, and no crash
	var empty := Logic.survey(BasinGrid.new(), {})
	check_eq(Logic.assign_roles(empty, 5)["role"].size(), 5)
	check_eq(Logic.assign_roles(empty, 0)["role"].size(), 0)


func test_assignment_is_deterministic_from_ids() -> void:
	var a := _town()
	var b := _town()
	# same buildings, different dictionary order
	var shuffled := {}
	var keys := b.buildings.keys()
	keys.reverse()
	for key in keys:
		shuffled[key] = b.buildings[key]
	var town_a := Logic.survey(a.grid, a.buildings)
	var town_b := Logic.survey(b.grid, shuffled)
	check_eq(town_a.signature, town_b.signature, "survey signature ignores dictionary order")
	var plan_a := Logic.assign_roles(town_a, 150)
	var plan_b := Logic.assign_roles(town_b, 150)
	check(plan_a["role"] == plan_b["role"] and plan_a["work"] == plan_b["work"] and plan_a["home"] == plan_b["home"], "same town, same assignment")
	check_eq(Logic.signature_of(a.buildings), Logic.signature_of(shuffled))
	# legs are a pure function of (town, agent seed, trip, phase)
	var leg_a := Logic.Leg.new()
	var leg_b := Logic.Leg.new()
	var roles: PackedByteArray = plan_a["role"]
	for i in range(0, 150, 7):
		Logic.plan_leg(town_a, a.grid, roles[i], plan_a["work"][i], plan_a["home"][i], 1, 1000 + i, 3, Vector2i(25, 25), leg_a)
		Logic.plan_leg(town_b, b.grid, roles[i], plan_b["work"][i], plan_b["home"][i], 1, 1000 + i, 3, Vector2i(25, 25), leg_b)
		check(leg_a.goal == leg_b.goal and leg_a.access == leg_b.access and leg_a.carry == leg_b.carry and leg_a.dwell == leg_b.dwell, "agent %d plans the same leg" % i)
	check(Logic.look_of(Logic.Role.FARMER, 77) == Logic.look_of(Logic.Role.FARMER, 77))
	# the fingerprint notices what the sim changes without a signal
	var before := Logic.signature_of(a.buildings)
	(a.buildings[1] as BuildingInstance).workers += 1
	check(Logic.signature_of(a.buildings) != before, "worker changes alter the signature")
	before = Logic.signature_of(a.buildings)
	for building: BuildingInstance in a.buildings.values():
		if building.progress < 1.0:
			building.progress = 1.0
	check(Logic.signature_of(a.buildings) != before, "finished construction alters the signature")


func test_moods_override_roles() -> void:
	check_eq(Logic.effective_role(Logic.Role.FARMER, 0), Logic.Role.FARMER)
	check_eq(Logic.effective_role(Logic.Role.BRICK_HAULER, Logic.MOOD_STRIKE), Logic.Role.PROTESTER, "strikers stand in knots")
	check_eq(Logic.effective_role(Logic.Role.BUILDER, Logic.MOOD_STRIKE), Logic.Role.PROTESTER)
	check_eq(Logic.effective_role(Logic.Role.CHILD, Logic.MOOD_STRIKE), Logic.Role.CHILD, "children keep playing")
	check_eq(Logic.effective_role(Logic.Role.FARMER, Logic.MOOD_STARVING), Logic.Role.FARMER)
	for role in Logic.ROLE_NAMES.size():
		check_eq(Logic.effective_role(role, Logic.MOOD_DELUGE | Logic.MOOD_STRIKE), Logic.Role.REFUGEE, "everyone flees a flood")
		var look := Logic.look_of(role, 12345 + role)
		check(look.x >= 0 and look.x < Citizens.BODY_VARIANTS and look.y >= 0 and look.y < CitizenMesh.TINTS.size() and look.z > 30 and look.z <= 100, "look of %s in range: %s" % [Logic.ROLE_NAMES[role], look])
	check(Logic.look_of(Logic.Role.CHILD, 5).z < Logic.look_of(Logic.Role.FARMER, 5).z, "children are smaller")
	check_eq(Logic.look_of(Logic.Role.SCRIBE, 9).x, Citizens.Body.ROBED, "scribes wear robes")


# --- Routes ----------------------------------------------------------------------------------

func test_routes_use_gates_and_avoid_water() -> void:
	var sim := _town()
	var grid := sim.grid
	var town := Logic.survey(grid, sim.buildings)
	var route := Logic.Route.new()
	# plain walk on open ground: nothing in the way
	Logic.find_route(town, grid, Vector2i(45, 33), Vector2i(50, 36), route)
	check(not route.blocked)
	check_near(Logic.route_cost(town, grid, Vector2i(45, 33), Vector2i(50, 36)), 2.0 + 3.0 * sqrt(2.0), 0.01, "three diagonal and two straight steps")
	var tiles := Logic.route_tiles(route)
	check_eq(tiles[0], Vector2i(45, 33))
	check_eq(tiles[tiles.size() - 1], Vector2i(50, 36))
	check_eq(tiles.size(), 6, "start, three diagonal and two straight steps")
	# from inside the walls to the fields: through a gate, never over the rampart
	for target: Vector2i in [Vector2i(19, 33), Vector2i(30, 31), Vector2i(40, 34), Vector2i(8, 20), Vector2i(12, 30)]:
		for start: Vector2i in [Vector2i(19, 27), Vector2i(25, 25), Vector2i(40, 14), Vector2i(18, 14)]:
			Logic.find_route(town, grid, start, target, route)
			check(not route.blocked, "%s -> %s is walkable" % [start, target])
			check(_worst_class(town, route) <= Logic.Walk.GATE, "%s -> %s keeps to open ground and gates (worst class %d)" % [start, target, _worst_class(town, route)])
			var through_gate := false
			for tile in Logic.route_tiles(route):
				through_gate = through_gate or _class_at(town, tile) == Logic.Walk.GATE
			check(through_gate, "%s -> %s passes a gate" % [start, target])
	# around the head of a canal when that is a short detour
	Logic.find_route(town, grid, Vector2i(13, 32), Vector2i(15, 32), route)
	check(not route.blocked and _worst_class(town, route) < Logic.Walk.CANAL, "walks round the canal head")
	check(route.tiles.size() <= 6, "a short detour: %s" % [route.tiles])
	# one-tile canal crossing where the way round is long
	for y in range(8, RIVER_TOP):
		grid.canal[BasinGrid.idx(50, y)] = BasinGrid.Canal.CANAL
	var cut := Logic.survey(grid, sim.buildings)
	Logic.find_route(cut, grid, Vector2i(48, 34), Vector2i(53, 36), route)
	var wet := 0
	for tile in Logic.route_tiles(route):
		if _class_at(cut, tile) == Logic.Walk.CANAL:
			wet += 1
	check(not route.blocked and wet == 1, "wades the canal once (%d canal tiles)" % wet)
	# the river has no ford: such an errand is not walked
	Logic.find_route(town, grid, Vector2i(30, 37), Vector2i(30, 47), route)
	check(route.blocked, "no walking across the Euphrates")
	check(Logic.route_cost(town, grid, Vector2i(30, 37), Vector2i(30, 47)) >= Logic.BLOCK_COST)
	# a wall without a gate cannot be passed
	var closed := _town()
	for b: BuildingInstance in closed.buildings.values():
		if b.type == &"lapis_gate":
			b.progress = 0.5
	var closed_town := Logic.survey(closed.grid, closed.buildings)
	Logic.find_route(closed_town, closed.grid, Vector2i(25, 25), Vector2i(30, 31), route)
	check(route.blocked, "gates under construction are still wall")
	# flooded ground: one may wade out of it, never into it
	grid.flood_level = 1.5
	Logic.refresh_refuge(town, grid)
	Logic.find_route(town, grid, Vector2i(45, 33), Vector2i(50, 36), route)
	check(route.blocked, "no errands on submerged ground")
	Logic.find_route(town, grid, Vector2i(25, 25), Vector2i(30, 31), route)
	check(route.blocked, "nor from the dry terrace down into the water")
	Logic.find_route(town, grid, Vector2i(30, 31), Vector2i(25, 25), route)
	check(not route.blocked, "but out of the water onto the terrace")
	Logic.find_route(town, grid, Vector2i(25, 25), Vector2i(24, 15), route)
	check(not route.blocked, "the dry terrace stays walkable")
	grid.flood_level = -0.25
	Logic.refresh_refuge(town, grid)
	Logic.find_route(town, grid, Vector2i(45, 33), Vector2i(50, 36), route)
	check(not route.blocked, "the land dries again")


func test_waypoints_step_terraces_and_end_at_the_goal() -> void:
	var sim := _town(false)
	var grid := sim.grid
	var town := Logic.survey(grid, sim.buildings)
	var route := Logic.Route.new()
	var out := PackedVector3Array()
	out.resize(64)
	# from the second terrace (y < 30) down to the first, straight south
	Logic.find_route(town, grid, Vector2i(45, 27), Vector2i(45, 33), route)
	var goal := Vector3(45.6, WorldSpace.surface_y(1), 33.4)
	var n := Logic.expand_route(town, grid, route, goal, Vector2(0.1, -0.1), out, 8, 32)
	check(n >= 3, "corner, a pair of step points and the goal: %d" % n)
	check(out[8 + n - 1] == goal, "the goal is the last waypoint")
	var stepped := false
	for k in range(1, n):
		var a := out[8 + k - 1]
		var b := out[8 + k]
		if absf(a.y - b.y) > 0.01:
			stepped = true
			check_near(a.y, WorldSpace.surface_y(2), 0.001, "upper lip")
			check_near(b.y, WorldSpace.surface_y(1), 0.001, "lower lip")
			check_near(a.z, 30.0 - Logic.STEP_EDGE, 0.001, "leaves the terrace right at its edge")
			check_near(b.z, 30.0 + Logic.STEP_EDGE, 0.001)
		else:
			check(absf(a.y - b.y) < 0.001, "flat segments stay flat")
	check(stepped, "the route steps down the terrace")
	check_eq(out[0], Vector3.ZERO, "writes only from `base`")
	# wading: a canal tile is walked lower
	check_near(Logic.walk_height(town, grid, 14, 33), WorldSpace.surface_y(1) - Logic.CANAL_WADE, 0.001)
	# too many waypoints for the agent's slots: the caller falls back to slipping indoors
	Logic.find_route(town, grid, Vector2i(45, 5), Vector2i(50, 35), route)
	check_eq(Logic.expand_route(town, grid, route, goal, Vector2.ZERO, out, 0, 3), -1, "does not fit")
	check(Logic.expand_route(town, grid, route, goal, Vector2.ZERO, out, 0, 32) > 4)


func test_access_tiles_ring_the_footprint() -> void:
	var sim := _town()
	var grid := sim.grid
	var town := Logic.survey(grid, sim.buildings)
	for s: Logic.Site in town.ordered:
		if s.type == &"rampart" or s.type == &"lapis_gate":
			continue
		for toward: Vector2i in [Vector2i(0, 0), Vector2i(63, 63), Vector2i(30, 45), Vector2i(30, 0)]:
			var t := Logic.access_tile(town, grid, s.rect, toward, s.id)
			check(Logic.is_free(town, grid, t.x, t.y), "%s access %s is free ground" % [s.type, t])
			check(s.rect.grow(1).has_point(t) and not s.rect.has_point(t), "%s access %s is on the ring" % [s.type, t])
	var quay: Logic.Site = town.first(&"quay")
	var t := Logic.access_tile(town, grid, quay.rect, Vector2i(31, 60))
	check(not grid.is_river(t.x, t.y), "never stands in the river, even when asked from the far bank")
	check_eq(Logic.front_tile(quay), Vector2i(31, RIVER_TOP), "front of an unrotated building is its south side")
	check_eq(Logic.rotate_local(Vector2(0, 1), 1), Vector2(-1, 0), "one quarter turn: front +Z -> -X")
	var bank := Logic.bank_tile(town, grid, Vector2i(20, 34), 0)
	check(bank.x >= 0 and Logic.is_free(town, grid, bank.x, bank.y), "a bank tile near the canal: %s" % bank)
	check(absi(bank.x - 14) == 1 or bank.y == RIVER_TOP - 1 or bank.y == 30, "it touches water")


## Every errand of every villager for a while: goals are dry free ground, walked routes
## never cross ramparts, buildings or the river.
func test_errands_are_walkable() -> void:
	var sim := _town()
	var grid := sim.grid
	var town := Logic.survey(grid, sim.buildings)
	var count := 160
	var plan := Logic.assign_roles(town, count)
	var leg := Logic.Leg.new()
	var route := Logic.Route.new()
	var legs := 0
	var blocked := 0
	var through_walls := 0
	var through_buildings := 0
	var bad_goals := 0
	var example := ""
	for i in count:
		var role: int = plan["role"][i]
		var agent_seed := 4000 + i * 37
		var home: Logic.Site = Logic.home_site(town, plan["home"][i], plan["work"][i])
		var from := home.center_tile()
		var phase := 0
		for trip in 14:
			Logic.plan_leg(town, grid, role, plan["work"][i], plan["home"][i], phase, agent_seed, trip, from, leg)
			phase = leg.next_phase
			legs += 1
			var tile := Vector2i(int(floor(leg.goal.x)), int(floor(leg.goal.z)))
			if not BasinGrid.in_bounds(tile.x, tile.y) or grid.is_river(tile.x, tile.y) or not Logic.is_free(town, grid, leg.access.x, leg.access.y):
				bad_goals += 1
				example = "%s goal %s access %s" % [Logic.ROLE_NAMES[role], leg.goal, leg.access]
			Logic.find_route(town, grid, from, leg.access, route)
			if route.blocked:
				blocked += 1
			else:
				var worst := _worst_class(town, route)
				if worst == Logic.Walk.WALL or worst == Logic.Walk.RIVER:
					through_walls += 1
					example = "%s %s -> %s" % [Logic.ROLE_NAMES[role], from, leg.access]
				elif worst == Logic.Walk.BUILDING:
					through_buildings += 1
			from = tile
	check(legs == count * 14)
	check_eq(bad_goals, 0, "goals on dry free ground (%s)" % example)
	check_eq(through_walls, 0, "no route over a rampart or through the river (%s)" % example)
	check_eq(through_buildings, 0, "nor through a building")
	check(blocked * 50 <= legs, "nearly every errand can be walked: %d of %d blocked" % [blocked, legs])


func test_flood_sends_everyone_to_dry_ground() -> void:
	var sim := _town()
	var grid := sim.grid
	var town := Logic.survey(grid, sim.buildings)
	check(town.high_ground.x >= 0)
	check(Logic.is_free(town, grid, town.high_ground.x, town.high_ground.y), "the refuge of last resort is free ground near the town")
	grid.flood_level = 1.6
	Logic.refresh_refuge(town, grid)
	var leg := Logic.Leg.new()
	var near_ziggurat := 0
	var zig: Logic.Site = town.first(&"ziggurat")
	for i in 120:
		Logic.plan_leg(town, grid, Logic.Role.REFUGEE, 0, 2, i % 3, 900 + i, i, Vector2i(30, 35), leg)
		var tile := Vector2i(int(floor(leg.goal.x)), int(floor(leg.goal.z)))
		check(not grid.is_submerged(tile.x, tile.y), "refugee %d stands dry at %s" % [i, tile])
		check(Logic.is_free(town, grid, leg.access.x, leg.access.y), "refugee %d reaches free ground" % i)
		if zig.rect.grow(3).has_point(tile):
			near_ziggurat += 1
	check(near_ziggurat > 60, "most gather round the ziggurat: %d of 120" % near_ziggurat)
	# the water takes the second terrace too: only the high ground is left
	grid.flood_level = 2.5
	Logic.refresh_refuge(town, grid)
	for i in 40:
		Logic.plan_leg(town, grid, Logic.Role.REFUGEE, 0, 2, 0, 900 + i, i, Vector2i(30, 25), leg)
		check_eq(grid.elevation_at(leg.access.x, leg.access.y), 3, "refugee %d heads for the last dry terrace" % i)
	# a Great Barge on the bank is a refuge as long as its landward side is dry
	var ark_sim := _town()
	ark_sim.place(&"great_barge", 40, RIVER_TOP - 3, 0, 0)
	ark_sim.grid.flood_level = 0.5
	var ark_town := Logic.survey(ark_sim.grid, ark_sim.buildings)
	var at_ark := 0
	var ark: Logic.Site = ark_town.first(&"great_barge")
	check_eq(ark.rect.size, Vector2i(6, 3), "great barge footprint")
	for i in 120:
		var t := Logic.refuge_tile(ark_town, ark_sim.grid, Logic._hash(i, 77, 0))
		if ark.rect.grow(1).has_point(t):
			at_ark += 1
	check(at_ark > 10, "some board the Great Barge: %d of 120" % at_ark)


func test_strikers_gather_at_the_plaza() -> void:
	var sim := _town()
	var town := Logic.survey(sim.grid, sim.buildings)
	var leg := Logic.Leg.new()
	var brewery: Logic.Site = town.first(&"brewery")
	var zig: Logic.Site = town.first(&"ziggurat")
	var cheering := 0
	for i in 60:
		Logic.plan_leg(town, sim.grid, Logic.Role.PROTESTER, 0, 2, 0, 300 + i, i, Vector2i(25, 25), leg)
		var tile := Vector2i(int(floor(leg.goal.x)), int(floor(leg.goal.z)))
		check(brewery.rect.grow(4).has_point(tile) or zig.rect.grow(4).has_point(tile), "striker %d stands by the plaza or the ziggurat: %s" % [i, tile])
		check_eq(leg.carry, Citizens.Carry.NONE, "nobody carries anything in a strike")
		if leg.pose == CitizenMesh.Pose.CHEER:
			cheering += 1
	check(cheering > 20, "the knots are agitated")


func test_garrison_posts() -> void:
	var sim := _town()
	var grid := sim.grid
	var town := Logic.survey(grid, sim.buildings)
	check_eq(Logic.garrison_posts(town, grid, 0).size(), 0)
	var posts := Logic.garrison_posts(town, grid, 4)
	check_eq(posts.size(), 16, "x, y, z, yaw per post")
	# the first pair flanks a gate on its outer side, on the ground, looking outward
	var gate_tiles: Array[Vector2i] = []
	for gate: Logic.Site in town.of_type(&"lapis_gate"):
		gate_tiles.append(gate.rect.position)
	for k in 4:
		var p := Vector2(posts[k * 4], posts[k * 4 + 2])
		var tile := Vector2i(int(floor(p.x)), int(floor(p.y)))
		check(Logic.is_free(town, grid, tile.x, tile.y), "gate guard %d stands on free ground" % k)
		var nearest := 99
		for g in gate_tiles:
			nearest = mini(nearest, absi(g.x - tile.x) + absi(g.y - tile.y))
		check_eq(nearest, 1, "gate guard %d stands right beside a gate" % k)
		check_near(posts[k * 4 + 1], WorldSpace.surface_y(grid.elevation_at(tile.x, tile.y)), 0.001)
	# a large garrison mans the wall walk and parades before the ziggurat
	posts = Logic.garrison_posts(town, grid, 60)
	check_eq(posts.size(), 240, "all 60 find a post")
	var on_wall := 0
	var seen := {}
	for k in 60:
		var p := Vector3(posts[k * 4], posts[k * 4 + 1], posts[k * 4 + 2])
		var tile := Vector2i(int(floor(p.x)), int(floor(p.z)))
		check(not seen.has(p), "posts are distinct")
		seen[p] = true
		if _class_at(town, tile) == Logic.Walk.WALL:
			on_wall += 1
			check(p.y > WorldSpace.surface_y(grid.elevation_at(tile.x, tile.y)) + 0.5, "wall sentries stand on the walkway")
		else:
			check(Logic.is_free(town, grid, tile.x, tile.y), "post %d on free ground: %s" % [k, tile])
	check(on_wall >= 10, "sentries along the ramparts: %d" % on_wall)
	# no walls: gates and ramparts missing must not break it
	var open := _town(false)
	var open_town := Logic.survey(open.grid, open.buildings)
	check_eq(Logic.garrison_posts(open_town, open.grid, 12).size(), 48, "parade ground without walls")


# --- River traffic ---------------------------------------------------------------------------

func test_river_course_runs_north_west_to_south_east() -> void:
	var grid := BasinGrid.new()
	# a river four tiles wide winding diagonally across the basin
	for y in BasinGrid.SIZE:
		for x in BasinGrid.SIZE:
			var mid := x * 0.8 + 6.0 + sin(x * 0.25) * 3.0
			if absf(y - mid) < 2.2:
				grid.river[BasinGrid.idx(x, y)] = 1
	var course := TrafficLogic.river_course(grid)
	check(course.size() > 60, "a course across the map: %d points" % course.size())
	var first := course[0]
	var last := course[course.size() - 1]
	check(first.x < 2.0 and last.x > 61.0, "from the north-west edge to the south-east edge: %s .. %s" % [first, last])
	check(first.y < last.y, "upstream end first")
	var on_river := 0
	for p in course:
		if grid.is_river(int(floor(p.x)), int(floor(p.y))):
			on_river += 1
	check(on_river == course.size(), "every point lies on the river (%d of %d)" % [on_river, course.size()])
	var lengths := TrafficLogic.arc_lengths(course)
	check_eq(lengths.size(), course.size())
	check_near(lengths[0], 0.0)
	for i in range(1, lengths.size()):
		check(lengths[i] > lengths[i - 1] and lengths[i] - lengths[i - 1] < 1.6, "evenly spaced, no jumps")
	var total := lengths[lengths.size() - 1]
	check(TrafficLogic.point_at(course, lengths, -1.0) == first and TrafficLogic.point_at(course, lengths, total + 5.0) == last)
	var mid := TrafficLogic.point_at(course, lengths, total * 0.5)
	check(grid.is_river(int(floor(mid.x)), int(floor(mid.y))), "midpoint on the river")
	check_near(TrafficLogic.nearest_s(course, lengths, mid), total * 0.5, 1.0, "nearest_s inverts point_at")
	check(TrafficLogic.river_course(grid) == course, "deterministic")
	check_eq(TrafficLogic.river_course(BasinGrid.new()).size(), 0, "no river, no course")
	# berth of a quay whose front faces the river to the south
	var sim := _town()
	var quay: BuildingInstance = null
	for b: BuildingInstance in sim.buildings.values():
		if b.type == &"quay":
			quay = b
	var spot := TrafficLogic.berth(sim.grid, Logic.rect_of(quay), quay.rot, 1.5)
	check(spot != TrafficLogic.NO_BERTH)
	check(sim.grid.is_river(int(floor(spot.x)), int(floor(spot.z))), "the berth is on the water: %s" % spot)
	check_near(spot.z, RIVER_TOP + 1.5, 0.001, "1.5 tiles off the quay's river side")
	check_near(spot.y, 0.0, 0.001, "lying along an east-west bank")
	check(TrafficLogic.berth(sim.grid, Rect2i(20, 20, 2, 2), 0, 1.5) == TrafficLogic.NO_BERTH, "inland buildings have no berth")


# --- The view on a mock sim --------------------------------------------------------------------

func test_segment_buffer_layout() -> void:
	var buffer := PackedFloat32Array()
	buffer.resize(CitizenMesh.STRIDE * 2)
	CitizenMesh.write_segment(buffer, 1, Vector3(1, 2, 3), Vector3(4, 5, 6), 7.0, 8.0, 0.9, 1.5, CitizenMesh.FLAG_FADE_IN, 0.25, Citizens.Carry.JAR, 2, CitizenMesh.Pose.WORK, 5)
	var o := CitizenMesh.STRIDE
	# rows of a 3x4 transform (basis columns interleaved with the origin), then custom data
	check(Vector3(buffer[o], buffer[o + 4], buffer[o + 8]) == Vector3(4, 5, 6), "basis column 0 = D")
	check(Vector3(buffer[o + 1], buffer[o + 5], buffer[o + 9]).is_equal_approx(Vector3(7.0, 8.0, 0.9)), "column 1 = t0, duration, scale")
	check(Vector3(buffer[o + 2], buffer[o + 6], buffer[o + 10]).is_equal_approx(Vector3(1.5, 1.0, 0.25)), "column 2 = yaw, flags, phase")
	check(Vector3(buffer[o + 3], buffer[o + 7], buffer[o + 11]) == Vector3(1, 2, 3), "origin = A")
	check(Color(buffer[o + 12], buffer[o + 13], buffer[o + 14], buffer[o + 15]) == Color(float(Citizens.Carry.JAR), 2.0, 1.0, 5.0), "custom = carry, variant, pose, tint")
	check_eq(buffer[0], 0.0, "other instances untouched")
	var mesh := CitizenMesh.citizen_mesh()
	check((mesh.surface_get_format(0) & Mesh.ARRAY_FORMAT_TEX_UV) != 0 and (mesh.surface_get_format(0) & Mesh.ARRAY_FORMAT_TEX_UV2) != 0, "the mesh carries the tagging channels")
	check(mesh.surface_get_material(0) == CitizenMesh.material(), "shared material")
	check(CitizenMesh.triangle_count(mesh) < 900, "villager mesh stays light: %d triangles" % CitizenMesh.triangle_count(mesh))
	check(CitizenMesh.triangle_count(CitizenMesh.spearman_mesh()) < 400)


func test_view_populates_and_walks_a_mock_town() -> void:
	var sim := _town()
	var grid := sim.grid
	var view := CitizenView.new()
	view.time_scale_override = 1.0
	view.setup(sim)
	check_eq(view.citizen_count(), 150, "three quarters of 200 people")
	var counts := view.role_counts()
	check(int(counts.get("farmer", 0)) == 9 and int(counts.get("builder", 0)) >= 3, "roles from the buildings: %s" % counts)
	check_eq(view.garrison_count(), 0, "no soldiers, no guards")
	var start: Array[Vector3] = []
	for i in view.citizen_count():
		start.append(view.agent_position(i))
	view.fast_forward(45.0)
	check(view.plans_total > 300, "errands are planned as time passes: %d" % view.plans_total)
	var moved := 0
	var in_river := 0
	var off_ground := 0
	var visible := 0
	for i in view.citizen_count():
		var p := view.agent_position(i)
		if p.distance_to(start[i]) > 0.5:
			moved += 1
		if not view.agent_visible(i):
			continue
		visible += 1
		var tile := Vector2i(int(floor(p.x)), int(floor(p.z)))
		if not BasinGrid.in_bounds(tile.x, tile.y) or grid.is_river(tile.x, tile.y):
			in_river += 1
			continue
		var ground := WorldSpace.surface_y(grid.elevation_at(tile.x, tile.y))
		if p.y < ground - 0.6 or p.y > ground + 1.3:
			off_ground += 1
	check(moved > 100, "most villagers went somewhere: %d of %d" % [moved, view.citizen_count()])
	check(visible > 60, "and most are out in the streets: %d" % visible)
	check_eq(in_river, 0, "nobody walks in the river")
	check_eq(off_ground, 0, "everyone stays at ground height")
	# paused: nothing moves
	var time := view.animation_time()
	var frozen := view.agent_position(3)
	view.time_scale_override = 0.0
	view._process(0.2)
	view._process(0.2)
	check_eq(view.animation_time(), time, "the animation clock stops with the game")
	check(view.agent_position(3) == frozen)
	view.time_scale_override = 2.0
	view._process(0.1)
	check_near(view.animation_time() - time, 0.2, 0.001, "and runs with the game speed")
	# population changes resize the crowd (coalesced: applied by the next pending run)
	sim.population = 60
	sim.population_changed.emit(60)
	check_eq(view.citizen_count(), 150, "not rebuilt inside the signal")
	view._run_pending()
	check_eq(view.citizen_count(), 45)
	var rebuilds := view.rebuilds_total
	# a burst of building events costs one rebuild
	var extra: Array[BuildingInstance] = []
	for k in 6:
		extra.append(sim.place(&"house", 44 + (k % 3) * 3, 14 + (k / 3) * 4))
	sim.workforce_changed.emit()
	view._run_pending()
	check_eq(view.rebuilds_total, rebuilds + 1, "one rebuild for the burst")
	sim.workforce_changed.emit()
	view._run_pending()
	check_eq(view.rebuilds_total, rebuilds + 1, "nothing changed: no rebuild")
	(sim.buildings[extra[0].id] as BuildingInstance).workers = 2
	sim.day_advanced.emit(1)
	view._run_pending()
	check_eq(view.rebuilds_total, rebuilds + 2, "silent workforce changes are noticed on the next day")
	for b in extra:
		sim.remove(b)
	view._run_pending()
	view.fast_forward(5.0)
	check_eq(view.citizen_count(), 45, "still everyone after their houses were removed")
	# moods
	sim.striking = true
	sim.day_advanced.emit(2)
	check_eq(view.mood(), Logic.MOOD_STRIKE)
	var protesters := 0
	for i in view.citizen_count():
		if view.agent_role(i) == Logic.Role.PROTESTER:
			protesters += 1
	check(protesters > 5, "strikers: %d" % protesters)
	sim.striking = false
	sim.starving = true
	sim.day_advanced.emit(3)
	check_eq(view.mood(), Logic.MOOD_STARVING)
	var t0 := view.animation_time()
	view.time_scale_override = 1.0
	view._process(0.2)
	check_near(view.animation_time() - t0, 0.2 * CitizenView.STARVING_PACE, 0.001, "famine slows the streets")
	sim.starving = false
	grid.flood_level = 1.4
	grid.notify_changed(&"flood")
	check_eq(view.mood(), Logic.MOOD_DELUGE)
	view.fast_forward(60.0)
	var drowned := 0
	for i in view.citizen_count():
		var p := view.agent_position(i)
		if view.agent_visible(i) and grid.is_submerged(int(floor(p.x)), int(floor(p.z))):
			drowned += 1
		check_eq(view.agent_role(i), Logic.Role.REFUGEE)
	check_eq(drowned, 0, "after a minute everyone stands on dry ground")
	grid.flood_level = -0.25
	grid.notify_changed(&"flood")
	# garrison
	sim.military.roster = {"levy": 10, "phalanx": 6, "battle_cart": 1}
	sim.military.roster_changed.emit()
	view._run_pending()
	check_eq(view.garrison_count(), 8, "half the infantry stands guard")
	view.max_garrison = 3
	view._rebuild()
	check_eq(view.garrison_count(), 3, "capped")
	# cap and unbinding
	sim.population = 5000
	view.set_max_citizens(64)
	check_eq(view.citizen_count(), 64)
	view.setup(null)
	check_eq(view.citizen_count(), 0)
	sim.population_changed.emit(10)
	view._process(0.1)
	view.free()


func test_river_traffic_follows_the_river() -> void:
	var sim := _town()
	var view := CitizenView.new()
	view.time_scale_override = 1.0
	view.setup(sim)
	var traffic := view.traffic
	check_eq(traffic.boat_count(), traffic.drifters, "reed barges drift on the river")
	check_eq(traffic.trader_count(), 0)
	var before: Array[Vector3] = []
	for i in traffic.boat_count():
		before.append(traffic.boat_position(i))
		check(sim.grid.is_river(int(floor(before[i].x)), int(floor(before[i].z))), "boat %d floats on the river: %s" % [i, before[i]])
		check(absf(before[i].y - WorldSpace.water_y(sim.grid.flood_level)) < 0.3, "at the water surface")
	view.fast_forward(4.0)
	for i in traffic.drifters:
		var p := traffic.boat_position(i)
		check(p.x > before[i].x + 0.5 or p.x < before[i].x - 20.0, "boat %d drifts downstream (east here): %.1f -> %.1f" % [i, before[i].x, p.x])
	# trade barges call at the quay
	check(traffic.dispatch_trader(true), "a quay to call at")
	check_eq(traffic.trader_count(), 1)
	traffic.max_traders = 1
	check(not traffic.dispatch_trader(true), "the river is not jammed with traders")
	var moored := false
	var quay_x := 31.5
	for step in 400:
		view.fast_forward(0.5)
		if traffic.trader_count() == 0:
			break
		var p := traffic.boat_position(traffic.boat_count() - 1)
		check(sim.grid.is_river(clampi(int(floor(p.x)), 0, 63), clampi(int(floor(p.z)), 0, 63)), "the trader stays on the water: %s" % p)
		if absf(p.x - quay_x) < 0.6 and p.z < RIVER_TOP + 2.2:
			moored = true
	check(moored, "the trader moors beside the quay")
	check_eq(traffic.trader_count(), 0, "and sails away again")
	# voyages reported by the regional layer: barges only for those that go by water
	traffic.max_traders = 3
	sim.region.expedition_departed.emit({"id": 1, "route": "land", "river_side": ""})
	sim.region.expedition_departed.emit({"id": 2, "route": "envoy", "river_side": "upstream"})
	check_eq(traffic.trader_count(), 0, "caravans and envoys do not take a barge")
	sim.region.expedition_departed.emit({"id": 3, "route": "water", "river_side": "downstream"})
	check_eq(traffic.trader_count(), 1, "a voyage by water casts off from the quay")
	sim.region.expedition_returned.emit({"id": 1, "route": "land", "river_side": ""})
	check_eq(traffic.trader_count(), 1)
	sim.region.expedition_returned.emit({"id": 3, "route": "water", "river_side": "downstream"})
	check_eq(traffic.trader_count(), 2, "and a barge comes home when it returns")
	# a voyage that started without a signal (loaded save) is noticed on the next day
	sim.region.active = [{"id": 7, "route": "water", "river_side": "upstream"}, {"id": 8, "route": "land"}]
	sim.day = 5
	sim.day_advanced.emit(5)
	check_eq(traffic.trader_count(), 3, "only the voyage by water is picked up")
	sim.day_advanced.emit(5)
	check_eq(traffic.trader_count(), 3, "once")
	# the water rises: boats rise with it
	sim.grid.flood_level = 1.0
	sim.grid.notify_changed(&"flood")
	view.time_scale_override = 0.0
	for step in 60:
		view._process(0.1)
	check(absf(traffic.boat_position(0).y - WorldSpace.water_y(1.0)) < 0.3, "boats float at the flood level, even while paused")
	# no quay: no traders, no crash
	for b: BuildingInstance in sim.buildings.values():
		if b.type == &"quay":
			sim.remove(b)
	traffic.max_traders = 3
	check(not traffic.dispatch_trader(true))
	view.free()
