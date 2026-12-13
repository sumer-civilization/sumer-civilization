extends RefCounted
## Wording for the economy's HUD surfaces: the Great Barge (inspector, HUD chip, build hint),
## the stores and their upkeep (resource hover cards) and the quay bazaar. Pure functions over
## the dictionaries the sim hands out (`ark_status()`, `storage_report()`, `upkeep_report()`,
## `building_report()`), so they can be tested without a scene tree.
##
## Tones are plain strings ("" | "dim" | "good" | "gold" | "warning" | "crisis"); the views map
## them to colours.

const UIText := preload("res://scripts/ui/ui_text.gd")

const NEARLY_FULL := 0.9          ## share of the store-room at which the ledger turns gold
const DISREPAIR_NOTE := 0.05      ## disrepair below this is not worth a line
const DISREPAIR_WARN := 0.25      ## the sim's own notice threshold
const DISREPAIR_CRISIS := 0.6

const OVERFLOW_REMEDY := {
	"barley": "Build a Granary, brew, or rest a field.",
	"mudbrick": "Build with it or raise more store-room.",
	"bitumen": "Use it or raise more store-room.",
}


# --- Numbers -------------------------------------------------------------------------------

## Signed per-day rate that keeps two decimals below 1 ("−0.17", "+2.5", "−14").
static func fine_rate(value: float) -> String:
	var magnitude := absf(value)
	if magnitude < 0.005:
		return "0"
	var text := str(int(round(magnitude)))
	if magnitude < 1.0:
		text = "%.2f" % magnitude
	elif magnitude < 10.0:
		text = ("%.1f" % magnitude).trim_suffix(".0")
	return ("+" if value > 0.0 else UIText.MINUS) + text


static func _whole(value: Variant) -> int:
	return int(floor(float(value) + 0.0001))


static func _percent(fraction: float) -> String:
	return "%d%%" % int(floor(clampf(fraction, 0.0, 1.0) * 100.0 + 0.0001))


# --- The Great Barge -----------------------------------------------------------------------

## Name of the hull stage the shipwrights are working on (`names`: balance "ark".stage_names).
static func ark_stage_now(status: Dictionary, names: Array = []) -> String:
	var stage := int(status.get("stage", 0))
	if not names.is_empty():
		return String(names[clampi(stage, 0, names.size() - 1)])
	return String(status.get("stage_name", ""))


## The three hull stages for a row of pips: [{ "name", "state": "done" | "now" | "todo" }].
static func ark_stages(status: Dictionary, names: Array) -> Array:
	var out: Array = []
	var stage := int(status.get("stage", 0))
	var built := bool(status.get("built", false))
	for i in names.size():
		var state := "todo"
		if built or i < stage:
			state = "done"
		elif i == stage and int(status.get("building_id", 0)) != 0:
			state = "now"
		out.append({"name": String(names[i]), "state": state})
	return out


## The HUD chip: { "visible", "text", "tone", "progress" 0..1 }. `site_status` is the
## building_report() status of the hull ("flooded", "no_materials", ...), "" when unknown.
static func ark_chip(status: Dictionary, names: Array = [], site_status: String = "") -> Dictionary:
	var out := {"visible": false, "text": "", "tone": "", "progress": 0.0}
	var laid := int(status.get("building_id", 0)) != 0
	var launched := bool(status.get("launched", false))
	if not (bool(status.get("unlocked", false)) or laid or launched):
		return out
	out["visible"] = true
	var progress := clampf(float(status.get("progress", 0.0)), 0.0, 1.0)
	out["progress"] = progress
	if launched:
		out["text"] = "The Great Barge is launched"
		out["tone"] = "good"
		out["progress"] = 1.0
	elif not laid:
		out["text"] = "Great Barge%schoose a slip beside the river" % UIText.DOT
	elif not bool(status.get("built", false)):
		var head := "Great Barge%s%s%s%s" % [UIText.DOT, ark_stage_now(status, names), UIText.DOT, _percent(progress)]
		if site_status == "flooded":
			out["text"] = "Great Barge%sthe unfinished hull is awash" % UIText.DOT
			out["tone"] = "crisis"
		elif bool(status.get("stalled", false)) or site_status == "no_materials":
			out["text"] = head + UIText.DOT + "work has stopped"
			out["tone"] = "warning"
		else:
			out["text"] = head
	elif bool(status.get("afloat", false)):
		if bool(status.get("can_launch", false)):
			out["text"] = "The Great Barge is afloat%sprovision and launch" % UIText.DOT
			out["tone"] = "gold"
		else:
			out["text"] = "The Great Barge is afloat%sprovisions are short" % UIText.DOT
			out["tone"] = "warning"
	else:
		out["text"] = "Great Barge finished%swaiting for the flood" % UIText.DOT
	return out


## Ledger rows of the inspector: [{ "label", "value", "tone" }]. `held`: resource id (String)
## -> amount in store.
static func ark_rows(status: Dictionary, held: Dictionary, population: int) -> Array:
	var rows: Array = []
	var aboard := int(status.get("passengers", 0))
	var launched := bool(status.get("launched", false))
	rows.append({
		"label": "Aboard" if launched else "Passengers",
		"value": "%d of %d citizens" % [aboard, maxi(population, aboard)],
		"tone": "" if aboard >= population else "warning",
	})
	if not launched:
		var provisions: Dictionary = status.get("provisions", {})
		for id: Variant in provisions:
			var need := _whole(provisions[id])
			if need <= 0:
				continue
			var have := _whole(held.get(String(id), 0.0))
			rows.append({
				"label": UIText.resource_name(StringName(String(id))),
				"value": "%s needed%s%s held" % [UIText.amount(need), UIText.DOT, UIText.amount(have)],
				"tone": "good" if have >= need else "crisis",
			})
	var tablets := int(status.get("me_tablets", 0))
	var wanted := int(status.get("me_tablets_needed", 0))
	if wanted > 0:
		rows.append({
			"label": "Me tablets",
			"value": "%d of %d" % [tablets, wanted],
			"tone": "good" if tablets >= wanted else "warning",
		})
	return rows


## One line on what the Me tablets mean for the launch ("" when no tablets are asked for).
static func ark_tablet_note(status: Dictionary) -> String:
	var tablets := int(status.get("me_tablets", 0))
	var wanted := int(status.get("me_tablets_needed", 0))
	if wanted <= 0:
		return ""
	if tablets >= wanted:
		return "The tablets of the Me go aboard: the kingship will outlast the flood."
	return "Without %d tablets of the Me the barge saves lives but not the kingship." % wanted


## The question asked before the launch is carried out.
static func ark_confirm_text(status: Dictionary, population: int) -> String:
	var aboard := int(status.get("passengers", 0))
	var provisions: Dictionary = status.get("provisions", {})
	var stores := PackedStringArray()
	for id: Variant in provisions:
		if _whole(provisions[id]) > 0:
			stores.append("%s %s" % [UIText.amount(_whole(provisions[id])), UIText.resource_name(StringName(String(id)))])
	var text := "Cast off? %d citizens go aboard" % aboard
	if not stores.is_empty():
		text += " with " + " and ".join(stores)
	var left := maxi(0, population - aboard)
	text += "; %d stay on the bank." % left if left > 0 else "; no one is left on the bank."
	var tablets := int(status.get("me_tablets", 0))
	var wanted := int(status.get("me_tablets_needed", 0))
	if wanted > 0 and tablets < wanted:
		text += " Only %d of %d tablets of the Me are held." % [tablets, wanted]
	return text + " There is no calling her back."


## Materials a building site still has to draw ("" when none): `left` is building_report()'s
## `materials_left`, `held` what the stores hold.
static func materials_line(left: Dictionary, held: Dictionary) -> String:
	var parts := PackedStringArray()
	for id: Variant in left:
		var need := _whole(ceilf(float(left[id])))
		if need <= 0:
			continue
		parts.append("%s %s (%s in store)" % [UIText.amount(need), UIText.resource_name(StringName(String(id))), UIText.amount(_whole(held.get(String(id), 0.0)))])
	return "" if parts.is_empty() else "Still to draw: " + ", ".join(parts)


## Names of the materials a site still needs but the stores have run out of.
static func materials_missing(left: Dictionary, held: Dictionary) -> PackedStringArray:
	var out := PackedStringArray()
	for id: Variant in left:
		if float(left[id]) > 0.0 and float(held.get(String(id), 0.0)) < 1.0:
			out.append(UIText.resource_name(StringName(String(id))))
	return out


## Hint for the build tool of the Great Barge when no bank can take the hull ("" when one can,
## or when the question does not arise). `footprint` is the building's [w, h].
static func slip_hint(status: Dictionary, free_slips: int, footprint: Array = [6, 3]) -> String:
	if not bool(status.get("unlocked", false)) or bool(status.get("launched", false)):
		return ""
	if int(status.get("building_id", 0)) != 0 or free_slips > 0:
		return ""
	return "No bank can take the hull: clear a level %d %s %d strip beside the river" % [int(footprint[0]), UIText.TIMES, int(footprint[1])]


# --- Stores --------------------------------------------------------------------------------

## "" | "gold" (nearly full) | "warning" (overflowing) for one storage_report() entry.
static func storage_tone(entry: Dictionary) -> String:
	if not bool(entry.get("limited", false)):
		return ""
	if bool(entry.get("overflowing", false)):
		return "warning"
	return "gold" if float(entry.get("fill", 0.0)) >= NEARLY_FULL else ""


## Hover-card rows for one storage_report() entry: [{ "text", "value", "tone" }].
static func storage_rows(entry: Dictionary) -> Array:
	var rows: Array = []
	if bool(entry.get("limited", false)):
		rows.append({
			"text": "Store-room",
			"value": "%s / %s" % [UIText.amount(float(entry.get("amount", 0.0))), UIText.amount(float(entry.get("capacity", 0.0)))],
			"tone": storage_tone(entry),
		})
	var spoilage := float(entry.get("spoilage", 0.0))
	if spoilage >= 0.005:
		rows.append({"text": "Spoiling per day", "value": fine_rate(-spoilage), "tone": "dim"})
	var lost := float(entry.get("lost", 0.0))
	if lost >= 0.05 and (bool(entry.get("overflowing", false)) or lost > spoilage * 1.5 + 0.05):
		rows.append({"text": "Lost yesterday", "value": fine_rate(-lost), "tone": "warning"})
	return rows


## Hover-card note for a store that is full or spilling over ("" otherwise).
static func storage_note(id: String, entry: Dictionary) -> String:
	if not bool(entry.get("limited", false)):
		return ""
	var excess := float(entry.get("amount", 0.0)) - float(entry.get("capacity", 0.0))
	if bool(entry.get("overflowing", false)):
		var text := "%s more than the store-rooms hold lie in the open and waste away day by day." % UIText.amount(maxf(excess, 1.0))
		var remedy := String(OVERFLOW_REMEDY.get(id, ""))
		return text + ((" " + remedy) if remedy != "" else "")
	if float(entry.get("fill", 0.0)) >= NEARLY_FULL:
		return "The store-rooms are nearly full: anything beyond them wastes away."
	return ""


# --- Upkeep --------------------------------------------------------------------------------

static func _army_due(id: String, upkeep: Dictionary) -> float:
	var army: Variant = upkeep.get("army", {})
	return float(army.get(id, 0.0)) if army is Dictionary else 0.0


## Hover-card rows for what the city pays in `id` every day: [{ "text", "value", "tone" }].
static func upkeep_rows(id: String, upkeep: Dictionary) -> Array:
	var rows: Array = []
	if id == "mudbrick" and float(upkeep.get("mudbrick", 0.0)) >= 0.005:
		rows.append({"text": "Building repairs per day", "value": fine_rate(-float(upkeep["mudbrick"])), "tone": "dim"})
	if id == "bitumen" and float(upkeep.get("bitumen", 0.0)) >= 0.005:
		rows.append({"text": "Canal upkeep per day", "value": fine_rate(-float(upkeep["bitumen"])), "tone": "dim"})
	var army := _army_due(id, upkeep)
	if army >= 0.005:
		var caption := "Army upkeep per day"
		if id == "barley":
			caption = "Army rations per day"
		elif id == "silver":
			caption = "Army pay per day"
		rows.append({"text": caption, "value": fine_rate(-army), "tone": "dim"})
	return rows


## Hover-card notes about arrears paid in `id`.
static func upkeep_notes(id: String, upkeep: Dictionary) -> PackedStringArray:
	var notes := PackedStringArray()
	var walls := float(upkeep.get("disrepair", 0.0))
	if id == "mudbrick" and walls >= DISREPAIR_NOTE:
		notes.append("Walls in disrepair: %s. Unplastered walls crumble and stir Unrest; Mudbrick in store repairs them." % _percent(walls))
	var canals := float(upkeep.get("canal_disrepair", 0.0))
	if id == "bitumen" and canals >= DISREPAIR_NOTE:
		var text := "Canals leaking: %s." % _percent(canals)
		var penalty := absf(float(upkeep.get("canal_flow_penalty", 0.0)))
		if penalty >= 0.5:
			text += " They lose %d of the river's flow." % int(round(penalty))
		notes.append(text + " Bitumen in store makes them tight again.")
	var unpaid := int(upkeep.get("army_unpaid_days", 0))
	if unpaid > 0 and _army_due(id, upkeep) > 0.0:
		notes.append("The army has gone unpaid for %s. Unpaid soldiers desert." % UIText.span_text(unpaid))
	return notes


## "" | "warning" | "crisis": whether the chip of resource `id` should carry a warning mark
## for unpaid upkeep. `stock` is what the stores hold of it.
static func upkeep_tone(id: String, upkeep: Dictionary, stock: float) -> String:
	var wear := 0.0
	if id == "mudbrick":
		wear = float(upkeep.get("disrepair", 0.0))
	elif id == "bitumen":
		wear = float(upkeep.get("canal_disrepair", 0.0))
	if wear >= DISREPAIR_CRISIS:
		return "crisis"
	if wear >= DISREPAIR_WARN:
		return "warning"
	var due := _army_due(id, upkeep)
	if int(upkeep.get("army_unpaid_days", 0)) > 0 and due > 0.0 and stock < due:
		return "warning"
	return ""


## One line for the Muster on an unpaid army ("" when it is paid).
static func army_arrears(upkeep: Dictionary) -> String:
	var unpaid := int(upkeep.get("army_unpaid_days", 0))
	if unpaid <= 0:
		return ""
	return "Unpaid for %s: soldiers without pay and rations desert." % UIText.span_text(unpaid)


# --- Bazaar --------------------------------------------------------------------------------

## Whole units one press buys: the usual lot, or what is left in the stall.
static func buy_amount(lot: float, stock: float) -> int:
	if is_inf(stock):
		return maxi(0, _whole(lot))
	return maxi(0, _whole(minf(lot, stock)))


static func buy_label(id: StringName, amount: int, price: float) -> String:
	if amount <= 0:
		return "%s%sthe stall is empty" % [UIText.resource_name(id), UIText.DOT]
	return "Buy %d %s for %d Silver" % [amount, UIText.resource_name(id), int(ceilf(price * float(amount) - 0.0001))]


## What the stall still holds ("" for goods that are never rationed).
static func stall_label(stock: float) -> String:
	if is_inf(stock):
		return ""
	return "%d left" % maxi(0, _whole(stock))
