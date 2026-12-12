extends VBoxContainer
## Stack of short notices (`sim.notice(kind, text)`): styled by kind, auto-dismissed, click
## to dismiss. Newest at the bottom; the oldest is dropped when the stack is full.

const UITheme := preload("res://scripts/ui/ui_theme.gd")
const Icon := preload("res://scripts/ui/icon.gd")

const MAX_TOASTS := 5
const TOAST_WIDTH := 340.0
const LIFETIME := {&"info": 6.0, &"good": 6.0, &"warning": 9.0, &"crisis": 14.0}


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_theme_constant_override(&"separation", 6)


func push(kind: StringName, text: String) -> void:
	if text.strip_edges() == "":
		return
	# Identical message already on screen: restart its timer instead of stacking a copy.
	for child in get_children():
		if child.get_meta(&"text", "") == text and not child.get_meta(&"closing", false):
			_arm(child as Control, kind)
			return
	while _live_count() >= MAX_TOASTS:
		_remove_oldest()
	var color := UITheme.kind_color(kind)

	var toast := PanelContainer.new()
	toast.mouse_filter = Control.MOUSE_FILTER_STOP
	toast.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	toast.custom_minimum_size = Vector2(TOAST_WIDTH, 0)
	toast.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	var style := UITheme.panel_style(10.0, 7.0, 0.95)
	style.border_color = Color(color, 0.55)
	style.border_width_left = 3
	style.shadow_size = 5
	toast.add_theme_stylebox_override(&"panel", style)
	toast.set_meta(&"text", text)

	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override(&"separation", 9)
	toast.add_child(row)
	var icon := Icon.new(kind if [&"good", &"warning", &"crisis"].has(kind) else &"info", 18)
	icon.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	row.add_child(icon)
	var label := UITheme.label(text, UITheme.FONT_SMALL + 1, UITheme.SALT if kind != &"crisis" else Color("#F6D2C8"), UITheme.body(600 if kind == &"crisis" else 500))
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.custom_minimum_size = Vector2(TOAST_WIDTH - 60.0, 0)
	row.add_child(label)

	toast.gui_input.connect(_on_toast_input.bind(toast))
	add_child(toast)
	toast.modulate.a = 0.0
	var fade_in := toast.create_tween()
	fade_in.tween_property(toast, "modulate:a", 1.0, 0.18)
	_arm(toast, kind)


func clear() -> void:
	for child in get_children():
		child.queue_free()


func _live_count() -> int:
	var count := 0
	for child in get_children():
		if not child.get_meta(&"closing", false):
			count += 1
	return count


func _remove_oldest() -> void:
	for child in get_children():
		if not child.get_meta(&"closing", false):
			child.set_meta(&"closing", true)
			child.queue_free()
			return


## (Re)starts the auto-dismiss timer of a toast.
func _arm(toast: Control, kind: StringName) -> void:
	var serial := int(toast.get_meta(&"serial", 0)) + 1
	toast.set_meta(&"serial", serial)
	var timer := get_tree().create_timer(float(LIFETIME.get(kind, 6.0)), true, false, true)
	timer.timeout.connect(_on_timeout.bind(toast.get_instance_id(), serial))


func _on_timeout(toast_id: int, serial: int) -> void:
	var toast := instance_from_id(toast_id) as Control
	if toast != null and is_instance_valid(toast) and int(toast.get_meta(&"serial", 0)) == serial:
		_dismiss(toast)


func _on_toast_input(event: InputEvent, toast: Control) -> void:
	var mb := event as InputEventMouseButton
	if mb != null and mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
		toast.accept_event()
		_dismiss(toast)


func _dismiss(toast: Control) -> void:
	if not is_instance_valid(toast) or toast.get_meta(&"closing", false):
		return
	toast.set_meta(&"closing", true)
	toast.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var fade := toast.create_tween()
	fade.tween_property(toast, "modulate:a", 0.0, 0.25)
	fade.tween_callback(toast.queue_free)
