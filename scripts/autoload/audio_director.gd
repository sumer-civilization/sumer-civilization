extends Node
## Autoload "AudioDirector": all sound in the game. There are no audio assets; every sound
## is synthesised from the table in scripts/audio/sound_table.gd.
##
## What it does:
## - Buses, created in code: Master -> Music, Ambience, SFX, UI. Volumes (linear 0..1) and
##   the mute flag are stored in the [audio] section of user://settings.cfg.
## - One-shots: `play(id)` on a small pool of players, rate-limited per sound.
## - Ambience beds cross-faded by scene, weather and city (scripts/audio/ambience_player.gd).
## - A generative lyre-and-drum score (scripts/audio/music_player.gd), ducked under stingers.
## - Hooks: everything is wired from here by listening to CampaignState, the simulation's
##   signals, SimClock, SaveManager, the world scene's Atmosphere node and every button that
##   enters the tree. No other script needs to know about audio.
##
## Synthesis runs in a background thread after launch (a few seconds of one core in total);
## a sound asked for before it is ready is skipped, never waited for. Without an audio
## device (headless runs, `--audio-driver Dummy`) nothing is synthesised at all unless
## `set_synthesis_enabled(true)` is called or `--audio-synth` is passed as a user argument.
##
## For UI code:
##   AudioDirector.play(&"ui_denied")                       # any id of the sound table
##   AudioDirector.set_bus_volume(&"Music", slider.value)   # 0..1; also &"Master", &"Ambience", &"SFX", &"UI"
##   AudioDirector.bus_volume(&"Music")
##   AudioDirector.set_muted(true) / AudioDirector.is_muted()
## A button stays silent with `button.set_meta(&"audio_silent", true)` and gets its own
## press sound with `button.set_meta(&"audio_click", &"petition_stamp")`.

const SoundTable := preload("res://scripts/audio/sound_table.gd")
const SoundBank := preload("res://scripts/audio/sound_bank.gd")
const AudioSettings := preload("res://scripts/audio/audio_settings.gd")
const RateLimiter := preload("res://scripts/audio/rate_limiter.gd")
const AmbienceLogic := preload("res://scripts/audio/ambience_logic.gd")
const AmbiencePlayer := preload("res://scripts/audio/ambience_player.gd")
const MusicPlayer := preload("res://scripts/audio/music_player.gd")
const MusicScheduler := preload("res://scripts/audio/music_scheduler.gd")

signal volume_changed(bus: StringName, linear: float)
signal muted_changed(muted: bool)
## Emitted on the main thread each time a sound has finished rendering.
signal sound_ready(id: StringName)
## Emitted once every sound of the table has been rendered.
signal all_sounds_ready

const MENU_SCENE := "res://scenes/main_menu.tscn"
const ONE_SHOT_PLAYERS := 12
## Rendered on the main thread at launch so the very first click already sounds.
const IMMEDIATE: Array[StringName] = [&"ui_click", &"ui_hover"]
## More simulated days than this in one frame is bulk stepping (dev fast-forward, loading):
## the sounds of those days are dropped. SimClock itself never exceeds 4 days per frame.
const BULK_DAYS := 4
## Most simulation-driven sounds started in one frame.
const MAX_PER_FLUSH := 3
## A new reign still gets its opening stinger if the world appears within this many days.
const OPENING_DAYS := 3
## Seconds between looks at the scene and the simulation (ambience and music context).
const POLL_SECONDS := 0.25
const SETTINGS_SAVE_DELAY := 0.6
const CEILING_DB := -1.0

const TOAST_SOUNDS := {
	&"info": &"toast_info", &"good": &"toast_good", &"warning": &"toast_warning", &"crisis": &"toast_crisis",
}
## Timeline events with a sound of their own; the others use &"event_start".
const EVENT_SOUNDS := {
	&"great_deluge": &"deluge_begin", &"seven_day_deluge": &"deluge_begin",
	&"anzu_storm": &"thunder_2", &"elamite_incursion": &"raid_horn",
}
const DELUGE_EVENTS: Array[StringName] = [&"great_deluge", &"seven_day_deluge"]
const DROUGHT_EVENT: StringName = &"gu_edin_drought"
const THUNDER: Array[StringName] = [&"thunder_1", &"thunder_2", &"thunder_3"]
## Seconds of raised tension in the music after a raid warning / a battle.
const RAID_TENSION_SECONDS := 45.0
const BATTLE_TENSION_SECONDS := 20.0
## Canal byte values of BasinGrid.Canal.
const CANAL_PLAIN := 1
const CANAL_SLUICE_OPEN := 2
const CANAL_SLUICE_CLOSED := 3

## A musical stinger (one that ducks the music) keeps other such stingers out this long.
var stinger_lockout_ms := 1500
## File the volume settings are read from and written to.
var settings_path := AudioSettings.DEFAULT_PATH
var settings := AudioSettings.new()
var ambience: AmbiencePlayer
var music: MusicPlayer
## False while there is no audio device: `play()` then only counts requests.
var synthesis_enabled := false
## Milliseconds `_ready()` took, including the sounds rendered at once.
var startup_ms := 0.0
## Milliseconds of background rendering so far.
var synthesis_ms := 0.0
## id -> number of times `play()` accepted it (played or, without a stream, would have).
var play_counts: Dictionary = {}

var _limiter := RateLimiter.new()
var _streams: Dictionary = {}              ## id -> AudioStreamWAV
var _players: Array[AudioStreamPlayer] = []
var _player_started := PackedInt64Array()
var _rng := RandomNumberGenerator.new()
var _duck_effect: AudioEffectAmplify

# Background rendering.
var _thread: Thread
var _mutex := Mutex.new()
var _queue: Array[StringName] = []         ## guarded by _mutex
var _abort := false                        ## guarded by _mutex
var _all_ready_announced := false

# Simulation hooks.
var _sim                                   ## scripts/sim/game_sim.gd instance (or null)
var _connections: Array = []               ## [[Signal, Callable]] made on the current sim
var _pending: Array[StringName] = []       ## sim-driven sounds waiting for this frame's flush
var _days_this_frame := 0
var _building_state: Dictionary = {}       ## building id -> packed state (see _pack_building)
var _canal_counts := Vector3i.ZERO         ## plain canals, open sluices, closed sluices
var _last_stinger_ms := -1000000
var _deluge := false
var _drought := false
var _tension_until_ms := 0
var _opening_pending := false              ## a new reign waits for the world to appear

# Scene context.
var _atmosphere: Node
var _scene_kind: StringName = &""
var _poll := 0.0
var _thunder_delay := -1.0
var _settings_dirty := false
var _shut_down := false
var _override: Dictionary = {}
var _settings_timer := 0.0


func _ready() -> void:
	var t0 := Time.get_ticks_usec()
	process_mode = Node.PROCESS_MODE_ALWAYS
	_rng.seed = 0x5EED
	settings.load_from(settings_path)
	_setup_buses()
	_apply_volumes()

	for i in ONE_SHOT_PLAYERS:
		var player := AudioStreamPlayer.new()
		player.name = "OneShot%d" % i
		add_child(player)
		_players.append(player)
	_player_started.resize(ONE_SHOT_PLAYERS)
	_player_started.fill(0)

	ambience = AmbiencePlayer.new()
	ambience.name = "Ambience"
	add_child(ambience)
	ambience.setup(SoundTable.BUS_AMBIENCE)

	music = MusicPlayer.new()
	music.name = "Music"
	add_child(music)
	music.setup(SoundTable.BUS_MUSIC, stream_of, _duck_effect)

	get_tree().node_added.connect(_on_node_added)
	SimClock.paused_changed.connect(_on_paused_changed)
	SimClock.speed_changed.connect(_on_speed_changed)
	CampaignState.campaign_started.connect(_on_campaign_started)
	if SaveManager.has_signal(&"saved"):
		SaveManager.saved.connect(_on_saved)
	if SaveManager.has_signal(&"failed"):
		SaveManager.failed.connect(_on_save_failed)
	if CampaignState.sim != null:
		_on_campaign_started(CampaignState.sim)
	_on_paused_changed(SimClock.paused)
	_on_speed_changed(SimClock.speed)

	var wanted := AudioServer.get_driver_name() != "Dummy" or OS.get_cmdline_user_args().has("--audio-synth")
	if wanted:
		set_synthesis_enabled(true)
	startup_ms = (Time.get_ticks_usec() - t0) / 1000.0


func _exit_tree() -> void:
	_stop_thread()
	stop_all()
	if _settings_dirty:
		save_settings()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		shutdown()
	elif what == NOTIFICATION_APPLICATION_PAUSED or what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		# A pending volume change is written at once when the player leaves the window.
		if _settings_dirty:
			save_settings()


# --- Public API ----------------------------------------------------------------------------

## Plays a one-shot from the sound table. `volume_db` is added to the sound's own level,
## `pitch_variation` (+- fraction of the playback rate) to its built-in variation. Returns
## true when a player was started; false when the id is unknown, the sound is rate-limited,
## it is a looping bed, or it has not been rendered (yet).
func play(id: StringName, volume_db: float = 0.0, pitch_variation: float = 0.0) -> bool:
	var entry: Dictionary = SoundTable.entry(id)
	if entry.is_empty() or bool(entry["loop"]) or _shut_down:
		return false
	var now := Time.get_ticks_msec()
	if not _limiter.allow(id, now, float(entry["gap"])):
		return false
	play_counts[id] = int(play_counts.get(id, 0)) + 1
	var stream: AudioStreamWAV = _streams.get(id)
	if stream == null:
		_request(id)
		return false
	var index := _free_player()
	var player := _players[index]
	_player_started[index] = now
	player.stream = stream
	player.bus = entry["bus"]
	player.volume_db = volume_db
	var variation := float(entry["pitch"]) + maxf(pitch_variation, 0.0)
	player.pitch_scale = 1.0 if variation <= 0.0 else 1.0 + _rng.randf_range(-variation, variation)
	player.play()
	var duck := float(entry["duck_db"])
	if duck > 0.0:
		music.duck(duck, stream.get_length())
	return true


## Linear volume 0..1 of &"Master", &"Music", &"Ambience", &"SFX" or &"UI"; saved shortly
## afterwards.
func set_bus_volume(bus: StringName, linear: float) -> void:
	if not settings.set_volume(bus, linear):
		return
	_apply_volumes()
	_mark_settings_dirty()
	volume_changed.emit(bus, settings.volume(bus))


func bus_volume(bus: StringName) -> float:
	return settings.volume(bus)


func set_muted(value: bool) -> void:
	if settings.muted == value:
		return
	settings.muted = value
	_apply_volumes()
	_mark_settings_dirty()
	muted_changed.emit(value)


func is_muted() -> bool:
	return settings.muted


## Back to the default volumes, unmuted.
func reset_volumes() -> void:
	settings.reset()
	_apply_volumes()
	_mark_settings_dirty()
	for bus in SoundTable.BUSES:
		volume_changed.emit(bus, settings.volume(bus))
	muted_changed.emit(false)


## Writes the volume settings now (they are otherwise written a moment after a change).
func save_settings() -> void:
	_settings_dirty = false
	var err := settings.save_to(settings_path)
	if err != OK:
		push_warning("AudioDirector: could not write %s (error %d)" % [settings_path, err])


## Re-reads the volume settings from `settings_path` and applies them.
func reload_settings() -> void:
	settings.reset()
	settings.load_from(settings_path)
	_apply_volumes()


## Starts (or stops) rendering the sound table in the background. On by default when an
## audio device exists.
func set_synthesis_enabled(value: bool) -> void:
	if synthesis_enabled == value:
		return
	synthesis_enabled = value and not _shut_down
	if not synthesis_enabled:
		_stop_thread()
		return
	var t0 := Time.get_ticks_usec()
	for id in IMMEDIATE:
		if not _streams.has(id):
			_deliver(id, SoundBank.build(id), 0)
	synthesis_ms += (Time.get_ticks_usec() - t0) / 1000.0
	_mutex.lock()
	_abort = false
	_queue = _render_order()
	_mutex.unlock()
	_start_thread()


## Silences the director for good: stops every player and the background rendering and
## ignores further requests. The engine reports "ObjectDB instances leaked at exit" when it
## quits while a stream is still playing, so call this a few frames before
## `get_tree().quit()` for a clean exit (closing the window does it by itself).
func shutdown() -> void:
	if _shut_down:
		return
	_shut_down = true
	_stop_thread()
	stop_all()
	_pending.clear()
	set_process(false)
	if ambience != null:
		ambience.set_process(false)
	if music != null:
		music.set_process(false)
	if _settings_dirty:
		save_settings()


## Stops every playing sound at once (the beds and the score start again by themselves
## while their context holds).
func stop_all() -> void:
	for player in _players:
		player.stop()
	if ambience != null:
		ambience.stop_all()
	if music != null:
		music.stop_all()


## The rendered stream of a sound, or null while it is not ready.
func stream_of(id: StringName) -> AudioStream:
	return _streams.get(id)


func is_sound_ready(id: StringName) -> bool:
	return _streams.has(id)


func sounds_ready() -> int:
	return _streams.size()


func all_ready() -> bool:
	return _streams.size() >= SoundTable.count()


## &"menu", &"world" or &"" (any other scene: no ambience, no music).
func scene_kind() -> StringName:
	return _scene_kind


## For audition tools and tests: replaces what the director would read from the scene and
## the simulation. Keys (all optional): scene (&"menu" | &"world" | &""), mood (&"golden" |
## &"drought" | &"storm"), storm (0..1), population, strike, starving, paused, ended, and
## music (a MusicScheduler mode). Pass {} to go back to following the game.
func set_context_override(context: Dictionary) -> void:
	_override = context
	_poll = 0.0


## Queues a sound for the end-of-frame flush used by the simulation hooks: duplicates
## collapse, toasts give way to stingers, and a frame of bulk stepping plays nothing.
func queue(id: StringName) -> void:
	if id != &"" and not _pending.has(id) and _pending.size() < 16:
		_pending.append(id)


# --- Buses and settings --------------------------------------------------------------------

func _setup_buses() -> void:
	for bus in SoundTable.BUSES:
		if bus == SoundTable.BUS_MASTER or AudioServer.get_bus_index(bus) >= 0:
			continue
		AudioServer.add_bus()
		var index := AudioServer.bus_count - 1
		AudioServer.set_bus_name(index, bus)
		AudioServer.set_bus_send(index, SoundTable.BUS_MASTER)
	# Safety net on the master bus: overlapping stingers can never clip the output.
	var master := AudioServer.get_bus_index(SoundTable.BUS_MASTER)
	var has_limiter := false
	for i in AudioServer.get_bus_effect_count(master):
		if AudioServer.get_bus_effect(master, i) is AudioEffectHardLimiter:
			has_limiter = true
	if not has_limiter:
		var limiter := AudioEffectHardLimiter.new()
		limiter.ceiling_db = CEILING_DB
		AudioServer.add_bus_effect(master, limiter)
	# The music is ducked through an amplifier, so the user's volume stays on the bus itself.
	var music_bus := AudioServer.get_bus_index(SoundTable.BUS_MUSIC)
	for i in AudioServer.get_bus_effect_count(music_bus):
		var effect := AudioServer.get_bus_effect(music_bus, i)
		if effect is AudioEffectAmplify:
			_duck_effect = effect
	if _duck_effect == null:
		_duck_effect = AudioEffectAmplify.new()
		AudioServer.add_bus_effect(music_bus, _duck_effect)


func _apply_volumes() -> void:
	for bus in SoundTable.BUSES:
		var index := AudioServer.get_bus_index(bus)
		if index < 0:
			continue
		AudioServer.set_bus_volume_db(index, AudioSettings.to_db(settings.volume(bus)))
	AudioServer.set_bus_mute(AudioServer.get_bus_index(SoundTable.BUS_MASTER), settings.muted)


func _mark_settings_dirty() -> void:
	_settings_dirty = true
	_settings_timer = SETTINGS_SAVE_DELAY


# --- Background rendering ------------------------------------------------------------------

## Everything not rendered yet, most urgent first: interface, the beds of the two scenes a
## player sees first, the music voices, then the rest in table order.
func _render_order() -> Array[StringName]:
	var first: Array[StringName] = []
	for category: StringName in [&"ui", &"toast"]:
		first.append_array(SoundTable.ids_in(category))
	first.append_array([&"amb_menu", &"amb_river", &"amb_city"])
	first.append_array(SoundTable.ids_in(&"note"))
	first.append_array(SoundTable.ids_in(&"build"))
	var order: Array[StringName] = []
	for id in first:
		if not _streams.has(id) and not order.has(id):
			order.append(id)
	for id in SoundTable.ids():
		if not _streams.has(id) and not order.has(id):
			order.append(id)
	return order


## Moves a sound that is still waiting to the front of the queue.
func _request(id: StringName) -> void:
	if not synthesis_enabled or _streams.has(id):
		return
	_mutex.lock()
	var at := _queue.find(id)
	if at > 0:
		_queue.remove_at(at)
		_queue.push_front(id)
	_mutex.unlock()


func _start_thread() -> void:
	if _thread != null:
		return
	_mutex.lock()
	var empty := _queue.is_empty()
	_mutex.unlock()
	if empty:
		_announce_if_ready()
		return
	_thread = Thread.new()
	_thread.start(_render_loop, Thread.PRIORITY_LOW)


func _stop_thread() -> void:
	if _thread == null:
		return
	_mutex.lock()
	_abort = true
	_mutex.unlock()
	_thread.wait_to_finish()
	_thread = null


## Runs on the worker thread: renders queued sounds one by one and hands each to the main
## thread.
func _render_loop() -> void:
	while true:
		var id: StringName = &""
		_mutex.lock()
		if not _abort and not _queue.is_empty():
			id = _queue.pop_front()
		_mutex.unlock()
		if id == &"":
			break
		var t0 := Time.get_ticks_usec()
		var stream := SoundBank.build(id)
		_deliver.call_deferred(id, stream, Time.get_ticks_usec() - t0)
	_render_finished.call_deferred()


func _deliver(id: StringName, stream: AudioStreamWAV, usec: int) -> void:
	synthesis_ms += usec / 1000.0
	if stream == null:
		push_warning("AudioDirector: sound '%s' rendered empty" % id)
		return
	_streams[id] = stream
	if AmbienceLogic.BEDS.has(id):
		ambience.set_stream(id, stream)
	sound_ready.emit(id)


func _render_finished() -> void:
	if _thread != null:
		_thread.wait_to_finish()
		_thread = null
	_mutex.lock()
	var more := not _queue.is_empty() and not _abort
	_mutex.unlock()
	if more:
		_start_thread()
	else:
		_announce_if_ready()


func _announce_if_ready() -> void:
	if not _all_ready_announced and all_ready():
		_all_ready_announced = true
		all_sounds_ready.emit()


func _free_player() -> int:
	var oldest := 0
	for i in _players.size():
		if not _players[i].playing:
			return i
		if _player_started[i] < _player_started[oldest]:
			oldest = i
	return oldest


# --- Frame ---------------------------------------------------------------------------------

func _process(delta: float) -> void:
	_flush_pending()
	if _thunder_delay >= 0.0:
		_thunder_delay -= delta
		if _thunder_delay < 0.0:
			play(THUNDER[_rng.randi_range(0, THUNDER.size() - 1)])
	_poll -= delta
	if _poll <= 0.0:
		_poll = POLL_SECONDS
		_update_context()
	if _settings_dirty:
		_settings_timer -= delta
		if _settings_timer <= 0.0:
			save_settings()


## Plays what the simulation asked for during this frame.
func _flush_pending() -> void:
	var bulk := _days_this_frame > BULK_DAYS
	_days_this_frame = 0
	if _pending.is_empty():
		return
	if bulk:
		_pending.clear()
		return
	# The most important musical stinger wins; while one sounds, toasts and ticks keep quiet.
	var stinger: StringName = &""
	var stinger_duck := 0.0
	for id in _pending:
		var duck := float(SoundTable.entry(id).get("duck_db", 0.0))
		if duck > stinger_duck:
			stinger_duck = duck
			stinger = id
	var now := Time.get_ticks_msec()
	if stinger != &"" and now - _last_stinger_ms < stinger_lockout_ms:
		stinger = &""
	var started := 0
	if stinger != &"":
		if play(stinger):
			_last_stinger_ms = now
		started += 1
	for id in _pending:
		if started >= MAX_PER_FLUSH:
			break
		var entry: Dictionary = SoundTable.entry(id)
		if float(entry.get("duck_db", 0.0)) > 0.0:
			continue   # a musical stinger: either it was the chosen one or it gives way
		var category: StringName = entry.get("category", &"")
		if stinger_duck > 0.0 and (category == &"toast" or category == &"ui" or id == &"year_turn"):
			continue
		play(id)
		started += 1
	_pending.clear()


## Looks at the scene and the simulation and steers the ambience and the music.
func _update_context() -> void:
	if not _override.is_empty():
		_apply_override()
		return
	var tree := get_tree()
	var scene := tree.current_scene
	var kind: StringName = &""
	if scene != null:
		if scene.scene_file_path == MENU_SCENE or scene.name == &"MainMenu":
			kind = &"menu"
		else:
			if not is_instance_valid(_atmosphere) or not _atmosphere.is_inside_tree():
				_atmosphere = null
				var found := scene.get_node_or_null(^"Atmosphere")
				if found != null:
					_bind_atmosphere(found)
			if _atmosphere != null:
				kind = &"world"
	var scene_changed := kind != _scene_kind
	_scene_kind = kind

	var mood: StringName = &"golden"
	var storm := 0.0
	if kind == &"world" and _atmosphere != null:
		var current_mood: Variant = _atmosphere.get(&"mood")
		if current_mood is StringName:
			mood = current_mood
		var amount: Variant = _atmosphere.get(&"storm_amount")
		if amount is float:
			storm = amount
	var population := 0
	var strike := false
	var starving := false
	var ended := false
	var act := 1
	if _sim != null:
		population = int(_sim.population)
		strike = bool(_sim.strike_active)
		starving = bool(_sim.starving)
		ended = _sim.outcome != &""
		act = int(_sim.act())
	if _opening_pending and kind == &"world":
		_opening_pending = false
		if _sim != null and int(_sim.day) <= OPENING_DAYS:
			queue(&"act_banner")
	var paused: bool = SimClock.paused
	AmbienceLogic.levels(ambience.targets, kind, mood, storm, population, strike, starving, paused, ended)
	if scene_changed:
		ambience.hurry()

	var mode: StringName = MusicScheduler.MODE_SILENT
	if kind == &"menu":
		mode = &"menu"
	elif kind == &"world":
		var tense := _drought or mood == &"drought" or Time.get_ticks_msec() < _tension_until_ms
		if ended:
			mode = MusicScheduler.MODE_SILENT
		elif _deluge or act >= 4:
			mode = &"dark"
		elif tense or act == 3:
			mode = &"tense"
		elif act == 2:
			mode = &"settled"
		else:
			mode = &"calm"
	music.mode = mode
	music.thin = paused and kind == &"world"
	music.speed = SimClock.speed


func _apply_override() -> void:
	var kind: StringName = _override.get("scene", &"world")
	var scene_changed := kind != _scene_kind
	_scene_kind = kind
	var paused := bool(_override.get("paused", false))
	AmbienceLogic.levels(ambience.targets, kind, _override.get("mood", &"golden"), float(_override.get("storm", 0.0)),
		int(_override.get("population", 0)), bool(_override.get("strike", false)), bool(_override.get("starving", false)),
		paused, bool(_override.get("ended", false)))
	if scene_changed:
		ambience.hurry()
	music.mode = _override.get("music", MusicScheduler.MODE_SILENT)
	music.thin = paused
	music.speed = 1


# --- Hooks: scene tree ---------------------------------------------------------------------

func _on_node_added(node: Node) -> void:
	if node is BaseButton:
		_hook_button(node)
		return
	if node.get_script() == null:
		return
	if node is Control:
		if node.has_signal(&"opened") and node.has_signal(&"closed"):
			if not node.has_meta(&"_audio_hooked"):
				node.set_meta(&"_audio_hooked", true)
				node.connect(&"opened", _on_screen_opened)
				node.connect(&"closed", _on_screen_closed)
		elif node.has_signal(&"pressed"):
			_hook_button(node)
	elif node is Node3D and node.has_signal(&"lightning_struck"):
		_bind_atmosphere(node)


## Press and hover sounds for anything button-like (a BaseButton, or a Control script with
## a `pressed` signal such as the clay tablet's options).
func _hook_button(node: Node) -> void:
	if node.has_meta(&"_audio_hooked"):
		return
	node.set_meta(&"_audio_hooked", true)
	node.connect(&"pressed", _on_button_pressed.bind(node))
	node.connect(&"mouse_entered", _on_button_hovered.bind(node))


func _on_button_pressed(node: Node) -> void:
	if not is_instance_valid(node) or node.get_meta(&"audio_silent", false):
		return
	play(node.get_meta(&"audio_click", &"ui_click"))


func _on_button_hovered(node: Node) -> void:
	if not is_instance_valid(node) or node.get_meta(&"audio_silent", false):
		return
	if node is BaseButton and (node as BaseButton).disabled:
		return
	play(&"ui_hover")


func _on_screen_opened() -> void:
	play(&"ui_open")


func _on_screen_closed() -> void:
	play(&"ui_close")


func _bind_atmosphere(node: Node) -> void:
	if node == _atmosphere:
		return
	_atmosphere = node
	if node.has_signal(&"lightning_struck") and not node.is_connected(&"lightning_struck", _on_lightning):
		node.connect(&"lightning_struck", _on_lightning)
	if node.has_signal(&"mood_changed") and not node.is_connected(&"mood_changed", _on_mood_changed):
		node.connect(&"mood_changed", _on_mood_changed)
	_poll = 0.0


func _on_lightning() -> void:
	# Light arrives first; the thunder follows a moment later.
	if _scene_kind == &"world" and _thunder_delay < 0.0:
		_thunder_delay = _rng.randf_range(0.25, 1.4)


func _on_mood_changed(_mood: StringName) -> void:
	_poll = 0.0


# --- Hooks: clock and saves ----------------------------------------------------------------

func _on_paused_changed(_paused: bool) -> void:
	_poll = 0.0


func _on_speed_changed(_speed: int) -> void:
	_poll = 0.0


func _on_saved(_slot: String) -> void:
	play(&"save_press")


func _on_save_failed(_message: String) -> void:
	play(&"ui_denied")


# --- Hooks: simulation ---------------------------------------------------------------------

func _on_campaign_started(sim) -> void:
	_unbind_sim()
	_sim = sim
	_pending.clear()
	_days_this_frame = 0
	_building_state.clear()
	_tension_until_ms = 0
	_deluge = false
	_drought = false
	_opening_pending = false
	if sim == null:
		return
	# Act I is announced inside new_campaign(), before anyone can listen: a fresh reign
	# gets its opening stinger when the world scene appears (see _update_context).
	_opening_pending = int(sim.day) == 0
	music.reseed(int(sim.seed_value) * 7919 + 17)
	for id: int in sim.buildings:
		_building_state[id] = _pack_building(sim.buildings[id])
	_canal_counts = _count_canals()

	_link(sim, &"day_advanced", _on_day_advanced)
	_link(sim, &"notice", _on_notice)
	_link(sim, &"building_added", _on_building_added)
	_link(sim, &"building_changed", _on_building_changed)
	_link(sim, &"building_removed", _on_building_removed)
	_link(sim, &"campaign_ended", _on_campaign_ended)
	_link(sim, &"year_advanced", _on_year_advanced)
	_link(sim, &"chronicle_added", _on_chronicle_added)
	_link(sim.get(&"grid"), &"changed", _on_grid_changed)
	var timeline = sim.get(&"timeline")
	if not _link(timeline, &"act_started", _on_act_started):
		_link(sim, &"act_changed", _on_act_started)
	_link(timeline, &"event_started", _on_event_started)
	_link(timeline, &"event_ended", _on_event_ended)
	_link(timeline, &"omen_foretold", _on_omen_foretold)
	if timeline != null and timeline.has_method(&"is_active"):
		_drought = timeline.is_active(DROUGHT_EVENT)
		for event_id in DELUGE_EVENTS:
			_deluge = _deluge or timeline.is_active(event_id)
	var narrative = sim.get(&"narrative")
	_link(narrative, &"petition_raised", _on_petition_raised)
	_link(narrative, &"petition_resolved", _on_petition_resolved)
	_link(sim.get(&"decrees"), &"decree_enacted", _on_decree_enacted)
	var techs = sim.get(&"techs")
	_link(techs, &"tech_researched", _on_tech_researched)
	_link(techs, &"research_started", _on_research_started)
	_link(sim.get(&"military"), &"battle_fought", _on_battle_fought)
	var region = sim.get(&"region")
	_link(region, &"expedition_returned", _on_expedition_returned)
	_link(region, &"raid_foretold", _on_raid_foretold)
	_poll = 0.0


## Connects `source.signal_name` to `handler` if the object and the signal exist, and
## remembers the connection so the next campaign can drop it.
func _link(source: Object, signal_name: StringName, handler: Callable) -> bool:
	if source == null or not source.has_signal(signal_name):
		return false
	if not source.is_connected(signal_name, handler):
		source.connect(signal_name, handler)
		_connections.append([source, signal_name, handler])
	return true


func _unbind_sim() -> void:
	for link: Array in _connections:
		var source: Object = link[0]
		if is_instance_valid(source) and source.is_connected(link[1], link[2]):
			source.disconnect(link[1], link[2])
	_connections.clear()
	_sim = null


func _on_day_advanced(_day: int) -> void:
	_days_this_frame += 1


func _on_notice(kind: StringName, _text: String) -> void:
	queue(TOAST_SOUNDS.get(kind, &"toast_info"))


func _on_building_added(b) -> void:
	_building_state[int(b.id)] = _pack_building(b)
	if float(b.progress) < 1.0:
		queue(&"build_place")


func _on_building_changed(b) -> void:
	var id := int(b.id)
	var now := _pack_building(b)
	var before: int = _building_state.get(id, now)
	_building_state[id] = now
	if before == now:
		return
	var was_built := (before & 1) != 0
	var was_upgrading := (before & 2) != 0
	var built := (now & 1) != 0
	var upgrading := (now & 2) != 0
	if (built and not was_built) or (now >> 2) > (before >> 2):
		queue(&"build_complete")
	elif upgrading and not was_upgrading:
		queue(&"build_upgrade")


func _on_building_removed(b) -> void:
	_building_state.erase(int(b.id))
	queue(&"build_demolish")


## bit 0 built, bit 1 upgrading, the level above.
func _pack_building(b) -> int:
	return (1 if float(b.progress) >= 1.0 else 0) | (2 if bool(b.upgrading) else 0) | (int(b.level) << 2)


func _on_grid_changed(kind: StringName) -> void:
	if kind != &"terrain":
		return
	var before := _canal_counts
	_canal_counts = _count_canals()
	var total_before := before.x + before.y + before.z
	var total := _canal_counts.x + _canal_counts.y + _canal_counts.z
	if total > total_before:
		queue(&"canal_dig")
	elif total < total_before:
		queue(&"canal_fill")
	elif _canal_counts.y + _canal_counts.z > before.y + before.z:
		queue(&"sluice_place")
	elif _canal_counts.y != before.y:
		queue(&"sluice_toggle")


func _count_canals() -> Vector3i:
	if _sim == null:
		return Vector3i.ZERO
	var grid = _sim.get(&"grid")
	if grid == null:
		return Vector3i.ZERO
	var canal: PackedByteArray = grid.canal
	return Vector3i(canal.count(CANAL_PLAIN), canal.count(CANAL_SLUICE_OPEN), canal.count(CANAL_SLUICE_CLOSED))


func _on_campaign_ended(outcome: StringName) -> void:
	queue(&"victory" if String(outcome).begins_with("victory") else &"defeat")
	music.hush(12.0)
	_poll = 0.0


func _on_year_advanced(_year: int) -> void:
	queue(&"year_turn")


func _on_chronicle_added(_entry: Dictionary) -> void:
	queue(&"chronicle")


func _on_act_started(_act: Variant) -> void:
	queue(&"act_banner")
	_poll = 0.0


func _on_event_started(event: Dictionary) -> void:
	var id := StringName(str(event.get("id", "")))
	if id == DROUGHT_EVENT:
		_drought = true
	if DELUGE_EVENTS.has(id):
		_deluge = true
	queue(EVENT_SOUNDS.get(id, &"event_start"))
	_poll = 0.0


func _on_event_ended(event: Dictionary) -> void:
	var id := StringName(str(event.get("id", "")))
	if id == DROUGHT_EVENT:
		_drought = false
	if DELUGE_EVENTS.has(id):
		_deluge = false
		var timeline = _sim.get(&"timeline") if _sim != null else null
		if timeline != null and timeline.has_method(&"is_active"):
			for event_id in DELUGE_EVENTS:
				_deluge = _deluge or timeline.is_active(event_id)
	_poll = 0.0


func _on_omen_foretold(_omen: Dictionary) -> void:
	queue(&"omen")


func _on_petition_raised(_petition: Dictionary) -> void:
	queue(&"petition_arrive")


func _on_petition_resolved(_petition: Dictionary, option_index: int) -> void:
	if option_index >= 0:
		queue(&"petition_stamp")


func _on_decree_enacted(_dilemma_id: StringName, _option_id: StringName) -> void:
	queue(&"decree_enact")


func _on_tech_researched(_tech_id: StringName) -> void:
	queue(&"tech_inscribed")


func _on_research_started(_tech_id: StringName) -> void:
	queue(&"stylus")


func _on_battle_fought(report: Dictionary) -> void:
	queue(&"battle_won" if bool(report.get("won", false)) else &"battle_lost")
	_tension_until_ms = maxi(_tension_until_ms, Time.get_ticks_msec() + int(BATTLE_TENSION_SECONDS * 1000.0))


func _on_expedition_returned(report: Dictionary) -> void:
	queue(&"expedition_return" if bool(report.get("success", true)) else &"expedition_failed")


func _on_raid_foretold(_raid: Dictionary) -> void:
	queue(&"raid_horn")
	_tension_until_ms = maxi(_tension_until_ms, Time.get_ticks_msec() + int(RAID_TENSION_SECONDS * 1000.0))
