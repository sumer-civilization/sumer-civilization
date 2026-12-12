extends RefCounted
## Small helpers shared by the UI scripts.


## Moves signal connections from `old_obj` to `new_obj`. `handlers` maps signal name -> Callable.
## Missing signals are skipped, so optional sim features can be listed safely.
static func swap_signals(old_obj: Object, new_obj: Object, handlers: Dictionary) -> void:
	for signal_name: StringName in handlers:
		var handler: Callable = handlers[signal_name]
		if old_obj != null and is_instance_valid(old_obj) and old_obj.has_signal(signal_name) and old_obj.is_connected(signal_name, handler):
			old_obj.disconnect(signal_name, handler)
		if new_obj != null and new_obj.has_signal(signal_name) and not new_obj.is_connected(signal_name, handler):
			new_obj.connect(signal_name, handler)


## Calls `method` on `obj` when it exists, otherwise returns `fallback`.
static func call_or(obj: Object, method: StringName, fallback: Variant, args: Array = []) -> Variant:
	if obj != null and obj.has_method(method):
		return obj.callv(method, args)
	return fallback


## Makes a layout-only container transparent to the mouse.
static func passthrough(control: Control) -> Control:
	control.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return control


## Registers `action` with one physical key unless the action already exists. The key is
## skipped when another (non built-in) action already uses it, so bindings never collide.
## Returns the keycode actually bound (KEY_NONE when skipped).
static func ensure_key_action(action: StringName, keycode: Key) -> Key:
	if InputMap.has_action(action):
		for ev in InputMap.action_get_events(action):
			if ev is InputEventKey:
				return (ev as InputEventKey).physical_keycode
		return KEY_NONE
	InputMap.add_action(action)
	if keycode == KEY_NONE or key_in_use(keycode):
		return KEY_NONE
	var key_event := InputEventKey.new()
	key_event.physical_keycode = keycode
	InputMap.action_add_event(action, key_event)
	return keycode


static func key_in_use(keycode: Key) -> bool:
	for action: StringName in InputMap.get_actions():
		if String(action).begins_with("ui_"):
			continue
		for ev in InputMap.action_get_events(action):
			if ev is InputEventKey and ((ev as InputEventKey).physical_keycode == keycode or (ev as InputEventKey).keycode == keycode):
				return true
	return false


## First physical key bound to `action`, or KEY_NONE.
static func action_key(action: StringName) -> Key:
	if not InputMap.has_action(action):
		return KEY_NONE
	for ev in InputMap.action_get_events(action):
		if ev is InputEventKey:
			var key_event := ev as InputEventKey
			return key_event.physical_keycode if key_event.physical_keycode != KEY_NONE else key_event.keycode
	return KEY_NONE
