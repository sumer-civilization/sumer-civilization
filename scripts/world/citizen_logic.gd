extends RefCounted
## Pure logic of the living-citizens layer (no nodes, no autoloads, no randomness beyond
## seeded integer hashes), so it can be tested headlessly:
##
##   * `target_count()`     how many villagers a population shows
##   * `survey()`           a `Town`: the slice of the building list the citizens need, plus
##                          a walkability map of the basin
##   * `assign_roles()`     who does what, from the workforce the sim put in each building
##   * `plan_leg()`         where an agent goes next (its role's little loop of errands)
##   * `find_route()`       a straight / L / Z shaped tile route that avoids water, walls and
##                          buildings where a simple detour exists
##   * `expand_route()`     the route as 3D waypoints that step up and down the terraces
##
## Movement is cosmetic (GDD 2.2: no pathfinding softlocks): a route that would have to
## cross the river or flooded land is reported as `blocked` and the view lets the villager
## slip indoors and reappear instead.

const BasinGrid := preload("res://scripts/sim/basin_grid.gd")
const ContentDB := preload("res://scripts/sim/content_db.gd")
const WorldSpace := preload("res://scripts/world/world_space.gd")
const VoxelModel := preload("res://scripts/voxel/voxel_model.gd")
const Models := preload("res://scripts/voxel/models.gd")
const Citizens := preload("res://scripts/voxel/models/citizens.gd")
const CitizenMesh := preload("res://scripts/voxel/citizen_mesh.gd")

enum Role {
	IDLE, CHILD, FARMER, BRICK_HAULER, REED_CARRIER, WATER_CARRIER, BUILDER, SCRIBE, PORTER,
	PRIEST, FESTIVAL, PROTESTER, REFUGEE,
}
const ROLE_NAMES: Array[String] = [
	"idle", "child", "farmer", "brick_hauler", "reed_carrier", "water_carrier", "builder",
	"scribe", "porter", "priest", "festival", "protester", "refugee",
]

## Walkability classes of a tile.
enum Walk { OPEN = 0, FIELD = 1, GATE = 2, CANAL = 3, BUILDING = 4, WALL = 5, RIVER = 6 }
const WALK_COST: Array[float] = [1.0, 1.15, 0.9, 7.0, 30.0, 60.0, 400.0]
const SUBMERGED_COST := 1000.0
## A route costing this much crosses the river or flooded land somewhere.
const BLOCK_COST := 400.0
const STEP_COST := 0.3

## Villagers shown per citizen and the default cap (GDD: 100-400).
const VISIBLE_SHARE := 0.75
const DEFAULT_CAP := 400
## Share of the visible villagers that may be busy with jobs; the rest idle near home.
const WORK_SHARE := 0.72
## Citizens wading a canal sink this far below the bank.
const CANAL_WADE := 0.2
## Distance from a terrace edge at which a step up / down starts and ends.
const STEP_EDGE := 0.2
const BASE_SPEED := 0.95

## Free standing spots on the brewery's festival plaza, in model voxels (24 x 24, rot 0).
const PLAZA_SPOTS: Array[Vector2] = [
	Vector2(9.5, 13.5), Vector2(14.5, 14.0), Vector2(9.0, 17.5), Vector2(14.5, 18.0),
	Vector2(12.0, 18.8), Vector2(5.5, 21.8), Vector2(17.5, 19.8), Vector2(16.5, 22.4),
	Vector2(8.5, 22.6), Vector2(12.5, 12.5),
]
const PLAZA_HEIGHT := 0.125

const MOOD_STRIKE := 1
const MOOD_STARVING := 2
const MOOD_DELUGE := 4


## One building, reduced to what the citizens care about.
class Site:
	extends RefCounted
	var id := 0
	var type: StringName = &""
	var rect := Rect2i()
	var rot := 0
	var level := 1
	var workers := 0
	var builders := 0
	var operational := true
	var construction := false
	var elevation := 0

	func center() -> Vector2:
		return Vector2(rect.position) + Vector2(rect.size) * 0.5

	func center_tile() -> Vector2i:
		return rect.position + rect.size / 2


## Everything the planner needs to know about the settlement.
class Town:
	extends RefCounted
	var sites: Dictionary = {}            ## id -> Site
	var by_type: Dictionary = {}          ## type -> Array of Site, ascending id
	var ordered: Array = []               ## every Site, ascending id
	var walk := PackedByteArray()         ## Walk class per tile
	var gate_columns := PackedInt32Array()
	var gate_rows := PackedInt32Array()
	var center := Vector2i(32, 32)
	var high_ground := Vector2i(-1, -1)   ## driest free tile near the town (refuge)
	var has_channels := false
	var signature := 0

	func of_type(type: StringName) -> Array:
		return by_type.get(type, [])

	func site(id: int) -> Site:
		return sites.get(id)

	func first(type: StringName) -> Site:
		var list: Array = by_type.get(type, [])
		return list[0] if not list.is_empty() else null


## Where an agent goes next.
class Leg:
	extends RefCounted
	var access := Vector2i.ZERO     ## tile the route ends on
	var goal := Vector3.ZERO        ## exact standing point
	var face := 0.0                 ## yaw while standing there
	var carry := 0                  ## Citizens.Carry on the way
	var dwell := 1.0                ## seconds spent at the goal
	var pose := 0                   ## CitizenMesh.Pose while standing
	var hide := false               ## goes indoors on arrival
	var speed := 1.0                ## walking speed multiplier
	var next_phase := 0


## A candidate tile route: up to four corner tiles.
class Route:
	extends RefCounted
	var px := PackedInt32Array([0, 0, 0, 0])
	var py := PackedInt32Array([0, 0, 0, 0])
	var n := 0
	var cost := 0.0
	var blocked := false


# --- Counts --------------------------------------------------------------------------------

## Number of villagers to show for a population.
static func target_count(population: int, cap: int = DEFAULT_CAP) -> int:
	if population <= 0:
		return 0
	return mini(maxi(int(round(population * VISIBLE_SHARE)), mini(population, 6)), maxi(cap, 0))


# --- Survey --------------------------------------------------------------------------------

## Footprint rect of a building; falls back to the model registry for types that are not
## in data/buildings.json.
static func rect_of(b) -> Rect2i:
	var def := ContentDB.building(b.type)
	var size: Vector2i
	if def.is_empty():
		size = Models.footprint_tiles(b.type)
		if int(b.rot) % 2 == 1:
			size = Vector2i(size.y, size.x)
	else:
		size = b.footprint(def)
	return Rect2i(Vector2i(b.x, b.y), size)


## Builds the Town from a grid and the sim's `buildings` (Dictionary id -> BuildingInstance,
## or an Array of them).
static func survey(grid: BasinGrid, buildings) -> Town:
	var town := Town.new()
	var list: Array = buildings.values() if buildings is Dictionary else buildings
	var ids: Array = []
	var by_id := {}
	for b in list:
		ids.append(int(b.id))
		by_id[int(b.id)] = b
	ids.sort()
	var size := BasinGrid.SIZE
	var walk := PackedByteArray()
	walk.resize(BasinGrid.TILE_COUNT)
	for i in BasinGrid.TILE_COUNT:
		if grid.river[i] != 0:
			walk[i] = Walk.RIVER
			town.has_channels = true
		elif grid.canal[i] != 0:
			walk[i] = Walk.CANAL
			town.has_channels = true
	var sum := Vector2.ZERO
	var counted := 0
	var signature := ids.size()
	for id: int in ids:
		var b = by_id[id]
		var s := Site.new()
		s.id = id
		s.type = b.type
		s.rect = rect_of(b)
		s.rot = posmod(int(b.rot), 4)
		s.level = int(b.level)
		s.workers = int(b.workers)
		s.builders = int(b.builders)
		s.operational = b.is_operational()
		s.construction = b.is_construction_site()
		var klass := Walk.BUILDING
		match s.type:
			&"rampart": klass = Walk.WALL
			&"lapis_gate": klass = Walk.GATE if not s.construction or float(b.progress) >= 1.0 else Walk.WALL
			&"barley_terrace": klass = Walk.FIELD
		var elev := 0
		for ty in range(maxi(s.rect.position.y, 0), mini(s.rect.end.y, size)):
			for tx in range(maxi(s.rect.position.x, 0), mini(s.rect.end.x, size)):
				var i := ty * size + tx
				elev = maxi(elev, grid.elevation[i])
				if walk[i] < Walk.CANAL or klass == Walk.GATE:
					walk[i] = klass
		s.elevation = elev
		town.sites[id] = s
		town.ordered.append(s)
		if not town.by_type.has(s.type):
			town.by_type[s.type] = []
		town.by_type[s.type].append(s)
		if s.type == &"lapis_gate":
			if not town.gate_columns.has(s.rect.position.x):
				town.gate_columns.append(s.rect.position.x)
			if not town.gate_rows.has(s.rect.position.y):
				town.gate_rows.append(s.rect.position.y)
		elif s.type != &"rampart":
			sum += s.center()
			counted += 1
		signature = (signature * 31 + id * 7 + s.workers * 3 + s.builders * 13 + (17 if s.construction else 0) + (5 if s.operational else 0)) & 0x3FFFFFFF
	if counted > 0:
		town.center = Vector2i(sum / float(counted))
	town.walk = walk
	town.signature = signature
	refresh_refuge(town, grid)
	return town


## Cheap fingerprint of the facts `survey` + `assign_roles` depend on, to detect changes the
## sim makes without a signal (workers, builders, construction finishing).
static func signature_of(buildings: Dictionary) -> int:
	var sig := buildings.size()
	var acc := 0
	for b in buildings.values():
		acc += int(b.id) * (7 + int(b.workers) * 3 + int(b.builders) * 13 + (17 if b.is_construction_site() else 0) + (5 if b.is_operational() else 0))
	return (sig * 1000003 + acc) & 0x3FFFFFFF


## Finds the refuge of last resort: the highest dry free tile, the nearer to the town the
## better. Call again when the flood level moves.
static func refresh_refuge(town: Town, grid: BasinGrid) -> void:
	var size := BasinGrid.SIZE
	var best := -1.0e9
	var best_tile := Vector2i(-1, -1)
	var flood := grid.flood_level
	for y in size:
		for x in size:
			var i := y * size + x
			if town.walk[i] > Walk.GATE:
				continue
			var e := float(grid.elevation[i])
			if flood > e:
				continue
			var score := e * 14.0 - float(absi(x - town.center.x) + absi(y - town.center.y))
			if score > best:
				best = score
				best_tile = Vector2i(x, y)
	town.high_ground = best_tile


# --- Roles ---------------------------------------------------------------------------------

static func _hash(a: int, b: int, c: int) -> int:
	return VoxelModel.hash3(a, b, c, 7919)


static func _rand(a: int, b: int, c: int) -> float:
	return float(VoxelModel.hash3(a, b, c, 7919) & 0xFFFF) / 65536.0


## Villagers a staffed building sends out per worker, and the role they take.
static func _job_of(type: StringName) -> Vector2:
	match type:
		&"barley_terrace": return Vector2(Role.FARMER, 0.75)
		&"kiln": return Vector2(Role.BRICK_HAULER, 0.75)
		&"reed_yard": return Vector2(Role.REED_CARRIER, 0.75)
		&"edubba": return Vector2(Role.SCRIBE, 0.8)
		&"ziggurat": return Vector2(Role.PRIEST, 0.4)
		&"foundry", &"quay", &"granary", &"infirmary": return Vector2(Role.PORTER, 0.5)
		&"brewery": return Vector2(Role.PORTER, 0.35)
	return Vector2(Role.PORTER, 0.0)


## Decides what each of `count` villagers does. Returns
## { "role": PackedByteArray, "work": PackedInt32Array, "home": PackedInt32Array } where
## `work` / `home` are building ids (0 = none). Deterministic for a town and a count: jobs
## follow the workers and builders the sim assigned, in building id order.
static func assign_roles(town: Town, count: int) -> Dictionary:
	var roles := PackedByteArray()
	var work := PackedInt32Array()
	var home := PackedInt32Array()
	roles.resize(count)
	work.resize(count)
	home.resize(count)
	var out := {"role": roles, "work": work, "home": home}
	if count <= 0:
		return out
	# demands: [role, building id, villagers wanted]
	var demands: Array = []
	var total := 0.0
	for s: Site in town.ordered:
		var want := 0.0
		var role := Role.PORTER
		if s.construction:
			if s.builders > 0:
				role = Role.BUILDER
				want = maxf(1.0, s.builders * 0.8)
		elif s.operational and s.workers > 0:
			var job := _job_of(s.type)
			role = int(job.x)
			want = s.workers * job.y
		if want > 0.0:
			demands.append([role, s.id, want])
			total += want
		if s.type == &"brewery" and s.operational and not s.construction and s.workers > 0:
			var revellers := minf(10.0, 3.0 + count * 0.03)
			demands.append([Role.FESTIVAL, s.id, revellers])
			total += revellers
	var houses: Array = town.of_type(&"house")
	if town.has_channels and not houses.is_empty():
		var carriers := clampf(houses.size() * 0.5, 1.0, 14.0)
		demands.append([Role.WATER_CARRIER, 0, carriers])
		total += carriers
	var budget := count * WORK_SHARE
	var share := 1.0 if total <= budget else budget / total
	var n := 0
	var running := 0.0
	var nearest_cache := {}
	for demand: Array in demands:
		running += float(demand[2]) * share
		var until := mini(int(round(running)), count)
		var k := 0
		while n < until:
			roles[n] = demand[0]
			work[n] = demand[1]
			home[n] = _home_for(town, houses, demand[1], n, k, nearest_cache)
			n += 1
			k += 1
	# everyone else: idlers and children around the houses, bigger houses hold more
	var weights := 0
	for h: Site in houses:
		weights += maxi(h.level, 1)
	var j := 0
	while n < count:
		roles[n] = Role.CHILD if j % 3 == 2 else Role.IDLE
		work[n] = 0
		if weights > 0:
			var pick := _hash(n, 3, weights) % weights
			for h: Site in houses:
				pick -= maxi(h.level, 1)
				if pick < 0:
					home[n] = h.id
					break
		n += 1
		j += 1
	return out


## Home of a worker: one of the two houses nearest to its workplace (any house when it has
## no workplace).
static func _home_for(town: Town, houses: Array, work_id: int, agent: int, slot: int, cache: Dictionary) -> int:
	if houses.is_empty():
		return 0
	var w: Site = town.site(work_id)
	if w == null:
		return (houses[_hash(agent, 5, 1) % houses.size()] as Site).id
	if not cache.has(work_id):
		var best := 0
		var second := 0
		var best_d := 1.0e9
		var second_d := 1.0e9
		var c := w.center()
		for h: Site in houses:
			var d := c.distance_squared_to(h.center())
			if d < best_d:
				second = best
				second_d = best_d
				best = h.id
				best_d = d
			elif d < second_d:
				second = h.id
				second_d = d
		cache[work_id] = [best, second if second != 0 else best]
	return cache[work_id][slot % 2]


## How many villagers hold each role: role name -> count.
static func role_counts(roles: PackedByteArray, count: int = -1) -> Dictionary:
	var out := {}
	var n := roles.size() if count < 0 else mini(count, roles.size())
	for i in n:
		var key := ROLE_NAMES[roles[i]]
		out[key] = int(out.get(key, 0)) + 1
	return out


## The role an agent actually plays under the city's mood: striking workers stand in knots,
## everyone flees a flood.
static func effective_role(role: int, mood: int, agent_seed: int = 0) -> int:
	if (mood & MOOD_DELUGE) != 0:
		return Role.REFUGEE
	if (mood & MOOD_STRIKE) != 0:
		match role:
			Role.BRICK_HAULER, Role.REED_CARRIER, Role.BUILDER, Role.PORTER, Role.SCRIBE, Role.FESTIVAL:
				return Role.PROTESTER
			Role.IDLE:
				return Role.PROTESTER if agent_seed % 2 == 0 else Role.IDLE
	return role


## Vector3i(body variant, tint index, scale in percent) of a villager.
static func look_of(role: int, agent_seed: int) -> Vector3i:
	var h := _hash(agent_seed, 11, role)
	var variant: int = [Citizens.Body.VILLAGER, Citizens.Body.WOMAN, Citizens.Body.LABOURER, Citizens.Body.VILLAGER, Citizens.Body.WOMAN][h % 5]
	var common: Array[int] = [CitizenMesh.TINT_OCHRE, CitizenMesh.TINT_OCHRE, CitizenMesh.TINT_TAN, CitizenMesh.TINT_WHITE, CitizenMesh.TINT_REED, CitizenMesh.TINT_OCHRE, CitizenMesh.TINT_GREY, CitizenMesh.TINT_RED]
	var tint := common[(h >> 4) % common.size()]
	var scale := 86 + (h >> 9) % 14
	match role:
		Role.BRICK_HAULER, Role.BUILDER, Role.REED_CARRIER:
			variant = Citizens.Body.LABOURER if (h & 3) != 0 else Citizens.Body.VILLAGER
		Role.FARMER:
			if variant == Citizens.Body.WOMAN and (h & 1) == 0:
				variant = Citizens.Body.LABOURER
		Role.WATER_CARRIER:
			variant = Citizens.Body.WOMAN if (h & 3) != 0 else Citizens.Body.VILLAGER
		Role.SCRIBE:
			variant = Citizens.Body.ROBED
			tint = CitizenMesh.TINT_LAPIS if (h & 1) == 0 else CitizenMesh.TINT_WHITE
		Role.PRIEST:
			variant = Citizens.Body.ROBED
			tint = CitizenMesh.TINT_WHITE
		Role.CHILD:
			variant = Citizens.Body.VILLAGER if (h & 1) == 0 else Citizens.Body.WOMAN
			scale = 58 + (h >> 9) % 10
	return Vector3i(variant, tint, scale)


# --- Tiles ---------------------------------------------------------------------------------

## True when a villager may stand on the tile: dry open ground, a field or a gate passage.
static func is_free(town: Town, grid: BasinGrid, x: int, y: int) -> bool:
	if x < 0 or y < 0 or x >= BasinGrid.SIZE or y >= BasinGrid.SIZE:
		return false
	var i := y * BasinGrid.SIZE + x
	return town.walk[i] <= Walk.GATE and grid.flood_level <= float(grid.elevation[i])


## Height a villager walks at on a tile.
static func walk_height(town: Town, grid: BasinGrid, x: int, y: int) -> float:
	var i := clampi(y, 0, BasinGrid.SIZE - 1) * BasinGrid.SIZE + clampi(x, 0, BasinGrid.SIZE - 1)
	var h := WorldSpace.surface_y(grid.elevation[i])
	if town.walk[i] == Walk.CANAL:
		h -= CANAL_WADE
	return h


## The free tile on the ring just outside `rect` that is nearest to `toward` (ties broken by
## `salt`). Falls back to the nearest ring tile inside the map when none is free.
static func access_tile(town: Town, grid: BasinGrid, rect: Rect2i, toward: Vector2i, salt: int = 0) -> Vector2i:
	var best := Vector2i(-1, -1)
	var best_score := 1.0e9
	var fallback := Vector2i(clampi(rect.position.x - 1, 0, BasinGrid.SIZE - 1), clampi(rect.position.y, 0, BasinGrid.SIZE - 1))
	var fallback_score := 1.0e9
	var x0 := rect.position.x - 1
	var y0 := rect.position.y - 1
	var x1 := rect.end.x
	var y1 := rect.end.y
	for y in range(y0, y1 + 1):
		var edge_row := y == y0 or y == y1
		var x := x0
		while x <= x1:
			if x >= 0 and y >= 0 and x < BasinGrid.SIZE and y < BasinGrid.SIZE:
				var corner := edge_row and (x == x0 or x == x1)
				var score := float(absi(x - toward.x) + absi(y - toward.y)) + (0.75 if corner else 0.0) + float(_hash(x, y, salt) & 0xFF) / 512.0
				if score < fallback_score:
					fallback_score = score
					fallback = Vector2i(x, y)
				if score < best_score and is_free(town, grid, x, y):
					best_score = score
					best = Vector2i(x, y)
			# only the two end columns on the rows between the top and bottom edge
			x += 1 if edge_row or x == x1 else (x1 - x0)
	return best if best.x >= 0 else fallback


## Tile just outside the middle of a building's front (the side its model faces).
static func front_tile(site: Site) -> Vector2i:
	var c := site.center_tile()
	match site.rot:
		0: return Vector2i(c.x, site.rect.end.y)
		1: return Vector2i(site.rect.position.x - 1, c.y)
		2: return Vector2i(c.x, site.rect.position.y - 1)
	return Vector2i(site.rect.end.x, c.y)


## Rotates a point of a building model (tiles, relative to the footprint centre) by the
## building's quarter turns (clockwise seen from above; front +Z -> -X).
static func rotate_local(p: Vector2, turns: int) -> Vector2:
	match posmod(turns, 4):
		1: return Vector2(-p.y, p.x)
		2: return Vector2(-p.x, -p.y)
		3: return Vector2(p.y, -p.x)
	return p


# --- Legs ----------------------------------------------------------------------------------

static func _ground(town: Town, grid: BasinGrid, x: float, z: float) -> float:
	return walk_height(town, grid, int(floor(x)), int(floor(z)))


## Stand just outside `site`, on the side nearest `from`. `inset` moves the point from the
## access tile's centre towards the building (0.5 = touching the wall).
static func _goal_edge(town: Town, grid: BasinGrid, site: Site, from: Vector2i, h: int, inset: float, leg: Leg) -> void:
	var t := access_tile(town, grid, site.rect, from, h & 0xFF)
	leg.access = t
	var p := Vector2(t.x + 0.5, t.y + 0.5)
	# direction into the building: towards the nearest point of the rect
	var near := Vector2(clampf(p.x, site.rect.position.x, site.rect.end.x), clampf(p.y, site.rect.position.y, site.rect.end.y))
	var dir := near - p
	var into := dir.normalized() if dir.length_squared() > 0.0001 else Vector2(0, 1)
	var side := Vector2(-into.y, into.x)
	var jitter := (float((h >> 8) & 0xFF) / 255.0 - 0.5) * 0.6
	p += into * inset + side * jitter
	leg.goal = Vector3(p.x, WorldSpace.surface_y(grid.elevation_at(t.x, t.y)), p.y)
	leg.face = atan2(into.x, into.y)


## Stand on a free tile (jittered inside it).
static func _goal_tile(town: Town, grid: BasinGrid, tile: Vector2i, h: int, leg: Leg) -> void:
	var t := Vector2i(clampi(tile.x, 0, BasinGrid.SIZE - 1), clampi(tile.y, 0, BasinGrid.SIZE - 1))
	leg.access = t
	var px := t.x + 0.5 + (float(h & 0xFF) / 255.0 - 0.5) * 0.6
	var pz := t.y + 0.5 + (float((h >> 8) & 0xFF) / 255.0 - 0.5) * 0.6
	leg.goal = Vector3(px, walk_height(town, grid, t.x, t.y), pz)
	leg.face = float((h >> 16) & 0xFF) / 255.0 * TAU


## Loiter on a free tile within two tiles of a building.
static func _goal_loiter(town: Town, grid: BasinGrid, site: Site, from: Vector2i, h: int, leg: Leg) -> void:
	var r := site.rect.grow(2)
	for attempt in 5:
		var hh := _hash(h, attempt, 21)
		var x := r.position.x + hh % r.size.x
		var y := r.position.y + (hh >> 8) % r.size.y
		if site.rect.has_point(Vector2i(x, y)) or not is_free(town, grid, x, y):
			continue
		_goal_tile(town, grid, Vector2i(x, y), hh >> 3, leg)
		return
	_goal_edge(town, grid, site, from, h, 0.0, leg)


## Stand in a knot around a tile (protests, refugees): up to ~1.6 tiles from its centre.
static func _goal_knot(town: Town, grid: BasinGrid, tile: Vector2i, h: int, leg: Leg) -> void:
	var angle := float(h & 0xFFF) / 4096.0 * TAU
	var radius := 0.25 + float((h >> 12) & 0xFF) / 255.0 * 1.45
	var p := Vector2(tile.x + 0.5 + cos(angle) * radius, tile.y + 0.5 + sin(angle) * radius)
	var t := Vector2i(int(floor(p.x)), int(floor(p.y)))
	if not is_free(town, grid, t.x, t.y):
		t = tile
		p = Vector2(tile.x + 0.5 + cos(angle) * 0.3, tile.y + 0.5 + sin(angle) * 0.3)
	leg.access = Vector2i(clampi(t.x, 0, BasinGrid.SIZE - 1), clampi(t.y, 0, BasinGrid.SIZE - 1))
	leg.goal = Vector3(p.x, walk_height(town, grid, leg.access.x, leg.access.y), p.y)
	# face the middle of the knot
	leg.face = atan2(tile.x + 0.5 - p.x, tile.y + 0.5 - p.y)


## A point inside a building's footprint (fields, plaza), reached from its edge.
static func _goal_inside(town: Town, grid: BasinGrid, site: Site, from: Vector2i, local: Vector2, lift: float, h: int, leg: Leg) -> void:
	var c := site.center()
	var p := c + local
	leg.access = access_tile(town, grid, site.rect, from, h & 0xFF)
	leg.goal = Vector3(p.x, WorldSpace.surface_y(site.elevation) + lift, p.y)
	leg.face = float((h >> 10) & 0xFF) / 255.0 * TAU


static func home_site(town: Town, home: int, work: int) -> Site:
	var s: Site = town.site(home)
	if s == null:
		s = town.site(work)
	if s == null:
		s = town.first(&"house")
	if s == null:
		s = town.first(&"ziggurat")
	if s == null and not town.ordered.is_empty():
		s = town.ordered[0]
	return s


## Go home (any building works) and step indoors for a while.
static func plan_rest(town: Town, grid: BasinGrid, home: Site, from: Vector2i, h: int, leg: Leg) -> void:
	if home == null:
		_goal_tile(town, grid, town.center, h, leg)
		return
	_goal_edge(town, grid, home, from, h, 0.42, leg)
	leg.hide = home.type == &"house" or home.type == &"granary"


## The site of `types` nearest to `near`; with `spread` > 1 the hash picks among that many
## nearest ones for variety.
static func _nearest(town: Town, types: Array, near: Vector2, h: int, spread: int = 1) -> Site:
	var cands: Array = []
	for type: StringName in types:
		cands.append_array(town.of_type(type))
	return _pick_near(cands, near, h, spread)


## A construction site near `near` (buildings before stretches of rampart).
static func _construction_near(town: Town, near: Vector2, h: int) -> Site:
	var cands: Array = []
	for s: Site in town.ordered:
		if s.construction and s.type != &"rampart":
			cands.append(s)
	if cands.is_empty():
		for s: Site in town.ordered:
			if s.construction:
				cands.append(s)
	return _pick_near(cands, near, h, 2)


static func _pick_near(cands: Array, near: Vector2, h: int, spread: int) -> Site:
	if cands.is_empty():
		return null
	var want := posmod(h, mini(maxi(spread, 1), cands.size()))
	var chosen: Site = null
	var floor_d := -1.0
	var floor_id := -1
	# selection of the (want + 1)-th nearest, ordered by (distance, id)
	for k in want + 1:
		var best: Site = null
		var best_d := 1.0e18
		for s: Site in cands:
			var d := near.distance_squared_to(s.center())
			if d < floor_d or (d == floor_d and s.id <= floor_id):
				continue
			if d < best_d or (d == best_d and s.id < best.id):
				best = s
				best_d = d
		if best == null:
			break
		chosen = best
		floor_d = best_d
		floor_id = best.id
	return chosen


## Where the crowd gathers in a strike: the brewery plaza front, else the ziggurat forecourt.
static func gather_tile(town: Town, grid: BasinGrid, pick: int = 0) -> Vector2i:
	var spots: Array = []
	for type: StringName in [&"brewery", &"ziggurat"]:
		var s: Site = town.first(type)
		if s != null:
			var f := front_tile(s)
			if not is_free(town, grid, f.x, f.y):
				f = access_tile(town, grid, s.rect, f, 1)
			spots.append(f)
	if spots.is_empty():
		return town.center
	return spots[pick % spots.size()]


## Where to flee from the flood: the ziggurat, the Great Barge, or the highest dry ground.
static func refuge_tile(town: Town, grid: BasinGrid, h: int) -> Vector2i:
	var options: Array = []
	var flood := grid.flood_level
	var zig: Site = town.first(&"ziggurat")
	if zig != null and flood <= float(zig.elevation):
		var c := zig.center()
		var angle := float(h & 0xFF) / 255.0 * TAU
		var toward := Vector2i(int(c.x + cos(angle) * 12.0), int(c.y + sin(angle) * 12.0))
		var t := access_tile(town, grid, zig.rect, toward, h & 0xFF)
		if is_free(town, grid, t.x, t.y):
			options.append(t)
			options.append(t)
	var ark: Site = town.first(&"great_barge")
	if ark != null:
		# the landward side of the slip, if it is still dry
		var back := ark.center_tile() * 2 - front_tile(ark)
		var t := access_tile(town, grid, ark.rect, back, h & 0xFF)
		if is_free(town, grid, t.x, t.y):
			options.append(t)
	if options.is_empty() or (h >> 8) % 5 == 0:
		if town.high_ground.x >= 0:
			options.append(town.high_ground)
	if options.is_empty():
		return town.center
	return options[(h >> 11) % options.size()]


## Plans the next errand of an agent into `leg`. `from` is the tile it stands on, `phase`
## its position in the role's loop, `trip` a counter that varies the hashes.
static func plan_leg(town: Town, grid: BasinGrid, role: int, work_id: int, home_id: int, phase: int, agent_seed: int, trip: int, from: Vector2i, leg: Leg) -> void:
	var h := _hash(agent_seed, trip, phase)
	var r := float(h & 0xFFFF) / 65536.0
	var work: Site = town.site(work_id)
	var home: Site = home_site(town, home_id, work_id)
	leg.carry = Citizens.Carry.NONE
	leg.pose = CitizenMesh.Pose.NORMAL
	leg.hide = false
	leg.speed = 1.0
	leg.dwell = 2.0 + r * 3.0
	leg.next_phase = phase + 1
	if home == null:
		_goal_tile(town, grid, town.center, h, leg)
		leg.next_phase = 0
		return
	if work == null and role != Role.IDLE and role != Role.CHILD and role != Role.WATER_CARRIER and role != Role.PROTESTER and role != Role.REFUGEE:
		role = Role.IDLE
	match role:
		Role.FARMER:
			if phase % 2 == 0:
				var inset := Vector2(work.rect.size) * 0.5 - Vector2(0.55, 0.55)
				var local := Vector2((float((h >> 4) & 0xFF) / 255.0 * 2.0 - 1.0) * inset.x, (float((h >> 12) & 0xFF) / 255.0 * 2.0 - 1.0) * inset.y)
				_goal_inside(town, grid, work, from, local, 0.0, h, leg)
				leg.carry = Citizens.Carry.TOOL
				leg.pose = CitizenMesh.Pose.WORK
				leg.dwell = 5.0 + r * 5.0
			else:
				var store: Site = _nearest(town, [&"granary"], work.center(), h)
				if store == null or not store.operational:
					store = home
				plan_rest(town, grid, store, from, h, leg)
				leg.carry = Citizens.Carry.SHEAF
				leg.dwell = 1.5 + r * 2.5
				leg.speed = 0.85
		Role.BRICK_HAULER:
			if phase % 2 == 0:
				_goal_edge(town, grid, work, from, h, 0.3, leg)
				leg.pose = CitizenMesh.Pose.WORK
				leg.dwell = 1.5 + r * 2.0
			else:
				var target: Site = _construction_near(town, work.center(), h >> 5)
				if target == null:
					target = _nearest(town, [&"ziggurat", &"granary", &"house"], work.center(), h >> 5, 3)
				if target == null:
					target = home
				_goal_edge(town, grid, target, from, h, 0.3, leg)
				leg.carry = Citizens.Carry.BRICKS
				leg.dwell = 1.0 + r
				leg.speed = 0.85
		Role.REED_CARRIER:
			if phase % 2 == 0:
				_goal_edge(town, grid, work, from, h, 0.3, leg)
				leg.pose = CitizenMesh.Pose.WORK
				leg.dwell = 2.0 + r * 2.0
			else:
				var target: Site = town.first(&"great_barge")
				if target == null or (not target.construction and (h >> 5) % 3 != 0):
					target = _construction_near(town, work.center(), h >> 5)
				if target == null:
					target = _nearest(town, [&"quay", &"house", &"kiln"], work.center(), h >> 5, 3)
				if target == null:
					target = home
				_goal_edge(town, grid, target, from, h, 0.3, leg)
				leg.carry = Citizens.Carry.REEDS
				leg.dwell = 1.0 + r
				leg.speed = 0.85
		Role.WATER_CARRIER:
			leg.carry = Citizens.Carry.JAR
			var bank := bank_tile(town, grid, home.center_tile(), h >> 4)
			match phase % 3:
				0:
					if bank.x < 0:
						_goal_loiter(town, grid, home, from, h, leg)
					else:
						_goal_tile(town, grid, bank, h, leg)
						leg.pose = CitizenMesh.Pose.WORK
						leg.dwell = 2.0 + r * 1.5
				1:
					# along the bank to a second filling place
					var along := bank_tile(town, grid, from, (h >> 4) + 1, 5)
					if along.x < 0:
						_goal_loiter(town, grid, home, from, h, leg)
					else:
						_goal_tile(town, grid, along, h, leg)
						leg.pose = CitizenMesh.Pose.WORK
						leg.dwell = 1.5 + r
					leg.speed = 0.85
				_:
					plan_rest(town, grid, home, from, h, leg)
					leg.dwell = 2.0 + r * 3.0
					leg.speed = 0.85
		Role.BUILDER:
			if phase % 4 == 2 and not town.of_type(&"kiln").is_empty():
				var kiln: Site = _nearest(town, [&"kiln"], work.center(), 0)
				_goal_edge(town, grid, kiln, from, h, 0.3, leg)
				leg.dwell = 1.0 + r
			else:
				var c := work.center()
				var angle := float((h >> 4) & 0xFF) / 255.0 * TAU
				var toward := Vector2i(int(c.x + cos(angle) * 9.0), int(c.y + sin(angle) * 9.0))
				_goal_edge(town, grid, work, toward, h, 0.38, leg)
				leg.carry = Citizens.Carry.BRICKS if phase % 4 == 3 else Citizens.Carry.TOOL
				leg.pose = CitizenMesh.Pose.WORK
				leg.dwell = 3.0 + r * 4.0
		Role.SCRIBE:
			leg.carry = Citizens.Carry.TABLET
			if phase % 2 == 0:
				_goal_edge(town, grid, work, front_tile(work), h, 0.25, leg)
				leg.dwell = 3.0 + r * 4.0
			else:
				var target: Site = _nearest(town, [&"ziggurat", &"quay", &"granary", &"brewery", &"foundry"], work.center(), h >> 5, 4)
				if target == null:
					target = home
				_goal_edge(town, grid, target, from, h, 0.2, leg)
				leg.dwell = 2.0 + r * 3.0
		Role.PORTER:
			if phase % 2 == 0:
				_goal_edge(town, grid, work, from, h, 0.3, leg)
				leg.pose = CitizenMesh.Pose.WORK
				leg.dwell = 2.0 + r * 2.5
			else:
				var partners: Array = [&"granary", &"house", &"brewery"]
				match work.type:
					&"quay": partners = [&"foundry", &"granary", &"brewery", &"edubba"]
					&"foundry": partners = [&"quay", &"ziggurat", &"lapis_gate"]
					&"infirmary": partners = [&"house"]
					&"brewery": partners = [&"granary", &"house"]
				var target: Site = _nearest(town, partners, work.center(), h >> 5, 3)
				if target == null or target == work:
					target = home
				_goal_edge(town, grid, target, from, h, 0.3, leg)
				leg.carry = Citizens.Carry.JAR if work.type == &"brewery" or work.type == &"infirmary" else Citizens.Carry.BASKET
				leg.dwell = 1.0 + r * 2.0
				leg.speed = 0.9
		Role.PRIEST:
			# procession around the ziggurat, a pause at the stair
			var ring := work.rect.grow(1)
			var corners: Array[Vector2i] = [
				front_tile(work), Vector2i(ring.position.x, ring.end.y - 1), ring.position,
				Vector2i(ring.end.x - 1, ring.position.y), ring.end - Vector2i.ONE,
			]
			var tile := corners[phase % corners.size()]
			if not is_free(town, grid, tile.x, tile.y):
				tile = access_tile(town, grid, work.rect, tile, 3)
			_goal_tile(town, grid, tile, h, leg)
			leg.dwell = 4.0 + r * 4.0 if phase % corners.size() == 0 else 0.4 + r
			leg.speed = 0.8
			if phase % corners.size() == 0:
				leg.face = atan2(work.center().x - leg.goal.x, work.center().y - leg.goal.z)
		Role.FESTIVAL:
			if phase % 2 == 0:
				var spot := PLAZA_SPOTS[(h >> 4) % PLAZA_SPOTS.size()]
				var local := rotate_local(spot / 8.0 - Vector2(1.5, 1.5), work.rot)
				_goal_inside(town, grid, work, front_tile(work), local, PLAZA_HEIGHT, h, leg)
				leg.pose = CitizenMesh.Pose.CHEER if (h >> 9) % 3 != 0 else CitizenMesh.Pose.NORMAL
				leg.dwell = 8.0 + r * 9.0
				leg.face = atan2(work.center().x - leg.goal.x, work.center().y - leg.goal.z)
			else:
				_goal_loiter(town, grid, home, from, h, leg)
				leg.dwell = 2.0 + r * 3.0
		Role.PROTESTER:
			_goal_knot(town, grid, gather_tile(town, grid, agent_seed), h, leg)
			leg.pose = CitizenMesh.Pose.CHEER if (h >> 9) % 4 != 0 else CitizenMesh.Pose.NORMAL
			leg.dwell = 4.0 + r * 5.0
		Role.REFUGEE:
			_goal_knot(town, grid, refuge_tile(town, grid, _hash(agent_seed, 77, 0)), h, leg)
			leg.pose = CitizenMesh.Pose.COWER if (h >> 9) % 3 == 0 else CitizenMesh.Pose.NORMAL
			leg.dwell = 3.0 + r * 4.0
			leg.speed = 1.6
		Role.CHILD:
			_goal_loiter(town, grid, home, from, h, leg)
			leg.dwell = 0.4 + r * 1.6
			leg.speed = 1.45
			if (h >> 9) % 7 == 0:
				plan_rest(town, grid, home, from, h, leg)
				leg.dwell = 3.0 + r * 4.0
		_:
			match (h >> 9) % 5:
				0:
					plan_rest(town, grid, home, from, h, leg)
					leg.dwell = 4.0 + r * 6.0
				1:
					# visit a neighbour
					var other: Site = _nearest(town, [&"house", &"brewery", &"granary"], home.center(), h >> 12, 4)
					_goal_loiter(town, grid, other if other != null else home, from, h, leg)
					leg.dwell = 3.0 + r * 5.0
				_:
					_goal_loiter(town, grid, home, from, h, leg)
					leg.dwell = 3.0 + r * 6.0


## A free tile beside a river / canal tile within `radius` of `near` (Vector2i(-1, -1) when
## there is none). `pick` selects among the nearest few.
static func bank_tile(town: Town, grid: BasinGrid, near: Vector2i, pick: int, radius: int = 9) -> Vector2i:
	var best: Array[Vector2i] = []
	var best_d: Array[int] = []
	var size := BasinGrid.SIZE
	for y in range(maxi(near.y - radius, 1), mini(near.y + radius + 1, size - 1)):
		for x in range(maxi(near.x - radius, 1), mini(near.x + radius + 1, size - 1)):
			var i := y * size + x
			if town.walk[i] != Walk.OPEN:
				continue
			var w := town.walk
			var wet := w[i - 1] == Walk.CANAL or w[i + 1] == Walk.CANAL or w[i - size] == Walk.CANAL or w[i + size] == Walk.CANAL
			if not wet:
				wet = w[i - 1] == Walk.RIVER or w[i + 1] == Walk.RIVER or w[i - size] == Walk.RIVER or w[i + size] == Walk.RIVER
			if not wet or grid.flood_level > float(grid.elevation[i]):
				continue
			var d := absi(x - near.x) + absi(y - near.y)
			if d == 0:
				continue
			# keep the three nearest
			var k := best.size()
			while k > 0 and best_d[k - 1] > d:
				k -= 1
			if k < 3:
				best.insert(k, Vector2i(x, y))
				best_d.insert(k, d)
				if best.size() > 3:
					best.resize(3)
					best_d.resize(3)
	if best.is_empty():
		return Vector2i(-1, -1)
	return best[posmod(pick, best.size())]


# --- Routes --------------------------------------------------------------------------------

## Cost of walking the axis-aligned run from (x0, y0) (exclusive) to (x1, y1) (inclusive).
## Stops early once the cost passes `limit`.
static func _run_cost(walk: PackedByteArray, elevation: PackedByteArray, flood: float, x0: int, y0: int, x1: int, y1: int, limit: float) -> float:
	var size := BasinGrid.SIZE
	var step := 0
	var count := 0
	if x1 != x0:
		step = 1 if x1 > x0 else -1
		count = absi(x1 - x0)
	elif y1 != y0:
		step = size if y1 > y0 else -size
		count = absi(y1 - y0)
	var i := y0 * size + x0
	var e := elevation[i]
	var cost := 0.0
	for k in count:
		i += step
		var ne := elevation[i]
		cost += WALK_COST[walk[i]]
		if ne != e:
			cost += STEP_COST
			e = ne
		if flood > float(ne):
			cost += SUBMERGED_COST
		if cost > limit:
			return cost
	return cost


static func _try(walk: PackedByteArray, elevation: PackedByteArray, flood: float, route: Route, ax: int, ay: int, bx: int, by: int, cx: int, cy: int, dx: int, dy: int) -> void:
	# a -> b -> c -> d, each leg axis-aligned (legs of zero length are fine)
	var limit := route.cost
	var cost := _run_cost(walk, elevation, flood, ax, ay, bx, by, limit)
	if cost >= limit:
		return
	cost += _run_cost(walk, elevation, flood, bx, by, cx, cy, limit - cost)
	if cost >= limit:
		return
	cost += _run_cost(walk, elevation, flood, cx, cy, dx, dy, limit - cost)
	if cost >= limit:
		return
	route.cost = cost
	route.px[0] = ax
	route.py[0] = ay
	route.px[1] = bx
	route.py[1] = by
	route.px[2] = cx
	route.py[2] = cy
	route.px[3] = dx
	route.py[3] = dy
	route.n = 4


## Finds the cheapest of the simple routes between two tiles: straight, the two L shapes and
## Z shapes through a handful of intermediate columns / rows (always including the gates).
## `route.blocked` is set when even the best one crosses the river or flooded land.
static func find_route(town: Town, grid: BasinGrid, from: Vector2i, to: Vector2i, route: Route) -> void:
	var size := BasinGrid.SIZE
	var x0 := clampi(from.x, 0, size - 1)
	var y0 := clampi(from.y, 0, size - 1)
	var x1 := clampi(to.x, 0, size - 1)
	var y1 := clampi(to.y, 0, size - 1)
	var walk := town.walk
	var elevation := grid.elevation
	var flood := grid.flood_level
	route.cost = 1.0e9
	route.n = 0
	route.blocked = false
	_try(walk, elevation, flood, route, x0, y0, x1, y0, x1, y0, x1, y1)
	_try(walk, elevation, flood, route, x0, y0, x0, y1, x0, y1, x1, y1)
	var direct := float(absi(x1 - x0) + absi(y1 - y0))
	if route.cost > direct * 1.2 + 1.5:
		# something is in the way: try detours
		var lo_x := maxi(mini(x0, x1) - 4, 0)
		var hi_x := mini(maxi(x0, x1) + 4, size - 1)
		var step_x := maxi(1, (hi_x - lo_x) / 14)
		var c := lo_x
		while c <= hi_x:
			if c != x0 and c != x1:
				_try(walk, elevation, flood, route, x0, y0, c, y0, c, y1, x1, y1)
			c += step_x
		var lo_y := maxi(mini(y0, y1) - 4, 0)
		var hi_y := mini(maxi(y0, y1) + 4, size - 1)
		var step_y := maxi(1, (hi_y - lo_y) / 14)
		var r := lo_y
		while r <= hi_y:
			if r != y0 and r != y1:
				_try(walk, elevation, flood, route, x0, y0, x0, r, x1, r, x1, y1)
			r += step_y
		if route.cost >= WALK_COST[Walk.WALL]:
			for gc in town.gate_columns:
				_try(walk, elevation, flood, route, x0, y0, gc, y0, gc, y1, x1, y1)
			for gr in town.gate_rows:
				_try(walk, elevation, flood, route, x0, y0, x0, gr, x1, gr, x1, y1)
	route.blocked = route.cost >= BLOCK_COST


## Cost of the best simple route between two tiles (see find_route).
static func route_cost(town: Town, grid: BasinGrid, from: Vector2i, to: Vector2i) -> float:
	var route := Route.new()
	find_route(town, grid, from, to, route)
	return route.cost


## Every tile a route visits, in order (for tests and debugging).
static func route_tiles(route: Route) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	if route.n == 0:
		return out
	var x := route.px[0]
	var y := route.py[0]
	out.append(Vector2i(x, y))
	for k in range(1, route.n):
		while x != route.px[k] or y != route.py[k]:
			x += signi(route.px[k] - x)
			y += signi(route.py[k] - y)
			out.append(Vector2i(x, y))
	return out


## Turns a route into waypoints: corners, plus a pair of points across every change of
## walking height so the shader can step up / down right at the terrace edge. The waypoints
## are written to `out[base ...]` (the start point is not written, the `goal` is, last).
## `offset` shifts the path sideways inside its tiles (|component| <= 0.3). Returns the
## number of waypoints, or -1 when they do not fit in `max_points`.
static func expand_route(town: Town, grid: BasinGrid, route: Route, goal: Vector3, offset: Vector2, out: PackedVector3Array, base: int, max_points: int) -> int:
	var n := 0
	if route.n > 0:
		var cx := route.px[0]
		var cy := route.py[0]
		var h := walk_height(town, grid, cx, cy)
		for k in range(1, route.n):
			var tx := route.px[k]
			var ty := route.py[k]
			if tx == cx and ty == cy:
				continue
			var dx := signi(tx - cx)
			var dy := signi(ty - cy)
			while cx != tx or cy != ty:
				var nx := cx + dx
				var ny := cy + dy
				var nh := walk_height(town, grid, nx, ny)
				if absf(nh - h) > 0.01:
					if n + 2 > max_points - 2:
						return -1
					if dx != 0:
						var edge := float(maxi(cx, nx))
						var z := cy + 0.5 + offset.y
						out[base + n] = Vector3(edge - dx * STEP_EDGE, h, z)
						out[base + n + 1] = Vector3(edge + dx * STEP_EDGE, nh, z)
					else:
						var edge := float(maxi(cy, ny))
						var x := cx + 0.5 + offset.x
						out[base + n] = Vector3(x, h, edge - dy * STEP_EDGE)
						out[base + n + 1] = Vector3(x, nh, edge + dy * STEP_EDGE)
					n += 2
					h = nh
				cx = nx
				cy = ny
			if n + 1 > max_points - 1:
				return -1
			out[base + n] = Vector3(cx + 0.5 + offset.x, h, cy + 0.5 + offset.y)
			n += 1
	if n > 0 and Vector2(out[base + n - 1].x - goal.x, out[base + n - 1].z - goal.z).length_squared() < 0.04:
		n -= 1
	if n + 1 > max_points:
		return -1
	out[base + n] = goal
	return n + 1


# --- Garrison ------------------------------------------------------------------------------

## Height of a rampart's walkway above the ground (straight runs are lower than towers).
const WALL_WALK := 0.875
const TOWER_WALK := 1.125


static func _is_wall(town: Town, x: int, y: int) -> bool:
	if x < 0 or y < 0 or x >= BasinGrid.SIZE or y >= BasinGrid.SIZE:
		return false
	var c := town.walk[y * BasinGrid.SIZE + x]
	return c == Walk.WALL or c == Walk.GATE


## Guard posts for up to `count` soldiers as a flat array of (x, y, z, yaw) per post:
## pairs flanking every finished Lapis Gate first (outer side, then inner), then sentries
## on the rampart walk, then a parade block before the ziggurat for whoever is left.
static func garrison_posts(town: Town, grid: BasinGrid, count: int) -> PackedFloat32Array:
	var posts := PackedFloat32Array()
	if count <= 0:
		return posts
	var center := Vector2(town.center) + Vector2(0.5, 0.5)
	# gates: passage along Z unless the wall runs north-south
	for pass_index in 2:
		for gate: Site in town.of_type(&"lapis_gate"):
			if gate.construction:
				continue
			var gx := gate.rect.position.x
			var gy := gate.rect.position.y
			var ew := _is_wall(town, gx - 1, gy) or _is_wall(town, gx + 1, gy)
			var ns := _is_wall(town, gx, gy - 1) or _is_wall(town, gx, gy + 1)
			var along := Vector2(0, 1)
			if ns and not ew:
				along = Vector2(1, 0)
			elif not ew and not ns and gate.rot % 2 == 1:
				along = Vector2(1, 0)
			var c := Vector2(gx + 0.5, gy + 0.5)
			# outer side = away from the town centre
			var outward := 1.0 if (c - center).dot(along) >= 0.0 else -1.0
			var side := outward if pass_index == 0 else -outward
			var tile := Vector2i(int(floor(c.x + along.x * side)), int(floor(c.y + along.y * side)))
			if not is_free(town, grid, tile.x, tile.y):
				continue
			var lateral := Vector2(-along.y, along.x)
			for flank: float in [-0.34, 0.34]:
				if posts.size() / 4 >= count:
					return posts
				var p := c + along * side * 0.82 + lateral * flank
				posts.append(p.x)
				posts.append(walk_height(town, grid, tile.x, tile.y))
				posts.append(p.y)
				posts.append(atan2(along.x * side, along.y * side))
	# sentries on the wall walk: every third finished rampart tile, looking outward
	for s: Site in town.of_type(&"rampart"):
		if posts.size() / 4 >= count:
			return posts
		if s.construction:
			continue
		var x := s.rect.position.x
		var y := s.rect.position.y
		if posmod(x + y * 2, 3) != 0:
			continue
		var n := _is_wall(town, x, y - 1)
		var e := _is_wall(town, x + 1, y)
		var so := _is_wall(town, x, y + 1)
		var w := _is_wall(town, x - 1, y)
		var straight := (n and so and not e and not w) or (e and w and not n and not so)
		var p := Vector2(x + 0.5, y + 0.5)
		var out := p - center
		var yaw := atan2(out.x, out.y)
		if straight:
			# look squarely over the parapet
			yaw = (0.0 if out.y >= 0.0 else PI) if (e and w) else (PI * 0.5 if out.x >= 0.0 else -PI * 0.5)
		posts.append(p.x)
		posts.append(WorldSpace.surface_y(s.elevation) + (WALL_WALK if straight else TOWER_WALK))
		posts.append(p.y)
		posts.append(yaw)
	# the rest parade before the ziggurat (or in the middle of town)
	var ground := town.center
	var facing := Vector2(0, 1)
	var zig: Site = town.first(&"ziggurat")
	if zig != null:
		var f := front_tile(zig)
		facing = (Vector2(f) + Vector2(0.5, 0.5) - zig.center()).normalized()
		ground = f + Vector2i(facing * 2.0)
	var lateral := Vector2(-facing.y, facing.x)
	var k := 0
	var tries := 0
	while posts.size() / 4 < count and tries < count * 4 + 16:
		var row := tries / 6
		var col := tries % 6
		tries += 1
		var p := Vector2(ground) + Vector2(0.5, 0.5) + lateral * ((col - 2.5) * 0.46) + facing * (row * 0.5)
		var tile := Vector2i(int(floor(p.x)), int(floor(p.y)))
		if not is_free(town, grid, tile.x, tile.y):
			continue
		posts.append(p.x)
		posts.append(walk_height(town, grid, tile.x, tile.y))
		posts.append(p.y)
		posts.append(atan2(facing.x, facing.y))
		k += 1
	return posts
