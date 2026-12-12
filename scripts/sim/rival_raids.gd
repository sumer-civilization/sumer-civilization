extends RefCounted
## Raids by hostile rival city-states (GDD 3.6). A city that turns hostile, and is not bound
## by a contract that forbids raids, musters for a seeded number of days and then comes
## against the player: by river when it lies downstream, overland otherwise. The battle
## itself belongs to sim.military.defend_raid(); should that be a placeholder (one that
## returns no report text), the raid is settled by the plain strength comparison below.
## Static functions working on the Region instance (`region`, untyped). Tuning:
## data/region.json "settings.raids".
##
## Plan record (region.raids[city id]): { due_day: int, warned: bool }

const Conditions := preload("res://scripts/sim/conditions.gd")
const RegionData := preload("res://scripts/sim/region_data.gd")


## The city's current defence as the military reports it (0.0 while it is a placeholder).
static func player_strength(sim) -> float:
	var military: Variant = sim.get("military")
	if military != null and military.has_method("defense_strength"):
		return float(military.defense_strength(sim))
	return 0.0


## Strength of a raid this city could send in the current act (before the seeded jitter).
static func city_strength(sim, city_id: String) -> float:
	var scale: Array = RegionData.settings("raids").get("act_strength", [1.0])
	var act := clampi(int(sim.act()) - 1, 0, scale.size() - 1)
	return float(RegionData.city(city_id).get("strength", 0.0)) * float(scale[act])


## "river" for cities downstream of the player, "plain" for the others.
static func terrain(city_id: String) -> String:
	return "river" if String(RegionData.city(city_id).get("river_side", "")) == "downstream" else "plain"


## True when star-readers can warn of what is coming (omen techs / Nanna, no Anzu Storm).
static func omens_available(sim) -> bool:
	if float(sim.mod(&"omen_years")) <= 0.0:
		return false
	var timeline: Variant = sim.get("timeline")
	if timeline != null and timeline.has_method("omens_suppressed") and timeline.omens_suppressed():
		return false
	return true


## Would this city raid if its muster were complete today?
static func is_raider(region, sim, city_id: String) -> bool:
	var cfg := RegionData.settings("raids")
	var year := int(sim.year())
	if year < int(cfg.get("first_year", 1)) or year > int(cfg.get("last_year", 40)):
		return false
	if float(RegionData.city(city_id).get("strength", 0.0)) <= 0.0 or RegionData.temperament(city_id, "aggression") <= 0.0:
		return false
	return region.stance(StringName(city_id)) == &"hostile" and not region.is_protected(StringName(city_id))


static func on_day(region, sim) -> void:
	var cfg := RegionData.settings("raids")
	var day := int(sim.day)
	for city_id: String in RegionData.city_ids():
		var raider := is_raider(region, sim, city_id)
		var plan: Variant = region.raids.get(city_id)
		if plan == null:
			if raider:
				var aggression := maxf(0.25, RegionData.temperament(city_id, "aggression"))
				region.raids[city_id] = {"due_day": day + int(roundf(_roll(sim, cfg.get("gap_days", [240, 540])) / aggression)), "warned": false}
			continue
		if not raider:
			if plan["warned"]:
				sim.notice.emit(&"good", String(cfg.get("called_off", "{city} has stood its spears down.")).format({"city": RegionData.city_name(city_id)}))
			region.raids.erase(city_id)
			continue
		var left := int(plan["due_day"]) - day
		if left > 0:
			if not plan["warned"] and left <= int(cfg.get("warning_days", 25)) and omens_available(sim):
				plan["warned"] = true
				var text := String(cfg.get("warning", "{name} will come within {days} days.")).format({
					"name": _raid_name(city_id), "city": RegionData.city_name(city_id), "days": left})
				sim.add_chronicle(&"omen", text)
				sim.notice.emit(&"warning", text)
				region.raid_foretold.emit({"city": city_id, "name": _raid_name(city_id), "days_until": left, "due_day": int(plan["due_day"]), "terrain": terrain(city_id)})
			continue
		_launch(region, sim, city_id)


## Raids the star-readers have announced: [{ city, name, days_until, due_day, terrain }].
static func foretold(region, sim) -> Array:
	var out: Array = []
	for city_id: String in RegionData.city_ids():
		var plan: Variant = region.raids.get(city_id)
		if plan != null and plan["warned"]:
			out.append({
				"city": city_id, "name": _raid_name(city_id), "terrain": terrain(city_id),
				"due_day": int(plan["due_day"]), "days_until": maxi(0, int(plan["due_day"]) - int(sim.day)),
			})
	return out


static func _launch(region, sim, city_id: String) -> void:
	var cfg := RegionData.settings("raids")
	var day := int(sim.day)
	var city_name := RegionData.city_name(city_id)
	var name := _raid_name(city_id)
	var jitter := float(cfg.get("strength_jitter", 0.0))
	var strength := maxf(1.0, city_strength(sim, city_id) * (1.0 + jitter * (2.0 * float(sim.rng.randf()) - 1.0)))
	region.raids[city_id] = {"due_day": day + _roll(sim, cfg.get("regroup_days", [420, 780])), "warned": false}
	var defense := player_strength(sim)
	if defense > 0.0 and defense >= strength * float(cfg.get("deter_ratio", 1.6)):
		var text := String(cfg.get("deterred", "{name} turned back.")).format({"name": name, "city": city_name})
		sim.add_chronicle(&"battle", text)
		sim.notice.emit(&"good", text)
		region.change_relation(sim, StringName(city_id), float(cfg.get("relation_deterred", 0.0)))
		region.raid_resolved.emit({"city": city_id, "name": name, "strength": strength, "terrain": terrain(city_id), "deterred": true, "won": true, "text": text})
		return
	var spec := {"id": "raid_%s_%d" % [city_id, day], "name": name, "strength": strength, "terrain": terrain(city_id), "city": city_id}
	var mix: Dictionary = RegionData.city(city_id).get("raid_mix", {})
	if not mix.is_empty():
		spec["mix"] = mix
	var report: Dictionary = {}
	var military: Variant = sim.get("military")
	if military != null and military.has_method("defend_raid"):
		var answer: Variant = military.defend_raid(sim, spec)
		if answer is Dictionary:
			report = answer
	var won := bool(report.get("won", false))
	var text := String(report.get("text", ""))
	if text == "":
		# Placeholder military: it fought nothing and told nothing. Settle the raid here.
		var result := _settle_unfought(sim, name, strength)
		won = bool(result["won"])
		text = String(result["text"])
	region.change_relation(sim, StringName(city_id), float(cfg.get("relation_after_win" if won else "relation_after_loss", 0.0)))
	region.raid_resolved.emit({
		"city": city_id, "name": name, "strength": strength, "terrain": terrain(city_id),
		"deterred": false, "won": won, "text": text, "battle": report,
	})


## Stand-in for a battle nobody fought: the city holds when its rated defence matches the
## host; otherwise a share of the stores and of the people is lost (data "raids.fallback").
## Writes the chronicle line and the notice. Returns { won, text }.
static func _settle_unfought(sim, name: String, strength: float) -> Dictionary:
	var cfg: Dictionary = RegionData.settings("raids").get("fallback", {})
	var ratio := player_strength(sim) / maxf(1.0, strength)
	var won := ratio >= 1.0
	var values := {"name": name, "dead": 0, "spoils": 0}
	for id: String in Conditions.RESOURCE_NAMES:
		values[id] = 0
	var effects := {}
	var deltas := {}
	if won:
		var victory: Dictionary = cfg.get("victory", {})
		var spoils := int(roundf(float(victory.get("silver", 0.0)) * float(sim.mod(&"raid_spoils_mult"))))
		if spoils > 0:
			deltas["silver"] = float(spoils)
		values["spoils"] = spoils
		effects["devotion"] = float(victory.get("devotion", 0.0))
		effects["unrest"] = float(victory.get("unrest", 0.0))
	else:
		var loss: Dictionary = cfg.get("loss", {})
		var severity := clampf(1.0 - ratio, float(cfg.get("min_severity", 0.0)), 1.0)
		var shares: Dictionary = loss.get("resources", {})
		for id: String in shares:
			var amount := floorf(float(sim.resource(StringName(id))) * float(shares[id]) * severity)
			if amount > 0.0:
				deltas[id] = -amount
				values[id] = int(amount)
		var population := int(sim.population)
		var dead := clampi(int(ceilf(population * float(loss.get("population", 0.0)) * severity)), 0, maxi(0, population - 1))
		if dead > 0:
			effects["population"] = -dead
		values["dead"] = dead
		effects["devotion"] = roundf(float(loss.get("devotion", 0.0)) * severity)
		effects["unrest"] = roundf(float(loss.get("unrest", 0.0)) * severity)
	if not deltas.is_empty():
		effects["resources"] = deltas
	sim.apply_effects(effects)
	var text := String(cfg.get("chronicle_won" if won else "chronicle_lost", "{name} came against the city.")).format(values)
	sim.add_chronicle(&"battle", text)
	sim.notice.emit(&"good" if won else &"crisis", String(cfg.get("notice_won" if won else "notice_lost", text)).format(values))
	return {"won": won, "text": text}


static func _raid_name(city_id: String) -> String:
	var name := String(RegionData.city(city_id).get("raid_name", ""))
	return name if name != "" else "The host of %s" % RegionData.city_name(city_id)


static func _roll(sim, span: Variant) -> int:
	if span is Array:
		if span.size() >= 2 and int(span[1]) > int(span[0]):
			return int(sim.rng.randi_range(int(span[0]), int(span[1])))
		return int(span[0])
	return int(span)
