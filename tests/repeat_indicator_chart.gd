extends SceneTree

const Groups := preload("res://scripts/core/repeat_indicator_groups.gd")

var checks := 0
var failures := 0


func check(condition: bool, description: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error(description)


func _initialize() -> void:
	var chart: Dictionary = TouchChart.read(TouchChart.SAMPLE).chart
	var notes: Array = chart.phrases[0].notes
	var legacy := notes.duplicate(true)
	check(Groups.remaining_counts(notes).is_empty() and Groups.remaining_counts(notes, false).is_empty() and notes == legacy, "Unmarked legacy notes have no lights or metadata changes in either mode")
	notes.clear()
	# Deliberately unsorted on disk, including a simultaneous note on another tile.
	for beat in [0.75, 0.25, 1.0, 0.0, 0.5]:
		notes.append({"beat": beat, "cell": 1})
	notes.append({"beat": 0.5, "cell": 3})
	notes.append({"beat": 0.75, "cell": 3})
	notes.append({"beat": 1.25, "cell": 3})
	check(not Groups.apply_group(notes, []), "An empty selection cannot add a mark")
	check(Groups.apply_group(notes, [7]), "A single selected note can be marked")
	check(Groups.remaining_counts(notes) == {7: 1} and Groups.remaining_counts(notes, false) == {7: 0}, "An authored single stays marked in both modes and no neighbors are marked")
	check(not Groups.apply_group(notes, [7]), "Re-applying a single mark is a no-op")
	check(not Groups.apply_group(notes, [3, 1, 5]), "Cannot mix tiles in a repeat")
	check(not Groups.apply_group(notes, [3, 4]), "Cannot skip an intervening note on the same tile")
	check(Groups.apply_group(notes, [2, 3, 0, 1, 4]), "Unsorted selections can form a five-note run")
	check(Groups.apply_group(notes, [6, 5]), "A simultaneous run on another tile is independent")
	var counts := Groups.remaining_counts(notes)
	var expected := [2, 4, 1, 4, 3, 2, 1, 1]
	var future_counts := Groups.remaining_counts(notes, false)
	var expected_future := [1, 3, 0, 4, 2, 1, 0, 0]
	for i in notes.size():
		check(counts[i] == expected[i], "Countdown at note %d" % i)
		check(future_counts[i] == expected_future[i], "Upcoming-hit countdown at note %d" % i)
	check(not Groups.apply_group(notes, [3, 1, 4, 0, 2]), "Re-applying the identical group is a no-op")
	var path := "user://tests/repeat_indicator_%d.json" % OS.get_process_id()
	check(TouchChart.write(chart, TouchChart.SAMPLE, path).is_empty(), "Valid groups save as version 1")
	var saved := TouchChart.read(path)
	check(saved.error.is_empty() and Groups.remaining_counts(saved.chart.phrases[0].notes) == counts and Groups.remaining_counts(saved.chart.phrases[0].notes, false) == future_counts, "Version 1 JSON round trips both singleton and multi-note annotations for either display mode")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))

	var previous_sizes := Groups.group_sizes(notes)
	notes.append({"beat": 0.375, "cell": 1})
	Groups.repair(notes, previous_sizes)
	check(not notes.back().has("repeat_group") and notes[3].repeat_group != notes[4].repeat_group, "An inserted unmarked note splits a repeat without joining it")
	counts = Groups.remaining_counts(notes)
	check(counts[3] == 2 and counts[4] == 3, "Both valid fragments retain their markers")
	previous_sizes = Groups.group_sizes(notes)
	notes.remove_at(1)
	Groups.repair(notes, previous_sizes)
	check(not notes[2].has("repeat_group") and Groups.validate(notes).is_empty(), "Deleting a member removes an orphaned marker")
	check(Groups.clear_groups(notes, [4]) and not notes[5].has("repeat_group"), "Selecting one member clears its complete group")
	check(not Groups.clear_groups(notes, [4]) and notes[0].has("repeat_group"), "Clearing a group leaves other groups intact")
	check(Groups.remaining_counts(notes).get(6) == 1 and Groups.clear_groups(notes, [6]) and not notes[6].has("repeat_group"), "An intentional singleton survives nearby edits and can be cleared independently")

	notes.clear()
	for i in 6:
		notes.append({"beat": i / 4.0, "cell": 3, "repeat_group": 1})
	check(Groups.apply_group(notes, [2, 3]), "Re-selecting part of a group changes its boundaries")
	check(Groups.runs(notes) == [[0, 1], [2, 3], [4, 5]] and Groups.validate(notes).is_empty(), "Regrouping preserves both untouched fragments, each with its own ID")
	check(Groups.apply_group(notes, [2]) and notes[2].has("repeat_group") and not notes[3].has("repeat_group"), "Extracting one note from a pair keeps only the explicitly selected single marked")
	notes.assign([{"beat": 0, "cell": 0, "repeat_group": 1}, {"beat": 0.5, "cell": 0, "repeat_group": 1}])
	for invalid in [null, "1", true, 0, 1.25, -1]:
		notes[0].repeat_group = invalid
		check(not TouchChart.validate(chart).is_empty(), "Reject invalid repeat group number %s" % str(invalid))
	notes[0].repeat_group = 1
	notes.append({"beat": 0.25, "cell": 0})
	check(not TouchChart.validate(chart).is_empty(), "Reject disconnected groups on load")
	notes[2].repeat_group = 1
	notes[2].cell = 2
	check(not TouchChart.validate(chart).is_empty(), "Reject groups spanning multiple tiles")
	print("Repeat indicator chart: %d checks, %d failures" % [checks, failures])
	quit(0 if failures == 0 else 1)
