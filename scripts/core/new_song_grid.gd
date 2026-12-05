extends RefCounted

const GradualTempo = preload("res://scripts/core/gradual_tempo.gd")
const PHASE_BINS := 128
const STRIDE := 4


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
		var time := _attack_time(samples, roundi(peak.x * rate), rate)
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
	if points.size() < 12 or points.size() < 0.55 * points[-1].x or points[-1].y < peaks[-1].x - 2.0 * period or points[0].y > peaks[0].x + period:
		return {}
	return from_times(points, 0.00045)


# A sustained note approximately follows x[n] + x[n-2] = k*x[n-1].
# Measure k just before this attack. Only use a residual onset when the
# preceding signal is predictable and the new attack is well separated.
static func _attack_time(samples: PackedVector2Array, center: int, rate: float) -> float:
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
	for i in powers.size():
		if powers[i] >= peak_power * 0.002:
			return (left + i) / rate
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
		var time := _nearby_attack(peaks, predicted, period, not sections.is_empty())
		if not sections.is_empty():
			time = TouchChart.beat_to_seconds(sections, time / period)
		points.append(Vector2(beat, time))
	if points.size() < 2:
		return {}
	return from_times(points, 0.002)


static func _nearby_attack(peaks: Array[Vector2], predicted: float, period: float, varying_sections: bool) -> float:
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
	# An isolated attack at a tempo boundary can lie farther from the
	# smoothed prediction than the attacks immediately before and after it.
	var limit := minf(0.050, period * 0.12) if varying_sections and right - left == 1 else 0.035
	if best > 0.0 and attack.y >= strongest * 0.45 and absf(attack.x - predicted) < limit:
		return attack.x
	return predicted
