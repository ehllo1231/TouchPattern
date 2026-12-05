extends RefCounted

# Work in the beat coordinates of the initial tempo map. A sharp BPM change
# already in that map then looks like an ordinary, evenly spaced pulse.
const STRIDE := 2
const WINDOW_RADIUS := 2
const SEARCH_RADIUS := 0.26


# In a clear pulse train each attack already identifies one quarter note.
# A continuously changing interval is evidence even when no stable BPM follows.
static func from_accents(times: PackedFloat64Array, offset: float) -> Dictionary:
	if times.size() < 12:
		return {}
	var initial := (times[4] - times[0]) / 4.0
	if initial < 60.0 / TouchChart.MAX_BPM or initial > 60.0 / TouchChart.MIN_BPM:
		return {}
	var previous := initial
	var first := roundi((times[0] - offset) / initial)
	var overall := (times[-1] - times[0]) / (times.size() - 1)
	var curvature := 0.0
	var observations: Array[Vector2] = []
	for i in range(times.size()):
		if i > 0:
			var gap := times[i] - times[i - 1]
			if absf(gap - previous) > maxf(0.008, previous * 0.06):
				return {}
			previous = gap
		curvature = maxf(curvature, absf(times[i] - times[0] - i * overall))
		observations.append(Vector2(first + i, times[i] - offset - (first + i) * initial))
	if curvature < 0.045:
		return {}
	return _fit_timing({"bpm": 60.0 / initial, "offset_seconds": offset}, observations)


static func refine(peaks: Array[Vector2], timing: Dictionary, duration: float, report: Callable) -> Dictionary:
	var pulses: Array[Vector2] = []
	for peak in peaks:
		pulses.append(Vector2(TouchChart.seconds_to_beat(timing, peak.x), peak.y))
	var end := TouchChart.seconds_to_beat(timing, duration)
	var anchors: Array[Vector2] = []
	var strengths := PackedFloat64Array()
	var spacing := 1.0
	var beat := maxi(0, floori(TouchChart.seconds_to_beat(timing, 0.0) / STRIDE) * STRIDE)
	while true:
		var predicted := float(beat)
		if not anchors.is_empty():
			var gap := beat - anchors[-1].x
			# Keep the reference tempo across a rest. Extrapolating a noisy
			# slope through silence can shift everything by a whole beat.
			if gap > STRIDE * 2:
				spacing = 1.0
			predicted = anchors[-1].y + gap * spacing
		if predicted > end:
			break
		if not report.call(97 + clampi(int(2.0 * predicted / maxf(end, 1.0)), 0, 2)):
			return {"error": "cancelled"}
		var period := TouchChart.beat_to_seconds(timing, predicted + 1.0) - TouchChart.beat_to_seconds(timing, predicted)
		var match := _pulse_position(pulses, predicted, spacing, minf(0.08, 0.040 / period))
		if match.y > 0.0:
			anchors.append(Vector2(beat, match.x))
			strengths.append(match.y)
			var slopes := PackedFloat64Array()
			for i in range(maxi(0, anchors.size() - 5), anchors.size() - 1):
				var distance := beat - anchors[i].x
				if distance >= 3 and distance <= 12:
					slopes.append((match.x - anchors[i].y) / distance)
			if not slopes.is_empty():
				spacing = clampf(_median(slopes), 0.55, 1.8)
		beat += STRIDE

	if anchors.size() < 6 or _median(strengths) < 0.60:
		return {}
	var deviations: Array[Vector2] = []
	var jitter := PackedFloat64Array()
	for i in range(anchors.size()):
		var point := anchors[i]
		var time_error := TouchChart.beat_to_seconds(timing, point.y) - TouchChart.beat_to_seconds(timing, point.x)
		deviations.append(Vector2(point.x, time_error))
		if i > 0 and i + 1 < anchors.size():
			jitter.append(absf(point.y - _interpolate(anchors[i - 1], anchors[i + 1], point.x)))
	jitter.sort()
	if jitter[jitter.size() * 3 / 4] > 0.022:
		return {} # The attacks jump between subdivisions or instruments.
	return _fit_timing(timing, deviations)


# Independent nearby quarter notes vote for the same phase. Normalize each
# beat locally so an audible, quiet outro can carry as much weight as a kick.
static func _pulse_position(pulses: Array[Vector2], predicted: float, spacing: float, tolerance: float) -> Vector2:
	var votes: Array[Vector3] = []
	var groups := 0
	for k in range(-WINDOW_RADIUS, WINDOW_RADIUS + 1):
		var center := predicted + k * spacing
		var first := pulses.bsearch(Vector2(center - 0.47 * spacing, -INF))
		var last := pulses.bsearch(Vector2(center + 0.47 * spacing, -INF))
		if first == last:
			continue
		groups += 1
		var largest := 0.0
		for i in range(first, last):
			largest = maxf(largest, pulses[i].y)
		for i in range(first, last):
			var share := pulses[i].y / largest
			if share >= 0.12:
				votes.append(Vector3(pulses[i].x - center, pow(share, 0.85), k))
	if groups < 3:
		return Vector2.ZERO
	var radius := SEARCH_RADIUS * spacing
	var steps := ceili(radius / (0.13 * tolerance))
	var best_score := 0.0
	var best_shift := 0.0
	var strength := 0.0
	for i in range(-steps, steps + 1):
		var shift := radius * i / steps
		var weight := 0.0
		for vote in votes:
			weight += vote.y * maxf(0.0, 1.0 - absf(vote.x - shift) / tolerance)
		var score := weight / (1.0 + 0.5 * (shift / radius) ** 2)
		if score > best_score:
			best_score = score
			best_shift = shift
			strength = weight
	if best_score < groups * 0.30:
		return Vector2.ZERO
	var sum := 0.0
	var agreeing := 0
	var previous_group := -WINDOW_RADIUS - 1
	for vote in votes:
		var weight := vote.y * maxf(0.0, 1.0 - absf(vote.x - best_shift) / tolerance)
		sum += vote.x * weight
		if weight > 0.12 and int(vote.z) != previous_group:
			agreeing += 1
			previous_group = int(vote.z)
	return Vector2(predicted + sum / strength, strength / groups) if agreeing >= 3 else Vector2.ZERO


static func _median(values: PackedFloat64Array) -> float:
	values.sort()
	var mid := values.size() >> 1
	return (values[mid] + values[(values.size() - 1) >> 1]) * 0.5


static func _interpolate(a: Vector2, b: Vector2, beat: float) -> float:
	return lerpf(a.y, b.y, (beat - a.x) / (b.x - a.x))


static func _fit_timing(timing: Dictionary, observations: Array[Vector2]) -> Dictionary:
	# A constant phase difference belongs to the author's first-beat offset.
	var phase_samples := PackedFloat64Array()
	for point in observations:
		if point.x > observations[0].x + 4:
			break
		phase_samples.append(point.y)
	var phase := _median(phase_samples)
	var curve: Array[Vector2] = [Vector2.ZERO]
	var significant := 0
	for i in range(observations.size()):
		var point := observations[i]
		if point.x <= 0:
			continue
		var estimates := PackedFloat64Array([point.y])
		for left in range(maxi(0, i - 2), i):
			for right in range(i + 1, mini(observations.size(), i + 3)):
				estimates.append(_interpolate(observations[left], observations[right], point.x))
		var estimate := _median(estimates)
		var drift := (estimate + clampf(point.y, estimate - 0.010, estimate + 0.010)) * 0.5 - phase
		curve.append(Vector2(point.x, drift))
		if absf(drift) > 0.045:
			significant += 1
	if significant < 3:
		return {}

	var last_observed := curve[-1].x
	curve = _include_steps(timing, curve)
	# Keep just the junctions needed to follow the observed times within 20 ms.
	var knots := simplification_knots(curve, 0.020)
	var changes: Array[Dictionary] = []
	var initial_bpm := 0.0
	for k in range(knots.size() - 1):
		var a := curve[knots[k]]
		var b := curve[knots[k + 1]]
		var period := 60.0 / float(timing.bpm) + (b.y - a.y) / (b.x - a.x)
		if period < 60.0 / TouchChart.MAX_BPM or period > 60.0 / TouchChart.MIN_BPM:
			return {}
		var bpm := snappedf(60.0 / period, 0.001)
		if k == 0:
			initial_bpm = bpm
		else:
			changes.append({"beat": a.x, "bpm": bpm})
	# Keep authored/detected steps after the last observed pulse.
	for change in timing.get("bpm_changes", []):
		if float(change.beat) > last_observed:
			changes.append(change)
	return {"error": "", "bpm": initial_bpm, "bpm_changes": changes}


static func simplification_knots(curve: Array[Vector2], tolerance: float) -> Array[int]:
	var knots: Array[int] = [0, curve.size() - 1]
	var index := 0
	while index + 1 < knots.size():
		var first := knots[index]
		var last := knots[index + 1]
		var split := -1
		var worst := tolerance
		for i in range(first + 1, last):
			var error := absf(curve[i].y - _interpolate(curve[first], curve[last], curve[i].x))
			if error > worst:
				worst = error
				split = i
		if split >= 0:
			knots.insert(index + 1, split)
		else:
			index += 1

	return knots


# Express the samples relative to one straight line for simplification. Include
# any step between two observations, even when it falls on a fractional beat.
static func _include_steps(timing: Dictionary, drift: Array[Vector2]) -> Array[Vector2]:
	var steps: Array = timing.get("bpm_changes", [])
	if steps.is_empty():
		return drift
	var result: Array[Vector2] = [drift[0]]
	var section := 0
	var initial_period := 60.0 / float(timing.bpm)
	for i in range(1, drift.size()):
		var point := drift[i]
		while section < steps.size() and float(steps[section].beat) <= point.x:
			var beat := float(steps[section].beat)
			section += 1
			if beat < point.x:
				var time := TouchChart.beat_to_seconds(timing, beat) - float(timing.offset_seconds)
				result.append(Vector2(beat, time - beat * initial_period + _interpolate(drift[i - 1], point, beat)))
		var time := TouchChart.beat_to_seconds(timing, point.x) - float(timing.offset_seconds)
		result.append(Vector2(point.x, time - point.x * initial_period + point.y))
	return result
