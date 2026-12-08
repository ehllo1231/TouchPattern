extends SceneTree

var checks := 0
var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func check(condition: bool, description: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error(description)


func click(timeline: PatternTimeline, beat: float, cell: int) -> void:
	var beat_width := (timeline.size.x - timeline.LEFT - 16.0) / float(timeline.phrase.length_beats)
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = true
	event.position = Vector2(timeline.LEFT + beat * beat_width + 5.0, timeline.TOP + (cell + 0.5) * timeline._row_height())
	timeline._gui_input(event)


func _run() -> void:
	root.size = Vector2i(960, 740)
	var maker := ChartMaker.new()
	maker.theme = AppStyle.make_theme()
	maker.playtest.gui_layout_path = "user://tests/repeat_editor_layout_%d.tres" % OS.get_process_id()
	root.add_child(maker)
	maker.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	maker._new_chart()
	await process_frame
	var timeline := maker.timeline
	for beat: float in [0.0, 0.25, 0.5, 0.75]:
		click(timeline, beat, 1)
	click(timeline, 0.25, 2)
	check(timeline.phrase.notes.size() == 5 and timeline.repeat_counts.is_empty(), "Default timeline clicks still add ordinary unmarked notes")
	maker.repeat_mode.button_pressed = true
	await process_frame
	check(maker.repeat_apply.is_visible_in_tree() and maker.repeat_apply.disabled, "Repeat editing exposes actions before a selection")
	check(maker.repeat_mode.get_parent().get_parent().get_combined_minimum_size().x <= 912, "All repeat actions fit on the transport at the minimum editor width")
	click(timeline, 0.0, 1)
	click(timeline, 0.5, 1)
	check(maker.repeat_apply.disabled, "Skipping a same-lane note cannot create a group")
	click(timeline, 0.25, 1)
	click(timeline, 0.25, 2)
	check(maker.repeat_apply.disabled, "Mixed lanes cannot be grouped")
	click(timeline, 0.25, 2)
	click(timeline, 0.75, 1)
	check(not maker.repeat_apply.disabled and timeline.phrase.notes.size() == 5, "Selecting notes out of order preserves the authored notes")
	maker.repeat_apply.pressed.emit()
	var counts: Array = []
	for index in timeline.phrase.notes.size():
		if timeline.repeat_counts.has(index):
			counts.append(timeline.repeat_counts[index])
	check(counts == [4, 3, 2, 1] and timeline.repeat_selection.is_empty(), "Timeline includes the current hit and displays 4, 3, 2, 1 on a four-hit group")
	click(timeline, 0.25, 1)
	click(timeline, 0.5, 1)
	maker.repeat_apply.pressed.emit()
	check(timeline.repeat_counts.size() == 2, "Applying a new selection changes an existing group")
	var path := "user://tests/repeat_editor_%d.json" % OS.get_process_id()
	maker._save_to(path)
	check(not maker.dirty and maker._load_chart(path) and timeline.repeat_counts.size() == 2, "Saved groups reopen with their display counts")
	maker.repeat_mode.button_pressed = false
	check(timeline.repeat_counts.size() == 2 and not maker.repeat_clear.visible, "Marked notes stay legible during ordinary editing")
	maker.repeat_mode.button_pressed = true
	click(timeline, 0.5, 1)
	check(not maker.repeat_clear.disabled, "The final one-star note can clear its group")
	click(timeline, 1.5, 1)
	check(maker.repeat_clear.disabled and timeline.repeat_selection.is_empty() and not maker.dirty, "Clicking a rest clears selection without changing the chart")
	click(timeline, 0.5, 1)
	maker.repeat_clear.pressed.emit()
	check(maker.dirty and timeline.repeat_counts.is_empty() and timeline.phrase.notes.size() == 5, "Removing a group retains its notes and marks the document dirty")
	click(timeline, 0.0, 1)
	maker._add_phrase(2.0)
	check(timeline.repeat_selection.is_empty() and maker.repeat_apply.disabled, "Changing phrases discards stale note indices")
	maker._toggle_note(0.125, 3)
	maker._toggle_note(0.1875, 3)
	click(timeline, 0.125, 3)
	click(timeline, 0.1875, 3)
	check(not maker.repeat_apply.disabled, "Drawn off-grid notes can be selected even if both occupy one snap interval")
	maker.repeat_apply.pressed.emit()
	click(timeline, 0.125, 3)
	maker.rest_check.button_pressed = true
	check(maker.repeat_mode.disabled and timeline.repeat_selection.is_empty() and timeline.repeat_counts.is_empty(), "Resting phrases hide and disable repeat editing")
	maker.rest_check.button_pressed = false
	check(timeline.repeat_counts.size() == 2, "Unresting a phrase restores the saved groups")
	maker.repeat_mode.button_pressed = false
	maker._toggle_note(0.125, 3)
	check(timeline.repeat_counts.is_empty() and TouchChart.validate(maker.chart).is_empty(), "Ordinary deletion repairs the group and leaves a saveable chart")
	maker.repeat_mode.button_pressed = true
	click(timeline, 0.1875, 3)
	check(not maker.repeat_apply.disabled, "A single selected note can be marked")
	maker.repeat_apply.pressed.emit()
	maker._save_to(path)
	maker._load_chart(path)
	maker._select_phrase(1)
	check(timeline.repeat_counts == {0: 1} and not maker.dirty, "An explicitly marked single note reopens with one star")
	click(timeline, 0.1875, 3)
	var layout := GuiLayout.new()
	layout.repeat_absorb_enabled = false
	layout.repeat_include_current = false
	check(ResourceSaver.save(layout, maker.playtest.gui_layout_path) == OK, "Save future-only display settings")
	await create_timer(0.4).timeout
	check(timeline.repeat_counts == {0: 0} and not maker.dirty, "A layout change updates the idle chart timeline without editing its data")
	check(timeline.repeat_selection == [0] and not maker.repeat_clear.disabled, "A zero-star single retains its selection and clear action")
	layout.repeat_absorb_enabled = true
	check(ResourceSaver.save(layout, maker.playtest.gui_layout_path) == OK, "Save absorption with the previous future-only preference")
	await create_timer(0.4).timeout
	check(timeline.repeat_counts == {0: 1} and timeline.repeat_selection == [0], "Absorption counts the departing star at the onset and preserves the selection")
	maker.repeat_clear.pressed.emit()
	check(timeline.repeat_counts.is_empty() and timeline.phrase.notes.size() == 1, "Clearing the annotation preserves its note")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(maker.playtest.gui_layout_path))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	maker.queue_free()
	await process_frame
	print("Repeat indicator editor: %d checks, %d failures" % [checks, failures])
	quit(0 if failures == 0 else 1)
