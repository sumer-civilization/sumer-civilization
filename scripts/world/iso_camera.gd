extends Node3D
## Orbit camera rig for the basin diorama: low-FOV perspective, 360 degree yaw, limited pitch,
## zoom towards the focus, keyboard / edge panning. All motion is exponentially smoothed with
## real frame time, so it keeps working while the simulation (or the tree) is paused.
##
## Yaw 0 looks north (camera south of the focus); 45 puts the camera in the south-east.
## Input: cam_pan_* (relative to the view), cam_orbit_left/right, cam_zoom_in/out, mouse wheel
## zoom and middle-mouse drag orbit (both read in _unhandled_input so the UI can consume them).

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

var camera: Camera3D
## World-space XZ rectangle the focus is kept inside.
var bounds := Rect2(0.0, 0.0, MAP_SIZE, MAP_SIZE)

var _focus := Vector3(MAP_SIZE * 0.5, 0.0, MAP_SIZE * 0.5)
var _yaw := 45.0
var _pitch := 42.0
var _distance := 46.0
var _target_focus := _focus
var _target_yaw := _yaw
var _target_pitch := _pitch
var _target_distance := _distance
var _settled := false       # false until the first processed frame: early calls snap
var _mouse_inside := true
var _mouse_seen := false
var _orbit_dragging := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	camera = Camera3D.new()
	camera.name = "Camera"
	camera.fov = fov_degrees
	camera.far = 900.0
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
		_target_focus = _clamp_focus(_target_focus + move)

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
	return Vector3(clampf(pos.x, bounds.position.x, bounds.end.x), pos.y, clampf(pos.z, bounds.position.y, bounds.end.y))


func _apply() -> void:
	if camera == null:
		return
	position = _focus
	var yaw := deg_to_rad(_yaw)
	var pitch := deg_to_rad(_pitch)
	var offset := Vector3(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch)) * _distance
	camera.position = offset
	camera.basis = Basis.looking_at(-offset, Vector3.UP)
	camera.near = clampf(_distance * 0.05, 0.2, 2.0)
