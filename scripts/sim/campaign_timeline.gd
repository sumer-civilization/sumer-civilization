extends RefCounted
## Four-act campaign timeline (data/events.json): the patron deity's start bonuses, act
## transitions, scheduled and conditional world events (drought, White Harvest, Anzu Storm,
## the Elamite incursion...), the rising waters of the Great Deluge and the campaign ending.
##
## Event definition:
## {
##   "id", "name", "description", "act",
##   "start": { "day": 0 }                                  absolute campaign day, or
##            { "year": 12 | [12, 15], "day_of_year": 0 | [0, 359] }   window, rolled with sim.rng
##            + optional "conditions": { ... }  (starts on the first day on/after the planned
##              day when they hold), "expire_year": n (skipped once that year has passed),
##            or { "manual": true }             (only through the "start_event" effect),
##   "duration_days": 720,              0 = a moment: effects apply, the event is never "active"
##   "end_conditions": { ... },         optional early end
##   "modifiers": { key: value },       registered as source "event_<id>" while active
##   "conditional_modifiers": [ { "conditions": { ... }, "modifiers": { ... } } ],
##   "effects_on_start": { ... }, "effects_on_end": { ... },
##   "notice", "notice_kind", "chronicle", "notice_end", "chronicle_end",
##   "omen": "text shown by forecast()",  "suppresses_omens": true,
##   "refresh_hydrology": true,
##   "flood_curve": [ { "day": 0, "level": -0.25 }, ... ]    days since the event began
## }
## While an event is active flags["event_<id>"] is true; afterwards flags["event_<id>_done"].

const ContentDB := preload("res://scripts/sim/content_db.gd")
const Conditions := preload("res://scripts/sim/conditions.gd")
const Deities := preload("res://scripts/sim/deities.gd")

const DAYS_PER_YEAR := Conditions.DAYS_PER_YEAR
const PENDING := "pending"
const ACTIVE := "active"
const DONE := "done"
const SKIPPED := "skipped"

signal event_started(event: Dictionary)
signal event_ended(event: Dictionary)
## { act, name, years, description } when a new act begins.
signal act_started(act: Dictionary)
## A forecast() entry the first time the star-readers see an event coming.
signal omen_foretold(omen: Dictionary)

## event id -> planned start day (rolled at campaign start; -1 = only started manually).
## Once an event has begun this holds the day it actually began.
var schedule: Dictionary = {}
## event id -> PENDING | ACTIVE | DONE | SKIPPED
var status: Dictionary = {}
## event id -> { "start_day": int, "end_day": int, "mods": { key: value } } for active events
var active: Dictionary = {}
## event id -> true once its omen has been announced
var foretold: Dictionary = {}
var last_act: int = 0
## True once the campaign ending has been decided.
var decided: bool = false


# --- Content -------------------------------------------------------------------------------

static func content() -> Dictionary:
	var table: Variant = ContentDB.table("events")
	return table if table is Dictionary else {}


## Every event definition in authoring order.
static func all_events() -> Array:
	return content().get("events", [])


static func event_def(event_id: StringName) -> Dictionary:
	for def: Dictionary in all_events():
		if String(def.get("id", "")) == String(event_id):
			return def
	return {}


## Act definitions: [{ act, name, years: [first, last], description, chronicle, notice }]
static func acts() -> Array:
	return content().get("acts", [])


static func act_def(act: int) -> Dictionary:
	for def: Dictionary in acts():
		if int(def.get("act", 0)) == act:
			return def
	return {}


static func campaign_years() -> int:
	return int(content().get("campaign", {}).get("years", 40))


## Last simulated day of the campaign (the final day of the final year).
static func final_day() -> int:
	return campaign_years() * DAYS_PER_YEAR - 1


# --- Lifecycle -----------------------------------------------------------------------------

func on_new_campaign(sim) -> void:
	schedule.clear()
	status.clear()
	active.clear()
	foretold.clear()
	last_act = 0
	decided = false
	Deities.apply(sim)
	for def: Dictionary in all_events():
		var id := String(def["id"])
		status[id] = PENDING
		schedule[id] = _plan_start(sim, def)
	_tick(sim)


func on_day(sim) -> void:
	_tick(sim)


func _tick(sim) -> void:
	if sim.outcome != &"":
		return
	_update_act(sim)
	for def: Dictionary in all_events():
		var id := String(def["id"])
		match String(status.get(id, PENDING)):
			PENDING:
				_try_start(sim, def)
			ACTIVE:
				_update_active(sim, def)
	_announce_omens(sim)
	if not decided and int(sim.day) >= final_day():
		_decide_ending(sim)


# --- Queries -------------------------------------------------------------------------------

## Events currently in effect:
## [{ id, name, description, act, start_day, end_day, days_left }]
func active_events() -> Array:
	var out: Array = []
	for def: Dictionary in all_events():
		var id := String(def["id"])
		if active.has(id):
			out.append(_public(def))
	return out


func is_active(event_id: StringName) -> bool:
	return active.has(String(event_id))


func is_done(event_id: StringName) -> bool:
	return String(status.get(String(event_id), PENDING)) == DONE


## Day the event is planned to begin (or began); -1 when it has no date.
func start_day(event_id: StringName) -> int:
	return int(schedule.get(String(event_id), -1))


## What the star-readers can see coming: pending events that carry an "omen" and begin
## within sim.mod("omen_years") years. Empty without omen techs, and while an event that
## suppresses omens (the Anzu Storm) is active.
## [{ id, name, description (the omen text), start_day, days_until, year }]
func forecast(sim) -> Array:
	var out: Array = []
	var horizon := int(roundf(float(sim.mod(&"omen_years")) * DAYS_PER_YEAR))
	if horizon <= 0 or omens_suppressed():
		return out
	for def: Dictionary in all_events():
		var id := String(def["id"])
		if String(status.get(id, PENDING)) != PENDING or not def.has("omen"):
			continue
		var planned := int(schedule.get(id, -1))
		var days_until := planned - int(sim.day)
		if planned < 0 or days_until <= 0 or days_until > horizon:
			continue
		out.append({
			"id": id, "name": String(def.get("name", id)), "description": String(def["omen"]),
			"start_day": planned, "days_until": days_until, "year": planned / DAYS_PER_YEAR + 1,
		})
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a["start_day"]) < int(b["start_day"]))
	return out


func omens_suppressed() -> bool:
	for id: Variant in active:
		if event_def(StringName(id)).get("suppresses_omens", false):
			return true
	return false


## Flood level of the Great Deluge `days_since_start` days after the waters began to rise
## (piecewise-linear through the "flood_curve" control points of the event).
static func flood_level_at(event_id: StringName, days_since_start: int) -> float:
	return curve_value(event_def(event_id).get("flood_curve", []), float(days_since_start))


static func curve_value(points: Array, day: float) -> float:
	if points.is_empty():
		return 0.0
	var previous: Dictionary = points[0]
	if day <= float(previous["day"]):
		return float(previous["level"])
	for i in range(1, points.size()):
		var point: Dictionary = points[i]
		if day <= float(point["day"]):
			var span := float(point["day"]) - float(previous["day"])
			var t := 1.0 if span <= 0.0 else (day - float(previous["day"])) / span
			return lerpf(float(previous["level"]), float(point["level"]), t)
		previous = point
	return float(previous["level"])


## Which ending the campaign would get if it were decided today: the first entry of
## "endings" whose conditions hold. { outcome, name, conditions, chronicle: [..], notice }
func pending_ending(sim) -> Dictionary:
	for ending: Dictionary in content().get("endings", []):
		if Conditions.holds(sim, ending.get("conditions", {})):
			return ending
	return {}


## King List epithet earned so far ("the Merciful Canal-Builder"...): the first entry of
## "epithets" whose conditions hold.
func epithet(sim) -> String:
	for entry: Dictionary in content().get("epithets", []):
		if Conditions.holds(sim, entry.get("conditions", {})):
			return String(entry.get("text", ""))
	return ""


# --- Starting and ending events ------------------------------------------------------------

## Starts a pending event now, whatever its schedule (used by the "start_event" effect).
func start_event(sim, event_id: StringName) -> bool:
	var def := event_def(event_id)
	if def.is_empty() or String(status.get(String(event_id), PENDING)) != PENDING:
		return false
	_begin(sim, def)
	return true


## Ends an active event now (used by the "end_event" effect).
func end_event(sim, event_id: StringName) -> bool:
	var def := event_def(event_id)
	if def.is_empty() or not active.has(String(event_id)):
		return false
	_finish(sim, def)
	return true


func _plan_start(sim, def: Dictionary) -> int:
	var start: Dictionary = def.get("start", {})
	if start.get("manual", false):
		return -1
	if start.has("day"):
		return int(start["day"])
	if start.has("year"):
		var years := _range(start["year"])
		var days := _range(start.get("day_of_year", [0, DAYS_PER_YEAR - 1]))
		var first := (years.x - 1) * DAYS_PER_YEAR + days.x
		var last := (years.y - 1) * DAYS_PER_YEAR + days.y
		if last <= first:
			return first
		return sim.rng.randi_range(first, last)
	return 0


func _try_start(sim, def: Dictionary) -> void:
	var id := String(def["id"])
	var planned := int(schedule.get(id, -1))
	if planned < 0 or int(sim.day) < planned:
		return
	var start: Dictionary = def.get("start", {})
	if start.has("expire_year") and int(sim.year()) > int(start["expire_year"]):
		status[id] = SKIPPED
		return
	if not Conditions.holds(sim, start.get("conditions", {})):
		return
	_begin(sim, def)


func _begin(sim, def: Dictionary) -> void:
	var id := String(def["id"])
	var duration := int(def.get("duration_days", 0))
	var lasting := duration > 0
	schedule[id] = int(sim.day)
	if lasting:
		var mods := _event_modifiers(sim, def)
		status[id] = ACTIVE
		active[id] = {"start_day": int(sim.day), "end_day": int(sim.day) + duration, "mods": mods}
		sim.flags[Conditions.event_flag(id)] = true
		if not mods.is_empty():
			sim.set_modifier_source(_source_id(id), mods.duplicate())
	else:
		status[id] = DONE
		sim.flags[Conditions.event_done_flag(id)] = true
	Conditions.apply(sim, def.get("effects_on_start", {}))
	if def.has("chronicle"):
		sim.add_chronicle(&"event", String(def["chronicle"]))
	if def.has("notice"):
		sim.notice.emit(Conditions.notice_kind(def.get("notice_kind", "warning")), String(def["notice"]))
	if lasting:
		if def.get("refresh_hydrology", false) or Conditions.touches_hydrology(active[id]["mods"]):
			sim.refresh_hydrology()
		_apply_flood(sim, def)
	event_started.emit(_public(def))


func _update_active(sim, def: Dictionary) -> void:
	var id := String(def["id"])
	var record: Dictionary = active[id]
	if int(sim.day) >= int(record["end_day"]) or (def.has("end_conditions") and Conditions.holds(sim, def["end_conditions"])):
		_finish(sim, def)
		return
	if def.has("conditional_modifiers"):
		var mods := _event_modifiers(sim, def)
		if mods != record["mods"]:
			var water := Conditions.touches_hydrology(mods) or Conditions.touches_hydrology(record["mods"])
			record["mods"] = mods
			if mods.is_empty():
				sim.remove_modifier_source(_source_id(id))
			else:
				sim.set_modifier_source(_source_id(id), mods.duplicate())
			if water:
				sim.refresh_hydrology()
	_apply_flood(sim, def)


func _finish(sim, def: Dictionary) -> void:
	var id := String(def["id"])
	var record: Dictionary = active.get(id, {})
	var public := _public(def)
	active.erase(id)
	status[id] = DONE
	sim.flags.erase(Conditions.event_flag(id))
	sim.flags[Conditions.event_done_flag(id)] = true
	sim.remove_modifier_source(_source_id(id))
	Conditions.apply(sim, def.get("effects_on_end", {}))
	if def.has("chronicle_end"):
		sim.add_chronicle(&"event", String(def["chronicle_end"]))
	if def.has("notice_end"):
		sim.notice.emit(Conditions.notice_kind(def.get("notice_end_kind", "info")), String(def["notice_end"]))
	if def.get("refresh_hydrology", false) or Conditions.touches_hydrology(record.get("mods", {})):
		sim.refresh_hydrology()
	event_ended.emit(public)


## The event's modifiers plus every conditional block whose conditions hold right now.
func _event_modifiers(sim, def: Dictionary) -> Dictionary:
	var mods := Conditions.merge_modifiers({}, def.get("modifiers", {}))
	for block: Dictionary in def.get("conditional_modifiers", []):
		if Conditions.holds(sim, block.get("conditions", {})):
			mods = Conditions.merge_modifiers(mods, block.get("modifiers", {}))
	return mods


func _apply_flood(sim, def: Dictionary) -> void:
	if not def.has("flood_curve"):
		return
	var record: Dictionary = active[String(def["id"])]
	var level := curve_value(def["flood_curve"], float(int(sim.day) - int(record["start_day"])))
	sim.grid.set_flood_level(maxf(level, float(sim.grid.BASE_WATER_LEVEL)))


func _public(def: Dictionary) -> Dictionary:
	var id := String(def["id"])
	var out := {
		"id": id, "name": String(def.get("name", id)), "description": String(def.get("description", "")),
		"act": int(def.get("act", 0)),
	}
	if active.has(id):
		var record: Dictionary = active[id]
		out["start_day"] = int(record["start_day"])
		out["end_day"] = int(record["end_day"])
	return out


static func _source_id(event_id: String) -> StringName:
	return StringName("event_" + event_id)


static func _range(value: Variant) -> Vector2i:
	if value is Array:
		if value.size() >= 2:
			return Vector2i(int(value[0]), int(value[1]))
		return Vector2i(int(value[0]), int(value[0]))
	return Vector2i(int(value), int(value))


# --- Acts, omens and the ending ------------------------------------------------------------

func _update_act(sim) -> void:
	var act := int(sim.act())
	if act == last_act:
		return
	last_act = act
	var def := act_def(act)
	if def.is_empty():
		return
	if def.has("chronicle"):
		sim.add_chronicle(&"act", String(def["chronicle"]))
	if def.has("notice"):
		sim.notice.emit(&"info", String(def["notice"]))
	act_started.emit({
		"act": act, "name": String(def.get("name", "")), "years": def.get("years", []),
		"description": String(def.get("description", "")),
	})


func _announce_omens(sim) -> void:
	for omen: Dictionary in forecast(sim):
		var id := String(omen["id"])
		if foretold.has(id):
			continue
		foretold[id] = true
		var text := "The star-readers foretell for year %d: %s" % [int(omen["year"]), String(omen["description"])]
		sim.add_chronicle(&"omen", text)
		sim.notice.emit(&"warning", text)
		omen_foretold.emit(omen)


func _decide_ending(sim) -> void:
	decided = true
	var ending := pending_ending(sim)
	if ending.is_empty():
		push_error("CampaignTimeline: data/events.json has no ending whose conditions hold")
		sim.end_campaign(&"defeat_deluge")
		return
	for line: Variant in ending.get("chronicle", []):
		sim.add_chronicle(&"ending", String(line))
	var title := epithet(sim)
	if title != "":
		var template := String(content().get("campaign", {}).get("epithet_line", "The King List names you {epithet}."))
		sim.add_chronicle(&"ending", template.format({"epithet": title}))
	if ending.has("notice"):
		var kind := &"good" if String(ending.get("outcome", "")).begins_with("victory") else &"crisis"
		sim.notice.emit(kind, String(ending["notice"]))
	sim.end_campaign(StringName(ending.get("outcome", "defeat_deluge")))


# --- Persistence ---------------------------------------------------------------------------

func to_dict() -> Dictionary:
	return {
		"schedule": schedule.duplicate(), "status": status.duplicate(), "active": active.duplicate(true),
		"foretold": foretold.duplicate(), "last_act": last_act, "decided": decided,
	}


func from_dict(data: Dictionary) -> void:
	schedule.clear()
	status.clear()
	active.clear()
	foretold.clear()
	var saved_schedule: Dictionary = data.get("schedule", {})
	for id: Variant in saved_schedule:
		schedule[String(id)] = int(saved_schedule[id])
	var saved_status: Dictionary = data.get("status", {})
	for id: Variant in saved_status:
		status[String(id)] = String(saved_status[id])
	var saved_active: Dictionary = data.get("active", {})
	for id: Variant in saved_active:
		var record: Dictionary = saved_active[id]
		var mods := {}
		var saved_mods: Dictionary = record.get("mods", {})
		for key: Variant in saved_mods:
			mods[String(key)] = float(saved_mods[key])
		active[String(id)] = {
			"start_day": int(record.get("start_day", 0)), "end_day": int(record.get("end_day", 0)), "mods": mods,
		}
	var saved_foretold: Dictionary = data.get("foretold", {})
	for id: Variant in saved_foretold:
		foretold[String(id)] = true
	last_act = int(data.get("last_act", 0))
	decided = bool(data.get("decided", false))
