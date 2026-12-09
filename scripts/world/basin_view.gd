extends Node3D
## Terrain + water view of a BasinGrid. PLACEHOLDER: flat coloured boxes per elevation.

const BasinGrid := preload("res://scripts/sim/basin_grid.gd")
const WorldSpace := preload("res://scripts/world/world_space.gd")

var grid: BasinGrid
var lens: StringName = &"none"

var _cursor: MeshInstance3D


func setup(p_grid: BasinGrid) -> void:
	grid = p_grid
	grid.changed.connect(_on_grid_changed)
	_rebuild()


## Tile under a screen position, or Vector2i(-1, -1).
func pick_tile(camera: Camera3D, screen_pos: Vector2) -> Vector2i:
	var origin := camera.project_ray_origin(screen_pos)
	var dir := camera.project_ray_normal(screen_pos)
	if absf(dir.y) < 0.0001:
		return Vector2i(-1, -1)
	var t := -origin.y / dir.y
	if t < 0.0:
		return Vector2i(-1, -1)
	var tile := WorldSpace.world_to_tile(origin + dir * t)
	return tile if BasinGrid.in_bounds(tile.x, tile.y) else Vector2i(-1, -1)


## lens: &"none" | &"hydrology" | &"elevation"
func set_lens(p_lens: StringName) -> void:
	lens = p_lens


## Highlights a rectangle of tiles (tool cursor).
func show_cursor(rect: Rect2i, color: Color) -> void:
	if _cursor == null:
		_cursor = MeshInstance3D.new()
		_cursor.mesh = BoxMesh.new()
		_cursor.material_override = StandardMaterial3D.new()
		_cursor.material_override.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		add_child(_cursor)
	var e := grid.elevation_at(clampi(rect.position.x, 0, BasinGrid.SIZE - 1), clampi(rect.position.y, 0, BasinGrid.SIZE - 1))
	_cursor.visible = true
	_cursor.scale = Vector3(rect.size.x, 0.05, rect.size.y)
	_cursor.position = WorldSpace.rect_center(rect, e)
	(_cursor.material_override as StandardMaterial3D).albedo_color = Color(color, 0.5)


func hide_cursor() -> void:
	if _cursor != null:
		_cursor.visible = false


func _on_grid_changed(kind: StringName) -> void:
	if kind == &"terrain":
		_rebuild()


func _rebuild() -> void:
	for child in get_children():
		if child != _cursor:
			child.queue_free()
	var st := {}
	for y in BasinGrid.SIZE:
		for x in BasinGrid.SIZE:
			var water := grid.is_channel(x, y)
			var e := grid.elevation_at(x, y)
			var key := -1 if water else e
			if not st.has(key):
				st[key] = []
			st[key].append(Vector3(x + 0.5, WorldSpace.surface_y(e) - (0.6 if water else 0.5), y + 0.5))
	for key: int in st:
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = BoxMesh.new()
		mm.instance_count = st[key].size()
		for i in mm.instance_count:
			mm.set_instance_transform(i, Transform3D(Basis(), st[key][i]))
		var inst := MultiMeshInstance3D.new()
		inst.multimesh = mm
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color("#4FA3A5") if key == -1 else Color("#9A6338").lerp(Color("#C89258"), key / 5.0)
		inst.material_override = mat
		add_child(inst)
