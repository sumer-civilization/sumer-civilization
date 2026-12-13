extends RefCounted
## Builds the "stele summary" of a campaign from a GameSim: what the end-of-campaign stele
## shows and what the Sumerian King List archive stores. Pure (no nodes, no autoloads), so
## it is unit-tested headlessly; the dictionary is JSON-safe.
##
## {
##   id: String                 stable signature of the finished campaign (dedupes the archive)
##   outcome, victory, title, text: [String]      ending id, its name and its closing lines
##   epithet: String
##   deity, deity_name, deity_title, map, map_name, seed
##   years, day, population, peak_population, devotion, unrest
##   ziggurat_level, buildings, me_tablets, techs_count, techs: [String]
##   decrees: [{ dilemma, dilemma_name, option, option_name, stance, year }]
##   notable: [{ year, kind, text }]              a handful of chronicle lines
## }

const UIText := preload("res://scripts/ui/ui_text.gd")
const Deities := preload("res://scripts/sim/deities.gd")
const Conditions := preload("res://scripts/sim/conditions.gd")
const CampaignTimeline := preload("res://scripts/sim/campaign_timeline.gd")

const MAX_NOTABLE := 7
const DAYS_PER_YEAR := 360
## Chronicle kinds worth quoting on the stele, by weight.
const KIND_WEIGHT := {
	"ark": 3, "battle": 3, "monument": 3, "famine": 3, "expedition": 2, "event": 2, "petition": 2,
	"diplomacy": 1, "army": 1, "decree": 1, "omen": 1, "tech": 0, "act": 0, "ending": -1, "defeat": -1,
}


## `peak_population` < 0 means "unknown": the current population (or sim.peak_population when
## the sim tracks it) is used.
static func build(sim, peak_population: int = -1) -> Dictionary:
	if sim == null:
		return {}
	var outcome := String(sim.outcome)
	var day := int(sim.day)
	var years := mini(day / DAYS_PER_YEAR + 1, campaign_years(sim))
	var deity := Deities.definition(sim.deity_id)
	var population := int(sim.population)
	var tracked: Variant = sim.get("peak_population")
	var peak := maxi(population, peak_population)
	if tracked != null:
		peak = maxi(peak, int(tracked))

	var out := {
		"id": "%d|%s|%s|%s|%d" % [int(sim.seed_value), String(sim.deity_id), String(sim.map_id), outcome, day],
		"outcome": outcome,
		"victory": UIText.outcome_is_victory(StringName(outcome)),
		"title": ending_title(sim, outcome),
		"text": ending_lines(sim, outcome),
		"epithet": epithet(sim),
		"deity": String(sim.deity_id),
		"deity_name": String(deity.get("name", String(sim.deity_id).capitalize())),
		"deity_title": String(deity.get("title", "")),
		"map": String(sim.map_id),
		"map_name": UIText.map_name(sim.map_id),
		"seed": int(sim.seed_value),
		"years": years,
		"day": day,
		"population": population,
		"peak_population": peak,
		"devotion": int(round(float(sim.devotion))),
		"unrest": int(round(float(sim.unrest))),
		"ziggurat_level": int(sim.ziggurat_level()) if sim.has_method(&"ziggurat_level") else 0,
		"buildings": int(sim.buildings.size()),
		"me_tablets": Conditions.me_tablets(sim),
		"decrees": decrees(sim),
		"techs": techs(sim),
		"notable": notable(sim.chronicle),
	}
	out["techs_count"] = (out["techs"] as Array).size()
	return out


static func campaign_years(sim) -> int:
	var years: Variant = sim.get("CAMPAIGN_YEARS")
	return int(years) if years != null else 40


## Name of the ending (data/events.json "endings"), falling back to the built-in wording
## for outcomes the timeline does not decide (unrest, empty city).
static func ending_title(sim, outcome: String) -> String:
	var ending := _ending_def(sim, outcome)
	if not ending.is_empty() and ending.has("name"):
		return String(ending["name"])
	return UIText.outcome_title(StringName(outcome))


## Closing lines: the "ending" entries of the chronicle when the timeline wrote them,
## otherwise the ending's authored lines, otherwise the built-in paragraph.
static func ending_lines(sim, outcome: String) -> Array:
	var lines: Array = []
	for entry: Dictionary in sim.chronicle:
		if String(entry.get("kind", "")) == "ending":
			lines.append(String(entry.get("text", "")))
	if not lines.is_empty():
		return lines
	var ending := _ending_def(sim, outcome)
	for line: Variant in ending.get("chronicle", []):
		lines.append(String(line))
	if lines.is_empty():
		lines.append(UIText.outcome_body(StringName(outcome)))
	return lines


static func _ending_def(_sim, outcome: String) -> Dictionary:
	for ending: Dictionary in CampaignTimeline.content().get("endings", []):
		if String(ending.get("outcome", "")) == outcome:
			return ending
	return {}


static func epithet(sim) -> String:
	var timeline: Variant = sim.get("timeline")
	if timeline != null and timeline.has_method(&"epithet"):
		return String(timeline.epithet(sim))
	return ""


## Decrees in the order they were carved.
static func decrees(sim) -> Array:
	var out: Array = []
	var book: Variant = sim.get("decrees")
	if book == null:
		return out
	for record: Dictionary in book.history:
		var dilemma: Dictionary = book.dilemma(StringName(String(record.get("dilemma", ""))))
		var option: Dictionary = book.option(StringName(String(record.get("dilemma", ""))), StringName(String(record.get("option", ""))))
		out.append({
			"dilemma": String(record.get("dilemma", "")),
			"dilemma_name": String(dilemma.get("name", record.get("dilemma", ""))),
			"option": String(record.get("option", "")),
			"option_name": String(option.get("name", record.get("option", ""))),
			"stance": String(option.get("stance", "")),
			"year": int(record.get("day", 0)) / DAYS_PER_YEAR + 1,
		})
	return out


## Names of the teachings inscribed, in tree order.
static func techs(sim) -> Array:
	var out: Array = []
	var tree: Variant = sim.get("techs")
	if tree == null:
		return out
	for def: Dictionary in tree.all_techs():
		if tree.is_researched(StringName(String(def.get("id", "")))):
			out.append(String(def.get("name", def.get("id", ""))))
	return out


## A line's wording with its numbers taken out, to spot repeats ("15 died" / "12 died").
static func _signature(text: String) -> String:
	var out := ""
	for i in mini(text.length(), 60):
		var c := text[i]
		if c < "0" or c > "9":
			out += c
	return out


## Picks up to MAX_NOTABLE chronicle lines: the weightiest kinds first, spread over the
## whole reign, returned in chronological order.
static func notable(chronicle: Array, limit: int = MAX_NOTABLE) -> Array:
	var picked: Array = []
	var seen := {}
	for weight in [3, 2, 1, 0]:
		var tier: Array = []
		for entry: Dictionary in chronicle:
			if int(KIND_WEIGHT.get(String(entry.get("kind", "")), 0)) == weight:
				# The same raid every year reads as one line, not five.
				var signature := _signature(String(entry.get("text", "")))
				if seen.has(signature):
					continue
				seen[signature] = true
				tier.append(entry)
		var room := limit - picked.size()
		if room <= 0:
			break
		if tier.size() <= room:
			picked.append_array(tier)
		else:
			# Evenly spaced sample, always keeping the first and the last.
			for i in room:
				var index := int(round(float(i) * float(tier.size() - 1) / float(maxi(room - 1, 1))))
				picked.append(tier[index])
	picked.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a.get("day", 0)) < int(b.get("day", 0)))
	var out: Array = []
	for entry: Dictionary in picked:
		out.append({
			"year": int(entry.get("day", 0)) / DAYS_PER_YEAR + 1,
			"kind": String(entry.get("kind", "")),
			"text": String(entry.get("text", "")),
		})
	return out


## "Ensi under Enki, Lord of the Abzu · The Bend of Uruk · 40 years"
static func byline(summary: Dictionary) -> String:
	var parts := PackedStringArray()
	var deity := String(summary.get("deity_name", ""))
	if deity != "":
		var title := String(summary.get("deity_title", ""))
		parts.append("Ensi under %s%s" % [deity, (", " + title) if title != "" else ""])
	var map := String(summary.get("map_name", ""))
	if map != "":
		parts.append(map)
	var years := int(summary.get("years", 0))
	parts.append("1 year" if years == 1 else "%d years" % years)
	return UIText.DOT.join(parts)
