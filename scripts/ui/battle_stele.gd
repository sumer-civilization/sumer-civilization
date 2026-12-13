extends "res://scripts/ui/screen_panel.gd"
## The Stele Battle Chronicle (GDD 3.5): one battle report of `sim.military` carved on a
## basalt stele. Both hosts stand in strips at the top; below them the four phases of the
## battle are told as a horizontal frieze, each with the two sides' strength as opposing
## bars, the men who fell in it and the resolver's own line; then the walls, the verdict and
## what the battle cost or brought.
##
## The phases are revealed one after another (`show_report(report, true)`); the telling can
## be skipped with the key at the foot of the stele, a click on the frieze or Esc. Reports
## read back from a save hold whole numbers as floats: every figure goes through int().

const UIText := preload("res://scripts/ui/ui_text.gd")
const UIIcons := preload("res://scripts/ui/ui_icons.gd")
const Icon := preload("res://scripts/ui/icon.gd")
const StrategyText := preload("res://scripts/ui/strategy_text.gd")
const CombatResolver := preload("res://scripts/sim/combat_resolver.gd")

const WIDTH := 1240.0
const PHASES := 4
const ATTACKER_COLOR := Color("#B9523C")
const ATTACKER_TEXT := Color("#EFA996")
const DEFENDER_COLOR := UITheme.LAPIS_LIGHT
const DEFENDER_TEXT := UITheme.LAPIS_PALE
const STEP_FADE := 0.28
const STEP_BAR := 0.55
const STEP_HOLD := 0.75

var report: Dictionary = {}
## Phases told so far (0..4); at 4 the verdict and the ledger are shown too.
var revealed := 0

var _box: VBoxContainer
var _title: Label
var _byline: Label
var _strips: HBoxContainer
var _frieze: HBoxContainer
var _walls: Label
var _verdict_box: VBoxContainer
var _skip: Button
var _again: Button
var _panels: Array = []          ## per phase: { root, bar }
var _results: Array[Control] = []  ## strip cells that are only known once the battle is over
var _tween: Tween


func _init() -> void:
	super()
	z_index = 45
	_box = build_frame(&"StelePanel", Vector2(WIDTH, 0), "", "", false, 0.74)
	_box.add_theme_constant_override(&"separation", 8)
	panel.gui_input.connect(_on_panel_input)

	var crest := UIKit.hbox(10)
	crest.alignment = BoxContainer.ALIGNMENT_CENTER
	crest.add_child(Icon.new(&"battle", 24))
	crest.add_child(UIKit.caption("Stele Battle Chronicle", UITheme.GOLD, UITheme.FONT_SMALL))
	crest.add_child(Icon.new(&"rampart", 24))
	_box.add_child(crest)
	_title = UIKit.wrapped("", 26, UITheme.SALT, UITheme.display(700))
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_box.add_child(_title)
	_byline = UIKit.wrapped("", UITheme.FONT_SMALL + 1, UITheme.TEXT_DIM, UITheme.body(600))
	_byline.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_box.add_child(_byline)
	_box.add_child(UIKit.diamond_rule(UITheme.GOLD_DIM))

	_strips = UIKit.hbox(0)
	_box.add_child(_strips)
	_frieze = UIKit.hbox(10)
	_box.add_child(_frieze)
	var wall_row := UIKit.hbox(8)
	wall_row.alignment = BoxContainer.ALIGNMENT_CENTER
	wall_row.add_child(Icon.new(&"rampart", 16))
	_walls = UITheme.label("", UITheme.FONT_SMALL, UITheme.TEXT_DIM, UITheme.body(600))
	wall_row.add_child(_walls)
	_box.add_child(wall_row)
	_box.add_child(UIKit.diamond_rule(UITheme.GOLD_DIM))

	_verdict_box = UIKit.vbox(6)
	_verdict_box.custom_minimum_size = Vector2(0, 118)
	_box.add_child(_verdict_box)

	var keys := UIKit.hbox(12)
	keys.alignment = BoxContainer.ALIGNMENT_CENTER
	_skip = UIKit.button("Skip the telling", &"", reveal_all)
	_skip.name = "Skip"
	keys.add_child(_skip)
	_again = UIKit.button("Tell it again", &"", replay)
	_again.name = "Again"
	keys.add_child(_again)
	var aside := UIKit.button("Set the stele aside", &"TitleButton", _on_close_pressed)
	aside.name = "Aside"
	aside.add_theme_font_size_override(&"font_size", 15)
	keys.add_child(aside)
	_box.add_child(keys)


## Opens the stele on a battle report. `animate` tells the phases one after another;
## otherwise the whole battle stands carved at once.
func show_report(p_report: Dictionary, animate: bool = true) -> void:
	if p_report.is_empty():
		return
	report = p_report
	_build()
	open()
	if animate:
		replay()
	else:
		reveal_all()


func is_telling() -> bool:
	return revealed < PHASES and _tween != null and _tween.is_valid()


## Esc first ends the telling, then puts the stele aside.
func handle_cancel() -> bool:
	if is_telling():
		reveal_all()
		return true
	return super()


func _on_close() -> void:
	_kill_tween()


func _on_panel_input(event: InputEvent) -> void:
	var mb := event as InputEventMouseButton
	if mb != null and mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT and is_telling():
		reveal_all()


# --- Telling -------------------------------------------------------------------------------

## Starts the telling over from the first phase.
func replay() -> void:
	_kill_tween()
	_set_revealed(0)
	_tween = create_tween()
	_tween.tween_interval(0.35)
	for i in _panels.size():
		var entry: Dictionary = _panels[i]
		var root: Control = entry["root"]
		var bar: Control = entry["bar"]
		_tween.tween_callback(_begin_phase.bind(i))
		_tween.tween_property(root, "modulate:a", 1.0, STEP_FADE)
		_tween.tween_method(_set_bar.bind(bar), 0.0, 1.0, STEP_BAR).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		_tween.tween_interval(STEP_HOLD)
	_tween.tween_callback(reveal_all)


## Shows everything at once (ends a running telling).
func reveal_all() -> void:
	_kill_tween()
	_set_revealed(PHASES)


## Shows the battle as it stood after `count` phases, without animation (demo, tests).
func reveal_to(count: int) -> void:
	_kill_tween()
	_set_revealed(clampi(count, 0, PHASES))


func _kill_tween() -> void:
	if _tween != null and _tween.is_valid():
		_tween.kill()
	_tween = null


func _begin_phase(index: int) -> void:
	revealed = index + 1
	if revealed >= PHASES:
		_show_results(true)
	_refresh_keys()


func _set_bar(value: float, bar: Control) -> void:
	bar.set_meta(&"reveal", value)
	bar.queue_redraw()


func _set_revealed(count: int) -> void:
	revealed = count
	for i in _panels.size():
		var entry: Dictionary = _panels[i]
		(entry["root"] as Control).modulate.a = 1.0 if i < count else 0.0
		_set_bar(1.0 if i < count else 0.0, entry["bar"])
	_show_results(count >= PHASES)
	_refresh_keys()


func _show_results(shown: bool) -> void:
	for cell in _results:
		cell.modulate.a = 1.0 if shown else 0.0
	_verdict_box.modulate.a = 1.0 if shown else 0.0
	var won := bool(report.get("won", false))
	if shown:
		_title.text = StrategyText.battle_title(report)
		_title.add_theme_color_override(&"font_color", UITheme.GOLD_BRIGHT if won else Color("#E9B7A6"))
	else:
		_title.text = "%s came against the city" % String(report.get("name", "A host"))
		_title.add_theme_color_override(&"font_color", UITheme.SALT)


func _refresh_keys() -> void:
	_skip.visible = revealed < PHASES
	_again.visible = revealed >= PHASES


# --- Carving -------------------------------------------------------------------------------

func _build() -> void:
	_kill_tween()
	_results.clear()
	_panels.clear()
	_byline.text = StrategyText.battle_byline(report)

	UIKit.clear(_strips)
	var attacker: Dictionary = report.get("attacker", {})
	var defender: Dictionary = report.get("defender", {})
	_strips.add_child(_strip(attacker, "The host", ATTACKER_TEXT))
	_strips.add_child(UITheme.v_rule(UITheme.GOLD_DIM, 96))
	_strips.add_child(_strip(defender, "The city", DEFENDER_TEXT))

	UIKit.clear(_frieze)
	var phases: Array = report.get("phases", [])
	for i in mini(phases.size(), PHASES):
		_frieze.add_child(_phase_panel(i, phases[i], String(attacker.get("name", "The host")), String(defender.get("name", "The city"))))
	_walls.text = StrategyText.walls_line(report.get("walls", {}))

	UIKit.clear(_verdict_box)
	var won := bool(report.get("won", false))
	var verdict := UITheme.label("The city held" if won else "The city was broken into", 20, UITheme.GOLD_BRIGHT if won else Color("#E9B7A6"), UITheme.display(700))
	verdict.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_verdict_box.add_child(verdict)
	var line := UIKit.wrapped(String(report.get("text", "")), UITheme.FONT_BODY, UITheme.SALT, UITheme.body_italic())
	line.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_verdict_box.add_child(line)
	var ledger := UIKit.hbox(26)
	ledger.alignment = BoxContainer.ALIGNMENT_CENTER
	for entry: Array in StrategyText.battle_ledger(report):
		var cell := UIKit.vbox(-2)
		var caption := UIKit.caption(String(entry[0]), UITheme.GOLD_DIM.lightened(0.25), UITheme.FONT_TINY)
		caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		cell.add_child(caption)
		var value := UITheme.label(String(entry[1]), UITheme.FONT_SMALL + 1, UITheme.kind_color(entry[2]) if entry[2] != &"info" else UITheme.SALT, UITheme.body(600))
		value.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		cell.add_child(value)
		ledger.add_child(cell)
	_verdict_box.add_child(ledger)


## One side's units: fielded, and (once the battle is told) fallen and wounded.
func _strip(side: Dictionary, role: String, color: Color) -> Control:
	var column := UIKit.vbox(3)
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var head := UIKit.hbox(8)
	head.add_child(UIKit.caption(role, color, UITheme.FONT_TINY + 1))
	var name_label := UITheme.label(String(side.get("name", role)), UITheme.FONT_BODY + 1, UITheme.SALT, UITheme.display(700))
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_label.clip_text = true
	head.add_child(name_label)
	var total := UITheme.label(StrategyText.side_total(side), UITheme.FONT_SMALL, UITheme.TEXT_DIM, UITheme.numeric(600))
	head.add_child(total)
	_results.append(total)
	column.add_child(head)

	var grid := GridContainer.new()
	grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	grid.columns = 2
	grid.add_theme_constant_override(&"h_separation", 18)
	grid.add_theme_constant_override(&"v_separation", 2)
	column.add_child(grid)
	var names := {}
	for id: Variant in side.get("units", {}):
		names[String(id)] = CombatResolver.unit_name(String(id))
	for row: Dictionary in StrategyText.side_rows(side, CombatResolver.unit_list(), names):
		var line := UIKit.hbox(6)
		line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var icon_id := StrategyText.unit_icon(String(row["id"]))
		line.add_child(Icon.new(icon_id if UIIcons.has_icon(icon_id) else &"citizen", 18, UITheme.TEXT_DIM))
		line.add_child(UITheme.label(str(int(row["fielded"])), UITheme.FONT_SMALL + 1, color, UITheme.numeric(700)))
		var unit_name := UITheme.label(String(row["name"]), UITheme.FONT_SMALL, UITheme.SALT)
		unit_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		unit_name.clip_text = true
		unit_name.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		line.add_child(unit_name)
		var fate := StrategyText.fate_text(int(row["dead"]), int(row["wounded"]))
		var result := UITheme.label(fate, UITheme.FONT_TINY + 1, UITheme.TEXT_DIM if int(row["fallen"]) == 0 else Color("#E79A86"), UITheme.numeric(600))
		line.add_child(result)
		_results.append(result)
		grid.add_child(line)
	if grid.get_child_count() == 0:
		column.add_child(UITheme.label("No one stood in the line.", UITheme.FONT_SMALL, UITheme.TEXT_DIM, UITheme.body_italic()))
	var pad := MarginContainer.new()
	pad.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pad.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pad.add_theme_constant_override(&"margin_left", 10)
	pad.add_theme_constant_override(&"margin_right", 10)
	pad.add_child(column)
	return pad


func _phase_panel(index: int, phase: Dictionary, attacker_name: String, defender_name: String) -> Control:
	var view := StrategyText.phase_view(phase)
	var root := PanelContainer.new()
	root.name = "Phase%d" % (index + 1)
	root.theme_type_variation = &"InsetPanel"
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root.custom_minimum_size = Vector2(0, 196)
	var box := UIKit.vbox(5)
	root.add_child(box)

	var head := UIKit.hbox(8)
	head.add_child(Icon.new(StrategyText.phase_icon(String(view["id"])), 26))
	var titles := UIKit.vbox(-3)
	titles.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	titles.add_child(UIKit.caption("Phase %s" % UIText.roman(index + 1), UITheme.TEXT_DIM, UITheme.FONT_TINY))
	var title := UITheme.label(String(view["name"]), UITheme.FONT_SMALL + 1, UITheme.GOLD_BRIGHT, UITheme.display(700))
	title.clip_text = true
	titles.add_child(title)
	head.add_child(titles)
	box.add_child(head)

	var figures := UIKit.hbox(6)
	var left := UITheme.label(str(int(view["attacker"])), UITheme.FONT_NUM, ATTACKER_TEXT, UITheme.numeric(700))
	left.tooltip_text = attacker_name
	figures.add_child(left)
	figures.add_child(UIKit.spacer())
	var right := UITheme.label(str(int(view["defender"])), UITheme.FONT_NUM, DEFENDER_TEXT, UITheme.numeric(700))
	right.tooltip_text = defender_name
	figures.add_child(right)
	box.add_child(figures)

	var bar := Control.new()
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.custom_minimum_size = Vector2(0, 12)
	bar.set_meta(&"reveal", 0.0)
	bar.set_meta(&"share", float(view["share"]))
	bar.set_meta(&"empty", int(view["attacker"]) + int(view["defender"]) <= 0)
	bar.draw.connect(_draw_bar.bind(bar))
	box.add_child(bar)

	var losses := UIKit.hbox(6)
	losses.add_child(UITheme.label(_loss_text(int(view["attacker_losses"])), UITheme.FONT_TINY + 1, ATTACKER_TEXT, UITheme.numeric(600)))
	losses.add_child(UIKit.spacer())
	losses.add_child(UITheme.label(_loss_text(int(view["defender_losses"])), UITheme.FONT_TINY + 1, DEFENDER_TEXT, UITheme.numeric(600)))
	box.add_child(losses)

	var text := UIKit.wrapped(String(view["text"]), UITheme.FONT_TINY + 1, UITheme.TEXT_DIM)
	text.add_theme_constant_override(&"line_spacing", 0)
	box.add_child(text)
	_panels.append({"root": root, "bar": bar})
	return root


static func _loss_text(men: int) -> String:
	return "no one fell" if men <= 0 else "%s %s" % [UIText.MINUS + str(men), "man" if men == 1 else "men"]


## Opposing bars: the host presses from the left, the city from the right; they meet where
## their strengths balance.
func _draw_bar(bar: Control) -> void:
	var w := bar.size.x
	var h := bar.size.y
	var reveal := clampf(float(bar.get_meta(&"reveal", 1.0)), 0.0, 1.0)
	bar.draw_rect(Rect2(0, 0, w, h), UITheme.BASALT)
	bar.draw_rect(Rect2(0.5, 0.5, w - 1.0, h - 1.0), UITheme.BASALT_EDGE, false, 1.0)
	if bool(bar.get_meta(&"empty", false)):
		return
	var share := clampf(float(bar.get_meta(&"share", 0.5)), 0.0, 1.0)
	var meet := (w - 2.0) * share
	bar.draw_rect(Rect2(1.0, 1.0, meet * reveal, h - 2.0), ATTACKER_COLOR)
	var right_width := (w - 2.0 - meet) * reveal
	bar.draw_rect(Rect2(w - 1.0 - right_width, 1.0, right_width, h - 2.0), DEFENDER_COLOR)
	if reveal >= 0.999:
		bar.draw_line(Vector2(1.0 + meet, -2.0), Vector2(1.0 + meet, h + 2.0), UITheme.GOLD_BRIGHT, 2.0)
	bar.draw_line(Vector2(w * 0.5, h - 3.0), Vector2(w * 0.5, h), UITheme.TEXT_FAINT, 1.0)
