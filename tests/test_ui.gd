extends "res://tests/test_case.gd"
## Headless checks for the pure parts of the UI: wording / number formatting, tool geometry,
## icon coverage, hotkey tables and the theme.

const UIText := preload("res://scripts/ui/ui_text.gd")
const UITheme := preload("res://scripts/ui/ui_theme.gd")
const UIIcons := preload("res://scripts/ui/ui_icons.gd")
const ToolController := preload("res://scripts/ui/tool_controller.gd")
const BuildDock := preload("res://scripts/ui/build_dock.gd")
const InputActions := preload("res://scripts/autoload/input_actions.gd")
const ContentDB := preload("res://scripts/sim/content_db.gd")
const GameSim := preload("res://scripts/sim/game_sim.gd")
const BasinGrid := preload("res://scripts/sim/basin_grid.gd")


func test_roman_numerals_and_acts() -> void:
	check_eq(UIText.roman(1), "I")
	check_eq(UIText.roman(4), "IV")
	check_eq(UIText.roman(9), "IX")
	check_eq(UIText.roman(40), "XL")
	check_eq(UIText.act_name(1), "Dawn of the Reeds")
	check_eq(UIText.act_name(4), "The Seven-Day Deluge")
	check(UIText.act_title(2).begins_with("Act II"), "act title starts with the roman numeral")
	check(UIText.act_title(2).ends_with("Bronze & Rivalry"), "act title ends with the act name")
	check_eq(UIText.act_name(99), "The Seven-Day Deluge", "out-of-range acts clamp")


func test_amount_and_rate_formatting() -> void:
	check_eq(UIText.amount(0.0), "0")
	check_eq(UIText.amount(199.99999), "200", "float noise does not drop a unit")
	check_eq(UIText.amount(199.6), "199", "stores are never rounded up past what is there")
	check_eq(UIText.amount(1234.0), "1,234")
	check_eq(UIText.amount(12345.0), "12.3k")
	check_eq(UIText.amount(250000.0), "250k")
	check_eq(UIText.rate(0.0), "0")
	check_eq(UIText.rate(1.5), "+1.5")
	check_eq(UIText.rate(12.4), "+12")
	check_eq(UIText.rate(2.0), "+2")
	check_eq(UIText.rate(-0.3), UIText.MINUS + "0.3")
	check_eq(UIText.percent(0.125), "13%")


func test_seasons_cover_the_year() -> void:
	check_eq(UIText.season_name(0), UIText.SEASONS[0])
	check_eq(UIText.season_name(89), UIText.SEASONS[0])
	check_eq(UIText.season_name(90), UIText.SEASONS[1])
	check_eq(UIText.season_name(359), UIText.SEASONS[3])
	check_eq(UIText.season_name(500), UIText.SEASONS[3], "clamped past the end of the year")


func test_cost_and_placement_text() -> void:
	check_eq(UIText.cost_text({}), "Free")
	check_eq(UIText.cost_text({"mudbrick": 25, "bitumen": 5}), "25 Mudbrick, 5 Reeds & Bitumen")
	var quay := ContentDB.building(&"quay")
	var hints := UIText.placement_hints(quay)
	check(" ".join(hints).contains("Euphrates"), "quay hint mentions the river")
	var terrace := ContentDB.building(&"barley_terrace")
	check(" ".join(UIText.placement_hints(terrace)).contains("water"), "terrace hint mentions water")
	var ziggurat := ContentDB.building(&"ziggurat")
	check(" ".join(UIText.placement_hints(ziggurat)).contains("Only one"), "ziggurat hint mentions uniqueness")


func test_plain_language_tile_wording() -> void:
	check(UIText.moisture_phrase(0.0).contains("Dry"), "dry soil wording")
	check(UIText.moisture_phrase(80.0).contains("80%"), "moisture shows a percentage")
	check(UIText.salinity_phrase(0.6).contains("60%"), "salinity shown as a percentage")
	check_eq(UIText.salinity_severity(0.1), 0)
	check_eq(UIText.salinity_severity(0.3), 1)
	check_eq(UIText.salinity_severity(0.7), 2)
	check_near(UIText.yield_factor(100.0, 0.0), 1.0)
	check_near(UIText.yield_factor(0.0, 0.0), 0.4)
	check_near(UIText.yield_factor(100.0, 1.0), 0.35)


func test_outcomes_map_to_readable_text() -> void:
	for id in ["victory_ziggurat", "victory_ark", "defeat_unrest", "defeat_population", "defeat_deluge"]:
		check(UIText.outcome_title(StringName(id)) != "", id + " has a title")
		check(UIText.outcome_body(StringName(id)).length() > 20, id + " has a body")
	check(UIText.outcome_is_victory(&"victory_ark"), "victory prefix")
	check(not UIText.outcome_is_victory(&"defeat_unrest"), "defeat prefix")
	check(UIText.outcome_title(&"defeat_something_new") != "", "unknown outcomes still get a title")
	check(UIText.outcome_body(&"victory_something_new") != "", "unknown outcomes still get a body")


func test_footprint_is_centred_on_the_cursor_tile() -> void:
	check_eq(ToolController.footprint_origin(Vector2i(10, 10), Vector2i(1, 1)), Vector2i(10, 10))
	check_eq(ToolController.footprint_origin(Vector2i(10, 10), Vector2i(3, 3)), Vector2i(9, 9))
	check_eq(ToolController.footprint_origin(Vector2i(10, 10), Vector2i(2, 2)), Vector2i(10, 10))
	check_eq(ToolController.footprint_origin(Vector2i(10, 10), Vector2i(6, 6)), Vector2i(8, 8))
	check_eq(ToolController.footprint_origin(Vector2i(10, 10), Vector2i(3, 2)), Vector2i(9, 10))


func test_drag_path_is_four_connected() -> void:
	var cases := [
		[Vector2i(0, 0), Vector2i(5, 0)], [Vector2i(0, 0), Vector2i(0, -4)], [Vector2i(3, 3), Vector2i(7, 9)],
		[Vector2i(7, 9), Vector2i(3, 3)], [Vector2i(2, 2), Vector2i(-3, 4)], [Vector2i(1, 1), Vector2i(1, 1)],
	]
	for case in cases:
		var from: Vector2i = case[0]
		var to: Vector2i = case[1]
		var path := ToolController.tile_path(from, to)
		var manhattan := absi(to.x - from.x) + absi(to.y - from.y)
		check_eq(path.size(), manhattan, "path length %s -> %s" % [from, to])
		var previous := from
		for step in path:
			check_eq(absi(step.x - previous.x) + absi(step.y - previous.y), 1, "orthogonal step %s -> %s" % [previous, step])
			previous = step
		check_eq(previous, to, "path ends on the target")


func test_describe_tile_from_a_real_campaign() -> void:
	var sim := GameSim.new()
	sim.new_campaign(3)
	var river := Vector2i(-1, -1)
	var land := Vector2i(-1, -1)
	for y in BasinGrid.SIZE:
		for x in BasinGrid.SIZE:
			if river.x < 0 and sim.grid.is_river(x, y):
				river = Vector2i(x, y)
			if land.x < 0 and not sim.grid.is_channel(x, y) and sim.grid.building_at(x, y) == 0:
				land = Vector2i(x, y)
	check(river.x >= 0 and land.x >= 0, "the map has river and land tiles")
	var river_lines := ToolController.describe_tile(sim.tile_info(river.x, river.y))
	check_eq(river_lines[0][0], "The Euphrates")
	var land_lines := ToolController.describe_tile(sim.tile_info(land.x, land.y), "Test Hall")
	check(land_lines.size() >= 3, "land tooltip has heading, elevation and moisture")
	check(String(land_lines[1][0]).begins_with("Elevation"), "second line is the elevation")
	check(String(land_lines[land_lines.size() - 1][0]).begins_with("Test Hall"), "building name is the last line")
	check(land_lines.size() <= 7, "fits the pooled tooltip lines")
	check_eq(ToolController.describe_tile({}).size(), 0, "no info, no lines")


func test_every_resource_tool_and_building_has_an_icon() -> void:
	for id in GameSim.RESOURCE_IDS:
		check(UIIcons.has_icon(id), "icon for resource %s" % id)
		check(UIText.RESOURCES.has(id), "display name for resource %s" % id)
	for id in ContentDB.building_ids():
		check(UIIcons.has_icon(id), "icon for building %s" % id)
	for entry in BuildDock.TOOLS:
		check(UIIcons.has_icon(entry["tool"]), "icon for tool %s" % entry["tool"])
	for id in [&"citizen", &"devotion", &"unrest", &"water", &"salt"]:
		check(UIIcons.has_icon(id), "icon for %s" % id)


func test_dock_covers_all_buildings_with_unique_free_hotkeys() -> void:
	var taken := {}
	for action in InputActions.KEY_ACTIONS:
		for keycode in InputActions.KEY_ACTIONS[action]:
			taken[keycode] = String(action)
	var mine := {}
	for entry in BuildDock.TOOLS:
		var key: int = entry["key"]
		check(not taken.has(key), "tool %s key collides with %s" % [entry["tool"], taken.get(key, "")])
		check(not mine.has(key), "tool %s key is used twice" % entry["tool"])
		mine[key] = true
	for id in ContentDB.building_ids():
		check(BuildDock.BUILDING_KEYS.has(String(id)), "hotkey for building %s" % id)
		var key: int = BuildDock.BUILDING_KEYS.get(String(id), KEY_NONE)
		check(not taken.has(key), "building %s key collides with %s" % [id, taken.get(key, "")])
		check(not mine.has(key), "building %s key is used twice" % id)
		mine[key] = true
	check(ContentDB.building_ids().size() >= 12, "the twelve founding buildings are in the data")
	for id in ContentDB.building_ids():
		var category := String(ContentDB.building(id).get("category", ""))
		check(UIText.category_label(category) != "", "category label for %s" % id)


func test_theme_builds_with_fonts_and_variations() -> void:
	var theme := UITheme.theme()
	check(theme != null, "theme exists")
	check(theme.default_font != null, "default font set")
	for variation in [&"TopBar", &"ClayPanel", &"CardPanel", &"TipPanel", &"PillPanel"]:
		check(theme.has_stylebox(&"panel", variation), "panel stylebox for %s" % variation)
	for variation in [&"Button", &"DockButton", &"HudButton", &"LapisButton", &"DangerButton"]:
		for state in [&"normal", &"hover", &"pressed", &"disabled", &"focus"]:
			check(theme.has_stylebox(state, variation), "%s stylebox for %s" % [state, variation])
	check(UITheme.display(700) != null and UITheme.body(500) != null and UITheme.numeric() != null, "fonts resolve")
	check_eq(UITheme.kind_color(&"crisis"), UITheme.CRISIS)
	check_eq(UITheme.kind_color(&"nonsense"), UITheme.LAPIS_PALE, "unknown kinds fall back to info")
