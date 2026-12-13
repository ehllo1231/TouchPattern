extends RefCounted

const NewSongGrid := preload("res://scripts/core/new_song_grid.gd")
const GradualTempo := preload("res://scripts/core/gradual_tempo.gd")
const BASS_RATE := 500.0


static func attacks(level: PackedFloat32Array, time_scale: float = 1.0, secondary: Array[Vector2] = [], precise: bool = false) -> Array[Vector2]:
	# A kick can have several rising lobes. Pick the strongest rise in a
	# short neighborhood before tracing its leading edge through the bass RMS.
	var flux := PackedFloat32Array()
	flux.resize(level.size())
	var lag := roundi(0.010 * BASS_RATE)
	var maximum := 0.0
	for i in range(lag, level.size()):
		flux[i] = maxf(0.0, level[i] - level[i - lag])
		maximum = maxf(maximum, flux[i])
	var minimum := maxf(0.000001, maximum * 0.025)
	var maxima: Array[int] = []
	for top in range(lag, level.size() - 1):
		var rise := flux[top]
		if rise >= minimum and rise > flux[top - 1] and rise >= flux[top + 1]:
			maxima.append(top)
	# Suppress only around a retained attack. A secondary lobe of a loud
	# kick must not suppress the following, quieter kick in turn.
	maxima.sort_custom(func(a: int, b: int) -> bool: return flux[a] > flux[b] if flux[a] != flux[b] else a < b)
	var blocked := PackedByteArray()
	blocked.resize(level.size())
	# In the second pass the quarter phase is known. Keep only one dominant
	# attack per 90 ms burst (still shorter than an eighth at 300 BPM).
	var radius := roundi(0.090 * BASS_RATE) - 1 if precise else roundi(0.080 * BASS_RATE)
	var retained: Array[int] = []
	for top in maxima:
		if blocked[top]:
			continue
		retained.append(top)
		for j in range(maxi(0, top - radius), mini(level.size(), top + radius + 1)):
			blocked[j] = 1
	retained.sort()
	var peaks: Array[Vector2] = []
	for peak in retained:
		var top := peak
		var rise := flux[top]
		# A quieter attack beside a louder drum is useful for placing an
		# individual beat, but should have little influence on beat phase.
		var weaker := false
		if precise:
			# Adjacent lobes within two rise windows can swap order with
			# resampler rounding. Resolve near-ties to the earlier attack.
			for j in range(maxi(lag, top - 2 * lag + 1), top):
				if flux[j] >= rise * 0.999 and flux[j] <= rise and flux[j] > flux[j - 1] and flux[j] >= flux[j + 1]:
					top = j
					break
		else:
			for j in range(maxi(0, top - radius), mini(level.size(), top + radius + 1)):
				if flux[j] > rise:
					weaker = true
					break
		var first := maxi(0, top - roundi(0.036 * BASS_RATE))
		var floor_level := level[first]
		for j in range(first + 1, top):
			floor_level = minf(floor_level, level[j])
		var threshold := lerpf(floor_level, level[top], 0.20)
		var start := top
		while start > first and level[start - 1] > threshold:
			start -= 1
		# RMS values describe the center of each hop. Interpolate the
		# leading edge instead of quantizing it to the first loud block.
		var crossing := float(start)
		if start > 0 and level[start] > level[start - 1]:
			var fraction := clampf(inverse_lerp(level[start - 1], level[start], threshold), 0.0, 1.0)
			# The rise is measured from two integrated energy windows.
			# Backdate their crossing by one hop to estimate the attack.
			crossing = start - 1.5 + fraction
		var attack := Vector2(maxf(0.0, crossing) * time_scale / BASS_RATE, rise * rise)
		if weaker:
			secondary.append(attack)
		else:
			peaks.append(attack)
	return peaks


# A late kick can survive the coarse phase tracker, while a strong intervening
# attack may be absent from it. Keep the original numbering and only move the
# individual pulses supported by local evidence. Rests stay interpolated.
static func refine(timing: Dictionary, level: PackedFloat32Array, time_scale: float, report: Callable) -> Dictionary:
	var peaks := attacks(level, time_scale, [], true)
	if peaks.size() < 12:
		return {}
	var duration := level.size() * time_scale / BASS_RATE
	var count := ceili(TouchChart.seconds_to_beat(timing, duration))
	if count < 4:
		return {}
	var quarters := PackedFloat64Array()
	var confirmed := 0
	for i in count + 1:
		if i % 32 == 0 and report.is_valid() and not report.call():
			return {"error": "cancelled"}
		var expected := TouchChart.beat_to_seconds(timing, i)
		var radius := minf(0.045, 0.12 * (expected - quarters[-1])) if i else 0.0
		var hit := _prominent(peaks, expected, radius)
		if is_finite(hit):
			confirmed += 1
		quarters.append(hit if is_finite(hit) else expected)
	if confirmed < 4:
		return {}

	var points: Array[Vector2] = []
	for i in count:
		if i % 32 == 0 and report.is_valid() and not report.call():
			return {"error": "cancelled"}
		points.append(Vector2(i, quarters[i]))
		var length := quarters[i + 1] - quarters[i]
		var middle := quarters[i] + 0.5 * length
		# A single offbeat outside the editor's tempo range must not
		# invalidate a usable map for the entire recording.
		var radius := minf(0.060, 0.15 * length)
		radius = minf(radius, 0.5 * length - 30.0 / TouchChart.MAX_BPM)
		radius = minf(radius, 30.0 / TouchChart.MIN_BPM - 0.5 * length)
		var hit := _prominent(peaks, middle, radius)
		if not is_finite(hit):
			continue
		if absf(hit - middle) > 0.025:
			# A syncopated bass note should not drag an otherwise steady
			# eighth off the beat. Check the surrounding symmetric pairs.
			var estimates := PackedFloat64Array()
			for k in range(1, mini(8, mini(i, count - i - 1)) + 1):
				estimates.append(0.5 * (quarters[i - k] + quarters[i + 1 + k]))
			if estimates.is_empty() or absf(hit - GradualTempo.median(estimates)) > 0.025:
				continue
		points.append(Vector2(i + 0.5, hit))
	points.append(Vector2(count, quarters[-1]))
	var result := NewSongGrid.from_times(points, NewSongGrid.MAP_TOLERANCE)
	if not result.is_empty() and timing.get("first_beat_inferred", false):
		result.first_beat_inferred = true
	return result


# Compare against nearby attacks so a quiet section and a loud one receive
# comparable treatment. The top 40% have enough contrast to adjust the grid.
static func _prominent(peaks: Array[Vector2], time: float, radius: float) -> float:
	if radius <= 0.0:
		return NAN
	var first := peaks.bsearch(Vector2(time - radius, -INF))
	var last := peaks.bsearch(Vector2(time + radius, -INF))
	var best := Vector2.ZERO
	for i in range(first, last):
		if peaks[i].y > best.y:
			best = peaks[i]
	if best.y <= 0.0:
		return NAN
	first = peaks.bsearch(Vector2(best.x - 2.5, -INF))
	last = peaks.bsearch(Vector2(best.x + 2.5, -INF))
	var quieter := 0
	for i in range(first, last):
		if peaks[i].y < best.y:
			quieter += 1
	return best.x if quieter >= 0.60 * (last - first) else NAN
