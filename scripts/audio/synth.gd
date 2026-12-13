extends RefCounted
## Procedural audio toolkit: small pure functions on mono `PackedFloat32Array` buffers
## (samples in -1..1 at `SR` Hz). Nothing here touches nodes, autoloads or the clock, and all
## randomness comes from the `RandomNumberGenerator` handed in, so a recipe renders the same
## buffer every time for the same seed.
##
## Conventions:
## - Every function returns the buffer it produced or modified; packed arrays are passed by
##   reference, so in-place helpers hand the same array back for chaining.
## - Times are seconds, frequencies Hz, levels linear unless a name ends in `_db`.
## - A GDScript loop costs roughly 0.05-0.1 microseconds per sample and pass, so a second of
##   sound is a few milliseconds of work. Long beds are still rendered off the main thread
##   (see scripts/autoload/audio_director.gd).

const SR := 22050

enum Filter { LOWPASS, HIGHPASS, BANDPASS, NOTCH }


# --- Basics --------------------------------------------------------------------------------

static func count(seconds: float) -> int:
	return maxi(1, int(round(seconds * SR)))


static func silence(seconds: float) -> PackedFloat32Array:
	var buf := PackedFloat32Array()
	buf.resize(count(seconds))
	buf.fill(0.0)
	return buf


static func db_to_linear(db: float) -> float:
	return pow(10.0, db / 20.0)


static func linear_to_db(linear: float) -> float:
	return 20.0 * log(maxf(linear, 1e-9)) / log(10.0)


# --- Oscillators ---------------------------------------------------------------------------

static func sine(seconds: float, freq: float, amp: float = 1.0, phase: float = 0.0) -> PackedFloat32Array:
	var n := count(seconds)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var inc := TAU * freq / SR
	var ph := phase
	for i in n:
		buf[i] = sin(ph) * amp
		ph += inc
	return buf


## Sine gliding from `f0` to `f1` along an exponential pitch curve. `shape` > 1 keeps the
## pitch near `f0` for longer, < 1 leaves it at once.
static func sweep(seconds: float, f0: float, f1: float, amp: float = 1.0, shape: float = 1.0) -> PackedFloat32Array:
	var n := count(seconds)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var ratio := f1 / f0
	var ph := 0.0
	var k := TAU / SR
	for i in n:
		buf[i] = sin(ph) * amp
		ph += k * f0 * pow(ratio, pow(float(i) / n, shape))
	return buf


## Sum of harmonic partials: `amps[h]` is the level of harmonic h + 1. Partials at or above
## 0.45 * SR are skipped. `vibrato_hz` / `vibrato_depth` (fraction of the frequency) add a
## slow pitch wobble that fades in over the first third of the note. `start_phase` is the
## phase of the fundamental at the first sample (harmonic h starts at h times that).
static func harmonics(seconds: float, freq: float, amps: PackedFloat32Array, vibrato_hz: float = 0.0, vibrato_depth: float = 0.0, start_phase: float = 0.0) -> PackedFloat32Array:
	var n := count(seconds)
	var buf := PackedFloat32Array()
	buf.resize(n)
	buf.fill(0.0)
	var phase := PackedFloat64Array()
	phase.resize(n)
	var ph := start_phase
	var inc := TAU * freq / SR
	var vib_inc := TAU * vibrato_hz / SR
	var fade_n := maxf(1.0, n / 3.0)
	for i in n:
		phase[i] = ph
		var wobble := 0.0
		if vibrato_depth > 0.0:
			wobble = sin(vib_inc * i) * vibrato_depth * minf(1.0, i / fade_n)
		ph += inc * (1.0 + wobble)
	for h in amps.size():
		var mult := float(h + 1)
		var amp := amps[h]
		if amp == 0.0 or freq * mult >= 0.45 * SR:
			continue
		for i in n:
			buf[i] += sin(phase[i] * mult) * amp
	return buf


## Band-limited-ish sawtooth (polyBLEP), -1..1. Used for creaks, reeds and voices. `drift`
## (optional) holds pitch multipliers at control points spread evenly over the note,
## cosine-interpolated, for a pitch that wanders.
static func saw(seconds: float, freq: float, amp: float = 1.0, drift: PackedFloat32Array = PackedFloat32Array()) -> PackedFloat32Array:
	var n := count(seconds)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var base := freq / SR
	var segments := drift.size() - 1
	var t := 0.0
	for i in n:
		var dt := base
		if segments > 0:
			var pos := float(i) * segments / n
			var k := mini(int(pos), segments - 1)
			var x0 := 0.5 - 0.5 * cos(PI * (pos - k))
			dt = base * (drift[k] + (drift[k + 1] - drift[k]) * x0)
		var v := 2.0 * t - 1.0
		if t < dt:
			var x := t / dt
			v -= x + x - x * x - 1.0
		elif t > 1.0 - dt:
			var x2 := (t - 1.0) / dt
			v -= x2 * x2 + x2 + x2 + 1.0
		buf[i] = v * amp
		t += dt
		if t >= 1.0:
			t -= 1.0
	return buf


# --- Noise ---------------------------------------------------------------------------------

static func white(seconds: float, rng: RandomNumberGenerator, amp: float = 1.0) -> PackedFloat32Array:
	var n := count(seconds)
	var buf := PackedFloat32Array()
	buf.resize(n)
	for i in n:
		buf[i] = (rng.randf() * 2.0 - 1.0) * amp
	return buf


## Pink (1/f) noise, Paul Kellet's economy filter. Peak stays within about +-1.
static func pink(seconds: float, rng: RandomNumberGenerator, amp: float = 1.0) -> PackedFloat32Array:
	var n := count(seconds)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var b0 := 0.0
	var b1 := 0.0
	var b2 := 0.0
	var g := amp * 0.2
	for i in n:
		var w := rng.randf() * 2.0 - 1.0
		b0 = 0.99765 * b0 + w * 0.0990460
		b1 = 0.96300 * b1 + w * 0.2965164
		b2 = 0.57000 * b2 + w * 1.0526913
		buf[i] = (b0 + b1 + b2 + w * 0.1848) * g
	return buf


## Brown (1/f^2) noise: leaky integrator of white noise, roughly +-1.
static func brown(seconds: float, rng: RandomNumberGenerator, amp: float = 1.0) -> PackedFloat32Array:
	var n := count(seconds)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var y := 0.0
	var g := amp * 1.5
	for i in n:
		y = 0.985 * y + (rng.randf() * 2.0 - 1.0) * 0.06
		buf[i] = y * g
	return buf


# --- Envelopes (in place) ------------------------------------------------------------------

## Linear attack / decay / release around a sustain level; the sustain fills what is left.
static func env_adsr(buf: PackedFloat32Array, attack: float, decay: float, sustain: float, release: float) -> PackedFloat32Array:
	var n := buf.size()
	var a := maxi(1, int(attack * SR))
	var d := maxi(1, int(decay * SR))
	var r := maxi(1, int(release * SR))
	var release_start := maxi(0, n - r)
	for i in n:
		var level := sustain
		if i < a:
			level = float(i) / a
		elif i < a + d:
			level = 1.0 + (sustain - 1.0) * float(i - a) / d
		if i >= release_start:
			level *= float(n - 1 - i) / r
		buf[i] *= level
	return buf


## Percussive envelope: short linear attack, then exp(-t / tau).
static func env_decay(buf: PackedFloat32Array, tau: float, attack: float = 0.002) -> PackedFloat32Array:
	var n := buf.size()
	var a := maxi(1, int(attack * SR))
	var k := exp(-1.0 / (maxf(tau, 0.0005) * SR))
	var level := 1.0
	for i in n:
		if i < a:
			buf[i] *= float(i) / a
		else:
			buf[i] *= level
			level *= k
	return buf


## Piecewise-linear envelope through (times[k], levels[k]); held flat outside the points.
static func env_points(buf: PackedFloat32Array, times: PackedFloat32Array, levels: PackedFloat32Array) -> PackedFloat32Array:
	var n := buf.size()
	var last := times.size() - 1
	var seg := 0
	for i in n:
		var t := float(i) / SR
		while seg < last and t >= times[seg + 1]:
			seg += 1
		var level := levels[seg]
		if seg < last and t > times[seg]:
			level = lerpf(levels[seg], levels[seg + 1], (t - times[seg]) / (times[seg + 1] - times[seg]))
		elif t < times[0]:
			level = levels[0]
		buf[i] *= level
	return buf


## Smooth swell: raised-cosine rise to `peak_at` (0..1 of the length), raised-cosine fall.
static func env_swell(buf: PackedFloat32Array, peak_at: float = 0.5) -> PackedFloat32Array:
	var n := buf.size()
	var p := clampf(peak_at, 0.01, 0.99) * n
	for i in n:
		var x := float(i) / p if i < p else float(n - 1 - i) / (n - p)
		buf[i] *= 0.5 - 0.5 * cos(PI * clampf(x, 0.0, 1.0))
	return buf


## Raised-cosine fades at both ends. Every one-shot goes through this last, so a sound
## always starts and ends at exactly zero.
static func fade(buf: PackedFloat32Array, in_seconds: float, out_seconds: float) -> PackedFloat32Array:
	var n := buf.size()
	var a := mini(n / 2, maxi(1, int(in_seconds * SR)))
	var r := mini(n / 2, maxi(1, int(out_seconds * SR)))
	for i in a:
		buf[i] *= 0.5 - 0.5 * cos(PI * float(i) / a)
	for i in r:
		buf[n - 1 - i] *= 0.5 - 0.5 * cos(PI * float(i) / r)
	return buf


## Multiplies by a slow random gain curve (gusts, swells): `rate_hz` control points per
## second between `low` and `high`, cosine-interpolated. The gain never goes below zero, so
## a negative `low` gives stretches of silence.
static func env_gusts(buf: PackedFloat32Array, rng: RandomNumberGenerator, rate_hz: float, low: float, high: float) -> PackedFloat32Array:
	var n := buf.size()
	var step := maxi(1, int(SR / maxf(rate_hz, 0.01)))
	var from := rng.randf_range(low, high)
	var to := rng.randf_range(low, high)
	var pos := 0
	for i in n:
		if pos >= step:
			pos = 0
			from = to
			to = rng.randf_range(low, high)
		var x := 0.5 - 0.5 * cos(PI * float(pos) / step)
		buf[i] *= maxf(0.0, from + (to - from) * x)
		pos += 1
	return buf


# --- Filters (in place) --------------------------------------------------------------------

## One-pole low-pass (6 dB / octave), applied `poles` times.
static func lowpass(buf: PackedFloat32Array, cutoff: float, poles: int = 1) -> PackedFloat32Array:
	var a := 1.0 - exp(-TAU * minf(cutoff, 0.49 * SR) / SR)
	var n := buf.size()
	for p in poles:
		var y := 0.0
		for i in n:
			y += a * (buf[i] - y)
			buf[i] = y
	return buf


## One-pole high-pass (6 dB / octave), applied `poles` times.
static func highpass(buf: PackedFloat32Array, cutoff: float, poles: int = 1) -> PackedFloat32Array:
	var a := 1.0 - exp(-TAU * minf(cutoff, 0.49 * SR) / SR)
	var n := buf.size()
	for p in poles:
		var y := 0.0
		for i in n:
			var x := buf[i]
			y += a * (x - y)
			buf[i] = x - y
	return buf


## RBJ biquad. BANDPASS has 0 dB peak gain, so a narrow band of noise comes out quiet:
## normalise afterwards.
static func biquad(buf: PackedFloat32Array, kind: Filter, freq: float, q: float = 0.707) -> PackedFloat32Array:
	var w0 := TAU * clampf(freq, 10.0, 0.49 * SR) / SR
	var cs := cos(w0)
	var alpha := sin(w0) / (2.0 * maxf(q, 0.05))
	var b0 := 0.0
	var b1 := 0.0
	var b2 := 0.0
	match kind:
		Filter.LOWPASS:
			b0 = (1.0 - cs) * 0.5
			b1 = 1.0 - cs
			b2 = b0
		Filter.HIGHPASS:
			b0 = (1.0 + cs) * 0.5
			b1 = -(1.0 + cs)
			b2 = b0
		Filter.BANDPASS:
			b0 = alpha
			b1 = 0.0
			b2 = -alpha
		Filter.NOTCH:
			b0 = 1.0
			b1 = -2.0 * cs
			b2 = 1.0
	var a0 := 1.0 + alpha
	var a1 := -2.0 * cs / a0
	var a2 := (1.0 - alpha) / a0
	b0 /= a0
	b1 /= a0
	b2 /= a0
	var x1 := 0.0
	var x2 := 0.0
	var y1 := 0.0
	var y2 := 0.0
	for i in buf.size():
		var x := buf[i]
		var y := b0 * x + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2
		x2 = x1
		x1 = x
		y2 = y1
		y1 = y
		buf[i] = y
	return buf


## State-variable band-pass whose centre follows `freqs` (control points spread evenly over
## the buffer, linearly interpolated). For wind, swishes and sweeps; keep centres below
## SR / 6.
static func bandpass_sweep(buf: PackedFloat32Array, freqs: PackedFloat32Array, q: float = 2.0) -> PackedFloat32Array:
	var n := buf.size()
	var segments := maxi(1, freqs.size() - 1)
	var damp := 1.0 / maxf(q, 0.3)
	var low := 0.0
	var band := 0.0
	var limit := SR / 6.0
	for i in n:
		var pos := float(i) * segments / n
		var k := mini(int(pos), segments - 1)
		var fc := freqs[k] if freqs.size() == 1 else lerpf(freqs[k], freqs[k + 1], pos - k)
		var f := 2.0 * sin(PI * minf(fc, limit) / SR)
		low += f * band
		var high := buf[i] - low - damp * band
		band += f * high
		buf[i] = band * damp
	return buf


## Evenly spaced control points wandering between `low` and `high` (for bandpass_sweep).
static func wander(points: int, low: float, high: float, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(maxi(2, points))
	for i in out.size():
		out[i] = rng.randf_range(low, high)
	return out


# --- Instruments ---------------------------------------------------------------------------

## Plucked string (Karplus-Strong with a tuning all-pass): a burst of noise circulating in a
## delay line that loses its high harmonics first. `brightness` 0..1 sets how hard the string
## is plucked, `sustain` is the time the note takes to fall by 60 dB, `pick` (0..0.5) the
## plucking point, which thins out some harmonics like a finger near the bridge.
static func pluck(freq: float, seconds: float, rng: RandomNumberGenerator, brightness: float = 0.5, sustain: float = 2.5, pick: float = 0.18) -> PackedFloat32Array:
	var n := count(seconds)
	var out := PackedFloat32Array()
	out.resize(n)
	var blend := 0.5                       # loop low-pass: y = (1 - blend) * x + blend * x[-1]
	var period := SR / freq
	var length := int(floor(period - blend - 0.1))
	length = maxi(length, 2)
	var frac := period - blend - length    # 0.1 .. 1.1 samples left to the all-pass
	var c := (1.0 - frac) / (1.0 + frac)
	var loop_gain := pow(10.0, -3.0 / (freq * maxf(sustain, 0.05)))

	# Excitation: low-passed noise, comb-filtered at the plucking point, zero mean.
	var line := PackedFloat32Array()
	line.resize(length)
	var lp := 0.0
	var a := clampf(0.12 + 0.88 * brightness, 0.05, 1.0)
	var mean := 0.0
	for i in length:
		lp += a * ((rng.randf() * 2.0 - 1.0) - lp)
		line[i] = lp
		mean += lp
	mean /= length
	var offset := clampi(int(length * pick), 1, length - 1)
	var excite := PackedFloat32Array()
	excite.resize(length)
	for i in length:
		excite[i] = (line[i] - mean) - 0.7 * (line[(i + length - offset) % length] - mean)
	line = excite

	var idx := 0
	var prev := 0.0
	var ap_x := 0.0
	var ap_y := 0.0
	for i in n:
		var y := line[idx]
		out[i] = y
		var filtered := (1.0 - blend) * y + blend * prev
		prev = y
		var tuned := c * filtered + ap_x - c * ap_y
		ap_x = filtered
		ap_y = tuned
		line[idx] = tuned * loop_gain
		idx += 1
		if idx >= length:
			idx = 0
	return out


## Frame drum / tom: a sine whose pitch falls from `f_hit` to `f_rest` (time constant
## `drop`), a quieter second membrane mode, and a low-passed noise burst for the stroke.
static func drum(seconds: float, f_hit: float, f_rest: float, drop: float, tone_tau: float, noise_level: float, noise_cutoff: float, noise_tau: float, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var n := count(seconds)
	var out := PackedFloat32Array()
	out.resize(n)
	var ph := 0.0
	var ph2 := 0.0
	var k := TAU / SR
	var drop_k := exp(-1.0 / (maxf(drop, 0.001) * SR))
	var tone_k := exp(-1.0 / (maxf(tone_tau, 0.001) * SR))
	var mode_k := exp(-1.0 / (maxf(tone_tau * 0.45, 0.001) * SR))
	var noise_k := exp(-1.0 / (maxf(noise_tau, 0.001) * SR))
	var lp_a := 1.0 - exp(-TAU * minf(noise_cutoff, 0.49 * SR) / SR)
	var bend := 1.0
	var tone := 1.0
	var mode := 0.5
	var noise := noise_level
	var lp := 0.0
	var attack := maxi(1, int(0.0015 * SR))
	for i in n:
		var f := f_rest + (f_hit - f_rest) * bend
		lp += lp_a * ((rng.randf() * 2.0 - 1.0) - lp)
		var v := sin(ph) * tone + sin(ph2) * mode + lp * noise
		if i < attack:
			v *= float(i) / attack
		out[i] = v
		ph += k * f
		ph2 += k * f * 1.593
		bend *= drop_k
		tone *= tone_k
		mode *= mode_k
		noise *= noise_k
	return out


## A run of short random grains of low-passed noise (rubble, droplets, scratches).
## `density` grains per second, each `grain` seconds long with a random level.
static func grains(seconds: float, rng: RandomNumberGenerator, density: float, grain: float, cutoff: float) -> PackedFloat32Array:
	var out := silence(seconds)
	var n := out.size()
	var total := int(seconds * density)
	var a := 1.0 - exp(-TAU * minf(cutoff, 0.49 * SR) / SR)
	for g in total:
		var start := rng.randi_range(0, maxi(0, n - 2))
		var size := maxi(8, int(grain * SR * rng.randf_range(0.5, 1.5)))
		var level := rng.randf_range(0.25, 1.0)
		var k := exp(-5.0 / size)
		var lp := 0.0
		var env := level
		for j in size:
			var i := start + j
			if i >= n:
				break
			lp += a * ((rng.randf() * 2.0 - 1.0) - lp)
			out[i] += lp * env * minf(1.0, j / 6.0)
			env *= k
	return out


## Water as a crowd of small air bubbles: each one a short sine that rises a little in pitch
## and dies away faster the higher it is (Minnaert resonance; damping after van den Doel).
## `density` bubbles per second with resonances between `f_low` and `f_high`, at mixed
## levels with none much louder than the rest.
static func bubbles(seconds: float, rng: RandomNumberGenerator, density: float, f_low: float, f_high: float) -> PackedFloat32Array:
	var out := silence(seconds)
	var n := out.size()
	var total := int(seconds * density)
	var span := log(f_high / f_low)
	for b in total:
		var start := rng.randi_range(0, maxi(0, n - 2))
		var f0 := f_low * exp(span * rng.randf())
		var damping := 0.0433 * f0 + 0.001386 * pow(f0, 1.5)
		var size := mini(int(6.0 / damping * SR), n - start)
		var level := 0.1 + 0.6 * pow(rng.randf(), 1.5)
		var rise := rng.randf_range(0.0, 0.12) * damping
		var decay := exp(-damping / SR)
		var k := TAU * f0 / SR
		var env := level
		var ph := 0.0
		for j in size:
			out[start + j] += sin(ph) * env * minf(1.0, j / 8.0)
			ph += k * (1.0 + rise * j / SR)
			env *= decay
	return out


# --- Mixing and space ----------------------------------------------------------------------

static func gain(buf: PackedFloat32Array, amount: float) -> PackedFloat32Array:
	for i in buf.size():
		buf[i] *= amount
	return buf


## Adds `src` into `dst` starting `at` seconds in, growing `dst` when needed.
static func mix(dst: PackedFloat32Array, src: PackedFloat32Array, at: float = 0.0, amount: float = 1.0) -> PackedFloat32Array:
	var start := maxi(0, int(round(at * SR)))
	var need := start + src.size()
	if need > dst.size():
		var old := dst.size()
		dst.resize(need)
		for i in range(old, need):
			dst[i] = 0.0
	for i in src.size():
		dst[start + i] += src[i] * amount
	return dst


## Feedback delay with a low-pass in the loop. The buffer grows by `tail` seconds.
static func echo(buf: PackedFloat32Array, time: float, feedback: float, wet: float, damp_cutoff: float = 3000.0, tail: float = 1.0) -> PackedFloat32Array:
	var dry_n := buf.size()
	var n := dry_n + count(tail)
	buf.resize(n)
	for i in range(dry_n, n):
		buf[i] = 0.0
	var size := maxi(1, int(time * SR))
	var line := PackedFloat32Array()
	line.resize(size)
	line.fill(0.0)
	var a := 1.0 - exp(-TAU * damp_cutoff / SR)
	var lp := 0.0
	var idx := 0
	var fb := clampf(feedback, 0.0, 0.9)
	for i in n:
		var x := buf[i]
		var delayed := line[idx]
		lp += a * (delayed - lp)
		line[idx] = x + lp * fb
		buf[i] = x + delayed * wet
		idx += 1
		if idx >= size:
			idx = 0
	return buf


## Small Schroeder reverb (four damped combs, two all-passes). `wet` is the level of the
## reverberated signal added to the dry one, `size` scales the room (0.6..1.4), and the
## buffer grows by `tail` seconds so the decay is not cut off.
static func reverb(buf: PackedFloat32Array, wet: float = 0.25, size: float = 1.0, damp: float = 0.35, tail: float = 1.2) -> PackedFloat32Array:
	var dry_n := buf.size()
	var n := dry_n + count(tail)
	buf.resize(n)
	for i in range(dry_n, n):
		buf[i] = 0.0
	var l0 := maxi(8, int(557 * size))
	var l1 := maxi(8, int(617 * size))
	var l2 := maxi(8, int(683 * size))
	var l3 := maxi(8, int(743 * size))
	var c0 := PackedFloat32Array()
	var c1 := PackedFloat32Array()
	var c2 := PackedFloat32Array()
	var c3 := PackedFloat32Array()
	c0.resize(l0)
	c0.fill(0.0)
	c1.resize(l1)
	c1.fill(0.0)
	c2.resize(l2)
	c2.fill(0.0)
	c3.resize(l3)
	c3.fill(0.0)
	var a0 := PackedFloat32Array()
	var a1 := PackedFloat32Array()
	var al0 := 113
	var al1 := 37
	a0.resize(al0)
	a0.fill(0.0)
	a1.resize(al1)
	a1.fill(0.0)
	var i0 := 0
	var i1 := 0
	var i2 := 0
	var i3 := 0
	var j0 := 0
	var j1 := 0
	var f0 := 0.0
	var f1 := 0.0
	var f2 := 0.0
	var f3 := 0.0
	# Comb feedback for a decay of about `tail` seconds to -60 dB on the longest comb.
	var fb := clampf(pow(10.0, -3.0 * (l3 / float(SR)) / maxf(tail, 0.1)), 0.3, 0.93)
	var d := clampf(damp, 0.0, 0.9)
	for i in n:
		var x := buf[i]
		var y0 := c0[i0]
		f0 = y0 * (1.0 - d) + f0 * d
		c0[i0] = x + f0 * fb
		var y1 := c1[i1]
		f1 = y1 * (1.0 - d) + f1 * d
		c1[i1] = x + f1 * fb
		var y2 := c2[i2]
		f2 = y2 * (1.0 - d) + f2 * d
		c2[i2] = x + f2 * fb
		var y3 := c3[i3]
		f3 = y3 * (1.0 - d) + f3 * d
		c3[i3] = x + f3 * fb
		var s := (y0 + y1 + y2 + y3) * 0.25
		var b0 := a0[j0]
		var o0 := b0 - 0.5 * s
		a0[j0] = s + 0.5 * o0
		var b1 := a1[j1]
		var o1 := b1 - 0.5 * o0
		a1[j1] = o0 + 0.5 * o1
		buf[i] = x + o1 * wet
		i0 += 1
		if i0 >= l0:
			i0 = 0
		i1 += 1
		if i1 >= l1:
			i1 = 0
		i2 += 1
		if i2 >= l2:
			i2 = 0
		i3 += 1
		if i3 >= l3:
			i3 = 0
		j0 += 1
		if j0 >= al0:
			j0 = 0
		j1 += 1
		if j1 >= al1:
			j1 = 0
	return buf


# --- Dynamics and levels -------------------------------------------------------------------

## tanh soft clipper: transparent for small signals, rounds off anything near full scale.
static func soft_clip(buf: PackedFloat32Array, drive: float = 1.0) -> PackedFloat32Array:
	var norm := 1.0 / tanh(drive)
	for i in buf.size():
		buf[i] = tanh(buf[i] * drive) * norm
	return buf


static func remove_dc(buf: PackedFloat32Array) -> PackedFloat32Array:
	var n := buf.size()
	if n == 0:
		return buf
	var sum := 0.0
	for i in n:
		sum += buf[i]
	var mean := sum / n
	for i in n:
		buf[i] -= mean
	return buf


static func peak(buf: PackedFloat32Array) -> float:
	var p := 0.0
	for i in buf.size():
		var v := absf(buf[i])
		if v > p:
			p = v
	return p


static func rms(buf: PackedFloat32Array) -> float:
	var n := buf.size()
	if n == 0:
		return 0.0
	var sum := 0.0
	for i in n:
		sum += buf[i] * buf[i]
	return sqrt(sum / n)


## Loudest RMS of any `window`-second stretch (hop = a quarter window): a loudness measure
## that treats a short tap and a long swell fairly.
static func loudness(buf: PackedFloat32Array, window: float = 0.05) -> float:
	var n := buf.size()
	var w := mini(n, maxi(16, int(window * SR)))
	if w <= 0:
		return 0.0
	var hop := maxi(1, w / 4)
	# Energy per hop, then a sliding sum of four hops.
	var hops := PackedFloat32Array()
	var pos := 0
	while pos < n:
		var e := 0.0
		for i in range(pos, mini(n, pos + hop)):
			e += buf[i] * buf[i]
		hops.append(e)
		pos += hop
	var best := 0.0
	for h in hops.size():
		var e2 := 0.0
		for j in range(h, mini(hops.size(), h + 4)):
			e2 += hops[j]
		if e2 > best:
			best = e2
	return sqrt(best / w)


static func normalize_peak(buf: PackedFloat32Array, peak_db: float) -> PackedFloat32Array:
	var p := peak(buf)
	if p > 1e-9:
		gain(buf, db_to_linear(peak_db) / p)
	return buf


## Scales the buffer so its `loudness()` (or, with `window` <= 0, its overall RMS) sits at
## `level_db`, but never lets the peak rise above `ceiling_db`.
static func normalize_level(buf: PackedFloat32Array, level_db: float, ceiling_db: float = -6.0, window: float = 0.05) -> PackedFloat32Array:
	var level := rms(buf) if window <= 0.0 else loudness(buf, window)
	var p := peak(buf)
	if level < 1e-9 or p < 1e-9:
		return buf
	var g := minf(db_to_linear(level_db) / level, db_to_linear(ceiling_db) / p)
	return gain(buf, g)


# --- Loops and streams ---------------------------------------------------------------------

## Turns `loop_seconds + xfade_seconds` of material into a seamless loop of `loop_seconds`:
## the tail is cross-faded (equal power, for noise-like material) into the head, so the
## last sample of the loop is followed by the sample that originally came after it.
static func make_loop(buf: PackedFloat32Array, loop_seconds: float, xfade_seconds: float) -> PackedFloat32Array:
	var n := count(loop_seconds)
	var x := mini(count(xfade_seconds), buf.size() - n)
	var out := buf.slice(0, n)
	for i in maxi(0, x):
		var t := (float(i) + 0.5) / x
		out[i] = buf[i] * sin(t * PI * 0.5) + buf[n + i] * cos(t * PI * 0.5)
	return out


## Interleaved stereo from a mono loop: each channel is the loop plus a copy of itself
## shifted by a different third of its length, which decorrelates left and right without
## breaking the loop point. Output is [l0, r0, l1, r1, ...].
static func widen_loop(buf: PackedFloat32Array, width: float = 0.5) -> PackedFloat32Array:
	var n := buf.size()
	var out := PackedFloat32Array()
	out.resize(n * 2)
	var s1 := n / 3
	var s2 := (n * 2) / 3
	var mid := sqrt(1.0 - width * width * 0.5)
	for i in n:
		var c := buf[i] * mid
		out[i * 2] = c + buf[(i + s1) % n] * width
		out[i * 2 + 1] = c + buf[(i + s2) % n] * width
	return out


## Mono buffer duplicated to both channels (interleaved).
static func to_dual_mono(buf: PackedFloat32Array) -> PackedFloat32Array:
	var n := buf.size()
	var out := PackedFloat32Array()
	out.resize(n * 2)
	for i in n:
		out[i * 2] = buf[i]
		out[i * 2 + 1] = buf[i]
	return out


## 16-bit little-endian PCM bytes; values outside -1..1 are clamped.
static func to_pcm16(buf: PackedFloat32Array) -> PackedByteArray:
	var n := buf.size()
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	for i in n:
		bytes.encode_s16(i * 2, int(round(clampf(buf[i], -1.0, 1.0) * 32767.0)))
	return bytes


## `buf` is mono, or interleaved stereo when `stereo` is true. A looping stream loops over
## its whole length.
static func to_stream(buf: PackedFloat32Array, stereo: bool = false, loop: bool = false) -> AudioStreamWAV:
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = SR
	stream.stereo = stereo
	stream.data = to_pcm16(buf)
	if loop:
		stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
		stream.loop_begin = 0
		stream.loop_end = buf.size() / (2 if stereo else 1)
	return stream
