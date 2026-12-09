extends Node3D
## Isometric orbit camera rig. PLACEHOLDER: fixed view, no input.

var camera: Camera3D


func _ready() -> void:
	camera = Camera3D.new()
	camera.fov = 30.0
	add_child(camera)
	focus_on(Vector3(32, 0, 32))


## Moves the rig so the camera looks at a world position.
func focus_on(world_pos: Vector3) -> void:
	position = world_pos
	camera.position = Vector3(26, 30, 26)
	camera.look_at_from_position(position + camera.position, position)
