extends RefCounted
## Measurements on synthesised buffers, for the tests and the export report (nobody can
## listen in a headless run, so levels, edges, loop seams and spectra are checked by number).
## Buffers are mono unless a function takes `channels`; interleaved stereo is [l0, r0, ...].

const Synth := preload("res://scripts/audio/synth.gd")


static func db(linear: float) -> float:
	return Synth.linear_to_db(linear)


## True when any sample is NaN or infinite.
static func has_invalid(buf: PackedFloat32Array) -> bool:
	for i in buf.size():
		var v := buf[i]
		if is_nan(v) or is_inf(v):
			return true
	return false


static func peak(buf: PackedFloat32Array) -> float:
	return Synth.peak(buf)


static func rms(buf: PackedFloat32Array) -> float:
	return Synth.rms(buf)


static func loudness(buf: PackedFloat32Array) -> float:
	return Synth.loudness(buf)


## Mean sample value (DC offset).
static func dc(buf: PackedFloat32Array) -> float:
	var n := buf.size()
	if n == 0:
		return 0.0
	var sum := 0.0
	for i in n:
		sum += buf[i]
	return sum / n


## Largest absolute value among the first / last `frames` samples.
static func edge_level(buf: PackedFloat32Array, frames: int, at_end: bool) -> float:
	var n := buf.size()
	var m := mini(frames, n)
	var p := 0.0
	for i in m:
		var v := absf(buf[n - 1 - i] if at_end else buf[i])
		if v > p:
			p = v
	return p


## Largest jump between neighbouring samples of one channel.
static func max_step(buf: PackedFloat32Array, channels: int = 1, channel: int = 0) -> float:
	var frames := buf.size() / channels
	var p := 0.0
	for i in range(1, frames):
		var v := absf(buf[i * channels + channel] - buf[(i - 1) * channels + channel])
		if v > p:
			p = v
	return p


## Jump from the last frame back to the first one (what a looping player crosses).
static func seam_step(buf: PackedFloat32Array, channels: int = 1, channel: int = 0) -> float:
	var frames := buf.size() / channels
	if frames < 2:
		return 0.0
	return absf(buf[channel] - buf[(frames - 1) * channels + channel])


## Root-mean-square jump between neighbouring samples of one channel.
static func rms_step(buf: PackedFloat32Array, channels: int = 1, channel: int = 0) -> float:
	var frames := buf.size() / channels
	if frames < 2:
		return 0.0
	var sum := 0.0
	for i in range(1, frames):
		var v := buf[i * channels + channel] - buf[(i - 1) * channels + channel]
		sum += v * v
	return sqrt(sum / (frames - 1))


## One channel of an interleaved buffer.
static func channel_of(buf: PackedFloat32Array, channels: int, channel: int) -> PackedFloat32Array:
	var frames := buf.size() / channels
	var out := PackedFloat32Array()
	out.resize(frames)
	for i in frames:
		out[i] = buf[i * channels + channel]
	return out


## RMS of the slice [from, to) seconds.
static func rms_between(buf: PackedFloat32Array, from: float, to: float) -> float:
	var a := clampi(int(from * Synth.SR), 0, buf.size())
	var b := clampi(int(to * Synth.SR), a, buf.size())
	if b <= a:
		return 0.0
	var sum := 0.0
	for i in range(a, b):
		sum += buf[i] * buf[i]
	return sqrt(sum / (b - a))


## Seconds from the first to the last sample louder than `threshold_db` below the peak.
static func active_seconds(buf: PackedFloat32Array, threshold_db: float = -40.0) -> float:
	var p := peak(buf)
	if p <= 0.0:
		return 0.0
	var limit := p * Synth.db_to_linear(threshold_db)
	var first := -1
	var last := -1
	for i in buf.size():
		if absf(buf[i]) >= limit:
			if first < 0:
				first = i
			last = i
	return 0.0 if first < 0 else float(last - first + 1) / Synth.SR


# --- Spectrum ------------------------------------------------------------------------------

## In-place radix-2 FFT of `re` / `im` (size must be a power of two).
static func fft(re: PackedFloat64Array, im: PackedFloat64Array) -> void:
	var n := re.size()
	var j := 0
	for i in range(1, n):
		var bit := n >> 1
		while j & bit:
			j ^= bit
			bit >>= 1
		j ^= bit
		if i < j:
			var tr := re[i]
			re[i] = re[j]
			re[j] = tr
			var ti := im[i]
			im[i] = im[j]
			im[j] = ti
	var size := 2
	while size <= n:
		var half := size >> 1
		var step := -TAU / size
		var wr_step := cos(step)
		var wi_step := sin(step)
		var start := 0
		while start < n:
			var wr := 1.0
			var wi := 0.0
			for k in half:
				var a := start + k
				var b := a + half
				var xr := re[b] * wr - im[b] * wi
				var xi := re[b] * wi + im[b] * wr
				re[b] = re[a] - xr
				im[b] = im[a] - xi
				re[a] += xr
				im[a] += xi
				var next_wr := wr * wr_step - wi * wi_step
				wi = wr * wi_step + wi * wr_step
				wr = next_wr
			start += size
		size <<= 1


## Average power spectrum (size / 2 bins of SR / size Hz) over up to `max_frames`
## Hann-windowed frames spread evenly over the buffer.
static func power_spectrum(buf: PackedFloat32Array, size: int = 2048, max_frames: int = 6) -> PackedFloat64Array:
	var out := PackedFloat64Array()
	out.resize(size / 2)
	out.fill(0.0)
	var n := buf.size()
	var frames := clampi(int(ceil(float(n) / size)), 1, max_frames)
	var re := PackedFloat64Array()
	var im := PackedFloat64Array()
	re.resize(size)
	im.resize(size)
	for f in frames:
		var start := 0
		if frames > 1:
			start = int(float(f) * maxi(0, n - size) / (frames - 1))
		for i in size:
			var src := start + i
			var window := 0.5 - 0.5 * cos(TAU * i / (size - 1))
			re[i] = buf[src] * window if src < n else 0.0
			im[i] = 0.0
		fft(re, im)
		for k in size / 2:
			out[k] += re[k] * re[k] + im[k] * im[k]
	return out


## Share (0..1) of the energy between `low` and `high` Hz.
static func band_fraction(buf: PackedFloat32Array, low: float, high: float, size: int = 2048) -> float:
	var spectrum := power_spectrum(buf, size)
	var hz := float(Synth.SR) / size
	var total := 0.0
	var inside := 0.0
	for k in range(1, spectrum.size()):
		var f := k * hz
		total += spectrum[k]
		if f >= low and f < high:
			inside += spectrum[k]
	return 0.0 if total <= 0.0 else inside / total


## Energy-weighted mean frequency in Hz.
static func centroid(buf: PackedFloat32Array, size: int = 2048) -> float:
	var spectrum := power_spectrum(buf, size)
	var hz := float(Synth.SR) / size
	var total := 0.0
	var weighted := 0.0
	for k in range(1, spectrum.size()):
		total += spectrum[k]
		weighted += spectrum[k] * k * hz
	return 0.0 if total <= 0.0 else weighted / total


## Frequency of the strongest spectral peak between `low` and `high` Hz (parabolic
## interpolation between bins).
static func dominant_frequency(buf: PackedFloat32Array, low: float, high: float, size: int = 8192) -> float:
	var spectrum := power_spectrum(buf, size, 2)
	var hz := float(Synth.SR) / size
	var best := -1
	var best_value := 0.0
	for k in range(maxi(1, int(low / hz)), mini(spectrum.size() - 1, int(high / hz) + 1)):
		if spectrum[k] > best_value:
			best_value = spectrum[k]
			best = k
	if best < 1:
		return 0.0
	var a := log(maxf(spectrum[best - 1], 1e-30))
	var b := log(maxf(spectrum[best], 1e-30))
	var c := log(maxf(spectrum[best + 1], 1e-30))
	var denom := a - 2.0 * b + c
	var shift := 0.0 if absf(denom) < 1e-12 else 0.5 * (a - c) / denom
	return (best + clampf(shift, -0.5, 0.5)) * hz


## One-line summary used by the export report and the scene check.
static func describe(buf: PackedFloat32Array, channels: int = 1) -> Dictionary:
	var mono := buf if channels == 1 else channel_of(buf, channels, 0)
	return {
		"seconds": float(mono.size()) / Synth.SR,
		"peak_db": db(peak(buf)),
		"rms_db": db(rms(buf)),
		"loudness_db": db(loudness(mono)),
		"dc": dc(mono),
	}
