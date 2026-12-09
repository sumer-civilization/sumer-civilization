extends Node
## Autoload "InputActions": registers every input action in code so the bindings live in one
## reviewable place instead of serialized InputEvent blobs in project.godot.

const KEY_ACTIONS := {
	# Camera
	&"cam_pan_left": [KEY_A, KEY_LEFT],
	&"cam_pan_right": [KEY_D, KEY_RIGHT],
	&"cam_pan_up": [KEY_W, KEY_UP],
	&"cam_pan_down": [KEY_S, KEY_DOWN],
	&"cam_orbit_left": [KEY_Z],
	&"cam_orbit_right": [KEY_X],
	&"cam_zoom_in": [KEY_EQUAL, KEY_KP_ADD],
	&"cam_zoom_out": [KEY_MINUS, KEY_KP_SUBTRACT],
	# Simulation speed
	&"sim_pause": [KEY_SPACE],
	&"sim_speed_1": [KEY_1],
	&"sim_speed_2": [KEY_2],
	&"sim_speed_3": [KEY_3],
	# Tools & lenses
	&"tool_rotate": [KEY_R],
	&"tool_cancel": [KEY_ESCAPE],
	&"lens_hydrology": [KEY_H],
	&"lens_elevation": [KEY_E],
	# Meta
	&"quick_save": [KEY_F5],
	&"quick_load": [KEY_F9],
}


func _enter_tree() -> void:
	for action: StringName in KEY_ACTIONS:
		if InputMap.has_action(action):
			continue
		InputMap.add_action(action)
		for keycode: Key in KEY_ACTIONS[action]:
			var ev := InputEventKey.new()
			ev.physical_keycode = keycode
			InputMap.action_add_event(action, ev)
