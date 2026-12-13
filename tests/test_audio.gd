extends "res://tests/test_case.gd"
## Audio, part 1: the synth toolkit and the pure logic around it (settings, rate limiter,
## ambience rules, music scheduler). The finished sound set is measured in
## test_audio_sounds.gd.

const Synth := preload("res://scripts/audio/synth.gd")
const Analysis := preload("res://scripts/audio/audio_analysis.gd")
const SoundTable := preload("res://scripts/audio/sound_table.gd")
const AudioSettings := preload("res://scripts/audio/audio_settings.gd")
const RateLimiter := preload("res://scripts/audio/rate_limiter.gd")
const AmbienceLogic := preload("res://scripts/audio/ambience_logic.gd")
const MusicScheduler := preload("res://scripts/audio/music_scheduler.gd")

const SETTINGS_PATH := "user://__audio_settings_test.cfg"


func _rng(seed_value: int = 7) -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	return rng


# --- Oscillators and noise -----------------------------------------------------------------

func test_sine_has_its_frequency_and_level() -> void:
	var s := Synth.sine(1.0, 440.0, 0.5)
	check_eq(s.size(), Synth.SR, "one second of samples")
	check_near(Analysis.peak(s), 0.5, 0.001, "peak")
	check_near(Analysis.rms(s), 0.5 / sqrt(2.0), 0.001, "rms of a sine")
	check_near(Analysis.dominant_frequency(s, 100.0, 2000.0), 440.0, 1.0, "frequency")
	check(absf(Analysis.dc(s)) < 0.001, "no DC")


func test_sweep_moves_between_its_frequencies() -> void:
	var s := Synth.sweep(1.0, 300.0, 1200.0)
	var early := Analysis.dominant_frequency(s.slice(0, 4096), 100.0, 3000.0, 4096)
	var late := Analysis.dominant_frequency(s.slice(s.size() - 4096), 100.0, 3000.0, 4096)
	check(early > 280.0 and early < 420.0, "starts near 300 Hz (got %.0f)" % early)
	check(late > 950.0 and late < 1250.0, "ends near 1200 Hz (got %.0f)" % late)


func test_harmonics_and_saw_are_pitched_and_bounded() -> void:
	var h := Synth.harmonics(0.8, 220.0, PackedFloat32Array([1.0, 0.5, 0.25]))
	check_near(Analysis.dominant_frequency(h, 100.0, 1000.0), 220.0, 1.5, "fundamental of the stack")
	check(Analysis.peak(h) <= 1.75, "stack is bounded by the sum of its partials")
	var saw := Synth.saw(0.8, 150.0)
	check_near(Analysis.dominant_frequency(saw, 80.0, 400.0), 150.0, 1.5, "saw fundamental")
	check(Analysis.peak(saw) < 1.3, "saw stays near +-1")
	var wandering := Synth.saw(0.8, 150.0, 1.0, PackedFloat32Array([1.0, 1.3, 1.0]))
	check(not Analysis.has_invalid(wandering), "drifting saw is finite")


func test_noise_colours_are_ordered_and_deterministic() -> void:
	var white := Synth.white(1.0, _rng())
	var pink := Synth.pink(1.0, _rng())
	var brown := Synth.brown(1.0, _rng())
	var cw := Analysis.centroid(white)
	var cp := Analysis.centroid(pink)
	var cb := Analysis.centroid(brown)
	check(cw > 4500.0 and cw < 6500.0, "white noise is flat (centroid %.0f)" % cw)
	check(cp < cw * 0.6, "pink is darker than white (%.0f)" % cp)
	check(cb < cp * 0.5, "brown is darker than pink (%.0f)" % cb)
	for buf: PackedFloat32Array in [white, pink, brown]:
		check(Analysis.peak(buf) <= 1.5, "noise stays near +-1")
		check(not Analysis.has_invalid(buf), "noise is finite")
	check(Synth.white(0.1, _rng(3)) == Synth.white(0.1, _rng(3)), "same seed, same noise")
	check(Synth.white(0.1, _rng(3)) != Synth.white(0.1, _rng(4)), "different seed, different noise")


# --- Envelopes -----------------------------------------------------------------------------

func test_adsr_shapes_the_level() -> void:
	var s := Synth.silence(1.0)
	s.fill(1.0)
	Synth.env_adsr(s, 0.1, 0.1, 0.5, 0.2)
	check_near(s[0], 0.0, 0.001, "starts at zero")
	check_near(s[int(0.1 * Synth.SR)], 1.0, 0.01, "peak after the attack")
	check_near(s[int(0.5 * Synth.SR)], 0.5, 0.01, "sustain level")
	check_near(s[s.size() - 1], 0.0, 0.001, "ends at zero")
	check(s[int(0.9 * Synth.SR)] < 0.5, "release falls")


func test_decay_fade_and_swell() -> void:
	var d := Synth.silence(0.5)
	d.fill(1.0)
	Synth.env_decay(d, 0.05, 0.002)
	check_near(d[0], 0.0, 0.001, "decay envelope starts at zero")
	check_near(d[int(0.052 * Synth.SR)], exp(-1.0), 0.03, "one time constant after the attack")
	check(d[d.size() - 1] < 0.001, "decayed at the end")

	var f := Synth.silence(0.2)
	f.fill(1.0)
	Synth.fade(f, 0.01, 0.05)
	check_eq(f[0], 0.0, "fade-in starts at exactly zero")
	check_eq(f[f.size() - 1], 0.0, "fade-out ends at exactly zero")
	check_near(f[f.size() / 2], 1.0, 0.0001, "untouched in the middle")

	var w := Synth.silence(0.2)
	w.fill(1.0)
	Synth.env_swell(w, 0.25)
	check_near(w[int(0.05 * Synth.SR)], 1.0, 0.01, "swell peaks where asked")
	check(w[0] < 0.001 and w[w.size() - 1] < 0.001, "swell is silent at both ends")

	var p := Synth.silence(1.0)
	p.fill(1.0)
	Synth.env_points(p, PackedFloat32Array([0.0, 0.5, 1.0]), PackedFloat32Array([0.0, 1.0, 0.2]))
	check_near(p[int(0.25 * Synth.SR)], 0.5, 0.01, "points: half-way up")
	check_near(p[int(0.75 * Synth.SR)], 0.6, 0.01, "points: half-way down")

	var g := Synth.silence(2.0)
	g.fill(1.0)
	Synth.env_gusts(g, _rng(), 2.0, -0.5, 1.0)
	var lowest := 1.0
	for v in g:
		lowest = minf(lowest, v)
	check(lowest >= 0.0, "gusts never invert the signal")
	check(Analysis.peak(g) <= 1.0, "gusts never amplify")


# --- Filters -------------------------------------------------------------------------------

func test_filters_pass_and_stop_the_right_bands() -> void:
	var low_tone := Synth.sine(0.5, 200.0)
	var high_tone := Synth.sine(0.5, 5000.0)
	check(Analysis.rms(Synth.lowpass(low_tone.duplicate(), 1000.0)) > 0.6, "low-pass keeps 200 Hz")
	check(Analysis.rms(Synth.lowpass(high_tone.duplicate(), 1000.0, 2)) < 0.08, "two-pole low-pass removes 5 kHz")
	check(Analysis.rms(Synth.highpass(high_tone.duplicate(), 1000.0)) > 0.55, "high-pass keeps 5 kHz")
	check(Analysis.rms(Synth.highpass(low_tone.duplicate(), 2000.0, 2)) < 0.05, "two-pole high-pass removes 200 Hz")

	var offset := Synth.silence(0.5)
	offset.fill(0.5)
	Synth.highpass(offset, 100.0)
	check(Analysis.rms_between(offset, 0.3, 0.5) < 0.001, "high-pass removes DC")

	var band := Synth.biquad(Synth.sine(0.5, 1000.0), Synth.Filter.BANDPASS, 1000.0, 4.0)
	check_near(Analysis.rms_between(band, 0.2, 0.5), 1.0 / sqrt(2.0), 0.03, "band-pass is unity at its centre")
	var off_band := Synth.biquad(Synth.sine(0.5, 4000.0), Synth.Filter.BANDPASS, 1000.0, 4.0)
	check(Analysis.rms_between(off_band, 0.2, 0.5) < 0.1, "band-pass rejects two octaves up")
	var lp := Synth.biquad(Synth.sine(0.5, 6000.0), Synth.Filter.LOWPASS, 800.0)
	check(Analysis.rms_between(lp, 0.2, 0.5) < 0.02, "biquad low-pass (12 dB / octave)")
	var hp := Synth.biquad(Synth.sine(0.5, 100.0), Synth.Filter.HIGHPASS, 2000.0)
	check(Analysis.rms_between(hp, 0.2, 0.5) < 0.01, "biquad high-pass")
	var notch := Synth.biquad(Synth.sine(0.5, 1000.0), Synth.Filter.NOTCH, 1000.0, 2.0)
	check(Analysis.rms_between(notch, 0.3, 0.5) < 0.02, "notch removes its frequency")

	var swept := Synth.bandpass_sweep(Synth.white(1.0, _rng()), PackedFloat32Array([400.0, 2400.0]), 3.0)
	var start_c := Analysis.centroid(swept.slice(0, 4096))
	var end_c := Analysis.centroid(swept.slice(swept.size() - 4096))
	check(end_c > start_c * 2.0, "swept band-pass rises (%.0f -> %.0f Hz)" % [start_c, end_c])
	check(not Analysis.has_invalid(swept), "swept band-pass is stable")


# --- Instruments ---------------------------------------------------------------------------

func test_plucked_string_is_in_tune_and_decays() -> void:
	for hz: float in [110.0, 146.83, 220.0, 329.6, 440.0, 587.3]:
		var s := Synth.pluck(hz, 1.5, _rng(), 0.5, 2.0)
		var measured := Analysis.dominant_frequency(s, hz * 0.7, hz * 1.4)
		check(absf(measured - hz) / hz < 0.006, "pluck at %.1f Hz is in tune (got %.2f)" % [hz, measured])
		check(not Analysis.has_invalid(s), "pluck is finite")
		check(Analysis.peak(s) < 2.5, "pluck is bounded")
		var head := Analysis.rms_between(s, 0.0, 0.2)
		var tail := Analysis.rms_between(s, 1.2, 1.5)
		check(tail < head * 0.5, "pluck dies away (%.3f -> %.3f)" % [head, tail])
		check(absf(Analysis.dc(s)) < 0.01, "pluck has no DC")
	# A harder pluck is brighter.
	var soft := Synth.pluck(220.0, 0.5, _rng(), 0.1)
	var hard := Synth.pluck(220.0, 0.5, _rng(), 0.9)
	check(Analysis.centroid(hard.slice(0, 4096)) > Analysis.centroid(soft.slice(0, 4096)), "brightness follows the pluck")


func test_drum_is_low_and_short() -> void:
	var s := Synth.drum(0.9, 132.0, 80.0, 0.03, 0.2, 0.45, 900.0, 0.018, _rng())
	check(Analysis.band_fraction(s, 0.0, 300.0) > 0.85, "most of the drum's energy is below 300 Hz")
	check(Analysis.centroid(s) < 250.0, "low centroid")
	var body := Analysis.dominant_frequency(s, 40.0, 400.0)
	check(body > 70.0 and body < 140.0, "the tone settles between the hit and rest pitches (%.0f Hz)" % body)
	check(Analysis.rms_between(s, 0.7, 0.9) < Analysis.rms_between(s, 0.0, 0.1) * 0.1, "it dies away")
	check_near(s[0], 0.0, 0.001, "starts at zero")


func test_grains_and_bubbles_are_sparse_and_finite() -> void:
	var g := Synth.grains(1.0, _rng(), 30.0, 0.02, 2000.0)
	check(Analysis.rms(g) > 0.0 and not Analysis.has_invalid(g), "grains make sound")
	var b := Synth.bubbles(2.0, _rng(), 40.0, 500.0, 2500.0)
	check(Analysis.rms(b) > 0.0 and not Analysis.has_invalid(b), "bubbles make sound")
	var share := Analysis.band_fraction(b, 400.0, 3500.0)
	check(share > 0.9, "bubbles ring in their band (%.2f)" % share)


# --- Space and dynamics --------------------------------------------------------------------

func test_reverb_and_echo_add_a_tail() -> void:
	var click := Synth.silence(0.2)
	click[10] = 1.0
	var wet := Synth.reverb(click.duplicate(), 0.5, 1.0, 0.3, 1.0)
	check_eq(wet.size(), click.size() + Synth.count(1.0), "reverb grows the buffer by its tail")
	check(Analysis.rms_between(wet, 0.1, 0.4) > 0.0005, "there is a reverberant tail")
	check(Analysis.rms_between(wet, 1.0, 1.2) < Analysis.rms_between(wet, 0.1, 0.3) * 0.2, "and it decays")
	check(not Analysis.has_invalid(wet) and Analysis.peak(wet) <= 1.01, "reverb is stable")
	var echoed := Synth.echo(click.duplicate(), 0.1, 0.5, 0.5, 3000.0, 0.5)
	check(absf(echoed[10 + int(0.1 * Synth.SR)]) > 0.2, "first echo arrives after the delay time")
	check(not Analysis.has_invalid(echoed), "echo is stable")


func test_levels_and_clipping() -> void:
	var s := Synth.sine(0.5, 300.0, 0.2)
	Synth.normalize_peak(s, -6.0)
	check_near(Analysis.db(Analysis.peak(s)), -6.0, 0.01, "normalize_peak")
	Synth.normalize_level(s, -20.0, -3.0)
	check_near(Analysis.db(Analysis.loudness(s)), -20.0, 0.1, "normalize_level hits the loudness")
	# A spiky signal is held by the ceiling instead.
	var spike := Synth.silence(0.5)
	spike[100] = 1.0
	Synth.normalize_level(spike, -10.0, -12.0)
	check_near(Analysis.db(Analysis.peak(spike)), -12.0, 0.01, "the ceiling wins for a spike")
	var loud := Synth.sine(0.2, 300.0, 3.0)
	Synth.soft_clip(loud, 1.5)
	check(Analysis.peak(loud) <= 1.0 / tanh(1.5) + 0.001, "soft clip bounds the peak")
	var quiet := Synth.sine(0.2, 300.0, 0.05)
	var before := Analysis.rms(quiet)
	Synth.soft_clip(quiet, 1.0)
	check(absf(Analysis.rms(quiet) / before - 1.0 / tanh(1.0)) < 0.02, "soft clip is linear for small signals")
	var biased := Synth.sine(0.5, 100.0, 0.3)
	for i in biased.size():
		biased[i] += 0.2
	Synth.remove_dc(biased)
	check(absf(Analysis.dc(biased)) < 0.00001, "remove_dc")
	check_near(Synth.db_to_linear(-20.0), 0.1, 0.0001, "db_to_linear")
	check_near(Synth.linear_to_db(0.5), -6.0206, 0.001, "linear_to_db")


func test_mix_grows_and_adds() -> void:
	var a := Synth.silence(0.1)
	var b := Synth.sine(0.1, 500.0, 0.5)
	Synth.mix(a, b, 0.05, 2.0)
	check_eq(a.size(), Synth.count(0.05) + b.size(), "mix grows the destination")
	check_near(Analysis.peak(a), 1.0, 0.01, "mix applies the gain")
	check_near(Analysis.rms_between(a, 0.0, 0.049), 0.0, 0.0001, "nothing before the offset")


# --- Loops and streams ---------------------------------------------------------------------

func test_make_loop_is_seamless() -> void:
	var noise := Synth.lowpass(Synth.pink(3.0, _rng()), 1500.0)
	var loop := Synth.make_loop(noise, 2.0, 1.0)
	check_eq(loop.size(), Synth.count(2.0), "loop length")
	var seam := Analysis.seam_step(loop)
	check(seam <= Analysis.rms_step(loop) * 4.0, "the loop point is no rougher than the material (%.4f vs rms step %.4f)" % [seam, Analysis.rms_step(loop)])
	# The plain cut, for comparison, usually jumps.
	check_near(loop[loop.size() - 1], noise[loop.size() - 1], 0.0001, "the end of the loop is the original material")
	var level_ratio := Analysis.rms_between(loop, 0.0, 0.5) / Analysis.rms_between(loop, 1.0, 1.5)
	check(level_ratio > 0.7 and level_ratio < 1.4, "the cross-faded part keeps its level (%.2f)" % level_ratio)


func test_widen_loop_makes_decorrelated_stereo() -> void:
	var loop := Synth.make_loop(Synth.pink(3.0, _rng()), 2.0, 1.0)
	var stereo := Synth.widen_loop(loop)
	check_eq(stereo.size(), loop.size() * 2, "interleaved stereo")
	var left := Analysis.channel_of(stereo, 2, 0)
	var right := Analysis.channel_of(stereo, 2, 1)
	check(left != right, "the channels differ")
	check(absf(Analysis.db(Analysis.rms(left)) - Analysis.db(Analysis.rms(right))) < 1.0, "at the same level")
	check(Analysis.seam_step(stereo, 2, 0) <= Analysis.rms_step(stereo, 2, 0) * 4.0, "left loops cleanly")
	check(Analysis.seam_step(stereo, 2, 1) <= Analysis.rms_step(stereo, 2, 1) * 4.0, "right loops cleanly")
	var dual := Synth.to_dual_mono(loop)
	check(Analysis.channel_of(dual, 2, 0) == Analysis.channel_of(dual, 2, 1), "dual mono is identical on both sides")


func test_stream_conversion() -> void:
	var s := Synth.sine(0.5, 440.0, 0.5)
	var bytes := Synth.to_pcm16(s)
	check_eq(bytes.size(), s.size() * 2, "two bytes per sample")
	check_eq(bytes.decode_s16(0), 0, "first sample is zero")
	var loud := PackedFloat32Array([2.0, -2.0, 0.5])
	var clamped := Synth.to_pcm16(loud)
	check_eq(clamped.decode_s16(0), 32767, "clamped high")
	check_eq(clamped.decode_s16(2), -32767, "clamped low")
	check_eq(clamped.decode_s16(4), 16384, "half scale")

	var stream := Synth.to_stream(s)
	check_eq(stream.format, AudioStreamWAV.FORMAT_16_BITS, "16-bit")
	check_eq(stream.mix_rate, Synth.SR, "mix rate")
	check_eq(stream.stereo, false, "mono")
	check_eq(stream.loop_mode, AudioStreamWAV.LOOP_DISABLED, "one-shot")
	check_near(stream.get_length(), 0.5, 0.001, "length in seconds")

	var loop := Synth.to_stream(Synth.to_dual_mono(s), true, true)
	check_eq(loop.stereo, true, "stereo")
	check_eq(loop.loop_mode, AudioStreamWAV.LOOP_FORWARD, "loops")
	check_eq(loop.loop_begin, 0, "loop from the start")
	check_eq(loop.loop_end, s.size(), "loop end counts frames, not samples")
	check_near(loop.get_length(), 0.5, 0.001, "stereo length in seconds")


func test_fft_finds_a_tone() -> void:
	var re := PackedFloat64Array()
	var im := PackedFloat64Array()
	re.resize(64)
	im.resize(64)
	for i in 64:
		re[i] = cos(TAU * 5.0 * i / 64.0)
		im[i] = 0.0
	Analysis.fft(re, im)
	check_near(re[5], 32.0, 0.0001, "bin 5 holds the tone")
	check_near(re[59], 32.0, 0.0001, "and its mirror")
	check_near(re[4], 0.0, 0.0001, "neighbouring bins are empty")
	check_near(Analysis.band_fraction(Synth.sine(0.5, 1000.0), 900.0, 1100.0), 1.0, 0.01, "band_fraction")
	check_near(Analysis.active_seconds(Synth.fade(Synth.sine(0.5, 300.0), 0.01, 0.01)), 0.5, 0.02, "active_seconds")
	var bad := PackedFloat32Array([0.0, NAN, 0.0])
	check(Analysis.has_invalid(bad), "NaN is detected")
	check(not Analysis.has_invalid(PackedFloat32Array([0.0, 0.5])), "clean buffers pass")


# --- Settings ------------------------------------------------------------------------------

func test_settings_defaults_are_moderate() -> void:
	var settings := AudioSettings.new()
	for bus in SoundTable.BUSES:
		var v := settings.volume(bus)
		check(v >= 0.5 and v <= 0.9, "default %s volume is moderate (%.2f)" % [bus, v])
	check(settings.volume(&"Master") <= 0.75, "the master volume starts moderate")
	check_eq(settings.muted, false, "not muted by default")
	check_near(AudioSettings.to_db(1.0), 0.0, 0.0001, "full volume is 0 dB")
	check_near(AudioSettings.to_db(0.5), -6.0206, 0.001, "half volume is -6 dB")
	check_eq(AudioSettings.to_db(0.0), AudioSettings.SILENT_DB, "zero is silence")


func test_settings_round_trip() -> void:
	DirAccess.remove_absolute(SETTINGS_PATH)
	var other := ConfigFile.new()
	other.set_value("video", "fullscreen", true)
	other.save(SETTINGS_PATH)

	var settings := AudioSettings.new()
	check(settings.set_volume(&"Music", 0.25), "changing a volume reports a change")
	check(not settings.set_volume(&"Music", 0.25), "setting the same value does not")
	check(not settings.set_volume(&"Nonsense", 0.5), "unknown buses are ignored")
	settings.set_volume(&"SFX", 7.0)
	check_eq(settings.volume(&"SFX"), 1.0, "volumes are clamped to 1")
	settings.set_volume(&"UI", -1.0)
	check_eq(settings.volume(&"UI"), 0.0, "and to 0")
	settings.muted = true
	check_eq(settings.save_to(SETTINGS_PATH), OK, "saved")

	var loaded := AudioSettings.new()
	check(loaded.load_from(SETTINGS_PATH), "loaded")
	check_near(loaded.volume(&"Music"), 0.25, 0.001, "music volume")
	check_near(loaded.volume(&"SFX"), 1.0, 0.001, "sfx volume")
	check_near(loaded.volume(&"UI"), 0.0, 0.001, "ui volume")
	check_near(loaded.volume(&"Master"), AudioSettings.DEFAULT_VOLUMES[&"Master"], 0.001, "untouched master volume")
	check_eq(loaded.muted, true, "mute flag")

	var check_other := ConfigFile.new()
	check_other.load(SETTINGS_PATH)
	check_eq(check_other.get_value("video", "fullscreen", false), true, "other sections of the file survive")

	loaded.reset()
	check_near(loaded.volume(&"Music"), AudioSettings.DEFAULT_VOLUMES[&"Music"], 0.001, "reset restores defaults")
	check_eq(loaded.muted, false, "reset unmutes")
	DirAccess.remove_absolute(SETTINGS_PATH)
	check(not AudioSettings.new().load_from(SETTINGS_PATH), "a missing file keeps the defaults")


# --- Rate limiter --------------------------------------------------------------------------

func test_rate_limiter_enforces_the_gap_per_sound() -> void:
	var limiter := RateLimiter.new(4, 120)
	check(limiter.allow(&"a", 1000, 0.5), "first play")
	check(not limiter.allow(&"a", 1100, 0.5), "too soon")
	check(not limiter.allow(&"a", 1499, 0.5), "still too soon")
	check(limiter.allow(&"a", 1500, 0.5), "after the gap")
	check(limiter.allow(&"b", 1501, 0.5), "another sound has its own gap")
	check_near(limiter.wait_for(&"a", 1700, 0.5), 0.3, 0.001, "time left")
	check_eq(limiter.wait_for(&"never", 1700, 0.5), 0.0, "unplayed sounds are free")
	check_eq(limiter.accepted, 3, "accepted count")
	check_eq(limiter.rejected, 2, "rejected count")


func test_rate_limiter_caps_bursts() -> void:
	var limiter := RateLimiter.new(3, 100)
	check(limiter.allow(&"a", 0, 0.0), "1")
	check(limiter.allow(&"b", 10, 0.0), "2")
	check(limiter.allow(&"c", 20, 0.0), "3")
	check(not limiter.allow(&"d", 30, 0.0), "the fourth sound within the window is dropped")
	check(not limiter.allow(&"d", 99, 0.0), "still inside the window of the first")
	check(limiter.allow(&"d", 100, 0.0), "the window has moved on")
	check(not limiter.allow(&"e", 105, 0.0), "and is full again")
	limiter.reset()
	check(limiter.allow(&"e", 105, 0.0), "reset clears it")


func test_rate_limiter_at_four_times_speed() -> void:
	# A sound asked for every 20 ms (a canal dragged at 4x) with a 140 ms gap plays about
	# seven times a second, however often it is requested.
	var limiter := RateLimiter.new()
	var played := 0
	for i in 100:
		if limiter.allow(&"canal_dig", i * 20, 0.14):
			played += 1
	check(played >= 13 and played <= 15, "2 seconds of requests give about 14 plays (got %d)" % played)


# --- Ambience rules ------------------------------------------------------------------------

func test_ambience_levels_follow_the_scene_and_weather() -> void:
	var out := PackedFloat32Array()
	AmbienceLogic.levels(out, &"menu", &"golden", 0.0, 500, false, false, true, false)
	check_eq(out.size(), AmbienceLogic.BEDS.size(), "one level per bed")
	check_eq(out[AmbienceLogic.MENU], 1.0, "menu bed in the menu")
	check_eq(out[AmbienceLogic.RIVER] + out[AmbienceLogic.CITY] + out[AmbienceLogic.STORM] + out[AmbienceLogic.DROUGHT], 0.0, "and nothing else")

	AmbienceLogic.levels(out, &"", &"golden", 0.0, 500, false, false, false, false)
	var sum := 0.0
	for v in out:
		sum += v
	check_eq(sum, 0.0, "silence in any other scene")

	AmbienceLogic.levels(out, &"world", &"golden", 0.0, 400, false, false, false, false)
	check_eq(out[AmbienceLogic.RIVER], 1.0, "river by day")
	check_eq(out[AmbienceLogic.STORM], 0.0, "no storm")
	check_eq(out[AmbienceLogic.DROUGHT], 0.0, "no drought")
	check_eq(out[AmbienceLogic.MENU], 0.0, "no menu bed")
	check_near(out[AmbienceLogic.CITY], 1.0, 0.001, "full murmur at the reference population")

	AmbienceLogic.levels(out, &"world", &"drought", 0.0, 400, false, false, false, false)
	check_eq(out[AmbienceLogic.DROUGHT], 1.0, "drought bed")
	check(out[AmbienceLogic.RIVER] < 0.5 and out[AmbienceLogic.RIVER] > 0.0, "the river runs low")

	AmbienceLogic.levels(out, &"world", &"storm", 1.0, 400, false, false, false, false)
	check_eq(out[AmbienceLogic.STORM], 1.0, "storm bed")
	check(out[AmbienceLogic.RIVER] < 0.5, "the river is drowned out")
	check(out[AmbienceLogic.CITY] < 0.6, "people take shelter")

	AmbienceLogic.levels(out, &"world", &"storm", 0.5, 400, false, false, false, false)
	check_near(out[AmbienceLogic.STORM], 0.5, 0.001, "the storm bed follows the blend")


func test_city_murmur_follows_the_people() -> void:
	var small := AmbienceLogic.city_level(40, false, false, false, false)
	var large := AmbienceLogic.city_level(300, false, false, false, false)
	check(small > 0.0 and small < large, "more people, more murmur")
	check_eq(AmbienceLogic.city_level(0, false, false, false, false), 0.0, "an empty city is silent")
	check_eq(AmbienceLogic.city_level(5000, false, false, false, false), 1.0, "capped at full level")
	check(AmbienceLogic.city_level(300, true, false, false, false) < large * 0.5, "a strike hushes the city")
	check(AmbienceLogic.city_level(300, false, true, false, false) < large * 0.5, "so does starvation")
	check(AmbienceLogic.city_level(300, false, false, true, false) < large, "and a paused clock, a little")
	check_eq(AmbienceLogic.city_level(300, false, false, false, true), 0.0, "silent after the reign")


# --- Music scheduler -----------------------------------------------------------------------

func _phrases(seed_value: int, count: int, mode: StringName, thin: bool = false) -> Array:
	var scheduler := MusicScheduler.new(seed_value)
	var out := []
	for i in count:
		out.append(scheduler.next_phrase(mode, thin, 1))
	return out


func test_scheduler_is_deterministic_for_a_seed() -> void:
	for mode in MusicScheduler.MODES:
		var a := JSON.stringify(_phrases(42, 12, mode))
		var b := JSON.stringify(_phrases(42, 12, mode))
		var c := JSON.stringify(_phrases(43, 12, mode))
		check(a == b, "%s: same seed, same music" % mode)
		check(a != c, "%s: another seed, other music" % mode)
	# A mixed run (modes changing, pauses) repeats as well.
	var runs: Array[String] = []
	for run in 2:
		var scheduler := MusicScheduler.new(7)
		var log := []
		for i in 30:
			var mode: StringName = MusicScheduler.MODES[(i / 3) % MusicScheduler.MODES.size()]
			log.append(scheduler.next_phrase(mode, i % 5 == 0, 1 + (i % 3)))
		runs.append(JSON.stringify(log))
	check(runs[0] == runs[1], "a mixed run repeats")


func test_scheduler_phrases_are_well_formed() -> void:
	for mode in MusicScheduler.MODES:
		var gap_range: Array = MusicScheduler.GAPS[mode]
		for phrase: Dictionary in _phrases(5, 40, mode):
			var events: Array = phrase["events"]
			check(events.size() >= 2, "%s: a phrase has notes" % mode)
			check(events.size() <= 40, "%s: and not too many (%d)" % [mode, events.size()])
			var last_time := -1.0
			for event: Dictionary in events:
				var t := float(event["time"])
				check(t >= last_time, "%s: events are sorted" % mode)
				last_time = t
				check(t >= 0.0 and t <= float(phrase["length"]), "%s: events lie inside the phrase" % mode)
				check(SoundTable.has(event["id"]), "%s: %s is in the sound table" % [mode, event["id"]])
				check(SoundTable.entry(event["id"]).get("category") == &"note", "%s: music only plays music voices" % mode)
				var gain := float(event["gain"])
				check(gain > 0.2 and gain <= 1.0, "%s: sensible gain (%.2f)" % [mode, gain])
			var gap := float(phrase["gap"])
			check(gap >= float(gap_range[0]) and gap <= float(gap_range[1]), "%s: silence between phrases (%.1f s)" % [mode, gap])
			check(float(phrase["length"]) > 1.0 and float(phrase["length"]) < 14.0, "%s: phrase length (%.1f s)" % [mode, float(phrase["length"])])


func _ids_used(mode: StringName, thin: bool = false) -> Dictionary:
	var used := {}
	for phrase: Dictionary in _phrases(11, 60, mode, thin):
		for event: Dictionary in phrase["events"]:
			used[event["id"]] = int(used.get(event["id"], 0)) + 1
	return used


func test_scheduler_modes_have_their_character() -> void:
	var calm := _ids_used(&"calm")
	for id: StringName in [&"lyre_2", &"lyre_6", &"lyre_9", &"lyre_flat_low", &"drum_dum", &"drum_tek"]:
		check(not calm.has(id), "calm (Act I) stays pentatonic and gentle: no %s" % id)
	check(calm.has(&"lyre_0") or calm.has(&"lyre_7"), "calm rests on the tonic")

	var menu := _ids_used(&"menu")
	for id: StringName in menu:
		check(not String(id).begins_with("drum"), "no drum in the menu")

	var settled := _ids_used(&"settled")
	check(settled.has(&"lyre_2") or settled.has(&"lyre_6") or settled.has(&"lyre_9"), "Act II uses the whole scale")
	check(not settled.has(&"drum_dum"), "but still no deep drum")

	var tense := _ids_used(&"tense")
	check(int(tense.get(&"drum_dum", 0)) >= 60 * 2 * 3, "tense: the deep drum drives every bar (%d strokes)" % int(tense.get(&"drum_dum", 0)))
	check(tense.has(&"drum_tek"), "tense: with rim strokes")
	check(not tense.has(&"lyre_11"), "tense: the lyre stays low")

	var dark := _ids_used(&"dark")
	check(dark.has(&"lyre_flat_low"), "dark: the flat second colours Act IV")
	check(dark.has(&"drum_dum"), "dark: slow deep drum")
	check(not dark.has(&"drum_tek"), "dark: no rim strokes")

	# Drum density: calm << tense.
	var calm_drums := int(calm.get(&"drum_soft", 0))
	check(calm_drums < int(tense.get(&"drum_dum", 0)) / 4, "Act III drums far more than Act I")


func test_scheduler_thins_out_when_paused() -> void:
	for mode in MusicScheduler.MODES:
		for phrase: Dictionary in _phrases(3, 20, mode, true):
			var events: Array = phrase["events"]
			check(events.size() <= 3, "%s paused: at most three notes" % mode)
			for event: Dictionary in events:
				check(not String(event["id"]).begins_with("drum"), "%s paused: no drum" % mode)
			check(float(phrase["gap"]) >= float(MusicScheduler.GAPS[mode][0]) * 1.8 - 0.001, "%s paused: longer silences" % mode)
	var silent := MusicScheduler.new(1).next_phrase(MusicScheduler.MODE_SILENT)
	check_eq(silent["events"].size(), 0, "the silent mode writes nothing")
	# Faster game speed only shortens the silences.
	var normal := MusicScheduler.new(9).next_phrase(&"calm", false, 1)
	var fast := MusicScheduler.new(9).next_phrase(&"calm", false, 4)
	check_eq(fast["events"].size(), normal["events"].size(), "speed does not change the notes")
	check_near(float(fast["gap"]), float(normal["gap"]) * 0.8, 0.001, "4x shortens the gap a little")


func test_music_mode_follows_the_campaign() -> void:
	check_eq(MusicScheduler.mode_for({"in_menu": true, "act": 3}), &"menu", "menu")
	check_eq(MusicScheduler.mode_for({"act": 1}), &"calm", "Act I")
	check_eq(MusicScheduler.mode_for({"act": 2}), &"settled", "Act II")
	check_eq(MusicScheduler.mode_for({"act": 3}), &"tense", "Act III")
	check_eq(MusicScheduler.mode_for({"act": 4}), &"dark", "Act IV")
	check_eq(MusicScheduler.mode_for({"act": 1, "tension": true}), &"tense", "a raid or drought in Act I")
	check_eq(MusicScheduler.mode_for({"act": 2, "deluge": true}), &"dark", "the Deluge")
	check_eq(MusicScheduler.mode_for({"act": 4, "ended": true}), MusicScheduler.MODE_SILENT, "after the reign")
	check_eq(MusicScheduler.drone_level(&"dark"), 1.0, "drone under the dark mode")
	check_eq(MusicScheduler.drone_level(&"calm"), 0.0, "no drone in Act I")
	check(MusicScheduler.drone_level(&"tense") > 0.0 and MusicScheduler.drone_level(&"tense") < 0.5, "a hint of drone under tension")


func test_scale_is_diatonic_over_d() -> void:
	check_near(SoundTable.note_hz(0), 146.83, 0.01, "tonic D3")
	check_near(SoundTable.note_hz(4), 146.83 * 1.5, 0.01, "pure fifth")
	check_near(SoundTable.note_hz(7), 293.66, 0.01, "octave")
	check_near(SoundTable.note_hz(14), 587.32, 0.01, "two octaves")
	check_near(SoundTable.note_hz(-1), 146.83 * 256.0 / 243.0, 0.01, "flat second")
	check_near(SoundTable.note_hz(-2), 2.0 * 146.83 * 256.0 / 243.0, 0.01, "flat second, upper octave")
	for degree in range(1, SoundTable.LYRE_NOTES):
		check(SoundTable.note_hz(degree) > SoundTable.note_hz(degree - 1), "the scale rises")
		check(SoundTable.has(SoundTable.lyre_id(degree)), "lyre note %d exists" % degree)
	check_eq(SoundTable.lyre_id(-1), &"lyre_flat_low", "flat second id")
	for mode in MusicScheduler.MODES:
		for degree: int in MusicScheduler.POOLS[mode]:
			check(SoundTable.has(SoundTable.lyre_id(degree)), "%s: degree %d has a lyre note" % [mode, degree])
