extends RefCounted
## Clay Contracts (GDD 3.6): the rules behind region.gd's proposal, renewal and breaking of
## Water-Sharing Accords, Non-Aggression Pacts, Trade Charters and Tribute, and Utu's
## Disfavor for the oath-breaker. Static functions working on the Region instance (`region`,
## untyped to avoid a cyclic preload) and the sim. Definitions: data/region.json "contracts".
##
## Contract record (region.contracts["<city>:<kind>"], plain JSON):
## { city, kind, day_signed, day_ends (-1 = perpetual), source: "player" | "story",
##   free: bool (story accords carry no modifier), next_payment_day (-1 = none),
##   unpaid_since (-1 = paid up), notified: bool (expiry notice sent) }

const Conditions := preload("res://scripts/sim/conditions.gd")
const RegionData := preload("res://scripts/sim/region_data.gd")
const Raids := preload("res://scripts/sim/rival_raids.gd")

const CHRONICLE_KIND := &"diplomacy"
const PERPETUAL := -1


static func key(city_id: String, kind_id: String) -> String:
	return city_id + ":" + kind_id


static func source_id(city_id: String, kind_id: String) -> String:
	return "contract_%s_%s" % [city_id, kind_id]


## Contract bonuses of the player's patron deity ({} for most; Utu strengthens contracts).
static func patron(sim) -> Dictionary:
	return RegionData.contracts().get("patron", {}).get(String(sim.deity_id), {})


static func in_disfavor(region, sim) -> bool:
	return int(region.disfavor_until) > int(sim.day)


# --- Terms ---------------------------------------------------------------------------------

## What a contract of this kind with this city would mean today (for the diplomacy panel):
## { city, kind, name, description, hint, gift: { res: n }, duration_days, modifiers,
##   min_relation, standing, no_raids, requires_tech, every_days, pay: { res: n },
##   receive: { res: n } }. {} when the city or kind is unknown.
static func terms(sim, city_id: String, kind_id: String) -> Dictionary:
	var kind := RegionData.contract_kind(kind_id)
	var city := RegionData.city(city_id)
	if kind.is_empty() or city.is_empty():
		return {}
	var bonus := patron(sim)
	var side: Dictionary = kind.get("sides", {}).get(String(city.get("river_side", "")), {})
	var payment: Dictionary = kind.get("payment", {})
	var pay := {}
	var receive := {}
	if payment.has("pay"):
		pay = _scaled(payment["pay"], RegionData.temperament(city_id, "greed"))
	elif payment.get("receive", false):
		receive = _scaled(city.get("tribute_goods", {}), 1.0)
	var gift := _scaled(side.get("gift", kind.get("gift", {})), float(bonus.get("gift_mult", 1.0)))
	if not pay.is_empty():
		gift = pay.duplicate()  # the first season's tribute is paid on sealing
	var standing := float(kind.get("standing", 0.0))
	if standing > 0.0:
		standing *= float(bonus.get("standing_mult", 1.0))
	var every := int(payment.get("every_days", 0))
	var hint := String(side.get("hint", kind.get("hint", ""))).format({
		"city": String(city.get("name", city_id)), "every": every,
		"payment": _amounts(pay if not pay.is_empty() else receive),
	})
	return {
		"city": city_id, "kind": kind_id, "name": String(kind.get("name", kind_id.capitalize())),
		"description": String(kind.get("description", "")), "hint": hint,
		"gift": gift, "duration_days": int(kind.get("duration_days", 1080)),
		"modifiers": side.get("modifiers", kind.get("modifiers", {})),
		"min_relation": float(kind.get("min_relation", 0.0)) + float(bonus.get("min_relation_add", 0.0)),
		"standing": standing, "no_raids": bool(kind.get("no_raids", false)),
		"requires_tech": String(kind.get("requires_tech", "")),
		"every_days": every, "pay": pay, "receive": receive,
	}


## Relation standing a city grants for the contracts it holds with the player.
static func standing(region, sim, city_id: String) -> float:
	var total := 0.0
	for rec: Dictionary in region.contracts.values():
		if String(rec["city"]) == city_id:
			total += float(terms(sim, city_id, String(rec["kind"])).get("standing", 0.0))
	return total


## True when a contract with this city forbids it to raid.
static func protects(region, city_id: String) -> bool:
	for rec: Dictionary in region.contracts.values():
		if String(rec["city"]) == city_id and RegionData.contract_kind(String(rec["kind"])).get("no_raids", false):
			return true
	return false


static func count_of_kind(region, kind_id: String) -> int:
	var count := 0
	for rec: Dictionary in region.contracts.values():
		if String(rec["kind"]) == kind_id:
			count += 1
	return count


# --- Proposing -----------------------------------------------------------------------------

static func can_propose(region, sim, city_id: String, kind_id: String) -> Dictionary:
	var kind := RegionData.contract_kind(kind_id)
	var city := RegionData.city(city_id)
	if city.is_empty():
		return _fail("No such city.")
	if kind.is_empty():
		return _fail("No such contract.")
	if sim.outcome != &"":
		return _fail("The reign has ended.")
	var city_name := String(city.get("name", city_id))
	var kind_name := String(kind.get("name", kind_id))
	if region.contracts.has(key(city_id, kind_id)):
		return _fail("A %s with %s is already sealed." % [kind_name, city_name])
	for other: Variant in kind.get("excludes", []):
		if region.contracts.has(key(city_id, String(other))):
			return _fail("Not while the %s with %s stands." % [String(RegionData.contract_kind(String(other)).get("name", other)), city_name])
	if city.get("refuses", []).has(kind_id):
		return _fail("%s neither pays nor takes tribute." % city_name if kind_id.begins_with("tribute") else "%s will not hear of it." % city_name)
	var tech := String(kind.get("requires_tech", ""))
	if tech != "" and not Conditions.flag(sim, Conditions.tech_flag(tech)):
		return _fail("Requires the teaching of %s." % Conditions.tech_name(tech))
	if in_disfavor(region, sim) and not kind.get("allowed_in_disfavor", false):
		return _fail("Utu's Disfavor: no Ensi will seal a tablet with an oath-breaker for another %d days." % (int(region.disfavor_until) - int(sim.day)))
	var side := String(city.get("river_side", ""))
	if kind.get("needs_river_side", false) and not kind.get("sides", {}).has(side):
		return _fail("%s does not drink from your reach of the river." % city_name)
	var deal := terms(sim, city_id, kind_id)
	var relation := float(region.relations.get(city_id, 0.0))
	var needed := float(deal["min_relation"])
	if relation < needed:
		if kind.has("or_strength_ratio"):
			var mine := Raids.player_strength(sim)
			var theirs := Raids.city_strength(sim, city_id) * float(kind["or_strength_ratio"])
			if theirs <= 0.0 or mine < theirs:
				return _fail("%s neither loves you enough (relation %d, needs %d) nor fears you enough (strength %d, needs %d)." % [
					city_name, int(roundf(relation)), int(ceilf(needed)), int(mine), int(ceilf(theirs))])
		else:
			return _fail("Relations with %s are too low (%d, needs %d): send an envoy with gifts first." % [
				city_name, int(roundf(relation)), int(ceilf(needed))])
	var cap := int(kind.get("max_active", 0))
	if cap > 0 and count_of_kind(region, kind_id) >= cap:
		return _fail("Only %d %ss can be kept at once." % [cap, kind_name])
	var gift: Dictionary = deal["gift"]
	if not sim.can_afford(gift):
		var label := "the first season's tribute" if not deal["pay"].is_empty() else "a sealing gift"
		return _fail("Needs %s as %s." % [_amounts(gift), label])
	return {"ok": true, "reason": ""}


static func propose(region, sim, city_id: String, kind_id: String) -> bool:
	if not can_propose(region, sim, city_id, kind_id)["ok"]:
		return false
	var deal := terms(sim, city_id, kind_id)
	sim.spend(deal["gift"])
	create(region, sim, city_id, kind_id, int(deal["duration_days"]), "player", false)
	var city := RegionData.city(city_id)
	sim.add_chronicle(CHRONICLE_KIND, "A %s was sealed in clay with %s of %s and sworn before Utu." % [
		String(deal["name"]), String(city.get("ensi", "the Ensi")), String(city.get("name", city_id))])
	sim.notice.emit(&"good", "%s sealed with %s." % [String(deal["name"]), String(city.get("name", city_id))])
	return true


## Creates the contract without any checks or cost (proposals that passed, story accords).
## days > 0: that term; 0: the kind's own duration; < 0: perpetual.
static func create(region, sim, city_id: String, kind_id: String, days: int, source: String, free: bool) -> bool:
	var kind := RegionData.contract_kind(kind_id)
	if kind.is_empty() or RegionData.city(city_id).is_empty() or region.contracts.has(key(city_id, kind_id)):
		return false
	var day := int(sim.day)
	var term := days if days != 0 else int(kind.get("duration_days", 1080))
	var payment: Dictionary = kind.get("payment", {})
	region.contracts[key(city_id, kind_id)] = {
		"city": city_id, "kind": kind_id, "day_signed": day,
		"day_ends": day + term if term > 0 else PERPETUAL,
		"source": source, "free": free,
		"next_payment_day": day + int(payment["every_days"]) if payment.has("every_days") else -1,
		"unpaid_since": -1, "notified": false,
	}
	var mods: Dictionary = terms(sim, city_id, kind_id)["modifiers"]
	if not free and not mods.is_empty():
		set_source(sim, source_id(city_id, kind_id), mods)
	region.contract_changed.emit(StringName(city_id), StringName(kind_id))
	return true


# --- Renewing ------------------------------------------------------------------------------

static func renewal_gift(sim, city_id: String, kind_id: String) -> Dictionary:
	var deal := terms(sim, city_id, kind_id)
	if deal.is_empty():
		return {}
	return _scaled(deal["gift"], float(RegionData.contracts().get("renew_gift_mult", 0.5)))


static func can_renew(region, sim, city_id: String, kind_id: String) -> Dictionary:
	var rec: Variant = region.contracts.get(key(city_id, kind_id))
	if rec == null:
		return _fail("No such contract is in force.")
	if sim.outcome != &"":
		return _fail("The reign has ended.")
	var kind := RegionData.contract_kind(kind_id)
	var city_name := RegionData.city_name(city_id)
	if int(rec["day_ends"]) < 0:
		return _fail("This accord has no term: it stands until it is broken.")
	var window := int(RegionData.contracts().get("renew_window_days", 180))
	var left := int(rec["day_ends"]) - int(sim.day)
	if left > window:
		return _fail("Too early: the tablet can be renewed in its last %d days (%d left)." % [window, left])
	if in_disfavor(region, sim) and not kind.get("allowed_in_disfavor", false):
		return _fail("Utu's Disfavor: %s will not renew with an oath-breaker." % city_name)
	var deal := terms(sim, city_id, kind_id)
	if float(region.relations.get(city_id, 0.0)) < float(deal["min_relation"]) and not kind.has("or_strength_ratio"):
		return _fail("Relations with %s have soured too far to renew." % city_name)
	var gift := renewal_gift(sim, city_id, kind_id)
	if not sim.can_afford(gift):
		return _fail("Needs %s as a renewal gift." % _amounts(gift))
	return {"ok": true, "reason": ""}


static func renew(region, sim, city_id: String, kind_id: String) -> bool:
	if not can_renew(region, sim, city_id, kind_id)["ok"]:
		return false
	var rec: Dictionary = region.contracts[key(city_id, kind_id)]
	var deal := terms(sim, city_id, kind_id)
	sim.spend(renewal_gift(sim, city_id, kind_id))
	rec["day_ends"] = int(rec["day_ends"]) + int(deal["duration_days"])
	rec["notified"] = false
	sim.notice.emit(&"good", "%s with %s renewed for another term." % [String(deal["name"]), RegionData.city_name(city_id)])
	region.contract_changed.emit(StringName(city_id), StringName(kind_id))
	return true


# --- Breaking ------------------------------------------------------------------------------

## The player tears up a contract before its term: Utu's Disfavor (unless the kind is one
## the player may release freely, such as tribute exacted from another city).
static func break_contract(region, sim, city_id: String, kind_id: String) -> bool:
	var rec: Variant = region.contracts.get(key(city_id, kind_id))
	if rec == null:
		return false
	var kind := RegionData.contract_kind(kind_id)
	var kind_name := String(kind.get("name", kind_id))
	var city_name := RegionData.city_name(city_id)
	_end(region, sim, rec)
	if kind.get("release_free", false):
		region.change_relation(sim, StringName(city_id), 5.0)
		sim.add_chronicle(CHRONICLE_KIND, "You released %s from its tribute." % city_name)
		return true
	sim.add_chronicle(CHRONICLE_KIND, "You broke the %s with %s before its term. The tablet had been sworn before Utu, and the Sun Judge turned his face from the city's scales." % [kind_name, city_name])
	apply_disfavor(region, sim, city_id)
	return true


## Utu's Disfavor: a timed trade penalty, a relation crash with the wronged city and a
## smaller one with every other city.
static func apply_disfavor(region, sim, wronged_city: String) -> void:
	var cfg: Dictionary = RegionData.contracts().get("disfavor", {})
	var bonus := patron(sim)
	var days := int(roundf(float(cfg.get("days", 720)) * float(bonus.get("disfavor_days_mult", 1.0))))
	region.disfavor_until = maxi(int(region.disfavor_until), int(sim.day) + days)
	var mods: Dictionary = cfg.get("modifiers", {})
	set_source(sim, String(cfg.get("source", "utus_disfavor")), mods)
	for id: String in RegionData.city_ids():
		var wronged := id == wronged_city
		region.add_trust(id, float(cfg.get("trust_city" if wronged else "trust_others", 0.0)))
		region.change_relation(sim, StringName(id), float(cfg.get("relation_city" if wronged else "relation_others", 0.0)))
	var devotion := float(cfg.get("devotion", 0.0)) + float(bonus.get("break_devotion", 0.0))
	if devotion != 0.0:
		sim.apply_effects({"devotion": devotion})
	var penalty := int(roundf((1.0 - float(mods.get("trade_yield_mult", 1.0))) * 100.0))
	sim.notice.emit(&"crisis", "Oath broken: %s (−%d%% trade returns for %d days)." % [
		String(cfg.get("name", "Utu's Disfavor")), penalty, int(region.disfavor_until) - int(sim.day)])
	region.disfavor_changed.emit(true)


# --- Daily upkeep --------------------------------------------------------------------------

static func on_day(region, sim) -> void:
	var day := int(sim.day)
	var cfg := RegionData.contracts()
	if int(region.disfavor_until) >= 0 and day >= int(region.disfavor_until):
		var disfavor: Dictionary = cfg.get("disfavor", {})
		region.disfavor_until = -1
		clear_source(sim, String(disfavor.get("source", "utus_disfavor")), disfavor.get("modifiers", {}))
		sim.notice.emit(&"good", "%s has lifted: the scales of the city are trusted again." % String(disfavor.get("name", "Utu's Disfavor")))
		region.disfavor_changed.emit(false)
	var repudiate_below := float(RegionData.settings("relation").get("repudiate_below", -60.0))
	for contract_key: String in region.contracts.keys():
		var rec: Variant = region.contracts.get(contract_key)
		if rec == null:
			continue  # ended earlier in this pass
		var city_id := String(rec["city"])
		var kind_id := String(rec["kind"])
		var kind := RegionData.contract_kind(kind_id)
		var kind_name := String(kind.get("name", kind_id))
		var city_name := RegionData.city_name(city_id)
		if float(region.relations.get(city_id, 0.0)) <= repudiate_below and float(kind.get("min_relation", 0.0)) > -100.0:
			_end(region, sim, rec)
			sim.add_chronicle(CHRONICLE_KIND, "%s broke its seal on the %s and sent the pieces to your gate." % [city_name, kind_name])
			sim.notice.emit(&"warning", "%s repudiates the %s." % [city_name, kind_name])
			continue
		if _settle_payment(region, sim, rec, kind):
			continue
		if int(rec["day_ends"]) < 0:
			continue
		var left := int(rec["day_ends"]) - day
		if left <= 0:
			_honour(region, sim, rec, kind)
		elif not rec["notified"] and left <= int(cfg.get("expiry_notice_days", 60)):
			rec["notified"] = true
			sim.notice.emit(&"info", "The %s with %s lapses in %d days: renew it or let it run out." % [kind_name, city_name, left])


## Periodic tribute. Returns true when the contract ended (the player defaulted).
static func _settle_payment(region, sim, rec: Dictionary, kind: Dictionary) -> bool:
	var payment: Dictionary = kind.get("payment", {})
	if payment.is_empty() or int(rec["next_payment_day"]) < 0 or int(sim.day) < int(rec["next_payment_day"]):
		return false
	var city_id := String(rec["city"])
	var city_name := RegionData.city_name(city_id)
	var deal := terms(sim, city_id, String(rec["kind"]))
	var every := int(payment.get("every_days", 90))
	if not deal["receive"].is_empty():
		sim.apply_effects({"resources": deal["receive"]})
		rec["next_payment_day"] = int(rec["next_payment_day"]) + every
		region.change_relation(sim, StringName(city_id), float(payment.get("relation", 0.0)))
		sim.notice.emit(&"good", "Tribute from %s: +%s." % [city_name, _amounts(deal["receive"]).replace(", ", ", +")])
		return false
	var cost: Dictionary = deal["pay"]
	if sim.can_afford(cost):
		sim.spend(cost)
		rec["next_payment_day"] = int(rec["next_payment_day"]) + every
		rec["unpaid_since"] = -1
		region.change_relation(sim, StringName(city_id), float(payment.get("relation", 0.0)))
		sim.notice.emit(&"info", "Tribute sent to %s: −%s." % [city_name, _amounts(cost).replace(", ", ", −")])
		return false
	var grace := int(payment.get("grace_days", 20))
	if int(rec["unpaid_since"]) < 0:
		rec["unpaid_since"] = int(sim.day)
		sim.notice.emit(&"warning", "The tribute to %s is due (%s) and the treasury cannot pay: %d days' grace." % [city_name, _amounts(cost), grace])
		return false
	if int(sim.day) - int(rec["unpaid_since"]) < grace:
		return false
	_end(region, sim, rec)
	sim.add_chronicle(CHRONICLE_KIND, "The tribute sworn to %s went unpaid. The tablet had been sworn before Utu, and the Sun Judge turned his face from the city's scales." % city_name)
	apply_disfavor(region, sim, city_id)
	return true


static func _honour(region, sim, rec: Dictionary, kind: Dictionary) -> void:
	var city_id := String(rec["city"])
	var kind_name := String(kind.get("name", String(rec["kind"])))
	var trust := float(kind.get("honoured_trust", 0.0)) * float(patron(sim).get("trust_mult", 1.0))
	_end(region, sim, rec)
	if trust <= 0.0:
		sim.notice.emit(&"info", "The %s with %s has run its term." % [kind_name, RegionData.city_name(city_id)])
		return
	region.add_trust(city_id, trust)
	var devotion := float(RegionData.contracts().get("honoured_devotion", 0.0))
	if devotion != 0.0:
		sim.apply_effects({"devotion": devotion})
	sim.add_chronicle(CHRONICLE_KIND, "The %s with %s ran its full term and was honoured to the last day." % [kind_name, RegionData.city_name(city_id)])
	sim.notice.emit(&"good", "The %s with %s was honoured to its term: %s trusts your seal." % [kind_name, RegionData.city_name(city_id), RegionData.city_name(city_id)])


static func _end(region, sim, rec: Dictionary) -> void:
	var city_id := String(rec["city"])
	var kind_id := String(rec["kind"])
	region.contracts.erase(key(city_id, kind_id))
	var mods: Dictionary = terms(sim, city_id, kind_id).get("modifiers", {})
	if not rec.get("free", false) and not mods.is_empty():
		clear_source(sim, source_id(city_id, kind_id), mods)
	region.contract_changed.emit(StringName(city_id), StringName(kind_id))


# --- Helpers -------------------------------------------------------------------------------

static func set_source(sim, id: String, mods: Dictionary) -> void:
	sim.set_modifier_source(StringName(id), mods.duplicate())
	if Conditions.touches_hydrology(mods) and sim.has_method("refresh_hydrology"):
		sim.refresh_hydrology()


static func clear_source(sim, id: String, mods: Dictionary) -> void:
	sim.remove_modifier_source(StringName(id))
	if Conditions.touches_hydrology(mods) and sim.has_method("refresh_hydrology"):
		sim.refresh_hydrology()


## { res: amount } multiplied and rounded up to whole units.
static func _scaled(amounts: Dictionary, mult: float) -> Dictionary:
	var out := {}
	for id: Variant in amounts:
		var value := ceilf(float(amounts[id]) * mult - 0.0001)
		if value > 0.0:
			out[String(id)] = value
	return out


## "12 Silver, 20 Barley"
static func _amounts(amounts: Dictionary) -> String:
	var parts: Array[String] = []
	for id: Variant in amounts:
		parts.append("%d %s" % [int(ceilf(float(amounts[id]))), Conditions.resource_name(String(id))])
	return ", ".join(parts) if not parts.is_empty() else "nothing"


static func _fail(reason: String) -> Dictionary:
	return {"ok": false, "reason": reason}
