extends RefCounted

const NewSongGrid = preload("res://scripts/core/new_song_grid.gd")
const RATE := 48000.0

# Follow percussive attacks above the bass and melody when the broadband
# envelope has no reliable periodicity. Keep only millisecond energies.
static func measure(audio: AudioStream, report: Callable) -> Dictionary:
	var playback := audio.instantiate_playback()
	if playback == null:
		return {}
	var levels := PackedFloat32Array()
	var s1 := Vector2.ZERO
	var s2 := Vector2.ZERO
	var s3 := Vector2.ZERO
	var s4 := Vector2.ZERO
	var remaining := ceili(audio.get_length() * RATE)
	var total := remaining
	var energy := 0.0
	var count := 0
	playback.start()
	while remaining > 0:
		if not report.call(80 + int(10.0 * (total - remaining) / total)):
			playback.stop()
			return {"error": "cancelled"}
		var frames := playback.mix_audio(AudioServer.get_mix_rate() / RATE, mini(4800, remaining))
		if frames.is_empty():
			break
		for frame in frames:
			# Two Butterworth biquads, 4.2–12 kHz at 48 kHz.
			var input := frame * 0.14894852
			var low := input + s1
			s1 = 2.0 * input + 0.17834246 * low + s2
			s2 = input - 0.40906442 * low
			var band := low + s3
			s3 = -2.0 * low + 1.30681444 * band + s4
			s4 = low - 0.60560761 * band
			energy += band.length_squared()
			count += 1
			if count == 48:
				levels.append(sqrt(energy / 96.0))
				energy = 0.0
				count = 0
		remaining -= frames.size()
	playback.stop()
	if remaining > 0:
		return {}
	var rise := PackedFloat32Array()
	rise.resize(levels.size())
	var envelope := PackedFloat32Array()
	var block := 0.0
	for i in range(9, levels.size() - 1):
		var delta := levels[i - 1] + levels[i] + levels[i + 1] - levels[i - 9] - levels[i - 8] - levels[i - 7]
		rise[i] = maxf(0.0, delta / 3.0)
		block = maxf(block, rise[i])
		if i % 4 == 3:
			envelope.append(block)
			block = 0.0
	var peaks: Array[Vector2] = []
	var maximum := 0.0
	var energy_sum := PackedFloat64Array([0.0])
	for value in levels:
		energy_sum.append(energy_sum[-1] + value)
	var mean_level := energy_sum[-1] / maxi(1, levels.size())
	for value in rise:
		maximum = maxf(maximum, value)
	var floor_level := maxf(0.00001, maximum * 0.001)
	for i in range(10, rise.size() - 1):
		var value := rise[i]
		if value < floor_level or value <= rise[i - 1] or value < rise[i + 1]:
			continue
		var dominant := true
		for j in range(maxi(0, i - 25), mini(rise.size(), i + 26)):
			if rise[j] > value:
				dominant = false
				break
		if not dominant:
			continue
		var shift := 0.5 * (rise[i - 1] - rise[i + 1]) / (rise[i - 1] - 2.0 * value + rise[i + 1])
		var top := i + shift
		var first := maxi(0, i - 450)
		var local_level := (energy_sum[i] - energy_sum[first]) / (i - first)
		# Over a quiet floor, backtrack the leading edge through the three-ms
		# smoothing window. In a dense mix its maximum is more repeatable.
		var time := top
		if local_level < mean_level * 0.20:
			var edge := i
			while edge > i - 8 and rise[edge - 1] > value * 0.33:
				edge -= 1
			if rise[edge] > rise[edge - 1]:
				var crossing := inverse_lerp(rise[edge - 1], rise[edge], value * 0.33)
				time = maxf(top - 2.0, edge - 1 + clampf(crossing, 0.0, 1.0))
		peaks.append(Vector2(time * 0.001, value))
	return {"peaks": peaks, "envelope": envelope}


static func _match(peaks: Array[Vector2], time: float, radius: float, spread: float) -> Vector2:
	var first := peaks.bsearch(Vector2(time - radius, -INF))
	var last := peaks.bsearch(Vector2(time + radius, -INF))
	var best := Vector2.ZERO
	var score := 0.0
	for j in range(first, last):
		var peak := peaks[j]
		var weight := peak.y / (1.0 + ((peak.x - time) / spread) ** 2)
		if weight > score:
			best = peak
			score = weight
	return best


static func track(peaks: Array[Vector2], bpm: float, duration: float, current: Dictionary = {}) -> Dictionary:
	var period := 60.0 / bpm
	var strongest := 0.0
	var phasor := Vector2.ZERO
	var weight := 0.0
	for peak in peaks:
		strongest = maxf(strongest, peak.y)
		var power := peak.y * peak.y
		phasor += power * Vector2.from_angle(TAU * peak.x / period)
		weight += power
	if weight <= 0.0 or phasor.length() < 0.14 * weight:
		return {}
	var origin := fposmod(phasor.angle() / TAU, 1.0) * period
	var supported := PackedInt32Array()
	var locked_until := -1
	var count := 0
	for i in ceili(duration / period):
		var near := _match(peaks, origin + i * period, 0.012, 0.012)
		supported.append(int(near.y > 0.0))
		count += supported[i]
		if i >= 8:
			count -= supported[i - 8]
		if i >= 7 and count >= 6 and near.y > 0.0:
			locked_until = i
	if locked_until < 7 or supported.count(1) < 0.5 * supported.size():
		return {}
	var points: Array[Vector2] = [Vector2(0, origin)]
	var next := origin
	var spacing := period
	var beat := 0
	var inferred_origin := true
	while next <= duration:
		var locked := beat <= locked_until
		if locked:
			next = origin + beat * period
		var radius := minf(0.031, period * 0.10) if locked else minf(0.15, spacing * 0.28)
		var spread := radius * 2.0 if locked else spacing * 0.15
		var hit := _match(peaks, next, radius, spread)
		if locked and hit.y < 0.035 * strongest:
			hit = Vector2.ZERO
		if hit.y > 0.0:
			var time := float(hit.x)
			if not locked:
				var gap := beat - points[-1].x
				var interval := clampf((time - points[-1].y) / gap, spacing * 0.78, spacing * 1.32)
				spacing = clampf(lerpf(spacing, interval, 0.65), 60.0 / TouchChart.MAX_BPM, 60.0 / TouchChart.MIN_BPM)
			if beat == 0:
				inferred_origin = false
				points[0].y = time
			else:
				points.append(Vector2(beat, time))
			next = time + spacing
		else:
			next += spacing
		beat += 1
	if points.size() < 8:
		return {}
	if not current.is_empty():
		# Preserve the author's downbeat and numbering when re-analyzing.
		if absf(points[0].y - float(current.offset_seconds)) > period * 0.10:
			return {}
		var errors := PackedFloat64Array()
		for point in points:
			var observed := _match(peaks, point.y, 0.002, 0.002)
			if point.x > locked_until or observed.y >= strongest * 0.18:
				errors.append(absf(TouchChart.beat_to_seconds(current, point.x) - point.y))
		errors.sort()
		# Allow the 1 ms energy measurement a half-bin of uncertainty when
		# deciding whether to replace an author's existing map.
		if errors.size() >= 8 and errors[ceili(0.90 * errors.size()) - 1] <= 0.0015:
			return {"error": "", "bpm": current.bpm, "bpm_changes": current.bpm_changes, "kept_timing": true}
		points[0].y = current.offset_seconds
	var timing := NewSongGrid.from_times(points, 0.0004)
	if inferred_origin and not timing.is_empty():
		timing.first_beat_inferred = true
	return timing
