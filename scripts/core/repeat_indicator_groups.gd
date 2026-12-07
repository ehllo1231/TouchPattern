extends RefCounted

const MAX_LIGHTS := 3


# JSON stores just a phrase-local group number on each selected note, including
# the last one. Compute the visible count for each selected note in beat order.
static func remaining_counts(notes: Array) -> Dictionary[int, int]:
	var result: Dictionary[int, int] = {}
	for run: Array in runs(notes):
		for position in run.size():
			result[run[position]] = mini(run.size() - 1 - position, MAX_LIGHTS)
	return result


static func validate(notes: Array) -> String:
	for note: Dictionary in notes:
		if note.has("repeat_group"):
			var id: Variant = note.repeat_group
			if not (id is int or id is float) or not is_finite(id) or id != int(id) or id <= 0:
				return "연타 그룹 번호는 양의 정수여야 해요."
	var seen := {}
	for run: Array in runs(notes):
		var id := int(notes[run[0]].repeat_group)
		if run.size() < 2 or seen.has(id):
			return "같은 연타 그룹에는 같은 칸의 연속된 노트가 두 개 이상 필요해요."
		seen[id] = true
	return ""


static func can_group(notes: Array, indices: Array) -> bool:
	if indices.size() < 2:
		return false
	var cell := -1
	var first := INF
	var last := -INF
	var selected := {}
	for index: int in indices:
		if index < 0 or index >= notes.size() or selected.has(index):
			return false
		var note: Dictionary = notes[index]
		if cell >= 0 and int(note.cell) != cell:
			return false
		cell = int(note.cell)
		first = minf(first, note.beat)
		last = maxf(last, note.beat)
		selected[index] = true
	for i in notes.size():
		var note: Dictionary = notes[i]
		if int(note.cell) == cell and note.beat >= first and note.beat <= last and not selected.has(i):
			return false
	return true


static func apply_group(notes: Array, indices: Array) -> bool:
	if not can_group(notes, indices):
		return false
	var previous_id := int(notes[indices[0]].get("repeat_group", 0))
	if previous_id > 0 and indices.all(func(i: int) -> bool: return notes[i].get("repeat_group") == previous_id):
		if notes.filter(func(note: Dictionary) -> bool: return note.get("repeat_group") == previous_id).size() == indices.size():
			return false
	var id := _unused_id(notes)
	for i: int in indices:
		notes[i].repeat_group = id
	repair(notes)
	return true


static func clear_groups(notes: Array, indices: Array) -> bool:
	var groups := {}
	for i: int in indices:
		if i >= 0 and i < notes.size() and notes[i].has("repeat_group"):
			groups[int(notes[i].repeat_group)] = true
	if groups.is_empty():
		return false
	for note: Dictionary in notes:
		if groups.has(int(note.get("repeat_group", 0))):
			note.erase("repeat_group")
	return true


# A new, unmarked note can split an existing group. Preserve each contiguous
# fragment with at least two members, including when regrouping a selection.
static func repair(notes: Array) -> void:
	var seen := {}
	for run: Array in runs(notes):
		var id := int(notes[run[0]].repeat_group)
		if run.size() == 1:
			notes[run[0]].erase("repeat_group")
		elif seen.has(id):
			var new_id := _unused_id(notes)
			for i: int in run:
				notes[i].repeat_group = new_id
		else:
			seen[id] = true


static func _unused_id(notes: Array) -> int:
	var used := {}
	for note: Dictionary in notes:
		if note.has("repeat_group"):
			used[int(note.repeat_group)] = true
	var id := 1
	while used.has(id):
		id += 1
	return id


# Each contiguous same-tile group is an array of indices into the original
# notes, sorted by beat. Input order is preserved in the chart.
static func runs(notes: Array) -> Array:
	var runs := []
	if not notes.any(func(note: Dictionary) -> bool: return note.has("repeat_group")):
		return runs
	var lanes := [[], [], [], []]
	for i in notes.size():
		lanes[int(notes[i].cell)].append(i)
	for lane: Array in lanes:
		lane.sort_custom(func(a: int, b: int) -> bool: return float(notes[a].beat) < float(notes[b].beat))
		var previous_id := 0
		var run: Array
		for i: int in lane:
			var id := int(notes[i].get("repeat_group", 0))
			if id != 0:
				if id != previous_id:
					run = []
					runs.append(run)
				run.append(i)
			previous_id = id
	return runs
