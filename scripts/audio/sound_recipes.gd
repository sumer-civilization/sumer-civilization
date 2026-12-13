extends RefCounted
## Recipes: one function per kind of sound, each returning a raw mono buffer built from the
## synth toolkit. Levels are relative inside a recipe only; sound_bank.gd removes DC, fades
## the edges and normalises to the level in sound_table.gd. Recipes are deterministic for the
## RandomNumberGenerator they are given.
##
## Looping beds return exactly the loop length; their noise layers are cross-faded into a
## seamless loop with Synth.make_loop and their pitched layers use whole cycles per loop.

const Synth := preload("res://scripts/audio/synth.gd")
const SoundTable := preload("res://scripts/audio/sound_table.gd")

const XFADE := 1.0


## Renders the recipe named `recipe` (see the table). Returns an empty buffer for an
## unknown name.
static func render(recipe: StringName, arg: int, rng: RandomNumberGenerator) -> PackedFloat32Array:
	match recipe:
		&"ui_hover": return ui_hover(rng)
		&"ui_click": return ui_click(rng)
		&"ui_swish": return ui_swish(rng, arg == 0)
		&"ui_denied": return ui_denied(rng)
		&"save_press": return save_press(rng)
		&"toast": return toast(rng, arg)
		&"build_place": return build_place(rng)
		&"build_complete": return build_complete(rng)
		&"build_upgrade": return build_upgrade(rng)
		&"build_demolish": return build_demolish(rng)
		&"canal_dig": return canal_dig(rng)
		&"canal_fill": return canal_fill(rng)
		&"sluice_place": return sluice_place(rng)
		&"sluice_toggle": return sluice_toggle(rng)
		&"petition_arrive": return petition_arrive(rng)
		&"petition_stamp": return petition_stamp(rng)
		&"decree_enact": return decree_enact(rng)
		&"tech_inscribed": return tech_inscribed(rng)
		&"stylus": return stylus(rng, arg)
		&"year_turn": return year_turn(rng)
		&"act_banner": return act_banner(rng)
		&"event_start": return event_start(rng)
		&"omen": return omen(rng)
		&"battle": return battle(rng, arg == 1)
		&"expedition": return expedition(rng, arg == 1)
		&"raid_horn": return raid_horn(rng)
		&"victory": return victory(rng)
		&"defeat": return defeat(rng)
		&"deluge_begin": return deluge_begin(rng)
		&"thunder": return thunder(rng, arg)
		&"amb_river": return amb_river(rng)
		&"amb_drought": return amb_drought(rng)
		&"amb_storm": return amb_storm(rng)
		&"amb_city": return amb_city(rng)
		&"amb_menu": return amb_menu(rng)
		&"lyre": return lyre_note(rng, arg)
		&"music_drum": return music_drum(rng, arg)
		&"music_drone": return music_drone(rng)
	return PackedFloat32Array()


# --- Building blocks -----------------------------------------------------------------------

## One lyre string: plucked-string model with the rumble and the fizz taken off.
static func lyre(rng: RandomNumberGenerator, degree: int, seconds: float = 2.2, brightness: float = 0.45, sustain: float = 2.2) -> PackedFloat32Array:
	return lyre_hz(rng, SoundTable.note_hz(degree), seconds, brightness, sustain)


static func lyre_hz(rng: RandomNumberGenerator, hz: float, seconds: float, brightness: float, sustain: float) -> PackedFloat32Array:
	var s := Synth.pluck(hz, seconds, rng, brightness, sustain)
	Synth.highpass(s, 70.0)
	Synth.lowpass(s, 5200.0)
	# Round off the spike of the pluck itself; the ringing string below it stays clean.
	Synth.normalize_peak(s, 0.0)
	Synth.soft_clip(s, 1.6)
	return Synth.fade(s, 0.001, minf(0.3, seconds * 0.3))


## Deep centre stroke of a frame drum.
static func dum(rng: RandomNumberGenerator, seconds: float = 0.9, depth: float = 1.0) -> PackedFloat32Array:
	var s := Synth.drum(seconds, 132.0 * depth, 80.0 * depth, 0.03, 0.2, 0.45, 900.0, 0.018, rng)
	return Synth.normalize_peak(Synth.fade(s, 0.0, 0.08), 0.0)


## Rim stroke of a frame drum.
static func tek(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var s := Synth.drum(0.22, 430.0, 340.0, 0.01, 0.045, 0.8, 3600.0, 0.025, rng)
	return Synth.normalize_peak(Synth.fade(s, 0.0, 0.04), 0.0)


## Dull, dead thump (clay, mud, earth).
static func thud(rng: RandomNumberGenerator, hz: float = 100.0, seconds: float = 0.28) -> PackedFloat32Array:
	var s := Synth.drum(seconds, hz * 1.5, hz * 0.7, 0.02, 0.06, 0.5, 600.0, 0.02, rng)
	return Synth.normalize_peak(Synth.fade(s, 0.0, 0.05), 0.0)


## Brick on brick: a very short burst ringing at two dry resonances.
static func clack(rng: RandomNumberGenerator, hz: float = 1300.0) -> PackedFloat32Array:
	var a := Synth.env_decay(Synth.white(0.08, rng), 0.012, 0.0008)
	var b := a.duplicate()
	Synth.biquad(a, Synth.Filter.BANDPASS, hz, 4.0)
	Synth.biquad(b, Synth.Filter.BANDPASS, hz * 1.77, 5.0)
	Synth.mix(a, b, 0.0, 0.6)
	return Synth.normalize_peak(Synth.fade(a, 0.0, 0.02), 0.0)


## Wooden knock.
static func knock(rng: RandomNumberGenerator, hz: float = 300.0) -> PackedFloat32Array:
	var s := Synth.drum(0.14, hz * 1.2, hz, 0.008, 0.028, 0.6, 2200.0, 0.01, rng)
	Synth.biquad(s, Synth.Filter.BANDPASS, hz * 2.2, 1.2)
	return Synth.normalize_peak(Synth.fade(s, 0.0, 0.03), 0.0)


## One stroke of a reed stylus in clay: a short, soft, band-limited scrape.
static func scratch(rng: RandomNumberGenerator, seconds: float = 0.09) -> PackedFloat32Array:
	var s := Synth.white(seconds, rng)
	Synth.biquad(s, Synth.Filter.BANDPASS, rng.randf_range(2600.0, 3600.0), 1.1)
	Synth.highpass(s, 1500.0)
	Synth.env_gusts(s, rng, 60.0, 0.3, 1.0)
	Synth.env_swell(s, 0.3)
	return Synth.normalize_peak(s, 0.0)


## Swish of air or water: noise through a band-pass gliding along `freqs`.
static func swish(rng: RandomNumberGenerator, seconds: float, freqs: PackedFloat32Array, q: float, peak_at: float) -> PackedFloat32Array:
	var s := Synth.white(seconds, rng)
	Synth.bandpass_sweep(s, freqs, q)
	Synth.env_swell(s, peak_at)
	return Synth.normalize_peak(s, 0.0)


## Horn: harmonic stack with a slow swell, a little vibrato and the top rolled off.
static func horn(hz: float, seconds: float, peak_at: float = 0.4) -> PackedFloat32Array:
	var amps := PackedFloat32Array([1.0, 0.72, 0.5, 0.36, 0.25, 0.17, 0.11, 0.07])
	var s := Synth.harmonics(seconds, hz, amps, 4.6, 0.004)
	Synth.lowpass(s, 1100.0, 2)
	Synth.env_swell(s, peak_at)
	return Synth.normalize_peak(s, 0.0)


## Slowly beating low drone on the tonic and its fifth (one octave below the lyre).
static func drone(seconds: float, dark: bool) -> PackedFloat32Array:
	var amps := PackedFloat32Array([1.0, 0.45, 0.22, 0.1])
	var base := SoundTable.TONIC_HZ * 0.5
	var s := Synth.harmonics(seconds, base, amps)
	Synth.mix(s, Synth.harmonics(seconds, base * 1.004, amps), 0.0, 0.7)
	Synth.mix(s, Synth.harmonics(seconds, base * 1.5, amps), 0.0, 0.45)
	if dark:
		Synth.mix(s, Synth.harmonics(seconds, base * 2.0 * SoundTable.FLAT_SECOND_RATIO, amps), 0.0, 0.16)
	Synth.lowpass(s, 700.0)
	return Synth.normalize_peak(s, 0.0)


## Rolling thunder: low-passed brown noise in irregular bursts that die away, optionally
## opened by a crack.
static func thunder_roll(rng: RandomNumberGenerator, seconds: float, crack: float, cutoff: float) -> PackedFloat32Array:
	var s := Synth.brown(seconds, rng)
	Synth.lowpass(s, cutoff)
	# Some body above the rumble, so small speakers have something to play.
	var body := Synth.lowpass(Synth.pink(seconds, rng), cutoff * 2.0, 2)
	Synth.mix(s, body, 0.0, 1.2)
	Synth.highpass(s, 35.0)
	Synth.env_gusts(s, rng, 5.0, 0.2, 1.0)
	Synth.env_points(s, PackedFloat32Array([0.0, 0.18, 1.1, seconds]), PackedFloat32Array([0.0, 1.0, 0.6, 0.0]))
	Synth.normalize_peak(s, 0.0)
	if crack > 0.0:
		var c := Synth.grains(0.45, rng, 60.0, 0.02, 1800.0)
		Synth.env_points(c, PackedFloat32Array([0.0, 0.03, 0.45]), PackedFloat32Array([1.0, 0.8, 0.0]))
		Synth.lowpass(c, 2400.0)
		Synth.normalize_peak(c, 0.0)
		Synth.mix(s, c, 0.02, crack)
	return Synth.reverb(s, 0.2, 1.3, 0.5, 0.8)


# --- Interface -----------------------------------------------------------------------------

static func ui_hover(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var s := Synth.env_decay(Synth.sine(0.03, 1450.0), 0.005, 0.001)
	Synth.mix(s, Synth.lowpass(Synth.env_decay(Synth.white(0.03, rng), 0.003, 0.0005), 3000.0), 0.0, 0.25)
	return s


static func ui_click(rng: RandomNumberGenerator) -> PackedFloat32Array:
	return Synth.drum(0.07, 520.0, 310.0, 0.008, 0.016, 0.45, 2600.0, 0.006, rng)


static func ui_swish(rng: RandomNumberGenerator, opening: bool) -> PackedFloat32Array:
	if opening:
		return Synth.highpass(swish(rng, 0.24, PackedFloat32Array([700.0, 2600.0]), 1.4, 0.4), 300.0)
	return Synth.highpass(swish(rng, 0.22, PackedFloat32Array([2400.0, 600.0]), 1.4, 0.3), 300.0)


static func ui_denied(rng: RandomNumberGenerator) -> PackedFloat32Array:
	return Synth.drum(0.2, 150.0, 86.0, 0.02, 0.05, 0.35, 420.0, 0.015, rng)


static func save_press(rng: RandomNumberGenerator) -> PackedFloat32Array:
	return Synth.drum(0.26, 175.0, 96.0, 0.02, 0.05, 0.45, 800.0, 0.02, rng)


## 0 info, 1 good, 2 warning, 3 crisis.
static func toast(rng: RandomNumberGenerator, kind: int) -> PackedFloat32Array:
	var s := Synth.silence(0.05)
	match kind:
		0:
			Synth.mix(s, lyre(rng, 11, 0.6, 0.35, 0.7))
		1:
			Synth.mix(s, lyre(rng, 7, 0.7, 0.4, 0.8))
			Synth.mix(s, lyre(rng, 11, 0.7, 0.4, 0.8), 0.11, 0.9)
		2:
			Synth.mix(s, tek(rng), 0.0, 0.5)
			Synth.mix(s, lyre(rng, 3, 0.6, 0.35, 0.7), 0.02)
			Synth.mix(s, lyre(rng, 2, 0.7, 0.35, 0.8), 0.15, 0.9)
		_:
			Synth.mix(s, dum(rng, 0.6), 0.0, 0.9)
			Synth.mix(s, dum(rng, 0.6), 0.24, 0.65)
			Synth.mix(s, lyre(rng, 0, 1.0, 0.3, 1.2), 0.02, 0.6)
			Synth.mix(s, lyre(rng, -1, 1.0, 0.3, 1.2), 0.03, 0.45)
	return s


# --- Building ------------------------------------------------------------------------------

static func build_place(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var s := Synth.drum(0.32, 122.0, 62.0, 0.02, 0.07, 0.5, 620.0, 0.02, rng)
	Synth.normalize_peak(s, 0.0)
	Synth.mix(s, clack(rng), 0.085, 0.45)
	return s


static func build_complete(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var s := Synth.silence(0.1)
	Synth.mix(s, lyre(rng, 7, 1.0, 0.5, 1.1), 0.0, 0.8)
	Synth.mix(s, lyre(rng, 10, 1.0, 0.5, 1.1), 0.1, 0.85)
	Synth.mix(s, lyre(rng, 11, 1.0, 0.5, 1.1), 0.2, 0.9)
	Synth.mix(s, lyre(rng, 14, 1.2, 0.55, 1.3), 0.31, 1.0)
	return Synth.reverb(s, 0.2, 1.0, 0.4, 0.7)


static func build_upgrade(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var s := clack(rng)
	Synth.mix(s, clack(rng, 1150.0), 0.12, 0.8)
	Synth.mix(s, lyre(rng, 4, 0.8, 0.45, 0.9), 0.22, 0.8)
	Synth.mix(s, lyre(rng, 7, 0.9, 0.45, 1.0), 0.34, 0.9)
	return s


static func build_demolish(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var s := thud(rng, 78.0, 0.3)
	var rubble := Synth.grains(0.85, rng, 110.0, 0.022, 1800.0)
	Synth.env_points(rubble, PackedFloat32Array([0.0, 0.06, 0.85]), PackedFloat32Array([0.5, 1.0, 0.0]))
	Synth.normalize_peak(rubble, 0.0)
	Synth.mix(s, rubble, 0.03, 0.55)
	var rumble := Synth.lowpass(Synth.brown(0.7, rng), 260.0)
	Synth.env_decay(rumble, 0.2, 0.02)
	Synth.normalize_peak(rumble, 0.0)
	Synth.mix(s, rumble, 0.0, 0.4)
	return s


static func canal_dig(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var s := swish(rng, 0.17, PackedFloat32Array([1900.0, 700.0]), 1.2, 0.3)
	Synth.gain(s, 0.6)
	var plop := Synth.env_decay(Synth.sweep(0.1, 270.0, 640.0), 0.03, 0.003)
	Synth.mix(s, plop, 0.17, 0.9)
	var splash := Synth.white(0.22, rng)
	Synth.biquad(splash, Synth.Filter.BANDPASS, 1300.0, 0.8)
	Synth.env_decay(splash, 0.05, 0.004)
	Synth.normalize_peak(splash, 0.0)
	Synth.mix(s, splash, 0.18, 0.35)
	return s


static func canal_fill(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var s := thud(rng, 90.0, 0.26)
	var soil := Synth.grains(0.4, rng, 90.0, 0.02, 1400.0)
	Synth.env_points(soil, PackedFloat32Array([0.0, 0.05, 0.4]), PackedFloat32Array([0.6, 1.0, 0.0]))
	Synth.normalize_peak(soil, 0.0)
	Synth.mix(s, soil, 0.04, 0.45)
	return s


static func sluice_place(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var s := knock(rng, 290.0)
	Synth.mix(s, knock(rng, 340.0), 0.15, 0.85)
	return Synth.reverb(s, 0.1, 0.7, 0.5, 0.15)


static func sluice_toggle(rng: RandomNumberGenerator) -> PackedFloat32Array:
	# Creak: stick-slip pulses, speeding up a little, ringing in two wooden resonances.
	var creak := Synth.silence(0.4)
	var pos := 0.0
	var interval := 1.0 / 62.0
	while pos < 0.38:
		var i := int(pos * Synth.SR)
		creak[i] = rng.randf_range(0.5, 1.0)
		interval *= rng.randf_range(0.96, 1.01)
		pos += interval * rng.randf_range(0.85, 1.15)
	var ring := creak.duplicate()
	Synth.biquad(creak, Synth.Filter.BANDPASS, 520.0, 7.0)
	Synth.biquad(ring, Synth.Filter.BANDPASS, 1180.0, 9.0)
	Synth.mix(creak, ring, 0.0, 0.6)
	Synth.env_swell(creak, 0.45)
	Synth.normalize_peak(creak, 0.0)
	# Water let through the gate.
	var rush := Synth.pink(1.1, rng)
	Synth.bandpass_sweep(rush, PackedFloat32Array([500.0, 1500.0, 900.0]), 0.8)
	Synth.highpass(rush, 200.0)
	Synth.env_points(rush, PackedFloat32Array([0.0, 0.25, 0.65, 1.1]), PackedFloat32Array([0.0, 1.0, 0.5, 0.0]))
	Synth.normalize_peak(rush, 0.0)
	var s := Synth.gain(creak, 0.7)
	Synth.mix(s, rush, 0.28, 0.9)
	return s


# --- Narrative -----------------------------------------------------------------------------

static func petition_arrive(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var s := dum(rng, 0.7)
	Synth.gain(s, 0.8)
	Synth.mix(s, dum(rng, 0.7), 0.34, 0.55)
	Synth.mix(s, lyre(rng, 4, 1.4, 0.45, 1.5), 0.64, 0.8)
	return Synth.reverb(s, 0.18, 1.0, 0.4, 0.5)


static func petition_stamp(rng: RandomNumberGenerator) -> PackedFloat32Array:
	# The seal rolls across the clay (a low flutter), then the thumb presses it home.
	var roll := Synth.lowpass(Synth.brown(0.27, rng), 520.0)
	var tremolo := Synth.sine(0.27, 38.0)
	for i in roll.size():
		roll[i] *= 0.55 + 0.45 * tremolo[i]
	Synth.env_swell(roll, 0.6)
	Synth.normalize_peak(roll, 0.0)
	var s := Synth.gain(roll, 0.5)
	Synth.mix(s, thud(rng, 105.0, 0.3), 0.27, 1.0)
	return s


static func decree_enact(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var s := thud(rng, 110.0, 0.3)
	Synth.gain(s, 0.7)
	Synth.mix(s, dum(rng, 1.3, 0.8), 0.06, 1.0)
	Synth.mix(s, lyre(rng, 0, 2.6, 0.4, 2.8), 0.14, 0.6)
	Synth.mix(s, lyre(rng, 4, 2.6, 0.4, 2.8), 0.18, 0.55)
	Synth.mix(s, lyre(rng, 7, 2.6, 0.4, 2.8), 0.22, 0.5)
	return Synth.reverb(s, 0.25, 1.2, 0.4, 1.2)


static func tech_inscribed(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var s := Synth.gain(scratch(rng, 0.1), 0.28)
	Synth.mix(s, scratch(rng, 0.08), 0.16, 0.24)
	Synth.mix(s, scratch(rng, 0.11), 0.3, 0.28)
	Synth.mix(s, lyre(rng, 11, 1.0, 0.75, 1.0), 0.5, 0.9)
	Synth.mix(s, lyre(rng, 15, 1.0, 0.75, 1.0), 0.53, 0.6)
	return Synth.reverb(s, 0.15, 0.9, 0.3, 0.5)


## `strokes` short stylus strokes in a row.
static func stylus(rng: RandomNumberGenerator, strokes: int) -> PackedFloat32Array:
	var s := scratch(rng, 0.1)
	for i in range(1, maxi(1, strokes)):
		Synth.mix(s, scratch(rng, 0.09), 0.15 * i, 0.85)
	return s


static func year_turn(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var s := Synth.gain(tek(rng), 0.35)
	Synth.mix(s, lyre(rng, 7, 1.1, 0.4, 1.2), 0.03, 0.9)
	Synth.mix(s, lyre(rng, 4, 1.1, 0.4, 1.2), 0.035, 0.5)
	return s


static func act_banner(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var s := dum(rng, 0.9)
	Synth.mix(s, dum(rng, 0.9), 0.5, 0.8)
	Synth.mix(s, tek(rng), 0.75, 0.45)
	Synth.mix(s, dum(rng, 1.1, 0.9), 1.0, 1.0)
	var degrees: Array[int] = [0, 4, 7, 8, 11]
	for i in degrees.size():
		Synth.mix(s, lyre(rng, degrees[i], 2.6, 0.5, 2.8), 1.06 + 0.16 * i, 0.6 + 0.05 * i)
	Synth.mix(s, lyre(rng, 7, 2.6, 0.5, 2.8), 2.2, 0.7)
	Synth.mix(s, lyre(rng, 11, 2.6, 0.5, 2.8), 2.23, 0.7)
	return Synth.reverb(s, 0.28, 1.2, 0.4, 1.6)


static func event_start(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var s := dum(rng, 0.8)
	Synth.mix(s, lyre(rng, 3, 1.3, 0.45, 1.4), 0.3, 0.75)
	Synth.mix(s, lyre(rng, 4, 1.4, 0.45, 1.5), 0.56, 0.8)
	return Synth.reverb(s, 0.2, 1.0, 0.4, 0.6)


static func omen(rng: RandomNumberGenerator) -> PackedFloat32Array:
	# High partials that do not belong to one harmonic series, each trembling at its own
	# rate, swelling in and out together.
	var s := Synth.silence(3.0)
	var partials: Array[float] = [1245.0, 1480.0, 1760.0, 1865.0, 2349.0, 2489.0]
	for hz in partials:
		var p := Synth.sine(3.0, hz * rng.randf_range(0.997, 1.003), 1.0, rng.randf() * TAU)
		var rate := rng.randf_range(2.5, 6.5)
		var phase := rng.randf() * TAU
		for i in p.size():
			p[i] *= 0.6 + 0.4 * sin(TAU * rate * i / Synth.SR + phase)
		Synth.mix(s, p, 0.0, 900.0 / hz)
	Synth.env_swell(s, 0.35)
	return Synth.reverb(s, 0.4, 1.3, 0.2, 1.0)


static func battle(rng: RandomNumberGenerator, won: bool) -> PackedFloat32Array:
	if won:
		var s := Synth.gain(tek(rng), 0.5)
		Synth.mix(s, tek(rng), 0.12, 0.5)
		Synth.mix(s, dum(rng, 0.8), 0.24, 1.0)
		Synth.mix(s, dum(rng, 0.8), 0.6, 0.85)
		Synth.mix(s, horn(SoundTable.note_hz(4), 1.2, 0.3), 0.24, 0.5)
		Synth.mix(s, lyre(rng, 7, 1.4, 0.6, 1.5), 0.72, 0.7)
		Synth.mix(s, lyre(rng, 11, 1.4, 0.6, 1.5), 0.87, 0.75)
		Synth.mix(s, lyre(rng, 14, 1.5, 0.6, 1.6), 1.02, 0.8)
		return Synth.reverb(s, 0.25, 1.1, 0.4, 0.9)
	var lost := dum(rng, 1.2, 0.8)
	Synth.mix(lost, dum(rng, 1.2, 0.8), 0.95, 0.8)
	Synth.mix(lost, lyre(rng, 2, 1.8, 0.3, 2.0), 0.3, 0.7)
	Synth.mix(lost, lyre(rng, 1, 1.8, 0.3, 2.0), 0.78, 0.7)
	Synth.mix(lost, lyre(rng, 0, 2.0, 0.3, 2.2), 1.26, 0.8)
	return Synth.reverb(lost, 0.28, 1.2, 0.5, 1.0)


static func expedition(rng: RandomNumberGenerator, success: bool) -> PackedFloat32Array:
	if success:
		var s := Synth.gain(tek(rng), 0.4)
		Synth.mix(s, tek(rng), 0.14, 0.35)
		Synth.mix(s, lyre(rng, 3, 1.2, 0.5, 1.3), 0.3, 0.7)
		Synth.mix(s, lyre(rng, 5, 1.2, 0.5, 1.3), 0.44, 0.75)
		Synth.mix(s, lyre(rng, 7, 1.4, 0.5, 1.5), 0.58, 0.8)
		Synth.mix(s, swish(rng, 0.9, PackedFloat32Array([600.0, 1300.0, 800.0]), 0.9, 0.4), 0.0, 0.12)
		return Synth.reverb(s, 0.2, 1.0, 0.4, 0.6)
	var failed := Synth.gain(dum(rng, 0.8), 0.7)
	Synth.mix(failed, lyre(rng, 7, 1.2, 0.35, 1.3), 0.3, 0.7)
	Synth.mix(failed, lyre(rng, 6, 1.2, 0.35, 1.3), 0.56, 0.7)
	Synth.mix(failed, lyre(rng, 4, 1.4, 0.35, 1.5), 0.82, 0.75)
	return Synth.reverb(failed, 0.2, 1.0, 0.5, 0.6)


static func raid_horn(_rng: RandomNumberGenerator) -> PackedFloat32Array:
	var s := horn(SoundTable.note_hz(4) * 0.5, 2.6, 0.4)
	Synth.mix(s, horn(SoundTable.note_hz(1), 1.9, 0.45), 1.0, 0.55)
	return Synth.reverb(s, 0.3, 1.3, 0.45, 1.0)


static func victory(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var s := dum(rng, 0.9)
	Synth.mix(s, tek(rng), 0.25, 0.4)
	Synth.mix(s, tek(rng), 0.5, 0.4)
	Synth.mix(s, dum(rng, 0.9), 0.75, 0.9)
	Synth.mix(s, dum(rng, 1.1, 0.9), 1.25, 1.0)
	var climb: Array[int] = [0, 4, 7, 8, 10, 11, 14]
	for i in climb.size():
		Synth.mix(s, lyre(rng, climb[i], 2.2, 0.55, 2.4), 0.85 + 0.2 * i, 0.55 + 0.04 * i)
	Synth.mix(s, dum(rng, 1.2, 0.9), 2.6, 0.9)
	Synth.mix(s, lyre(rng, 7, 3.2, 0.55, 3.4), 2.62, 0.7)
	Synth.mix(s, lyre(rng, 11, 3.2, 0.55, 3.4), 2.66, 0.7)
	Synth.mix(s, lyre(rng, 14, 3.2, 0.55, 3.4), 2.7, 0.75)
	Synth.mix(s, horn(SoundTable.note_hz(0), 3.0, 0.3), 2.5, 0.35)
	Synth.mix(s, horn(SoundTable.note_hz(4), 3.0, 0.35), 2.5, 0.28)
	return Synth.reverb(s, 0.3, 1.3, 0.4, 1.8)


static func defeat(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var s := Synth.gain(Synth.env_swell(drone(6.0, true), 0.3), 0.45)
	Synth.mix(s, dum(rng, 1.4, 0.75), 0.2, 1.0)
	var fall: Array[int] = [4, 2, -1, 0]
	for i in fall.size():
		Synth.mix(s, lyre(rng, fall[i], 2.4, 0.3, 2.6), 1.0 + 0.92 * i, 0.7)
	return Synth.reverb(s, 0.32, 1.3, 0.5, 1.2)


static func deluge_begin(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var s := thunder_roll(rng, 5.5, 0.5, 360.0)
	var bed := Synth.env_points(drone(6.0, true), PackedFloat32Array([0.0, 2.5, 4.5, 6.0]), PackedFloat32Array([0.0, 1.0, 0.8, 0.0]))
	Synth.mix(s, bed, 1.4, 0.5)
	Synth.mix(s, dum(rng, 1.5, 0.7), 2.2, 0.8)
	return s


## 1 near (with a crack), 2 rolling, 3 distant.
static func thunder(rng: RandomNumberGenerator, variant: int) -> PackedFloat32Array:
	match variant:
		1: return thunder_roll(rng, 3.6, 0.55, 420.0)
		2: return thunder_roll(rng, 4.6, 0.2, 320.0)
	return thunder_roll(rng, 4.2, 0.0, 220.0)


# --- Ambience beds -------------------------------------------------------------------------

static func amb_river(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var length := 12.0
	var total := length + XFADE
	# Body of the water: a soft, dull wash.
	var s := Synth.pink(total, rng)
	Synth.biquad(s, Synth.Filter.BANDPASS, 700.0, 0.6)
	Synth.lowpass(s, 2400.0)
	Synth.env_gusts(s, rng, 0.4, 0.65, 1.0)
	Synth.normalize_level(s, -20.0, 0.0, 0.0)
	# The babble itself: many small bubbles, with a slow ebb and flow.
	var babble := Synth.bubbles(total, rng, 70.0, 450.0, 2600.0)
	Synth.env_gusts(babble, rng, 0.5, 0.5, 1.0)
	Synth.normalize_level(babble, -20.0, 0.0, 0.0)
	Synth.mix(s, babble, 0.0, 0.8)
	# Reeds in a light breeze.
	var reeds := Synth.highpass(Synth.white(total, rng), 3200.0, 2)
	Synth.lowpass(reeds, 6000.0)
	Synth.env_gusts(reeds, rng, 0.25, -0.3, 1.0)
	Synth.normalize_level(reeds, -20.0, 0.0, 0.0)
	Synth.mix(s, reeds, 0.0, 0.12)
	s = Synth.make_loop(s, length, XFADE)
	Synth.normalize_level(s, -20.0, 0.0, 0.0)
	# Bird-like chirps: a few short groups of rising or falling sine chirps, well clear of
	# the loop point.
	var groups: Array[float] = [1.6, 4.9, 7.3, 10.2]
	for at in groups:
		var notes := rng.randi_range(2, 4)
		var low := rng.randf_range(2900.0, 3600.0)
		var high := low * rng.randf_range(1.15, 1.35)
		var rising := rng.randf() < 0.6
		for k in notes:
			var chirp := Synth.sweep(0.07, low if rising else high, high if rising else low)
			Synth.env_swell(chirp, 0.4)
			Synth.mix(s, chirp, at + rng.randf_range(-0.3, 0.3) + 0.12 * k, 0.05)
	return s


static func amb_drought(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var length := 12.0
	var total := length + XFADE
	var s := Synth.pink(total, rng)
	Synth.bandpass_sweep(s, Synth.wander(8, 280.0, 760.0, rng), 1.2)
	Synth.env_gusts(s, rng, 0.3, 0.3, 1.0)
	Synth.normalize_level(s, -20.0, 0.0, 0.0)
	# Grit carried on the wind.
	var grit := Synth.highpass(Synth.white(total, rng), 2600.0, 2)
	Synth.lowpass(grit, 6000.0)
	Synth.env_gusts(grit, rng, 0.5, -0.4, 1.0)
	Synth.normalize_level(grit, -20.0, 0.0, 0.0)
	Synth.mix(s, grit, 0.0, 0.12)
	# Cicada-like buzz: a narrow band of noise pulsed some fifty times a second, in swells.
	var buzz := Synth.white(total, rng)
	Synth.biquad(buzz, Synth.Filter.BANDPASS, 4300.0, 7.0)
	var pulse := TAU * 52.0 / Synth.SR
	for i in buzz.size():
		var p := 0.5 + 0.5 * sin(pulse * i)
		buzz[i] *= p * p
	Synth.env_gusts(buzz, rng, 0.22, -0.5, 1.0)
	Synth.normalize_level(buzz, -20.0, 0.0, 0.0)
	Synth.mix(s, buzz, 0.0, 0.14)
	return Synth.make_loop(s, length, XFADE)


static func amb_storm(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var length := 10.0
	var total := length + XFADE
	# Rain: a soft hiss with the top rolled off, flickering a little, plus single drops.
	var s := Synth.pink(total, rng)
	Synth.highpass(s, 700.0)
	Synth.lowpass(s, 4200.0, 2)
	Synth.env_gusts(s, rng, 2.0, 0.75, 1.0)
	Synth.normalize_level(s, -20.0, 0.0, 0.0)
	var drops := Synth.grains(total, rng, 60.0, 0.008, 3800.0)
	Synth.normalize_level(drops, -20.0, 0.0, 0.0)
	Synth.mix(s, drops, 0.0, 0.3)
	# Wind: low gusts moving up and down.
	var wind := Synth.brown(total, rng)
	Synth.bandpass_sweep(wind, Synth.wander(7, 200.0, 520.0, rng), 1.5)
	Synth.env_gusts(wind, rng, 0.35, 0.3, 1.0)
	Synth.normalize_level(wind, -20.0, 0.0, 0.0)
	Synth.mix(s, wind, 0.0, 0.8)
	return Synth.make_loop(s, length, XFADE)


static func amb_city(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var length := 12.0
	var total := length + XFADE
	var s := Synth.silence(total)
	# A handful of far-off voices. Each is a buzzing source with a wandering pitch, shaped by
	# two vowel-like resonances that wander too, speaking in syllables with pauses between
	# its sentences. Nothing is intelligible; together they make a murmur.
	for v in 5:
		var pitch := rng.randf_range(95.0, 210.0)
		var source := Synth.saw(total, pitch, 1.0, Synth.wander(int(total * 2.0), 0.85, 1.2, rng))
		Synth.mix(source, Synth.white(total, rng), 0.0, 0.25)
		var high := source.duplicate()
		Synth.bandpass_sweep(source, Synth.wander(int(total * 3.0), 320.0, 800.0, rng), 4.0)
		Synth.bandpass_sweep(high, Synth.wander(int(total * 3.0), 1000.0, 2000.0, rng), 5.0)
		Synth.mix(source, high, 0.0, 0.5)
		Synth.env_gusts(source, rng, rng.randf_range(3.5, 5.5), -0.2, 1.0)
		Synth.env_gusts(source, rng, 0.35, -0.8, 1.0)
		Synth.normalize_level(source, -20.0, 0.0, 0.0)
		Synth.mix(s, source, 0.0, rng.randf_range(0.6, 1.0))
	Synth.lowpass(s, 1800.0)
	Synth.highpass(s, 150.0)
	s = Synth.reverb(s, 0.5, 1.4, 0.5, 0.0)
	s = Synth.make_loop(s, length, XFADE)
	Synth.normalize_peak(s, 0.0)
	# Someone working wood, twice per loop.
	var knocks: Array[float] = [3.4, 8.7]
	for at in knocks:
		var k := Synth.reverb(knock(rng, rng.randf_range(260.0, 330.0)), 0.3, 1.0, 0.6, 0.4)
		Synth.mix(s, Synth.fade(k, 0.0, 0.1), at, 0.1)
		Synth.mix(s, k, at + 0.31, 0.07)
	return s.slice(0, Synth.count(length))


static func amb_menu(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var length := 16.0
	var total := length + XFADE
	var wind := Synth.pink(total, rng)
	Synth.bandpass_sweep(wind, Synth.wander(8, 300.0, 620.0, rng), 1.0)
	Synth.env_gusts(wind, rng, 0.25, 0.2, 1.0)
	Synth.normalize_peak(wind, 0.0)
	var s := Synth.gain(Synth.make_loop(wind, length, XFADE), 0.22)
	# Drone: tonic, fifth and octave, every partial on a whole number of cycles per loop,
	# with slow swells that also complete whole cycles.
	var amps := PackedFloat32Array([1.0, 0.4, 0.18, 0.08])
	var voices: Array[Array] = [[0.5, 1.0, 1.0], [0.75, 0.6, 2.0], [1.0, 0.45, 3.0]]
	for voice in voices:
		var hz: float = round(SoundTable.TONIC_HZ * float(voice[0]) * length) / length
		var tone := Synth.harmonics(length, hz, amps, 0.0, 0.0, rng.randf() * TAU)
		var swell := TAU * float(voice[2]) / (length * Synth.SR)
		for i in tone.size():
			tone[i] *= 0.7 + 0.3 * sin(swell * i)
		Synth.mix(s, tone, 0.0, 0.3 * float(voice[1]))
	return s.slice(0, Synth.count(length))


# --- Music voices --------------------------------------------------------------------------

## Scale degree 0..11, or -1 / -2 for the flat seconds. Higher strings ring shorter.
static func lyre_note(rng: RandomNumberGenerator, degree: int) -> PackedFloat32Array:
	var hz := SoundTable.note_hz(degree)
	var height := clampf(log(hz / SoundTable.TONIC_HZ) / log(2.0), 0.0, 2.0)   # octaves above D3
	var seconds := 2.8 - 0.5 * height
	return lyre_hz(rng, hz, seconds, 0.42 + 0.06 * height, seconds * 0.95)


## 0 deep centre stroke, 1 rim stroke, 2 soft fingertip stroke.
static func music_drum(rng: RandomNumberGenerator, kind: int) -> PackedFloat32Array:
	match kind:
		0: return dum(rng, 0.9)
		1: return tek(rng)
	var s := Synth.drum(0.6, 118.0, 84.0, 0.03, 0.14, 0.2, 500.0, 0.012, rng)
	return Synth.fade(s, 0.003, 0.08)


static func music_drone(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var length := 12.0
	var total := length + XFADE
	var wash := Synth.brown(total, rng)
	Synth.biquad(wash, Synth.Filter.BANDPASS, 210.0, 0.8)
	Synth.env_gusts(wash, rng, 0.2, 0.3, 1.0)
	Synth.normalize_peak(wash, 0.0)
	var s := Synth.gain(Synth.make_loop(wash, length, XFADE), 0.18)
	var amps := PackedFloat32Array([1.0, 0.5, 0.25, 0.12])
	# [ratio to the low tonic, level, swell cycles per loop]; the pair of tonics one loop
	# cycle apart beats once per loop.
	var base := SoundTable.TONIC_HZ * 0.5
	var voices: Array[Array] = [
		[1.0, 1.0, 1.0], [1.0, 0.7, 2.0], [1.5, 0.4, 3.0], [2.0 * SoundTable.FLAT_SECOND_RATIO, 0.14, 2.0],
	]
	var index := 0
	for voice in voices:
		var hz: float = round(base * float(voice[0]) * length) / length
		if index == 1:
			hz += 1.0 / length
		var tone := Synth.harmonics(length, hz, amps, 0.0, 0.0, rng.randf() * TAU)
		var swell := TAU * float(voice[2]) / (length * Synth.SR)
		var phase := index * 1.7
		for i in tone.size():
			tone[i] *= 0.65 + 0.35 * sin(swell * i + phase)
		Synth.mix(s, tone, 0.0, 0.3 * float(voice[1]))
		index += 1
	return s.slice(0, Synth.count(length))
