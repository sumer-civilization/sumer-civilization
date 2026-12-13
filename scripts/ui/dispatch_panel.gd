extends VBoxContainer
## Dispatch of one voyage, caravan, expedition, offering or envoy (side panel of the regional
## map): cargo sliders within what the destination accepts, escort steppers limited by the fit
## garrison, the scribes' live reckoning (sim.region.expedition_preview) and the order itself.
##
## The sliders are built once per destination; every change only refreshes the reckoning, so
## a drag is never interrupted. Sends through sim.region.send_expedition().

const UITheme := preload("res://scripts/ui/ui_theme.gd")
const UIKit := preload("res://scripts/ui/ui_kit.gd")
const UIText := preload("res://scripts/ui/ui_text.gd")
const Icon := preload("res://scripts/ui/icon.gd")
const StrategyText := preload("res://scripts/ui/strategy_text.gd")
const AmountSlider := preload("res://scripts/ui/amount_slider.gd")

const NAME_WIDTH := 118.0
const NOTE_WIDTH := 150.0
const ROUTE_ICONS := {"water": &"quay", "land": &"expedition", "envoy": &"petition"}

## An expedition left (its id).
signal sent(expedition_id: int)
## The player wants to read a homecoming report (its expedition id).
signal report_requested(report_id: int)

var sim
var destination_id := ""
var cargo: Dictionary = {}       ## resource id -> amount
var escort: Dictionary = {}      ## unit id -> count
var preview: Dictionary = {}     ## the last expedition_preview()

var _region: Object
var _army: Object
var _dest: Dictionary = {}
var _cargo_sliders: Dictionary = {}
var _cargo_notes: Dictionary = {}
var _escort_sliders: Dictionary = {}
var _escort_notes: Dictionary = {}
var _reckoning: VBoxContainer
var _send: Button
var _reason: Label
var _slots: Label
var _journeys: VBoxContainer
var _ekur: VBoxContainer
var _closed: Label


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_theme_constant_override(&"separation", 8)


func bind(new_sim) -> void:
	sim = new_sim
	_region = new_sim.region if new_sim != null and new_sim.get("region") != null else null
	_army = new_sim.military if new_sim != null and new_sim.get("military") != null else null
	destination_id = ""


## Shows a destination with a sensible first load (rebuilds the sliders).
func show_destination(id: String) -> void:
	destination_id = id
	cargo = {}
	escort = {}
	_build()


## Re-reads stores, garrison and the reckoning; keeps the sliders where they are.
func refresh() -> void:
	if _region == null or destination_id == "":
		return
	if _reckoning == null or not is_instance_valid(_reckoning):
		_build()
		return
	_dest = _region.destination(sim, StringName(destination_id))
	_update_limits()
	_update_live()


func options() -> Dictionary:
	return {"cargo": cargo.duplicate(), "escort": escort.duplicate()}


func set_cargo(resource_id: String, amount: float) -> void:
	if _cargo_sliders.has(resource_id):
		(_cargo_sliders[resource_id] as AmountSlider).set_value(amount, amount >= float(cargo.get(resource_id, 0.0)))
	else:
		_on_cargo(amount, resource_id)


func set_escort(unit_id: String, count: int) -> void:
	if _escort_sliders.has(unit_id):
		(_escort_sliders[unit_id] as AmountSlider).set_value(float(count))
	else:
		_on_escort(float(count), unit_id)


## Gives the order. Returns the expedition id (0 when it could not be sent).
func send() -> int:
	if _region == null or destination_id == "":
		return 0
	var id := int(_region.send_expedition(sim, StringName(destination_id), options()))
	if id > 0:
		show_destination(destination_id)
		sent.emit(id)
	else:
		_update_live()
	return id


# --- Build ---------------------------------------------------------------------------------

func _block(title: String, icon_id: StringName) -> VBoxContainer:
	var panel := PanelContainer.new()
	panel.theme_type_variation = &"InsetPanel"
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var box := UIKit.vbox(5)
	panel.add_child(box)
	var head := UIKit.hbox(6)
	head.add_child(Icon.new(icon_id, 16))
	head.add_child(UIKit.caption(title, UITheme.GOLD, UITheme.FONT_TINY + 1))
	box.add_child(head)
	box.set_meta(&"panel", panel)
	return box


func _build() -> void:
	UIKit.clear(self)
	_cargo_sliders.clear()
	_cargo_notes.clear()
	_escort_sliders.clear()
	_escort_notes.clear()
	_reckoning = null
	if _region == null or destination_id == "":
		return
	_dest = _region.destination(sim, StringName(destination_id))
	if _dest.is_empty():
		return
	var kind := String(_dest.get("kind", ""))
	var route := String(_dest.get("route", ""))

	var head := UIKit.vbox(2)
	head.add_child(UITheme.label(String(_dest.get("name", "")), UITheme.FONT_TITLE - 2, UITheme.SALT, UITheme.display(700)))
	var byline := "%s%s%s%s%s there and back" % [
		String(_dest.get("title", StrategyText.kind_label(kind))), UIText.DOT, StrategyText.route_name(route), UIText.DOT, UIText.span_text(int(_dest.get("days", 0)))]
	head.add_child(UITheme.label(byline, UITheme.FONT_SMALL, UITheme.GOLD))
	head.add_child(UIKit.wrapped(String(_dest.get("description", "")), UITheme.FONT_SMALL + 1, UITheme.TEXT_DIM, UITheme.body_italic()))
	_closed = UIKit.wrapped("", UITheme.FONT_SMALL + 1, UITheme.WARNING, UITheme.body(600))
	_closed.name = "Closed"
	head.add_child(_closed)
	add_child(head)

	_ekur = UIKit.vbox(3)
	_ekur.visible = kind == "offering"
	add_child(_ekur)

	add_child(_cargo_block(kind))
	var allowed: Array = _dest.get("escort_units", [])
	if not allowed.is_empty():
		add_child(_escort_block(allowed))

	var reckoning := _block("The scribes reckon", &"insight")
	_reckoning = UIKit.vbox(3)
	_reckoning.name = "Reckoning"
	reckoning.add_child(_reckoning)
	add_child(reckoning.get_meta(&"panel"))

	var foot := UIKit.hbox(10)
	var words := UIKit.vbox(1)
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_slots = UITheme.label("", UITheme.FONT_SMALL, UITheme.TEXT_DIM)
	words.add_child(_slots)
	_reason = UIKit.wrapped("", UITheme.FONT_SMALL + 1, UITheme.WARNING, UITheme.body(600))
	_reason.name = "Reason"
	words.add_child(_reason)
	foot.add_child(words)
	_send = UIKit.button(StrategyText.send_label(kind, route), &"LapisButton", _on_send)
	_send.name = "Send"
	_send.focus_mode = Control.FOCUS_NONE
	_send.custom_minimum_size = Vector2(190, 36)
	_send.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	foot.add_child(_send)
	add_child(foot)

	_journeys = UIKit.vbox(6)
	add_child(_journeys)
	_update_limits()
	_update_live()


func _in_store(resource_id: String) -> float:
	var held := float(sim.resource(StringName(resource_id)))
	return maxf(0.0, held - float(_dest.get("provisions", {}).get(resource_id, 0.0)))


func _cargo_block(kind: String) -> Control:
	var title := "Load the cargo"
	match kind:
		"envoy":
			title = "Gifts for the court"
		"offering":
			title = "Silver for the lamps"
	var box := _block(title, ROUTE_ICONS.get(String(_dest.get("route", "")), &"expedition"))
	var accepted: Dictionary = _dest.get("cargo", {})
	var loaded := false
	for resource_id: String in accepted:
		var spec: Dictionary = accepted[resource_id]
		var most := float(spec.get("max", 100.0))
		var step := StrategyText.cargo_step(most)
		var first := 0.0
		if not loaded:
			first = StrategyText.default_cargo(spec, _in_store(resource_id), step)
			loaded = first > 0.0
		if first > 0.0:
			cargo[resource_id] = first
		var row := UIKit.hbox(8)
		var label := UIKit.icon_label(StringName(resource_id), UIText.resource_name(StringName(resource_id)), UITheme.FONT_BODY, UITheme.SALT, 16, UITheme.body(600))
		label.custom_minimum_size = Vector2(NAME_WIDTH, 0)
		row.add_child(label)
		var slider := AmountSlider.new()
		slider.name = "Cargo_" + resource_id
		slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		slider.setup(most, float(spec.get("min", 0.0)), step, _in_store(resource_id), first)
		slider.value_changed.connect(_on_cargo.bind(resource_id))
		row.add_child(slider)
		var note := UITheme.label("", UITheme.FONT_SMALL, UITheme.TEXT_DIM)
		note.custom_minimum_size = Vector2(NOTE_WIDTH, 0)
		row.add_child(note)
		box.add_child(row)
		_cargo_sliders[resource_id] = slider
		_cargo_notes[resource_id] = note
	var provisions: Dictionary = _dest.get("provisions", {})
	if not provisions.is_empty():
		box.add_child(UITheme.label("Provisions for the road: %s (taken from the stores as well)." % StrategyText.goods(provisions), UITheme.FONT_SMALL, UITheme.TEXT_DIM))
	return box.get_meta(&"panel")


func _escort_block(allowed: Array) -> Control:
	var box := _block("Escort from the garrison", &"muster")
	var units := {}
	if _army != null:
		for def: Dictionary in _army.all_units():
			units[String(def.get("id", ""))] = def
	for unit_id: Variant in allowed:
		var id := String(unit_id)
		var def: Dictionary = units.get(id, {})
		var row := UIKit.hbox(8)
		var label := UIKit.icon_label(StrategyText.unit_icon(id), StrategyText.unit_short(def) if not def.is_empty() else id.capitalize(), UITheme.FONT_BODY, UITheme.SALT, 16, UITheme.body(600))
		label.custom_minimum_size = Vector2(NAME_WIDTH, 0)
		row.add_child(label)
		var slider := AmountSlider.new()
		slider.name = "Escort_" + id
		slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		slider.setup(0.0, 0.0, 1.0, -1.0, 0.0)
		slider.value_changed.connect(_on_escort.bind(id))
		row.add_child(slider)
		var note := UITheme.label("", UITheme.FONT_SMALL, UITheme.TEXT_DIM)
		note.custom_minimum_size = Vector2(NOTE_WIDTH, 0)
		row.add_child(note)
		box.add_child(row)
		_escort_sliders[id] = slider
		_escort_notes[id] = note
	box.add_child(UIKit.wrapped("Escorts leave the walls until the journey is home: they frighten off raiders, and may not all return.", UITheme.FONT_SMALL, UITheme.TEXT_DIM))
	return box.get_meta(&"panel")


# --- Live values ---------------------------------------------------------------------------

func _update_limits() -> void:
	var accepted: Dictionary = _dest.get("cargo", {})
	for resource_id: String in _cargo_sliders:
		var slider: AmountSlider = _cargo_sliders[resource_id]
		var spec: Dictionary = accepted.get(resource_id, {})
		var store := _in_store(resource_id)
		slider.set_stock(store)
		var least := float(spec.get("min", 0.0))
		var text := "%s in store" % UIText.amount(store)
		if least > 0.0:
			text += "%sat least %d" % [UIText.DOT, int(least)]
		var note: Label = _cargo_notes[resource_id]
		note.text = text
		note.add_theme_color_override(&"font_color", UITheme.WARNING if float(cargo.get(resource_id, 0.0)) > store + 0.001 else UITheme.TEXT_DIM)
	for unit_id: String in _escort_sliders:
		var fit := int(_army.fit(StringName(unit_id))) if _army != null else 0
		var slider: AmountSlider = _escort_sliders[unit_id]
		var count := mini(int(escort.get(unit_id, 0)), fit)
		slider.setup(float(fit), 0.0, 1.0, -1.0, float(count))
		if count > 0:
			escort[unit_id] = count
		else:
			escort.erase(unit_id)
		var note: Label = _escort_notes[unit_id]
		note.text = "%d ready to march" % fit if fit > 0 else "none ready to march"
		note.add_theme_color_override(&"font_color", UITheme.TEXT_DIM if fit > 0 else UITheme.TEXT_FAINT)


func _update_live() -> void:
	if _reckoning == null or _region == null:
		return
	preview = _region.expedition_preview(sim, StringName(destination_id), options())
	var kind := String(_dest.get("kind", ""))
	var route := String(_dest.get("route", ""))
	var available := bool(_dest.get("available", false))
	_closed.text = "" if available else String(_dest.get("unavailable_reason", ""))
	_closed.visible = not available

	UIKit.clear(_reckoning)
	_reckoning.add_child(_fact("There and back", UIText.span_text(int(preview.get("days", _dest.get("days", 0))))))
	var cost := StrategyText.goods(preview.get("cost", {}))
	_reckoning.add_child(_fact("Leaves the stores", cost if cost != "" else "nothing yet"))
	_reckoning.add_child(_fact("Likely to bring", StrategyText.expected_text(preview), UITheme.GOLD_BRIGHT))
	if not _escort_sliders.is_empty():
		_reckoning.add_child(_fact("Escort strength", str(int(roundf(float(preview.get("escort_power", 0.0)))))))
	var hazards: Array = preview.get("hazards", [])
	if not hazards.is_empty() or float(preview.get("boss_chance", 0.0)) > 0.0:
		var risk: Array = StrategyText.risk_text(float(preview.get("risk", 0.0)))
		_reckoning.add_child(_fact("On the road", String(risk[0]), UITheme.kind_color(risk[1])))
		for hazard: Dictionary in hazards:
			var hazard_name := String(hazard.get("name", ""))
			_reckoning.add_child(_fact("   %s%s" % [hazard_name.substr(0, 1).to_upper(), hazard_name.substr(1)], StrategyText.percent(float(hazard.get("chance", 0.0))), UITheme.TEXT_DIM, true))
		if float(preview.get("boss_chance", 0.0)) > 0.0:
			_reckoning.add_child(_fact("   Humbaba, guardian of the cedars", StrategyText.percent(float(preview["boss_chance"])), UITheme.CRISIS, true))
	var reason := String(preview.get("reason", ""))
	for line: Variant in preview.get("notes", []):
		# A note the refusal below repeats (with the real figures) is not said twice.
		if reason != "" and String(line).left(24) == reason.left(24):
			continue
		_reckoning.add_child(UIKit.wrapped(String(line), UITheme.FONT_SMALL, UITheme.LAPIS_PALE))

	var slots: Dictionary = _region.expedition_slots(sim)
	_slots.text = StrategyText.slot_text(route, slots.get(route, {}))
	var ok := bool(preview.get("ok", false))
	_send.disabled = not ok
	_send.text = StrategyText.send_label(kind, route)
	_reason.text = "" if ok else String(preview.get("reason", ""))
	_reason.visible = not ok and available
	_send.tooltip_text = "" if ok else String(preview.get("reason", ""))

	if kind == "offering":
		_fill_ekur()
	UIKit.clear(_journeys)
	var block := journeys_block(destination_id)
	if block != null:
		_journeys.add_child(block)


func _fact(caption: String, value: String, value_color: Color = UITheme.SALT, minor: bool = false) -> Control:
	var row := UIKit.hbox(8)
	var label := UITheme.label(caption, UITheme.FONT_SMALL if minor else UITheme.FONT_SMALL + 1, UITheme.TEXT_DIM)
	label.custom_minimum_size = Vector2(250, 0)
	row.add_child(label)
	var text := UIKit.wrapped(value, UITheme.FONT_SMALL if minor else UITheme.FONT_SMALL + 1, value_color, UITheme.body(600))
	row.add_child(text)
	return row


func _fill_ekur() -> void:
	UIKit.clear(_ekur)
	var progress: Dictionary = StrategyText.ekur_progress(_region.ekur_standing())
	_ekur.add_child(UIKit.caption("The keeping of the Sacred Me", UITheme.LAPIS_PALE, UITheme.FONT_TINY + 1))
	var bar := ProgressBar.new()
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(0, 8)
	bar.max_value = 1.0
	bar.value = float(progress.get("fraction", 0.0))
	bar.add_theme_stylebox_override(&"background", UITheme.flat(UITheme.BASALT, UITheme.BASALT_EDGE, 1, 2, 0.0, 0.0))
	bar.add_theme_stylebox_override(&"fill", UITheme.flat(UITheme.LAPIS_LIGHT, Color.TRANSPARENT, 0, 2, 0.0, 0.0))
	_ekur.add_child(bar)
	_ekur.add_child(UIKit.wrapped(String(progress.get("text", "")), UITheme.FONT_SMALL, UITheme.TEXT_DIM))


## Journeys under way and the last homecomings ("" = every destination). Null when there is
## nothing to list. Also used by the overview of the regional map.
func journeys_block(only_destination: String = "", most_reports: int = 3) -> Control:
	if _region == null:
		return null
	var away: Array = []
	for expedition: Dictionary in _region.active_expeditions(sim):
		if only_destination == "" or String(expedition.get("destination", "")) == only_destination:
			away.append(expedition)
	var home: Array = []
	var reports: Array = _region.recent_reports()
	for i in range(reports.size() - 1, -1, -1):
		var report: Dictionary = reports[i]
		if only_destination == "" or String(report.get("destination", "")) == only_destination:
			home.append(report)
		if home.size() >= most_reports:
			break
	if away.is_empty() and home.is_empty():
		return null
	var box := _block("On the road and home again", &"expedition")
	for expedition: Dictionary in away:
		var row := UIKit.hbox(8)
		row.add_child(Icon.new(ROUTE_ICONS.get(String(expedition.get("route", "")), &"expedition"), 16, UITheme.LAPIS_PALE))
		var label := UITheme.label(String(expedition.get("name", "")), UITheme.FONT_SMALL + 1, UITheme.SALT, UITheme.body(600))
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		label.clip_text = true
		label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		row.add_child(label)
		row.add_child(UITheme.label(StrategyText.expedition_status(expedition), UITheme.FONT_SMALL, UITheme.LAPIS_PALE))
		box.add_child(row)
	for report: Dictionary in home:
		var row := UIKit.hbox(8)
		var good := bool(report.get("success", true))
		row.add_child(Icon.new(&"check" if good else &"warning", 16, UITheme.GOOD if good else UITheme.WARNING))
		var words := UIKit.vbox(0)
		words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var label := UITheme.label("%s%s%s" % [String(report.get("name", "")), UIText.DOT, UIText.date_text(int(report.get("day", 0)))], UITheme.FONT_SMALL + 1, UITheme.SALT, UITheme.body(600))
		label.clip_text = true
		label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		words.add_child(label)
		var gains := UITheme.label(StrategyText.report_gains(report), UITheme.FONT_SMALL, UITheme.TEXT_DIM)
		gains.clip_text = true
		gains.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		words.add_child(gains)
		row.add_child(words)
		var read := UIKit.button("Read", &"", _on_read.bind(int(report.get("id", 0))))
		read.focus_mode = Control.FOCUS_NONE
		read.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(read)
		box.add_child(row)
	return box.get_meta(&"panel")


# --- Handlers ------------------------------------------------------------------------------

func _on_cargo(value: float, resource_id: String) -> void:
	if value > 0.0:
		cargo[resource_id] = value
	else:
		cargo.erase(resource_id)
	if _cargo_notes.has(resource_id):
		(_cargo_notes[resource_id] as Label).add_theme_color_override(&"font_color", UITheme.WARNING if value > _in_store(resource_id) + 0.001 else UITheme.TEXT_DIM)
	_update_live()


func _on_escort(value: float, unit_id: String) -> void:
	if value > 0.0:
		escort[unit_id] = int(roundf(value))
	else:
		escort.erase(unit_id)
	_update_live()


func _on_send() -> void:
	send()


func _on_read(report_id: int) -> void:
	report_requested.emit(report_id)
