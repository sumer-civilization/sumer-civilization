extends "res://tests/test_economy_town.gd"
## Scripted sovereign for the balance harness (tests/visual/balance_run.gd): the test ruler of
## tests/test_economy_town.gd grown into a whole-campaign player. It still only uses the
## public GameSim API. Skill levels:
##   idle       never does anything (petitions time out)
##   minimal    canal, terraces, one kiln and huts; first option of every petition
##   competent  full city: industry, knowledge, trade, monument or Ark, walls, decrees,
##              research, sensible petition answers, farm rotation, Act IV evacuation
## Everything newer than the first economy module is reached through has_method / data
## lookups so the same script can measure an older sim.

const NarrativeDirector := preload("res://scripts/sim/narrative_director.gd")
const ContentDB := preload("res://scripts/sim/content_db.gd")

## What a petition option's outcomes are worth to this ruler, per unit.
const RESOURCE_VALUE := {
	"barley": 0.08, "mudbrick": 0.12, "bitumen": 0.4, "copper": 1.0, "tin": 1.2,
	"bronze": 3.0, "silver": 0.6, "cedar": 3.0, "insight": 0.5,
}
const RESEARCH_COMMON: Array[String] = [
	"shaduf_water_lifts", "standardized_shekel_weights", "star_chart_weather_omens", "granary_ledgers",
	"baked_brick_levees", "temple_medicine", "deep_drainage_channels", "copper_spearheads",
	"votive_battle_steles", "dilmun_navigation_charts", "mastery_of_the_me", "close_order_phalanx_drill",
	"clay_contract_law", "tin_bronze_alloying", "ark_hull_waterproofing", "kunga_hybrid_breeding",
]
const RESEARCH_ARK: Array[String] = [
	"shaduf_water_lifts", "baked_brick_levees", "standardized_shekel_weights", "deep_drainage_channels",
	"star_chart_weather_omens", "ark_hull_waterproofing", "temple_medicine", "votive_battle_steles",
	"mastery_of_the_me", "granary_ledgers", "dilmun_navigation_charts", "copper_spearheads",
	"close_order_phalanx_drill", "clay_contract_law", "tin_bronze_alloying", "kunga_hybrid_breeding",
]
## dilemma id -> preferred option id, in the order the ruler reaches for the stylus.
const DECREES: Array = [
	["deluge_preparation", "barge_of_all_reeds"], ["scribal_schooling", "open_edubba"],
	["labor_mandate", "temple_guild_wages"], ["salinity_policy", "enkis_fallow_ordinance"],
	["foreign_quarter", "merchants_karum"], ["water_crisis", "sacred_water_sharing"],
	["granary_tithe", "palace_granary"], ["debt_justice", "amargi"], ["levy_law", "volunteer_levy"],
]

var skill: StringName = &"competent"
## &"ziggurat" | &"ark" | &"none"
var goal: StringName = &"ziggurat"
## &"rotate" (Intensive, then Balanced, Fallow Flush when salty) | &"intensive" | &"balanced"
var farm_policy: StringName = &"rotate"
## Decree options this ruler prefers over DECREES: dilemma id -> option id.
var decree_overrides: Dictionary = {}
## Take the stopgap Ark petition instead of building the Great Barge.
var use_ark_petition: bool = false
## Milestones for the harness: [[day, text]]
var milestones: Array = []

var _zig_site := Rect2i()
var _zig_tier_seen: int = 0
var _barge_seen: int = 0
var _wall_ring: Array[Vector2i] = []


func _init(p_sim: GameSim = null) -> void:
	super(p_sim)
	if sim != null:
		_zig_site = MapGenerator.ziggurat_site(sim.grid)


func play_day() -> void:
	if sim.outcome != &"":
		return
	match skill:
		&"idle":
			sim.step_day()
		&"minimal":
			if not sim.narrative.active_petition.is_empty():
				_answer_default()
			if sim.day % 5 == 0:
				decide()
			sim.step_day()
		_:
			if not sim.narrative.active_petition.is_empty():
				_answer_petition()
			if sim.day % 5 == 0:
				decide()
			sim.step_day()
			_watch()


func decide() -> void:
	ambitious = false
	super.decide()
	if skill == &"minimal":
		return
	_manage_farms()
	_build_city()
	_monument()
	_ark()
	_defense()
	_evacuate()
	_upgrade_houses()
	_trade()
	_research()
	_decree()


# --- City ----------------------------------------------------------------------------------

func _count(type: StringName) -> int:
	return sim.buildings_of_type(type).size()


func _built(type: StringName) -> int:
	var n := 0
	for b: BuildingInstance in sim.buildings_of_type(type):
		if b.is_operational():
			n += 1
	return n


func _has_def(type: StringName) -> bool:
	return not ContentDB.building(type).is_empty()


## Builds one more `type` near the village while fewer than `count` stand.
func _want(type: StringName, count: int, radius: int = 28) -> bool:
	if _count(type) >= count or _sites() >= 3:
		return false
	return build(type, start, radius, true) > 0


func _build_city() -> void:
	var pop := sim.population
	var fed: bool = sim.food_days() > 45.0
	# More workshops only while their goods are short (full stores are wasted labour).
	if _room_left(&"bitumen") > 0.4:
		_want(&"reed_yard", int(pop >= 50) + int(pop >= 110) + int(pop >= 200) + int(_wants_ark() and sim.year() >= 18), 40)
	if not fed:
		return
	if _room_left(&"mudbrick") > 0.4:
		_want(&"kiln", 1 + int(pop >= 70) + int(pop >= 120) + int(pop >= 180) + int(pop >= 260))
	_want(&"edubba", int(pop >= 45) + int(pop >= 100) + int(pop >= 170))
	_want(&"quay", int(pop >= 60) + int(pop >= 150), 44)
	_want(&"foundry", int(pop >= 80 and _built(&"quay") > 0))
	_want(&"brewery", int(pop >= 60 and sim.food_days() > 120.0) + int(pop >= 220))
	_want(&"infirmary", int(pop >= 90) + int(pop >= 260))
	if _has_def(&"granary") and sim.has_method(&"storage_capacity"):
		var room: float = sim.storage_capacity(&"barley")
		var wanted := sim.ration_need() * (240.0 if sim.year() >= 26 else 150.0)
		if sim.resource(&"barley") > room * 0.85 and room < wanted and sim.resource_rate(&"barley") > 0.0:
			_want(&"granary", _count(&"granary") + 1)
	# Before the Deluge: grow more than the town eats and fill the stores.
	harvest_margin = 1.6 if sim.year() >= 28 and _room_left(&"barley") > 0.05 else 1.25


## Share (0..1) of the store-room for `id` that is still empty (1.0 when it is unlimited).
func _room_left(id: StringName) -> float:
	if not sim.has_method(&"storage_capacity"):
		return 1.0
	var room: float = sim.storage_capacity(id)
	if is_inf(room) or room <= 0.0:
		return 1.0
	return clampf(1.0 - sim.resource(id) / room, 0.0, 1.0)


## Next purchase the ruler is saving for: { resource id: amount } ({} when nothing).
func _saving() -> Dictionary:
	for b: BuildingInstance in sim.buildings_of_type(&"ziggurat"):
		if b.is_built() and not b.upgrading and b.level < _tier_goal():
			return sim.upgrade_cost(b.id)
	return {}


func _tier_goal() -> int:
	return 7 if goal == &"ziggurat" or goal == &"both" else 3


func _wants_ark() -> bool:
	return goal == &"ark" or goal == &"both"


func _upgrade_houses() -> void:
	var reserve := 150.0 + 0.5 * float(_saving().get("mudbrick", 0.0))
	if sim.resource(&"mudbrick") < reserve:
		return
	for b: BuildingInstance in sim.buildings_of_type(&"house"):
		if sim.can_upgrade(b.id)["ok"]:
			sim.upgrade_building(b.id)
			return


func _monument() -> void:
	var zigs := sim.buildings_of_type(&"ziggurat")
	if zigs.is_empty():
		if sim.population < 55 or _zig_site.size.x <= 0:
			return
		if sim.can_place(&"ziggurat", _zig_site.position.x, _zig_site.position.y)["ok"]:
			sim.place_building(&"ziggurat", _zig_site.position.x, _zig_site.position.y)
		return
	var z: BuildingInstance = zigs[0]
	if z.level < _tier_goal() and sim.can_upgrade(z.id)["ok"]:
		sim.upgrade_building(z.id)


func _defense() -> void:
	var military: Variant = sim.get("military")
	if military != null and military.has_method(&"defense_strength"):
		_muster(military)
		return
	# Placeholder military: a wall before the story raid of Act III.
	if sim.year() < 22 or sim.resource(&"mudbrick") < 80.0 or sim.flags.has("raid_repelled") or sim.flags.has("walls_breached"):
		return
	_raise_walls(40)


## Keeps the city's rated defence above the strongest raid a neighbour could send this act:
## walls first (they cost bricks, not people), then soldiers, the best the city can equip.
func _muster(military: Variant) -> void:
	if sim.year() < 4 or sim.flags.get("ark_launched", false):
		return
	var threat := _raid_threat() * 1.25
	if float(military.defense_strength(sim)) >= threat:
		return
	if sim.resource(&"mudbrick") >= 120.0 and _count(&"rampart") < 44 and _sites() < 4:
		if _raise_walls(44) > 0:
			return
	# Soldiers only from hands the fields and workshops can spare.
	if int(military.soldiers_total()) >= int(float(sim.population) * 0.10) or sim.food_days() < 60.0 or sim.workforce_idle() < 4:
		return
	for unit: StringName in [&"phalanx", &"archer", &"levy"]:
		if military.can_recruit(sim, unit, 2)["ok"]:
			military.recruit(sim, unit, 2)
			return


## Strength of the strongest raid any city of the plain could send in this act.
func _raid_threat() -> float:
	var threat := 0.0
	if ResourceLoader.exists("res://scripts/sim/rival_raids.gd") and ResourceLoader.exists("res://scripts/sim/region_data.gd"):
		var raids: Variant = load("res://scripts/sim/rival_raids.gd")
		var data: Variant = load("res://scripts/sim/region_data.gd")
		for city_id: Variant in data.city_ids():
			threat = maxf(threat, float(raids.city_strength(sim, String(city_id))))
	return threat


## Places up to four more pieces of the wall ring (gates while bronze allows). Returns how many.
func _raise_walls(limit: int) -> int:
	if _wall_ring.is_empty():
		for r in [9, 10, 11]:
			for d in range(-r, r + 1):
				for tile: Vector2i in [Vector2i(d, -r), Vector2i(d, r), Vector2i(-r, d), Vector2i(r, d)]:
					_wall_ring.append(start + tile)
	var walls := _count(&"rampart")
	var gates := _count(&"lapis_gate")
	var placed := 0
	for tile: Vector2i in _wall_ring:
		if placed >= 4:
			break
		if gates < 4 and sim.resource(&"bronze") >= 2.0 and sim.can_place(&"lapis_gate", tile.x, tile.y)["ok"]:
			sim.place_building(&"lapis_gate", tile.x, tile.y)
			gates += 1
			placed += 1
		elif walls < limit and sim.can_place(&"rampart", tile.x, tile.y)["ok"]:
			sim.place_building(&"rampart", tile.x, tile.y)
			walls += 1
			placed += 1
	return placed


# --- Farms ---------------------------------------------------------------------------------

## From year 30 a tower-builder plans for the Deluge: only terraces on elevation 2 and above
## count (the marsh and the low fields drown years earlier), and new ones are planted up
## there. A barge-builder sails before the high terraces matter and keeps farming as before.
const DELUGE_PLANNING_YEAR := 30


func _plans_high_farms() -> bool:
	return sim.year() >= DELUGE_PLANNING_YEAR and not _wants_ark()


func _harvest() -> float:
	if not _plans_high_farms():
		return super._harvest()
	var total := 0.0
	for b: BuildingInstance in sim.buildings_of_type(&"barley_terrace"):
		if _elevation_of(b) < 2:
			continue
		if b.is_built():
			total += float(sim.building_report(b.id)["produces"].get("barley", 0.0))
		else:
			total += sim.estimate_farm_yield(b.x, b.y)
	return total


func _build_farm(min_yield: float) -> bool:
	if not _plans_high_farms():
		return super._build_farm(min_yield)
	var best := Vector2i(-1, -1)
	var best_yield := min_yield
	for y in BasinGrid.SIZE:
		for x in BasinGrid.SIZE:
			var info: Dictionary = sim.tile_info(x, y)
			if int(info["elevation"]) < 2 or int(info["moisture"]) <= 0 or int(info["building_id"]) != 0:
				continue
			if absi(x - start.x) + absi(y - start.y) > 40 or not sim.can_place(&"barley_terrace", x, y)["ok"]:
				continue
			var grows := sim.estimate_farm_yield(x, y)
			if grows > best_yield:
				best_yield = grows
				best = Vector2i(x, y)
	if best.x < 0:
		return false
	return sim.place_building(&"barley_terrace", best.x, best.y) > 0


func _farm_salinity(b: BuildingInstance) -> float:
	var r := b.rect(b.definition())
	var total := 0.0
	for ty in range(r.position.y, r.end.y):
		for tx in range(r.position.x, r.end.x):
			total += float(sim.tile_info(tx, ty)["salinity"])
	return total / float(maxi(1, r.size.x * r.size.y))


func _manage_farms() -> void:
	var farms := sim.buildings_of_type(&"barley_terrace")
	if farms.is_empty():
		return
	var fallow := 0
	for b: BuildingInstance in farms:
		if b.farm_mode == BasinGrid.FarmMode.FALLOW:
			fallow += 1
	for b: BuildingInstance in farms:
		var mode := b.farm_mode
		match farm_policy:
			&"intensive":
				mode = BasinGrid.FarmMode.INTENSIVE
			&"balanced":
				mode = BasinGrid.FarmMode.BALANCED
			_:
				var salt := _farm_salinity(b)
				if b.farm_mode == BasinGrid.FarmMode.FALLOW:
					if salt <= 0.10 or sim.food_days() < 40.0:
						mode = BasinGrid.FarmMode.BALANCED
				elif salt >= 0.32 and sim.food_days() > 120.0 and (fallow + 1) * 4 <= farms.size():
					mode = BasinGrid.FarmMode.FALLOW
					fallow += 1
				elif salt >= 0.18:
					mode = BasinGrid.FarmMode.BALANCED
				else:
					mode = BasinGrid.FarmMode.INTENSIVE
		if mode != b.farm_mode:
			sim.set_farm_mode(b.id, mode)


# --- The Great Barge -----------------------------------------------------------------------

func _ark() -> void:
	if not _wants_ark() or use_ark_petition or not sim.has_method(&"building_actions") or not _has_def(&"great_barge"):
		return
	if not sim.flags.get("ark_unlocked", false) or sim.flags.get("ark_launched", false):
		return
	var barges := sim.buildings_of_type(&"great_barge")
	if barges.is_empty():
		if not sim.can_afford(sim.building_cost(&"great_barge")):
			return
		var site := _barge_site()
		if site.z >= 0:
			sim.place_building(&"great_barge", site.x, site.y, site.z)
		else:
			_clear_slip()
		return
	var b: BuildingInstance = barges[0]
	if not b.is_built():
		return
	for action: Dictionary in sim.building_actions(b.id):
		if String(action["id"]) == "launch" and action["enabled"]:
			sim.perform_building_action(b.id, &"launch")


## (x, y, rot) of a slip for the Great Barge, preferring ground the water reaches late;
## z = -1 when no bank will take it.
func _barge_site() -> Vector3i:
	var best := Vector3i(-1, -1, -1)
	var best_score := -INF
	for rot in 2:
		for y in BasinGrid.SIZE:
			for x in BasinGrid.SIZE:
				if not sim.can_place(&"great_barge", x, y, rot)["ok"]:
					continue
				var elevation := int(sim.tile_info(x, y)["elevation"])
				# The middle terrace is best: afloat in year 38, flooded only after that.
				var score := float([0, 80, 40][clampi(elevation, 0, 2)]) - float(absi(x - start.x) + absi(y - start.y))
				if score > best_score:
					best_score = score
					best = Vector3i(x, y, rot)
	return best


## Every bank is built over: pulls down the few walls, huts or terraces that stand on the
## cheapest level 6 x 3 stretch of bank so the barge can be laid down there next.
func _clear_slip() -> void:
	const EXPENDABLE: Array[StringName] = [&"rampart", &"barley_terrace", &"house", &"granary", &"kiln", &"reed_yard", &"brewery"]
	var size := BuildingInstance.rotated_footprint(ContentDB.building(&"great_barge"), 0)
	var best: Array = []
	var best_score := INF
	for rot in 2:
		var w := size.x if rot == 0 else size.y
		var h := size.y if rot == 0 else size.x
		for y in BasinGrid.SIZE - h + 1:
			for x in BasinGrid.SIZE - w + 1:
				var elevation := int(sim.tile_info(x, y)["elevation"])
				if elevation > 2:
					continue
				var blockers := {}
				var ok := true
				var bank := false
				for ty in range(y, y + h):
					for tx in range(x, x + w):
						var info: Dictionary = sim.tile_info(tx, ty)
						if int(info["elevation"]) != elevation or info["is_river"] or int(info["canal"]) != 0 or float(info["flood_depth"]) > 0.0:
							ok = false
							break
						var id := int(info["building_id"])
						if id != 0:
							var other: BuildingInstance = sim.building(id)
							if other == null or not EXPENDABLE.has(other.type):
								ok = false
								break
							blockers[id] = true
						for n: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
							if sim.tile_info(tx + n.x, ty + n.y).get("is_river", false):
								bank = true
					if not ok:
						break
				if not ok or not bank or blockers.is_empty():
					continue
				var score := float(blockers.size()) * 10.0 + float([30, 0, 12][elevation])
				if score < best_score:
					best_score = score
					best = blockers.keys()
	for id: int in best:
		sim.demolish(id)


# --- Act IV --------------------------------------------------------------------------------

func _elevation_of(b: BuildingInstance) -> int:
	return int(sim.tile_info(b.x, b.y)["elevation"])


## Nearest tile to the ziggurat mound of elevation >= `min_elevation` where `type` fits.
func _high_spot(type: StringName, min_elevation: int) -> Vector2i:
	var def := ContentDB.building(type)
	var size := BuildingInstance.rotated_footprint(def, 0)
	var near := _zig_site.get_center() if _zig_site.size.x > 0 else start
	var best := Vector2i(-1, -1)
	var best_d := 1 << 30
	for y in BasinGrid.SIZE - size.y + 1:
		for x in BasinGrid.SIZE - size.x + 1:
			var d := absi(x - near.x) + absi(y - near.y)
			if d >= best_d or int(sim.tile_info(x, y)["elevation"]) < min_elevation:
				continue
			if sim.can_place(type, x, y)["ok"]:
				best = Vector2i(x, y)
				best_d = d
	return best


func _evacuate() -> void:
	if not sim.flags.get("deluge_warned", false) or sim.flags.get("ark_launched", false):
		return
	if _sites() >= 4:
		return
	var high_room := 0
	var high_grain := 0
	for b: BuildingInstance in sim.buildings.values():
		if _elevation_of(b) < 3:
			continue
		if b.type == &"house":
			high_room += 30  # counted at its final tier: the huts are raised as bricks allow
		elif b.type == &"granary":
			high_grain += 1
	if high_room < sim.population + 10 and sim.resource(&"mudbrick") >= 15.0:
		var spot := _high_spot(&"house", 3)
		if spot.x >= 0:
			sim.place_building(&"house", spot.x, spot.y)
	# Grain for the last years goes up to the mound: the terraces drown one after another.
	if _has_def(&"granary") and sim.has_method(&"storage_capacity"):
		var need := sim.ration_need() * 480.0
		var per := float(ContentDB.building(&"granary").get("storage", {}).get("barley", 800.0))
		if float(high_grain) * per < need and sim.resource(&"mudbrick") >= 80.0:
			var spot := _high_spot(&"granary", 3)
			if spot.x >= 0:
				sim.place_building(&"granary", spot.x, spot.y)


# --- Trade, research, decrees --------------------------------------------------------------

func _needs(id: String) -> float:
	var need := float(_saving().get(id, 0.0))
	if _wants_ark() and sim.flags.get("ark_unlocked", false) and _has_def(&"great_barge") and not sim.flags.get("ark_launched", false):
		var def := ContentDB.building(&"great_barge")
		if _count(&"great_barge") == 0:
			need += float(def.get("cost", {}).get(id, 0.0)) * sim.mod(&"ark_cost_mult")
		need += float(def.get("materials", {}).get(id, 0.0)) * sim.mod(&"ark_cost_mult") * 0.25
	return need


func _trade() -> void:
	if _built(&"quay") > 0:
		var silver: float = sim.resource(&"silver")
		if _built(&"foundry") > 0:
			for id: StringName in [&"copper", &"tin"]:
				if sim.resource(id) < 6.0 and silver >= sim.market_price(id) * 5.0 + 15.0:
					if sim.buy_resource(id, 5.0):
						silver = sim.resource(&"silver")
		if sim.flags.get("cedar_route_open", false) and sim.resource(&"cedar") < _needs("cedar"):
			var reserve := float(_saving().get("silver", 0.0)) + 20.0
			if silver >= sim.market_price(&"cedar") * 5.0 + reserve:
				sim.buy_resource(&"cedar", 5.0)
	_voyages()


## Sends whatever the regional layer offers (trade voyages and expeditions), if it exists yet.
func _voyages() -> void:
	var region: Variant = sim.region
	if region == null or sim.day % 30 != 0 or not region.has_method(&"all_destinations"):
		return
	for dest: Variant in region.all_destinations(sim):
		if not (dest is Dictionary) or not dest.get("available", false):
			continue
		var id := StringName(dest.get("id", ""))
		if region.can_send_expedition(sim, id, {}).get("ok", false):
			region.send_expedition(sim, id, {})
			return


func _research() -> void:
	if sim.techs.current != &"":
		return
	for id: String in (RESEARCH_ARK if _wants_ark() else RESEARCH_COMMON):
		if sim.techs.can_research(sim, StringName(id)):
			sim.techs.start_research(sim, StringName(id))
			return


func _decree() -> void:
	if not sim.decrees.can_enact(sim):
		return
	for pair: Array in DECREES:
		var dilemma := StringName(pair[0])
		var option := StringName(decree_overrides.get(pair[0], pair[1]))
		if option == &"skip":
			continue
		if dilemma == &"deluge_preparation" and not _wants_ark() and not decree_overrides.has(pair[0]):
			continue  # a tower-builder leaves the barge clause uncarved
		if dilemma == &"water_crisis" and not sim.flags.get("event_gu_edin_drought", false):
			continue  # kept for the drought
		if sim.decrees.can_enact_option(sim, dilemma, option) and sim.decrees.enact(sim, dilemma, option):
			milestones.append([sim.day, "decree %s" % option])
			return


# --- Petitions -----------------------------------------------------------------------------

func _answer_petition() -> void:
	var petition: Dictionary = sim.narrative.active_petition
	var id := String(petition.get("id", ""))
	var def := NarrativeDirector.petition_def(id)
	var options: Array = petition.get("options", [])
	var defs: Array = def.get("options", [])
	if id == "great_barge_launch" and not (_wants_ark() and use_ark_petition):
		for i in defs.size():
			if defs[i].get("default", false):
				sim.narrative.resolve(sim, i)
				return
	if id == "great_barge_launch":
		for i in mini(options.size(), defs.size()):
			if defs[i].get("effects", {}).get("flags", {}).get("ark_launched", false) and options[i].get("available", true):
				sim.narrative.resolve(sim, i)
				milestones.append([sim.day, "barge launched by petition"])
				return
	var best := -1
	var best_score := -INF
	for i in options.size():
		if not options[i].get("available", true) or i >= defs.size():
			continue
		var score := _option_score(defs[i])
		if score > best_score:
			best_score = score
			best = i
	if best >= 0:
		sim.narrative.resolve(sim, best)


## The minimal ruler waves every petition through with its default ("not now") answer.
func _answer_default() -> void:
	var options: Array = sim.narrative.active_petition.get("options", [])
	var defs: Array = NarrativeDirector.petition_def(String(sim.narrative.active_petition.get("id", ""))).get("options", [])
	for i in mini(options.size(), defs.size()):
		if defs[i].get("default", false) and options[i].get("available", true):
			sim.narrative.resolve(sim, i)
			return


func _option_score(opt: Dictionary) -> float:
	var score := _effects_score(opt.get("effects", {}))
	var rolls: Array = opt.get("rolls", [])
	if not rolls.is_empty():
		var total := 0.0
		var weight := 0.0
		for roll: Dictionary in rolls:
			var w := float(roll.get("weight", 1.0))
			total += _effects_score(roll.get("effects", {})) * w
			weight += w
		if weight > 0.0:
			score += total / weight
	return score


func _effects_score(effects: Dictionary) -> float:
	var score := 0.0
	var res: Dictionary = effects.get("resources", {})
	for id: Variant in res:
		score += float(res[id]) * float(RESOURCE_VALUE.get(String(id), 0.2))
	score += float(effects.get("devotion", 0.0)) * 2.0
	score -= float(effects.get("unrest", 0.0)) * 2.5
	score += float(effects.get("population", 0.0)) * (0.4 if sim.food_days() > 60.0 else -0.4)
	score += float(effects.get("me_tablets", 0.0)) * (150.0 if _wants_ark() else 20.0)
	var flags: Dictionary = effects.get("flags", {})
	for flag: Variant in flags:
		if String(flag) in ["cedar_route_open", "dilmun_charter", "defended_nippur", "widow_son_scribe", "kish_alliance", "flank_guarded", "levy_raised", "anzu_slain"]:
			score += 40.0
	var mods: Dictionary = effects.get("modifiers", {})
	for source: Variant in mods:
		if mods[source] is Dictionary:
			for key: Variant in mods[source]:
				var value := float(mods[source][key])
				if String(key).ends_with("_cost_mult"):
					score += (1.0 - value) * 40.0
				elif String(key).ends_with("_mult") and not String(key).begins_with("salinity") and not String(key).begins_with("ration") and not String(key).begins_with("unrest"):
					score += (value - 1.0) * 60.0
	if effects.has("raid"):
		score -= 30.0
	return score


# --- Milestones ----------------------------------------------------------------------------

func _watch() -> void:
	var tier: int = sim.ziggurat_level()
	if tier != _zig_tier_seen:
		_zig_tier_seen = tier
		milestones.append([sim.day, "ziggurat tier %d" % tier])
	var barges := sim.buildings_of_type(&"great_barge")
	var stage := 0
	if not barges.is_empty():
		stage = 2 if barges[0].is_built() else 1
	if sim.flags.get("ark_launched", false):
		stage = 3
	if stage != _barge_seen:
		_barge_seen = stage
		milestones.append([sim.day, ["", "barge laid down", "barge built", "barge launched"][stage]])
