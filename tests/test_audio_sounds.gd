extends "res://tests/test_case.gd"
## Audio, part 2: the finished sound set. Nobody can listen in a headless run, so every
## sound of scripts/audio/sound_table.gd is rendered once and measured: finite samples,
## headroom, no DC, clean edges or a seamless loop, the expected length, a level inside its
## category's band, and the spectral character that matters for the sound.

const Synth := preload("res://scripts/audio/synth.gd")
const Analysis := preload("res://scripts/audio/audio_analysis.gd")
const SoundTable := preload("res://scripts/audio/sound_table.gd")
const SoundBank := preload("res://scripts/audio/sound_bank.gd")
const MusicScheduler := preload("res://scripts/audio/music_scheduler.gd")

## Rendered buffers are shared by all tests of this file (rendering the set takes seconds).
## They live in Engine metadata rather than a static variable, which the engine would
## report as a script still in use at exit.
const CACHE_META := &"audio_test_buffers"


static func _buffer(id: StringName) -> PackedFloat32Array:
	if not Engine.has_meta(CACHE_META):
		Engine.set_meta(CACHE_META, {})
	var cache: Dictionary = Engine.get_meta(CACHE_META)
	if not cache.has(id):
		cache[id] = SoundBank.render(id)
	return cache[id]


## First channel of a sound (the whole buffer for mono one-shots).
static func _mono(id: StringName) -> PackedFloat32Array:
	var buf := _buffer(id)
	return buf if SoundBank.channels(id) == 1 else Analysis.channel_of(buf, 2, 0)


func test_table_is_complete_and_consistent() -> void:
	var ids := SoundTable.ids()
	check(ids.size() >= 55, "the sound set is there (%d sounds)" % ids.size())
	var seen := {}
	for id in ids:
		check(not seen.has(id), "%s is listed once" % id)
		seen[id] = true
		var entry := SoundTable.entry(id)
		check(SoundTable.CATEGORIES.has(entry["category"]), "%s: known category" % id)
		check(SoundTable.BUSES.has(entry["bus"]), "%s: known bus" % id)
		check(String(entry["description"]) != "", "%s: described" % id)
		var band: Array = SoundTable.CATEGORIES[entry["category"]]["band"]
		check(float(entry["level_db"]) >= float(band[0]) and float(entry["level_db"]) <= float(band[1]),
			"%s: level %.0f dB lies in the %s band" % [id, float(entry["level_db"]), entry["category"]])
		check(float(entry["ceiling_db"]) <= -6.0, "%s: at least 6 dB of headroom" % id)
		check(float(entry["min_seconds"]) < float(entry["max_seconds"]), "%s: length range" % id)
		if not bool(entry["loop"]):
			check(float(entry["gap"]) >= 0.05, "%s: one-shots are rate-limited" % id)
	# What the brief asks for, by id.
	for id: StringName in [
		&"ui_hover", &"ui_click", &"ui_open", &"ui_close", &"ui_denied",
		&"toast_info", &"toast_good", &"toast_warning", &"toast_crisis",
		&"build_place", &"build_complete", &"build_demolish", &"build_upgrade", &"canal_dig", &"sluice_toggle",
		&"petition_arrive", &"petition_stamp", &"decree_enact", &"tech_inscribed", &"act_banner", &"omen",
		&"battle_won", &"battle_lost", &"expedition_return", &"raid_horn", &"victory", &"defeat", &"deluge_begin",
		&"thunder_1", &"amb_river", &"amb_drought", &"amb_storm", &"amb_city", &"amb_menu",
		&"drum_dum", &"drum_tek", &"music_drone",
	]:
		check(SoundTable.has(id), "%s is in the table" % id)
	check(SoundTable.entry(&"nope").is_empty(), "unknown ids have no entry")
	check(SoundBank.render(&"nope").is_empty(), "and render nothing")
	check(SoundBank.build(&"nope") == null, "and build no stream")


func test_every_sound_renders_a_valid_buffer() -> void:
	for id in SoundTable.ids():
		var entry := SoundTable.entry(id)
		var buf := _buffer(id)
		check(not buf.is_empty(), "%s renders" % id)
		if buf.is_empty():
			continue
		check(not Analysis.has_invalid(buf), "%s: no NaN or infinity" % id)
		var seconds := SoundBank.seconds_of(id, buf)
		check(seconds >= float(entry["min_seconds"]) and seconds <= float(entry["max_seconds"]),
			"%s: %.2f s lies in %.2f..%.2f" % [id, seconds, float(entry["min_seconds"]), float(entry["max_seconds"])])
		var peak_db := Analysis.db(Analysis.peak(buf))
		check(peak_db <= float(entry["ceiling_db"]) + 0.05, "%s: peak %.1f dBFS stays under its ceiling" % [id, peak_db])
		check(peak_db <= -6.0, "%s: no clipping, 6 dB of headroom (peak %.1f)" % [id, peak_db])
		check(peak_db > -60.0, "%s: not silent" % id)
		var mono := _mono(id)
		var rms := Analysis.rms(mono)
		check(absf(Analysis.dc(mono)) < maxf(0.0005, rms * 0.03), "%s: no DC offset (%.5f)" % [id, Analysis.dc(mono)])


func test_levels_match_the_table() -> void:
	for id in SoundTable.ids():
		var entry := SoundTable.entry(id)
		var buf := _buffer(id)
		var target := float(entry["level_db"])
		var level := Analysis.db(Analysis.rms(buf)) if bool(entry["loop"]) else Analysis.db(Analysis.loudness(buf))
		var peak_db := Analysis.db(Analysis.peak(buf))
		var at_ceiling := absf(peak_db - float(entry["ceiling_db"])) < 0.1
		# Either the loudness is on target, or the peak ceiling held it a little below.
		check(absf(level - target) < 0.3 or (at_ceiling and level < target and level > target - 6.0),
			"%s: level %.1f dB for a target of %.1f (peak %.1f)" % [id, level, target, peak_db])


func test_loudness_is_balanced_between_categories() -> void:
	var loudest := {}
	var quietest := {}
	for id in SoundTable.ids():
		var entry := SoundTable.entry(id)
		var category: StringName = entry["category"]
		var level := Analysis.db(Analysis.rms(_buffer(id))) if bool(entry["loop"]) else Analysis.db(Analysis.loudness(_buffer(id)))
		loudest[category] = maxf(float(loudest.get(category, -200.0)), level)
		quietest[category] = minf(float(quietest.get(category, 0.0)), level)
	# Interface sounds sit under everything that happens in the world.
	check(float(loudest[&"ui"]) < float(quietest[&"build"]), "every UI sound is quieter than every building sound")
	check(float(loudest[&"toast"]) < float(quietest[&"build"]) + 0.01, "toasts are no louder than building sounds")
	check(float(loudest[&"build"]) < float(loudest[&"stinger"]), "stingers may rise above building sounds")
	# Beds lie well under the events played over them.
	check(float(loudest[&"ambience"]) < float(quietest[&"build"]), "ambience is quieter than any building sound")
	check(float(loudest[&"ambience"]) < float(loudest[&"stinger"]) - 8.0, "and well under the stingers")
	check(float(loudest[&"drone"]) < float(quietest[&"note"]) - 4.0, "the drone lies under the notes")
	# Nothing is far louder than the rest.
	check(float(loudest[&"stinger"]) <= -13.0, "the loudest stinger is moderate (%.1f dB)" % float(loudest[&"stinger"]))
	var hover := Analysis.db(Analysis.loudness(_buffer(&"ui_hover")))
	for id in SoundTable.ids():
		if id != &"ui_hover" and not bool(SoundTable.entry(id)["loop"]):
			check(Analysis.db(Analysis.loudness(_buffer(id))) > hover, "the hover tick is quieter than %s" % id)


func test_one_shots_start_and_end_cleanly() -> void:
	for id in SoundTable.ids():
		if bool(SoundTable.entry(id)["loop"]):
			continue
		var buf := _buffer(id)
		var peak := Analysis.peak(buf)
		check(absf(buf[0]) < 0.00001, "%s: first sample is zero" % id)
		check(absf(buf[buf.size() - 1]) < 0.00001, "%s: last sample is zero" % id)
		# No click: the first and last half millisecond stay far below the peak.
		check(Analysis.edge_level(buf, 11, false) < peak * 0.25, "%s: soft start (%.4f of peak %.4f)" % [id, Analysis.edge_level(buf, 11, false), peak])
		check(Analysis.edge_level(buf, 11, true) < peak * 0.02, "%s: soft end" % id)
		# The tail has died away rather than being chopped.
		var seconds := float(buf.size()) / Synth.SR
		var tail := Analysis.rms_between(buf, seconds * 0.97, seconds)
		check(tail < Analysis.loudness(buf) * 0.25, "%s: the tail has faded (%.5f vs %.5f)" % [id, tail, Analysis.loudness(buf)])


func test_loops_are_seamless_stereo() -> void:
	var loops := 0
	for id in SoundTable.ids():
		var entry := SoundTable.entry(id)
		if not bool(entry["loop"]):
			continue
		loops += 1
		var buf := _buffer(id)
		check_eq(buf.size() % 2, 0, "%s: interleaved stereo" % id)
		var frames := buf.size() / 2
		for channel in 2:
			var seam := Analysis.seam_step(buf, 2, channel)
			var typical := Analysis.rms_step(buf, 2, channel)
			var roughest := Analysis.max_step(buf, 2, channel)
			check(seam <= roughest, "%s ch%d: the loop point is no rougher than the roughest step inside the loop" % [id, channel])
			# The frames either side of the seam continue each other: the step across it is
			# an ordinary step for this material, or at least in line with the steps just
			# before and just after it (a steep but continuous stretch of a tone).
			var before := absf(buf[(frames - 1) * 2 + channel] - buf[(frames - 2) * 2 + channel])
			var after := absf(buf[2 + channel] - buf[channel])
			check(seam <= typical * 4.0 or seam <= maxf(before, after) * 1.5,
				"%s ch%d: no jump at the loop point (step %.5f, rms step %.5f, neighbours %.5f / %.5f)" % [id, channel, seam, typical, before, after])
		# No fade at the ends of a loop: the first and last 100 ms are as loud as the rest.
		var left := Analysis.channel_of(buf, 2, 0)
		var right := Analysis.channel_of(buf, 2, 1)
		var seconds := float(frames) / Synth.SR
		var whole := Analysis.rms(left)
		check(Analysis.rms_between(left, 0.0, 0.1) > whole * 0.2, "%s: the loop does not fade in" % id)
		check(Analysis.rms_between(left, seconds - 0.1, seconds) > whole * 0.2, "%s: the loop does not fade out" % id)
		check(left != right, "%s: the channels are decorrelated" % id)
		check(absf(Analysis.db(Analysis.rms(left)) - Analysis.db(whole if whole > 0.0 else 1.0)) < 0.01, "%s: sanity" % id)
		check(absf(Analysis.db(Analysis.rms(left)) - Analysis.db(Analysis.rms(right))) < 2.0, "%s: balanced left and right" % id)
		# A bed is steady: no half second is much louder than the bed as a whole.
		var loudest := 0.0
		var t := 0.0
		while t < seconds - 0.5:
			loudest = maxf(loudest, Analysis.rms_between(left, t, t + 0.5))
			t += 0.25
		check(loudest < whole * 2.2, "%s: steady level (loudest half second %.1f dB over the mean)" % [id, Analysis.db(loudest / whole)])
		var stream := SoundBank.stream_from(id, buf)
		check_eq(stream.loop_mode, AudioStreamWAV.LOOP_FORWARD, "%s: the stream loops" % id)
		check_eq(stream.loop_end, frames, "%s: over its whole length" % id)
		check_eq(stream.stereo, true, "%s: stereo stream" % id)
	check(loops >= 6, "five ambience beds and the drone")


func test_rendering_is_deterministic() -> void:
	for id: StringName in [&"ui_click", &"build_place", &"lyre_4", &"thunder_1", &"toast_crisis"]:
		check(SoundBank.render(id) == _buffer(id), "%s renders the same buffer every time" % id)
	check(_buffer(&"thunder_1") != _buffer(&"thunder_2"), "variants differ")


func test_streams_carry_the_buffers() -> void:
	var stream := SoundBank.build(&"ui_click")
	check(stream != null, "a stream is built")
	check_eq(stream.format, AudioStreamWAV.FORMAT_16_BITS, "16-bit PCM")
	check_eq(stream.mix_rate, Synth.SR, "at the synth's sample rate")
	check_eq(stream.loop_mode, AudioStreamWAV.LOOP_DISABLED, "one-shots do not loop")
	check_eq(stream.data.size(), _buffer(&"ui_click").size() * 2, "two bytes per sample")
	check_near(stream.get_length(), SoundBank.seconds_of(&"ui_click", _buffer(&"ui_click")), 0.001, "same length")


# --- Character -----------------------------------------------------------------------------

func test_interface_sounds_are_short_and_small() -> void:
	var hover := _buffer(&"ui_hover")
	check(float(hover.size()) / Synth.SR <= 0.05, "the hover tick is a few hundredths of a second")
	check(Analysis.centroid(hover, 512) > 1000.0, "and high (centroid %.0f Hz)" % Analysis.centroid(hover, 512))
	var click := _buffer(&"ui_click")
	check(float(click.size()) / Synth.SR <= 0.1, "the click is under a tenth of a second")
	check(Analysis.active_seconds(click, -30.0) < 0.06, "most of it is over in 60 ms (%.3f s)" % Analysis.active_seconds(click, -30.0))
	var click_centre := Analysis.centroid(click, 1024)
	check(click_centre > 200.0 and click_centre < 1500.0, "a tap, not a beep or a hiss (centroid %.0f Hz)" % click_centre)
	check(Analysis.band_fraction(_buffer(&"ui_denied"), 0.0, 400.0) > 0.8, "the refusal is a dull thud")
	var open_c := Analysis.centroid(_buffer(&"ui_open").slice(0, 2048))
	var open_end := Analysis.centroid(_buffer(&"ui_open").slice(_buffer(&"ui_open").size() - 2048))
	check(open_end > open_c, "the opening swish rises (%.0f -> %.0f Hz)" % [open_c, open_end])
	var close_c := Analysis.centroid(_buffer(&"ui_close").slice(0, 2048))
	var close_end := Analysis.centroid(_buffer(&"ui_close").slice(_buffer(&"ui_close").size() - 2048))
	check(close_end < close_c, "the closing swish falls (%.0f -> %.0f Hz)" % [close_c, close_end])


func test_drums_are_low_and_the_rim_is_higher() -> void:
	var dum := _buffer(&"drum_dum")
	check(Analysis.band_fraction(dum, 0.0, 300.0) > 0.8, "the deep stroke's energy is below 300 Hz (%.2f)" % Analysis.band_fraction(dum, 0.0, 300.0))
	var tone := Analysis.dominant_frequency(dum, 40.0, 400.0)
	check(tone > 60.0 and tone < 150.0, "its tone is around 80-130 Hz (%.0f)" % tone)
	check(Analysis.rms_between(dum, 0.0, 0.1) > Analysis.rms_between(dum, 0.5, 0.9) * 8.0, "it is a stroke, not a tone")
	var tek := _buffer(&"drum_tek")
	check(Analysis.centroid(tek, 1024) > Analysis.centroid(dum, 1024) * 2.5, "the rim stroke is much higher")
	check(tek.size() < dum.size() / 2, "and shorter")
	check(Analysis.band_fraction(_buffer(&"drum_soft"), 0.0, 300.0) > 0.85, "the soft stroke is low too")
	check(Analysis.band_fraction(_buffer(&"build_place").slice(0, 1800), 0.0, 400.0) > 0.7, "placing a building starts with a thump")


func test_lyre_notes_are_in_tune() -> void:
	for degree in range(-2, SoundTable.LYRE_NOTES):
		var id := SoundTable.lyre_id(degree)
		var hz := SoundTable.note_hz(degree)
		var buf := _buffer(id)
		var measured := Analysis.dominant_frequency(buf.slice(1024), hz * 0.75, hz * 1.35)
		check(absf(measured - hz) / hz < 0.006, "%s sounds at %.1f Hz (measured %.2f)" % [id, hz, measured])
		var seconds := float(buf.size()) / Synth.SR
		check(Analysis.rms_between(buf, 0.0, 0.3) > Analysis.rms_between(buf, seconds - 0.6, seconds - 0.3) * 3.0, "%s decays like a plucked string" % id)
		var centre := Analysis.centroid(buf)
		check(centre > hz and centre < 2600.0, "%s is warm, not shrill (centroid %.0f Hz)" % [id, centre])
	check(_buffer(&"lyre_0").size() > _buffer(&"lyre_11").size(), "low strings ring longer")


func test_weather_and_ambience_have_their_colour() -> void:
	for id: StringName in [&"thunder_1", &"thunder_2", &"thunder_3"]:
		var buf := _buffer(id)
		check(Analysis.band_fraction(buf, 0.0, 600.0) > 0.8, "%s is a low rumble (%.2f below 600 Hz)" % [id, Analysis.band_fraction(buf, 0.0, 600.0)])
		check(Analysis.rms_between(buf, 0.0, 1.5) > Analysis.rms_between(buf, 2.5, 4.0) * 1.5, "%s rolls away" % id)
	var storm := _mono(&"amb_storm")
	var river := _mono(&"amb_river")
	var drought := _mono(&"amb_drought")
	var city := _mono(&"amb_city")
	var menu := _mono(&"amb_menu")
	check(Analysis.band_fraction(storm, 800.0, 6000.0) > 0.3, "rain hisses (%.2f in 0.8-6 kHz)" % Analysis.band_fraction(storm, 800.0, 6000.0))
	check(Analysis.band_fraction(storm, 100.0, 700.0) > 0.2, "over low wind (%.2f in 100-700 Hz)" % Analysis.band_fraction(storm, 100.0, 700.0))
	check(Analysis.centroid(drought) < Analysis.centroid(storm), "the dry wind is duller than the rain")
	check(Analysis.band_fraction(drought, 200.0, 1000.0) > 0.6, "dry wind lives in the low mids")
	var buzz := Analysis.band_fraction(drought, 3800.0, 4800.0)
	check(buzz > 0.002 and buzz < 0.2, "with a faint cicada band around 4.3 kHz (%.4f)" % buzz)
	check(Analysis.band_fraction(river, 300.0, 3000.0) > 0.7, "water babbles in the mids (%.2f)" % Analysis.band_fraction(river, 300.0, 3000.0))
	var chirps := Analysis.band_fraction(river, 2900.0, 5000.0)
	check(chirps < 0.12, "the bird chirps and reeds stay very quiet (%.4f of the energy)" % chirps)
	check(Analysis.band_fraction(city, 150.0, 2200.0) > 0.9, "the crowd is a distant, band-limited murmur")
	check(Analysis.band_fraction(menu, 0.0, 400.0) > 0.8, "the menu bed is a low drone")
	check(Analysis.band_fraction(_mono(&"music_drone"), 0.0, 400.0) > 0.85, "the Act IV drone is low")
	var drone_tone := Analysis.dominant_frequency(_mono(&"music_drone"), 50.0, 200.0)
	check(absf(drone_tone - SoundTable.TONIC_HZ * 0.5) < 1.5, "and sits on the tonic an octave below the lyre (%.1f Hz)" % drone_tone)


func test_stingers_have_their_shape() -> void:
	var omen := _buffer(&"omen")
	check(Analysis.band_fraction(omen, 1000.0, 3000.0) > 0.9, "the omen is a high shimmer")
	check(Analysis.rms_between(omen, 0.0, 0.2) < Analysis.rms_between(omen, 0.8, 1.4) * 0.3, "that swells in rather than striking")
	var horn := _buffer(&"raid_horn")
	var horn_tone := Analysis.dominant_frequency(horn, 60.0, 400.0)
	check(horn_tone > 90.0 and horn_tone < 240.0, "the raid horn is low (%.0f Hz)" % horn_tone)
	check(Analysis.rms_between(horn, 0.0, 0.15) < Analysis.rms_between(horn, 0.8, 1.4) * 0.4, "and swells")
	check(Analysis.band_fraction(horn, 0.0, 1500.0) > 0.95, "without a harsh top")
	var deluge := _buffer(&"deluge_begin")
	check(Analysis.band_fraction(deluge, 0.0, 600.0) > 0.8, "the Deluge opens with low thunder and drone")
	check(deluge.size() > _buffer(&"act_banner").size(), "and is the longest stinger")
	# A decree starts with a low thud and rings on with strings.
	var decree := _buffer(&"decree_enact")
	check(Analysis.band_fraction(decree.slice(0, 4096), 0.0, 300.0) > 0.6, "the decree opens with a deep stroke")
	check(Analysis.rms_between(decree, 1.5, 2.5) > 0.0, "and rings on")
	# Stylus scratches are bright and brief, the lyre after them rings.
	var tech := _buffer(&"tech_inscribed")
	check(Analysis.centroid(tech.slice(0, 2048)) > 2000.0, "inscribing starts with a scratch")
	# Won is brighter than lost.
	check(Analysis.centroid(_buffer(&"battle_won")) > Analysis.centroid(_buffer(&"battle_lost")), "victory in battle is brighter than defeat")
	check(Analysis.centroid(_buffer(&"toast_good")) > Analysis.centroid(_buffer(&"toast_crisis")), "good news is brighter than a crisis")
	# Sluice: creak first, water after.
	var sluice := _buffer(&"sluice_toggle")
	check(Analysis.rms_between(sluice, 0.6, 1.0) > 0.0 and Analysis.rms_between(sluice, 0.05, 0.25) > 0.0, "the sluice creaks, then runs")


func test_music_mixdown_has_headroom() -> void:
	# Half a minute of each mode, mixed as the music player would play it (before the bus
	# volume): overlapping notes must not come near full scale.
	for mode in MusicScheduler.MODES:
		var scheduler := MusicScheduler.new(99)
		var seconds := 30.0
		var mix := Synth.silence(seconds)
		var t := 0.5
		var notes := 0
		while t < seconds:
			var phrase := scheduler.next_phrase(mode, false, 1)
			for event: Dictionary in phrase["events"]:
				var at := t + float(event["time"])
				var note := _buffer(event["id"])
				var room := mini(note.size(), mix.size() - int(at * Synth.SR))
				if room > 0:
					Synth.mix(mix, note.slice(0, room), at, float(event["gain"]))
					notes += 1
			t += float(phrase["length"]) + float(phrase["gap"]) * 0.25   # denser than the game
		var drone_gain := MusicScheduler.drone_level(mode)
		if drone_gain > 0.0:
			var drone := _mono(&"music_drone")
			for i in mix.size():
				mix[i] += drone[i % drone.size()] * drone_gain
		check(notes > 4, "%s: notes were played" % mode)
		var peak_db := Analysis.db(Analysis.peak(mix))
		check(peak_db < -3.0, "%s: the mix peaks at %.1f dBFS" % [mode, peak_db])
		check(not Analysis.has_invalid(mix), "%s: finite" % mode)
