extends RefCounted
## Which ambience beds should be heard, and how loud (0..1), for a given situation. Pure
## logic so the cross-fade rules can be tested; ambience_player.gd does the fading.

## Order of the beds in every level array.
const BEDS: Array[StringName] = [&"amb_river", &"amb_drought", &"amb_storm", &"amb_city", &"amb_menu"]
const RIVER := 0
const DROUGHT := 1
const STORM := 2
const CITY := 3
const MENU := 4

## Population at which the city murmur reaches its full level.
const CITY_FULL_POPULATION := 400.0
## The murmur while the workshops strike / the city starves / the game is paused.
const STRIKE_FACTOR := 0.3
const STARVING_FACTOR := 0.4
const PAUSED_FACTOR := 0.6


## Fills `out` (resized to BEDS.size()) with the target level of each bed.
##   scene       &"menu" | &"world" | anything else (silence)
##   mood        Atmosphere mood: &"golden" | &"drought" | &"storm"
##   storm       Atmosphere.storm_amount 0..1 (blends smoothly, unlike the mood)
static func levels(out: PackedFloat32Array, scene: StringName, mood: StringName, storm: float, population: int, strike: bool, starving: bool, paused: bool, ended: bool) -> PackedFloat32Array:
	out.resize(BEDS.size())
	out.fill(0.0)
	if scene == &"menu":
		out[MENU] = 1.0
		return out
	if scene != &"world":
		return out
	var s := clampf(storm, 0.0, 1.0)
	var dry := mood == &"drought"
	out[STORM] = s
	out[DROUGHT] = (1.0 - s) if dry else 0.0
	# The river runs low in a drought and is drowned out by the rain in a storm.
	out[RIVER] = (0.35 if dry else 1.0) * (1.0 - 0.7 * s)
	out[CITY] = city_level(population, strike, starving, paused, ended) * (1.0 - 0.5 * s)
	return out


## Level of the crowd murmur: grows with the square root of the population, drops when the
## workshops strike, when the city starves, while the game is paused and after the reign.
static func city_level(population: int, strike: bool, starving: bool, paused: bool, ended: bool) -> float:
	if ended or population <= 0:
		return 0.0
	var level := clampf(sqrt(float(population) / CITY_FULL_POPULATION), 0.0, 1.0)
	if strike:
		level *= STRIKE_FACTOR
	if starving:
		level *= STARVING_FACTOR
	if paused:
		level *= PAUSED_FACTOR
	return level
