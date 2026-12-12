extends RefCounted
## The one UI Theme, built in code: carved-basalt dark panels with bronze-gold hairlines,
## clay-tablet light panels for narrative modals, lapis accents for decrees / sacred things,
## salt-white text. Colours follow the GDD palette (section 5.2).
##
## Usage: `root_control.theme = UITheme.theme()`; styled variants are exposed as theme type
## variations (`control.theme_type_variation = &"DockButton"`), plus a few stylebox / label
## factories for one-off pieces.

const FONT_DIR := "res://assets/fonts/"

# --- Palette -------------------------------------------------------------------------------
const BASALT := Color("#161310")        ## darkest carved basalt
const BASALT_PANEL := Color("#1F1B17")  ## panel fill
const BASALT_RAISED := Color("#2B2520") ## buttons, raised facets
const BASALT_EDGE := Color("#40372E")   ## quiet borders / dividers
const GOLD := Color("#D9A441")          ## burnished bronze-gold: active controls, hairlines
const GOLD_DIM := Color("#8A6A2E")
const GOLD_BRIGHT := Color("#F2C76B")
const GOLD_WASH := Color("#3A2D17")     ## pressed / selected fill
const SALT := Color("#E8DFCE")          ## primary text
const TEXT_DIM := Color("#A99D89")
const TEXT_FAINT := Color("#6E6557")
const LAPIS := Color("#1D3E8A")
const LAPIS_LIGHT := Color("#3B6FD4")
const LAPIS_PALE := Color("#8FB0EE")
const LAPIS_DEEP := Color("#111C3D")       ## book covers, night panels
const TEAL := Color("#2E6F73")
const TEAL_LIGHT := Color("#4FA3A5")
const GREEN := Color("#6E8F3D")
const GREEN_LIGHT := Color("#A8B84E")
const MUDBRICK := Color("#C89258")
const MUDBRICK_DARK := Color("#9A6338")
const WARNING := Color("#E9A23B")
const CRISIS := Color("#D8573F")
const GOOD := Color("#A8B84E")
# Clay tablet (narrative modals)
const CLAY := Color("#DDBD92")
const CLAY_LIGHT := Color("#E9D0A9")
const CLAY_SHADE := Color("#C9A273")
const CLAY_EDGE := Color("#8C5A33")
const INK := Color("#2A1D13")
const INK_DIM := Color("#6A4D35")
const INK_RED := Color("#9C3A22")

# --- Metrics -------------------------------------------------------------------------------
const PAD := 8          ## base spacing unit
const TOP_BAR_HEIGHT := 46
const FONT_BODY := 14
const FONT_SMALL := 12
const FONT_TINY := 10
const FONT_NUM := 15
const FONT_HEADING := 17
const FONT_TITLE := 26

static var _fonts: Dictionary = {}
static var _theme: Theme


## Colour for a notice kind (&"info" | &"good" | &"warning" | &"crisis").
static func kind_color(kind: StringName) -> Color:
	match kind:
		&"good":
			return GOOD
		&"warning":
			return WARNING
		&"crisis":
			return CRISIS
	return LAPIS_PALE


# --- Fonts ---------------------------------------------------------------------------------

## Loads a font file from assets/fonts (imported resource when available, raw file otherwise,
## engine default font as the last resort). Cached.
static func font_file(file: String) -> Font:
	if _fonts.has(file):
		return _fonts[file]
	var path := FONT_DIR + file
	var result: Font = null
	if ResourceLoader.exists(path):
		result = load(path) as Font
	if result == null and FileAccess.file_exists(path):
		var raw := FontFile.new()
		if raw.load_dynamic_font(path) == OK:
			result = raw
	if result == null:
		result = ThemeDB.fallback_font
	_fonts[file] = result
	return result


## Plus Jakarta Sans. weight: 400 | 500 | 600 | 700.
static func body(weight: int = 400) -> Font:
	return font_file("plus-jakarta-sans-latin-%d-normal.woff2" % weight)


static func body_italic() -> Font:
	return font_file("plus-jakarta-sans-latin-400-italic.woff2")


## Cinzel. weight: 400 | 600 | 700.
static func display(weight: int = 600) -> Font:
	return font_file("cinzel-latin-%d-normal.woff2" % weight)


## Body font with tabular figures, so changing amounts do not jitter.
static func numeric(weight: int = 600) -> Font:
	var key := "numeric-%d" % weight
	if _fonts.has(key):
		return _fonts[key]
	var variation := FontVariation.new()
	variation.base_font = body(weight)
	var ts := TextServerManager.get_primary_interface()
	if ts != null:
		variation.opentype_features = {ts.name_to_tag("tnum"): 1, ts.name_to_tag("lnum"): 1}
	_fonts[key] = variation
	return variation


## Cinzel with a little tracking for small-caps style captions.
static func caption() -> Font:
	var key := "caption"
	if _fonts.has(key):
		return _fonts[key]
	var variation := FontVariation.new()
	variation.base_font = display(700)
	variation.spacing_glyph = 1
	_fonts[key] = variation
	return variation


# --- Stylebox factories --------------------------------------------------------------------

static func flat(bg: Color, border: Color = Color.TRANSPARENT, border_width: int = 0, radius: int = 2, margin_h: float = 8.0, margin_v: float = 6.0) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(border_width)
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = margin_h
	sb.content_margin_right = margin_h
	sb.content_margin_top = margin_v
	sb.content_margin_bottom = margin_v
	sb.anti_aliasing = true
	return sb


## Dark floating panel: basalt fill, gold hairline, soft drop shadow.
static func panel_style(margin_h: float = 12.0, margin_v: float = 10.0, alpha: float = 0.96) -> StyleBoxFlat:
	var sb := flat(Color(BASALT_PANEL, alpha), GOLD_DIM, 1, 3, margin_h, margin_v)
	sb.shadow_color = Color(0, 0, 0, 0.35)
	sb.shadow_size = 8
	sb.shadow_offset = Vector2(0, 2)
	return sb


## Full-width top bar: basalt slab with a gold hairline along its lower edge.
static func top_bar_style() -> StyleBoxFlat:
	var sb := flat(Color(BASALT, 0.97), GOLD_DIM, 0, 0, 12.0, 4.0)
	sb.border_width_bottom = 1
	sb.shadow_color = Color(0, 0, 0, 0.35)
	sb.shadow_size = 6
	return sb


## Clay-tablet panel for narrative modals.
static func clay_style(margin_h: float = 28.0, margin_v: float = 24.0) -> StyleBoxFlat:
	var sb := flat(CLAY, CLAY_EDGE, 2, 6, margin_h, margin_v)
	sb.shadow_color = Color(0, 0, 0, 0.5)
	sb.shadow_size = 24
	sb.shadow_offset = Vector2(0, 6)
	return sb


## Cover of the Book of Royal Decrees: deep lapis board with a bronze-gold hairline.
static func lapis_style(margin_h: float = 22.0, margin_v: float = 18.0) -> StyleBoxFlat:
	var sb := flat(LAPIS_DEEP, GOLD_DIM.lightened(0.15), 2, 6, margin_h, margin_v)
	sb.shadow_color = Color(0, 0, 0, 0.55)
	sb.shadow_size = 26
	sb.shadow_offset = Vector2(0, 6)
	return sb


## A pressed-clay page (book pages, tablets set into darker frames).
static func page_style(margin_h: float = 18.0, margin_v: float = 14.0) -> StyleBoxFlat:
	return flat(CLAY, CLAY_EDGE, 1, 3, margin_h, margin_v)


## Carved basalt stele: a dark stone slab with a rounded top and a double gold edge.
static func stele_style(margin_h: float = 34.0, margin_v: float = 26.0) -> StyleBoxFlat:
	var sb := flat(Color("#1B1714"), GOLD_DIM, 2, 4, margin_h, margin_v)
	sb.corner_radius_top_left = 34
	sb.corner_radius_top_right = 34
	sb.shadow_color = Color(0, 0, 0, 0.6)
	sb.shadow_size = 30
	sb.shadow_offset = Vector2(0, 8)
	return sb


## Sunken well inside a dark panel (lists, slots, registers).
static func inset_style(margin_h: float = 10.0, margin_v: float = 8.0) -> StyleBoxFlat:
	return flat(Color(BASALT, 0.85), BASALT_EDGE, 1, 3, margin_h, margin_v)


static func focus_style(color: Color = LAPIS_LIGHT, radius: int = 2) -> StyleBoxFlat:
	var sb := flat(Color.TRANSPARENT, color, 2, radius, 0.0, 0.0)
	sb.draw_center = false
	sb.expand_margin_left = 2
	sb.expand_margin_right = 2
	sb.expand_margin_top = 2
	sb.expand_margin_bottom = 2
	return sb


# --- Control factories ---------------------------------------------------------------------

## Label with explicit font / size / colour; ignores the mouse.
static func label(text: String = "", size: int = FONT_BODY, color: Color = SALT, font: Font = null) -> Label:
	var l := Label.new()
	l.text = text
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.add_theme_font_size_override(&"font_size", size)
	l.add_theme_color_override(&"font_color", color)
	if font != null:
		l.add_theme_font_override(&"font", font)
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	return l


## Thin vertical divider for bars.
static func v_rule(color: Color = BASALT_EDGE, height: int = 24) -> Control:
	var holder := CenterContainer.new()
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	holder.custom_minimum_size = Vector2(17, 0)
	var rule := ColorRect.new()
	rule.color = color
	rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rule.custom_minimum_size = Vector2(1, height)
	holder.add_child(rule)
	return holder


static func h_rule(color: Color = BASALT_EDGE) -> Control:
	var rule := ColorRect.new()
	rule.color = color
	rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rule.custom_minimum_size = Vector2(0, 1)
	return rule


# --- Theme ---------------------------------------------------------------------------------

static func theme() -> Theme:
	if _theme == null:
		_theme = _build()
	return _theme


static func _build() -> Theme:
	var t := Theme.new()
	t.default_font = body(500)
	t.default_font_size = FONT_BODY

	# Labels
	t.set_color(&"font_color", &"Label", SALT)
	t.set_font_size(&"font_size", &"Label", FONT_BODY)
	t.set_constant(&"line_spacing", &"Label", 2)

	# Panels
	t.set_stylebox(&"panel", &"PanelContainer", panel_style())
	t.set_stylebox(&"panel", &"Panel", panel_style())
	_variation(t, &"TopBar", &"PanelContainer")
	t.set_stylebox(&"panel", &"TopBar", top_bar_style())
	_variation(t, &"ClayPanel", &"PanelContainer")
	t.set_stylebox(&"panel", &"ClayPanel", clay_style())
	_variation(t, &"CardPanel", &"PanelContainer")
	t.set_stylebox(&"panel", &"CardPanel", panel_style(12.0, 10.0, 0.98))
	_variation(t, &"TipPanel", &"PanelContainer")
	t.set_stylebox(&"panel", &"TipPanel", panel_style(9.0, 6.0, 0.94))
	_variation(t, &"PillPanel", &"PanelContainer")
	var pill := flat(Color(BASALT, 0.9), GOLD_DIM, 1, 11, 12.0, 3.0)
	t.set_stylebox(&"panel", &"PillPanel", pill)

	# Buttons (default: small carved key)
	_button(t, &"Button", BASALT_RAISED, BASALT_EDGE, 8.0, 4.0)
	t.set_font(&"font", &"Button", body(600))
	t.set_font_size(&"font_size", &"Button", FONT_SMALL + 1)

	# Square tool buttons in the dock
	_variation(t, &"DockButton", &"Button")
	_button(t, &"DockButton", BASALT_RAISED, BASALT_EDGE, 2.0, 2.0)

	# Compact HUD keys (speed controls, lens toggles)
	_variation(t, &"HudButton", &"Button")
	_button(t, &"HudButton", Color(BASALT_RAISED, 0.0), Color(BASALT_EDGE, 0.0), 6.0, 2.0)
	t.set_font(&"font", &"HudButton", numeric(700))
	t.set_font_size(&"font_size", &"HudButton", FONT_SMALL + 1)

	# Lapis action button (decree-like, important positive action)
	_variation(t, &"LapisButton", &"Button")
	_button(t, &"LapisButton", LAPIS.darkened(0.25), LAPIS_LIGHT.darkened(0.2), 10.0, 5.0)
	t.set_stylebox(&"hover", &"LapisButton", flat(LAPIS, LAPIS_PALE, 1, 2, 10.0, 5.0))
	t.set_stylebox(&"pressed", &"LapisButton", flat(LAPIS.darkened(0.4), LAPIS_PALE, 1, 2, 10.0, 5.0))
	t.set_color(&"font_hover_color", &"LapisButton", Color.WHITE)
	t.set_color(&"font_pressed_color", &"LapisButton", LAPIS_PALE)

	# Destructive button
	_variation(t, &"DangerButton", &"Button")
	_button(t, &"DangerButton", Color("#3A1C16"), Color("#7A3528"), 10.0, 5.0)
	t.set_stylebox(&"hover", &"DangerButton", flat(Color("#55241A"), CRISIS, 1, 2, 10.0, 5.0))
	t.set_stylebox(&"pressed", &"DangerButton", flat(Color("#2A130F"), CRISIS, 1, 2, 10.0, 5.0))
	t.set_color(&"font_color", &"DangerButton", Color("#F0B9AC"))
	t.set_color(&"font_hover_color", &"DangerButton", Color.WHITE)
	t.set_color(&"font_pressed_color", &"DangerButton", Color("#F0B9AC"))

	# Large title-screen entries
	_variation(t, &"TitleButton", &"Button")
	_button(t, &"TitleButton", Color(BASALT, 0.72), Color(GOLD_DIM, 0.55), 18.0, 9.0)
	t.set_stylebox(&"hover", &"TitleButton", flat(Color(GOLD_WASH, 0.92), GOLD, 1, 2, 18.0, 9.0))
	t.set_stylebox(&"focus", &"TitleButton", focus_style(GOLD, 2))
	t.set_font(&"font", &"TitleButton", display(600))
	t.set_font_size(&"font_size", &"TitleButton", 19)

	# Buttons pressed into clay (book pages, tablets)
	_variation(t, &"ClayButton", &"Button")
	t.set_stylebox(&"normal", &"ClayButton", flat(CLAY_LIGHT, CLAY_EDGE, 1, 3, 12.0, 6.0))
	t.set_stylebox(&"hover", &"ClayButton", flat(Color("#F3E0BE"), LAPIS, 2, 3, 11.0, 5.0))
	t.set_stylebox(&"pressed", &"ClayButton", flat(CLAY_SHADE, LAPIS, 2, 3, 11.0, 5.0))
	t.set_stylebox(&"disabled", &"ClayButton", flat(Color(CLAY_SHADE, 0.55), Color(CLAY_EDGE, 0.45), 1, 3, 12.0, 6.0))
	t.set_stylebox(&"focus", &"ClayButton", focus_style(LAPIS_LIGHT, 3))
	t.set_color(&"font_color", &"ClayButton", INK)
	t.set_color(&"font_hover_color", &"ClayButton", LAPIS)
	t.set_color(&"font_pressed_color", &"ClayButton", LAPIS)
	t.set_color(&"font_focus_color", &"ClayButton", INK)
	t.set_color(&"font_disabled_color", &"ClayButton", Color(INK_DIM, 0.7))

	# Panels of the strategy screens
	_variation(t, &"LapisPanel", &"PanelContainer")
	t.set_stylebox(&"panel", &"LapisPanel", lapis_style())
	_variation(t, &"PagePanel", &"PanelContainer")
	t.set_stylebox(&"panel", &"PagePanel", page_style())
	_variation(t, &"StelePanel", &"PanelContainer")
	t.set_stylebox(&"panel", &"StelePanel", stele_style())
	_variation(t, &"InsetPanel", &"PanelContainer")
	t.set_stylebox(&"panel", &"InsetPanel", inset_style())
	_variation(t, &"ScreenPanel", &"PanelContainer")
	var screen := panel_style(22.0, 18.0, 0.985)
	screen.shadow_size = 26
	screen.shadow_color = Color(0, 0, 0, 0.55)
	screen.shadow_offset = Vector2(0, 6)
	t.set_stylebox(&"panel", &"ScreenPanel", screen)

	# Text fields
	t.set_stylebox(&"normal", &"LineEdit", flat(BASALT, BASALT_EDGE, 1, 2, 8.0, 5.0))
	t.set_stylebox(&"focus", &"LineEdit", flat(BASALT, GOLD, 1, 2, 8.0, 5.0))
	t.set_stylebox(&"read_only", &"LineEdit", flat(Color(BASALT, 0.6), Color(BASALT_EDGE, 0.6), 1, 2, 8.0, 5.0))
	t.set_color(&"font_color", &"LineEdit", SALT)
	t.set_color(&"font_placeholder_color", &"LineEdit", TEXT_FAINT)
	t.set_color(&"caret_color", &"LineEdit", GOLD_BRIGHT)
	t.set_color(&"selection_color", &"LineEdit", Color(LAPIS_LIGHT, 0.55))
	t.set_font(&"font", &"LineEdit", numeric(600))
	t.set_font_size(&"font_size", &"LineEdit", FONT_BODY)

	# Scroll bars: a thin bronze thread
	for bar: StringName in [&"VScrollBar", &"HScrollBar"]:
		var track_style := flat(Color(0, 0, 0, 0.18), Color.TRANSPARENT, 0, 3, 3.0, 3.0)
		t.set_stylebox(&"scroll", bar, track_style)
		t.set_stylebox(&"scroll_focus", bar, track_style)
		t.set_stylebox(&"grabber", bar, flat(Color(GOLD_DIM, 0.75), Color.TRANSPARENT, 0, 3, 3.0, 3.0))
		t.set_stylebox(&"grabber_highlight", bar, flat(GOLD, Color.TRANSPARENT, 0, 3, 3.0, 3.0))
		t.set_stylebox(&"grabber_pressed", bar, flat(GOLD_BRIGHT, Color.TRANSPARENT, 0, 3, 3.0, 3.0))

	# Progress bars
	var track := flat(BASALT, BASALT_EDGE, 1, 2, 0.0, 0.0)
	var fill := flat(GOLD, Color.TRANSPARENT, 0, 2, 0.0, 0.0)
	t.set_stylebox(&"background", &"ProgressBar", track)
	t.set_stylebox(&"fill", &"ProgressBar", fill)
	t.set_font_size(&"font_size", &"ProgressBar", FONT_TINY)

	# Separators
	var sep := StyleBoxLine.new()
	sep.color = BASALT_EDGE
	sep.thickness = 1
	t.set_stylebox(&"separator", &"HSeparator", sep)
	t.set_constant(&"separation", &"HSeparator", 9)
	var vsep := StyleBoxLine.new()
	vsep.color = BASALT_EDGE
	vsep.thickness = 1
	vsep.vertical = true
	t.set_stylebox(&"separator", &"VSeparator", vsep)
	t.set_constant(&"separation", &"VSeparator", 13)

	# Built-in tooltips (only used as a fallback; the HUD uses its own hover card)
	t.set_stylebox(&"panel", &"TooltipPanel", panel_style(9.0, 6.0, 0.98))
	t.set_color(&"font_color", &"TooltipLabel", SALT)
	t.set_font_size(&"font_size", &"TooltipLabel", FONT_SMALL)

	# Containers
	t.set_constant(&"separation", &"HBoxContainer", 6)
	t.set_constant(&"separation", &"VBoxContainer", 6)
	return t


static func _variation(t: Theme, variation: StringName, base: StringName) -> void:
	t.set_type_variation(variation, base)


static func _button(t: Theme, type: StringName, bg: Color, edge: Color, margin_h: float, margin_v: float) -> void:
	t.set_stylebox(&"normal", type, flat(bg, edge, 1, 2, margin_h, margin_v))
	t.set_stylebox(&"hover", type, flat(BASALT_RAISED.lightened(0.06), GOLD_DIM, 1, 2, margin_h, margin_v))
	t.set_stylebox(&"pressed", type, flat(GOLD_WASH, GOLD, 1, 2, margin_h, margin_v))
	t.set_stylebox(&"hover_pressed", type, flat(GOLD_WASH.lightened(0.05), GOLD_BRIGHT, 1, 2, margin_h, margin_v))
	t.set_stylebox(&"disabled", type, flat(Color(BASALT_PANEL, 0.6), Color(BASALT_EDGE, 0.6), 1, 2, margin_h, margin_v))
	t.set_stylebox(&"focus", type, focus_style())
	t.set_color(&"font_color", type, SALT)
	t.set_color(&"font_hover_color", type, GOLD_BRIGHT)
	t.set_color(&"font_pressed_color", type, GOLD)
	t.set_color(&"font_hover_pressed_color", type, GOLD_BRIGHT)
	t.set_color(&"font_focus_color", type, SALT)
	t.set_color(&"font_disabled_color", type, TEXT_FAINT)
