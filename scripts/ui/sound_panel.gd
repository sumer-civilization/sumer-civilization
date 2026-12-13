extends VBoxContainer
## Volume controls for the AudioDirector buses (Master, Music, Ambience, SFX, UI) and a mute
## switch. Talks to the autoload through the scene tree, so it stays inert where none exists.

const UITheme := preload("res://scripts/ui/ui_theme.gd")
const UIKit := preload("res://scripts/ui/ui_kit.gd")
const AmountSlider := preload("res://scripts/ui/amount_slider.gd")

const BUSES: Array[Dictionary] = [
	{"bus": &"Master", "label": "Everything"},
	{"bus": &"Music", "label": "Lyre and drum"},
	{"bus": &"Ambience", "label": "River, wind and city"},
	{"bus": &"SFX", "label": "Works and events"},
	{"bus": &"UI", "label": "Tablets and keys"},
]

var _sliders: Dictionary = {}     ## bus -> AmountSlider
var _mute: CheckButton
var _note: Label


func _init() -> void:
	add_theme_constant_override(&"separation", 8)
	custom_minimum_size = Vector2(460, 0)
	size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	for entry: Dictionary in BUSES:
		var row := UIKit.hbox(10)
		var label := UITheme.label(String(entry["label"]), UITheme.FONT_BODY, UITheme.SALT)
		label.custom_minimum_size = Vector2(170, 0)
		row.add_child(label)
		var slider := AmountSlider.new()
		slider.name = String(entry["bus"])
		slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		slider.setup(100.0, 0.0, 5.0, -1.0, 0.0)
		slider.value_changed.connect(_on_slider_changed.bind(entry["bus"]))
		row.add_child(slider)
		_sliders[entry["bus"]] = slider
		add_child(row)
	var bottom := UIKit.hbox(10)
	_mute = CheckButton.new()
	_mute.name = "Mute"
	_mute.text = "Silence all sound"
	_mute.focus_mode = Control.FOCUS_NONE
	_mute.toggled.connect(_on_mute_toggled)
	bottom.add_child(_mute)
	bottom.add_child(UIKit.spacer())
	bottom.add_child(UIKit.button("Restore the usual levels", &"", _on_reset_pressed))
	add_child(bottom)
	_note = UIKit.wrapped("", UITheme.FONT_SMALL, UITheme.TEXT_DIM)
	add_child(_note)


## Reads the current levels from the AudioDirector.
func refresh() -> void:
	var audio := _audio()
	_note.text = "" if audio != null else "No sound device is in use."
	for bus: StringName in _sliders:
		var slider: AmountSlider = _sliders[bus]
		var level := float(audio.bus_volume(bus)) if audio != null else 0.0
		slider.setup(100.0, 0.0, 5.0, -1.0, roundf(level * 20.0) * 5.0)
	_mute.set_pressed_no_signal(audio != null and bool(audio.is_muted()))


func _audio() -> Node:
	return get_node_or_null("/root/AudioDirector") if is_inside_tree() else null


func _on_slider_changed(value: float, bus: StringName) -> void:
	var audio := _audio()
	if audio != null:
		audio.set_bus_volume(bus, clampf(value / 100.0, 0.0, 1.0))


func _on_mute_toggled(pressed: bool) -> void:
	var audio := _audio()
	if audio != null:
		audio.set_muted(pressed)


func _on_reset_pressed() -> void:
	var audio := _audio()
	if audio != null:
		audio.reset_volumes()
	refresh()
