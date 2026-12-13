extends "res://scripts/ui/screen_panel.gd"
## The Region: the clay map of the land between the rivers (region_map.gd) beside a side
## panel that follows the selection:
##   overview  - the land today: Utu's Disfavor, foretold raids, every city and road, the
##               journeys under way and the last homecomings;
##   city      - diplomacy (diplomacy_panel.gd);
##   dispatch  - a voyage, caravan, expedition, offering or envoy (dispatch_panel.gd);
##   report    - one homecoming report.
##
## Reads sim.region / sim.military through their public methods and refreshes when either
## signals a change. Esc first backs out of a "break the tablet?" question, then closes.

const UIText := preload("res://scripts/ui/ui_text.gd")
const UIUtil := preload("res://scripts/ui/ui_util.gd")
const Icon := preload("res://scripts/ui/icon.gd")
const StrategyText := preload("res://scripts/ui/strategy_text.gd")
const RegionMap := preload("res://scripts/ui/region_map.gd")
const DiplomacyPanel := preload("res://scripts/ui/diplomacy_panel.gd")
const DispatchPanel := preload("res://scripts/ui/dispatch_panel.gd")

const MODE_OVERVIEW := &"overview"
const MODE_CITY := &"city"
const MODE_DISPATCH := &"dispatch"
const MODE_REPORT := &"report"

const SIDE_WIDTH := 724.0
const MAP_SIZE := Vector2(700, 690)
const DEST_ICONS := {"dilmun": &"copper", "elam": &"tin", "cedar_forest": &"cedar", "nippur_ekur": &"devotion"}

## The player asked for the Muster from a raid warning.
signal muster_requested
## A homecoming report was opened (its expedition id): the HUD can drop its "unread" mark.
signal report_read(report_id: int)

var sim
var mode: StringName = MODE_OVERVIEW
var city_id := ""
var destination_id := ""
var report_id := 0

var map: RegionMap
var diplomacy: DiplomacyPanel
var dispatch: DispatchPanel

var _region: Object
var _army: Object
var _back: Button
var _crumb: Label
var _scroll: ScrollContainer
var _overview: VBoxContainer
var _report: VBoxContainer
var _dirty := false


func _init() -> void:
	super()
	var body_root := build_frame(&"ScreenPanel", Vector2(MAP_SIZE.x + SIDE_WIDTH + 14.0, 0), "Kalam: the land between the rivers", "The Region")
	var body := UIKit.hbox(14)
	body_root.add_child(body)

	map = RegionMap.new()
	map.custom_minimum_size = MAP_SIZE
	map.city_selected.connect(select_city)
	map.destination_selected.connect(select_destination)
	map.home_selected.connect(show_overview)
	body.add_child(map)

	var side := UIKit.vbox(8)
	side.custom_minimum_size = Vector2(SIDE_WIDTH, MAP_SIZE.y)
	body.add_child(side)

	var nav := UIKit.hbox(10)
	nav.custom_minimum_size = Vector2(0, 28)
	_back = UIKit.button("", &"", _on_back)
	_back.name = "Back"
	_back.focus_mode = Control.FOCUS_NONE
	nav.add_child(_back)
	_crumb = UIKit.caption("", UITheme.TEXT_DIM, UITheme.FONT_SMALL)
	_crumb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nav.add_child(_crumb)
	side.add_child(nav)
	side.add_child(UITheme.h_rule(UITheme.GOLD_DIM))

	var stack := UIKit.vbox(8)
	_scroll = UIKit.scroll(stack)
	side.add_child(_scroll)
	_overview = UIKit.vbox(8)
	stack.add_child(_overview)
	diplomacy = DiplomacyPanel.new()
	diplomacy.envoy_requested.connect(open_envoy)
	stack.add_child(diplomacy)
	dispatch = DispatchPanel.new()
	dispatch.report_requested.connect(open_report)
	stack.add_child(dispatch)
	_report = UIKit.vbox(8)
	stack.add_child(_report)
	set_process(false)


func bind(new_sim) -> void:
	var new_region: Object = new_sim.region if new_sim != null and new_sim.get("region") != null else null
	var new_army: Object = new_sim.military if new_sim != null and new_sim.get("military") != null else null
	UIUtil.swap_signals(_region, new_region, {
		&"relation_changed": _on_one, &"contract_changed": _on_two, &"expedition_departed": _on_one,
		&"expedition_returned": _on_one, &"stance_changed": _on_two, &"disfavor_changed": _on_one,
		&"raid_foretold": _on_one, &"raid_resolved": _on_one,
	})
	UIUtil.swap_signals(_army, new_army, {&"roster_changed": mark_dirty})
	UIUtil.swap_signals(sim, new_sim, {&"resources_changed": mark_dirty})
	sim = new_sim
	_region = new_region
	_army = new_army
	map.bind(new_sim)
	diplomacy.bind(new_sim)
	dispatch.bind(new_sim)
	mode = MODE_OVERVIEW
	city_id = ""
	destination_id = ""
	report_id = 0
	if is_open():
		close()


func mark_dirty() -> void:
	if is_open():
		_dirty = true
		set_process(true)


func _on_one(_a: Variant) -> void:
	mark_dirty()


func _on_two(_a: Variant, _b: Variant) -> void:
	mark_dirty()


func _process(_delta: float) -> void:
	set_process(false)
	if _dirty and is_open():
		refresh()


func _on_open() -> void:
	refresh()


func handle_cancel() -> bool:
	if mode == MODE_CITY and diplomacy.confirming != "":
		diplomacy.cancel_break()
		return true
	return super()


# --- Navigation ----------------------------------------------------------------------------

func show_overview() -> void:
	mode = MODE_OVERVIEW
	city_id = ""
	destination_id = ""
	_enter()


func select_city(id: String) -> void:
	if _region == null or _region.city(StringName(id)).is_empty():
		return
	mode = MODE_CITY
	city_id = id
	destination_id = ""
	diplomacy.show_city(id)
	_enter()


## A trade road, the cedar forest or the Ekur.
func select_destination(id: String) -> void:
	if _region == null or _region.destination(sim, StringName(id)).is_empty():
		return
	mode = MODE_DISPATCH
	destination_id = id
	city_id = ""
	dispatch.show_destination(id)
	_enter()


## The envoy to a city (its destination has the city's id); "back" returns to that city.
func open_envoy(id: String) -> void:
	if _region == null or _region.destination(sim, StringName(id)).is_empty():
		return
	mode = MODE_DISPATCH
	destination_id = id
	city_id = id
	dispatch.show_destination(id)
	_enter()


## Shows a homecoming report (0 = the latest). False when there is none.
func open_report(id: int = 0) -> bool:
	var report := _find_report(id)
	if report.is_empty():
		return false
	mode = MODE_REPORT
	report_id = int(report.get("id", 0))
	_enter()
	report_read.emit(report_id)
	return true


func _find_report(id: int) -> Dictionary:
	if _region == null:
		return {}
	var reports: Array = _region.recent_reports()
	if id <= 0:
		return reports[-1] if not reports.is_empty() else {}
	for report: Dictionary in reports:
		if int(report.get("id", 0)) == id:
			return report
	return {}


func _on_back() -> void:
	if mode == MODE_DISPATCH and city_id != "":
		select_city(city_id)
	elif mode == MODE_REPORT and destination_id != "":
		select_destination(destination_id)
	else:
		show_overview()


func _enter() -> void:
	_scroll.scroll_vertical = 0
	refresh()


# --- Refresh -------------------------------------------------------------------------------

func refresh() -> void:
	_dirty = false
	if sim == null or _region == null:
		return
	_overview.visible = mode == MODE_OVERVIEW
	diplomacy.visible = mode == MODE_CITY
	dispatch.visible = mode == MODE_DISPATCH
	_report.visible = mode == MODE_REPORT
	_back.visible = mode != MODE_OVERVIEW
	match mode:
		MODE_CITY:
			map.set_selection(RegionMap.KIND_CITY, city_id)
			_back.text = "< The whole land"
			_crumb.text = "Diplomacy"
			diplomacy.refresh()
		MODE_DISPATCH:
			if city_id != "":
				map.set_selection(RegionMap.KIND_CITY, city_id)
				_back.text = "< %s" % String(_region.city(StringName(city_id)).get("name", "Back"))
				_crumb.text = "Envoy"
			else:
				map.set_selection(RegionMap.KIND_DESTINATION, destination_id)
				_back.text = "< The whole land"
				_crumb.text = "Dispatch"
			dispatch.refresh()
		MODE_REPORT:
			_back.text = "< Back"
			_crumb.text = "Homecoming"
			_fill_report()
		_:
			map.set_selection(RegionMap.KIND_HOME, "")
			_crumb.text = "The land today%s%s" % [UIText.DOT, UIText.date_text(int(sim.day))]
			_fill_overview()
	map.refresh()


func _block(title: String, icon_id: StringName) -> VBoxContainer:
	var holder := PanelContainer.new()
	holder.theme_type_variation = &"InsetPanel"
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var box := UIKit.vbox(5)
	holder.add_child(box)
	var head := UIKit.hbox(6)
	head.add_child(Icon.new(icon_id, 16))
	head.add_child(UIKit.caption(title, UITheme.GOLD, UITheme.FONT_TINY + 1))
	box.add_child(head)
	box.set_meta(&"panel", holder)
	return box


## A wide clickable row: returns [button, row box to fill].
func _row_button(handler: Callable, height: float = 46.0) -> Array:
	var key := Button.new()
	key.focus_mode = Control.FOCUS_NONE
	key.custom_minimum_size = Vector2(0, height)
	key.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	key.clip_contents = true
	key.pressed.connect(handler)
	var margin := MarginContainer.new()
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override(&"margin_left", 8)
	margin.add_theme_constant_override(&"margin_right", 8)
	var row := UIKit.hbox(8)
	margin.add_child(row)
	key.add_child(margin)
	return [key, row]


func _fill_overview() -> void:
	UIKit.clear(_overview)
	var raids: Array = _region.foretold_raids(sim)
	var disfavor := int(_region.disfavor_days_left(sim))
	if disfavor > 0 or not raids.is_empty():
		var alarm := _block("Before the throne", &"warning")
		if disfavor > 0:
			alarm.add_child(UIKit.wrapped("Utu's Disfavor: an oath sworn before the Sun Judge was broken. Trade returns suffer and no Ensi will seal a new tablet for %s more." % UIText.span_text(disfavor), UITheme.FONT_SMALL + 1, UITheme.CRISIS, UITheme.body(600)))
		for raid: Dictionary in raids:
			var row := UIKit.hbox(8)
			row.add_child(Icon.new(&"battle", 16, UITheme.CRISIS))
			row.add_child(UIKit.wrapped("%s will come against the city within %s." % [String(raid.get("name", "A host")), UIText.span_text(int(raid.get("days_until", 0)))], UITheme.FONT_SMALL + 1, UITheme.CRISIS, UITheme.body(600)))
			var see := UIKit.button("The Muster", &"", _on_muster)
			see.focus_mode = Control.FOCUS_NONE
			see.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			row.add_child(see)
			alarm.add_child(row)
		_overview.add_child(alarm.get_meta(&"panel"))

	var raid_cities := {}
	for raid: Dictionary in raids:
		raid_cities[String(raid.get("city", ""))] = true
	var cities := _block("The cities of the plain", &"diplomacy")
	var grid := GridContainer.new()
	grid.columns = 2
	grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	grid.add_theme_constant_override(&"h_separation", 6)
	grid.add_theme_constant_override(&"v_separation", 6)
	for city: Dictionary in _region.all_cities():
		grid.add_child(_city_row(city, raid_cities.has(String(city.get("id", "")))))
	cities.add_child(grid)
	_overview.add_child(cities.get_meta(&"panel"))

	var roads := _block("Roads and sea-lanes", &"expedition")
	var slots: Dictionary = _region.expedition_slots(sim)
	var slot_parts := PackedStringArray()
	for route: String in ["water", "land", "envoy"]:
		if slots.has(route):
			slot_parts.append(StrategyText.slot_text(route, slots[route]))
	roads.add_child(UITheme.label(UIText.DOT.join(slot_parts), UITheme.FONT_SMALL, UITheme.TEXT_DIM))
	var road_grid := GridContainer.new()
	road_grid.columns = 2
	road_grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	road_grid.add_theme_constant_override(&"h_separation", 6)
	road_grid.add_theme_constant_override(&"v_separation", 6)
	var city_ids := {}
	for city: Dictionary in _region.all_cities():
		city_ids[String(city.get("id", ""))] = true
	for dest: Dictionary in _region.all_destinations(sim):
		if not city_ids.has(String(dest.get("id", ""))):
			road_grid.add_child(_destination_row(dest))
	roads.add_child(road_grid)
	_overview.add_child(roads.get_meta(&"panel"))

	var journeys := dispatch.journeys_block("", 4)
	if journeys != null:
		_overview.add_child(journeys)
	else:
		_overview.add_child(UIKit.wrapped("No barge, caravan or envoy of yours is on the road. Click a road, the cedar forest or a city on the map to send one.", UITheme.FONT_SMALL + 1, UITheme.TEXT_FAINT, UITheme.body_italic()))


func _city_row(city: Dictionary, raid: bool) -> Control:
	var id := String(city.get("id", ""))
	var made := _row_button(select_city.bind(id))
	var key: Button = made[0]
	key.name = "City_" + id
	var row: HBoxContainer = made[1]
	var stance := String(city.get("stance", "neutral"))
	var color := StrategyText.stance_color(stance)
	var swatch := ColorRect.new()
	swatch.color = color
	swatch.mouse_filter = Control.MOUSE_FILTER_IGNORE
	swatch.custom_minimum_size = Vector2(4, 30)
	swatch.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(swatch)
	var words := UIKit.vbox(0)
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	words.alignment = BoxContainer.ALIGNMENT_CENTER
	words.add_child(UITheme.label(String(city.get("name", id)), UITheme.FONT_BODY, UITheme.SALT, UITheme.display(700)))
	var detail := UITheme.label("%s %s%s%s" % [String(city.get("stance_name", "")), StrategyText.signed(float(city.get("relation", 0.0))), UIText.DOT, String(city.get("ensi", ""))], UITheme.FONT_SMALL, color)
	detail.clip_text = true
	detail.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	words.add_child(detail)
	row.add_child(words)
	if raid:
		row.add_child(_mark(&"battle", UITheme.CRISIS))
	if bool(city.get("holds_weir", false)):
		row.add_child(_mark(&"weir", UITheme.WARNING))
	var seals: Array = city.get("contracts", [])
	for i in mini(seals.size(), 3):
		row.add_child(_mark(&"seal", UITheme.GOLD_BRIGHT))
	return key


func _mark(icon_id: StringName, color: Color) -> Control:
	var icon := Icon.new(icon_id, 18, color)
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return icon


func _destination_row(dest: Dictionary) -> Control:
	var id := String(dest.get("id", ""))
	var open := bool(dest.get("available", false))
	var made := _row_button(select_destination.bind(id))
	var key: Button = made[0]
	key.name = "Road_" + id
	var row: HBoxContainer = made[1]
	row.add_child(_mark(DEST_ICONS.get(id, &"expedition"), UITheme.GOLD_BRIGHT if open else UITheme.TEXT_FAINT))
	var words := UIKit.vbox(0)
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	words.alignment = BoxContainer.ALIGNMENT_CENTER
	words.add_child(UITheme.label(String(dest.get("name", id)), UITheme.FONT_BODY, UITheme.SALT if open else UITheme.TEXT_DIM, UITheme.display(700)))
	var detail_text := "%s%s%s" % [String(dest.get("title", "")), UIText.DOT, UIText.span_text(int(dest.get("days", 0)))]
	var detail := UITheme.label(detail_text if open else String(dest.get("unavailable_reason", "")), UITheme.FONT_SMALL, UITheme.TEXT_DIM if open else UITheme.WARNING)
	detail.clip_text = true
	detail.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	words.add_child(detail)
	row.add_child(words)
	if not open:
		row.add_child(_mark(&"lock", UITheme.TEXT_FAINT))
		key.tooltip_text = String(dest.get("unavailable_reason", ""))
	return key


func _fill_report() -> void:
	UIKit.clear(_report)
	var report := _find_report(report_id)
	if report.is_empty():
		_report.add_child(UIKit.wrapped("That tablet has crumbled: the scribes keep only the last homecomings.", UITheme.FONT_BODY, UITheme.TEXT_DIM))
		return
	var good := bool(report.get("success", true))
	_report.add_child(UITheme.label(String(report.get("name", "Homecoming")), UITheme.FONT_TITLE - 2, UITheme.SALT, UITheme.display(700)))
	_report.add_child(UITheme.label("Home on %s%s%s" % [UIText.date_text(int(report.get("day", 0))), UIText.DOT, "the journey prospered" if good else "the journey went ill"], UITheme.FONT_SMALL, UITheme.GOLD if good else UITheme.WARNING))
	_report.add_child(UIKit.diamond_rule())
	_report.add_child(UIKit.wrapped(String(report.get("text", "")), UITheme.FONT_BODY + 1, UITheme.SALT, UITheme.body_italic()))

	var events: Array = report.get("events", [])
	if not events.is_empty():
		var told := _block("What befell them", &"chronicle")
		for line: Variant in events:
			if String(line) != "":
				told.add_child(UIKit.wrapped(String(line), UITheme.FONT_SMALL + 1, UITheme.TEXT_DIM))
		_report.add_child(told.get_meta(&"panel"))

	var tally := _block("The tally", &"granary")
	var gained := StrategyText.goods(report.get("gained", {}))
	if gained != "":
		tally.add_child(_fact("Brought home", gained, UITheme.GOOD))
	var lost := StrategyText.goods(report.get("lost", {}))
	if lost != "":
		tally.add_child(_fact("Lost on the way", lost, UITheme.WARNING))
	var effects: Dictionary = report.get("effects", {})
	if roundf(float(effects.get("devotion", 0.0))) != 0.0:
		tally.add_child(_fact("Devotion", StrategyText.signed(float(effects["devotion"])), UITheme.LAPIS_PALE))
	var relations: Dictionary = effects.get("relations", {})
	for id: Variant in relations:
		if roundf(float(relations[id])) != 0.0:
			var city: Dictionary = _region.city(StringName(String(id)))
			tally.add_child(_fact("Relations with %s" % String(city.get("name", String(id).capitalize())), StrategyText.signed(float(relations[id])), UITheme.GOOD if float(relations[id]) > 0.0 else UITheme.WARNING))
	if int(effects.get("me_tablets", 0)) > 0:
		tally.add_child(_fact("From the Ekur", "a Sacred Me tablet", UITheme.GOLD_BRIGHT))
	var escort: Dictionary = report.get("escort", {})
	var back := StrategyText.units_text(escort.get("returned", {}))
	if back != "":
		tally.add_child(_fact("Escort home", back))
	var hurt := StrategyText.report_escort_line(report)
	if hurt != "":
		tally.add_child(_fact("Of the escort", hurt, UITheme.WARNING))
	if tally.get_child_count() <= 1:
		tally.add_child(_fact("Nothing", "to show for the journey", UITheme.TEXT_DIM))
	_report.add_child(tally.get_meta(&"panel"))

	var again_id := String(report.get("destination", ""))
	if again_id != "" and not _region.destination(sim, StringName(again_id)).is_empty():
		var keys := UIKit.hbox(8)
		keys.add_child(UIKit.spacer())
		var again := UIKit.button("Send another", &"LapisButton", _on_send_again.bind(again_id))
		again.focus_mode = Control.FOCUS_NONE
		keys.add_child(again)
		_report.add_child(keys)


func _fact(caption: String, value: String, value_color: Color = UITheme.SALT) -> Control:
	var row := UIKit.hbox(8)
	var label := UITheme.label(caption, UITheme.FONT_SMALL + 1, UITheme.TEXT_DIM)
	label.custom_minimum_size = Vector2(170, 0)
	row.add_child(label)
	row.add_child(UIKit.wrapped(value, UITheme.FONT_SMALL + 1, value_color, UITheme.body(600)))
	return row


func _on_send_again(id: String) -> void:
	if not _region.city(StringName(id)).is_empty():
		open_envoy(id)
	else:
		select_destination(id)


func _on_muster() -> void:
	muster_requested.emit()
