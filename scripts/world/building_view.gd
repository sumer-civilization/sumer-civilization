extends Node3D
## Renders the sim's buildings and the placement ghost. PLACEHOLDER: grey boxes.

const BuildingInstance := preload("res://scripts/sim/building_instance.gd")
const ContentDB := preload("res://scripts/sim/content_db.gd")
const WorldSpace := preload("res://scripts/world/world_space.gd")

var sim
var _nodes: Dictionary = {}
var _ghost: MeshInstance3D


func setup(p_sim) -> void:
	sim = p_sim
	sim.building_added.connect(_on_added)
	sim.building_removed.connect(_on_removed)
	for b: BuildingInstance in sim.buildings.values():
		_on_added(b)


## Shows a translucent preview of `type` at tile (x, y); tinted red when `valid` is false.
func show_ghost(type: StringName, x: int, y: int, rot: int, valid: bool) -> void:
	if _ghost == null:
		_ghost = MeshInstance3D.new()
		_ghost.mesh = BoxMesh.new()
		_ghost.material_override = StandardMaterial3D.new()
		_ghost.material_override.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		add_child(_ghost)
	var size := BuildingInstance.rotated_footprint(ContentDB.building(type), rot)
	var e: int = sim.grid.elevation_at(clampi(x, 0, 63), clampi(y, 0, 63))
	_ghost.visible = true
	_ghost.scale = Vector3(size.x, 1.0, size.y)
	_ghost.position = WorldSpace.rect_center(Rect2i(Vector2i(x, y), size), e) + Vector3(0, 0.5, 0)
	(_ghost.material_override as StandardMaterial3D).albedo_color = Color(0.4, 1.0, 0.5, 0.5) if valid else Color(1.0, 0.3, 0.3, 0.5)


func hide_ghost() -> void:
	if _ghost != null:
		_ghost.visible = false


func _on_added(b: BuildingInstance) -> void:
	var def := ContentDB.building(b.type)
	var r := b.rect(def)
	var node := MeshInstance3D.new()
	node.mesh = BoxMesh.new()
	node.scale = Vector3(r.size.x * 0.9, 0.8, r.size.y * 0.9)
	node.position = WorldSpace.rect_center(r, sim.grid.elevation_at(b.x, b.y)) + Vector3(0, 0.4, 0)
	add_child(node)
	_nodes[b.id] = node


func _on_removed(b: BuildingInstance) -> void:
	if _nodes.has(b.id):
		_nodes[b.id].queue_free()
		_nodes.erase(b.id)
