extends Node
## Main menu (scenes/main_menu.tscn, the project's main scene).
##
##   MainMenu (Node)
##     Backdrop (Node3D, scripts/ui/menu_backdrop.gd)    a valley at dawn, slowly circled
##     UI (CanvasLayer)
##       Root (Control)                                   theme = ui_theme.gd
##         Shade, Column (title + entries), Footer
##         NewReign, Load, KingList (screen panels), Toasts, Veil
##
## Entries: Continue (newest save), New Reign (patron, valley and seed, the seal), Load,
## King List, Quit. Starting or loading a reign switches to res://scenes/world_basin.tscn.
##
## Development launches skip the menu: with `--skip-menu`, or with `--shot=` and no `--menu`
## (tools/shot.sh), a campaign is started at once (`--deity= --map= --seed=`) and the world
## scene replaces this one before anything is built. See UISession.parse_launch_args().

const UITheme := preload("res://scripts/ui/ui_theme.gd")
const UIText := preload("res://scripts/ui/ui_text.gd")
const UIKit := preload("res://scripts/ui/ui_kit.gd")
const UISession := preload("res://scripts/ui/ui_session.gd")
const Icon := preload("res://scripts/ui/icon.gd")
const ScreenPanel := preload("res://scripts/ui/screen_panel.gd")
const NewReignFlow := preload("res://scripts/ui/new_reign_flow.gd")
const KingListScreen := preload("res://scripts/ui/king_list_screen.gd")
const SaveSlots := preload("res://scripts/ui/save_slots.gd")
const ToastStack := preload("res://scripts/ui/toast_stack.gd")
const MenuBackdrop := preload("res://scripts/ui/menu_backdrop.gd")
const Deities := preload("res://scripts/sim/deities.gd")
const PauseLock := preload("res://scripts/ui/pause_lock.gd")

const SCREEN_NEW_REIGN := &"new_reign"
const SCREEN_LOAD := &"load"
const SCREEN_KING_LIST := &"king_list"
const COLUMN_WIDTH := 400.0

## Launch arguments; defaults to the user args of the command line (tests inject their own).
var launch_args: PackedStringArray = OS.get_cmdline_user_args()
## False in checks: the menu records `pending_scene` instead of switching scenes.
var switch_scenes := true
## False to leave the 3D backdrop out (scene-tree checks).
var with_backdrop := true

## True when the launch arguments skipped the menu.
var skipped := false
## Scene this menu is switching (or would switch) to.
var pending_scene := ""

var backdrop: MenuBackdrop
var root: Control
var new_reign: NewReignFlow
var load_screen: ScreenPanel
var king_list: KingListScreen
var toasts: ToastStack
var entries: Dictionary = {}       ## entry id -> Button

var _slots: SaveSlots
var _continue_note: Label
var _king_note: Label
var _veil: ColorRect
var _veil_label: Label
var _busy := false
var _open_stack: Array[ScreenPanel] = []


func _ready() -> void:
	var launch := UISession.parse_launch_args(launch_args)
	if bool(launch["skip_menu"]):
		skipped = true
		CampaignState.new_campaign(int(launch["seed"]), StringName(launch["deity"]), StringName(launch["map"]))
		_switch_to(UISession.WORLD_SCENE)
		return

	# Whatever reign was running is behind us: time stands still in the menu.
	PauseLock.reset()
	SimClock.set_paused(true)
	if with_backdrop:
		backdrop = MenuBackdrop.new()
		backdrop.name = "Backdrop"
		add_child(backdrop)
		backdrop.setup()
	_build()
	SaveManager.loaded.connect(_on_loaded)
	SaveManager.failed.connect(_on_failed)
	KingList.changed.connect(_refresh_entries)
	_refresh_entries()
	for toast: Array in UISession.take_toasts():
		toasts.push(toast[0], toast[1])
	match UISession.take_menu_entry():
		SCREEN_NEW_REIGN:
			open_screen(SCREEN_NEW_REIGN)
		SCREEN_KING_LIST:
			open_screen(SCREEN_KING_LIST)


# --- Construction --------------------------------------------------------------------------

func _build() -> void:
	var layer := CanvasLayer.new()
	layer.name = "UI"
	layer.layer = 10
	add_child(layer)

	root = Control.new()
	root.name = "Root"
	root.theme = UITheme.theme()
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	layer.add_child(root)

	# Carved-basalt shade behind the entries, fading into the valley.
	var shade := TextureRect.new()
	shade.name = "Shade"
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var gradient := Gradient.new()
	gradient.set_color(0, Color(UITheme.BASALT, 0.93))
	gradient.set_color(1, Color(UITheme.BASALT, 0.0))
	gradient.add_point(0.55, Color(UITheme.BASALT, 0.62))
	var texture := GradientTexture2D.new()
	texture.gradient = gradient
	texture.width = 256
	texture.height = 4
	shade.texture = texture
	shade.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	shade.stretch_mode = TextureRect.STRETCH_SCALE
	shade.anchor_right = 0.0
	shade.anchor_bottom = 1.0
	shade.offset_right = 760.0
	root.add_child(shade)

	var column := UIKit.vbox(8)
	column.name = "Column"
	column.anchor_top = 0.0
	column.anchor_bottom = 1.0
	column.offset_left = 84.0
	column.offset_right = 84.0 + COLUMN_WIDTH
	column.offset_top = 0.0
	column.alignment = BoxContainer.ALIGNMENT_CENTER
	root.add_child(column)

	var kicker := UIKit.caption("Between the two rivers", UITheme.GOLD, UITheme.FONT_SMALL + 1)
	column.add_child(kicker)
	var title := UITheme.label("SUMER", 104, UITheme.GOLD_BRIGHT, UITheme.display(700))
	title.add_theme_color_override(&"font_shadow_color", Color(0, 0, 0, 0.6))
	title.add_theme_constant_override(&"shadow_offset_y", 4)
	title.add_theme_constant_override(&"shadow_offset_x", 0)
	title.add_theme_constant_override(&"line_spacing", -18)
	column.add_child(title)
	column.add_child(UIKit.diamond_rule(UITheme.GOLD))
	var subtitle := UIKit.caption("River of Decrees", UITheme.SALT, 25)
	column.add_child(subtitle)
	var tagline := UIKit.wrapped("Tame the waters. Carve the law. Outlast the flood.", UITheme.FONT_BODY + 1, UITheme.TEXT_DIM, UITheme.body_italic())
	column.add_child(tagline)
	column.add_child(UIKit.gap(0, 22))

	_entry(column, &"continue", "Continue", _on_continue_pressed)
	_continue_note = UITheme.label("", UITheme.FONT_SMALL, UITheme.TEXT_DIM)
	_continue_note.clip_text = true
	_continue_note.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	column.add_child(_continue_note)
	_entry(column, SCREEN_NEW_REIGN, "New Reign", open_screen.bind(SCREEN_NEW_REIGN))
	_entry(column, SCREEN_LOAD, "Load a Reign", open_screen.bind(SCREEN_LOAD))
	_entry(column, SCREEN_KING_LIST, "The King List", open_screen.bind(SCREEN_KING_LIST))
	_king_note = UITheme.label("", UITheme.FONT_SMALL, UITheme.TEXT_DIM)
	column.add_child(_king_note)
	_entry(column, &"quit", "Quit", _on_quit_pressed)

	var footer := UITheme.label("F9 reads the quick save%sEsc steps back" % UIText.DOT, UITheme.FONT_SMALL, UITheme.TEXT_FAINT)
	footer.name = "Footer"
	footer.anchor_top = 1.0
	footer.anchor_bottom = 1.0
	footer.offset_left = 84.0
	footer.offset_top = -40.0
	footer.offset_bottom = -18.0
	root.add_child(footer)

	new_reign = NewReignFlow.new()
	new_reign.name = "NewReign"
	new_reign.sealed.connect(_on_sealed)
	_add_screen(new_reign)

	load_screen = ScreenPanel.new()
	load_screen.name = "Load"
	load_screen.pauses = false
	var load_box := load_screen.build_frame(&"ScreenPanel", Vector2(780, 0), "Reigns pressed in clay", "Load a Reign")
	load_box.add_child(UIKit.diamond_rule(UITheme.GOLD_DIM))
	_slots = SaveSlots.new(430.0)
	_slots.slot_chosen.connect(_on_slot_chosen)
	_slots.slot_deleted.connect(_on_slot_deleted)
	load_box.add_child(_slots)
	var load_foot := UIKit.hbox(8)
	load_foot.add_child(UIKit.button("Back to the menu", &"", load_screen.close))
	load_box.add_child(load_foot)
	_add_screen(load_screen)

	king_list = KingListScreen.new()
	king_list.name = "KingList"
	_add_screen(king_list)

	toasts = ToastStack.new()
	toasts.name = "Toasts"
	toasts.z_index = 95
	toasts.anchor_left = 1.0
	toasts.anchor_right = 1.0
	toasts.offset_left = -360.0
	toasts.offset_top = 20.0
	root.add_child(toasts)

	_veil = ColorRect.new()
	_veil.name = "Veil"
	_veil.color = Color(UITheme.BASALT, 1.0)
	_veil.z_index = 100
	_veil.visible = false
	_veil.mouse_filter = Control.MOUSE_FILTER_STOP
	_veil.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(_veil)
	_veil_label = UITheme.label("", 26, UITheme.GOLD_BRIGHT, UITheme.display(600))
	_veil_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_veil_label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_veil.add_child(_veil_label)


func _entry(parent: Control, id: StringName, text: String, handler: Callable) -> Button:
	var b := UIKit.button(text, &"TitleButton", handler)
	b.name = "Entry_" + String(id)
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.custom_minimum_size = Vector2(COLUMN_WIDTH, 48)
	b.add_theme_font_size_override(&"font_size", 21)
	parent.add_child(b)
	entries[id] = b
	return b


func _add_screen(screen: ScreenPanel) -> void:
	screen.opened.connect(_on_screen_opened.bind(screen))
	screen.closed.connect(_on_screen_closed.bind(screen))
	root.add_child(screen)


# --- State ---------------------------------------------------------------------------------

func _refresh_entries() -> void:
	if root == null:
		return
	var slots: Array = SaveManager.list_slots()
	var has_saves := not slots.is_empty()
	(entries[&"continue"] as Button).visible = has_saves
	_continue_note.visible = has_saves
	(entries[SCREEN_LOAD] as Button).disabled = not has_saves
	if has_saves:
		var meta: Dictionary = slots[0]
		var deity := Deities.display_name(StringName(String(meta.get("deity", ""))))
		_continue_note.text = "   %s%sYear %d%s%s" % [UIText.slot_title(String(meta.get("slot", ""))), UIText.DOT, int(meta.get("year", 1)), UIText.DOT, deity]
	var reigns := int(KingList.size())
	_king_note.text = "   %d %s carved in the list" % [reigns, "reign" if reigns == 1 else "reigns"] if reigns > 0 else "   No reign has ended yet"


func top_screen() -> ScreenPanel:
	return _open_stack.back() if not _open_stack.is_empty() else null


## Opens one of the sub-screens (SCREEN_* ids).
func open_screen(id: StringName) -> void:
	if _busy or root == null:
		return
	match id:
		SCREEN_NEW_REIGN:
			new_reign.open_at(NewReignFlow.STEP_PATRON)
		SCREEN_LOAD:
			_slots.refresh()
			load_screen.open()
		SCREEN_KING_LIST:
			king_list.open()


func _on_screen_opened(screen: ScreenPanel) -> void:
	_open_stack.erase(screen)
	_open_stack.append(screen)
	if backdrop != null:
		backdrop.orbiting = true


func _on_screen_closed(screen: ScreenPanel) -> void:
	_open_stack.erase(screen)
	_refresh_entries()


func _on_continue_pressed() -> void:
	var slots: Array = SaveManager.list_slots()
	if slots.is_empty():
		_refresh_entries()
		return
	load_reign(String((slots[0] as Dictionary).get("slot", "")))


func _on_slot_chosen(slot: String) -> void:
	load_reign(slot)


func _on_slot_deleted(_slot: String) -> void:
	_refresh_entries()


func _on_quit_pressed() -> void:
	if not _busy:
		var audio := get_node_or_null("/root/AudioDirector")
		if audio != null:
			audio.shutdown()
		get_tree().quit()


func _on_sealed(seed_value: int, deity_id: StringName, map_id: StringName) -> void:
	start_reign(seed_value, deity_id, map_id)


## Starts a new campaign and enters the world.
func start_reign(seed_value: int, deity_id: StringName, map_id: StringName) -> void:
	if _busy:
		return
	_busy = true
	await _show_veil("The waters part%s" % "…")
	CampaignState.new_campaign(seed_value, deity_id, map_id)
	_switch_to(UISession.WORLD_SCENE)


## Loads a save slot and enters the world (SaveManager switches scenes itself).
func load_reign(slot: String) -> void:
	if _busy or slot == "":
		return
	_busy = true
	await _show_veil("The tablet is read%s" % "…")
	if not switch_scenes:
		pending_scene = UISession.WORLD_SCENE
		return
	if not SaveManager.load_slot(slot):
		_busy = false
		_veil.visible = false
		_refresh_entries()


func _show_veil(text: String) -> void:
	_veil_label.text = text
	_veil.modulate.a = 0.0
	_veil.visible = true
	var tween := create_tween()
	tween.tween_property(_veil, "modulate:a", 1.0, 0.25)
	await tween.finished
	# One drawn frame so the words are on screen while the valley is raised.
	await get_tree().process_frame


func _switch_to(scene: String) -> void:
	pending_scene = scene
	if switch_scenes:
		get_tree().change_scene_to_file.call_deferred(scene)


func _on_loaded(slot: String) -> void:
	UISession.push_toast(&"good", "Loaded %s." % UIText.slot_title(slot))


func _on_failed(message: String) -> void:
	if toasts != null:
		toasts.push(&"crisis", message)


# --- Keyboard ------------------------------------------------------------------------------

func _unhandled_input(event: InputEvent) -> void:
	if root == null:
		return
	if event.is_action_pressed(&"quick_save"):
		# Nothing to save from the menu; keep the quick-save slot as it is.
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed(&"tool_cancel") or event.is_action_pressed(&"ui_cancel"):
		var top := top_screen()
		if top != null and not _busy:
			top.handle_cancel()
		get_viewport().set_input_as_handled()
