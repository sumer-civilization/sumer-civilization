extends Node3D
## Orbit camera rig for the basin diorama: low-FOV perspective, 360 degree yaw, limited pitch,
## zoom towards the focus, keyboard / edge panning. All motion is exponentially smoothed with
## real frame time, so it keeps working while the simulation (or the tree) is paused.
##
## Yaw 0 looks north (camera south of the focus); 45 puts the camera in the south-east.
## Input: cam_pan_* (relative to the view), cam_orbit_left/right, cam_zoom_in/out, mouse wheel
## zoom and middle-mouse drag orbit (both read in _unhandled_input so the UI can consume them).
##
## Framing: the focus is kept on the slab, and the further the camera is zoomed out the more
## the focus is pulled towards the middle of the map (softly, through the normal smoothing),
## so the diorama never slides off screen at the far overview. Below `tilt_shift_distance` a
## mild tilt-shift depth of field (built-in CameraAttributesPractical, no custom pass) blurs
## what lies well in front of and behind the focus; it is switched off entirely further out.

const MAP_SIZE := 64.0

@export var fov_degrees := 29.0
@export var min_distance := 10.0
@export var max_distance := 95.0
@export var min_pitch := 30.0
@export var max_pitch := 65.0
## Pan when the mouse touches a window edge (only while the window is focused, the mouse is
## inside it and has moved at least once).
@export var edge_pan_enabled := true
@export var edge_pan_margin := 14.0
## Ground units per second of panning, per unit of camera distance.
@export var pan_speed := 0.85
@export var orbit_speed := 100.0
@export var zoom_step := 0.87
@export var mouse_orbit_sensitivity := Vector2(0.32, 0.22)
## Higher = snappier (1 / seconds).
@export var smoothing := 11.0
## At `max_distance` the focus stays at least this far (tiles) inside the map edge; the margin
## shrinks to zero at `edge_margin_start` and closer.
@export var edge_margin_far := 21.0
@export var edge_margin_start := 34.0
## Tilt-shift depth of field at close zoom: full strength at `min_distance`, fading out to
## nothing (and disabled) at `tilt_shift_distance`. Set `tilt_shift_amount` to 0 to turn it off.
@export var tilt_shift_distance := 26.0
@export var tilt_shift_amount := 0.065

var camera: Camera3D
## World-space XZ rectangle the focus is kept inside.
var bounds := Rect2(0.0, 0.0, MAP_SIZE, MAP_SIZE)

var _focus := Vector3(MAP_SIZE * 0.5, 0.0, MAP_SIZE * 0.5)
var _yaw := 45.0
var _pitch := 42.0
var _distance := 38.0
var _target_focus := _focus
var _target_yaw := _yaw
var _target_pitch := _pitch
var _target_distance := _distance
var _settled := false       # false until the first processed frame: early calls snap
var _mouse_inside := true
var _mouse_seen := false
var _orbit_dragging := false
var _attributes: CameraAttributesPractical


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	camera = Camera3D.new()
	camera.name = "Camera"
	camera.fov = fov_degrees
	camera.far = 900.0
	_attributes = CameraAttributesPractical.new()
	camera.attributes = _attributes
	add_child(camera)
	camera.make_current()
	_apply()


## Moves the rig so the camera looks at a world position. Smooth, unless `instant` or called
## before the first frame.
func focus_on(world_pos: Vector3, instant: bool = false) -> void:
	_target_focus = _clamp_focus(world_pos)
	if instant or not _settled:
		_focus = _target_focus
		_apply()


## Sets the whole view at once without smoothing (scripted shots, restoring a save).
func set_view(yaw_deg: float, pitch_deg: float, distance: float) -> void:
	_target_yaw = yaw_deg
	_target_pitch = clampf(pitch_deg, min_pitch, max_pitch)
	_target_distance = clampf(distance, min_distance, max_distance)
	_yaw = _target_yaw
	_pitch = _target_pitch
	_distance = _target_distance
	_target_focus = _clamp_focus(_target_focus)
	_focus = _target_focus
	_apply()


## Point the camera is looking at (smoothed position).
func get_focus() -> Vector3:
	return _focus


func get_yaw() -> float:
	return _yaw


func get_pitch() -> float:
	return _pitch


func get_distance() -> float:
	return _distance


## Smoothly changes the orbit; any argument left at NAN keeps its current target.
func orbit_to(yaw_deg: float = NAN, pitch_deg: float = NAN, distance: float = NAN) -> void:
	if not is_nan(yaw_deg):
		_target_yaw = yaw_deg
	if not is_nan(pitch_deg):
		_target_pitch = clampf(pitch_deg, min_pitch, max_pitch)
	if not is_nan(distance):
		_target_distance = clampf(distance, min_distance, max_distance)


func _notification(what: int) -> void:
	match what:
		NOTIFICATION_WM_MOUSE_ENTER:
			_mouse_inside = true
		NOTIFICATION_WM_MOUSE_EXIT:
			_mouse_inside = false
		NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_WM_WINDOW_FOCUS_OUT:
			_orbit_dragging = false


func _input(event: InputEvent) -> void:
	# Only notes that a real mouse exists; never consumes anything.
	if event is InputEventMouseMotion:
		_mouse_seen = true
		_mouse_inside = true


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var button := event as InputEventMouseButton
		match button.button_index:
			MOUSE_BUTTON_WHEEL_UP:
				if button.pressed:
					_zoom(zoom_step)
			MOUSE_BUTTON_WHEEL_DOWN:
				if button.pressed:
					_zoom(1.0 / zoom_step)
			MOUSE_BUTTON_MIDDLE:
				_orbit_dragging = button.pressed
	elif event is InputEventMouseMotion and _orbit_dragging:
		var motion := event as InputEventMouseMotion
		if motion.button_mask & MOUSE_BUTTON_MASK_MIDDLE == 0:
			_orbit_dragging = false
			return
		_target_yaw -= motion.relative.x * mouse_orbit_sensitivity.x
		_target_pitch = clampf(_target_pitch + motion.relative.y * mouse_orbit_sensitivity.y, min_pitch, max_pitch)
	elif event is InputEventMagnifyGesture:
		_zoom(1.0 / maxf((event as InputEventMagnifyGesture).factor, 0.01))
	elif event is InputEventPanGesture:
		_zoom(1.0 + (event as InputEventPanGesture).delta.y * 0.05)


func _process(delta: float) -> void:
	_settled = true
	# Orbit and zoom keys.
	var orbit := Input.get_axis(&"cam_orbit_left", &"cam_orbit_right")
	_target_yaw += orbit * orbit_speed * delta
	var zoom := Input.get_axis(&"cam_zoom_in", &"cam_zoom_out")
	if zoom != 0.0:
		_zoom(exp(zoom * 1.4 * delta))

	# Panning relative to the view, scaled by the zoom.
	var pan := Input.get_vector(&"cam_pan_left", &"cam_pan_right", &"cam_pan_up", &"cam_pan_down")
	pan += _edge_pan()
	if pan != Vector2.ZERO:
		pan = pan.limit_length(1.0)
		var yaw := deg_to_rad(_target_yaw)
		var right := Vector3(cos(yaw), 0.0, -sin(yaw))
		var forward := Vector3(-sin(yaw), 0.0, -cos(yaw))
		var move := (right * pan.x - forward * pan.y) * pan_speed * _target_distance * delta
		_target_focus += move
	# Re-clamped every frame: zooming out near an edge eases the view back over the slab.
	_target_focus = _clamp_focus(_target_focus)

	var k := 1.0 - exp(-smoothing * delta)
	_focus = _focus.lerp(_target_focus, k)
	_yaw = lerpf(_yaw, _target_yaw, k)
	_pitch = lerpf(_pitch, _target_pitch, k)
	_distance = lerpf(_distance, _target_distance, k)
	_apply()


func _zoom(factor: float) -> void:
	_target_distance = clampf(_target_distance * factor, min_distance, max_distance)


func _edge_pan() -> Vector2:
	if not edge_pan_enabled or not _mouse_seen or not _mouse_inside or _orbit_dragging:
		return Vector2.ZERO
	var window := get_window()
	if window == null or not window.has_focus():
		return Vector2.ZERO
	var viewport := get_viewport()
	var size := viewport.get_visible_rect().size
	var mouse := viewport.get_mouse_position()
	if mouse.x < 0.0 or mouse.y < 0.0 or mouse.x > size.x or mouse.y > size.y:
		return Vector2.ZERO
	var pan := Vector2.ZERO
	if mouse.x <= edge_pan_margin:
		pan.x = -1.0
	elif mouse.x >= size.x - edge_pan_margin:
		pan.x = 1.0
	if mouse.y <= edge_pan_margin:
		pan.y = -1.0
	elif mouse.y >= size.y - edge_pan_margin:
		pan.y = 1.0
	return pan


func _clamp_focus(pos: Vector3) -> Vector3:
	var t := clampf((_target_distance - edge_margin_start) / maxf(max_distance - edge_margin_start, 0.001), 0.0, 1.0)
	var margin := minf(edge_margin_far * t * t * (3.0 - 2.0 * t), minf(bounds.size.x, bounds.size.y) * 0.5)
	return Vector3(clampf(pos.x, bounds.position.x + margin, bounds.end.x - margin), pos.y,
			clampf(pos.z, bounds.position.y + margin, bounds.end.y - margin))


func _apply() -> void:
	if camera == null:
		return
	position = _focus
	var yaw := deg_to_rad(_yaw)
	var pitch := deg_to_rad(_pitch)
	var offset := Vector3(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch)) * _distance
	camera.position = offset
	camera.basis = Basis.looking_at(-offset, Vector3.UP)
	# A short near plane: tall models between the camera and the focus (a tier-7 ziggurat
	# stands about 6 units high) are only cut when the camera is practically inside them.
	camera.near = clampf(_distance * 0.012, 0.1, 0.8)
	_apply_tilt_shift()


func _apply_tilt_shift() -> void:
	var strength := 0.0
	if tilt_shift_amount > 0.0 and tilt_shift_distance > min_distance:
		strength = clampf((tilt_shift_distance - _distance) / (tilt_shift_distance - min_distance), 0.0, 1.0)
	var enabled := strength > 0.01
	if _attributes.dof_blur_far_enabled != enabled:
		_attributes.dof_blur_far_enabled = enabled
		_attributes.dof_blur_near_enabled = enabled
	if not enabled:
		return
	# Sharp band around the focus distance; blur grows gently over a long transition so only
	# the top and bottom of the frame soften.
	_attributes.dof_blur_amount = tilt_shift_amount * strength
	_attributes.dof_blur_far_distance = _distance * 1.22
	_attributes.dof_blur_far_transition = _distance * 0.9
	_attributes.dof_blur_near_distance = _distance * 0.8
	_attributes.dof_blur_near_transition = _distance * 0.45
