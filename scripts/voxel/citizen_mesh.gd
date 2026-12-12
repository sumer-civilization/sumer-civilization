extends RefCounted
## Builds the animated MultiMesh meshes of the villagers and the garrison spearman from the
## part lists in models/citizens.gd, and owns their shared material (citizen_walk.gdshader).
##
## Every part is meshed on its own (hidden faces between parts stay, they are needed when a
## part is switched off) and tagged through two extra vertex channels the shader reads:
##   UV  = (animation group, carried item that shows the part or 0)
##   UV2 = (tint weight, body-variant bitmask or 0)
## The mesh origin is the point between the feet; the model faces +Z.
##
## Per instance the MultiMesh carries a *segment*, not a pose: the shader moves the figure
## from A to A + D between t0 and t0 + duration of the material's `sim_time`, so the CPU only
## touches an instance when its segment ends (see scripts/world/citizen_view.gd).
##   transform column 0 = D        column 1 = (t0, duration, scale)
##   transform column 2 = (yaw when standing, flags, walk phase 0..1)   origin = A
##   custom data        = (carried item, body variant, pose, tint index)

const VoxelModel := preload("res://scripts/voxel/voxel_model.gd")
const VoxelMesher := preload("res://scripts/voxel/voxel_mesher.gd")
const Citizens := preload("res://scripts/voxel/models/citizens.gd")
const Palette := preload("res://scripts/voxel/palette.gd")

const SHADER_PATH := "res://assets/shaders/citizen_walk.gdshader"
const VOXEL_SIZE := VoxelMesher.VOXEL_SIZE
## Floats per MultiMesh instance (3D transform + custom data).
const STRIDE := 16

## Segment flags (transform column 2, y).
const FLAG_FADE_IN := 1.0      ## grows from nothing during the first moments of the segment
const FLAG_VANISH := 2.0       ## shrinks to nothing at the start and stays hidden
const FLAG_HIDDEN := 4.0       ## not drawn at all

enum Pose { NORMAL = 0, WORK = 1, CHEER = 2, COWER = 3 }

## Tunic tints (palette indices) addressed by the instance's tint index.
const TINTS: Array[int] = [
	Palette.CLOTH_OCHRE, Palette.PLASTER, Palette.MUD_LIGHT, Palette.REED_LIGHT,
	Palette.CLOTH_RED, Palette.LAPIS, Palette.PLASTER_SHADE, Palette.GREEN,
]
const TINT_OCHRE := 0
const TINT_WHITE := 1
const TINT_TAN := 2
const TINT_REED := 3
const TINT_RED := 4
const TINT_LAPIS := 5
const TINT_GREY := 6
const TINT_GREEN := 7

static var _meshes: Dictionary = {}
static var _material: ShaderMaterial


## The villager mesh (all body variants and carried items in one mesh).
static func citizen_mesh() -> ArrayMesh:
	if not _meshes.has(&"citizen"):
		_meshes[&"citizen"] = build(Citizens.citizen_parts())
	return _meshes[&"citizen"]


## The garrison spearman mesh.
static func spearman_mesh() -> ArrayMesh:
	if not _meshes.has(&"spearman"):
		_meshes[&"spearman"] = build(Citizens.spearman_parts())
	return _meshes[&"spearman"]


## The material shared by every citizen MultiMesh. Drive its "sim_time" parameter.
static func material() -> ShaderMaterial:
	if _material == null:
		_material = ShaderMaterial.new()
		_material.shader = load(SHADER_PATH)
		var tints := PackedColorArray()
		for index in TINTS:
			tints.append(Palette.color(index).srgb_to_linear())
		_material.set_shader_parameter("tints", tints)
		_material.set_shader_parameter("hip_height", Citizens.HIP_Y * VOXEL_SIZE)
	return _material


## Meshes a part list into one ArrayMesh with the tagging channels described above.
static func build(parts: Array) -> ArrayMesh:
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var uvs := PackedVector2Array()
	var uv2s := PackedVector2Array()
	var indices := PackedInt32Array()
	# the mesher centres on the integer middle of the grid; shift to the body pivot
	var shift := (Vector3(Citizens.GRID.x / 2, 0, Citizens.GRID.z / 2) - Citizens.PIVOT) * VOXEL_SIZE
	for part: Dictionary in parts:
		var legs: bool = int(part["group"]) == Citizens.Group.LEG_LEFT or int(part["group"]) == Citizens.Group.LEG_RIGHT
		var arrays: Dictionary = VoxelMesher.build_arrays(part["model"], {"ground_ao": legs, "underside": true})
		var src: Dictionary = arrays["opaque"]
		var v: PackedVector3Array = src["vertices"]
		if v.is_empty():
			continue
		var base := vertices.size()
		var uv := Vector2(float(part["group"]), float(part["carry"]))
		var uv2 := Vector2(float(part["tint"]), float(part["variants"]))
		for p in v:
			vertices.append(p + shift)
			uvs.append(uv)
			uv2s.append(uv2)
		normals.append_array(src["normals"])
		colors.append_array(src["colors"])
		for i: int in src["indices"]:
			indices.append(base + i)
	var surface: Array = []
	surface.resize(Mesh.ARRAY_MAX)
	surface[Mesh.ARRAY_VERTEX] = vertices
	surface[Mesh.ARRAY_NORMAL] = normals
	surface[Mesh.ARRAY_COLOR] = colors
	surface[Mesh.ARRAY_TEX_UV] = uvs
	surface[Mesh.ARRAY_TEX_UV2] = uv2s
	surface[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, surface)
	mesh.surface_set_material(0, material())
	# instances are positioned by the shader: give the mesh a roomy box
	mesh.custom_aabb = AABB(Vector3(-1, -0.5, -1), Vector3(2, 3, 2))
	return mesh


## Writes one instance segment into a MultiMesh buffer (see the layout in the header).
static func write_segment(buffer: PackedFloat32Array, index: int, a: Vector3, d: Vector3, t0: float, duration: float,
		scale: float, yaw: float, flags: float, phase: float, carry: int, variant: int, pose: int, tint: int) -> void:
	var o := index * STRIDE
	buffer[o] = d.x
	buffer[o + 1] = t0
	buffer[o + 2] = yaw
	buffer[o + 3] = a.x
	buffer[o + 4] = d.y
	buffer[o + 5] = duration
	buffer[o + 6] = flags
	buffer[o + 7] = a.y
	buffer[o + 8] = d.z
	buffer[o + 9] = scale
	buffer[o + 10] = phase
	buffer[o + 11] = a.z
	buffer[o + 12] = float(carry)
	buffer[o + 13] = float(variant)
	buffer[o + 14] = float(pose)
	buffer[o + 15] = float(tint)


static func triangle_count(mesh: Mesh) -> int:
	return VoxelMesher.triangle_count(mesh)
