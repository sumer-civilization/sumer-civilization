extends RefCounted
## The game's whole sound set, described in one place so levels can be tuned together.
## Nothing is loaded from disk: every id names a recipe in sound_recipes.gd that synthesises
## the buffer, and sound_bank.gd normalises it to the level given here.
##
## Row format (see ROWS): [id, recipe, arg, category, level_db, gap, pitch, duck_db,
##                         min_seconds, max_seconds, description]
##   level_db   loudness the finished buffer is normalised to (dBFS): the loudest 50 ms for
##              one-shots, the overall RMS for looping beds
##   gap        seconds that must pass before the same id may play again (rate limit)
##   pitch      default random pitch variation (+- fraction of the playback rate)
##   duck_db    how far the music steps back while this sound plays (0 = not at all)
##   min/max    expected length in seconds; the tests hold every recipe to it
##
## Categories fix the bus, the peak ceiling and the loudness band the tests accept:
##   ui, toast -> UI bus; build, stinger -> SFX; weather, ambience -> Ambience; note, drone -> Music.

## Tuning: a heptatonic (diatonic) scale tuned in pure fifths over D3, the kind of tuning the
## Old Babylonian lyre tablets describe; degree 0 = D3, 7 = D4, 14 = D5.
const TONIC_HZ := 146.83
const SCALE_RATIOS: Array[float] = [1.0, 9.0 / 8.0, 32.0 / 27.0, 4.0 / 3.0, 3.0 / 2.0, 27.0 / 16.0, 16.0 / 9.0]
## A semitone above the tonic (256/243), the dark colour of Act IV.
const FLAT_SECOND_RATIO := 256.0 / 243.0
## Scale degrees the music uses: lyre_0 .. lyre_11 (D3 .. A4).
const LYRE_NOTES := 12
## Extra lyre notes outside the scale: the flat second in both octaves.
const LYRE_FLAT_LOW: StringName = &"lyre_flat_low"
const LYRE_FLAT_HIGH: StringName = &"lyre_flat_high"

const BUS_MASTER: StringName = &"Master"
const BUS_MUSIC: StringName = &"Music"
const BUS_AMBIENCE: StringName = &"Ambience"
const BUS_SFX: StringName = &"SFX"
const BUS_UI: StringName = &"UI"
const BUSES: Array[StringName] = [BUS_MASTER, BUS_MUSIC, BUS_AMBIENCE, BUS_SFX, BUS_UI]

## category -> { bus, ceiling (peak dBFS), band: [lowest, highest] accepted level_db, loop }
const CATEGORIES := {
	&"ui": {"bus": BUS_UI, "ceiling": -12.0, "band": [-46.0, -26.0], "loop": false},
	&"toast": {"bus": BUS_UI, "ceiling": -10.0, "band": [-34.0, -24.0], "loop": false},
	&"build": {"bus": BUS_SFX, "ceiling": -8.0, "band": [-28.0, -20.0], "loop": false},
	&"stinger": {"bus": BUS_SFX, "ceiling": -6.0, "band": [-28.0, -17.0], "loop": false},
	&"weather": {"bus": BUS_AMBIENCE, "ceiling": -6.0, "band": [-24.0, -18.0], "loop": false},
	&"ambience": {"bus": BUS_AMBIENCE, "ceiling": -9.0, "band": [-36.0, -26.0], "loop": true},
	&"note": {"bus": BUS_MUSIC, "ceiling": -8.0, "band": [-28.0, -20.0], "loop": false},
	&"drone": {"bus": BUS_MUSIC, "ceiling": -9.0, "band": [-36.0, -28.0], "loop": true},
}

const ROWS: Array = [
	# --- Interface -------------------------------------------------------------------------
	[&"ui_hover", &"ui_hover", 0, &"ui", -44.0, 0.07, 0.03, 0.0, 0.02, 0.06, "button hover: a barely audible tick"],
	[&"ui_click", &"ui_click", 0, &"ui", -31.0, 0.05, 0.04, 0.0, 0.04, 0.12, "button press: soft clay tap"],
	[&"ui_open", &"ui_swish", 0, &"ui", -35.0, 0.20, 0.03, 0.0, 0.15, 0.35, "screen opens: reed-mat swish, rising"],
	[&"ui_close", &"ui_swish", 1, &"ui", -37.0, 0.20, 0.03, 0.0, 0.15, 0.35, "screen closes: reed-mat swish, falling"],
	[&"ui_denied", &"ui_denied", 0, &"ui", -29.0, 0.25, 0.02, 0.0, 0.12, 0.30, "refused action: dull thud"],
	[&"save_press", &"save_press", 0, &"ui", -30.0, 0.50, 0.02, 0.0, 0.15, 0.40, "save written: thumb pressed into wet clay"],
	[&"toast_info", &"toast", 0, &"toast", -32.0, 1.20, 0.0, 0.0, 0.40, 0.90, "notice: one soft lyre note"],
	[&"toast_good", &"toast", 1, &"toast", -30.0, 1.20, 0.0, 0.0, 0.50, 1.10, "good news: two rising lyre notes"],
	[&"toast_warning", &"toast", 2, &"toast", -29.0, 1.50, 0.0, 0.0, 0.50, 1.10, "warning: drum tap and a falling step"],
	[&"toast_crisis", &"toast", 3, &"toast", -26.0, 2.00, 0.0, 0.0, 0.80, 1.60, "crisis: two low drum beats under a dissonant pair"],
	# --- Building --------------------------------------------------------------------------
	[&"build_place", &"build_place", 0, &"build", -24.0, 0.12, 0.05, 0.0, 0.25, 0.60, "site laid out: mud thump and a brick clack"],
	[&"build_complete", &"build_complete", 0, &"build", -24.0, 1.50, 0.0, 0.0, 1.20, 2.60, "construction finished: small rising lyre figure"],
	[&"build_upgrade", &"build_upgrade", 0, &"build", -25.0, 0.80, 0.0, 0.0, 0.70, 1.80, "upgrade begun: two brick clacks and a rising pair"],
	[&"build_demolish", &"build_demolish", 0, &"build", -24.0, 0.25, 0.05, 0.0, 0.60, 1.20, "demolition: thud and crumbling rubble"],
	[&"canal_dig", &"canal_dig", 0, &"build", -25.0, 0.14, 0.06, 0.0, 0.30, 0.70, "canal dug: spade scrape and a wet plop"],
	[&"canal_fill", &"canal_fill", 0, &"build", -26.0, 0.14, 0.06, 0.0, 0.30, 0.70, "canal filled in: earth thump and loose soil"],
	[&"sluice_place", &"sluice_place", 0, &"build", -25.0, 0.30, 0.04, 0.0, 0.30, 0.70, "sluice gate fitted: two wooden knocks"],
	[&"sluice_toggle", &"sluice_toggle", 0, &"build", -24.0, 0.60, 0.04, 0.0, 1.00, 1.80, "sluice gate moved: wood creak, then rushing water"],
	# --- Narrative stingers ----------------------------------------------------------------
	[&"petition_arrive", &"petition_arrive", 0, &"stinger", -22.0, 3.0, 0.0, 4.0, 1.5, 3.2, "court petition: two soft drum beats and a lyre note"],
	[&"petition_stamp", &"petition_stamp", 0, &"stinger", -23.0, 0.6, 0.02, 0.0, 0.45, 0.90, "answer sealed: cylinder seal rolled, then pressed"],
	[&"decree_enact", &"decree_enact", 0, &"stinger", -19.0, 3.0, 0.0, 8.0, 2.5, 4.8, "royal decree: clay stamp, deep drum and a low chord"],
	[&"tech_inscribed", &"tech_inscribed", 0, &"stinger", -23.0, 2.0, 0.0, 4.0, 1.2, 2.6, "teaching inscribed: stylus scratches and a bright pluck"],
	[&"stylus", &"stylus", 2, &"stinger", -28.0, 1.0, 0.05, 0.0, 0.20, 0.50, "study begun: two stylus strokes"],
	[&"chronicle", &"stylus", 1, &"ui", -40.0, 6.0, 0.08, 0.0, 0.06, 0.20, "chronicle line added: a single faint stylus stroke"],
	[&"year_turn", &"year_turn", 0, &"stinger", -27.0, 5.0, 0.0, 0.0, 0.9, 1.8, "new year: soft tap and one open lyre note"],
	[&"act_banner", &"act_banner", 0, &"stinger", -19.0, 8.0, 0.0, 10.0, 4.0, 7.5, "new act: drum-and-lyre stinger"],
	[&"event_start", &"event_start", 0, &"stinger", -22.0, 4.0, 0.0, 5.0, 1.4, 3.2, "timeline event: one drum and two lyre notes"],
	[&"omen", &"omen", 0, &"stinger", -27.0, 6.0, 0.0, 4.0, 2.5, 4.8, "omen foretold: eerie high shimmer"],
	[&"battle_won", &"battle", 1, &"stinger", -20.0, 4.0, 0.0, 8.0, 2.0, 4.2, "battle won: drum flourish, horn and rising lyre"],
	[&"battle_lost", &"battle", 0, &"stinger", -21.0, 4.0, 0.0, 8.0, 2.4, 4.8, "battle lost: two slow drums and a falling lyre"],
	[&"expedition_return", &"expedition", 1, &"stinger", -23.0, 3.0, 0.0, 4.0, 1.5, 3.2, "expedition home with goods: taps, rising notes, water"],
	[&"expedition_failed", &"expedition", 0, &"stinger", -24.0, 3.0, 0.0, 4.0, 1.5, 3.2, "expedition home empty-handed: drum and falling notes"],
	[&"raid_horn", &"raid_horn", 0, &"stinger", -21.0, 6.0, 0.0, 8.0, 2.8, 5.0, "raid foretold: low horn swell, a second horn a fifth above"],
	[&"victory", &"victory", 0, &"stinger", -19.0, 10.0, 0.0, 14.0, 5.5, 9.5, "victory: drums, climbing lyre, held chord over horns"],
	[&"defeat", &"defeat", 0, &"stinger", -20.0, 10.0, 0.0, 14.0, 5.5, 9.5, "defeat: low drone, one deep drum, slow falling lyre"],
	[&"deluge_begin", &"deluge_begin", 0, &"stinger", -18.0, 12.0, 0.0, 14.0, 6.5, 10.0, "the Deluge begins: thunder roll over a rising drone"],
	# --- Weather one-shots -----------------------------------------------------------------
	[&"thunder_1", &"thunder", 1, &"weather", -20.0, 2.5, 0.06, 0.0, 3.0, 6.5, "thunder: near, with a crack"],
	[&"thunder_2", &"thunder", 2, &"weather", -21.0, 2.5, 0.06, 0.0, 3.0, 6.5, "thunder: rolling"],
	[&"thunder_3", &"thunder", 3, &"weather", -23.0, 2.5, 0.06, 0.0, 3.0, 6.5, "thunder: distant rumble"],
	# --- Ambience beds (stereo loops) ------------------------------------------------------
	[&"amb_river", &"amb_river", 0, &"ambience", -30.0, 0.0, 0.0, 0.0, 11.9, 12.1, "river and reeds by day: gentle water, sparse bird-like chirps"],
	[&"amb_drought", &"amb_drought", 0, &"ambience", -31.0, 0.0, 0.0, 0.0, 11.9, 12.1, "drought: dry wind, blown grit, a cicada-like buzz"],
	[&"amb_storm", &"amb_storm", 0, &"ambience", -27.0, 0.0, 0.0, 0.0, 9.9, 10.1, "storm: rain and gusting wind"],
	[&"amb_city", &"amb_city", 0, &"ambience", -33.0, 0.0, 0.0, 0.0, 11.9, 12.1, "city murmur: a distant crowd, the odd knock"],
	[&"amb_menu", &"amb_menu", 0, &"ambience", -31.0, 0.0, 0.0, 0.0, 15.9, 16.1, "main menu: warm low drone, faint wind"],
	# --- Music voices ----------------------------------------------------------------------
	[&"lyre_0", &"lyre", 0, &"note", -23.0, 0.05, 0.0, 0.0, 1.5, 3.2, "lyre D3"],
	[&"lyre_1", &"lyre", 1, &"note", -23.0, 0.05, 0.0, 0.0, 1.5, 3.2, "lyre E3"],
	[&"lyre_2", &"lyre", 2, &"note", -23.0, 0.05, 0.0, 0.0, 1.5, 3.2, "lyre F3"],
	[&"lyre_3", &"lyre", 3, &"note", -23.0, 0.05, 0.0, 0.0, 1.5, 3.2, "lyre G3"],
	[&"lyre_4", &"lyre", 4, &"note", -23.0, 0.05, 0.0, 0.0, 1.5, 3.2, "lyre A3"],
	[&"lyre_5", &"lyre", 5, &"note", -23.0, 0.05, 0.0, 0.0, 1.5, 3.2, "lyre B3"],
	[&"lyre_6", &"lyre", 6, &"note", -23.0, 0.05, 0.0, 0.0, 1.5, 3.2, "lyre C4"],
	[&"lyre_7", &"lyre", 7, &"note", -23.0, 0.05, 0.0, 0.0, 1.5, 3.2, "lyre D4"],
	[&"lyre_8", &"lyre", 8, &"note", -23.0, 0.05, 0.0, 0.0, 1.5, 3.2, "lyre E4"],
	[&"lyre_9", &"lyre", 9, &"note", -23.0, 0.05, 0.0, 0.0, 1.5, 3.2, "lyre F4"],
	[&"lyre_10", &"lyre", 10, &"note", -23.0, 0.05, 0.0, 0.0, 1.5, 3.2, "lyre G4"],
	[&"lyre_11", &"lyre", 11, &"note", -23.0, 0.05, 0.0, 0.0, 1.5, 3.2, "lyre A4"],
	[&"lyre_flat_low", &"lyre", -1, &"note", -23.0, 0.05, 0.0, 0.0, 1.5, 3.2, "lyre E-flat 3 (flat second)"],
	[&"lyre_flat_high", &"lyre", -2, &"note", -23.0, 0.05, 0.0, 0.0, 1.5, 3.2, "lyre E-flat 4 (flat second)"],
	[&"drum_dum", &"music_drum", 0, &"note", -23.0, 0.05, 0.0, 0.0, 0.5, 1.2, "frame drum, deep centre stroke"],
	[&"drum_tek", &"music_drum", 1, &"note", -26.0, 0.05, 0.0, 0.0, 0.1, 0.4, "frame drum, rim stroke"],
	[&"drum_soft", &"music_drum", 2, &"note", -26.0, 0.05, 0.0, 0.0, 0.4, 1.0, "frame drum, soft fingertip stroke"],
	[&"music_drone", &"music_drone", 0, &"drone", -32.0, 0.0, 0.0, 0.0, 11.9, 12.1, "dark low drone of Act IV (stereo loop)"],
]

static var _table: Dictionary = {}
static var _ids: Array[StringName] = []


## id -> { id, recipe, arg, category, bus, level_db, ceiling_db, gap, pitch, duck_db,
##         min_seconds, max_seconds, loop, stereo, description }
static func table() -> Dictionary:
	if _table.is_empty():
		_build()
	return _table


## Every sound id in table order.
static func ids() -> Array[StringName]:
	if _table.is_empty():
		_build()
	return _ids


static func has(id: StringName) -> bool:
	return table().has(id)


## The entry for `id`, or {} when unknown.
static func entry(id: StringName) -> Dictionary:
	return table().get(id, {})


static func ids_in(category: StringName) -> Array[StringName]:
	var out: Array[StringName] = []
	for id in ids():
		if _table[id]["category"] == category:
			out.append(id)
	return out


## Frequency of a scale degree (0 = D3, 7 = D4, ...); -1 / -2 are the flat seconds E-flat 3 / 4.
static func note_hz(degree: int) -> float:
	if degree < 0:
		return TONIC_HZ * FLAT_SECOND_RATIO * (2.0 if degree == -2 else 1.0)
	return TONIC_HZ * SCALE_RATIOS[degree % 7] * pow(2.0, degree / 7)


## Id of the lyre note for a scale degree (see note_hz).
static func lyre_id(degree: int) -> StringName:
	if degree == -1:
		return LYRE_FLAT_LOW
	if degree == -2:
		return LYRE_FLAT_HIGH
	return StringName("lyre_%d" % clampi(degree, 0, LYRE_NOTES - 1))


static func _build() -> void:
	var built := {}
	var order: Array[StringName] = []
	for row: Array in ROWS:
		var category: Dictionary = CATEGORIES[row[3]]
		var loop: bool = category["loop"]
		built[row[0]] = {
			"id": row[0], "recipe": row[1], "arg": int(row[2]), "category": row[3],
			"bus": category["bus"], "level_db": float(row[4]), "ceiling_db": float(category["ceiling"]),
			"gap": float(row[5]), "pitch": float(row[6]), "duck_db": float(row[7]),
			"min_seconds": float(row[8]), "max_seconds": float(row[9]),
			"loop": loop, "stereo": loop, "description": String(row[10]),
		}
		order.append(row[0])
	_ids = order
	_table = built
