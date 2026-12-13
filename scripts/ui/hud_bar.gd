extends PanelContainer
## The "Clay Ledger": thin carved-basalt top bar with resources, citizens, the Devotion and
## Unrest meters, the date block, the river gauge and the speed controls. Labels are created
## once and only their text / colour changes afterwards. A resource whose stores overflow, or
## whose upkeep goes unpaid (crumbling walls, leaking canals, an unpaid army), carries a small
## warning mark; its hover card says why.

const UITheme := preload("res://scripts/ui/ui_theme.gd")
const UIText := preload("res://scripts/ui/ui_text.gd")
const UIUtil := preload("res://scripts/ui/ui_util.gd")
const Icon := preload("res://scripts/ui/icon.gd")
const Meter := preload("res://scripts/ui/meter.gd")
const EconomyText := preload("res://scripts/ui/economy_text.gd")

const RESOURCE_ORDER: Array[StringName] = [
	&"barley", &"mudbrick", &"bitumen", &"copper", &"tin", &"bronze", &"silver", &"cedar", &"insight",
]
const FOOD_WARN_DAYS := 20.0    ## fallback when the sim has no balance table
const FOOD_CRISIS_DAYS := 6.0
const REFRESH_INTERVAL := 0.2

var sim
var hover                       ## scripts/ui/hover_card.gd

var _dirty := true
var _cooldown := 0.0
var _amount_labels: Dictionary = {}   ## resource id -> Label
var _resource_icons: Dictionary = {}  ## resource id -> Icon
var _alert_icons: Dictionary = {}     ## resource id -> Icon (warning mark, hidden when all is well)
var _food_label: Label
var _people_label: Label
var _idle_label: Label
var _devotion_meter: Meter
var _devotion_label: Label
var _unrest_meter: Meter
var _unrest_label: Label
var _year_label: Label
var _act_label: Label
var _season_label: Label
var _day_label: Label
var _river_label: Label
var _river_meter: Meter
var _pause_button: Button
var _pause_icon: Icon
var _speed_buttons: Dictionary = {}   ## speed -> Button


func setup(p_hover) -> void:
	hover = p_hover
	theme_type_variation = &"TopBar"
	mouse_filter = Control.MOUSE_FILTER_STOP
	custom_minimum_size = Vector2(0, UITheme.TOP_BAR_HEIGHT)
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override(&"separation", 0)
	add_child(row)

	for id in RESOURCE_ORDER:
		row.add_child(_resource_chip(id))
	row.add_child(UITheme.v_rule())
	row.add_child(_people_chip())
	row.add_child(UITheme.v_rule())
	row.add_child(_civic_chip(true))
	row.add_child(_gap(14))
	row.add_child(_civic_chip(false))

	var spacer := Control.new()
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(spacer)

	row.add_child(_date_chip())
	row.add_child(UITheme.v_rule())
	row.add_child(_river_chip())
	row.add_child(UITheme.v_rule())
	row.add_child(_speed_controls())

	SimClock.paused_changed.connect(_on_clock_changed)
	SimClock.speed_changed.connect(_on_clock_changed)
	_sync_speed()


func bind(new_sim) -> void:
	UIUtil.swap_signals(sim, new_sim, {
		&"resources_changed": mark_dirty,
		&"day_advanced": _on_sim_event,
		&"population_changed": _on_sim_event,
		&"workforce_changed": mark_dirty,
		&"building_added": _on_sim_event,
		&"building_removed": _on_sim_event,
		&"building_changed": _on_sim_event,
	})
	sim = new_sim
	_dirty = true
	_cooldown = 0.0


func mark_dirty() -> void:
	_dirty = true


func _on_sim_event(_arg: Variant = null) -> void:
	_dirty = true


func _process(delta: float) -> void:
	_cooldown -= delta
	if _dirty and _cooldown <= 0.0:
		_dirty = false
		_cooldown = REFRESH_INTERVAL
		refresh()


# --- Construction --------------------------------------------------------------------------

func _gap(width: int) -> Control:
	var gap := Control.new()
	gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	gap.custom_minimum_size = Vector2(width, 0)
	return gap


## Hover target wrapping a chip's content.
func _chip(provider: Callable, separation: int = 5) -> HBoxContainer:
	var chip := HBoxContainer.new()
	chip.mouse_filter = Control.MOUSE_FILTER_STOP
	chip.add_theme_constant_override(&"separation", separation)
	hover.attach(chip, provider, SIDE_BOTTOM)
	return chip


func _stack(top: Label, bottom: Label, alignment: int = HORIZONTAL_ALIGNMENT_LEFT) -> VBoxContainer:
	var stack := VBoxContainer.new()
	stack.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stack.alignment = BoxContainer.ALIGNMENT_CENTER
	stack.add_theme_constant_override(&"separation", -3)
	top.horizontal_alignment = alignment as HorizontalAlignment
	bottom.horizontal_alignment = alignment as HorizontalAlignment
	stack.add_child(top)
	stack.add_child(bottom)
	return stack


func _resource_chip(id: StringName) -> Control:
	var chip := _chip(_resource_card.bind(id), 4)
	var icon := Icon.new(id, 20)
	chip.add_child(icon)
	_resource_icons[id] = icon
	var amount := UITheme.label("0", UITheme.FONT_NUM, UITheme.SALT, UITheme.numeric(600))
	chip.add_child(amount)
	_amount_labels[id] = amount
	var alert := Icon.new(&"warning", 12, UITheme.WARNING)
	alert.name = "Alert"
	alert.visible = false
	chip.add_child(alert)
	_alert_icons[id] = alert
	if id == &"barley":
		_food_label = UITheme.label("", UITheme.FONT_SMALL, UITheme.TEXT_DIM, UITheme.numeric(600))
		chip.add_child(_food_label)
	chip.add_child(_gap(10))
	return chip


func _people_chip() -> Control:
	var chip := _chip(_people_card)
	chip.add_child(Icon.new(&"citizen", 20))
	_people_label = UITheme.label("0", UITheme.FONT_NUM, UITheme.SALT, UITheme.numeric(600))
	_idle_label = UITheme.label("", UITheme.FONT_TINY + 1, UITheme.TEXT_DIM, UITheme.numeric(600))
	chip.add_child(_stack(_people_label, _idle_label))
	return chip


func _civic_chip(is_devotion: bool) -> Control:
	var chip := _chip(_civic_card.bind(is_devotion), 6)
	chip.add_child(Icon.new(&"devotion" if is_devotion else &"unrest", 20))
	var meter := Meter.new(64.0, 8.0)
	var value := UITheme.label("0", UITheme.FONT_NUM, UITheme.SALT, UITheme.numeric(600))
	value.custom_minimum_size = Vector2(22, 0)
	if is_devotion:
		meter.fill_color = UITheme.LAPIS_LIGHT
		meter.over_color = UITheme.GOLD
		_devotion_meter = meter
		_devotion_label = value
	else:
		meter.fill_color = Color("#B8763A")
		meter.over_color = UITheme.CRISIS
		_unrest_meter = meter
		_unrest_label = value
	chip.add_child(meter)
	chip.add_child(value)
	return chip


func _date_chip() -> Control:
	var chip := _chip(_date_card, 14)
	_year_label = UITheme.label("Year 1 of 40", 14, UITheme.GOLD_BRIGHT, UITheme.display(700))
	_act_label = UITheme.label("", UITheme.FONT_TINY + 1, UITheme.TEXT_DIM, UITheme.body(500))
	chip.add_child(_stack(_year_label, _act_label, HORIZONTAL_ALIGNMENT_RIGHT))
	_season_label = UITheme.label("", UITheme.FONT_SMALL, UITheme.SALT, UITheme.body(600))
	_day_label = UITheme.label("", UITheme.FONT_TINY + 1, UITheme.TEXT_DIM, UITheme.numeric(500))
	chip.add_child(_stack(_season_label, _day_label))
	return chip


func _river_chip() -> Control:
	var chip := _chip(_river_card, 5)
	chip.add_child(Icon.new(&"river", 18))
	_river_label = UITheme.label("100%", UITheme.FONT_SMALL, UITheme.SALT, UITheme.numeric(600))
	_river_meter = Meter.new(40.0, 4.0)
	_river_meter.max_value = 150.0
	_river_meter.threshold = 100.0
	_river_meter.fill_color = UITheme.TEAL_LIGHT
	_river_meter.over_color = UITheme.LAPIS_LIGHT
	var stack := VBoxContainer.new()
	stack.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stack.alignment = BoxContainer.ALIGNMENT_CENTER
	stack.add_theme_constant_override(&"separation", 0)
	stack.add_child(_river_label)
	stack.add_child(_river_meter)
	chip.add_child(stack)
	return chip


func _speed_controls() -> Control:
	var box := HBoxContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_theme_constant_override(&"separation", 2)
	_pause_button = _hud_button("")
	_pause_icon = Icon.new(&"pause", 16)
	_pause_icon.position = Vector2(8, 7)
	_pause_icon.size = Vector2(16, 16)
	_pause_button.add_child(_pause_icon)
	_pause_button.pressed.connect(_on_pause_pressed)
	hover.attach(_pause_button, _speed_card.bind(0), SIDE_BOTTOM)
	box.add_child(_pause_button)
	for speed: int in SimClock.SPEEDS:
		var button := _hud_button("%d%s" % [speed, UIText.TIMES])
		button.pressed.connect(_on_speed_pressed.bind(speed))
		hover.attach(button, _speed_card.bind(speed), SIDE_BOTTOM)
		box.add_child(button)
		_speed_buttons[speed] = button
	return box


func _hud_button(text: String) -> Button:
	var button := Button.new()
	button.text = text
	button.theme_type_variation = &"HudButton"
	button.toggle_mode = true
	button.focus_mode = Control.FOCUS_NONE
	button.custom_minimum_size = Vector2(32, 30)
	button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return button


# --- Speed ---------------------------------------------------------------------------------

func _on_pause_pressed() -> void:
	SimClock.toggle_paused()
	_sync_speed()


func _on_speed_pressed(speed: int) -> void:
	SimClock.set_speed(speed)
	_sync_speed()


func _on_clock_changed(_value: Variant = null) -> void:
	_sync_speed()


func _sync_speed() -> void:
	_pause_button.set_pressed_no_signal(SimClock.paused)
	_pause_icon.color = UITheme.GOLD if SimClock.paused else UITheme.SALT
	for speed: int in _speed_buttons:
		var button: Button = _speed_buttons[speed]
		button.set_pressed_no_signal(not SimClock.paused and SimClock.speed == speed)
		# The remembered speed stays readable while paused.
		button.add_theme_color_override(&"font_color", UITheme.SALT if (SimClock.paused and SimClock.speed == speed) else UITheme.TEXT_DIM)


# --- Refresh -------------------------------------------------------------------------------

func _has(method: StringName) -> bool:
	return sim != null and sim.has_method(method)


func refresh() -> void:
	if sim == null:
		return
	for id in RESOURCE_ORDER:
		var value: float = sim.resource(id)
		var label: Label = _amount_labels[id]
		label.text = UIText.amount(value)
		var present := value >= 1.0
		label.add_theme_color_override(&"font_color", UITheme.SALT if present else UITheme.TEXT_FAINT)
		(_resource_icons[id] as Icon).modulate.a = 1.0 if present else 0.45

	# Barley: days of food left, warning-coloured when the granary runs low.
	if _has(&"food_days"):
		var days: float = sim.food_days()
		var food_color := UITheme.TEXT_DIM
		if days < FOOD_CRISIS_DAYS:
			food_color = UITheme.CRISIS
		elif days < _food_warn_days():
			food_color = UITheme.WARNING
		_food_label.text = "%sd" % (UIText.amount(days) if days < 999.0 else "999+")
		_food_label.add_theme_color_override(&"font_color", food_color)
		(_amount_labels[&"barley"] as Label).add_theme_color_override(&"font_color", UITheme.SALT if days >= _food_warn_days() else food_color)
	else:
		_food_label.text = ""

	# Stores that overflow and upkeep that goes unpaid: a warning mark beside the amount.
	var tones := resource_tones()
	for id in RESOURCE_ORDER:
		var tone := String(tones.get(id, ""))
		var mark: Icon = _alert_icons[id]
		mark.visible = tone != ""
		if tone != "":
			mark.color = UITheme.CRISIS if tone == "crisis" else UITheme.WARNING
		if tone != "" and String(tones.get(String(id) + ":stores", "")) != "":
			(_amount_labels[id] as Label).add_theme_color_override(&"font_color", UITheme.WARNING)

	# Citizens / housing / idle hands.
	var population: int = sim.population
	if _has(&"housing_capacity"):
		var capacity: int = sim.housing_capacity()
		_people_label.text = "%s / %s" % [UIText.amount(population), UIText.amount(capacity)]
		_people_label.add_theme_color_override(&"font_color", UITheme.WARNING if population > capacity else UITheme.SALT)
	else:
		_people_label.text = UIText.amount(population)
	if _has(&"workforce_idle"):
		var idle: int = sim.workforce_idle()
		_idle_label.text = "%d idle" % idle
		_idle_label.add_theme_color_override(&"font_color", UITheme.GOLD if idle > 0 else UITheme.TEXT_DIM)
		_idle_label.visible = true
	else:
		_idle_label.visible = false

	# Civic meters.
	var devotion: float = sim.devotion
	var unrest: float = sim.unrest
	_devotion_meter.value = devotion
	_devotion_label.text = str(int(round(devotion)))
	_devotion_label.add_theme_color_override(&"font_color", UITheme.GOLD_BRIGHT if devotion >= 75.0 else UITheme.SALT)
	_unrest_meter.value = unrest
	_unrest_label.text = str(int(round(unrest)))
	var unrest_color := UITheme.SALT
	if unrest >= 75.0:
		unrest_color = UITheme.CRISIS
	elif unrest >= 50.0:
		unrest_color = UITheme.WARNING
	_unrest_label.add_theme_color_override(&"font_color", unrest_color)
	if _has(&"civic_targets"):
		var targets: Dictionary = sim.civic_targets()
		_devotion_meter.target = float(targets.get("devotion", -1.0))
		_unrest_meter.target = float(targets.get("unrest", -1.0))

	# Date.
	var year: int = sim.year()
	var act: int = sim.act()
	var day_of_year: int = sim.day_of_year()
	_year_label.text = "Year %d of %d" % [year, _campaign_years()]
	_act_label.text = UIText.act_title(act)
	_season_label.text = _season_name(day_of_year)
	_day_label.text = "Day %d of %d" % [day_of_year + 1, _days_per_year()]

	# River.
	var river: float = sim.river_level
	_river_label.text = UIText.percent(river)
	_river_meter.value = river * 100.0
	var river_color := UITheme.SALT
	if river < 0.75:
		river_color = UITheme.WARNING
	elif river > 1.25:
		river_color = UITheme.LAPIS_PALE
	_river_label.add_theme_color_override(&"font_color", river_color)
	hover.refresh()


## Warning state of each resource chip: { id: "" | "warning" | "crisis" }, plus
## "<id>:stores" = "warning" while that store overflows. Reads sim.storage_report() and
## sim.upkeep_report().
func resource_tones() -> Dictionary:
	var out := {}
	var stores: Dictionary = sim.storage_report() if _has(&"storage_report") else {}
	var upkeep: Dictionary = sim.upkeep_report() if _has(&"upkeep_report") else {}
	for id in RESOURCE_ORDER:
		var key := String(id)
		var tone := ""
		var entry: Variant = stores.get(key, null)
		if entry is Dictionary and EconomyText.storage_tone(entry) == "warning":
			tone = "warning"
			out[key + ":stores"] = "warning"
		var arrears := EconomyText.upkeep_tone(key, upkeep, float(sim.resource(id)))
		if arrears == "crisis" or tone == "":
			tone = arrears
		out[id] = tone
	return out


## Days of barley below which the granary reads as "low" (the sim's own warning threshold).
func _food_warn_days() -> float:
	var balance: Variant = sim.get("balance") if sim != null else null
	if balance is Dictionary:
		for section: Variant in (balance as Dictionary).values():
			if section is Dictionary and (section as Dictionary).has("low_food_warning_days"):
				return float(section["low_food_warning_days"])
	return FOOD_WARN_DAYS


func _campaign_years() -> int:
	var years: Variant = sim.get("CAMPAIGN_YEARS")
	return int(years) if years != null else 40


func _days_per_year() -> int:
	var days: Variant = sim.get("DAYS_PER_YEAR")
	return int(days) if days != null else 360


func _season_name(day_of_year: int) -> String:
	if _has(&"season_name"):
		return String(sim.season_name())
	return UIText.season_name(day_of_year, _days_per_year())


# --- Hover cards ---------------------------------------------------------------------------

## Opens one of the bar's hover cards without the mouse (demo scene, tutorials).
## `what`: a resource id, or "people" | "devotion" | "unrest" | "date" | "river".
func show_card_for(what: StringName) -> void:
	if _amount_labels.has(what):
		hover.show_for((_amount_labels[what] as Control).get_parent(), _resource_card.bind(what))
		return
	match what:
		&"people":
			hover.show_for(_people_label.get_parent().get_parent(), _people_card)
		&"devotion":
			hover.show_for(_devotion_meter.get_parent(), _civic_card.bind(true))
		&"unrest":
			hover.show_for(_unrest_meter.get_parent(), _civic_card.bind(false))
		&"date":
			hover.show_for(_year_label.get_parent().get_parent(), _date_card)
		&"river":
			hover.show_for(_river_label.get_parent().get_parent(), _river_card)


func _resource_card(id: StringName) -> Dictionary:
	if sim == null:
		return {}
	var meta: Array = UIText.RESOURCES.get(id, [String(id).capitalize(), "", ""])
	var rows: Array = [{"icon": id, "text": "In store", "value": UIText.amount(sim.resource(id))}]
	var notes := PackedStringArray()
	var late_rows: Array = []     # losses and upkeep, listed under the day's production
	if _has(&"storage_report"):
		var entry: Variant = sim.storage_report().get(String(id), null)
		if entry is Dictionary:
			for row: Dictionary in EconomyText.storage_rows(entry):
				var store_row := {"text": row["text"], "value": row["value"], "color": _tone_color(String(row["tone"]))}
				if String(row["text"]) == "Store-room":
					rows.append(store_row)
				else:
					late_rows.append(store_row)
			var store_note := EconomyText.storage_note(String(id), entry)
			if store_note != "":
				notes.append(store_note)
	elif _has(&"storage_capacity"):
		var capacity := float(sim.storage_capacity(id))
		if capacity > 0.0 and capacity < 1.0e9:
			var stock := float(sim.resource(id))
			var full := stock >= capacity - 0.5
			rows.append({"text": "Storage", "value": "%s / %s" % [UIText.amount(stock), UIText.amount(capacity)],
				"color": UITheme.WARNING if full else (UITheme.SALT if stock < capacity * 0.9 else UITheme.GOLD_BRIGHT)})
			if full:
				notes.append("The stores are full. Anything more is lost until there is room.")
	if _has(&"resource_rate"):
		var net: float = sim.resource_rate(id)
		var net_color := UITheme.SALT
		if net > 0.05:
			net_color = UITheme.GOOD
		elif net < -0.05:
			net_color = UITheme.WARNING
		rows.append({"text": "Net per day", "value": UIText.rate(net), "color": net_color})
	if _has(&"production_report"):
		var report: Dictionary = sim.production_report()
		var entry: Variant = report.get(String(id), report.get(id, null))
		var produced := 0.0
		var consumed := 0.0
		if entry is Dictionary:
			produced = float(entry.get("produced", 0.0))
			consumed = float(entry.get("consumed", 0.0))
		else:
			var all_produced: Variant = report.get("produced", null)
			var all_consumed: Variant = report.get("consumed", null)
			if all_produced is Dictionary:
				produced = float(all_produced.get(String(id), all_produced.get(id, 0.0)))
			if all_consumed is Dictionary:
				consumed = float(all_consumed.get(String(id), all_consumed.get(id, 0.0)))
		rows.append({"text": "Produced yesterday", "value": UIText.rate(produced), "color": UITheme.TEXT_DIM})
		rows.append({"text": "Consumed yesterday", "value": UIText.rate(-consumed), "color": UITheme.TEXT_DIM})
	if _has(&"upkeep_report"):
		var upkeep: Dictionary = sim.upkeep_report()
		for row: Dictionary in EconomyText.upkeep_rows(String(id), upkeep):
			late_rows.append({"text": row["text"], "value": row["value"], "color": _tone_color(String(row["tone"]))})
		notes.append_array(EconomyText.upkeep_notes(String(id), upkeep))
	rows.append_array(late_rows)
	if id == &"barley" and _has(&"food_days"):
		var days: float = sim.food_days()
		var food_color := UITheme.SALT
		if days < FOOD_CRISIS_DAYS:
			food_color = UITheme.CRISIS
		elif days < _food_warn_days():
			food_color = UITheme.WARNING
		rows.append({"text": "Food left", "value": "%s days" % (UIText.amount(days) if days < 999.0 else "999+"), "color": food_color})
		if days < _food_warn_days():
			notes.append("The granary is running low. Hungry citizens grow restless, then starve.")
	if _has(&"market_price"):
		var price: float = sim.market_price(id)
		if price > 0.0:
			notes.append("For sale at a River Quay: %s Silver each." % UIText.rate(price).trim_prefix("+"))
	return {"title": meta[0], "subtitle": meta[1], "body": meta[2], "rows": rows, "notes": notes}


func _tone_color(tone: String) -> Color:
	match tone:
		"good":
			return UITheme.GOOD
		"gold":
			return UITheme.GOLD_BRIGHT
		"warning":
			return UITheme.WARNING
		"crisis":
			return UITheme.CRISIS
		"dim":
			return UITheme.TEXT_DIM
	return UITheme.SALT


func _people_card() -> Dictionary:
	if sim == null:
		return {}
	var rows: Array = [{"icon": &"citizen", "text": "Citizens", "value": UIText.amount(sim.population)}]
	var notes := PackedStringArray()
	if _has(&"housing_capacity"):
		var capacity: int = sim.housing_capacity()
		var crowded: bool = sim.population > capacity
		rows.append({"icon": &"house", "text": "Housing", "value": UIText.amount(capacity), "color": UITheme.WARNING if crowded else UITheme.SALT})
		if crowded:
			notes.append("More citizens than beds: build or upgrade Courtyard Houses.")
	if _has(&"workforce_total"):
		rows.append({"text": "Working hands", "value": UIText.amount(sim.workforce_total())})
	if _has(&"workforce_assigned"):
		rows.append({"text": "In workshops and fields", "value": UIText.amount(sim.workforce_assigned()), "color": UITheme.TEXT_DIM})
	if _has(&"workforce_builders"):
		rows.append({"text": "Raising buildings", "value": UIText.amount(sim.workforce_builders()), "color": UITheme.TEXT_DIM})
	if _has(&"workforce_idle"):
		var idle: int = sim.workforce_idle()
		rows.append({"text": "Idle", "value": UIText.amount(idle), "color": UITheme.GOLD if idle > 0 else UITheme.TEXT_DIM})
		if idle > 0:
			notes.append("Idle hands build faster and wait for new workplaces.")
	return {"title": "Citizens", "subtitle": "Workforce", "body": "Houses set how many citizens the city can hold; citizens fill jobs by priority.", "rows": rows, "notes": notes}


func _civic_card(is_devotion: bool) -> Dictionary:
	if sim == null:
		return {}
	var key := "devotion" if is_devotion else "unrest"
	var value: float = sim.devotion if is_devotion else sim.unrest
	var rows: Array = [{"icon": StringName(key), "text": "Now", "value": str(int(round(value)))}]
	if _has(&"civic_targets"):
		var targets: Dictionary = sim.civic_targets()
		if targets.has(key):
			rows.append({"text": "Drifting toward", "value": str(int(round(float(targets[key])))), "color": UITheme.TEXT_DIM})
	if _has(&"civic_factors"):
		for factor: Dictionary in sim.civic_factors():
			var amount := float(factor.get(key, 0.0))
			if absf(amount) < 0.05:
				continue
			var helps := amount > 0.0 if is_devotion else amount < 0.0
			rows.append({"text": String(factor.get("label", "")), "value": UIText.rate(amount), "color": UITheme.GOOD if helps else UITheme.WARNING})
	var notes := PackedStringArray()
	if is_devotion:
		notes.append("At 75 and above: +15% construction speed and Patron Miracles.")
		return {"title": "Devotion", "subtitle": "Faith in your divine right to rule", "body": "Raised by Ziggurat tiers, festivals, honoured contracts and just rulings.", "rows": rows, "notes": notes}
	notes.append("At 75 and above workshops strike. At 100 an ultimatum begins: restore order or be overthrown.")
	return {"title": "Unrest", "subtitle": "The anger of the city", "body": "Fed by hunger, harsh labour, salt-ruined fields and unanswered raids.", "rows": rows, "notes": notes}


func _date_card() -> Dictionary:
	if sim == null:
		return {}
	var act: int = sim.act()
	var years_left: int = _campaign_years() - int(sim.year())
	var rows: Array = [
		{"text": UIText.act_title(act), "color": UITheme.GOLD_BRIGHT},
		{"text": _season_name(sim.day_of_year()), "value": "Day %d" % (int(sim.day_of_year()) + 1)},
	]
	var notes := PackedStringArray()
	var timeline: Variant = sim.get("timeline")
	if timeline != null and timeline.has_method("active_events"):
		for event: Dictionary in timeline.active_events():
			rows.append({"icon": &"warning", "text": String(event.get("name", event.get("id", "Event"))), "color": UITheme.WARNING})
			var description := String(event.get("description", ""))
			if description != "":
				notes.append(description)
	notes.append("The Great Deluge peaks in Year %d: %d years remain." % [_campaign_years(), maxi(years_left, 0)])
	return {"title": "Year %d of %d" % [int(sim.year()), _campaign_years()], "subtitle": "The reign so far", "rows": rows, "notes": notes}


func _river_card() -> Dictionary:
	if sim == null:
		return {}
	var river: float = sim.river_level
	var mood := "The Euphrates runs at its usual height."
	if river < 0.75:
		mood = "The Euphrates is low: canals carry less water and far fields go dry."
	elif river > 1.25:
		mood = "The Euphrates is swollen: canals run full and low ground may flood."
	var notes := PackedStringArray(["Toggle the Hydrology lens (H) to see where the water reaches."])
	return {"title": "The Euphrates", "subtitle": "River flow", "body": mood, "rows": [{"icon": &"river", "text": "Flow", "value": UIText.percent(river) + " of normal"}], "notes": notes}


func _speed_card(speed: int) -> Dictionary:
	if speed == 0:
		return {"title": "Pause", "body": "Stop time to survey, plan and build. Everything can be ordered while paused.", "footer": "Hotkey: Space"}
	var names := {1: "Steady pace", 2: "Brisk pace", 4: "Swift seasons"}
	var index := SimClock.SPEEDS.find(speed) + 1
	return {"title": "%d%s  %s" % [speed, UIText.TIMES, names.get(speed, "")], "footer": "Hotkey: %d" % index}
