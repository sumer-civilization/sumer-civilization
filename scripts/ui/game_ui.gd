extends CanvasLayer
## In-game UI entry point: builds the HUD (Clay Ledger top bar, build dock, lenses, court
## keys, omens strip, inspector, tooltips, toasts, banner), the clay-tablet modal and the
## strategy screens in code and wires them to the campaign.
##
##   GameUI (CanvasLayer)
##     HUD (Control, full rect, ignores the mouse)        theme = ui_theme.gd
##       TileTip, Left (EventsStrip + Toasts), Banner, Status (pause pill, chips), LensPanel,
##       Dock, CourtPanel, Inspector, TopBar
##       DecreeBook, Edubba, Chronicle, Muster, Region (z 40), BattleStele (z 45),
##       Modal (z 50), SystemMenu (z 60), Stele (z 70)
##       HoverCard (z 90)
##     Tools (Node, scripts/ui/tool_controller.gd)         world input via _unhandled_input
##
## Only panels stop the mouse; everything else is transparent to it, so the 3D view keeps
## receiving input through `_unhandled_input` wherever no panel is drawn.
##
## Overlays (screens and the tablet) share one pause lock (pause_lock.gd), so they may stack
## in any order. Esc always goes to the top-most one: stele, system menu, tablet, battle
## stele, strategy screen, then the active tool / inspector, and with nothing left it opens
## the system menu.
##
## War and the region speak through the HUD as well: a banner when a raid is foretold, a
## battle is fought, a host turns back or an oath is broken; a chip under the top bar offers
## the stele of the last battle and the report of the last homecoming. Everything else
## (stances, contracts, expeditions setting out) already arrives as the sim's own notices.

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
const ScreenPanel := preload("res://scripts/ui/screen_panel.gd")
const DecreeBook := preload("res://scripts/ui/decree_book.gd")
const EdubbaScreen := preload("res://scripts/ui/edubba_screen.gd")
const ChronicleScreen := preload("res://scripts/ui/chronicle_screen.gd")
const SystemMenu := preload("res://scripts/ui/system_menu.gd")
const SteleScreen := preload("res://scripts/ui/stele_screen.gd")
const EventsStrip := preload("res://scripts/ui/events_strip.gd")
const CourtPanel := preload("res://scripts/ui/court_panel.gd")
const ReignSummary := preload("res://scripts/ui/reign_summary.gd")
const UISession := preload("res://scripts/ui/ui_session.gd")
const MusterScreen := preload("res://scripts/ui/muster_screen.gd")
const BattleStele := preload("res://scripts/ui/battle_stele.gd")
const RegionScreen := preload("res://scripts/ui/region_screen.gd")
const StrategyText := preload("res://scripts/ui/strategy_text.gd")
const EconomyText := preload("res://scripts/ui/economy_text.gd")

const EDGE := 12.0
const MODAL_NONE := &""
const MODAL_PETITION := &"petition"
## z order inside the HUD (screens set their own: 40 strategy, 60 system menu, 70 stele).
const Z_HOVER := 90
const Z_TOASTS := 95
## Days a "read the stele" / "read the report" chip stays under the top bar.
const CHIP_DAYS := 60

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
var events_strip: EventsStrip
var court: CourtPanel
var decree_book: DecreeBook
var edubba: EdubbaScreen
var chronicle: ChronicleScreen
var system_menu: SystemMenu
var stele: SteleScreen
var muster: MusterScreen
var region_screen: RegionScreen
var battle_stele: BattleStele
var lens: StringName = &"none"

var _pause_pill: PanelContainer
var _petition_chip: Button
var _stele_chip: Button
var _battle_chip: Button
var _report_chip: Button
var _battle_report: Dictionary = {}   ## the battle the chip offers
var _battle_chip_day := 0
var _unread_report := 0               ## expedition id of the homecoming the chip offers
var _report_chip_day := 0
var _ark_chip: Button
var _ark_bar: ProgressBar
var _ark_building := 0                ## the hull the chip opens (0 = none laid down yet)
var _ark_dirty := true
var _army: Object
var _region: Object
var _narrative: Object
var _timeline: Object
var _open_screens: Array[ScreenPanel] = []   ## in the order they were opened
var _modal_mode: StringName = MODAL_NONE
var _petition: Dictionary = {}


## `world` is the WorldRoot node (scripts/world/world_root.gd).
func setup(p_world) -> void:
	world = p_world
	layer = 10
	_build()
	CampaignState.campaign_started.connect(_on_campaign_started)
	SimClock.paused_changed.connect(_on_paused_changed)
	SaveManager.saved.connect(_on_saved)
	SaveManager.loaded.connect(_on_loaded)
	SaveManager.failed.connect(_on_save_failed)
	_bind(world.sim if world != null else CampaignState.sim)
	_on_paused_changed(SimClock.paused)
	# Notices that crossed a scene change ("Loaded ...").
	for toast: Array in UISession.take_toasts():
		toasts.push(toast[0], toast[1])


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

	# Top-left column under the bar: what the valley faces (events, omens, research), then
	# the notices.
	var left := VBoxContainer.new()
	left.name = "Left"
	left.mouse_filter = Control.MOUSE_FILTER_IGNORE
	left.add_theme_constant_override(&"separation", 8)
	_pin(left, Vector2(0, 0), Vector2(EDGE, bar_bottom + 10.0), Control.GROW_DIRECTION_END, Control.GROW_DIRECTION_END)
	hud.add_child(left)
	events_strip = EventsStrip.new()
	events_strip.name = "EventsStrip"
	events_strip.setup(hover)
	events_strip.research_pressed.connect(open_screen.bind(CourtPanel.EDUBBA))
	events_strip.raid_pressed.connect(open_screen.bind(CourtPanel.MUSTER))
	events_strip.disfavor_pressed.connect(open_screen.bind(CourtPanel.REGION))
	left.add_child(events_strip)
	toasts = ToastStack.new()
	toasts.name = "Toasts"
	toasts.z_index = Z_TOASTS
	left.add_child(toasts)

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
	_stele_chip = _make_stele_chip()
	status.add_child(_stele_chip)
	_battle_chip = _make_chip("BattleChip", _on_battle_chip_pressed)
	status.add_child(_battle_chip)
	_report_chip = _make_chip("ReportChip", _on_report_chip_pressed)
	status.add_child(_report_chip)
	_ark_chip = _make_ark_chip()
	status.add_child(_ark_chip)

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

	court = CourtPanel.new()
	court.name = "CourtPanel"
	court.setup(hover)
	court.screen_requested.connect(open_screen)
	_pin(court, Vector2(1.0, 1.0), Vector2(-EDGE, -10.0), Control.GROW_DIRECTION_BEGIN, Control.GROW_DIRECTION_BEGIN)
	hud.add_child(court)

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

	decree_book = DecreeBook.new()
	decree_book.name = "DecreeBook"
	_add_screen(decree_book)
	edubba = EdubbaScreen.new()
	edubba.name = "Edubba"
	_add_screen(edubba)
	chronicle = ChronicleScreen.new()
	chronicle.name = "Chronicle"
	_add_screen(chronicle)
	muster = MusterScreen.new()
	muster.name = "Muster"
	muster.battle_requested.connect(show_battle)
	_add_screen(muster)
	region_screen = RegionScreen.new()
	region_screen.name = "Region"
	region_screen.muster_requested.connect(open_screen.bind(CourtPanel.MUSTER))
	region_screen.report_read.connect(_on_report_read)
	region_screen.diplomacy.notice.connect(_on_notice)
	_add_screen(region_screen)
	battle_stele = BattleStele.new()
	battle_stele.name = "BattleStele"
	_add_screen(battle_stele)

	modal = ClayModal.new()
	modal.name = "Modal"
	modal.option_chosen.connect(_on_modal_option)
	modal.dismissed.connect(_on_modal_dismissed)
	modal.opened.connect(_on_overlay_changed)
	modal.closed.connect(_on_overlay_changed)
	hud.add_child(modal)

	system_menu = SystemMenu.new()
	system_menu.name = "SystemMenu"
	_add_screen(system_menu)
	stele = SteleScreen.new()
	stele.name = "Stele"
	stele.choice.connect(_on_stele_choice)
	_add_screen(stele)

	hover.z_index = Z_HOVER
	hud.add_child(hover)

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


func _add_screen(screen: ScreenPanel) -> void:
	screen.opened.connect(_on_screen_opened.bind(screen))
	screen.closed.connect(_on_screen_closed.bind(screen))
	hud.add_child(screen)


## Shown once the reign is over and the stele has been put aside; click to read it again.
func _make_stele_chip() -> Button:
	var chip := Button.new()
	chip.name = "SteleChip"
	chip.theme_type_variation = &"LapisButton"
	chip.focus_mode = Control.FOCUS_NONE
	chip.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	chip.add_theme_font_size_override(&"font_size", UITheme.FONT_SMALL)
	chip.text = "The reign has ended%sread the stele" % UIText.DOT
	chip.visible = false
	chip.pressed.connect(_on_stele_chip_pressed)
	return chip


## A lapis chip under the top bar that offers something to read (hidden until needed).
func _make_chip(chip_name: String, handler: Callable) -> Button:
	var chip := Button.new()
	chip.name = chip_name
	chip.theme_type_variation = &"LapisButton"
	chip.focus_mode = Control.FOCUS_NONE
	chip.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	chip.add_theme_font_size_override(&"font_size", UITheme.FONT_SMALL)
	chip.visible = false
	chip.pressed.connect(handler)
	return chip


## The Great Barge at a glance, shown once the shipwrights know how to build her: the hull's
## progress, then "afloat: provision and launch". Click to open her ledger (or to pick a slip
## while none is laid down).
func _make_ark_chip() -> Button:
	var chip := _make_chip("ArkChip", _on_ark_chip_pressed)
	_ark_bar = ProgressBar.new()
	_ark_bar.name = "Progress"
	_ark_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ark_bar.show_percentage = false
	_ark_bar.max_value = 1.0
	_ark_bar.step = 0.001
	_ark_bar.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	_ark_bar.offset_left = 8.0
	_ark_bar.offset_right = -8.0
	_ark_bar.offset_top = -4.0
	_ark_bar.offset_bottom = -1.0
	chip.add_child(_ark_bar)
	return chip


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
	var new_timeline: Object = null
	if new_sim != null and new_sim.get("timeline") != null:
		new_timeline = new_sim.timeline
	UIUtil.swap_signals(_timeline, new_timeline, {
		&"act_started": _on_act_started,
		&"event_started": _on_event_started,
	})
	# The timeline announces acts with their description; without one, fall back to the
	# sim's bare act number. Never both.
	UIUtil.swap_signals(sim, null, {&"act_changed": _on_act_changed})
	UIUtil.swap_signals(sim, new_sim, {
		&"notice": _on_notice,
		&"campaign_ended": _on_campaign_ended,
		&"day_advanced": _on_day_advanced,
		&"building_added": _on_ark_event,
		&"building_removed": _on_ark_event,
		&"building_changed": _on_ark_event,
	})
	if new_timeline == null or not new_timeline.has_signal(&"act_started"):
		UIUtil.swap_signals(null, new_sim, {&"act_changed": _on_act_changed})
	_timeline = new_timeline
	var new_narrative: Object = null
	if new_sim != null and new_sim.get("narrative") != null:
		new_narrative = new_sim.narrative
	UIUtil.swap_signals(_narrative, new_narrative, {
		&"petition_raised": _on_petition_raised,
		&"petition_updated": _on_petition_updated,
		&"petition_resolved": _on_petition_resolved,
	})
	_narrative = new_narrative
	var new_army: Object = new_sim.military if new_sim != null and new_sim.get("military") != null else null
	UIUtil.swap_signals(_army, new_army, {&"battle_fought": _on_battle_fought})
	_army = new_army
	var new_region: Object = new_sim.region if new_sim != null and new_sim.get("region") != null else null
	UIUtil.swap_signals(_region, new_region, {
		&"expedition_returned": _on_expedition_returned,
		&"raid_foretold": _on_raid_foretold,
		&"raid_resolved": _on_raid_resolved,
		&"contract_changed": _on_contract_changed,
		&"disfavor_changed": _on_disfavor_changed,
	})
	_region = new_region
	sim = new_sim

	if modal.is_open():
		_modal_mode = MODAL_NONE
		modal.close(false)
	for screen: ScreenPanel in _open_screens.duplicate():
		screen.close(false)
	toasts.clear()
	tools.bind(sim)
	top_bar.bind(sim)
	dock.bind(sim)
	inspector.bind(sim)
	events_strip.bind(sim)
	court.bind(sim)
	decree_book.bind(sim)
	edubba.bind(sim)
	chronicle.bind(sim)
	muster.bind(sim)
	region_screen.bind(sim)
	set_lens(&"none")
	_petition = {}
	_petition_chip.visible = false
	_stele_chip.visible = false
	_battle_report = {}
	_battle_chip.visible = false
	_unread_report = 0
	_report_chip.visible = false
	refresh_ark_chip()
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
	_pause_pill.visible = SimClock.paused and not overlay_open()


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


## `act` is the timeline's act dictionary: { act, name, years, description }.
func _on_act_started(act: Dictionary) -> void:
	banner.show_act(int(act.get("act", 1)), String(act.get("description", "")))


## Great events (drought, salt, war, the Deluge) get the banner; the timeline's own notice
## already arrives as a toast.
func _on_event_started(event: Dictionary) -> void:
	if UIText.is_major_event(String(event.get("id", ""))):
		banner.show_event(event)


func _on_saved(slot: String) -> void:
	toasts.push(&"good", "Pressed into clay: %s." % UIText.slot_title(slot))


## The world scene reloads around a loaded campaign; the next HUD shows the notice.
func _on_loaded(slot: String) -> void:
	UISession.push_toast(&"good", "Loaded %s." % UIText.slot_title(slot))


func _on_save_failed(message: String) -> void:
	toasts.push(&"crisis", message)


# --- Screens -------------------------------------------------------------------------------

## True while the tablet or any screen covers the valley.
func overlay_open() -> bool:
	return modal.is_open() or not _open_screens.is_empty()


func top_screen() -> ScreenPanel:
	var top: ScreenPanel = null
	for screen: ScreenPanel in _open_screens:
		if top == null or screen.z_index >= top.z_index:
			top = screen
	return top


func _strategy_screen(id: StringName) -> ScreenPanel:
	match id:
		CourtPanel.DECREES:
			return decree_book
		CourtPanel.EDUBBA:
			return edubba
		CourtPanel.CHRONICLE:
			return chronicle
		CourtPanel.MUSTER:
			return muster
		CourtPanel.REGION:
			return region_screen
	return null


## Opens (or, when it is already on top, closes) one of the court screens: CourtPanel.DECREES,
## EDUBBA, CHRONICLE, MUSTER, REGION or MENU. The strategy screens replace one another (and
## put a battle stele aside); the system menu opens over anything but the stele.
func open_screen(id: StringName) -> void:
	if stele.is_open():
		return
	if id == CourtPanel.MENU:
		system_menu.toggle()
		return
	var screen := _strategy_screen(id)
	if screen == null or system_menu.is_open() or modal.is_open():
		return
	if battle_stele.is_open():
		var was_under := screen.is_open()
		battle_stele.close()
		if was_under:
			return
	if screen.is_open():
		screen.close()
		return
	for other: ScreenPanel in [decree_book, edubba, chronicle, muster, region_screen]:
		if other != screen and other.is_open():
			other.close()
	if screen == decree_book:
		decree_book.open_on()
	else:
		screen.open()


func _on_screen_opened(screen: ScreenPanel) -> void:
	_open_screens.erase(screen)
	_open_screens.append(screen)
	_on_overlay_changed()


func _on_screen_closed(screen: ScreenPanel) -> void:
	_open_screens.erase(screen)
	# Research can be cancelled without a signal: re-read what the chips show.
	events_strip.mark_dirty()
	court.refresh()
	_on_overlay_changed()


func _on_overlay_changed() -> void:
	tools.set_enabled(not overlay_open())
	hover.hide_card()
	_on_paused_changed(SimClock.paused)
	_stele_chip.visible = sim != null and sim.outcome != &"" and not stele.is_open()


## Esc. Returns true when something used it.
func handle_cancel() -> bool:
	if stele.is_open():
		return stele.handle_cancel()
	if system_menu.is_open():
		return system_menu.handle_cancel()
	if modal.is_open():
		if not modal.try_dismiss():
			# The tablet demands an answer; the archive stays reachable.
			system_menu.open()
		return true
	var top := top_screen()
	if top != null:
		return top.handle_cancel()
	if tools.tool != ToolController.INSPECT or inspector.is_open():
		tools.cancel()
		return true
	system_menu.open()
	return true


# --- Modals --------------------------------------------------------------------------------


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
	if petition.is_empty() or (sim != null and sim.outcome != &""):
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


func _on_day_advanced(day: int) -> void:
	if _petition_chip.visible:
		_refresh_petition_chip()
	if _battle_chip.visible and day - _battle_chip_day > CHIP_DAYS:
		_battle_chip.visible = false
	if _report_chip.visible and day - _report_chip_day > CHIP_DAYS:
		_dismiss_report_chip()
	_ark_dirty = true


## Shows the reminder chip while a petition waits unanswered and no tablet is open.
func _refresh_petition_chip() -> void:
	var pending := _pending_petition()
	if pending.is_empty():
		pending = _petition
	if pending.is_empty() or modal.is_open() or (sim != null and sim.outcome != &""):
		_petition_chip.visible = false
		return
	var text := "A petition waits at court: " + String(pending.get("title", ""))
	if pending.has("deadline_day") and sim != null:
		text += "%s%d days left" % [UIText.DOT, maxi(0, int(pending["deadline_day"]) - int(sim.day))]
	_petition_chip.text = text
	_petition_chip.visible = true


## Shows the end-of-campaign stele for an outcome id and engraves the reign into the King
## List (once: the archive ignores a reign it already holds).
func show_campaign_end(_outcome: StringName) -> void:
	if sim == null:
		return
	if modal.is_open():
		_modal_mode = MODAL_NONE
		modal.close(false)
	for screen: ScreenPanel in _open_screens.duplicate():
		if screen != stele:
			screen.close(false)
	_petition_chip.visible = false
	_battle_chip.visible = false
	_ark_chip.visible = false
	_dismiss_report_chip()
	var summary := ReignSummary.build(sim, KingList.peak_population(sim))
	var engraved: bool = KingList.add_entry(summary)
	stele.show_summary(summary, engraved)


func _on_stele_chip_pressed() -> void:
	if sim != null and sim.outcome != &"":
		show_campaign_end(sim.outcome)


func _on_stele_choice(id: StringName) -> void:
	stele.close(false)
	match id:
		SteleScreen.CHOICE_MENU:
			_go_to_menu(&"")
		SteleScreen.CHOICE_NEW_REIGN:
			_go_to_menu(&"new_reign")


## Leaves for the main menu (`entry`: the menu screen to open on arrival, &"" for none).
func _go_to_menu(entry: StringName) -> void:
	UISession.menu_entry = entry
	var tree := get_tree()
	if tree != null:
		tree.change_scene_to_file(UISession.MENU_SCENE)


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
		_:
			modal.close()


# --- War and the region --------------------------------------------------------------------

## Opens the stele of a battle (a report of sim.military.battle_fought / last_battle).
## `animate` = false shows it fully told.
func show_battle(report: Dictionary, animate: bool = true) -> void:
	if report.is_empty() or stele.is_open() or system_menu.is_open() or modal.is_open():
		return
	_battle_chip.visible = false
	battle_stele.show_report(report, animate)


## Opens the regional map on a homecoming report (0 = the latest).
func show_expedition_report(report_id: int = 0) -> void:
	if stele.is_open() or system_menu.is_open() or modal.is_open():
		return
	if not region_screen.is_open():
		open_screen(CourtPanel.REGION)
	if region_screen.is_open():
		region_screen.open_report(report_id)


func _on_battle_fought(report: Dictionary) -> void:
	var won := bool(report.get("won", false))
	banner.announce("The walls held" if won else "The city is plundered", StrategyText.battle_title(report), 5.0,
		StrategyText.battle_summary(report), &"gold" if won else &"crisis")
	_battle_report = report
	_battle_chip_day = int(sim.day) if sim != null else 0
	_battle_chip.text = "%s%sread the stele" % [String(report.get("name", "The battle")), UIText.DOT]
	_battle_chip.visible = sim != null and sim.outcome == &""


func _on_battle_chip_pressed() -> void:
	show_battle(_battle_report)


func _on_expedition_returned(report: Dictionary) -> void:
	_unread_report = int(report.get("id", 0))
	_report_chip_day = int(sim.day) if sim != null else 0
	_report_chip.text = "%s%sread the report" % [StrategyText.report_summary(report), UIText.DOT]
	_report_chip.visible = sim != null and sim.outcome == &""
	court.set_report_waiting(_report_chip.visible)


func _on_report_chip_pressed() -> void:
	show_expedition_report(_unread_report)


func _on_report_read(_report_id: int) -> void:
	_dismiss_report_chip()


func _dismiss_report_chip() -> void:
	_unread_report = 0
	_report_chip.visible = false
	court.set_report_waiting(false)


## The sim's own notice already names the raid; the banner makes sure it is not missed.
func _on_raid_foretold(raid: Dictionary) -> void:
	var key := court.key_text(CourtPanel.MUSTER)
	banner.announce("The star-readers warn", String(raid.get("name", "A raid")), 5.0,
		"A host will come against the city within %s. See to the Muster%s." % [UIText.span_text(int(raid.get("days_until", 0))), (" (%s)" % key) if key != "" else ""], &"crisis")


## A raid that was fought raises its own banner (battle_fought); one that turned back
## without a fight is announced here.
func _on_raid_resolved(raid: Dictionary) -> void:
	court.refresh()
	if bool(raid.get("deterred", false)):
		banner.announce("The host turned back", String(raid.get("name", "The raid")), 4.0, "They counted the spears on your walls and went home.", &"gold")


## Contracts the player seals, renews or breaks are announced by the sim; one sealed by the
## story (a petition's outcome) is not, so it gets its notice here.
func _on_contract_changed(city_id: StringName, kind: StringName) -> void:
	if _region == null or sim == null:
		return
	for rec: Dictionary in _region.active_contracts(sim):
		if String(rec.get("city", "")) == String(city_id) and String(rec.get("kind", "")) == String(kind) \
				and String(rec.get("source", "")) == "story" and int(rec.get("day_signed", -1)) == int(sim.day):
			toasts.push(&"good", "%s sealed with %s." % [String(rec.get("name", "A contract")), String(_region.city(city_id).get("name", String(city_id).capitalize()))])


func _on_disfavor_changed(active: bool) -> void:
	if active and _region != null and sim != null:
		banner.announce("An oath is broken", "Utu's Disfavor", 5.0,
			"The Sun Judge turns his face from the city's scales for %s." % UIText.span_text(int(_region.disfavor_days_left(sim))), &"crisis")


# --- The Great Barge -----------------------------------------------------------------------

func _on_ark_event(_arg: Variant = null) -> void:
	_ark_dirty = true


func _process(_delta: float) -> void:
	if _ark_dirty:
		refresh_ark_chip()


## Rewrites the Great Barge chip from sim.ark_status() (hidden until the hull is unlocked
## and once the reign is over).
func refresh_ark_chip() -> void:
	_ark_dirty = false
	_ark_building = 0
	if sim == null or not sim.has_method(&"ark_status") or sim.outcome != &"":
		_ark_chip.visible = false
		return
	var status: Dictionary = sim.ark_status()
	_ark_building = int(status.get("building_id", 0))
	var site := ""
	if _ark_building != 0 and sim.has_method(&"building_report"):
		site = String(sim.building_report(_ark_building).get("status", ""))
	var names: Array = []
	var balance: Variant = sim.get("balance")
	if balance is Dictionary:
		names = (balance as Dictionary).get("ark", {}).get("stage_names", [])
	var chip := EconomyText.ark_chip(status, names, site)
	_ark_chip.visible = bool(chip["visible"])
	_ark_chip.text = String(chip["text"])
	_ark_bar.value = float(chip["progress"])
	_ark_bar.visible = _ark_building != 0 and not bool(status.get("built", false))
	var color := UITheme.SALT
	match String(chip["tone"]):
		"gold":
			color = UITheme.GOLD_BRIGHT
		"good":
			color = UITheme.GOOD
		"warning":
			color = UITheme.WARNING
		"crisis":
			color = UITheme.CRISIS
	_ark_chip.add_theme_color_override(&"font_color", color)


func _on_ark_chip_pressed() -> void:
	if sim == null or overlay_open():
		return
	if _ark_building != 0 and sim.building(_ark_building) != null:
		inspect_building(_ark_building)
		var hull = sim.building(_ark_building)
		if world != null and world.get("camera_rig") != null and hull != null:
			var rect: Rect2i = hull.rect(hull.definition())
			var centre := Vector2(rect.position) + Vector2(rect.size) * 0.5
			world.camera_rig.focus_on(Vector3(centre.x, float(sim.grid.elevation_at(hull.x, hull.y)) * 0.5, centre.y))
	else:
		tools.set_tool(ToolController.BUILD, &"great_barge")


# --- Keyboard ------------------------------------------------------------------------------

func _unhandled_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo:
		return
	if event.is_action_pressed(&"tool_cancel"):
		handle_cancel()
		get_viewport().set_input_as_handled()
		return
	var screen_key := court.key_screen(event)
	if screen_key != &"":
		open_screen(screen_key)
		get_viewport().set_input_as_handled()
		return
	if overlay_open():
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
	elif event.is_action_pressed(&"lens_hydrology"):
		toggle_lens(&"hydrology")
	elif event.is_action_pressed(&"lens_elevation"):
		toggle_lens(&"elevation")
	else:
		used = dock.handle_key(event)
	if used:
		get_viewport().set_input_as_handled()
