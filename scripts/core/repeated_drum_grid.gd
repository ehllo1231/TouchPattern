extends RefCounted

# Estimate two recurring drum waveforms from the recording. Confirm each in
# separate frequency bands, so matching one cycle of a pitched kick is not
# sufficient to assign the beat to that cycle.
const LEAD := 10       # 2.5 ms before the attack
const LENGTH := 170    # 42.5 ms at 4 kHz
const SEARCH := 60     # 15 ms either side of the estimated beat
const ATTACK := 96     # 24 ms including the lead
const TIP := 28        # 7 ms including the lead


static func refine(points: Array[Vector2], samples: PackedVector2Array, rate: float, bass: Array[Vector2], transients: Array[Vector2], report: Callable) -> Array[Vector2]:
	if points.size() < 64:
		return []
	var seeds := PackedInt32Array()
	# Anchor both waveforms at the first consecutive quarter notes with an
	# independently observed broadband attack and kick. Without these two
	# anchors correlation supplies relative timing but no absolute phase.
	var previous := -1
	for i in points.size():
		var low := _nearest(bass, points[i].y)
		var onset := _nearest(transients, points[i].y)
		# One broadband envelope hop spans four milliseconds.
		if not is_finite(onset) or absf(low - points[i].y) > 0.004 or absf(low - onset) > 0.004:
			previous = -1
			continue
		var center := roundi(onset * rate / 2.0)
		if center < LEAD or center + LENGTH >= samples.size() / 2:
			previous = -1
			continue
		if previous >= 0:
			seeds.resize(2)
			seeds[(i - 1) % 2] = previous
			seeds[i % 2] = center
			break
		previous = center
	if seeds.is_empty():
		return []
	var bands := _drum_bands(samples, report)
	if bands.is_empty():
		return []
	var updated: Array[Vector2] = points.duplicate()
	for parity in 2:
		var centers := PackedInt32Array()
		var indices := PackedInt32Array()
		for i in range(parity, points.size(), 2):
			var center := roundi(points[i].y * rate / 2.0)
			if center - LEAD - SEARCH >= 0 and center + LENGTH - LEAD + SEARCH < bands.size():
				indices.append(i)
				centers.append(center)
		if centers.size() < 24:
			return []
		var shape := _normalized(bands.slice(seeds[parity] - LEAD, seeds[parity] - LEAD + LENGTH))
		var prior := 0.0
		for iteration in 2:
			var shifts := PackedFloat64Array()
			var examples: Array[PackedVector2Array] = []
			for j in centers.size():
				if j % 8 == 0 and report.is_valid() and not report.call():
					return []
				var match_info := _locate(bands, centers[j], shape, prior)
				var matched := centers[j] + roundi(match_info.x)
				if match_info.y >= 0.8:
					shifts.append(match_info.x)
					if iteration == 0:
						examples.append(_normalized(bands.slice(matched - LEAD, matched - LEAD + LENGTH)))
			# The initial specimen includes the local mix. A median of strong
			# matches removes unrelated instruments before the final phase fit.
			var fraction := 0.35 if iteration == 0 else 0.7
			if shifts.size() < ceili(fraction * centers.size()):
				return []
			shifts.sort()
			prior = (shifts[(shifts.size() - 1) >> 1] + shifts[shifts.size() >> 1]) * 0.5
			if iteration == 0:
				shape = _median_shape(examples)
		# The full note identifies a repeating instrument. Measure its attack
		# separately: the decay may contain several very similar cycles, and
		# the average shift must not pull a late drum back by one cycle.
		var attack := _normalized(shape.slice(0, ATTACK))
		var tip := _normalized(shape.slice(0, TIP))
		var next := -1
		var later := -1
		for j in range(centers.size() - 1, -1, -1):
			if j % 8 == 0 and report.is_valid() and not report.call():
				return []
			var center := centers[j]
			var hit := _locate(bands, center, attack)
			if hit.y < 0.8:
				hit = _locate(bands, center, shape, prior)
			var matched := center + roundi(hit.x)
			if hit.y >= 0.55:
				updated[indices[j]].y = 2.0 * matched / rate
			elif next >= 0 and later >= 0:
				# A pickup can cover the body of the first drum in a run.
				# Accept its brief onset only if the next two occurrences of
				# this instrument predict the same time to within 2 ms.
				var front := _locate(bands, center, tip)
				var onset := center + roundi(front.x)
				if front.y >= 0.8 and absi(onset - (2 * next - later)) <= 8:
					updated[indices[j]].y = 2.0 * onset / rate
			later = next
			next = matched if hit.y >= 0.55 else -1
	return updated


static func _nearest(peaks: Array[Vector2], time: float) -> float:
	var index := peaks.bsearch(Vector2(time, -INF))
	var best := INF
	for i in range(maxi(0, index - 1), mini(peaks.size(), index + 1)):
		if absf(peaks[i].x - time) < absf(best - time):
			best = peaks[i].x
	return best


static func _drum_bands(samples: PackedVector2Array, report: Callable) -> PackedVector2Array:
	# Two fourth-order Butterworth filters at the 8 kHz analysis rate.
	# X captures the kick fundamental (35–155 Hz), Y its attack (150–700 Hz).
	const GAIN := Vector2(0.00208057, 0.03543757)
	const A1 := Vector2(1.89098841, 1.43144801)
	const A2 := Vector2(-0.90192042, -0.62051488)
	const B1 := Vector2(1.96943077, 1.85867284)
	const B2 := Vector2(-0.97038999, -0.87534670)
	var s1 := Vector2.ZERO
	var s2 := Vector2.ZERO
	var s3 := Vector2.ZERO
	var s4 := Vector2.ZERO
	var result := PackedVector2Array()
	for i in samples.size():
		if i % 32768 == 0 and report.is_valid() and not report.call():
			return PackedVector2Array()
		var input := (samples[i].x + samples[i].y) * GAIN
		var low := input + s1
		s1 = 2.0 * input + A1 * low + s2
		s2 = input + A2 * low
		var band := low + s3
		s3 = -2.0 * low + B1 * band + s4
		s4 = low + B2 * band
		if i % 2 == 0:
			result.append(band)
	return result


static func _normalized(segment: PackedVector2Array) -> PackedVector2Array:
	var norm := Vector2.ZERO
	for sample in segment:
		norm += sample * sample
	norm = Vector2(sqrt(maxf(norm.x, 0.0000000001)), sqrt(maxf(norm.y, 0.0000000001)))
	for j in segment.size():
		segment[j] /= norm
	return segment


static func _median_shape(examples: Array[PackedVector2Array]) -> PackedVector2Array:
	var median := PackedVector2Array()
	var low := PackedFloat32Array()
	var mid := PackedFloat32Array()
	low.resize(examples.size())
	mid.resize(examples.size())
	for j in LENGTH:
		for k in examples.size():
			low[k] = examples[k][j].x
			mid[k] = examples[k][j].y
		low.sort()
		mid.sort()
		median.append(Vector2(low[low.size() >> 1], mid[mid.size() >> 1]))
	return _normalized(median)


static func _locate(bands: PackedVector2Array, center: int, shape: PackedVector2Array, prior: float = NAN) -> Vector2:
	var start := center - LEAD - SEARCH
	var length := shape.size()
	var power := Vector2.ZERO
	for j in length:
		power += bands[start + j] * bands[start + j]
	var result := Vector2.ZERO
	var best := -INF
	for step in range(2 * SEARCH + 1):
		var dot := Vector2.ZERO
		for j in length:
			dot += bands[start + j] * shape[j]
		var correlation := 0.5 * (dot.x / sqrt(maxf(power.x, 0.0000000001)) + dot.y / sqrt(maxf(power.y, 0.0000000001)))
		var shift := step - SEARCH
		# Prefer nearby matches when the kick has several similar cycles.
		# The observed median accounts for a different drum on alternate beats.
		var score := correlation
		if is_finite(prior):
			score -= 0.04 * ((shift - prior) / 16.0) ** 2
		if score > best:
			best = score
			result = Vector2(shift, correlation)
		if step < 2 * SEARCH:
			power += bands[start + length] * bands[start + length] - bands[start] * bands[start]
			start += 1
	return result
