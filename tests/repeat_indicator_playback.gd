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


func fixture() -> Dictionary:
	var chart: Dictionary = TouchChart.read(TouchChart.SAMPLE).chart
	chart.bpm = 240.0
	chart.offset_seconds = 0.0
	chart.bpm_changes = [{"beat": 4.25, "bpm": 300.0}]
	var notes := []
	var lengths := PackedInt32Array([2, 4, 3, 4])
	for cell in 4:
		for i in lengths[cell]:
			notes.append({"beat": i * 0.25, "cell": cell, "repeat_group": cell + 1})
	notes.append({"beat": 1.0, "cell": 1})
	# Another group on the same lane. The JSON may list notes in any order.
	notes.append({"beat": 1.75, "cell": 1, "repeat_group": 5})
	notes.append({"beat": 1.5, "cell": 1, "repeat_group": 5})
	notes.append({"beat": 2.0, "cell": 3, "repeat_group": 6})
	notes.append({"beat": 2.125, "cell": 3})
	notes.reverse()
	chart.phrases = [
		{"show_beat": 4, "response_beat": 8, "length_beats": 4, "notes": notes},
		{"show_beat": 12, "response_beat": 14, "length_beats": 2, "notes": [
			{"beat": 0, "cell": 0, "repeat_group": 1}, {"beat": 0.25, "cell": 0, "repeat_group": 1}
		]}
	]
	for i in 5:
		chart.phrases[1].notes.append({"beat": i * 0.25, "cell": 2, "repeat_group": 2})
	return chart


func pause_clock(player: PlayerView) -> void:
	# Give the audio mixer a callback to start playback before freezing the clock.
	await create_timer(0.04).timeout
	player.clock.pause()


func at_time(player: PlayerView, seconds: float) -> void:
	player.clock._paused_seconds = seconds + player.av_offset_ms / 1000.0
	player._process(0.0)


func at_beat(player: PlayerView, beat: float) -> void:
	at_time(player, TouchChart.beat_to_seconds(player.chart, beat))


func legacy_layout() -> GuiLayout:
	var layout := GuiLayout.new()
	layout.repeat_absorb_enabled = false
	return layout


func check_absorption(player: PlayerView) -> void:
	var layout := GuiLayout.new()
	layout.repeat_include_current = false
	player.apply_gui_layout(layout)
	var lights := player.repeat_indicators
	var start := TouchChart.beat_to_seconds(player.chart, 4.0)
	var second := TouchChart.beat_to_seconds(player.chart, 4.25)
	var third := TouchChart.beat_to_seconds(player.chart, 4.5)
	at_time(player, start - 0.001)
	check(lights.travel_progress.count(-1.0) == 4 and lights.capacities.count(0) == 4, "No stars preannounce the group")
	at_time(player, start)
	check(lights.capacities == PackedInt32Array([2, 4, 3, 4]) and lights.travel_progress.count(0.0) == 4, "All lanes launch the current star at the first onset")
	check(lights.remaining_counts == PackedInt32Array([1, 3, 2, 3]), "The triple starts with two anchored stars and one flying star")
	var survivor := lights.slot_center(2, lights.capacities[2], 0)
	at_time(player, start + 0.015)
	var flight := lights.travel_progress[2]
	check(flight > 0.0 and flight < 1.0, "The departing star advances between samples")
	at_time(player, second - 0.001)
	check(lights.travel_progress.count(-1.0) == 4 and lights.remaining_counts[2] == 2, "Travel and rim glints finish before the next fast chord")
	at_time(player, second)
	check(lights.remaining_counts[2] == 1 and lights.travel_progress[2] == 0.0, "The second hit launches immediately after the tempo change")
	check(lights.slot_center(2, lights.capacities[2], 0).is_equal_approx(survivor), "The same slot survives across both flights")
	at_time(player, third)
	check(lights.remaining_counts[2] == 0 and lights.travel_progress[2] == 0.0, "The third hit launches the last visible star")
	at_time(player, third + 0.047)
	check(lights.capacities[2] == 0 and lights.travel_progress[2] < 0.0, "The last star and contact light respect the preceding fast interval")
	at_time(player, start + 0.015)
	check(is_equal_approx(lights.travel_progress[2], flight), "Seeking backwards restores the precise flight phase")
	layout.repeat_travel_ms = 20.0
	player.apply_gui_layout(layout)
	check(lights.travel_progress[2] > flight and lights.remaining_counts[2] == 2, "Updating flight time immediately resamples the same instant")
	at_time(player, start + 0.023)
	check(lights.travel_progress[2] == 1.0, "A localized contact glint remains after the core reaches the edge")
	layout.repeat_rim_percent = 0.0
	player.apply_gui_layout(layout)
	check(lights.travel_progress[2] < 0.0, "Disabling the glint ends the effect at contact")
	at_beat(player, 6.0)
	check(lights.capacities[3] == 1 and lights.remaining_counts[3] == 0 and lights.travel_progress[3] == 0.0, "An explicitly marked singleton launches with either saved counting rule")
	at_beat(player, 6.125)
	check(lights.capacities[3] == 0 and lights.travel_progress[3] < 0.0, "An ordinary note never launches an indicator")
	at_beat(player, 12.0)
	check(lights.capacities[2] == 4 and lights.remaining_counts[2] == 4 and lights.travel_progress[2] == 0.0, "An overflow hit launches from the last slot at the four-light cap")
	at_beat(player, 12.25)
	check(lights.capacities[2] == 4 and lights.remaining_counts[2] == 3 and lights.travel_progress[2] == 0.0, "The capped group counts down as soon as the fourth-to-last hit lands")
	player.apply_gui_layout(legacy_layout())
	at_time(player, start)


func check_count_modes(player: PlayerView) -> void:
	var lights := player.repeat_indicators
	var original := player.gui_layout
	var future_only := legacy_layout()
	future_only.repeat_include_current = false
	at_beat(player, 4.0)
	player.apply_gui_layout(future_only)
	check(lights.capacities == PackedInt32Array([1, 3, 2, 3]) and lights.capacities == lights.remaining_counts, "Switching at the onset centers only future hits in every group")
	var surviving_slot := lights.slot_center(2, lights.capacities[2], 0)
	at_beat(player, 4.25)
	check(lights.remaining_counts == PackedInt32Array([0, 2, 1, 2]) and lights.fade_levels.count(1.0) == 4, "Future-only mode starts extinction on each new note")
	check(lights.slot_center(2, lights.capacities[2], 0) == surviving_slot, "The remaining star of a future-only triple stays in its original slot")
	at_beat(player, 4.5)
	check(lights.remaining_counts[2] == 0 and lights.fade_levels[2] == 1.0, "The last onset of a triple starts fading its final future-star")
	var end := TouchChart.beat_to_seconds(player.chart, 4.5)
	at_time(player, end + 0.012)
	check(lights.fade_levels[2] > 0.0 and lights.fade_levels[2] < 1.0, "Future-only extinction dims the outgoing star")
	at_time(player, end + 0.04)
	check(lights.capacities[2] == 0 and player.demo_pad._glow[2] > 0.0, "Future-only mode finishes extinction before the tile glow ends")
	at_beat(player, 12.0)
	check(lights.capacities[2] == 4 and lights.remaining_counts[2] == 4, "A five-hit sequence has four future hits on the first note")
	at_beat(player, 12.25)
	check(lights.remaining_counts[2] == 3 and lights.fade_levels[2] == 1.0, "At the second note of five there are three future hits")
	at_beat(player, 6.0)
	check(player.demo_pad._glow[3] == 1.0 and lights.capacities[3] == 0 and lights.fade_levels[3] == 0.0, "A marked single hit emits no star in future-only mode")
	player.apply_gui_layout(original)
	check(lights.capacities[3] == 1 and lights.remaining_counts[3] == 1 and lights.last_light_levels[3] == 1.0, "The same authored single hit displays a centered full star when the current hit is included")
	at_beat(player, 6.04)
	check(lights.remaining_counts[3] == 1 and lights.last_light_levels[3] == player.demo_pad._glow[3] and lights.last_light_levels[3] < 1.0, "A marked single star fades with its own tile")
	at_beat(player, 6.125)
	check(lights.capacities[3] == 0 and player.demo_pad._glow[3] == 1.0, "An ordinary single hit on the same tile cannot relight the indicator")
	at_beat(player, 4.0)


func check_geometry(player: PlayerView) -> void:
	var lights := player.repeat_indicators
	var original := player.gui_layout
	for orientation in [HORIZONTAL, VERTICAL]:
		var layout := legacy_layout()
		layout.repeat_orientation = orientation
		player.apply_gui_layout(layout)
		for side in [180.0, 260.0, 320.0]:
			player.demo_pad.size = Vector2.ONE * side
			for cell in 4:
				var tile := player.demo_pad.cell_rect(cell)
				var slots := lights.capacities[cell]
				var first := lights.slot_center(cell, slots, 0)
				var last := lights.slot_center(cell, slots, slots - 1)
				var outward := Vector2.UP if cell < 2 else Vector2.DOWN
				var direction := Vector2.LEFT if cell % 2 == 0 else Vector2.RIGHT
				if orientation == VERTICAL:
					outward = Vector2.LEFT if cell % 2 == 0 else Vector2.RIGHT
					direction = Vector2.UP if cell < 2 else Vector2.DOWN
				var middle := tile.get_center() + outward * tile.size.x * 0.65
				check(((first + last) * 0.5).is_equal_approx(middle), "Lights center on the selected outer edge of tile %d" % cell)
				var span := direction * tile.size.x * 0.20 * (slots - 1)
				check((last - first).is_equal_approx(span), "Default extinction starts on the outer end of tile %d" % cell)
		player.apply_gui_layout(layout)
		for changed_cell in 4:
			var fixed_ends := PackedVector2Array()
			for cell in 4:
				fixed_ends.append(lights.slot_center(cell, lights.capacities[cell], 0))
			var slots := lights.capacities[changed_cell]
			var other_end := lights.slot_center(changed_cell, slots, slots - 1)
			layout.set_repeat_from_end(changed_cell, not layout.repeat_from_end(changed_cell))
			player.apply_gui_layout(layout)
			for cell in 4:
				var expected := other_end if cell == changed_cell else fixed_ends[cell]
				check(lights.slot_center(cell, lights.capacities[cell], 0).is_equal_approx(expected), "Changing one direction mirrors exactly the selected lane")
	player.apply_gui_layout(original)


func check_boundary_tails(player: PlayerView, path: String) -> void:
	var chart := fixture()
	chart.bpm = 120
	chart.bpm_changes = []
	var pair := [{"beat": 1.5, "cell": 0, "repeat_group": 1}, {"beat": 1.9375, "cell": 0, "repeat_group": 1}]
	chart.phrases = [
		{"show_beat": 2, "response_beat": 4, "length_beats": 2, "notes": pair},
		{"show_beat": 7, "response_beat": 10, "length_beats": 2, "notes": pair},
		{"show_beat": 13, "response_beat": 19, "length_beats": 2, "notes": pair},
		{"show_beat": 15, "response_beat": 21, "length_beats": 4, "notes": [
			{"beat": 0, "cell": 1, "repeat_group": 1}, {"beat": 0.25, "cell": 1, "repeat_group": 1}]},
		{"show_beat": 25, "response_beat": 29, "length_beats": 2, "notes": pair},
		{"show_beat": 27, "response_beat": 28, "length_beats": 1, "rest": true, "notes": []},
	]
	check(TouchChart.write(chart, TouchChart.SAMPLE, path).is_empty(), "Chart supports response, wait, and consecutive demonstration boundaries")
	player._load_chart(path)
	player.apply_gui_layout(legacy_layout())
	player._start()
	await pause_clock(player)
	var lights := player.repeat_indicators
	for boundary: float in [4.0, 9.0, 15.0]:
		at_beat(player, boundary - 0.0625)
		check(lights.remaining_counts[0] == 1 and lights.last_light_levels[0] == 1.0, "A tail begins on the exact final hit")
		at_beat(player, boundary + 0.04)
		var brightness := lights.last_light_levels[0]
		check(lights.remaining_counts[0] == 1 and brightness > 0.0 and brightness < 1.0 and brightness == player.demo_pad._glow[0], "The last star stays with the upper tile across beat %s" % boundary)
		check(lights.light_color(0) == TransitionWarning.ORANGE, "A fading star keeps its originating two-beat palette")
		if boundary == 15.0:
			check(lights.remaining_counts[1] == 2 and lights.light_color(1) == GameGrid.VIOLET, "Touching demonstrations may simultaneously display both original palettes")
		at_beat(player, boundary + 0.9)
		check(lights.remaining_counts[0] == 0, "A completed upper-grid tail is dark")
		at_beat(player, boundary + 0.04)
		check(lights.remaining_counts[0] == 1 and lights.last_light_levels[0] == brightness, "Seeking directly into the tail reproduces the same brightness")
	at_beat(player, 27.0)
	check(lights.capacities.count(0) == 4 and player.demo_pad._glow.count(0.0) == 4, "An incoming rest clears the last star with the demonstration tiles")


func _run() -> void:
	var chart := fixture()
	var plain := chart.duplicate(true)
	for phrase: Dictionary in plain.phrases:
		for note: Dictionary in phrase.notes:
			note.erase("repeat_group")
	var marked_play := RhythmSession.new(chart)
	var plain_play := RhythmSession.new(plain)
	check(marked_play.demo_times == plain_play.demo_times and marked_play.notes == plain_play.notes, "Annotation preserves demo and response onsets and cells")
	marked_play.auto_play(100.0)
	plain_play.auto_play(100.0)
	check(marked_play.score == plain_play.score and marked_play.counts == plain_play.counts, "Identical inputs yield identical judgments and score")
	var path := "user://tests/repeat_playback_%d.json" % OS.get_process_id()
	check(TouchChart.write(chart, TouchChart.SAMPLE, path).is_empty(), "Marked chart can be opened for gameplay")
	var player := PlayerView.new()
	player.initial_path = path
	player.preferences_path = "user://tests/repeat_prefs_%d.cfg" % OS.get_process_id()
	root.add_child(player)
	player.apply_gui_layout(legacy_layout())
	player.set_process(false)
	player._start()
	await pause_clock(player)
	# Input calibration and A/V calibration travel different paths in PlayerView.
	player.av_offset_ms = 125
	player.offset_ms = 110
	var lights := player.repeat_indicators
	check(lights.get_parent() == player.demo_pad and not player.input_pad.get_children().any(func(node: Node): return node.get_script() == lights.get_script()), "Only the demonstration grid owns indicator lights")
	at_beat(player, 3.999)
	check(lights.capacities.count(0) == 4, "Lead-in is dark")
	at_beat(player, 4.0)
	check(lights.remaining_counts == PackedInt32Array([2, 4, 3, 4]), "Concurrent two-, three- and four-note repeats light independently")
	check(player.demo_pad._glow.count(1.0) == 4 and lights.light_color(1) == GameGrid.VIOLET, "First four-beat flash and violet indicators start together")
	player._press(1)
	check(lights.remaining_counts == PackedInt32Array([2, 4, 3, 4]), "An early input cannot advance a repeat")
	check_absorption(player)
	check_count_modes(player)
	check_geometry(player)
	var first_positions := PackedVector2Array()
	for cell in 4:
		first_positions.append(lights.slot_center(cell, lights.capacities[cell], 0))
	var second := TouchChart.beat_to_seconds(chart, 4.25)
	at_time(player, second - 0.00001)
	check(lights.remaining_counts[1] == 4 and lights.fade_levels[1] == 0, "No early extinction before the second flash")
	at_time(player, second)
	check(player.demo_pad._glow.count(1.0) == 4 and lights.remaining_counts == PackedInt32Array([1, 3, 2, 3]) and lights.fade_levels.count(1.0) == 4, "All outer slots start fading on the second flash")
	at_time(player, second + 0.012)
	check(lights.fade_levels[1] > 0.0 and lights.fade_levels[1] < 1.0, "Outgoing light dims between onsets")
	for cell in 4:
		check(lights.slot_center(cell, lights.capacities[cell], 0).is_equal_approx(first_positions[cell]), "Surviving slots stay anchored on tile %d" % cell)
	player._pause()
	var held := lights.fade_levels.duplicate()
	await create_timer(0.06).timeout
	player._process(0.06)
	check(lights.fade_levels == held, "Pause freezes even a partially faded light")
	var future_only := legacy_layout()
	future_only.repeat_include_current = false
	player.apply_gui_layout(future_only)
	check(player.state == "paused" and lights.remaining_counts == PackedInt32Array([0, 2, 1, 2]), "A paused player immediately reflects the alternate count at the same hit")
	player.apply_gui_layout(legacy_layout())
	player._toggle()
	await pause_clock(player)
	at_time(player, second + 0.045)
	check(lights.fade_levels.count(0.0) == 4, "Extinction finishes before the next sixteenth at 300 BPM")
	at_beat(player, 4.5)
	check(lights.remaining_counts == PackedInt32Array([1, 2, 1, 2]), "Third flash affects only its own tiles")
	at_beat(player, 4.75)
	check(lights.remaining_counts[1] == 1 and lights.last_light_levels[1] == 1.0, "A four-hit repeat has one full star on its last onset")
	var final_onset := TouchChart.beat_to_seconds(chart, 4.75)
	at_time(player, final_onset + 0.04)
	check(lights.fade_levels[1] == 0 and lights.remaining_counts[1] == 1 and lights.last_light_levels[1] == player.demo_pad._glow[1] and lights.last_light_levels[1] < 1, "The last star fades with the actual tile after the previous slot extinguishes")
	var short_glow := legacy_layout()
	short_glow.demo_glow_sixteenth_ms = 25
	player.apply_gui_layout(short_glow)
	at_time(player, final_onset + 0.04)
	check(lights.remaining_counts[1] == 0 and player.demo_pad._glow[1] == 0, "Updating tile glow duration also changes the final star lifetime")
	player.apply_gui_layout(legacy_layout())
	at_beat(player, 5.0)
	check(player.demo_pad._glow[1] == 1.0 and lights.remaining_counts[1] == 0 and lights.last_light_levels[3] == player.demo_pad._glow[3] and lights.remaining_counts[3] == 1, "An unmarked hit cannot relight the last star, while another lane completes its own fade")
	at_time(player, final_onset + 0.121)
	check(lights.remaining_counts[3] == 0, "The final star is gone once the tile finishes its glow")
	at_beat(player, 5.5)
	check(lights.capacities[1] == 2 and lights.remaining_counts[1] == 2, "A new two-note group on the same lane is centered independently")
	at_beat(player, 4.5)
	check(lights.capacities[1] == 4 and lights.remaining_counts[1] == 2, "Seeking backwards rebuilds the earlier fixed positions and count")
	at_beat(player, 8.1)
	check(lights.capacities.count(0) == 4, "Response has no indicators")
	at_beat(player, 12.00001)
	check(lights.remaining_counts[0] == 2 and lights.light_color(0) == TransitionWarning.ORANGE and player.demo_pad.accent == GameGrid.CORAL, "Two-beat repeat uses the warm demo palette")
	at_beat(player, 12.25)
	check(lights.remaining_counts[2] == 4 and lights.fade_levels[2] == 0, "Five hits retain four fixed lights while four hits including this one remain")
	at_beat(player, 12.5)
	check(lights.remaining_counts[2] == 3 and lights.fade_levels[2] == 1.0, "Long groups count down from the cap at the correct onset")
	var custom := legacy_layout()
	custom.two_beat_color = Color("#ffb17f")
	player.apply_gui_layout(custom)
	at_beat(player, 12.01)
	check(lights.light_color(0) == custom.two_beat_color, "Indicators follow a custom two-beat palette")

	player._start()
	check(lights.capacities.count(0) == 4, "Restart clears all lanes")
	await pause_clock(player)
	player._load_chart(path, 1)
	player._start()
	await pause_clock(player)
	at_beat(player, 4.4)
	check(lights.capacities.count(0) == 4, "A section start excludes earlier groups")
	at_beat(player, 12.1)
	check(lights.remaining_counts[0] == 2, "A section start restores the selected group")
	player._load_chart(TouchChart.SAMPLE)
	player._start()
	await pause_clock(player)
	for onset in player.session.demo_times:
		at_time(player, onset)
		check(lights.capacities.count(0) == 4, "Original sample displays no repeat lights")
	await check_boundary_tails(player, path)
	player.queue_free()
	await process_frame
	await create_timer(0.15).timeout
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	print("Repeat indicator playback: %d checks, %d failures" % [checks, failures])
	quit(0 if failures == 0 else 1)
