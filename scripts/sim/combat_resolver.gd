extends RefCounted
## Deterministic four-phase battle of GDD 3.5. Pure static functions: no sim, no nodes; the only
## randomness is the RNG handed to resolve() (four draws, always in the same order, so a battle
## is reproducible for a seed and the number of draws never depends on the armies).
##
## Sides:    { "name": String, "units": { unit id: count },
##             "modifiers": { "power_mult": float, "unit_mult": { unit id: float },
##                            "class_mult": { class: float },
##                            "bonus_power": float, "bonus_name": String } }
##           bonus_power is flat clash strength with no men behind it (allies, an armoury).
## Context:  { "terrain": "plain" | "marsh" | "river", "ramparts": int, "gates": int,
##             "defender_is_city": bool (default: true when there are walls),
##             "rampart_mult": float (rampart_defense_mult),
##             "perspective": "attacker" | "defender" (whose victory `won` reports) }
##
## The four phases (unit stats and my tuning numbers are in data/units.json; the numbers the GDD
## fixes are the constants below):
## 1. Skirmish & Volley. Each side's `ranged` stats (the city also shoots from its rampart
##    towers, and its archers gain from the parapet) wear down the other line before contact.
## 2. Kunga Battle-Cart Shock. `shock` stats charge the other line; -40% in marsh. A phalanx
##    covers itself and what stands behind it: when the receiving side's phalanx share (of its
##    line strength) is >= 35% the charge is blunted; below that the carts also ride down the
##    troops the shield-wall cannot cover.
## 3. Phalanx Clash & Siege. Melee (`attack` for the attacker, `defence` for the defender) under
##    the counter matrix: the part of a unit type pinned by troops that counter it fights at
##    0.75x, the part held by other troops at 1.0x, and the part that faces only its prey (or
##    nobody) at 1.35x. Sappers breach ramparts; what still stands multiplies and adds to the
##    defender.
## 4. Resolution & Enki's Mercy. With R = winner power / loser power:
##    loss_loser = min(0.85, 0.30 + 0.55 * (1 - R^-0.85)), loss_winner = 0.30 * R^-1.35, and
##    40-60% of each side's fallen are wounded instead of dead.
##
## Monotonic by construction: every term of a side's power is non-decreasing in its own units
## and multipliers and non-increasing in the enemy's, so more or better troops (and more
## ramparts for the defender) never lower that side's power margin for the same RNG state.

const ContentDB := preload("res://scripts/sim/content_db.gd")

const COUNTER_BONUS := 1.35
const COUNTER_PENALTY := 0.75
const PHALANX_BLUNT_SHARE := 0.35
const MARSH_SHOCK_MULT := 0.6
const LOSS_BASE := 0.30
const LOSS_SPAN := 0.55
const LOSS_CAP := 0.85
const LOSER_EXPONENT := 0.85
const WINNER_EXPONENT := 1.35
const MERCY_MIN := 0.40
const MERCY_MAX := 0.60
## Power ratio reported when the loser has no strength at all.
const RATIO_MAX := 1000.0

const PHASE_SKIRMISH := "skirmish"
const PHASE_SHOCK := "shock"
const PHASE_CLASH := "clash"
const PHASE_RESOLUTION := "resolution"
const PHASE_NAMES: Dictionary = {
	"skirmish": "Skirmish & Volley",
	"shock": "Kunga Battle-Cart Shock",
	"clash": "Phalanx Clash & Siege",
	"resolution": "Resolution & Enki's Mercy",
}
const EMERGENCY_LEVY_ID := "citizen_levy"

## Unit definitions by id, rebuilt whenever ContentDB hands out a new table.
static var _index: Dictionary = {}
static var _index_source: Dictionary = {}


# --- Data ----------------------------------------------------------------------------------

static func table() -> Dictionary:
	var data: Variant = ContentDB.table("units")
	return data if data is Dictionary else {}


## Tuning numbers of the resolver (data/units.json, "combat").
static func tuning() -> Dictionary:
	return table().get("combat", {})


## The seven recruitable units, in data order.
static func unit_list() -> Array:
	return table().get("units", [])


## Definition of a unit (the seven units plus the emergency citizen levy). Unknown ids get a
## plain one-man line troop so a foreign host can field anything.
static func unit_def(id: String) -> Dictionary:
	var data := table()
	if not is_same(data, _index_source):
		_index_source = data
		_index = {}
		for def: Dictionary in data.get("units", []):
			_index[String(def.get("id", ""))] = def
		var levy: Dictionary = data.get("emergency_levy", {})
		if not levy.is_empty():
			_index[String(levy.get("id", EMERGENCY_LEVY_ID))] = levy
	if _index.has(id):
		return _index[id]
	return {
		"id": id, "name": id.capitalize(), "class": "infantry", "men": 1,
		"stats": {"attack": 1.0, "defence": 1.0}, "terrain": {}, "counters": [],
	}


static func unit_name(id: String) -> String:
	return String(unit_def(id).get("name", id.capitalize()))


static func unit_men(id: String) -> int:
	return maxi(1, int(unit_def(id).get("men", 1)))


## Soldiers in { unit id: count }.
static func men_in(units: Dictionary) -> int:
	var total := 0
	for id: Variant in units:
		total += maxi(0, int(units[id])) * unit_men(String(id))
	return total


# --- Curves --------------------------------------------------------------------------------

## Share of the losing side that falls at power ratio R (winner / loser, >= 1).
static func loser_loss(ratio: float) -> float:
	var r := maxf(1.0, ratio)
	return minf(LOSS_CAP, LOSS_BASE + LOSS_SPAN * (1.0 - pow(r, -LOSER_EXPONENT)))


## Share of the winning side that falls at power ratio R (winner / loser, >= 1).
static func winner_loss(ratio: float) -> float:
	var r := maxf(1.0, ratio)
	return LOSS_BASE * pow(r, -WINNER_EXPONENT)


## How much of the perimeter the walls close, 0..1 with diminishing returns.
static func wall_cover(ramparts: int, gates: int) -> float:
	var rating := wall_rating(ramparts, gates)
	if rating <= 0.0:
		return 0.0
	return 1.0 - exp(-rating / maxf(1.0, float(tuning().get("cover_scale", 48.0))))


static func wall_rating(ramparts: int, gates: int) -> float:
	return float(maxi(0, ramparts)) + float(maxi(0, gates)) * float(tuning().get("gate_weight", 3.0))


# --- Force helpers -------------------------------------------------------------------------

## Strength of a force on the scale raids are rated in: melee (attack or defence) + ranged +
## shock of every unit, with terrain and the side's multipliers, plus its flat bonus.
## role: "attack" | "defence". terrain "" applies no terrain modifiers.
static func nominal_power(units: Dictionary, role: String = "attack", terrain: String = "", modifiers: Dictionary = {}) -> float:
	var p := _profile({"units": units, "modifiers": modifiers}, role, terrain)
	var shock: float = p["shock"]
	if terrain == "marsh":
		shock *= MARSH_SHOCK_MULT
	return float(p["base"]) + float(p["ranged"]) + shock


## Wall-breaking strength of a force.
static func siege_power(units: Dictionary, modifiers: Dictionary = {}) -> float:
	return float(_profile({"units": units, "modifiers": modifiers}, "attack", "")["siege"])


## A host rated exactly `strength` (nominal attack power on `terrain`) made of whole units in
## the proportions of `mix` ({ unit id: share of the strength }; default: data "raid.mix").
## The rounding is evened out with a power multiplier. Returns { "units", "modifiers" } to
## merge into a side.
static func force_of_strength(strength: float, mix: Dictionary = {}, terrain: String = "plain") -> Dictionary:
	var shares: Dictionary = mix
	if shares.is_empty():
		shares = table().get("raid", {}).get("mix", {"levy": 1.0})
	var ids: Array = shares.keys()
	ids.sort()
	var total_share := 0.0
	for id: Variant in ids:
		total_share += maxf(0.0, float(shares[id]))
	var units := {}
	if strength > 0.0 and total_share > 0.0:
		for id: Variant in ids:
			var each := nominal_power({String(id): 1}, "attack", terrain)
			if each <= 0.0:
				continue
			var count := int(roundf(strength * maxf(0.0, float(shares[id])) / total_share / each))
			if count > 0:
				units[String(id)] = count
		if units.is_empty():
			units[String(ids[0])] = 1
	var power := nominal_power(units, "attack", terrain)
	var mult := 1.0 if power <= 0.0 else maxf(0.0, strength) / power
	return {"units": units, "modifiers": {"power_mult": mult}}


# --- The battle ----------------------------------------------------------------------------

## Fights the battle and returns its report:
## {
##   "won": bool (for context.perspective, default the attacker), "attacker_won": bool,
##   "winner": "attacker" | "defender", "terrain": String,
##   "attacker_power", "defender_power": final strengths, "margin": attacker / defender,
##   "power_ratio": R = winner / loser,
##   "attacker", "defender": { "name", "units", "men", "strength" (nominal), "fortune",
##       "loss_share", "mercy_share", "losses": { id: units fallen }, "wounded": { id: units of
##       the fallen that live }, "dead": { id }, "survivors": { id: units unhurt },
##       "men_lost", "men_wounded", "men_dead", "matchups": { id: 0.75..1.35 } },
##   "attacker_losses", "defender_losses", "attacker_wounded", "defender_wounded": the same
##       per-unit dictionaries at the top level,
##   "walls": { "ramparts", "gates", "cover", "manning", "breach", "integrity" },
##   "phases": [ { "id", "name", "attacker_power", "defender_power", "attacker_hit",
##       "defender_hit" (strength knocked out of that side), "attacker_losses",
##       "defender_losses" (men), "text", ...phase details } x 4 ],
##   "rounds": [ four lines ], "text": one-paragraph summary
## }
static func resolve(attacker: Dictionary, defender: Dictionary, context: Dictionary = {}, rng: RandomNumberGenerator = null) -> Dictionary:
	var cfg := tuning()
	var terrain := String(context.get("terrain", "plain"))
	var att := _profile(attacker, "attack", terrain)
	var def := _profile(defender, "defence", terrain)
	var rolls: Array[float] = [0.5, 0.5, 0.5, 0.5]
	if rng != null:
		for i in rolls.size():
			rolls[i] = rng.randf()
	var att_base: float = att["base"]
	var def_base: float = def["base"]

	# Walls. Defenders hold only as much rampart as they can man, so a longer wall never
	# counts for less and a bigger garrison never holds less of it.
	var ramparts := maxi(0, int(context.get("ramparts", 0)))
	var gates := maxi(0, int(context.get("gates", 0)))
	var rating := wall_rating(ramparts, gates)
	if not bool(context.get("defender_is_city", rating > 0.0)):
		rating = 0.0
	var rampart_mult := maxf(0.0, float(context.get("rampart_mult", 1.0)))
	var manned := minf(rating, def_base / maxf(0.001, float(cfg.get("wall_manning_per_rating", 0.3))))
	var manning := 0.0 if rating <= 0.0 else manned / rating
	var cover := 0.0
	if manned > 0.0:
		cover = 1.0 - exp(-manned / maxf(1.0, float(cfg.get("cover_scale", 48.0))))

	# Phase 1: Skirmish & Volley.
	var volley_cap := float(cfg.get("volley_cap", 0.2))
	var towers := float(cfg.get("tower_volley", 0.0)) * cover * rampart_mult
	var att_volley: float = float(att["ranged"]) * (1.0 - float(cfg.get("wall_volley_block", 0.5)) * cover)
	var def_volley: float = float(def["ranged"]) * (1.0 + float(cfg.get("rampart_archer_bonus", 0.5)) * cover) + towers
	var att_hit_1 := minf(def_volley, volley_cap * att_base)
	var def_hit_1 := minf(att_volley, volley_cap * def_base)

	# Phase 2: Kunga Battle-Cart Shock.
	var marsh := terrain == "marsh"
	var att_shock: float = float(att["shock"]) * (MARSH_SHOCK_MULT if marsh else 1.0) \
			* (1.0 - float(cfg.get("wall_shock_block", 0.75)) * cover)
	var def_shock: float = float(def["shock"]) * (MARSH_SHOCK_MULT if marsh else 1.0)
	var on_def := _shock_effect(att_shock, def, cfg)
	var on_att := _shock_effect(def_shock, att, cfg)
	var def_hit_2: float = on_def["damage"]
	var att_hit_2: float = on_att["damage"]

	# Phase 3: Phalanx Clash & Siege.
	var att_clash := _clash_power(att, def)
	var def_clash := _clash_power(def, att)
	var att_net := maxf(0.0, float(att_clash["power"]) - att_hit_1 - att_hit_2)
	var def_net := maxf(0.0, float(def_clash["power"]) - def_hit_1 - def_hit_2)
	var breach := 0.0
	if manned > 0.0:
		var wall_hp := manned * float(cfg.get("wall_hp_per_rating", 1.5)) * maxf(0.01, rampart_mult)
		breach = minf(float(cfg.get("breach_max", 0.8)), float(att["siege"]) / wall_hp)
	var integrity := 1.0 - breach
	var standing := cover * rampart_mult * integrity
	var wall_power := float(cfg.get("wall_power", 0.0)) * standing
	var def_walled := def_net * (1.0 + float(cfg.get("wall_bonus", 0.0)) * standing) + wall_power

	# Phase 4: Resolution & Enki's Mercy.
	var swing := float(cfg.get("fortune", 0.0))
	var att_fortune := 1.0 + swing * (2.0 * rolls[0] - 1.0)
	var def_fortune := 1.0 + swing * (2.0 * rolls[1] - 1.0)
	var att_final := att_net * att_fortune
	var def_final := def_walled * def_fortune
	var attacker_won := att_final > def_final
	var hi := att_final if attacker_won else def_final
	var lo := def_final if attacker_won else att_final
	var ratio := RATIO_MAX if lo <= 0.0 else minf(RATIO_MAX, hi / lo)
	var att_share := winner_loss(ratio) if attacker_won else loser_loss(ratio)
	var def_share := loser_loss(ratio) if attacker_won else winner_loss(ratio)
	var att_mercy := lerpf(MERCY_MIN, MERCY_MAX, rolls[2])
	var def_mercy := lerpf(MERCY_MIN, MERCY_MAX, rolls[3])
	var att_out := _casualties(att, att_share, att_mercy)
	var def_out := _casualties(def, def_share, def_mercy)

	# Which phase the fallen fell in (for the stele replay).
	var clash_weight := float(cfg.get("clash_loss_weight", 0.5))
	var rout := float(cfg.get("rout_loss_share", 0.35))
	var att_weights: Array[float] = [att_hit_1, att_hit_2, def_walled * clash_weight, 0.0]
	var def_weights: Array[float] = [def_hit_1, def_hit_2, att_net * clash_weight, 0.0]
	if attacker_won:
		def_weights[3] = rout * (def_weights[0] + def_weights[1] + def_weights[2])
	else:
		att_weights[3] = rout * (att_weights[0] + att_weights[1] + att_weights[2])
	var att_by_phase := _split(int(att_out["men_lost"]), att_weights)
	var def_by_phase := _split(int(def_out["men_lost"]), def_weights)

	var a_name := String(att["name"])
	var d_name := String(def["name"])
	var phases: Array = []
	var text_1 := "%s loosed arrows and sling-stones worth %s; %s answered with %s" % [
		a_name, _num(att_volley), d_name, _num(def_volley)]
	if towers > 0.0:
		text_1 += ", %s of it from the rampart towers" % _num(towers)
	text_1 += "." if att_volley + def_volley > 0.0 else ". Neither side had archers worth the name."
	phases.append({
		"id": PHASE_SKIRMISH, "name": PHASE_NAMES[PHASE_SKIRMISH],
		"attacker_power": att_volley, "defender_power": def_volley,
		"attacker_hit": att_hit_1, "defender_hit": def_hit_1,
		"attacker_losses": att_by_phase[0], "defender_losses": def_by_phase[0],
		"tower_volley": towers, "text": text_1,
	})
	phases.append({
		"id": PHASE_SHOCK, "name": PHASE_NAMES[PHASE_SHOCK],
		"attacker_power": att_shock, "defender_power": def_shock,
		"attacker_hit": att_hit_2, "defender_hit": def_hit_2,
		"attacker_losses": att_by_phase[1], "defender_losses": def_by_phase[1],
		"marsh": marsh, "marsh_mult": MARSH_SHOCK_MULT if marsh else 1.0,
		"attacker_charge_blunted": on_def["blunted"], "defender_charge_blunted": on_att["blunted"],
		"attacker_phalanx_share": on_att["phalanx_share"], "defender_phalanx_share": on_def["phalanx_share"],
		"text": _shock_text(a_name, d_name, att_shock, def_shock, on_def, on_att, marsh, cover),
	})
	var text_3 := "The lines met: %s pressed with %s against %s" % [a_name, _num(att_net), _num(def_walled)]
	if manned > 0.0:
		if breach > 0.0:
			text_3 += " behind ramparts breached to %d%%" % int(roundf(integrity * 100.0))
		else:
			text_3 += " behind unbroken ramparts"
	text_3 += "." + _matchup_text(a_name, att_clash["factors"]) + _matchup_text(d_name, def_clash["factors"])
	phases.append({
		"id": PHASE_CLASH, "name": PHASE_NAMES[PHASE_CLASH],
		"attacker_power": att_net, "defender_power": def_walled,
		"attacker_hit": 0.0, "defender_hit": 0.0,
		"attacker_losses": att_by_phase[2], "defender_losses": def_by_phase[2],
		"attacker_melee": att_clash["power"], "defender_melee": def_clash["power"],
		"attacker_matchups": att_clash["factors"], "defender_matchups": def_clash["factors"],
		"wall_power": wall_power, "wall_multiplier": 1.0 + float(cfg.get("wall_bonus", 0.0)) * standing,
		"siege_power": att["siege"], "breach": breach, "wall_integrity": integrity,
		"text": text_3,
	})
	var winner_name := a_name if attacker_won else d_name
	var loser_name := d_name if attacker_won else a_name
	var text_4 := "%s broke %s (%s to %s). %s lost %d men, %d of them carried off alive; %s lost %d, %d alive." % [
		winner_name, loser_name, _num(hi), _num(lo),
		a_name, int(att_out["men_lost"]), int(att_out["men_wounded"]),
		d_name, int(def_out["men_lost"]), int(def_out["men_wounded"])]
	phases.append({
		"id": PHASE_RESOLUTION, "name": PHASE_NAMES[PHASE_RESOLUTION],
		"attacker_power": att_final, "defender_power": def_final,
		"attacker_hit": 0.0, "defender_hit": 0.0,
		"attacker_losses": att_by_phase[3], "defender_losses": def_by_phase[3],
		"power_ratio": ratio, "attacker_loss_share": att_share, "defender_loss_share": def_share,
		"attacker_wounded": att_out["men_wounded"], "defender_wounded": def_out["men_wounded"],
		"text": text_4,
	})

	att_out["name"] = a_name
	att_out["strength"] = nominal_power(att["units"], "attack", terrain, att["modifiers"])
	att_out["fortune"] = att_fortune
	att_out["matchups"] = att_clash["factors"]
	def_out["name"] = d_name
	def_out["strength"] = nominal_power(def["units"], "defence", terrain, def["modifiers"])
	def_out["fortune"] = def_fortune
	def_out["matchups"] = def_clash["factors"]
	var rounds: Array = []
	for phase: Dictionary in phases:
		phase["text"] = _settle_names(String(phase["text"]), [a_name, d_name])
		rounds.append("%s: %s" % [phase["name"], phase["text"]])
	var perspective := String(context.get("perspective", "attacker"))
	return {
		"won": attacker_won if perspective != "defender" else not attacker_won,
		"attacker_won": attacker_won,
		"winner": "attacker" if attacker_won else "defender",
		"perspective": perspective,
		"terrain": terrain,
		"attacker_power": att_final, "defender_power": def_final,
		"margin": RATIO_MAX if def_final <= 0.0 else minf(RATIO_MAX, att_final / def_final),
		"power_ratio": ratio,
		"attacker": att_out, "defender": def_out,
		"attacker_losses": att_out["losses"], "defender_losses": def_out["losses"],
		"attacker_wounded": att_out["wounded"], "defender_wounded": def_out["wounded"],
		"walls": {
			"ramparts": ramparts, "gates": gates, "cover": cover, "manning": manning,
			"breach": breach, "integrity": integrity,
		},
		"phases": phases,
		"rounds": rounds,
		"text": " ".join(PackedStringArray(rounds)),
	}


# --- Internals -----------------------------------------------------------------------------

## Per-unit strengths of a side in its role: rows sorted by unit id (so sums never depend on
## dictionary order) and totals.
static func _profile(side: Dictionary, role: String, terrain: String) -> Dictionary:
	var mods: Dictionary = side.get("modifiers", {})
	var power_mult := maxf(0.0, float(mods.get("power_mult", 1.0)))
	var unit_mults: Dictionary = mods.get("unit_mult", {})
	var class_mults: Dictionary = mods.get("class_mult", {})
	var raw: Dictionary = side.get("units", {})
	var ids: Array = []
	for id: Variant in raw:
		if int(raw[id]) > 0:
			ids.append(String(id))
	ids.sort()
	var rows: Array = []
	var units := {}
	var bonus := maxf(0.0, float(mods.get("bonus_power", 0.0)))
	var base := bonus
	var ranged := 0.0
	var shock := 0.0
	var siege := 0.0
	var shield := 0.0
	var men := 0
	for id: String in ids:
		var def := unit_def(id)
		var count := int(raw.get(id, raw.get(StringName(id), 0)))
		var stats: Dictionary = def.get("stats", {})
		var mult := power_mult * maxf(0.0, float(unit_mults.get(id, 1.0))) \
				* maxf(0.0, float(class_mults.get(String(def.get("class", "")), 1.0)))
		var ground := 1.0
		if terrain != "":
			ground = maxf(0.0, float(def.get("terrain", {}).get(terrain, 1.0)))
		var melee := float(stats.get("attack" if role == "attack" else "defence", 0.0)) * count * mult * ground
		var row := {
			"id": id, "count": count, "men": count * maxi(1, int(def.get("men", 1))),
			"melee": melee,
			"ranged": float(stats.get("ranged", 0.0)) * count * mult * ground,
			"shock": float(stats.get("shock", 0.0)) * count * mult,
			"siege": float(stats.get("siege", 0.0)) * count * mult,
			"counters": def.get("counters", []),
			"shield": bool(def.get("shield_wall", false)),
		}
		rows.append(row)
		units[id] = count
		base += melee
		ranged += float(row["ranged"])
		shock += float(row["shock"])
		siege += float(row["siege"])
		men += int(row["men"])
		if row["shield"]:
			shield += melee
	return {
		"name": String(side.get("name", "The attackers" if role == "attack" else "The defenders")),
		"rows": rows, "units": units, "modifiers": mods, "bonus": bonus,
		"base": base, "ranged": ranged, "shock": shock, "siege": siege, "shield": shield, "men": men,
	}


## What a charge of strength `shock` does to the line of `target`: the blunted share always
## lands; the rest lands only on troops the shield-wall cannot cover.
static func _shock_effect(shock: float, target: Dictionary, cfg: Dictionary) -> Dictionary:
	var base: float = target["base"]
	var shield: float = target["shield"]
	var share := 0.0 if base <= 0.0 else shield / base
	var blunted := share >= PHALANX_BLUNT_SHARE - 0.000000001
	var exposed := 0.0
	if not blunted:
		exposed = maxf(0.0, (base - shield) - shield * (1.0 - PHALANX_BLUNT_SHARE) / PHALANX_BLUNT_SHARE)
	var blunt := float(cfg.get("shock_blunted", 0.4))
	var damage := blunt * shock + (1.0 - blunt) * minf(shock, float(cfg.get("shock_exposed_factor", 0.5)) * exposed)
	damage = minf(damage, float(cfg.get("shock_cap", 0.3)) * base)
	return {"damage": maxf(0.0, damage), "blunted": blunted, "phalanx_share": share, "exposed": exposed}


## Melee strength of `own` against `enemy` under the counter matrix. For every unit type the
## share of the line the enemy can pin with its counters fights at 0.75x, the share other
## enemy troops can hold at 1.0x, the rest (facing only prey, or nobody) at 1.35x.
static func _clash_power(own: Dictionary, enemy: Dictionary) -> Dictionary:
	var total: float = own["base"]
	var factors := {}
	if total <= 0.0:
		return {"power": 0.0, "factors": factors}
	var edge := COUNTER_BONUS - 1.0
	var drop := 1.0 - COUNTER_PENALTY
	var enemy_total: float = enemy["base"]
	var power := 0.0
	for row: Dictionary in own["rows"]:
		var holders: float = enemy["bonus"]
		var hunters := 0.0
		for other: Dictionary in enemy["rows"]:
			if (other["counters"] as Array).has(row["id"]):
				hunters += float(other["melee"])
				holders += float(other["melee"])
			elif not (row["counters"] as Array).has(other["id"]):
				holders += float(other["melee"])
		var factor := COUNTER_BONUS - edge * minf(1.0, holders / total) - drop * minf(1.0, hunters / total)
		factors[row["id"]] = factor
		power += float(row["melee"]) * factor
	power += float(own["bonus"]) * (COUNTER_BONUS - edge * minf(1.0, enemy_total / total))
	return {"power": power, "factors": factors}


## Units fallen, wounded and unhurt for a loss share of the whole side.
static func _casualties(profile: Dictionary, loss_share: float, mercy: float) -> Dictionary:
	var rows: Array = profile["rows"]
	var exact: Array[float] = []
	for row: Dictionary in rows:
		exact.append(float(row["count"]) * clampf(loss_share, 0.0, 1.0))
	var fallen := _round_shares(exact)
	var losses := {}
	var wounded := {}
	var dead := {}
	var survivors := {}
	var units := {}
	var men_lost := 0
	var men_wounded := 0
	for i in rows.size():
		var row: Dictionary = rows[i]
		var id := String(row["id"])
		var count := int(row["count"])
		var lost := mini(count, fallen[i])
		var lo := ceili(MERCY_MIN * lost - 0.000001)
		var hi := floori(MERCY_MAX * lost + 0.000001)
		var alive := int(roundf(lost * mercy))
		if lo <= hi:
			alive = clampi(alive, lo, hi)
		var men_each := int(row["men"]) / maxi(1, count)
		units[id] = count
		losses[id] = lost
		wounded[id] = alive
		dead[id] = lost - alive
		survivors[id] = count - lost
		men_lost += lost * men_each
		men_wounded += alive * men_each
	return {
		"units": units, "men": int(profile["men"]),
		"loss_share": loss_share, "mercy_share": mercy,
		"losses": losses, "wounded": wounded, "dead": dead, "survivors": survivors,
		"men_lost": men_lost, "men_wounded": men_wounded, "men_dead": men_lost - men_wounded,
	}


## Rounds a list of non-negative amounts to whole numbers that add up to the rounded total
## (largest remainders first, earlier entries win ties).
static func _round_shares(exact: Array[float]) -> Array[int]:
	var out: Array[int] = []
	var sum := 0.0
	var floor_sum := 0
	for value in exact:
		out.append(int(floorf(value)))
		floor_sum += int(floorf(value))
		sum += value
	var extra := int(roundf(sum)) - floor_sum
	while extra > 0:
		var best := -1
		var best_rest := 0.000001
		for i in exact.size():
			var rest := exact[i] - float(out[i])
			if rest > best_rest:
				best = i
				best_rest = rest
		if best < 0:
			break
		out[best] += 1
		extra -= 1
	return out


## Splits `total` men over phases in proportion to `weights`.
static func _split(total: int, weights: Array[float]) -> Array[int]:
	var sum := 0.0
	for w in weights:
		sum += maxf(0.0, w)
	var exact: Array[float] = []
	for i in weights.size():
		if sum > 0.0:
			exact.append(float(total) * maxf(0.0, weights[i]) / sum)
		else:
			exact.append(float(total) if i == 2 else 0.0)
	var out := _round_shares(exact)
	var given := 0
	for n in out:
		given += n
	out[2] += total - given
	return out


static func _shock_text(a_name: String, d_name: String, att_shock: float, def_shock: float,
		on_def: Dictionary, on_att: Dictionary, marsh: bool, cover: float) -> String:
	if att_shock <= 0.0 and def_shock <= 0.0:
		return "No battle-carts took the field."
	var parts: PackedStringArray = []
	if att_shock > 0.0:
		parts.append(_charge_text(a_name, d_name, att_shock, on_def, cover > 0.0))
	if def_shock > 0.0:
		parts.append(_charge_text(d_name, a_name, def_shock, on_att, false))
	if marsh:
		parts.append("The marsh dragged at every wheel (-40%).")
	return " ".join(parts)


static func _charge_text(charger: String, target: String, shock: float, effect: Dictionary, walled: bool) -> String:
	var text := "%s drove their battle-carts (%s) at %s" % [charger, _num(shock), target]
	if walled:
		text += " under the walls"
	if effect["blunted"]:
		text += ", and the charge was blunted on a shield-wall that was %d%% of the line." % int(roundf(float(effect["phalanx_share"]) * 100.0))
	else:
		text += ", riding down the troops no shield-wall covered (phalanx %d%% of the line)." % int(roundf(float(effect["phalanx_share"]) * 100.0))
	return text


## Names the unit types that fought at a clear advantage or disadvantage.
static func _matchup_text(side_name: String, factors: Dictionary) -> String:
	var strong: PackedStringArray = []
	var weak: PackedStringArray = []
	for id: Variant in factors:
		if float(factors[id]) >= 1.15:
			strong.append(unit_name(String(id)))
		elif float(factors[id]) <= 0.9:
			weak.append(unit_name(String(id)))
	var text := ""
	if not strong.is_empty():
		text += " %s: %s fought at an advantage." % [side_name, ", ".join(strong)]
	if not weak.is_empty():
		text += " %s: %s were overmatched." % [side_name, ", ".join(weak)]
	return text


static func _num(value: float) -> String:
	return str(int(roundf(value)))


## Side names such as "The city" are written for the start of a sentence; inside one they
## take a small "the" ("at the city", not "at The city").
static func _settle_names(text: String, names: Array) -> String:
	var out := text
	for name: String in names:
		if not name.begins_with("The "):
			continue
		var from := 0
		while true:
			var at := out.find(name, from)
			if at < 0:
				break
			var before := out.substr(0, at).strip_edges(false, true)
			if before != "" and not (before.ends_with(".") or before.ends_with("!") or before.ends_with("?")):
				out = out.substr(0, at) + "t" + out.substr(at + 1)
			from = at + name.length()
	return out
