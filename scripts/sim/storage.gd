extends RefCounted
## Storehouses: how much of each bulk good the city can keep, what rots and what is lost when
## the stores overflow. Static functions operating on a GameSim (`sim` is typed loosely to
## avoid a cyclic preload).
##
## Capacity (data/balance.json "storage".base + data/buildings.json):
## - "storage": { resource: amount } on a building, or on one of its `levels` (the level entry
##   replaces the building entry), plus "storage_per_level": { resource: amount } x level.
## - Only operational buildings count: a drowned granary stores nothing.
## - Resources without a "storage".base entry (copper, tin, bronze, silver, cedar, insight)
##   are never limited.
## Losses, once a day (Storage.step):
## - Barley spoils at `barley_spoilage_per_year` of the stock; the part that fits under
##   granary roofs ("granary": { "protects": n }) spoils at `granary_spoilage_mult` of that,
##   and every researched tech in `spoilage_tech_mult` multiplies the rate.
## - Whatever lies above capacity is stacked in the open: `overflow_decay` of the excess is
##   lost each day. Gifts and harvest gluts therefore fade instead of vanishing at once.

const BuildingInstance := preload("res://scripts/sim/building_instance.gd")

## Excess below this is written off in one go.
const DUST := 0.5

const FULL_NOTICES := {
	"barley": "The granaries are full: barley heaped in the open is rotting. Build a Granary, brew, or rest a field.",
	"mudbrick": "The brick yards are full: unstacked Mudbrick is crumbling. Build with it or raise more store-room.",
	"bitumen": "The bitumen pits are full: the surplus is seeping away. Use it or raise more store-room.",
}


static func _bal(sim) -> Dictionary:
	return sim.balance.get("storage", {})


## True when the city can only keep a limited amount of `id`.
static func is_limited(sim, id: StringName) -> bool:
	return _bal(sim).get("base", {}).has(String(id))


## Resource ids with a storage limit, in data order.
static func limited_ids(sim) -> Array:
	return _bal(sim).get("base", {}).keys()


## Storage one building adds right now: { resource id: amount } ({} when it is not operational).
static func building_storage(b: BuildingInstance) -> Dictionary:
	if not b.is_operational():
		return {}
	var def := b.definition()
	var out := {}
	var levels: Array = def.get("levels", [])
	var level: Dictionary = levels[b.level - 1] if b.level >= 1 and b.level <= levels.size() else {}
	var store: Dictionary = level.get("storage", def.get("storage", {}))
	for id: Variant in store:
		out[String(id)] = float(store[id])
	var per_level: Dictionary = def.get("storage_per_level", {})
	for id: Variant in per_level:
		out[String(id)] = float(out.get(String(id), 0.0)) + float(per_level[id]) * float(b.level)
	return out


## How much of `id` the city can keep (INF for goods that are never limited).
static func capacity(sim, id: StringName) -> float:
	var key := String(id)
	var base: Dictionary = _bal(sim).get("base", {})
	if not base.has(key):
		return INF
	var total := float(base[key])
	for b: BuildingInstance in sim.buildings.values():
		total += float(building_storage(b).get(key, 0.0))
	return total


## Barley that operational granaries keep dry.
static func granary_room(sim) -> float:
	var total := 0.0
	for b: BuildingInstance in sim.buildings.values():
		var def := b.definition()
		if def.has("granary") and b.is_operational():
			total += float(def["granary"].get("protects", 0.0))
	return total


## Share of unprotected barley that spoils in a year, after techs.
static func spoilage_rate(sim) -> float:
	var bal := _bal(sim)
	var rate := float(bal.get("barley_spoilage_per_year", 0.0))
	var techs: Dictionary = bal.get("spoilage_tech_mult", {})
	for id: Variant in techs:
		if sim.flags.get("tech_" + String(id), false):
			rate *= float(techs[id])
	return maxf(0.0, rate)


## Barley lost to damp and mice today at the current stock.
static func spoilage_today(sim) -> float:
	var stock: float = sim.resource(&"barley")
	if stock <= 0.0:
		return 0.0
	var dry := minf(stock, granary_room(sim))
	var exposed := stock - dry
	var share := float(_bal(sim).get("granary_spoilage_mult", 1.0))
	return (exposed + dry * share) * spoilage_rate(sim) / float(sim.DAYS_PER_YEAR)


## One day of spoilage and overflow. Fills sim.day_lost and counts the losses as consumption.
static func step(sim) -> void:
	var bal := _bal(sim)
	var spoiled := minf(sim.resource(&"barley"), spoilage_today(sim))
	if spoiled > 0.0:
		_lose(sim, "barley", spoiled)
	var decay := clampf(float(bal.get("overflow_decay", 1.0)), 0.0, 1.0)
	for key: String in limited_ids(sim):
		var id := StringName(key)
		var excess: float = sim.resource(id) - capacity(sim, id)
		if excess <= 0.000001:
			continue
		var lost := excess if excess <= DUST else maxf(excess * decay, minf(excess, DUST))
		_lose(sim, key, lost)
		if excess > 5.0 and FULL_NOTICES.has(key):
			sim.notify_throttled("storage_full_" + key, &"warning", String(FULL_NOTICES[key]), int(bal.get("notice_days", 180)))


## For the HUD: resource id -> { "amount", "capacity" (0 when unlimited), "limited": bool,
## "fill": 0..1, "overflowing": bool, "lost": amount lost yesterday (spoilage + overflow),
## "spoilage": barley spoiling per day at the current stock (0 for other goods) }.
static func report(sim) -> Dictionary:
	var out := {}
	for id: StringName in sim.RESOURCE_IDS:
		var key := String(id)
		var amount: float = sim.resource(id)
		var limited := is_limited(sim, id)
		var room := capacity(sim, id) if limited else 0.0
		out[key] = {
			"amount": amount, "capacity": room, "limited": limited,
			"fill": clampf(amount / room, 0.0, 1.0) if limited and room > 0.0 else 0.0,
			"overflowing": limited and amount > room + 0.000001,
			"lost": float(sim.day_lost.get(key, 0.0)),
			"spoilage": spoilage_today(sim) if key == "barley" else 0.0,
		}
	return out


static func _lose(sim, key: String, amount: float) -> void:
	if amount <= 0.0:
		return
	var id := StringName(key)
	sim.resources[id] = maxf(0.0, float(sim.resources.get(id, 0.0)) - amount)
	sim.day_consumed[key] = float(sim.day_consumed.get(key, 0.0)) + amount
	sim.day_lost[key] = float(sim.day_lost.get(key, 0.0)) + amount
