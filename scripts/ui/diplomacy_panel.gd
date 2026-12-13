extends VBoxContainer
## Diplomacy with one rival city (side panel of the regional map): who rules it, where the
## relation stands and where it is drifting and why, the Clay Contracts in force (renew /
## break, breaking asks first and spells out Utu's Disfavor), every contract that could be
## proposed with its terms, and the envoy.
##
## Reads sim.region only through its public methods; acts through propose_contract(),
## renew_contract() and break_contract(). The owner (region_screen.gd) refreshes it when the
## region signals a change.

const UITheme := preload("res://scripts/ui/ui_theme.gd")
const UIKit := preload("res://scripts/ui/ui_kit.gd")
const UIText := preload("res://scripts/ui/ui_text.gd")
const Icon := preload("res://scripts/ui/icon.gd")
const StrategyText := preload("res://scripts/ui/strategy_text.gd")
const RegionData := preload("res://scripts/sim/region_data.gd")
const Contracts := preload("res://scripts/sim/region_contracts.gd")

## The player asked to send an envoy with gifts to this city.
signal envoy_requested(city_id: String)
## Something happened that the sim does not announce itself (a tribute released).
signal notice(kind: StringName, text: String)

var sim
var city_id := ""
## Contract kind whose "break it?" question is showing ("" = none).
var confirming := ""

var _region: Object


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_theme_constant_override(&"separation", 8)


func bind(new_sim) -> void:
	sim = new_sim
	_region = new_sim.region if new_sim != null and new_sim.get("region") != null else null
	confirming = ""


func show_city(id: String) -> void:
	if id != city_id:
		confirming = ""
	city_id = id
	refresh()


func refresh() -> void:
	UIKit.clear(self)
	if _region == null or city_id == "":
		return
	var city: Dictionary = _region.city(StringName(city_id))
	if city.is_empty():
		return
	add_child(_head(city))
	add_child(_relation_block(city))
	add_child(_contracts_block(city))
	add_child(_offers_block(city))


# --- Actions (public so the demo and tests can drive them) -----------------------------------

func propose(kind: String) -> bool:
	if _region == null:
		return false
	return bool(_region.propose_contract(sim, StringName(city_id), StringName(kind)))


func renew(kind: String) -> bool:
	if _region == null:
		return false
	return bool(_region.renew_contract(sim, StringName(city_id), StringName(kind)))


## First call asks (shows the warning); `confirm_break()` does it.
func ask_break(kind: String) -> void:
	confirming = kind
	refresh()


func cancel_break() -> void:
	confirming = ""
	refresh()


func confirm_break() -> bool:
	if _region == null or confirming == "":
		return false
	var kind := confirming
	confirming = ""
	var free := bool(RegionData.contract_kind(kind).get("release_free", false))
	var done := bool(_region.break_contract(sim, StringName(city_id), StringName(kind)))
	if done and free:
		notice.emit(&"info", "%s is released from its tribute." % RegionData.city_name(city_id))
	refresh()
	return done


# --- Blocks --------------------------------------------------------------------------------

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


func _head(city: Dictionary) -> Control:
	var box := UIKit.vbox(3)
	var top := UIKit.hbox(10)
	var stance := String(city.get("stance", "neutral"))
	var color := StrategyText.stance_color(stance)
	top.add_child(UITheme.label(String(city.get("name", "")), UITheme.FONT_TITLE - 2, UITheme.SALT, UITheme.display(700)))
	var pill := PanelContainer.new()
	pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pill.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	pill.add_theme_stylebox_override(&"panel", UITheme.flat(Color(UITheme.BASALT, 0.9), Color(color, 0.7), 1, 10, 10.0, 2.0))
	pill.add_child(UIKit.caption("%s  %s" % [String(city.get("stance_name", stance.capitalize())), StrategyText.signed(float(city.get("relation", 0.0)))], color, UITheme.FONT_SMALL))
	top.add_child(pill)
	box.add_child(top)
	box.add_child(UITheme.label(StrategyText.city_byline(city), UITheme.FONT_SMALL, UITheme.GOLD))
	box.add_child(UIKit.wrapped(String(city.get("character", "")), UITheme.FONT_SMALL + 1, UITheme.TEXT_DIM, UITheme.body_italic()))
	for line: Array in _warnings(city):
		box.add_child(UIKit.wrapped(String(line[0]), UITheme.FONT_SMALL + 1, UITheme.kind_color(line[1]), UITheme.body(600)))
	return box


## [[text, tone]]: what the player must know about this city right now.
func _warnings(city: Dictionary) -> Array:
	var out: Array = []
	for raid: Dictionary in _region.foretold_raids(sim):
		if String(raid.get("city", "")) == city_id:
			out.append(["%s will come within %s. See the Muster (F4)." % [String(raid.get("name", "Its host")), UIText.span_text(int(raid.get("days_until", 0)))], &"crisis"])
	if bool(city.get("holds_weir", false)):
		out.append(["%s holds its weirs shut against you: less water comes down the river." % String(city.get("name", "")), &"warning"])
	if bool(city.get("raid_protected", false)):
		out.append(["Sworn in clay not to raid you.", &"good"])
	return out


func _relation_block(city: Dictionary) -> Control:
	var box := _block("Where you stand", &"diplomacy")
	var relation := float(city.get("relation", 0.0))
	var target := float(_region.relation_target(sim, StringName(city_id)))
	var stances: Array = _region.stances()

	var bar := Control.new()
	bar.name = "RelationBar"
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.custom_minimum_size = Vector2(0, 40)
	bar.draw.connect(_draw_relation_bar.bind(bar, relation, target, StrategyText.stance_bands(stances)))
	box.add_child(bar)

	var drift: Array = StrategyText.drift_text(relation, target, stances)
	box.add_child(UITheme.label(String(drift[0]), UITheme.FONT_SMALL + 1, UITheme.kind_color(drift[1]), UITheme.body(600)))
	var grid := GridContainer.new()
	grid.columns = 4
	grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	grid.add_theme_constant_override(&"h_separation", 10)
	grid.add_theme_constant_override(&"v_separation", 1)
	for factor: Dictionary in _region.relation_factors(sim, StringName(city_id)):
		var value := float(factor.get("value", 0.0))
		if roundf(value) == 0.0:
			continue
		var label := UITheme.label(String(factor.get("label", "")), UITheme.FONT_SMALL, UITheme.TEXT_DIM)
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		grid.add_child(label)
		var number := UITheme.label(StrategyText.signed(value), UITheme.FONT_SMALL, UITheme.GOOD if value > 0.0 else UITheme.WARNING, UITheme.numeric(700))
		number.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		number.custom_minimum_size = Vector2(34, 0)
		grid.add_child(number)
	if grid.get_child_count() % 4 != 0:
		grid.add_child(UIKit.gap(0))
		grid.add_child(UIKit.gap(0))
	box.add_child(grid)
	return box.get_meta(&"panel")


func _draw_relation_bar(bar: Control, relation: float, target: float, bands: Array) -> void:
	var w := bar.size.x
	var top := 14.0
	var height := 10.0
	var font := UITheme.caption()
	for band: Dictionary in bands:
		var from := float(band["from"]) * w
		var to := float(band["to"]) * w
		var color := StrategyText.stance_color(String(band["id"]))
		bar.draw_rect(Rect2(from + 1.0, top, maxf(1.0, to - from - 2.0), height), Color(color, 0.38))
		bar.draw_string(font, Vector2(from, top + height + 13.0), String(band["name"]).to_upper(), HORIZONTAL_ALIGNMENT_CENTER, to - from, 9, Color(color, 0.9))
	bar.draw_rect(Rect2(0.0, top, w, height), UITheme.BASALT_EDGE, false, 1.0)
	# Where it is heading: a hollow wedge under the groove; where it is: a gold marker above.
	var tx := StrategyText.relation_fraction(target) * w
	var x := StrategyText.relation_fraction(relation) * w
	if absf(tx - x) > 3.0:
		bar.draw_line(Vector2(x, top + height * 0.5), Vector2(tx, top + height * 0.5), Color(UITheme.SALT, 0.75), 2.0)
		var dir := 1.0 if tx > x else -1.0
		bar.draw_colored_polygon(PackedVector2Array([Vector2(tx, top + height * 0.5), Vector2(tx - 6.0 * dir, top), Vector2(tx - 6.0 * dir, top + height)]), UITheme.SALT)
	bar.draw_colored_polygon(PackedVector2Array([Vector2(x - 6.0, top - 9.0), Vector2(x + 6.0, top - 9.0), Vector2(x, top + 1.0)]), UITheme.GOLD_BRIGHT)
	bar.draw_line(Vector2(x, top), Vector2(x, top + height), UITheme.GOLD_BRIGHT, 2.0)


func _held(kind_filter: String = "") -> Array:
	var out: Array = []
	for rec: Dictionary in _region.active_contracts(sim):
		if String(rec.get("city", "")) == city_id and (kind_filter == "" or String(rec.get("kind", "")) == kind_filter):
			out.append(rec)
	return out


func _contracts_block(city: Dictionary) -> Control:
	var box := _block("Clay Contracts in force", &"decree")
	var held := _held()
	if held.is_empty():
		box.add_child(UIKit.wrapped("No tablet is sealed between you and %s." % String(city.get("name", "")), UITheme.FONT_SMALL + 1, UITheme.TEXT_DIM))
	for rec: Dictionary in held:
		box.add_child(_contract_row(city, rec))
	var disfavor := int(_region.disfavor_days_left(sim))
	if disfavor > 0:
		box.add_child(UIKit.wrapped("Utu's Disfavor lies on your scales for %s more: no Ensi will seal a new tablet with you until it lifts." % UIText.span_text(disfavor), UITheme.FONT_SMALL + 1, UITheme.CRISIS, UITheme.body(600)))
	return box.get_meta(&"panel")


func _contract_row(city: Dictionary, rec: Dictionary) -> Control:
	var kind := String(rec.get("kind", ""))
	var def := RegionData.contract_kind(kind)
	var free := bool(def.get("release_free", false))
	var column := UIKit.vbox(3)
	var row := UIKit.hbox(8)
	row.add_child(Icon.new(&"decree", 16, UITheme.GOLD_BRIGHT))
	var names := UIKit.vbox(0)
	names.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	names.add_child(UITheme.label(String(rec.get("name", kind)), UITheme.FONT_BODY, UITheme.SALT, UITheme.body(700)))
	var left := int(rec.get("days_left", -1))
	var detail := StrategyText.days_left_text(left)
	var terms: Dictionary = _region.contract_terms(sim, StringName(city_id), StringName(kind))
	var facts := StrategyText.terms_facts(terms)
	if not terms.get("pay", {}).is_empty() or not terms.get("receive", {}).is_empty():
		detail = "%s%s%s" % [facts[0], UIText.DOT, detail]
	names.add_child(UITheme.label(detail, UITheme.FONT_SMALL, UITheme.TEXT_DIM))
	row.add_child(names)

	var can_renew: Dictionary = _region.can_renew(sim, StringName(city_id), StringName(kind))
	var renew_key := UIKit.button("Renew", &"", _on_renew.bind(kind))
	renew_key.name = "Renew_" + kind
	renew_key.focus_mode = Control.FOCUS_NONE
	renew_key.disabled = not bool(can_renew.get("ok", false))
	renew_key.tooltip_text = "Seal it again for another term." if not renew_key.disabled else String(can_renew.get("reason", ""))
	renew_key.visible = left >= 0
	row.add_child(renew_key)
	var break_key := UIKit.button("Release" if free else "Break", &"" if free else &"DangerButton", ask_break.bind(kind))
	break_key.name = "Break_" + kind
	break_key.focus_mode = Control.FOCUS_NONE
	break_key.disabled = sim.outcome != &"" or confirming == kind
	row.add_child(break_key)
	column.add_child(row)
	if left >= 0 and not bool(can_renew.get("ok", false)) and left <= int(RegionData.contracts().get("renew_window_days", 180)):
		column.add_child(UIKit.wrapped(String(can_renew.get("reason", "")), UITheme.FONT_SMALL, UITheme.WARNING))
	if confirming == kind:
		column.add_child(_confirm_box(city, rec, free))
	return column


func _confirm_box(city: Dictionary, rec: Dictionary, free: bool) -> Control:
	var panel := PanelContainer.new()
	panel.name = "ConfirmBreak"
	var edge := UITheme.GOLD_DIM if free else UITheme.CRISIS
	panel.add_theme_stylebox_override(&"panel", UITheme.flat(Color("#2A1512") if not free else UITheme.GOLD_WASH, edge, 1, 3, 10.0, 8.0))
	var box := UIKit.vbox(6)
	panel.add_child(box)
	var city_name := String(city.get("name", ""))
	if free:
		box.add_child(UIKit.wrapped("Release %s from its tribute? The payments stop; %s will remember the mercy (relations +5). No oath is broken." % [city_name, city_name], UITheme.FONT_SMALL + 1, UITheme.SALT))
	else:
		box.add_child(UIKit.caption("Break a tablet sworn before Utu?", UITheme.CRISIS, UITheme.FONT_SMALL))
		var cfg: Dictionary = RegionData.contracts().get("disfavor", {})
		var days := int(roundf(float(cfg.get("days", 720)) * float(Contracts.patron(sim).get("disfavor_days_mult", 1.0))))
		box.add_child(UIKit.wrapped("The %s with %s would end today. %s" % [String(rec.get("name", "contract")), city_name, StrategyText.disfavor_warning(cfg, days, city_name)], UITheme.FONT_SMALL + 1, UITheme.SALT))
	var keys := UIKit.hbox(8)
	keys.add_child(UIKit.spacer())
	var keep := UIKit.button("Keep the oath" if not free else "Keep the tribute", &"", cancel_break)
	keep.name = "Keep"
	keep.focus_mode = Control.FOCUS_NONE
	keys.add_child(keep)
	var do_it := UIKit.button("Release %s" % city_name if free else "Break the tablet", &"" if free else &"DangerButton", _on_confirm_break)
	do_it.name = "Confirm"
	do_it.focus_mode = Control.FOCUS_NONE
	keys.add_child(do_it)
	box.add_child(keys)
	return panel


func _offers_block(city: Dictionary) -> Control:
	var box := _block("Propose in clay", &"petition")
	var city_name := String(city.get("name", ""))
	for def: Dictionary in _region.contract_kinds():
		var kind := String(def.get("id", ""))
		if _region.has_contract(StringName(city_id), StringName(kind)):
			continue
		box.add_child(_offer_row(kind, city_name))
	box.add_child(UITheme.h_rule())
	var envoy := UIKit.hbox(8)
	var words := UIKit.vbox(0)
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	words.add_child(UITheme.label("An envoy with gifts", UITheme.FONT_BODY, UITheme.SALT, UITheme.body(700)))
	words.add_child(UIKit.wrapped("Silver and barley carried to %s's court warm the relation at once." % String(city.get("ensi", "the Ensi")), UITheme.FONT_SMALL, UITheme.TEXT_DIM))
	envoy.add_child(words)
	var send := UIKit.button("Send an envoy", &"LapisButton", _on_envoy)
	send.name = "Envoy"
	send.focus_mode = Control.FOCUS_NONE
	send.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var dest: Dictionary = _region.destination(sim, StringName(city_id))
	if not dest.is_empty() and not bool(dest.get("available", true)):
		send.tooltip_text = String(dest.get("unavailable_reason", ""))
	envoy.add_child(send)
	box.add_child(envoy)
	return box.get_meta(&"panel")


func _offer_row(kind: String, city_name: String) -> Control:
	var terms: Dictionary = _region.contract_terms(sim, StringName(city_id), StringName(kind))
	var can: Dictionary = _region.can_propose(sim, StringName(city_id), StringName(kind))
	var ok := bool(can.get("ok", false))
	var row := UIKit.hbox(8)
	var words := UIKit.vbox(0)
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	words.add_child(UITheme.label(String(terms.get("name", kind)), UITheme.FONT_BODY, UITheme.SALT if ok else UITheme.TEXT_DIM, UITheme.body(700)))
	var hint := String(terms.get("hint", "")).format({"city": city_name})
	if hint == "":
		hint = String(terms.get("description", ""))
	words.add_child(UIKit.wrapped(hint, UITheme.FONT_SMALL, UITheme.TEXT_DIM))
	words.add_child(UIKit.wrapped(UIText.DOT.join(StrategyText.terms_facts(terms)), UITheme.FONT_SMALL, UITheme.GOLD if ok else UITheme.TEXT_FAINT))
	if not ok:
		var why := UIKit.wrapped(String(can.get("reason", "")), UITheme.FONT_SMALL, UITheme.WARNING)
		why.name = "Reason"
		words.add_child(why)
	row.add_child(words)
	var key := UIKit.button("Propose", &"LapisButton" if ok else &"", _on_propose.bind(kind))
	key.name = "Propose_" + kind
	key.focus_mode = Control.FOCUS_NONE
	key.disabled = not ok
	key.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	key.tooltip_text = String(terms.get("description", "")) if ok else String(can.get("reason", ""))
	row.add_child(key)
	return row


func _on_propose(kind: String) -> void:
	propose(kind)


func _on_renew(kind: String) -> void:
	renew(kind)


func _on_confirm_break() -> void:
	confirm_break()


func _on_envoy() -> void:
	envoy_requested.emit(city_id)
