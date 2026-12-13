extends PanelContainer
## The court keys in the bottom-right corner, two rows of three: Book of Royal Decrees,
## Edubba, Clay Chronicle / the Muster, the Region, the system menu. The decree key glows
## while a decree may be carved (`sim.decrees.can_enact(sim)`), the Edubba key while Insight
## gathers with no tablet chosen, the Muster key while a raid is foretold
## (`sim.region.foretold_raids(sim)`) and the Region key while a homecoming report waits
## unread (`set_report_waiting()`, driven by game_ui.gd).

const UITheme := preload("res://scripts/ui/ui_theme.gd")
const UIText := preload("res://scripts/ui/ui_text.gd")
const UIUtil := preload("res://scripts/ui/ui_util.gd")
const UIKit := preload("res://scripts/ui/ui_kit.gd")
const Icon := preload("res://scripts/ui/icon.gd")
const EventsStrip := preload("res://scripts/ui/events_strip.gd")

const DECREES := &"decrees"
const EDUBBA := &"edubba"
const CHRONICLE := &"chronicle"
const MUSTER := &"muster"
const REGION := &"region"
const MENU := &"menu"
const COLUMNS := 3

## id, icon, action, default key, title, body
const KEYS: Array[Dictionary] = [
	{"id": DECREES, "icon": &"decree", "action": &"screen_decrees", "key": KEY_F1, "title": "Book of Royal Decrees",
		"body": "The Me Laws: permanent forks in how the city is ruled. One may be carved every two or three years."},
	{"id": EDUBBA, "icon": &"edubba", "action": &"screen_edubba", "key": KEY_F2, "title": "Edubba Teachings",
		"body": "Four schools of cuneiform learning. Choose the tablet the scribes study with the city's Insight."},
	{"id": CHRONICLE, "icon": &"chronicle", "action": &"screen_chronicle", "key": KEY_F3, "title": "Clay Chronicle",
		"body": "Every law carved, omen read and petition judged, pressed into clay in the order it happened."},
	{"id": MUSTER, "icon": &"muster", "action": &"screen_muster", "key": KEY_F4, "title": "The Muster",
		"body": "Raise, drill and disband the city's soldiers, see what the walls can hold and read the steles of past battles."},
	{"id": REGION, "icon": &"region", "action": &"screen_region", "key": KEY_F6, "title": "The Region",
		"body": "The clay map of the land between the rivers: rival cities and their Clay Contracts, trade voyages, the cedar road and envoys."},
	{"id": MENU, "icon": &"menu", "action": &"screen_menu", "key": KEY_F10, "title": "Royal Archive",
		"body": "Save, load, return to the main menu or quit. Esc opens it too when nothing else is selected."},
]

signal screen_requested(id: StringName)

var sim
var hover

var _buttons: Dictionary = {}     ## id -> Button
var _glows: Dictionary = {}       ## id -> Control (attention outline)
var _attention: Dictionary = {}   ## id -> bool
var _bound_keys: Dictionary = {}  ## action -> Key
var _decrees: Object
var _techs: Object
var _region: Object
var _army: Object
var _report_waiting := false
var _time := 0.0


func setup(p_hover) -> void:
	hover = p_hover
	mouse_filter = Control.MOUSE_FILTER_STOP
	add_theme_stylebox_override(&"panel", UITheme.panel_style(6.0, 5.0))
	var column := UIKit.vbox(2)
	add_child(column)
	var caption := UITheme.label("COURT", 9, UITheme.TEXT_DIM, UITheme.caption())
	caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(caption)
	var grid := GridContainer.new()
	grid.columns = COLUMNS
	grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	grid.add_theme_constant_override(&"h_separation", 3)
	grid.add_theme_constant_override(&"v_separation", 3)
	column.add_child(grid)
	for entry in KEYS:
		_bound_keys[entry["action"]] = UIUtil.ensure_key_action(entry["action"], entry["key"])
		grid.add_child(_key_button(entry))
	set_process(false)


func bind(new_sim) -> void:
	UIUtil.swap_signals(sim, new_sim, {&"day_advanced": _on_changed, &"campaign_ended": _on_changed})
	var new_decrees: Object = new_sim.decrees if new_sim != null and new_sim.get("decrees") != null else null
	UIUtil.swap_signals(_decrees, new_decrees, {&"decree_available": _on_changed, &"decree_enacted": _on_changed_2})
	var new_techs: Object = new_sim.techs if new_sim != null and new_sim.get("techs") != null else null
	UIUtil.swap_signals(_techs, new_techs, {&"research_started": _on_changed, &"tech_researched": _on_changed})
	var new_region: Object = new_sim.region if new_sim != null and new_sim.get("region") != null else null
	UIUtil.swap_signals(_region, new_region, {&"raid_foretold": _on_changed, &"raid_resolved": _on_changed})
	sim = new_sim
	_decrees = new_decrees
	_techs = new_techs
	_region = new_region
	_army = new_sim.military if new_sim != null and new_sim.get("military") != null else null
	_report_waiting = false
	refresh()


## A homecoming report waits unread (the Region key glows until it is opened).
func set_report_waiting(waiting: bool) -> void:
	if _report_waiting != waiting:
		_report_waiting = waiting
		refresh()


func _on_changed(_arg: Variant = null) -> void:
	refresh()


func _on_changed_2(_a: Variant = null, _b: Variant = null) -> void:
	refresh()


## Handles the screen hotkeys. Returns the screen id asked for, &"" when the event is not one.
func key_screen(event: InputEvent) -> StringName:
	for entry in KEYS:
		if event.is_action_pressed(entry["action"]):
			return entry["id"]
	return &""


func key_text(id: StringName) -> String:
	for entry in KEYS:
		if entry["id"] == id:
			return UIText.key_label(_bound_keys.get(entry["action"], KEY_NONE))
	return ""


func has_attention(id: StringName) -> bool:
	return _attention.get(id, false)


func refresh() -> void:
	var decree_ready := false
	var edubba_idle := false
	var raid_foretold := false
	if sim != null and sim.outcome == &"":
		if _decrees != null:
			decree_ready = _decrees.can_enact(sim)
		if _techs != null:
			var research := EventsStrip.research_entry(sim, _techs)
			edubba_idle = not research.is_empty() and String(research.get("id", "")) == ""
		if _region != null:
			raid_foretold = not _region.foretold_raids(sim).is_empty()
	_set_attention(DECREES, decree_ready)
	_set_attention(EDUBBA, edubba_idle)
	_set_attention(MUSTER, raid_foretold)
	_set_attention(REGION, _report_waiting)
	set_process(decree_ready or edubba_idle or raid_foretold or _report_waiting)
	if hover != null:
		hover.refresh()


func _set_attention(id: StringName, value: bool) -> void:
	_attention[id] = value
	(_glows[id] as Control).visible = value


func _process(delta: float) -> void:
	_time += delta
	for id: StringName in _glows:
		if _attention.get(id, false):
			(_glows[id] as Control).queue_redraw()


func _key_button(entry: Dictionary) -> Button:
	var id: StringName = entry["id"]
	var button := Button.new()
	button.name = String(id).capitalize()
	button.theme_type_variation = &"DockButton"
	button.focus_mode = Control.FOCUS_NONE
	button.custom_minimum_size = Vector2(44, 44)
	var icon := Icon.new(entry["icon"], 28)
	icon.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	icon.offset_left = 7
	icon.offset_top = 4
	icon.offset_right = -7
	icon.offset_bottom = -10
	button.add_child(icon)
	var key := UIText.key_label(_bound_keys.get(entry["action"], KEY_NONE))
	if key != "":
		var key_label := UITheme.label(key, 9, UITheme.TEXT_DIM, UITheme.body(700))
		key_label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		key_label.offset_right = -4
		key_label.offset_bottom = -1
		key_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		key_label.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
		button.add_child(key_label)
	var glow := Control.new()
	glow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	glow.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	glow.visible = false
	glow.draw.connect(_draw_glow.bind(glow, id))
	button.add_child(glow)
	_glows[id] = glow
	_attention[id] = false
	button.pressed.connect(func() -> void: screen_requested.emit(id))
	if hover != null:
		hover.attach(button, _card.bind(entry), SIDE_TOP, 28.0)
	_buttons[id] = button
	return button


## Opens a key's hover card without the mouse (demo scene).
func show_card_for(id: StringName) -> void:
	for entry in KEYS:
		if entry["id"] == id and hover != null and _buttons.has(id):
			hover.show_for(_buttons[id], _card.bind(entry), SIDE_TOP, 28.0)


## Pulsing outline and a seal dot in the corner: something here wants the ruler's eye.
func _draw_glow(glow: Control, id: StringName) -> void:
	var pulse := 0.55 + 0.45 * sin(_time * 3.2)
	var color := UITheme.GOLD_BRIGHT
	match id:
		DECREES, REGION:
			color = UITheme.LAPIS_PALE
		MUSTER:
			color = UITheme.CRISIS.lightened(0.15)
	var rect := Rect2(Vector2.ZERO, glow.size)
	glow.draw_rect(rect.grow(-0.5), Color(color, 0.35 + 0.65 * pulse), false, 2.0)
	glow.draw_rect(rect.grow(1.5), Color(color, 0.25 * pulse), false, 2.0)
	glow.draw_circle(Vector2(glow.size.x - 6.0, 6.0), 4.0, color if id == MUSTER else UITheme.GOLD_BRIGHT, true, -1.0, true)
	glow.draw_circle(Vector2(glow.size.x - 6.0, 6.0), 4.0, UITheme.BASALT, false, 1.0, true)


func _card(entry: Dictionary) -> Dictionary:
	var id: StringName = entry["id"]
	var notes := PackedStringArray()
	var rows: Array = []
	if sim != null:
		match id:
			DECREES:
				if _decrees != null:
					if _attention.get(id, false):
						rows.append({"icon": &"seal", "text": "The clay is wet: a decree may be carved today.", "color": UITheme.GOLD_BRIGHT})
					else:
						var wait: int = _decrees.days_until_next(sim)
						if wait > 0:
							rows.append({"text": "Next decree in", "value": UIText.span_text(wait), "color": UITheme.TEXT_DIM})
					rows.append({"text": "Laws carved", "value": "%d of %d" % [_decrees.enacted.size(), _decrees.all_dilemmas().size()], "color": UITheme.TEXT_DIM})
			EDUBBA:
				if _techs != null:
					if _techs.current != &"":
						var def: Dictionary = _techs.tech(_techs.current)
						rows.append({"icon": &"insight", "text": String(def.get("name", "")), "value": "%d%%" % int(float(_techs.progress(_techs.current)) * 100.0), "color": UITheme.LAPIS_PALE})
					elif _attention.get(id, false):
						rows.append({"icon": &"insight", "text": "No tablet chosen: Insight is gathering unused.", "color": UITheme.WARNING})
					rows.append({"text": "Teachings inscribed", "value": "%d of %d" % [_techs.researched.size(), _techs.all_techs().size()], "color": UITheme.TEXT_DIM})
			CHRONICLE:
				rows.append({"text": "Lines in the clay", "value": str(sim.chronicle.size()), "color": UITheme.TEXT_DIM})
			MUSTER:
				if _region != null:
					for raid: Dictionary in _region.foretold_raids(sim):
						rows.append({"icon": &"battle", "text": "%s within %s" % [String(raid.get("name", "A raid")), UIText.span_text(int(raid.get("days_until", 0)))], "color": UITheme.CRISIS})
				if _army != null:
					rows.append({"text": "Under arms", "value": "%d of %d" % [int(_army.soldiers_total()), int(_army.max_soldiers(sim))], "color": UITheme.TEXT_DIM})
					rows.append({"text": "Defence of the city", "value": str(int(roundf(float(_army.defense_strength(sim))))), "color": UITheme.TEXT_DIM})
			REGION:
				if _region != null:
					if _report_waiting:
						rows.append({"icon": &"expedition", "text": "A journey is home: its report waits unread.", "color": UITheme.LAPIS_PALE})
					var disfavor := int(_region.disfavor_days_left(sim))
					if disfavor > 0:
						rows.append({"icon": &"warning", "text": "Utu's Disfavor", "value": UIText.span_text(disfavor), "color": UITheme.CRISIS})
					rows.append({"text": "Journeys on the road", "value": str(_region.active_expeditions(sim).size()), "color": UITheme.TEXT_DIM})
					rows.append({"text": "Clay Contracts in force", "value": str(_region.active_contracts(sim).size()), "color": UITheme.TEXT_DIM})
	var key := UIText.key_label(_bound_keys.get(entry["action"], KEY_NONE))
	var footer := ("Hotkey: " + key) if key != "" else ""
	if id == MENU and footer != "":
		footer += " or Esc"
	return {"title": String(entry["title"]), "tag": "Court", "body": String(entry["body"]), "rows": rows, "notes": notes, "footer": footer}
