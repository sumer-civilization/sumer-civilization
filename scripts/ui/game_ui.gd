extends CanvasLayer
## In-game UI entry point: builds the HUD (Clay Ledger top bar, build dock, lenses, inspector,
## tooltips, toasts, banner, clay-tablet modal) in code and wires it to the campaign.
##
##   GameUI (CanvasLayer)
##     HUD (Control, full rect, ignores the mouse)        theme = ui_theme.gd
##       TileTip, Toasts, Banner, PausePill, LensPanel, Dock, Inspector, TopBar, HoverCard, Modal
##     Tools (Node, scripts/ui/tool_controller.gd)         world input via _unhandled_input
##
## Only panels stop the mouse; everything else is transparent to it, so the 3D view keeps
## receiving input through `_unhandled_input` wherever no panel is drawn.

const UITheme := preload("res://scripts/ui/ui_theme.gd")
const UIText := preload("res://scripts/ui/ui_text.gd")
const UIUtil := preload("res://scripts/ui/ui_util.gd")
const Icon := preload("res://scripts/ui/icon.gd")
const HudBar := preload("res://scripts/ui/hud_bar.gd")
const BuildDock := preload("res://scripts/ui/build_dock.gd")
const ToolController := preload("res://scripts/ui/tool_controller.gd")
const InspectorPanel := preload("res://scripts/ui/inspector_panel.gd")
const HoverCard := preload("res://scripts/ui/hover_card.gd")
const TileTip := preload("res://scripts/ui/tile_tip.gd")
const ToastStack := preload("res://scripts/ui/toast_stack.gd")
const ClayModal := preload("res://scripts/ui/clay_modal.gd")
const LensPanel := preload("res://scripts/ui/lens_panel.gd")
const Banner := preload("res://scripts/ui/banner.gd")

const EDGE := 12.0
const MODAL_NONE := &""
const MODAL_PETITION := &"petition"
const MODAL_END := &"end"

var world                      ## WorldRoot (scripts/world/world_root.gd)
var sim                        ## GameSim currently bound

var hud: Control
var top_bar: HudBar
var dock: BuildDock
var tools: ToolController
var inspector: InspectorPanel
var hover: HoverCard
var tile_tip: TileTip
var toasts: ToastStack
var modal: ClayModal
var lens_panel: LensPanel
var banner: Banner
var lens: StringName = &"none"

var _pause_pill: PanelContainer
var _petition_chip: Button
var _narrative: Object
var _modal_mode: StringName = MODAL_NONE
var _petition: Dictionary = {}


## `world` is the WorldRoot node (scripts/world/world_root.gd).
func setup(p_world) -> void:
	world = p_world
	layer = 10
	_build()
	CampaignState.campaign_started.connect(_on_campaign_started)
	SimClock.paused_changed.connect(_on_paused_changed)
	_bind(world.sim if world != null else CampaignState.sim)
	_on_paused_changed(SimClock.paused)


# --- Construction --------------------------------------------------------------------------

func _build() -> void:
	hud = Control.new()
	hud.name = "HUD"
	hud.theme = UITheme.theme()
	hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(hud)

	tile_tip = TileTip.new()
	tile_tip.name = "TileTip"
	hud.add_child(tile_tip)

	hover = HoverCard.new()
	hover.name = "HoverCard"

	tools = ToolController.new()
	tools.name = "Tools"
	tools.setup(world, tile_tip)
	tools.building_picked.connect(_on_building_picked)
	tools.dismiss_requested.connect(_on_dismiss_requested)
	tools.tool_changed.connect(_on_tool_changed)

	var bar_bottom := float(UITheme.TOP_BAR_HEIGHT)

	toasts = ToastStack.new()
	toasts.name = "Toasts"
	_pin(toasts, Vector2(0, 0), Vector2(EDGE, bar_bottom + 10.0), Control.GROW_DIRECTION_END, Control.GROW_DIRECTION_END)
	hud.add_child(toasts)

	banner = Banner.new()
	banner.name = "Banner"
	_pin(banner, Vector2(0.5, 0.0), Vector2(0, 150.0), Control.GROW_DIRECTION_BOTH, Control.GROW_DIRECTION_END)
	hud.add_child(banner)

	var status := VBoxContainer.new()
	status.name = "Status"
	status.mouse_filter = Control.MOUSE_FILTER_IGNORE
	status.add_theme_constant_override(&"separation", 6)
	_pin(status, Vector2(0.5, 0.0), Vector2(0, bar_bottom + 8.0), Control.GROW_DIRECTION_BOTH, Control.GROW_DIRECTION_END)
	hud.add_child(status)
	_pause_pill = _make_pause_pill()
	_pause_pill.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	status.add_child(_pause_pill)
	_petition_chip = _make_petition_chip()
	status.add_child(_petition_chip)

	lens_panel = LensPanel.new()
	lens_panel.name = "LensPanel"
	lens_panel.setup(hover)
	lens_panel.lens_requested.connect(toggle_lens)
	_pin(lens_panel, Vector2(0.0, 1.0), Vector2(EDGE, -10.0), Control.GROW_DIRECTION_END, Control.GROW_DIRECTION_BEGIN)
	hud.add_child(lens_panel)

	dock = BuildDock.new()
	dock.name = "Dock"
	dock.setup(hover, tools)
	_pin(dock, Vector2(0.5, 1.0), Vector2(0, -10.0), Control.GROW_DIRECTION_BOTH, Control.GROW_DIRECTION_BEGIN)
	hud.add_child(dock)

	inspector = InspectorPanel.new()
	inspector.name = "Inspector"
	inspector.setup()
	inspector.closed.connect(_on_inspector_closed)
	_pin(inspector, Vector2(1.0, 0.0), Vector2(-EDGE, bar_bottom + 10.0), Control.GROW_DIRECTION_BEGIN, Control.GROW_DIRECTION_END)
	hud.add_child(inspector)

	top_bar = HudBar.new()
	top_bar.name = "TopBar"
	top_bar.setup(hover)
	top_bar.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	hud.add_child(top_bar)

	hud.add_child(hover)

	modal = ClayModal.new()
	modal.name = "Modal"
	modal.option_chosen.connect(_on_modal_option)
	modal.dismissed.connect(_on_modal_dismissed)
	modal.opened.connect(_on_modal_toggled)
	modal.closed.connect(_on_modal_toggled)
	hud.add_child(modal)

	add_child(tools)


## Anchors a content-sized control at a point of the screen; it grows away from that point.
func _pin(control: Control, anchor: Vector2, offset: Vector2, grow_h: int, grow_v: int) -> void:
	control.anchor_left = anchor.x
	control.anchor_right = anchor.x
	control.anchor_top = anchor.y
	control.anchor_bottom = anchor.y
	control.offset_left = offset.x
	control.offset_right = offset.x
	control.offset_top = offset.y
	control.offset_bottom = offset.y
	control.grow_horizontal = grow_h as Control.GrowDirection
	control.grow_vertical = grow_v as Control.GrowDirection


func _make_pause_pill() -> PanelContainer:
	var pill := PanelContainer.new()
	pill.name = "PausePill"
	pill.theme_type_variation = &"PillPanel"
	pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override(&"separation", 8)
	pill.add_child(row)
	row.add_child(Icon.new(&"pause", 12, UITheme.GOLD))
	row.add_child(UITheme.label("PAUSED", UITheme.FONT_SMALL, UITheme.GOLD_BRIGHT, UITheme.caption()))
	var key := UIText.key_label(UIUtil.action_key(&"sim_pause"))
	row.add_child(UITheme.label("%s to resume" % (key if key != "" else "Space"), UITheme.FONT_SMALL, UITheme.TEXT_DIM))
	return pill


## Reminder that a petition still waits at court; click to hear it again.
func _make_petition_chip() -> Button:
	var chip := Button.new()
	chip.name = "PetitionChip"
	chip.theme_type_variation = &"LapisButton"
	chip.focus_mode = Control.FOCUS_NONE
	chip.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	chip.add_theme_font_size_override(&"font_size", UITheme.FONT_SMALL)
	chip.visible = false
	chip.pressed.connect(_on_petition_chip_pressed)
	return chip


# --- Binding -------------------------------------------------------------------------------

func _on_campaign_started(new_sim) -> void:
	_bind(new_sim)


func _bind(new_sim) -> void:
	UIUtil.swap_signals(sim, new_sim, {
		&"notice": _on_notice,
		&"act_changed": _on_act_changed,
		&"campaign_ended": _on_campaign_ended,
		&"day_advanced": _on_day_advanced,
	})
	var new_narrative: Object = null
	if new_sim != null and new_sim.get("narrative") != null:
		new_narrative = new_sim.narrative
	UIUtil.swap_signals(_narrative, new_narrative, {
		&"petition_raised": _on_petition_raised,
		&"petition_updated": _on_petition_updated,
		&"petition_resolved": _on_petition_resolved,
	})
	_narrative = new_narrative
	sim = new_sim

	if modal.is_open():
		_modal_mode = MODAL_NONE
		modal.close()
	toasts.clear()
	tools.bind(sim)
	top_bar.bind(sim)
	dock.bind(sim)
	inspector.bind(sim)
	set_lens(&"none")
	_petition = {}
	_petition_chip.visible = false
	if sim == null:
		return
	top_bar.refresh()

	# Pick up anything that was already waiting (loaded save, petition raised before the UI).
	if sim.outcome != &"":
		show_campaign_end(sim.outcome)
	elif not _pending_petition().is_empty():
		show_petition(_pending_petition())


# --- Clock ---------------------------------------------------------------------------------

func _on_paused_changed(_paused: bool) -> void:
	_pause_pill.visible = SimClock.paused and not modal.is_open()


# --- Tools, inspector, lenses --------------------------------------------------------------

func _on_tool_changed(tool: StringName, _type: StringName) -> void:
	if tool != ToolController.INSPECT and inspector.is_open():
		inspector.close()


func _on_building_picked(building_id: int) -> void:
	if building_id == 0:
		inspector.close()
	else:
		inspect_building(building_id)


func _on_dismiss_requested() -> void:
	inspector.close()


func _on_inspector_closed() -> void:
	tools.set_selected_building(0)


## Opens the inspector on a building (also used by the demo scene).
func inspect_building(building_id: int) -> void:
	tools.set_tool(ToolController.INSPECT)
	inspector.open(building_id)
	tools.set_selected_building(inspector.building_id)


func toggle_lens(which: StringName) -> void:
	set_lens(&"none" if lens == which else which)


func set_lens(which: StringName) -> void:
	lens = which
	lens_panel.set_active(lens)
	if world == null:
		return
	var view = world.basin_view
	if view != null and is_instance_valid(view) and view.has_method("set_lens"):
		view.set_lens(lens)


# --- Notices -------------------------------------------------------------------------------

func _on_notice(kind: StringName, text: String) -> void:
	toasts.push(kind, text)


func _on_act_changed(act: int) -> void:
	banner.show_act(act)


# --- Modals --------------------------------------------------------------------------------

func _on_modal_toggled() -> void:
	tools.set_enabled(not modal.is_open())
	hover.hide_card()
	_on_paused_changed(SimClock.paused)


func _on_petition_raised(petition: Dictionary) -> void:
	show_petition(petition)


## Option availability changed while the petition waits (resources moved).
func _on_petition_updated(petition: Dictionary) -> void:
	if _modal_mode == MODAL_PETITION and modal.is_open():
		show_petition(petition)


## The court has settled a petition (by the player's seal or by waiting too long).
func _on_petition_resolved(petition: Dictionary, _option_index: int) -> void:
	_petition_chip.visible = false
	if String(_petition.get("id", "")) == String(petition.get("id", "")):
		_petition = {}
	if _modal_mode == MODAL_PETITION and modal.is_open():
		_modal_mode = MODAL_NONE
		modal.close()
	var outcome := String(petition.get("outcome", ""))
	if outcome != "" and not petition.get("timed_out", false):
		toasts.push(&"info", outcome)


func _pending_petition() -> Dictionary:
	if _narrative == null:
		return {}
	var pending: Variant = _narrative.get("active_petition")
	return pending if pending is Dictionary else {}


## Shows a Court Petition on the clay tablet (contract: scripts/sim/narrative_director.gd).
func show_petition(petition: Dictionary) -> void:
	if petition.is_empty() or _modal_mode == MODAL_END:
		return
	_petition = petition
	_modal_mode = MODAL_PETITION
	_petition_chip.visible = false
	var speaker := String(petition.get("speaker", "sukkal"))
	var speaker_name := String(petition.get("speaker_name", ""))
	var role := String(petition.get("speaker_role", ""))
	if speaker_name == "":
		speaker_name = UIText.speaker_name(speaker)
	elif role != "":
		speaker_name += "\n" + role
	# A petition that came from the court can wait there; say how long.
	var dismiss := ""
	var any_available := false
	for option: Dictionary in petition.get("options", []):
		if option.get("available", true):
			any_available = true
	if petition.has("deadline_day") and sim != null:
		var days_left := maxi(0, int(petition["deadline_day"]) - int(sim.day))
		dismiss = "Let the court wait (%d days left)" % days_left
	elif not any_available:
		dismiss = "Let the court wait"
	modal.open({
		"kicker": String(petition.get("kicker", "Court Petition")),
		"title": String(petition.get("title", "A Petition")),
		"speaker": speaker,
		"speaker_name": speaker_name,
		"body": String(petition.get("body", "")),
		"options": petition.get("options", []),
		"dismiss": dismiss,
	})


func _on_modal_dismissed() -> void:
	if _modal_mode != MODAL_PETITION:
		return
	_modal_mode = MODAL_NONE
	modal.close()
	_refresh_petition_chip()


func _on_petition_chip_pressed() -> void:
	var pending := _pending_petition()
	if pending.is_empty():
		pending = _petition
	show_petition(pending)


func _on_day_advanced(_day: int) -> void:
	if _petition_chip.visible:
		_refresh_petition_chip()


## Shows the reminder chip while a petition waits unanswered and no tablet is open.
func _refresh_petition_chip() -> void:
	var pending := _pending_petition()
	if pending.is_empty():
		pending = _petition
	if pending.is_empty() or modal.is_open():
		_petition_chip.visible = false
		return
	var text := "A petition waits at court: " + String(pending.get("title", ""))
	if pending.has("deadline_day") and sim != null:
		text += "%s%d days left" % [UIText.DOT, maxi(0, int(pending["deadline_day"]) - int(sim.day))]
	_petition_chip.text = text
	_petition_chip.visible = true


## Shows the end-of-campaign summary for an outcome id.
func show_campaign_end(outcome: StringName) -> void:
	_modal_mode = MODAL_END
	var victory := UIText.outcome_is_victory(outcome)
	var stats: Array = []
	if sim != null:
		stats.append(["Years ruled", str(int(sim.year()))])
		stats.append(["Citizens", UIText.amount(sim.population)])
		stats.append(["Devotion", str(int(round(sim.devotion)))])
		stats.append(["Unrest", str(int(round(sim.unrest)))])
		stats.append(["Buildings", str(sim.buildings.size())])
		if sim.has_method(&"ziggurat_level"):
			stats.append(["Ziggurat tiers", "%d of 7" % int(sim.ziggurat_level())])
	modal.open({
		"kicker": "Victory" if victory else "The reign ends",
		"title": UIText.outcome_title(outcome),
		"speaker": "priest" if victory else "sukkal",
		"speaker_name": "Chronicler of the King List",
		"body": UIText.outcome_body(outcome),
		"stats": stats,
		"options": [
			{"label": "Begin a new reign", "hint": "A fresh valley, a new flood to outlast."},
			{"label": "Stay and survey the valley", "hint": "Put the tablet aside. Time stands still."},
		],
	})


func _on_campaign_ended(outcome: StringName) -> void:
	show_campaign_end(outcome)


func _on_modal_option(index: int) -> void:
	var mode := _modal_mode
	_modal_mode = MODAL_NONE
	match mode:
		MODAL_PETITION:
			var answered := _petition
			modal.close()
			var accepted: Variant = true
			if _narrative != null and _narrative.has_method("resolve"):
				accepted = _narrative.resolve(sim, index)
			if accepted is bool and accepted == false and not _pending_petition().is_empty():
				# The court refused the seal (the option is no longer possible): ask again.
				show_petition(_pending_petition())
				return
			if _petition == answered:
				_petition = {}
			# A follow-up petition raised without a signal is still picked up.
			if not modal.is_open() and not _pending_petition().is_empty():
				show_petition(_pending_petition())
		MODAL_END:
			modal.close(false)
			if index == 0:
				_start_new_reign()
		_:
			modal.close()


func _start_new_reign() -> void:
	var seed_value := 1
	var deity: StringName = &"enki"
	var map: StringName = &"bend_of_uruk"
	if sim != null:
		seed_value = int(sim.seed_value) + 1
		deity = sim.deity_id
		map = sim.map_id
	CampaignState.new_campaign(seed_value, deity, map)
	# The 3D views are built around one sim: reload the scene so they pick up the new one.
	var tree := get_tree()
	if tree != null and tree.current_scene != null:
		tree.reload_current_scene()


# --- Keyboard ------------------------------------------------------------------------------

func _unhandled_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo:
		return
	if modal.is_open():
		return
	var used := true
	if event.is_action_pressed(&"sim_pause"):
		SimClock.toggle_paused()
	elif event.is_action_pressed(&"sim_speed_1"):
		SimClock.set_speed(SimClock.SPEEDS[0])
	elif event.is_action_pressed(&"sim_speed_2"):
		SimClock.set_speed(SimClock.SPEEDS[1])
	elif event.is_action_pressed(&"sim_speed_3"):
		SimClock.set_speed(SimClock.SPEEDS[2])
	elif event.is_action_pressed(&"tool_rotate"):
		tools.rotate_tool()
	elif event.is_action_pressed(&"tool_cancel"):
		tools.cancel()
	elif event.is_action_pressed(&"lens_hydrology"):
		toggle_lens(&"hydrology")
	elif event.is_action_pressed(&"lens_elevation"):
		toggle_lens(&"elevation")
	else:
		used = dock.handle_key(event)
	if used:
		get_viewport().set_input_as_handled()
