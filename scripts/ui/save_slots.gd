extends VBoxContainer
## List of save slots (SaveManager.list_slots()): one row per slot with its header (year,
## act, patron, map, citizens, when it was saved, outcome), a primary action and an optional
## two-step delete. Used by the main menu's Load screen and the in-game system menu.

const UITheme := preload("res://scripts/ui/ui_theme.gd")
const UIText := preload("res://scripts/ui/ui_text.gd")
const UIKit := preload("res://scripts/ui/ui_kit.gd")
const Icon := preload("res://scripts/ui/icon.gd")
const Deities := preload("res://scripts/sim/deities.gd")

## Primary action pressed on a slot ("Load", "Overwrite").
signal slot_chosen(slot: String)
signal slot_deleted(slot: String)

var action_label := "Load"
var allow_delete := true
var empty_text := "No reign has been pressed into clay yet."
## Row count after the last refresh.
var slot_count := 0

var _list: VBoxContainer
var _scroll: ScrollContainer
var _confirm_delete := ""


func _init(list_height: float = 360.0) -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_list = UIKit.vbox(6)
	_scroll = UIKit.scroll(_list, list_height)
	add_child(_scroll)


func refresh() -> void:
	UIKit.clear(_list)
	var slots: Array = SaveManager.list_slots()
	slot_count = slots.size()
	if slots.is_empty():
		var empty := UIKit.wrapped(empty_text, UITheme.FONT_BODY, UITheme.TEXT_DIM, UITheme.body_italic())
		empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_list.add_child(UIKit.gap(0, 30))
		_list.add_child(empty)
		return
	var now := int(Time.get_unix_time_from_system())
	for meta: Dictionary in slots:
		_list.add_child(_row(meta, now))


func _row(meta: Dictionary, now: int) -> Control:
	var slot := String(meta.get("slot", ""))
	var row_panel := PanelContainer.new()
	row_panel.theme_type_variation = &"InsetPanel"
	row_panel.mouse_filter = Control.MOUSE_FILTER_PASS
	var row := UIKit.hbox(12)
	row_panel.add_child(row)

	var deity_id := StringName(String(meta.get("deity", "")))
	var emblem := Icon.new(StringName("deity_" + String(deity_id)), 34)
	row.add_child(emblem)

	var texts := UIKit.vbox(-1)
	texts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var head := UIKit.hbox(10)
	head.add_child(UITheme.label(UIText.slot_title(slot), UITheme.FONT_BODY + 1, UITheme.GOLD_BRIGHT, UITheme.body(700)))
	var outcome := String(meta.get("outcome", ""))
	if outcome != "":
		var victory := UIText.outcome_is_victory(StringName(outcome))
		head.add_child(UIKit.caption(UIText.outcome_title(StringName(outcome)), UITheme.GOLD if victory else UITheme.CRISIS, UITheme.FONT_TINY))
	texts.add_child(head)
	var deity_name := Deities.display_name(deity_id) if deity_id != &"" else ""
	var summary := UITheme.label(UIText.slot_summary(meta, deity_name), UITheme.FONT_SMALL + 1, UITheme.SALT, UITheme.numeric(500))
	summary.clip_text = true
	texts.add_child(summary)
	var when := UIText.ago_text(int(meta.get("saved_at", 0)), now)
	texts.add_child(UITheme.label(("Saved " + when) if when != "" else "", UITheme.FONT_SMALL, UITheme.TEXT_DIM))
	row.add_child(texts)

	var buttons := UIKit.hbox(6)
	buttons.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var primary := UIKit.button(action_label, &"LapisButton", _on_chosen.bind(slot))
	primary.name = "Primary"
	buttons.add_child(primary)
	if allow_delete:
		if _confirm_delete == slot:
			buttons.add_child(UIKit.button("Break the tablet", &"DangerButton", _on_delete_confirmed.bind(slot)))
			buttons.add_child(UIKit.button("Keep", &"", _on_delete_cancelled))
		else:
			buttons.add_child(UIKit.button("Delete", &"", _on_delete_pressed.bind(slot)))
	row.add_child(buttons)
	return row_panel


func _on_chosen(slot: String) -> void:
	slot_chosen.emit(slot)


func _on_delete_pressed(slot: String) -> void:
	_confirm_delete = slot
	refresh()


func _on_delete_cancelled() -> void:
	_confirm_delete = ""
	refresh()


func _on_delete_confirmed(slot: String) -> void:
	_confirm_delete = ""
	SaveManager.delete_slot(slot)
	refresh()
	slot_deleted.emit(slot)
