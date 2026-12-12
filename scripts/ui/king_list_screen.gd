extends "res://scripts/ui/screen_panel.gd"
## Browser for the Sumerian King List archive (autoload KingList): the finished reigns on
## the left, newest first, and the stele of the selected one on the right.

const UIText := preload("res://scripts/ui/ui_text.gd")
const Icon := preload("res://scripts/ui/icon.gd")
const SteleTablet := preload("res://scripts/ui/stele_tablet.gd")

const LIST_WIDTH := 310.0
const BODY_HEIGHT := 600.0

var selected := 0
var _entries: Array = []
var _list: VBoxContainer
var _tablet: SteleTablet
var _empty: Label
var _tablet_holder: Control
var _clear_button: Button
var _confirm_clear := false
var _row_normal: StyleBoxFlat
var _row_hover: StyleBoxFlat
var _row_selected: StyleBoxFlat


func _init() -> void:
	super()
	pauses = false
	var box := build_frame(&"StelePanel", Vector2(1380, 0), "Every reign, in triumph or in ruin", "The Sumerian King List")
	box.add_child(UIKit.diamond_rule(UITheme.GOLD_DIM))
	_row_normal = UITheme.flat(Color(UITheme.BASALT, 0.7), UITheme.BASALT_EDGE, 1, 3, 8.0, 6.0)
	_row_hover = UITheme.flat(UITheme.BASALT_RAISED, UITheme.GOLD_DIM, 1, 3, 8.0, 6.0)
	_row_selected = UITheme.flat(UITheme.GOLD_WASH, UITheme.GOLD, 1, 3, 8.0, 6.0)

	var body := UIKit.hbox(18)
	body.custom_minimum_size = Vector2(0, BODY_HEIGHT)
	box.add_child(body)
	_list = UIKit.vbox(5)
	var list_scroll := UIKit.scroll(_list, BODY_HEIGHT)
	list_scroll.custom_minimum_size = Vector2(LIST_WIDTH + 14.0, BODY_HEIGHT)
	list_scroll.size_flags_horizontal = Control.SIZE_FILL
	body.add_child(list_scroll)
	body.add_child(UITheme.v_rule(UITheme.GOLD_DIM, int(BODY_HEIGHT) - 20))

	_tablet_holder = UIKit.vbox(0)
	_tablet_holder.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_child(_tablet_holder)
	_tablet = SteleTablet.new()
	_tablet.register_widths = Vector3(260, 300, 380)
	_tablet.register_height = 300.0
	_tablet.title_size = 26
	_tablet_holder.add_child(_tablet)
	_empty = UIKit.wrapped("No name has yet been pressed into the list.\nFinish a reign, in triumph or in ruin, and its stele will stand here.", UITheme.FONT_BODY + 1, UITheme.TEXT_DIM, UITheme.body_italic())
	_empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_empty.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_empty.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_tablet_holder.add_child(_empty)

	var foot := UIKit.hbox(8)
	foot.add_child(UIKit.button("Close", &"", close))
	foot.add_child(UIKit.spacer())
	_clear_button = UIKit.button("", &"DangerButton", _on_clear_pressed)
	foot.add_child(_clear_button)
	box.add_child(foot)


func _on_open() -> void:
	_confirm_clear = false
	selected = 0
	refresh()


func handle_cancel() -> bool:
	if _confirm_clear:
		_confirm_clear = false
		refresh()
		return true
	return super()


func refresh() -> void:
	_entries = KingList.entries()
	selected = clampi(selected, 0, maxi(_entries.size() - 1, 0))
	UIKit.clear(_list)
	_list.add_child(UIKit.caption("%d %s" % [_entries.size(), "reign" if _entries.size() == 1 else "reigns"], UITheme.TEXT_DIM))
	for i in _entries.size():
		_list.add_child(_row(i, _entries[i]))
	_empty.visible = _entries.is_empty()
	_tablet.visible = not _entries.is_empty()
	if not _entries.is_empty():
		_tablet.show_summary(_entries[selected])
	_clear_button.visible = not _entries.is_empty()
	_clear_button.text = "Break every stele? Press again" if _confirm_clear else "Clear the list"


func _row(index: int, entry: Dictionary) -> Button:
	var row := Button.new()
	row.toggle_mode = true
	row.custom_minimum_size = Vector2(LIST_WIDTH, 54)
	row.add_theme_stylebox_override(&"normal", _row_normal)
	row.add_theme_stylebox_override(&"hover", _row_hover)
	row.add_theme_stylebox_override(&"pressed", _row_selected)
	row.add_theme_stylebox_override(&"hover_pressed", _row_selected)
	row.set_pressed_no_signal(index == selected)
	row.pressed.connect(select.bind(index))
	var line := UIKit.hbox(9)
	line.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	line.offset_left = 8
	line.offset_right = -8
	row.add_child(line)
	line.add_child(Icon.new(StringName("deity_" + String(entry.get("deity", ""))), 28))
	var texts := UIKit.vbox(-2)
	texts.alignment = BoxContainer.ALIGNMENT_CENTER
	texts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var victory := bool(entry.get("victory", false))
	var epithet := String(entry.get("epithet", ""))
	var heading := (epithet.left(1).to_upper() + epithet.substr(1)) if epithet != "" else String(entry.get("title", "A reign"))
	var name_label := UITheme.label(heading, UITheme.FONT_BODY - 1, UITheme.GOLD_BRIGHT if victory else UITheme.SALT, UITheme.body(700))
	name_label.clip_text = true
	name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	texts.add_child(name_label)
	var years := int(entry.get("years", 0))
	var sub := "%s%s%d %s%s%s" % [String(entry.get("deity_name", "")), UIText.DOT, years, "year" if years == 1 else "years", UIText.DOT, String(entry.get("title", ""))]
	var sub_label := UITheme.label(sub, UITheme.FONT_TINY + 1, UITheme.GOLD if victory else UITheme.TEXT_DIM, UITheme.body(500))
	sub_label.clip_text = true
	sub_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	texts.add_child(sub_label)
	line.add_child(texts)
	return row


func select(index: int) -> void:
	selected = index
	_confirm_clear = false
	refresh()


func _on_clear_pressed() -> void:
	if not _confirm_clear:
		_confirm_clear = true
		refresh()
		return
	_confirm_clear = false
	KingList.clear()
	refresh()
