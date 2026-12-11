extends SceneTree

var checks := 0
var failures := 0


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(message)


func at_beat(maker: ChartMaker, beat: float) -> void:
	maker.clock._begin_silent_tail(TouchChart.beat_to_seconds(maker.chart, beat))
	maker._process(0.0)


func run() -> void:
	root.size = Vector2i(1100, 900)
	var maker := ChartMaker.new()
	maker.theme = AppStyle.make_theme()
	root.add_child(maker)
	maker.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	await process_frame
	var window := maker.playtest_window
	var game := maker.playtest
	check(window.visible and game.get_window() == window and not maker.clock.running and game.state == "ready", "Opening the maker also opens an idle playtest window")
	if DisplayServer.has_feature(DisplayServer.FEATURE_SUBWINDOWS):
		check(not window.is_embedded() and window.get_window_id() != root.get_window_id(), "The playtest is a separate native window")
		var work := DisplayServer.screen_get_usable_rect(root.current_screen)
		var editor_rect := Rect2i(root.position, root.size)
		var game_rect := Rect2i(window.position, window.size)
		check(game_rect.size.y == editor_rect.size.y, "The companion opens at the editor's height (game=%d, editor=%d)" % [game_rect.size.y, editor_rect.size.y])
		check(game_rect.position.y == editor_rect.position.y, "The companion and editor open aligned at the top")
		if work.size.x >= editor_rect.size.x + game_rect.size.x + 48:
			check(work.encloses(game_rect) and not editor_rect.intersects(game_rect), "The companion opens alongside the editor on its monitor")
	check(game.clock == maker.clock and not game.is_processing(), "One audio clock drives both windows")
	var claps: Array[StringName] = []
	game.note_sounds.played.connect(func(source: StringName) -> void: claps.append(source))
	# Use an unsaved note and out-of-order sections so file reloads and index-based starts fail visibly.
	maker._new_chart()
	var later := {"show_beat": 12.0, "response_beat": 14.0, "length_beats": 2.0, "notes": [{"beat": 0.0, "cell": 3}]}
	maker.chart.phrases = [later, maker.chart.phrases[0]]
	maker.selected = 1
	maker._refresh()
	maker._toggle_note(0, 1)
	maker.playtest.offset_ms = 0.0
	game.av_offset_ms = 80.0
	maker._listen()
	check(maker.chart_path.is_empty() and game.state == "playing" and game.session == maker._preview_session and game.session.notes.size() == 1, "Section listening starts the visible game from the unsaved selected section")
	at_beat(maker, 4.0)
	check(game.demo_pad._glow[1] > 0.99 and maker.preview_pad._glow[1] > 0.9 and game._visual_phase == "demo", "The same unsaved note flashes in both views")
	at_beat(maker, 8.0)
	var key := InputEventKey.new()
	key.keycode = KEY_I
	key.pressed = true
	window.push_input(key)
	check(game.session.counts.PERFECT == 1 and game.input_pad.feedback.kinds[1] == "PERFECT", "Manual keyboard input in the second window is judged against the editor clock")
	game._notification(MainLoop.NOTIFICATION_APPLICATION_FOCUS_OUT)
	check(maker.clock.running and game.state == "playing", "Changing focus cannot independently pause the playtest")
	maker._stop_preview()
	var frozen := game.input_pad._glow.duplicate()
	game.input_pad._process(0.5)
	check(window.visible and not maker.clock.running and not game.input_pad.interactive and game.input_pad._glow == frozen, "Stop freezes the visible playtest and disables input")
	window.close_requested.emit()
	check(not window.visible and maker.is_inside_tree(), "Closing the companion leaves the editor open")
	maker._select_phrase(0)
	maker.auto_mode_check.button_pressed = true
	maker._listen(true)
	check(window.visible and game.session.notes.size() == 1 and game.session.score == 0 and game.hud.auto_badge.visible, "Starting elsewhere reopens the same window and resets the run")
	at_beat(maker, 12.0)
	check(game._visual_phrase == 0 and game.demo_pad._glow[3] > 0.99 and maker.selected == 0, "A new start uses the newly selected section")
	at_beat(maker, 14.0)
	check(game.session.counts.PERFECT == 1 and not game.input_pad.interactive, "AUTO judges the current response at its authored time")
	at_beat(maker, 16.1)
	check(not maker.clock.running and game.state == "paused" and window.visible and game.progress.value == 100.0, "The editor and playtest stop at the same natural endpoint")
	maker._select_phrase(1)
	maker._listen(true)
	at_beat(maker, 12.0)
	check(game.session.notes.size() == 2 and game.session.counts.PERFECT == 1 and game._visual_phrase == maker.selected and maker.selected == 0, "Continuous listening follows the next section without resetting the score")
	maker.auto_mode_check.button_pressed = false
	check(game.input_pad.interactive and not game.hud.auto_badge.visible and maker.clock.running, "AUTO can change during listening without moving the transport")
	maker._toggle_note(0.5, 2)
	check(not maker.clock.running and game.state == "paused", "Editing a note stops both views")
	maker._new_chart()
	maker.bpm_spin.value = 240
	maker.show_spin.value = 0
	maker.length_spin.value = 1
	maker._toggle_note(0.0, 2)
	maker.auto_mode_check.button_pressed = true
	maker._listen()
	var deadline := Time.get_ticks_msec() + 4000
	while maker.clock.running and Time.get_ticks_msec() < deadline:
		await process_frame
	check(not maker.clock.running and window.visible and game.session.counts.PERFECT == 1, "Real audio playback advances AUTO and stops both views at the selected boundary")
	check(claps.is_empty(), "The linked game does not play a second copy of the editor's note sounds")
	await check_preview_transport(maker)
	check_paused_note_edits(maker, false)
	check_paused_note_edits(maker, true)
	check_rest_pattern(maker)
	check_authored_warning(maker)
	await check_repeat_seeks(maker)
	await check_demo_glow(maker)
	maker.queue_free()
	await process_frame
	check(not is_instance_valid(window), "Closing the maker releases its companion")
	await create_timer(0.2).timeout
	print("Linked playtest: %d checks, %d failures" % [checks, failures])
	quit(0 if failures == 0 else 1)


func check_preview_transport(maker: ChartMaker) -> void:
	maker._new_chart()
	maker.bpm_spin.value = 120.0
	maker.show_spin.value = 0.0
	maker._toggle_note(0.0, 0)
	maker._add_phrase()
	maker._toggle_note(0.0, 1)
	maker._select_phrase(0)
	maker.auto_mode_check.button_pressed = true
	var button := maker.preview_transport_button
	var game := maker.playtest
	maker._listen()
	var section := game.session
	var section_end := maker._preview_end
	var pause_hint := button.tooltip_text
	await create_timer(0.35).timeout
	button.pressed.emit()
	var paused := maker.clock.seconds()
	var playhead := maker.timeline.playhead
	check(paused > 0.1 and not maker.clock.running and game.state == "paused" and button.is_visible_in_tree() and not button.disabled, "The section transport pauses audio and the linked game while staying available to resume")
	check(not button.tooltip_text.is_empty() and button.tooltip_text != pause_hint, "The transport describes the resume action while frozen")
	await create_timer(0.15).timeout
	check(maker.clock.seconds() == paused and maker.timeline.playhead == playhead and not game.input_pad.interactive, "Audio position and the playhead remain fixed while paused")
	button.pressed.emit()
	await create_timer(0.15).timeout
	check(maker.clock.running and maker.clock.seconds() > paused and game.state == "playing", "The same button continues actual audio from the frozen position")
	check(button.tooltip_text == pause_hint, "Resuming restores the pause action on the same button")
	check(game.session == section and not maker._preview_continuous and maker._preview_end == section_end, "Resuming section listening retains its session and selected boundary")
	at_beat(maker, 8.1)
	check(not maker.clock.running and not maker._preview_paused, "A resumed section ends normally before the following phrase")

	maker._listen(true)
	at_beat(maker, 8.25)
	var continuous := game.session
	var score := continuous.score
	button.pressed.emit()
	button.pressed.emit()
	check(score > 0 and game.session == continuous and game.session.score == score and maker._preview_continuous and maker.selected == 1, "Pausing after a continuous phrase transition keeps its selection and earlier judgments")
	at_beat(maker, 12.25)
	check(continuous.counts.PERFECT == 2, "AUTO judges the next response once after resuming")
	button.pressed.emit()
	maker._select_phrase(0)
	check(not maker._preview_paused and not maker.clock.running, "Explicit selection clears the old paused position")
	button.pressed.emit()
	check(maker.clock.running and game.session != continuous and is_zero_approx(maker.clock._origin_seconds), "From idle the transport starts at the newly selected first phrase")
	maker._stop_preview()


func check_paused_note_edits(maker: ChartMaker, continuous: bool) -> void:
	var path := "user://tests/paused_notes_%d.json" % OS.get_process_id()
	maker._new_chart()
	maker.bpm_spin.value = 120
	maker.show_spin.value = 0
	maker._toggle_note(0.0, 0)
	maker._toggle_note(1.0, 1)
	maker._add_phrase()
	maker._toggle_note(0.0, 3)
	maker._select_phrase(0)
	maker._save_to(path)
	maker.auto_mode_check.button_pressed = false
	maker.playtest.offset_ms = 0.0
	maker._listen(continuous)
	at_beat(maker, 4.16)
	maker.playtest._press(0)
	maker.auto_mode_check.button_pressed = true
	at_beat(maker, 4.5)
	maker.preview_transport_button.pressed.emit()
	var held := maker.clock.seconds()
	var playhead := maker.timeline.playhead
	var score := maker.playtest.session.score
	var end := maker._preview_end
	check(score == 700 and maker.playtest.session.counts.GOOD == 1, "A manually judged GOOD precedes the paused edit")
	maker.timeline.note_toggled.emit(1.0, 1)
	maker.timeline.note_toggled.emit(2.0, 2)
	check(not maker.clock.running and maker._preview_paused and is_equal_approx(maker.timeline.playhead, playhead), "Adding and removing notes in a held pattern preserves its playhead")
	if continuous:
		maker._save()
		check(not maker.dirty and maker._preview_paused and is_equal_approx(maker.timeline.playhead, playhead), "Saving changes to the open chart keeps the preview paused at the same beat")
	maker.preview_transport_button.pressed.emit()
	check(maker.clock.running and is_equal_approx(maker.clock._origin_seconds, held), "Edited notes resume from the instant held before the edits")
	check(maker._preview_continuous == continuous and maker._preview_end == end and maker.playtest.session.score == score, "The edited preview retains its original mode, boundary and earned judgment")
	var auto_claps := maker._auto_claps.times
	check(not auto_claps.has(TouchChart.beat_to_seconds(maker.chart, 5)) and auto_claps.has(TouchChart.beat_to_seconds(maker.chart, 6)), "The clap schedule follows the removed and added responses after resuming")
	at_beat(maker, 5.10)
	check(maker.playtest.session.score == score, "The deleted future response is silent to AUTO")
	at_beat(maker, 6.10)
	check(maker.playtest.session.counts.PERFECT == 1 and maker.playtest.session.counts.GOOD == 1 and maker.playtest.session.score == score + 1000, "The added response is judged once and the earlier manual grade survives")
	maker._stop_preview()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


func check_repeat_seeks(maker: ChartMaker) -> void:
	var path := "user://tests/playtest_repeat_layout_%d.tres" % OS.get_process_id()
	var game := maker.playtest
	game.gui_layout_path = path
	var legacy := GuiLayout.new()
	legacy.repeat_absorb_enabled = false
	check(ResourceSaver.save(legacy, path) == OK, "Start with the inclusive fade layout")
	game.apply_gui_layout(legacy)
	maker._new_chart()
	maker.bpm_spin.value = 120
	maker.show_spin.value = 0
	maker.chart.phrases[0].notes = [
		{"beat": 0, "cell": 1, "repeat_group": 1}, {"beat": 0.25, "cell": 1, "repeat_group": 1},
		{"beat": 0.5, "cell": 1, "repeat_group": 1}, {"beat": 0.75, "cell": 1, "repeat_group": 1},
		{"beat": 0.5, "cell": 2, "repeat_group": 2}, {"beat": 0.5, "cell": 3}]
	maker._add_phrase(2)
	maker._toggle_note(0, 1)
	maker._select_phrase(0)
	var lights := game.repeat_indicators
	maker._listen(true)
	at_beat(maker, 0.625)
	check(lights.capacities[1] == 4 and lights.remaining_counts[1] == 2, "Linked listening displays the current and last hit after skipping two demo onsets")
	var session := game.session
	var editor := GuiEditor.new()
	editor.layout_path = path
	root.add_child(editor)
	editor.repeat_mode_select.select(1)
	editor.repeat_mode_select.item_selected.emit(1)
	editor.repeat_count_select.select(1)
	editor.repeat_count_select.item_selected.emit(1)
	check(game.gui_layout.repeat_orientation == HORIZONTAL and game.gui_layout.repeat_include_current, "Editing a layout previews it locally before saving")
	editor.save_button.pressed.emit()
	await create_timer(0.4).timeout
	game.advance_to(TouchChart.beat_to_seconds(maker.chart, 0.625))
	var tile := game.demo_pad.cell_rect(1)
	var survivor := lights.slot_center(1, lights.capacities[1], 0)
	check(game.session == session and maker.clock.running and game.gui_layout.repeat_orientation == VERTICAL, "The linked game receives the new axis during playback without restarting")
	check(lights.capacities[1] == 3 and lights.remaining_counts[1] == 1 and survivor.x > tile.end.x and survivor.y > tile.get_center().y, "Future-only mode centers a three-star row for four hits and extinguishes the top stars first")
	check(maker.timeline.repeat_counts[2] == 1 and maker.timeline.repeat_counts[4] == 0 and not maker.timeline.repeat_counts.has(5), "The chart editor follows the saved mode while preserving marked zeros and unmarked notes")
	maker.tabs.current_tab = 1
	maker.effects.track.seek_requested.emit(0.25)
	at_beat(maker, 0.375)
	check(maker.clock.running and lights.remaining_counts[1] == 2, "Seeking backward during listening restores the earlier future-only count")
	at_beat(maker, 8.1)
	check(maker.selected == 1 and lights.capacities.count(0) == 4, "Continuous listening clears repeat lights on the next unmarked phrase")
	maker._stop_preview()
	maker.effects.track.seek_requested.emit(0.5)
	check(game.state == "paused" and lights.remaining_counts[1] == 1 and lights.fade_levels[1] == 1.0 and lights.capacities[2] == 0, "A paused seek restores the future-only count and leaves the marked single dark")
	session = game.session
	var paused_time := game._last_time
	editor.repeat_direction_selects[1].select(1)
	editor.repeat_direction_selects[1].item_selected.emit(1)
	editor.repeat_count_select.select(0)
	editor.repeat_count_select.item_selected.emit(0)
	editor.save_button.pressed.emit()
	await create_timer(0.4).timeout
	survivor = lights.slot_center(1, 4, 0)
	check(game.session == session and game.state == "paused" and game._last_time == paused_time and lights.remaining_counts[1] == 2, "Changing tile direction keeps the paused playtest at the same note")
	check(lights.remaining_counts[2] == 1 and lights.capacities[3] == 0 and maker.timeline.repeat_counts[4] == 1, "Switching to inclusive counting lights only the explicitly marked single at the same paused instant")
	check(survivor.x > tile.end.x and survivor.y < tile.get_center().y, "The saved direction redraws the paused tile immediately with its bottom stars extinguished first")
	maker.effects.track.seek_requested.emit(0.25)
	check(not maker.clock.running and lights.capacities[1] == 4 and lights.remaining_counts[1] == 3, "Paused backward scrubbing restores the original fixed slots and the earlier count")
	editor.repeat_count_select.select(2)
	editor.repeat_count_select.item_selected.emit(2)
	editor.size_spins["repeat_travel_ms"].value = 65.0
	editor.save_button.pressed.emit()
	await create_timer(0.4).timeout
	check(game.state == "paused" and game.gui_layout.repeat_absorb_enabled and game.gui_layout.repeat_travel_ms == 65.0, "A paused playtest picks up the saved absorption timing")
	check(lights.remaining_counts[1] == 2 and is_zero_approx(lights.travel_progress[1]), "The selected hit immediately launches one star and leaves two fixed")
	maker.effects.track.seek_requested.emit(0.30)
	var travel := lights.travel_progress[1]
	check(travel > 0 and travel < 1, "Scrubbing into the hit shows the star between its slot and the rim")
	maker.effects.track.seek_requested.emit(0.4)
	maker.effects.track.seek_requested.emit(0.30)
	check(is_equal_approx(lights.travel_progress[1], travel), "Backward scrubbing reconstructs the same flight")
	maker.effects.track.seek_requested.emit(8.0)
	check(maker.selected == 1 and lights.capacities.count(0) == 4, "A paused seek to the unmarked phrase leaves all repeat indicators dark")
	maker.tabs.current_tab = 0
	editor.queue_free()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


func check_demo_glow(maker: ChartMaker) -> void:
	var game := maker.playtest
	var pad := game.demo_pad
	var path := "user://tests/playtest_glow_%d.tres" % OS.get_process_id()
	game.gui_layout_path = path
	maker._new_chart()
	maker.bpm_spin.value = 120.0
	maker.show_spin.value = 0.0
	maker.chart.bpm_changes = [{"beat": 0.25, "bpm": 240.0}]
	maker.chart.phrases[0].notes = [
		{"beat": 1.5, "cell": 2}, {"beat": 0, "cell": 1}, {"beat": 0.5, "cell": 2},
		{"beat": 1.875, "cell": 1}, {"beat": 0, "cell": 0}, {"beat": 1.75, "cell": 0}]
	maker._listen(true)
	var session := game.session
	var onset := TouchChart.beat_to_seconds(maker.chart, 0)
	var second := TouchChart.beat_to_seconds(maker.chart, 0.5)
	var repeat := TouchChart.beat_to_seconds(maker.chart, 1.5)
	var fast := TouchChart.beat_to_seconds(maker.chart, 1.75)
	var last := TouchChart.beat_to_seconds(maker.chart, 1.875)
	game.advance_to(onset + 0.1)
	check(is_equal_approx(pad._glow[0], 0.5) and pad._glow[0] == pad._glow[1], "A chord uses the 200 ms eighth-note duration across a tempo change")
	game.advance_to(second)
	check(pad._glow[2] == 1.0 and pad._glow[0] > 0.0, "A new tile lights at its authored time while the previous tile finishes its fade")
	game.advance_to(last + 0.143)
	check(is_equal_approx(pad._glow[1], 0.5), "The final note uses the quarter-note setting")

	var editor := GuiEditor.new()
	editor.layout_path = path
	root.add_child(editor)
	editor.size_sliders.demo_glow_eighth_ms.value = 320
	editor.size_spins.demo_glow_quarter_ms.value = 400
	editor.size_spins.demo_glow_sixteenth_ms.value = 50
	check(game.gui_layout.demo_glow_eighth_ms == 200.0, "Unsaved adjustments stay in the GUI editor")
	editor.save_button.pressed.emit()
	await create_timer(0.4).timeout
	check(maker.clock.running and game.state == "playing" and game.session == session and game.gui_layout.demo_glow_quarter_ms == 400, "Saving updates the running playtest without a focus event or a new session")
	game.advance_to(onset + 0.16)
	check(is_equal_approx(pad._glow[0], 0.5), "Exactly half a beat selects the saved eighth-note duration")
	game.advance_to(second + 0.2)
	check(is_equal_approx(pad._glow[2], 0.5), "Exactly one beat selects the saved quarter-note duration")
	game.advance_to(repeat + 0.025)
	check(is_equal_approx(pad._glow[2], 0.5), "A repeat exactly a sixteenth before the next note restarts the cell with its own duration")
	game.advance_to(fast + 0.025)
	check(is_equal_approx(pad._glow[0], 0.5) and pad._glow[2] == 0.0, "A sub-sixteenth uses the shortest setting and an older same-cell tail stays extinguished")
	game.advance_to(last + 0.4)
	check(pad._glow.count(0.0) == 4, "The final tile extinguishes at the saved quarter-note duration")
	maker._stop_preview()
	maker._preview_effects_at(2.675)
	check(is_equal_approx(pad._glow[1], 0.5), "A paused seek previews the same decay at the selected beat")
	editor.size_spins.demo_glow_quarter_ms.value = 250
	editor.save_button.pressed.emit()
	await create_timer(0.4).timeout
	check(game.state == "paused" and is_equal_approx(pad._glow[1], 0.2), "Saving again updates the frozen note without starting playback")
	editor.reset_button.pressed.emit()
	check(editor.layout.demo_glow_quarter_ms == 286 and editor.layout.demo_glow_eighth_ms == 200 and editor.layout.demo_glow_sixteenth_ms == 120, "Game defaults restore the three independent glow durations")
	editor.queue_free()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


func check_authored_warning(maker: ChartMaker) -> void:
	maker.playtest.gui_layout_path = "user://tests/default_warning_layout_%d.tres" % OS.get_process_id()
	maker._new_chart()
	maker.length_spin.value = 2
	maker._toggle_note(0, 0)
	maker._add_phrase(2)
	maker.warning_check.button_pressed = true
	check(maker.dirty and maker.chart.phrases[1].get("force_warning", false), "The checkbox marks the selected pattern")
	maker._select_phrase(0)
	check(not maker.warning_check.button_pressed, "Selecting another pattern shows its own warning setting")
	maker._select_phrase(1)
	var path := "user://tests/forced_warning_%d.json" % OS.get_process_id()
	maker._save_to(path)
	maker._load_chart(path)
	maker._select_phrase(1)
	check(maker.warning_check.button_pressed and not maker.dirty, "The checkbox selection survives reopening the saved chart")
	maker._listen()
	check(is_equal_approx(maker.clock._origin_seconds, TouchChart.beat_to_seconds(maker.chart, 6)), "Section listening starts in time for the selected pattern's warning")
	at_beat(maker, 6.5)
	check(maker.playtest.transition_warning.visible, "Two successive two-beat patterns show the authored warning in the linked game")
	maker.warning_check.button_pressed = false
	maker._select_phrase(0)
	maker._listen(true)
	at_beat(maker, 6.5)
	check(not maker.chart.phrases[1].has("force_warning") and not maker.playtest.transition_warning.visible, "Clearing the checkbox restores automatic behavior")
	maker._select_phrase(0)
	maker.warning_check.button_pressed = true
	maker._listen()
	at_beat(maker, 2.5)
	check(maker.playtest.transition_warning.visible, "The first playable pattern can warn in the song intro")
	maker.rest_check.button_pressed = true
	maker._listen()
	at_beat(maker, 2.5)
	check(maker.warning_check.disabled and not maker.playtest.transition_warning.visible, "Rest patterns keep their warning dormant")
	maker.rest_check.button_pressed = false
	check(not maker.warning_check.disabled and maker.warning_check.button_pressed, "Restoring the pattern restores its authored warning")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


func check_rest_pattern(maker: ChartMaker) -> void:
	maker._new_chart()
	maker.bpm_spin.value = 120.0
	maker.show_spin.value = 0.0
	maker._toggle_note(0, 0)
	maker._add_phrase()
	maker._toggle_note(0, 3)
	maker.rest_check.button_pressed = true
	maker._toggle_note(1, 2)
	check(maker.chart.phrases[1].notes.size() == 1 and maker.dirty, "Resting preserves the original note and locks note editing")
	maker._add_phrase()
	check(maker.show_spin.value == 16 and not maker.rest_check.button_pressed, "A four-beat rest reserves eight beats before the next pattern")
	maker._toggle_note(0, 1)
	maker.chart.bpm_changes = [{"beat": 12.0, "bpm": 150.0}]
	var path := "user://tests/rest_pattern_%d.json" % OS.get_process_id()
	maker._save_to(path)
	check(maker._load_chart(path), "Rest patterns survive saving and reopening")
	check(SongLibrary.track(path).notes == 2, "The song library counts only playable notes")
	maker._select_phrase(1)
	maker._listen()
	check(maker.rest_check.button_pressed and maker.note_sounds.demo_mix == null and maker._preview_session.notes.is_empty(), "A selected rest plays music without scheduling claps or judgments")
	check(is_equal_approx(maker._preview_end, TouchChart.beat_to_seconds(maker.chart, 16)), "Rest preview uses both halves, including a tempo change")
	maker._select_phrase(0)
	maker.auto_mode_check.button_pressed = true
	maker._listen(true)
	check(maker._demo_claps.times.size() == 2 and maker._auto_claps.times.size() == 2, "Continuous preview schedules claps for both halves of the two playable patterns")
	var game := maker.playtest
	at_beat(maker, 4.0)
	for beat in [8.0, 10.0, 12.0, 15.99]:
		at_beat(maker, beat)
		check(maker.clock.running and maker.selected == 1 and "대기" in maker.preview_label.text and game._visual_phase == "wait", "Continuous preview follows the rest at beat %s" % beat)
		check(not game.demo_pad.emphasis and not game.input_pad.emphasis and not game.transition_warning.visible and game.decor._cue == Vector2(-1, -1), "Both grids and transition cues are idle at beat %s" % beat)
		check(game.session.hit(3, TouchChart.beat_to_seconds(maker.chart, beat)) == "IGNORED" and game.session.combo == 1 and game.session.counts.MISS == 0, "Rest taps preserve judgments and combo")
	at_beat(maker, 16.1)
	check(maker.selected == 2 and game.demo_pad.emphasis, "The next demonstration starts after eight resting beats")
	at_beat(maker, 20.1)
	check(game.session.score == 2000 and game.session.combo == 2, "AUTO resumes judging the next response")
	maker._select_phrase(1)
	maker.rest_check.button_pressed = false
	maker._listen()
	check(maker._demo_claps.times.size() == 1 and maker._auto_claps.times.size() == 1 and maker._preview_session.notes.size() == 1, "Unchecking rest restores the original pattern")
	maker._stop_preview()

	var player := PlayerView.new()
	player.initial_path = path
	root.add_child(player)
	player.auto_mode = true
	player.av_offset_ms = 0.0
	player._start()
	player.set_process(false)
	player.clock.pause()
	for beat in [8.5, 12.5, 16.5, 20.5]:
		player.clock._paused_seconds = TouchChart.beat_to_seconds(player.chart, beat)
		player._process(0.0)
		if beat < 16.0:
			check(player._visual_phase == "wait" and player.session.score == 1000, "The game waits through both halves of a rest")
			check(player.demo_pad._glow.count(0.0) == 4 and player.input_pad._glow.count(0.0) == 4, "A frame crossing into rest does not replay previous tile flashes")
	check(player.session.score == 2000 and player.session.counts.MISS == 0, "The saved chart plays through the rest in game")
	player.free()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))

	maker._new_chart()
	maker.rest_check.button_pressed = true
	check(TouchChart.validate(maker.chart).is_empty(), "A deliberate empty rest is a valid chart")
	maker.chart.phrases[0].rest = "false"
	check(not TouchChart.validate(maker.chart).is_empty(), "Rest must be a boolean")
