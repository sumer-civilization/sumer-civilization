extends RefCounted
## Book of Royal Decrees (data/decrees.json): irreversible moral forks. One option per
## dilemma, a new decree at most every `cooldown_days` (first one from `first_year`).
##
## Dilemma: { id, name, description, conditions: { ... },
##            options: [ { id, name, stance, description, hint, effects: { immediate effects },
##                         modifiers: { key: value }, conditions: { ... }, chronicle } ] }
## The chosen option's `modifiers` become the permanent modifier source "decree_<dilemma id>"
## and flags["decree_<dilemma id>"] is set to the option id.

const ContentDB := preload("res://scripts/sim/content_db.gd")
const Conditions := preload("res://scripts/sim/conditions.gd")

signal decree_enacted(dilemma_id: StringName, option_id: StringName)
## Emitted on the day the clay is wet again (a new decree may be carved).
signal decree_available

## dilemma id -> chosen option id
var enacted: Dictionary = {}
## First day on which the next decree may be carved.
var next_available_day: int = 0
## [{ "dilemma": String, "option": String, "day": int }] in the order they were carved.
var history: Array = []
## The value of next_available_day that has already been announced to the player.
var announced_day: int = -1


# --- Content -------------------------------------------------------------------------------

static func content() -> Dictionary:
	var table: Variant = ContentDB.table("decrees")
	return table if table is Dictionary else {}


static func pacing() -> Dictionary:
	return content().get("pacing", {})


## Every dilemma definition (data/decrees.json).
func all_dilemmas() -> Array:
	return content().get("dilemmas", [])


func dilemma(dilemma_id: StringName) -> Dictionary:
	for def: Dictionary in all_dilemmas():
		if String(def.get("id", "")) == String(dilemma_id):
			return def
	return {}


func option(dilemma_id: StringName, option_id: StringName) -> Dictionary:
	for opt: Dictionary in dilemma(dilemma_id).get("options", []):
		if String(opt.get("id", "")) == String(option_id):
			return opt
	return {}


# --- Lifecycle -----------------------------------------------------------------------------

func on_new_campaign(_sim) -> void:
	enacted.clear()
	history.clear()
	next_available_day = (int(pacing().get("first_year", 2)) - 1) * Conditions.DAYS_PER_YEAR
	announced_day = -1


func on_day(sim) -> void:
	if announced_day == next_available_day or int(sim.day) < next_available_day:
		return
	if available_dilemmas(sim).is_empty():
		return
	announced_day = next_available_day
	var text := String(pacing().get("notice", ""))
	if text != "":
		sim.notice.emit(&"info", text)
	decree_available.emit()


# --- Queries -------------------------------------------------------------------------------

func is_enacted(dilemma_id: StringName) -> bool:
	return enacted.has(String(dilemma_id))


## Option id carved for a dilemma, &"" when it is still open.
func chosen(dilemma_id: StringName) -> StringName:
	return StringName(enacted.get(String(dilemma_id), ""))


## Days until the clay is wet again (0 = a decree may be carved today).
func days_until_next(sim) -> int:
	return maxi(0, next_available_day - int(sim.day))


## Dilemmas still open whose conditions hold (Deluge Preparation needs Enki's warning...).
func available_dilemmas(sim) -> Array:
	var out: Array = []
	for def: Dictionary in all_dilemmas():
		if not enacted.has(String(def["id"])) and Conditions.holds(sim, def.get("conditions", {})):
			out.append(def)
	return out


## True when the player may carve a new decree now.
func can_enact(sim) -> bool:
	return sim.outcome == &"" and days_until_next(sim) == 0 and not available_dilemmas(sim).is_empty()


## True when this particular option can be carved today.
func can_enact_option(sim, dilemma_id: StringName, option_id: StringName) -> bool:
	return why_not(sim, dilemma_id, option_id) == ""


## Player-facing reason the option cannot be carved today; "" when it can.
func why_not(sim, dilemma_id: StringName, option_id: StringName) -> String:
	var def := dilemma(dilemma_id)
	var opt := option(dilemma_id, option_id)
	if def.is_empty() or opt.is_empty():
		return "No such decree."
	if sim.outcome != &"":
		return "The reign has ended."
	if enacted.has(String(dilemma_id)):
		return "Already carved in clay: this cannot be undone."
	var wait := days_until_next(sim)
	if wait > 0:
		return "The clay is not yet wet: %d days until the next decree." % wait
	var reason := Conditions.explain(sim, def.get("conditions", {}))
	if reason == "":
		reason = Conditions.explain(sim, opt.get("conditions", {}))
	return reason


# --- Enacting ------------------------------------------------------------------------------

func enact(sim, dilemma_id: StringName, option_id: StringName) -> bool:
	if why_not(sim, dilemma_id, option_id) != "":
		return false
	var def := dilemma(dilemma_id)
	var opt := option(dilemma_id, option_id)
	var d_id := String(dilemma_id)
	var o_id := String(option_id)
	enacted[d_id] = o_id
	history.append({"dilemma": d_id, "option": o_id, "day": int(sim.day)})
	next_available_day = int(sim.day) + _roll_cooldown(sim)
	sim.flags[Conditions.decree_flag(d_id)] = o_id
	var mods: Dictionary = opt.get("modifiers", {})
	if not mods.is_empty():
		sim.set_modifier_source(StringName(Conditions.decree_flag(d_id)), mods.duplicate())
	Conditions.apply(sim, opt.get("effects", {}), &"decree")
	if Conditions.touches_hydrology(mods):
		sim.refresh_hydrology()
	var line := "Royal Decree — %s: %s." % [String(def.get("name", d_id)), String(opt.get("name", o_id))]
	if opt.has("chronicle"):
		line += " " + String(opt["chronicle"])
	sim.add_chronicle(&"decree", line)
	decree_enacted.emit(dilemma_id, option_id)
	return true


func _roll_cooldown(sim) -> int:
	var cooldown: Variant = pacing().get("cooldown_days", 900)
	if cooldown is Array:
		if cooldown.size() >= 2 and int(cooldown[1]) > int(cooldown[0]):
			return sim.rng.randi_range(int(cooldown[0]), int(cooldown[1]))
		return int(cooldown[0])
	return int(cooldown)


# --- Persistence ---------------------------------------------------------------------------

func to_dict() -> Dictionary:
	return {
		"enacted": enacted.duplicate(), "next_available_day": next_available_day,
		"history": history.duplicate(true), "announced_day": announced_day,
	}


func from_dict(data: Dictionary) -> void:
	enacted.clear()
	var saved: Dictionary = data.get("enacted", {})
	for id: Variant in saved:
		enacted[String(id)] = String(saved[id])
	next_available_day = int(data.get("next_available_day", 0))
	announced_day = int(data.get("announced_day", -1))
	history.clear()
	for entry: Dictionary in data.get("history", []):
		history.append({
			"dilemma": String(entry.get("dilemma", "")), "option": String(entry.get("option", "")),
			"day": int(entry.get("day", 0)),
		})
