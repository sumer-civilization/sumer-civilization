extends Node
## Visual demo of the in-game UI: runs the real world scene and forces UI states that cannot
## be reached by hand in a screenshot run. States are picked with user args (comma-separated):
##
##   tools/shot.sh res://tests/visual/ui_demo.tscn .shots/ui_build.png 30 --state=build
##   ... --state=petition            ... --state=inspector,toasts,lens
##
##   build | build_invalid | canal | sluice | farm | demolish   tool selected, pointer forced
##   inspector | inspector_farm | inspector_quay | inspector_ziggurat | inspector_barge |
##   inspector_granary | confirm
##   toasts | banner | banner_event | petition
##   decrees | decrees_confirm | decrees_enacted               Book of Royal Decrees
##   edubba | edubba_studying | chronicle | chronicle_kinds    (use --days=N --ruler for content)
##   menu | menu_save | menu_load | menu_leave                 system menu pages
##   events | hover_event | hover_research | hover_court       omens strip and court keys
##   victory | defeat | stele_aside                            end-of-campaign stele
##   petition_over_book                                        tablet stacked on a screen
##   lens | lens_elevation | running | low_food | unrest
##   hover_building | hover_tool | hover_barley | hover_devotion | hover_people | hover_date
##   petition_wait                                              petition put aside: reminder chip
##   icons                                                      icon + portrait sheet
##   muster | muster_empty | muster_raid | hover_muster         the Muster (army, defence, battles)
##   battle | battle_lost | battle_phase2 | battle_telling      Stele Battle Chronicle
##   battle_hud | raid_hud | report_hud | court_war             banners, chips and attention in the HUD
##   region | region_quiet | region_hover | hover_region        regional map, overview
##   region_city | region_hostile | region_break | region_release | region_disfavor   diplomacy
##   region_dilmun | region_elam | region_cedar | region_ekur | region_envoy | region_closed
##   region_report                                              a homecoming report
##   ark_chip | ark_slip | ark_stalled | ark_dry | ark_afloat | ark_confirm | ark_launched |
##   ark_short | ark_no_slip                                    Great Barge: HUD chip, inspector, build hint
##   stores_full | hover_mudbrick | hover_bitumen | upkeep_hud | muster_unpaid   stores and upkeep
##   bazaar                                                     quay with a nearly empty stall
##   selftest          drives every tool, panel and modal, steps the sim, rebinds to a new
##                     campaign, prints "ui_demo selftest: OK" and quits (run it headless:
##                     godot --headless --path . res://tests/visual/ui_demo.tscn -- --state=selftest)
## Other args: --build=<building id> (default house), --pointer=x,y (screen position).

const WorldScene := preload("res://scenes/world_basin.tscn")
const ContentDB := preload("res://scripts/sim/content_db.gd")
const BasinGrid := preload("res://scripts/sim/basin_grid.gd")
const MapGenerator := preload("res://scripts/sim/map_generator.gd")
const UITheme := preload("res://scripts/ui/ui_theme.gd")
const UIIcons := preload("res://scripts/ui/ui_icons.gd")
const Icon := preload("res://scripts/ui/icon.gd")
const Portrait := preload("res://scripts/ui/portrait.gd")
const ToolController := preload("res://scripts/ui/tool_controller.gd")
const CourtPanel := preload("res://scripts/ui/court_panel.gd")
const SystemMenu := preload("res://scripts/ui/system_menu.gd")
const SteleScreen := preload("res://scripts/ui/stele_screen.gd")
const EdubbaScreen := preload("res://scripts/ui/edubba_screen.gd")
const PauseLock := preload("res://scripts/ui/pause_lock.gd")
const RegionMap := preload("res://scripts/ui/region_map.gd")
const Expeditions := preload("res://scripts/sim/expedition_rules.gd")
const EconomyText := preload("res://scripts/ui/economy_text.gd")

const WAR_TECHS: Array[StringName] = [
	&"copper_spearheads", &"close_order_phalanx_drill", &"tin_bronze_alloying", &"kunga_hybrid_breeding",
	&"votive_battle_steles", &"clay_contract_law",
]
const DEMO_STOCK := {"barley": 2400, "bronze": 160, "silver": 420, "cedar": 120, "bitumen": 140, "mudbrick": 400}
const DEMO_RELATIONS := {"kish": -62.0, "umma": -24.0, "lagash": 14.0, "nippur": 46.0, "uruk": 78.0, "ur": 33.0, "eridu": 4.0}

## The demo never writes into the player's King List.
const DEMO_KING_LIST := "user://king_list_demo.json"

const FAKE_PETITION := {
	"id": "demo_refugee_barge",
	"title": "The Barge from Umma",
	"speaker": "sukkal",
	"body": "Lugal, a reed barge has grounded below the quay. Forty souls from Umma, driven out when their canals ran dry. They beg for barley and a place inside the walls. The priests say the gods watch how a king treats the stranger; the granary scribes say we have barely enough for our own.",
	"options": [
		{"label": "Open the granary and house them.", "hint": "−60 Barley, +40 Citizens, +6 Devotion"},
		{"label": "Give them barley for the road and send them on.", "hint": "−25 Barley, +2 Unrest"},
		{"label": "Put them to work on the ziggurat ramps.", "hint": "+25% construction for a season, +8 Unrest", "available": false, "unavailable_reason": "Requires a Great Ziggurat under construction."},
	],
}

var world
var ui
var sim
var states: PackedStringArray = []
var build_type := "house"
var pointer := Vector2(-1, -1)


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--state="):
			states = arg.trim_prefix("--state=").split(",", false)
		elif arg.begins_with("--build="):
			build_type = arg.trim_prefix("--build=")
		elif arg.begins_with("--pointer="):
			var parts := arg.trim_prefix("--pointer=").split(",")
			if parts.size() == 2:
				pointer = Vector2(float(parts[0]), float(parts[1]))
	KingList.path = DEMO_KING_LIST
	KingList.reload()
	world = WorldScene.instantiate()
	add_child(world)
	await get_tree().process_frame
	await get_tree().process_frame
	ui = world.ui
	sim = world.sim
	if pointer.x < 0.0:
		pointer = get_viewport().get_visible_rect().size * Vector2(0.5, 0.52)
	# Keep the world tools quiet (no stray pointer tooltip) unless a state asks for one.
	ui.tools.set_enabled(false)
	# A real petition raised during --days would sit on top of every screen state.
	if ui.modal.is_open() and not states.has("selftest"):
		ui._on_modal_dismissed()
	for state in states:
		_apply(state)


func _apply(state: String) -> void:
	match state:
		"build":
			_use_tool(ToolController.BUILD, StringName(build_type))
		"build_invalid":
			_use_tool(ToolController.BUILD, &"quay")
		"canal":
			_use_tool(ToolController.CANAL)
			var tile := _tile_at(pointer)
			for i in 5:
				ui.tools.click_tile(tile + Vector2i(i + 1, 0))
		"sluice":
			_use_tool(ToolController.SLUICE)
		"farm":
			_use_tool(ToolController.FARM)
		"demolish":
			_use_tool(ToolController.DEMOLISH)
			var b = _first_building(&"")
			if b != null:
				_point_at_tile(Vector2i(b.x, b.y))
		"inspector":
			_inspect(&"house")
		"inspector_farm":
			_inspect(&"barley_terrace")
		"inspector_quay":
			_inspect(&"quay")
		"inspector_ziggurat":
			_inspect(&"ziggurat")
		"inspector_barge":
			sim.flags["ark_unlocked"] = true   # the demo skips the Ark Hull Waterproofing teaching
			_inspect(&"great_barge")
		"inspector_granary":
			_inspect(&"granary")
		"ark_chip":
			sim.flags["ark_unlocked"] = true
			ui.refresh_ark_chip()
		"ark_slip":
			_lay_barge(0.45)
		"ark_stalled":
			var hull = _lay_barge(0.45)
			sim.add_resource(&"cedar", -sim.resource(&"cedar"))
			hull.state["stalled"] = true
			ui.refresh_ark_chip()
			ui.inspector.refresh()
		"ark_dry":
			_lay_barge(1.0)
		"ark_afloat":
			_float_barge(_lay_barge(1.0))
		"ark_short":
			_float_barge(_lay_barge(1.0))
			sim.add_resource(&"bitumen", -sim.resource(&"bitumen") + 12.0)
			ui.refresh_ark_chip()
			ui.inspector.refresh()
		"ark_confirm":
			_float_barge(_lay_barge(1.0))
			ui.inspector._on_building_action("launch")
		"ark_launched":
			var afloat = _float_barge(_lay_barge(1.0))
			sim.perform_building_action(afloat.id, &"launch")
			ui.refresh_ark_chip()
			ui.inspector.refresh()
		"ark_no_slip":
			# Every bank taken: the dock's hint is forced, the search itself is not faked.
			sim.flags["ark_unlocked"] = true
			ui.refresh_ark_chip()
			_use_tool(ToolController.BUILD, &"great_barge")
			ui.dock.site_warning = EconomyText.slip_hint({"unlocked": true}, 0, ContentDB.building(&"great_barge").get("footprint", [6, 3]))
			ui.dock._sync_hint()
		"stores_full":
			sim.add_resource(&"barley", 1400.0)
			sim.add_resource(&"mudbrick", 500.0)
			sim.step_day()
			sim.step_day()
			ui.top_bar.refresh()
			ui.top_bar.show_card_for(&"barley")
		"hover_mudbrick":
			_neglect_upkeep()
			ui.top_bar.show_card_for(&"mudbrick")
		"hover_bitumen":
			_neglect_upkeep()
			ui.top_bar.show_card_for(&"bitumen")
		"upkeep_hud":
			_neglect_upkeep()
			_arm_city()
			sim.army_unpaid_days = 6
			sim.add_resource(&"silver", -sim.resource(&"silver"))
			ui.top_bar.refresh()
			ui.top_bar.show_card_for(&"silver")
		"muster_unpaid":
			_arm_city()
			sim.army_unpaid_days = 6
			ui.open_screen(CourtPanel.MUSTER)
		"bazaar":
			sim.add_resource(&"silver", 300.0)
			sim.bazaar_stock["copper"] = 6.3
			sim.bazaar_stock["tin"] = 0.4
			_inspect(&"quay")
		"confirm":
			ui.inspector._on_demolish_pressed()
		"toasts":
			sim.notice.emit(&"info", "A caravan from Nippur has arrived at the gate.")
			sim.notice.emit(&"good", "The Brick Kiln is complete.")
			sim.notice.emit(&"warning", "The granary holds only nine days of barley.")
			sim.notice.emit(&"crisis", "The eastern terraces are salt-crusted. Flush them fallow or lose the harvest.")
		"banner":
			ui.banner.show_act(2)
		"banner_event":
			ui.banner.show_event(_event_public(&"gu_edin_drought"))
		"petition":
			ui.show_petition(FAKE_PETITION)
		"decrees":
			_wet_the_clay()
			ui.open_screen(CourtPanel.DECREES)
		"decrees_confirm":
			_wet_the_clay()
			ui.open_screen(CourtPanel.DECREES)
			var options: Array = sim.decrees.dilemma(StringName(ui.decree_book.selected)).get("options", [])
			if not options.is_empty():
				ui.decree_book.request_carve(String(options[0].get("id", "")))
		"decrees_enacted":
			_wet_the_clay()
			var carved := _carve_first()
			ui.decree_book.open_on(carved)
		"edubba":
			sim.add_resource(&"insight", 40.0)
			ui.open_screen(CourtPanel.EDUBBA)
		"edubba_studying":
			sim.add_resource(&"insight", 40.0)
			_study_first()
			for i in 30:
				sim.step_day()
			if ui.modal.is_open():
				ui._on_modal_dismissed()   # a real petition arrived meanwhile: let the court wait
			ui.open_screen(CourtPanel.EDUBBA)
		"chronicle":
			ui.open_screen(CourtPanel.CHRONICLE)
		"chronicle_kinds":
			# One line of every kind the region, expedition, economy and military code writes.
			sim.add_chronicle(&"diplomacy", "A water-sharing pact was sealed in clay with Ur-Zababa of Kish and sworn before Utu.")
			sim.add_chronicle(&"expedition", "The Cedar Forest: forty men went up the Euphrates with axes and came home with nine great logs.")
			sim.add_chronicle(&"battle", "Raiders of Umma were thrown back from the rampart. Six of the levy fell.")
			sim.add_chronicle(&"monument", "Year %d: tier 2 of the Great Ziggurat rose above the city." % sim.year())
			sim.add_chronicle(&"famine", "Year %d: famine came to the city; the granaries stood empty." % sim.year())
			sim.add_chronicle(&"army", "Year %d: unpaid and unfed, soldiers slipped away from the wall by night." % sim.year())
			sim.add_chronicle(&"ark", "Year %d: the keel of the Great Barge was laid on the slip." % sim.year())
			ui.open_screen(CourtPanel.CHRONICLE)
		"menu":
			ui.open_screen(CourtPanel.MENU)
		"menu_save":
			ui.open_screen(CourtPanel.MENU)
			ui.system_menu.show_page(SystemMenu.PAGE_SAVE)
		"menu_load":
			ui.open_screen(CourtPanel.MENU)
			ui.system_menu.show_page(SystemMenu.PAGE_LOAD)
		"menu_sound":
			ui.open_screen(CourtPanel.MENU)
			ui.system_menu.show_page(SystemMenu.PAGE_SOUND)
		"menu_leave":
			ui.open_screen(CourtPanel.MENU)
			ui.system_menu._ask_leave(true)
		"events":
			_wet_the_clay()
			sim.add_resource(&"insight", 20.0)
			sim.timeline.start_event(sim, &"gu_edin_drought")
			ui.events_strip.refresh()
			ui.court.refresh()
		"hover_event":
			ui.events_strip.refresh()
			ui.events_strip.show_card_for("event:gu_edin_drought")
		"hover_research":
			ui.events_strip.refresh()
			ui.events_strip.show_card_for("research")
		"hover_court":
			ui.court.show_card_for(CourtPanel.DECREES)
		"victory":
			sim.end_campaign(&"victory_ziggurat")
		"defeat":
			sim.end_campaign(&"defeat_unrest")
		"stele_aside":
			sim.end_campaign(&"defeat_unrest")
			ui.stele.handle_cancel()
		"petition_over_book":
			_wet_the_clay()
			ui.open_screen(CourtPanel.DECREES)
			ui.show_petition(FAKE_PETITION)
		"lens":
			ui.set_lens(&"hydrology")
		"lens_elevation":
			ui.set_lens(&"elevation")
		"running":
			SimClock.set_speed(2)
		"low_food":
			sim.add_resource(&"barley", -sim.resource(&"barley") + 35.0)
		"unrest":
			sim.apply_effects({"unrest": 70, "devotion": 30})
		"hover_building":
			ui.dock.show_card_for(build_type)
		"hover_tool":
			ui.dock.show_card_for("canal")
		"hover_barley":
			ui.top_bar.show_card_for(&"barley")
		"hover_devotion":
			ui.top_bar.show_card_for(&"devotion")
		"hover_people":
			ui.top_bar.show_card_for(&"people")
		"hover_date":
			ui.top_bar.show_card_for(&"date")
		"petition_wait":
			ui.show_petition(FAKE_PETITION)
			ui._on_modal_dismissed()
		"icons":
			_icon_sheet()
		"muster_empty":
			ui.open_screen(CourtPanel.MUSTER)
		"muster":
			_arm_city()
			ui.open_screen(CourtPanel.MUSTER)
		"muster_raid":
			_arm_city()
			_fight(0.7, "The spearmen of Umma", "plain")
			_fight(2.4, "The war-barges of Ur", "river")
			_foretell_raid("kish", 18)
			ui.banner.hide()
			ui.open_screen(CourtPanel.MUSTER)
		"hover_muster":
			_arm_city()
			_foretell_raid("kish", 18)
			ui.banner.hide()
			ui.court.show_card_for(CourtPanel.MUSTER)
		"hover_region":
			_stir_region()
			ui.court.show_card_for(CourtPanel.REGION)
		"battle":
			_arm_city()
			ui.show_battle(_fight(0.8, "The battle-carts of Kish", "plain"), false)
		"battle_lost":
			_arm_city(0.35)
			ui.show_battle(_fight(2.6, "The war-barges of Ur", "river"), false)
		"battle_phase2":
			_arm_city()
			ui.show_battle(_fight(0.8, "The battle-carts of Kish", "plain"), false)
			ui.battle_stele.reveal_to(2)
		"battle_telling":
			_arm_city()
			ui.show_battle(_fight(0.8, "The battle-carts of Kish", "plain"))
		"battle_hud":
			_arm_city()
			_fight(0.8, "The battle-carts of Kish", "plain")
		"raid_hud":
			_arm_city()
			_foretell_raid("kish", 18)
			ui.events_strip.refresh()
		"court_war":
			_stir_region()
			_foretell_raid("kish", 18)
			ui.banner.hide()
			ui.events_strip.refresh()
		"report_hud":
			_stir_region()
		"region_quiet":
			ui.open_screen(CourtPanel.REGION)
		"region":
			_stir_region()
			ui.open_screen(CourtPanel.REGION)
		"region_hover":
			_stir_region()
			ui.open_screen(CourtPanel.REGION)
			ui.region_screen.map.hover(RegionMap.KIND_CITY, "kish")
		"region_city":
			_stir_region()
			ui.open_screen(CourtPanel.REGION)
			ui.region_screen.select_city("uruk")
		"region_hostile":
			_stir_region()
			ui.open_screen(CourtPanel.REGION)
			ui.region_screen.select_city("kish")
		"region_break":
			_stir_region()
			ui.open_screen(CourtPanel.REGION)
			ui.region_screen.select_city("uruk")
			ui.region_screen.diplomacy.ask_break("trade_charter")
		"region_release":
			_stir_region()
			ui.open_screen(CourtPanel.REGION)
			ui.region_screen.select_city("lagash")
			ui.region_screen.diplomacy.ask_break("tribute_demand")
		"region_disfavor":
			_stir_region()
			sim.region.break_contract(sim, &"uruk", &"trade_charter")
			ui.banner.hide()
			ui.events_strip.refresh()
			ui.open_screen(CourtPanel.REGION)
		"region_dilmun":
			_stir_region()
			ui.open_screen(CourtPanel.REGION)
			ui.region_screen.select_destination("dilmun")
		"region_elam":
			_stir_region()
			ui.open_screen(CourtPanel.REGION)
			ui.region_screen.select_destination("elam")
			ui.region_screen.dispatch.set_escort("phalanx", 4)
			ui.region_screen.dispatch.set_escort("archer", 3)
		"region_cedar":
			_stir_region()
			ui.open_screen(CourtPanel.REGION)
			ui.region_screen.select_destination("cedar_forest")
			ui.region_screen.dispatch.set_escort("phalanx", 6)
			ui.region_screen.dispatch.set_escort("sapper", 2)
		"region_ekur":
			_stir_region()
			sim.region.offerings = 64.0
			ui.open_screen(CourtPanel.REGION)
			ui.region_screen.select_destination("nippur_ekur")
		"region_envoy":
			_stir_region()
			ui.open_screen(CourtPanel.REGION)
			ui.region_screen.open_envoy("umma")
		"region_closed":
			ui.open_screen(CourtPanel.REGION)
			ui.region_screen.select_destination("dilmun")
		"region_report":
			_stir_region()
			ui.show_expedition_report(0)
		"selftest":
			_selftest()
		_:
			push_warning("ui_demo: unknown state '%s'" % state)


## Makes a decree carvable today (the demo may reach into the sim; the UI never does).
func _wet_the_clay() -> void:
	sim.decrees.next_available_day = mini(sim.decrees.next_available_day, int(sim.day))
	ui.court.refresh()


## Carves the first option that can be carved today. Returns the dilemma id ("" if none).
func _carve_first() -> String:
	for def: Dictionary in sim.decrees.all_dilemmas():
		var id := String(def.get("id", ""))
		for option: Dictionary in def.get("options", []):
			var option_id := String(option.get("id", ""))
			if sim.decrees.why_not(sim, StringName(id), StringName(option_id)) == "":
				if ui.decree_book.confirm_carve(id, option_id):
					return id
	return ""


## Starts studying the first tablet that can be studied. Returns its id ("" if none).
func _study_first() -> String:
	for def: Dictionary in sim.techs.all_techs():
		var id := StringName(String(def.get("id", "")))
		if sim.techs.can_research(sim, id) and sim.techs.start_research(sim, id):
			return String(id)
	return ""


# --- War and the region (the demo reaches into the sim; the UI never does) --------------------

func _ensure_building(type: StringName, count: int = 1) -> void:
	var have := 0
	for b in sim.buildings.values():
		if b.type == type:
			have += 1
	for i in maxi(0, count - have):
		var spot := _find_spot(type)
		if spot.x >= 0:
			sim.spawn_building(type, spot.x, spot.y, 0, true)


## A city that can muster everything, with a garrison, wounded and recruits in the yard.
## `scale` shrinks the garrison (a weak city for the lost battle).
func _arm_city(scale: float = 1.0) -> void:
	if not sim.military.roster.is_empty():
		return
	for tech: StringName in WAR_TECHS:
		sim.techs.grant(sim, tech, true)
	sim.population = maxi(int(sim.population), 460)
	sim.devotion = 72.0
	for id: String in DEMO_STOCK:
		sim.resources[StringName(id)] = maxf(float(sim.resources.get(StringName(id), 0.0)), float(DEMO_STOCK[id]))
	_ensure_building(&"lapis_gate")
	_ensure_building(&"rampart", 3 if scale >= 1.0 else 0)
	_ensure_building(&"quay")
	_ensure_building(&"infirmary")
	var roster := {"levy": 24, "phalanx": 12, "archer": 10, "battle_cart": 3, "war_barge": 2, "sapper": 2, "retinue": 1}
	for id: String in roster:
		var count := int(roundf(float(roster[id]) * scale))
		if count > 0:
			sim.military.roster[id] = count
	sim.military.wounded = {"phalanx": 3, "levy": 4}
	sim.military.training = [{"unit": "archer", "count": 5, "days_left": 12}, {"unit": "battle_cart", "count": 1, "days_left": 31}]
	sim.military.roster_changed.emit()
	sim.resources_changed.emit()


## Fights a raid of `ratio` times the city's defence. Returns the battle report.
func _fight(ratio: float, raid_name: String, terrain: String) -> Dictionary:
	var strength := maxf(12.0, float(sim.military.defense_strength(sim)) * ratio)
	return sim.military.defend_raid(sim, {
		"id": "demo_raid_%d" % sim.military.battle_log.size(), "name": raid_name, "strength": strength, "terrain": terrain,
	})


func _foretell_raid(city_id: String, days: int) -> void:
	sim.region.relations[city_id] = minf(float(sim.region.relations.get(city_id, 0.0)), -62.0)
	sim.region.raids[city_id] = {"due_day": int(sim.day) + days, "warned": true}
	sim.region.raid_foretold.emit(sim.region.foretold_raids(sim)[0])


## Year 5 of a busy reign: every stance on the map, contracts, a weir, a foretold raid,
## journeys on the road and one just home.
func _stir_region() -> void:
	if not sim.region.contracts.is_empty():
		return
	_arm_city()
	if int(sim.year()) < 5:
		sim.day = 4 * 360 + 100
	sim.flags["dilmun_contact"] = true
	var region = sim.region
	for id: String in DEMO_RELATIONS:
		region.relations[id] = float(DEMO_RELATIONS[id])
	region.trust["uruk"] = 12.0
	region.trust["kish"] = -9.0
	region.grant_contract(sim, &"uruk", &"trade_charter")
	region.grant_contract(sim, &"uruk", &"non_aggression", 150)
	region.grant_contract(sim, &"ur", &"water_sharing")
	region.grant_contract(sim, &"lagash", &"tribute_demand")
	region.weirs["kish"] = true
	region.raids["kish"] = {"due_day": int(sim.day) + 18, "warned": true}
	# A caravan that is home today, a voyage half-way out, an envoy on the road.
	region.send_expedition(sim, &"elam", {"cargo": {"silver": 60.0}, "escort": {"phalanx": 2, "archer": 2}})
	if not region.expeditions.is_empty():
		region.expeditions[-1]["day_due"] = int(sim.day)
		Expeditions.on_day(region, sim)
	if region.send_expedition(sim, &"dilmun", {"cargo": {"silver": 60.0, "barley": 100.0}, "escort": {"war_barge": 1}}) > 0:
		region.expeditions[-1]["day_departed"] = int(sim.day) - 17
		region.expeditions[-1]["day_due"] = int(sim.day) + 31
	if region.send_expedition(sim, &"nippur", {"cargo": {"silver": 30.0}}) > 0:
		region.expeditions[-1]["day_departed"] = int(sim.day) - 6
		region.expeditions[-1]["day_due"] = int(sim.day) + 9
	region.relation_changed.emit(&"kish")
	sim.resources_changed.emit()
	ui.toasts.clear()


## The Great Barge on a slip near the start, raised to `progress` (1.0 = finished), with
## stores for the launch and three tablets of the Me; the inspector opens on it.
func _lay_barge(progress: float):
	sim.flags["ark_unlocked"] = true
	sim.flags["me_tablets"] = 3
	var stock := {"barley": 420.0, "bitumen": 130.0, "cedar": 90.0}
	for id: String in stock:
		sim.add_resource(StringName(id), float(stock[id]) - float(sim.resource(StringName(id))))
	var hull = _first_building(&"great_barge")
	if hull == null:
		var spot := _find_spot(&"great_barge")
		if spot.x < 0:
			push_warning("ui_demo: no bank free for the Great Barge")
			return null
		hull = sim.spawn_building(&"great_barge", spot.x, spot.y, 0, progress >= 1.0)
	hull.progress = clampf(progress, 0.0, 1.0)
	sim.building_changed.emit(hull)
	ui.refresh_ark_chip()
	ui.inspect_building(hull.id)
	return hull


## The Rising Waters reach the slip of a finished barge.
func _float_barge(hull):
	if hull == null:
		return null
	sim.flags["event_great_deluge"] = true
	var lift: float = float(sim.grid.elevation_at(hull.x, hull.y)) - float(sim.balance.get("ark", {}).get("float_freeboard", 0.0))
	if sim.grid.flood_level < lift:
		sim.grid.flood_level = lift
	hull.state["afloat"] = true
	sim.building_changed.emit(hull)
	ui.refresh_ark_chip()
	ui.inspector.refresh()
	return hull


## Walls and canals left without upkeep for most of a year.
func _neglect_upkeep() -> void:
	sim.disrepair = 0.42
	sim.canal_disrepair = 0.65
	ui.top_bar.refresh()


func _event_public(event_id: StringName) -> Dictionary:
	var def: Dictionary = sim.timeline.event_def(event_id)
	return {"id": String(event_id), "name": String(def.get("name", event_id)), "description": String(def.get("description", ""))}


func _use_tool(tool: StringName, type: StringName = &"") -> void:
	ui.tools.set_enabled(true)
	ui.tools.set_tool(tool, type)
	ui.tools.pointer_override = pointer


func _tile_at(screen_pos: Vector2) -> Vector2i:
	return world.basin_view.pick_tile(world.camera_rig.camera, screen_pos)


func _point_at_tile(tile: Vector2i) -> void:
	var e: int = sim.grid.elevation_at(tile.x, tile.y)
	var world_pos := Vector3(tile.x + 0.5, e * 0.5, tile.y + 0.5)
	pointer = world.camera_rig.camera.unproject_position(world_pos)
	ui.tools.set_enabled(true)
	ui.tools.pointer_override = pointer


func _first_building(type: StringName):
	for b in sim.buildings.values():
		if type == &"" or b.type == type:
			return b
	return null


## Opens the inspector on a building of `type`, spawning one near the start if none exists.
func _inspect(type: StringName) -> void:
	var b = _first_building(type)
	if b == null:
		var spot := _find_spot(type)
		if spot.x >= 0:
			if sim.has_method(&"spawn_building"):
				b = sim.spawn_building(type, spot.x, spot.y, 0, true)
			else:
				b = sim.building(sim.place_building(type, spot.x, spot.y, 0))
	if b == null:
		push_warning("ui_demo: no building of type %s to inspect" % type)
		return
	ui.inspect_building(b.id)


func _find_spot(type: StringName) -> Vector2i:
	var start := MapGenerator.start_tile(sim.grid)
	for radius in range(1, 30):
		for y in range(start.y - radius, start.y + radius + 1):
			for x in range(start.x - radius, start.x + radius + 1):
				var verdict: Dictionary
				if sim.has_method(&"check_placement"):
					verdict = sim.check_placement(type, x, y, 0, false)
				else:
					verdict = sim.can_place(type, x, y, 0)
				if verdict.get("ok", false):
					return Vector2i(x, y)
	return Vector2i(-1, -1)


## Every icon at two sizes plus the speaker portraits, on a basalt panel.
func _icon_sheet() -> void:
	var panel := PanelContainer.new()
	panel.position = Vector2(60, 70)
	ui.hud.add_child(panel)
	var column := VBoxContainer.new()
	column.add_theme_constant_override(&"separation", 14)
	panel.add_child(column)
	var grid := GridContainer.new()
	grid.columns = 14
	grid.add_theme_constant_override(&"h_separation", 18)
	grid.add_theme_constant_override(&"v_separation", 10)
	column.add_child(grid)
	for id in UIIcons.IDS:
		var cell := VBoxContainer.new()
		cell.alignment = BoxContainer.ALIGNMENT_CENTER
		var row := HBoxContainer.new()
		row.alignment = BoxContainer.ALIGNMENT_CENTER
		row.add_child(Icon.new(id, 48))
		row.add_child(Icon.new(id, 22))
		cell.add_child(row)
		var caption := UITheme.label(String(id), 10, UITheme.TEXT_DIM)
		caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		cell.add_child(caption)
		grid.add_child(cell)
	var portraits := HBoxContainer.new()
	portraits.add_theme_constant_override(&"separation", 16)
	column.add_child(portraits)
	for speaker in ["sukkal", "priest", "engineer", "sailor", "envoy", "priestess", "farmer", "widow", "soldier", "scribe", "merchant", "elder", "unknown"]:
		var cell := VBoxContainer.new()
		cell.add_child(Portrait.new(speaker))
		var caption := UITheme.label(speaker, 11, UITheme.TEXT_DIM)
		caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		cell.add_child(caption)
		portraits.add_child(cell)


# --- Self test -----------------------------------------------------------------------------

func _frames(count: int = 2) -> void:
	for i in count:
		await get_tree().process_frame


func _expect(condition: bool, what: String) -> void:
	if not condition:
		_failures.append(what)
		push_error("ui_demo selftest: " + what)


var _failures: PackedStringArray = []


## Drives the whole UI without a mouse so runtime errors surface in a headless run.
func _selftest() -> void:
	var tools: ToolController = ui.tools
	tools.set_enabled(true)
	tools.pointer_override = pointer
	var centre := _tile_at(pointer)
	_expect(centre.x >= 0, "the pointer picks a tile")

	# Every building tool: ghost, rotate, a placement attempt.
	for id in ContentDB.building_ids():
		tools.set_tool(ToolController.BUILD, id)
		await _frames(1)
		tools.rotate_tool()
		await _frames(1)
		tools.click_tile(centre + Vector2i(6, 6))
	_expect(tools.tool == ToolController.BUILD, "build tool stays selected after placing")

	# Canals, sluices, filling.
	tools.set_tool(ToolController.CANAL)
	var canal_row := centre + Vector2i(-2, 9)
	for step in ToolController.tile_path(canal_row, canal_row + Vector2i(6, 0)):
		tools.click_tile(step)
	await _frames()
	tools.set_tool(ToolController.SLUICE)
	tools.click_tile(canal_row + Vector2i(3, 0))
	tools.click_tile(canal_row + Vector2i(3, 0))
	tools.click_tile(centre)
	await _frames()
	tools.set_tool(ToolController.FILL)
	tools.click_tile(canal_row + Vector2i(6, 0))
	await _frames()

	# Farm brush and the inspector on every building that exists.
	tools.set_tool(ToolController.FARM)
	for b in sim.buildings.values():
		tools.set_farm_mode(1)
		tools.click_tile(Vector2i(b.x, b.y))
	tools.set_farm_mode(3)
	tools.set_farm_mode(2)
	await _frames()
	for b in sim.buildings.values():
		ui.inspect_building(b.id)
		_expect(ui.inspector.is_open(), "inspector opens on %s" % b.type)
		await _frames(1)
		ui.inspector._on_priority(1)
		ui.inspector._on_priority(3)
		ui.inspector._on_farm_mode(2)
		ui.inspector._on_upgrade()
		ui.inspector._on_buy(&"copper")
		ui.inspector._on_demolish_pressed()
		await _frames(1)
		ui.inspector._on_demolish_cancelled()
	tools.cancel()
	_expect(not ui.inspector.is_open(), "cancel closes the inspector")

	# Hover cards, lenses, notices, banner.
	for id in ContentDB.building_ids():
		ui.dock.show_card_for(String(id))
		await _frames(1)
	for id in ["inspect", "canal", "sluice", "fill", "farm", "demolish"]:
		ui.dock.show_card_for(id)
		await _frames(1)
	for what in [&"barley", &"mudbrick", &"bitumen", &"copper", &"tin", &"bronze", &"silver", &"cedar", &"insight", &"people", &"devotion", &"unrest", &"date", &"river"]:
		ui.top_bar.show_card_for(what)
		await _frames(1)
	ui.hover.hide_card()
	ui.toggle_lens(&"hydrology")
	ui.toggle_lens(&"elevation")
	ui.toggle_lens(&"elevation")
	_expect(ui.lens == &"none", "toggling a lens twice turns it off")
	for kind in [&"info", &"good", &"warning", &"crisis", &"mystery"]:
		sim.notice.emit(kind, "Self-test notice of kind %s." % kind)
	sim.notice.emit(&"info", "Self-test notice of kind info.")
	ui.banner.show_act(3)
	await _frames()

	# Demolish through the tool.
	tools.set_tool(ToolController.DEMOLISH)
	var victim = _first_building(&"house")
	if victim != null:
		var count: int = sim.buildings.size()
		tools.click_tile(Vector2i(victim.x, victim.y))
		_expect(sim.buildings.size() == count - 1, "demolish tool removes the building")
	tools.set_tool(ToolController.INSPECT)

	# Petition modal: pause, put aside, reopen, answer.
	SimClock.set_speed(2)
	ui.show_petition(FAKE_PETITION)
	_expect(ui.modal.is_open() and SimClock.paused, "petition opens and pauses the clock")
	await _frames()
	ui._on_modal_dismissed()
	_expect(not ui.modal.is_open() and not SimClock.paused, "putting it aside restores the running clock")
	_expect(ui._petition_chip.visible, "a reminder chip shows while the petition waits")
	ui._on_petition_chip_pressed()
	_expect(ui.modal.is_open(), "the chip reopens the petition")
	ui._on_modal_option(1)
	_expect(not ui.modal.is_open() and not SimClock.paused, "answering closes the tablet and resumes")

	# Let the real campaign run under the UI (notices, petitions, construction).
	for i in 500:
		sim.step_day()
		if ui.modal.is_open():
			ui._on_modal_option(0)
			if ui.modal.is_open():
				ui._on_modal_dismissed()
		if i % 50 == 0:
			await _frames(1)
	await _frames()
	SimClock.set_paused(true)

	# A new campaign replaces the sim: everything must rebind.
	var replaced = CampaignState.new_campaign(11)
	await _frames()
	_expect(ui.sim == replaced and ui.top_bar.sim == replaced and ui.dock.sim == replaced and ui.tools.sim == replaced and ui.inspector.sim == replaced, "all pieces rebound to the new campaign")
	sim = replaced
	sim.step_day()
	sim.notice.emit(&"good", "Notices reach the HUD after a rebind.")
	await _frames()
	_expect(ui.toasts.get_child_count() > 0, "notices arrive from the new campaign")

	await _selftest_strategy()
	await _selftest_economy()
	await _selftest_screens()

	if _failures.is_empty():
		print("ui_demo selftest: OK")
	else:
		print("ui_demo selftest: FAILED (%d)" % _failures.size())
		for failure in _failures:
			print("  ", failure)
	get_tree().quit(0 if _failures.is_empty() else 1)


## The Muster, the battle stele, the regional map with diplomacy and dispatch, and what
## war and the region raise in the HUD. Ends on a fresh campaign with nothing open.
func _selftest_strategy() -> void:
	ui.tools.set_tool(ToolController.INSPECT)
	ui.inspector.close()
	SimClock.set_speed(2)

	# The Muster: opens paused, recruits and disbands through the sim, replaces other screens.
	ui.open_screen(CourtPanel.MUSTER)
	await _frames()
	_expect(ui.muster.is_open() and SimClock.paused, "the Muster opens and pauses the clock")
	_arm_city()
	await _frames()
	var drilling: int = sim.military.in_training(&"levy")
	_expect(ui.muster.recruit("levy", 5) and sim.military.in_training(&"levy") == drilling + 5, "the Muster recruits five levy")
	_expect(ui.muster.disband("levy", 1), "the Muster disbands one")
	_expect(not ui.muster.recruit("no_such_unit", 1), "an unknown unit is refused")
	await _frames()
	ui.open_screen(CourtPanel.REGION)
	_expect(ui.region_screen.is_open() and not ui.muster.is_open(), "the Region replaces the Muster")
	_expect(ui.handle_cancel() and not ui.region_screen.is_open() and not SimClock.paused, "Esc closes the Region and time resumes")

	# A foretold raid: banner, chip in the strip, the Muster key asks for attention.
	_expect(not ui.court.has_attention(CourtPanel.MUSTER), "the Muster key is quiet in peace")
	_foretell_raid("kish", 18)
	ui.events_strip.refresh()
	_expect(ui.court.has_attention(CourtPanel.MUSTER), "a foretold raid lights the Muster key")
	_expect(ui.events_strip._keys.has("raid:kish"), "the raid shows in the omens strip")
	_expect(ui.banner.visible, "the warning raises the banner")
	ui.events_strip.show_card_for("raid:kish")
	ui.court.show_card_for(CourtPanel.MUSTER)
	await _frames()
	ui.hover.hide_card()
	ui.events_strip.raid_pressed.emit()
	_expect(ui.muster.is_open(), "the raid chip opens the Muster")
	ui.muster.close()

	# A battle: banner and chip; the stele tells it phase by phase and Esc skips, then closes.
	var report := _fight(0.8, "The battle-carts of Kish", "plain")
	_expect(ui._battle_chip.visible and ui.banner.visible, "a battle raises the banner and offers the stele")
	ui._on_battle_chip_pressed()
	await _frames()
	_expect(ui.battle_stele.is_open() and SimClock.paused and ui.battle_stele.is_telling(), "the chip opens the stele, which starts telling")
	_expect(not ui._battle_chip.visible, "the chip goes once the stele is read")
	_expect(ui.handle_cancel() and ui.battle_stele.is_open() and ui.battle_stele.revealed == 4, "the first Esc skips to the end of the tale")
	ui.battle_stele.replay()
	await _frames(3)
	ui.battle_stele.reveal_to(2)
	ui.battle_stele.reveal_all()
	_expect(ui.handle_cancel() and not ui.battle_stele.is_open() and not SimClock.paused, "the second Esc puts the stele aside")
	# From the Muster, and after a save: the last battle reads the same.
	ui.open_screen(CourtPanel.MUSTER)
	ui.muster._on_read_stele()
	await _frames()
	_expect(ui.battle_stele.is_open() and ui.muster.is_open(), "the Muster shows the stele of the last battle over itself")
	_expect(ui.top_screen() == ui.battle_stele, "the stele is the top-most layer")
	ui.open_screen(CourtPanel.MUSTER)
	_expect(not ui.battle_stele.is_open() and ui.muster.is_open(), "the Muster key puts the stele aside first")
	ui.show_battle(JSON.parse_string(JSON.stringify(report)), false)
	await _frames()
	_expect(ui.battle_stele.is_open() and ui.battle_stele.revealed == 4, "a report from a save file opens fully told")
	ui.open_screen(CourtPanel.REGION)
	_expect(not ui.battle_stele.is_open() and ui.region_screen.is_open() and not ui.muster.is_open(), "the Region key puts the stele aside and replaces the Muster")
	ui.region_screen.close()
	_fight(3.0, "The war-barges of Ur", "river")
	ui.show_battle(sim.military.last_battle, false)
	await _frames()
	ui.battle_stele.close()

	# The Region: every city, every road, contracts, envoys and reports.
	_stir_region()
	_expect(ui._report_chip.visible and ui.court.has_attention(CourtPanel.REGION), "a homecoming offers its report and lights the Region key")
	ui.court.show_card_for(CourtPanel.REGION)
	await _frames()
	ui.hover.hide_card()
	ui.open_screen(CourtPanel.REGION)
	await _frames()
	_expect(ui.region_screen.is_open() and SimClock.paused, "the Region opens and pauses")
	for city: Dictionary in sim.region.all_cities():
		ui.region_screen.select_city(String(city["id"]))
		ui.region_screen.map.hover(RegionMap.KIND_CITY, String(city["id"]))
		await _frames(1)
		_expect(ui.region_screen.mode == &"city" and ui.region_screen.diplomacy.city_id == String(city["id"]), "diplomacy opens on %s" % city["id"])
	for dest: Dictionary in sim.region.all_destinations(sim):
		ui.region_screen.select_destination(String(dest["id"]))
		ui.region_screen.map.hover(RegionMap.KIND_DESTINATION, String(dest["id"]))
		await _frames(1)
		_expect(ui.region_screen.mode == &"dispatch", "dispatch opens on %s" % dest["id"])
	ui.region_screen.map.hover(RegionMap.KIND_HOME, "home")
	var picked: Dictionary = ui.region_screen.map.click_at(ui.region_screen.map.to_px(sim.region.city(&"ur")["map_pos"]))
	_expect(String(picked.get("id", "")) == "ur" and ui.region_screen.city_id == "ur", "a click on the map selects the city under it")
	ui.region_screen.select_city("eridu")
	var sealed: int = sim.region.active_contracts(sim).size()
	_expect(ui.region_screen.diplomacy.propose("non_aggression") and sim.region.active_contracts(sim).size() == sealed + 1, "a pact is sealed from the diplomacy panel")
	await _frames()
	ui.region_screen.diplomacy.ask_break("non_aggression")
	await _frames(1)
	_expect(ui.handle_cancel() and ui.region_screen.is_open() and ui.region_screen.diplomacy.confirming == "", "Esc withdraws the question, not the screen")
	_expect(sim.region.has_contract(&"eridu", &"non_aggression"), "nothing was broken")
	ui.region_screen.diplomacy.ask_break("non_aggression")
	_expect(ui.region_screen.diplomacy.confirm_break() and sim.region.disfavor_days_left(sim) > 0, "confirming breaks the tablet: Utu's Disfavor")
	ui.events_strip.refresh()
	_expect(ui.events_strip._keys.has("disfavor"), "the Disfavor shows in the omens strip")
	_expect(ui.banner.visible, "the broken oath raises the banner")
	await _frames()
	ui.region_screen.open_envoy("umma")
	_expect(ui.region_screen.mode == &"dispatch" and ui.region_screen.city_id == "umma", "the envoy panel opens for the city")
	ui.region_screen.dispatch.set_cargo("silver", 20.0)
	ui.region_screen._on_back()
	_expect(ui.region_screen.mode == &"city", "back from an envoy returns to the city")
	ui.region_screen.select_destination("elam")
	ui.region_screen.dispatch.set_cargo("silver", 40.0)
	ui.region_screen.dispatch.set_escort("phalanx", 2)
	var away: int = sim.region.active_expeditions(sim).size()
	_expect(ui.region_screen.dispatch.send() > 0 and sim.region.active_expeditions(sim).size() == away + 1, "a caravan is sent from the dispatch panel")
	await _frames()
	ui.region_screen.show_overview()
	await _frames()
	ui.region_screen.close()
	_expect(not SimClock.paused, "closing the Region resumes the clock")
	ui._on_report_chip_pressed()
	await _frames()
	_expect(ui.region_screen.is_open() and ui.region_screen.mode == &"report", "the chip opens the homecoming report")
	_expect(not ui._report_chip.visible and not ui.court.has_attention(CourtPanel.REGION), "reading it clears the chip and the key")
	ui.region_screen._on_back()

	# Let time pass under the open HUD: the caravan comes home, the raid arrives.
	ui.region_screen.close()
	for i in 80:
		sim.step_day()
		if ui.modal.is_open():
			ui._on_modal_option(0)
			if ui.modal.is_open():
				ui._on_modal_dismissed()
		if i % 20 == 0:
			await _frames(1)
	await _frames()

	# A new campaign while the Region and a stele are open: everything closes and rebinds.
	ui.open_screen(CourtPanel.REGION)
	ui.show_battle(sim.military.last_battle, false)
	SimClock.set_paused(true)
	var fresh = CampaignState.new_campaign(13)
	await _frames()
	sim = fresh
	_expect(not ui.overlay_open() and ui.muster.sim == fresh and ui.region_screen.sim == fresh and ui.region_screen.map.sim == fresh, "the war screens rebind to the new campaign")
	_expect(not ui._battle_chip.visible and not ui._report_chip.visible and not ui.court.has_attention(CourtPanel.MUSTER), "no chip or alarm is carried into the new reign")
	_expect(not PauseLock.is_held(), "no pause lock is left behind")
	ui.open_screen(CourtPanel.MUSTER)
	await _frames()
	_expect(ui.muster.is_open(), "the Muster opens on the new campaign")
	ui.open_screen(CourtPanel.REGION)
	await _frames()
	ui.region_screen.select_destination("dilmun")
	await _frames()
	_expect(ui.handle_cancel() and not ui.overlay_open(), "Esc closes the Region on the new campaign")


## Strategy screens, the system menu, stacking with the tablet, and the stele.
## The Great Barge, the stores and the bazaar: inspector ledger, launch question, HUD chip,
## warning marks on the top bar.
func _selftest_economy() -> void:
	ui.tools.set_tool(ToolController.INSPECT)
	ui.inspector.close()
	_expect(not ui._ark_chip.visible, "no Great Barge chip before the hull is unlocked")
	sim.flags["ark_unlocked"] = true
	ui.refresh_ark_chip()
	_expect(ui._ark_chip.visible and ui._ark_chip.text.contains("choose a slip"), "the chip asks for a slip once the hull is unlocked")
	ui._on_ark_chip_pressed()
	_expect(ui.tools.tool == ToolController.BUILD and ui.tools.build_type == &"great_barge", "the chip picks the Great Barge build tool")
	_expect(ui.dock.site_warning == "", "a free bank: no slip warning")
	ui.tools.set_tool(ToolController.INSPECT)

	var flood: float = sim.grid.flood_level
	var hull = _lay_barge(0.45)
	await _frames()
	_expect(hull != null and ui.inspector.is_open() and ui.inspector._ark_box.visible, "the inspector shows the Great Barge ledger")
	_expect(ui._ark_chip.text.contains("45%") and ui._ark_bar.visible, "the chip shows the hull's progress")
	_expect(ui.inspector._materials_label.visible and ui.inspector._materials_label.text.contains("Still to draw"), "the inspector lists the materials still to draw")
	var launch: Button = ui.inspector._actions_box.find_child("Action_launch", true, false)
	_expect(launch != null and launch.disabled, "an unfinished hull cannot be launched")
	ui.tools.set_tool(ToolController.BUILD, &"great_barge")
	_expect(ui.dock.site_warning == "", "no slip warning once the hull is laid down")
	ui.tools.set_tool(ToolController.INSPECT)

	hull.progress = 1.0
	_float_barge(hull)
	ui.inspect_building(hull.id)
	await _frames()
	_expect(ui._ark_chip.text.contains("afloat"), "the chip says the barge is afloat")
	launch = ui.inspector._actions_box.find_child("Action_launch", true, false)
	_expect(launch != null and not launch.disabled, "an afloat, provisioned barge can be launched")
	launch.pressed.emit()
	await _frames()
	_expect(ui.inspector.pending_action == "launch" and not sim.flags.get("ark_launched", false), "launching asks first")
	_expect(ui.inspector._actions_box.find_child("ActionConfirm", true, false) != null, "the launch question offers a confirm key")
	ui.inspector.cancel_action()
	await _frames()
	_expect(ui.inspector.pending_action == "" and not sim.flags.get("ark_launched", false), "the launch can be called off")
	ui.inspector._on_building_action("launch")
	ui.inspector.confirm_action()
	await _frames()
	_expect(sim.flags.get("ark_launched", false) == true, "confirming launches the Great Barge")
	_expect(ui._ark_chip.text.contains("launched"), "the chip records the launch")
	ui._on_ark_chip_pressed()
	_expect(ui.inspector.is_open() and ui.inspector.building_id == hull.id, "the chip opens the barge's ledger")
	_expect(not ui.inspector._demolish_button.get_parent().visible, "a launched barge cannot be pulled down")
	ui.inspector.close()
	# Put the valley back as it was: the rest of the selftest plays an ordinary reign.
	sim.demolish(hull.id)
	for flag: String in ["ark_launched", "ark_passengers", "event_great_deluge", "ark_unlocked", "me_tablets"]:
		sim.flags.erase(flag)
	sim.grid.flood_level = flood
	ui.refresh_ark_chip()
	_expect(not ui._ark_chip.visible, "the chip leaves with the project")

	# Stores and upkeep on the top bar.
	sim.add_resource(&"barley", 4000.0)
	ui.top_bar.refresh()
	_expect(ui.top_bar._alert_icons[&"barley"].visible, "an overflowing granary carries a warning mark")
	var card: Dictionary = ui.top_bar._resource_card(&"barley")
	_expect(not card.get("notes", PackedStringArray()).is_empty(), "the barley card explains the overflow")
	sim.add_resource(&"barley", -3800.0)
	_neglect_upkeep()
	_expect(ui.top_bar._alert_icons[&"mudbrick"].visible and ui.top_bar._alert_icons[&"bitumen"].visible, "unpaid upkeep marks Mudbrick and Bitumen")
	sim.disrepair = 0.0
	sim.canal_disrepair = 0.0
	ui.top_bar.refresh()
	_expect(not ui.top_bar._alert_icons[&"mudbrick"].visible, "the mark clears once the walls are repaired")

	# The bazaar sells what is left in the stall.
	sim.add_resource(&"silver", 300.0)
	sim.bazaar_stock["copper"] = 6.3
	sim.bazaar_stock["tin"] = 0.4
	_inspect(&"quay")
	await _frames()
	var copper_before: float = sim.resource(&"copper")
	var buy_copper: Button = ui.inspector._trade_buttons[&"copper"]
	var buy_tin: Button = ui.inspector._trade_buttons[&"tin"]
	if ui.inspector._trade_box.visible:
		_expect(buy_copper.text.begins_with("Buy 6 ") and not buy_copper.disabled, "the quay offers the six Copper left")
		_expect(buy_tin.disabled and ui.inspector._trade_reason.visible, "an empty stall says why")
		buy_copper.pressed.emit()
		_expect(is_equal_approx(sim.resource(&"copper"), copper_before + 6.0), "one press buys what the stall holds")
	ui.inspector.close()
	await _frames()


func _selftest_screens() -> void:
	ui.tools.set_tool(ToolController.INSPECT)
	ui.inspector.close()
	SimClock.set_speed(2)
	_expect(not SimClock.paused and not ui.overlay_open(), "the clock runs before any screen opens")

	# Book of Royal Decrees: attention, two-step carving, cancel order.
	_expect(not ui.court.has_attention(CourtPanel.DECREES), "the decree key is quiet while the clay is dry")
	_wet_the_clay()
	_expect(ui.court.has_attention(CourtPanel.DECREES), "the decree key asks for attention when a decree can be carved")
	ui.open_screen(CourtPanel.DECREES)
	await _frames()
	_expect(ui.decree_book.is_open() and SimClock.paused, "the book opens and pauses the clock")
	_expect(not ui.tools._enabled, "world tools are off under a screen")
	for def: Dictionary in sim.decrees.all_dilemmas():
		ui.decree_book.select(String(def.get("id", "")))
		await _frames(1)
	var before: int = sim.decrees.history.size()
	var target := ""
	var target_option := ""
	for def: Dictionary in sim.decrees.all_dilemmas():
		for option: Dictionary in def.get("options", []):
			if target == "" and sim.decrees.why_not(sim, StringName(String(def["id"])), StringName(String(option["id"]))) == "":
				target = String(def["id"])
				target_option = String(option["id"])
	_expect(target != "", "some decree can be carved")
	ui.decree_book.select(target)
	ui.decree_book.request_carve(target_option)
	await _frames(1)
	_expect(sim.decrees.history.size() == before, "the first press only asks for confirmation")
	_expect(ui.handle_cancel() and ui.decree_book.is_open(), "Esc withdraws the confirmation, not the book")
	ui.decree_book.request_carve(target_option)
	_expect(ui.decree_book.confirm_carve(target, target_option), "the second press carves the decree")
	_expect(sim.decrees.history.size() == before + 1 and String(sim.decrees.chosen(StringName(target))) == target_option, "the decree is in the book's history")
	_expect(not ui.court.has_attention(CourtPanel.DECREES), "attention clears once the decree is carved")
	await _frames()

	# A petition arriving over the open book must not disturb the pause state.
	ui.show_petition(FAKE_PETITION)
	_expect(ui.modal.is_open() and ui.decree_book.is_open() and SimClock.paused, "the tablet stacks on the book")
	_expect(ui.handle_cancel() and ui.system_menu.is_open(), "Esc on a tablet that demands an answer opens the archive")
	_expect(ui.handle_cancel() and not ui.system_menu.is_open(), "Esc closes the archive again")
	ui._on_modal_option(1)
	_expect(not ui.modal.is_open() and ui.decree_book.is_open() and SimClock.paused, "answering leaves the book open and the clock stopped")
	_expect(ui.handle_cancel() and not ui.decree_book.is_open(), "Esc closes the book")
	_expect(not SimClock.paused, "closing the last overlay restores the running clock")

	# Reverse order: screen closed first, tablet second.
	ui.open_screen(CourtPanel.CHRONICLE)
	ui.show_petition(FAKE_PETITION)
	ui.chronicle.close()
	_expect(SimClock.paused, "the clock stays stopped while the tablet is still open")
	ui._on_modal_option(1)
	_expect(not SimClock.paused and not ui.overlay_open(), "the clock resumes when the tablet closes last")

	# Edubba: study, switch, set aside.
	sim.add_resource(&"insight", 30.0)
	ui.open_screen(CourtPanel.EDUBBA)
	await _frames()
	_expect(ui.edubba.is_open() and SimClock.paused, "the Edubba opens and pauses")
	var ready := ""
	for def: Dictionary in sim.techs.all_techs():
		var id := String(def.get("id", ""))
		ui.edubba.select(id)
		if ready == "" and ui.edubba.state_of(id) == EdubbaScreen.READY:
			ready = id
	await _frames(1)
	_expect(ready != "", "some tablet is ready to study")
	ui.edubba.select(ready)
	ui.edubba.act_on_selected()
	_expect(String(sim.techs.current) == ready and ui.edubba.state_of(ready) == EdubbaScreen.STUDYING, "the selected tablet is being studied")
	ui.events_strip.refresh()
	_expect(ui.events_strip._keys.has("research"), "the HUD shows the current research chip")
	ui.edubba.act_on_selected()
	_expect(String(sim.techs.current) == "", "pressing again sets the tablet aside")
	ui.edubba.act_on_selected()
	ui.open_screen(CourtPanel.CHRONICLE)
	_expect(ui.chronicle.is_open() and not ui.edubba.is_open(), "strategy screens replace one another")
	sim.add_chronicle(&"event", "Self-test line for the chronicle.")
	await _frames()
	ui.open_screen(CourtPanel.CHRONICLE)
	_expect(not ui.chronicle.is_open() and not SimClock.paused, "the same key closes the screen and time resumes")

	# Omens strip and the banner for a great event.
	sim.timeline.start_event(sim, &"gu_edin_drought")
	ui.events_strip.refresh()
	_expect(ui.events_strip._keys.has("event:gu_edin_drought"), "an active event shows in the strip")
	ui.events_strip.show_card_for("event:gu_edin_drought")
	ui.events_strip.show_card_for("research")
	_expect(ui.banner.visible, "a great event raises the banner")
	await _frames()
	ui.hover.hide_card()

	# System menu: pages, a named save, Esc order; Esc with nothing selected opens it.
	_expect(ui.handle_cancel() and ui.system_menu.is_open() and SimClock.paused, "Esc with nothing selected opens the system menu")
	for page in [SystemMenu.PAGE_SAVE, SystemMenu.PAGE_LOAD, SystemMenu.PAGE_MAIN]:
		ui.system_menu.show_page(page)
		await _frames(1)
	ui.system_menu.show_page(SystemMenu.PAGE_SAVE)
	var toasts_before: int = ui.toasts.get_child_count()
	_expect(ui.system_menu.save_to("selftest_slot"), "saving to a named slot succeeds")
	_expect(SaveManager.has_slot("selftest_slot"), "the slot exists on disk")
	_expect(ui.toasts.get_child_count() > toasts_before, "saving raises a toast")
	SaveManager.delete_slot("selftest_slot")
	ui.system_menu._ask_leave(true)
	_expect(ui.handle_cancel() and ui.system_menu.is_open() and ui.system_menu.page == SystemMenu.PAGE_MAIN, "Esc steps back to the menu's first page")
	_expect(ui.handle_cancel() and not ui.system_menu.is_open() and not SimClock.paused, "Esc closes the menu and time resumes")
	ui.tools.set_tool(ToolController.CANAL)
	_expect(ui.handle_cancel() and ui.tools.tool == ToolController.INSPECT and not ui.system_menu.is_open(), "Esc cancels the tool before opening the menu")

	# A new campaign while a screen is open: everything closes and rebinds.
	ui.open_screen(CourtPanel.DECREES)
	var again = CampaignState.new_campaign(12)
	await _frames()
	sim = again
	_expect(not ui.overlay_open() and ui.decree_book.sim == again and ui.edubba.sim == again and ui.chronicle.sim == again and ui.events_strip.sim == again and ui.court.sim == again, "screens rebind to the new campaign")
	_expect(SimClock.paused and not PauseLock.is_held(), "a new campaign starts paused with no pause lock left behind")

	# Campaign end: the stele, the King List, staying to survey.
	for i in 40:
		sim.step_day()
	var list_before: int = KingList.size()
	SimClock.set_speed(1)
	sim.end_campaign(&"defeat_unrest")
	await _frames()
	_expect(ui.stele.is_open() and SimClock.paused, "the stele opens when the campaign ends")
	_expect(KingList.size() == list_before + 1, "the reign is engraved into the King List")
	_expect(String(ui.stele.summary.get("outcome", "")) == "defeat_unrest" and int(ui.stele.summary.get("years", 0)) == 1, "the stele shows the reign's summary")
	ui.open_screen(CourtPanel.DECREES)
	_expect(not ui.decree_book.is_open(), "no screen opens over the stele")
	_expect(ui.handle_cancel() and not ui.stele.is_open() and SimClock.paused, "staying puts the stele aside and leaves the clock paused")
	_expect(ui._stele_chip.visible, "a chip offers the stele again")
	ui._on_stele_chip_pressed()
	await _frames()
	_expect(ui.stele.is_open() and KingList.size() == list_before + 1, "reading the stele again does not engrave it twice")
	ui.stele.handle_cancel()
	KingList.clear()
	await _frames()
