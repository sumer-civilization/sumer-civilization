extends RefCounted
## Wording and number formatting for the Muster, the Stele Battle Chronicle and the regional
## map (diplomacy, dispatch). Pure functions over the dictionaries `sim.military` and
## `sim.region` hand out: no nodes, no autoloads, so tests/test_ui_strategy.gd runs them
## headlessly. Numbers that come out of a save file arrive as floats; everything here goes
## through int() / float() before it is shown.

const UITheme := preload("res://scripts/ui/ui_theme.gd")
const UIText := preload("res://scripts/ui/ui_text.gd")

## stat key -> [short caption, full name]
const STATS: Array = [
	["attack", "Atk", "Attack"], ["defence", "Def", "Defence"], ["ranged", "Rng", "Volley"],
	["shock", "Shk", "Shock"], ["siege", "Sge", "Siege"],
]
const CLASS_LABELS := {
	"infantry": "Foot", "ranged": "Missile", "shock": "Shock", "naval": "River", "siege": "Siege", "elite": "Elite",
}
## Names short enough for a "beats / fears" line.
const UNIT_SHORT := {
	"levy": "Levy", "phalanx": "Phalanx", "archer": "Archers", "battle_cart": "Battle-Carts",
	"war_barge": "War-Barges", "sapper": "Sappers", "retinue": "Retinue", "citizen_levy": "Citizen Levy",
}
const TERRAIN := {
	"plain": "on the open plain", "marsh": "in the marshes", "river": "on the river",
}
const PHASE_ICONS := {
	"skirmish": &"unit_archer", "shock": &"unit_battle_cart", "clash": &"battle", "resolution": &"deity_enki",
}
const ROUTE_NAMES := {"water": "Barges", "land": "Caravan", "envoy": "Envoy"}
const SEND_LABELS := {
	"trade": "Send the voyage", "cedar": "Send the expedition", "offering": "Send the offering", "envoy": "Send the envoy",
}
const KIND_LABELS := {
	"trade": "Trade voyage", "cedar": "Expedition", "offering": "Offering", "envoy": "Embassy",
}
const RIVER_SIDE := {"upstream": "upstream of you", "downstream": "downstream of you", "": "off your river"}


# --- Numbers -------------------------------------------------------------------------------

## A stat or small rate without trailing zeros: 2, 2.6, 0.03, 0.008.
static func fine(value: float) -> String:
	var magnitude := absf(value)
	var text := ""
	if magnitude >= 100.0 or is_equal_approx(magnitude, roundf(magnitude)):
		text = str(int(roundf(magnitude)))
	elif magnitude >= 10.0:
		text = "%.1f" % magnitude
	elif magnitude >= 0.1:
		text = "%.2f" % magnitude
	else:
		text = "%.3f" % magnitude
	if text.contains("."):
		text = text.rstrip("0").trim_suffix(".")
	return (UIText.MINUS if value < 0.0 and text != "0" else "") + text


## "+12", "−30", "0".
static func signed(value: float) -> String:
	var n := int(roundf(value))
	if n == 0:
		return "0"
	return ("+%d" % n) if n > 0 else (UIText.MINUS + str(-n))


static func percent(fraction: float) -> String:
	return "%d%%" % int(roundf(clampf(fraction, 0.0, 1.0) * 100.0))


static func plural(count: int, one: String, many: String = "") -> String:
	return "%d %s" % [count, one if count == 1 else (many if many != "" else one + "s")]


## { resource: amount } as "2 Bronze, 6 Barley" in a stable order ("" when empty).
static func goods(amounts: Dictionary, fine_amounts: bool = false) -> String:
	var parts := PackedStringArray()
	for id: StringName in UIText.RESOURCES:
		var key: Variant = _key(amounts, String(id))
		if key == null or float(amounts[key]) == 0.0:
			continue
		var value := float(amounts[key])
		parts.append("%s %s" % [fine(value) if fine_amounts else UIText.amount(ceilf(value - 0.0001)), short_resource(String(id))])
	for id: Variant in amounts:
		if not UIText.RESOURCES.has(StringName(String(id))) and float(amounts[id]) != 0.0:
			parts.append("%s %s" % [fine(float(amounts[id])), String(id).capitalize()])
	return ", ".join(parts)


## One-word resource names for tight lines ("Reeds & Bitumen" -> "Bitumen").
static func short_resource(id: String) -> String:
	match id:
		"bitumen":
			return "Bitumen"
		"cedar":
			return "Cedar"
		"insight":
			return "Insight"
	return UIText.resource_name(StringName(id))


static func _key(dict: Dictionary, id: String) -> Variant:
	if dict.has(id):
		return id
	if dict.has(StringName(id)):
		return StringName(id)
	return null


## Whole number stored under a String or StringName key (0 when missing).
static func count(dict: Variant, id: String) -> int:
	if not (dict is Dictionary):
		return 0
	var key: Variant = _key(dict, id)
	return 0 if key == null else int(dict[key])


# --- Units ---------------------------------------------------------------------------------

static func unit_icon(unit_id: String) -> StringName:
	return StringName("unit_" + unit_id)


static func unit_short(def: Dictionary) -> String:
	var id := String(def.get("id", ""))
	return String(UNIT_SHORT.get(id, def.get("name", id.capitalize())))


static func class_label(unit_class: String) -> String:
	return String(CLASS_LABELS.get(unit_class, unit_class.capitalize()))


## "Shukergallum · Foot · 1 man"
static func unit_subtitle(def: Dictionary) -> String:
	var parts := PackedStringArray()
	if String(def.get("sumerian", "")) != "":
		parts.append(String(def["sumerian"]))
	parts.append(class_label(String(def.get("class", ""))))
	var men := maxi(1, int(def.get("men", 1)))
	parts.append("1 man" if men == 1 else "crew of %d" % men)
	return UIText.DOT.join(parts)


## The five stats as [[caption, value text, full name, raw value]].
static func stat_cells(def: Dictionary) -> Array:
	var stats: Dictionary = def.get("stats", {})
	var out: Array = []
	for entry: Array in STATS:
		var value := float(stats.get(entry[0], 0.0))
		out.append([entry[1], fine(value) if value > 0.0 else UIText.MINUS, entry[2], value])
	return out


## "Attack 2 · Defence 2.6" (stats of zero are left out).
static func stat_line(def: Dictionary) -> String:
	var parts := PackedStringArray()
	for cell: Array in stat_cells(def):
		if float(cell[3]) > 0.0:
			parts.append("%s %s" % [cell[2], cell[1]])
	return UIText.DOT.join(parts)


## Short names of the units this one counters (the walls' citizen levy is left out).
static func beats(def: Dictionary, units: Array) -> PackedStringArray:
	var out := PackedStringArray()
	for other: Dictionary in units:
		if (def.get("counters", []) as Array).has(String(other.get("id", ""))):
			out.append(unit_short(other))
	return out


## Short names of the units that counter this one.
static func fears(def: Dictionary, units: Array) -> PackedStringArray:
	var out := PackedStringArray()
	var id := String(def.get("id", ""))
	for other: Dictionary in units:
		if (other.get("counters", []) as Array).has(id):
			out.append(unit_short(other))
	return out


## "nothing in particular" when the list is empty.
static func name_list(names: PackedStringArray, empty: String = "no one") -> String:
	return ", ".join(names) if not names.is_empty() else empty


## Terrain multipliers worth telling: "marsh +30%, plain −50%".
static func terrain_line(def: Dictionary) -> String:
	var parts := PackedStringArray()
	var terrain: Dictionary = def.get("terrain", {})
	for id: String in ["plain", "marsh", "river"]:
		if terrain.has(id) and not is_equal_approx(float(terrain[id]), 1.0):
			parts.append("%s %s%%" % [id, signed((float(terrain[id]) - 1.0) * 100.0)])
	return ", ".join(parts)


## "2 Bronze, 6 Barley · 30 days of drill"
static func cost_line(cost: Dictionary, training_days: int) -> String:
	var price := goods(cost)
	var drill := "ready at once" if training_days <= 0 else "%s of drill" % UIText.span_text(training_days)
	return "%s%s%s" % [price if price != "" else "Free", UIText.DOT, drill]


## "0.03 Barley, 0.008 Silver a day" ("" when the unit costs nothing to keep).
static func upkeep_line(upkeep: Dictionary) -> String:
	var text := goods(upkeep, true)
	return "" if text == "" else text + " a day"


## Counts of a unit_status() entry: [[text, tone]], tone &"fit" | &"wounded" | &"training".
static func count_badges(status: Dictionary) -> Array:
	var out: Array = []
	out.append(["%d ready" % int(status.get("fit", 0)), &"fit"])
	if int(status.get("wounded", 0)) > 0:
		out.append(["%d wounded" % int(status["wounded"]), &"wounded"])
	if int(status.get("training", 0)) > 0:
		out.append(["%d drilling%s%s" % [int(status["training"]), UIText.DOT, UIText.span_text(int(status.get("training_days_left", 0)))], &"training"])
	return out


## Training batches grouped for the drill yard, soonest first: [{ unit, name, count, days_left }].
static func training_rows(training: Array, units: Array) -> Array:
	var names := {}
	for def: Dictionary in units:
		names[String(def.get("id", ""))] = String(def.get("name", ""))
	var out: Array = []
	for batch: Dictionary in training:
		var id := String(batch.get("unit", ""))
		out.append({
			"unit": id, "name": String(names.get(id, id.capitalize())),
			"count": int(batch.get("count", 0)), "days_left": int(batch.get("days_left", 0)),
		})
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a["days_left"]) < int(b["days_left"]))
	return out


## Rows of the defence breakdown: [{ icon, label, detail, value }].
static func defence_rows(breakdown: Dictionary) -> Array:
	var out: Array = []
	out.append({
		"icon": &"muster", "label": "Garrison",
		"detail": plural(int(breakdown.get("garrison_men", 0)), "soldier") + " ready for the wall",
		"value": str(int(roundf(float(breakdown.get("garrison_power", 0.0))))),
	})
	out.append({
		"icon": &"unit_citizen_levy", "label": "Emergency levy",
		"detail": plural(int(breakdown.get("levy_men", 0)), "citizen") + " would take up spears",
		"value": str(int(roundf(float(breakdown.get("levy_power", 0.0))))),
	})
	var ramparts := int(breakdown.get("ramparts", 0))
	var gates := int(breakdown.get("gates", 0))
	var cover := float(breakdown.get("wall_cover", 0.0))
	if ramparts + gates <= 0:
		out.append({"icon": &"rampart", "label": "Walls", "detail": "No rampart stands: the city fights in the open", "value": UIText.MINUS})
	else:
		out.append({
			"icon": &"rampart", "label": "Walls",
			"detail": "%s, %s%scover %s" % [plural(ramparts, "rampart"), plural(gates, "gate"), UIText.DOT, percent(cover)],
			"value": "%s%s +%d" % [UIText.TIMES, fine(snappedf(float(breakdown.get("wall_multiplier", 1.0)), 0.01)), int(roundf(float(breakdown.get("wall_power", 0.0))))],
		})
	out.append({
		"icon": &"unit_archer", "label": "Rampart towers",
		"detail": "arrows loosed before the lines meet",
		"value": str(int(roundf(float(breakdown.get("tower_volley", 0.0))))) if float(breakdown.get("tower_volley", 0.0)) >= 0.5 else UIText.MINUS,
	})
	return out


## How a raid of `strength` looks against a defence of `defense`: [text, tone].
static func raid_outlook(defense: float, strength: float) -> Array:
	if strength <= 0.0:
		return ["No host is rated against the walls.", &"info"]
	var ratio := defense / strength
	if ratio >= 1.6:
		return ["They will likely turn back at the sight of the walls.", &"good"]
	if ratio >= 1.1:
		return ["The walls should hold.", &"good"]
	if ratio >= 0.9:
		return ["It will be a close fight.", &"warning"]
	return ["The city is outmatched: recruit, build ramparts or buy peace.", &"crisis"]


# --- Battles -------------------------------------------------------------------------------

static func terrain_text(terrain: String) -> String:
	return String(TERRAIN.get(terrain, "before the walls"))


static func phase_icon(phase_id: String) -> StringName:
	return PHASE_ICONS.get(phase_id, &"battle")


## "The city held against the phalanx of Lagash" / "The phalanx of Lagash broke into the city".
static func battle_title(report: Dictionary) -> String:
	var name := String(report.get("name", "The raiders"))
	if bool(report.get("won", false)):
		return "The city held against %s" % lower_first(name)
	return "%s broke into the city" % name


## "Year 12, day 44 · on the open plain · a host of 55 against a defence of 84"
static func battle_byline(report: Dictionary) -> String:
	var parts := PackedStringArray()
	parts.append(UIText.date_text(int(report.get("day", 0))))
	parts.append("fought " + terrain_text(String(report.get("terrain", "plain"))))
	if report.has("strength") and report.has("defense"):
		parts.append("a host rated %d against a defence of %d" % [int(roundf(float(report["strength"]))), int(roundf(float(report["defense"])))])
	return UIText.DOT.join(parts)


## One short line for a toast, a chip or the battle list.
static func battle_summary(report: Dictionary) -> String:
	var parts := PackedStringArray()
	var dead := int(report.get("dead", 0))
	parts.append("no citizens lost" if dead <= 0 else plural(dead, "citizen") + " lost")
	var hurt := int(report.get("wounded", 0))
	if hurt > 0:
		parts.append("%d wounded" % hurt)
	if bool(report.get("won", false)):
		if int(report.get("spoils", 0)) > 0:
			parts.append("%d Silver in spoils" % int(report["spoils"]))
	else:
		var taken := goods(report.get("lost", {}))
		if taken != "":
			parts.append(taken + " plundered")
	return ", ".join(parts)


## The city's dead, by who they were: "6 soldiers, 2 of the levy, 14 townsfolk".
static func battle_dead_line(report: Dictionary) -> String:
	var parts := PackedStringArray()
	if int(report.get("soldiers_dead", 0)) > 0:
		parts.append(plural(int(report["soldiers_dead"]), "soldier"))
	if int(report.get("levy_dead", 0)) > 0:
		parts.append("%d of the citizen levy" % int(report["levy_dead"]))
	if int(report.get("civilians_lost", 0)) > 0:
		parts.append("%d townsfolk killed or led away" % int(report["civilians_lost"]))
	return ", ".join(parts) if not parts.is_empty() else "none"


## Unit strips of one side: [{ id, name, fielded, fallen, wounded, dead }], in muster order
## (ids the muster does not know come last).
static func side_rows(side: Dictionary, units: Array, names: Dictionary = {}) -> Array:
	var fielded: Dictionary = side.get("units", {})
	var order: Array[String] = []
	for def: Dictionary in units:
		order.append(String(def.get("id", "")))
	var extra: Array[String] = []
	for id: Variant in fielded:
		if not order.has(String(id)):
			extra.append(String(id))
	extra.sort()
	order.append_array(extra)
	var out: Array = []
	for id: String in order:
		var n := count(fielded, id)
		if n <= 0:
			continue
		var name := String(names.get(id, ""))
		if name == "":
			name = id.capitalize()
			for def: Dictionary in units:
				if String(def.get("id", "")) == id:
					name = String(def.get("name", name))
		var fallen := count(side.get("losses", {}), id)
		var hurt := count(side.get("wounded", {}), id)
		out.append({"id": id, "name": name, "fielded": n, "fallen": fallen, "wounded": hurt, "dead": maxi(0, fallen - hurt)})
	return out


## "212 men · 34 dead, 30 wounded"
static func side_total(side: Dictionary) -> String:
	var men := int(side.get("men", 0))
	var lost := int(side.get("men_lost", 0))
	if lost <= 0:
		return "%s, none fell" % plural(men, "man", "men")
	var hurt := int(side.get("men_wounded", 0))
	var dead := int(side.get("men_dead", maxi(0, lost - hurt)))
	return "%s%s%s" % [plural(men, "man", "men"), UIText.DOT, fate_text(dead, hurt)]


## "3 dead, 2 wounded" / "2 wounded" / "unhurt".
static func fate_text(dead: int, hurt: int) -> String:
	var parts := PackedStringArray()
	if dead > 0:
		parts.append("%d dead" % dead)
	if hurt > 0:
		parts.append("%d wounded" % hurt)
	return ", ".join(parts) if not parts.is_empty() else "unhurt"


## What a phase panel shows: { id, name, attacker, defender (rounded powers), share (the
## attacker's part of the bar, 0..1), attacker_losses, defender_losses, text }.
static func phase_view(phase: Dictionary) -> Dictionary:
	var a := maxf(0.0, float(phase.get("attacker_power", 0.0)))
	var d := maxf(0.0, float(phase.get("defender_power", 0.0)))
	return {
		"id": String(phase.get("id", "")), "name": String(phase.get("name", "")),
		"attacker": int(roundf(a)), "defender": int(roundf(d)),
		"share": 0.5 if a + d <= 0.0 else a / (a + d),
		"attacker_losses": int(phase.get("attacker_losses", 0)), "defender_losses": int(phase.get("defender_losses", 0)),
		"text": mid_sentence(String(phase.get("text", ""))),
	}


## "8 ramparts, 1 gate · covering 21% of the line · breached to 88%" ("" without walls).
static func walls_line(walls: Dictionary) -> String:
	var ramparts := int(walls.get("ramparts", 0))
	var gates := int(walls.get("gates", 0))
	if ramparts + gates <= 0:
		return "No wall stood between the city and the host."
	var parts := PackedStringArray()
	parts.append("%s, %s" % [plural(ramparts, "rampart"), plural(gates, "gate")])
	parts.append("covering %s of the line" % percent(float(walls.get("cover", 0.0))))
	var breach := float(walls.get("breach", 0.0))
	parts.append("unbreached" if breach <= 0.005 else "breached: %s still standing" % percent(float(walls.get("integrity", 1.0 - breach))))
	return UIText.DOT.join(parts)


## What the battle cost or brought, as [[label, text, tone]].
static func battle_ledger(report: Dictionary) -> Array:
	var out: Array = []
	var won := bool(report.get("won", false))
	out.append(["The city's dead", battle_dead_line(report), &"crisis" if int(report.get("dead", 0)) > 0 else &"good"])
	out.append(["Carried to the Temple Infirmary", plural(int(report.get("wounded", 0)), "soldier"), &"info"])
	if won:
		var spoils := int(report.get("spoils", 0))
		out.append(["Spoils", ("%d Silver stripped from the enemy dead" % spoils) if spoils > 0 else "nothing worth carrying home", &"good"])
	else:
		var taken := goods(report.get("lost", {}))
		out.append(["Plundered", taken if taken != "" else "the storehouses were already empty", &"crisis"])
	if int(report.get("bronze_spent", 0)) > 0:
		out.append(["Bronze spent from the armoury", str(int(report["bronze_spent"])), &"info"])
	return out


## A battle_log entry as one line: "Year 12 · The phalanx of Lagash · held, 8 dead".
static func log_line(entry: Dictionary) -> String:
	var dead := int(entry.get("dead", 0))
	return "Year %d%s%s%s%s, %s" % [
		int(entry.get("day", 0)) / 360 + 1, UIText.DOT, String(entry.get("name", "A raid")), UIText.DOT,
		"held" if bool(entry.get("won", false)) else "lost", "no dead" if dead <= 0 else "%d dead" % dead,
	]


## The sim splices names such as "The city" into the middle of its sentences; a "The" that
## does not open a sentence is lowered ("... worth 19; the city answered ...").
static func mid_sentence(text: String) -> String:
	var out := text
	var at := out.find(" The ")
	while at >= 0:
		if at > 0 and not ".!?:".contains(out[at - 1]):
			out = out.substr(0, at) + " the " + out.substr(at + 5)
		at = out.find(" The ", at + 5)
	return out


static func lower_first(text: String) -> String:
	if text.begins_with("The "):
		return "the " + text.substr(4)
	if text.begins_with("A "):
		return "a " + text.substr(2)
	return text


# --- Diplomacy -----------------------------------------------------------------------------

## Stance colour on dark panels.
static func stance_color(stance: String) -> Color:
	match stance:
		"allied":
			return UITheme.GOLD_BRIGHT
		"friendly":
			return UITheme.GREEN_LIGHT
		"wary":
			return UITheme.WARNING
		"hostile":
			return UITheme.CRISIS
	return UITheme.TEXT_DIM


## Stance colour as ink on the clay map.
static func stance_ink(stance: String) -> Color:
	match stance:
		"allied":
			return Color("#B8860B")
		"friendly":
			return UITheme.GREEN.darkened(0.15)
		"wary":
			return Color("#B5651D")
		"hostile":
			return UITheme.INK_RED
	return UITheme.INK_DIM


## Position of a relation (-100..100) along a bar, 0..1.
static func relation_fraction(value: float) -> float:
	return clampf((value + 100.0) / 200.0, 0.0, 1.0)


## Stance bands for the relation bar, hostile first: [{ id, name, from, to }] (fractions).
static func stance_bands(stances: Array) -> Array:
	var sorted: Array = stances.duplicate()
	sorted.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a.get("min", 0.0)) < float(b.get("min", 0.0)))
	var out: Array = []
	for i in sorted.size():
		var def: Dictionary = sorted[i]
		var upper := 100.0 if i == sorted.size() - 1 else float(sorted[i + 1].get("min", 100.0))
		out.append({
			"id": String(def.get("id", "")), "name": String(def.get("name", "")),
			"from": relation_fraction(float(def.get("min", -100.0))), "to": relation_fraction(upper),
		})
	return out


static func stance_name_for(value: float, stances: Array) -> String:
	var best := ""
	var best_min := -INF
	for def: Dictionary in stances:
		var lowest := float(def.get("min", -100.0))
		if value >= lowest and lowest >= best_min:
			best_min = lowest
			best = String(def.get("name", ""))
	return best


## Where the relation is heading: [text, tone]. `stances` is region.stances().
static func drift_text(relation: float, target: float, stances: Array) -> Array:
	var now := int(roundf(relation))
	var goal := int(roundf(target))
	if absi(goal - now) < 1:
		return ["Holding steady.", &"info"]
	var label := stance_name_for(target, stances)
	var where := "%s%s" % [signed(target), (" (%s)" % label) if label != "" else ""]
	if goal > now:
		return ["Warming toward %s." % where, &"good"]
	return ["Cooling toward %s." % where, &"warning"]


## "Enmebaragesi, Ensi of Kish · under Zababa · upstream of you"
static func city_byline(city: Dictionary) -> String:
	var parts := PackedStringArray()
	parts.append("%s, Ensi" % String(city.get("ensi", "The Ensi")))
	if String(city.get("deity_name", "")) != "":
		parts.append("patron %s" % String(city["deity_name"]))
	parts.append(String(RIVER_SIDE.get(String(city.get("river_side", "")), "")))
	return UIText.DOT.join(parts)


## -1 -> "no term: it stands until broken"; otherwise "412 days left".
static func days_left_text(days_left: int) -> String:
	if days_left < 0:
		return "no term: it stands until it is broken"
	return "%s left" % UIText.span_text(days_left)


## What a contract costs and asks, one fact per entry (contract_terms()).
static func terms_facts(terms: Dictionary) -> PackedStringArray:
	var out := PackedStringArray()
	var pay: Dictionary = terms.get("pay", {})
	var receive: Dictionary = terms.get("receive", {})
	var every := int(terms.get("every_days", 0))
	if not pay.is_empty():
		out.append("Pay %s every %d days" % [goods(pay), every])
	elif not receive.is_empty():
		out.append("Receive %s every %d days" % [goods(receive), every])
	else:
		var gift := goods(terms.get("gift", {}))
		out.append("Sealing gift %s" % gift if gift != "" else "No sealing gift")
	out.append("Term %s" % UIText.span_text(int(terms.get("duration_days", 0))))
	out.append("Needs relation %s" % signed(float(terms.get("min_relation", 0.0))))
	return out


## What Utu's Disfavor would do, from the "contracts.disfavor" block: one sentence.
static func disfavor_warning(disfavor: Dictionary, days: int, city_name: String) -> String:
	var mods: Dictionary = disfavor.get("modifiers", {})
	var penalty := int(roundf((1.0 - float(mods.get("trade_yield_mult", 1.0))) * 100.0))
	return "%s: %s%d%% trade returns for %s, no Ensi will seal a new tablet with you, relations %s with %s and %s with every other city." % [
		String(disfavor.get("name", "Utu's Disfavor")), UIText.MINUS, penalty, UIText.span_text(days),
		signed(float(disfavor.get("relation_city", 0.0))), city_name, signed(float(disfavor.get("relation_others", 0.0))),
	]


# --- Expeditions ---------------------------------------------------------------------------

static func route_name(route: String) -> String:
	return String(ROUTE_NAMES.get(route, route.capitalize()))


## "Barges 1 of 2" for one route of expedition_slots().
static func slot_text(route: String, slot: Dictionary) -> String:
	var most := int(slot.get("max", 0))
	if most <= 0:
		return "%s: none" % route_name(route)
	return "%s %d of %d away" % [route_name(route), int(slot.get("used", 0)), most]


## The order key: "Send the voyage" by water, "Send the caravan" overland ...
static func send_label(kind: String, route: String = "") -> String:
	if kind == "trade" and route == "land":
		return "Send the caravan"
	return String(SEND_LABELS.get(kind, "Send"))


static func kind_label(kind: String) -> String:
	return String(KIND_LABELS.get(kind, kind.capitalize()))


## "outbound · 30 days left" / "homeward · 4 days left".
static func expedition_status(expedition: Dictionary) -> String:
	return "%s%s%s left" % ["homeward" if bool(expedition.get("returning", false)) else "outbound", UIText.DOT, UIText.span_text(int(expedition.get("days_left", 0)))]


## "about 36 Copper" / "about +12 relation with Kish" / "about +8 Devotion".
static func expected_text(preview: Dictionary) -> String:
	var value := float(preview.get("expected", 0.0))
	var label := String(preview.get("expected_label", ""))
	match String(preview.get("kind", "")):
		"envoy", "offering":
			return "about %s %s" % [signed(value) if roundf(value) != 0.0 else "+0", label]
	return "about %d %s" % [int(roundf(value)), label]


## Risk in a word: [text, tone].
static func risk_text(risk: float) -> Array:
	if risk <= 0.005:
		return ["No danger on the road", &"good"]
	if risk < 0.15:
		return ["Low risk (%s)" % percent(risk), &"good"]
	if risk < 0.35:
		return ["Some risk (%s)" % percent(risk), &"warning"]
	return ["Dangerous (%s)" % percent(risk), &"crisis"]


## Escort or cargo units as "2 War-Barges, 10 Levy" ("" when empty).
static func units_text(units: Variant, names: Dictionary = {}) -> String:
	if not (units is Dictionary):
		return ""
	var ids: Array = []
	for id: Variant in units:
		if int(units[id]) > 0:
			ids.append(String(id))
	ids.sort()
	var parts := PackedStringArray()
	for id: String in ids:
		parts.append("%d %s" % [count(units, id), String(names.get(id, UNIT_SHORT.get(id, id.capitalize())))])
	return ", ".join(parts)


## What came of a homecoming, one short line for a chip: "+36 Copper" / "relations +12" ...
static func report_gains(report: Dictionary) -> String:
	var parts := PackedStringArray()
	var gained := goods(report.get("gained", {}))
	if gained != "":
		parts.append("+" + gained.replace(", ", ", +"))
	var effects: Dictionary = report.get("effects", {})
	var relations: Dictionary = effects.get("relations", {})
	for city_id: Variant in relations:
		if roundf(float(relations[city_id])) != 0.0:
			parts.append("relations %s with %s" % [signed(float(relations[city_id])), String(city_id).capitalize()])
	if roundf(float(effects.get("devotion", 0.0))) != 0.0:
		parts.append("%s Devotion" % signed(float(effects["devotion"])))
	if int(effects.get("me_tablets", 0)) > 0:
		parts.append("a Sacred Me tablet")
	var lost := goods(report.get("lost", {}))
	if lost != "":
		parts.append("%s lost on the way" % lost)
	return ", ".join(parts) if not parts.is_empty() else "nothing to show for it"


## "Copper voyage to Dilmun is home: +36 Copper"
static func report_summary(report: Dictionary) -> String:
	return "%s is home: %s" % [String(report.get("name", "The expedition")), report_gains(report)]


## Escort losses of a report: "2 fell, 1 came home wounded" ("" when all are unhurt).
static func report_escort_line(report: Dictionary) -> String:
	var escort: Dictionary = report.get("escort", {})
	var fallen := 0
	for id: Variant in escort.get("fallen", {}):
		fallen += int(escort["fallen"][id])
	var hurt := 0
	for id: Variant in escort.get("wounded", {}):
		hurt += int(escort["wounded"][id])
	if fallen + hurt <= 0:
		return ""
	return "%d fell, %d came home wounded" % [fallen, hurt]


## Progress toward the next Me tablet of the Ekur: { text, fraction }.
static func ekur_progress(standing: Dictionary) -> Dictionary:
	var offered := float(standing.get("offered", 0.0))
	var next := float(standing.get("next_threshold", -1.0))
	var granted := int(standing.get("tablets_granted", 0))
	var total := int(standing.get("tablets_total", 0))
	if next < 0.0:
		return {"text": "The Ekur has given every tablet it will part with (%d of %d)." % [granted, total], "fraction": 1.0}
	return {
		"text": "%d of %d Silver offered toward the next Sacred Me%s%d of %d tablets given" % [int(floorf(offered)), int(next), UIText.DOT, granted, total],
		"fraction": clampf(offered / maxf(1.0, next), 0.0, 1.0),
	}


## A sensible first load for a cargo slider: about half of what may be carried, never more
## than the stores hold, never below the least the destination accepts (0 when even that
## cannot be afforded).
static func default_cargo(spec: Dictionary, in_store: float, step: float) -> float:
	var most := float(spec.get("max", 0.0))
	var least := float(spec.get("min", 0.0))
	var want := minf(most * 0.5, in_store)
	want = floorf(want / maxf(1.0, step)) * maxf(1.0, step)
	if want < least:
		want = least if in_store >= least and least > 0.0 else 0.0
	return clampf(want, 0.0, most)


## Step of a cargo slider for a limit: 5 up to 150, else 10.
static func cargo_step(most: float) -> float:
	return 5.0 if most <= 150.0 else 10.0


## Keeps a cargo amount on the slider's grid and outside the forbidden band 0 < v < min.
static func snap_cargo(value: float, spec: Dictionary, step: float, rising: bool) -> float:
	var most := float(spec.get("max", value))
	var least := float(spec.get("min", 0.0))
	var on_grid := clampf(roundf(value / maxf(1.0, step)) * maxf(1.0, step), 0.0, most)
	if on_grid > 0.0 and on_grid < least:
		on_grid = least if rising else 0.0
	return on_grid
