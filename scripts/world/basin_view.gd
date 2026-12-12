extends Node3D
## Terrain + water view of a BasinGrid: stepped voxel slab (chunked meshes), the Euphrates /
## flood water body, canal water, lenses, the tile cursor and tile picking.
##
## Reacts to `grid.changed`:
##   &"terrain"    rebuilds only the chunks whose tiles changed (coalesced to once per frame,
##                 at most REBUILD_BUDGET_MSEC of meshing per frame)
##   &"hydrology"  re-uploads the two 64 x 64 data textures
##   &"flood"      re-uploads the textures; the water surface eases towards the new level
##
## Weather coupling: the node joins the group `weather_listeners`; Atmosphere broadcasts
## `set_storm(amount)` to that group, which drives the `storm` uniform of both shaders.

const BasinGrid := preload("res://scripts/sim/basin_grid.gd")
const WorldSpace := preload("res://scripts/world/world_space.gd")
const TerrainMesher := preload("res://scripts/world/terrain_mesher.gd")
const TerrainPicking := preload("res://scripts/world/terrain_picking.gd")
const TerrainCursor := preload("res://scripts/world/terrain_cursor.gd")
const TERRAIN_SHADER := preload("res://assets/shaders/salt_crust_terrain.gdshader")
const WATER_SHADER := preload("res://assets/shaders/euphrates_water.gdshader")

const WEATHER_GROUP := &"weather_listeners"
const NO_TILE := Vector2i(-1, -1)
const LENS_MODES := {&"none": 0, &"hydrology": 1, &"elevation": 2}
## Seconds for a lens to fade in / out.
const LENS_FADE := 0.18
## Milliseconds of chunk rebuilding allowed per frame after a terrain change.
const REBUILD_BUDGET_MSEC := 5.0
## How quickly the rendered water surface follows `grid.flood_level` (1 / seconds).
const WATER_FOLLOW := 2.5
## Colour of the "tabletop" the diorama slab stands on.
const TABLE_COLOR := Color("#E3CDA2")
## The tabletop sinks into storm-lapis gloom with the weather so the flood is not framed by a
## pale table.
const TABLE_STORM_COLOR := Color("#30364A")

var grid: BasinGrid
var lens: StringName = &"none"
## 0..1, set through `set_storm()` (normally by Atmosphere).
var storm := 0.0
## Draws a large matte plane under the slab that catches its shadow.
var show_table := true:
	set(value):
		show_table = value
		if _table != null:
			_table.visible = value

## Milliseconds spent in the last terrain (re)build and how many chunks it touched.
var last_rebuild_msec := 0.0
var last_rebuild_chunks := 0

var _mesher := TerrainMesher.new()
var _terrain_mat: ShaderMaterial
var _water_mat: ShaderMaterial
var _chunks: Array[MeshInstance3D] = []
var _chunk_water: Array[MeshInstance3D] = []
var _chunk_tris := PackedInt32Array()
var _water_body: MeshInstance3D
var _table: MeshInstance3D
var _table_mat: StandardMaterial3D
var _cursor: TerrainCursor
var _data_tex: ImageTexture
var _layout_tex: ImageTexture
var _prev_elevation := PackedByteArray()
var _prev_river := PackedByteArray()
var _prev_canal := PackedByteArray()
var _terrain_dirty := false
var _pending := PackedByteArray()   # per chunk: 1 = waiting to be rebuilt
var _rebuild_chunks := 0
var _rebuild_usec := 0
var _textures_dirty := false
var _layout_dirty := false
var _terrain_revision := 0
var _water_y := 0.0
var _lens_mode := 0
var _lens_amount := 0.0
var _lens_target := 0.0


func _init() -> void:
	add_to_group(WEATHER_GROUP)


func setup(p_grid: BasinGrid) -> void:
	if grid != null and grid.changed.is_connected(_on_grid_changed):
		grid.changed.disconnect(_on_grid_changed)
	grid = p_grid
	grid.changed.connect(_on_grid_changed)
	_water_y = WorldSpace.water_y(grid.flood_level)
	_ensure_nodes()
	_update_textures()
	rebuild_all()
	_push_water_level()


# --- public API ---------------------------------------------------------------------------

## Tile under a screen position, or Vector2i(-1, -1).
func pick_tile(camera: Camera3D, screen_pos: Vector2) -> Vector2i:
	if grid == null or camera == null:
		return NO_TILE
	return TerrainPicking.pick_tile_ray(grid, camera.project_ray_origin(screen_pos), camera.project_ray_normal(screen_pos))


## Pure ray -> tile test (first tile whose top surface the ray passes below).
static func pick_tile_ray(p_grid: BasinGrid, origin: Vector3, dir: Vector3) -> Vector2i:
	return TerrainPicking.pick_tile_ray(p_grid, origin, dir)


## lens: &"none" | &"hydrology" | &"elevation"
func set_lens(p_lens: StringName) -> void:
	if not LENS_MODES.has(p_lens):
		p_lens = &"none"
	lens = p_lens
	if p_lens == &"none":
		_lens_target = 0.0
	else:
		_lens_mode = LENS_MODES[p_lens]
		_lens_target = 1.0
		_set_uniform(&"lens_mode", _lens_mode)


## Highlights a rectangle of tiles (tool cursor); the outline follows each tile's surface.
func show_cursor(rect: Rect2i, color: Color) -> void:
	if grid == null:
		return
	_ensure_nodes()
	_cursor.show_rect(grid, rect, color, _terrain_revision)


func hide_cursor() -> void:
	if _cursor != null:
		_cursor.hide_cursor()


## 0..1 storm intensity: darker, rougher water and rain-soaked ground. Called on every member
## of the `weather_listeners` group by Atmosphere.
func set_storm(amount: float) -> void:
	storm = clampf(amount, 0.0, 1.0)
	_set_uniform(&"storm", storm)
	if _table_mat != null:
		_table_mat.albedo_color = TABLE_COLOR.lerp(TABLE_STORM_COLOR, storm)


## World Y of the rendered (eased) river / flood surface.
func get_water_y() -> float:
	return _water_y


## Jumps the rendered water surface to the grid's flood level (scripted shots, loading).
func snap_water_level() -> void:
	if grid == null:
		return
	_water_y = WorldSpace.water_y(grid.flood_level)
	_push_water_level()


## World Y of the ground a building / cursor stands on for a tile.
func tile_surface_y(x: int, y: int) -> float:
	return TerrainPicking.tile_top_y(grid, x, y)


## Rebuilds every chunk now. Returns the time taken in milliseconds.
func rebuild_all() -> float:
	var started := Time.get_ticks_usec()
	_mesher.update_profiles(grid)
	for cy in TerrainMesher.CHUNKS_PER_SIDE:
		for cx in TerrainMesher.CHUNKS_PER_SIDE:
			_build_chunk(cx, cy)
	_snapshot_layout()
	_terrain_dirty = false
	_pending.fill(0)
	_rebuild_chunks = 0
	_terrain_revision += 1
	last_rebuild_chunks = TerrainMesher.CHUNK_COUNT
	last_rebuild_msec = (Time.get_ticks_usec() - started) / 1000.0
	return last_rebuild_msec


## { "triangles": int, "chunks": int, "last_rebuild_msec": float, "last_rebuild_chunks": int }
func get_stats() -> Dictionary:
	var tris := 10   # water body
	for t in _chunk_tris:
		tris += t
	return {
		"triangles": tris,
		"chunks": _chunks.size(),
		"last_rebuild_msec": last_rebuild_msec,
		"last_rebuild_chunks": last_rebuild_chunks,
	}


# --- internals ----------------------------------------------------------------------------

func _process(delta: float) -> void:
	if grid == null:
		return
	if _terrain_dirty:
		_mark_changed_chunks()
	if _pending_count() > 0:
		_process_pending_chunks()
	if _textures_dirty:
		_update_textures()
	var target := WorldSpace.water_y(grid.flood_level)
	if _water_y != target:
		_water_y = lerpf(_water_y, target, 1.0 - exp(-WATER_FOLLOW * delta))
		if absf(_water_y - target) < 0.0015:
			_water_y = target
		_push_water_level()
	if _lens_amount != _lens_target:
		_lens_amount = move_toward(_lens_amount, _lens_target, delta / LENS_FADE)
		_set_uniform(&"lens_amount", _lens_amount)


func _on_grid_changed(kind: StringName) -> void:
	if kind == &"terrain":
		_terrain_dirty = true
	if kind != &"flood":
		_layout_dirty = true
	_textures_dirty = true


func _ensure_nodes() -> void:
	if _terrain_mat != null:
		return
	_terrain_mat = ShaderMaterial.new()
	_terrain_mat.shader = TERRAIN_SHADER
	_water_mat = ShaderMaterial.new()
	_water_mat.shader = WATER_SHADER
	_water_mat.render_priority = 1
	_set_uniform(&"storm", storm)
	_set_uniform(&"lens_mode", _lens_mode)
	_set_uniform(&"lens_amount", _lens_amount)

	_chunk_tris.resize(TerrainMesher.CHUNK_COUNT)
	_pending.resize(TerrainMesher.CHUNK_COUNT)
	for i in TerrainMesher.CHUNK_COUNT:
		var chunk := MeshInstance3D.new()
		chunk.name = "Chunk%d" % i
		chunk.material_override = _terrain_mat
		add_child(chunk)
		_chunks.append(chunk)
		var water := MeshInstance3D.new()
		water.name = "CanalWater%d" % i
		water.material_override = _water_mat
		water.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		water.visible = false
		add_child(water)
		_chunk_water.append(water)

	_water_body = MeshInstance3D.new()
	_water_body.name = "WaterBody"
	_water_body.mesh = TerrainMesher.build_water_body()
	_water_body.material_override = _water_mat
	_water_body.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_water_body)

	_table = MeshInstance3D.new()
	_table.name = "Table"
	var plane := PlaneMesh.new()
	plane.size = Vector2(900.0, 900.0)
	_table.mesh = plane
	_table_mat = StandardMaterial3D.new()
	_table_mat.albedo_color = TABLE_COLOR.lerp(TABLE_STORM_COLOR, storm)
	_table_mat.roughness = 1.0
	_table_mat.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	_table.material_override = _table_mat
	_table.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_table.position = Vector3(BasinGrid.SIZE * 0.5, TerrainMesher.SKIRT_Y, BasinGrid.SIZE * 0.5)
	_table.visible = show_table
	add_child(_table)

	_cursor = TerrainCursor.new()
	_cursor.name = "Cursor"
	add_child(_cursor)


func _build_chunk(cx: int, cy: int) -> void:
	var i := cy * TerrainMesher.CHUNKS_PER_SIDE + cx
	var built := _mesher.build_chunk(grid, cx, cy)
	_chunks[i].mesh = built["terrain"]
	_chunk_water[i].mesh = built["water"]
	_chunk_water[i].visible = built["water"] != null
	_chunk_tris[i] = built["triangles"]


func _snapshot_layout() -> void:
	_prev_elevation = grid.elevation.duplicate()
	_prev_river = grid.river.duplicate()
	_prev_canal = grid.canal.duplicate()


## Diffs the layout against the last build and queues only the chunks near changed tiles.
func _mark_changed_chunks() -> void:
	_terrain_dirty = false
	var started := Time.get_ticks_usec()
	var elevation := grid.elevation
	var river := grid.river
	var canal := grid.canal
	if elevation.size() != _prev_elevation.size() or river.size() != _prev_river.size() or canal.size() != _prev_canal.size():
		rebuild_all()
		return
	if elevation == _prev_elevation and river == _prev_river and canal == _prev_canal:
		return
	var size := BasinGrid.SIZE
	var cs := TerrainMesher.CHUNK_SIZE
	var per_side := TerrainMesher.CHUNKS_PER_SIDE
	var min_x := size
	var min_y := size
	var max_x := -1
	var max_y := -1
	for i in BasinGrid.TILE_COUNT:
		if elevation[i] == _prev_elevation[i] and river[i] == _prev_river[i] and canal[i] == _prev_canal[i]:
			continue
		var x := i % size
		var y := i / size
		min_x = mini(min_x, x)
		min_y = mini(min_y, y)
		max_x = maxi(max_x, x)
		max_y = maxi(max_y, y)
		# A tile's mesh depends on tiles up to two away (river shelves, open water) plus the
		# neighbour's profile for shared walls: mark every chunk within three tiles.
		for cy in range(maxi(y - 3, 0) / cs, mini(y + 3, size - 1) / cs + 1):
			for cx in range(maxi(x - 3, 0) / cs, mini(x + 3, size - 1) / cs + 1):
				_pending[cy * per_side + cx] = 1
	_mesher.update_profiles(grid, Rect2i(min_x - 3, min_y - 3, max_x - min_x + 7, max_y - min_y + 7))
	_snapshot_layout()
	if _pending_count() > 0 and _rebuild_chunks == 0:
		_rebuild_usec = 0
	_rebuild_usec += Time.get_ticks_usec() - started


func _pending_count() -> int:
	return _pending.count(1)


## Rebuilds queued chunks until the per-frame budget is used up (always at least one), so
## even a map-wide change is spread over a few frames instead of one long hitch.
func _process_pending_chunks() -> void:
	var started := Time.get_ticks_usec()
	var per_side := TerrainMesher.CHUNKS_PER_SIDE
	for i in TerrainMesher.CHUNK_COUNT:
		if _pending[i] == 0:
			continue
		_build_chunk(i % per_side, i / per_side)
		_pending[i] = 0
		_rebuild_chunks += 1
		if (Time.get_ticks_usec() - started) / 1000.0 >= REBUILD_BUDGET_MSEC:
			break
	_rebuild_usec += Time.get_ticks_usec() - started
	_terrain_revision += 1
	if _pending_count() == 0:
		last_rebuild_chunks = _rebuild_chunks
		last_rebuild_msec = _rebuild_usec / 1000.0
		_rebuild_chunks = 0
		_rebuild_usec = 0


## Uploads the per-tile data texture, and the layout texture when anything but the flood
## level changed.
func _update_textures() -> void:
	_textures_dirty = false
	var data := grid.to_data_image()
	if _data_tex == null:
		_data_tex = ImageTexture.create_from_image(data)
		_layout_tex = ImageTexture.create_from_image(grid.to_layout_image())
		for mat: ShaderMaterial in [_terrain_mat, _water_mat]:
			mat.set_shader_parameter(&"data_tex", _data_tex)
			mat.set_shader_parameter(&"layout_tex", _layout_tex)
	else:
		_data_tex.update(data)
		if _layout_dirty:
			_layout_tex.update(grid.to_layout_image())
	_layout_dirty = false


func _push_water_level() -> void:
	_set_uniform(&"water_y", _water_y)


func _set_uniform(uniform: StringName, value: Variant) -> void:
	if _terrain_mat != null:
		_terrain_mat.set_shader_parameter(uniform, value)
		_water_mat.set_shader_parameter(uniform, value)
