extends RefCounted
## Ziusudra's Great Barge (GDD 3.1, Victory 2). Static functions operating on a GameSim
## (`sim` is typed loosely to avoid a cyclic preload). Tuning: data/balance.json "ark"; the
## hull itself is the `great_barge` building (data/buildings.json).
##
## The project: research Ark Hull Waterproofing (sets flags.ark_unlocked) -> lay the hull down
## on a river bank (placement cost) -> the crew raises it, drawing its `materials` from the
## stores as progress runs 0 -> 1 -> once the Deluge has begun and the water has reached the
## slip, provision it and launch (building action "launch"), which sets flags.ark_launched.
## The campaign timeline turns that flag plus 5 Me tablets into the Ark ending.
## An unfinished hull that the water reaches first is lost like any flooded building site.

const BuildingInstance := preload("res://scripts/sim/building_instance.gd")
const Construction := preload("res://scripts/sim/construction.gd")

const TYPE := &"great_barge"
const LAUNCH := &"launch"
const DECREE := &"deluge_preparation"


static func _bal(sim) -> Dictionary:
	return sim.balance.get("ark", {})


## The Great Barge (finished or on the slip), null when none has been laid down.
static func barge(sim) -> BuildingInstance:
	for b: BuildingInstance in sim.buildings.values():
		if b.type == TYPE:
			return b
	return null


static func is_launched(sim) -> bool:
	return bool(sim.flags.get("ark_launched", false))


## Share of the citizens the barge takes aboard: everyone with the Barge of All Reeds decree,
## the chosen few with Ark of the Chosen, most of the city when no decree is carved.
static func passenger_share(sim) -> float:
	var shares: Dictionary = _bal(sim).get("passenger_share", {})
	var chosen := ""
	if sim.decrees != null:
		chosen = String(sim.decrees.chosen(DECREE))
	return clampf(float(shares.get(chosen, shares.get("default", 1.0))), 0.0, 1.0)


static func passengers(sim) -> int:
	return int(ceilf(float(sim.population) * passenger_share(sim)))


## Stores the launch takes aboard for the passengers: { "barley": n, "bitumen": n }.
static func provisions(sim) -> Dictionary:
	var bal := _bal(sim)
	var aboard := float(passengers(sim))
	return Construction.scaled_cost({
		"barley": aboard * float(bal.get("barley_per_passenger", 0.0)),
		"bitumen": float(bal.get("bitumen_base", 0.0)) + aboard * float(bal.get("bitumen_per_passenger", 0.0)),
	}, 1.0)


## True once the Rising Waters have begun.
static func deluge_begun(sim) -> bool:
	var event := String(_bal(sim).get("launch_event", "great_deluge"))
	return bool(sim.flags.get("event_" + event, false)) or bool(sim.flags.get("event_" + event + "_done", false))


## Flood level (elevation units) at which a barge standing on `elevation` lifts off its slip.
static func float_level(sim, elevation: int) -> float:
	return float(elevation) - float(_bal(sim).get("float_freeboard", 0.0))


## True when the Deluge has reached the slip of `b`.
static func is_afloat(sim, b: BuildingInstance) -> bool:
	return deluge_begun(sim) and sim.grid.flood_level >= float_level(sim, sim.grid.elevation_at(b.x, b.y)) - 0.000001


## Hull stage 0..3 (0 = just laid down, 3 = finished) and its name.
static func stage(b: BuildingInstance) -> int:
	return 3 if b.is_built() else clampi(int(floor(b.progress * 3.0)), 0, 2)


static func stage_name(sim, index: int) -> String:
	var names: Array = _bal(sim).get("stage_names", [])
	return String(names[index - 1]) if index >= 1 and index <= names.size() else ""


## Everything the HUD needs about the project:
## { "unlocked": bool, "building_id": int (0 = not laid down), "progress": 0..1, "stage": 0..3,
##   "stage_name": String, "built": bool, "stalled": bool, "afloat": bool, "launched": bool,
##   "passengers": int, "passenger_share": float, "provisions": { id: amount },
##   "me_tablets": int, "me_tablets_needed": int, "can_launch": bool, "reason": String }
static func status(sim) -> Dictionary:
	var b := barge(sim)
	var tablets := _tablets(sim)
	var out := {
		"unlocked": bool(sim.flags.get("ark_unlocked", false)), "building_id": 0, "progress": 0.0,
		"stage": 0, "stage_name": "", "built": false, "stalled": false, "afloat": false,
		"launched": is_launched(sim), "passengers": passengers(sim), "passenger_share": passenger_share(sim),
		"provisions": provisions(sim), "me_tablets": tablets, "me_tablets_needed": int(_bal(sim).get("me_tablets", 5)),
		"can_launch": false, "reason": "",
	}
	if out["launched"] and sim.flags.has("ark_passengers"):
		out["passengers"] = int(sim.flags["ark_passengers"])
	if b == null:
		out["reason"] = "The Great Barge has not been laid down." if not out["launched"] else ""
		return out
	out["building_id"] = b.id
	out["progress"] = b.progress
	out["stage"] = stage(b)
	out["stage_name"] = stage_name(sim, maxi(1, int(out["stage"])))
	out["built"] = b.is_built()
	out["stalled"] = bool(b.state.get("stalled", false))
	out["afloat"] = b.is_built() and is_afloat(sim, b)
	out["reason"] = launch_reason(sim, b)
	out["can_launch"] = out["reason"] == ""
	return out


## "" when the barge can be launched now, else why not.
static func launch_reason(sim, b: BuildingInstance) -> String:
	if is_launched(sim):
		return "The Great Barge is already afloat."
	if sim.outcome != &"":
		return "The reign has ended."
	if not b.is_built():
		if b.flooded:
			return "The unfinished hull is awash: the water came before the shipwrights were done."
		return "The hull is not finished (%d%%)." % int(floor(b.progress * 100.0))
	if not deluge_begun(sim):
		return "The Deluge has not begun: the barge sits dry on her slip."
	if not is_afloat(sim, b):
		return "The water has not reached the slip yet (elevation %d)." % sim.grid.elevation_at(b.x, b.y)
	return Construction.afford_reason(sim, provisions(sim))


## Building actions of the Great Barge: [{ id, label, hint, enabled, reason }].
static func actions(sim, b: BuildingInstance) -> Array:
	var reason := launch_reason(sim, b)
	var need := provisions(sim)
	var tablets := _tablets(sim)
	var wanted := int(_bal(sim).get("me_tablets", 5))
	var hint := "Embark %d citizens with %d Barley and %d Bitumen." % [passengers(sim), int(need.get("barley", 0.0)), int(need.get("bitumen", 0.0))]
	if tablets >= wanted:
		hint += " The Me tablets go aboard (%d held)." % tablets
	else:
		hint += " Only %d of %d Me tablets are held: without them the barge saves lives but not the kingship." % [tablets, wanted]
	return [{
		"id": String(LAUNCH), "label": "Provision and launch", "hint": hint,
		"enabled": reason == "", "reason": reason,
	}]


static func perform(sim, b: BuildingInstance, action_id: StringName) -> bool:
	if action_id != LAUNCH or launch_reason(sim, b) != "":
		return false
	var aboard := passengers(sim)
	sim.spend(provisions(sim))
	sim.flags["ark_launched"] = true
	sim.flags["ark_passengers"] = float(aboard)
	b.state["launched"] = true
	b.state["afloat"] = true
	sim.devotion = clampf(sim.devotion + float(_bal(sim).get("launch_devotion", 0.0)), 0.0, 100.0)
	var left: int = maxi(0, sim.population - aboard)
	var line := "Year %d: the Great Barge was loaded with %d souls, the seed of living things and %d tablets of the Me, and the water lifted her from the slip." % [sim.year(), aboard, _tablets(sim)]
	if left > 0:
		line += " %d were left on the bank." % left
	sim.add_chronicle(&"ark", line)
	sim.notice.emit(&"good", "The Great Barge is launched with %d citizens aboard." % aboard)
	sim.building_changed.emit(b)
	return true


## Daily bookkeeping: hull stage notices, the stalled flag, floating the finished hull.
static func on_day(sim) -> void:
	var b := barge(sim)
	if b == null:
		return
	var now := stage(b)
	if float(b.state.get("stage", 0.0)) < float(now):
		b.state["stage"] = float(now)
		if now < 3:
			sim.notice.emit(&"info", "Great Barge: %s complete." % stage_name(sim, now))
		else:
			sim.add_chronicle(&"ark", "Year %d: the Great Barge stood finished on her slip, six decks pitched within and without." % sim.year())
		sim.building_changed.emit(b)
	if b.is_built() and not bool(b.state.get("afloat", false)) and is_afloat(sim, b):
		b.state["afloat"] = true
		sim.notice.emit(&"warning", "The water has reached the slip: the Great Barge is afloat. Provision and launch her.")
		sim.building_changed.emit(b)
	if not b.is_built() and b.flooded:
		sim.notify_throttled("ark_awash", &"crisis", "The unfinished hull of the Great Barge is awash. Work has stopped.", 360)


## Number of places (position x rotation) where the Great Barge could be laid down right now,
## ignoring its cost. 0 means every level 6 x 3 bank is built over, canalled or flooded: the
## player has to clear one. Scans the whole map: call it on demand, not every frame.
static func free_slips(sim) -> int:
	if barge(sim) != null or is_launched(sim) or not bool(sim.flags.get("ark_unlocked", false)):
		return 0
	var count := 0
	for rot in 2:
		for y in sim.grid.SIZE:
			for x in sim.grid.SIZE:
				if sim.check_placement(TYPE, x, y, rot, false)["ok"]:
					count += 1
	return count


## Stopgap guard for the old Court Petition that launched the Ark by itself: once a hull has
## been laid down the barge is launched from its slip, so the petition's shortcut (its cost,
## its Devotion and the ark_launched flag) is dropped. Returns the effects block to apply.
static func filter_effects(sim, effects: Dictionary) -> Dictionary:
	var flags: Dictionary = effects.get("flags", {})
	if not flags.get("ark_launched", false) or is_launched(sim) or barge(sim) == null:
		return effects
	sim.notice.emit(&"info", "The Great Barge already lies on her slip: provision and launch her there.")
	var out := effects.duplicate()
	out.erase("resources")
	out.erase("devotion")
	var kept := flags.duplicate()
	kept.erase("ark_launched")
	out["flags"] = kept
	return out


static func _tablets(sim) -> int:
	var value: Variant = sim.flags.get("me_tablets")
	return int(value) if value is int or value is float else 0
