extends RefCounted

# Compare whole timelines against the same attacks, not each tracker's own
# inliers. Bass usually accents quarters. Hats often accent both halves.
const Grid := preload("res://scripts/core/new_song_grid.gd")


static func pulse_times(timing: Dictionary, duration: float, phase: float = 0.0, step: float = 0.5) -> PackedFloat64Array:
	var times := PackedFloat64Array()
	var last := ceili((TouchChart.seconds_to_beat(timing, duration) - phase) / step)
	var tempo := float(timing.bpm)
	var start := float(timing.offset_seconds)
	var beat := 0.0
	var changes: Array = timing.get("bpm_changes", [])
	var index := 0
	for i in range(last + 1):
		var at := phase + i * step
		while index < changes.size() and changes[index].beat <= at:
			start += (changes[index].beat - beat) * 60.0 / tempo
			beat = changes[index].beat
			tempo = changes[index].bpm
			index += 1
		times.append(start + (at - beat) * 60.0 / tempo)
	return times


static func score(timing: Dictionary, duration: float, bass: Array[Vector2], broad: Array[Vector2], high: Array[Vector2], phase: float = 0.0) -> float:
	if not timing.has("offset_seconds") or not timing.has("bpm"):
		return -INF
	var times := pulse_times(timing, duration, phase)
	if times.size() < 9:
		return -INF
	var low := _support(times, bass, 0.9)
	var mix := _support(times, broad, 0.5)
	var treble := _support(times, high, 0.1, true)
	# Penalise irregular beats only when two fits have similar support.
	var roughness := 0.0
	for i in range(4, times.size(), 2):
		roughness += minf(1.0, absf(times[i] + times[i - 4] - 2 * times[i - 2]) / 0.040)
	return low + 0.5 * mix + treble - 0.04 * roughness / times.size()


# Within a single onset cluster the median with the most precise matches
# is authoritative. Distinct clusters must compete across instruments.
static func choose_shift(candidates: Array[Dictionary], timing: Dictionary, phase: float, duration: float, bass: Array[Vector2], broad: Array[Vector2], high: Array[Vector2]) -> Dictionary:
	candidates.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.votes > b.votes)
	var tried := PackedFloat64Array()
	var best := {}
	var merit := -INF
	for candidate in candidates:
		var distinct := true
		for shift in tried:
			if absf(candidate.delta - shift) < 0.008:
				distinct = false
		if not distinct:
			continue
		tried.append(candidate.delta)
		var shifted := timing.duplicate()
		shifted.offset_seconds += candidate.delta
		var strength := score(shifted, duration, bass, broad, high, phase)
		if best.is_empty() or strength > merit:
			merit = strength
			best = candidate
	return best


static func _support(times: PackedFloat64Array, peaks: Array[Vector2], quarters: float, square: bool = false) -> float:
	var total := 0.0
	var fit := 0.0
	var i := 0
	for peak in peaks:
		var power := peak.y * peak.y if square else peak.y
		total += power
		while i + 2 < times.size() and times[i + 2] <= peak.x:
			i += 2
		var gap := absf(peak.x - times[i])
		if i + 2 < times.size():
			gap = minf(gap, times[i + 2] - peak.x)
		var half := gap
		if i + 1 < times.size():
			half = minf(gap, absf(peak.x - times[i + 1]))
		fit += power * (quarters / (1.0 + (gap / 0.014) ** 2) + (1.0 - quarters) / (1.0 + (half / 0.014) ** 2))
	return fit / total if total > 0 else 0.0


# A quarter-frequency phasor can cancel or invert if a louder hat enters
# on the offbeat. Fit both subdivisions together before assigning beat zero.
static func regular(peaks: Array[Vector2], bpm: float, duration: float) -> Dictionary:
	var period := 30.0 / bpm
	var maximum := 0.0
	for p in peaks:
		maximum = maxf(maximum, p.y)
	var vector := Vector2.ZERO
	var mass := 0.0
	for p in peaks:
		if p.y >= 0.08 * maximum:
			vector += p.y * p.y * Vector2.from_angle(TAU * p.x / period)
			mass += p.y * p.y
	if mass <= 0.0 or vector.length() < 0.5 * mass:
		return {}
	var phase := fposmod(vector.angle() / TAU, 1.0) * period
	var total := 0.0
	var sx := 0.0
	var sy := 0.0
	var sxx := 0.0
	var sxy := 0.0
	var first := INF
	var slots := {}
	for p in peaks:
		var x := roundf((p.x - phase) / period)
		var delta := p.x - phase - x * period
		if p.y < 0.025 * maximum or absf(delta) > minf(0.024, 0.16 * period):
			continue
		slots[x] = true
		first = minf(first, x)
		var w := p.y * p.y
		total += w
		sx += w * x
		sy += w * delta
		sxx += w * x * x
		sxy += w * x * delta
	if slots.size() < maxf(16, 0.65 * duration / period) or sxx * total <= sx * sx:
		return {}
	var slope := (sxy * total - sx * sy) / (sxx * total - sx * sx)
	if period + slope < 30.0 / TouchChart.MAX_BPM or period + slope > 30.0 / TouchChart.MIN_BPM:
		return {}
	var offset := phase + (sy - slope * sx) / total + first * (period + slope)
	return {"error": "", "bpm": 30.0 / (period + slope), "offset_seconds": maxf(0, offset), "bpm_changes": []}


# Find distinct rising lobes before sampling the predicted eighths. This
# separates note numbering from the sub-millisecond position measurement.
static func _landmarks(rise: PackedFloat32Array, scale: float) -> Array[Vector2]:
	var candidates: Array[int] = []
	var strongest := 0.0
	for i in range(10, rise.size() - 1):
		if rise[i] > 0 and rise[i] > rise[i - 1] and rise[i] >= rise[i + 1]:
			strongest = maxf(strongest, rise[i])
			candidates.append(i)
	var floor_level := maxf(0.00001, strongest * 0.002)
	candidates.sort_custom(func(a: int, b: int) -> bool: return rise[a] > rise[b])
	var blocked := PackedByteArray()
	blocked.resize(rise.size())
	var points: Array[Vector2] = []
	for i in candidates:
		if rise[i] < floor_level:
			break
		if blocked[i]:
			continue
		for j in range(maxi(0, i - 11), mini(rise.size(), i + 12)):
			blocked[j] = 1
		var shift := 0.5 * (rise[i - 1] - rise[i + 1]) / (rise[i - 1] - 2.0 * rise[i] + rise[i + 1])
		points.append(Vector2((i + shift) * scale, rise[i]))
	points.sort()
	return points


static func _peak(peaks: Array[Vector2], center: float, radius: float, spread: float = 0.030) -> Vector2:
	var left := peaks.bsearch(Vector2(center - radius, -INF))
	var right := peaks.bsearch(Vector2(center + radius, INF))
	var best := Vector2.ZERO
	var best_score := 0.0
	for i in range(left, right):
		var score := peaks[i].y / (1.0 + ((peaks[i].x - center) / spread) ** 2)
		if score > best_score:
			best = peaks[i]
			best_score = score
	return best


# A freely decelerating, isolated drum is tracked on its leading edge.
# Prefer the first lobe if two nearly equal peaks are only a few ms apart.
static func _edge(rise: PackedFloat32Array, center: float, scale: float) -> float:
	var i := roundi(center / scale)
	if i < 10 or i + 10 >= rise.size():
		return center
	var best := i
	for j in range(i - 4, i + 7):
		if rise[j] > rise[best]:
			best = j
	for j in range(best - 4, best):
		if rise[j] > 0.95 * rise[best] and rise[j] > rise[j - 1] and rise[j] > rise[j + 1]:
			best = j
			break
	if rise[best] <= 0:
		return center
	var curve := rise[best - 1] - 2.0 * rise[best] + rise[best + 1]
	var shift := 0.5 * (rise[best - 1] - rise[best + 1]) / curve if curve < 0.0 else 0.0
	# A plateau can have its maximum late. Include the adjacent lobe
	# in the peak center when it is nearly as strong.
	var left := best
	while left > maxi(0, best - 3) and rise[left - 1] > 0.91 * rise[best]:
		left -= 1
	var right := best
	while right < best + 3 and rise[right + 1] > 0.91 * rise[best]:
		right += 1
	var top := 0.5 * (left + right) if right - left > 1 else best + clampf(shift, -0.5, 0.5)
	return (top - 2.0) * scale


# A long fade may be far below the track-wide peak. On a stable train
# only, require a close local maximum and contrast with its own noise floor.
static func _quiet_attack(high: Dictionary, center: float, scale: float) -> float:
	var i := roundi(center / scale)
	var rise: PackedFloat32Array = high.rise
	if i < 26 or i + 8 >= rise.size():
		return NAN
	var best := i
	for j in range(i - 6, i + 7):
		if rise[j] > rise[best]:
			best = j
	var floor_level := 0.0
	for j in range(i - 25, i - 7):
		floor_level += high.levels[j]
	var top := rise[best]
	if top < maxf(0.00001, 0.5 * floor_level / 18) or top <= rise[best - 1] or top < rise[best + 1]:
		return NAN
	var delta := 0.5 * (rise[best - 1] - rise[best + 1]) / (rise[best - 1] - 2.0 * top + rise[best + 1])
	return (best + delta) * scale


static func subdivide(timing: Dictionary, high: Dictionary, duration: float, report: Callable, repeated: bool = false, locked_until: int = -1) -> Dictionary:
	var scale := float(high.scale) * 0.001
	var peaks := _landmarks(high.rise, scale)
	if peaks.is_empty():
		return timing
	var first_lobes: Array[Vector2] = []
	if locked_until >= 0:
		first_lobes = _landmarks(high.leading, scale)
	var count := ceili(TouchChart.seconds_to_beat(timing, duration))
	if count <= 0:
		return timing
	var quarters := PackedFloat64Array()
	var fixed: bool = timing.get("bpm_changes", []).is_empty()
	var strongest := 0.0
	for p in peaks:
		strongest = maxf(strongest, p.y)
	for i in count + 1:
		if i % 32 == 0 and not report.call():
			return {"error": "cancelled"}
		var time := TouchChart.beat_to_seconds(timing, i)
		if not repeated and time < duration:
			if locked_until >= 0 and i >= locked_until:
				time = _edge(high.rise, time, scale)
			elif not (i == 0 and timing.get("first_beat_inferred", false)):
				var hits := first_lobes if locked_until >= 0 else peaks
				var hit := _peak(hits, time, 0.026 if fixed else 0.009)
				if hit.y >= 0.01 * strongest:
					time = hit.x
				elif fixed:
					var quiet := _quiet_attack(high, time, scale)
					if is_finite(quiet):
						time = quiet
		quarters.append(time)
	var points: Array[Vector2] = []
	for i in count:
		points.append(Vector2(i, quarters[i]))
		var middle := 0.5 * (quarters[i] + quarters[i + 1])
		if fixed:
			middle = TouchChart.beat_to_seconds(timing, i + 0.5)
		# Intermediate subdivisions have more competing syncopations.
		var hit := _peak(peaks, middle, minf(0.028, (quarters[i + 1] - quarters[i]) * 0.125), 0.024)
		if hit.y >= 0.01 * strongest and hit.x < duration:
			points.append(Vector2(i + 0.5, hit.x))
		elif fixed and middle < duration:
			var quiet := _quiet_attack(high, middle, scale)
			if is_finite(quiet):
				points.append(Vector2(i + 0.5, quiet))
	points.append(Vector2(count, quarters[-1]))
	var output := Grid.from_times(points, Grid.MAP_TOLERANCE)
	if output.is_empty():
		return timing
	if timing.get("first_beat_inferred", false):
		output.first_beat_inferred = true
	return output
