extends VBoxContainer
## The carved face of a King List stele: renders one reign summary (scripts/ui/reign_summary.gd)
## as a heading (ending, epithet, patron and valley) over three registers: the reign in
## numbers, the laws and teachings, and lines from the Clay Chronicle. Used by the
## end-of-campaign stele and by the King List archive browser.

const UITheme := preload("res://scripts/ui/ui_theme.gd")
const UIText := preload("res://scripts/ui/ui_text.gd")
const UIKit := preload("res://scripts/ui/ui_kit.gd")
const Icon := preload("res://scripts/ui/icon.gd")
const ReignSummary := preload("res://scripts/ui/reign_summary.gd")

## Widths of the three registers and the height they share.
var register_widths := Vector3(290, 330, 400)
var register_height := 318.0
var title_size := 30


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_theme_constant_override(&"separation", 8)


func show_summary(summary: Dictionary) -> void:
	UIKit.clear(self)
	if summary.is_empty():
		return
	var victory := bool(summary.get("victory", false))
	var accent := UITheme.GOLD_BRIGHT if victory else Color("#E9B7A6")

	var crest := UIKit.hbox(10)
	crest.alignment = BoxContainer.ALIGNMENT_CENTER
	crest.add_child(Icon.new(StringName("deity_" + String(summary.get("deity", ""))), 26))
	crest.add_child(UIKit.caption("The Sumerian King List", UITheme.GOLD, UITheme.FONT_SMALL))
	crest.add_child(Icon.new(&"crown" if victory else &"ending", 26))
	add_child(crest)

	var title := UIKit.wrapped(String(summary.get("title", "")), title_size, accent, UITheme.display(700))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(title)

	var epithet := String(summary.get("epithet", ""))
	if epithet != "":
		var named := UIKit.wrapped("Named in the list: %s" % (epithet.left(1).to_upper() + epithet.substr(1)), 18, UITheme.SALT, UITheme.display(600))
		named.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		add_child(named)
	var byline := UIKit.wrapped(ReignSummary.byline(summary), UITheme.FONT_SMALL + 1, UITheme.TEXT_DIM, UITheme.body(600))
	byline.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(byline)
	add_child(UIKit.diamond_rule(UITheme.GOLD_DIM))

	for line: Variant in summary.get("text", []):
		var paragraph := UIKit.wrapped(String(line), UITheme.FONT_BODY, UITheme.SALT, UITheme.body_italic())
		paragraph.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		add_child(paragraph)
	add_child(UIKit.gap(0, 2))

	var registers := UIKit.hbox(0)
	registers.alignment = BoxContainer.ALIGNMENT_CENTER
	registers.add_child(_register("The reign", register_widths.x, _reign_rows(summary)))
	registers.add_child(UITheme.v_rule(UITheme.GOLD_DIM, int(register_height)))
	registers.add_child(_register("Laws carved in clay", register_widths.y, _laws(summary)))
	registers.add_child(UITheme.v_rule(UITheme.GOLD_DIM, int(register_height)))
	registers.add_child(_register("From the Clay Chronicle", register_widths.z, _chronicle(summary)))
	add_child(registers)

	var foot := PackedStringArray(["Seed %d" % int(summary.get("seed", 0))])
	var finished := int(summary.get("finished_at", 0))
	if finished > 0:
		foot.append("engraved " + Time.get_date_string_from_unix_time(finished))
	var footer := UITheme.label(UIText.DOT.join(foot), UITheme.FONT_TINY + 1, UITheme.TEXT_FAINT, UITheme.numeric(500))
	footer.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(footer)


func _register(caption: String, width: float, body: Control) -> Control:
	var column := UIKit.vbox(6)
	column.custom_minimum_size = Vector2(width, 0)
	var head := UIKit.caption(caption, UITheme.GOLD, UITheme.FONT_SMALL)
	head.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(head)
	var area := UIKit.scroll(body, register_height - 24.0)
	area.size_flags_vertical = Control.SIZE_FILL
	column.add_child(area)
	return column


func _reign_rows(summary: Dictionary) -> Control:
	var grid := GridContainer.new()
	grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	grid.columns = 2
	grid.add_theme_constant_override(&"h_separation", 12)
	grid.add_theme_constant_override(&"v_separation", 5)
	var rows: Array = [
		["Years reigned", str(int(summary.get("years", 0)))],
		["Citizens at the end", UIText.amount(float(summary.get("population", 0)))],
		["Most citizens", UIText.amount(float(summary.get("peak_population", summary.get("population", 0))))],
		["Ziggurat tiers", "%d of 7" % int(summary.get("ziggurat_level", 0))],
		["Buildings standing", str(int(summary.get("buildings", 0)))],
		["Devotion", str(int(summary.get("devotion", 0)))],
		["Unrest", str(int(summary.get("unrest", 0)))],
		["Decrees carved", str((summary.get("decrees", []) as Array).size())],
		["Teachings inscribed", str(int(summary.get("techs_count", 0)))],
		["Sacred Me tablets", str(int(summary.get("me_tablets", 0)))],
	]
	for row: Array in rows:
		var name_label := UITheme.label(String(row[0]), UITheme.FONT_SMALL + 1, UITheme.TEXT_DIM)
		name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		grid.add_child(name_label)
		var value := UITheme.label(String(row[1]), UITheme.FONT_BODY, UITheme.SALT, UITheme.numeric(700))
		value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		grid.add_child(value)
	return grid


func _laws(summary: Dictionary) -> Control:
	var column := UIKit.vbox(6)
	var decrees: Array = summary.get("decrees", [])
	if decrees.is_empty():
		column.add_child(UIKit.wrapped("No decree was ever carved. The book stayed shut.", UITheme.FONT_SMALL + 1, UITheme.TEXT_DIM, UITheme.body_italic()))
	for decree: Dictionary in decrees:
		var row := UIKit.hbox(8)
		var harsh := String(decree.get("stance", "")) == "harsh"
		var seal := Icon.new(&"seal", 18)
		seal.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		row.add_child(seal)
		var texts := UIKit.vbox(-2)
		texts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		texts.add_child(UIKit.wrapped(String(decree.get("option_name", "")), UITheme.FONT_BODY - 1, Color("#F0B9AC") if harsh else UITheme.LAPIS_PALE, UITheme.body(700)))
		var side := UIText.stance_label(String(decree.get("stance", "")))
		var parts := PackedStringArray([String(decree.get("dilemma_name", ""))])
		if side != "":
			parts.append(side.to_lower())
		parts.append("year %d" % int(decree.get("year", 1)))
		texts.add_child(UIKit.wrapped(UIText.DOT.join(parts), UITheme.FONT_TINY + 1, UITheme.TEXT_DIM))
		row.add_child(texts)
		column.add_child(row)
	var techs: Array = summary.get("techs", [])
	if not techs.is_empty():
		column.add_child(UIKit.gap(0, 2))
		column.add_child(UIKit.caption("Teachings of the Edubba", UITheme.GOLD_DIM.lightened(0.25), UITheme.FONT_TINY))
		var names := PackedStringArray()
		for tech: Variant in techs:
			names.append(String(tech))
		column.add_child(UIKit.wrapped(", ".join(names) + ".", UITheme.FONT_SMALL, UITheme.TEXT_DIM))
	return column


func _chronicle(summary: Dictionary) -> Control:
	var column := UIKit.vbox(7)
	var lines: Array = summary.get("notable", [])
	if lines.is_empty():
		column.add_child(UIKit.wrapped("The chronicle is silent.", UITheme.FONT_SMALL + 1, UITheme.TEXT_DIM, UITheme.body_italic()))
	for line: Dictionary in lines:
		var row := UIKit.hbox(8)
		var icon := Icon.new(UIText.chronicle_icon(String(line.get("kind", ""))), 16, UITheme.TEXT_DIM)
		icon.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		row.add_child(icon)
		var texts := UIKit.vbox(-1)
		texts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		texts.add_child(UIKit.caption("Year %d" % int(line.get("year", 1)), UITheme.GOLD_DIM.lightened(0.25), UITheme.FONT_TINY))
		texts.add_child(UIKit.wrapped(String(line.get("text", "")), UITheme.FONT_SMALL, UITheme.SALT))
		row.add_child(texts)
		column.add_child(row)
	return column
