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
		# Hunger is remembered: the longer it lasts (and the longer the stores stay thin),
		# the angrier the city, until the ruler is driven out.
		var pop_bal: Dictionary = sim.balance["population"]
		if sim.famine_memory > 0.0 and table.has("famine_memory"):
			var cap := maxf(1.0, float(pop_bal.get("famine_memory_cap", 360.0)))
			_add_scaled(out, "The famine is not forgotten", table["famine_memory"], minf(1.0, sim.famine_memory / cap))
		if sim.want_memory > 0.0 and table.has("want_memory"):
			var cap := maxf(1.0, float(pop_bal.get("want_memory_cap", 720.0)))
			_add_scaled(out, "Seasons of want", table["want_memory"], minf(1.0, sim.want_memory / cap))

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
		# The full factor once `salt_full_share` of the farmland is ruined.
		_add_scaled(out, "Salt-ruined farmland", table["salt"], minf(1.0, salt / maxf(0.01, float(bal.get("salt_full_share", 1.0)))))

	if sim.disrepair > 0.02 and table.has("disrepair"):
		_add_scaled(out, "Crumbling walls", table["disrepair"], sim.disrepair)
	if sim.army_unpaid_days > 0 and table.has("army_unpaid"):
		var grace := maxf(1.0, float(sim.balance.get("upkeep", {}).get("army_grace_days", 10)))
		_add_scaled(out, "Unpaid soldiers", table["army_unpaid"], minf(1.0, float(sim.army_unpaid_days) / (grace * 2.0)))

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
	var raw := raw_targets(sim)
	return {"devotion": clampf(float(raw["devotion"]), 0.0, 100.0), "unrest": clampf(float(raw["unrest"]), 0.0, 100.0)}


## The plain sum of all factors, which may lie outside 0..100. The meters drift toward this
## (and stop at their limits), so a city with grievances far beyond 100 reaches the
## ultimatum quickly instead of creeping up to it.
static func raw_targets(sim) -> Dictionary:
	var devotion := 0.0
	var unrest := 0.0
	for factor: Dictionary in factors(sim):
		devotion += float(factor["devotion"])
		unrest += float(factor["unrest"])
	return {"devotion": devotion, "unrest": unrest}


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
	var target := raw_targets(sim)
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
	if sim.flags.get("ark_launched", false):
		# The people are aboard the Great Barge: nobody is left to storm the palace.
		sim.unrest_ultimatum_days = 0
		return
	# The last phase of the Deluge: the water stands over the terraces and the people cling to
	# the high mounds. No crowd gathers; the flood itself decides how the reign ends.
	var crest := float(sim.balance.get("warnings", {}).get("ziggurat_min_elevation", 3)) - 1.0
	var deluge := "event_" + String(sim.balance.get("ark", {}).get("launch_event", "great_deluge"))
	if sim.grid.flood_level >= crest and sim.flags.get(deluge, false):
		sim.unrest_ultimatum_days = 0
		return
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
