extends "res://scripts/ui/screen_panel.gd"
## End of the campaign: the Sumerian King List stele. Shows the reign summary on a carved
## basalt slab and offers what comes next. The owner (game_ui.gd) engraves the summary into
## the KingList archive and reacts to `choice`.

const SteleTablet := preload("res://scripts/ui/stele_tablet.gd")

const CHOICE_MENU := &"menu"
const CHOICE_NEW_REIGN := &"new_reign"
const CHOICE_STAY := &"stay"

signal choice(id: StringName)

var summary: Dictionary = {}
var _tablet: SteleTablet
var _engraved: Label
var _locked := false


func _init() -> void:
	super()
	z_index = 70
	dismissable = false
	var box := build_frame(&"StelePanel", Vector2(1120, 0), "", "", false, 0.8)
	_tablet = SteleTablet.new()
	box.add_child(_tablet)
	box.add_child(UIKit.diamond_rule(UITheme.GOLD_DIM))
	_engraved = UITheme.label("", UITheme.FONT_SMALL + 1, UITheme.TEXT_DIM, UITheme.body_italic())
	_engraved.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_engraved)
	var row := UIKit.hbox(12)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	var to_menu := UIKit.button("Seal the King List and return to the main menu", &"TitleButton", _choose.bind(CHOICE_MENU))
	to_menu.name = "ToMenu"
	to_menu.add_theme_font_size_override(&"font_size", 16)
	row.add_child(to_menu)
	var again := UIKit.button("Begin a new reign", &"TitleButton", _choose.bind(CHOICE_NEW_REIGN))
	again.name = "NewReign"
	again.add_theme_font_size_override(&"font_size", 16)
	row.add_child(again)
	var stay := UIKit.button("Stay and survey the valley", &"", _choose.bind(CHOICE_STAY))
	stay.name = "Stay"
	stay.flat = true
	row.add_child(stay)
	box.add_child(row)


## `engraved`: whether this reign was newly pressed into the King List just now.
func show_summary(p_summary: Dictionary, engraved: bool) -> void:
	summary = p_summary
	_locked = false
	_tablet.show_summary(summary)
	_engraved.text = "Your name has been pressed into the Sumerian King List." if engraved else "This reign already stands in the Sumerian King List."
	open()


## Esc puts the stele aside (time stays stopped: the reign is over).
func handle_cancel() -> bool:
	_choose(CHOICE_STAY)
	return true


func _choose(id: StringName) -> void:
	if _locked or not is_open():
		return
	_locked = true
	choice.emit(id)
