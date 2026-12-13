extends SceneTree

var checks := 0
var failures := 0
var maker := ChartMaker.new()
var timeline := maker.timeline


func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(message)


# Use the actual ruler and lane hit areas, independent of the window width.
func mouse(beat: float, cell: int, pressed := true, button := MOUSE_BUTTON_LEFT) -> void:
	var width := (timeline.size.x - timeline.LEFT - 16.0) / float(timeline.phrase.length_beats)
	var y := 20.0 if cell < 0 else timeline.TOP + (cell + 0.5) * timeline._row_height()
	var event := InputEventMouseButton.new()
	event.position = Vector2(timeline.LEFT + width * beat, y)
	event.button_index = button
	event.pressed = pressed
	timeline._gui_input(event)


func drag(start: float, end: float) -> void:
	mouse(start, -1)
	mouse(end, -1, false)


func has_note(beat: float, cell: int) -> bool:
	for note: Dictionary in timeline.phrase.notes:
		if int(note.cell) == cell and absf(float(note.beat) - beat) < 0.000001:
			return true
	return false


func check_scrolling() -> void:
	maker._new_chart()
	maker.length_spin.value = 16.0
	timeline.snap = 8
	await process_frame
	await process_frame
	var scroll := timeline.get_parent() as ScrollContainer
	scroll.scroll_horizontal = 960
	await process_frame
	check(scroll.scroll_horizontal == 960, "Long patterns can scroll to later beats")
	mouse(7.8, 0)
	drag(7.8, 9.0)
	check(timeline.phrase.notes.is_empty() and not timeline.phrase.has("triplets"), "Pinned lane labels block hidden cells and ruler clicks")
	drag(10.5, 12.5)
	mouse(11.3, 0)
	check(has_note(10.5 + 2.0 / 3.0, 0), "The visible ruler and note cells agree after scrolling")
	drag(9.0, 9.125)
	for i in 3:
		mouse(9.0 + (i + 0.5) / 24.0, 2)
	maker.repeat_mode.button_pressed = true
	for i in 3:
		mouse(9.0 + (i + 0.5) / 24.0, 2)
	maker.repeat_apply.pressed.emit()
	check(timeline.repeat_counts == {0: 3, 1: 2, 2: 1}, "Three narrow adjacent notes remain independently selectable")
	maker.repeat_mode.button_pressed = false
	await process_frame
	mouse(9.0625, 2)
	check(has_note(9.0, 2) and not has_note(9.0 + 1.0 / 24, 2) and has_note(9.0 + 2.0 / 24, 2), "Removing the middle hit keeps both neighbors")


func _run() -> void:
	root.size = Vector2i(1100, 900)
	maker.theme = AppStyle.make_theme()
	root.add_child(maker)
	maker.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	await process_frame
	var original: Array = timeline.phrase.notes.duplicate(true)
	drag(0.5, 0.5)
	check(not maker.dirty, "A ruler click does not edit the chart")
	mouse(0, -1)
	var key := InputEventKey.new()
	key.pressed = true
	key.keycode = KEY_ESCAPE
	timeline._input(key)
	mouse(2, -1, false)
	check(not maker.dirty, "Escape cancels a pending drag")
	drag(4, 2)
	drag(0, 0.5)
	drag(1, 2)
	check(maker.dirty and timeline.phrase.notes == original, "Adding local grids neither generates nor quantizes notes")
	check(timeline.phrase.triplets.size() == 3 and timeline.phrase.triplets[2].start_beat == 2, "Adjacent and reverse drags produce ordered sections")
	drag(0.5, 1.5)
	check(timeline.phrase.triplets.size() == 3 and timeline.phrase.notes == original, "Overlapping edits preserve all previous triplets")
	maker._new_chart()
	maker.bpm_spin.value = 120
	drag(0, 0.5)
	drag(1, 2)
	drag(2, 4)
	check(timeline.phrase.notes.is_empty(), "A new triplet starts with all three cells empty")
	mouse(0.23, 0)
	mouse(0.42, 0)
	mouse(0.69, 3)
	mouse(0.95, 2)
	check(has_note(1.0 / 6, 0) and has_note(1.0 / 3, 0) and not has_note(0, 0), "Half-beat triplets allow a rest before the last two hits")
	check(has_note(0.5, 3) and has_note(0.75, 2), "Ordinary snap resumes exactly at the end")
	mouse(1.12, 1)
	mouse(1.77, 1)
	mouse(1.77, 2)
	check(has_note(1, 1) and has_note(5.0 / 3, 1) and has_note(5.0 / 3, 2) and timeline.phrase.notes.size() == 7, "A one-beat triplet supports a skipped middle and final chord")
	mouse(2.05, 3)
	mouse(3.01, 3)
	mouse(3.99, 3)
	check(has_note(2, 3) and has_note(8.0 / 3, 3) and has_note(10.0 / 3, 3), "Two-beat triplets cross the inner downbeat")
	timeline.snap = 8
	mouse(0.69, 1)
	mouse(1.54, 0)
	check(has_note(0.625, 1) and has_note(4.0 / 3, 0), "Changing global snap leaves local grids intact")
	mouse(1.54, 0)
	check(not has_note(4.0 / 3, 0), "A second click removes only the chosen note")
	maker.repeat_mode.button_pressed = true
	mouse(0.25, 0)
	mouse(0.42, 0)
	maker.repeat_apply.pressed.emit()
	mouse(0.25, -1, true, MOUSE_BUTTON_RIGHT)
	check(timeline.repeat_counts.size() == 2 and timeline.phrase.triplets.size() == 3, "Repeat editing selects triplet notes without editing the grid")
	maker.repeat_mode.button_pressed = false
	maker.rest_check.button_pressed = true
	mouse(1.55, 0)
	mouse(1.55, -1, true, MOUSE_BUTTON_RIGHT)
	check(not has_note(4.0 / 3, 0) and timeline.phrase.triplets.size() == 3, "Rest locks both notes and ruler")
	maker.rest_check.button_pressed = false
	maker.length_spin.value = 3.75
	check(timeline.phrase.length_beats == 4, "Shortening cannot silently truncate a triplet")
	maker._add_phrase(2)
	check(not timeline.phrase.has("triplets"), "A different phrase has an independent grid")
	drag(0, 1)
	maker._select_phrase(0, true)
	check(timeline.phrase.triplets.size() == 3, "The response uses the same grid as the demonstration")
	var path := "user://tests/triplets_%d.json" % OS.get_process_id()
	maker._save_to(path)
	check(not maker.dirty and maker._load_chart(path) and timeline.phrase.triplets.size() == 3 and maker.chart.phrases[1].triplets.size() == 1, "Populated and empty grids survive a JSON round trip")
	var session := RhythmSession.new(maker.chart)
	check(absf(session.demo_times[0] - (2.0 + 1.0 / 12)) < 0.000001 and absf(session.notes[0].time - (4.0 + 1.0 / 12)) < 0.000001, "Both sessions use the exact saved beat at 120 BPM")
	session.auto_play(100)
	check(session.counts.PERFECT == 11 and session.counts.MISS == 0, "AUTO plays only the authored notes, including the chord")
	var saved: Array = timeline.phrase.notes.duplicate(true)
	mouse(0.1, -1, true, MOUSE_BUTTON_RIGHT)
	check(maker.dirty and timeline.phrase.triplets.size() == 2 and timeline.phrase.notes == saved and timeline.repeat_counts.size() == 2, "Removing a bracket preserves all notes and repeat groups")
	mouse(0.2, 0)
	check(not has_note(1.0 / 6, 0) and has_note(1.0 / 3, 0), "A preserved off-grid note can be clicked and removed")
	mouse(1.5, -1, true, MOUSE_BUTTON_RIGHT)
	mouse(3.5, -1, true, MOUSE_BUTTON_RIGHT)
	check(not timeline.phrase.has("triplets"), "Removing the last triplet returns the legacy phrase shape")
	drag(0, 4)
	mouse(1.5, 0)
	mouse(3.5, 0)
	check(has_note(4.0 / 3, 0) and has_note(8.0 / 3, 0), "A whole four-beat selection splits into three equal intervals")
	var malformed := maker.chart.duplicate(true)
	for data in [false, [42], [{}], [{"start_beat": -1, "end_beat": 1}], [{"start_beat": 1, "end_beat": 1}], [{"start_beat": 3, "end_beat": 5}], [{"start_beat": 1, "end_beat": 3}, {"start_beat": 2, "end_beat": 4}]]:
		malformed.phrases[0].triplets = data
		check(not TouchChart.validate(malformed).is_empty(), "Reject invalid triplet metadata: " + str(data))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	await check_scrolling()
	maker.queue_free()
	await process_frame
	print("Triplet editor: %d checks, %d failures" % [checks, failures])
	quit(0 if failures == 0 else 1)
