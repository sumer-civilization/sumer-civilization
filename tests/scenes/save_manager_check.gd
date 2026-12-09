extends Node
## Scene-tree check for the SaveManager autoload (needs autoloads, so it is not part of
## tools/test.sh): godot --headless --path . res://tests/scenes/save_manager_check.tscn

const SLOT := "__selftest"


func _ready() -> void:
	var ok := true
	var sim = CampaignState.new_campaign(11)
	for i in 45:
		sim.step_day()
	ok = _expect(SaveManager.save_slot(SLOT), "save_slot succeeds") and ok
	ok = _expect(SaveManager.has_slot(SLOT), "slot exists") and ok
	var payload := SaveManager.read_slot(SLOT)
	ok = _expect(not payload.is_empty(), "slot readable") and ok
	ok = _expect(int(payload["meta"]["year"]) == sim.year(), "header year") and ok
	var before := JSON.stringify(sim.to_dict())
	var restored = CampaignState.load_from_dict(payload["sim"])
	ok = _expect(JSON.stringify(restored.to_dict()) == before, "restored sim identical") and ok
	var listed := false
	for meta in SaveManager.list_slots():
		if meta["slot"] == SLOT:
			listed = true
	ok = _expect(listed, "slot listed") and ok
	SaveManager.delete_slot(SLOT)
	ok = _expect(not SaveManager.has_slot(SLOT), "slot deleted") and ok
	print("SaveManager check: ", "PASS" if ok else "FAIL")
	get_tree().quit(0 if ok else 1)


func _expect(condition: bool, label: String) -> bool:
	if not condition:
		print("  FAILED: ", label)
	return condition
