extends Node3D
## Visual demo for the procedural voxel models (no GameSim, no terrain renderer needed).
##
##   tools/shot.sh res://tests/visual/models_demo.tscn .shots/models.png 20 [args]
##
## Args:
##   (none)              gallery of every building (all levels) and prop
##   --only=<id>         one building / prop type: all its levels and variants in a row
##                       (also: --only=props, --only=walls, --only=citizens)
##   --level=<n>         with --only: just that level
##   --states            construction / upgrade states rendered through building_view.gd
##   --city              a mock settlement on a mock grid through building_view.gd and
##                       scenery_view.gd (ramparts, crops, quay barge, lights, ghost)
##   --night             night lighting; brazier lights and windows boosted
##   --view=yaw,pitch,distance   camera orbit (degrees, degrees, world units)
##   --focus=x,y,z       camera target override
##   --ghost=<id>        (city) show the placement ghost of a type

const VoxelLibrary := preload("res://scripts/voxel/voxel_library.gd")
const Models := preload("res://scripts/voxel/models.gd")
const Palette := preload("res://scripts/voxel/palette.gd")
const BasinGrid := preload("res://scripts/sim/basin_grid.gd")
const BuildingInstance := preload("res://scripts/sim/building_instance.gd")
const ContentDB := preload("res://scripts/sim/content_db.gd")
const WorldSpace := preload("res://scripts/world/world_space.gd")
const BuildingView := preload("res://scripts/world/building_view.gd")
const SceneryView := preload("res://scripts/world/scenery_view.gd")


## Stand-in for GameSim exposing only what the views rely on.
class MockSim:
	extends RefCounted
	signal building_added(b)
	signal building_changed(b)
	signal building_removed(b)
	var grid: BasinGrid = BasinGrid.new()
	var buildings: Dictionary = {}
	var next_id := 1

	func place(type: StringName, x: int, y: int, rot: int = 0, level: int = 1, progress: float = 1.0, upgrade: float = 0.0) -> BuildingInstance:
		var b := BuildingInstance.new()
		b.id = next_id
		next_id += 1
		b.type = type
		b.x = x
		b.y = y
		b.rot = rot
		b.level = level
		b.progress = progress
		b.upgrade_progress = upgrade
		b.workers = 3
		buildings[b.id] = b
		var def := ContentDB.building(type)
		var r := b.rect(def)
		var farm: bool = def.get("placement", {}).get("needs_irrigation", false)
		for ty in range(r.position.y, r.end.y):
			for tx in range(r.position.x, r.end.x):
				grid.building[BasinGrid.idx(tx, ty)] = b.id
				if farm:
					grid.farm_mode[BasinGrid.idx(tx, ty)] = b.farm_mode
		building_added.emit(b)
		return b

	func remove(b: BuildingInstance) -> void:
		var r := b.rect(ContentDB.building(b.type))
		for ty in range(r.position.y, r.end.y):
			for tx in range(r.position.x, r.end.x):
				grid.building[BasinGrid.idx(tx, ty)] = 0
		buildings.erase(b.id)
		building_removed.emit(b)


var _args: Dictionary = {}
var _camera: Camera3D
var _bounds := AABB()
var _has_bounds := false
var _night := false
var _building_view: BuildingView
var _mock: MockSim


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--"):
			var parts := arg.trim_prefix("--").split("=", true, 1)
			_args[parts[0]] = parts[1] if parts.size() > 1 else ""
	_night = _args.has("night")
	_build_environment()
	if _args.has("city"):
		_build_city()
	elif _args.has("states"):
		_build_states()
	else:
		_build_gallery()
	_place_camera()
	VoxelLibrary.set_glow_boost(1.0 if _night else 0.0)
	if _building_view != null:
		_building_view.set_light_boost(1.0 if _night else 0.0)


# --- Environment and camera ----------------------------------------------------------------

func _build_environment() -> void:
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-42, -35, 0)
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 120.0
	sun.light_color = Color("#FFE1AE") if not _night else Color("#7C92C8")
	sun.light_energy = 1.0 if not _night else 0.12
	add_child(sun)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("#D9C7A3") if not _night else Color("#0C1222")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("#BFC3CC") if not _night else Color("#2A3558")
	env.ambient_light_energy = 0.55 if not _night else 0.5
	env.glow_enabled = true
	env.glow_hdr_threshold = 1.0
	env.glow_intensity = 0.9
	env.glow_bloom = 0.05
	var world_env := WorldEnvironment.new()
	world_env.environment = env
	add_child(world_env)


func _grow_bounds(box: AABB) -> void:
	if not _has_bounds:
		_bounds = box
		_has_bounds = true
	else:
		_bounds = _bounds.merge(box)


func _place_camera() -> void:
	_camera = Camera3D.new()
	_camera.fov = 30.0
	_camera.far = 400.0
	add_child(_camera)
	var focus := _bounds.get_center()
	focus.y = _bounds.position.y + _bounds.size.y * 0.35
	var radius := Vector2(_bounds.size.x, _bounds.size.z).length() * 0.5 + _bounds.size.y * 0.3
	var yaw := 35.0
	var pitch := 38.0
	var distance := radius / tan(deg_to_rad(15.0)) * 0.62 + 2.0
	if _args.has("view"):
		var v := String(_args["view"]).split(",")
		if v.size() >= 1 and v[0] != "":
			yaw = float(v[0])
		if v.size() >= 2:
			pitch = float(v[1])
		if v.size() >= 3:
			distance = float(v[2])
	if _args.has("focus"):
		var f := String(_args["focus"]).split(",")
		if f.size() >= 3:
			focus = Vector3(float(f[0]), float(f[1]), float(f[2]))
	var dir := Vector3(sin(deg_to_rad(yaw)) * cos(deg_to_rad(pitch)), sin(deg_to_rad(pitch)), cos(deg_to_rad(yaw)) * cos(deg_to_rad(pitch)))
	_camera.look_at_from_position(focus + dir * distance, focus)
	_camera.make_current()


func _ground_plane(center: Vector3, size: float) -> void:
	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(size, size)
	ground.mesh = plane
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color("#C9A674")
	mat.roughness = 1.0
	ground.material_override = mat
	ground.position = center
	add_child(ground)


func _label(text: String, pos: Vector3) -> void:
	var label := Label3D.new()
	label.text = text
	label.font_size = 40
	label.pixel_size = 0.006
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.modulate = Color("#3A2A1A") if not _night else Color("#E8DFCE")
	label.outline_size = 0
	label.position = pos
	add_child(label)


# --- Gallery -------------------------------------------------------------------------------

## Rows of [type, level, variant] entries.
func _gallery_rows() -> Array:
	var only := String(_args.get("only", ""))
	var rows: Array = []
	if only == "props":
		var row: Array = []
		for id: StringName in [&"palm", &"reed_clump", &"rock", &"rubble", &"brick_pile", &"crop_tuft", &"barge"]:
			for v in Models.variant_count(id):
				row.append([id, 1, v])
		rows.append(row)
		rows.append([[&"scaffold", 12, 16 | (16 << 8)], [&"foundation", 1, 16 | (16 << 8)], [&"scaffold", 22, 24 | (24 << 8)], [&"foundation", 1, 24 | (24 << 8)]])
		return rows
	if only == "citizens":
		# every carried item on each body variant, then the garrison and the battle-cart
		for variant in Models.variant_count(&"citizen"):
			var row: Array = []
			for carry in 8:
				row.append([&"citizen", carry, variant])
			rows.append(row)
		var last: Array = []
		for v in Models.variant_count(&"spearman"):
			last.append([&"spearman", 1, v])
		last.append([&"battle_cart", 1, 0])
		last.append([&"barge", 1, 2])
		last.append([&"barge", 1, 3])
		rows.append(last)
		return rows
	if only == "walls":
		var row: Array = []
		for v in Models.variant_count(&"rampart"):
			row.append([&"rampart", 1, v])
		row.append([&"lapis_gate", 1, 0])
		return [row]
	if only != "":
		var row: Array = []
		for part: String in only.split(","):
			var id := StringName(part)
			var levels: Array = range(1, Models.max_level(id) + 1)
			if _args.has("level"):
				levels = [int(_args["level"])]
			for level: int in levels:
				var variants := Models.variant_count(id, level)
				if id == &"house" and not _args.has("level"):
					variants = 2
				for v in variants:
					row.append([id, level, v])
		return [row]
	rows.append([[&"ziggurat", 1, 0], [&"ziggurat", 2, 0], [&"ziggurat", 3, 0], [&"ziggurat", 4, 0]])
	rows.append([[&"ziggurat", 5, 0], [&"ziggurat", 6, 0], [&"ziggurat", 7, 0], [&"brewery", 1, 0], [&"barley_terrace", 1, 0]])
	rows.append([[&"house", 1, 0], [&"house", 1, 2], [&"house", 2, 0], [&"house", 2, 3], [&"house", 3, 0], [&"house", 3, 3], [&"kiln", 1, 0], [&"reed_yard", 1, 0], [&"foundry", 1, 0]])
	var last: Array = [[&"quay", 1, 0], [&"edubba", 1, 0], [&"infirmary", 1, 0], [&"lapis_gate", 1, 0]]
	for v in Models.variant_count(&"rampart"):
		last.append([&"rampart", 1, v])
	for id: StringName in [&"palm", &"reed_clump", &"rock", &"brick_pile", &"barge"]:
		last.append([id, 1, 0])
	rows.append(last)
	rows.append([[&"granary", 1, 0], [&"great_barge", 1, 0], [&"battle_cart", 1, 0], [&"citizen", 0, 0], [&"citizen", 1, 1], [&"citizen", 2, 2], [&"citizen", 5, 3], [&"spearman", 1, 0], [&"barge", 1, 2]])
	return rows


func _build_gallery() -> void:
	var rows := _gallery_rows()
	var z := 0.0
	for row: Array in rows:
		var x := 0.0
		var depth := 1.0
		for item: Array in row:
			var id: StringName = item[0]
			var mesh := VoxelLibrary.mesh(id, item[1], item[2])
			var box := mesh.get_aabb()
			var w := maxf(ceilf(box.size.x), 1.0)
			var d := maxf(ceilf(box.size.z), 1.0)
			var node := MeshInstance3D.new()
			node.mesh = mesh
			node.position = Vector3(x + w * 0.5, 0.01, z + d * 0.5)
			add_child(node)
			if not _args.has("nolabels"):
				_label("%s L%d v%d" % [id, item[1], item[2]] if not Models.is_prop(id) else String(id), node.position + Vector3(0, box.size.y + 0.5, 0))
			_grow_bounds(AABB(node.position + box.position, box.size))
			x += w + 1.0
			depth = maxf(depth, d)
		z += depth + 1.5
	_ground_plane(Vector3(_bounds.get_center().x, 0, _bounds.get_center().z), maxf(_bounds.size.x, _bounds.size.z) * 3.0 + 20.0)


# --- Construction states (through building_view) ---------------------------------------------

func _build_states() -> void:
	_mock = MockSim.new()
	var grid := _mock.grid
	for i in BasinGrid.TILE_COUNT:
		grid.elevation[i] = 1
	_add_views(false)
	var only := StringName(String(_args.get("only", "house")))
	var def := ContentDB.building(only)
	var fp: Array = def.get("footprint", [2, 2])
	var step := int(fp[0]) + 1
	var x := 2
	var y := 4
	# initial construction at increasing progress
	for p: float in [0.04, 0.3, 0.6, 0.9, 1.0]:
		_mock.place(only, x, y, 0, 1, p)
		_label("progress %.2f" % p, Vector3(x + fp[0] * 0.5, 4.0 if only != &"ziggurat" else 7.5, y + fp[1] * 0.5))
		x += step
	# upgrades
	var max_level := int(def.get("max_level", 1))
	if max_level > 1:
		x = 2
		y += int(fp[1]) + 2
		var from_levels: Array = [1, 1, 2, 2] if max_level <= 3 else [1, 3, 5, 6]
		var ups: Array = [0.35, 0.75, 0.35, 0.75] if max_level <= 3 else [0.5, 0.5, 0.3, 0.7]
		for i in from_levels.size():
			_mock.place(only, x, y, 0, from_levels[i], 1.0, ups[i])
			_label("L%d -> L%d  %.2f" % [from_levels[i], from_levels[i] + 1, ups[i]], Vector3(x + fp[0] * 0.5, 4.0 if only != &"ziggurat" else 7.5, y + fp[1] * 0.5))
			x += step
	_ground_plane(Vector3(32, WorldSpace.surface_y(1), 32), 200.0)
	_grow_bounds(AABB(Vector3(1, 0.5, 3), Vector3(step * 5 + 1, 3.0 if only != &"ziggurat" else 6.0, (int(fp[1]) + 2) * (2 if max_level > 1 else 1))))


func _add_views(with_scenery: bool) -> void:
	_building_view = BuildingView.new()
	_building_view.name = "BuildingView"
	add_child(_building_view)
	_building_view.setup(_mock)
	if with_scenery:
		var scenery := SceneryView.new()
		scenery.name = "SceneryView"
		add_child(scenery)
		scenery.setup(_mock)


# --- Mock city (through building_view + scenery_view) ----------------------------------------

func _build_city() -> void:
	if _mock == null:
		_mock = MockSim.new()
	var grid := _mock.grid
	var size := BasinGrid.SIZE
	# terrain: river along the south, land rising towards the north
	for y in size:
		for x in size:
			var i := BasinGrid.idx(x, y)
			var bank := 41 + int(round(sin(x * 0.21) * 1.6))
			var elev := 0
			if y < bank - 27:
				elev = 4
			elif y < bank - 23:
				elev = 3
			elif y < bank - 11:
				elev = 2
			elif y < bank - 2:
				elev = 1
			if y >= bank and y < bank + 4:
				grid.river[i] = 1
				grid.water_flow[i] = 80
			elif y >= bank + 4:
				elev = 1 if y > bank + 7 else 0
			grid.elevation[i] = elev
	# irrigation canals from the river north through the farmland
	for y in range(31, 42):
		for cx: int in [14, 46]:
			var i := BasinGrid.idx(cx, y)
			if grid.river[i] == 0:
				grid.canal[i] = BasinGrid.Canal.CANAL
				grid.water_flow[i] = 60
	for y in size:
		for x in size:
			var i := BasinGrid.idx(x, y)
			var d := mini(absi(x - 14), absi(x - 46))
			grid.moisture[i] = clampi(70 - d * 9, 0, 100) if (y > 28 and y < 42) else 0
			grid.salinity[i] = clampf((x - 44) * 0.09, 0.0, 1.0) if x > 44 else 0.0
	_add_views(true)
	_add_demo_terrain(grid)

	# city core on the second terrace
	_mock.place(&"ziggurat", 27, 19, 0, int(_args.get("level", "4")))
	for spot: Array in [[21, 20, 1], [21, 23, 2], [23, 26, 3], [35, 20, 3], [35, 23, 2], [37, 26, 1], [26, 27, 2], [29, 27, 3], [32, 27, 2], [20, 17, 2], [36, 17, 3], [23, 17, 1]]:
		_mock.place(&"house", spot[0], spot[1], (spot[0] + spot[1]) % 4, spot[2])
	_mock.place(&"edubba", 34, 15)
	_mock.place(&"infirmary", 24, 14)
	_mock.place(&"foundry", 38, 21)
	_mock.place(&"kiln", 18, 26)
	_mock.place(&"house", 39, 15, 0, 2, 0.45)
	_mock.place(&"brewery", 28, 30)
	# rampart ring with gates
	var x0 := 16
	var x1 := 42
	var y0 := 12
	var y1 := 29
	for x in range(x0, x1 + 1):
		for y: int in [y0, y1]:
			if y == y1 and (x >= 28 and x <= 30):
				continue
			_mock.place(&"lapis_gate" if (x == 22 and y == y1) or (x == 36 and y == y1) else &"rampart", x, y)
	for y in range(y0 + 1, y1):
		_mock.place(&"lapis_gate" if y == 22 else &"rampart", x0, y)
		_mock.place(&"rampart", x1, y)
	# a spur wall makes T junctions
	for x in range(x1 + 1, x1 + 4):
		_mock.place(&"rampart", x, 18)
	# farmland along the canals: balanced, intensive, fallow, salted
	var modes: Array = [BasinGrid.FarmMode.BALANCED, BasinGrid.FarmMode.INTENSIVE, BasinGrid.FarmMode.BALANCED, BasinGrid.FarmMode.FALLOW]
	var k := 0
	for spot: Array in [[10, 32], [15, 32], [10, 36], [15, 36], [42, 32], [47, 32], [51, 32], [47, 36]]:
		var b := _mock.place(&"barley_terrace", spot[0], spot[1])
		b.farm_mode = modes[k % modes.size()] if spot[0] < 40 else BasinGrid.FarmMode.BALANCED
		_mock.building_changed.emit(b)
		k += 1
	grid.notify_changed(&"hydrology")
	# riverside: quay (front faces the river to the south), reed yards on the lowest land
	var bank_at := func(x: int) -> int: return 41 + int(round(sin(x * 0.21) * 1.6))
	var qx := 30
	var qy: int = bank_at.call(qx + 1) - 2
	for dx in 3:
		qy = mini(qy, int(bank_at.call(qx + dx)) - 2)
	_mock.place(&"quay", qx, qy, 0)
	_mock.place(&"reed_yard", 22, mini(int(bank_at.call(22)), int(bank_at.call(23))) - 2)
	_mock.place(&"reed_yard", 37, mini(int(bank_at.call(37)), int(bank_at.call(38))) - 2, 1)
	if _args.has("ghost"):
		var ghost_type := StringName(String(_args["ghost"]))
		_building_view.show_ghost(ghost_type, 33, 31, 0, true)
	_grow_bounds(AABB(Vector3(12, 1.0, 10), Vector3(36, 5, 36)))


## Minimal stand-in terrain for the mock grid (the real one is another view).
func _add_demo_terrain(grid: BasinGrid) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var size := BasinGrid.SIZE
	var tones: Array[Color] = [Color("#B79A68"), Color("#CFAE78"), Color("#D8B985"), Color("#DEC394"), Color("#E2CBA2"), Color("#E6D3B0")]
	for y in size:
		for x in size:
			var i := BasinGrid.idx(x, y)
			var water := grid.river[i] != 0 or grid.canal[i] != 0
			var h := WorldSpace.surface_y(grid.elevation[i]) - (0.45 if grid.river[i] != 0 else (0.25 if water else 0.0))
			var col := tones[grid.elevation[i]].srgb_to_linear()
			if water:
				col = Color("#7A6A4A").srgb_to_linear()
			elif grid.farm_mode[i] != 0:
				var wet: float = grid.moisture[i] / 100.0
				col = Color("#8A6B42").lerp(Color("#6E7F3D"), wet * 0.6).lerp(Color("#E8DFCE"), grid.salinity[i] * 0.8).srgb_to_linear()
			elif (x + y) % 2 == 0:
				col = col * 0.97
			_quad(st, Vector3(x, h, y), Vector3(x + 1, h, y), Vector3(x + 1, h, y + 1), Vector3(x, h, y + 1), Vector3.UP, col)
			# skirts down to the lower neighbours
			for n: Array in [[1, 0], [-1, 0], [0, 1], [0, -1]]:
				var nx: int = x + n[0]
				var ny: int = y + n[1]
				var nh := -1.0
				if BasinGrid.in_bounds(nx, ny):
					var ni := BasinGrid.idx(nx, ny)
					var nwater := grid.river[ni] != 0 or grid.canal[ni] != 0
					nh = WorldSpace.surface_y(grid.elevation[ni]) - (0.45 if grid.river[ni] != 0 else (0.25 if nwater else 0.0))
				if nh >= h:
					continue
				var side := col * 0.8
				if n[0] == 1:
					_quad(st, Vector3(x + 1, h, y), Vector3(x + 1, nh, y), Vector3(x + 1, nh, y + 1), Vector3(x + 1, h, y + 1), Vector3.RIGHT, side)
				elif n[0] == -1:
					_quad(st, Vector3(x, h, y + 1), Vector3(x, nh, y + 1), Vector3(x, nh, y), Vector3(x, h, y), Vector3.LEFT, side)
				elif n[1] == 1:
					_quad(st, Vector3(x + 1, h, y + 1), Vector3(x + 1, nh, y + 1), Vector3(x, nh, y + 1), Vector3(x, h, y + 1), Vector3.BACK, side)
				else:
					_quad(st, Vector3(x, h, y), Vector3(x, nh, y), Vector3(x + 1, nh, y), Vector3(x + 1, h, y), Vector3.FORWARD, side)
	var terrain := MeshInstance3D.new()
	terrain.mesh = st.commit()
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 1.0
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	terrain.material_override = mat
	add_child(terrain)
	# water sheets
	var water_st := SurfaceTool.new()
	water_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for y in size:
		for x in size:
			var i := BasinGrid.idx(x, y)
			var wy := -1000.0
			if grid.river[i] != 0:
				wy = WorldSpace.water_y(grid.flood_level)
			elif grid.canal[i] != 0:
				wy = WorldSpace.surface_y(grid.elevation[i]) - WorldSpace.CANAL_WATER_DEPTH
			if wy > -999.0:
				_quad(water_st, Vector3(x, wy, y), Vector3(x + 1, wy, y), Vector3(x + 1, wy, y + 1), Vector3(x, wy, y + 1), Vector3.UP, Color.WHITE)
	var water_node := MeshInstance3D.new()
	water_node.mesh = water_st.commit()
	var wmat := StandardMaterial3D.new()
	wmat.albedo_color = Color("#3F9092")
	wmat.roughness = 0.25
	wmat.cull_mode = BaseMaterial3D.CULL_DISABLED
	water_node.material_override = wmat
	water_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(water_node)


func _quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, normal: Vector3, color: Color) -> void:
	for v: Vector3 in [a, b, c, a, c, d]:
		st.set_normal(normal)
		st.set_color(color)
		st.add_vertex(v)
