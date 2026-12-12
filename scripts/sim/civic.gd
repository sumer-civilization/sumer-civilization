extends RefCounted
## Devotion and Unrest (GDD 3.2). Static functions operating on a GameSim (`sim` is typed
## loosely to avoid a cyclic preload).
##
## Both meters drift a little every day toward a target that is the sum of named factors
## (food, housing, salt, the ziggurat, festivals, floods, strikes, decrees...). Instant
## deltas from petitions and decrees (GameSim.apply_effects) therefore fade back toward the
## target over the following weeks. Tuning: data/balance.json "civic".

const BuildingInstance := preload("res://scripts/sim/building_instance.gd")
const Economy := preload("res://scripts/sim/economy.gd")


## Every factor currently shaping the civic targets:
## [{ "label": String, "devotion": float, "unrest": float }] (the first entry is the base).
static func factors(sim) -> Array:
	var bal: Dictionary = sim.balance["civic"]
	var table: Dictionary = bal["factors"]
	var out: Array = []
	_add(out, "Royal authority", float(bal["devotion_base"]), float(bal["unrest_base"]))

	var decree_devotion: float = sim.mod(&"devotion_base_add")
	var decree_unrest: float = sim.mod(&"unrest_base_add")
	if decree_devotion != 0.0 or decree_unrest != 0.0:
		_add(out, "Patron deity and decrees", decree_devotion, decree_unrest)

	# Food security.
	var days := Economy.food_days(sim)
	var comfort := float(bal["food_comfort_days"])
	var worry := float(bal["food_worry_days"])
	if sim.population > 0:
		if days >= worry:
			var plenty := clampf((days - worry) / maxf(1.0, comfort - worry), 0.0, 1.0)
			if plenty > 0.0:
				_add_scaled(out, "Full granaries", table["food_plenty"], plenty)
		else:
			_add_scaled(out, "Granaries running low", table["food_scarce"], 1.0 - days / maxf(1.0, worry))
		if sim.hunger > 0.0:
			_add_scaled(out, "Famine", table["famine"], minf(1.0, sim.hunger * 2.0))

	# Housing.
	if sim.population > 0:
		var homeless := maxi(0, sim.population - Economy.housing_capacity(sim))
		if homeless > 0:
			_add_scaled(out, "Homeless families", table["homeless"], minf(1.0, 2.0 * float(homeless) / float(sim.population)))
		var quality := Economy.housing_quality(sim)
		if quality > 0.0:
			_add_scaled(out, "Fine houses", table["housing_quality"], quality)

	var crowding := float(sim.population) / 100.0 * float(bal["crowding_unrest_per_100"])
	if crowding >= 0.5:
		_add(out, "Crowded city", 0.0, crowding)

	var salt := Economy.salt_ruined_share(sim)
	if salt > 0.0:
		_add_scaled(out, "Salt-ruined farmland", table["salt"], salt)

	var tiers := ziggurat_strength(sim)
	if tiers > 0.0:
		_add_scaled(out, "The Great Ziggurat", table["ziggurat_per_tier"], tiers)

	if sim.festival_level > 0.0:
		_add_scaled(out, "Beer festivals", table["festival"], sim.festival_level)

	var healers := Economy.infirmary_coverage(sim)
	if healers > 0.0:
		_add_scaled(out, "Temple healers", table["healers"], healers)

	var flooded := flooded_share(sim)
	if flooded > 0.0:
		_add_scaled(out, "Flooded districts", table["flood"], minf(1.0, 0.2 + flooded * 2.0))

	if sim.is_striking():
		_add_scaled(out, "Workshops on strike", table["strike"], 1.0)

	var faith: float = (sim.devotion - float(bal["faith_neutral"])) * float(bal["faith_unrest_per_point"])
	if absf(faith) >= 0.05:
		_add(out, "Faith in the patron" if faith < 0.0 else "Faltering faith", 0.0, faith)
	return out


## Where the meters are heading: { "devotion": float, "unrest": float }, both 0..100.
static func targets(sim) -> Dictionary:
	var devotion := 0.0
	var unrest := 0.0
	for factor: Dictionary in factors(sim):
		devotion += float(factor["devotion"])
		unrest += float(factor["unrest"])
	return {"devotion": clampf(devotion, 0.0, 100.0), "unrest": clampf(unrest, 0.0, 100.0)}


## Completed ziggurat tiers weighted by how well its priesthood is staffed (half the effect
## comes from the monument itself, half from its priests).
static func ziggurat_strength(sim) -> float:
	var total := 0.0
	for b: BuildingInstance in sim.buildings.values():
		if b.type == &"ziggurat" and b.is_operational():
			total += float(b.level) * (0.5 + 0.5 * b.staffing())
	return total


## Share (0..1) of all buildings currently under water.
static func flooded_share(sim) -> float:
	if sim.buildings.is_empty():
		return 0.0
	var flooded := 0
	for b: BuildingInstance in sim.buildings.values():
		if b.flooded:
			flooded += 1
	return float(flooded) / float(sim.buildings.size())


## One day of drift toward the targets, strike notices.
static func step(sim) -> void:
	var bal: Dictionary = sim.balance["civic"]
	var target := targets(sim)
	var min_step := float(bal["min_step"])
	sim.devotion = _drift(sim.devotion, float(target["devotion"]), float(bal["devotion_rise_rate"]),
			float(bal["devotion_fall_rate"]), min_step, sim.mod(&"devotion_gain_mult"))
	sim.unrest = _drift(sim.unrest, float(target["unrest"]), float(bal["unrest_rise_rate"]),
			float(bal["unrest_fall_rate"]), min_step, sim.mod(&"unrest_gain_mult"))

	var striking: bool = sim.is_striking()
	if striking and not sim.strike_active:
		sim.notify_throttled("strike", &"crisis", "The workshops are on strike! Industry output is halved.", 30)
	elif sim.strike_active and not striking:
		sim.notify_throttled("strike_over", &"good", "The strikers return to their workshops.", 30)
	sim.strike_active = striking


## Ultimatum countdown and the two civic defeats. Runs last in the day.
static func check_defeat(sim) -> void:
	if sim.population <= 0:
		sim.notice.emit(&"crisis", "The city lies empty.")
		sim.end_campaign(&"defeat_famine")
		return
	var limit := int(sim.balance["civic"]["ultimatum_days"])
	if sim.unrest >= 99.95:
		sim.unrest_ultimatum_days += 1
		if sim.unrest_ultimatum_days == 1:
			sim.notice.emit(&"crisis", "Ultimatum! Restore order within %d days or be driven into the desert." % limit)
		if sim.unrest_ultimatum_days >= limit:
			sim.add_chronicle(&"defeat", "Year %d: the people rose and cast their ruler into the desert." % sim.year())
			sim.end_campaign(&"defeat_unrest")
	elif sim.unrest_ultimatum_days > 0:
		sim.unrest_ultimatum_days = 0
		sim.notice.emit(&"good", "The crowds disperse. Your rule holds, for now.")


static func _drift(value: float, target: float, rise_rate: float, fall_rate: float, min_step: float, gain_mult: float) -> float:
	var diff := target - value
	if diff > 0.0:
		return clampf(value + minf(diff, maxf(diff * rise_rate, min_step) * maxf(0.0, gain_mult)), 0.0, 100.0)
	if diff < 0.0:
		return clampf(value - minf(-diff, maxf(-diff * fall_rate, min_step)), 0.0, 100.0)
	return value


static func _add(out: Array, label: String, devotion: float, unrest: float) -> void:
	out.append({"label": label, "devotion": devotion, "unrest": unrest})


static func _add_scaled(out: Array, label: String, entry: Dictionary, scale: float) -> void:
	out.append({"label": label, "devotion": float(entry["devotion"]) * scale, "unrest": float(entry["unrest"]) * scale})
