extends "res://scripts/ui/screen_panel.gd"
## The Clay Chronicle: everything `sim.add_chronicle()` has pressed into the record, newest
## year first (and newest line first within a year), grouped under year / act headings with
## an icon per kind of entry. Updates live while it is open.

const UIText := preload("res://scripts/ui/ui_text.gd")
const UIUtil := preload("res://scripts/ui/ui_util.gd")
const Icon := preload("res://scripts/ui/icon.gd")

const LIST_HEIGHT := 560.0
const DAYS_PER_YEAR := 360
const DEFAULT_ACT_YEARS: Array[int] = [1, 9, 21, 33]

var sim
var _list: VBoxContainer
var _scroll: ScrollContainer
var _count_label: Label
var _dirty := false


func _init() -> void:
	super()
	var box := build_frame(&"ClayPanel", Vector2(860, 0), "The Clay Chronicle", "Chronicle of the Reign", true)
	_count_label = UITheme.label("", UITheme.FONT_SMALL + 1, UITheme.INK_DIM, UITheme.body_italic())
	box.add_child(_count_label)
	box.add_child(UIKit.wedge_rule())
	_list = UIKit.vbox(8)
	_scroll = UIKit.scroll(_list, LIST_HEIGHT)
	box.add_child(_scroll)
	set_process(false)


func bind(new_sim) -> void:
	UIUtil.swap_signals(sim, new_sim, {&"chronicle_added": _on_chronicle_added})
	sim = new_sim
	if is_open():
		close()


func _on_open() -> void:
	refresh()
	_scroll.scroll_vertical = 0


func _on_chronicle_added(_entry: Dictionary) -> void:
	if is_open():
		_dirty = true
		set_process(true)


func _process(_delta: float) -> void:
	set_process(false)
	if _dirty and is_open():
		refresh()


# --- Pure helpers (unit-tested) --------------------------------------------------------------

## Groups chronicle entries by year, newest year first and newest entry first within it:
## [{ year: int, entries: [entry...] }]
static func group_by_year(chronicle: Array, days_per_year: int = DAYS_PER_YEAR) -> Array:
	var out: Array = []
	var current: Dictionary = {}
	for i in range(chronicle.size() - 1, -1, -1):
		var entry: Dictionary = chronicle[i]
		var year := int(entry.get("day", 0)) / days_per_year + 1
		if current.is_empty() or int(current["year"]) != year:
			current = {"year": year, "entries": []}
			out.append(current)
		(current["entries"] as Array).append(entry)
	return out


## Act (1..4) a campaign year belongs to.
static func act_of_year(year: int, first_years: Array = DEFAULT_ACT_YEARS) -> int:
	var act := 1
	for i in first_years.size():
		if year >= int(first_years[i]):
			act = i + 1
	return act


# --- Refresh -------------------------------------------------------------------------------

func refresh() -> void:
	_dirty = false
	UIKit.clear(_list)
	if sim == null:
		return
	var chronicle: Array = sim.chronicle
	var total := chronicle.size()
	if total == 0:
		_count_label.text = "Nothing has been pressed into the clay yet."
		return
	_count_label.text = "%d %s pressed into the clay%snewest first" % [total, "line" if total == 1 else "lines", UIText.DOT]
	var first_years: Array = DEFAULT_ACT_YEARS
	var declared: Variant = sim.get("ACT_FIRST_YEAR")
	if declared is Array and not (declared as Array).is_empty():
		first_years = declared
	for group: Dictionary in group_by_year(chronicle):
		var year := int(group["year"])
		_list.add_child(_year_heading(year, act_of_year(year, first_years)))
		for entry: Dictionary in group["entries"]:
			_list.add_child(_entry_row(entry))


func _year_heading(year: int, act: int) -> Control:
	var row := UIKit.hbox(10)
	row.add_child(UITheme.label("Year %d" % year, UITheme.FONT_HEADING, UITheme.LAPIS, UITheme.display(700)))
	var act_label := UITheme.label(UIText.act_title(act), UITheme.FONT_SMALL, UITheme.INK_DIM, UITheme.body(600))
	act_label.size_flags_vertical = Control.SIZE_SHRINK_END
	row.add_child(act_label)
	var rule := UITheme.h_rule(Color(UITheme.CLAY_EDGE, 0.5))
	rule.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rule.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(rule)
	return row


func _entry_row(entry: Dictionary) -> Control:
	var kind := String(entry.get("kind", "event"))
	var row := UIKit.hbox(12)
	var icon := Icon.new(UIText.chronicle_icon(kind), 24, UITheme.INK_DIM)
	icon.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	row.add_child(icon)
	var column := UIKit.vbox(0)
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var day := int(entry.get("day", 0)) % DAYS_PER_YEAR
	var meta := "%s%s%s, day %d" % [UIText.chronicle_label(kind), UIText.DOT, UIText.season_name(day), day + 1]
	column.add_child(UIKit.caption(meta, UITheme.INK_DIM, UITheme.FONT_TINY))
	var emphatic := kind == "act" or kind == "ending" or kind == "decree"
	var text := UIKit.wrapped(String(entry.get("text", "")), UITheme.FONT_BODY, UITheme.INK, UITheme.body(600 if emphatic else 500))
	text.custom_minimum_size = Vector2(700, 0)
	column.add_child(text)
	row.add_child(column)
	return row
