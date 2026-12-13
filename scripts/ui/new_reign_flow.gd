extends "res://scripts/ui/screen_panel.gd"
## New Reign: three steps on one carved panel.
##   1. Patron   six deity cards (data/deities.json through Deities.all())
##   2. Valley   the three starting maps with a painted preview, plus the seed (type or reroll)
##   3. Seal     the Sukkal's opening words (GDD 4.1), the choices, and "Stamp your seal"
## Emits `sealed(seed, deity, map)`; the main menu starts the campaign.

const UIText := preload("res://scripts/ui/ui_text.gd")
const Icon := preload("res://scripts/ui/icon.gd")
const Portrait := preload("res://scripts/ui/portrait.gd")
const Deities := preload("res://scripts/sim/deities.gd")
const BasinGrid := preload("res://scripts/sim/basin_grid.gd")
const MapGenerator := preload("res://scripts/sim/map_generator.gd")
const MapPreview := preload("res://scripts/ui/map_preview.gd")

const STEP_PATRON := 0
const STEP_VALLEY := 1
const STEP_SEAL := 2
const STEP_TITLES: Array[String] = ["Choose your patron", "Choose your valley", "Stamp your seal"]
const STEP_NAMES: Array[String] = ["Patron", "Valley", "Seal"]
const BODY_SIZE := Vector2(1236, 520)
const DEITY_CARD := Vector2(402, 252)
const MAP_CARD_WIDTH := 402.0
const PREVIEW_PIXELS := 4
const MAX_SEED := 999999
const OPENING_QUOTE := "When the kingship descended from heaven, the marsh waters parted. Between the Two Rivers rose a mound of sun-baked silt. Stamp your seal, Ensi, for the waters remember who built, and who washed away."

signal sealed(seed_value: int, deity_id: StringName, map_id: StringName)

var step := STEP_PATRON
var deity_id: StringName = &"enki"
var map_id: StringName = MapGenerator.MAP_IDS[0]
var seed_value := 1

var _pips: Array[Control] = []
var _pages: Array[Control] = []
var _deity_cards: Dictionary = {}      ## deity id -> Button
var _map_cards: Dictionary = {}        ## map id -> Button
var _map_previews: Dictionary = {}     ## map id -> TextureRect
var _map_shares: Dictionary = {}       ## map id -> Label
var _seed_edit: LineEdit
var _back: Button
var _next: Button
var _seal_portrait_name: Label
var _seal_summary: VBoxContainer
var _previews_dirty := true
var _card_normal: StyleBoxFlat
var _card_hover: StyleBoxFlat
var _card_selected: StyleBoxFlat
var _seal_style: StyleBoxFlat
var _sealing := false


func _init() -> void:
	super()
	pauses = false
	seed_value = randi_range(1, MAX_SEED)
	_card_normal = UITheme.flat(Color(UITheme.BASALT, 0.78), UITheme.BASALT_EDGE, 1, 3, 14.0, 12.0)
	_card_hover = UITheme.flat(UITheme.BASALT_RAISED, UITheme.GOLD_DIM, 1, 3, 14.0, 12.0)
	_card_selected = UITheme.flat(UITheme.GOLD_WASH, UITheme.GOLD, 2, 3, 13.0, 11.0)
	_seal_style = UITheme.flat(UITheme.GOLD_WASH, UITheme.GOLD_BRIGHT, 2, 2, 17.0, 8.0)

	var box := build_frame(&"ScreenPanel", Vector2(BODY_SIZE.x + 44.0, 0), "A new reign", STEP_TITLES[0])
	header.add_child(_step_pips())
	header.move_child(close_key, -1)
	box.add_child(UIKit.diamond_rule(UITheme.GOLD_DIM))

	var body := Control.new()
	body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	body.custom_minimum_size = BODY_SIZE
	box.add_child(body)
	_pages = [_build_patron_page(), _build_valley_page(), _build_seal_page()]
	for page in _pages:
		page.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		body.add_child(page)

	var foot := UIKit.hbox(10)
	_back = UIKit.button("Back", &"", _on_back_pressed)
	_back.name = "Back"
	_back.custom_minimum_size = Vector2(110, 36)
	foot.add_child(_back)
	foot.add_child(UIKit.spacer())
	_next = UIKit.button("Next", &"TitleButton", _on_next_pressed)
	_next.name = "Next"
	_next.custom_minimum_size = Vector2(300, 44)
	foot.add_child(_next)
	box.add_child(foot)
	_refresh()


# --- Building ------------------------------------------------------------------------------

func _step_pips() -> Control:
	var row := UIKit.hbox(8)
	row.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	for i in STEP_NAMES.size():
		if i > 0:
			var dash := UITheme.h_rule(UITheme.GOLD_DIM)
			dash.custom_minimum_size = Vector2(26, 1)
			dash.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			row.add_child(dash)
		var pip := Button.new()
		pip.theme_type_variation = &"HudButton"
		pip.focus_mode = Control.FOCUS_NONE
		pip.text = "%d  %s" % [i + 1, STEP_NAMES[i].to_upper()]
		pip.add_theme_font_override(&"font", UITheme.caption())
		pip.add_theme_font_size_override(&"font_size", UITheme.FONT_SMALL)
		pip.pressed.connect(set_step.bind(i))
		row.add_child(pip)
		_pips.append(pip)
	row.add_child(UIKit.gap(10))
	return row


func _card_button(min_size: Vector2) -> Button:
	var card := Button.new()
	card.toggle_mode = true
	card.custom_minimum_size = min_size
	card.add_theme_stylebox_override(&"normal", _card_normal)
	card.add_theme_stylebox_override(&"hover", _card_hover)
	card.add_theme_stylebox_override(&"pressed", _card_selected)
	card.add_theme_stylebox_override(&"hover_pressed", _card_selected)
	card.add_theme_stylebox_override(&"focus", UITheme.focus_style(UITheme.GOLD, 3))
	return card


func _card_content(card: Button) -> VBoxContainer:
	var margin := MarginContainer.new()
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override(&"margin_left", 14)
	margin.add_theme_constant_override(&"margin_right", 14)
	margin.add_theme_constant_override(&"margin_top", 12)
	margin.add_theme_constant_override(&"margin_bottom", 10)
	card.add_child(margin)
	var column := UIKit.vbox(5)
	margin.add_child(column)
	return column


func _build_patron_page() -> Control:
	var grid := GridContainer.new()
	grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	grid.columns = 3
	grid.add_theme_constant_override(&"h_separation", 15)
	grid.add_theme_constant_override(&"v_separation", 15)
	for def: Dictionary in Deities.all():
		var id := StringName(String(def.get("id", "")))
		var card := _card_button(DEITY_CARD)
		card.name = "Deity_" + String(id)
		card.pressed.connect(select_deity.bind(id))
		var column := _card_content(card)
		var head := UIKit.hbox(12)
		head.add_child(Icon.new(StringName("deity_" + String(id)), 46))
		var names := UIKit.vbox(-3)
		names.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		names.add_child(UITheme.label(String(def.get("name", "")), 22, UITheme.GOLD_BRIGHT, UITheme.display(700)))
		names.add_child(UITheme.label(String(def.get("title", "")), UITheme.FONT_SMALL + 1, UITheme.SALT, UITheme.body(600)))
		head.add_child(names)
		var city := UIKit.caption("City of " + String(def.get("city", "")), UITheme.TEXT_DIM)
		city.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		head.add_child(city)
		column.add_child(head)
		var text := UIKit.wrapped(String(def.get("description", "")), UITheme.FONT_SMALL, UITheme.TEXT_DIM)
		text.custom_minimum_size = Vector2(0, 68)
		column.add_child(text)
		column.add_child(UIKit.spacer(false))
		for bonus: Variant in def.get("bonuses", []):
			var row := UIKit.hbox(7)
			var mark := Icon.new(&"check", 12, UITheme.GOLD)
			row.add_child(mark)
			row.add_child(UIKit.wrapped(String(bonus), UITheme.FONT_SMALL + 1, UITheme.SALT, UITheme.body(600)))
			column.add_child(row)
		grid.add_child(card)
		_deity_cards[id] = card
	return grid


func _build_valley_page() -> Control:
	var page := UIKit.vbox(12)
	var cards := UIKit.hbox(15)
	page.add_child(cards)
	var preview_side := float(BasinGrid.SIZE * PREVIEW_PIXELS)
	for id: StringName in MapGenerator.MAP_IDS:
		var card := _card_button(Vector2(MAP_CARD_WIDTH, 452))
		card.name = "Map_" + String(id)
		card.pressed.connect(select_map.bind(id))
		var column := _card_content(card)
		var frame := PanelContainer.new()
		frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
		frame.add_theme_stylebox_override(&"panel", UITheme.flat(UITheme.BASALT, UITheme.GOLD_DIM, 1, 2, 3.0, 3.0))
		frame.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		var preview := TextureRect.new()
		preview.mouse_filter = Control.MOUSE_FILTER_IGNORE
		preview.custom_minimum_size = Vector2(preview_side, preview_side)
		preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		preview.stretch_mode = TextureRect.STRETCH_SCALE
		preview.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		frame.add_child(preview)
		column.add_child(frame)
		_map_previews[id] = preview
		var info: Array = UIText.MAPS.get(id, [String(id).capitalize(), "", ""])
		column.add_child(UITheme.label(String(info[0]), 19, UITheme.GOLD_BRIGHT, UITheme.display(700)))
		column.add_child(UIKit.caption(String(info[1]), UITheme.TEAL_LIGHT))
		column.add_child(UIKit.wrapped(String(info[2]), UITheme.FONT_SMALL, UITheme.TEXT_DIM))
		column.add_child(UIKit.spacer(false))
		var shares := UITheme.label("", UITheme.FONT_SMALL, UITheme.SALT, UITheme.numeric(600))
		column.add_child(shares)
		_map_shares[id] = shares
		cards.add_child(card)
		_map_cards[id] = card

	var seed_row := UIKit.hbox(10)
	seed_row.add_child(UIKit.caption("Seed of the valley", UITheme.GOLD, UITheme.FONT_SMALL))
	_seed_edit = LineEdit.new()
	_seed_edit.name = "Seed"
	_seed_edit.custom_minimum_size = Vector2(120, 0)
	_seed_edit.max_length = 6
	_seed_edit.alignment = HORIZONTAL_ALIGNMENT_CENTER
	_seed_edit.text_changed.connect(_on_seed_text_changed)
	_seed_edit.text_submitted.connect(_on_seed_submitted)
	seed_row.add_child(_seed_edit)
	var reroll_key := UIKit.button("Cast the lots again", &"", reroll)
	reroll_key.name = "Reroll"
	seed_row.add_child(reroll_key)
	seed_row.add_child(UIKit.gap(6))
	var legend := UIKit.hbox(12)
	for entry: Array in [[MapPreview.RIVER, "River"], [MapPreview.LEVEL_COLORS[1], "Marsh"], [MapPreview.LEVEL_COLORS[2], "Terrace"], [MapPreview.LEVEL_COLORS[3], "High ground"], [MapPreview.START, "First hearth"]]:
		var swatch := ColorRect.new()
		swatch.mouse_filter = Control.MOUSE_FILTER_IGNORE
		swatch.color = entry[0]
		swatch.custom_minimum_size = Vector2(11, 11)
		swatch.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		var item := UIKit.hbox(5)
		item.add_child(swatch)
		item.add_child(UITheme.label(String(entry[1]), UITheme.FONT_SMALL, UITheme.TEXT_DIM))
		legend.add_child(item)
	seed_row.add_child(UIKit.spacer())
	seed_row.add_child(legend)
	page.add_child(seed_row)
	return page


func _build_seal_page() -> Control:
	var page := UIKit.hbox(22)
	var tablet := PanelContainer.new()
	tablet.theme_type_variation = &"ClayPanel"
	tablet.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tablet.custom_minimum_size = Vector2(700, 0)
	tablet.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	page.add_child(tablet)
	var column := UIKit.vbox(12)
	tablet.add_child(column)
	column.add_child(UIKit.caption("The Sukkal unrolls a wet clay prism", UITheme.LAPIS, UITheme.FONT_SMALL))
	column.add_child(UIKit.wedge_rule())
	var row := UIKit.hbox(20)
	column.add_child(row)
	var speaker := UIKit.vbox(4)
	speaker.add_child(Portrait.new("sukkal"))
	_seal_portrait_name = UITheme.label("Your Sukkal", UITheme.FONT_SMALL, UITheme.INK_DIM, UITheme.body(600))
	_seal_portrait_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	speaker.add_child(_seal_portrait_name)
	row.add_child(speaker)
	var quote := UIKit.wrapped("“%s”" % OPENING_QUOTE, 19, UITheme.INK, UITheme.body_italic())
	quote.add_theme_constant_override(&"line_spacing", 6)
	row.add_child(quote)
	column.add_child(UIKit.wedge_rule())
	var foot := UIKit.wrapped("Forty years lie between this dawn and the Seven-Day Deluge. What is carved in clay cannot be uncarved.", UITheme.FONT_SMALL + 1, UITheme.INK_DIM)
	column.add_child(foot)

	var side := PanelContainer.new()
	side.theme_type_variation = &"InsetPanel"
	side.mouse_filter = Control.MOUSE_FILTER_IGNORE
	side.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	side.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	page.add_child(side)
	_seal_summary = UIKit.vbox(8)
	side.add_child(_seal_summary)
	return page


# --- State ---------------------------------------------------------------------------------

func _on_open() -> void:
	_sealing = false
	_refresh()


## Opens on a given step (the demo and "begin a new reign" from the stele use this).
func open_at(p_step: int = STEP_PATRON) -> void:
	step = clampi(p_step, STEP_PATRON, STEP_SEAL)
	open()


func handle_cancel() -> bool:
	if step > STEP_PATRON:
		set_step(step - 1)
		return true
	return super()


func set_step(p_step: int) -> void:
	step = clampi(p_step, STEP_PATRON, STEP_SEAL)
	_refresh()


func select_deity(id: StringName) -> void:
	if _deity_cards.has(id):
		deity_id = id
	_refresh()


func select_map(id: StringName) -> void:
	if _map_cards.has(id):
		map_id = id
	_refresh()


func set_seed(value: int) -> void:
	seed_value = clampi(value, 0, MAX_SEED)
	_previews_dirty = true
	_refresh()


func reroll() -> void:
	set_seed(randi_range(1, MAX_SEED))


## Presses the seal: emits `sealed` once.
func seal() -> void:
	if _sealing:
		return
	_sealing = true
	_next.disabled = true
	sealed.emit(seed_value, deity_id, map_id)


func _on_back_pressed() -> void:
	handle_cancel()


func _on_next_pressed() -> void:
	if step < STEP_SEAL:
		set_step(step + 1)
	else:
		seal()


func _on_seed_text_changed(text: String) -> void:
	var digits := ""
	for i in text.length():
		var c := text[i]
		if c >= "0" and c <= "9":
			digits += c
	if digits != text:
		var caret := _seed_edit.caret_column
		_seed_edit.text = digits
		_seed_edit.caret_column = mini(caret, digits.length())
	seed_value = clampi(int(digits), 0, MAX_SEED) if digits != "" else 0
	_previews_dirty = true


func _on_seed_submitted(_text: String) -> void:
	_seed_edit.release_focus()


func _process(_delta: float) -> void:
	if _previews_dirty and is_open() and step == STEP_VALLEY:
		_refresh_previews()


func _refresh() -> void:
	if _pages.is_empty():
		return
	title_label.text = STEP_TITLES[step]
	for i in _pages.size():
		_pages[i].visible = i == step
	for i in _pips.size():
		var pip := _pips[i] as Button
		pip.add_theme_color_override(&"font_color", UITheme.GOLD_BRIGHT if i == step else (UITheme.SALT if i < step else UITheme.TEXT_FAINT))
	for id: StringName in _deity_cards:
		(_deity_cards[id] as Button).set_pressed_no_signal(id == deity_id)
	for id: StringName in _map_cards:
		(_map_cards[id] as Button).set_pressed_no_signal(id == map_id)
	if not _seed_edit.has_focus() or int(_seed_edit.text) != seed_value:
		_seed_edit.text = str(seed_value)
	_back.text = "Back to the menu" if step == STEP_PATRON else "Back"
	_next.disabled = _sealing
	# The seal is the one press that cannot be taken back: give it weight.
	if step == STEP_SEAL:
		_next.add_theme_stylebox_override(&"normal", _seal_style)
		_next.add_theme_color_override(&"font_color", UITheme.GOLD_BRIGHT)
	else:
		_next.remove_theme_stylebox_override(&"normal")
		_next.remove_theme_color_override(&"font_color")
	match step:
		STEP_PATRON:
			_next.text = "To the valley"
		STEP_VALLEY:
			_next.text = "To the seal"
			if _previews_dirty:
				_refresh_previews()
		_:
			_next.text = "Stamp your seal"
			_refresh_summary()


func _refresh_previews() -> void:
	_previews_dirty = false
	var grid := BasinGrid.new()
	for id: StringName in MapGenerator.MAP_IDS:
		(_map_previews[id] as TextureRect).texture = MapPreview.texture_for(id, seed_value, PREVIEW_PIXELS)
		MapGenerator.generate(grid, id, seed_value)
		var shares := MapPreview.shares(grid)
		(_map_shares[id] as Label).text = "Marsh %d%%%sTerrace %d%%%sHigh ground %d%%" % [
			roundi(float(shares["marsh"]) * 100.0), UIText.DOT, roundi(float(shares["terrace"]) * 100.0), UIText.DOT, roundi(float(shares["high"]) * 100.0)]


func _refresh_summary() -> void:
	UIKit.clear(_seal_summary)
	var def := Deities.definition(deity_id)
	_seal_summary.add_child(UIKit.caption("Your patron", UITheme.GOLD))
	var patron := UIKit.hbox(12)
	patron.add_child(Icon.new(StringName("deity_" + String(deity_id)), 44))
	var names := UIKit.vbox(-3)
	names.add_child(UITheme.label(String(def.get("name", String(deity_id).capitalize())), 22, UITheme.GOLD_BRIGHT, UITheme.display(700)))
	names.add_child(UITheme.label(String(def.get("title", "")), UITheme.FONT_SMALL + 1, UITheme.SALT, UITheme.body(600)))
	patron.add_child(names)
	_seal_summary.add_child(patron)
	for bonus: Variant in def.get("bonuses", []):
		var row := UIKit.hbox(7)
		row.add_child(Icon.new(&"check", 12, UITheme.GOLD))
		row.add_child(UIKit.wrapped(String(bonus), UITheme.FONT_SMALL + 1, UITheme.SALT))
		_seal_summary.add_child(row)
	_seal_summary.add_child(UIKit.diamond_rule(UITheme.GOLD_DIM))
	_seal_summary.add_child(UIKit.caption("Your valley", UITheme.GOLD))
	var valley := UIKit.hbox(14)
	var preview := TextureRect.new()
	preview.mouse_filter = Control.MOUSE_FILTER_IGNORE
	preview.custom_minimum_size = Vector2(128, 128)
	preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	preview.stretch_mode = TextureRect.STRETCH_SCALE
	preview.texture = MapPreview.texture_for(map_id, seed_value, PREVIEW_PIXELS)
	valley.add_child(preview)
	var texts := UIKit.vbox(2)
	texts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var info: Array = UIText.MAPS.get(map_id, [String(map_id).capitalize(), "", ""])
	texts.add_child(UIKit.wrapped(String(info[0]), 18, UITheme.GOLD_BRIGHT, UITheme.display(700)))
	texts.add_child(UIKit.wrapped(String(info[1]), UITheme.FONT_SMALL + 1, UITheme.TEAL_LIGHT, UITheme.body(600)))
	texts.add_child(UITheme.label("Seed %d" % seed_value, UITheme.FONT_SMALL + 1, UITheme.TEXT_DIM, UITheme.numeric(600)))
	valley.add_child(texts)
	_seal_summary.add_child(valley)
