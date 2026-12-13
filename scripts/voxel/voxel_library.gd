extends RefCounted
## Mesh cache and shared materials for the voxel models.
##
##   VoxelLibrary.mesh(&"house", 2, variant)     -> ArrayMesh (cached; same instance each call)
##   VoxelLibrary.height(&"ziggurat", 7)         -> model height in world units
##   VoxelLibrary.anchors(&"kiln", 1, 0, &"smoke") -> Array[Vector3] in model space
##
## Surface 0 of every mesh uses the one shared opaque material so instances batch; emissive
## voxels are a second surface with the brazier glow material.

const VoxelModel := preload("res://scripts/voxel/voxel_model.gd")
const VoxelMesher := preload("res://scripts/voxel/voxel_mesher.gd")
const Models := preload("res://scripts/voxel/models.gd")
const Palette := preload("res://scripts/voxel/palette.gd")

const VOXEL_SIZE := VoxelMesher.VOXEL_SIZE
const SHADER_DIR := "res://assets/shaders/"

static var _meshes: Dictionary = {}
static var _info: Dictionary = {}
static var _materials: Dictionary = {}


static func _key(type: StringName, level: int, variant: int, state: StringName) -> String:
	return "%s|%d|%d|%s" % [type, level, variant, state]


## Cached mesh for a model. Surface materials are already assigned.
static func mesh(type: StringName, level: int = 1, variant: int = 0, state: StringName = &"") -> ArrayMesh:
	var key := _key(type, level, variant, state)
	if _meshes.has(key):
		return _meshes[key]
	var model := Models.build(type, level, variant, state)
	var foliage := type == &"palm" or type == &"reed_clump" or type == &"crop_tuft"
	var prop := Models.is_prop(type)
	var tiny := type == &"crop_tuft" or type == &"reed_clump"
	var built := build_mesh(model, not prop or type == &"barge", foliage, not tiny)
	_meshes[key] = built
	_info[key] = {
		"height": model.height() * VOXEL_SIZE,
		"anchors": _anchors_to_local(model),
		"size": Vector3i(model.sx, model.sy, model.sz),
	}
	return built


## Meshes an arbitrary model with the shared materials (not cached).
static func build_mesh(model: VoxelModel, underside: bool = true, foliage: bool = false, ground_ao: bool = true) -> ArrayMesh:
	var built := VoxelMesher.build(model, {"underside": underside, "ground_ao": ground_ao})
	if built == null:
		return ArrayMesh.new()
	for s in built.get_surface_count():
		if built.surface_get_name(s) == "emissive":
			built.surface_set_material(s, emissive_material())
		else:
			built.surface_set_material(s, sway_material() if foliage else opaque_material())
	return built


## Index of the opaque / emissive surface of a library mesh, or -1.
static func surface_index(p_mesh: Mesh, surface_name: String) -> int:
	if p_mesh == null:
		return -1
	for s in p_mesh.get_surface_count():
		if p_mesh.surface_get_name(s) == surface_name:
			return s
	return -1


static func _ensure(type: StringName, level: int, variant: int, state: StringName) -> Dictionary:
	var key := _key(type, level, variant, state)
	if not _info.has(key):
		mesh(type, level, variant, state)
	return _info[key]


## Height of the model's highest voxel in world units.
static func height(type: StringName, level: int = 1, variant: int = 0, state: StringName = &"") -> float:
	return _ensure(type, level, variant, state)["height"]


## Attachment points (model space, world units) registered under `anchor`.
static func anchors(type: StringName, level: int, variant: int, anchor: StringName, state: StringName = &"") -> Array:
	return _ensure(type, level, variant, state)["anchors"].get(anchor, [])


static func _anchors_to_local(model: VoxelModel) -> Dictionary:
	var out := {}
	var origin := Vector3(model.sx / 2, 0, model.sz / 2)
	for key in model.anchors:
		var list: Array = []
		for p: Vector3 in model.anchors[key]:
			list.append((p - origin) * VOXEL_SIZE)
		out[key] = list
	return out


## Converts a voxel-space box of a building model (see Models.stage_box) to a local-space
## AABB in world units.
static func box_to_local(type: StringName, box: Dictionary) -> AABB:
	var def_size := _footprint_voxels(type)
	var origin := Vector3(def_size.x / 2, 0, def_size.y / 2)
	var pos := (Vector3(box["x"], box["y"], box["z"]) - origin) * VOXEL_SIZE
	return AABB(pos, Vector3(box["w"], box["h"], box["d"]) * VOXEL_SIZE)


static func _footprint_voxels(type: StringName) -> Vector2i:
	var info := _ensure(type, 1, 0, &"")
	var size: Vector3i = info["size"]
	return Vector2i(size.x, size.z)


static func triangle_count(type: StringName, level: int = 1, variant: int = 0, state: StringName = &"") -> int:
	return VoxelMesher.triangle_count(mesh(type, level, variant, state))


static func clear_cache() -> void:
	_meshes.clear()
	_info.clear()


# --- Materials -----------------------------------------------------------------------------

static func _shader_material(file: String) -> ShaderMaterial:
	if _materials.has(file):
		return _materials[file]
	var mat := ShaderMaterial.new()
	mat.shader = load(SHADER_DIR + file)
	_materials[file] = mat
	return mat


## The one opaque material shared by all finished models.
static func opaque_material() -> ShaderMaterial:
	return _shader_material("voxel_opaque.gdshader")


## Opaque material with per-instance clip range (construction / upgrade reveal).
## Set the instance shader parameters "clip_min" / "clip_max" on the MeshInstance3D.
static func build_material() -> ShaderMaterial:
	return _shader_material("voxel_build.gdshader")


## Opaque material with wind sway for foliage MultiMeshes.
static func sway_material() -> ShaderMaterial:
	return _shader_material("voxel_sway.gdshader")


## Emissive material (flames, furnace mouths, lit windows). Parameter "boost" 0..1.
static func emissive_material() -> ShaderMaterial:
	return _shader_material("brazier_glow.gdshader")


## A new translucent ghost material (parameter "tint").
static func new_ghost_material() -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = load(SHADER_DIR + "voxel_ghost.gdshader")
	return mat


## World height of the flood surface for the wet tint of every opaque voxel model (walls
## standing in the water darken below the waterline). Pass a height far below the map
## (the default, -1000) while nothing is flooded.
static func set_flood_height(world_y: float = -1000.0) -> void:
	opaque_material().set_shader_parameter("flood_y", world_y)
	build_material().set_shader_parameter("flood_y", world_y)


## Night / storm amount 0..1 for every emissive voxel (windows light up, flames flare).
static func set_glow_boost(amount: float) -> void:
	emissive_material().set_shader_parameter("boost", clampf(amount, 0.0, 1.0))
