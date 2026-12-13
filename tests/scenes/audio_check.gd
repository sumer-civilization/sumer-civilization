extends Node
## Scene-tree check for the AudioDirector autoload (needs autoloads, so it is not part of
## tools/test.sh):
##   godot --headless --path . res://tests/scenes/audio_check.tscn
## Boots the director with whatever audio driver there is (the dummy one in headless runs),
## renders the whole sound table in the background thread, starts a campaign, fires every
## hook once and reports PASS only when each produced its sound and the engine logged no
## error or warning on the way.

const SoundTable := preload("res://scripts/audio/sound_table.gd")
const AmbienceLogic := preload("res://scripts/audio/ambience_logic.gd")
const BasinGrid := preload("res://scripts/sim/basin_grid.gd")
const MapGenerator := preload("res://scripts/sim/map_generator.gd")

const SETTINGS_PATH := "user://__audio_selftest.cfg"
## Longer than the rate limiter's burst window, so consecutive steps never collide.
const STEP_SECONDS := 0.14


## Counts everything the engine logs as an error or a warning while the check runs.
class ErrorCounter:
	extends Logger
	var count := 0
	var first := ""
	var _lock := Mutex.new()

	func _log_error(function: String, file: String, line: int, code: String, rationale: String, _editor_notify: bool, _error_type: int, _script_backtraces: Array[ScriptBacktrace]) -> void:
		_lock.lock()
		count += 1
		if first == "":
			first = "%s:%d %s: %s %s" % [file, line, function, code, rationale]
		_lock.unlock()


## Stands in for scripts/ui/screen_panel.gd: any scripted Control with these two signals.
class FakeScreen:
	extends Control
	signal opened
	signal closed


## Stands in for the clay tablet's options: a scripted Control with a `pressed` signal.
class FakeOption:
	extends PanelContainer
	signal pressed


## Stands in for scripts/world/atmosphere.gd.
class FakeAtmosphere:
	extends Node3D
	signal mood_changed(mood: StringName)
	signal storm_changed(amount: float)
	signal lightning_struck
	var mood: StringName = &"golden"
	var storm_amount := 0.0


var _ok := true
var _errors := ErrorCounter.new()


func _ready() -> void:
	OS.add_logger(_errors)
	await _run()
	OS.remove_logger(_errors)
	if _errors.count > 0:
		print("  FAILED: the engine logged %d error(s) / warning(s); first: %s" % [_errors.count, _errors.first])
		_ok = false
	print("AudioDirector check: ", "PASS" if _ok else "FAIL")
	get_tree().quit(0 if _ok else 1)


func _run() -> void:
	var director := AudioDirector
	var original_path: String = director.settings_path
	director.settings_path = SETTINGS_PATH
	director.reload_settings()
	director.stinger_lockout_ms = 0
	SaveManager.autosave_enabled = false

	# --- Buses -----------------------------------------------------------------------------
	for bus in SoundTable.BUSES:
		var index := AudioServer.get_bus_index(bus)
		_expect(index >= 0, "bus %s exists" % bus)
		if index > 0:
			_expect(AudioServer.get_bus_send(index) == &"Master", "bus %s sends to Master" % bus)
	_expect(AudioServer.get_bus_effect_count(0) >= 1, "limiter on the master bus")
	_expect(is_equal_approx(director.bus_volume(&"Master"), 0.7), "default master volume is moderate")
	print("  startup: %.1f ms (driver %s)" % [director.startup_ms, AudioServer.get_driver_name()])
	_expect(director.startup_ms < 300.0, "startup under 300 ms")

	# --- Background rendering --------------------------------------------------------------
	var t0 := Time.get_ticks_msec()
	director.set_synthesis_enabled(true)
	_expect(director.is_sound_ready(&"ui_click"), "click is rendered at once")
	while not director.all_ready() and Time.get_ticks_msec() - t0 < 120000:
		await get_tree().process_frame
	_expect(director.all_ready(), "every sound rendered (%d of %d)" % [director.sounds_ready(), SoundTable.count()])
	print("  rendered %d sounds: %.0f ms of background work, %.1f s wall clock" % [
		director.sounds_ready(), director.synthesis_ms, (Time.get_ticks_msec() - t0) / 1000.0])
	for id in SoundTable.ids():
		var stream := director.stream_of(id) as AudioStreamWAV
		if stream == null:
			_expect(false, "stream for %s" % id)
			continue
		var entry := SoundTable.entry(id)
		if bool(entry["loop"]):
			_expect(stream.loop_mode == AudioStreamWAV.LOOP_FORWARD and stream.stereo, "%s is a stereo loop" % id)
		_expect(stream.get_length() >= float(entry["min_seconds"]) - 0.01, "%s has its length" % id)
	for bed in AmbienceLogic.BEDS:
		_expect(director.ambience.has_stream(bed), "ambience bed %s loaded" % bed)

	# --- Volume settings -------------------------------------------------------------------
	director.set_bus_volume(&"Music", 0.35)
	director.set_bus_volume(&"UI", 0.0)
	director.set_muted(true)
	_expect(AudioServer.is_bus_mute(0), "mute reaches the master bus")
	_expect(absf(AudioServer.get_bus_volume_db(AudioServer.get_bus_index(&"Music")) - linear_to_db(0.35)) < 0.01, "music volume reaches the bus")
	_expect(AudioServer.get_bus_volume_db(AudioServer.get_bus_index(&"UI")) <= -79.0, "zero volume silences the bus")
	director.save_settings()
	director.set_bus_volume(&"Music", 0.9)
	director.set_muted(false)
	director.reload_settings()
	_expect(is_equal_approx(director.bus_volume(&"Music"), 0.35), "music volume survives a reload")
	_expect(director.is_muted(), "mute survives a reload")
	director.reset_volumes()
	_expect(not director.is_muted() and is_equal_approx(director.bus_volume(&"UI"), 0.8), "reset restores the defaults")
	# A change is written by itself, a moment later (a dragged slider must not hit the disk
	# on every frame).
	director.save_settings()
	DirAccess.remove_absolute(SETTINGS_PATH)
	director.set_bus_volume(&"SFX", 0.5)
	await get_tree().process_frame
	await get_tree().process_frame
	_expect(not FileAccess.file_exists(SETTINGS_PATH), "a volume change is not written at once")
	await get_tree().create_timer(1.0).timeout
	_expect(FileAccess.file_exists(SETTINGS_PATH), "but it is written shortly afterwards")
	director.reset_volumes()

	# --- One-shots and the rate limiter ----------------------------------------------------
	await _settle()
	_expect(director.play(&"ui_click"), "play() starts a rendered sound")
	_expect(not director.play(&"ui_click"), "an immediate repeat is rate-limited")
	_expect(not director.play(&"no_such_sound"), "unknown ids are refused")
	_expect(not director.play(&"amb_river"), "looping beds are not one-shots")

	# --- Interface hooks -------------------------------------------------------------------
	var button := Button.new()
	add_child(button)
	await _settle()
	await _fires(&"ui_click", func() -> void: button.pressed.emit(), "button press")
	await _fires(&"ui_hover", func() -> void: button.mouse_entered.emit(), "button hover")
	button.disabled = true
	var hovers := _count(&"ui_hover")
	button.mouse_entered.emit()
	_expect(_count(&"ui_hover") == hovers, "a disabled button does not tick on hover")
	button.disabled = false
	button.set_meta(&"audio_click", &"petition_stamp")
	await _fires(&"petition_stamp", func() -> void: button.pressed.emit(), "button with its own press sound")
	button.set_meta(&"audio_silent", true)
	var clicks := _count(&"petition_stamp")
	await _settle()
	button.pressed.emit()
	_expect(_count(&"petition_stamp") == clicks, "a silenced button stays silent")
	var option := FakeOption.new()
	add_child(option)
	await _fires(&"ui_click", func() -> void: option.pressed.emit(), "scripted control with a pressed signal")
	var screen := FakeScreen.new()
	add_child(screen)
	await _fires(&"ui_open", func() -> void: screen.opened.emit(), "screen opened")
	await _fires(&"ui_close", func() -> void: screen.closed.emit(), "screen closed")
	await _fires(&"save_press", func() -> void: SaveManager.saved.emit("slot"), "save written")
	await _fires(&"ui_denied", func() -> void: SaveManager.failed.emit("no"), "save failed")

	# --- Scene context ---------------------------------------------------------------------
	_expect(director.scene_kind() == &"", "no ambience context without a world")
	var atmosphere := FakeAtmosphere.new()
	atmosphere.name = "Atmosphere"
	add_child(atmosphere)
	await get_tree().create_timer(1.0).timeout
	_expect(director.scene_kind() == &"world", "an Atmosphere node makes it the world scene")
	_expect(director.ambience.targets[AmbienceLogic.RIVER] > 0.9, "river bed by day")
	_expect(director.ambience.level(&"amb_river") > 0.9, "beds come in quickly when the scene changes")
	_expect(is_zero_approx(director.ambience.targets[AmbienceLogic.CITY]), "no city murmur without a city")

	# --- Campaign hooks --------------------------------------------------------------------
	var before_banner := _count(&"act_banner")
	var sim = CampaignState.new_campaign(11)
	await get_tree().create_timer(0.4).timeout
	_expect(_count(&"act_banner") == before_banner + 1, "a new reign opens with the act stinger")
	_expect(director.ambience.targets[AmbienceLogic.CITY] > 0.0, "city murmur follows the population")
	_expect(director.music.mode == &"calm", "calm music in Act I (got %s)" % director.music.mode)
	_expect(director.music.thin, "the music thins out while the clock is paused")
	SimClock.set_paused(false)
	await get_tree().process_frame
	await get_tree().process_frame
	_expect(not director.music.thin, "and fills in again when it runs")
	SimClock.set_paused(true)
	for i in 3:
		sim.step_day()
		await get_tree().process_frame
	await _settle()

	for kind: StringName in [&"info", &"good", &"warning", &"crisis"]:
		await _fires(StringName("toast_%s" % kind), func() -> void: sim.notice.emit(kind, "test"), "notice %s" % kind)

	var start := MapGenerator.start_tile(sim.grid)
	sim.add_resource(&"mudbrick", 500.0)
	sim.add_resource(&"bitumen", 200.0)
	var spot: Vector2i = sim.find_build_spot(&"house", start)
	_expect(spot.x >= 0, "a house fits somewhere")
	var placed: Array[int] = [0]
	await _fires(&"build_place", func() -> void: placed[0] = sim.place_building(&"house", spot.x, spot.y), "building placed")
	var house_id := placed[0]
	var house = sim.building(house_id)
	_expect(house != null, "the house exists")
	if house != null:
		await _fires(&"build_complete", func() -> void:
			house.progress = 1.0
			sim.building_changed.emit(house), "construction finished")
		await _fires(&"build_upgrade", func() -> void:
			house.upgrading = true
			sim.building_changed.emit(house), "upgrade begun")
		await _fires(&"build_complete", func() -> void:
			house.upgrading = false
			house.level += 1
			sim.building_changed.emit(house), "upgrade finished", 1.6)
		await _fires(&"build_demolish", func() -> void: sim.demolish(house_id), "building demolished")

	var canal := _diggable(sim)
	_expect(canal.x >= 0, "a canal can be dug somewhere")
	if canal.x >= 0:
		await _fires(&"canal_dig", func() -> void: sim.dig_canal(canal.x, canal.y), "canal dug")
		await _fires(&"sluice_place", func() -> void: sim.place_sluice(canal.x, canal.y), "sluice fitted")
		await _fires(&"sluice_toggle", func() -> void: sim.toggle_sluice(canal.x, canal.y), "sluice toggled")
		await _fires(&"canal_fill", func() -> void: sim.fill_canal(canal.x, canal.y), "canal filled")

	await _fires(&"petition_arrive", func() -> void: sim.narrative.petition_raised.emit({}), "petition raised")
	await _fires(&"petition_stamp", func() -> void: sim.narrative.petition_resolved.emit({}, 0), "petition answered")
	var stamps := _count(&"petition_stamp")
	await _settle()
	sim.narrative.petition_resolved.emit({}, -1)
	await _settle()
	_expect(_count(&"petition_stamp") == stamps, "an unanswered petition is not stamped")
	await _fires(&"decree_enact", func() -> void: sim.decrees.decree_enacted.emit(&"a", &"b"), "decree enacted")
	await _fires(&"stylus", func() -> void: sim.techs.research_started.emit(&"x"), "research started")
	await _fires(&"tech_inscribed", func() -> void: sim.techs.tech_researched.emit(&"x"), "tech inscribed")
	await _fires(&"act_banner", func() -> void: sim.timeline.act_started.emit({"act": 2}), "act banner", 8.2)
	await _fires(&"event_start", func() -> void: sim.timeline.event_started.emit({"id": "receding_silt"}), "timeline event")
	await _fires(&"omen", func() -> void: sim.timeline.omen_foretold.emit({}), "omen")
	await _fires(&"battle_won", func() -> void: sim.military.battle_fought.emit({"won": true}), "battle won")
	await _fires(&"battle_lost", func() -> void: sim.military.battle_fought.emit({"won": false}), "battle lost")
	await _fires(&"expedition_return", func() -> void: sim.region.expedition_returned.emit({"success": true}), "expedition returned")
	await _fires(&"expedition_failed", func() -> void: sim.region.expedition_returned.emit({"success": false}), "expedition failed")
	await _fires(&"raid_horn", func() -> void: sim.region.raid_foretold.emit({}), "raid foretold")
	await _fires(&"year_turn", func() -> void: sim.year_advanced.emit(2), "new year")
	await _fires(&"chronicle", func() -> void: sim.chronicle_added.emit({}), "chronicle line")

	# A stinger silences the toast that arrives with it.
	var toasts := _count(&"toast_good")
	var horns := _count(&"raid_horn")
	await get_tree().create_timer(6.1).timeout
	sim.notice.emit(&"good", "with a stinger")
	sim.region.raid_foretold.emit({})
	await _settle()
	_expect(_count(&"raid_horn") == horns + 1 and _count(&"toast_good") == toasts, "a toast gives way to a stinger")
	_expect(director.music.duck_db() < -0.5, "the stinger ducks the music")

	# Bulk stepping (fast-forward) plays nothing.
	var total_before := _total()
	for i in 30:
		sim.step_day()
	sim.notice.emit(&"crisis", "during a fast-forward")
	await _settle()
	_expect(_total() == total_before, "30 days in one frame make no sound")

	# --- Weather and music -----------------------------------------------------------------
	await get_tree().create_timer(0.4).timeout
	_expect(director.music.mode == &"tense", "a raid warning makes the music tense (got %s)" % director.music.mode)
	atmosphere.mood = &"storm"
	atmosphere.storm_amount = 1.0
	atmosphere.mood_changed.emit(&"storm")
	await get_tree().create_timer(0.1).timeout
	_expect(director.ambience.targets[AmbienceLogic.STORM] > 0.9, "storm bed in a storm")
	_expect(director.ambience.targets[AmbienceLogic.RIVER] < 0.5, "the river steps back in a storm")
	var thunder := _count(&"thunder_1") + _count(&"thunder_2") + _count(&"thunder_3")
	atmosphere.lightning_struck.emit()
	await get_tree().create_timer(1.6).timeout
	_expect(_count(&"thunder_1") + _count(&"thunder_2") + _count(&"thunder_3") == thunder + 1, "lightning is followed by thunder")

	await get_tree().create_timer(6.0).timeout
	await _fires(&"deluge_begin", func() -> void: sim.timeline.event_started.emit({"id": "great_deluge"}), "the Deluge begins")
	await get_tree().create_timer(0.4).timeout
	_expect(director.music.mode == &"dark", "dark music during the Deluge (got %s)" % director.music.mode)
	_expect(director.music.drone_level() > 0.0, "the drone fades in")

	# The score plays by itself: a phrase must have started by now.
	var waited := 0.0
	while director.music.notes_played == 0 and waited < 30.0:
		await get_tree().create_timer(0.25).timeout
		waited += 0.25
	_expect(director.music.phrases_played > 0 and director.music.notes_played > 0, "the score plays notes")

	await _fires(&"victory", func() -> void: sim.campaign_ended.emit(&"victory_ziggurat"), "victory", 10.2)
	await _fires(&"defeat", func() -> void: sim.campaign_ended.emit(&"defeat_famine"), "defeat")

	# A new campaign rebinds: the old simulation no longer makes a sound.
	var old_sim = sim
	sim = CampaignState.new_campaign(12)
	await _settle()
	var count_before := _total()
	old_sim.notice.emit(&"crisis", "from the old reign")
	await _settle()
	_expect(_total() == count_before, "the previous campaign is unbound")
	await get_tree().create_timer(1.3).timeout
	await _fires(&"toast_info", func() -> void: sim.notice.emit(&"info", "new reign"), "the new campaign is bound")

	atmosphere.queue_free()
	await get_tree().create_timer(0.4).timeout
	_expect(director.scene_kind() == &"", "context cleared when the Atmosphere goes")

	# The audition override used by tests/visual/audio_demo.tscn.
	director.set_context_override({"scene": &"world", "mood": &"drought", "population": 250, "music": &"tense"})
	await get_tree().process_frame
	await get_tree().process_frame
	_expect(director.scene_kind() == &"world" and director.music.mode == &"tense", "a context override steers the music")
	_expect(director.ambience.targets[AmbienceLogic.DROUGHT] > 0.9, "and the ambience")
	director.set_context_override({})
	await get_tree().create_timer(0.4).timeout
	_expect(director.scene_kind() == &"", "and can be lifted")

	for id: StringName in director.IMMEDIATE + director.THUNDER + director.TOAST_SOUNDS.values() + director.EVENT_SOUNDS.values():
		_expect(SoundTable.has(id), "hook sound %s is in the table" % id)

	if not OS.get_cmdline_user_args().has("--no-world"):
		await _world_stage()

	# --- Clean up --------------------------------------------------------------------------
	director.save_settings()
	if FileAccess.file_exists(SETTINGS_PATH):
		DirAccess.remove_absolute(SETTINGS_PATH)
	director.settings_path = original_path
	director.reload_settings()
	# The engine reports leaked instances when it quits while a stream is playing.
	director.shutdown()
	_expect(not director.play(&"ui_click"), "nothing plays after shutdown")
	await get_tree().create_timer(0.25).timeout


## The real world scene with its HUD, and a scripted ruler building a town for two years,
## one day per frame: the hooks must find the real nodes and the real signals.
func _world_stage() -> void:
	var director := AudioDirector
	var sim = CampaignState.new_campaign(21)
	var world: Node = load("res://scenes/world_basin.tscn").instantiate()
	add_child(world)
	await get_tree().create_timer(0.5).timeout
	_expect(director.scene_kind() == &"world", "the world scene is recognised by its Atmosphere")
	var buttons := _hooked(world)
	_expect(buttons >= 10, "the HUD's buttons are hooked (%d)" % buttons)
	_expect(director.ambience.targets[AmbienceLogic.RIVER] > 0.0, "the river bed is asked for")

	var before: Dictionary = director.play_counts.duplicate()
	var ruler = load("res://tests/test_economy_town.gd").new(sim)
	var t0 := Time.get_ticks_msec()
	for i in 720:
		ruler.play_day()
		await get_tree().process_frame
	var seconds := (Time.get_ticks_msec() - t0) / 1000.0
	var played := {}
	var total := 0
	for id: StringName in director.play_counts:
		var n := int(director.play_counts[id]) - int(before.get(id, 0))
		if n > 0:
			played[id] = n
			total += n
	print("  world: 720 days in %.1f s, %d buildings, %d sounds: %s" % [seconds, sim.buildings.size(), total, played])
	_expect(int(played.get(&"build_place", 0)) > 0, "the ruler's buildings are heard being placed")
	_expect(int(played.get(&"build_complete", 0)) > 0, "and finished")
	_expect(int(played.get(&"canal_dig", 0)) > 0, "the ruler's canals are heard")
	_expect(int(played.get(&"year_turn", 0)) + int(played.get(&"act_banner", 0)) > 0, "the years turn")
	var toasts := 0
	for kind: StringName in director.TOAST_SOUNDS.values():
		toasts += int(played.get(kind, 0))
	_expect(toasts > 0, "notices are heard")
	_expect(total < seconds * 12.0 + 10.0, "the rate limits hold at speed (%d sounds in %.1f s)" % [total, seconds])
	world.queue_free()
	await get_tree().create_timer(0.4).timeout
	_expect(director.scene_kind() == &"", "context cleared when the world goes")


func _hooked(node: Node) -> int:
	var count := 1 if node.has_meta(&"_audio_hooked") else 0
	for child in node.get_children():
		count += _hooked(child)
	return count


## Runs `action` and expects the play count of `id` to rise by one. `wait_first` seconds
## are waited beforehand for sounds whose own rate limit is long.
func _fires(id: StringName, action: Callable, label: String, wait_first: float = 0.0) -> void:
	if wait_first > 0.0:
		await get_tree().create_timer(wait_first).timeout
	await _settle()
	var before := _count(id)
	action.call()
	await get_tree().process_frame
	await get_tree().process_frame
	_expect(_count(id) == before + 1, "%s plays %s" % [label, id])


func _settle() -> void:
	await get_tree().create_timer(STEP_SECONDS).timeout


func _count(id: StringName) -> int:
	return int(AudioDirector.play_counts.get(id, 0))


func _total() -> int:
	var sum := 0
	for id in AudioDirector.play_counts:
		sum += int(AudioDirector.play_counts[id])
	return sum


func _diggable(sim) -> Vector2i:
	for y in BasinGrid.SIZE:
		for x in BasinGrid.SIZE:
			if bool(sim.can_dig_canal(x, y).get("ok", false)):
				return Vector2i(x, y)
	return Vector2i(-1, -1)


func _expect(condition: bool, label: String) -> void:
	if not condition:
		print("  FAILED: ", label)
		_ok = false
