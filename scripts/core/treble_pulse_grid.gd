extends RefCounted

const NewSongGrid = preload("res://scripts/core/new_song_grid.gd")


# Pre-warp the passband of a second-order Butterworth prototype and map
# its two conjugate pole pairs through the bilinear transform.
static func _bandpass(rate: float) -> PackedFloat64Array:
	var low := tan(PI * 4200.0 / rate)
	var high := tan(PI * minf(12000.0, 0.45 * rate) / rate)
	var width := high - low
	var center := low * high
	var a := width / sqrt(8.0)
	var discriminant := Vector2(-center, -2.0 * a * a)
	var root := Vector2(sqrt(0.5 * (discriminant.length() - center)), -sqrt(0.5 * (discriminant.length() + center)))
	var result := PackedFloat64Array([width * width])
	for pole: Vector2 in [Vector2(-a, a) - root, Vector2(-a, a) + root]:
		var denominator := (Vector2.RIGHT - pole).length_squared()
		result[0] /= denominator
		result.append(2.0 * (1.0 - pole.length_squared()) / denominator)
		result.append(-(Vector2.RIGHT + pole).length_squared() / denominator)
	return result


# Follow percussive attacks above the bass and melody when the broadband
# envelope has no reliable periodicity. Keep only millisecond energies.
static func measure(audio: AudioStream, report: Callable) -> Dictionary:
	var playback := audio.instantiate_playback()
	if playback == null:
		return {}
	var levels := PackedFloat32Array()
	# Preserve both sample boundaries for resolving the leading lobe of
	# a transient. Phase tracking below uses fractional windows instead.
	var nearest := PackedFloat32Array()
	var complete := PackedFloat32Array()
	var prev_complete := 0
	var prev_nearest := 0
	var carry_nearest := 0.0
	var carry_complete := 0.0
	var carry_shared := 0.0
	var s1 := Vector2.ZERO
	var s2 := Vector2.ZERO
	var s3 := Vector2.ZERO
	var s4 := Vector2.ZERO
	# Keep the filter and millisecond bins on the same clock on every
	# device. Otherwise a nearby peak can win when the mixer changes rate.
	const rate := 44100.0
	var playback_scale := AudioServer.get_mix_rate() / rate
	var filter := _bandpass(rate)
	var gain := filter[0]
	var feedback1 := filter[1]
	var feedback2 := filter[2]
	var feedback3 := filter[3]
	var feedback4 := filter[4]
	var to_source := NoteSounds.source_seconds_per_mix_second(audio, rate)
	var remaining := ceili(audio.get_length() * rate / to_source)
	var total := remaining
	var energy := 0.0
	var bin_frames := rate / 1000.0
	var bin_end := bin_frames
	var clock_frame := 0
	playback.start()
	while remaining > 0:
		if not report.call(80 + int(10.0 * (total - remaining) / total)):
			playback.stop()
			return {"error": "cancelled"}
		var frames := playback.mix_audio(playback_scale, mini(8192, remaining))
		if frames.is_empty():
			break
		for frame in frames:
			var input := frame * gain
			var low := input + s1
			s1 = 2.0 * input + feedback1 * low + s2
			s2 = input + feedback2 * low
			var band := low + s3
			s3 = -2.0 * low + feedback3 * band + s4
			s4 = low + feedback4 * band
			var power := band.length_squared()
			energy += power
			clock_frame += 1
			if clock_frame >= bin_end:
				# A millisecond at 44.1 kHz spans 44.1 samples. Share the
				# boundary sample so a rise cannot jump to an adjacent lobe
				# depending on which integer bucket received that sample.
				var carry := power * (clock_frame - bin_end)
				levels.append(sqrt(maxf(0.0, energy - carry) / (2.0 * bin_frames)))
				var last := floori(bin_end)
				var rounded := roundi(bin_end)
				if bin_end - last == 0.5:
					rounded = last + (last & 1)
				var next_complete := power if last < clock_frame else 0.0
				var next_nearest := power if rounded < clock_frame else 0.0
				var whole := energy - carry_shared
				complete.append(sqrt(maxf(0.0, whole + carry_complete - next_complete) / (2.0 * (last - prev_complete))))
				nearest.append(sqrt(maxf(0.0, whole + carry_nearest - next_nearest) / (2.0 * (rounded - prev_nearest))))
				prev_complete = last
				prev_nearest = rounded
				carry_complete = next_complete
				carry_nearest = next_nearest
				carry_shared = carry
				energy = carry
				bin_end = (levels.size() + 1) * bin_frames
		remaining -= frames.size()
	playback.stop()
	# The last decoded MP3 frame can end just short of the advertised duration.
	if remaining > ceili(0.025 * rate):
		return {}
	var rise := _rises(levels)
	var envelope := PackedFloat32Array()
	var block := 0.0
	for i in range(9, levels.size() - 1):
		block = maxf(block, rise[i])
		if i % 4 == 3:
			envelope.append(block)
			block = 0.0
	var peaks: Array[Vector2] = []
	var edges: Array[Vector2] = []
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
		for j in range(maxi(0, i - 12), mini(rise.size(), i + 13)):
			if rise[j] > value:
				dominant = false
				break
		if not dominant:
			continue
		var shift := 0.5 * (rise[i - 1] - rise[i + 1]) / (rise[i - 1] - 2.0 * value + rise[i + 1])
		var top := i + shift
		# If a transient has a flat top, its center is less sensitive to a
		# single sample's amplitude than the highest of two adjacent bins.
		var left := i
		var right := i
		while left > 0 and rise[left - 1] >= value * 0.98:
			left -= 1
		while right + 1 < rise.size() and rise[right + 1] >= value * 0.98:
			right += 1
		if right > left:
			top = 0.5 * (left + right)
		peaks.append(Vector2(top * 0.001 * to_source, value))
		# The free-running outro tracker needs separated drum attacks. A
		# second lobe within 25 ms can otherwise pull its next prediction.
		for j in range(maxi(0, i - 25), mini(rise.size(), i + 26)):
			if rise[j] > value:
				dominant = false
				break
		if not dominant:
			continue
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
		edges.append(Vector2(time * 0.001 * to_source, value))
	return {"peaks": peaks, "edges": edges, "envelope": envelope,
		"levels": nearest, "rise": _rises(nearest), "leading": _rises(complete), "scale": to_source}


static func _rises(levels: PackedFloat32Array) -> PackedFloat32Array:
	var rise := PackedFloat32Array()
	rise.resize(levels.size())
	for i in range(9, levels.size() - 1):
		rise[i] = (levels[i - 1] + levels[i] + levels[i + 1] - levels[i - 9] - levels[i - 8] - levels[i - 7]) / 3.0
	return rise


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


static func track(peaks: Array[Vector2], bpm: float, duration: float, current: Dictionary = {}, rises: Array[Vector2] = [], phase: float = 0.0, info: Dictionary = {}) -> Dictionary:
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
			if locked and not rises.is_empty():
				# On a sustained pulse measure the largest energy rise. A
				# quiet beat inside a phrase uses the same landmark as its neighbors.
				var rise := _match(rises, time, 0.003, 0.003)
				if rise.y > 0:
					time = rise.x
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
	var result := _fit_measured(points, period, inferred_origin, current, phase)
	if not result.is_empty():
		info.locked_until = locked_until
	return result


# A single circular phase can cancel out as a performance speeds up or slows
# down. Follow the phase locally, then take one measured rise per quarter.
static func track_drift(peaks: Array[Vector2], bpm: float, duration: float, report: Callable, current: Dictionary = {}, phase: float = 0.0) -> Dictionary:
	var accents: Array[Vector2] = []
	for peak in peaks:
		accents.append(Vector2(peak.x, peak.y * peak.y))
	var tracked := NewSongGrid.track(accents, bpm, duration, report)
	if tracked.is_empty() or tracked.has("error"):
		return tracked
	var period := 60.0 / bpm
	var points: Array[Vector2] = tracked.points
	var measured: Array[Vector2] = []
	for i in points.size():
		var phases := PackedFloat64Array()
		for j in range(maxi(0, i - 3), mini(points.size(), i + 4)):
			phases.append(points[j].y - j * period)
		phases.sort()
		var expected := i * period + phases[phases.size() >> 1]
		var radius := minf(0.024, 0.08 * period)
		var first := peaks.bsearch(Vector2(expected - radius, -INF))
		var last := peaks.bsearch(Vector2(expected + radius, -INF))
		var hit := Vector2.ZERO
		for j in range(first, last):
			if peaks[j].y > hit.y:
				hit = peaks[j]
		if hit.y > 0.0:
			measured.append(Vector2(i, hit.x))
	if measured.size() < 12 or measured.size() < points.size() * 0.60:
		return {}
	var inferred_origin := measured[0].x > 0
	if inferred_origin:
		measured.push_front(points[0])
	return _fit_measured(measured, period, inferred_origin, current, phase)


static func _fit_measured(points: Array[Vector2], period: float, inferred_origin: bool, current: Dictionary, phase: float) -> Dictionary:
	var timing := NewSongGrid.from_times(points, NewSongGrid.MAP_TOLERANCE)
	if timing.is_empty():
		return {}
	if current.is_empty():
		if inferred_origin:
			timing.first_beat_inferred = true
		return timing
	# Match the numbered pulse to the current chart, including a recurring
	# fractional phase (e.g. 3.5, 4.5, …) and any preceding authored bars.
	var origin := TouchChart.beat_to_seconds(current, phase)
	var first := roundi(TouchChart.seconds_to_beat(timing, origin))
	if absf(TouchChart.beat_to_seconds(timing, first) - origin) > period * 0.10:
		return {}
	var anchored: Array[Vector2] = [Vector2(0, current.offset_seconds)]
	for change in current.get("bpm_changes", []):
		if change.beat >= phase:
			break
		anchored.append(Vector2(change.beat, TouchChart.beat_to_seconds(current, change.beat)))
	if phase > 0.0:
		anchored.append(Vector2(phase, origin))
	var errors := PackedFloat64Array()
	for point in points:
		var beat := phase + point.x - first
		if beat < phase:
			continue
		if beat > phase:
			anchored.append(Vector2(beat, point.y))
		if point.x > 0.0 or not inferred_origin:
			errors.append(absf(TouchChart.beat_to_seconds(current, beat) - point.y))
	errors.sort()
	if errors.size() >= 8 and errors[ceili(0.99 * errors.size()) - 1] < 0.001:
		return {"error": "", "bpm": current.bpm, "bpm_changes": current.get("bpm_changes", []), "kept_timing": true}
	if anchored[-1].x <= phase:
		return {}
	return NewSongGrid.from_times(anchored, NewSongGrid.MAP_TOLERANCE)
