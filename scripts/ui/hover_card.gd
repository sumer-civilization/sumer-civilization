extends PanelContainer
## Instant hover card for HUD entries (resources, meters, dock buttons...). One instance is
## shared by the whole HUD: controls register a provider with `attach()` and the card shows
## whatever that provider returns while the pointer is over the control.
##
## Content dictionary (every key optional):
##   title: String            Cinzel heading
##   subtitle: String         italic line under the title (Sumerian name)
##   tag: String              small caption on the right of the title (category, hotkey)
##   body: String             wrapped paragraph
##   rows: Array              [{ icon: StringName, text: String, value: String, color: Color }]
##   notes: PackedStringArray small dim wrapped lines
##   footer: String           dim last line (hotkeys)

const UITheme := preload("res://scripts/ui/ui_theme.gd")
const Icon := preload("res://scripts/ui/icon.gd")

const CARD_WIDTH := 300.0
const GAP := 8.0

var _box: VBoxContainer
var _anchor: Control
var _side: int = SIDE_BOTTOM
var _gap: float = GAP
var _provider: Callable
var _content_hash: int = 0
var _settle: int = 0


func _init() -> void:
	theme_type_variation = &"CardPanel"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = Vector2(CARD_WIDTH, 0)
	visible = false
	z_index = 20
	_box = VBoxContainer.new()
	_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_box.add_theme_constant_override(&"separation", 5)
	add_child(_box)


## Shows the card while the pointer is over `control`. `provider` returns a content dictionary
## (an empty one shows nothing). `side` is where the card opens relative to the control.
## `gap` is the distance kept from the control (use a larger one to clear a surrounding panel).
func attach(control: Control, provider: Callable, side: int = SIDE_BOTTOM, gap: float = GAP) -> void:
	if control.mouse_filter == Control.MOUSE_FILTER_IGNORE:
		control.mouse_filter = Control.MOUSE_FILTER_STOP
	control.mouse_entered.connect(_on_entered.bind(control, provider, side, gap))
	control.mouse_exited.connect(_on_exited.bind(control))


func show_for(control: Control, provider: Callable, side: int = SIDE_BOTTOM, gap: float = GAP) -> void:
	_on_entered(control, provider, side, gap)


func hide_card() -> void:
	_anchor = null
	visible = false


## Re-queries the provider of the hovered control (call when the underlying data changed).
func refresh() -> void:
	if _anchor == null or not is_instance_valid(_anchor) or not _provider.is_valid():
		return
	_apply(_provider.call())


func _on_entered(control: Control, provider: Callable, side: int, gap: float = GAP) -> void:
	_anchor = control
	_provider = provider
	_side = side
	_gap = gap
	_content_hash = 0
	_apply(provider.call())


func _on_exited(control: Control) -> void:
	if _anchor == control:
		hide_card()


func _apply(content: Dictionary) -> void:
	if content.is_empty():
		visible = false
		return
	var h := content.hash()
	if h == _content_hash and visible:
		return
	_content_hash = h
	for child in _box.get_children():
		_box.remove_child(child)
		child.queue_free()
	_build(content)
	if not visible:
		modulate.a = 0.0
		_settle = 2
	visible = true
	size = Vector2(CARD_WIDTH, 0)


func _build(content: Dictionary) -> void:
	var title := String(content.get("title", ""))
	if title != "":
		var head := HBoxContainer.new()
		head.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var title_label := UITheme.label(title, 15, UITheme.GOLD_BRIGHT, UITheme.display(700))
		title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		title_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		head.add_child(title_label)
		var tag := String(content.get("tag", ""))
		if tag != "":
			var tag_label := UITheme.label(tag.to_upper(), UITheme.FONT_TINY, UITheme.TEXT_DIM, UITheme.body(700))
			tag_label.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
			head.add_child(tag_label)
		_box.add_child(head)
	var subtitle := String(content.get("subtitle", ""))
	if subtitle != "":
		_box.add_child(UITheme.label(subtitle, UITheme.FONT_SMALL, UITheme.TEXT_DIM, UITheme.body_italic()))
	var body := String(content.get("body", ""))
	if body != "":
		_box.add_child(_wrapped(body, UITheme.FONT_SMALL + 1, UITheme.SALT))
	var rows: Array = content.get("rows", [])
	if not rows.is_empty():
		_box.add_child(UITheme.h_rule())
		for row: Dictionary in rows:
			_box.add_child(_row(row))
	var notes: PackedStringArray = content.get("notes", PackedStringArray())
	if not notes.is_empty():
		_box.add_child(UITheme.h_rule())
		for note in notes:
			_box.add_child(_wrapped(note, UITheme.FONT_SMALL, UITheme.TEXT_DIM))
	var footer := String(content.get("footer", ""))
	if footer != "":
		_box.add_child(_wrapped(footer, UITheme.FONT_SMALL - 1, UITheme.GOLD_DIM.lightened(0.25)))


func _wrapped(text: String, font_size: int, color: Color) -> Label:
	var l := UITheme.label(text, font_size, color)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size = Vector2(CARD_WIDTH - 26.0, 0)
	return l


func _row(row: Dictionary) -> Control:
	var line := HBoxContainer.new()
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.add_theme_constant_override(&"separation", 6)
	var color: Color = row.get("color", UITheme.SALT)
	var icon_id: StringName = row.get("icon", &"")
	if icon_id != &"":
		line.add_child(Icon.new(icon_id, 16))
	var text := UITheme.label(String(row.get("text", "")), UITheme.FONT_SMALL + 1, color)
	text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	line.add_child(text)
	var value := String(row.get("value", ""))
	if value != "":
		line.add_child(UITheme.label(value, UITheme.FONT_SMALL + 1, color, UITheme.numeric(600)))
	return line


func _process(_delta: float) -> void:
	if not visible:
		return
	if _anchor == null or not is_instance_valid(_anchor) or not _anchor.is_visible_in_tree():
		hide_card()
		return
	# Keep the card shrunk to its content (wrapped labels settle a frame late) and in view.
	size = Vector2(CARD_WIDTH, 0)
	var anchor_rect := _anchor.get_global_rect()
	var view := get_viewport_rect().size
	var pos := Vector2.ZERO
	match _side:
		SIDE_TOP:
			pos = Vector2(anchor_rect.get_center().x - size.x * 0.5, anchor_rect.position.y - size.y - _gap)
		SIDE_LEFT:
			pos = Vector2(anchor_rect.position.x - size.x - _gap, anchor_rect.position.y)
		SIDE_RIGHT:
			pos = Vector2(anchor_rect.end.x + _gap, anchor_rect.position.y)
		_:
			pos = Vector2(anchor_rect.get_center().x - size.x * 0.5, anchor_rect.end.y + _gap)
	pos.x = clampf(pos.x, 8.0, maxf(8.0, view.x - size.x - 8.0))
	pos.y = clampf(pos.y, 8.0, maxf(8.0, view.y - size.y - 8.0))
	global_position = pos.round()
	if _settle > 0:
		_settle -= 1
		if _settle == 0:
			modulate.a = 1.0
