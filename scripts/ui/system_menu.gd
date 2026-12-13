extends "res://scripts/ui/screen_panel.gd"
## In-game system menu (Esc with nothing else to cancel, or the HUD's menu key): resume,
## save to a named slot, load, return to the main menu, quit. Pauses the simulation while
## open. Results of saving / loading reach the player as toasts (game_ui.gd listens to
## SaveManager's `saved` / `loaded` / `failed`).

const UIText := preload("res://scripts/ui/ui_text.gd")
const UISession := preload("res://scripts/ui/ui_session.gd")
const SaveSlots := preload("res://scripts/ui/save_slots.gd")
const SoundPanel := preload("res://scripts/ui/sound_panel.gd")

const PAGE_MAIN := &"main"
const PAGE_SAVE := &"save"
const PAGE_LOAD := &"load"
const PAGE_LEAVE := &"leave"
const PAGE_SOUND := &"sound"
const PAGE_QUIT := &"quit"

## Asked to open one of the strategy screens (unused by default; kept for the HUD).
signal leaving

var page: StringName = PAGE_MAIN
var _pages: Dictionary = {}       ## page id -> Control
var _quick_info: Label
var _save_name: LineEdit
var _save_slots: SaveSlots
var _load_slots: SaveSlots
var _leave_text: Label
var _sound: SoundPanel
var _leave_to_menu := true


func _init() -> void:
	super()
	z_index = 60
	var box := build_frame(&"ScreenPanel", Vector2(680, 0), "The reign is paused", "Royal Archive")
	box.add_child(UIKit.diamond_rule(UITheme.GOLD_DIM))
	_pages[PAGE_MAIN] = _build_main()
	_pages[PAGE_SAVE] = _build_save()
	_pages[PAGE_LOAD] = _build_load()
	_pages[PAGE_LEAVE] = _build_leave()
	_pages[PAGE_SOUND] = _build_sound()
	for id: StringName in _pages:
		box.add_child(_pages[id])
	_show(PAGE_MAIN)


func _build_main() -> Control:
	var column := UIKit.vbox(8)
	var buttons := UIKit.vbox(7)
	buttons.custom_minimum_size = Vector2(380, 0)
	buttons.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	column.add_child(buttons)
	_menu_button(buttons, "Resume", "Resume", close)
	_menu_button(buttons, "Save", "Save the reign", show_page.bind(PAGE_SAVE))
	_menu_button(buttons, "Load", "Load a reign", show_page.bind(PAGE_LOAD))
	_menu_button(buttons, "Sound", "Sound", show_page.bind(PAGE_SOUND))
	_menu_button(buttons, "MainMenu", "Return to the main menu", _ask_leave.bind(true))
	_menu_button(buttons, "Quit", "Quit to the desktop", _ask_leave.bind(false))
	column.add_child(UIKit.gap(0, 4))
	_quick_info = UIKit.wrapped("", UITheme.FONT_SMALL, UITheme.TEXT_DIM)
	_quick_info.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(_quick_info)
	return column


func _menu_button(parent: Control, node_name: String, text: String, handler: Callable) -> Button:
	var b := UIKit.button(text, &"TitleButton", handler)
	b.name = node_name
	parent.add_child(b)
	return b


func _build_save() -> Control:
	var column := UIKit.vbox(8)
	column.add_child(UIKit.caption("Press a new tablet", UITheme.GOLD))
	var row := UIKit.hbox(8)
	_save_name = LineEdit.new()
	_save_name.placeholder_text = "Name this save"
	_save_name.max_length = 32
	_save_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_save_name.text_submitted.connect(_on_save_submitted)
	row.add_child(_save_name)
	row.add_child(UIKit.button("Save", &"LapisButton", _on_save_pressed))
	column.add_child(row)
	column.add_child(UIKit.gap(0, 2))
	column.add_child(UIKit.caption("Or press over an old one", UITheme.GOLD))
	_save_slots = SaveSlots.new(300.0)
	_save_slots.action_label = "Overwrite"
	_save_slots.empty_text = "No saves yet."
	_save_slots.slot_chosen.connect(save_to)
	column.add_child(_save_slots)
	column.add_child(_back_row())
	return column


func _build_load() -> Control:
	var column := UIKit.vbox(8)
	column.add_child(UIKit.wrapped("Loading replaces the reign in progress. Anything not saved is lost.", UITheme.FONT_SMALL + 1, UITheme.WARNING))
	_load_slots = SaveSlots.new(350.0)
	_load_slots.slot_chosen.connect(load_from)
	column.add_child(_load_slots)
	column.add_child(_back_row())
	return column


func _build_leave() -> Control:
	var column := UIKit.vbox(12)
	_leave_text = UIKit.wrapped("", UITheme.FONT_BODY + 1, UITheme.SALT)
	_leave_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(_leave_text)
	var buttons := UIKit.vbox(7)
	buttons.custom_minimum_size = Vector2(380, 0)
	buttons.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	column.add_child(buttons)
	_menu_button(buttons, "SaveAndLeave", "Save, then leave", _leave.bind(true))
	var unsaved := _menu_button(buttons, "LeaveUnsaved", "Leave without saving", _leave.bind(false))
	unsaved.theme_type_variation = &"DangerButton"
	unsaved.add_theme_font_override(&"font", UITheme.display(600))
	unsaved.add_theme_font_size_override(&"font_size", 17)
	_menu_button(buttons, "Stay", "Stay in the valley", show_page.bind(PAGE_MAIN))
	return column


func _build_sound() -> Control:
	var column := UIKit.vbox(10)
	_sound = SoundPanel.new()
	_sound.name = "SoundPanel"
	column.add_child(_sound)
	column.add_child(_back_row())
	return column


func _back_row() -> Control:
	var row := UIKit.hbox(8)
	row.add_child(UIKit.button("Back", &"", show_page.bind(PAGE_MAIN)))
	return row


# --- Pages ---------------------------------------------------------------------------------

func _on_open() -> void:
	show_page(PAGE_MAIN)


func handle_cancel() -> bool:
	if page != PAGE_MAIN:
		show_page(PAGE_MAIN)
		return true
	return super()


func show_page(which: StringName) -> void:
	_show(which)
	match which:
		PAGE_MAIN:
			title_label.text = "Royal Archive"
			_refresh_quick_info()
		PAGE_SAVE:
			title_label.text = "Save the Reign"
			_save_name.text = _suggest_name()
			_save_slots.refresh()
			_focus_save_name.call_deferred()
		PAGE_LOAD:
			title_label.text = "Load a Reign"
			_load_slots.refresh()
		PAGE_LEAVE:
			title_label.text = "Leave the Valley?"
		PAGE_SOUND:
			title_label.text = "Sound"
			_sound.refresh()


func _focus_save_name() -> void:
	if _save_name.is_inside_tree() and _save_name.is_visible_in_tree():
		_save_name.grab_focus()
		_save_name.select_all()


func _show(which: StringName) -> void:
	page = which
	for id: StringName in _pages:
		(_pages[id] as Control).visible = id == which


func _refresh_quick_info() -> void:
	var lines := PackedStringArray()
	lines.append("F5 presses a quick save, F9 reads it back. The reign is also saved at the start of every year.")
	var now := int(Time.get_unix_time_from_system())
	for meta: Dictionary in SaveManager.list_slots():
		var slot := String(meta.get("slot", ""))
		if slot == SaveManager.QUICK_SLOT or slot == SaveManager.AUTO_SLOT:
			lines.append("%s: Year %d%s%s" % [UIText.slot_title(slot), int(meta.get("year", 1)), UIText.DOT, UIText.ago_text(int(meta.get("saved_at", 0)), now)])
	_quick_info.text = "\n".join(lines)


func _suggest_name() -> String:
	var sim = CampaignState.sim
	if sim == null:
		return "reign"
	return "%s year %d" % [String(sim.deity_id).capitalize(), int(sim.year())]


# --- Actions -------------------------------------------------------------------------------

func _on_save_submitted(_text: String) -> void:
	_on_save_pressed()


func _on_save_pressed() -> void:
	var slot := UIText.slot_from_name(_save_name.text)
	if slot == "":
		_save_name.placeholder_text = "Give the save a name first"
		_save_name.text = ""
		return
	save_to(slot)


## Saves to `slot` and returns to the first page (the toast reports the result).
func save_to(slot: String) -> bool:
	var ok: bool = SaveManager.save_slot(slot)
	if ok:
		show_page(PAGE_MAIN)
	return ok


func load_from(slot: String) -> void:
	# The world scene reloads around the loaded campaign; this menu goes with it.
	SaveManager.load_slot(slot)


func _ask_leave(to_menu: bool) -> void:
	_leave_to_menu = to_menu
	_leave_text.text = ("Return to the main menu?" if to_menu else "Quit to the desktop?") + " The reign is only as safe as its last save."
	show_page(PAGE_LEAVE)


func _leave(save_first: bool) -> void:
	if save_first and not SaveManager.save_slot(SaveManager.AUTO_SLOT):
		show_page(PAGE_MAIN)
		return
	leaving.emit()
	var tree := get_tree()
	if _leave_to_menu:
		close(false)
		tree.change_scene_to_file(UISession.MENU_SCENE)
	else:
		var audio := tree.root.get_node_or_null("AudioDirector")
		if audio != null:
			audio.shutdown()
		tree.quit()
