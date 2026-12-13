extends "res://scripts/ui/screen_panel.gd"
## The Muster: the army at a glance. The ledger on the left counts the soldiers against the
## cap, the daily upkeep, the city's defence with its parts, the drill yard, the Temple
## Infirmary and the battles fought; the cards on the right hold one unit each (stats,
## counters, numbers, cost, what blocks recruiting) with the recruit and disband keys.
##
## Reads `sim.military` (scripts/sim/military.gd): all_units, unit_status, can_recruit,
## recruit_cost, recruit, disband, soldiers_total, soldiers_fit, max_soldiers, free_citizens,
## daily_upkeep, defense_breakdown (which rates defense_strength), emergency_levy, training,
## wounded, battle_log, last_battle, battles_won / battles_lost; `sim.region.foretold_raids`
## and `sim.infirmary_coverage`. Reacts to roster_changed, battle_fought and the stores.

const UIText := preload("res://scripts/ui/ui_text.gd")
const UIUtil := preload("res://scripts/ui/ui_util.gd")
const Icon := preload("res://scripts/ui/icon.gd")
const StrategyText := preload("res://scripts/ui/strategy_text.gd")
const EconomyText := preload("res://scripts/ui/economy_text.gd")
const CombatResolver := preload("res://scripts/sim/combat_resolver.gd")
const Raids := preload("res://scripts/sim/rival_raids.gd")

const LEDGER_WIDTH := 316.0
const CARD_WIDTH := 548.0
const CARD_HEIGHT := 164.0
const MAX_QUEUE_ROWS := 4
const MAX_LOG_ROWS := 4

## The ruler asks to read a battle's stele (the report is `sim.military.last_battle`).
signal battle_requested(report: Dictionary)

var sim
var _army: Object                ## sim.military
var _region: Object              ## sim.region
var _ledger: VBoxContainer
var _grid: GridContainer
var _cards: Dictionary = {}      ## unit id -> { panel, badges, status, recruit, recruit5, disband }
var _levy_card: Dictionary = {}
var _styles: Dictionary = {}
var _dirty := false


func _init() -> void:
	super()
	var box := build_frame(&"ScreenPanel", Vector2(1480, 0), "Erin: the spears of the city", "The Muster")
	box.add_theme_constant_override(&"separation", 10)
	box.add_child(UIKit.diamond_rule(UITheme.GOLD_DIM))

	_styles = {
		&"serving": UITheme.flat(UITheme.BASALT_RAISED, UITheme.GOLD_DIM, 1, 3, 10.0, 7.0),
		&"ready": UITheme.flat(Color(UITheme.BASALT_RAISED, 0.75), UITheme.BASALT_EDGE.lightened(0.12), 1, 3, 10.0, 7.0),
		&"blocked": UITheme.flat(Color(UITheme.BASALT, 0.7), UITheme.BASALT_EDGE, 1, 3, 10.0, 7.0),
	}

	var body := UIKit.hbox(16)
	box.add_child(body)
	_ledger = UIKit.vbox(8)
	_ledger.custom_minimum_size = Vector2(LEDGER_WIDTH, 0)
	body.add_child(_ledger)
	_grid = GridContainer.new()
	_grid.columns = 2
	_grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_grid.add_theme_constant_override(&"h_separation", 8)
	_grid.add_theme_constant_override(&"v_separation", 8)
	body.add_child(_grid)
	set_process(false)


func bind(new_sim) -> void:
	var new_army: Object = new_sim.military if new_sim != null and new_sim.get("military") != null else null
	UIUtil.swap_signals(_army, new_army, {&"roster_changed": mark_dirty, &"battle_fought": _on_battle_fought})
	UIUtil.swap_signals(sim, new_sim, {&"resources_changed": mark_dirty, &"population_changed": _on_population_changed})
	sim = new_sim
	_army = new_army
	_region = new_sim.region if new_sim != null and new_sim.get("region") != null else null
	_build_cards()
	if is_open():
		close()


func _on_open() -> void:
	refresh()


func mark_dirty() -> void:
	if is_open():
		_dirty = true
		set_process(true)


func _on_battle_fought(_report: Dictionary) -> void:
	mark_dirty()


func _on_population_changed(_population: int) -> void:
	mark_dirty()


func _process(_delta: float) -> void:
	set_process(false)
	if _dirty and is_open():
		refresh()


# --- Unit cards ----------------------------------------------------------------------------

func _build_cards() -> void:
	UIKit.clear(_grid)
	_cards.clear()
	_levy_card = {}
	if _army == null:
		return
	var units: Array = _army.all_units()
	for def: Dictionary in units:
		_grid.add_child(_unit_card(def, units))
	_grid.add_child(_citizen_levy_card(units))


func _card_shell(def: Dictionary, units: Array, refs: Dictionary) -> VBoxContainer:
	var id := String(def.get("id", ""))
	var panel := PanelContainer.new()
	panel.name = "Unit_" + id
	panel.mouse_filter = Control.MOUSE_FILTER_PASS
	panel.custom_minimum_size = Vector2(CARD_WIDTH, CARD_HEIGHT)
	panel.add_theme_stylebox_override(&"panel", _styles[&"ready"])
	refs["panel"] = panel
	var box := UIKit.vbox(5)
	panel.add_child(box)

	var head := UIKit.hbox(9)
	head.add_child(Icon.new(StrategyText.unit_icon(id), 34))
	var titles := UIKit.vbox(-3)
	titles.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	titles.add_child(UITheme.label(String(def.get("name", id)), UITheme.FONT_BODY + 1, UITheme.SALT, UITheme.body(700)))
	titles.add_child(UITheme.label(StrategyText.unit_subtitle(def), UITheme.FONT_TINY + 1, UITheme.TEXT_DIM, UITheme.body_italic()))
	head.add_child(titles)
	var badges := UIKit.hbox(5)
	badges.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(badges)
	refs["badges"] = badges
	box.add_child(head)

	var middle := UIKit.hbox(10)
	var role := UIKit.wrapped(String(def.get("role", "")), UITheme.FONT_TINY + 1, UITheme.TEXT_DIM)
	role.custom_minimum_size = Vector2(0, 58)
	role.add_theme_constant_override(&"line_spacing", 0)
	middle.add_child(role)
	var facts := UIKit.vbox(2)
	facts.custom_minimum_size = Vector2(232, 0)
	var stats := UIKit.hbox(0)
	for cell: Array in StrategyText.stat_cells(def):
		var column := UIKit.vbox(-3)
		column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var strong := float(cell[3]) > 0.0
		var caption := UIKit.caption(String(cell[0]), UITheme.TEXT_FAINT if not strong else UITheme.GOLD_DIM.lightened(0.2), 9)
		caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		caption.tooltip_text = String(cell[2])
		column.add_child(caption)
		var value := UITheme.label(String(cell[1]), UITheme.FONT_SMALL + 1, UITheme.SALT if strong else UITheme.TEXT_FAINT, UITheme.numeric(700))
		value.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		column.add_child(value)
		stats.add_child(column)
	facts.add_child(stats)
	facts.add_child(_counter_line("Beats", StrategyText.name_list(StrategyText.beats(def, units), "no one in particular"), UITheme.GOOD))
	facts.add_child(_counter_line("Fears", StrategyText.name_list(StrategyText.fears(def, units), "no one in particular"), Color("#E79A86")))
	middle.add_child(facts)
	box.add_child(middle)
	return box


func _counter_line(caption: String, names: String, color: Color) -> Control:
	var row := UIKit.hbox(6)
	var head := UIKit.caption(caption, color, 9)
	head.custom_minimum_size = Vector2(36, 0)
	row.add_child(head)
	var label := UITheme.label(names, UITheme.FONT_TINY + 1, UITheme.SALT)
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.clip_text = true
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	label.tooltip_text = "%s: %s" % [caption, names]
	row.add_child(label)
	return row


func _unit_card(def: Dictionary, units: Array) -> PanelContainer:
	var id := String(def.get("id", ""))
	var refs := {}
	var box := _card_shell(def, units, refs)

	var price := UIKit.hbox(8)
	var cost := UITheme.label(StrategyText.cost_line(def.get("cost", {}), int(def.get("training_days", 0))), UITheme.FONT_TINY + 1, UITheme.SALT, UITheme.numeric(600))
	cost.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cost.clip_text = true
	price.add_child(Icon.new(&"silver", 12))
	price.add_child(cost)
	var upkeep_text := StrategyText.upkeep_line(def.get("upkeep", {}))
	var upkeep := UITheme.label(("keeps " + upkeep_text) if upkeep_text != "" else "no upkeep", UITheme.FONT_TINY + 1, UITheme.TEXT_DIM, UITheme.numeric(500))
	price.add_child(upkeep)
	box.add_child(price)

	var foot := UIKit.hbox(6)
	var status := UIKit.wrapped("", UITheme.FONT_TINY + 1, UITheme.WARNING, UITheme.body(600))
	status.custom_minimum_size = Vector2(0, 30)
	status.add_theme_constant_override(&"line_spacing", 0)
	status.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	foot.add_child(status)
	refs["status"] = status
	var recruit := UIKit.button("Recruit", &"LapisButton", _on_recruit.bind(id, 1))
	recruit.name = "Recruit"
	recruit.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	foot.add_child(recruit)
	refs["recruit"] = recruit
	var recruit5 := UIKit.button(UIText.TIMES + "5", &"LapisButton", _on_recruit.bind(id, 5))
	recruit5.name = "Recruit5"
	recruit5.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	foot.add_child(recruit5)
	refs["recruit5"] = recruit5
	var disband := UIKit.button("Disband", &"", _on_disband.bind(id))
	disband.name = "Disband"
	disband.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	disband.tooltip_text = "Send one unit home to the workforce. Nothing is refunded."
	foot.add_child(disband)
	refs["disband"] = disband
	box.add_child(foot)
	_cards[id] = refs
	return refs["panel"]


## The eighth card: the citizens who take up spears when the horns sound. Not recruitable.
func _citizen_levy_card(units: Array) -> PanelContainer:
	var def := CombatResolver.unit_def(CombatResolver.EMERGENCY_LEVY_ID)
	var refs := {}
	var box := _card_shell(def, units, refs)
	var note := UIKit.wrapped("", UITheme.FONT_TINY + 1, UITheme.LAPIS_PALE, UITheme.body(600))
	note.custom_minimum_size = Vector2(0, 48)
	note.add_theme_constant_override(&"line_spacing", 0)
	box.add_child(note)
	refs["status"] = note
	(refs["panel"] as PanelContainer).add_theme_stylebox_override(&"panel", UITheme.flat(Color(UITheme.LAPIS_DEEP, 0.55), Color(UITheme.LAPIS_LIGHT, 0.45), 1, 3, 10.0, 7.0))
	_levy_card = refs
	return refs["panel"]


# --- Refresh -------------------------------------------------------------------------------

func refresh() -> void:
	_dirty = false
	if sim == null or _army == null:
		return
	for id: String in _cards:
		_refresh_card(id, _cards[id])
	_refresh_levy_card()
	_refresh_ledger()


func _refresh_card(unit_id: String, refs: Dictionary) -> void:
	var status: Dictionary = _army.unit_status(sim, StringName(unit_id))
	if status.is_empty():
		return
	var serving := int(status.get("fit", 0)) + int(status.get("wounded", 0)) + int(status.get("training", 0))
	var can := bool(status.get("can_recruit", false))
	var over: bool = sim.outcome != &""
	var style_id: StringName = &"serving" if serving > 0 else (&"ready" if can else &"blocked")
	(refs["panel"] as PanelContainer).add_theme_stylebox_override(&"panel", _styles[style_id])

	var badges: HBoxContainer = refs["badges"]
	UIKit.clear(badges)
	for badge: Array in StrategyText.count_badges(status):
		badges.add_child(_badge(String(badge[0]), badge[1], serving > 0))

	var label: Label = refs["status"]
	var five: Dictionary = _army.can_recruit(sim, StringName(unit_id), 5)
	if over:
		label.text = "The reign has ended."
		label.add_theme_color_override(&"font_color", UITheme.TEXT_DIM)
	elif not can:
		label.text = String(status.get("reason", ""))
		label.add_theme_color_override(&"font_color", UITheme.WARNING)
	else:
		label.text = "Ready to be called up." if bool(five["ok"]) else "Ready, one at a time. For five: %s" % String(five["reason"])
		label.add_theme_color_override(&"font_color", UITheme.GOOD if bool(five["ok"]) else UITheme.TEXT_DIM)
	(refs["recruit"] as Button).disabled = over or not can
	(refs["recruit5"] as Button).disabled = over or not bool(five["ok"])
	(refs["recruit5"] as Button).tooltip_text = "" if bool(five["ok"]) else String(five["reason"])
	(refs["disband"] as Button).disabled = over or int(status.get("fit", 0)) + int(status.get("training", 0)) < 1


func _refresh_levy_card() -> void:
	if _levy_card.is_empty():
		return
	var levy: int = _army.emergency_levy(sim)
	var badges: HBoxContainer = _levy_card["badges"]
	UIKit.clear(badges)
	badges.add_child(_badge("%d would answer" % levy, &"training", levy > 0))
	var note: Label = _levy_card["status"]
	if levy > 0:
		note.text = "Not recruited and never paid: when the city is attacked, %s take up spears beside the garrison, enough to man the walls with one citizen in seven. Their wounded simply go home." % StrategyText.plural(levy, "citizen")
	else:
		note.text = "The garrison already outnumbers any levy the city could raise: no citizen need leave the fields when the horns sound."


func _badge(text: String, tone: StringName, lit: bool) -> Control:
	var color := UITheme.GOLD_BRIGHT
	match tone:
		&"wounded":
			color = Color("#E79A86")
		&"training":
			color = UITheme.LAPIS_PALE
	if tone == &"fit" and not lit:
		color = UITheme.TEXT_FAINT
	var pill := PanelContainer.new()
	pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pill.add_theme_stylebox_override(&"panel", UITheme.flat(Color(UITheme.BASALT, 0.85), Color(color, 0.55), 1, 9, 8.0, 1.0))
	pill.add_child(UITheme.label(text, UITheme.FONT_TINY + 1, color, UITheme.numeric(700)))
	return pill


# --- Ledger --------------------------------------------------------------------------------

func _refresh_ledger() -> void:
	UIKit.clear(_ledger)
	_ledger.add_child(_under_arms_block())
	_ledger.add_child(_defence_block())
	_ledger.add_child(_yard_block())
	_ledger.add_child(_battles_block())


func _block(title: String, icon_id: StringName) -> VBoxContainer:
	var panel := PanelContainer.new()
	panel.theme_type_variation = &"InsetPanel"
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var box := UIKit.vbox(4)
	panel.add_child(box)
	var head := UIKit.hbox(6)
	head.add_child(Icon.new(icon_id, 16))
	head.add_child(UIKit.caption(title, UITheme.GOLD, UITheme.FONT_TINY + 1))
	box.add_child(head)
	box.set_meta(&"panel", panel)
	return box


func _fact(text: String, value: String, color: Color = UITheme.SALT, value_color: Color = UITheme.SALT) -> Control:
	var row := UIKit.hbox(8)
	var label := UIKit.wrapped(text, UITheme.FONT_SMALL, color)
	row.add_child(label)
	if value != "":
		var number := UITheme.label(value, UITheme.FONT_SMALL + 1, value_color, UITheme.numeric(700))
		number.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		row.add_child(number)
	return row


func _under_arms_block() -> Control:
	var box := _block("Under arms", &"muster")
	var total: int = _army.soldiers_total()
	var cap: int = _army.max_soldiers(sim)
	var free: int = _army.free_citizens(sim)
	var head := UIKit.hbox(8)
	head.add_child(UITheme.label("%d" % total, 24, UITheme.GOLD_BRIGHT, UITheme.numeric(700)))
	var of := UITheme.label("of %d who may bear arms" % cap, UITheme.FONT_SMALL, UITheme.TEXT_DIM)
	of.size_flags_vertical = Control.SIZE_SHRINK_END
	head.add_child(of)
	box.add_child(head)
	var bar := ProgressBar.new()
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.show_percentage = false
	bar.max_value = maxf(1.0, float(cap))
	bar.value = float(total)
	bar.custom_minimum_size = Vector2(0, 6)
	box.add_child(bar)
	var fit: int = _army.soldiers_fit()
	var hurt := CombatResolver.men_in(_army.wounded)
	var parts := PackedStringArray(["%d ready" % fit])
	if hurt > 0:
		parts.append("%d wounded" % hurt)
	if total - fit - hurt > 0:
		parts.append("%d drilling" % (total - fit - hurt))
	box.add_child(UITheme.label(UIText.DOT.join(parts), UITheme.FONT_SMALL, UITheme.SALT, UITheme.numeric(600)))
	var spare := UIKit.wrapped("", UITheme.FONT_SMALL, UITheme.TEXT_DIM)
	if free > 0:
		spare.text = "%s can still be called up from %d." % [StrategyText.plural(free, "more citizen"), int(sim.population)]
	else:
		spare.text = "No more citizens can be spared: one in four of %d already bears arms." % int(sim.population)
		spare.add_theme_color_override(&"font_color", UITheme.WARNING)
	box.add_child(spare)
	var upkeep := StrategyText.goods(_army.daily_upkeep(sim), true)
	box.add_child(UITheme.h_rule())
	box.add_child(_fact("Daily upkeep", (upkeep + " a day") if upkeep != "" else "nothing yet", UITheme.TEXT_DIM))
	# Pay and rations in arrears (sim.upkeep_report): soldiers start to desert.
	if sim.has_method(&"upkeep_report"):
		var arrears := EconomyText.army_arrears(sim.upkeep_report())
		if arrears != "":
			var warning := UIKit.wrapped(arrears, UITheme.FONT_SMALL, UITheme.WARNING)
			warning.name = "Arrears"
			box.add_child(warning)
	return box.get_meta(&"panel")


func _defence_block() -> Control:
	var box := _block("City defence", &"rampart")
	var breakdown: Dictionary = _army.defense_breakdown(sim)
	var total := float(breakdown.get("total", 0.0))
	var head := UIKit.hbox(8)
	head.add_child(UITheme.label(str(int(roundf(total))), 24, UITheme.GOLD_BRIGHT, UITheme.numeric(700)))
	var note := UIKit.wrapped("the strongest raid the city would throw back today", UITheme.FONT_TINY + 1, UITheme.TEXT_DIM)
	note.add_theme_constant_override(&"line_spacing", 0)
	head.add_child(note)
	box.add_child(head)
	for row: Dictionary in StrategyText.defence_rows(breakdown):
		var line := UIKit.hbox(7)
		var icon := Icon.new(row["icon"], 18, UITheme.TEXT_DIM)
		icon.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		line.add_child(icon)
		var texts := UIKit.vbox(-3)
		texts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		texts.add_child(UITheme.label(String(row["label"]), UITheme.FONT_SMALL, UITheme.SALT, UITheme.body(600)))
		var detail := UIKit.wrapped(String(row["detail"]), UITheme.FONT_TINY + 1, UITheme.TEXT_DIM)
		detail.add_theme_constant_override(&"line_spacing", 0)
		texts.add_child(detail)
		line.add_child(texts)
		var value := UITheme.label(String(row["value"]), UITheme.FONT_SMALL + 1, UITheme.SALT, UITheme.numeric(700))
		value.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		line.add_child(value)
		box.add_child(line)
	for raid: Dictionary in _foretold():
		box.add_child(UITheme.h_rule(Color(UITheme.CRISIS, 0.5)))
		var strength := Raids.city_strength(sim, String(raid.get("city", "")))
		var warn := UIKit.wrapped("%s will come within %s, rated about %d." % [String(raid.get("name", "A raid")), UIText.span_text(int(raid.get("days_until", 0))), int(roundf(strength))], UITheme.FONT_SMALL, Color("#F6D2C8"), UITheme.body(600))
		box.add_child(warn)
		var outlook := StrategyText.raid_outlook(total, strength)
		box.add_child(UIKit.wrapped(String(outlook[0]), UITheme.FONT_SMALL, UITheme.kind_color(outlook[1]), UITheme.body(600)))
	return box.get_meta(&"panel")


func _foretold() -> Array:
	if _region == null or not _region.has_method(&"foretold_raids"):
		return []
	return _region.foretold_raids(sim)


## The drill yard (recruits in training) and the Temple Infirmary share a block.
func _yard_block() -> Control:
	var box := _block("Drill yard and infirmary", &"infirmary")
	var rows := StrategyText.training_rows(_army.training, _army.all_units())
	if rows.is_empty():
		box.add_child(UITheme.label("No recruits are drilling.", UITheme.FONT_SMALL, UITheme.TEXT_DIM))
	for i in mini(rows.size(), MAX_QUEUE_ROWS):
		var row: Dictionary = rows[i]
		box.add_child(_fact("%d %s %s" % [int(row["count"]), UIText.TIMES, String(row["name"])], UIText.span_text(int(row["days_left"])), UITheme.LAPIS_PALE, UITheme.LAPIS_PALE))
	if rows.size() > MAX_QUEUE_ROWS:
		box.add_child(UITheme.label("and %d more batches" % (rows.size() - MAX_QUEUE_ROWS), UITheme.FONT_TINY + 1, UITheme.TEXT_DIM))
	box.add_child(UITheme.h_rule())
	var hurt := CombatResolver.men_in(_army.wounded)
	var coverage := clampf(float(sim.infirmary_coverage()), 0.0, 1.0)
	if hurt <= 0:
		box.add_child(UITheme.label("No wounded lie in the infirmary.", UITheme.FONT_SMALL, UITheme.TEXT_DIM))
	else:
		var names := {}
		for def: Dictionary in _army.all_units():
			names[String(def.get("id", ""))] = StrategyText.unit_short(def)
		box.add_child(_fact("Wounded: " + StrategyText.units_text(_army.wounded, names), StrategyText.plural(hurt, "man", "men"), Color("#E79A86"), Color("#E79A86")))
	var care := UIKit.wrapped("", UITheme.FONT_TINY + 1, UITheme.TEXT_DIM)
	care.add_theme_constant_override(&"line_spacing", 0)
	if coverage >= 0.995:
		care.text = "The healers of the Temple Infirmary reach every bed: the wounded mend three times as fast and none die."
	elif coverage > 0.0:
		care.text = "The healers reach %s of the wounded; the rest mend slowly and some will die." % StrategyText.percent(coverage)
		care.add_theme_color_override(&"font_color", UITheme.WARNING)
	else:
		care.text = "No staffed Temple Infirmary: the wounded mend slowly and some will die untended."
		care.add_theme_color_override(&"font_color", UITheme.WARNING if hurt > 0 else UITheme.TEXT_DIM)
	box.add_child(care)
	return box.get_meta(&"panel")


func _battles_block() -> Control:
	var box := _block("Battles", &"battle")
	var won := int(_army.battles_won)
	var lost := int(_army.battles_lost)
	if won + lost <= 0:
		box.add_child(UIKit.wrapped("No host has yet come against the city.", UITheme.FONT_SMALL, UITheme.TEXT_DIM))
		return box.get_meta(&"panel")
	box.add_child(_fact("%s held%s%d lost" % [StrategyText.plural(won, "battle"), UIText.DOT, lost], "", UITheme.SALT))
	var log: Array = _army.battle_log
	var shown := 0
	for i in range(log.size() - 1, -1, -1):
		if shown >= MAX_LOG_ROWS:
			break
		var entry: Dictionary = log[i]
		var line := UITheme.label(StrategyText.log_line(entry), UITheme.FONT_TINY + 1, UITheme.GOOD if bool(entry.get("won", false)) else Color("#E79A86"))
		line.clip_text = true
		line.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		line.mouse_filter = Control.MOUSE_FILTER_PASS
		line.tooltip_text = String(entry.get("text", ""))
		box.add_child(line)
		shown += 1
	if not (_army.last_battle as Dictionary).is_empty():
		var read := UIKit.button("Read the stele of the last battle", &"", _on_read_stele)
		read.name = "ReadStele"
		box.add_child(read)
	return box.get_meta(&"panel")


# --- Actions -------------------------------------------------------------------------------

func _on_recruit(unit_id: String, count: int) -> void:
	recruit(unit_id, count)


## Calls up `count` units of a type. Returns whether the muster accepted the order.
func recruit(unit_id: String, count: int = 1) -> bool:
	if sim == null or _army == null:
		return false
	var ok: bool = _army.recruit(sim, StringName(unit_id), count)
	refresh()
	return ok


func _on_disband(unit_id: String) -> void:
	disband(unit_id)


func disband(unit_id: String, count: int = 1) -> bool:
	if sim == null or _army == null:
		return false
	var ok: bool = _army.disband(sim, StringName(unit_id), count)
	refresh()
	return ok


func _on_read_stele() -> void:
	if _army != null and not (_army.last_battle as Dictionary).is_empty():
		battle_requested.emit(_army.last_battle)
