extends RefCounted
## Army roster, recruitment, city defence and battles (GDD 3.5). Unit definitions and tuning
## live in data/units.json; battles are fought by combat_resolver.gd.
##
## Counts are in units (a Battle-Cart is one unit of two men, a War-Barge one of six; foot
## troops are one man each). Soldiers are citizens: while in the city they stay in
## sim.population and eat rations, but soldiers_total() of them do not work. A detachment away
## on an expedition leaves sim.population until it comes home (see detach()).
## Upkeep is reported by daily_upkeep() and charged by the economy, not here.

const ContentDB := preload("res://scripts/sim/content_db.gd")
const CombatResolver := preload("res://scripts/sim/combat_resolver.gd")

const LEVY_ID := "citizen_levy"
const BATTLE_LOG_SIZE := 12
const ACC_UNIT := 1000000
const RESOURCE_NAMES: Dictionary = {
	"barley": "Barley", "mudbrick": "Mudbrick", "bitumen": "Bitumen", "copper": "Copper", "tin": "Tin",
	"bronze": "Bronze", "silver": "Silver", "cedar": "Cedar", "insight": "Insight",
}

signal roster_changed
## Emitted after every resolved battle with its full report (see defend_raid).
signal battle_fought(report: Dictionary)

## unit id (String) -> units fit for duty
var roster: Dictionary = {}
## unit id (String) -> units recovering in the Temple Infirmary
var wounded: Dictionary = {}
## Recruits still drilling: [{ "unit": String, "count": int, "days_left": int }]
var training: Array = []
## Fractional recoveries / deaths among the wounded, per unit id, in millionths of a unit
## (whole numbers, so a save file restores them exactly).
var recovery_acc: Dictionary = {}
var death_acc: Dictionary = {}
var battles_won: int = 0
var battles_lost: int = 0
## Full report of the most recent battle ({} before the first one), stored JSON-safe: whole
## numbers are floats, exactly as they come back from a save file (use int() to show them).
var last_battle: Dictionary = {}
## Short records of recent battles, oldest first: [{ day, id, name, won, dead, text }]
var battle_log: Array = []

# defense_strength() is a search over trial battles: remembered until the defenders change.
var _strength_key: String = ""
var _strength_value: float = 0.0


func on_new_campaign(_sim) -> void:
	roster = {}
	wounded = {}
	training = []
	recovery_acc = {}
	death_acc = {}
	battles_won = 0
	battles_lost = 0
	last_battle = {}
	battle_log = []


## Drills the recruits and tends the wounded. Called once per in-game day.
func on_day(sim) -> void:
	var changed := _step_training(sim)
	if _step_wounded(sim):
		changed = true
	if changed:
		roster_changed.emit()


# --- Unit data -----------------------------------------------------------------------------

## Unit definitions (data/units.json), in muster order:
## [{ id, name, sumerian, class, role, men, stats: { attack, defence, ranged, shock, siege },
##    cost, upkeep, training_days, requires: { techs, buildings_any, building_reason,
##    min_devotion }, terrain: { terrain: multiplier }, counters: [unit id] }]
func all_units() -> Array:
	return CombatResolver.unit_list()


## Definition of one unit ({} when unknown).
func unit(unit_id: StringName) -> Dictionary:
	for def: Dictionary in all_units():
		if String(def.get("id", "")) == String(unit_id):
			return def
	return {}


## Units of a type fit for duty.
func fit(unit_id: StringName) -> int:
	return int(roster.get(String(unit_id), 0))


func wounded_count(unit_id: StringName) -> int:
	return int(wounded.get(String(unit_id), 0))


func in_training(unit_id: StringName) -> int:
	var total := 0
	for batch: Dictionary in training:
		if String(batch["unit"]) == String(unit_id):
			total += int(batch["count"])
	return total


## Days until the next batch of this unit finishes drilling (0 when none is in training).
func training_days_left(unit_id: StringName) -> int:
	var best := 0
	for batch: Dictionary in training:
		if String(batch["unit"]) == String(unit_id) and (best == 0 or int(batch["days_left"]) < best):
			best = int(batch["days_left"])
	return best


## Fit units only: { unit id: count } (a copy, safe to edit).
func garrison() -> Dictionary:
	var out := {}
	for id: Variant in roster:
		if int(roster[id]) > 0:
			out[String(id)] = int(roster[id])
	return out


## Citizens under arms in the city (fit + wounded + in training). The workforce excludes them.
func soldiers_total() -> int:
	return soldiers_fit() + CombatResolver.men_in(wounded) + _men_in_training()


## Soldiers fit for duty.
func soldiers_fit() -> int:
	return CombatResolver.men_in(roster)


## Most citizens the city may keep under arms (data "army.max_share" of the population).
func max_soldiers(sim) -> int:
	return int(floorf(float(sim.population) * float(_army().get("max_share", 0.25))))


## Citizens who can still be called up.
func free_citizens(sim) -> int:
	return maxi(0, max_soldiers(sim) - soldiers_total())


## Everything a muster panel shows for one unit:
## { id, name, sumerian, class, role, men, stats, cost, upkeep, training_days,
##   fit, wounded, training, training_days_left, can_recruit, reason }
func unit_status(sim, unit_id: StringName) -> Dictionary:
	var def := unit(unit_id)
	if def.is_empty():
		return {}
	var check := can_recruit(sim, unit_id, 1)
	var out := def.duplicate()
	out["fit"] = fit(unit_id)
	out["wounded"] = wounded_count(unit_id)
	out["training"] = in_training(unit_id)
	out["training_days_left"] = training_days_left(unit_id)
	out["can_recruit"] = bool(check["ok"])
	out["reason"] = String(check["reason"])
	return out


# --- Recruitment ---------------------------------------------------------------------------

## What recruiting `count` units costs: { resource id: amount }.
func recruit_cost(_sim, unit_id: StringName, count: int = 1) -> Dictionary:
	var out := {}
	var cost: Dictionary = unit(unit_id).get("cost", {})
	for id: Variant in cost:
		out[String(id)] = float(cost[id]) * maxi(0, count)
	return out


## { "ok": bool, "reason": String }: reason is player-facing text when ok is false.
func can_recruit(sim, unit_id: StringName, count: int = 1) -> Dictionary:
	var def := unit(unit_id)
	if def.is_empty():
		return _fail("Unknown unit.")
	if count < 1:
		return _fail("Nobody to recruit.")
	var requires: Dictionary = def.get("requires", {})
	for tech: Variant in requires.get("techs", []):
		if not _has_tech(sim, String(tech)):
			return _fail("Requires the teaching of %s." % _tech_name(String(tech)))
	var places: Array = requires.get("buildings_any", [])
	if not places.is_empty() and _count_built(sim, places) <= 0:
		return _fail(String(requires.get("building_reason", "Requires a standing %s." % String(places[0]).capitalize())))
	if requires.has("min_devotion") and float(sim.devotion) < float(requires["min_devotion"]):
		return _fail("Needs Devotion %d: the temple will not bless a retinue for a doubted king." % int(requires["min_devotion"]))
	var men := count * maxi(1, int(def.get("men", 1)))
	var free := free_citizens(sim)
	if men > free:
		if free <= 0:
			return _fail("No citizens can be spared: at most %d of %d may bear arms." % [max_soldiers(sim), int(sim.population)])
		return _fail("Needs %d free citizens; only %d can be spared from the fields and workshops." % [men, free])
	var cost := recruit_cost(sim, unit_id, count)
	for id: Variant in cost:
		if float(sim.resource(StringName(id))) < float(cost[id]):
			return _fail("Needs %d %s." % [ceili(float(cost[id])), String(RESOURCE_NAMES.get(String(id), String(id).capitalize()))])
	return {"ok": true, "reason": ""}


## Calls up `count` units: pays the cost and starts their training. They leave the workforce
## at once and join the roster after the unit's training days.
func recruit(sim, unit_id: StringName, count: int = 1) -> bool:
	if not can_recruit(sim, unit_id, count)["ok"]:
		return false
	if not sim.spend(recruit_cost(sim, unit_id, count)):
		return false
	var id := String(unit_id)
	var days := int(unit(unit_id).get("training_days", 0))
	if days <= 0:
		roster[id] = fit(unit_id) + count
	else:
		training.append({"unit": id, "count": count, "days_left": days})
	roster_changed.emit()
	return true


## Sends `count` units home to the workforce: fit ones first, then recruits still drilling.
## Nothing is refunded. False (and no change) when there are not that many.
func disband(_sim, unit_id: StringName, count: int = 1) -> bool:
	var id := String(unit_id)
	if count < 1 or fit(unit_id) + in_training(unit_id) < count:
		return false
	var from_roster := mini(count, fit(unit_id))
	_add(roster, id, -from_roster)
	var left := count - from_roster
	var i := training.size() - 1
	while left > 0 and i >= 0:
		var batch: Dictionary = training[i]
		if String(batch["unit"]) == id:
			var n := mini(left, int(batch["count"]))
			batch["count"] = int(batch["count"]) - n
			left -= n
			if int(batch["count"]) <= 0:
				training.remove_at(i)
		i -= 1
	roster_changed.emit()
	return true


## Unpaid soldiers slip away: up to `soldiers` men leave the army (cheapest troops first, the
## fit before recruits) and go back to the workforce. Returns how many men left.
func desert(_sim, soldiers: int) -> int:
	var gone := 0
	for def: Dictionary in all_units():
		var id := StringName(String(def["id"]))
		var men := maxi(1, int(def.get("men", 1)))
		while gone < soldiers and fit(id) + in_training(id) > 0:
			var count := clampi(int(ceilf(float(soldiers - gone) / float(men))), 1, fit(id) + in_training(id))
			if not disband(_sim, id, count):
				break
			gone += count * men
		if gone >= soldiers:
			break
	return gone


## Upkeep of the whole army (fit, wounded and in training) per day: { resource id: amount }.
## The economy charges it; nothing is deducted here.
func daily_upkeep(_sim) -> Dictionary:
	var out := {}
	for def: Dictionary in all_units():
		var id := String(def["id"])
		var count := fit(StringName(id)) + wounded_count(StringName(id)) + in_training(StringName(id))
		if count <= 0:
			continue
		var upkeep: Dictionary = def.get("upkeep", {})
		for res: Variant in upkeep:
			out[String(res)] = float(out.get(String(res), 0.0)) + float(upkeep[res]) * count
	return out


# --- Detachments (regional expeditions) ----------------------------------------------------

## { "ok": bool, "reason": String }: can these fit units march out?
func can_detach(_sim, units: Dictionary) -> Dictionary:
	var any := false
	for id: Variant in units:
		var count := int(units[id])
		if count < 0:
			return _fail("Nobody to send.")
		if count > fit(StringName(id)):
			return _fail("Only %d %s are fit to march." % [fit(StringName(id)), CombatResolver.unit_name(String(id))])
		any = any or count > 0
	return {"ok": true, "reason": ""} if any else _fail("Nobody to send.")


## Sends fit units away on an expedition: they leave the roster and, being out of the city,
## sim.population (no rations, no upkeep) until return_detachment() brings them back. Those
## who never return are simply never added again, so the caller applies no population loss.
func detach(sim, units: Dictionary) -> bool:
	if not can_detach(sim, units)["ok"]:
		return false
	var men := 0
	for id: Variant in units:
		var count := int(units[id])
		if count > 0:
			_add(roster, String(id), -count)
			men += count * CombatResolver.unit_men(String(id))
	if men > 0:
		sim.apply_effects({"population": -men})
	roster_changed.emit()
	return true


## Brings an expedition home: `survivors` rejoin the roster fit for duty, `wounded_units` go
## to the Temple Infirmary, and all of them count as citizens again.
func return_detachment(sim, survivors: Dictionary, wounded_units: Dictionary = {}) -> void:
	var men := 0
	for id: Variant in survivors:
		var count := maxi(0, int(survivors[id]))
		_add(roster, String(id), count)
		men += count * CombatResolver.unit_men(String(id))
	for id: Variant in wounded_units:
		var count := maxi(0, int(wounded_units[id]))
		_add(wounded, String(id), count)
		men += count * CombatResolver.unit_men(String(id))
	if men > 0:
		sim.apply_effects({"population": men})
	roster_changed.emit()


## Fighting power of a detachment sent away on an expedition: { unit id: count } -> strength
## on the scale raids are rated in (attack + ranged + shock, half its siege strength, with
## hero_power_mult for the retinue). No terrain is assumed.
func expedition_power(sim, units: Dictionary) -> float:
	var mods := _side_modifiers(sim, "attack")
	return CombatResolver.nominal_power(units, "attack", "", mods) + 0.5 * CombatResolver.siege_power(units, mods)


# --- City defence --------------------------------------------------------------------------

## Citizens who take up spears beside the garrison when the city is attacked: enough to bring
## the defenders up to data "army.emergency_levy_share" of the population.
func emergency_levy(sim) -> int:
	var wanted := int(floorf(float(sim.population) * float(_army().get("emergency_levy_share", 0.15))))
	return maxi(0, wanted - soldiers_fit())


## Overall strength of the city's defence right now: the strongest ordinary raid (the "strength"
## of a defend_raid spec) the garrison, citizen levy, ramparts and gates would still throw back.
func defense_strength(sim) -> float:
	var defender := _defender_side(sim, 0.0)
	var context := _context(sim, {})
	var key := str(defender["units"], defender["modifiers"], context)
	if key == _strength_key:
		return _strength_value
	var lo := 0.0
	if _holds(defender, context, 1.0):
		lo = 1.0
		var hi := 16.0
		while hi < 20000.0 and _holds(defender, context, hi):
			lo = hi
			hi *= 2.0
		for i in 9:
			var mid := (lo + hi) * 0.5
			if _holds(defender, context, mid):
				lo = mid
			else:
				hi = mid
	_strength_key = key
	_strength_value = lo
	return lo


## The parts of the defence for a muster panel:
## { garrison: { id: count }, garrison_men, garrison_power, levy_men, levy_power, ramparts,
##   gates, wall_cover (0..1), wall_power, wall_multiplier, tower_volley, total }
func defense_breakdown(sim) -> Dictionary:
	var cfg := CombatResolver.tuning()
	var mods := _side_modifiers(sim, "defence")
	var units := garrison()
	var levy := emergency_levy(sim)
	var context := _context(sim, {})
	var cover := CombatResolver.wall_cover(int(context["ramparts"]), int(context["gates"]))
	var standing := cover * float(context["rampart_mult"])
	return {
		"garrison": units, "garrison_men": soldiers_fit(),
		"garrison_power": CombatResolver.nominal_power(units, "defence", "plain", mods),
		"levy_men": levy,
		"levy_power": CombatResolver.nominal_power({LEVY_ID: levy}, "defence", "plain", mods),
		"ramparts": context["ramparts"], "gates": context["gates"], "wall_cover": cover,
		"wall_power": float(cfg.get("wall_power", 0.0)) * standing,
		"wall_multiplier": 1.0 + float(cfg.get("wall_bonus", 0.0)) * standing,
		"tower_volley": float(cfg.get("tower_volley", 0.0)) * standing,
		"total": defense_strength(sim),
	}


## How an attack would go right now, without fighting it (no luck, no side effects):
## { defense, strength, ratio (>= 1 holds), ramparts, gates, bronze_counted, report }.
## `strength` is the host's rated strength and `defense` the city's on the same scale.
func assess_raid(sim, spec: Dictionary) -> Dictionary:
	var plan := _plan(sim, spec)
	var report := CombatResolver.resolve(plan["attacker"], plan["defender"], plan["context"], null)
	return _assessment(plan, report)


## Resolves an attack on the city and applies its consequences to the sim.
## spec: { "id": String, "name": String, "strength": float,
##         "units": { unit id: count } (optional: the host itself instead of one made up from
##         the strength), "mix": { unit id: share } (optional make-up of a host of `strength`),
##         "terrain": "plain" | "marsh" | "river" (optional), "modifiers": attacker side
##         modifiers (optional) }
## plus, all optional, the outcome keys story raids use (story_raid.gd): strength_flags,
## defense { base, per_bronze, bronze_cap }, defense_flags, bronze_spent, rampart_types,
## gate_types, victory { silver, devotion, unrest }, loss { resources { id: share }, population,
## unrest, devotion }, flag_won, flag_lost, chronicle_won, chronicle_lost, notice_won,
## notice_lost. Defaults are in data/units.json ("raid").
## Consequences: fallen soldiers leave the roster (the wounded go to the infirmary, the dead
## leave the population), fallen levy citizens die; on defeat a share of the stores is
## plundered, citizens are killed or carried off, Unrest rises; on victory silver spoils
## (x raid_spoils_mult) and Devotion. Writes a `battle` chronicle line and a notice.
## Returns the combat_resolver report (won = the city held) plus { id, name, kind: "raid", day,
## text (the chronicle line; the resolver's own account moves to "summary"), defense, strength,
## ratio (defence / attack, >= 1 held), dead (all citizens lost) = soldiers_dead + levy_dead +
## civilians_lost, wounded (men sent to the infirmary), lost { resource: amount }, spoils,
## bronze_spent, ramparts, gates, bronze_counted }.
func defend_raid(sim, spec: Dictionary) -> Dictionary:
	var plan := _plan(sim, spec)
	var report := CombatResolver.resolve(plan["attacker"], plan["defender"], plan["context"], sim.rng)
	var result := _assessment(plan, report)
	var won := bool(report["won"])
	var ratio: float = result["ratio"]
	var defaults: Dictionary = CombatResolver.table().get("raid", {})
	var side: Dictionary = report["defender"]
	var population := int(sim.population)

	# The garrison and the citizen levy.
	var soldiers_dead := 0
	var levy_dead := 0
	var men_wounded := 0
	var losses: Dictionary = side["losses"]
	var hurt: Dictionary = side["wounded"]
	for id: Variant in losses:
		var lost := int(losses[id])
		var alive := int(hurt.get(id, 0))
		if String(id) == LEVY_ID:
			levy_dead += lost - alive  # the levy's wounded simply go home
			continue
		var men := CombatResolver.unit_men(String(id))
		_add(roster, String(id), -lost)
		_add(wounded, String(id), alive)
		soldiers_dead += (lost - alive) * men
		men_wounded += alive * men

	var deltas := {}
	var lost_goods := {}
	var effects := {}
	var spoils := 0
	var civilians := 0
	var bronze_spent := floorf(float(plan["bronze_counted"]) * float(spec.get("bronze_spent", 0.0)))
	if bronze_spent > 0.0:
		deltas["bronze"] = -bronze_spent
	if won:
		var victory: Dictionary = spec.get("victory", defaults.get("victory", {}))
		var silver := float(victory.get("silver", float(plan["strength"]) * float(defaults.get("spoils_per_strength", 0.0))))
		spoils = int(roundf(silver * float(sim.mod(&"raid_spoils_mult"))))
		if spoils > 0:
			deltas["silver"] = float(spoils)
		effects["devotion"] = float(victory.get("devotion", 0.0))
		effects["unrest"] = float(victory.get("unrest", 0.0))
	else:
		var loss: Dictionary = spec.get("loss", defaults.get("loss", {}))
		var severity := clampf(1.0 - ratio, float(defaults.get("min_severity", 0.0)), 1.0)
		var shares: Dictionary = loss.get("resources", {})
		for id: Variant in shares:
			var amount := floorf(float(sim.resource(StringName(id))) * float(shares[id]) * severity)
			if amount > 0.0:
				lost_goods[String(id)] = int(amount)
				deltas[String(id)] = float(deltas.get(String(id), 0.0)) - amount
		civilians = int(ceilf(maxi(0, population - soldiers_dead - levy_dead) * float(loss.get("population", 0.0)) * severity))
		effects["devotion"] = roundf(float(loss.get("devotion", 0.0)) * severity)
		effects["unrest"] = roundf(float(loss.get("unrest", 0.0)) * severity)
	var dead := clampi(soldiers_dead + levy_dead + civilians, 0, maxi(0, population - 1))
	civilians = maxi(0, dead - soldiers_dead - levy_dead)
	if dead > 0:
		effects["population"] = -dead
	if not deltas.is_empty():
		effects["resources"] = deltas
	var flag_name := String(spec.get("flag_won" if won else "flag_lost", ""))
	if flag_name != "":
		effects["flags"] = {flag_name: true}
	sim.apply_effects(effects)

	var values := {
		"name": String(plan["name"]), "dead": dead, "spoils": spoils, "wounded": men_wounded,
		"enemy_dead": int(report["attacker"]["men_dead"]),
		"defense": int(roundf(float(result["defense"]))), "strength": int(roundf(float(result["strength"]))),
	}
	for id: Variant in RESOURCE_NAMES:
		values[String(id)] = int(lost_goods.get(String(id), 0))
	var chronicle_key := "chronicle_won" if won else "chronicle_lost"
	var text := String(spec.get(chronicle_key, defaults.get(chronicle_key, "{name} came against the city."))).format(values)
	sim.add_chronicle(&"battle", text)
	var notice_key := "notice_won" if won else "notice_lost"
	var notice_text := String(spec.get(notice_key, defaults.get(notice_key, text))).format(values)
	sim.notice.emit(&"good" if won else &"crisis", notice_text)

	report["id"] = String(spec.get("id", "raid"))
	report["name"] = String(plan["name"])
	report["kind"] = "raid"
	report["day"] = int(sim.day)
	report["summary"] = report["text"]
	report["text"] = text
	report["defense"] = result["defense"]
	report["strength"] = result["strength"]
	report["ratio"] = ratio
	report["dead"] = dead
	report["soldiers_dead"] = soldiers_dead
	report["levy_dead"] = levy_dead
	report["wounded"] = men_wounded
	report["civilians_lost"] = civilians
	report["lost"] = lost_goods
	report["spoils"] = spoils
	report["bronze_spent"] = int(bronze_spent)
	report["ramparts"] = result["ramparts"]
	report["gates"] = result["gates"]
	report["bronze_counted"] = result["bronze_counted"]
	_record(report)
	roster_changed.emit()
	battle_fought.emit(report)
	return report


# --- Persistence ---------------------------------------------------------------------------

func to_dict() -> Dictionary:
	var batches: Array = []
	for batch: Dictionary in training:
		batches.append(batch.duplicate())
	return {
		"roster": roster.duplicate(), "wounded": wounded.duplicate(), "training": batches,
		"recovery_acc": recovery_acc.duplicate(), "death_acc": death_acc.duplicate(),
		"battles_won": battles_won, "battles_lost": battles_lost,
		"last_battle": last_battle.duplicate(true), "battle_log": battle_log.duplicate(true),
	}


func from_dict(data: Dictionary) -> void:
	roster = _int_counts(data.get("roster", {}))
	wounded = _int_counts(data.get("wounded", {}))
	training = []
	for batch: Variant in data.get("training", []):
		if batch is Dictionary and int(batch.get("count", 0)) > 0:
			training.append({
				"unit": String(batch.get("unit", "")), "count": int(batch["count"]),
				"days_left": int(batch.get("days_left", 0)),
			})
	recovery_acc = _int_values(data.get("recovery_acc", {}))
	death_acc = _int_values(data.get("death_acc", {}))
	battles_won = int(data.get("battles_won", 0))
	battles_lost = int(data.get("battles_lost", 0))
	last_battle = data.get("last_battle", {})
	battle_log = []
	for entry: Variant in data.get("battle_log", []):
		if entry is Dictionary:
			var line: Dictionary = entry.duplicate()
			line["day"] = int(line.get("day", 0))
			line["dead"] = int(line.get("dead", 0))
			battle_log.append(line)


# --- Internals -----------------------------------------------------------------------------

func _step_training(sim) -> bool:
	if training.is_empty():
		return false
	var ready := {}
	var still: Array = []
	for batch: Dictionary in training:
		batch["days_left"] = int(batch["days_left"]) - 1
		if int(batch["days_left"]) <= 0:
			_add(roster, String(batch["unit"]), int(batch["count"]))
			ready[String(batch["unit"])] = int(ready.get(String(batch["unit"]), 0)) + int(batch["count"])
		else:
			still.append(batch)
	training = still
	for id: Variant in ready:
		sim.notice.emit(&"info", "%d × %s have finished their drill and joined the garrison." % [int(ready[id]), CombatResolver.unit_name(String(id))])
	return not ready.is_empty()


## The wounded mend over data "wounded.recovery_days" (faster with infirmary coverage and
## infirmary_recovery_mult); those no healer reaches die over "wounded.death_days".
func _step_wounded(sim) -> bool:
	if wounded.is_empty():
		return false
	var cfg: Dictionary = CombatResolver.table().get("wounded", {})
	var coverage := clampf(float(sim.infirmary_coverage()), 0.0, 1.0)
	var care := float(sim.mod(&"infirmary_recovery_mult"))
	var heal_rate := (1.0 + float(cfg.get("infirmary_speedup", 2.0)) * coverage) * care / maxf(1.0, float(cfg.get("recovery_days", 45.0)))
	var death_rate := (1.0 - coverage) / maxf(1.0, float(cfg.get("death_days", 90.0)))
	var healed_men := 0
	var dead_men := 0
	var ids: Array = wounded.keys()
	ids.sort()
	for id: String in ids:
		var count := int(wounded[id])
		if count <= 0:
			wounded.erase(id)
			recovery_acc.erase(id)
			death_acc.erase(id)
			continue
		var men := CombatResolver.unit_men(id)
		var mend := int(recovery_acc.get(id, 0)) + int(roundf(float(count) * heal_rate * ACC_UNIT))
		var healed := mini(count, mend / ACC_UNIT)
		mend -= healed * ACC_UNIT
		count -= healed
		var fade := int(death_acc.get(id, 0)) + int(roundf(float(count) * death_rate * ACC_UNIT))
		var died := mini(count, fade / ACC_UNIT)
		fade -= died * ACC_UNIT
		count -= died
		if healed > 0:
			_add(roster, id, healed)
			healed_men += healed * men
		dead_men += died * men
		if count > 0:
			wounded[id] = count
			recovery_acc[id] = mend
			death_acc[id] = fade
		else:
			wounded.erase(id)
			recovery_acc.erase(id)
			death_acc.erase(id)
	if dead_men > 0:
		sim.apply_effects({"population": -dead_men})
		sim.notify_throttled("military_wounded_died", &"warning",
				"Wounded soldiers are dying untended: a staffed Temple Infirmary would save them.", 30)
	if healed_men > 0:
		sim.notify_throttled("military_wounded_healed", &"good", "Wounded soldiers have returned to the ranks.", 15)
	return healed_men > 0 or dead_men > 0


func _men_in_training() -> int:
	var total := 0
	for batch: Dictionary in training:
		total += int(batch["count"]) * CombatResolver.unit_men(String(batch["unit"]))
	return total


func _army() -> Dictionary:
	return CombatResolver.table().get("army", {})


## Multipliers the sim's modifiers give each unit in a role ("attack" | "defence"); units name
## them in data: "modifiers": { "defence" | "attack" | "all": modifier key }.
func _side_modifiers(sim, role: String, bonus: float = 0.0) -> Dictionary:
	var unit_mult := {}
	for def: Dictionary in all_units():
		var keys: Dictionary = def.get("modifiers", {})
		var mult := 1.0
		for slot: String in ["all", role]:
			if keys.has(slot):
				mult *= float(sim.mod(StringName(String(keys[slot]))))
		if not is_equal_approx(mult, 1.0):
			unit_mult[String(def["id"])] = mult
	var out := {"unit_mult": unit_mult}
	if bonus > 0.0:
		out["bonus_power"] = bonus
	return out


func _defender_side(sim, bonus: float) -> Dictionary:
	var units := garrison()
	var levy := emergency_levy(sim)
	if levy > 0:
		units[LEVY_ID] = levy
	return {"name": "The city", "units": units, "modifiers": _side_modifiers(sim, "defence", bonus)}


func _context(sim, spec: Dictionary) -> Dictionary:
	var army := _army()
	return {
		"terrain": String(spec.get("terrain", "plain")),
		"ramparts": _count_built(sim, spec.get("rampart_types", army.get("rampart_types", ["rampart"]))),
		"gates": _count_built(sim, spec.get("gate_types", army.get("gate_types", ["lapis_gate"]))),
		"rampart_mult": float(sim.mod(&"rampart_defense_mult")),
		"defender_is_city": true,
		"perspective": "defender",
	}


## Would the city throw back an ordinary host of this strength (no luck)?
func _holds(defender: Dictionary, context: Dictionary, strength: float) -> bool:
	var attacker := CombatResolver.force_of_strength(strength, {}, String(context["terrain"]))
	attacker["name"] = "A raid"
	return bool(CombatResolver.resolve(attacker, defender, context, null)["won"])


## Both sides and the battlefield for a raid spec.
func _plan(sim, spec: Dictionary) -> Dictionary:
	var strength := float(spec.get("strength", 0.0)) + _flag_bonus(sim, spec.get("strength_flags", {}))
	var name := String(spec.get("name", "The raiders"))
	var attacker := {}
	var given: Dictionary = spec.get("units", {})
	if given.is_empty():
		strength = maxf(1.0, strength)
		attacker = CombatResolver.force_of_strength(strength, spec.get("mix", {}), String(spec.get("terrain", "plain")))
		var extra: Dictionary = spec.get("modifiers", {})
		for key: Variant in extra:
			if String(key) == "power_mult":
				attacker["modifiers"]["power_mult"] = float(attacker["modifiers"]["power_mult"]) * float(extra[key])
			else:
				attacker["modifiers"][key] = extra[key]
	else:
		attacker = {"units": given, "modifiers": spec.get("modifiers", {})}
		strength = CombatResolver.nominal_power(given, "attack", String(spec.get("terrain", "plain")), attacker["modifiers"])
	attacker["name"] = name
	# Story extras: a standing guard, the bronze in the armoury, allies and stratagems.
	var d: Dictionary = spec.get("defense", {})
	var per_bronze := float(d.get("per_bronze", 0.0))
	var bronze_counted := 0.0
	if per_bronze > 0.0:
		bronze_counted = minf(float(sim.resource(&"bronze")), float(d.get("bronze_cap", 0.0)) / per_bronze)
	var bonus := float(d.get("base", 0.0)) + bronze_counted * per_bronze * float(sim.mod(&"phalanx_defense_mult"))
	bonus += _flag_bonus(sim, spec.get("defense_flags", {}))
	return {
		"name": name, "strength": strength, "bronze_counted": bronze_counted,
		"attacker": attacker, "defender": _defender_side(sim, maxf(0.0, bonus)),
		"context": _context(sim, spec),
	}


func _assessment(plan: Dictionary, report: Dictionary) -> Dictionary:
	var att_power: float = report["attacker_power"]
	var def_power: float = report["defender_power"]
	var ratio := CombatResolver.RATIO_MAX if att_power <= 0.0 else minf(CombatResolver.RATIO_MAX, def_power / att_power)
	var strength: float = plan["strength"]
	return {
		"defense": strength * ratio, "strength": strength, "ratio": ratio,
		"ramparts": int(plan["context"]["ramparts"]), "gates": int(plan["context"]["gates"]),
		"bronze_counted": float(plan["bronze_counted"]), "report": report,
	}


func _record(report: Dictionary) -> void:
	if bool(report["won"]):
		battles_won += 1
	else:
		battles_lost += 1
	last_battle = _json_safe(report)
	battle_log.append({
		"day": int(report["day"]), "id": String(report["id"]), "name": String(report["name"]),
		"won": bool(report["won"]), "dead": int(report["dead"]), "text": String(report["text"]),
	})
	while battle_log.size() > BATTLE_LOG_SIZE:
		battle_log.remove_at(0)


func _count_built(sim, types: Array) -> int:
	var count := 0
	for type: Variant in types:
		for b: Variant in sim.buildings_of_type(StringName(String(type))):
			if float(b.progress) >= 1.0 and not bool(b.flooded):
				count += 1
	return count


func _has_tech(sim, tech_id: String) -> bool:
	var techs: Variant = sim.get("techs")
	return techs != null and bool(techs.is_researched(StringName(tech_id)))


static func _tech_name(tech_id: String) -> String:
	var data: Variant = ContentDB.table("techs")
	if data is Dictionary:
		for def: Dictionary in data.get("techs", []):
			if String(def.get("id", "")) == tech_id:
				return String(def.get("name", tech_id))
	return tech_id.capitalize()


static func _flag_bonus(sim, bonuses: Dictionary) -> float:
	var total := 0.0
	for name: Variant in bonuses:
		var value: Variant = sim.flags.get(String(name))
		if value == null or (value is bool and not value):
			continue
		total += float(bonuses[name])
	return total


## Copy that survives a JSON round trip unchanged (String keys, whole numbers as floats).
static func _json_safe(value: Variant) -> Variant:
	match typeof(value):
		TYPE_INT:
			return float(value)
		TYPE_STRING_NAME:
			return String(value)
		TYPE_DICTIONARY:
			var out := {}
			for key: Variant in value:
				out[String(key)] = _json_safe(value[key])
			return out
		TYPE_ARRAY, TYPE_PACKED_STRING_ARRAY:
			var list: Array = []
			for item: Variant in value:
				list.append(_json_safe(item))
			return list
	return value


static func _add(counts: Dictionary, id: String, delta: int) -> void:
	var value := maxi(0, int(counts.get(id, 0)) + delta)
	if value > 0:
		counts[id] = value
	else:
		counts.erase(id)


static func _int_counts(source: Variant) -> Dictionary:
	var out := {}
	if source is Dictionary:
		for id: Variant in source:
			if int(source[id]) > 0:
				out[String(id)] = int(source[id])
	return out


static func _int_values(source: Variant) -> Dictionary:
	var out := {}
	if source is Dictionary:
		for id: Variant in source:
			out[String(id)] = int(source[id])
	return out


static func _fail(reason: String) -> Dictionary:
	return {"ok": false, "reason": reason}
