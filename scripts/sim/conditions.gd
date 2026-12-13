extends RefCounted
## Shared vocabulary of the data-authored story content (petitions, decrees, techs, events,
## deities): `conditions` blocks evaluated against the sim, and `effects` blocks applied to it.
## Everything here goes through the stable surface of GameSim, so content never needs code.
##
## Conditions (all keys optional, all must hold):
##   min_year, max_year, acts: [2, 3], deity: ["enki"],
##   flags_all / flags_any / flags_none: ["flag", ...]          (truthy story flags)
##   min_counters / max_counters: { "me_tablets": 5 }            (numeric story flags)
##   min_resources / max_resources: { "barley": 60 },
##   min_population, max_population, min_devotion, max_devotion, min_unrest, max_unrest,
##   has_building: "quay" | { "type", "min_level", "min_count", "min_elevation", "dry" } | [ ... ],
##   techs_all / techs_none: ["temple_medicine"],
##   decrees_all / decrees_none: ["labor_mandate:corvee_shift_law"],
##   events_active / events_inactive / events_done: ["gu_edin_drought"],
##   min_relation / max_relation: { "ur": -40 }                  (rival city relations, region.gd)
##   contracts_all / contracts_none: ["kish:non_aggression"]     (Clay Contracts in force)
##
## Effects: everything `sim.apply_effects()` understands (resources, devotion, unrest,
## population, flags, modifiers) plus the extensions handled here:
##   me_tablets: n, counters: { name: delta }, clear_flags: [..], grant_tech: id | [ids],
##   start_event: id, end_event: id, refresh_hydrology: true,
##   raid: { ... } (see story_raid.gd; fought by military.defend_raid(), so a spec may also
##          carry id, terrain: "plain" | "marsh" | "river", mix: { unit id: share },
##          units: { unit id: count } and modifiers for the attacking host),
##   relations: { "ur": -15, "downstream": 5 }   (city id, or "all" / "upstream" / "downstream"),
##   contract: { "city": "kish", "kind": "non_aggression", "days": 1080, "free": false } | [ ... ]
##             (sealed by story fiat; days 0 = the kind's usual term, < 0 = perpetual),
##   notice: text (+ notice_kind: info | good | warning | crisis), chronicle: text

const ContentDB := preload("res://scripts/sim/content_db.gd")
const StoryRaid := preload("res://scripts/sim/story_raid.gd")

const DAYS_PER_YEAR := 360
## Counter flag holding the number of Sacred Me tablets in the city's keeping.
const ME_TABLETS := "me_tablets"

const CONDITION_KEYS: Array[String] = [
	"min_year", "max_year", "acts", "deity",
	"flags_all", "flags_any", "flags_none", "min_counters", "max_counters",
	"min_resources", "max_resources",
	"min_population", "max_population", "min_devotion", "max_devotion", "min_unrest", "max_unrest",
	"has_building", "techs_all", "techs_none", "decrees_all", "decrees_none",
	"events_active", "events_inactive", "events_done",
	"min_relation", "max_relation", "contracts_all", "contracts_none",
]
## Keys passed straight to sim.apply_effects().
const CORE_EFFECT_KEYS: Array[String] = ["resources", "devotion", "unrest", "population", "flags", "modifiers"]
## Keys handled by apply() below.
const EXTENDED_EFFECT_KEYS: Array[String] = [
	"notice", "notice_kind", "chronicle", "me_tablets", "counters", "clear_flags",
	"grant_tech", "start_event", "end_event", "raid", "refresh_hydrology",
	"relations", "contract",
]
## Keys of one entry of the "contract" effect.
const CONTRACT_EFFECT_KEYS: Array[String] = ["city", "kind", "days", "free"]
## Canonical modifier keys (CLAUDE.md, "Modifier keys").
const MODIFIER_KEYS: Array[String] = [
	"salinity_rate_mult", "drainage_salinity_mult", "barley_yield_mult", "ration_mult",
	"kiln_output_mult", "bitumen_output_mult", "bronze_output_mult", "insight_rate_mult", "silver_income_mult",
	"construction_speed_mult",
	"building_cost_mult", "canal_cost_mult", "ziggurat_cost_mult", "ark_cost_mult",
	"river_level_mult", "river_flow_add", "max_canal_elevation_add",
	"trade_yield_mult", "devotion_gain_mult", "monument_devotion_mult",
	"unrest_base_add", "devotion_base_add", "unrest_gain_mult",
	"rampart_defense_mult", "phalanx_defense_mult", "hero_power_mult", "raid_spoils_mult",
	"expedition_reward_mult", "infirmary_recovery_mult",
	"omen_years",
]
## Modifiers whose change must be followed by sim.refresh_hydrology().
const HYDROLOGY_MODIFIER_KEYS: Array[String] = ["river_level_mult", "river_flow_add", "max_canal_elevation_add"]
const RESOURCE_NAMES: Dictionary = {
	"barley": "Barley", "mudbrick": "Mudbrick", "bitumen": "Bitumen", "copper": "Copper", "tin": "Tin",
	"bronze": "Bronze", "silver": "Silver", "cedar": "Cedar", "insight": "Insight",
}
const NOTICE_KINDS: Array[String] = ["info", "good", "warning", "crisis"]


# --- Flags & counters ----------------------------------------------------------------------

## True when the story flag is set to something truthy (true, a non-empty string, a non-zero number).
static func flag(sim, name: String) -> bool:
	var value: Variant = sim.flags.get(name)
	if value == null:
		return false
	if value is bool:
		return value
	if value is String or value is StringName:
		return String(value) != ""
	if value is int or value is float:
		return value != 0
	return true


## Numeric story flag (0 when unset).
static func counter(sim, name: String) -> int:
	var value: Variant = sim.flags.get(name)
	if value is int or value is float:
		return int(value)
	return 0


## Counters are stored as floats so they survive a JSON save/load unchanged.
static func add_counter(sim, name: String, delta: int) -> int:
	var value := maxi(0, counter(sim, name) + delta)
	sim.flags[name] = float(value)
	return value


static func me_tablets(sim) -> int:
	return counter(sim, ME_TABLETS)


static func event_flag(event_id: String) -> String:
	return "event_" + event_id


static func event_done_flag(event_id: String) -> String:
	return "event_" + event_id + "_done"


static func tech_flag(tech_id: String) -> String:
	return "tech_" + tech_id


static func decree_flag(dilemma_id: String) -> String:
	return "decree_" + dilemma_id


# --- Conditions ----------------------------------------------------------------------------

static func holds(sim, conditions: Dictionary) -> bool:
	for key in conditions:
		if not _check(sim, String(key), conditions[key]):
			return false
	return true


## Player-facing reason for the first condition that fails; "" when all of them hold.
static func explain(sim, conditions: Dictionary) -> String:
	for key in conditions:
		if not _check(sim, String(key), conditions[key]):
			return _reason(sim, String(key), conditions[key])
	return ""


static func _check(sim, key: String, value: Variant) -> bool:
	match key:
		"min_year":
			return sim.year() >= int(value)
		"max_year":
			return sim.year() <= int(value)
		"acts":
			var act := int(sim.act())
			for a: Variant in _list(value):
				if int(a) == act:
					return true
			return false
		"deity":
			return _strings(value).has(String(sim.deity_id))
		"flags_all":
			for name: String in _strings(value):
				if not flag(sim, name):
					return false
			return true
		"flags_any":
			for name: String in _strings(value):
				if flag(sim, name):
					return true
			return false
		"flags_none":
			for name: String in _strings(value):
				if flag(sim, name):
					return false
			return true
		"min_counters":
			for name: Variant in value:
				if counter(sim, String(name)) < int(value[name]):
					return false
			return true
		"max_counters":
			for name: Variant in value:
				if counter(sim, String(name)) > int(value[name]):
					return false
			return true
		"min_resources":
			for id: Variant in value:
				if float(sim.resource(StringName(id))) < float(value[id]):
					return false
			return true
		"max_resources":
			for id: Variant in value:
				if float(sim.resource(StringName(id))) > float(value[id]):
					return false
			return true
		"min_population":
			return int(sim.population) >= int(value)
		"max_population":
			return int(sim.population) <= int(value)
		"min_devotion":
			return float(sim.devotion) >= float(value)
		"max_devotion":
			return float(sim.devotion) <= float(value)
		"min_unrest":
			return float(sim.unrest) >= float(value)
		"max_unrest":
			return float(sim.unrest) <= float(value)
		"has_building":
			for spec: Variant in _list(value):
				if count_buildings(sim, spec) < _min_count(spec):
					return false
			return true
		"techs_all":
			for id: String in _strings(value):
				if not flag(sim, tech_flag(id)):
					return false
			return true
		"techs_none":
			for id: String in _strings(value):
				if flag(sim, tech_flag(id)):
					return false
			return true
		"decrees_all":
			for pair: String in _strings(value):
				if not _decree_enacted(sim, pair):
					return false
			return true
		"decrees_none":
			for pair: String in _strings(value):
				if _decree_enacted(sim, pair):
					return false
			return true
		"events_active":
			for id: String in _strings(value):
				if not flag(sim, event_flag(id)):
					return false
			return true
		"events_inactive":
			for id: String in _strings(value):
				if flag(sim, event_flag(id)):
					return false
			return true
		"events_done":
			for id: String in _strings(value):
				if not flag(sim, event_done_flag(id)):
					return false
			return true
		"min_relation":
			for id: Variant in value:
				if _relation(sim, String(id)) < float(value[id]):
					return false
			return true
		"max_relation":
			for id: Variant in value:
				if _relation(sim, String(id)) > float(value[id]):
					return false
			return true
		"contracts_all":
			for pair: String in _strings(value):
				if not _contract_sealed(sim, pair):
					return false
			return true
		"contracts_none":
			for pair: String in _strings(value):
				if _contract_sealed(sim, pair):
					return false
			return true
	push_error("Conditions: unknown condition key '%s'" % key)
	return false


## "dilemma:option" (that option was carved) or just "dilemma" (any option was carved).
static func _decree_enacted(sim, pair: String) -> bool:
	var parts := pair.split(":")
	var chosen: Variant = sim.flags.get(decree_flag(parts[0]))
	if chosen == null or String(chosen) == "":
		return false
	return parts.size() < 2 or String(chosen) == parts[1]


## Relation (-100..100) with a rival city; 0.0 when there is no regional layer.
static func _relation(sim, city_id: String) -> float:
	var region: Variant = sim.get("region")
	return float(region.relation(StringName(city_id))) if region != null else 0.0


## "city:kind" (that contract is in force with that city).
static func _contract_sealed(sim, pair: String) -> bool:
	var region: Variant = sim.get("region")
	var parts := pair.split(":")
	if region == null or parts.size() < 2 or not region.has_method("has_contract"):
		return false
	return bool(region.has_contract(StringName(parts[0]), StringName(parts[1])))


## Number of finished buildings matching a has_building spec (a type id or a dictionary).
static func count_buildings(sim, spec: Variant) -> int:
	var type := ""
	var min_level := 1
	var min_elevation := -1
	var dry := false
	if spec is Dictionary:
		type = String(spec.get("type", ""))
		min_level = int(spec.get("min_level", 1))
		min_elevation = int(spec.get("min_elevation", -1))
		dry = bool(spec.get("dry", false))
	else:
		type = String(spec)
	var count := 0
	for b: Variant in sim.buildings_of_type(StringName(type)):
		if float(b.progress) < 1.0 or int(b.level) < min_level:
			continue
		var elevation := int(sim.grid.elevation_at(b.x, b.y))
		if elevation < min_elevation:
			continue
		if dry and (bool(b.flooded) or float(sim.grid.flood_level) > float(elevation)):
			continue
		count += 1
	return count


static func _min_count(spec: Variant) -> int:
	return int(spec.get("min_count", 1)) if spec is Dictionary else 1


static func _reason(sim, key: String, value: Variant) -> String:
	match key:
		"min_resources":
			for id: Variant in value:
				if float(sim.resource(StringName(id))) < float(value[id]):
					return "Needs %d %s." % [ceili(float(value[id])), resource_name(String(id))]
		"max_resources":
			for id: Variant in value:
				if float(sim.resource(StringName(id))) > float(value[id]):
					return "Only while %s is below %d." % [resource_name(String(id)), ceili(float(value[id]))]
		"min_counters":
			for name: Variant in value:
				if counter(sim, String(name)) < int(value[name]):
					if String(name) == ME_TABLETS:
						return "Needs %d Sacred Me tablets." % int(value[name])
					return "Not yet possible."
		"min_population":
			return "Needs %d citizens." % int(value)
		"min_devotion":
			return "Needs Devotion %d." % int(value)
		"max_devotion":
			return "Only while Devotion is %d or lower." % int(value)
		"min_unrest":
			return "Only while Unrest is %d or higher." % int(value)
		"max_unrest":
			return "Needs Unrest at %d or lower." % int(value)
		"min_year":
			return "Not before year %d." % int(value)
		"max_year":
			return "Too late: only until year %d." % int(value)
		"has_building":
			for spec: Variant in _list(value):
				if count_buildings(sim, spec) < _min_count(spec):
					return _building_reason(spec)
		"techs_all":
			for id: String in _strings(value):
				if not flag(sim, tech_flag(id)):
					return "Requires the teaching of %s." % tech_name(id)
		"deity":
			return "Only under another patron deity."
		"min_relation":
			for id: Variant in value:
				if _relation(sim, String(id)) < float(value[id]):
					return "Relations with %s are too poor." % String(id).capitalize()
		"max_relation":
			for id: Variant in value:
				if _relation(sim, String(id)) > float(value[id]):
					return "Only while %s is no friend of yours." % String(id).capitalize()
		"contracts_all":
			return "Requires a Clay Contract that is not in force."
		"contracts_none":
			return "Not while that Clay Contract stands."
	return "Not possible now."


static func _building_reason(spec: Variant) -> String:
	var type := String(spec.get("type", "")) if spec is Dictionary else String(spec)
	var name := String(ContentDB.building(StringName(type)).get("name", type.capitalize()))
	var text := "Requires a standing %s" % name
	if spec is Dictionary:
		if int(spec.get("min_count", 1)) > 1:
			text = "Requires %d × %s" % [int(spec["min_count"]), name]
		if int(spec.get("min_level", 1)) > 1:
			text += " of tier %d" % int(spec["min_level"])
		if spec.has("min_elevation"):
			text += " on high ground"
		if spec.get("dry", false):
			text += " above the water"
	return text + "."


static func resource_name(id: String) -> String:
	return String(RESOURCE_NAMES.get(id, id.capitalize()))


static func tech_name(tech_id: String) -> String:
	var table: Variant = ContentDB.table("techs")
	if table is Dictionary:
		for def: Dictionary in table.get("techs", []):
			if String(def.get("id", "")) == tech_id:
				return String(def.get("name", tech_id))
	return tech_id.capitalize()


# --- Effects -------------------------------------------------------------------------------

## Applies an effects block. Returns details of what happened for callers that want to tell
## the player more: { "raid": <StoryRaid result> } when a raid was fought.
static func apply(sim, effects: Dictionary, chronicle_kind: StringName = &"event") -> Dictionary:
	var result := {}
	if effects.is_empty():
		return result
	var core := {}
	for key: String in CORE_EFFECT_KEYS:
		if effects.has(key):
			core[key] = effects[key]
	if not core.is_empty():
		sim.apply_effects(core)
	if effects.has("clear_flags"):
		for name: String in _strings(effects["clear_flags"]):
			sim.flags.erase(name)
	if effects.has("counters"):
		var counters: Dictionary = effects["counters"]
		for name: Variant in counters:
			add_counter(sim, String(name), int(counters[name]))
	if effects.has("me_tablets"):
		var gained := int(effects["me_tablets"])
		var total := add_counter(sim, ME_TABLETS, gained)
		if gained > 0:
			sim.notice.emit(&"good", "A Sacred Me tablet enters your keeping (%d held)." % total)
		elif gained < 0:
			sim.notice.emit(&"warning", "A Sacred Me tablet is lost (%d held)." % total)
	if effects.has("grant_tech"):
		var techs: Variant = sim.get("techs")
		if techs != null:
			for id: String in _strings(effects["grant_tech"]):
				techs.grant(sim, StringName(id))
	if effects.has("start_event"):
		var timeline: Variant = sim.get("timeline")
		if timeline != null:
			for id: String in _strings(effects["start_event"]):
				timeline.start_event(sim, StringName(id))
	if effects.has("end_event"):
		var timeline: Variant = sim.get("timeline")
		if timeline != null:
			for id: String in _strings(effects["end_event"]):
				timeline.end_event(sim, StringName(id))
	if effects.has("raid"):
		result["raid"] = StoryRaid.resolve(sim, effects["raid"])
	if effects.has("relations") or effects.has("contract"):
		var region: Variant = sim.get("region")
		if region != null and region.has_method("change_relation"):
			var deltas: Dictionary = effects.get("relations", {})
			for id: Variant in deltas:
				region.change_relation(sim, StringName(id), float(deltas[id]))
			for spec: Variant in _list(effects.get("contract", [])):
				if spec is Dictionary:
					region.grant_contract(sim, StringName(spec.get("city", "")), StringName(spec.get("kind", "")), int(spec.get("days", 0)), bool(spec.get("free", false)))
	if effects.get("refresh_hydrology", false) or _sources_touch_hydrology(effects.get("modifiers", {})):
		sim.refresh_hydrology()
	if effects.has("notice"):
		sim.notice.emit(notice_kind(effects.get("notice_kind", "info")), String(effects["notice"]))
	if effects.has("chronicle"):
		sim.add_chronicle(chronicle_kind, String(effects["chronicle"]))
	return result


static func notice_kind(kind: Variant) -> StringName:
	var text := String(kind)
	return StringName(text) if NOTICE_KINDS.has(text) else &"info"


## True when a { key: value } modifier dictionary changes the water network.
static func touches_hydrology(modifiers: Dictionary) -> bool:
	for key: Variant in modifiers:
		if HYDROLOGY_MODIFIER_KEYS.has(String(key)):
			return true
	return false


static func _sources_touch_hydrology(sources: Dictionary) -> bool:
	for source_id: Variant in sources:
		# A removed source (null) may have carried water modifiers: refresh to be safe.
		if sources[source_id] == null or touches_hydrology(sources[source_id]):
			return true
	return false


## Combines two modifier dictionaries: `_mult` keys multiply, the others add.
static func merge_modifiers(base: Dictionary, extra: Dictionary) -> Dictionary:
	var out := base.duplicate()
	for key: Variant in extra:
		var name := String(key)
		if not out.has(name):
			out[name] = float(extra[key])
		elif name.ends_with("_mult"):
			out[name] = float(out[name]) * float(extra[key])
		else:
			out[name] = float(out[name]) + float(extra[key])
	return out


# --- Small helpers -------------------------------------------------------------------------

## Accepts a single value or an Array and always returns an Array.
static func _list(value: Variant) -> Array:
	if value is Array:
		return value
	return [value]


static func _strings(value: Variant) -> Array[String]:
	var out: Array[String] = []
	for v: Variant in _list(value):
		out.append(String(v))
	return out
