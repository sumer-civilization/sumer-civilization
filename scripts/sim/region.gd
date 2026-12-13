extends RefCounted
## Regional layer (GDD 3.6, 4.3): the seven rival city-states and how they regard the player,
## Clay Contract diplomacy, raids by hostile cities, and trade voyages / expeditions on the
## Mesopotamia map. All definitions and numbers live in data/region.json (region_data.gd);
## the rules are split over static helpers that work on this instance:
##   region_contracts.gd  proposing, renewing, breaking contracts; Utu's Disfavor
##   rival_raids.gd       raids by hostile cities (through sim.military.defend_raid)
##   expedition_rules.gd  voyages, caravans, cedar expeditions, offerings, envoys
##
## Relations run -100..100. Every day each city's relation drifts toward a target made of
## its starting disposition, patron-deity kinship, remembered trust, the story reactions in
## force (water politics, story flags), its contracts with the player and respect for the
## player's army. Gifts, broken oaths and story shocks move the relation at once; the drift
## then carries it back toward the target.

const Conditions := preload("res://scripts/sim/conditions.gd")
const RegionData := preload("res://scripts/sim/region_data.gd")
const Contracts := preload("res://scripts/sim/region_contracts.gd")
const Raids := preload("res://scripts/sim/rival_raids.gd")
const Expeditions := preload("res://scripts/sim/expedition_rules.gd")

const RELATION_MIN := -100.0
const RELATION_MAX := 100.0
## Relations, trust and offerings are kept on this grid so a JSON save restores the exact
## same numbers (a loaded campaign then plays out identically).
const VALUE_STEP := 0.0001
const CHRONICLE_KIND := &"diplomacy"

signal relation_changed(city_id: StringName)
signal contract_changed(city_id: StringName, kind: StringName)
signal expedition_departed(expedition: Dictionary)
## Emitted when a voyage / expedition comes home, with what it brought and what happened.
signal expedition_returned(report: Dictionary)
## A city crossed into another stance (&"hostile" .. &"allied").
signal stance_changed(city_id: StringName, stance: StringName)
## Utu's Disfavor began (true) or lifted (false).
signal disfavor_changed(active: bool)
## The star-readers announce a raid: { city, name, days_until, due_day, terrain }.
signal raid_foretold(raid: Dictionary)
## A raid was fought or turned back: { city, name, strength, terrain, deterred, won, text }.
signal raid_resolved(raid: Dictionary)

## city id -> relation, -100 (blood feud) .. 100 (sworn ally)
var relations: Dictionary = {}
## city id -> remembered trust (honoured / broken contracts), added to the relation target
var trust: Dictionary = {}
## "<city>:<kind>" -> contract record (see region_contracts.gd)
var contracts: Dictionary = {}
## reaction id -> true while its conditions hold (data "reactions")
var reactions: Dictionary = {}
## city id -> { due_day, warned } while the city musters a raid (see rival_raids.gd)
var raids: Dictionary = {}
## city id -> true while a hostile upstream city holds its weirs against the player
var weirs: Dictionary = {}
## Expeditions away from the city (see expedition_rules.gd)
var expeditions: Array = []
var next_expedition_id: int = 1
## Last homecoming reports, oldest first (for an expedition log)
var reports: Array = []
## Day Utu's Disfavor lifts; -1 when the city is in good standing
var disfavor_until: int = -1
## Weighted silver offered at the Ekur so far, and the Me tablets it has earned
var offerings: float = 0.0
var tablets_granted: int = 0
## city id -> day the last envoy's gifts arrived (gifts in quick succession count for less)
var last_gift_day: Dictionary = {}

# The city's defence as the military rated it on `_strength_day` (not saved: recomputed).
var _strength_day: int = -1
var _strength: float = 0.0


# --- Lifecycle -----------------------------------------------------------------------------

func on_new_campaign(sim) -> void:
	relations.clear()
	trust.clear()
	contracts.clear()
	reactions.clear()
	raids.clear()
	weirs.clear()
	expeditions.clear()
	reports.clear()
	last_gift_day.clear()
	next_expedition_id = 1
	disfavor_until = -1
	offerings = 0.0
	tablets_granted = 0
	var kinship := float(RegionData.settings("relation").get("kinship_bonus", 0.0))
	for def: Dictionary in RegionData.cities():
		var id := String(def["id"])
		var start := float(def.get("relation", 0.0))
		if String(def.get("deity", "")) == String(sim.deity_id):
			start += kinship
		relations[id] = clampf(start, RELATION_MIN, RELATION_MAX)
		trust[id] = 0.0


func on_day(sim) -> void:
	if sim.outcome != &"":
		return  # expeditions still away when the campaign ends are simply lost
	_update_reactions(sim)
	Contracts.on_day(self, sim)
	_drift(sim)
	_update_weirs(sim)
	Raids.on_day(self, sim)
	Expeditions.on_day(self, sim)


## Re-reads the story flags, decrees and events now instead of at the next dawn (the UI may
## call this right after a petition or decree so the map shows the reaction at once).
func refresh(sim) -> void:
	if sim.outcome != &"":
		return
	_update_reactions(sim)
	_update_weirs(sim)


# --- Cities and relations ------------------------------------------------------------------

## Rival city-state definitions merged with live state:
## [{ id, name, ensi, deity, deity_name, character, map_pos: [x, y] (0..1),
##    river_side: "upstream" | "downstream" | "", temperament, strength,
##    relation: float -100..100, stance: String, stance_name: String, trust: float,
##    contracts: [kind, ...], raid_protected: bool, holds_weir: bool }]
func all_cities() -> Array:
	var out: Array = []
	for def: Dictionary in RegionData.cities():
		out.append(_city_view(def))
	return out


## One city as all_cities() lists it ({} when unknown).
func city(city_id: StringName) -> Dictionary:
	var def := RegionData.city(String(city_id))
	return {} if def.is_empty() else _city_view(def)


## The player's own city on the map: { name, map_pos: [x, y] }.
func home() -> Dictionary:
	return RegionData.home()


## Drawing hints for the illustrated map: { euphrates, tigris, gulf, zagros: polylines of
## [x, y]; labels: [{ text, map_pos }] }.
func map_layout() -> Dictionary:
	return RegionData.map_layout()


## -100 (blood feud) .. 100 (sworn ally)
func relation(city_id: StringName) -> float:
	return float(relations.get(String(city_id), 0.0))


## &"hostile" | &"wary" | &"neutral" | &"friendly" | &"allied"
func stance(city_id: StringName) -> StringName:
	return StringName(RegionData.stance_for(relation(city_id)))


## Stance definitions, friendliest first: [{ id, name, min }].
func stances() -> Array:
	return RegionData.stances()


## Where this city's relation is drifting.
func relation_target(sim, city_id: StringName) -> float:
	var total := 0.0
	for factor: Dictionary in relation_factors(sim, city_id):
		total += float(factor["value"])
	return clampf(total, RELATION_MIN, RELATION_MAX)


## Named contributions to the relation target, for a tooltip: [{ label, value }].
func relation_factors(sim, city_id: StringName) -> Array:
	var id := String(city_id)
	var def := RegionData.city(id)
	var out: Array = []
	if def.is_empty():
		return out
	var cfg := RegionData.settings("relation")
	out.append({"label": "Old dealings", "value": float(def.get("relation", 0.0))})
	if String(def.get("deity", "")) == String(sim.deity_id):
		out.append({"label": "Shared patron: %s" % String(def.get("deity_name", "")), "value": float(cfg.get("kinship_bonus", 0.0))})
	var memory := float(trust.get(id, 0.0))
	if memory != 0.0:
		out.append({"label": "Oaths kept" if memory > 0.0 else "Oaths broken", "value": memory})
	var story := 0.0
	var water := 0.0
	for reaction: Dictionary in RegionData.reactions():
		if not reactions.has(String(reaction["id"])) or not RegionData.select_cities(reaction.get("cities", [])).has(id):
			continue
		var value := float(reaction.get("standing", 0.0)) * _reaction_scale(reaction, id)
		if reaction.has("scale"):
			water += value
		else:
			story += value
	if water != 0.0:
		out.append({"label": "Water politics", "value": water})
	if story != 0.0:
		out.append({"label": "What has passed between you", "value": story})
	var sealed := Contracts.standing(self, sim, id)
	if sealed != 0.0:
		out.append({"label": "Clay Contracts", "value": sealed})
	if Contracts.in_disfavor(self, sim):
		out.append({"label": "Utu's Disfavor", "value": float(RegionData.contracts().get("disfavor", {}).get("standing", 0.0))})
	var respect := _respect(sim, id)
	if respect != 0.0:
		out.append({"label": "Respect for your spears", "value": respect})
	return out


## Moves a relation at once (gifts, insults, story effects). `city_id` may also be a group:
## &"all", &"upstream" or &"downstream".
func change_relation(sim, city_id: StringName, delta: float) -> void:
	if delta == 0.0:
		return
	for id: String in RegionData.select_cities(String(city_id)):
		_set_relation(sim, id, float(relations.get(id, 0.0)) + delta, true)


## Adds to a city's remembered trust (clamped; it shifts the relation target for good).
func add_trust(city_id: String, delta: float) -> void:
	if delta == 0.0 or RegionData.city(city_id).is_empty():
		return
	var cfg := RegionData.settings("relation")
	trust[city_id] = snappedf(clampf(float(trust.get(city_id, 0.0)) + delta, float(cfg.get("trust_min", -40.0)), float(cfg.get("trust_max", 40.0))), VALUE_STEP)


## True while a contract forbids this city to raid the player.
func is_protected(city_id: StringName) -> bool:
	return Contracts.protects(self, String(city_id))


## Raids the star-readers have announced: [{ city, name, days_until, due_day, terrain }].
func foretold_raids(sim) -> Array:
	return Raids.foretold(self, sim)


# --- Clay Contracts ------------------------------------------------------------------------

## Contract kind definitions: [{ id, name, description, ... }] (data "contracts.kinds").
## Kinds: &"water_sharing", &"non_aggression", &"trade_charter", &"tribute" (the player
## pays) and &"tribute_demand" (the city pays).
func contract_kinds() -> Array:
	return RegionData.contract_kinds()


## What a contract would cost and do today: { name, description, hint, gift: { res: n },
## duration_days, modifiers, min_relation, standing, no_raids, requires_tech, every_days,
## pay: { res: n }, receive: { res: n } }.
func contract_terms(sim, city_id: StringName, kind: StringName) -> Dictionary:
	return Contracts.terms(sim, String(city_id), String(kind))


## Contracts in force: [{ city, kind, name, day_signed, day_ends (-1 = perpetual),
## source: "player" | "story", next_payment_day, days_left (-1 = perpetual; needs `sim`) }].
func active_contracts(sim = null) -> Array:
	var out: Array = []
	for rec: Dictionary in contracts.values():
		var entry := rec.duplicate()
		entry["name"] = String(RegionData.contract_kind(String(rec["kind"])).get("name", rec["kind"]))
		if sim != null:
			entry["days_left"] = -1 if int(rec["day_ends"]) < 0 else maxi(0, int(rec["day_ends"]) - int(sim.day))
		out.append(entry)
	return out


func has_contract(city_id: StringName, kind: StringName) -> bool:
	return contracts.has(Contracts.key(String(city_id), String(kind)))


## { "ok": bool, "reason": String }
func can_propose(sim, city_id: StringName, kind: StringName) -> Dictionary:
	return Contracts.can_propose(self, sim, String(city_id), String(kind))


## Seals the contract (paying its gift) when can_propose() allows it.
func propose_contract(sim, city_id: StringName, kind: StringName) -> bool:
	return Contracts.propose(self, sim, String(city_id), String(kind))


## Tears up a contract before its term: Utu's Disfavor (a timed -20% on trade returns), a
## relation crash with that city and a smaller one with all the others.
func break_contract(sim, city_id: StringName, kind: StringName) -> bool:
	return Contracts.break_contract(self, sim, String(city_id), String(kind))


## { "ok": bool, "reason": String }: contracts can be renewed in their last months.
func can_renew(sim, city_id: StringName, kind: StringName) -> Dictionary:
	return Contracts.can_renew(self, sim, String(city_id), String(kind))


func renew_contract(sim, city_id: StringName, kind: StringName) -> bool:
	return Contracts.renew(self, sim, String(city_id), String(kind))


## Seals a contract by story fiat: no checks, no gift (the "contract" effect, reactions).
## days > 0: that term; 0: the kind's usual term; < 0: perpetual. `free` accords carry no
## modifier (their cost is already part of the story that granted them).
func grant_contract(sim, city_id: StringName, kind: StringName, days: int = 0, free: bool = false) -> bool:
	if not Contracts.create(self, sim, String(city_id), String(kind), days, "story", free):
		return false
	var def := RegionData.city(String(city_id))
	sim.add_chronicle(CHRONICLE_KIND, "A %s was sealed in clay with %s of %s." % [
		String(RegionData.contract_kind(String(kind)).get("name", kind)), String(def.get("ensi", "the Ensi")), String(def.get("name", city_id))])
	return true


## Days until Utu's Disfavor lifts (0 when the city is in good standing).
func disfavor_days_left(sim) -> int:
	return maxi(0, disfavor_until - int(sim.day))


# --- Voyages and expeditions ---------------------------------------------------------------

## Places expeditions can go: [{ id, name, title, kind: "trade" | "cedar" | "offering" | "envoy",
##   route: "water" | "land" | "envoy", river_side: "upstream" | "downstream" | "",
##   city (envoys / offerings), map_pos: [x, y],
##   path: [[x, y], ...], description, days, cargo: { res: { yield, min, max } }, provisions,
##   returns: resource id, escort_units: [unit id], available: bool, unavailable_reason: String,
##   notes: [String] }]
func all_destinations(sim) -> Array:
	var out: Array = []
	for def: Dictionary in RegionData.destinations():
		out.append(_destination_view(sim, def))
	return out


func destination(sim, destination_id: StringName) -> Dictionary:
	var def := RegionData.destination(String(destination_id))
	return {} if def.is_empty() else _destination_view(sim, def)


## { "ok": bool, "reason": String }. options: { "cargo": { resource: amount }, "escort": { unit id: count } }
func can_send_expedition(sim, destination_id: StringName, options: Dictionary = {}) -> Dictionary:
	return Expeditions.check(self, sim, String(destination_id), options)


## can_send_expedition() plus what the order costs and is likely to bring: { ok, reason,
## days, cost, returns, expected, expected_label, escort_power, risk, hazards, boss_chance, notes }.
func expedition_preview(sim, destination_id: StringName, options: Dictionary = {}) -> Dictionary:
	return Expeditions.preview(self, sim, String(destination_id), options)


## Dispatches a voyage or expedition. Returns its id, or 0 on failure.
func send_expedition(sim, destination_id: StringName, options: Dictionary = {}) -> int:
	return Expeditions.send(self, sim, String(destination_id), options)


## [{ id, destination, name, kind, route, day_departed, day_due, cargo, escort,
##    progress: 0..1, returning: bool, days_left, map_pos: [x, y], river_side }]
func active_expeditions(sim) -> Array:
	var out: Array = []
	for record: Dictionary in expeditions:
		out.append(Expeditions.public(record, int(sim.day)))
	return out


## Expeditions away and allowed per route: { "water": { used, max }, "land": ..., "envoy": ... }.
func expedition_slots(sim) -> Dictionary:
	return Expeditions.slots(self, sim)


## The last homecoming reports, oldest first (same shape as expedition_returned).
func recent_reports() -> Array:
	return _whole_numbers(reports)


## Progress toward the next Me tablet from the Ekur: { offered, next_threshold (-1 when all
## are earned), tablets_granted, tablets_total }.
func ekur_standing() -> Dictionary:
	var thresholds: Array = RegionData.destination("nippur_ekur").get("offering", {}).get("tablet_thresholds", [])
	return {
		"offered": offerings, "tablets_granted": tablets_granted, "tablets_total": thresholds.size(),
		"next_threshold": float(thresholds[tablets_granted]) if tablets_granted < thresholds.size() else -1.0,
	}


# --- Story reactions -----------------------------------------------------------------------

func _update_reactions(sim) -> void:
	for def: Dictionary in RegionData.reactions():
		var id := String(def["id"])
		var holds := _reaction_holds(sim, def)
		if holds == reactions.has(id):
			continue
		if holds:
			reactions[id] = true
			_reaction_began(sim, def)
		else:
			reactions.erase(id)
			for city_id: String in RegionData.select_cities(def.get("cities", [])):
				change_relation(sim, StringName(city_id), float(def.get("shock_end", 0.0)) * _reaction_scale(def, city_id))


func _reaction_holds(sim, def: Dictionary) -> bool:
	if def.has("when") and not Conditions.holds(sim, def["when"]):
		return false
	if def.has("when_any"):
		for block: Dictionary in def["when_any"]:
			if Conditions.holds(sim, block):
				return true
		return false
	return def.has("when")


func _reaction_began(sim, def: Dictionary) -> void:
	var broke_oath := ""
	for city_id: String in RegionData.select_cities(def.get("cities", [])):
		var scale := _reaction_scale(def, city_id)
		var value := float(relations.get(city_id, 0.0)) + float(def.get("shock", 0.0)) * scale
		if def.has("at_most"):
			value = minf(value, float(def["at_most"]))
		if def.has("at_least"):
			value = maxf(value, float(def["at_least"]))
		_set_relation(sim, city_id, value, true)
		for kind: Variant in def.get("breaks", []):
			if scale > 0.0 and has_contract(StringName(city_id), StringName(kind)):
				Contracts.break_contract(self, sim, city_id, String(kind))
				broke_oath = city_id
	for grant: Dictionary in def.get("contracts", []):
		for city_id: String in RegionData.select_cities(grant.get("cities", [])):
			grant_contract(sim, StringName(city_id), StringName(grant.get("kind", "")), int(grant.get("days", Contracts.PERPETUAL)), bool(grant.get("free", false)))
	if def.has("notice") and broke_oath == "":
		sim.notice.emit(Conditions.notice_kind(def.get("notice_kind", "info")), String(def["notice"]))
	if def.has("chronicle"):
		sim.add_chronicle(CHRONICLE_KIND, String(def["chronicle"]))


func _reaction_scale(def: Dictionary, city_id: String) -> float:
	return RegionData.temperament(city_id, String(def["scale"])) if def.has("scale") else 1.0


# --- Relations -----------------------------------------------------------------------------

func _drift(sim) -> void:
	var cfg := RegionData.settings("relation")
	var up := float(cfg.get("drift_up_per_day", 0.03))
	var down := float(cfg.get("drift_down_per_day", 0.05))
	for id: String in RegionData.city_ids():
		var current := float(relations.get(id, 0.0))
		var target := relation_target(sim, StringName(id))
		if is_equal_approx(current, target):
			continue
		_set_relation(sim, id, move_toward(current, target, up if target > current else down), false)


## Positive standing a warlike city grants a player whose defence outmatches its raids.
func _respect(sim, city_id: String) -> float:
	var weight := RegionData.temperament(city_id, "respect")
	var theirs := Raids.city_strength(sim, city_id)
	if weight <= 0.0 or theirs <= 0.0:
		return 0.0
	if _strength_day != int(sim.day):
		_strength_day = int(sim.day)
		_strength = Raids.player_strength(sim)  # costly to rate: once a day is enough
	return float(RegionData.settings("relation").get("respect_max", 0.0)) * weight * clampf(_strength / theirs - 1.0, 0.0, 1.0)


## `announce`: a deliberate change (always signalled). Daily drift only signals when the
## whole-number value or the stance changes.
func _set_relation(sim, city_id: String, value: float, announce: bool) -> void:
	var before := float(relations.get(city_id, 0.0))
	var after := snappedf(clampf(value, RELATION_MIN, RELATION_MAX), VALUE_STEP)
	if before == after:
		return
	relations[city_id] = after
	var old_stance := RegionData.stance_for(before)
	var new_stance := RegionData.stance_for(after)
	if announce or old_stance != new_stance or floorf(before) != floorf(after):
		relation_changed.emit(StringName(city_id))
	if old_stance != new_stance:
		_announce_stance(sim, city_id, before, after, new_stance)


func _announce_stance(sim, city_id: String, before: float, after: float, new_stance: String) -> void:
	var def := RegionData.city(city_id)
	var name := String(def.get("name", city_id))
	var label := RegionData.stance_name(new_stance)
	match new_stance:
		"hostile":
			sim.add_chronicle(CHRONICLE_KIND, "%s of %s named your city an enemy before the assembly of %s." % [String(def.get("ensi", "The Ensi")), name, name])
			sim.notice.emit(&"warning", "%s is now Hostile." % name)
		"allied":
			sim.add_chronicle(CHRONICLE_KIND, "%s of %s swore friendship with your city before %s." % [String(def.get("ensi", "The Ensi")), name, String(def.get("deity_name", "the gods"))])
			sim.notice.emit(&"good", "%s is now Allied." % name)
		_:
			sim.notice.emit(&"good" if after > before else &"warning", "%s is now %s." % [name, label])
	stance_changed.emit(StringName(city_id), StringName(new_stance))


## Hostile upstream cities raise their weirs: a river_flow_add penalty while it lasts.
func _update_weirs(sim) -> void:
	var cfg := RegionData.settings("weir")
	var mods: Dictionary = cfg.get("modifiers", {})
	if mods.is_empty():
		return
	for def: Dictionary in RegionData.cities():
		if String(def.get("river_side", "")) != "upstream":
			continue
		var id := String(def["id"])
		var closed := stance(StringName(id)) == &"hostile" and not is_protected(StringName(id))
		if closed == weirs.has(id):
			continue
		var values := {"city": String(def.get("name", id))}
		if closed:
			weirs[id] = true
			Contracts.set_source(sim, "rival_weir_" + id, mods)
			sim.notice.emit(&"warning", String(cfg.get("notice", "{city} has raised its weirs against you.")).format(values))
		else:
			weirs.erase(id)
			Contracts.clear_source(sim, "rival_weir_" + id, mods)
			sim.notice.emit(&"good", String(cfg.get("notice_end", "{city} has lowered its weirs.")).format(values))


# --- Views ---------------------------------------------------------------------------------

func _city_view(def: Dictionary) -> Dictionary:
	var id := String(def["id"])
	var out := def.duplicate(true)
	var value := float(relations.get(id, 0.0))
	var held: Array = []
	for rec: Dictionary in contracts.values():
		if String(rec["city"]) == id:
			held.append(String(rec["kind"]))
	out["relation"] = value
	out["stance"] = RegionData.stance_for(value)
	out["stance_name"] = RegionData.stance_name(String(out["stance"]))
	out["trust"] = float(trust.get(id, 0.0))
	out["contracts"] = held
	out["raid_protected"] = Contracts.protects(self, id)
	out["holds_weir"] = weirs.has(id)
	return out


func _destination_view(sim, def: Dictionary) -> Dictionary:
	var out := def.duplicate(true)
	var reason := "The reign has ended." if sim.outcome != &"" else Expeditions.availability(self, sim, def)
	out["days"] = Expeditions.travel_days(sim, def)
	out["available"] = reason == ""
	out["unavailable_reason"] = reason
	out["notes"] = Expeditions.notes(self, sim, def)
	return out


# --- Persistence ---------------------------------------------------------------------------

## Copy of a saved report with whole numbers as ints again (JSON returns them as floats).
static func _whole_numbers(value: Variant) -> Variant:
	if value is float and value == floorf(value) and absf(value) < 1.0e9:
		return int(value)
	if value is Dictionary:
		var out := {}
		for key: Variant in value:
			out[String(key)] = _whole_numbers(value[key])
		return out
	if value is Array:
		var list: Array = []
		for item: Variant in value:
			list.append(_whole_numbers(item))
		return list
	return value


func to_dict() -> Dictionary:
	return {
		"relations": relations.duplicate(), "trust": trust.duplicate(),
		"contracts": contracts.duplicate(true), "reactions": reactions.duplicate(),
		"raids": raids.duplicate(true), "weirs": weirs.duplicate(),
		"expeditions": expeditions.duplicate(true), "next_expedition_id": next_expedition_id,
		"reports": _whole_numbers(reports),
		"disfavor_until": disfavor_until, "offerings": offerings, "tablets_granted": tablets_granted,
		"last_gift_day": last_gift_day.duplicate(),
	}


func from_dict(data: Dictionary) -> void:
	relations.clear()
	trust.clear()
	for def: Dictionary in RegionData.cities():
		relations[String(def["id"])] = float(def.get("relation", 0.0))
		trust[String(def["id"])] = 0.0
	var saved_relations: Dictionary = data.get("relations", {})
	for id: Variant in saved_relations:
		relations[String(id)] = snappedf(float(saved_relations[id]), VALUE_STEP)
	var saved_trust: Dictionary = data.get("trust", {})
	for id: Variant in saved_trust:
		trust[String(id)] = snappedf(float(saved_trust[id]), VALUE_STEP)
	contracts.clear()
	var saved_contracts: Dictionary = data.get("contracts", {})
	for contract_key: Variant in saved_contracts:
		var rec: Dictionary = saved_contracts[contract_key]
		contracts[String(contract_key)] = {
			"city": String(rec.get("city", "")), "kind": String(rec.get("kind", "")),
			"day_signed": int(rec.get("day_signed", 0)), "day_ends": int(rec.get("day_ends", -1)),
			"source": String(rec.get("source", "player")), "free": bool(rec.get("free", false)),
			"next_payment_day": int(rec.get("next_payment_day", -1)), "unpaid_since": int(rec.get("unpaid_since", -1)),
			"notified": bool(rec.get("notified", false)),
		}
	reactions.clear()
	for id: Variant in data.get("reactions", {}):
		reactions[String(id)] = true
	raids.clear()
	var saved_raids: Dictionary = data.get("raids", {})
	for id: Variant in saved_raids:
		raids[String(id)] = {"due_day": int(saved_raids[id].get("due_day", 0)), "warned": bool(saved_raids[id].get("warned", false))}
	weirs.clear()
	for id: Variant in data.get("weirs", {}):
		weirs[String(id)] = true
	expeditions.clear()
	for saved: Dictionary in data.get("expeditions", []):
		var cargo := {}
		var saved_cargo: Dictionary = saved.get("cargo", {})
		for id: Variant in saved_cargo:
			cargo[String(id)] = float(saved_cargo[id])
		var escort := {}
		var saved_escort: Dictionary = saved.get("escort", {})
		for id: Variant in saved_escort:
			escort[String(id)] = int(saved_escort[id])
		expeditions.append({
			"id": int(saved.get("id", 0)), "destination": String(saved.get("destination", "")),
			"name": String(saved.get("name", "")), "kind": String(saved.get("kind", "")),
			"route": String(saved.get("route", "")),
			"day_departed": int(saved.get("day_departed", 0)), "day_due": int(saved.get("day_due", 0)),
			"cargo": cargo, "escort": escort,
		})
	next_expedition_id = int(data.get("next_expedition_id", 1))
	reports.clear()
	for saved: Dictionary in data.get("reports", []):
		reports.append(_whole_numbers(saved))
	disfavor_until = int(data.get("disfavor_until", -1))
	offerings = snappedf(float(data.get("offerings", 0.0)), VALUE_STEP)
	tablets_granted = int(data.get("tablets_granted", 0))
	last_gift_day.clear()
	var saved_gifts: Dictionary = data.get("last_gift_day", {})
	for id: Variant in saved_gifts:
		last_gift_day[String(id)] = int(saved_gifts[id])
