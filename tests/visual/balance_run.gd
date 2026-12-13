extends SceneTree
## Balance harness: plays whole campaigns with scripted rulers and prints a compact table.
##
##   godot --headless --path . --script res://tests/visual/balance_run.gd -- [options]
##
## Options (comma-separated lists run every combination):
##   --rulers=idle,minimal,ziggurat,ark   idle | minimal | town (the plain test ruler) |
##                                        ziggurat | ark | both | ark_petition | none (competent, no goal)
##   --seeds=1,2,3   --maps=bend_of_uruk   --deities=enki
##   --farms=rotate  farm policy of the competent rulers: rotate | intensive | balanced
##   --decrees=salinity_policy:double_crop_extraction,...   decree choices that differ from the default
##   --years=40      --every=5 (table row every N years)   --quiet (one summary line per run)
##   --notices       print crisis notices as they happen
##
## Columns: year, citizens/housing, barley stock (smoothed net per day), mudbrick stock (net),
## bitumen, cedar, bronze, silver, devotion, unrest, farms, mean farm salinity %, share of
## farmland past the ruined threshold %, ziggurat tier, Me tablets.

const GameSim := preload("res://scripts/sim/game_sim.gd")
const BasinGrid := preload("res://scripts/sim/basin_grid.gd")
const BuildingInstance := preload("res://scripts/sim/building_instance.gd")
const Ruler := preload("res://tests/visual/balance_ruler.gd")
const Town := preload("res://tests/test_economy_town.gd")
const Conditions := preload("res://scripts/sim/conditions.gd")

const TRACKED: Array[String] = ["barley", "mudbrick", "bitumen", "cedar", "bronze", "silver", "insight"]

var _summaries: Array[String] = []


func _initialize() -> void:
	var opt := {
		"rulers": "idle,minimal,ziggurat,ark", "seeds": "1", "maps": "bend_of_uruk", "deities": "enki",
		"farms": "rotate", "decrees": "", "years": "40", "every": "5",
	}
	var quiet := false
	var notices := false
	for arg: String in OS.get_cmdline_user_args():
		if arg == "--quiet":
			quiet = true
		elif arg == "--notices":
			notices = true
		elif arg.begins_with("--") and arg.contains("="):
			opt[arg.substr(2, arg.find("=") - 2)] = arg.substr(arg.find("=") + 1)
	var began := Time.get_ticks_msec()
	for map_id: String in String(opt["maps"]).split(","):
		for deity: String in String(opt["deities"]).split(","):
			for seed_text: String in String(opt["seeds"]).split(","):
				for ruler: String in String(opt["rulers"]).split(","):
					for farms: String in String(opt["farms"]).split(","):
						_run(ruler, int(seed_text), StringName(map_id), StringName(deity), StringName(farms),
								String(opt["decrees"]), int(opt["years"]), int(opt["every"]), quiet, notices)
	print("")
	print("== Summary ==")
	for line in _summaries:
		print(line)
	print("(%.1f s)" % (float(Time.get_ticks_msec() - began) / 1000.0))
	quit(0)


func _run(ruler_id: String, seed_value: int, map_id: StringName, deity: StringName, farms: StringName,
		decrees: String, years: int, every: int, quiet: bool, notices: bool) -> void:
	var sim := GameSim.new()
	sim.new_campaign(seed_value, deity, map_id)
	var ruler: Variant
	if ruler_id == "town":
		ruler = Town.new(sim)
	else:
		var r := Ruler.new(sim)
		r.farm_policy = farms
		match ruler_id:
			"idle":
				r.skill = &"idle"
			"minimal":
				r.skill = &"minimal"
			"ark_petition":
				r.goal = &"ark"
				r.use_ark_petition = true
			_:
				r.goal = StringName(ruler_id)
		for pair: String in decrees.split(",", false):
			var parts := pair.split(":")
			if parts.size() == 2:
				r.decree_overrides[parts[0]] = parts[1]
		ruler = r
	var title := "%s | seed %d | %s | %s | farms %s" % [ruler_id, seed_value, map_id, deity, farms]
	if not quiet:
		print("")
		print("=== %s ===" % title)
		print("  yr  pop/cap    barley(net/d)   brick(net/d)  bitu cedar bronz silvr  dev unr farms salt% ruin% zig me")
	var stats := {
		"first_famine": -1, "hungry_days": 0, "strike_days": 0, "peak_pop": 0,
		"produced": {}, "consumed": {}, "lost": {}, "spent": {}, "gifts": {},
	}
	if notices:
		sim.notice.connect(func(kind: StringName, text: String) -> void:
			if kind == &"crisis":
				print("      [y%.1f] %s" % [float(sim.day) / 360.0, text]))
	var last_day := years * GameSim.DAYS_PER_YEAR
	while sim.outcome == &"" and sim.day < last_day:
		var before := {}
		for id in TRACKED:
			before[id] = sim.resource(StringName(id))
		ruler.play_day()
		# Everything that moved the stores apart from production and daily consumption:
		# construction and purchases (spent), petitions, refunds and spoils (gifts).
		for id in TRACKED:
			var other: float = sim.resource(StringName(id)) - float(before[id]) \
					- float(sim.day_produced.get(id, 0.0)) + float(sim.day_consumed.get(id, 0.0))
			if other < -0.0001:
				stats["spent"][id] = float(stats["spent"].get(id, 0.0)) - other
			elif other > 0.0001:
				stats["gifts"][id] = float(stats["gifts"].get(id, 0.0)) + other
		if sim.hunger > 0.0:
			stats["hungry_days"] += 1
			if int(stats["first_famine"]) < 0:
				stats["first_famine"] = sim.day
		if sim.is_striking():
			stats["strike_days"] += 1
		stats["peak_pop"] = maxi(int(stats["peak_pop"]), sim.population)
		for id in TRACKED:
			stats["produced"][id] = float(stats["produced"].get(id, 0.0)) + float(sim.day_produced.get(id, 0.0))
			stats["consumed"][id] = float(stats["consumed"].get(id, 0.0)) + float(sim.day_consumed.get(id, 0.0))
		var lost: Variant = sim.get("day_lost")
		if lost is Dictionary:
			for id: Variant in lost:
				stats["lost"][String(id)] = float(stats["lost"].get(String(id), 0.0)) + float(lost[id])
		if not quiet and sim.day % (every * GameSim.DAYS_PER_YEAR) == 0:
			print(_row(sim))
	if not quiet and sim.day % (every * GameSim.DAYS_PER_YEAR) != 0:
		print(_row(sim))
	var outcome := String(sim.outcome) if sim.outcome != &"" else "running"
	var famine := "none" if int(stats["first_famine"]) < 0 else "y%.1f" % (float(stats["first_famine"]) / 360.0)
	var summary := "%-58s -> %-16s y%4.1f  peak pop %3d  famine %s, %d hungry days, %d strike days" % [
		title, outcome, float(sim.day) / 360.0, int(stats["peak_pop"]), famine, int(stats["hungry_days"]), int(stats["strike_days"])]
	_summaries.append(summary)
	if quiet:
		print(summary)
		return
	print("  -> %s on day %d (year %.1f); first famine %s; %d hungry days; %d strike days; peak pop %d" % [
		outcome, sim.day, float(sim.day) / 360.0, famine, int(stats["hungry_days"]), int(stats["strike_days"]), int(stats["peak_pop"])])
	var flows := "  made/used daily/spent on works/left:"
	for id in ["barley", "mudbrick", "bitumen", "cedar", "bronze", "silver"]:
		flows += " %s %d/%d/%d/%d" % [id, int(stats["produced"].get(id, 0.0)), int(stats["consumed"].get(id, 0.0)),
				int(stats["spent"].get(id, 0.0)), int(sim.resource(StringName(id)))]
		if stats["lost"].has(id):
			flows += " (lost %d)" % int(stats["lost"][id])
		flows += ";"
	print(flows)
	if ruler is Ruler:
		var marks := "  milestones:"
		for m: Array in ruler.milestones:
			marks += " y%.1f %s;" % [float(m[0]) / 360.0, String(m[1])]
		print(marks)
	var flags: Array[String] = []
	for flag: String in ["raid_repelled", "walls_breached", "ark_unlocked", "ark_launched", "cedar_route_open", "ziggurat_complete"]:
		if Conditions.flag(sim, flag):
			flags.append(flag)
	var army := ""
	if sim.military != null and sim.military.has_method(&"soldiers_total"):
		army = "; soldiers %d, ramparts %d" % [int(sim.military.soldiers_total()), sim.buildings_of_type(&"rampart").size()]
		if sim.military.get("battles_won") != null:
			army += ", battles won %d lost %d" % [int(sim.military.battles_won), int(sim.military.battles_lost)]
	print("  flags: %s; techs %d; decrees %d; buildings %d%s" % [", ".join(flags), sim.techs.researched.size(), sim.decrees.enacted.size(), sim.buildings.size(), army])


func _row(sim: GameSim) -> String:
	var farms := sim.buildings_of_type(&"barley_terrace")
	var salt := 0.0
	var tiles := 0
	for b: BuildingInstance in farms:
		var r := b.rect(b.definition())
		for ty in range(r.position.y, r.end.y):
			for tx in range(r.position.x, r.end.x):
				salt += sim.grid.salinity[BasinGrid.idx(tx, ty)]
				tiles += 1
	var mean_salt := 0.0 if tiles == 0 else salt / float(tiles)
	return "  %2d  %3d/%-4d %6d(%+6.2f) %6d(%+5.2f) %5d %5d %5d %5d  %3d %3d %4d %5.0f %5.0f %3d %2d" % [
		sim.day / GameSim.DAYS_PER_YEAR, sim.population, sim.housing_capacity(),
		int(sim.resource(&"barley")), sim.resource_rate(&"barley"),
		int(sim.resource(&"mudbrick")), sim.resource_rate(&"mudbrick"),
		int(sim.resource(&"bitumen")), int(sim.resource(&"cedar")), int(sim.resource(&"bronze")), int(sim.resource(&"silver")),
		int(sim.devotion), int(sim.unrest), farms.size(), mean_salt * 100.0,
		sim.Economy.salt_ruined_share(sim) * 100.0, sim.ziggurat_level(), Conditions.me_tablets(sim)]
