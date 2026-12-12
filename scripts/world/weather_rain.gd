extends GPUParticles3D
## Diagonal rain streaks for the storm mood. Atmosphere keeps the emission volume centred on
## whatever the camera looks at and scales the streaks with the zoom so they stay readable
## from the far overview without turning into bars up close.

const MAX_PARTICLES := 2200
const FALL_SPEED := 38.0
## Wind-slanted fall direction.
const FALL_DIR := Vector3(0.62, -1.0, -0.3)

var _process_mat: ParticleProcessMaterial
var _quad: QuadMesh
var _draw_mat: StandardMaterial3D
var _intensity := -1.0


func _init() -> void:
	amount = MAX_PARTICLES
	lifetime = 0.75
	preprocess = 0.75
	local_coords = false
	fixed_fps = 30
	interpolate = true
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	transform_align = GPUParticles3D.TRANSFORM_ALIGN_Z_BILLBOARD_Y_TO_VELOCITY
	emitting = false
	visible = false

	_process_mat = ParticleProcessMaterial.new()
	_process_mat.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	_process_mat.emission_box_extents = Vector3(30.0, 1.5, 30.0)
	_process_mat.direction = FALL_DIR.normalized()
	_process_mat.spread = 2.5
	_process_mat.initial_velocity_min = FALL_SPEED * 0.9
	_process_mat.initial_velocity_max = FALL_SPEED * 1.1
	_process_mat.gravity = Vector3.ZERO
	process_material = _process_mat

	_draw_mat = StandardMaterial3D.new()
	_draw_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_draw_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_draw_mat.albedo_color = Color(0.78, 0.86, 0.96, 0.26)
	_draw_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_draw_mat.disable_fog = true
	_draw_mat.disable_receive_shadows = true
	# Streaks between the camera and the scene fade out instead of crossing the view as bars.
	_draw_mat.distance_fade_mode = BaseMaterial3D.DISTANCE_FADE_PIXEL_ALPHA
	_quad = QuadMesh.new()
	_quad.size = Vector2(0.05, 1.4)
	_quad.material = _draw_mat
	draw_pass_1 = _quad
	_update_bounds(30.0)


## 0 = no rain (node hidden), 1 = full downpour.
func set_intensity(value: float) -> void:
	value = clampf(value, 0.0, 1.0)
	if is_equal_approx(value, _intensity):
		return
	_intensity = value
	emitting = value > 0.01
	visible = value > 0.01
	amount_ratio = value


## Centres the rain on `focus` (what the camera looks at) for a camera `distance` away.
func follow(focus: Vector3, distance: float) -> void:
	if not visible:
		return
	var radius := clampf(distance * 0.62, 14.0, 52.0)
	var fall := FALL_DIR.normalized() * FALL_SPEED * lifetime
	# Start high enough that streaks land around ground level under the focus.
	global_position = Vector3(focus.x, 0.0, focus.z) - fall * 0.92
	_process_mat.emission_box_extents = Vector3(radius, 1.5, radius)
	_quad.size = Vector2(0.011 + distance * 0.00052, 0.35 + distance * 0.017)
	_draw_mat.distance_fade_min_distance = distance * 0.42
	_draw_mat.distance_fade_max_distance = distance * 0.8
	_update_bounds(radius)


func _update_bounds(radius: float) -> void:
	var reach := FALL_SPEED * lifetime + 6.0
	visibility_aabb = AABB(Vector3(-radius - reach, -reach, -radius - reach), Vector3(2.0 * (radius + reach), reach + 6.0, 2.0 * (radius + reach)))
