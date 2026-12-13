extends RefCounted
## Daily production, consumption, population and trade. Static functions operating on a
## GameSim (`sim` is typed loosely to avoid a cyclic preload).
##
## Per-building numbers live in data/buildings.json (`produces`, `consumes`, `output_mod`,
## `farm`, `brewery`, `infirmary`, house `levels[].capacity`); global tuning in
## data/balance.json.

const BasinGrid := preload("res://scripts/sim/basin_grid.gd")
const BuildingInstance := preload("res://scripts/sim/building_instance.gd")
const ContentDB := preload("res://scripts/sim/content_db.gd")
const Hydrology := preload("res://scripts/sim/hydrology.gd")
const Construction := preload("res://scripts/sim/construction.gd")
const Storage := preload("res://scripts/sim/storage.gd")

const ENDLESS_FOOD_DAYS := 9999.0


# --- Farms ---------------------------------------------------------------------------------

## Multiplier of a BasinGrid.FarmMode on barley yield (Intensive 1.3 / Balanced 1.0 / Fallow 0).
static func farm_mode_mult(sim, mode: int) -> float:
	return float(sim.balance["farming"]["mode_mult"].get(str(mode), 0.0))


## Barley per day of terrace `b` at full staffing, from the live grid (GDD 3.3):
## sum over its tiles of base_yield * mode_mult * yield_factor(moisture, salinity),
## times barley_yield_mult. Tiles no water reaches (moisture 0) grow nothing, and tiles whose
## salinity has reached balance "salt_ruined" only give `ruined_yield_mult` of that.
static func farm_yield(sim, b: BuildingInstance) -> float:
	var def := b.definition()
	return rect_yield(sim, def, b.rect(def), b.farm_mode)


## farm_yield() for any footprint: what a `def` terrace on `rect` would grow in `mode`.
static func rect_yield(sim, def: Dictionary, rect: Rect2i, mode: int) -> float:
	var base := float(def.get("farm", {}).get("base_yield", 0.0))
	var mode_mult := farm_mode_mult(sim, mode)
	if base <= 0.0 or mode_mult <= 0.0:
		return 0.0
	var grid: BasinGrid = sim.grid
	var farming: Dictionary = sim.balance["farming"]
	var ruined_at := float(farming["salt_ruined"])
	var ruined_mult := float(farming.get("ruined_yield_mult", 1.0))
	var total := 0.0
	for ty in range(rect.position.y, rect.end.y):
		for tx in range(rect.position.x, rect.end.x):
			var i := ty * BasinGrid.SIZE + tx
			var moisture := grid.moisture[i]
			if moisture > 0:
				var salt := grid.salinity[i]
				var factor := Hydrology.yield_factor(float(moisture), salt)
				total += factor * ruined_mult if salt >= ruined_at else factor
	return base * mode_mult * total * sim.mod(&"barley_yield_mult")


## Mean soil salinity (0..1) under a building's footprint.
static func mean_salinity(sim, b: BuildingInstance) -> float:
	var grid: BasinGrid = sim.grid
	var r := b.rect(b.definition())
	var total := 0.0
	for ty in range(r.position.y, r.end.y):
		for tx in range(r.position.x, r.end.x):
			total += grid.salinity[ty * BasinGrid.SIZE + tx]
	return total / float(maxi(1, r.size.x * r.size.y))


## Share (0..1) of all farmland tiles whose salinity has reached the "ruined" threshold.
static func salt_ruined_share(sim) -> float:
	var threshold := float(sim.balance["farming"]["salt_ruined"])
	var grid: BasinGrid = sim.grid
	var tiles := 0
	var ruined := 0
	for b: BuildingInstance in sim.buildings.values():
		var def := b.definition()
		if not def.has("farm"):
			continue
		var r := b.rect(def)
		for ty in range(r.position.y, r.end.y):
			for tx in range(r.position.x, r.end.x):
				tiles += 1
				if grid.salinity[ty * BasinGrid.SIZE + tx] >= threshold:
					ruined += 1
	return 0.0 if tiles == 0 else float(ruined) / float(tiles)


# --- Daily production ----------------------------------------------------------------------

## Clears yesterday's production report. Call first thing in the day: construction, upkeep,
## production, rations and storage losses all add to it.
static func begin_day(sim) -> void:
	sim.day_produced = {}
	sim.day_consumed = {}
	sim.day_lost = {}
	_restock_bazaar(sim)


## Farms and workshops; rations and breweries follow in feed_population().
static func produce(sim) -> void:
	var strike_mult := float(sim.balance["civic"]["strike_output_mult"]) if sim.is_striking() else 1.0
	var check_salt: bool = sim.day % 10 == 0
	var salt_warning := float(sim.balance["farming"]["salt_warning"])
	for b: BuildingInstance in sim.buildings.values():
		if b.workers <= 0 or not b.is_operational():
			continue
		var def := b.definition()
		var staffing := b.staffing()
		if def.has("farm"):
			_gain(sim, "barley", farm_yield(sim, b) * staffing)
			if check_salt and mean_salinity(sim, b) >= salt_warning:
				if mean_salinity(sim, b) >= float(sim.balance["farming"]["salt_ruined"]):
					sim.notify_throttled("salt_ruin", &"crisis", "A barley terrace is ruined by salt and grows less than half of what it did. Rest it with Fallow Flush.", 360)
				else:
					sim.notify_throttled("salt_damage", &"warning", "A barley terrace is turning white with salt. Switch it to Balanced or Fallow Flush.", 360)
		elif def.has("produces"):
			var effort := staffing
			if def.get("category", "") == "industry":
				effort *= strike_mult
			_run_workshop(sim, def, effort)


## Runs one workshop at `effort` (0..1), limited by its inputs. Returns the effort achieved.
static func _run_workshop(sim, def: Dictionary, effort: float) -> float:
	var consumes: Dictionary = def.get("consumes", {})
	for id in consumes:
		var need := float(consumes[id]) * effort
		if need > 0.0:
			effort *= minf(1.0, sim.resource(StringName(id)) / need)
	if effort <= 0.0:
		return 0.0
	for id in consumes:
		_lose(sim, String(id), float(consumes[id]) * effort)
	var out_mult := 1.0
	if def.has("output_mod"):
		out_mult = sim.mod(StringName(def["output_mod"]))
	var produces: Dictionary = def["produces"]
	for id in produces:
		_gain(sim, String(id), float(produces[id]) * effort * out_mult)
	return effort


# --- Population ----------------------------------------------------------------------------

## Barley the city eats per day.
static func ration_need(sim) -> float:
	return float(sim.population) * float(sim.balance["population"]["ration"]) * sim.mod(&"ration_mult")


## Days of barley left at the current ration (ENDLESS_FOOD_DAYS when nobody eats).
static func food_days(sim) -> float:
	var need := ration_need(sim)
	if need <= 0.0:
		return ENDLESS_FOOD_DAYS
	return minf(ENDLESS_FOOD_DAYS, sim.resource(&"barley") / need)


## Citizens that operational housing can shelter.
static func housing_capacity(sim) -> int:
	var total := 0
	for b: BuildingInstance in sim.buildings.values():
		if b.is_operational():
			total += building_capacity(b)
	return total


static func building_capacity(b: BuildingInstance) -> int:
	var def := b.definition()
	var level := Construction.level_def(def, b.level)
	return int(level.get("capacity", def.get("capacity", 0)))


## Mean upgrade progress of operational housing: 0 = all reed huts, 1 = all at max level.
static func housing_quality(sim) -> float:
	var count := 0
	var total := 0.0
	for b: BuildingInstance in sim.buildings.values():
		if not b.is_operational() or building_capacity(b) <= 0:
			continue
		var max_level := int(b.definition().get("max_level", 1))
		count += 1
		if max_level > 1:
			total += float(b.level - 1) / float(max_level - 1)
	return 0.0 if count == 0 else total / float(count)


## Share (0..1) of the population that staffed infirmaries can care for.
static func infirmary_coverage(sim) -> float:
	var served := 0.0
	for b: BuildingInstance in sim.buildings.values():
		var def := b.definition()
		if def.has("infirmary") and b.is_operational():
			served += float(def["infirmary"].get("serves", 0.0)) * b.staffing() * (1.0 if b.workers > 0 else 0.0)
	return clampf(served / float(maxi(1, sim.population)), 0.0, 1.0)


## Rations, breweries, starvation and growth.
static func feed_population(sim) -> void:
	var bal: Dictionary = sim.balance["population"]
	var need := ration_need(sim)
	var eaten := minf(sim.resource(&"barley"), need)
	_lose(sim, "barley", eaten)
	var hunger := 0.0
	if need > 0.0:
		hunger = clampf(1.0 - eaten / need, 0.0, 1.0)
		if hunger < 0.000001:
			hunger = 0.0
	sim.hunger = hunger
	_remember_hunger(sim, bal)
	_run_breweries(sim, need)

	var pop: int = sim.population
	if hunger > 0.0 and pop > 0:
		var care := minf(1.0, infirmary_coverage(sim) * sim.mod(&"infirmary_recovery_mult"))
		var mercy := 1.0 - float(bal["infirmary_death_reduction"]) * care
		var dying := maxf(float(bal["starvation_min_deaths"]), float(pop) * float(bal["starvation_death_rate"]))
		sim.death_acc += dying * hunger * mercy
		var deaths := mini(pop, int(sim.death_acc))
		sim.death_acc -= float(deaths)
		pop -= deaths
		sim.growth_acc = 0.0
	else:
		sim.death_acc = 0.0
		var capacity := housing_capacity(sim)
		var growing: bool = pop > 0 and pop < capacity and sim.unrest < float(bal["growth_unrest_limit"]) \
				and food_days(sim) >= float(bal["growth_min_food_days"])
		if growing:
			var refugees: Array = bal["refugees_per_day"]
			var act_index := clampi(sim.act() - 1, 0, refugees.size() - 1)
			# Nobody walks to a city known for its famine: only births until it is forgotten.
			var arriving := 0.0 if (sim.starving or sim.famine_memory > 0.0) else float(refugees[act_index])
			sim.growth_acc += arriving + float(pop) * float(bal["birth_rate"])
			var arrivals := mini(int(sim.growth_acc), capacity - pop)
			sim.growth_acc -= float(arrivals)
			pop += arrivals
		else:
			sim.growth_acc = 0.0
	if pop != sim.population:
		sim.population = pop
		sim.population_changed.emit(pop)

	_food_notices(sim, bal)


## Long memories: `famine_memory` gains a day for every hungry day and fades at
## `famine_memory_decay` per fed day; `want_memory` gains up to a day for every day the stores
## hold less than the civic "food_worry_days" and fades once they are comfortable again.
## Both feed civic factors, so a city that stays hungry is deposed instead of lingering.
static func _remember_hunger(sim, bal: Dictionary) -> void:
	if sim.population <= 0:
		return
	if sim.hunger > 0.0:
		sim.famine_memory = minf(float(bal.get("famine_memory_cap", 360.0)), sim.famine_memory + 1.0)
	elif sim.famine_memory > 0.0:
		sim.famine_memory = maxf(0.0, sim.famine_memory - float(bal.get("famine_memory_decay", 0.25)))
	var worry := maxf(1.0, float(sim.balance["civic"]["food_worry_days"]))
	var days := food_days(sim)
	if days < worry:
		sim.want_memory = minf(float(bal.get("want_memory_cap", 720.0)), sim.want_memory + 1.0 - days / worry)
	elif sim.want_memory > 0.0:
		sim.want_memory = maxf(0.0, sim.want_memory - float(bal.get("want_memory_decay", 1.0)))


static func _run_breweries(sim, ration_need_today: float) -> void:
	var surplus: float = sim.resource(&"barley") - ration_need_today * float(sim.balance["brewery"]["reserve_days"])
	var served := 0.0
	for b: BuildingInstance in sim.buildings.values():
		var def := b.definition()
		if not def.has("brewery") or b.workers <= 0 or not b.is_operational():
			continue
		var brew: Dictionary = def["brewery"]
		var want := float(brew.get("barley_per_day", 0.0)) * b.staffing()
		var used := clampf(surplus, 0.0, want)
		if used <= 0.0 or want <= 0.0:
			continue
		surplus -= used
		_lose(sim, "barley", used)
		served += float(brew.get("serves", 0.0)) * b.staffing() * used / want
	var level := clampf(served / float(maxi(1, sim.population)), 0.0, 1.0)
	sim.festival_level = lerpf(sim.festival_level, level, 0.2)
	if sim.festival_level < 0.0001:
		sim.festival_level = 0.0


static func _food_notices(sim, bal: Dictionary) -> void:
	if sim.population <= 0:
		return
	if sim.hunger > 0.0:
		if not sim.starving:
			sim.starving = true
			sim.notify_throttled("famine", &"crisis", "The granaries are empty. Your people are starving!", 60)
			if sim.throttle("famine_chronicle", 360):
				sim.add_chronicle(&"famine", "Year %d: famine came to the city; the granaries stood empty." % sim.year())
	elif sim.starving and food_days(sim) >= 3.0:
		sim.starving = false
		sim.notify_throttled("famine_over", &"good", "Rations are restored. The famine has passed.", 60)
	elif not sim.starving and sim.resource_rate(&"barley") < 0.0 \
			and food_days(sim) < float(bal["low_food_warning_days"]):
		sim.notify_throttled("low_food", &"warning",
				"Barley for only %d more days. Plant more terraces!" % int(food_days(sim)), 120)


# --- Report & rates ------------------------------------------------------------------------

## Folds today's report into the smoothed per-day rates. Call once at the end of the day.
static func finish_day(sim) -> void:
	var alpha := float(sim.balance["rates"]["smoothing"])
	for id: StringName in sim.RESOURCE_IDS:
		var key := String(id)
		var net := float(sim.day_produced.get(key, 0.0)) - float(sim.day_consumed.get(key, 0.0))
		sim.rates[key] = lerpf(float(sim.rates[key]), net, alpha) if sim.rates.has(key) else net


## resource id -> { "produced": float, "consumed": float } for the last simulated day.
static func production_report(sim) -> Dictionary:
	var out := {}
	for id: StringName in sim.RESOURCE_IDS:
		var key := String(id)
		out[key] = {
			"produced": float(sim.day_produced.get(key, 0.0)),
			"consumed": float(sim.day_consumed.get(key, 0.0)),
		}
	return out


## What one building is doing right now, for tooltips / the building panel:
## { "status": String, "staffing": float, "workers": int, "slots": int, "builders": int,
##   "produces": { id: per day }, "consumes": { id: per day }, "capacity": int,
##   "storage": { id: amount } (operational buildings that store goods),
##   "materials_left": { id: amount } (sites that draw materials while they are built) }
## status: under_construction | no_materials | flooded | closed | unstaffed | fallow | dry |
##         no_inputs | on_strike | upgrading | working | idle | afloat | launched
static func building_report(sim, b: BuildingInstance) -> Dictionary:
	var def := b.definition()
	var slots := b.job_slots()
	var report := {
		"status": "idle", "staffing": b.staffing() if b.is_operational() else 0.0,
		"workers": b.workers, "slots": slots, "builders": b.builders,
		"produces": {}, "consumes": {}, "capacity": building_capacity(b) if b.is_operational() else 0,
	}
	var stored := Storage.building_storage(b)
	if not stored.is_empty():
		report["storage"] = stored
	if not b.is_built():
		report["status"] = "flooded" if b.flooded else ("no_materials" if b.state.get("stalled", false) else "under_construction")
		var left := Construction.materials_left(sim, b)
		if not left.is_empty():
			report["materials_left"] = left
		return report
	if b.flooded:
		report["status"] = "flooded"
		return report
	if b.state.get("launched", false):
		report["status"] = "launched"
		return report
	if b.state.get("afloat", false):
		report["status"] = "afloat"
		return report
	if slots > 0 and sim.get_job_priority(b.type) <= 0:
		report["status"] = "closed"
		return report
	if slots > 0 and b.workers <= 0:
		report["status"] = "unstaffed"
		return report
	var staffing := b.staffing()
	var status := "upgrading" if b.upgrading else ("working" if slots > 0 else "idle")
	if def.has("farm"):
		var amount := farm_yield(sim, b) * staffing
		report["produces"]["barley"] = amount
		if farm_mode_mult(sim, b.farm_mode) <= 0.0:
			status = "fallow"
		elif amount <= 0.0:
			status = "dry"
	elif def.has("produces"):
		var effort := staffing
		if def.get("category", "") == "industry" and sim.is_striking():
			effort *= float(sim.balance["civic"]["strike_output_mult"])
			status = "on_strike"
		var consumes: Dictionary = def.get("consumes", {})
		for id in consumes:
			var need := float(consumes[id]) * effort
			if need > 0.0:
				effort *= minf(1.0, sim.resource(StringName(id)) / need)
		if effort <= 0.0:
			status = "no_inputs"
		var out_mult: float = sim.mod(StringName(def["output_mod"])) if def.has("output_mod") else 1.0
		for id in def["produces"]:
			report["produces"][String(id)] = float(def["produces"][id]) * effort * out_mult
		for id in consumes:
			report["consumes"][String(id)] = float(consumes[id]) * effort
	elif def.has("brewery"):
		report["consumes"]["barley"] = float(def["brewery"].get("barley_per_day", 0.0)) * staffing
	report["status"] = status
	return report


# --- Trade: the quay bazaar ----------------------------------------------------------------
# A convenience, not a supply line: local pedlars sell a little copper, tin and (once the
# cedar road is open) cedar at well above what a voyage pays, from a small stock that refills
# slowly (balance "trade": prices, bazaar_stock_max, bazaar_restock_per_day).

## Silver per unit of `id` at the quay, 0.0 when the good is never for sale.
static func market_price(sim, id: StringName) -> float:
	var prices: Dictionary = sim.balance["trade"]["prices"]
	if not prices.has(String(id)):
		return 0.0
	return float(prices[String(id)]) / maxf(0.01, sim.mod(&"trade_yield_mult"))


## Most the bazaar ever holds of `id` (INF when the good is not rationed).
static func market_stock_max(sim, id: StringName) -> float:
	var caps: Dictionary = sim.balance["trade"].get("bazaar_stock_max", {})
	return float(caps[String(id)]) if caps.has(String(id)) else INF


## Units of `id` the bazaar can sell right now.
static func market_stock(sim, id: StringName) -> float:
	var cap := market_stock_max(sim, id)
	if is_inf(cap):
		return cap
	return clampf(float(sim.bazaar_stock.get(String(id), cap)), 0.0, cap)


static func _restock_bazaar(sim) -> void:
	var rates: Dictionary = sim.balance["trade"].get("bazaar_restock_per_day", {})
	for key: String in sim.bazaar_stock.keys():
		var cap := market_stock_max(sim, StringName(key))
		var stock := float(sim.bazaar_stock[key]) + float(rates.get(key, 0.0))
		if stock >= cap - 0.000001:
			sim.bazaar_stock.erase(key)  # full again: nothing to remember
		else:
			sim.bazaar_stock[key] = stock


static func has_trade_post(sim) -> bool:
	for b: BuildingInstance in sim.buildings.values():
		if b.is_operational() and b.definition().get("enables_trade", false):
			return true
	return false


static func can_buy(sim, id: StringName, amount: float) -> Dictionary:
	var price := market_price(sim, id)
	if price <= 0.0:
		return _fail("%s is not for sale." % Construction.resource_name(id))
	if amount <= 0.0:
		return _fail("Nothing to buy.")
	if not has_trade_post(sim):
		return _fail("Needs a working River Quay.")
	var gate := String(sim.balance["trade"].get("requires_flag", {}).get(String(id), ""))
	if gate != "" and not sim.flags.get(gate, false):
		return _fail("No trade route for %s yet." % Construction.resource_name(id))
	var stock := market_stock(sim, id)
	if amount > stock + 0.000001:
		return _fail("The bazaar has only %d %s to sell. Pedlars restock slowly: send a voyage for more." % [int(floor(stock)), Construction.resource_name(id)])
	var cost := price * amount
	if sim.resource(&"silver") < cost - 0.000001:
		return _fail("Not enough Silver (need %d)." % int(ceilf(cost)))
	return {"ok": true, "reason": ""}


static func buy(sim, id: StringName, amount: float) -> bool:
	if not can_buy(sim, id, amount)["ok"]:
		return false
	var cost := market_price(sim, id) * amount
	var stock := market_stock(sim, id)
	if not is_inf(stock):
		sim.bazaar_stock[String(id)] = maxf(0.0, stock - amount)
	sim.resources[&"silver"] = maxf(0.0, sim.resource(&"silver") - cost)
	sim.resources[id] = sim.resource(id) + amount
	sim.resources_changed.emit()
	return true


# --- Internals -----------------------------------------------------------------------------

static func _gain(sim, id: String, amount: float) -> void:
	if amount <= 0.0:
		return
	var key := StringName(id)
	sim.resources[key] = float(sim.resources.get(key, 0.0)) + amount
	sim.day_produced[id] = float(sim.day_produced.get(id, 0.0)) + amount


static func _lose(sim, id: String, amount: float) -> void:
	if amount <= 0.0:
		return
	var key := StringName(id)
	sim.resources[key] = maxf(0.0, float(sim.resources.get(key, 0.0)) - amount)
	sim.day_consumed[id] = float(sim.day_consumed.get(id, 0.0)) + amount


static func _fail(reason: String) -> Dictionary:
	return {"ok": false, "reason": reason}
