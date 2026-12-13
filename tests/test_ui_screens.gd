extends "res://tests/test_case.gd"
## Headless checks for the pure helpers behind the strategy screens, the main menu and the
## end-of-campaign stele: launch arguments, wording, chronicle grouping, the omens strip,
## the reign summary, the map preview and the guarded sim integrations.
## (Scripts that talk to autoloads are covered by the scene checks in tests/scenes/.)

const UIText := preload("res://scripts/ui/ui_text.gd")
const UITheme := preload("res://scripts/ui/ui_theme.gd")
const UIIcons := preload("res://scripts/ui/ui_icons.gd")
const UISession := preload("res://scripts/ui/ui_session.gd")
const ReignSummary := preload("res://scripts/ui/reign_summary.gd")
const ChronicleScreen := preload("res://scripts/ui/chronicle_screen.gd")
const EventsStrip := preload("res://scripts/ui/events_strip.gd")
const CourtPanel := preload("res://scripts/ui/court_panel.gd")
const MapPreview := preload("res://scripts/ui/map_preview.gd")
const PauseLock := preload("res://scripts/ui/pause_lock.gd")
const ToolController := preload("res://scripts/ui/tool_controller.gd")
const InputActions := preload("res://scripts/autoload/input_actions.gd")
const GameSim := preload("res://scripts/sim/game_sim.gd")
const BasinGrid := preload("res://scripts/sim/basin_grid.gd")
const MapGenerator := preload("res://scripts/sim/map_generator.gd")
const Deities := preload("res://scripts/sim/deities.gd")


## Stand-in for a sim that offers the announced placement advice.
class AdvisingSim extends RefCounted:
	func placement_warning(_type: StringName, x: int, _y: int, _rot: int) -> String:
		return "No water reaches this terrace." if x > 10 else ""


func _sim(seed_value: int = 5, deity: StringName = &"enki") -> GameSim:
	var sim := GameSim.new()
	sim.new_campaign(seed_value, deity, &"bend_of_uruk")
	return sim


# --- Launch arguments ----------------------------------------------------------------------

func test_launch_args_default_to_the_menu() -> void:
	var plain := UISession.parse_launch_args(PackedStringArray())
	check(not plain["skip_menu"], "a plain launch shows the menu")
	check_eq(plain["deity"], &"enki")
	check_eq(plain["map"], MapGenerator.MAP_IDS[0])
	check_eq(plain["seed"], 1)
	check(not UISession.parse_launch_args(PackedStringArray(["--days=200", "--ruler", "--seed=9"]))["skip_menu"], "sim args alone do not skip the menu")


func test_launch_args_skip_for_screenshots() -> void:
	var shot := UISession.parse_launch_args(PackedStringArray(["--shot=/tmp/a.png", "--frames=40", "--days=2160", "--ruler"]))
	check(shot["skip_menu"], "tools/shot.sh lands in the world")
	check(not UISession.parse_launch_args(PackedStringArray(["--shot=/tmp/a.png", "--menu"]))["skip_menu"], "--menu keeps a screenshot run on the menu")
	check(not UISession.parse_launch_args(PackedStringArray(["--menu", "--shot=/tmp/a.png"]))["skip_menu"], "argument order does not matter")
	var chosen := UISession.parse_launch_args(PackedStringArray(["--skip-menu", "--deity=utu", "--map=marshes_of_eridu", "--seed=42"]))
	check(chosen["skip_menu"], "--skip-menu skips")
	check_eq(chosen["deity"], &"utu")
	check_eq(chosen["map"], &"marshes_of_eridu")
	check_eq(chosen["seed"], 42)
	var bogus := UISession.parse_launch_args(PackedStringArray(["--skip-menu", "--deity=zeus", "--map=atlantis"]))
	check_eq(bogus["deity"], &"enki", "unknown deities fall back")
	check_eq(bogus["map"], MapGenerator.MAP_IDS[0], "unknown maps fall back")


func test_session_mailbox_is_taken_once() -> void:
	UISession.take_toasts()
	UISession.push_toast(&"good", "Loaded Autosave.")
	var first := UISession.take_toasts()
	check_eq(first.size(), 1)
	check_eq(UISession.take_toasts().size(), 0, "toasts are delivered once")
	UISession.menu_entry = &"new_reign"
	check_eq(UISession.take_menu_entry(), &"new_reign")
	check_eq(UISession.take_menu_entry(), &"", "the menu entry is consumed")


# --- Wording -------------------------------------------------------------------------------

func test_spans_dates_and_ages() -> void:
	check_eq(UIText.span_text(0), "0 days")
	check_eq(UIText.span_text(1), "1 day")
	check_eq(UIText.span_text(359), "359 days")
	check_eq(UIText.span_text(360), "1 year")
	check_eq(UIText.span_text(720), "2 years")
	check_eq(UIText.span_text(760), "2 yr 40 d")
	check_eq(UIText.span_text(-5), "0 days", "negative spans clamp")
	check_eq(UIText.date_text(0), "Year 1, day 1")
	check_eq(UIText.date_text(765), "Year 3, day 46")
	check_eq(UIText.ago_text(0, 1000), "", "unknown times say nothing")
	check_eq(UIText.ago_text(1000, 1030), "just now")
	check_eq(UIText.ago_text(1000, 1000 + 600), "10 min ago")
	check_eq(UIText.ago_text(1000, 1000 + 7200), "2 h ago")
	check_eq(UIText.ago_text(1000, 1000 + 86400), "yesterday")
	check_eq(UIText.ago_text(1000, 1000 + 86400 * 3), "3 days ago")


func test_save_slot_names() -> void:
	check_eq(UIText.slot_from_name("  Enki year 12  "), "Enki_year_12")
	check_eq(UIText.slot_from_name("../../etc/passwd"), "etcpasswd", "path characters are dropped")
	check_eq(UIText.slot_from_name("a   b"), "a_b", "runs of spaces collapse")
	check_eq(UIText.slot_from_name("!!!"), "", "nothing usable gives an empty name")
	check(UIText.slot_from_name("x".repeat(80)).length() <= 32, "names are capped")
	check_eq(UIText.slot_title("quicksave"), "Quicksave")
	check_eq(UIText.slot_title("autosave"), "Autosave")
	check_eq(UIText.slot_title("Enki_year_12"), "Enki year 12")
	var summary := UIText.slot_summary({"year": 12, "act": 2, "map": "bend_of_uruk", "population": 340}, "Enki")
	check(summary.contains("Year 12") and summary.contains("Act II") and summary.contains("Enki") and summary.contains("The Bend of Uruk") and summary.contains("340 citizens"), "slot summary names year, act, patron, valley and people: " + summary)


func test_maps_kinds_and_events_have_words_and_icons() -> void:
	for map_id in MapGenerator.MAP_IDS:
		check(UIText.MAPS.has(map_id), "map %s has a card text" % map_id)
		check(UIText.map_name(map_id) != String(map_id).capitalize() or UIText.MAPS.has(map_id), "map %s has a name" % map_id)
	check_eq(UIText.map_name(&"lost_valley"), "Lost Valley")
	# Every kind the sim writes into the chronicle (grep add_chronicle in scripts/sim).
	for kind in ["act", "event", "omen", "ending", "decree", "tech", "petition", "battle", "ark",
			"diplomacy", "expedition", "monument", "famine", "army", "defeat"]:
		check(UIText.CHRONICLE_KINDS.has(kind), "chronicle kind %s has its own entry" % kind)
		check(UIIcons.has_icon(UIText.chronicle_icon(kind)), "chronicle kind %s has an icon" % kind)
		check(UIText.chronicle_label(kind) != "", "chronicle kind %s has a label" % kind)
		check(ReignSummary.KIND_WEIGHT.has(kind), "chronicle kind %s is weighed for the stele" % kind)
	check_eq(UIText.chronicle_icon("diplomacy"), &"diplomacy")
	check_eq(UIText.chronicle_icon("expedition"), &"expedition")
	check_eq(UIText.chronicle_label("diplomacy"), "Envoys and treaties")
	check_eq(UIText.chronicle_label("expedition"), "Expedition")
	check_eq(UIText.chronicle_icon("something_new"), &"event", "unknown kinds fall back to the horn")
	check_eq(UIText.chronicle_label("something_new"), "Something New")
	var crescent := UIIcons.moon_points(Vector2(10.5, 13), 8.0)
	check(not Geometry2D.triangulate_polygon(crescent).is_empty(), "the omen crescent is a drawable outline")
	var sim := _sim()
	for def: Dictionary in sim.timeline.all_events():
		var id := String(def.get("id", ""))
		check(UIIcons.has_icon(UIText.event_icon(id)), "event %s has an icon" % id)
	for id: String in UIText.MAJOR_EVENTS:
		check(not sim.timeline.event_def(StringName(id)).is_empty(), "major event %s exists in data/events.json" % id)
		check([&"crisis", &"lapis", &"gold"].has(UIText.MAJOR_EVENTS[id][1]), "major event %s has a banner tone" % id)
	check(UIText.is_major_event("great_deluge") and not UIText.is_major_event("first_dilmun_sail"), "only the great events raise the banner")
	check_eq(UIText.stance_label("harsh"), "The hard road")
	check_eq(UIText.stance_label("humane"), "The open hand")
	for deity in Deities.ids():
		check(UIIcons.has_icon(StringName("deity_" + String(deity))), "deity %s has an emblem" % deity)
	for id in [&"decree", &"chronicle", &"menu", &"lock", &"check", &"seal", &"crown", &"drought", &"deluge", &"storm"]:
		check(UIIcons.has_icon(id), "icon %s exists" % id)


func test_theme_has_the_screen_variations() -> void:
	var theme := UITheme.theme()
	for variation in [&"TitleButton", &"ClayButton", &"LapisPanel", &"PagePanel", &"StelePanel", &"InsetPanel", &"ScreenPanel"]:
		check(theme.get_type_variation_base(variation) != &"", "theme variation %s is registered" % variation)
		check(not ClassDB.class_exists(variation), "variation %s does not shadow an engine class" % variation)


func test_court_keys_do_not_collide_with_other_bindings() -> void:
	var keys := {}
	for entry in CourtPanel.KEYS:
		check(not keys.has(entry["key"]), "court key %s is used once" % OS.get_keycode_string(entry["key"]))
		keys[entry["key"]] = true
		check(UIIcons.has_icon(entry["icon"]), "court key %s has an icon" % entry["id"])
		for action: StringName in InputActions.KEY_ACTIONS:
			check(not (InputActions.KEY_ACTIONS[action] as Array).has(entry["key"]), "%s is free of global binding %s" % [OS.get_keycode_string(entry["key"]), action])


# --- Chronicle -----------------------------------------------------------------------------

func test_chronicle_groups_by_year_newest_first() -> void:
	var chronicle := [
		{"day": 0, "kind": "act", "text": "a"},
		{"day": 10, "kind": "event", "text": "b"},
		{"day": 400, "kind": "decree", "text": "c"},
		{"day": 2000, "kind": "omen", "text": "d"},
		{"day": 2100, "kind": "battle", "text": "e"},
	]
	var groups := ChronicleScreen.group_by_year(chronicle)
	check_eq(groups.size(), 3)
	check_eq(int(groups[0]["year"]), 6)
	check_eq(String(groups[0]["entries"][0]["text"]), "e", "newest entry first")
	check_eq(String(groups[0]["entries"][1]["text"]), "d")
	check_eq(int(groups[1]["year"]), 2)
	check_eq(int(groups[2]["year"]), 1)
	check_eq((groups[2]["entries"] as Array).size(), 2)
	check_eq(ChronicleScreen.group_by_year([]).size(), 0)
	check_eq(ChronicleScreen.act_of_year(1), 1)
	check_eq(ChronicleScreen.act_of_year(8), 1)
	check_eq(ChronicleScreen.act_of_year(9), 2)
	check_eq(ChronicleScreen.act_of_year(21), 3)
	check_eq(ChronicleScreen.act_of_year(40), 4)
	check_eq(ChronicleScreen.act_of_year(5, [1, 4]), 2, "act years can come from data")


# --- Omens strip ---------------------------------------------------------------------------

func test_events_strip_lists_research_events_and_omens() -> void:
	var sim := _sim(5, &"utu")
	check_eq(EventsStrip.entries_for(null).size(), 0)
	for entry: Dictionary in EventsStrip.entries_for(sim):
		check(entry["kind"] != "research", "nothing to study and no Insight: no research chip")
	sim.add_resource(&"insight", 25.0)
	var nudge := EventsStrip.research_entry(sim, sim.techs)
	var researchable := ""
	for def: Dictionary in sim.techs.all_techs():
		if researchable == "" and sim.techs.can_research(sim, StringName(String(def["id"]))):
			researchable = String(def["id"])
	if researchable == "":
		check(nudge.is_empty(), "no nudge when nothing can be studied")
	else:
		check_eq(String(nudge.get("title", "")), "No tablet chosen", "idle Insight nudges the player")
		check_eq(nudge.get("tone"), &"warning")
		check(sim.techs.start_research(sim, StringName(researchable)), "research starts")
		var chip := EventsStrip.research_entry(sim, sim.techs)
		check_eq(String(chip.get("id", "")), researchable)
		check_eq(String(chip.get("key", "")), "research")
		check(String(chip.get("detail", "")).ends_with("%"), "the chip shows progress")
		check_eq(String(EventsStrip.entries_for(sim)[0]["kind"]), "research", "research comes first")

	check(sim.timeline.start_event(sim, &"gu_edin_drought"), "the drought can be started")
	var found := {}
	for entry: Dictionary in EventsStrip.entries_for(sim):
		found[entry["key"]] = entry
	check(found.has("event:gu_edin_drought"), "the active event is listed")
	var drought: Dictionary = found.get("event:gu_edin_drought", {})
	check_eq(drought.get("tone"), &"crisis", "great events are crisis-toned")
	check_eq(drought.get("icon"), &"drought")
	check(int(drought.get("days_left", 0)) > 0, "the chip counts the days left")
	for entry: Dictionary in EventsStrip.entries_for(sim):
		check(UIIcons.has_icon(entry["icon"]), "chip %s has an icon" % entry["key"])
		check(String(entry["title"]) != "", "chip %s has a title" % entry["key"])


# --- Reign summary -------------------------------------------------------------------------

func test_reign_summary_of_a_short_reign() -> void:
	var sim := _sim(21, &"inanna")
	for i in 400:
		sim.step_day()
	var dilemma := ""
	var option := ""
	sim.decrees.next_available_day = 0
	for def: Dictionary in sim.decrees.all_dilemmas():
		for opt: Dictionary in def.get("options", []):
			if dilemma == "" and sim.decrees.why_not(sim, StringName(String(def["id"])), StringName(String(opt["id"]))) == "":
				dilemma = String(def["id"])
				option = String(opt["id"])
	check(dilemma != "" and sim.decrees.enact(sim, StringName(dilemma), StringName(option)), "a decree is carved")
	sim.end_campaign(&"defeat_unrest")
	var summary := ReignSummary.build(sim, 9999)
	check_eq(summary["outcome"], "defeat_unrest")
	check(not summary["victory"], "a defeat is not a victory")
	check(String(summary["title"]) != "", "the ending has a title")
	check(not (summary["text"] as Array).is_empty(), "the ending has closing lines")
	check_eq(summary["deity"], "inanna")
	check_eq(summary["deity_name"], "Inanna")
	check_eq(summary["map_name"], "The Bend of Uruk")
	check_eq(summary["seed"], 21)
	check_eq(summary["years"], 2, "day 400 is in the second year")
	check_eq(summary["peak_population"], 9999, "the tracked peak is used when it is higher")
	check_eq((summary["decrees"] as Array).size(), 1)
	var carved: Dictionary = summary["decrees"][0]
	check_eq(carved["dilemma"], dilemma)
	check_eq(carved["option"], option)
	check(String(carved["option_name"]) != "" and String(carved["dilemma_name"]) != "", "decrees are named")
	check(["harsh", "humane"].has(carved["stance"]), "the chosen side is recorded")
	check_eq(summary["techs_count"], (summary["techs"] as Array).size())
	check(String(summary["id"]).begins_with("21|inanna|bend_of_uruk|defeat_unrest|"), "the id identifies the reign")
	check(ReignSummary.byline(summary).contains("Inanna"), "the byline names the patron")
	check_eq(ReignSummary.build(sim)["peak_population"], int(sim.population), "without a tracked peak the current population stands in")
	check(ReignSummary.build(null).is_empty(), "no sim, no summary")
	# The archive stores it as JSON.
	var round_trip: Variant = JSON.parse_string(JSON.stringify(summary))
	check(round_trip is Dictionary and String(round_trip["id"]) == String(summary["id"]), "the summary survives JSON")


func test_notable_lines_are_few_weighted_and_in_order() -> void:
	var chronicle: Array = []
	for i in 30:
		chronicle.append({"day": i * 100, "kind": "tech", "text": "teaching %s" % char(97 + i)})
	chronicle.append({"day": 1600, "kind": "battle", "text": "the raid"})
	chronicle.append({"day": 1900, "kind": "battle", "text": "the raid"})
	chronicle.append({"day": 1550, "kind": "battle", "text": "the raid"})
	chronicle.append({"day": 250, "kind": "event", "text": "the sail"})
	chronicle.append({"day": 3000, "kind": "ending", "text": "the end"})
	var lines := ReignSummary.notable(chronicle, 5)
	check_eq(lines.size(), 5)
	var texts: Array = []
	var last_year := 0
	for line: Dictionary in lines:
		texts.append(line["text"])
		check(int(line["year"]) >= last_year, "lines are in chronological order")
		last_year = int(line["year"])
	check(texts.has("the raid") and texts.has("the sail"), "battles and events are kept before lesser lines")
	check(not texts.has("the end"), "the ending line is shown elsewhere")
	check_eq(texts.count("the raid"), 1, "a repeated line is quoted once")
	check_eq(ReignSummary.notable([], 5).size(), 0)
	check(ReignSummary.notable(chronicle).size() <= ReignSummary.MAX_NOTABLE, "the default limit holds")


# --- Map preview ---------------------------------------------------------------------------

func test_map_preview_paints_every_valley() -> void:
	for map_id in MapGenerator.MAP_IDS:
		var grid := BasinGrid.new()
		MapGenerator.generate(grid, map_id, 3)
		var image := MapPreview.render(grid, 2, false)
		check_eq(image.get_size(), Vector2i(BasinGrid.SIZE * 2, BasinGrid.SIZE * 2))
		var river_pixels := 0
		for y in BasinGrid.SIZE:
			for x in BasinGrid.SIZE:
				if grid.is_river(x, y):
					var c := image.get_pixel(x * 2, y * 2)
					if c.b > c.r and c.b > c.g:
						river_pixels += 1
		check(river_pixels > 20, "%s: the river is painted blue (%d tiles)" % [map_id, river_pixels])
		var shares := MapPreview.shares(grid)
		var total := float(shares["marsh"]) + float(shares["terrace"]) + float(shares["high"]) + float(shares["river"])
		check_near(total, 1.0, 0.001, "%s: shares cover the valley" % map_id)
		var marked := MapPreview.render(grid, 2)
		var start := MapGenerator.start_tile(grid)
		check_eq(marked.get_pixel(start.x * 2 + 1, start.y * 2 + 1).to_html(false), MapPreview.START.to_html(false), "%s: the first hearth is marked" % map_id)
	var a := BasinGrid.new()
	var b := BasinGrid.new()
	MapGenerator.generate(a, MapGenerator.MAP_IDS[0], 1)
	MapGenerator.generate(b, MapGenerator.MAP_IDS[0], 2)
	check(MapPreview.render(a, 1).get_data() != MapPreview.render(b, 1).get_data(), "different seeds paint different valleys")


# --- Pause lock ----------------------------------------------------------------------------

func test_pause_lock_tracks_holders_in_any_order() -> void:
	# No SimClock in --script mode: the lock still tracks who holds it.
	PauseLock.reset()
	var book := RefCounted.new()
	var tablet := RefCounted.new()
	check(not PauseLock.is_held())
	PauseLock.acquire(book)
	PauseLock.acquire(tablet)
	PauseLock.acquire(book)
	check(PauseLock.holds(book) and PauseLock.holds(tablet))
	PauseLock.release(book)
	check(PauseLock.is_held() and not PauseLock.holds(book), "one release leaves the other holder")
	PauseLock.release(tablet)
	check(not PauseLock.is_held(), "the last release frees the lock")
	PauseLock.acquire(book)
	PauseLock.forget(book)
	check(not PauseLock.is_held(), "a forgotten holder does not keep the lock")
	PauseLock.release(tablet)
	check(not PauseLock.is_held(), "releasing without holding is harmless")


# --- Guarded sim integrations ----------------------------------------------------------------

func test_placement_warning_is_optional() -> void:
	var sim := _sim()
	check_eq(ToolController.placement_warning_text(null, &"house", 1, 1, 0), "")
	if not sim.has_method(&"placement_warning"):
		check_eq(ToolController.placement_warning_text(sim, &"house", 1, 1, 0), "", "a sim without advice gives none")
	var advising := AdvisingSim.new()
	check_eq(ToolController.placement_warning_text(advising, &"barley_terrace", 20, 5, 0), "No water reaches this terrace.")
	check_eq(ToolController.placement_warning_text(advising, &"barley_terrace", 2, 5, 0), "")


func test_dry_canal_reason_reaches_the_tooltip() -> void:
	var dry := {"elevation": 2, "canal": BasinGrid.Canal.CANAL, "water_flow": 0.0, "dry_reason": "The intake lies below this terrace: water never climbs."}
	var lines := ToolController.describe_tile(dry)
	var texts: Array = []
	for line: Array in lines:
		texts.append(line[0])
	check(texts.has(dry["dry_reason"]), "the dry reason is shown on a dry canal")
	check(lines.size() <= 7, "the tooltip stays short")
	var wet := dry.duplicate()
	wet["water_flow"] = 40.0
	texts.clear()
	for line: Array in ToolController.describe_tile(wet):
		texts.append(line[0])
	check(not texts.has(dry["dry_reason"]), "a flowing canal shows no dry reason")
	var plain := {"elevation": 2, "canal": BasinGrid.Canal.CANAL, "water_flow": 0.0}
	check(ToolController.describe_tile(plain).size() >= 2, "tiles without the optional key still describe themselves")
