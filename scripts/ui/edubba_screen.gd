extends "res://scripts/ui/screen_panel.gd"
## The Edubba tech tree: four schools side by side, four tiers each (data/techs.json through
## sim.techs). Cards show whether a teaching is inscribed, being studied (with its progress),
## ready or still sealed; the ledger under the tree explains the selected tablet and holds
## the one action: study it, switch to it, or set the current tablet aside.

const UIText := preload("res://scripts/ui/ui_text.gd")
const UIUtil := preload("res://scripts/ui/ui_util.gd")
const Icon := preload("res://scripts/ui/icon.gd")

const CARD_SIZE := Vector2(286, 84)
const INSCRIBED := &"inscribed"
const STUDYING := &"studying"
const READY := &"ready"
const SEALED := &"sealed"

var sim
var selected := ""               ## tech id shown in the ledger
var _tree: Object                ## sim.techs
var _stock_label: Label
var _rate_label: Label
var _current_label: Label
var _columns: HBoxContainer
var _cards: Dictionary = {}      ## tech id -> Button
var _detail_name: Label
var _detail_school: Label
var _detail_text: Label
var _detail_hint: Label
var _detail_state: Label
var _detail_button: Button
var _detail_bar: ProgressBar
var _styles: Dictionary = {}


func _init() -> void:
	super()
	var box := build_frame(&"ScreenPanel", Vector2(1250, 0), "The Tablet House", "Edubba: The Cuneiform Teachings")
	box.add_theme_constant_override(&"separation", 10)

	var ledger := UIKit.hbox(8)
	ledger.add_child(Icon.new(&"insight", 22))
	_stock_label = UITheme.label("", UITheme.FONT_NUM, UITheme.SALT, UITheme.numeric(700))
	ledger.add_child(_stock_label)
	_rate_label = UITheme.label("", UITheme.FONT_BODY, UITheme.TEXT_DIM, UITheme.numeric(600))
	ledger.add_child(_rate_label)
	ledger.add_child(UITheme.v_rule())
	_current_label = UITheme.label("", UITheme.FONT_BODY, UITheme.SALT, UITheme.body(600))
	_current_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_current_label.clip_text = true
	ledger.add_child(_current_label)
	box.add_child(ledger)
	box.add_child(UIKit.diamond_rule(UITheme.GOLD_DIM))

	_styles = {
		INSCRIBED: UITheme.flat(UITheme.GOLD_WASH, UITheme.GOLD, 1, 3, 10.0, 7.0),
		STUDYING: UITheme.flat(UITheme.LAPIS.darkened(0.45), UITheme.LAPIS_LIGHT, 1, 3, 10.0, 7.0),
		READY: UITheme.flat(UITheme.BASALT_RAISED, UITheme.GOLD_DIM, 1, 3, 10.0, 7.0),
		SEALED: UITheme.flat(Color(UITheme.BASALT, 0.7), UITheme.BASALT_EDGE, 1, 3, 10.0, 7.0),
	}

	_columns = UIKit.hbox(18)
	box.add_child(_columns)

	var detail := PanelContainer.new()
	detail.theme_type_variation = &"InsetPanel"
	detail.mouse_filter = Control.MOUSE_FILTER_IGNORE
	detail.custom_minimum_size = Vector2(0, 122)
	box.add_child(detail)
	var detail_row := UIKit.hbox(18)
	detail.add_child(detail_row)
	var texts := UIKit.vbox(3)
	texts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	detail_row.add_child(texts)
	var head := UIKit.hbox(10)
	_detail_name = UITheme.label("", UITheme.FONT_HEADING, UITheme.GOLD_BRIGHT, UITheme.display(700))
	head.add_child(_detail_name)
	_detail_school = UITheme.label("", UITheme.FONT_SMALL, UITheme.TEXT_DIM, UITheme.body_italic())
	head.add_child(_detail_school)
	texts.add_child(head)
	_detail_text = UIKit.wrapped("", UITheme.FONT_BODY - 1, UITheme.SALT)
	texts.add_child(_detail_text)
	_detail_hint = UIKit.wrapped("", UITheme.FONT_BODY - 1, UITheme.GOLD, UITheme.body(700))
	texts.add_child(_detail_hint)

	var action := UIKit.vbox(6)
	action.custom_minimum_size = Vector2(290, 0)
	action.alignment = BoxContainer.ALIGNMENT_CENTER
	detail_row.add_child(action)
	_detail_state = UIKit.wrapped("", UITheme.FONT_SMALL + 1, UITheme.TEXT_DIM, UITheme.body(600))
	action.add_child(_detail_state)
	_detail_bar = ProgressBar.new()
	_detail_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_detail_bar.show_percentage = false
	_detail_bar.max_value = 1.0
	_detail_bar.step = 0.001
	_detail_bar.custom_minimum_size = Vector2(0, 7)
	action.add_child(_detail_bar)
	_detail_button = UIKit.button("", &"LapisButton", _on_action_pressed)
	_detail_button.name = "Action"
	action.add_child(_detail_button)


func bind(new_sim) -> void:
	var new_tree: Object = new_sim.techs if new_sim != null and new_sim.get("techs") != null else null
	UIUtil.swap_signals(_tree, new_tree, {
		&"tech_researched": _on_tree_changed,
		&"research_started": _on_tree_changed,
	})
	UIUtil.swap_signals(sim, new_sim, {&"resources_changed": _on_resources_changed})
	sim = new_sim
	_tree = new_tree
	selected = ""
	_build_tree()
	if is_open():
		close()


func _on_open() -> void:
	if _tree == null:
		return
	if selected == "" or _tree.tech(StringName(selected)).is_empty():
		selected = _default_selection()
	refresh()


func _default_selection() -> String:
	if _tree.current != &"":
		return String(_tree.current)
	for def: Dictionary in _tree.all_techs():
		if _tree.can_research(sim, StringName(String(def.get("id", "")))):
			return String(def.get("id", ""))
	var all: Array = _tree.all_techs()
	return String(all[0].get("id", "")) if not all.is_empty() else ""


# --- Tree ----------------------------------------------------------------------------------

func _build_tree() -> void:
	UIKit.clear(_columns)
	_cards.clear()
	if _tree == null:
		return
	var by_school: Dictionary = _tree.techs_by_school()
	for school: Dictionary in _tree.schools():
		var column := UIKit.vbox(0)
		column.custom_minimum_size = Vector2(CARD_SIZE.x, 0)
		column.add_child(UITheme.label(String(school.get("name", "")), UITheme.FONT_HEADING, UITheme.GOLD_BRIGHT, UITheme.display(700)))
		column.add_child(UITheme.label(String(school.get("patron", "")), UITheme.FONT_SMALL, UITheme.LAPIS_PALE, UITheme.body_italic()))
		var blurb := UIKit.wrapped(String(school.get("description", "")), UITheme.FONT_SMALL, UITheme.TEXT_DIM)
		blurb.custom_minimum_size = Vector2(CARD_SIZE.x, 34)
		column.add_child(blurb)
		column.add_child(UIKit.gap(0, 6))
		var first := true
		for def: Dictionary in by_school.get(String(school.get("id", "")), []):
			if not first:
				column.add_child(_connector())
			first = false
			var card := _card(def)
			column.add_child(card)
			_cards[String(def.get("id", ""))] = card
		_columns.add_child(column)


## Short stem joining two tiers of a school.
func _connector() -> Control:
	var stem := Control.new()
	stem.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stem.custom_minimum_size = Vector2(0, 12)
	stem.draw.connect(func() -> void:
		var x := 26.0
		stem.draw_line(Vector2(x, 0), Vector2(x, stem.size.y), UITheme.GOLD_DIM, 2.0))
	return stem


func _card(def: Dictionary) -> Button:
	var id := String(def.get("id", ""))
	var card := Button.new()
	card.name = "Tech_" + id
	card.custom_minimum_size = CARD_SIZE
	card.focus_mode = Control.FOCUS_ALL
	card.pressed.connect(_on_card_pressed.bind(id))

	var box := UIKit.vbox(2)
	box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	box.offset_left = 10
	box.offset_right = -10
	box.offset_top = 6
	box.offset_bottom = -7
	card.add_child(box)

	var top := UIKit.hbox(6)
	top.add_child(UIKit.caption("Tier %s" % UIText.roman(int(def.get("tier", 1))), UITheme.TEXT_DIM, UITheme.FONT_TINY))
	top.add_child(UIKit.spacer())
	var state_icon := Icon.new(&"lock", 12, UITheme.TEXT_FAINT)
	state_icon.name = "StateIcon"
	top.add_child(state_icon)
	var state := UIKit.caption("", UITheme.TEXT_DIM, UITheme.FONT_TINY)
	state.name = "State"
	top.add_child(state)
	box.add_child(top)

	var title := UITheme.label(String(def.get("name", id)), UITheme.FONT_BODY, UITheme.SALT, UITheme.body(700))
	title.name = "Title"
	title.clip_text = true
	title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	box.add_child(title)

	var bottom := UIKit.hbox(5)
	bottom.add_child(Icon.new(&"insight", 14))
	var cost := UITheme.label("", UITheme.FONT_SMALL, UITheme.TEXT_DIM, UITheme.numeric(600))
	cost.name = "Cost"
	bottom.add_child(cost)
	box.add_child(bottom)
	box.add_child(UIKit.spacer(false))

	var bar := ProgressBar.new()
	bar.name = "Bar"
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.show_percentage = false
	bar.max_value = 1.0
	bar.step = 0.001
	bar.custom_minimum_size = Vector2(0, 5)
	box.add_child(bar)
	return card


## INSCRIBED | STUDYING | READY | SEALED for a tech id.
func state_of(tech_id: String) -> StringName:
	if _tree == null:
		return SEALED
	var id := StringName(tech_id)
	if _tree.is_researched(id):
		return INSCRIBED
	if _tree.current == id:
		return STUDYING
	return READY if _tree.can_research(sim, id) else SEALED


# --- Refresh -------------------------------------------------------------------------------

func refresh() -> void:
	if sim == null or _tree == null:
		return
	var stock: float = sim.resource(&"insight")
	var rate: float = sim.resource_rate(&"insight") if sim.has_method(&"resource_rate") else 0.0
	_stock_label.text = "%s Insight in store" % UIText.amount(stock)
	_rate_label.text = "%s per day" % UIText.rate(rate)
	_rate_label.add_theme_color_override(&"font_color", UITheme.GOOD if rate > 0.05 else UITheme.TEXT_DIM)
	if _tree.current != &"":
		var def: Dictionary = _tree.tech(_tree.current)
		_current_label.text = "Studying %s%s%s" % [String(def.get("name", "")), UIText.DOT, _eta_text(String(_tree.current), rate)]
		_current_label.add_theme_color_override(&"font_color", UITheme.LAPIS_PALE)
	elif _any_ready():
		_current_label.text = "No tablet is being studied. Choose a teaching: Insight waits in the store until you do."
		_current_label.add_theme_color_override(&"font_color", UITheme.WARNING)
	else:
		_current_label.text = "No teaching can be studied right now."
		_current_label.add_theme_color_override(&"font_color", UITheme.TEXT_DIM)
	for id: String in _cards:
		_refresh_card(id, _cards[id])
	_refresh_detail(rate)


func _any_ready() -> bool:
	for def: Dictionary in _tree.all_techs():
		if _tree.can_research(sim, StringName(String(def.get("id", "")))):
			return true
	return false


func _invested(tech_id: String) -> float:
	return float(_tree.invested.get(tech_id, 0.0))


func _eta_text(tech_id: String, rate: float) -> String:
	var remaining := maxf(0.0, float(_tree.cost(StringName(tech_id))) - _invested(tech_id) - float(sim.resource(&"insight")))
	if remaining <= 0.0:
		return "the scribes have all they need"
	if rate <= 0.05:
		return "%s more Insight needed, none is coming in" % UIText.amount(ceilf(remaining))
	return "about %s more" % UIText.span_text(int(ceilf(remaining / rate)))


func _refresh_card(tech_id: String, card: Button) -> void:
	var state := state_of(tech_id)
	var style: StyleBoxFlat = (_styles[state] as StyleBoxFlat).duplicate()
	if tech_id == selected:
		style.border_color = UITheme.GOLD_BRIGHT
		style.set_border_width_all(2)
	var hover: StyleBoxFlat = style.duplicate()
	hover.bg_color = style.bg_color.lightened(0.07)
	card.add_theme_stylebox_override(&"normal", style)
	card.add_theme_stylebox_override(&"hover", hover)
	card.add_theme_stylebox_override(&"pressed", hover)
	var title: Label = card.find_child("Title", true, false)
	var state_label: Label = card.find_child("State", true, false)
	var state_icon: Icon = card.find_child("StateIcon", true, false)
	var cost_label: Label = card.find_child("Cost", true, false)
	var bar: ProgressBar = card.find_child("Bar", true, false)
	var cost := float(_tree.cost(StringName(tech_id)))
	var invested := _invested(tech_id)
	var progress: float = _tree.progress(StringName(tech_id))
	state_icon.visible = state == SEALED or state == INSCRIBED
	match state:
		INSCRIBED:
			state_label.text = "INSCRIBED"
			state_label.add_theme_color_override(&"font_color", UITheme.GOLD)
			state_icon.icon_id = &"check"
			state_icon.color = UITheme.GOLD
			title.add_theme_color_override(&"font_color", UITheme.GOLD_BRIGHT)
			cost_label.text = "%s" % UIText.amount(cost)
		STUDYING:
			state_label.text = "STUDYING %d%%" % int(progress * 100.0)
			state_label.add_theme_color_override(&"font_color", UITheme.LAPIS_PALE)
			title.add_theme_color_override(&"font_color", UITheme.SALT)
			cost_label.text = "%s / %s" % [UIText.amount(invested), UIText.amount(cost)]
		READY:
			state_label.text = "READY"
			state_label.add_theme_color_override(&"font_color", UITheme.GOOD)
			title.add_theme_color_override(&"font_color", UITheme.SALT)
			cost_label.text = ("%s / %s" % [UIText.amount(invested), UIText.amount(cost)]) if invested > 0.0 else UIText.amount(cost)
		_:
			state_label.text = "SEALED"
			state_label.add_theme_color_override(&"font_color", UITheme.TEXT_FAINT)
			state_icon.icon_id = &"lock"
			state_icon.color = UITheme.TEXT_FAINT
			title.add_theme_color_override(&"font_color", UITheme.TEXT_DIM)
			cost_label.text = UIText.amount(cost)
	bar.visible = state == STUDYING or (state != INSCRIBED and invested > 0.0)
	bar.value = progress
	var fill := UITheme.flat(UITheme.LAPIS_LIGHT if state == STUDYING else UITheme.GOLD_DIM, Color.TRANSPARENT, 0, 2, 0.0, 0.0)
	bar.add_theme_stylebox_override(&"fill", fill)


func _refresh_detail(rate: float) -> void:
	var def: Dictionary = _tree.tech(StringName(selected))
	if def.is_empty():
		_detail_name.text = ""
		_detail_text.text = ""
		_detail_hint.text = ""
		_detail_state.text = ""
		_detail_button.visible = false
		_detail_bar.visible = false
		return
	var school_name := ""
	for school: Dictionary in _tree.schools():
		if String(school.get("id", "")) == String(def.get("school", "")):
			school_name = "%s%sTier %s" % [String(school.get("name", "")), UIText.DOT, UIText.roman(int(def.get("tier", 1)))]
	_detail_name.text = String(def.get("name", selected))
	_detail_school.text = school_name
	_detail_text.text = String(def.get("description", ""))
	_detail_hint.text = String(def.get("hint", ""))
	var state := state_of(selected)
	var cost := float(_tree.cost(StringName(selected)))
	var invested := _invested(selected)
	_detail_bar.visible = state == STUDYING or (state != INSCRIBED and invested > 0.0)
	_detail_bar.value = _tree.progress(StringName(selected))
	_detail_button.visible = true
	_detail_button.disabled = false
	_detail_button.theme_type_variation = &"LapisButton"
	match state:
		INSCRIBED:
			_detail_state.text = "Inscribed. Its teaching is at work in the city."
			_detail_state.add_theme_color_override(&"font_color", UITheme.GOLD)
			_detail_button.visible = false
		STUDYING:
			_detail_state.text = "Being studied: %s of %s Insight%s%s." % [UIText.amount(invested), UIText.amount(cost), UIText.DOT, _eta_text(selected, rate)]
			_detail_state.add_theme_color_override(&"font_color", UITheme.LAPIS_PALE)
			_detail_button.text = "Set this tablet aside"
			_detail_button.theme_type_variation = &""
		READY:
			var kept := (" %s Insight is already pressed into it." % UIText.amount(invested)) if invested > 0.0 else ""
			_detail_state.text = "Costs %s Insight.%s" % [UIText.amount(cost), kept]
			_detail_state.add_theme_color_override(&"font_color", UITheme.SALT)
			if _tree.current != &"":
				_detail_button.text = "Switch the scribes to this tablet"
			else:
				_detail_button.text = "Study this tablet"
		_:
			_detail_state.text = "Sealed. " + String(_tree.locked_reason(sim, StringName(selected)))
			_detail_state.add_theme_color_override(&"font_color", UITheme.WARNING)
			_detail_button.text = "Study this tablet"
			_detail_button.disabled = true


# --- Actions -------------------------------------------------------------------------------

func _on_card_pressed(tech_id: String) -> void:
	select(tech_id)


func select(tech_id: String) -> void:
	selected = tech_id
	refresh()


func _on_action_pressed() -> void:
	act_on_selected()


## Study / switch to the selected tablet, or set it aside when it is the current one.
func act_on_selected() -> void:
	if sim == null or _tree == null or selected == "":
		return
	match state_of(selected):
		STUDYING:
			_tree.cancel_research()
		READY:
			_tree.start_research(sim, StringName(selected))
	refresh()


func _on_tree_changed(_tech_id: Variant = null) -> void:
	if is_open():
		refresh()


func _on_resources_changed() -> void:
	if is_open():
		refresh()
