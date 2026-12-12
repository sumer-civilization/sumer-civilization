extends RefCounted
## Daily upkeep: mudbrick to keep buildings plastered, bitumen to keep canals tight, and the
## army's pay and rations. Static functions operating on a GameSim (`sim` is typed loosely).
## Tuning: data/balance.json "upkeep".
##
## - Buildings: `building_share_per_year` of all the mudbrick invested in finished buildings
##   (placement cost plus every level built). Unpaid upkeep raises `sim.disrepair` (0..1 over
##   `disrepair_days`), which feeds the "Crumbling walls" civic factor; paying repairs it
##   `repair_speed` times faster.
## - Canals: `canal_bitumen_per_tile_year` per canal tile and `sluice_bitumen_per_year` per
##   sluice gate. Unpaid, `sim.canal_disrepair` rises the same way and the canals leak: the
##   modifier source "upkeep_canals" takes up to `canal_disrepair_flow` off the river flow.
## - Army: `sim.military.daily_upkeep(sim)` (resource -> amount per day) when the military
##   subsystem offers it. After `army_grace_days` without full pay soldiers desert.

const BasinGrid := preload("res://scripts/sim/basin_grid.gd")
const BuildingInstance := preload("res://scripts/sim/building_instance.gd")

const CANAL_SOURCE := &"upkeep_canals"


static func _bal(sim) -> Dictionary:
	return sim.balance.get("upkeep", {})


## Mudbrick sunk into `b` so far (placement cost and finished levels, before modifiers).
static func invested_mudbrick(b: BuildingInstance) -> float:
	var def := b.definition()
	var total := float(def.get("cost", {}).get("mudbrick", 0.0))
	var levels: Array = def.get("levels", [])
	for level in range(2, mini(b.level, levels.size()) + 1):
		total += float(levels[level - 1].get("cost", {}).get("mudbrick", 0.0))
	return total


## Mudbrick per day needed to keep every finished building in repair.
static func building_mudbrick_per_day(sim) -> float:
	var share := float(_bal(sim).get("building_share_per_year", 0.0))
	if share <= 0.0:
		return 0.0
	var invested := 0.0
	for b: BuildingInstance in sim.buildings.values():
		if b.is_built() and not b.flooded:
			invested += invested_mudbrick(b)
	return invested * share / float(sim.DAYS_PER_YEAR)


## Bitumen per day needed to keep the canals and sluice gates tight.
static func canal_bitumen_per_day(sim) -> float:
	var bal := _bal(sim)
	var canal: PackedByteArray = sim.grid.canal
	var tiles := canal.count(BasinGrid.Canal.CANAL)
	var gates := canal.count(BasinGrid.Canal.SLUICE_OPEN) + canal.count(BasinGrid.Canal.SLUICE_CLOSED)
	return (float(tiles) * float(bal.get("canal_bitumen_per_tile_year", 0.0))
			+ float(gates) * float(bal.get("sluice_bitumen_per_year", 0.0))) / float(sim.DAYS_PER_YEAR)


## What the army costs per day: { resource id: amount } ({} without a standing army).
static func army_per_day(sim) -> Dictionary:
	var military: Variant = sim.military
	if military == null or not military.has_method(&"daily_upkeep"):
		return {}
	var due: Variant = military.daily_upkeep(sim)
	var out := {}
	if due is Dictionary:
		for id: Variant in due:
			if float(due[id]) > 0.0:
				out[String(id)] = float(due[id])
	return out


## For the HUD: { "mudbrick": per day, "bitumen": per day, "army": { id: per day },
## "disrepair": 0..1, "canal_disrepair": 0..1, "canal_flow_penalty": float (<= 0),
## "army_unpaid_days": int }.
static func report(sim) -> Dictionary:
	return {
		"mudbrick": building_mudbrick_per_day(sim), "bitumen": canal_bitumen_per_day(sim),
		"army": army_per_day(sim),
		"disrepair": sim.disrepair, "canal_disrepair": sim.canal_disrepair,
		"canal_flow_penalty": canal_flow_penalty(sim),
		"army_unpaid_days": sim.army_unpaid_days,
	}


## Flow taken off the river by leaking canals (0 or negative, whole numbers).
static func canal_flow_penalty(sim) -> float:
	return roundf(float(_bal(sim).get("canal_disrepair_flow", 0.0)) * float(sim.canal_disrepair))


## One day of upkeep. Runs after production, before rations.
static func step(sim) -> void:
	var bal := _bal(sim)
	var notice_days := int(bal.get("notice_days", 120))
	var before_buildings: float = sim.disrepair
	sim.disrepair = _wear(sim, bal, sim.disrepair, _pay(sim, "mudbrick", building_mudbrick_per_day(sim)))
	if sim.disrepair >= 0.25 and before_buildings < 0.25:
		sim.notify_throttled("disrepair", &"warning", "Walls are crumbling for want of Mudbrick: keep some in store for repairs.", notice_days)
	var before_canals: float = sim.canal_disrepair
	sim.canal_disrepair = _wear(sim, bal, sim.canal_disrepair, _pay(sim, "bitumen", canal_bitumen_per_day(sim)))
	if sim.canal_disrepair >= 0.25 and before_canals < 0.25:
		sim.notify_throttled("canal_disrepair", &"warning", "The canals are leaking for want of Bitumen: less water reaches the fields.", notice_days)
	_apply_canal_penalty(sim)
	_pay_army(sim, bal, notice_days)


## Pays up to `due` of `key`; returns the share (0..1) that could not be paid.
static func _pay(sim, key: String, due: float) -> float:
	if due <= 0.0:
		return 0.0
	var id := StringName(key)
	var paid := minf(float(sim.resources.get(id, 0.0)), due)
	if paid > 0.0:
		sim.resources[id] = float(sim.resources[id]) - paid
		sim.day_consumed[key] = float(sim.day_consumed.get(key, 0.0)) + paid
	var missing := 1.0 - paid / due
	return 0.0 if missing < 0.000001 else missing


static func _wear(sim, bal: Dictionary, value: float, missing: float) -> float:
	var days := maxf(1.0, float(bal.get("disrepair_days", 240.0)))
	if missing > 0.0:
		return clampf(value + missing / days, 0.0, 1.0)
	if value <= 0.0:
		return 0.0
	value -= float(bal.get("repair_speed", 3.0)) / days
	return 0.0 if value < 0.000001 else value


static func _apply_canal_penalty(sim) -> void:
	var penalty := canal_flow_penalty(sim)
	var current: Dictionary = sim.modifier_sources.get(CANAL_SOURCE, {})
	if penalty == 0.0:
		if not current.is_empty():
			sim.remove_modifier_source(CANAL_SOURCE)
	elif float(current.get("river_flow_add", 0.0)) != penalty:
		sim.set_modifier_source(CANAL_SOURCE, {"river_flow_add": penalty})


static func _pay_army(sim, bal: Dictionary, notice_days: int) -> void:
	var due := army_per_day(sim)
	if due.is_empty():
		sim.army_unpaid_days = 0
		return
	var missing := 0.0
	for key: String in due:
		missing = maxf(missing, _pay(sim, key, float(due[key])))
	if missing <= 0.0:
		sim.army_unpaid_days = maxi(0, sim.army_unpaid_days - 2)
		return
	sim.army_unpaid_days += 1
	sim.notify_throttled("army_unpaid", &"warning", "The army has not been paid and fed in full. Soldiers will desert if this goes on.", notice_days)
	var grace := int(bal.get("army_grace_days", 10))
	var every := maxi(1, int(bal.get("army_desert_every_days", 5)))
	if sim.army_unpaid_days <= grace or (sim.army_unpaid_days - grace) % every != 0:
		return
	var military: Variant = sim.military
	var soldiers := int(military.soldiers_total())
	var leaving := maxi(1, int(ceilf(float(soldiers) * float(bal.get("army_desert_share", 0.1)))))
	var left := 0
	if military.has_method(&"desert"):
		var gone: Variant = military.desert(sim, leaving)
		left = int(gone) if gone is int or gone is float else leaving
	else:
		for unit_id: Variant in military.roster.keys():
			while left < leaving and int(military.roster.get(unit_id, 0)) > 0 and military.disband(sim, StringName(unit_id), 1):
				left += 1
	if left > 0:
		sim.notice.emit(&"crisis", "%d unpaid soldiers have deserted." % left)
		if sim.throttle("army_desertion_chronicle", 360):
			sim.add_chronicle(&"army", "Year %d: unpaid and unfed, soldiers slipped away from the wall by night." % sim.year())
