extends RefCounted
## Raids on the city fought from story content, through the `"raid": { ... }` effects extension
## (see conditions.gd). When the sim has a military system (sim.military, GDD 3.5) the raid is a
## real four-phase battle: military.defend_raid() fields the garrison, the citizen levy, the
## ramparts and gates against a host of the spec's strength, and this script only hands the
## spec over and returns the result under the keys content has always read. Without one, the
## old deterministic formula below decides.
##
## Raid spec (all numbers are data, defaults in brackets):
## {
##   "name": "the Elamite and Gutian host",
##   "strength": 100,
##   "strength_flags": { "gutians_bribed": -35 },       added to strength when the flag is set
##   "defense": { "base": 10, "per_rampart": 1.5, "rampart_cap": 60, "per_gate": 6, "gate_cap": 24,
##                "per_bronze": 0.5, "bronze_cap": 30, "per_citizen": 0.05, "citizen_cap": 15 },
##   "defense_flags": { "levy_raised": 15 },             added to defense when the flag is set
##   "rampart_types": ["rampart"], "gate_types": ["lapis_gate"],
##   "bronze_spent": 0.25,                                share of the counted bronze used up
##   "victory": { "silver": 40, "devotion": 6, "unrest": -4, "population": 0.02 },
##   "loss": { "resources": { "barley": 0.35, "silver": 0.5 }, "population": 0.25,
##             "unrest": 25, "devotion": -8 },            at a total rout; scaled by (1 - ratio)
##   "flag_won": "raid_repelled", "flag_lost": "walls_breached",
##   "chronicle_won": "...{dead}...{spoils}...", "chronicle_lost": "...{dead}...{barley}...",
##   "notice_won": "...", "notice_lost": "..."
## }
## With the military system: `defense.base`, the armoury bronze (`per_bronze`, `bronze_cap`,
## x `phalanx_defense_mult`) and `defense_flags` join the defenders as flat strength; walls and
## citizens are counted by the military itself (its own diminishing-returns wall curve and
## emergency levy), so per_rampart / per_gate / per_citizen and `victory.population` are not
## used, and the dead are the battle's real casualties plus, on a defeat, `loss.population`.
## Templates may also use {wounded} and {enemy_dead}.
## Old formula: walls are multiplied by `rampart_defense_mult`, bronze by `phalanx_defense_mult`,
## spoils by `raid_spoils_mult`. ratio = defense / strength; the city holds when ratio >= 1.


## The sim's military system when it can fight raids, else null.
static func _military(sim) -> Variant:
	var military: Variant = sim.get("military")
	if military != null and military.has_method("defend_raid") and military.has_method("assess_raid"):
		return military
	return null


## Defense and strength as the formula sees them now (no side effects). The UI can show this.
static func assess(sim, spec: Dictionary) -> Dictionary:
	var military: Variant = _military(sim)
	if military != null:
		var seen: Dictionary = military.assess_raid(sim, spec)
		return {
			"defense": seen["defense"], "strength": seen["strength"], "ratio": seen["ratio"],
			"ramparts": seen["ramparts"], "gates": seen["gates"], "bronze_counted": seen["bronze_counted"],
		}
	return _assess_by_formula(sim, spec)


## The old stand-in formula (see the header): no military involved.
static func _assess_by_formula(sim, spec: Dictionary) -> Dictionary:
	var d: Dictionary = spec.get("defense", {})
	var ramparts := _count(sim, spec.get("rampart_types", ["rampart"]))
	var gates := _count(sim, spec.get("gate_types", ["lapis_gate"]))
	var wall_mult := float(sim.mod(&"rampart_defense_mult"))
	var arms_mult := float(sim.mod(&"phalanx_defense_mult"))
	var per_bronze := float(d.get("per_bronze", 0.5))
	var bronze_cap := float(d.get("bronze_cap", 30.0))
	var bronze_used := 0.0
	if per_bronze > 0.0:
		bronze_used = minf(float(sim.resource(&"bronze")), bronze_cap / per_bronze)
	var walls := minf(ramparts * float(d.get("per_rampart", 1.5)), float(d.get("rampart_cap", 60.0)))
	walls += minf(gates * float(d.get("per_gate", 6.0)), float(d.get("gate_cap", 24.0)))
	var levy := minf(int(sim.population) * float(d.get("per_citizen", 0.05)), float(d.get("citizen_cap", 15.0)))
	var defense := float(d.get("base", 10.0)) + walls * wall_mult + bronze_used * per_bronze * arms_mult + levy
	defense += _flag_bonus(sim, spec.get("defense_flags", {}))
	var strength := maxf(1.0, float(spec.get("strength", 50.0)) + _flag_bonus(sim, spec.get("strength_flags", {})))
	defense = maxf(0.0, defense)
	return {
		"defense": defense, "strength": strength, "ratio": defense / strength,
		"ramparts": ramparts, "gates": gates, "bronze_counted": bronze_used,
	}


## Fights the raid: applies losses or spoils, sets the result flag, writes the chronicle line
## and a notice. Returns { won, defense, strength, ratio, dead, lost: { id: amount }, spoils, text }
## (plus ramparts, gates, bronze_counted; with the military system also wounded and the full
## battle `report`).
static func resolve(sim, spec: Dictionary) -> Dictionary:
	var military: Variant = _military(sim)
	if military != null:
		var answer: Variant = military.defend_raid(sim, spec)
		# A military that fought the battle reports all of this; one that did not (a stub)
		# leaves the raid to the formula below.
		if answer is Dictionary and answer.has_all(["won", "ratio", "defense", "strength", "text"]):
			var report: Dictionary = answer
			return {
				"won": report["won"], "defense": report["defense"], "strength": report["strength"],
				"ratio": report["ratio"], "dead": report.get("dead", 0), "lost": report.get("lost", {}),
				"spoils": report.get("spoils", 0), "text": report["text"],
				"ramparts": report.get("ramparts", 0), "gates": report.get("gates", 0),
				"bronze_counted": report.get("bronze_counted", 0.0), "wounded": report.get("wounded", 0),
				"report": report,
			}
	return _resolve_by_formula(sim, spec)


## The old stand-in: decides the raid with the formula in the header and applies the outcome.
static func _resolve_by_formula(sim, spec: Dictionary) -> Dictionary:
	var result := _assess_by_formula(sim, spec)
	var ratio: float = result["ratio"]
	var won := ratio >= 1.0
	var population := int(sim.population)
	var deltas := {}
	var lost := {}
	var dead := 0
	var spoils := 0
	var effects := {}
	var bronze_spent := floorf(float(result["bronze_counted"]) * float(spec.get("bronze_spent", 0.25)))
	if bronze_spent > 0.0:
		deltas["bronze"] = -bronze_spent
	if won:
		var victory: Dictionary = spec.get("victory", {})
		dead = int(roundf(population * float(victory.get("population", 0.02)) / ratio))
		spoils = int(roundf(float(victory.get("silver", 0.0)) * float(sim.mod(&"raid_spoils_mult"))))
		if spoils > 0:
			deltas["silver"] = float(spoils)
		effects["devotion"] = float(victory.get("devotion", 0.0))
		effects["unrest"] = float(victory.get("unrest", 0.0))
	else:
		var loss: Dictionary = spec.get("loss", {})
		var severity := clampf(1.0 - ratio, 0.0, 1.0)
		var shares: Dictionary = loss.get("resources", {})
		for id: Variant in shares:
			var amount := floorf(float(sim.resource(StringName(id))) * float(shares[id]) * severity)
			if amount > 0.0:
				lost[String(id)] = int(amount)
				deltas[String(id)] = float(deltas.get(String(id), 0.0)) - amount
		dead = int(ceilf(population * float(loss.get("population", 0.25)) * severity))
		effects["devotion"] = roundf(float(loss.get("devotion", 0.0)) * severity)
		effects["unrest"] = roundf(float(loss.get("unrest", 0.0)) * severity)
	dead = clampi(dead, 0, maxi(0, population - 1))
	if dead > 0:
		effects["population"] = -dead
	if not deltas.is_empty():
		effects["resources"] = deltas
	var flag_name := String(spec.get("flag_won" if won else "flag_lost", ""))
	if flag_name != "":
		effects["flags"] = {flag_name: true}
	sim.apply_effects(effects)

	var values := {
		"name": String(spec.get("name", "the raiders")), "dead": dead, "spoils": spoils,
		"defense": int(roundf(result["defense"])), "strength": int(roundf(result["strength"])),
	}
	for id: String in ["barley", "silver", "mudbrick", "bitumen", "copper", "tin", "bronze", "cedar"]:
		values[id] = int(lost.get(id, 0))
	var default_text := "{name} were thrown back from the walls." if won else "{name} broke into the city."
	var text := String(spec.get("chronicle_won" if won else "chronicle_lost", default_text)).format(values)
	sim.add_chronicle(&"battle", text)
	var notice_text := String(spec.get("notice_won" if won else "notice_lost", text)).format(values)
	sim.notice.emit(&"good" if won else &"crisis", notice_text)

	result["won"] = won
	result["dead"] = dead
	result["lost"] = lost
	result["spoils"] = spoils
	result["text"] = text
	return result


static func _count(sim, types: Array) -> int:
	var count := 0
	for type: Variant in types:
		for b: Variant in sim.buildings_of_type(StringName(type)):
			if float(b.progress) >= 1.0 and not bool(b.flooded):
				count += 1
	return count


static func _flag_bonus(sim, bonuses: Dictionary) -> float:
	var total := 0.0
	for name: Variant in bonuses:
		var value: Variant = sim.flags.get(String(name))
		if value == null or (value is bool and not value):
			continue
		total += float(bonuses[name])
	return total
