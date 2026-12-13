extends HFlowContainer
## Omens & events strip under the top bar: one pill per active world event
## (`sim.timeline.active_events()`, with the time it has left), one per omen the star-readers
## can see (`sim.timeline.forecast(sim)`), one per raid they have announced
## (`sim.region.foretold_raids(sim)`), one while Utu's Disfavor lasts, and a chip for the
## tablet being studied in the Edubba. Every pill has a hover card; the research chip opens
## the tech tree, a raid chip the Muster and the Disfavor chip the regional map.

const UITheme := preload("res://scripts/ui/ui_theme.gd")
const UIText := preload("res://scripts/ui/ui_text.gd")
const UIUtil := preload("res://scripts/ui/ui_util.gd")
const UIKit := preload("res://scripts/ui/ui_kit.gd")
const Icon := preload("res://scripts/ui/icon.gd")

const MAX_WIDTH := 560.0
const REFRESH_INTERVAL := 0.25

signal research_pressed
signal raid_pressed
signal disfavor_pressed

## Chip kinds that are buttons.
const CLICKABLE := ["research", "raid", "disfavor"]

var sim
var hover                       ## scripts/ui/hover_card.gd

var _timeline: Object
var _techs: Object
var _region: Object
var _dirty := true
var _cooldown := 0.0
var _keys: Array = []           ## chip keys currently built, in order
var _chips: Dictionary = {}     ## key -> { root: Control, detail: Label, title: Label }
var _entries: Dictionary = {}   ## key -> entry dictionary (for the hover providers)


func setup(p_hover) -> void:
	hover = p_hover
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = Vector2(MAX_WIDTH, 0)
	add_theme_constant_override(&"h_separation", 6)
	add_theme_constant_override(&"v_separation", 5)


func bind(new_sim) -> void:
	UIUtil.swap_signals(sim, new_sim, {&"day_advanced": _on_changed, &"resources_changed": mark_dirty})
	var new_timeline: Object = new_sim.timeline if new_sim != null and new_sim.get("timeline") != null else null
	UIUtil.swap_signals(_timeline, new_timeline, {
		&"event_started": _on_changed, &"event_ended": _on_changed, &"omen_foretold": _on_changed,
	})
	var new_techs: Object = new_sim.techs if new_sim != null and new_sim.get("techs") != null else null
	UIUtil.swap_signals(_techs, new_techs, {&"research_started": _on_changed, &"tech_researched": _on_changed})
	var new_region: Object = new_sim.region if new_sim != null and new_sim.get("region") != null else null
	UIUtil.swap_signals(_region, new_region, {&"raid_foretold": _on_changed, &"raid_resolved": _on_changed, &"disfavor_changed": _on_changed})
	sim = new_sim
	_timeline = new_timeline
	_techs = new_techs
	_region = new_region
	_keys = [null]
	_dirty = true
	_cooldown = 0.0


func mark_dirty() -> void:
	_dirty = true


func _on_changed(_arg: Variant = null) -> void:
	_dirty = true


func _process(delta: float) -> void:
	_cooldown -= delta
	if _dirty and _cooldown <= 0.0:
		refresh()


# --- Content (pure, unit-tested) -------------------------------------------------------------

## What the strip should show for a sim, in order: research first, then active events,
## foretold raids, Utu's Disfavor, then omens.
## [{ key, kind: "research" | "event" | "raid" | "disfavor" | "omen", icon, title, detail, tone, ... }]
static func entries_for(p_sim) -> Array:
	var out: Array = []
	if p_sim == null:
		return out
	var day := int(p_sim.day)
	var tree: Variant = p_sim.get("techs")
	if tree != null:
		var research := research_entry(p_sim, tree)
		if not research.is_empty():
			out.append(research)
	var timeline: Variant = p_sim.get("timeline")
	if timeline == null:
		out.append_array(region_entries(p_sim))
		return out
	for event: Dictionary in timeline.active_events():
		var id := String(event.get("id", ""))
		var days_left := maxi(0, int(event.get("end_day", day)) - day)
		out.append({
			"key": "event:" + id, "kind": "event", "id": id, "icon": UIText.event_icon(id),
			"title": String(event.get("name", id)), "detail": UIText.span_text(days_left),
			"tone": &"crisis" if UIText.is_major_event(id) else &"gold",
			"description": String(event.get("description", "")), "days_left": days_left,
			"start_day": int(event.get("start_day", day)), "act": int(event.get("act", 0)),
		})
	out.append_array(region_entries(p_sim))
	if timeline.has_method(&"forecast"):
		for omen: Dictionary in timeline.forecast(p_sim):
			var id := String(omen.get("id", ""))
			out.append({
				"key": "omen:" + id, "kind": "omen", "id": id, "icon": &"omen",
				"title": String(omen.get("name", id)), "detail": "year %d" % int(omen.get("year", 0)),
				"tone": &"lapis", "description": String(omen.get("description", "")),
				"days_until": int(omen.get("days_until", 0)), "year": int(omen.get("year", 0)),
			})
	return out


## Raids the star-readers have announced and Utu's Disfavor, from sim.region.
static func region_entries(p_sim) -> Array:
	var out: Array = []
	var region: Variant = p_sim.get("region")
	if region == null or p_sim.outcome != &"":
		return out
	for raid: Dictionary in region.foretold_raids(p_sim):
		var city := String(raid.get("city", ""))
		var days := int(raid.get("days_until", 0))
		out.append({
			"key": "raid:" + city, "kind": "raid", "id": city, "icon": &"battle",
			"title": String(raid.get("name", "A raid")), "detail": UIText.span_text(days), "tone": &"crisis",
			"description": "The star-readers have seen a host gathering. Raise soldiers and man the walls before it arrives, or buy it off with a contract in clay.",
			"days_until": days, "terrain": String(raid.get("terrain", "")),
		})
	var disfavor := int(region.disfavor_days_left(p_sim))
	if disfavor > 0:
		out.append({
			"key": "disfavor", "kind": "disfavor", "id": "disfavor", "icon": &"deity_utu",
			"title": "Utu's Disfavor", "detail": UIText.span_text(disfavor), "tone": &"crisis",
			"description": "An oath sworn before the Sun Judge was broken. Trade returns suffer and no Ensi will seal a new tablet until it lifts.",
			"days_left": disfavor,
		})
	return out


## The research chip: the tablet being studied, or a nudge when Insight is piling up unused.
static func research_entry(p_sim, tree) -> Dictionary:
	if tree.current != &"":
		var def: Dictionary = tree.tech(tree.current)
		return {
			"key": "research", "kind": "research", "icon": &"insight", "id": String(tree.current),
			"title": String(def.get("name", tree.current)),
			"detail": "%d%%" % int(float(tree.progress(tree.current)) * 100.0), "tone": &"lapis",
			"description": String(def.get("hint", "")),
		}
	var stock := float(p_sim.resource(&"insight"))
	var rate := float(p_sim.resource_rate(&"insight")) if p_sim.has_method(&"resource_rate") else 0.0
	if stock < 1.0 and rate <= 0.0:
		return {}
	for def: Dictionary in tree.all_techs():
		if tree.can_research(p_sim, StringName(String(def.get("id", "")))):
			return {
				"key": "research", "kind": "research", "icon": &"insight", "id": "",
				"title": "No tablet chosen", "detail": "", "tone": &"warning",
				"description": "Insight is gathering unused. Open the Edubba and choose a teaching.",
			}
	return {}


# --- Refresh -------------------------------------------------------------------------------

func refresh() -> void:
	_dirty = false
	_cooldown = REFRESH_INTERVAL
	var entries := entries_for(sim)
	var keys: Array = []
	for entry: Dictionary in entries:
		keys.append(entry["key"])
		_entries[entry["key"]] = entry
	if keys != _keys:
		_keys = keys
		_rebuild(entries)
	else:
		for entry: Dictionary in entries:
			var chip: Dictionary = _chips.get(entry["key"], {})
			if chip.is_empty():
				continue
			(chip["title"] as Label).text = String(entry["title"])
			(chip["detail"] as Label).text = String(entry["detail"])
			(chip["detail"] as Label).visible = String(entry["detail"]) != ""
	visible = not keys.is_empty()
	if hover != null:
		hover.refresh()


func _rebuild(entries: Array) -> void:
	UIKit.clear(self)
	_chips.clear()
	for entry: Dictionary in entries:
		add_child(_chip(entry))


func _chip(entry: Dictionary) -> Control:
	var key := String(entry["key"])
	var tone: StringName = entry.get("tone", &"gold")
	var accent := UITheme.GOLD_DIM
	var text_color := UITheme.SALT
	match tone:
		&"crisis":
			accent = UITheme.CRISIS
			text_color = Color("#F6D2C8")
		&"lapis":
			accent = UITheme.LAPIS_LIGHT
			text_color = UITheme.LAPIS_PALE.lightened(0.3)
		&"warning":
			accent = UITheme.WARNING
			text_color = UITheme.WARNING
	var style := UITheme.flat(Color(UITheme.BASALT, 0.9), Color(accent, 0.8), 1, 11, 10.0, 3.0)
	var root: Control
	var kind := String(entry["kind"])
	if CLICKABLE.has(kind):
		var button := Button.new()
		button.focus_mode = Control.FOCUS_NONE
		button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		var hover_style: StyleBoxFlat = style.duplicate()
		hover_style.bg_color = UITheme.LAPIS.darkened(0.4) if kind == "research" else Color("#3A1712")
		button.add_theme_stylebox_override(&"normal", style)
		button.add_theme_stylebox_override(&"hover", hover_style)
		button.add_theme_stylebox_override(&"pressed", hover_style)
		button.pressed.connect(_on_chip_pressed.bind(kind))
		root = button
	else:
		var pill := PanelContainer.new()
		pill.add_theme_stylebox_override(&"panel", style)
		pill.mouse_filter = Control.MOUSE_FILTER_STOP
		root = pill
	root.name = "Chip_" + key.replace(":", "_")

	var row := UIKit.hbox(6)
	row.add_child(Icon.new(entry["icon"], 16, text_color))
	if String(entry["kind"]) == "omen":
		row.add_child(UIKit.caption("Omen", UITheme.LAPIS_PALE, UITheme.FONT_TINY))
	var title := UITheme.label(String(entry["title"]), UITheme.FONT_SMALL, text_color, UITheme.body(600))
	row.add_child(title)
	var detail := UITheme.label(String(entry["detail"]), UITheme.FONT_SMALL, UITheme.TEXT_DIM, UITheme.numeric(600))
	detail.visible = detail.text != ""
	row.add_child(detail)
	if root is Button:
		# A Button does not size itself around children: measure the row once it is laid out.
		row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		row.offset_left = 10
		row.offset_right = -10
		row.alignment = BoxContainer.ALIGNMENT_CENTER
		root.add_child(row)
		row.minimum_size_changed.connect(func() -> void:
			root.custom_minimum_size = Vector2(row.get_combined_minimum_size().x + 20.0, 24))
		root.custom_minimum_size = Vector2(row.get_combined_minimum_size().x + 20.0, 24)
	else:
		root.add_child(row)
	_chips[key] = {"root": root, "title": title, "detail": detail}
	if hover != null:
		hover.attach(root, _card.bind(key), SIDE_BOTTOM)
	return root


func _on_chip_pressed(kind: String) -> void:
	match kind:
		"research":
			research_pressed.emit()
		"raid":
			raid_pressed.emit()
		"disfavor":
			disfavor_pressed.emit()


## Opens a chip's hover card without the mouse (demo scene).
func show_card_for(key: String) -> void:
	var chip: Dictionary = _chips.get(key, {})
	if not chip.is_empty() and hover != null:
		hover.show_for(chip["root"], _card.bind(key))


func _card(key: String) -> Dictionary:
	var entry: Dictionary = _entries.get(key, {})
	if entry.is_empty() or not _keys.has(key):
		return {}
	match String(entry["kind"]):
		"research":
			if String(entry.get("id", "")) == "":
				return {"title": "The Edubba waits", "tag": "Research", "body": String(entry["description"]), "footer": "Click to open the Edubba"}
			return {
				"title": String(entry["title"]), "tag": "Research", "subtitle": "Being studied in the Edubba",
				"body": String(entry["description"]),
				"rows": [{"icon": &"insight", "text": "Inscribed so far", "value": String(entry["detail"])}],
				"footer": "Click to open the Edubba",
			}
		"raid":
			return {
				"title": String(entry["title"]), "tag": "Raid", "subtitle": "Foretold by the star-readers",
				"body": String(entry["description"]),
				"rows": [{"icon": &"battle", "text": "Expected within", "value": UIText.span_text(int(entry.get("days_until", 0))), "color": UITheme.CRISIS}],
				"footer": "Click to open the Muster",
			}
		"disfavor":
			return {
				"title": String(entry["title"]), "tag": "Oath broken", "body": String(entry["description"]),
				"rows": [{"icon": &"deity_utu", "text": "Lifts in", "value": UIText.span_text(int(entry.get("days_left", 0))), "color": UITheme.CRISIS}],
				"footer": "Click to open the regional map",
			}
		"omen":
			return {
				"title": String(entry["title"]), "tag": "Omen", "subtitle": "Foretold by the star-readers",
				"body": "For year %d: %s" % [int(entry.get("year", 0)), String(entry["description"])],
				"rows": [{"icon": &"omen", "text": "Expected in", "value": UIText.span_text(int(entry.get("days_until", 0))), "color": UITheme.LAPIS_PALE}],
			}
	var rows: Array = [
		{"text": "Began", "value": UIText.date_text(int(entry.get("start_day", 0))), "color": UITheme.TEXT_DIM},
		{"icon": entry["icon"], "text": "Ends in", "value": UIText.span_text(int(entry.get("days_left", 0)))},
	]
	return {"title": String(entry["title"]), "tag": "Event", "subtitle": UIText.act_title(maxi(int(entry.get("act", 1)), 1)), "body": String(entry["description"]), "rows": rows}
