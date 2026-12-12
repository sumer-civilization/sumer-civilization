extends RefCounted
## Small control factories shared by the strategy screens and the main menu, so every screen
## builds its tree the same way (mouse filters, wrapping, button variants).

const UITheme := preload("res://scripts/ui/ui_theme.gd")
const Icon := preload("res://scripts/ui/icon.gd")


static func vbox(separation: int = 6) -> VBoxContainer:
	var box := VBoxContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_theme_constant_override(&"separation", separation)
	return box


static func hbox(separation: int = 6) -> HBoxContainer:
	var box := HBoxContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_theme_constant_override(&"separation", separation)
	return box


## Invisible stretch that pushes siblings apart.
static func spacer(horizontal: bool = true) -> Control:
	var gap := Control.new()
	gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if horizontal:
		gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	else:
		gap.size_flags_vertical = Control.SIZE_EXPAND_FILL
	return gap


static func gap(width: float, height: float = 0.0) -> Control:
	var g := Control.new()
	g.mouse_filter = Control.MOUSE_FILTER_IGNORE
	g.custom_minimum_size = Vector2(width, height)
	return g


## Word-wrapped label that fills the width it is given.
static func wrapped(text: String, size: int = UITheme.FONT_BODY, color: Color = UITheme.SALT, font: Font = null) -> Label:
	var l := UITheme.label(text, size, color, font)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	return l


## Small-caps Cinzel caption.
static func caption(text: String, color: Color = UITheme.TEXT_DIM, size: int = UITheme.FONT_TINY + 1) -> Label:
	return UITheme.label(text.to_upper(), size, color, UITheme.caption())


static func button(text: String, variation: StringName = &"", handler: Callable = Callable()) -> Button:
	var b := Button.new()
	b.text = text
	if variation != &"":
		b.theme_type_variation = variation
	if handler.is_valid():
		b.pressed.connect(handler)
	return b


## Square "x" key for panel headers.
static func close_button(handler: Callable, color: Color = UITheme.TEXT_DIM) -> Button:
	var b := Button.new()
	b.theme_type_variation = &"HudButton"
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(28, 28)
	b.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	b.tooltip_text = "Close (Esc)"
	var icon := Icon.new(&"close", 14, color)
	icon.position = Vector2(7, 7)
	icon.size = Vector2(14, 14)
	b.add_child(icon)
	b.pressed.connect(handler)
	return b


## Vertical scroll area around `content` (horizontal scrolling off).
static func scroll(content: Control, min_height: float = 0.0) -> ScrollContainer:
	var area := ScrollContainer.new()
	area.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	area.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	area.size_flags_vertical = Control.SIZE_EXPAND_FILL
	area.custom_minimum_size = Vector2(0, min_height)
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	area.add_child(content)
	return area


static func clear(node: Node) -> void:
	for child in node.get_children():
		node.remove_child(child)
		child.queue_free()


## Horizontal rule of pressed cuneiform wedges (`accent` every seventh wedge).
static func wedge_rule(color: Color = UITheme.CLAY_EDGE, accent: Color = UITheme.LAPIS) -> Control:
	var rule := Control.new()
	rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rule.custom_minimum_size = Vector2(0, 10)
	rule.draw.connect(func() -> void:
		var y := rule.size.y * 0.5
		rule.draw_line(Vector2(0, y), Vector2(rule.size.x, y), Color(color, 0.55), 1.0)
		var x := 6.0
		var i := 0
		while x < rule.size.x - 6.0:
			var c := accent if i % 7 == 3 else color
			rule.draw_colored_polygon(PackedVector2Array([Vector2(x - 3.0, y - 3.5), Vector2(x + 3.0, y - 3.5), Vector2(x, y + 3.5)]), c)
			x += 22.0
			i += 1)
	return rule


## Gold hairline with a centred diamond (section breaks on dark panels).
static func diamond_rule(color: Color = UITheme.GOLD_DIM, width: float = 0.0) -> Control:
	var rule := Control.new()
	rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rule.custom_minimum_size = Vector2(width, 9)
	rule.draw.connect(func() -> void:
		var y := rule.size.y * 0.5
		var mid := rule.size.x * 0.5
		rule.draw_line(Vector2(0, y), Vector2(mid - 10.0, y), color, 1.0, true)
		rule.draw_line(Vector2(mid + 10.0, y), Vector2(rule.size.x, y), color, 1.0, true)
		rule.draw_colored_polygon(PackedVector2Array([Vector2(mid, y - 4.0), Vector2(mid + 4.0, y), Vector2(mid, y + 4.0), Vector2(mid - 4.0, y)]), color))
	return rule


## Icon followed by a label, as one row.
static func icon_label(icon_id: StringName, text: String, size: int = UITheme.FONT_BODY, color: Color = UITheme.SALT, icon_size: int = 16, font: Font = null) -> HBoxContainer:
	var row := hbox(6)
	row.add_child(Icon.new(icon_id, icon_size, color))
	row.add_child(UITheme.label(text, size, color, font))
	return row
