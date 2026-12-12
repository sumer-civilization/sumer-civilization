extends Node3D
## Natural scenery scattered over the basin: date palms near water on the low terraces, reed
## clumps along the river banks, rocks on the high ground and the odd patch of rubble.
##
## The scatter is a pure function of the tile coordinates (seeded integer hash), so it is
## stable across rebuilds and identical for every player of a map. Nothing is placed on
## river / canal tiles or on tiles occupied by a building. Each prop type is one
## MultiMeshInstance3D. Rebuilds are coalesced: at most one per frame, on the next frame
## after the grid emits `terrain` or a building is added / removed.

const BasinGrid := preload("res://scripts/sim/basin_grid.gd")
const WorldSpace := preload("res://scripts/world/world_space.gd")
const VoxelLibrary := preload("res://scripts/voxel/voxel_library.gd")
const VoxelModel := preload("res://scripts/voxel/voxel_model.gd")
const Models := preload("res://scripts/voxel/models.gd")

## Furthest distance (tiles) from water that still counts as "near water".
const WATER_REACH := 5
const SEED := 9173

## Tuning: chance per eligible tile.
const PALM_CHANCE_BY_DISTANCE: Array[float] = [0.0, 0.26, 0.2, 0.12, 0.06, 0.03]
const REED_CHANCE_BY_DISTANCE: Array[float] = [0.0, 0.5, 0.16]
const ROCK_CHANCE := 0.04
const RUBBLE_CHANCE := 0.008

var sim
var _layers: Dictionary = {}       ## "palm0" -> MultiMeshInstance3D
var _dirty := false
var _instance_total := 0


## Binds to a GameSim (or anything with `grid`, `building_added`, `building_removed`).
func setup(p_sim) -> void:
	if sim != null:
		if sim.grid.changed.is_connected(_on_grid_changed):
			sim.grid.changed.disconnect(_on_grid_changed)
		if sim.building_added.is_connected(_on_building_event):
			sim.building_added.disconnect(_on_building_event)
		if sim.building_removed.is_connected(_on_building_event):
			sim.building_removed.disconnect(_on_building_event)
	sim = p_sim
	if sim == null:
		return
	sim.grid.changed.connect(_on_grid_changed)
	sim.building_added.connect(_on_building_event)
	sim.building_removed.connect(_on_building_event)
	rebuild()


## Number of prop instances currently placed (all layers).
func instance_count() -> int:
	return _instance_total


## Requests a rebuild on the next frame (coalesces bursts of changes).
func queue_rebuild() -> void:
	_dirty = true
	set_process(true)


func _on_grid_changed(kind: StringName) -> void:
	if kind == &"terrain":
		queue_rebuild()


func _on_building_event(_b) -> void:
	queue_rebuild()


func _process(_delta: float) -> void:
	if _dirty:
		_dirty = false
		rebuild()
	set_process(false)


## Recomputes every prop transform from the grid.
func rebuild() -> void:
	_dirty = false
	if sim == null:
		return
	var grid = sim.grid
	var size: int = BasinGrid.SIZE
	var river_dist := _distance_field(grid, true)
	var water_dist := _distance_field(grid, false)
	var buffers: Dictionary = {}
	for y in size:
		for x in size:
			var i := y * size + x
			if grid.river[i] != 0 or grid.canal[i] != 0 or grid.building[i] != 0:
				continue
			var elev: int = grid.elevation[i]
			var ground := WorldSpace.surface_y(elev)
			var dw: int = water_dist[i]
			var dr: int = river_dist[i]
			var r := VoxelModel.rand3(x, y, 0, SEED)
			# low-frequency grove mask so palms and reeds come in clusters, with clearings
			var grove := _grove(x, y)
			# reeds hug the river on the lowest land
			if elev <= 1 and dr < REED_CHANCE_BY_DISTANCE.size():
				var chance := REED_CHANCE_BY_DISTANCE[dr] * (0.45 + grove)
				if r < chance:
					var clumps := 1 + VoxelModel.hash3(x, y, 1, SEED) % 3
					for k in clumps:
						_add(buffers, "reed_clump", x, y, 10 + k, ground, 0.6, 0.95, 0.16)
					continue
			# date palms on the first terraces, close to any water
			if elev >= 1 and elev <= 2 and dw < PALM_CHANCE_BY_DISTANCE.size():
				var chance := PALM_CHANCE_BY_DISTANCE[dw] * (0.25 + 1.5 * grove)
				if r < chance:
					_add(buffers, "palm", x, y, 20, ground, 0.75, 1.05, 0.3)
					if VoxelModel.rand3(x, y, 2, SEED) < 0.3:
						_add(buffers, "palm", x, y, 21, ground, 0.6, 0.85, 0.12)
					continue
			# rocks on the high ground
			if elev >= 3:
				if r < ROCK_CHANCE * (0.6 + 0.4 * (elev - 3)):
					_add(buffers, "rock", x, y, 30, ground, 0.7, 1.25, 0.2)
					if VoxelModel.rand3(x, y, 3, SEED) < 0.4:
						_add(buffers, "rock", x, y, 31, ground, 0.6, 1.0, 0.12)
					continue
			if elev >= 1 and r > 1.0 - RUBBLE_CHANCE:
				_add(buffers, "rubble", x, y, 40, ground, 0.8, 1.2, 0.25)
	_instance_total = 0
	for key: String in buffers:
		_instance_total += (buffers[key] as PackedFloat32Array).size() / 12
	_apply(buffers)


## Appends one instance to the layer "<prop><variant>". The position inside the tile, yaw and
## scale all come from the tile hash; `margin` keeps the prop away from the tile edge.
func _add(buffers: Dictionary, prop: String, x: int, y: int, salt: int, ground: float, scale_min: float, scale_max: float, margin: float) -> void:
	var h := VoxelModel.hash3(x, y, salt, SEED)
	var variants := Models.variant_count(StringName(prop))
	var key := "%s%d" % [prop, h % variants]
	if not buffers.has(key):
		buffers[key] = PackedFloat32Array()
	var u := float((h >> 4) & 0x3FF) / 1023.0
	var v := float((h >> 14) & 0x3FF) / 1023.0
	var w := float((h >> 24) & 0x7F) / 127.0
	var px := x + margin + u * (1.0 - 2.0 * margin)
	var pz := y + margin + v * (1.0 - 2.0 * margin)
	var yaw := float(VoxelModel.hash3(x, y, salt + 100, SEED) & 0xFFFF) / 65535.0 * TAU
	var s := lerpf(scale_min, scale_max, w)
	var c := cos(yaw) * s
	var sn := sin(yaw) * s
	# Transform3D rows (basis | origin) for a yaw rotation with uniform scale
	var buffer: PackedFloat32Array = buffers[key]
	buffer.append_array([c, 0.0, sn, px, 0.0, s, 0.0, ground, -sn, 0.0, c, pz])
	buffers[key] = buffer


func _apply(buffers: Dictionary) -> void:
	for key: String in _layers:
		if not buffers.has(key):
			(_layers[key] as MultiMeshInstance3D).visible = false
	for key: String in buffers:
		var buffer: PackedFloat32Array = buffers[key]
		var layer: MultiMeshInstance3D = _layers.get(key)
		if layer == null:
			layer = MultiMeshInstance3D.new()
			layer.name = key
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			var variant := int(key.right(1))
			mm.mesh = VoxelLibrary.mesh(StringName(key.left(key.length() - 1)), 1, variant)
			layer.multimesh = mm
			layer.custom_aabb = AABB(Vector3(-1, -1, -1), Vector3(BasinGrid.SIZE + 2, 8, BasinGrid.SIZE + 2))
			if key.begins_with("reed") or key.begins_with("rubble"):
				layer.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(layer)
			_layers[key] = layer
		var count := buffer.size() / 12
		if layer.multimesh.instance_count != count:
			layer.multimesh.instance_count = count
		if count > 0:
			layer.multimesh.buffer = buffer
		layer.visible = count > 0


## Smooth 0..1 value noise over ~6-tile cells (bilinear blend of hashed lattice values).
func _grove(x: int, y: int) -> float:
	var fx := x / 6.0
	var fy := y / 6.0
	var x0 := int(floor(fx))
	var y0 := int(floor(fy))
	var tx := fx - x0
	var ty := fy - y0
	tx = tx * tx * (3.0 - 2.0 * tx)
	ty = ty * ty * (3.0 - 2.0 * ty)
	var a := VoxelModel.rand3(x0, y0, 50, SEED)
	var b := VoxelModel.rand3(x0 + 1, y0, 50, SEED)
	var c := VoxelModel.rand3(x0, y0 + 1, 50, SEED)
	var d := VoxelModel.rand3(x0 + 1, y0 + 1, 50, SEED)
	return lerpf(lerpf(a, b, tx), lerpf(c, d, tx), ty)


## Chebyshev-ish (4-neighbour BFS) distance in tiles to the nearest river tile, or to any
## river / canal tile when `river_only` is false. Capped at WATER_REACH + 1.
func _distance_field(grid, river_only: bool) -> PackedByteArray:
	var size: int = BasinGrid.SIZE
	var dist := PackedByteArray()
	dist.resize(size * size)
	dist.fill(WATER_REACH + 1)
	var frontier := PackedInt32Array()
	for i in size * size:
		if grid.river[i] != 0 or (not river_only and grid.canal[i] != 0):
			dist[i] = 0
			frontier.append(i)
	var d := 0
	while not frontier.is_empty() and d < WATER_REACH:
		d += 1
		var next := PackedInt32Array()
		for i in frontier:
			var x := i % size
			var y := i / size
			if x > 0 and dist[i - 1] > d:
				dist[i - 1] = d
				next.append(i - 1)
			if x < size - 1 and dist[i + 1] > d:
				dist[i + 1] = d
				next.append(i + 1)
			if y > 0 and dist[i - size] > d:
				dist[i - size] = d
				next.append(i - size)
			if y < size - 1 and dist[i + size] > d:
				dist[i + size] = d
				next.append(i + size)
		frontier = next
	return dist
