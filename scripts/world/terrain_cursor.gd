extends MeshInstance3D
## Tile cursor drawn on the terrain: a faint fill plus a crisp outline that follows each
## tile's own surface height, so a footprint spanning a cliff still reads correctly.

const BasinGrid := preload("res://scripts/sim/basin_grid.gd")
const WorldSpace := preload("res://scripts/world/world_space.gd")
const TerrainPicking := preload("res://scripts/world/terrain_picking.gd")

## Height above the tile surface (clears the raised canal rims).
const LIFT := 0.055
const OUTLINE_WIDTH := 0.075
const EDGE_WIDTH := 0.04
const EDGE_COLOR := Color(0.086, 0.075, 0.063)
const FILL_ALPHA := 0.3

var _rect := Rect2i()
var _color := Color.TRANSPARENT
var _revision := -1


func _init() -> void:
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	mat.disable_fog = true
	mat.render_priority = 2
	material_override = mat
	visible = false


## `revision` changes whenever the terrain was rebuilt, forcing the mesh to follow it.
func show_rect(grid: BasinGrid, rect: Rect2i, color: Color, revision: int = 0) -> void:
	visible = true
	if rect == _rect and color == _color and revision == _revision:
		return
	_rect = rect
	_color = color
	_revision = revision
	mesh = _build(grid, rect.intersection(Rect2i(0, 0, BasinGrid.SIZE, BasinGrid.SIZE)), color)


func hide_cursor() -> void:
	visible = false


static func _height(grid: BasinGrid, x: int, y: int) -> float:
	return TerrainPicking.tile_top_y(grid, x, y) + LIFT


func _build(grid: BasinGrid, rect: Rect2i, color: Color) -> ArrayMesh:
	if rect.size.x <= 0 or rect.size.y <= 0:
		return null
	var v := PackedVector3Array()
	var c := PackedColorArray()
	var ix := PackedInt32Array()
	var fill := Color(color.r, color.g, color.b, FILL_ALPHA * color.a)
	var line := Color(color.r, color.g, color.b, color.a).lerp(Color(1.0, 1.0, 1.0, color.a), 0.15)
	var edge := Color(EDGE_COLOR.r, EDGE_COLOR.g, EDGE_COLOR.b, 0.85 * color.a)
	var w0 := EDGE_WIDTH
	var w1 := EDGE_WIDTH + OUTLINE_WIDTH
	for y in range(rect.position.y, rect.end.y):
		for x in range(rect.position.x, rect.end.x):
			var h := _height(grid, x, y)
			_quad(v, c, ix, x, y, x + 1.0, y + 1.0, h, fill)
			# An edge is outlined where the rect ends or the neighbour sits at another height:
			# a dark hairline on the outside, the bright line just inside it.
			var west := _is_edge(grid, rect, x - 1, y, h)
			var east := _is_edge(grid, rect, x + 1, y, h)
			var north := _is_edge(grid, rect, x, y - 1, h)
			var south := _is_edge(grid, rect, x, y + 1, h)
			var ho := h + 0.004
			for pass_index in 2:
				var a := 0.0 if pass_index == 0 else w0      # strip start, from the tile edge
				var b := w0 if pass_index == 0 else w1       # strip end
				var col := edge if pass_index == 0 else line
				# West / east strips run the full side inside the ring; north / south strips
				# fill the rest so corners never overlap (no double-blended alpha).
				var z0 := y + (a if north else 0.0)
				var z1 := y + 1.0 - (a if south else 0.0)
				if west:
					_quad(v, c, ix, x + a, z0, x + b, z1, ho, col)
				if east:
					_quad(v, c, ix, x + 1.0 - b, z0, x + 1.0 - a, z1, ho, col)
				var x0 := x + (b if west else 0.0)
				var x1 := x + 1.0 - (b if east else 0.0)
				if north:
					_quad(v, c, ix, x0, y + a, x1, y + b, ho, col)
				if south:
					_quad(v, c, ix, x0, y + 1.0 - b, x1, y + 1.0 - a, ho, col)
	var result := ArrayMesh.new()
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = v
	arrays[Mesh.ARRAY_COLOR] = c
	arrays[Mesh.ARRAY_INDEX] = ix
	result.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return result


static func _is_edge(grid: BasinGrid, rect: Rect2i, x: int, y: int, h: float) -> bool:
	if not rect.has_point(Vector2i(x, y)):
		return true
	return absf(_height(grid, x, y) - h) > 0.01


static func _quad(v: PackedVector3Array, c: PackedColorArray, ix: PackedInt32Array, x0: float, z0: float, x1: float, z1: float, h: float, color: Color) -> void:
	var base := v.size()
	v.append(Vector3(x0, h, z0))
	v.append(Vector3(x1, h, z0))
	v.append(Vector3(x1, h, z1))
	v.append(Vector3(x0, h, z1))
	for k in 4:
		c.append(color)
	ix.append(base)
	ix.append(base + 1)
	ix.append(base + 2)
	ix.append(base)
	ix.append(base + 2)
	ix.append(base + 3)
