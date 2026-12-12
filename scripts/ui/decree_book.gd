extends "res://scripts/ui/screen_panel.gd"
## The Book of Royal Decrees: a lapis-bound book. The index on the left lists every dilemma
## of data/decrees.json with its state; the open spread shows the selected dilemma with its
## two options on facing clay pages. Carving asks for a second, deliberate press: a decree
## is permanent.
##
## Reads `sim.decrees` (scripts/sim/decrees.gd): all_dilemmas, chosen, why_not,
## days_until_next, can_enact, enact; reacts to decree_available / decree_enacted.

const UIText := preload("res://scripts/ui/ui_text.gd")
const UIUtil := preload("res://scripts/ui/ui_util.gd")
const Icon := preload("res://scripts/ui/icon.gd")
const Conditions := preload("res://scripts/sim/conditions.gd")

const INDEX_WIDTH := 300.0
const PAGE_WIDTH := 424.0
const PAGE_HEIGHT := 372.0

var sim
var selected := ""              ## dilemma id shown on the spread
var _book: Object               ## sim.decrees
var _confirm := ""              ## option id waiting for the second press
var _status_icon: Icon
var _status: Label
var _index: VBoxContainer
var _dilemma_title: Label
var _dilemma_text: Label
var _pages: HBoxContainer
var _index_style_normal: StyleBoxFlat
var _index_style_selected: StyleBoxFlat
var _index_style_hover: StyleBoxFlat


func _init() -> void:
	super()
	var box := build_frame(&"LapisPanel", Vector2(1230, 0), "The Me Laws", "Book of Royal Decrees")
	box.add_theme_constant_override(&"separation", 12)

	var status_row := UIKit.hbox(8)
	_status_icon = Icon.new(&"seal", 18)
	status_row.add_child(_status_icon)
	_status = UITheme.label("", UITheme.FONT_BODY, UITheme.LAPIS_PALE, UITheme.body(600))
	status_row.add_child(_status)
	box.add_child(status_row)
	box.add_child(UIKit.diamond_rule(UITheme.GOLD_DIM))

	var body := UIKit.hbox(20)
	box.add_child(body)

	_index_style_normal = UITheme.flat(Color(0, 0, 0, 0.22), Color(UITheme.LAPIS_LIGHT, 0.25), 1, 3, 10.0, 6.0)
	_index_style_hover = UITheme.flat(Color(UITheme.LAPIS, 0.55), Color(UITheme.LAPIS_PALE, 0.6), 1, 3, 10.0, 6.0)
	_index_style_selected = UITheme.flat(Color(UITheme.LAPIS, 0.85), UITheme.GOLD, 1, 3, 10.0, 6.0)
	_index = UIKit.vbox(5)
	_index.custom_minimum_size = Vector2(INDEX_WIDTH, 0)
	body.add_child(_index)

	var spread := UIKit.vbox(8)
	spread.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_child(spread)
	_dilemma_title = UITheme.label("", 22, UITheme.GOLD_BRIGHT, UITheme.display(700))
	spread.add_child(_dilemma_title)
	_dilemma_text = UIKit.wrapped("", 15, UITheme.SALT, UITheme.body(500))
	_dilemma_text.custom_minimum_size = Vector2(0, 48)
	spread.add_child(_dilemma_text)
	_pages = UIKit.hbox(14)
	spread.add_child(_pages)


func bind(new_sim) -> void:
	var new_book: Object = new_sim.decrees if new_sim != null and new_sim.get("decrees") != null else null
	UIUtil.swap_signals(_book, new_book, {
		&"decree_enacted": _on_decree_enacted,
		&"decree_available": _on_decree_available,
	})
	sim = new_sim
	_book = new_book
	selected = ""
	_confirm = ""
	if is_open():
		close()


## Opens the book on a dilemma ("" = the first one that can be carved today).
func open_on(dilemma_id: String = "") -> void:
	selected = dilemma_id
	open()


func _on_open() -> void:
	_confirm = ""
	if _book == null:
		return
	if selected == "" or _book.dilemma(StringName(selected)).is_empty():
		selected = _default_dilemma()
	refresh()


func handle_cancel() -> bool:
	if _confirm != "":
		_confirm = ""
		refresh()
		return true
	return super()


func _default_dilemma() -> String:
	var first_open := ""
	for def: Dictionary in _book.all_dilemmas():
		var id := String(def.get("id", ""))
		if _book.is_enacted(StringName(id)):
			continue
		if first_open == "":
			first_open = id
		for option: Dictionary in def.get("options", []):
			if _book.why_not(sim, StringName(id), StringName(String(option.get("id", "")))) == "":
				return id
	if first_open != "":
		return first_open
	var all: Array = _book.all_dilemmas()
	return String(all[0].get("id", "")) if not all.is_empty() else ""


# --- Refresh -------------------------------------------------------------------------------

func refresh() -> void:
	if sim == null or _book == null:
		return
	_refresh_status()
	_refresh_index()
	_refresh_spread()


func _refresh_status() -> void:
	var wait: int = _book.days_until_next(sim)
	var open_count := 0
	for def: Dictionary in _book.all_dilemmas():
		if not _book.is_enacted(StringName(String(def.get("id", "")))):
			open_count += 1
	var text := ""
	var color := UITheme.LAPIS_PALE
	if sim.outcome != &"":
		text = "The reign has ended. The book is closed."
	elif open_count == 0:
		text = "Every law has been carved. The book is full."
	elif _book.can_enact(sim):
		text = "The clay is wet and the stylus is cut: one decree may be carved today."
		color = UITheme.GOLD_BRIGHT
	elif wait > 0:
		var ready_day := int(sim.day) + wait
		text = "The clay is not yet wet: the next decree may be carved in %s (%s)." % [UIText.span_text(wait), UIText.date_text(ready_day)]
	else:
		text = "No open dilemma can be decided yet."
	_status.text = text
	_status.add_theme_color_override(&"font_color", color)
	_status_icon.modulate.a = 1.0 if color == UITheme.GOLD_BRIGHT else 0.55


func _refresh_index() -> void:
	UIKit.clear(_index)
	_index.add_child(UIKit.caption("The dilemmas", UITheme.LAPIS_PALE))
	for def: Dictionary in _book.all_dilemmas():
		_index.add_child(_index_row(def))


func _index_row(def: Dictionary) -> Button:
	var id := String(def.get("id", ""))
	var chosen := String(_book.chosen(StringName(id)))
	var row := Button.new()
	row.toggle_mode = true
	row.focus_mode = Control.FOCUS_ALL
	row.custom_minimum_size = Vector2(INDEX_WIDTH, 50)
	row.add_theme_stylebox_override(&"normal", _index_style_normal)
	row.add_theme_stylebox_override(&"hover", _index_style_hover)
	row.add_theme_stylebox_override(&"pressed", _index_style_selected)
	row.add_theme_stylebox_override(&"hover_pressed", _index_style_selected)
	row.set_pressed_no_signal(id == selected)
	row.pressed.connect(_on_index_pressed.bind(id))

	var line := UIKit.hbox(9)
	line.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	line.offset_left = 10
	line.offset_right = -8
	row.add_child(line)
	var state_text := ""
	var state_color := UITheme.TEXT_DIM
	var icon_id: StringName = &"decree"
	var icon_alpha := 1.0
	if chosen != "":
		var option: Dictionary = _book.option(StringName(id), StringName(chosen))
		state_text = "Carved: " + String(option.get("name", chosen))
		state_color = UITheme.GOLD
		icon_id = &"seal"
	else:
		var reason := _dilemma_block(def)
		if reason == "":
			state_text = "May be carved today"
			state_color = UITheme.GOLD_BRIGHT
		elif int(_book.days_until_next(sim)) > 0 and _condition_block(def) == "":
			state_text = "Open"
			state_color = UITheme.LAPIS_PALE
			icon_alpha = 0.6
		else:
			# Its own condition says more than the shared cooldown does.
			var own := _condition_block(def)
			state_text = "Sealed: " + (own if own != "" else reason)
			state_color = UITheme.TEXT_DIM
			icon_id = &"lock"
			icon_alpha = 0.6
	var icon := Icon.new(icon_id, 22, UITheme.TEXT_DIM)
	icon.modulate.a = icon_alpha
	line.add_child(icon)
	var texts := UIKit.vbox(-2)
	texts.alignment = BoxContainer.ALIGNMENT_CENTER
	texts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	texts.add_child(UITheme.label(String(def.get("name", id)), UITheme.FONT_BODY, UITheme.SALT, UITheme.body(700)))
	var state := UITheme.label(state_text, UITheme.FONT_TINY + 1, state_color, UITheme.body(600))
	state.clip_text = true
	state.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	texts.add_child(state)
	line.add_child(texts)
	return row


## Why no option of the dilemma can be carved today ("" when at least one can).
func _dilemma_block(def: Dictionary) -> String:
	var id := StringName(String(def.get("id", "")))
	var first := ""
	for option: Dictionary in def.get("options", []):
		var reason: String = _book.why_not(sim, id, StringName(String(option.get("id", ""))))
		if reason == "":
			return ""
		if first == "":
			first = reason
	return first


## The dilemma's own unmet condition, ignoring the cooldown ("" when it is open).
func _condition_block(def: Dictionary) -> String:
	var conditions: Dictionary = def.get("conditions", {})
	if conditions.is_empty():
		return ""
	return Conditions.explain(sim, conditions)


func _refresh_spread() -> void:
	var def: Dictionary = _book.dilemma(StringName(selected))
	UIKit.clear(_pages)
	if def.is_empty():
		_dilemma_title.text = ""
		_dilemma_text.text = ""
		return
	_dilemma_title.text = String(def.get("name", selected))
	_dilemma_text.text = String(def.get("description", ""))
	var chosen := String(_book.chosen(StringName(selected)))
	for option: Dictionary in def.get("options", []):
		_pages.add_child(_page(def, option, chosen))


func _page(def: Dictionary, option: Dictionary, chosen: String) -> PanelContainer:
	var dilemma_id := String(def.get("id", ""))
	var option_id := String(option.get("id", ""))
	var page := PanelContainer.new()
	page.theme_type_variation = &"PagePanel"
	page.mouse_filter = Control.MOUSE_FILTER_STOP
	page.custom_minimum_size = Vector2(PAGE_WIDTH, PAGE_HEIGHT)
	page.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var box := UIKit.vbox(7)
	page.add_child(box)

	var stance := String(option.get("stance", ""))
	box.add_child(UIKit.caption(UIText.stance_label(stance), UITheme.INK_RED if stance == "harsh" else UITheme.LAPIS))
	var name_label := UIKit.wrapped(String(option.get("name", option_id)), 20, UITheme.INK, UITheme.display(700))
	box.add_child(name_label)
	box.add_child(UIKit.wedge_rule())
	box.add_child(UIKit.wrapped(String(option.get("description", "")), UITheme.FONT_BODY, UITheme.INK, UITheme.body(500)))
	var hint := UIKit.wrapped(String(option.get("hint", "")), UITheme.FONT_BODY - 1, UITheme.LAPIS, UITheme.body(700))
	box.add_child(hint)
	box.add_child(UIKit.spacer(false))

	if chosen != "":
		if chosen == option_id:
			var stamp := UIKit.hbox(10)
			stamp.add_child(Icon.new(&"seal", 40))
			var words := UIKit.vbox(-2)
			words.alignment = BoxContainer.ALIGNMENT_CENTER
			words.add_child(UIKit.caption("Carved in clay", UITheme.LAPIS, UITheme.FONT_BODY))
			words.add_child(UITheme.label(_carved_when(dilemma_id), UITheme.FONT_SMALL, UITheme.INK_DIM, UITheme.body(600)))
			stamp.add_child(words)
			box.add_child(stamp)
		else:
			page.modulate = Color(1, 1, 1, 0.55)
			box.add_child(UITheme.label("The road not taken.", UITheme.FONT_SMALL + 1, UITheme.INK_DIM, UITheme.body_italic()))
		return page

	var reason: String = _book.why_not(sim, StringName(dilemma_id), StringName(option_id))
	if _confirm == option_id and reason == "":
		box.add_child(UIKit.wrapped("Carved in clay, this cannot be undone.", UITheme.FONT_BODY, UITheme.INK_RED, UITheme.body(700)))
		var row := UIKit.hbox(8)
		var seal := UIKit.button("Press the royal seal", &"LapisButton", _on_confirm_pressed.bind(dilemma_id, option_id))
		seal.name = "ConfirmSeal"
		row.add_child(seal)
		row.add_child(UIKit.button("Not yet", &"ClayButton", _on_confirm_cancelled))
		box.add_child(row)
	else:
		var carve := UIKit.button("Carve this law", &"ClayButton", _on_carve_pressed.bind(option_id))
		carve.name = "Carve"
		carve.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		carve.disabled = reason != ""
		box.add_child(carve)
		if reason != "":
			box.add_child(UIKit.wrapped(reason, UITheme.FONT_SMALL + 1, UITheme.INK_RED, UITheme.body(600)))
	return page


func _carved_when(dilemma_id: String) -> String:
	for record: Dictionary in _book.history:
		if String(record.get("dilemma", "")) == dilemma_id:
			return UIText.date_text(int(record.get("day", 0)))
	return ""


# --- Actions -------------------------------------------------------------------------------

func _on_index_pressed(dilemma_id: String) -> void:
	select(dilemma_id)


func select(dilemma_id: String) -> void:
	selected = dilemma_id
	_confirm = ""
	refresh()


func _on_carve_pressed(option_id: String) -> void:
	request_carve(option_id)


## First press: asks for confirmation on that page.
func request_carve(option_id: String) -> void:
	_confirm = option_id
	refresh()


func _on_confirm_cancelled() -> void:
	_confirm = ""
	refresh()


func _on_confirm_pressed(dilemma_id: String, option_id: String) -> void:
	confirm_carve(dilemma_id, option_id)


## Second press: the decree is enacted.
func confirm_carve(dilemma_id: String, option_id: String) -> bool:
	_confirm = ""
	if sim == null or _book == null:
		return false
	var ok: bool = _book.enact(sim, StringName(dilemma_id), StringName(option_id))
	refresh()
	return ok


func _on_decree_enacted(_dilemma_id: StringName, _option_id: StringName) -> void:
	if is_open():
		refresh()


func _on_decree_available() -> void:
	if is_open():
		refresh()
