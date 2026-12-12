extends Control
## Base of every full-screen strategy panel (Book of Decrees, Edubba, Chronicle, system menu,
## stele, the menu's sub-screens): a dimmed backdrop and one centred panel.
##
## Opening pauses the simulation through the shared PauseLock (so screens and the clay
## tablet stack in any order); closing restores whatever was running before the first of
## them opened. A screen never closes itself on Esc: the owner (game_ui.gd / main_menu.gd)
## keeps the stack and calls `handle_cancel()` on the top-most one.
##
## Subclasses call `build_frame()` once, fill the returned content box and override
## `_on_open()` / `_on_close()` / `handle_cancel()` as needed.

const UITheme := preload("res://scripts/ui/ui_theme.gd")
const UIKit := preload("res://scripts/ui/ui_kit.gd")
const PauseLock := preload("res://scripts/ui/pause_lock.gd")

signal opened
signal closed

## When false the screen cannot be dismissed with Esc, the close key or a click outside.
var dismissable := true
## When false, opening does not take the pause lock (menu sub-screens).
var pauses := true

var panel: PanelContainer
var content: VBoxContainer
var header: HBoxContainer
var kicker_label: Label
var title_label: Label
var close_key: Button

var _dim: ColorRect
var _open := false
var _fade: Tween


func _init() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	z_index = 40


## Builds the dim, the centred panel and (unless `title` is empty) a header with a kicker,
## the title and a close key. `on_clay` picks ink colours for light panels. Returns the
## content box.
func build_frame(variation: StringName, min_size: Vector2, kicker: String, title: String, on_clay: bool = false, dim_alpha: float = 0.62) -> VBoxContainer:
	_dim = ColorRect.new()
	_dim.color = Color(0.04, 0.03, 0.02, dim_alpha)
	_dim.mouse_filter = Control.MOUSE_FILTER_STOP
	_dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_dim.gui_input.connect(_on_dim_input)
	add_child(_dim)

	var center := CenterContainer.new()
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)

	panel = PanelContainer.new()
	panel.theme_type_variation = variation
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	panel.custom_minimum_size = min_size
	center.add_child(panel)

	content = UIKit.vbox(10)
	panel.add_child(content)

	if title != "":
		header = UIKit.hbox(12)
		var titles := UIKit.vbox(0)
		titles.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		kicker_label = UIKit.caption(kicker, UITheme.LAPIS if on_clay else UITheme.GOLD, UITheme.FONT_SMALL)
		kicker_label.visible = kicker != ""
		titles.add_child(kicker_label)
		title_label = UITheme.label(title, UITheme.FONT_TITLE, UITheme.INK if on_clay else UITheme.SALT, UITheme.display(700))
		titles.add_child(title_label)
		header.add_child(titles)
		close_key = UIKit.close_button(_on_close_pressed, UITheme.INK_DIM if on_clay else UITheme.TEXT_DIM)
		header.add_child(close_key)
		content.add_child(header)
	return content


func is_open() -> bool:
	return _open


func open() -> void:
	if _open:
		_on_open()
		return
	_open = true
	if pauses:
		PauseLock.acquire(self)
	visible = true
	modulate.a = 0.0
	if _fade != null and _fade.is_valid():
		_fade.kill()
	_fade = create_tween()
	_fade.tween_property(self, "modulate:a", 1.0, 0.16)
	_on_open()
	opened.emit()


## `restore_pause` = false leaves the clock paused (the campaign is over or being replaced).
func close(restore_pause: bool = true) -> void:
	if not _open:
		return
	_open = false
	visible = false
	if PauseLock.holds(self):
		PauseLock.release(self, restore_pause)
	_on_close()
	closed.emit()


func toggle() -> void:
	if _open:
		close()
	else:
		open()


## Esc / cancel on the top-most screen. Returns true when the key was used.
func handle_cancel() -> bool:
	if dismissable:
		close()
	return true


func _exit_tree() -> void:
	# Leaving with the scene (load, new reign): whoever comes next owns the clock.
	PauseLock.forget(self)


func _on_open() -> void:
	pass


func _on_close() -> void:
	pass


func _on_close_pressed() -> void:
	if dismissable:
		close()


func _on_dim_input(event: InputEvent) -> void:
	var mb := event as InputEventMouseButton
	if mb != null and mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT and dismissable:
		handle_cancel()
