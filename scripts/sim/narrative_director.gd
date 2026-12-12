extends RefCounted
## Court Petitions (data/petitions/*.json; pacing and speakers in data/petitions/director.json).
## At most one petition waits at court. A new one is drawn every `interval_days` (seeded) by
## weighted choice among those whose conditions hold; petitions marked "urgent" are raised as
## soon as their conditions hold (world events, chain follow-ups). An unanswered petition
## settles itself after `timeout_days` with its "default" option.
##
## Petition: { id, title, speaker, body, conditions: { ... }, weight: 1.0, priority: 0,
##             once: true, cooldown_days, urgent: false, timeout_days,
##             options: [ { label, hint, requires: { conditions }, requires_text,
##                          effects: { effects }, outcome: "chronicle text", default: true,
##                          cost_scale: "ark_cost_mult",
##                          rolls: [ { weight, conditions, effects, outcome } ] } ] }
## - priority: only the highest priority among the eligible petitions is drawn from.
## - cost_scale: negative resource deltas and `requires.min_resources` are multiplied by that
##   modifier; "{costs}" in the hint is replaced with the resulting amounts.
## - rolls: after `effects`, one roll is picked by weight (sim.rng) among those whose
##   conditions hold; its effects apply and its outcome text is appended.

const ContentDB := preload("res://scripts/sim/content_db.gd")
const Conditions := preload("res://scripts/sim/conditions.gd")

const SETTINGS_TABLE := "petitions/director"
const MINUS := "−"

## { id, title, speaker, speaker_name, speaker_role, body, urgent, day_raised, deadline_day,
##   options: [{ label, hint, available: bool, unavailable_reason: String }] }
signal petition_raised(petition: Dictionary)
## The payload gains "chosen" (option index, -1 = nobody answered), "outcome" (chronicle
## text) and "timed_out". option_index is -1 when the court waited in vain.
signal petition_resolved(petition: Dictionary, option_index: int)
## Option availability of the waiting petition changed (resources moved).
signal petition_updated(petition: Dictionary)

## The petition awaiting the player's judgement, or {} when none.
var active_petition: Dictionary = {}
## Day of the next regular draw.
var next_draw_day: int = 0
var last_resolved_day: int = -100000
## [{ "id": String, "option": int, "day": int }] — option is -1 when nobody answered.
var history: Array = []
## petition id -> day it was last resolved
var last_seen: Dictionary = {}


# --- Content -------------------------------------------------------------------------------

## Every petition definition, files in alphabetical order.
static func all_petitions() -> Array:
	return ContentDB.table_dir("petitions")


static func petition_def(petition_id: String) -> Dictionary:
	for def: Dictionary in all_petitions():
		if String(def.get("id", "")) == petition_id:
			return def
	return {}


static func settings() -> Dictionary:
	var table: Variant = ContentDB.table(SETTINGS_TABLE)
	return table if table is Dictionary else {}


## { name, role } of a speaker id ("sukkal" -> "The Sukkal", "Royal Vizier").
static func speaker(speaker_id: String) -> Dictionary:
	return settings().get("speakers", {}).get(speaker_id, {"name": speaker_id.capitalize(), "role": ""})


# --- Lifecycle -----------------------------------------------------------------------------

func on_new_campaign(sim) -> void:
	active_petition = {}
	history.clear()
	last_seen.clear()
	last_resolved_day = -100000
	next_draw_day = int(sim.day) + _roll(sim, settings().get("grace_days", [25, 45]))


func on_day(sim) -> void:
	if sim.outcome != &"":
		return
	if not active_petition.is_empty():
		if int(sim.day) >= int(active_petition["deadline_day"]):
			_time_out(sim)
		else:
			_refresh_availability(sim)
		return
	var cfg := settings()
	if int(sim.day) - last_resolved_day < int(cfg.get("urgent_gap_days", 5)):
		return
	var def := _pick(sim, true)
	if not def.is_empty():
		next_draw_day = maxi(next_draw_day, int(sim.day) + int(cfg.get("min_gap_days", 30)))
		_raise(sim, def)
		return
	if int(sim.day) < next_draw_day:
		return
	def = _pick(sim, false)
	if def.is_empty():
		next_draw_day = int(sim.day) + int(cfg.get("retry_days", 20))
		return
	next_draw_day = int(sim.day) + _roll(sim, cfg.get("interval_days", [90, 200]))
	_raise(sim, def)


# --- Queries -------------------------------------------------------------------------------

func has_active() -> bool:
	return not active_petition.is_empty()


## Days left before the waiting petition settles itself (0 when none waits).
func days_left(sim) -> int:
	if active_petition.is_empty():
		return 0
	return maxi(0, int(active_petition["deadline_day"]) - int(sim.day))


func times_seen(petition_id: String) -> int:
	var count := 0
	for entry: Dictionary in history:
		if String(entry["id"]) == petition_id:
			count += 1
	return count


## Option index chosen the last time this petition was judged; -2 when it never was.
func choice_made(petition_id: String) -> int:
	for i in range(history.size() - 1, -1, -1):
		if String(history[i]["id"]) == petition_id:
			return int(history[i]["option"])
	return -2


## True when the petition could be drawn today.
func is_eligible(sim, petition_id: String) -> bool:
	var def := petition_def(petition_id)
	return not def.is_empty() and _eligible(sim, def)


## Raises a specific petition now, ignoring schedule and conditions (debug / scripted use).
func raise_now(sim, petition_id: String) -> bool:
	var def := petition_def(petition_id)
	if def.is_empty() or not active_petition.is_empty():
		return false
	_raise(sim, def)
	return true


# --- Drawing -------------------------------------------------------------------------------

func _eligible(sim, def: Dictionary) -> bool:
	var id := String(def["id"])
	if last_seen.has(id):
		if def.get("once", true):
			return false
		var cooldown := int(def.get("cooldown_days", settings().get("default_cooldown_days", 720)))
		if int(sim.day) - int(last_seen[id]) < cooldown:
			return false
	return Conditions.holds(sim, def.get("conditions", {}))


func _pick(sim, urgent_only: bool) -> Dictionary:
	var candidates: Array = []
	var best_priority := -INF
	for def: Dictionary in all_petitions():
		if urgent_only and not def.get("urgent", false):
			continue
		if not _eligible(sim, def):
			continue
		var priority := float(def.get("priority", 0.0))
		if priority > best_priority:
			best_priority = priority
			candidates.clear()
		if priority == best_priority:
			candidates.append(def)
	return _weighted_pick(sim, candidates)


func _weighted_pick(sim, candidates: Array) -> Dictionary:
	if candidates.is_empty():
		return {}
	if candidates.size() == 1:
		return candidates[0]
	var total := 0.0
	for def: Dictionary in candidates:
		total += maxf(0.0, float(def.get("weight", 1.0)))
	if total <= 0.0:
		return candidates[0]
	var roll: float = sim.rng.randf() * total
	for def: Dictionary in candidates:
		roll -= maxf(0.0, float(def.get("weight", 1.0)))
		if roll < 0.0:
			return def
	return candidates[candidates.size() - 1]


func _raise(sim, def: Dictionary) -> void:
	var cfg := settings()
	var timeout := int(def.get("timeout_days", cfg.get("timeout_days", 60)))
	var who := speaker(String(def.get("speaker", "sukkal")))
	active_petition = {
		"id": String(def["id"]), "title": String(def.get("title", "")),
		"speaker": String(def.get("speaker", "sukkal")),
		"speaker_name": String(who.get("name", "")), "speaker_role": String(who.get("role", "")),
		"body": String(def.get("body", "")), "urgent": bool(def.get("urgent", false)),
		"day_raised": int(sim.day), "deadline_day": int(sim.day) + timeout,
		"options": _option_payloads(sim, def),
	}
	var text := String(cfg.get("raise_notice", ""))
	if text != "":
		sim.notice.emit(&"info", text.format({"title": active_petition["title"], "speaker": active_petition["speaker_name"]}))
	petition_raised.emit(active_petition)


func _option_payloads(sim, def: Dictionary) -> Array:
	var out: Array = []
	for opt: Dictionary in def.get("options", []):
		var eff := _effective(sim, opt)
		var reason := Conditions.explain(sim, eff["requires"])
		if reason != "" and opt.has("requires_text"):
			reason = String(opt["requires_text"])
		out.append({
			"label": String(opt.get("label", "")), "hint": String(eff["hint"]),
			"available": reason == "", "unavailable_reason": reason,
		})
	return out


func _refresh_availability(sim) -> void:
	var def := petition_def(String(active_petition["id"]))
	if def.is_empty():
		return
	var options := _option_payloads(sim, def)
	if options != active_petition["options"]:
		active_petition["options"] = options
		petition_updated.emit(active_petition)


## The option as it applies today: { requires, effects, hint } with "cost_scale" resolved.
func _effective(sim, opt: Dictionary) -> Dictionary:
	var requires: Dictionary = opt.get("requires", {})
	var effects: Dictionary = opt.get("effects", {})
	var hint := String(opt.get("hint", ""))
	var scale_key := String(opt.get("cost_scale", ""))
	if scale_key != "":
		var mult := float(sim.mod(StringName(scale_key)))
		requires = requires.duplicate(true)
		effects = effects.duplicate(true)
		var costs: Array[String] = []
		var deltas: Dictionary = effects.get("resources", {})
		for id: Variant in deltas:
			if float(deltas[id]) < 0.0:
				var amount := ceilf(-float(deltas[id]) * mult)
				deltas[id] = -amount
				costs.append("%s%d %s" % [MINUS, int(amount), Conditions.resource_name(String(id))])
		var needed: Dictionary = requires.get("min_resources", {})
		for id: Variant in needed:
			needed[id] = ceilf(float(needed[id]) * mult)
		hint = hint.replace("{costs}", ", ".join(costs))
	return {"requires": requires, "effects": effects, "hint": hint}


# --- Judging -------------------------------------------------------------------------------

## Resolves the active petition with the chosen option index. Returns false (and changes
## nothing) when no petition waits, the index is invalid or the option is unavailable.
func resolve(sim, option_index: int) -> bool:
	if active_petition.is_empty():
		return false
	var def := petition_def(String(active_petition["id"]))
	var options: Array = def.get("options", [])
	if option_index < 0 or option_index >= options.size():
		return false
	var eff := _effective(sim, options[option_index])
	if not Conditions.holds(sim, eff["requires"]):
		return false
	_settle(sim, def, option_index, eff, false)
	return true


func _time_out(sim) -> void:
	var def := petition_def(String(active_petition["id"]))
	var cfg := settings()
	var text := String(cfg.get("timeout_notice", "The court waited in vain."))
	sim.notice.emit(&"warning", text.format({"title": String(active_petition.get("title", ""))}))
	var options: Array = def.get("options", [])
	for i in options.size():
		if not options[i].get("default", false):
			continue
		var eff := _effective(sim, options[i])
		if Conditions.holds(sim, eff["requires"]):
			_settle(sim, def, i, eff, true)
			return
	var penalty: Dictionary = cfg.get("timeout_penalty", {})
	Conditions.apply(sim, penalty.get("effects", {}), &"petition")
	_close(sim, -1, String(penalty.get("outcome", "The court waited in vain.")), true)


func _settle(sim, def: Dictionary, option_index: int, eff: Dictionary, timed_out: bool) -> void:
	var opt: Dictionary = def["options"][option_index]
	var outcome := String(opt.get("outcome", ""))
	Conditions.apply(sim, eff["effects"], &"petition")
	var roll := _pick_roll(sim, opt.get("rolls", []))
	if not roll.is_empty():
		Conditions.apply(sim, roll.get("effects", {}), &"petition")
		if roll.has("outcome"):
			outcome = (outcome + " " + String(roll["outcome"])).strip_edges()
	_close(sim, option_index, outcome, timed_out)


func _pick_roll(sim, rolls: Array) -> Dictionary:
	var candidates: Array = []
	for roll: Dictionary in rolls:
		if Conditions.holds(sim, roll.get("conditions", {})):
			candidates.append(roll)
	return _weighted_pick(sim, candidates)


func _close(sim, option_index: int, outcome: String, timed_out: bool) -> void:
	var resolved := active_petition
	var id := String(resolved["id"])
	resolved["chosen"] = option_index
	resolved["outcome"] = outcome
	resolved["timed_out"] = timed_out
	active_petition = {}
	history.append({"id": id, "option": option_index, "day": int(sim.day)})
	last_seen[id] = int(sim.day)
	last_resolved_day = int(sim.day)
	next_draw_day = maxi(next_draw_day, int(sim.day) + int(settings().get("min_gap_days", 30)))
	if outcome != "":
		sim.add_chronicle(&"petition", "%s: %s" % [String(resolved.get("title", id)), outcome])
	petition_resolved.emit(resolved, option_index)


func _roll(sim, span: Variant) -> int:
	if span is Array:
		if span.size() >= 2 and int(span[1]) > int(span[0]):
			return sim.rng.randi_range(int(span[0]), int(span[1]))
		return int(span[0])
	return int(span)


# --- Persistence ---------------------------------------------------------------------------

func to_dict() -> Dictionary:
	return {
		"active": active_petition.duplicate(true), "next_draw_day": next_draw_day,
		"last_resolved_day": last_resolved_day, "history": history.duplicate(true),
		"last_seen": last_seen.duplicate(),
	}


func from_dict(data: Dictionary) -> void:
	active_petition = {}
	var saved: Dictionary = data.get("active", {})
	if not saved.is_empty():
		active_petition = saved.duplicate(true)
		active_petition["day_raised"] = int(saved.get("day_raised", 0))
		active_petition["deadline_day"] = int(saved.get("deadline_day", 0))
	next_draw_day = int(data.get("next_draw_day", 0))
	last_resolved_day = int(data.get("last_resolved_day", -100000))
	history.clear()
	for entry: Dictionary in data.get("history", []):
		history.append({
			"id": String(entry.get("id", "")), "option": int(entry.get("option", -1)), "day": int(entry.get("day", 0)),
		})
	last_seen.clear()
	var seen: Dictionary = data.get("last_seen", {})
	for id: Variant in seen:
		last_seen[String(id)] = int(seen[id])
