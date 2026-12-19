extends RefCounted

const GradualTempo = preload("res://scripts/core/gradual_tempo.gd")
const RepeatedDrumGrid = preload("res://scripts/core/repeated_drum_grid.gd")
const PHASE_BINS := 128
const STRIDE := 4
const MAP_TOLERANCE := 0.00020


# Turn measured beat times into a continuous tempo map. Fit each segment
# from its stored (rounded) starting time so serialization cannot add drift.
static func from_times(points: Array[Vector2], tolerance: float) -> Dictionary:
	var indices := GradualTempo.simplification_knots(points, tolerance)
	var seconds := snappedf(points[0].y, 0.001)
	var result := {"error": "", "offset_seconds": seconds, "bpm_changes": []}
	for i in range(1, indices.size()):
		var a := points[indices[i - 1]]
		var b := points[indices[i]]
		if b.y <= seconds:
			return {}
		var bpm := snappedf((b.x - a.x) * 60.0 / (b.y - seconds), 0.001)
		if bpm < TouchChart.MIN_BPM or bpm > TouchChart.MAX_BPM:
			return {}
		if i == 1:
			result.bpm = bpm
		else:
			result.bpm_changes.append({"beat": a.x, "bpm": bpm})
		seconds += (b.x - a.x) * 60.0 / bpm
	return result


# Put the first measured pulse on the author's beat numbers. A song often
# starts at chart beat 1, with beat 0 just before the audio. Extrapolate
# that missing lead-in from the opening pulse, not a single pickup interval.
static func on_chart(timing: Dictionary, current: Dictionary, phase: float) -> Dictionary:
	var first := phase + roundf(TouchChart.seconds_to_beat(current, timing.offset_seconds) - phase)
	if first == 0.0:
		return timing
	var result := timing.duplicate(true)
	var changes: Array = result.bpm_changes
	if first > 0.0:
		var intervals := PackedFloat64Array()
		for i in 8:
			intervals.append(TouchChart.beat_to_seconds(timing, i + 1) - TouchChart.beat_to_seconds(timing, i))
		var period := GradualTempo.median(intervals)
		# A fractional pickup already has an authored subdivision. Keep it
		# when it reaches the measured pulse to within the field precision.
		var offset := float(current.offset_seconds)
		if absf(offset + first * 60.0 / timing.bpm - timing.offset_seconds) > 0.0005:
			offset = snappedf(timing.offset_seconds - first * period, 0.001)
		result.offset_seconds = offset
		result.bpm = snappedf(60.0 * first / (timing.offset_seconds - offset), 0.001)
		if absf(result.bpm - timing.bpm) > 0.0000001:
			changes.push_front({"beat": 0.0, "bpm": timing.bpm})
	else:
		# The chart starts partway through the recording. Keep the tempo
		# in effect at its origin and drop only the preceding boundaries.
		result.offset_seconds = snappedf(TouchChart.beat_to_seconds(timing, -first), 0.001)
		while not changes.is_empty() and changes[0].beat <= -first:
			result.bpm = changes.pop_front().bpm
	for change in changes:
		change.beat += first
	if not is_finite(result.bpm) or result.bpm < TouchChart.MIN_BPM or result.bpm > TouchChart.MAX_BPM:
		return {}
	return result


# When the percussion has a distinct leading edge, the waveform supplies a more
# precise timestamp than an energy peak in a four-millisecond window.
static func isolated_grid(peaks: Array[Vector2], samples: PackedVector2Array, rate: float, bpm: float) -> Dictionary:
	var points: Array[Vector2] = []
	var period := 60.0 / bpm
	var strongest := 0.0
	for peak in peaks:
		strongest = maxf(strongest, peak.y)
	for peak in peaks:
		if peak.y < strongest * 0.10:
			continue
		var time := attack_time(samples, roundi(peak.x * rate), rate)
		if not is_finite(time):
			return {}
		var beat := 0.0
		if not points.is_empty():
			var gap := time - points[-1].y
			var steps := roundi(gap / period)
			if steps < 1 or steps > 8 or absf(gap / steps / period - 1.0) > 0.25:
				return {}
			beat = points[-1].x + steps
			period = gap / steps
		points.append(Vector2(beat, time))
	if points.size() < 12 or points.size() < 0.55 * points[-1].x or points[-1].y < peaks[-1].x - 2.0 * period:
		return {}
	# A quiet first beat can fall below the accent threshold. Recover it
	# only if its waveform onset lies on the established pulse.
	var initial_period := (points[1].y - points[0].y) / (points[1].x - points[0].x)
	for peak in peaks:
		if peak.x >= points[0].y - 0.5 * initial_period:
			break
		var steps := roundi((points[0].y - peak.x) / initial_period)
		var expected := points[0].y - steps * initial_period
		if steps > 8 or absf(peak.x - expected) > 0.025:
			continue
		var time := attack_time(samples, roundi(peak.x * rate), rate)
		if is_finite(time) and absf(time - expected) < 0.025:
			for i in points.size():
				points[i].x += steps
			points.push_front(Vector2(0, time))
			break
	if points[0].y > peaks[0].x + initial_period:
		return {}
	return from_times(points, MAP_TOLERANCE)


# A sustained note approximately follows x[n] + x[n-2] = k*x[n-1].
# Measure k just before this attack. Only use a residual onset when the
# preceding signal is predictable and the new attack is well separated.
static func attack_time(samples: PackedVector2Array, center: int, rate: float) -> float:
	var left := maxi(2, center - roundi(rate * 0.014))
	var right := mini(samples.size(), center + roundi(rate * 0.014))
	var first := maxi(2, left - roundi(rate * 0.008))
	var product := 0.0
	var energy := 0.0
	for i in range(first, left):
		product += samples[i - 1].dot(samples[i] + samples[i - 2])
		energy += samples[i - 1].length_squared()
	var tonal := energy > 0.000001
	var coefficient := clampf(product / maxf(energy, 0.000001), -2.0, 2.0)
	var floor_power := 0.0
	var peak_power := 0.0
	var powers := PackedFloat32Array()
	for i in range(first, right):
		var frame := samples[i]
		if tonal:
			frame += samples[i - 2] - coefficient * samples[i - 1]
		var power := frame.length_squared()
		if i < left:
			floor_power = maxf(floor_power, power)
		else:
			peak_power = maxf(peak_power, power)
			powers.append(power)
	if peak_power <= maxf(0.000000001, floor_power * 1600.0):
		return NAN
	var threshold := peak_power * 0.002
	for i in powers.size():
		if powers[i] >= threshold:
			var crossing := float(left + i)
			if i > 0:
				crossing -= 1.0 - inverse_lerp(powers[i - 1], powers[i], threshold)
			return crossing / rate
	return NAN


# Score possible beat positions every four beats. A path through these
# windows lets strong later drums disambiguate a syncopated or quiet intro.
static func track(peaks: Array[Vector2], bpm: float, duration: float, report: Callable, sections: Dictionary = {}) -> Dictionary:
	if peaks.size() < 12:
		return {}
	var period := 60.0 / bpm
	var spacing := period / PHASE_BINS
	var radius := floori(0.14 * PHASE_BINS)
	var costs := PackedFloat64Array()
	for step in range(-radius, radius + 1):
		costs.append(0.10 * (step * spacing / 0.034) ** 2)
	var score := PackedFloat64Array()
	score.resize(PHASE_BINS)
	var history: Array[PackedByteArray] = []
	var local_votes: Array[PackedFloat32Array] = []
	for beat in range(0, ceili(duration / period) + STRIDE, STRIDE):
		if not report.call():
			return {"error": "cancelled"}
		var center := beat * period
		var left := peaks.bsearch(Vector2(center - 6 * period, -INF))
		var right := peaks.bsearch(Vector2(center + 6 * period, -INF))
		var votes := PackedFloat32Array()
		votes.resize(PHASE_BINS)
		var total := 0.0
		for j in range(left, right):
			var peak := peaks[j]
			var phase := fposmod(peak.x, period)
			total += peak.y
			for i in PHASE_BINS:
				var delta := wrapf(phase - i * spacing, -period * 0.5, period * 0.5)
				votes[i] += peak.y / (1.0 + (delta / 0.011) ** 2)
		var back := PackedByteArray()
		back.resize(PHASE_BINS)
		var next := score.duplicate()
		for i in PHASE_BINS:
			var best := -INF
			for step in range(-radius, radius + 1):
				var index := posmod(i + step, PHASE_BINS)
				var candidate := score[index] - costs[step + radius]
				if candidate > best:
					best = candidate
					back[i] = index
			votes[i] = votes[i] / total if total > 0.0 and right - left >= 4 else 0.0
			next[i] = best + votes[i]
		history.append(back)
		local_votes.append(votes)
		score = next
	var index := 0
	for i in PHASE_BINS:
		if score[i] > score[index]:
			index = i
	var phases := PackedFloat64Array()
	phases.resize(history.size())
	var reliable := 0
	var audible := 0
	for i in range(history.size() - 1, -1, -1):
		phases[i] = index * spacing
		if local_votes[i][index] > 0.0:
			audible += 1
		if local_votes[i][index] >= 0.18:
			reliable += 1
		index = history[i][index]
	if reliable < 3 or reliable < audible * 0.4:
		return {}
	for i in range(1, phases.size()):
		phases[i] = phases[i - 1] + wrapf(phases[i] - phases[i - 1], -period * 0.5, period * 0.5)
	var points: Array[Vector2] = []
	for beat in range((phases.size() - 1) * STRIDE):
		@warning_ignore("integer_division")
		var section := beat / STRIDE
		var phase := lerpf(phases[section], phases[section + 1], float(beat % STRIDE) / STRIDE)
		var predicted := beat * period + phase
		var time := _nearby_attack(peaks, predicted, period)
		if not sections.is_empty():
			time = TouchChart.beat_to_seconds(sections, time / period)
		points.append(Vector2(beat, time))
	if points.size() < 2:
		return {}
	var timing := from_times(points, MAP_TOLERANCE)
	return {} if timing.is_empty() else {"timing": timing, "points": points}


static func _nearby_attack(peaks: Array[Vector2], predicted: float, period: float) -> float:
	var radius := minf(0.10, period * 0.25)
	var left := peaks.bsearch(Vector2(predicted - radius, -INF))
	var right := peaks.bsearch(Vector2(predicted + radius, -INF))
	var strongest := 0.0
	var best := 0.0
	var attack := Vector2.ZERO
	for j in range(left, right):
		var peak := peaks[j]
		strongest = maxf(strongest, peak.y)
		var score := peak.y / (1.0 + ((peak.x - predicted) / 0.018) ** 2)
		if score > best:
			best = score
			attack = peak
	# A single nearby attack may lie farther from the smoothed phase at a tempo boundary.
	var distance := absf(attack.x - predicted)
	var limit := minf(0.050, period * 0.12) if right - left == 1 else 0.035
	if best <= 0.0 or attack.y < strongest * 0.45:
		return predicted
	if distance < limit:
		return attack.x
	# Predicted phase is smoothed over several beats. A lone, displaced
	# attack is still credible if it has the strength of the surrounding kicks.
	if right - left == 1 and distance <= minf(0.085, period * 0.18):
		var comparable := 0
		for step: int in [-2, -1, 1, 2]:
			var center := predicted + step * period
			var first := peaks.bsearch(Vector2(center - radius, -INF))
			var last := peaks.bsearch(Vector2(center + radius, -INF))
			var neighbor := 0.0
			for j in range(first, last):
				neighbor = maxf(neighbor, peaks[j].y)
			if neighbor > 0.0 and attack.y >= neighbor * 0.5:
				comparable += 1
		if comparable >= 2:
			return attack.x
	return predicted


static func refine(candidate: Dictionary, bass: Array[Vector2], transients: Array[Vector2], octave_prior: float, samples: PackedVector2Array, rate: float, secondary: Array[Vector2] = [], report: Callable = Callable(), info: Dictionary = {}) -> Dictionary:
	var points: Array[Vector2] = candidate.points
	var corrected := _refine_regular_groove(points, transients)
	var single_time := corrected
	if octave_prior >= 0.5 and _supports_double_time(corrected, bass, octave_prior):
		var doubled: Array[Vector2] = []
		for i in range(corrected.size() - 1):
			var start := corrected[i].y
			var half := (corrected[i + 1].y - start) * 0.5
			doubled.append(Vector2(i * 2, start))
			doubled.append(Vector2(i * 2 + 1, _nearby_attack(bass, start + half, half)))
		doubled.append(Vector2((corrected.size() - 1) * 2, corrected[-1].y))
		corrected = doubled
	# Let a secondary attack fill a predicted beat after the strong drums
	# have established the pulse. It must not compete with a nearby kick.
	for i in corrected.size():
		var predicted := corrected[i].y
		if _strongest_near(bass, predicted, 0.045).y == 0.0:
			var quiet := _strongest_near(secondary, predicted, 0.015)
			if quiet.y > 0.0:
				corrected[i].y = quiet.x
	var timing := _fit_intro(corrected, bass, transients, samples, rate)
	if timing.is_empty() and corrected.size() != single_time.size():
		corrected = single_time
		timing = _fit_intro(corrected, bass, transients, samples, rate)
	if timing.is_empty():
		timing = candidate.timing
		timing.first_beat_inferred = true
	else:
		var steady := steady_waveform_grid(timing, samples, rate, report)
		if not steady.is_empty():
			info.steady = true
			return steady
		if not timing.bpm_changes.is_empty():
			var matched := RepeatedDrumGrid.refine(corrected, samples, rate, bass, transients, report)
			if not matched.is_empty():
				var refined := _fit_intro(matched, bass, transients, samples, rate)
				if not refined.is_empty():
					info.repeated = true
					return refined
	return timing


# Straightening an isolated fill is only justified if the other beats
# actually predict one another. Measure alternate beats to allow swing.
static func _refine_regular_groove(points: Array[Vector2], transients: Array[Vector2]) -> Array[Vector2]:
	var errors := PackedFloat64Array()
	for i in range(2, points.size() - 2):
		errors.append(absf(points[i].y - (points[i - 2].y + points[i + 2].y) * 0.5))
	if errors.is_empty() or GradualTempo.median(errors) > 0.003:
		return points
	var anchors := points.duplicate()
	for i in range(2, points.size() - 2):
		var adjacent := (points[i - 1].y + points[i + 1].y) * 0.5
		var same_parity := (points[i - 2].y + points[i + 2].y) * 0.5
		var expected := (adjacent + same_parity) * 0.5
		if absf(adjacent - same_parity) <= 0.018 and absf(points[i].y - expected) > 0.025:
			var attack := _strongest_near(transients, expected, 0.090)
			if attack.y > 0.0 and absf(attack.x - expected) < 0.010:
				anchors[i].y = attack.x
	var corrected: Array[Vector2] = []
	for i in anchors.size():
		corrected.append(Vector2(i, _check_groove(anchors, i, transients)))
	return corrected


# A drum machine can have a single sample clock even when the attack peaks
# of its kick and snare alternate by several ms. Test that hypothesis on
# the waveform before exporting tempo changes for individual instruments.
static func steady_waveform_grid(timing: Dictionary, samples: PackedVector2Array, rate: float, report: Callable = Callable()) -> Dictionary:
	var beats := floori(TouchChart.seconds_to_beat(timing, samples.size() / rate))
	if beats < 16:
		return {}
	var grid: Array[Vector2] = []
	var probes := mini(256, beats)
	for j in probes:
		var i := roundi(float(j) * (beats - 1) / (probes - 1))
		grid.append(Vector2(i, TouchChart.beat_to_seconds(timing, i)))
	var line := _pulse_line(grid)
	var residuals := PackedFloat64Array()
	for point in grid:
		residuals.append(absf(point.y - (line.x + point.x * line.y)))
	residuals.sort()
	if residuals[floori(0.75 * probes)] > 0.003:
		return {}

	var edges: Array[Vector2] = []
	for i in beats:
		if i % 32 == 0 and report.is_valid() and not report.call():
			return {}
		var edge := _percussive_edge(samples, roundi((line.x + i * line.y) * rate), rate)
		if is_finite(edge):
			edges.append(Vector2(i, edge))
	if edges.size() < maxi(12, ceili(0.75 * beats)):
		return {}
	# Fit only attacks on the same clock, then require that clock to be
	# represented throughout the song, including its last audible beats.
	line = _pulse_line(edges)
	var inliers: Array[Vector2] = []
	var last := -1
	for point in edges:
		if absf(point.y - (line.x + point.x * line.y)) <= 0.0008:
			if point.x - last > 5:
				return {}
			inliers.append(point)
			last = int(point.x)
	if inliers.size() < 0.80 * edges.size() or beats - last > 5:
		return {}
	line = _pulse_line(inliers)
	var bpm := snappedf(60.0 / line.y, 0.001)
	if bpm < TouchChart.MIN_BPM or bpm > TouchChart.MAX_BPM:
		return {}
	var result := {"error": "", "offset_seconds": snappedf(line.x, 0.001), "bpm": bpm, "bpm_changes": []}
	if timing.get("first_beat_inferred", false):
		result.first_beat_inferred = true
	return result


# Pair attacks far apart so onset jitter has little influence on period.
static func _pulse_line(points: Array[Vector2]) -> Vector2:
	var slopes := PackedFloat64Array()
	var half := points.size() >> 1
	for i in range(half, points.size()):
		var distance := points[i] - points[i - half]
		slopes.append(distance.y / distance.x)
	var period := GradualTempo.median(slopes)
	var offsets := PackedFloat64Array()
	for point in points:
		offsets.append(point.y - point.x * period)
	return Vector2(GradualTempo.median(offsets), period)


# Difference the waveform twice to suppress sustained bass. Locate the
# rise against its own noise floor, then backtrack to its first sample.
static func _percussive_edge(samples: PackedVector2Array, center: int, rate: float) -> float:
	var radius := roundi(0.020 * rate)
	var window := maxi(2, roundi(0.00075 * rate))
	var left := maxi(2, center - radius)
	var right := mini(samples.size(), center + radius)
	if right - left < 4 * window:
		return NAN
	var prefix := PackedFloat64Array([0.0])
	var begin := maxi(2, left - 2 * window)
	for i in range(begin, right):
		var high := samples[i] - 2.0 * samples[i - 1] + samples[i - 2]
		prefix.append(prefix[-1] + high.length_squared())
	var strongest := 0.0
	var peak := 0
	for i in range(2 * window, prefix.size() - window):
		var after := (prefix[i + window] - prefix[i]) / window
		var before := (prefix[i] - prefix[i - 2 * window]) / (2 * window)
		if after - before > strongest:
			strongest = after - before
			peak = i
	var floor_start := maxi(2, left - roundi(0.010 * rate))
	var floor_power := 0.0
	for i in range(floor_start, left):
		floor_power += (samples[i] - 2.0 * samples[i - 1] + samples[i - 2]).length_squared()
	floor_power /= maxi(1, left - floor_start)
	if strongest < maxf(0.000000001, 2.0 * floor_power):
		return NAN
	while peak > 0 and (prefix[peak - 1 + window] - prefix[peak - 1]) / window > maxf(2.0 * floor_power, 0.04 * strongest):
		peak -= 1
	for i in range(peak, peak + window):
		if prefix[i + 1] - prefix[i] > maxf(3.0 * floor_power, 0.03 * strongest):
			return (begin + i) / rate
	return NAN


# The phase tracker extrapolates beats through silence. On a blank chart,
# start numbering at the first audible on-grid attack. Inspect one period
# around the first detected activity so a later drum entrance cannot erase
# a melodic intro. Rebase the beat numbers without translating later times.
static func _fit_intro(points: Array[Vector2], bass: Array[Vector2], transients: Array[Vector2], samples: PackedVector2Array, rate: float) -> Dictionary:
	var period := points[1].y - points[0].y
	var radius := minf(0.040, 0.10 * period)
	var earliest := transients[0].x
	if not bass.is_empty():
		earliest = minf(earliest, bass[0].x)
	var first := -1
	var expected := points[0].y - period
	while expected < earliest - radius and first < points.size() - 2:
		first += 1
		expected = points[first].y
	while first < points.size() - 1 and expected <= earliest + period + radius:
		var wide := _strongest_near(transients, expected, radius)
		var low := _strongest_near(bass, expected, radius)
		if low.y > 0.0 or wide.y > 0.0:
			var time := low.x if low.y > 0.0 else wide.x
			if wide.y > 0.0:
				var edge := attack_time(samples, roundi(wide.x * rate), rate)
				# Do not rebase an observed kick onto an earlier melodic
				# pickup merely because both are inside the search window.
				var same_attack := low.y == 0.0 or absf(edge - low.x) <= 0.010
				if is_finite(edge) and same_attack and absf(edge - expected) <= radius:
					time = edge
			if time > 600.0:
				break
			var rebased: Array[Vector2] = [Vector2(0, time)]
			for j in range(first + 1, points.size()):
				rebased.append(Vector2(j - first, points[j].y))
			var timing := from_times(rebased, MAP_TOLERANCE)
			if not timing.is_empty():
				return timing
			break
		first += 1
		expected = points[first].y
	var timing := from_times(points, MAP_TOLERANCE)
	if not timing.is_empty():
		timing.first_beat_inferred = true
	return timing


# Predict from neighboring beats without letting the suspect beat vote for
# itself. Keep alternating drum and swing phases separate. In an irregular
# passage the spread is large and the measured attack keeps its own timing.
static func _check_groove(points: Array[Vector2], i: int, transients: Array[Vector2]) -> float:
	var measured := points[i].y
	var first := maxi(0, i - 8)
	var last := mini(points.size() - 1, i + 8)
	if last - first < 6:
		return measured
	var intervals := PackedFloat64Array()
	for j in range(first, last - 1):
		if j != i and j + 2 != i:
			intervals.append((points[j + 2].y - points[j].y) * 0.5)
	var period := GradualTempo.median(intervals)
	var same := PackedFloat64Array()
	var other := PackedFloat64Array()
	for j in range(first, last + 1):
		if j == i:
			continue
		var projected := points[j].y - (j - i) * period
		if (j - i) % 2 == 0:
			same.append(projected)
		else:
			other.append(projected)
	var expected := GradualTempo.median(same)
	var opposite := GradualTempo.median(other)
	var deviations := PackedFloat64Array()
	var agreeing := 0
	for time in same:
		var residual := absf(time - expected)
		deviations.append(residual)
		if residual <= 0.005:
			agreeing += 1
	for time in other:
		deviations.append(absf(time - opposite))
	var spread := GradualTempo.median(deviations)
	if spread > 0.004 or absf(measured - expected) < maxf(0.013, 5.0 * spread):
		return measured
	var strongest := _strongest_near(transients, expected, 0.090)
	if strongest.y > 0.0 and absf(strongest.x - expected) <= 0.008:
		return strongest.x
	if spread < 0.003 and agreeing >= 3 and agreeing * 3 >= 2 * same.size():
		return expected
	return measured


static func _strongest_near(transients: Array[Vector2], expected: float, radius: float) -> Vector2:
	var left := transients.bsearch(Vector2(expected - radius, -INF))
	var right := transients.bsearch(Vector2(expected + radius, -INF))
	var strongest := Vector2.ZERO
	for j in range(left, right):
		if transients[j].y > strongest.y:
			strongest = transients[j]
	return strongest


# Require substantial bass energy at the interleaved pulse in at least half
# the audible eight-beat windows. A few syncopations should not double a song.
static func _supports_double_time(points: Array[Vector2], peaks: Array[Vector2], prior_ratio: float) -> bool:
	var on_beat := 0.0
	var between := 0.0
	var audible := 0
	var alternating := 0
	var peak := peaks.bsearch(Vector2(points[0].y, -INF))
	var interleaved_hits := 0
	var pair := Vector2.ZERO
	for i in range(1, points.size()):
		var start := points[i - 1].y
		var end := points[i].y
		while peak < peaks.size() and peaks[peak].x < end:
			var phase := inverse_lerp(start, end, peaks[peak].x)
			if minf(phase, 1.0 - phase) <= 0.065:
				pair.x += peaks[peak].y
			elif absf(phase - 0.5) <= 0.065:
				pair.y += peaks[peak].y
				interleaved_hits += 1
			peak += 1
		if i % 8 == 0 or i == points.size() - 1:
			on_beat += pair.x
			between += pair.y
			if pair.x + pair.y > 0:
				audible += 1
				if interleaved_hits >= 2 and pair.x > 0 and pair.y > 0.25 * pair.x:
					alternating += 1
			pair = Vector2.ZERO
			interleaved_hits = 0
	return alternating >= 2 and alternating * 2 >= audible and between >= 0.25 * on_beat and (between + on_beat) * prior_ratio > on_beat
