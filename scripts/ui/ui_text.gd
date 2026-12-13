extends RefCounted
## Player-facing wording and number formatting shared by the HUD pieces. Pure functions (no
## nodes, no autoloads) so they can be unit-tested headlessly.

const MINUS := "−"
const TIMES := "×"
const DOT := " · "
const DASH := " – "

const ACT_NAMES: Array[String] = ["Dawn of the Reeds", "Bronze & Rivalry", "Salt & Wrath", "The Seven-Day Deluge"]
const SEASONS: Array[String] = ["Spring flood", "Summer harvest", "Autumn low water", "Winter sowing"]

## id -> [display name, Sumerian term, one-line role]
const RESOURCES := {
	&"barley": ["Barley", "She", "Daily rations for every citizen."],
	&"mudbrick": ["Mudbrick", "Im", "The backbone of every building."],
	&"bitumen": ["Reeds & Bitumen", "Gi / Esir", "Waterproofing for canals, barges and the Ark."],
	&"copper": ["Copper", "Urudu", "Imported from Dilmun; smelted into Bronze."],
	&"tin": ["Tin", "Anna", "Imported from Elam; smelted into Bronze."],
	&"bronze": ["Bronze", "Zabar", "Arms, gates and elite tools."],
	&"silver": ["Silver", "Ku-babbar", "Trade currency for imports and diplomacy."],
	&"cedar": ["Sacred Cedar", "Eren", "Upper Ziggurat tiers and the Great Barge."],
	&"insight": ["Cuneiform Insight", "Dub-sar", "Scribal knowledge that unlocks technologies."],
}

const CATEGORY_LABELS := {
	"food": "Food", "housing": "Homes", "industry": "Industry", "trade": "Trade",
	"knowledge": "Lore", "defense": "Defense", "sacred": "Sacred", "civic": "Civic",
}
const CATEGORY_ORDER: Array[String] = ["food", "housing", "industry", "trade", "knowledge", "defense", "sacred", "civic"]

const SPEAKERS := {
	"sukkal": "The Sukkal, Royal Vizier",
	"priest": "Temple Priest",
	"engineer": "Canal Engineer",
	"sailor": "Dilmun Sailor",
	"envoy": "Foreign Envoy",
	"priestess": "The En-Priestess",
	"farmer": "A Farmer",
	"widow": "A Widow",
	"soldier": "Captain of the Wall",
	"scribe": "Scribe of the Tablet House",
	"merchant": "A Merchant",
	"elder": "An Elder",
}

const FARM_MODE_NAMES: Array[String] = ["", "Intensive", "Balanced", "Fallow Flush"]
const FARM_MODE_HINTS: Array[String] = [
	"",
	"1.3" + TIMES + " barley, salts the soil fastest.",
	"Normal barley, slow salt build-up.",
	"No harvest; water flushes the salt out.",
]
const PRIORITY_NAMES: Array[String] = ["Off", "Low", "Normal", "High"]

## outcome id -> [title, body]
const OUTCOMES := {
	"victory_ziggurat": ["Nam-Lugal: The Great Ziggurat", "Seven tiers of Etemenanki stand above the storm. Your people watch the valley drown from the summit, and they live."],
	"victory_ark": ["Ziusudra's Ark", "The Great Barge slips its moorings as the waters swallow the plain. Your people, and the sacred Me, sail on."],
	"defeat_unrest": ["Cast Out Into the Desert", "The assembly has had enough. Your citizens strip the royal seal from your neck and bar the gates behind you."],
	"defeat_population": ["The Silent City", "No hearth is lit, no canal is tended. The last of your people are gone and the reeds reclaim the mound."],
	"defeat_deluge": ["Swallowed by the Deluge", "The waters rose faster than the work. The unfinished wonder sinks beneath the flood with the city around it."],
}


## map id -> [display name, tagline, description]
const MAPS := {
	&"bend_of_uruk": ["The Bend of Uruk", "A broad terrace on a great river bend",
		"The Euphrates swings once around a marshy point and runs along your terrace waterfront. Wide farmland, a tell beside the plain: the gentlest valley to begin a reign."],
	&"marshes_of_eridu": ["The Marshes of Eridu", "Reeds, lagoons and far terraces",
		"A meandering river lost in reed marsh. Bitumen and reeds are everywhere, but good terrace land lies far back and the high ground is in the corners. The Deluge takes this valley early."],
	&"twin_forks_of_kish": ["The Twin Forks of Kish", "An island plain between two channels",
		"The river splits around a long island and joins again. Water on both sides and mounds on both flanks: short canals, a strong position, and little room to grow."],
}

## chronicle entry kind -> [label, icon id]
const CHRONICLE_KINDS := {
	"act": ["A new age", &"act"],
	"event": ["Event", &"event"],
	"omen": ["Omen", &"omen"],
	"ending": ["The ending", &"ending"],
	"decree": ["Royal Decree", &"decree"],
	"tech": ["Teaching", &"insight"],
	"petition": ["Court", &"petition"],
	"battle": ["Battle", &"battle"],
	"ark": ["The Great Barge", &"great_barge"],
	"diplomacy": ["Envoys and treaties", &"diplomacy"],
	"expedition": ["Expedition", &"expedition"],
	"monument": ["The Great Ziggurat", &"ziggurat"],
	"famine": ["Famine", &"crisis"],
	"army": ["The army", &"rampart"],
	"defeat": ["The fall", &"ending"],
}

## world event id -> icon id (anything else uses the generic event horn)
const EVENT_ICONS := {
	"receding_silt": &"barley", "first_dilmun_sail": &"quay", "envoy_of_nippur": &"petition",
	"boat_of_heaven": &"devotion", "gu_edin_drought": &"drought", "cedar_expedition": &"cedar",
	"white_harvest": &"salt", "anzu_storm": &"storm", "elamite_incursion": &"battle",
	"enki_whisper": &"omen", "great_deluge": &"deluge", "seven_day_deluge": &"deluge",
}

## Events announced with the centre-screen banner: id -> [kicker, tone]
## (tone: &"crisis" | &"lapis" | &"gold").
const MAJOR_EVENTS := {
	"gu_edin_drought": ["The river fails", &"crisis"],
	"white_harvest": ["The earth turns white", &"crisis"],
	"anzu_storm": ["Wings cover the stars", &"crisis"],
	"elamite_incursion": ["The mountain peoples are coming", &"crisis"],
	"enki_whisper": ["A voice at the reed wall", &"lapis"],
	"great_deluge": ["The Deluge begins", &"lapis"],
	"seven_day_deluge": ["The sluices of heaven open", &"lapis"],
}

const STANCES := {"harsh": "The hard road", "humane": "The open hand"}


static func map_name(map_id: StringName) -> String:
	if MAPS.has(map_id):
		return MAPS[map_id][0]
	return String(map_id).capitalize()


static func chronicle_label(kind: String) -> String:
	if CHRONICLE_KINDS.has(kind):
		return CHRONICLE_KINDS[kind][0]
	return kind.capitalize()


static func chronicle_icon(kind: String) -> StringName:
	if CHRONICLE_KINDS.has(kind):
		return CHRONICLE_KINDS[kind][1]
	return &"event"


static func event_icon(event_id: String) -> StringName:
	return EVENT_ICONS.get(event_id, &"event")


static func is_major_event(event_id: String) -> bool:
	return MAJOR_EVENTS.has(event_id)


static func stance_label(stance: String) -> String:
	return STANCES.get(stance, stance.capitalize())


## "Year 3, day 46" for a campaign day counted from 0.
static func date_text(day: int, days_per_year: int = 360) -> String:
	return "Year %d, day %d" % [day / days_per_year + 1, day % days_per_year + 1]


## Compact span of in-game days: "12 days", "1 day", "2 yr 40 d", "3 years".
static func span_text(days: int, days_per_year: int = 360) -> String:
	days = maxi(days, 0)
	if days < days_per_year:
		return "1 day" if days == 1 else "%d days" % days
	var years := days / days_per_year
	var rest := days % days_per_year
	if rest == 0:
		return "1 year" if years == 1 else "%d years" % years
	return "%d yr %d d" % [years, rest]


## How long ago a wall-clock moment was: "just now", "5 min ago", "3 h ago", "2 days ago".
static func ago_text(then_unix: int, now_unix: int) -> String:
	if then_unix <= 0:
		return ""
	var seconds := maxi(0, now_unix - then_unix)
	if seconds < 90:
		return "just now"
	if seconds < 3600:
		return "%d min ago" % (seconds / 60)
	if seconds < 86400:
		return "%d h ago" % (seconds / 3600)
	var days := seconds / 86400
	return "yesterday" if days == 1 else "%d days ago" % days


## Display name of a save slot ("quicksave" -> "Quicksave").
static func slot_title(slot: String) -> String:
	match slot:
		"quicksave":
			return "Quicksave"
		"autosave":
			return "Autosave"
	return slot.replace("_", " ")


## A typed save name reduced to a safe file stem; "" when nothing usable is left.
static func slot_from_name(text: String) -> String:
	var out := ""
	for ch in text.strip_edges():
		if (ch >= "a" and ch <= "z") or (ch >= "A" and ch <= "Z") or (ch >= "0" and ch <= "9") or ch == "-" or ch == "_":
			out += ch
		elif ch == " " and not out.ends_with("_"):
			out += "_"
	return out.trim_suffix("_").left(32)


## One line for a save-slot header (SaveManager.list_slots()).
static func slot_summary(meta: Dictionary, deity_name: String) -> String:
	var parts := PackedStringArray()
	parts.append("Year %d" % int(meta.get("year", 1)))
	parts.append("Act %s" % roman(int(meta.get("act", 1))))
	if deity_name != "":
		parts.append(deity_name)
	parts.append(map_name(StringName(String(meta.get("map", "")))))
	parts.append("%s citizens" % amount(float(meta.get("population", 0))))
	return DOT.join(parts)


static func roman(n: int) -> String:
	if n <= 0:
		return str(n)
	var values: Array[int] = [1000, 900, 500, 400, 100, 90, 50, 40, 10, 9, 5, 4, 1]
	var glyphs: Array[String] = ["M", "CM", "D", "CD", "C", "XC", "L", "XL", "X", "IX", "V", "IV", "I"]
	var out := ""
	for i in values.size():
		while n >= values[i]:
			out += glyphs[i]
			n -= values[i]
	return out


static func act_name(act: int) -> String:
	return ACT_NAMES[clampi(act, 1, ACT_NAMES.size()) - 1]


## "Act II · Bronze & Rivalry"
static func act_title(act: int) -> String:
	return "Act %s%s%s" % [roman(act), DOT, act_name(act)]


static func season_name(day_of_year: int, days_per_year: int = 360) -> String:
	var quarter := clampi(day_of_year * 4 / maxi(days_per_year, 1), 0, 3)
	return SEASONS[quarter]


## Whole amounts with thousands separators; five digits and up collapse to "12.3k".
static func amount(value: float) -> String:
	var n := int(floor(value + 0.0001))
	if n >= 100000:
		return "%dk" % (n / 1000)
	if n >= 10000:
		return "%.1fk" % (n / 1000.0)
	if n >= 1000:
		return "%d,%03d" % [n / 1000, n % 1000]
	return str(n)


## Signed per-day rate: "+12", "+1.5", "−0.3", "0".
static func rate(value: float) -> String:
	if absf(value) < 0.05:
		return "0"
	var magnitude := absf(value)
	var text := ("%.1f" % magnitude) if magnitude < 10.0 else str(int(round(magnitude)))
	if text.ends_with(".0"):
		text = text.trim_suffix(".0")
	return ("+" if value > 0.0 else MINUS) + text


static func percent(fraction: float) -> String:
	return "%d%%" % int(round(clampf(fraction, 0.0, 10.0) * 100.0))


static func resource_name(id: StringName) -> String:
	if RESOURCES.has(id):
		return RESOURCES[id][0]
	return String(id).capitalize()


static func category_label(category: String) -> String:
	return CATEGORY_LABELS.get(category, category.capitalize())


static func speaker_name(speaker: String) -> String:
	return SPEAKERS.get(speaker, speaker.capitalize())


## "10 Mudbrick, 5 Reeds & Bitumen"
static func cost_text(cost: Dictionary) -> String:
	var parts: PackedStringArray = []
	for id in cost:
		parts.append("%s %s" % [amount(float(cost[id])), resource_name(StringName(id))])
	return ", ".join(parts) if parts.size() > 0 else "Free"


## Plain-language placement rules from a building definition.
static func placement_hints(def: Dictionary) -> PackedStringArray:
	var out: PackedStringArray = []
	var placement: Dictionary = def.get("placement", {})
	var fp: Array = def.get("footprint", [1, 1])
	out.append("Covers %d %s %d tiles of level ground." % [int(fp[0]), TIMES, int(fp[1])])
	var lo := int(placement.get("min_elevation", 0))
	var hi := int(placement.get("max_elevation", 5))
	if lo > 0 and hi < 5:
		out.append("Elevation %d to %d only." % [lo, hi])
	elif lo > 0:
		out.append("High ground only (elevation %d or more)." % lo)
	elif hi < 5:
		out.append("Low ground only (elevation %d or less)." % hi)
	if placement.get("needs_river_adjacent", false):
		out.append("Must touch the Euphrates.")
	if placement.get("needs_irrigation", false):
		out.append("Needs water: place it beside a canal or the river.")
	if def.get("unique", false):
		out.append("Only one may be built.")
	return out


static func elevation_name(elevation: int) -> String:
	if elevation <= 1:
		return "Marsh lowland"
	if elevation == 2:
		return "Alluvial terrace"
	return "High mound"


static func elevation_note(elevation: int) -> String:
	if elevation <= 1:
		return "first to drown in the Deluge"
	if elevation == 2:
		return "prime farmland, floods late"
	return "stays dry through the Deluge"


## Soil moisture 0..100 in plain words.
static func moisture_phrase(moisture: float) -> String:
	if moisture <= 0.0:
		return "Dry soil, no canal reaches here"
	if moisture < 35.0:
		return "Faintly watered (%d%%)" % int(moisture)
	if moisture < 70.0:
		return "Watered (%d%%)" % int(moisture)
	return "Well watered (%d%%)" % int(moisture)


## Channel flow 0..100 in plain words.
static func flow_phrase(flow: float) -> String:
	if flow <= 0.0:
		return "dry, no water reaches it"
	if flow < 35.0:
		return "a trickle (%d%% flow)" % int(flow)
	if flow < 70.0:
		return "steady flow (%d%%)" % int(flow)
	return "strong flow (%d%%)" % int(flow)


## Soil salinity 0..1 in plain words.
static func salinity_phrase(salinity: float) -> String:
	var pct := int(round(salinity * 100.0))
	if salinity < 0.05:
		return "Sweet soil (salt %d%%)" % pct
	if salinity < 0.25:
		return "A little salt (%d%%)" % pct
	if salinity < 0.5:
		return "Salting up (%d%%), harvests suffer" % pct
	return "Salt-crusted (%d%%), flush it fallow" % pct


## 0 fine, 1 watch, 2 bad: drives the colour of the salinity line.
static func salinity_severity(salinity: float) -> int:
	if salinity < 0.25:
		return 0
	return 1 if salinity < 0.5 else 2


## GDD 3.3 yield factor of a farm tile: (0.4 + 0.6 F/100) * (1 - 0.65 S^1.5).
static func yield_factor(flow: float, salinity: float) -> float:
	return (0.4 + 0.6 * clampf(flow, 0.0, 100.0) / 100.0) * (1.0 - 0.65 * pow(clampf(salinity, 0.0, 1.0), 1.5))


static func outcome_is_victory(outcome: StringName) -> bool:
	return String(outcome).begins_with("victory")


static func outcome_title(outcome: StringName) -> String:
	if OUTCOMES.has(String(outcome)):
		return OUTCOMES[String(outcome)][0]
	return "Your Name Endures" if outcome_is_victory(outcome) else "The Reign Ends"


static func outcome_body(outcome: StringName) -> String:
	if OUTCOMES.has(String(outcome)):
		return OUTCOMES[String(outcome)][1]
	if outcome_is_victory(outcome):
		return "Your city outlasts the flood. The scribes press your name into the King List."
	return "Your reign is over. The scribes press its last line into the King List."


## Short label for a physical key ("Space", "Del", "T").
static func key_label(keycode: int) -> String:
	match keycode:
		KEY_NONE:
			return ""
		KEY_SPACE:
			return "Space"
		KEY_ESCAPE:
			return "Esc"
		KEY_DELETE:
			return "Del"
		KEY_BACKSPACE:
			return "Bksp"
	return OS.get_keycode_string(keycode)
