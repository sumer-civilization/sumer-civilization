extends RefCounted
## Builds the stepped voxel terrain meshes of a BasinGrid, one chunk at a time.
##
## Every tile owns a 3 x 3 "profile" of sub-cells (a uniform tile only uses cell 0):
##   - land: one flat cell at elevation * 0.5
##   - river: bed at RIVER_BED_Y with an underwater shelf along every bank (stepped banks),
##     RIVER_DEEP_Y in open water
##   - canal / sluice: a trench CANAL_DEPTH deep running towards every neighbouring channel,
##     framed by thin, slightly raised mudbrick rims
## Tops are emitted per cell and vertical walls wherever a cell is higher than its neighbour,
## which also yields the cut-earth skirt (the outside of the map counts as SKIRT_Y).
##
## Vertex format consumed by salt_crust_terrain.gdshader:
##   UV      = centre of the owning tile / 64 (data-texture lookup that is stable on walls)
##   COLOR.r = per-tile random variation, COLOR.g = baked occlusion (1 = open),
##   COLOR.a = (material id + 0.5) / 8, see `Mat`.
## Canal water quads use euphrates_water.gdshader: UV = tile centre / 64,
##   UV2 = (0 = canal water, reference surface height),
##   COLOR.rg = 0.5 + 0.5 * direction from the tile centre towards the neighbouring channel the
##   trench arm leads to ((0.5, 0.5) on the centre cell): the shader turns it into the flow
##   direction by comparing the water_flow of the two tiles.

const BasinGrid := preload("res://scripts/sim/basin_grid.gd")
const WorldSpace := preload("res://scripts/world/world_space.gd")

const SIZE := BasinGrid.SIZE
const CHUNK_SIZE := 16
const CHUNKS_PER_SIDE := SIZE / CHUNK_SIZE
const CHUNK_COUNT := CHUNKS_PER_SIDE * CHUNKS_PER_SIDE

## Bottom of the diorama slab.
const SKIRT_Y := -2.0
const RIVER_SHELF_Y := -0.3
const RIVER_BED_Y := -0.6
const RIVER_DEEP_Y := -0.8
const RIVER_SHELF_WIDTH := 0.25
const CANAL_DEPTH := 0.3
const CANAL_RIM_WIDTH := 0.125
const CANAL_RIM_RAISE := 0.04
const GATE_HEIGHT := 0.5

enum Mat { GROUND = 0, CLIFF = 1, SKIRT = 2, RIVER_BED = 3, RIM = 4, CANAL_BED = 5, GATE = 6 }

const _WEST := 0
const _EAST := 1
const _NORTH := 2
const _SOUTH := 3
const _DX := [-1, 1, 0, 0]
const _DY := [0, 0, -1, 1]
## Sub-cells (row * 3 + column) touching each side, ordered along the edge.
const _SIDE_CELLS := [[0, 3, 6], [2, 5, 8], [0, 1, 2], [6, 7, 8]]
const _EPS := 0.0005

## Per-tile profile: `inset` 0 = uniform tile (only cell 0 valid), otherwise the width of the
## outer ring of sub-cells.
var inset := PackedFloat32Array()
var heights := PackedFloat32Array()
var mats := PackedByteArray()

var _v := PackedVector3Array()
var _n := PackedVector3Array()
var _c := PackedColorArray()
var _uv := PackedVector2Array()
var _ix := PackedInt32Array()

var _wv := PackedVector3Array()
var _wn := PackedVector3Array()
var _wuv := PackedVector2Array()
var _wuv2 := PackedVector2Array()
var _wc := PackedColorArray()
var _wix := PackedInt32Array()


func _init() -> void:
	inset.resize(BasinGrid.TILE_COUNT)
	heights.resize(BasinGrid.TILE_COUNT * 9)
	mats.resize(BasinGrid.TILE_COUNT * 9)


static func tile_hash(x: int, y: int) -> float:
	var h := (x * 374761393 + y * 668265263) & 0x7FFFFFFF
	h = ((h ^ (h >> 13)) * 1274126177) & 0x7FFFFFFF
	return float((h ^ (h >> 16)) & 0xFFFF) / 65535.0


## Recomputes the tile profiles inside `rect` (clipped to the grid).
func update_profiles(grid: BasinGrid, rect: Rect2i = Rect2i(0, 0, SIZE, SIZE)) -> void:
	var r := rect.intersection(Rect2i(0, 0, SIZE, SIZE))
	for y in range(r.position.y, r.end.y):
		for x in range(r.position.x, r.end.x):
			_compute_profile(grid, x, y)


## Builds one chunk. Profiles of the chunk and a one-tile border must be current.
## Returns { "terrain": ArrayMesh, "water": ArrayMesh or null, "triangles": int }.
func build_chunk(grid: BasinGrid, cx: int, cy: int) -> Dictionary:
	_v.clear()
	_n.clear()
	_c.clear()
	_uv.clear()
	_ix.clear()
	_wv.clear()
	_wn.clear()
	_wuv.clear()
	_wuv2.clear()
	_wc.clear()
	_wix.clear()
	var x0 := cx * CHUNK_SIZE
	var y0 := cy * CHUNK_SIZE
	for y in range(y0, y0 + CHUNK_SIZE):
		for x in range(x0, x0 + CHUNK_SIZE):
			_emit_tile(grid, x, y)

	var terrain := ArrayMesh.new()
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = _v
	arrays[Mesh.ARRAY_NORMAL] = _n
	arrays[Mesh.ARRAY_COLOR] = _c
	arrays[Mesh.ARRAY_TEX_UV] = _uv
	arrays[Mesh.ARRAY_INDEX] = _ix
	terrain.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)

	var water: ArrayMesh = null
	if not _wv.is_empty():
		water = ArrayMesh.new()
		var warrays := []
		warrays.resize(Mesh.ARRAY_MAX)
		warrays[Mesh.ARRAY_VERTEX] = _wv
		warrays[Mesh.ARRAY_NORMAL] = _wn
		warrays[Mesh.ARRAY_TEX_UV] = _wuv
		warrays[Mesh.ARRAY_TEX_UV2] = _wuv2
		warrays[Mesh.ARRAY_COLOR] = _wc
		warrays[Mesh.ARRAY_INDEX] = _wix
		water.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, warrays)
	return {"terrain": terrain, "water": water, "triangles": (_ix.size() + _wix.size()) / 3}


## Height of the highest point of a tile's rendered surface (rim of a canal, ground of land,
## shelf of a river bank).
func tile_max_height(x: int, y: int) -> float:
	var i := y * SIZE + x
	if inset[i] == 0.0:
		return heights[i * 9]
	var best := -INF
	for k in 9:
		best = maxf(best, heights[i * 9 + k])
	return best


# --- profiles -----------------------------------------------------------------------------

func _compute_profile(grid: BasinGrid, x: int, y: int) -> void:
	var i := y * SIZE + x
	var o := i * 9
	if grid.river[i] != 0:
		var w := _is_bank(grid, x - 1, y)
		var e := _is_bank(grid, x + 1, y)
		var n := _is_bank(grid, x, y - 1)
		var s := _is_bank(grid, x, y + 1)
		var nw := w or n or _is_bank(grid, x - 1, y - 1)
		var ne := e or n or _is_bank(grid, x + 1, y - 1)
		var sw := w or s or _is_bank(grid, x - 1, y + 1)
		var se := e or s or _is_bank(grid, x + 1, y + 1)
		if not (nw or ne or sw or se):
			inset[i] = 0.0
			heights[o] = RIVER_DEEP_Y if _is_open_water(grid, x, y) else RIVER_BED_Y
			mats[o] = Mat.RIVER_BED
			return
		inset[i] = RIVER_SHELF_WIDTH
		for k in 9:
			heights[o + k] = RIVER_BED_Y
			mats[o + k] = Mat.RIVER_BED
		if nw: heights[o] = RIVER_SHELF_Y
		if n: heights[o + 1] = RIVER_SHELF_Y
		if ne: heights[o + 2] = RIVER_SHELF_Y
		if w: heights[o + 3] = RIVER_SHELF_Y
		if e: heights[o + 5] = RIVER_SHELF_Y
		if sw: heights[o + 6] = RIVER_SHELF_Y
		if s: heights[o + 7] = RIVER_SHELF_Y
		if se: heights[o + 8] = RIVER_SHELF_Y
		return
	var surface := WorldSpace.surface_y(grid.elevation[i])
	if grid.canal[i] != BasinGrid.Canal.NONE:
		var bed := surface - CANAL_DEPTH
		inset[i] = CANAL_RIM_WIDTH
		for k in 9:
			heights[o + k] = surface + CANAL_RIM_RAISE
			mats[o + k] = Mat.RIM
		heights[o + 4] = bed
		mats[o + 4] = Mat.CANAL_BED
		if _is_channel(grid, x, y - 1):
			heights[o + 1] = bed
			mats[o + 1] = Mat.CANAL_BED
		if _is_channel(grid, x - 1, y):
			heights[o + 3] = bed
			mats[o + 3] = Mat.CANAL_BED
		if _is_channel(grid, x + 1, y):
			heights[o + 5] = bed
			mats[o + 5] = Mat.CANAL_BED
		if _is_channel(grid, x, y + 1):
			heights[o + 7] = bed
			mats[o + 7] = Mat.CANAL_BED
		return
	inset[i] = 0.0
	heights[o] = surface
	mats[o] = Mat.GROUND


## In-bounds tile that is not river: the river gets a shelf against it.
static func _is_bank(grid: BasinGrid, x: int, y: int) -> bool:
	if x < 0 or y < 0 or x >= SIZE or y >= SIZE:
		return false
	return grid.river[y * SIZE + x] == 0


static func _is_channel(grid: BasinGrid, x: int, y: int) -> bool:
	if x < 0 or y < 0 or x >= SIZE or y >= SIZE:
		return false
	var i := y * SIZE + x
	return grid.river[i] != 0 or grid.canal[i] != BasinGrid.Canal.NONE


## No bank within two tiles: the deep middle of a wide river.
static func _is_open_water(grid: BasinGrid, x: int, y: int) -> bool:
	for dy in range(-2, 3):
		for dx in range(-2, 3):
			if _is_bank(grid, x + dx, y + dy):
				return false
	return true


static func _wall_mat(cell_mat: int) -> int:
	return Mat.CLIFF if cell_mat == Mat.GROUND else cell_mat


static func _seg(mid: float, a: float) -> int:
	if mid < a:
		return 0
	return 2 if mid > 1.0 - a else 1


# --- emission -----------------------------------------------------------------------------

func _emit_tile(grid: BasinGrid, x: int, y: int) -> void:
	var i := y * SIZE + x
	var o := i * 9
	var a := inset[i]
	var tvar := tile_hash(x, y)
	var uv := Vector2((x + 0.5) / SIZE, (y + 0.5) / SIZE)
	if a == 0.0:
		var h := heights[o]
		_top(x, y, x + 1.0, y + 1.0, h, tvar, mats[o], uv)
		# Fast path: interior tile whose four neighbours are uniform and at least as high
		# needs no walls at all (most of the map).
		if x > 0 and y > 0 and x < SIZE - 1 and y < SIZE - 1 \
				and inset[i - 1] == 0.0 and inset[i + 1] == 0.0 and inset[i - SIZE] == 0.0 and inset[i + SIZE] == 0.0 \
				and heights[o - 9] >= h and heights[o + 9] >= h and heights[o - SIZE * 9] >= h and heights[o + SIZE * 9] >= h:
			return
	else:
		var b := [0.0, a, 1.0 - a, 1.0]
		for r in 3:
			for c in 3:
				var k := r * 3 + c
				_top(x + b[c], y + b[r], x + b[c + 1], y + b[r + 1], heights[o + k], tvar, mats[o + k], uv)
		# Walls between sub-cells of different height.
		for r in 3:
			for c in 2:
				var k := o + r * 3 + c
				var h0 := heights[k]
				var h1 := heights[k + 1]
				if h0 > h1 + _EPS:
					_wall_x(x + b[c + 1], y + b[r], y + b[r + 1], h1, h0, true, tvar, _wall_mat(mats[k]), uv)
				elif h1 > h0 + _EPS:
					_wall_x(x + b[c + 1], y + b[r], y + b[r + 1], h0, h1, false, tvar, _wall_mat(mats[k + 1]), uv)
		for r in 2:
			for c in 3:
				var k := o + r * 3 + c
				var h0 := heights[k]
				var h1 := heights[k + 3]
				if h0 > h1 + _EPS:
					_wall_z(y + b[r + 1], x + b[c], x + b[c + 1], h1, h0, true, tvar, _wall_mat(mats[k]), uv)
				elif h1 > h0 + _EPS:
					_wall_z(y + b[r + 1], x + b[c], x + b[c + 1], h0, h1, false, tvar, _wall_mat(mats[k + 3]), uv)
	for side in 4:
		_emit_side(x, y, side, tvar, uv)
	var canal := grid.canal[i]
	if canal != BasinGrid.Canal.NONE:
		_emit_canal_water(grid, x, y, uv)
		if canal != BasinGrid.Canal.CANAL:
			_emit_sluice(grid, x, y, canal == BasinGrid.Canal.SLUICE_OPEN, tvar, uv)


## Walls on one outer side of a tile, wherever this tile is higher than its neighbour.
func _emit_side(x: int, y: int, side: int, tvar: float, uv: Vector2) -> void:
	var nx: int = x + _DX[side]
	var ny: int = y + _DY[side]
	var i := y * SIZE + x
	var o := i * 9
	var a := inset[i]
	var oob := nx < 0 or ny < 0 or nx >= SIZE or ny >= SIZE
	var no := 0 if oob else (ny * SIZE + nx) * 9
	var b := 0.0 if oob else inset[ny * SIZE + nx]
	if a == 0.0 and b == 0.0:
		var hm := heights[o]
		var hn := SKIRT_Y if oob else heights[no]
		if hm > hn + _EPS:
			_side_wall(x, y, side, 0.0, 1.0, hn, hm, tvar, Mat.SKIRT if oob else _wall_mat(mats[o]), uv)
		return
	var cells: Array = _SIDE_CELLS[side]
	var ncells: Array = _SIDE_CELLS[side ^ 1]
	var bp := PackedFloat32Array([0.0, 1.0])
	if a > 0.0:
		bp.append(a)
		bp.append(1.0 - a)
	if b > 0.0 and b != a:
		bp.append(b)
		bp.append(1.0 - b)
	bp.sort()
	for s in bp.size() - 1:
		var s0 := bp[s]
		var s1 := bp[s + 1]
		var mid := (s0 + s1) * 0.5
		var km: int = 0 if a == 0.0 else cells[_seg(mid, a)]
		var hm := heights[o + km]
		var hn := SKIRT_Y
		if not oob:
			var kn: int = 0 if b == 0.0 else ncells[_seg(mid, b)]
			hn = heights[no + kn]
		if hm > hn + _EPS:
			_side_wall(x, y, side, s0, s1, hn, hm, tvar, Mat.SKIRT if oob else _wall_mat(mats[o + km]), uv)


func _side_wall(x: int, y: int, side: int, s0: float, s1: float, lo: float, hi: float, tvar: float, mat: int, uv: Vector2) -> void:
	match side:
		_WEST:
			_wall_x(x, y + s0, y + s1, lo, hi, false, tvar, mat, uv)
		_EAST:
			_wall_x(x + 1.0, y + s0, y + s1, lo, hi, true, tvar, mat, uv)
		_NORTH:
			_wall_z(y, x + s0, x + s1, lo, hi, false, tvar, mat, uv)
		_SOUTH:
			_wall_z(y + 1.0, x + s0, x + s1, lo, hi, true, tvar, mat, uv)


func _top(x0: float, z0: float, x1: float, z1: float, h: float, tvar: float, mat: int, uv: Vector2) -> void:
	var base := _v.size()
	_v.append(Vector3(x0, h, z0))
	_v.append(Vector3(x1, h, z0))
	_v.append(Vector3(x1, h, z1))
	_v.append(Vector3(x0, h, z1))
	var col := Color(tvar, 1.0, 1.0, (mat + 0.5) / 8.0)
	for k in 4:
		_n.append(Vector3.UP)
		_c.append(col)
		_uv.append(uv)
	_quad_indices(_ix, base)


## Vertical wall on the plane X = `px` spanning z0..z1 and lo..hi, facing +X or -X.
func _wall_x(px: float, z0: float, z1: float, lo: float, hi: float, positive: bool, tvar: float, mat: int, uv: Vector2) -> void:
	var base := _v.size()
	if positive:
		_v.append(Vector3(px, hi, z1))
		_v.append(Vector3(px, hi, z0))
		_v.append(Vector3(px, lo, z0))
		_v.append(Vector3(px, lo, z1))
	else:
		_v.append(Vector3(px, hi, z0))
		_v.append(Vector3(px, hi, z1))
		_v.append(Vector3(px, lo, z1))
		_v.append(Vector3(px, lo, z0))
	_wall_attributes(Vector3.RIGHT if positive else Vector3.LEFT, hi - lo, tvar, mat, uv)
	_quad_indices(_ix, base)


## Vertical wall on the plane Z = `pz` spanning x0..x1 and lo..hi, facing +Z or -Z.
func _wall_z(pz: float, x0: float, x1: float, lo: float, hi: float, positive: bool, tvar: float, mat: int, uv: Vector2) -> void:
	var base := _v.size()
	if positive:
		_v.append(Vector3(x0, hi, pz))
		_v.append(Vector3(x1, hi, pz))
		_v.append(Vector3(x1, lo, pz))
		_v.append(Vector3(x0, lo, pz))
	else:
		_v.append(Vector3(x1, hi, pz))
		_v.append(Vector3(x0, hi, pz))
		_v.append(Vector3(x0, lo, pz))
		_v.append(Vector3(x1, lo, pz))
	_wall_attributes(Vector3.BACK if positive else Vector3.FORWARD, hi - lo, tvar, mat, uv)
	_quad_indices(_ix, base)


## Attributes for a wall quad whose vertices were appended top, top, bottom, bottom.
func _wall_attributes(normal: Vector3, height: float, tvar: float, mat: int, uv: Vector2) -> void:
	var a := (mat + 0.5) / 8.0
	var bottom_ao := 1.0 if mat == Mat.SKIRT else 1.0 - minf(height, 1.0) * 0.32
	var top := Color(tvar, 1.0, 1.0, a)
	var bottom := Color(tvar, bottom_ao, 1.0, a)
	_c.append(top)
	_c.append(top)
	_c.append(bottom)
	_c.append(bottom)
	for k in 4:
		_n.append(normal)
		_uv.append(uv)


static func _quad_indices(ix: PackedInt32Array, base: int) -> void:
	ix.append(base)
	ix.append(base + 1)
	ix.append(base + 2)
	ix.append(base)
	ix.append(base + 2)
	ix.append(base + 3)


## Axis-aligned box without a bottom face.
func _box(lo: Vector3, hi: Vector3, tvar: float, mat: int, uv: Vector2) -> void:
	_top(lo.x, lo.z, hi.x, hi.z, hi.y, tvar, mat, uv)
	_wall_x(lo.x, lo.z, hi.z, lo.y, hi.y, false, tvar, mat, uv)
	_wall_x(hi.x, lo.z, hi.z, lo.y, hi.y, true, tvar, mat, uv)
	_wall_z(lo.z, lo.x, hi.x, lo.y, hi.y, false, tvar, mat, uv)
	_wall_z(hi.z, lo.x, hi.x, lo.y, hi.y, true, tvar, mat, uv)


## True when the trench of a canal tile runs north-south rather than east-west.
static func _runs_north_south(grid: BasinGrid, x: int, y: int) -> bool:
	var ew := _is_channel(grid, x - 1, y) or _is_channel(grid, x + 1, y)
	var ns := _is_channel(grid, x, y - 1) or _is_channel(grid, x, y + 1)
	return ns and not ew


## Sluice: two mudbrick posts on the rims, a lintel, and a gate panel across the trench that
## sits in the water when closed and hangs under the lintel when open.
func _emit_sluice(grid: BasinGrid, x: int, y: int, open: bool, tvar: float, uv: Vector2) -> void:
	var surface := WorldSpace.surface_y(grid.elevation[y * SIZE + x])
	var rim := surface + CANAL_RIM_RAISE
	var top := surface + GATE_HEIGHT
	var post := 0.09   # half thickness along the flow
	var panel := 0.04
	var panel_lo := surface + 0.16 if open else surface - CANAL_DEPTH
	var panel_hi := top - 0.1 if open else surface + 0.1
	var w := CANAL_RIM_WIDTH
	if _runs_north_south(grid, x, y):
		var cz := y + 0.5
		_box(Vector3(x, rim, cz - post), Vector3(x + w, top, cz + post), tvar, Mat.RIM, uv)
		_box(Vector3(x + 1.0 - w, rim, cz - post), Vector3(x + 1.0, top, cz + post), tvar, Mat.RIM, uv)
		_box(Vector3(x + w, top - 0.1, cz - post), Vector3(x + 1.0 - w, top, cz + post), tvar, Mat.RIM, uv)
		_box(Vector3(x + w, panel_lo, cz - panel), Vector3(x + 1.0 - w, panel_hi, cz + panel), tvar, Mat.GATE, uv)
	else:
		var cx := x + 0.5
		_box(Vector3(cx - post, rim, y), Vector3(cx + post, top, y + w), tvar, Mat.RIM, uv)
		_box(Vector3(cx - post, rim, y + 1.0 - w), Vector3(cx + post, top, y + 1.0), tvar, Mat.RIM, uv)
		_box(Vector3(cx - post, top - 0.1, y + w), Vector3(cx + post, top, y + 1.0 - w), tvar, Mat.RIM, uv)
		_box(Vector3(cx - panel, panel_lo, y + w), Vector3(cx + panel, panel_hi, y + 1.0 - w), tvar, Mat.GATE, uv)


## Water quads over the trench cells of a canal tile, plus a small fall where the trench
## steps down into a lower channel. The shader hides them while the tile carries no flow.
func _emit_canal_water(grid: BasinGrid, x: int, y: int, uv: Vector2) -> void:
	var i := y * SIZE + x
	var o := i * 9
	var a := inset[i]
	var level := WorldSpace.surface_y(grid.elevation[i]) - WorldSpace.CANAL_WATER_DEPTH
	var b := [0.0, a, 1.0 - a, 1.0]
	var ref := Vector2(0.0, level)
	for r in 3:
		for c in 3:
			var k := r * 3 + c
			if mats[o + k] != Mat.CANAL_BED:
				continue
			var base := _wv.size()
			_wv.append(Vector3(x + b[c], level, y + b[r]))
			_wv.append(Vector3(x + b[c + 1], level, y + b[r]))
			_wv.append(Vector3(x + b[c + 1], level, y + b[r + 1]))
			_wv.append(Vector3(x + b[c], level, y + b[r + 1]))
			# Arm cells (1 north, 3 west, 5 east, 7 south) point at their neighbour.
			var arm := Color(0.5, 0.5, 0.0)
			match k:
				1: arm = Color(0.5, 0.0, 0.0)
				3: arm = Color(0.0, 0.5, 0.0)
				5: arm = Color(1.0, 0.5, 0.0)
				7: arm = Color(0.5, 1.0, 0.0)
			for q in 4:
				_wn.append(Vector3.UP)
				_wuv.append(uv)
				_wuv2.append(ref)
				_wc.append(arm)
			_quad_indices(_wix, base)
	for side in 4:
		var nx: int = x + _DX[side]
		var ny: int = y + _DY[side]
		if not _is_channel(grid, nx, ny):
			continue
		var ni := ny * SIZE + nx
		var other := WorldSpace.water_y(BasinGrid.BASE_WATER_LEVEL)
		if grid.river[ni] == 0:
			other = WorldSpace.surface_y(grid.elevation[ni]) - WorldSpace.CANAL_WATER_DEPTH
		if other > level - 0.05:
			continue
		var base := _wv.size()
		var normal := Vector3(_DX[side], 0.0, _DY[side])
		match side:
			_WEST:
				_wv.append(Vector3(x, level, y + a))
				_wv.append(Vector3(x, level, y + 1.0 - a))
				_wv.append(Vector3(x, other, y + 1.0 - a))
				_wv.append(Vector3(x, other, y + a))
			_EAST:
				_wv.append(Vector3(x + 1.0, level, y + 1.0 - a))
				_wv.append(Vector3(x + 1.0, level, y + a))
				_wv.append(Vector3(x + 1.0, other, y + a))
				_wv.append(Vector3(x + 1.0, other, y + 1.0 - a))
			_NORTH:
				_wv.append(Vector3(x + 1.0 - a, level, y))
				_wv.append(Vector3(x + a, level, y))
				_wv.append(Vector3(x + a, other, y))
				_wv.append(Vector3(x + 1.0 - a, other, y))
			_SOUTH:
				_wv.append(Vector3(x + a, level, y + 1.0))
				_wv.append(Vector3(x + 1.0 - a, level, y + 1.0))
				_wv.append(Vector3(x + 1.0 - a, other, y + 1.0))
				_wv.append(Vector3(x + a, other, y + 1.0))
		var fall := Color(0.5 + 0.5 * _DX[side], 0.5 + 0.5 * _DY[side], 0.0)
		for q in 4:
			_wn.append(normal)
			_wuv.append(uv)
			_wuv2.append(ref)
			_wc.append(fall)
		_quad_indices(_wix, base)


# --- water body ---------------------------------------------------------------------------

## The river / flood body: one plane over the slab plus four side sheets just inside the slab
## faces (visible only where the terrain edge is lower than the water, e.g. the river mouth).
## UV2.x: 1 = vertex follows the animated water level, 2 = static vertex clamped below it.
static func build_water_body() -> ArrayMesh:
	var v := PackedVector3Array()
	var n := PackedVector3Array()
	var uv := PackedVector2Array()
	var uv2 := PackedVector2Array()
	var ix := PackedInt32Array()
	var s := float(SIZE)
	var inset_edge := 0.002
	v.append(Vector3(0.0, 0.0, 0.0))
	v.append(Vector3(s, 0.0, 0.0))
	v.append(Vector3(s, 0.0, s))
	v.append(Vector3(0.0, 0.0, s))
	for k in 4:
		n.append(Vector3.UP)
		uv.append(Vector2.ZERO)
		uv2.append(Vector2(1.0, 0.0))
	_quad_indices(ix, 0)
	var lo := inset_edge
	var hi := s - inset_edge
	# Each sheet: top-left and top-right corner as seen from outside the slab, then its normal.
	var sheets := [
		[Vector3(lo, 0.0, lo), Vector3(lo, 0.0, hi), Vector3.LEFT],
		[Vector3(hi, 0.0, hi), Vector3(hi, 0.0, lo), Vector3.RIGHT],
		[Vector3(hi, 0.0, lo), Vector3(lo, 0.0, lo), Vector3.FORWARD],
		[Vector3(lo, 0.0, hi), Vector3(hi, 0.0, hi), Vector3.BACK],
	]
	for sheet: Array in sheets:
		var base := v.size()
		var tl: Vector3 = sheet[0]
		var tr: Vector3 = sheet[1]
		v.append(tl)
		v.append(tr)
		v.append(Vector3(tr.x, SKIRT_Y, tr.z))
		v.append(Vector3(tl.x, SKIRT_Y, tl.z))
		for k in 4:
			n.append(sheet[2])
			uv.append(Vector2.ZERO)
		uv2.append(Vector2(1.0, 0.0))
		uv2.append(Vector2(1.0, 0.0))
		uv2.append(Vector2(2.0, 0.0))
		uv2.append(Vector2(2.0, 0.0))
		_quad_indices(ix, base)
	var mesh := ArrayMesh.new()
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = v
	arrays[Mesh.ARRAY_NORMAL] = n
	arrays[Mesh.ARRAY_TEX_UV] = uv
	arrays[Mesh.ARRAY_TEX_UV2] = uv2
	arrays[Mesh.ARRAY_INDEX] = ix
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.custom_aabb = AABB(Vector3(0.0, SKIRT_Y, 0.0), Vector3(s, 8.0, s))
	return mesh
