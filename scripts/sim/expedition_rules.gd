extends RefCounted
## Voyages and expeditions on the regional map (GDD 3.3, 3.5, 4.3): Dilmun copper barges,
## Elamite tin caravans, the Cedar Forest, offerings to the Ekur of Nippur and envoys to the
## rival cities. Static functions working on the Region instance (`region`, untyped to avoid
## a cyclic preload) and the sim. Destinations and all numbers: data/region.json.
##
## Expedition record (region.expeditions, plain JSON):
## { id, destination, name, kind, route, day_departed, day_due, cargo: { res: amount },
##   escort: { unit id: count } }
##
## An expedition is paid for when it leaves and resolved on the day it returns, with every
## roll drawn from sim.rng in a fixed order (two per hazard, three for a boss), so the same
## seed and the same orders always give the same homecoming, before or after a save.

const Conditions := preload("res://scripts/sim/conditions.gd")
const RegionData := preload("res://scripts/sim/region_data.gd")

const CHRONICLE_KIND := &"expedition"


static func config() -> Dictionary:
	return RegionData.settings("expeditions")


# --- Slots and availability ----------------------------------------------------------------

## Expeditions away and allowed per route: { "water": { used, max }, "land": ..., "envoy": ... }.
## Water routes need one operational River Quay per barge; one caravan; one envoy.
static func slots(region, sim) -> Dictionary:
	var out := {}
	var defs: Dictionary = config().get("slots", {})
	for route: String in defs:
		var def: Dictionary = defs[route]
		var most := int(def.get("count", 0))
		if def.has("building"):
			for b: Variant in sim.buildings_of_type(StringName(def["building"])):
				if b.is_operational():
					most += 1
		out[route] = {"used": 0, "max": most}
	for record: Dictionary in region.expeditions:
		var route := String(record.get("route", ""))
		if out.has(route):
			out[route]["used"] = int(out[route]["used"]) + 1
	return out


## Why nothing can be sent to this destination right now, whatever is loaded ("" = open).
static func availability(region, sim, dest: Dictionary) -> String:
	for block: Dictionary in dest.get("requires", []):
		var conditions: Dictionary = block.get("conditions", {})
		if not Conditions.holds(sim, conditions):
			return String(block.get("text", Conditions.explain(sim, conditions)))
	var route := String(dest.get("route", ""))
	var slot: Dictionary = slots(region, sim).get(route, {"used": 0, "max": 0})
	var texts: Dictionary = config().get("slots", {}).get(route, {})
	if int(slot["max"]) <= 0:
		return String(texts.get("none", "No one can be sent."))
	if int(slot["used"]) >= int(slot["max"]):
		return String(texts.get("full", "Everyone is away.")).format(slot)
	return ""


## Things the player should know before sending (closed cedar road, tolls of hostile cities).
static func notes(region, sim, dest: Dictionary) -> Array[String]:
	var out: Array[String] = []
	var route_flag := String(dest.get("route_flag", ""))
	if route_flag != "" and not Conditions.flag(sim, route_flag):
		out.append(String(dest.get("closed_text", "The road is closed.")).format({"power": 0, "needed": int(dest.get("open_power", 0))}))
	var boss: Dictionary = dest.get("boss", {})
	if not boss.is_empty() and not Conditions.flag(sim, String(boss.get("flag", ""))):
		out.append("%s guards the forest: send fighting men." % String(boss.get("name", "A guardian")))
	var gate: Dictionary = dest.get("gate", {})
	for city_id: Variant in dest.get("gate_cities", []):
		if region.stance(StringName(city_id)) == &"hostile":
			out.append("%s is hostile and preys on this route." % RegionData.city_name(String(city_id)))
		elif region.has_contract(StringName(city_id), &"trade_charter") and gate.has("charter_yield_mult"):
			out.append("The Trade Charter with %s smooths the way." % RegionData.city_name(String(city_id)))
	return out


# --- Orders --------------------------------------------------------------------------------

static func cargo_of(options: Dictionary) -> Dictionary:
	var out := {}
	var cargo: Dictionary = options.get("cargo", {})
	for id: Variant in cargo:
		if float(cargo[id]) > 0.0:
			out[String(id)] = float(cargo[id])
	return out


static func escort_of(options: Dictionary) -> Dictionary:
	var out := {}
	var escort: Dictionary = options.get("escort", {})
	for id: Variant in escort:
		if int(escort[id]) > 0:
			out[String(id)] = int(escort[id])
	return out


## Cargo plus the journey's provisions: what leaves the stores on departure.
static func total_cost(dest: Dictionary, cargo: Dictionary) -> Dictionary:
	var out := cargo.duplicate()
	var provisions: Dictionary = dest.get("provisions", {})
	for id: Variant in provisions:
		out[String(id)] = float(out.get(String(id), 0.0)) + float(provisions[id])
	return out


## Days out and back, after navigation techs.
static func travel_days(sim, dest: Dictionary) -> int:
	var days := float(dest.get("days", 30))
	var tech_effects: Dictionary = dest.get("tech_effects", {})
	for tech: String in tech_effects:
		if Conditions.flag(sim, Conditions.tech_flag(tech)):
			days *= float(tech_effects[tech].get("days_mult", 1.0))
	return maxi(1, int(ceilf(days)))


## Fighting power of an escort ({ unit id: units }): the military's own reckoning
## (military.expedition_power), the scale hazard and guardian strengths in data/region.json
## are written in. A military that cannot rate a detachment counts one point per unit.
static func escort_power(sim, escort: Dictionary) -> float:
	if escort.is_empty():
		return 0.0
	var military: Variant = sim.get("military")
	if military != null and military.has_method("expedition_power"):
		return maxf(0.0, float(military.expedition_power(sim, escort)))
	var power := 0.0
	for id: String in escort:
		power += float(escort[id])
	return power


## Goods the cargo (and, for cedar, the escort's axes) would fetch before any modifier.
static func base_return(dest: Dictionary, cargo: Dictionary, power: float) -> float:
	var total := 0.0
	var accepted: Dictionary = dest.get("cargo", {})
	for id: String in cargo:
		total += float(cargo[id]) * float(accepted.get(id, {}).get("yield", 0.0))
	if dest.has("fell_per_power"):
		total += minf(float(dest.get("fell_max", 0.0)), power * float(dest["fell_per_power"]))
	return total


## Everything that scales a return: the trade / expedition modifier, story flags, techs,
## and the cities that sit on the route (tolls when hostile, help under a Trade Charter).
static func yield_mult(region, sim, dest: Dictionary) -> float:
	var mult := 1.0
	var key := String(dest.get("yield_mod", ""))
	if key != "":
		mult *= float(sim.mod(StringName(key)))
	var by_flag: Dictionary = dest.get("yield_flags", {})
	for name: String in by_flag:
		if Conditions.flag(sim, name):
			mult *= float(by_flag[name])
	var by_tech: Dictionary = dest.get("yield_techs", {})
	for tech: String in by_tech:
		if Conditions.flag(sim, Conditions.tech_flag(tech)):
			mult *= float(by_tech[tech])
	var gate: Dictionary = dest.get("gate", {})
	for city_id: Variant in dest.get("gate_cities", []):
		if region.stance(StringName(city_id)) == &"hostile":
			mult *= float(gate.get("hostile_yield_mult", 1.0))
		if region.has_contract(StringName(city_id), &"trade_charter"):
			mult *= float(gate.get("charter_yield_mult", 1.0))
	return mult


## Chance that a hazard strikes a journey guarded by `power`.
static func hazard_chance(region, sim, dest: Dictionary, hazard: Dictionary, power: float) -> float:
	var id := String(hazard.get("id", ""))
	var chance := float(hazard.get("chance", 0.0))
	var tech_effects: Dictionary = dest.get("tech_effects", {})
	for tech: String in tech_effects:
		if Conditions.flag(sim, Conditions.tech_flag(tech)):
			chance *= float(tech_effects[tech].get("hazard_mult", {}).get(id, 1.0))
	var by_flag: Dictionary = dest.get("hazard_flags", {})
	for name: String in by_flag:
		if Conditions.flag(sim, name):
			chance += float(by_flag[name].get(id, 0.0))
	var gate: Dictionary = dest.get("gate", {})
	if String(gate.get("hostile_hazard", "")) == id:
		for city_id: Variant in dest.get("gate_cities", []):
			if region.stance(StringName(city_id)) == &"hostile":
				chance += float(gate.get("hostile_chance_add", 0.0))
	if hazard.has("strength"):
		chance *= 1.0 - float(config().get("escort_deterrence", 0.6)) * _cover(hazard, power)
	return clampf(chance, 0.0, 0.95)


## Relation points an envoy's gifts are worth at this court today.
static func envoy_value(region, sim, dest: Dictionary, cargo: Dictionary) -> float:
	var city_id := String(dest.get("city", ""))
	var value := base_return(dest, cargo, 0.0) * RegionData.temperament(city_id, "greed")
	if region.last_gift_day.has(city_id):
		var since := float(int(sim.day) - int(region.last_gift_day[city_id]))
		value *= clampf(since / maxf(1.0, float(dest.get("fatigue_days", 360))), float(dest.get("fatigue_min", 0.35)), 1.0)
	if region.stance(StringName(city_id)) == &"hostile":
		value *= float(dest.get("hostile_mult", 1.0))
	return value


## { ok, reason } for sending this cargo and escort to this destination today.
static func check(region, sim, destination_id: String, options: Dictionary) -> Dictionary:
	var dest := RegionData.destination(destination_id)
	if dest.is_empty():
		return _fail("No such destination.")
	if sim.outcome != &"":
		return _fail("The reign has ended.")
	var reason := availability(region, sim, dest)
	if reason != "":
		return _fail(reason)
	var cargo := cargo_of(options)
	var escort := escort_of(options)
	var dest_name := String(dest.get("name", destination_id))
	var accepted: Dictionary = dest.get("cargo", {})
	for id: String in cargo:
		if not accepted.has(id):
			return _fail("%s has no use for %s." % [dest_name, Conditions.resource_name(id)])
		var spec: Dictionary = accepted[id]
		if cargo[id] < float(spec.get("min", 0.0)):
			return _fail("Send at least %d %s." % [int(spec["min"]), Conditions.resource_name(id)])
		if spec.has("max") and cargo[id] > float(spec["max"]):
			return _fail("At most %d %s can be carried." % [int(spec["max"]), Conditions.resource_name(id)])
	var allowed: Array = dest.get("escort_units", [])
	for id: String in escort:
		if not allowed.has(id):
			if allowed.is_empty():
				return _fail("This journey takes no escort.")
			return _fail("%s cannot escort this journey." % unit_name(sim, id))
		var fit := fit_units(sim, id)
		if fit < int(escort[id]):
			return _fail("Only %d %s fit for duty (asked for %d)." % [fit, unit_name(sim, id), int(escort[id])])
	var power := escort_power(sim, escort)
	var route_flag := String(dest.get("route_flag", ""))
	if route_flag != "" and not Conditions.flag(sim, route_flag) and power < float(dest.get("open_power", 0.0)):
		return _fail(String(dest.get("closed_text", "The road is closed.")).format({"power": int(power), "needed": int(dest.get("open_power", 0))}))
	var kind := String(dest.get("kind", ""))
	if cargo.is_empty() and (kind == "envoy" or kind == "offering"):
		return _fail("No one goes to %s empty-handed: send %s." % [dest_name, _accepted_names(accepted)])
	if dest.has("min_return") and base_return(dest, cargo, power) < float(dest["min_return"]):
		return _fail("Too little to be worth the journey: load more %s." % _accepted_names(accepted))
	var cost := total_cost(dest, cargo)
	for id: String in cost:
		if float(sim.resource(StringName(id))) < float(cost[id]):
			var what := "cargo and provisions" if dest.get("provisions", {}).has(id) and cargo.has(id) else ("provisions" if not cargo.has(id) else "cargo")
			return _fail("Needs %d %s (%s)." % [int(ceilf(float(cost[id]))), Conditions.resource_name(id), what])
	return {"ok": true, "reason": ""}


## What the order would cost and is likely to bring, for the dispatch panel:
## { ok, reason, destination, kind, days, cost: { res: n }, returns: resource id or "",
##   expected: float (goods before mishaps; relation points for envoys; Devotion for offerings),
##   expected_label, escort_power, risk: 0..1 (some mishap), hazards: [{ id, name, chance }],
##   boss_chance: 0..1, notes: [String] }
static func preview(region, sim, destination_id: String, options: Dictionary) -> Dictionary:
	var dest := RegionData.destination(destination_id)
	var out := check(region, sim, destination_id, options)
	if dest.is_empty():
		return out
	var cargo := cargo_of(options)
	var escort := escort_of(options)
	var power := escort_power(sim, escort)
	var kind := String(dest.get("kind", ""))
	out["destination"] = destination_id
	out["kind"] = kind
	out["days"] = travel_days(sim, dest)
	out["cost"] = total_cost(dest, cargo)
	out["escort_power"] = power
	out["returns"] = String(dest.get("returns", ""))
	out["notes"] = notes(region, sim, dest)
	var safe := 1.0
	var hazards: Array = []
	for hazard: Dictionary in dest.get("hazards", []):
		var chance := hazard_chance(region, sim, dest, hazard, power)
		hazards.append({"id": String(hazard["id"]), "name": String(hazard.get("name", hazard["id"])), "chance": chance})
		safe *= 1.0 - chance
	out["hazards"] = hazards
	out["risk"] = 1.0 - safe
	out["boss_chance"] = 0.0
	var boss: Dictionary = dest.get("boss", {})
	if not boss.is_empty() and not Conditions.flag(sim, String(boss.get("flag", ""))):
		out["boss_chance"] = float(boss.get("chance_open" if Conditions.flag(sim, String(dest.get("route_flag", ""))) else "chance_closed", 0.0))
	match kind:
		"envoy":
			out["expected"] = envoy_value(region, sim, dest, cargo)
			out["expected_label"] = "relation with %s" % RegionData.city_name(String(dest.get("city", "")))
		"offering":
			out["expected"] = _offering_devotion(sim, dest, cargo)
			out["expected_label"] = "Devotion"
		_:
			out["expected"] = floorf(base_return(dest, cargo, power) * yield_mult(region, sim, dest) + 0.0001)
			out["expected_label"] = Conditions.resource_name(String(dest.get("returns", "")))
	return out


## Pays for the expedition, detaches its escort and sends it on its way. Returns its id (0 on failure).
static func send(region, sim, destination_id: String, options: Dictionary) -> int:
	if not check(region, sim, destination_id, options)["ok"]:
		return 0
	var dest := RegionData.destination(destination_id)
	var cargo := cargo_of(options)
	var escort := escort_of(options)
	var cost := total_cost(dest, cargo)
	if not sim.spend(cost):
		return 0
	if not _detach(sim, escort):
		sim.apply_effects({"resources": cost})
		return 0
	var id := int(region.next_expedition_id)
	region.next_expedition_id = id + 1
	var days := travel_days(sim, dest)
	var record := {
		"id": id, "destination": destination_id,
		"name": String(dest.get("expedition_name", "Expedition to %s" % String(dest.get("name", destination_id)))),
		"kind": String(dest.get("kind", "")), "route": String(dest.get("route", "")),
		"day_departed": int(sim.day), "day_due": int(sim.day) + days,
		"cargo": cargo, "escort": escort,
	}
	region.expeditions.append(record)
	sim.notice.emit(&"info", "%s sets out: expected home in %d days." % [String(record["name"]), days])
	region.expedition_departed.emit(public(record, int(sim.day)))
	return id


## The record plus where it is today: progress 0..1, returning, days_left, map_pos [x, y],
## and river_side ("upstream" | "downstream" | "": which way it leaves the city).
static func public(record: Dictionary, day: int) -> Dictionary:
	var out := record.duplicate(true)
	out["river_side"] = String(RegionData.destination(String(record["destination"])).get("river_side", ""))
	var span := maxi(1, int(record["day_due"]) - int(record["day_departed"]))
	var progress := clampf(float(day - int(record["day_departed"])) / float(span), 0.0, 1.0)
	out["progress"] = progress
	out["returning"] = progress >= 0.5
	out["days_left"] = maxi(0, int(record["day_due"]) - day)
	out["map_pos"] = _along(RegionData.destination(String(record["destination"])), 1.0 - absf(1.0 - 2.0 * progress))
	return out


# --- Homecoming ----------------------------------------------------------------------------

static func on_day(region, sim) -> void:
	if region.expeditions.is_empty():
		return
	var day := int(sim.day)
	var home: Array = []
	var away: Array = []
	for record: Dictionary in region.expeditions:
		if day >= int(record["day_due"]):
			home.append(record)
		else:
			away.append(record)
	if home.is_empty():
		return
	region.expeditions = away
	for record: Dictionary in home:
		var report := resolve(region, sim, record)
		region.reports.append(report)
		while region.reports.size() > int(config().get("reports_kept", 12)):
			region.reports.pop_front()
		region.expedition_returned.emit(report)


## Settles a returning expedition: goods into the stores, escorts back to the roster, a
## chronicle line and a notice. Returns the report:
## { id, destination, name, kind, route, river_side, day, success, gained: { res: n }, lost: { res: n },
##   events: [text], text, effects: { devotion, me_tablets, relations: { city: delta }, flags: [..] },
##   escort: { returned: { unit: n }, wounded: { unit: n }, fallen: { unit: n } } }
static func resolve(region, sim, record: Dictionary) -> Dictionary:
	var dest := RegionData.destination(String(record["destination"]))
	var escort: Dictionary = record.get("escort", {})
	var ctx := {
		"events": [], "gained": {}, "lost": {}, "effects": {}, "success": true, "text": "",
		"survivors": {}, "wounded": {}, "fallen": {},
	}
	for id: String in escort:
		ctx["survivors"][id] = int(escort[id])
	match String(record.get("kind", "")):
		"offering":
			_resolve_offering(region, sim, record, dest, ctx)
		"envoy":
			_resolve_envoy(region, sim, record, dest, ctx)
		_:
			_resolve_goods(region, sim, record, dest, ctx)
	_return_escort(sim, ctx["survivors"], ctx["wounded"])
	var text := String(ctx["text"])
	var fallen := _total(ctx["fallen"])
	var hurt := _total(ctx["wounded"])
	if fallen + hurt > 0:
		text += " Of the escort, %d fell and %d came home wounded." % [fallen, hurt]
	var report := {
		"id": int(record["id"]), "destination": String(record["destination"]), "name": String(record["name"]),
		"kind": String(record.get("kind", "")), "route": String(record.get("route", "")),
		"river_side": String(dest.get("river_side", "")),
		"day": int(sim.day), "success": bool(ctx["success"]),
		"gained": ctx["gained"], "lost": ctx["lost"], "events": ctx["events"], "text": text,
		"effects": ctx["effects"],
		"escort": {"returned": ctx["survivors"], "wounded": ctx["wounded"], "fallen": ctx["fallen"]},
	}
	var line := text
	for event: String in ctx["events"]:
		line += " " + event
	sim.add_chronicle(CHRONICLE_KIND, line)
	sim.notice.emit(&"good" if ctx["success"] else &"warning", text)
	return report


static func _resolve_goods(region, sim, record: Dictionary, dest: Dictionary, ctx: Dictionary) -> void:
	var cfg := config()
	var cargo: Dictionary = record.get("cargo", {})
	var power := escort_power(sim, record.get("escort", {}))
	var resource := String(dest.get("returns", ""))
	var label := Conditions.resource_name(resource)
	var mult := yield_mult(region, sim, dest)
	var goods := base_return(dest, cargo, power) * mult
	var remaining := goods
	var events: Array = ctx["events"]
	var gate: Dictionary = dest.get("gate", {})
	for city_id: Variant in dest.get("gate_cities", []):
		if region.stance(StringName(city_id)) == &"hostile" and gate.has("hostile_text"):
			events.append(String(gate["hostile_text"]).format({"city": RegionData.city_name(String(city_id))}))
	var protection := float(cfg.get("escort_protection", 1.0))
	for hazard: Dictionary in dest.get("hazards", []):
		# Always two draws per hazard, so an escort changes the outcome, never the dice.
		var occurs := float(sim.rng.randf())
		var severity := float(sim.rng.randf())
		if occurs >= hazard_chance(region, sim, dest, hazard, power):
			if power > 0.0 and hazard.has("strength") and occurs < hazard_chance(region, sim, dest, hazard, 0.0):
				events.append(String(hazard.get("text_repelled", "")))
			continue
		var cover := _cover(hazard, power)
		var share := _lerp_range(hazard.get("loss", [0.0, 0.0]), severity) * (1.0 - protection * cover)
		var lost := remaining * share
		remaining -= lost
		if hazard.has("strength") and power > 0.0:
			_casualties(ctx, _lerp_range(hazard.get("casualties", [0.0, 0.0]), severity) * (1.0 - 0.5 * cover))
		var template := "text"
		if hazard.has("strength") and power > 0.0:
			template = "text_fought" if roundf(lost) >= 1.0 else "text_repelled"
		events.append(String(hazard.get(template, hazard.get("text", ""))).format({"lost": _lost_text(lost), "resource": label}))
	var boss_lost := false
	var boss: Dictionary = dest.get("boss", {})
	var route_flag := String(dest.get("route_flag", ""))
	var new_flags := {}
	if not boss.is_empty() and not Conditions.flag(sim, String(boss.get("flag", ""))):
		var meets := float(sim.rng.randf())
		var fight := float(sim.rng.randf())
		var severity := float(sim.rng.randf())
		var route_open := route_flag != "" and Conditions.flag(sim, route_flag)
		if meets < float(boss.get("chance_open" if route_open else "chance_closed", 0.0)):
			var odds := clampf(power / maxf(1.0, float(boss.get("strength", 1.0))), float(boss.get("win_chance_min", 0.05)), float(boss.get("win_chance_max", 0.95)))
			if fight < odds:
				var win: Dictionary = boss.get("win", {})
				var bonus := float(win.get("bonus", 0.0)) * mult
				goods += bonus
				remaining += bonus
				new_flags[String(boss["flag"])] = true
				_casualties(ctx, _lerp_range(win.get("casualties", [0.0, 0.0]), severity))
				_add_devotion(ctx, float(win.get("devotion", 0.0)))
				events.append(String(boss.get("text_win", "")))
				if boss.has("chronicle_win"):
					sim.add_chronicle(CHRONICLE_KIND, String(boss["chronicle_win"]))
			else:
				var lose: Dictionary = boss.get("lose", {})
				var lost := remaining * _lerp_range(lose.get("loss", [0.5, 0.5]), severity)
				remaining -= lost
				boss_lost = true
				_casualties(ctx, _lerp_range(lose.get("casualties", [0.0, 0.0]), severity))
				_add_devotion(ctx, float(lose.get("devotion", 0.0)))
				events.append(String(boss.get("text_lose", "")).format({"lost": _lost_text(lost), "resource": label}))
	if route_flag != "" and not Conditions.flag(sim, route_flag) and not boss_lost:
		new_flags[route_flag] = true
		events.append(String(dest.get("opened_text", "The road lies open.")))
	# Never everything: some of the cargo always comes home.
	remaining = maxf(remaining, goods * (1.0 - float(cfg.get("max_loss_share", 0.85))))
	var gained := int(floorf(remaining + 0.0001))
	var lost_total := maxi(0, int(floorf(goods + 0.0001)) - gained)
	var effects := {}
	if gained > 0:
		ctx["gained"][resource] = gained
		effects["resources"] = {resource: float(gained)}
	if lost_total > 0:
		ctx["lost"][resource] = lost_total
	if not new_flags.is_empty():
		effects["flags"] = new_flags
		ctx["effects"]["flags"] = new_flags.keys()
	if ctx["effects"].has("devotion"):
		effects["devotion"] = ctx["effects"]["devotion"]
	if not effects.is_empty():
		sim.apply_effects(effects)
	ctx["success"] = not boss_lost and gained * 2 >= int(floorf(goods + 0.0001))
	var text := "%s came home with %d %s." % [String(record["name"]), gained, label]
	if lost_total > 0:
		text += " %d %s was lost on the way." % [lost_total, label]
	ctx["text"] = text


static func _resolve_offering(region, sim, record: Dictionary, dest: Dictionary, ctx: Dictionary) -> void:
	var offering: Dictionary = dest.get("offering", {})
	var cargo: Dictionary = record.get("cargo", {})
	var city_id := String(dest.get("city", ""))
	var silver := float(cargo.get("silver", 0.0))
	var weight := _offering_weight(sim, offering)
	var devotion := _offering_devotion(sim, dest, cargo)
	var relation := silver * float(offering.get("relation_per_silver", 0.0)) * weight
	sim.apply_effects({"devotion": devotion})
	region.change_relation(sim, StringName(city_id), relation)
	region.offerings = snappedf(float(region.offerings) + silver * weight, 0.0001)
	var events: Array = ctx["events"]
	events.append(String(offering.get("text", "")).format({"silver": int(silver)}))
	var thresholds: Array = offering.get("tablet_thresholds", [])
	var tablets := 0
	while int(region.tablets_granted) < thresholds.size() and float(region.offerings) >= float(thresholds[int(region.tablets_granted)]):
		region.tablets_granted = int(region.tablets_granted) + 1
		tablets += 1
		Conditions.apply(sim, {"me_tablets": 1})
		events.append(String(offering.get("text_tablet", "A Sacred Me tablet was sent back from the Ekur.")))
	ctx["effects"] = {"devotion": devotion, "relations": {city_id: relation}}
	if tablets > 0:
		ctx["effects"]["me_tablets"] = tablets
	var text := "%s was received: +%d Devotion." % [String(record["name"]), int(roundf(devotion))]
	if tablets > 0:
		text += " The Ekur gave a Sacred Me tablet into your keeping."
	ctx["text"] = text


static func _resolve_envoy(region, sim, record: Dictionary, dest: Dictionary, ctx: Dictionary) -> void:
	var city_id := String(dest.get("city", ""))
	var city := RegionData.city(city_id)
	var cold: bool = region.stance(StringName(city_id)) == &"hostile"
	var value := envoy_value(region, sim, dest, record.get("cargo", {}))
	region.change_relation(sim, StringName(city_id), value)
	region.last_gift_day[city_id] = int(sim.day)
	ctx["effects"] = {"relations": {city_id: value}}
	ctx["text"] = String(dest.get("text_cold" if cold else "text", "{city} received your envoy. Relations {change}.")).format({
		"ensi": String(city.get("ensi", "The Ensi")), "city": String(city.get("name", city_id)),
		"change": "+%d" % int(roundf(value)),
		"stance": RegionData.stance_name(String(region.stance(StringName(city_id)))),
	})


static func _offering_weight(sim, offering: Dictionary) -> float:
	var weight := 1.0
	var bonus: Dictionary = offering.get("flag_bonus", {})
	for name: String in bonus:
		if Conditions.flag(sim, name):
			weight += float(bonus[name])
	return weight


static func _offering_devotion(sim, dest: Dictionary, cargo: Dictionary) -> float:
	var offering: Dictionary = dest.get("offering", {})
	var silver := float(cargo.get("silver", 0.0))
	var devotion := minf(float(offering.get("devotion_cap", 100.0)), silver * float(offering.get("devotion_per_silver", 0.0)) * _offering_weight(sim, offering))
	return devotion * float(sim.mod(&"devotion_gain_mult"))


# --- Escorts -------------------------------------------------------------------------------

## Soldiers of a unit type fit for duty right now.
static func fit_units(sim, unit_id: String) -> int:
	var military: Variant = sim.get("military")
	if military == null:
		return 0
	if military.has_method("fit"):
		return int(military.fit(StringName(unit_id)))
	var roster: Dictionary = military.roster
	return int(roster.get(unit_id, roster.get(StringName(unit_id), 0)))


static func unit_name(sim, unit_id: String) -> String:
	var military: Variant = sim.get("military")
	if military != null and military.has_method("all_units"):
		for def: Variant in military.all_units():
			if def is Dictionary and String(def.get("id", "")) == unit_id:
				return String(def.get("name", unit_id.capitalize()))
	return unit_id.capitalize()


static func _detach(sim, escort: Dictionary) -> bool:
	if escort.is_empty():
		return true
	var military: Variant = sim.get("military")
	if military == null:
		return false
	if military.has_method("detach"):
		return bool(military.detach(sim, escort))
	for id: String in escort:
		_adjust(military.roster, id, -int(escort[id]))
	if military.has_signal("roster_changed"):
		military.roster_changed.emit()
	return true


static func _return_escort(sim, survivors: Dictionary, wounded: Dictionary) -> void:
	if _total(survivors) + _total(wounded) <= 0:
		return
	var military: Variant = sim.get("military")
	if military == null:
		return
	if military.has_method("return_detachment"):
		military.return_detachment(sim, survivors, wounded)
		return
	for id: String in survivors:
		_adjust(military.roster, id, int(survivors[id]))
	for id: String in wounded:
		_adjust(military.wounded, id, int(wounded[id]))
	if military.has_signal("roster_changed"):
		military.roster_changed.emit()


## Adds to a unit count whichever key type (String / StringName) the dictionary uses.
static func _adjust(counts: Dictionary, unit_id: String, delta: int) -> void:
	if delta == 0:
		return
	var key: Variant = unit_id
	if not counts.has(unit_id) and counts.has(StringName(unit_id)):
		key = StringName(unit_id)
	counts[key] = maxi(0, int(counts.get(key, 0)) + delta)


## Takes `rate` of every escort unit out of the survivors: part wounded, part fallen.
static func _casualties(ctx: Dictionary, rate: float) -> void:
	var survivors: Dictionary = ctx["survivors"]
	var share := float(config().get("wounded_share", 0.5))
	for id: String in survivors:
		var hit := clampi(int(roundf(float(survivors[id]) * rate)), 0, int(survivors[id]))
		if hit <= 0:
			continue
		var hurt := int(roundf(hit * share))
		survivors[id] = int(survivors[id]) - hit
		if hurt > 0:
			ctx["wounded"][id] = int(ctx["wounded"].get(id, 0)) + hurt
		if hit - hurt > 0:
			ctx["fallen"][id] = int(ctx["fallen"].get(id, 0)) + hit - hurt


# --- Small helpers -------------------------------------------------------------------------

## How far the escort covers a fightable hazard, 0..1.
static func _cover(hazard: Dictionary, power: float) -> float:
	return clampf(power / maxf(1.0, float(hazard.get("strength", 1.0))), 0.0, 1.0)


static func _add_devotion(ctx: Dictionary, amount: float) -> void:
	if amount != 0.0:
		ctx["effects"]["devotion"] = float(ctx["effects"].get("devotion", 0.0)) + amount


static func _lerp_range(span: Variant, t: float) -> float:
	if span is Array and span.size() >= 2:
		return lerpf(float(span[0]), float(span[1]), t)
	if span is Array and span.size() == 1:
		return float(span[0])
	return float(span) if (span is float or span is int) else 0.0


static func _total(counts: Dictionary) -> int:
	var total := 0
	for id: Variant in counts:
		total += int(counts[id])
	return total


static func _accepted_names(accepted: Dictionary) -> String:
	var names: Array[String] = []
	for id: String in accepted:
		names.append(Conditions.resource_name(id).to_lower())
	return " or ".join(names) if not names.is_empty() else "fighting men"


## Point `t` (0..1) along the destination's route polyline, as [x, y].
static func _along(dest: Dictionary, t: float) -> Array:
	var path: Array = dest.get("path", [])
	if path.is_empty():
		return dest.get("map_pos", RegionData.home().get("map_pos", [0.5, 0.5]))
	var points: Array[Vector2] = []
	for p: Variant in path:
		points.append(Vector2(float(p[0]), float(p[1])))
	var total := 0.0
	for i in range(1, points.size()):
		total += points[i - 1].distance_to(points[i])
	var want := clampf(t, 0.0, 1.0) * total
	for i in range(1, points.size()):
		var span := points[i - 1].distance_to(points[i])
		if want <= span or i == points.size() - 1:
			var at := points[i - 1].lerp(points[i], 0.0 if span <= 0.0 else clampf(want / span, 0.0, 1.0))
			return [at.x, at.y]
		want -= span
	return [points[0].x, points[0].y]


static func _fail(reason: String) -> Dictionary:
	return {"ok": false, "reason": reason}


## Amount lost for a hazard line: a whole number, or "a little" when it rounds to nothing.
static func _lost_text(lost: float) -> String:
	var whole := int(roundf(lost))
	return str(whole) if whole > 0 else "a little"
