extends "res://tests/test_case.gd"
## Validates the authored story content (deities, decrees, techs, events, petitions): files
## parse, ids are unique, every key is from the known vocabulary (typos fail here, not in
## play), references resolve, hints match effects, and the content minimums are met.

const ContentDB := preload("res://scripts/sim/content_db.gd")
const Conditions := preload("res://scripts/sim/conditions.gd")
const BasinGrid := preload("res://scripts/sim/basin_grid.gd")

const DATA_FILES: Array[String] = ["deities", "decrees", "techs", "events"]
const PETITION_FILES: Array[String] = ["act1", "act2", "act3", "act4", "deities", "chains", "seasons", "region"]
const DEITY_IDS: Array[String] = ["enki", "inanna", "enlil", "utu", "nanna", "ningirsu"]
const RESOURCE_IDS: Array[String] = ["barley", "mudbrick", "bitumen", "copper", "tin", "bronze", "silver", "cedar", "insight"]

const PETITION_KEYS: Array[String] = [
	"id", "title", "speaker", "body", "conditions", "weight", "priority", "once", "cooldown_days",
	"urgent", "timeout_days", "options",
]
const OPTION_KEYS: Array[String] = [
	"label", "hint", "requires", "requires_text", "effects", "outcome", "default", "cost_scale", "rolls",
]
const ROLL_KEYS: Array[String] = ["weight", "conditions", "effects", "outcome"]
const DEITY_KEYS: Array[String] = ["id", "name", "title", "city", "description", "bonuses", "modifiers", "start_techs", "start_effects"]
const DILEMMA_KEYS: Array[String] = ["id", "name", "description", "conditions", "options"]
const DECREE_OPTION_KEYS: Array[String] = ["id", "name", "stance", "description", "hint", "effects", "modifiers", "conditions", "chronicle"]
const TECH_KEYS: Array[String] = ["id", "name", "school", "tier", "cost", "description", "hint", "modifiers", "effects", "requires", "conditions"]
const EVENT_KEYS: Array[String] = [
	"id", "name", "description", "act", "start", "duration_days", "end_conditions", "modifiers",
	"conditional_modifiers", "effects_on_start", "effects_on_end", "notice", "notice_kind", "chronicle",
	"notice_end", "notice_end_kind", "chronicle_end", "omen", "suppresses_omens", "refresh_hydrology", "flood_curve",
]
const EVENT_START_KEYS: Array[String] = ["day", "year", "day_of_year", "conditions", "expire_year", "manual"]
const RAID_KEYS: Array[String] = [
	"name", "strength", "strength_flags", "defense", "defense_flags", "rampart_types", "gate_types", "bronze_spent",
	"victory", "loss", "flag_won", "flag_lost", "chronicle_won", "chronicle_lost", "notice_won", "notice_lost",
	"id", "terrain", "mix", "units", "modifiers",
]
const REQUIRED_EVENTS: Array[String] = [
	"receding_silt", "first_dilmun_sail", "envoy_of_nippur", "boat_of_heaven", "gu_edin_drought", "cedar_expedition",
	"white_harvest", "anzu_storm", "elamite_incursion", "enki_whisper", "great_deluge", "seven_day_deluge",
]

# Collected by _collect(): every block of each kind with a label saying where it came from.
var _effects: Array = []      # [label, effects Dictionary]
var _conditions: Array = []   # [label, conditions Dictionary]
var _modifiers: Array = []    # [label, { key: value }]
var _petitions: Array = []    # [file, petition Dictionary]


func before_each() -> void:
	ContentDB.clear_cache()
	_effects.clear()
	_conditions.clear()
	_modifiers.clear()
	_petitions.clear()
	_collect()


# --- Collection ----------------------------------------------------------------------------

func _table(name: String) -> Variant:
	return ContentDB.table(name)


func _add_effects(label: String, effects: Variant) -> void:
	if not effects is Dictionary:
		return
	_effects.append([label, effects])
	var sources: Dictionary = effects.get("modifiers", {})
	for source_id: String in sources:
		if sources[source_id] != null:
			_modifiers.append(["%s source %s" % [label, source_id], sources[source_id]])


func _add_conditions(label: String, conditions: Variant) -> void:
	if conditions is Dictionary:
		_conditions.append([label, conditions])


func _collect() -> void:
	for file: String in PETITION_FILES:
		var list: Variant = _table("petitions/" + file)
		if not list is Array:
			continue
		for p: Dictionary in list:
			_petitions.append([file, p])
			var id := "petition " + String(p.get("id", "?"))
			_add_conditions(id, p.get("conditions", {}))
			for opt: Dictionary in p.get("options", []):
				_add_conditions(id + " requires", opt.get("requires", {}))
				_add_effects(id, opt.get("effects", {}))
				for roll: Dictionary in opt.get("rolls", []):
					_add_conditions(id + " roll", roll.get("conditions", {}))
					_add_effects(id + " roll", roll.get("effects", {}))
	var director: Variant = _table("petitions/director")
	if director is Dictionary:
		_add_effects("timeout penalty", director.get("timeout_penalty", {}).get("effects", {}))
	var deities: Variant = _table("deities")
	if deities is Array:
		for d: Dictionary in deities:
			_modifiers.append(["deity " + String(d.get("id", "?")), d.get("modifiers", {})])
			_add_effects("deity " + String(d.get("id", "?")), d.get("start_effects", {}))
	var decrees: Variant = _table("decrees")
	if decrees is Dictionary:
		for dilemma: Dictionary in decrees.get("dilemmas", []):
			var id := "decree " + String(dilemma.get("id", "?"))
			_add_conditions(id, dilemma.get("conditions", {}))
			for opt: Dictionary in dilemma.get("options", []):
				_add_conditions(id + " option", opt.get("conditions", {}))
				_add_effects(id + ":" + String(opt.get("id", "?")), opt.get("effects", {}))
				_modifiers.append([id + ":" + String(opt.get("id", "?")), opt.get("modifiers", {})])
	var techs: Variant = _table("techs")
	if techs is Dictionary:
		for t: Dictionary in techs.get("techs", []):
			var id := "tech " + String(t.get("id", "?"))
			_add_conditions(id, t.get("conditions", {}))
			_add_effects(id, t.get("effects", {}))
			_modifiers.append([id, t.get("modifiers", {})])
	var events: Variant = _table("events")
	if events is Dictionary:
		for e: Dictionary in events.get("events", []):
			var id := "event " + String(e.get("id", "?"))
			_add_conditions(id + " start", e.get("start", {}).get("conditions", {}))
			_add_conditions(id + " end", e.get("end_conditions", {}))
			_add_effects(id + " start", e.get("effects_on_start", {}))
			_add_effects(id + " end", e.get("effects_on_end", {}))
			_modifiers.append([id, e.get("modifiers", {})])
			for block: Dictionary in e.get("conditional_modifiers", []):
				_add_conditions(id + " conditional", block.get("conditions", {}))
				_modifiers.append([id + " conditional", block.get("modifiers", {})])
		for ending: Dictionary in events.get("endings", []):
			_add_conditions("ending " + String(ending.get("outcome", "?")), ending.get("conditions", {}))
		for epithet: Dictionary in events.get("epithets", []):
			_add_conditions("epithet " + String(epithet.get("text", "?")), epithet.get("conditions", {}))


func _ids(list: Array) -> Array[String]:
	var out: Array[String] = []
	for entry: Dictionary in list:
		out.append(String(entry.get("id", "")))
	return out


func _tech_ids() -> Array[String]:
	return _ids(_table("techs")["techs"])


func _event_ids() -> Array[String]:
	return _ids(_table("events")["events"])


func _decree_pairs() -> Array[String]:
	var out: Array[String] = []
	for dilemma: Dictionary in _table("decrees")["dilemmas"]:
		out.append(String(dilemma["id"]))
		for opt: Dictionary in dilemma["options"]:
			out.append("%s:%s" % [dilemma["id"], opt["id"]])
	return out


func _petition(id: String) -> Dictionary:
	for entry: Array in _petitions:
		if String(entry[1].get("id", "")) == id:
			return entry[1]
	return {}


func _check_keys(label: String, dict: Dictionary, allowed: Array) -> void:
	for key: String in dict:
		check(allowed.has(key), "%s: unknown key '%s'" % [label, key])


func _strings(value: Variant) -> Array:
	return value if value is Array else [value]


## Flags some effect (or a system) can set to a truthy value.
func _flags_set() -> Dictionary:
	# ark_launched is set by the Great Barge's launch action (scripts/sim/ark.gd).
	var out := {Conditions.ME_TABLETS: true, "ark_launched": true}
	for entry: Array in _effects:
		var effects: Dictionary = entry[1]
		var flags: Dictionary = effects.get("flags", {})
		for flag: String in flags:
			if flags[flag] is bool and not flags[flag]:
				continue
			out[flag] = true
		for counter: String in effects.get("counters", {}):
			out[counter] = true
		if effects.has("raid"):
			for key: String in ["flag_won", "flag_lost"]:
				if effects["raid"].has(key):
					out[String(effects["raid"][key])] = true
	for id: String in _tech_ids():
		out[Conditions.tech_flag(id)] = true
	for id: String in _event_ids():
		out[Conditions.event_flag(id)] = true
		out[Conditions.event_done_flag(id)] = true
	for dilemma: Dictionary in _table("decrees")["dilemmas"]:
		out[Conditions.decree_flag(String(dilemma["id"]))] = true
	return out


## Flags some condition or raid formula reads: flag -> label of one reader.
func _flags_read() -> Dictionary:
	var out := {}
	for entry: Array in _conditions:
		var cond: Dictionary = entry[1]
		for key: String in ["flags_all", "flags_any", "flags_none"]:
			for flag: String in _strings(cond.get(key, [])):
				out[flag] = entry[0]
		for key: String in ["min_counters", "max_counters"]:
			for flag: String in cond.get(key, {}):
				out[flag] = entry[0]
	for entry: Array in _effects:
		if entry[1].has("raid"):
			for key: String in ["defense_flags", "strength_flags"]:
				for flag: String in entry[1]["raid"].get(key, {}):
					out[flag] = entry[0] + " raid"
	return out


# --- Files and ids -------------------------------------------------------------------------

func test_every_json_file_parses() -> void:
	var paths: Array[String] = []
	for name: String in DATA_FILES:
		paths.append("res://data/%s.json" % name)
	for file: String in DirAccess.get_files_at("res://data/petitions"):
		if file.ends_with(".json"):
			paths.append("res://data/petitions/" + file)
	check(paths.size() >= DATA_FILES.size() + PETITION_FILES.size() + 1, "all content files present")
	for path: String in paths:
		check(FileAccess.file_exists(path), path + " exists")
		var json := JSON.new()
		var err := json.parse(FileAccess.get_file_as_string(path))
		check_eq(err, OK, "%s line %d: %s" % [path, json.get_error_line(), json.get_error_message()])
	for file: String in PETITION_FILES:
		check(_table("petitions/" + file) is Array, "petitions/%s.json is a list of petitions" % file)
	for file: String in DirAccess.get_files_at("res://data/petitions"):
		var base := file.trim_suffix(".json")
		check(file.ends_with(".json") and (base == "director" or PETITION_FILES.has(base)), "petitions/%s is covered by this test" % file)
	check(_table("petitions/director") is Dictionary)
	check(_table("deities") is Array)
	check(_table("decrees") is Dictionary and _table("techs") is Dictionary and _table("events") is Dictionary)
	check_eq(ContentDB.table_dir("petitions").size(), _petitions.size(), "table_dir sees exactly the petition lists")


func test_ids_are_unique() -> void:
	var groups := {
		"petition": [], "deity": _ids(_table("deities")), "tech": _tech_ids(), "event": _event_ids(),
		"dilemma": _ids(_table("decrees")["dilemmas"]), "school": _ids(_table("techs")["schools"]),
	}
	for entry: Array in _petitions:
		groups["petition"].append(String(entry[1].get("id", "")))
	for kind: String in groups:
		var seen := {}
		for id: String in groups[kind]:
			check(id != "", "%s without id" % kind)
			check(id == id.to_snake_case(), "%s id '%s' is snake_case" % [kind, id])
			check(not seen.has(id), "duplicate %s id '%s'" % [kind, id])
			seen[id] = true
	for dilemma: Dictionary in _table("decrees")["dilemmas"]:
		var seen := {}
		for opt: Dictionary in dilemma["options"]:
			check(not seen.has(opt["id"]), "duplicate option id %s in %s" % [opt["id"], dilemma["id"]])
			seen[opt["id"]] = true


# --- Vocabulary ----------------------------------------------------------------------------

func test_condition_keys_and_references() -> void:
	var techs := _tech_ids()
	var events := _event_ids()
	var decrees := _decree_pairs()
	var buildings := ContentDB.buildings()
	check(_conditions.size() > 100, "conditions collected")
	for entry: Array in _conditions:
		var label: String = entry[0]
		var cond: Dictionary = entry[1]
		_check_keys(label + " conditions", cond, Conditions.CONDITION_KEYS)
		for id: String in _strings(cond.get("deity", [])):
			check(DEITY_IDS.has(id), "%s: unknown deity %s" % [label, id])
		for act: Variant in _strings(cond.get("acts", [])):
			check(int(act) >= 1 and int(act) <= 4, "%s: act out of range" % label)
		for key: String in ["techs_all", "techs_none"]:
			for id: String in _strings(cond.get(key, [])):
				check(techs.has(id), "%s: unknown tech %s" % [label, id])
		for key: String in ["decrees_all", "decrees_none"]:
			for pair: String in _strings(cond.get(key, [])):
				check(decrees.has(pair), "%s: unknown decree %s" % [label, pair])
		for key: String in ["events_active", "events_inactive", "events_done"]:
			for id: String in _strings(cond.get(key, [])):
				check(events.has(id), "%s: unknown event %s" % [label, id])
		for key: String in ["min_resources", "max_resources"]:
			for id: String in cond.get(key, {}):
				check(RESOURCE_IDS.has(id), "%s: unknown resource %s" % [label, id])
				check(float(cond[key][id]) > 0.0, "%s: %s amount must be positive" % [label, key])
		for spec: Variant in _strings(cond.get("has_building", [])):
			var type := String(spec.get("type", "")) if spec is Dictionary else String(spec)
			check(buildings.has(type), "%s: unknown building %s" % [label, type])
			if spec is Dictionary:
				_check_keys(label + " has_building", spec, ["type", "min_level", "min_count", "min_elevation", "dry"])


func test_effect_keys_and_references() -> void:
	var allowed: Array = Conditions.CORE_EFFECT_KEYS + Conditions.EXTENDED_EFFECT_KEYS
	var techs := _tech_ids()
	var events := _event_ids()
	check(_effects.size() > 150, "effects collected")
	for entry: Array in _effects:
		var label: String = entry[0]
		var effects: Dictionary = entry[1]
		_check_keys(label + " effects", effects, allowed)
		for id: String in effects.get("resources", {}):
			check(RESOURCE_IDS.has(id), "%s: unknown resource %s" % [label, id])
			check(float(effects["resources"][id]) != 0.0, "%s: zero %s delta" % [label, id])
		for key: String in ["devotion", "unrest", "population", "me_tablets"]:
			if effects.has(key):
				check(effects[key] is float or effects[key] is int, "%s: %s must be a number" % [label, key])
				check(absf(float(effects[key])) <= 30.0, "%s: %s delta is implausibly large" % [label, key])
		for flag: String in effects.get("flags", {}):
			check(flag == flag.to_snake_case(), "%s: flag '%s' is snake_case" % [label, flag])
		for source_id: String in effects.get("modifiers", {}):
			check(source_id.begins_with("story_"), "%s: modifier source '%s' should be named story_*" % [label, source_id])
		for id: String in _strings(effects.get("grant_tech", [])):
			check(techs.has(id), "%s: unknown tech %s" % [label, id])
		for key: String in ["start_event", "end_event"]:
			for id: String in _strings(effects.get(key, [])):
				check(events.has(id), "%s: unknown event %s" % [label, id])
		if effects.has("notice_kind"):
			check(Conditions.NOTICE_KINDS.has(String(effects["notice_kind"])), "%s: notice kind" % label)
		if effects.has("raid"):
			var raid: Dictionary = effects["raid"]
			_check_keys(label + " raid", raid, RAID_KEYS)
			check(float(raid.get("strength", 0)) > 0.0, "%s: raid strength" % label)
			for id: String in raid.get("loss", {}).get("resources", {}):
				check(RESOURCE_IDS.has(id), "%s: raid loots unknown resource %s" % [label, id])
				var share := float(raid["loss"]["resources"][id])
				check(share > 0.0 and share <= 1.0, "%s: raid loss share of %s" % [label, id])
			for key: String in ["chronicle_won", "chronicle_lost"]:
				check(String(raid.get(key, "")) != "", "%s: raid needs %s" % [label, key])


func test_modifier_keys_follow_the_convention() -> void:
	check(_modifiers.size() >= 60, "modifier blocks collected")
	for entry: Array in _modifiers:
		var label: String = entry[0]
		var mods: Dictionary = entry[1]
		for key: String in mods:
			check(Conditions.MODIFIER_KEYS.has(key), "%s: '%s' is not a canonical modifier key" % [label, key])
			var value: Variant = mods[key]
			check(value is float or value is int, "%s: %s must be a number" % [label, key])
			if key.ends_with("_mult"):
				check(float(value) >= 0.05 and float(value) <= 3.0, "%s: multiplier %s = %s is out of range" % [label, key, str(value)])
				check(not is_equal_approx(float(value), 1.0), "%s: multiplier %s does nothing" % [label, key])
			else:
				check(key.ends_with("_add") or key == "omen_years", "%s: additive key %s" % [label, key])
				check(float(value) != 0.0, "%s: additive %s does nothing" % [label, key])
	for key: String in Conditions.MODIFIER_KEYS:
		check(key.ends_with("_mult") or key.ends_with("_add") or key == "omen_years", "key %s follows the naming convention" % key)


func test_required_flags_are_set_somewhere() -> void:
	var settable := _flags_set()
	var read := _flags_read()
	check(read.size() >= 25, "the story reads many flags (%d)" % read.size())
	for flag: String in read:
		check(settable.has(flag), "flag '%s' is required by %s but nothing sets it" % [flag, read[flag]])
	# The flags the brief names must exist under exactly these names.
	for flag: String in ["dilmun_contact", "cedar_route_open", "deluge_warned", "ark_launched", "spared_umma_refugees"]:
		check(settable.has(flag), "flag %s is set by the content" % flag)


# --- Petitions -----------------------------------------------------------------------------

func test_petitions_are_well_formed() -> void:
	var speakers: Dictionary = _table("petitions/director")["speakers"]
	for entry: Array in _petitions:
		var p: Dictionary = entry[1]
		var id := String(p.get("id", "?"))
		_check_keys("petition " + id, p, PETITION_KEYS)
		check(String(p.get("title", "")).length() >= 5, "%s: title" % id)
		check(String(p.get("body", "")).length() >= 200, "%s: body is a real scene" % id)
		check(speakers.has(String(p.get("speaker", ""))), "%s: speaker '%s' is defined in director.json" % [id, p.get("speaker", "")])
		check(p.get("conditions", {}) is Dictionary, "%s: conditions" % id)
		check(float(p.get("weight", 1.0)) > 0.0, "%s: weight" % id)
		if not p.get("once", true):
			check(int(p.get("cooldown_days", 0)) >= 180, "%s: repeatable petitions need a cooldown" % id)
		var options: Array = p.get("options", [])
		check(options.size() >= 2 and options.size() <= 3, "%s: 2-3 options (has %d)" % [id, options.size()])
		var free := 0
		var defaults := 0
		for opt: Dictionary in options:
			_check_keys("petition %s option" % id, opt, OPTION_KEYS)
			check(String(opt.get("label", "")).length() >= 5, "%s: option label" % id)
			check(String(opt.get("hint", "")).length() >= 5, "%s: option hint" % id)
			check(String(opt.get("outcome", "")).length() >= 20, "%s: option outcome text" % id)
			check(opt.has("effects"), "%s: option '%s' has an effects block" % [id, opt.get("label", "")])
			if opt.get("requires", {}).is_empty():
				free += 1
			if opt.get("default", false):
				defaults += 1
			if opt.has("cost_scale"):
				check(Conditions.MODIFIER_KEYS.has(String(opt["cost_scale"])), "%s: cost_scale key" % id)
				check(String(opt["hint"]).contains("{costs}"), "%s: scaled option shows {costs}" % id)
			for roll: Dictionary in opt.get("rolls", []):
				_check_keys("petition %s roll" % id, roll, ROLL_KEYS)
				check(float(roll.get("weight", 1.0)) > 0.0 and String(roll.get("outcome", "")) != "", "%s: roll" % id)
			# An option that costs resources must require them (no free rides on an empty granary),
			# unless the loss is described as something that simply happens.
			var needs: Dictionary = opt.get("requires", {}).get("min_resources", {})
			for res: String in needs:
				var delta := float(opt.get("effects", {}).get("resources", {}).get(res, 0.0))
				check(delta >= 0.0 or float(needs[res]) >= -delta, "%s: requires at least what it spends of %s" % [id, res])
		check(free >= 1, "%s: at least one option is always available" % id)
		check(defaults <= 1, "%s: at most one default option" % id)
		if p.get("urgent", false):
			check(not p.get("conditions", {}).is_empty(), "%s: urgent petitions need conditions" % id)


func _expected_tokens(effects: Dictionary, scaled: bool) -> Array[String]:
	var out: Array[String] = []
	var deltas: Dictionary = effects.get("resources", {})
	for res: String in deltas:
		var v := float(deltas[res])
		if scaled and v < 0.0:
			continue
		out.append("%s%d %s" % ["+" if v > 0.0 else "−", int(absf(v)), Conditions.resource_name(res)])
	for key: String in ["devotion", "unrest"]:
		if effects.has(key):
			var v := float(effects[key])
			out.append("%s%d %s" % ["+" if v > 0.0 else "−", int(absf(v)), key.capitalize()])
	if effects.has("population"):
		var v := int(effects["population"])
		out.append("%s%d citizen" % ["+" if v > 0 else "−", absi(v)])
	if effects.has("me_tablets"):
		var v := int(effects["me_tablets"])
		out.append("%s%d Me tablet" % ["+" if v > 0 else "−", absi(v)])
	return out


func _hint_tokens(hint: String) -> Array[String]:
	var regex := RegEx.new()
	regex.compile("([+−])(\\d+) (Barley|Mudbrick|Bitumen|Copper|Tin|Bronze|Silver|Cedar|Insight|Devotion|Unrest|citizen|Me tablet)")
	var out: Array[String] = []
	for m: RegExMatch in regex.search_all(hint):
		out.append(m.get_string())
	return out


func test_petition_hints_match_their_effects() -> void:
	var checked := 0
	for entry: Array in _petitions:
		var p: Dictionary = entry[1]
		for opt: Dictionary in p["options"]:
			var hint := String(opt.get("hint", ""))
			var expected := _expected_tokens(opt.get("effects", {}), opt.has("cost_scale"))
			for token: String in expected:
				check(hint.contains(token), "%s / %s: hint should mention '%s' (hint: %s)" % [p["id"], opt["label"], token, hint])
			for token: String in _hint_tokens(hint):
				check(expected.has(token), "%s / %s: hint promises '%s' but the effects do not" % [p["id"], opt["label"], token])
			checked += 1
	check(checked >= 100, "every option hint was checked (%d)" % checked)


func test_decree_hints_match_their_effects() -> void:
	for dilemma: Dictionary in _table("decrees")["dilemmas"]:
		for opt: Dictionary in dilemma["options"]:
			var hint := String(opt.get("hint", ""))
			var expected := _expected_tokens(opt.get("effects", {}), false)
			for token: String in expected:
				check(hint.contains(token), "%s: hint should mention '%s'" % [opt["id"], token])
			var mods: Dictionary = opt.get("modifiers", {})
			for key: String in ["unrest_base_add", "devotion_base_add"]:
				if mods.has(key):
					var v := float(mods[key])
					var token := "%s%d %s" % ["+" if v > 0.0 else "−", int(absf(v)), key.get_slice("_", 0).capitalize()]
					check(hint.contains(token), "%s: hint should mention '%s'" % [opt["id"], token])
					expected.append(token)
			for token: String in _hint_tokens(hint):
				check(expected.has(token), "%s: hint promises '%s' but nothing delivers it" % [opt["id"], token])


func test_petition_counts_meet_the_minimums() -> void:
	check(_petitions.size() >= 32, "at least 32 petitions (%d)" % _petitions.size())
	var per_file := {}
	for entry: Array in _petitions:
		per_file[entry[0]] = int(per_file.get(entry[0], 0)) + 1
	for act in range(1, 5):
		check(int(per_file.get("act%d" % act, 0)) >= 6, "at least 6 petitions in act%d.json" % act)
		# ...and every one of them can actually come up in that act.
		for entry: Array in _petitions:
			if entry[0] != "act%d" % act:
				continue
			var cond: Dictionary = entry[1].get("conditions", {})
			var in_act := false
			for a: Variant in _strings(cond.get("acts", [])):
				if int(a) == act:
					in_act = true
			for event_id: String in _strings(cond.get("events_active", [])):
				for e: Dictionary in _table("events")["events"]:
					if e["id"] == event_id and int(e.get("act", 0)) == act:
						in_act = true
			if _strings(cond.get("flags_all", [])).has("deluge_warned") and act == 4:
				in_act = true
			check(in_act, "%s belongs to act %d" % [entry[1]["id"], act])
	for deity: String in DEITY_IDS:
		var count := 0
		for entry: Array in _petitions:
			if _strings(entry[1].get("conditions", {}).get("deity", [])).has(deity):
				count += 1
		check(count >= 1, "a petition for %s" % deity)


func test_chains_link_early_choices_to_late_payoffs() -> void:
	# flag -> id of the petition whose option sets it
	var setters := {}
	for entry: Array in _petitions:
		for opt: Dictionary in entry[1]["options"]:
			var blocks: Array = [opt.get("effects", {})]
			for roll: Dictionary in opt.get("rolls", []):
				blocks.append(roll.get("effects", {}))
			for effects: Dictionary in blocks:
				for flag: String in effects.get("flags", {}):
					if not setters.has(flag) and not (effects["flags"][flag] is bool and not effects["flags"][flag]):
						setters[flag] = String(entry[1]["id"])  # the first petition that can set it
	var roots := {}
	var late_payoffs := 0
	for entry: Array in _petitions:
		var p: Dictionary = entry[1]
		var cond: Dictionary = p.get("conditions", {})
		for flag: String in _strings(cond.get("flags_all", [])) + _strings(cond.get("flags_any", [])):
			if not setters.has(flag) or setters[flag] == p["id"]:
				continue
			roots[setters[flag]] = true
			var root_file := ""
			for other: Array in _petitions:
				if other[1]["id"] == setters[flag]:
					root_file = other[0]
			var acts: Array = _strings(cond.get("acts", []))
			if (root_file == "act1" or root_file == "act2") and acts.size() == 1 and int(acts[0]) == 4:
				late_payoffs += 1
	check(roots.size() >= 4, "at least four petitions start a chain (%d)" % roots.size())
	check(late_payoffs >= 3, "early choices pay off in Act IV (%d follow-ups)" % late_payoffs)
	# The design document's own example.
	var barge := _petition("umma_refugee_barge")
	check(not barge.is_empty() and _strings(barge["conditions"]["acts"]).has(2.0), "the Umma barge arrives in Act II")
	check(barge["options"][0]["effects"]["flags"].get("spared_umma_refugees", false))
	check_eq(_petition("umma_flank_warning")["conditions"]["flags_all"], ["spared_umma_refugees"])
	check(_strings(_petition("umma_flank_warning")["conditions"]["events_active"]).has("elamite_incursion"), "they warn of the flank attack")
	check(_strings(_petition("umma_caulkers")["conditions"]["flags_all"]).has("spared_umma_refugees"), "or help seal the Ark hull")
	check(_strings(_petition("umma_caulkers")["conditions"]["acts"]).has(4.0))


func test_ark_victory_is_reachable_through_petitions() -> void:
	# Sure Me tablets (no dice, no deity needed), counting the best option of each petition once.
	var sure := 0
	var sources := 0
	for entry: Array in _petitions:
		var p: Dictionary = entry[1]
		if p.get("conditions", {}).has("deity"):
			continue
		var best := 0
		for opt: Dictionary in p["options"]:
			best = maxi(best, int(opt.get("effects", {}).get("me_tablets", 0)))
		if best > 0:
			sources += 1
			sure += best
	check(sources >= 4, "several petitions grant Me tablets (%d)" % sources)
	check(sure >= 5, "five Me tablets can be gathered without luck (%d)" % sure)
	var launch := _petition("great_barge_launch")
	check(not launch.is_empty(), "the shipwrights' petition exists")
	var cond: Dictionary = launch["conditions"]
	check(_strings(cond["flags_all"]).has("ark_unlocked"), "raised once the Ark tech is known")
	for opt: Dictionary in launch["options"]:
		check(not opt.get("effects", {}).get("flags", {}).get("ark_launched", false), "the petition does not launch the barge by itself")
	var has_barge := false
	for b: Dictionary in _table("buildings"):
		if b["id"] == "great_barge":
			has_barge = true
	check(has_barge, "the Great Barge is a building")
	var unlocked := false
	for t: Dictionary in _table("techs")["techs"]:
		if t["id"] == "ark_hull_waterproofing" and t.get("effects", {}).get("flags", {}).get("ark_unlocked", false):
			unlocked = true
	check(unlocked, "Ark Hull Waterproofing sets ark_unlocked")
	# Cedar must be obtainable while expeditions are a stopgap.
	check(not _petition("cedar_rafts").is_empty() and not _petition("cedar_rafts").get("once", true), "cedar can be bought repeatedly once the road is open")


# --- Deities, decrees, techs, events -------------------------------------------------------

func test_deities() -> void:
	var deities: Array = _table("deities")
	check_eq(_ids(deities), DEITY_IDS, "the six patron deities of the design document")
	var techs := _tech_ids()
	for d: Dictionary in deities:
		_check_keys("deity " + String(d["id"]), d, DEITY_KEYS)
		for key: String in ["name", "title", "city", "description"]:
			check(String(d.get(key, "")) != "", "%s: %s" % [d["id"], key])
		check(not d.get("modifiers", {}).is_empty(), "%s has modifiers" % d["id"])
		check(d.get("bonuses", []).size() >= 2, "%s lists its bonuses for the UI" % d["id"])
		for id: String in d.get("start_techs", []):
			check(techs.has(id), "%s: unknown start tech %s" % [d["id"], id])
	check_eq(deities[0]["start_techs"], ["shaduf_water_lifts"], "Enki starts with Shaduf Lifts")
	check_near(deities[0]["modifiers"]["salinity_rate_mult"], 0.75)


func test_decrees() -> void:
	var data: Dictionary = _table("decrees")
	var pacing: Dictionary = data["pacing"]
	check_eq(int(pacing["first_year"]), 2, "first decree from year 2")
	var cooldown: Array = pacing["cooldown_days"]
	check(int(cooldown[0]) >= 720 and int(cooldown[1]) <= 1080 and int(cooldown[0]) <= int(cooldown[1]), "one decree every 2-3 years")
	var dilemmas: Array = data["dilemmas"]
	check(dilemmas.size() >= 8, "four GDD dilemmas plus at least four more (%d)" % dilemmas.size())
	for id: String in ["labor_mandate", "water_crisis", "salinity_policy", "deluge_preparation"]:
		check(_ids(dilemmas).has(id), "GDD dilemma %s" % id)
	for dilemma: Dictionary in dilemmas:
		_check_keys("dilemma " + String(dilemma["id"]), dilemma, DILEMMA_KEYS)
		check(String(dilemma.get("name", "")) != "" and String(dilemma.get("description", "")).length() > 40, "%s: text" % dilemma["id"])
		check_eq(dilemma["options"].size(), 2, "%s: two options" % dilemma["id"])
		for opt: Dictionary in dilemma["options"]:
			_check_keys("decree option " + String(opt["id"]), opt, DECREE_OPTION_KEYS)
			for key: String in ["name", "description", "hint", "chronicle"]:
				check(String(opt.get(key, "")).length() >= 10, "%s: %s" % [opt["id"], key])
			check(opt.has("effects") and opt.has("modifiers"), "%s: effects and modifiers" % opt["id"])
			check(not opt["modifiers"].is_empty(), "%s: a decree leaves a permanent mark" % opt["id"])
			check(["harsh", "humane"].has(String(opt.get("stance", ""))), "%s: stance" % opt["id"])


func test_techs() -> void:
	var data: Dictionary = _table("techs")
	var schools := _ids(data["schools"])
	check_eq(schools.size(), 4)
	check_eq(data["techs"].size(), 16)
	var slots := {}
	var cost_by_tier := {}
	for t: Dictionary in data["techs"]:
		_check_keys("tech " + String(t["id"]), t, TECH_KEYS)
		check(schools.has(String(t["school"])), "%s: school" % t["id"])
		var tier := int(t["tier"])
		check(tier >= 1 and tier <= 4, "%s: tier" % t["id"])
		var slot := "%s/%d" % [t["school"], tier]
		check(not slots.has(slot), "one tech per school and tier (%s)" % slot)
		slots[slot] = true
		check(float(t["cost"]) > 0.0, "%s: cost" % t["id"])
		cost_by_tier[tier] = maxf(float(cost_by_tier.get(tier, 0.0)), float(t["cost"]))
		check(String(t.get("description", "")).length() > 40 and String(t.get("hint", "")) != "", "%s: text" % t["id"])
		check(not t.get("modifiers", {}).is_empty() or not t.get("effects", {}).is_empty(), "%s does something" % t["id"])
	check_eq(slots.size(), 16, "4 schools x 4 tiers")
	for tier in range(2, 5):
		check(cost_by_tier[tier] > cost_by_tier[tier - 1], "insight cost rises with tier %d" % tier)


func test_events() -> void:
	var data: Dictionary = _table("events")
	var ids := _event_ids()
	for id: String in REQUIRED_EVENTS:
		check(ids.has(id), "event %s" % id)
	check_eq(data["acts"].size(), 4, "four acts")
	for act: Dictionary in data["acts"]:
		for key: String in ["name", "description", "chronicle", "notice"]:
			check(String(act.get(key, "")) != "", "act %s: %s" % [str(act.get("act")), key])
	var act_years := {1: [1, 8], 2: [9, 20], 3: [21, 32], 4: [33, 40]}
	for e: Dictionary in data["events"]:
		var id := String(e["id"])
		_check_keys("event " + id, e, EVENT_KEYS)
		_check_keys("event %s start" % id, e.get("start", {}), EVENT_START_KEYS)
		for key: String in ["name", "description", "chronicle", "notice"]:
			check(String(e.get(key, "")).length() >= 10, "%s: %s" % [id, key])
		check(e.has("duration_days"), "%s: duration_days" % id)
		for key: String in ["notice_kind", "notice_end_kind"]:
			if e.has(key):
				check(Conditions.NOTICE_KINDS.has(String(e[key])), "%s: %s" % [id, key])
		# Scheduled events stay inside the years of their act.
		var start: Dictionary = e.get("start", {})
		if start.has("year"):
			var years: Array = _strings(start["year"])
			var window: Array = act_years[int(e["act"])]
			check(int(years[0]) >= int(window[0]) and int(years[years.size() - 1]) <= int(window[1]), "%s starts inside act %d" % [id, int(e["act"])])
	var by_id := {}
	for e: Dictionary in data["events"]:
		by_id[e["id"]] = e
	check_near(by_id["gu_edin_drought"]["modifiers"]["river_level_mult"], 0.7, 0.0001, "30% river drop")
	check_eq(int(by_id["gu_edin_drought"]["duration_days"]), 720, "for two years")
	check(float(by_id["white_harvest"]["modifiers"]["salinity_rate_mult"]) > 1.0, "White Harvest accelerates salinization")
	var drainage: Dictionary = {}
	for t: Dictionary in _table("techs")["techs"]:
		if t["id"] == "deep_drainage_channels":
			drainage = t["modifiers"]
	check(float(drainage.get("drainage_salinity_mult", 1.0)) < 1.0, "Deep Drainage Channels enable field drainage")
	check(float(drainage.get("salinity_rate_mult", 1.0)) < 1.0, "and slow salinization")
	check(by_id["anzu_storm"].get("suppresses_omens", false), "the Anzu Storm blinds the star-readers")
	check(by_id["elamite_incursion"]["effects_on_end"].has("raid"), "the incursion ends in a raid")
	check(by_id["first_dilmun_sail"]["effects_on_start"]["flags"].get("dilmun_contact", false))
	check(by_id["enki_whisper"]["effects_on_start"]["flags"].get("deluge_warned", false))
	check_eq(int(by_id["enki_whisper"]["start"]["year"]), 33, "Enki's whisper in year 33")
	check_eq(int(by_id["great_deluge"]["start"]["year"]), 35, "the waters rise from year 35")
	# The Deluge curve: control points in the data, monotonic, from the base level to below 3.
	var curve: Array = by_id["great_deluge"]["flood_curve"]
	check(curve.size() >= 6, "the curve has control points")
	check_near(float(curve[0]["level"]), BasinGrid.BASE_WATER_LEVEL, 0.0001, "starts at BASE_WATER_LEVEL")
	for i in range(1, curve.size()):
		check(float(curve[i]["day"]) > float(curve[i - 1]["day"]), "curve days increase")
		check(float(curve[i]["level"]) >= float(curve[i - 1]["level"]), "curve never falls")
	var peak: Dictionary = curve[curve.size() - 1]
	check(float(peak["level"]) < 3.0 and float(peak["level"]) > 2.0, "peak between elevation 2 and 3")
	check_eq(int(peak["day"]), 6 * 360 - 1, "peak on the last day of year 40")
	# Endings in priority order.
	var outcomes: Array = []
	for ending: Dictionary in data["endings"]:
		outcomes.append(ending["outcome"])
		check(ending["chronicle"].size() >= 1 and String(ending.get("notice", "")) != "", "%s: final chronicle lines" % ending["outcome"])
	check_eq(outcomes, ["victory_ziggurat", "victory_ark", "defeat_deluge"])
	check(data["endings"][2]["conditions"].is_empty(), "defeat is the fallback")
	check(data["epithets"][data["epithets"].size() - 1]["conditions"].is_empty(), "there is always an epithet")


func test_director_settings() -> void:
	var cfg: Dictionary = _table("petitions/director")
	var interval: Array = cfg["interval_days"]
	check_eq([int(interval[0]), int(interval[1])], [90, 200], "a petition every 90-200 days")
	check(int(cfg["timeout_days"]) > 0 and int(cfg["timeout_days"]) < int(interval[0]), "petitions time out before the next one is due")
	check(cfg["timeout_penalty"].has("effects") and String(cfg["timeout_penalty"]["outcome"]) != "")
	var grace: Array = cfg["grace_days"]
	check(int(grace[0]) >= 10, "a short grace period at campaign start")
	for id: String in cfg["speakers"]:
		check(String(cfg["speakers"][id].get("name", "")) != "", "speaker %s has a name" % id)
