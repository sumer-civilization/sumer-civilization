extends Node3D
## Sun, sky, haze and weather for the basin diorama.
##
## Moods blend smoothly: &"golden" (warm golden hour), &"drought" (dusty amber haze, harsh
## light) and &"storm" (storm-lapis gloom, diagonal rain, lightning). After `setup(sim)` the
## mood follows the simulation once per in-game day (see `_pick_mood`); set `auto_mood` to
## false to hold a mood chosen with `set_mood()`.
##
## Weather -> world coupling: every change of the storm intensity is broadcast with
## `get_tree().call_group(&"weather_listeners", &"set_storm", amount)` (BasinView listens and
## feeds the water / terrain shaders); `storm_changed` and `lightning_struck` are also
## emitted for anything else (audio, braziers).

const BasinGrid := preload("res://scripts/sim/basin_grid.gd")
const WeatherRain := preload("res://scripts/world/weather_rain.gd")

signal mood_changed(mood: StringName)
## 0..1 storm intensity while it changes.
signal storm_changed(amount: float)
signal lightning_struck

const WEATHER_GROUP := &"weather_listeners"
const DROUGHT_EVENT := &"gu_edin_drought"
const DELUGE_EVENT := &"great_deluge"

## Every mood defines the same keys; values are lerped while blending.
##   haze        0..1 opacity of the distance haze at its far end (depth fog fitted to the zoom)
##   ssao        SSAO intensity
##   glow        bloom intensity (only pixels brighter than GLOW_THRESHOLD bloom)
const MOODS := {
	&"golden": {
		# Warm low key light, cool sky fill in the shadows, a breath of pale haze far away.
		"sun_color": Color("#FFDFB4"), "sun_energy": 1.72, "sun_azimuth": -38.0, "sun_elevation": 33.0,
		"sun_softness": 0.7, "shadow_opacity": 0.97,
		"ambient_color": Color("#A3B2D4"), "ambient_energy": 0.56,
		"sky_top": Color("#7FA9D6"), "sky_horizon": Color("#F3DDB4"), "backdrop": Color("#E9D4AA"),
		"fog_color": Color("#F4E3C6"), "haze": 0.26,
		"exposure": 1.0, "saturation": 1.0, "contrast": 1.09, "ssao": 1.9, "glow": 0.32,
		"storm": 0.0, "rain": 0.0,
	},
	&"drought": {
		"sun_color": Color("#FFCB85"), "sun_energy": 2.05, "sun_azimuth": -22.0, "sun_elevation": 52.0,
		"sun_softness": 0.35, "shadow_opacity": 1.0,
		"ambient_color": Color("#C9A26C"), "ambient_energy": 0.5,
		"sky_top": Color("#C9B98F"), "sky_horizon": Color("#EBC383"), "backdrop": Color("#E2B877"),
		"fog_color": Color("#E3B878"), "haze": 0.62,
		"exposure": 0.92, "saturation": 0.9, "contrast": 1.1, "ssao": 1.6, "glow": 0.4,
		"storm": 0.0, "rain": 0.0,
	},
	&"storm": {
		# Storm-lapis gloom: a weak cold key keeps the forms readable, everything far sinks
		# into dark haze, and the bloom is raised so braziers and lit windows carry the scene.
		"sun_color": Color("#A9BEE6"), "sun_energy": 0.62, "sun_azimuth": -55.0, "sun_elevation": 44.0,
		"sun_softness": 2.0, "shadow_opacity": 0.8,
		"ambient_color": Color("#4E66A4"), "ambient_energy": 0.6,
		"sky_top": Color("#10172B"), "sky_horizon": Color("#2C3A59"), "backdrop": Color("#232E48"),
		"fog_color": Color("#1E2942"), "haze": 0.6,
		"exposure": 1.0, "saturation": 0.88, "contrast": 1.1, "ssao": 1.5, "glow": 0.6,
		"storm": 1.0, "rain": 1.0,
	},
}
## Luminance above which a pixel blooms: sun glints on water, salt sparkle, brazier flames
## and (boosted) lit windows; sunlit ground stays below it.
const GLOW_THRESHOLD := 1.25

var sun: DirectionalLight3D
var lightning_light: DirectionalLight3D
var world_environment: WorldEnvironment
var environment: Environment
var rain: WeatherRain

var mood: StringName = &"golden"
## When true (default) the mood is re-picked from the simulation each in-game day.
var auto_mood := true
## Current 0..1 storm / rain intensities (blended).
var storm_amount := 0.0
var rain_amount := 0.0
## Random lightning while the storm is strong. `trigger_lightning()` still works when false.
var lightning_enabled := true
## Holds the lightning flash at this level (0..1) for scripted shots; < 0 = disabled.
var lightning_hold := -1.0

var _sim
var _sky_material: ProceduralSkyMaterial
var _current := {}
var _from := {}
var _to := {}
var _blend_time := 0.0
var _blend_duration := 0.0
var _blending := false
var _flash_age := 100.0
var _next_strike := 4.0
var _broadcast_storm := -1.0
var _broadcast_timer := 0.0
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_rng.randomize()

	sun = DirectionalLight3D.new()
	sun.name = "Sun"
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	sun.directional_shadow_blend_splits = true
	sun.directional_shadow_max_distance = 140.0
	sun.directional_shadow_fade_start = 0.9
	sun.directional_shadow_pancake_size = 30.0
	# Tuned for half-unit voxel steps: enough bias to kill acne on the stepped tops without
	# detaching the short shadows of canal rims.
	sun.shadow_bias = 0.045
	sun.shadow_normal_bias = 1.2
	sun.shadow_blur = 1.2
	sun.light_specular = 1.0
	add_child(sun)

	lightning_light = DirectionalLight3D.new()
	lightning_light.name = "Lightning"
	lightning_light.light_color = Color("#DCE6FF")
	lightning_light.light_energy = 0.0
	lightning_light.shadow_enabled = false
	lightning_light.visible = false
	add_child(lightning_light)

	_sky_material = ProceduralSkyMaterial.new()
	_sky_material.sun_angle_max = 12.0
	_sky_material.sun_curve = 0.2
	var sky := Sky.new()
	sky.sky_material = _sky_material
	sky.radiance_size = Sky.RADIANCE_SIZE_64
	sky.process_mode = Sky.PROCESS_MODE_INCREMENTAL

	environment = Environment.new()
	environment.background_mode = Environment.BG_SKY
	environment.sky = sky
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	environment.tonemap_white = 5.0
	# SSAO sized to voxel creases (a voxel is 0.125, an elevation step 0.5): tight radius so
	# flat ground stays clean, some effect in direct light so buildings sit on the ground.
	environment.ssao_enabled = true
	environment.ssao_radius = 0.7
	environment.ssao_intensity = 1.9
	environment.ssao_power = 1.6
	environment.ssao_detail = 0.5
	environment.ssao_horizon = 0.08
	environment.ssao_sharpness = 0.98
	environment.ssao_light_affect = 0.26
	# Bloom on true highlights only: additive, no bloom of the base image, high threshold.
	environment.glow_enabled = true
	environment.glow_intensity = 0.32
	environment.glow_strength = 1.0
	environment.glow_bloom = 0.0
	environment.glow_hdr_threshold = GLOW_THRESHOLD
	environment.glow_hdr_scale = 2.0
	environment.glow_blend_mode = Environment.GLOW_BLEND_MODE_ADDITIVE
	# Distance haze: depth fog whose range follows the zoom (see _follow_camera), so the far
	# side of the slab and the tabletop beyond it soften a little at every distance.
	environment.fog_enabled = true
	environment.fog_mode = Environment.FOG_MODE_DEPTH
	environment.fog_depth_curve = 1.0
	environment.fog_sun_scatter = 0.0
	environment.fog_aerial_perspective = 0.0
	environment.fog_sky_affect = 1.0
	environment.adjustment_enabled = true
	world_environment = WorldEnvironment.new()
	world_environment.name = "WorldEnvironment"
	world_environment.environment = environment
	add_child(world_environment)

	rain = WeatherRain.new()
	rain.name = "Rain"
	add_child(rain)

	_current = MOODS[mood].duplicate()
	_apply()


## Binds to the simulation so weather can follow acts and events. `p_sim` may be null.
func setup(p_sim) -> void:
	_sim = p_sim
	if _sim == null:
		return
	if _sim.has_signal(&"day_advanced") and not _sim.day_advanced.is_connected(_on_day_advanced):
		_sim.day_advanced.connect(_on_day_advanced)
	if auto_mood:
		set_mood(_pick_mood(), 0.0)


## Blends to &"golden" | &"drought" | &"storm" over `blend_seconds` (0 = instantly).
func set_mood(p_mood: StringName, blend_seconds: float = 3.0) -> void:
	if not MOODS.has(p_mood):
		push_warning("Atmosphere: unknown mood '%s'" % p_mood)
		return
	var changed := p_mood != mood
	mood = p_mood
	_to = MOODS[p_mood]
	if blend_seconds <= 0.0 or not is_inside_tree():
		_current = _to.duplicate()
		_blending = false
		if is_inside_tree():
			_apply()
	elif changed or _blending:
		_from = _current.duplicate()
		_blend_time = 0.0
		_blend_duration = blend_seconds
		_blending = true
	if changed:
		mood_changed.emit(mood)


## Fires one lightning flash now.
func trigger_lightning() -> void:
	_flash_age = 0.0
	lightning_light.rotation_degrees = Vector3(_rng.randf_range(-70.0, -40.0), _rng.randf_range(0.0, 360.0), 0.0)
	lightning_struck.emit()


# --- internals ----------------------------------------------------------------------------

func _process(delta: float) -> void:
	if _blending:
		_blend_time += delta
		var t := clampf(_blend_time / _blend_duration, 0.0, 1.0)
		var eased := t * t * (3.0 - 2.0 * t)
		for key: String in _to:
			_current[key] = lerp(_from[key], _to[key], eased)
		if t >= 1.0:
			_blending = false
			_current = _to.duplicate()
	_update_lightning(delta)
	_apply()
	_follow_camera()
	_broadcast(delta)


func _on_day_advanced(_day: int) -> void:
	if auto_mood:
		set_mood(_pick_mood())


## Storm while the water stands above its resting level or the Deluge is active, drought
## during the Gu-Edin drought, golden hour otherwise.
func _pick_mood() -> StringName:
	if _sim == null:
		return mood
	var events: Array = []
	var timeline = _sim.get("timeline")
	if timeline != null and timeline.has_method(&"active_events"):
		events = timeline.active_events()
	var drought := false
	var deluge := false
	for event in events:
		if not (event is Dictionary):
			continue
		var id := StringName(str(event.get("id", "")))
		if id == DELUGE_EVENT:
			deluge = true
		elif id == DROUGHT_EVENT:
			drought = true
	var grid = _sim.get("grid")
	if deluge or (grid != null and grid.flood_level > BasinGrid.BASE_WATER_LEVEL + 0.05):
		return &"storm"
	if drought:
		return &"drought"
	return &"golden"


func _update_lightning(delta: float) -> void:
	_flash_age += delta
	if lightning_enabled and storm_amount > 0.6:
		_next_strike -= delta
		if _next_strike <= 0.0:
			_next_strike = _rng.randf_range(3.5, 9.0)
			trigger_lightning()


## 0..1 brightness of the current flash: a sharp strike and a weaker echo.
func _flash_level() -> float:
	if lightning_hold >= 0.0:
		return lightning_hold
	var first := exp(-_flash_age * 16.0)
	var echo := 0.0
	if _flash_age > 0.16:
		echo = 0.65 * exp(-(_flash_age - 0.16) * 11.0)
	return clampf(maxf(first, echo), 0.0, 1.0)


func _apply() -> void:
	var c := _current
	var flash := _flash_level()

	var azimuth := deg_to_rad(c["sun_azimuth"])
	var elevation := deg_to_rad(c["sun_elevation"])
	var to_sun := Vector3(sin(azimuth) * cos(elevation), sin(elevation), cos(azimuth) * cos(elevation))
	sun.basis = Basis.looking_at(-to_sun, Vector3.UP)
	sun.light_color = c["sun_color"]
	sun.light_energy = c["sun_energy"]
	sun.light_angular_distance = c["sun_softness"]
	sun.shadow_opacity = c["shadow_opacity"]

	lightning_light.visible = flash > 0.01
	lightning_light.light_energy = flash * 2.6

	_sky_material.sky_top_color = c["sky_top"]
	_sky_material.sky_horizon_color = c["sky_horizon"]
	_sky_material.ground_horizon_color = c["backdrop"]
	_sky_material.ground_bottom_color = c["backdrop"]
	environment.ambient_light_color = c["ambient_color"]
	environment.ambient_light_energy = c["ambient_energy"] + flash * 0.9
	environment.background_energy_multiplier = 1.0 + flash * 2.5
	environment.fog_light_color = (c["fog_color"] as Color).lerp(Color("#C9D6F5"), flash * 0.5)
	environment.fog_density = c["haze"]
	environment.ssao_intensity = c["ssao"]
	environment.glow_intensity = c["glow"] + flash * 0.4
	environment.tonemap_exposure = c["exposure"]
	environment.adjustment_saturation = c["saturation"]
	environment.adjustment_contrast = c["contrast"]

	storm_amount = c["storm"]
	rain_amount = c["rain"]
	rain.set_intensity(rain_amount)


## Keeps the rain volume over what the camera looks at and fits the shadow range to the zoom.
func _follow_camera() -> void:
	var viewport := get_viewport()
	if viewport == null:
		return
	var camera := viewport.get_camera_3d()
	if camera == null:
		return
	var origin := camera.global_position
	var forward := -camera.global_transform.basis.z
	var distance := 60.0
	if forward.y < -0.01:
		distance = clampf(-origin.y / forward.y, 5.0, 200.0)
	var focus := origin + forward * distance
	sun.directional_shadow_max_distance = clampf(distance * 1.35 + 40.0, 55.0, 190.0)
	# Haze starts just behind the focus and is complete a slab's width further on.
	environment.fog_depth_begin = distance * 0.92
	environment.fog_depth_end = distance * 1.25 + 70.0
	rain.follow(focus, distance)


func _broadcast(delta: float) -> void:
	_broadcast_timer -= delta
	if is_equal_approx(storm_amount, _broadcast_storm) and _broadcast_timer > 0.0:
		return
	# Re-sent twice a second so views created later pick the value up.
	_broadcast_timer = 0.5
	if not is_equal_approx(storm_amount, _broadcast_storm):
		storm_changed.emit(storm_amount)
	_broadcast_storm = storm_amount
	get_tree().call_group(WEATHER_GROUP, &"set_storm", storm_amount)
