extends RefCounted
## Building costs, construction progress and upgrades (house tiers, Great Ziggurat tiers).
## Static functions operating on a GameSim (`sim` is typed loosely to avoid a cyclic preload).
##
## Data (data/buildings.json): `cost`, `build_days`, `build_crew` and an optional `levels`
## array; entry N-1 describes level N and holds the `cost` / `build_days` / `min_devotion` /
## `devotion_grant` of the upgrade that reaches it. `cost_mod` names the modifier key that
## scales the building's costs on top of `building_cost_mult`. `materials` are drawn from the
## stores while the first construction runs (in proportion to progress); the site stalls when
## one of them runs out. `floats` marks a building that the flood lifts instead of drowning
## once it is finished (the Great Barge).

const BasinGrid := preload("res://scripts/sim/basin_grid.gd")
const BuildingInstance := preload("res://scripts/sim/building_instance.gd")
const ContentDB := preload("res://scripts/sim/content_db.gd")
const Workforce := preload("res://scripts/sim/workforce.gd")

const DONE := 1.0 - 0.000001


## Data entry of `level` (1-based) of a building definition, {} when it has none.
static func level_def(def: Dictionary, level: int) -> Dictionary:
	var levels: Array = def.get("levels", [])
	if level < 1 or level > levels.size():
		return {}
	return levels[level - 1]


## Player-facing name of a building at a level ("Brick House", "Great Ziggurat"...).
static func level_name(def: Dictionary, level: int) -> String:
	return String(level_def(def, level).get("name", def.get("name", "")))


## `cost` scaled by `mult`, rounded up to whole units; zero entries are dropped.
static func scaled_cost(cost: Dictionary, mult: float) -> Dictionary:
	var out := {}
	for id in cost:
		var amount := ceilf(float(cost[id]) * mult - 0.0001)
		if amount > 0.0:
			out[String(id)] = amount
	return out


static func cost_mult(sim, type: StringName) -> float:
	var mult: float = sim.mod(&"building_cost_mult")
	var key := String(ContentDB.building(type).get("cost_mod", ""))
	if key != "":
		mult *= sim.mod(StringName(key))
	elif type == &"ziggurat":
		mult *= sim.mod(&"ziggurat_cost_mult")
	return mult


## Materials the builders of `type` draw from the stores over the whole construction, after
## modifiers ({} for ordinary buildings).
static func building_materials(sim, type: StringName) -> Dictionary:
	return scaled_cost(ContentDB.building(type).get("materials", {}), cost_mult(sim, type))


## Materials `b` still needs before it is finished.
static func materials_left(sim, b: BuildingInstance) -> Dictionary:
	var out := {}
	if b.is_built():
		return out
	var total := building_materials(sim, b.type)
	for id in total:
		out[id] = float(total[id]) * (1.0 - b.progress)
	return out


static func building_cost(sim, type: StringName) -> Dictionary:
	return scaled_cost(ContentDB.building(type).get("cost", {}), cost_mult(sim, type))


## Cost of raising `b` to its next level ({} at max level).
static func upgrade_cost(sim, b: BuildingInstance) -> Dictionary:
	var next := level_def(b.definition(), b.level + 1)
	return scaled_cost(next.get("cost", {}), cost_mult(sim, b.type))


## "" when `cost` is affordable, else a player-facing reason naming the first missing good.
static func afford_reason(sim, cost: Dictionary) -> String:
	for id in cost:
		if sim.resource(StringName(id)) < float(cost[id]):
			return "Not enough %s (need %d)." % [resource_name(id), int(ceilf(float(cost[id])))]
	return ""


static func resource_name(id: Variant) -> String:
	if String(id) == "cedar":
		return "Sacred Cedar"
	return String(id).capitalize()


static func can_upgrade(sim, b: BuildingInstance) -> Dictionary:
	if b == null:
		return _fail("No such building.")
	var def := b.definition()
	if not b.is_built():
		return _fail("Still under construction.")
	if b.upgrading:
		return _fail("Already being raised.")
	if b.flooded:
		return _fail("The site is under water.")
	if b.level >= int(def.get("max_level", 1)) or level_def(def, b.level + 1).is_empty():
		return _fail("Cannot be improved further.")
	var next := level_def(def, b.level + 1)
	var min_devotion := float(next.get("min_devotion", 0.0))
	if sim.devotion < min_devotion:
		return _fail("Requires Devotion %d." % int(min_devotion))
	var reason := afford_reason(sim, upgrade_cost(sim, b))
	if reason != "":
		return _fail(reason)
	return {"ok": true, "reason": ""}


static func start_upgrade(sim, b: BuildingInstance) -> bool:
	if not can_upgrade(sim, b)["ok"]:
		return false
	sim.spend(upgrade_cost(sim, b))
	b.upgrading = true
	b.upgrade_progress = 0.0
	return true


## Days of work (full crew, no modifiers) for the job currently under way at `b`.
static func build_days(sim, b: BuildingInstance) -> float:
	var def := b.definition()
	var fallback := float(def.get("build_days", sim.balance["construction"]["default_build_days"]))
	if b.is_built() and b.upgrading:
		return float(level_def(def, b.level + 1).get("build_days", fallback))
	return fallback


## Global construction speed multiplier (modifiers and the high-Devotion bonus).
static func speed(sim) -> float:
	var bal: Dictionary = sim.balance["construction"]
	var mult: float = sim.mod(&"construction_speed_mult")
	if sim.devotion >= float(bal["high_devotion_threshold"]):
		mult *= 1.0 + float(bal["high_devotion_bonus"])
	return mult


## One day of building work at every site that has builders. Returns the buildings whose
## construction or upgrade finished today.
static func advance(sim) -> Array:
	var finished: Array = []
	var mult := speed(sim)
	for b: BuildingInstance in sim.buildings.values():
		if b.builders <= 0 or b.flooded or not b.is_construction_site():
			continue
		var days := build_days(sim, b)
		var step := 1.0 if days <= 0.0 else mult * float(b.builders) / float(Workforce.build_crew(sim, b)) / days
		if b.progress < 1.0:
			if b.definition().has("materials"):
				step = _draw_materials(sim, b, minf(step, 1.0 - b.progress))
				if step <= 0.0:
					continue
			b.progress += step
			if b.progress >= DONE:
				b.progress = 1.0
				b.builders = 0
				finished.append(b)
		else:
			b.upgrade_progress += step
			if b.upgrade_progress >= DONE:
				b.upgrade_progress = 0.0
				b.upgrading = false
				b.builders = 0
				b.level += 1
				finished.append(b)
	return finished


## Takes the materials for `step` of progress at `b` from the stores; returns the progress
## the stores allow (0 when a material has run out: the site is then marked stalled).
static func _draw_materials(sim, b: BuildingInstance, step: float) -> float:
	var total := building_materials(sim, b.type)
	var missing := ""
	for id in total:
		var need := float(total[id]) * step
		if need > 0.0:
			var have: float = sim.resource(StringName(id))
			if have < need:
				step *= have / need
				missing = String(id)
	var stalled := step <= 0.000001
	if stalled != bool(b.state.get("stalled", false)):
		b.state["stalled"] = stalled
		sim.building_changed.emit(b)
	if stalled:
		sim.notify_throttled("stalled_" + String(b.type), &"warning", "Work on the %s has stopped: no %s." % [
				String(b.definition().get("name", "building")), resource_name(missing)], 90)
		return 0.0
	for id in total:
		var used := float(total[id]) * step
		if used > 0.0:
			var key := StringName(id)
			sim.resources[key] = maxf(0.0, float(sim.resources.get(key, 0.0)) - used)
			sim.day_consumed[String(id)] = float(sim.day_consumed.get(String(id), 0.0)) + used
	return step


## Mudbrick handed back when `b` is demolished: a share of everything invested so far.
static func demolish_refund(sim, b: BuildingInstance) -> Dictionary:
	var def := b.definition()
	var invested := float(def.get("cost", {}).get("mudbrick", 0.0))
	var top := b.level + (1 if b.upgrading else 0)
	for level in range(2, top + 1):
		invested += float(level_def(def, level).get("cost", {}).get("mudbrick", 0.0))
	var refund := floorf(invested * float(sim.balance["construction"]["demolish_refund"]))
	return {"mudbrick": refund} if refund > 0.0 else {}


static func _fail(reason: String) -> Dictionary:
	return {"ok": false, "reason": reason}


# --- Completion ----------------------------------------------------------------------------

## Announces a finished construction / upgrade: signals, notices, monument Devotion.
static func on_finished(sim, b: BuildingInstance) -> void:
	var def := b.definition()
	var level := level_def(def, b.level)
	sim.building_changed.emit(b)
	if level.has("devotion_grant"):
		var grant: float = float(level["devotion_grant"]) * sim.mod(&"monument_devotion_mult")
		sim.devotion = clampf(sim.devotion + grant, 0.0, 100.0)
		var max_level := int(def.get("max_level", 1))
		var title := String(def.get("name", "monument"))
		sim.notice.emit(&"good", "%s: tier %d of %d is complete (%s)." % [title, b.level, max_level, level_name(def, b.level)])
		if b.level >= max_level:
			sim.flags["ziggurat_complete"] = true
			sim.add_chronicle(&"monument", "Year %d: the %s was crowned with its %s. It stands complete, a stair to heaven." % [sim.year(), title, level_name(def, b.level)])
		else:
			sim.add_chronicle(&"monument", "Year %d: tier %d of the %s rose above the city." % [sim.year(), b.level, title])
	else:
		var text := "%s is complete." % level_name(def, b.level)
		sim.notify_throttled("built_" + String(b.type), &"info", text, 3)


# --- Flooding ------------------------------------------------------------------------------

## Marks buildings with any submerged footprint tile as flooded and clears the mark when the
## water recedes. Returns the buildings whose state changed.
static func update_flooding(sim) -> Array:
	var changed: Array = []
	var grid: BasinGrid = sim.grid
	var level: float = grid.flood_level
	for b: BuildingInstance in sim.buildings.values():
		var wet := false
		var def := b.definition()
		if level > 0.0 and not (def.get("floats", false) and b.is_built()):
			var r := b.rect(def)
			for ty in range(r.position.y, r.end.y):
				for tx in range(r.position.x, r.end.x):
					if level > float(grid.elevation[ty * BasinGrid.SIZE + tx]):
						wet = true
						break
				if wet:
					break
		if wet != b.flooded:
			b.flooded = wet
			if wet:
				b.workers = 0
				b.builders = 0
			changed.append(b)
	return changed


# --- Site search & starter settlement ------------------------------------------------------

## Nearest tile to `near` (rings of growing Chebyshev distance) where `type` can be placed,
## Vector2i(-1, -1) when there is none within `max_radius`.
## margin: free tiles required around the footprint (no buildings); want_dry: every
## footprint tile must be un-irrigated (keeps houses off precious farmland).
static func find_spot(sim, type: StringName, near: Vector2i, max_radius: int = 20, rot: int = 0,
		ignore_cost: bool = false, margin: int = 0, want_dry: bool = false) -> Vector2i:
	var size := BuildingInstance.rotated_footprint(ContentDB.building(type), rot)
	for r in range(0, max_radius + 1):
		for dy in range(-r, r + 1):
			var on_edge := absi(dy) == r
			var dx := -r
			while dx <= r:
				var x := near.x + dx
				var y := near.y + dy
				dx += 1 if on_edge else maxi(1, 2 * r)
				if x < 0 or y < 0 or x + size.x > BasinGrid.SIZE or y + size.y > BasinGrid.SIZE:
					continue
				if not sim.check_placement(type, x, y, rot, not ignore_cost)["ok"]:
					continue
				if (margin > 0 or want_dry) and not _site_is_clear(sim, Rect2i(x, y, size.x, size.y), margin, want_dry):
					continue
				return Vector2i(x, y)
	return Vector2i(-1, -1)


static func _site_is_clear(sim, rect: Rect2i, margin: int, want_dry: bool) -> bool:
	var grid: BasinGrid = sim.grid
	if want_dry:
		for ty in range(rect.position.y, rect.end.y):
			for tx in range(rect.position.x, rect.end.x):
				if grid.moisture[ty * BasinGrid.SIZE + tx] > 0:
					return false
	var outer := rect.grow(margin)
	for ty in range(maxi(0, outer.position.y), mini(BasinGrid.SIZE, outer.end.y)):
		for tx in range(maxi(0, outer.position.x), mini(BasinGrid.SIZE, outer.end.x)):
			if grid.building[ty * BasinGrid.SIZE + tx] != 0:
				return false
	return true


## Best-yielding valid site for a farm of `type` within `max_radius` of `near` (nearest wins
## ties), Vector2i(-1, -1) when no site yields at least `min_yield` barley per day.
static func find_farm_spot(sim, type: StringName, near: Vector2i, max_radius: int = 12,
		ignore_cost: bool = false, margin: int = 0, min_yield: float = 0.0) -> Vector2i:
	var def := ContentDB.building(type)
	var size := BuildingInstance.rotated_footprint(def, 0)
	var best := Vector2i(-1, -1)
	var best_yield := maxf(min_yield, 0.000001)
	var best_distance := 1 << 30
	for y in range(maxi(0, near.y - max_radius), mini(BasinGrid.SIZE - size.y, near.y + max_radius) + 1):
		for x in range(maxi(0, near.x - max_radius), mini(BasinGrid.SIZE - size.x, near.x + max_radius) + 1):
			var rect := Rect2i(x, y, size.x, size.y)
			var amount: float = sim.Economy.rect_yield(sim, def, rect, BasinGrid.FarmMode.BALANCED)
			var distance := maxi(absi(x - near.x), absi(y - near.y))
			if amount < best_yield or (is_equal_approx(amount, best_yield) and distance >= best_distance):
				continue
			if not sim.check_placement(type, x, y, 0, not ignore_cost)["ok"]:
				continue
			if margin > 0 and not _site_is_clear(sim, rect, margin, false):
				continue
			best = Vector2i(x, y)
			best_yield = amount
			best_distance = distance
	return best


## Founds the starting village near `center`: finished reed huts and, where water already
## reaches the soil well enough, a barley terrace on the best nearby plot. Missing spots are
## skipped (extra barley replaces a missing terrace) so this can never fail.
static func place_starter_settlement(sim, center: Vector2i) -> void:
	var start: Dictionary = sim.balance["start"]
	var radius := int(start["search_radius"])
	var farm_def := ContentDB.building(&"barley_terrace")
	var size := BuildingInstance.rotated_footprint(farm_def, 0)
	# A plot is worth founding on when its tiles average this yield factor.
	var min_yield := float(start["terrace_min_factor"]) * float(farm_def.get("farm", {}).get("base_yield", 0.0)) * float(size.x * size.y)
	for n in int(start["terraces"]):
		var spot := find_farm_spot(sim, &"barley_terrace", center, radius, true, 1, min_yield)
		if spot.x < 0:
			sim.resources[&"barley"] = sim.resource(&"barley") + float(start["no_terrace_bonus_barley"])
			continue
		sim.spawn_building(&"barley_terrace", spot.x, spot.y, 0, true)
	for n in int(start["houses"]):
		var spot := find_spot(sim, &"house", center, radius, 0, true, 1, true)
		if spot.x < 0:
			spot = find_spot(sim, &"house", center, radius, 0, true)
		if spot.x < 0:
			continue
		sim.spawn_building(&"house", spot.x, spot.y, 0, true)
