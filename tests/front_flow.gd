extends SceneTree

var checks := 0
var failures: Array[String] = []


func _initialize() -> void:
	_run.call_deferred()


func check(condition: bool, description: String) -> void:
	checks += 1
	if not condition:
		failures.append(description)
		push_error("FAIL: " + description)


func touch(control: Control, position: Vector2) -> void:
	var point := control.get_global_transform_with_canvas() * position
	for pressed in [true, false]:
		var event := InputEventScreenTouch.new()
		event.pressed = pressed
		event.position = point
		Input.parse_input_event(event)
		await process_frame


func key(code: int) -> void:
	for pressed in [true, false]:
		var event := InputEventKey.new()
		event.physical_keycode = code
		event.keycode = code
		event.pressed = pressed
		Input.parse_input_event(event)
		await process_frame
	await create_timer(0.42).timeout
	await process_frame


func song_index(front: FrontMenu, title: String) -> int:
	for index in range(front.tracks.size()):
		if front.tracks[index].title == title:
			return index
	return -1


func select_song(front: FrontMenu, title: String) -> void:
	var index := song_index(front, title)
	check(index >= 0, "Song folder was discovered: " + title)
	if index < 0:
		return
	front.dial.select_index(index, false)
	await process_frame
	await touch(front.dial, front.dial.bar_rect(index).get_center())
	await create_timer(0.42).timeout
	await process_frame


func drag_song_bar(front: FrontMenu, offsets: Array[int], stays_on_song: bool) -> void:
	var dial := front.dial
	var transform := dial.get_global_transform_with_canvas()
	var center := dial.bar_rect(dial.selected).get_center()
	var playback := front.song_preview.clock.player.get_stream_playback()
	var press := InputEventScreenTouch.new()
	press.position = transform * center
	press.pressed = true
	Input.parse_input_event(press)
	await process_frame
	var last_offset := 0
	for offset in offsets:
		var drag := InputEventScreenDrag.new()
		drag.position = transform * (center + Vector2(0, offset))
		drag.relative = transform.basis_xform(Vector2(0, offset - last_offset))
		last_offset = offset
		Input.parse_input_event(drag)
		await process_frame
		if stays_on_song:
			check(playback != null and front.song_preview.clock.player.get_stream_playback() == playback, "Small drags within a song keep its current preview playing")
	if not stays_on_song:
		check(front.song_preview.audio_path.is_empty(), "Dragging to another song silences the previous preview before release")
	var release := InputEventScreenTouch.new()
	release.position = transform * (center + Vector2(0, last_offset))
	Input.parse_input_event(release)
	await create_timer(0.75 if stays_on_song else 0.45).timeout
	if stays_on_song:
		check(front.song_preview.clock.player.get_stream_playback() == playback, "Releasing a small drag does not restart the excerpt after the dwell")


func _run() -> void:
	root.size = Vector2i(540, 960)
	var bundled := SongLibrary.track("res://Songs/The Descent Loop/The Descent Loop.json")
	check(str(bundled.error).is_empty() and bundled.title == "The Descent Loop", "The real bundled song and authored chart load on a fresh install")
	check(OS.get_user_data_dir().replace("\\", "/").ends_with("/TouchPattern"), "Renaming RINNER preserves the existing charts and preferences directory")
	var discovered := SongLibrary.tracks()
	var app: Control = load("res://scenes/app.tscn").instantiate()
	root.add_child(app)
	app.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	await process_frame
	check(app.current_view is FrontMenu, "A normal launch opens the title instead of the player")
	var front := app.current_view as FrontMenu
	if front == null:
		quit(1)
		return
	check(front.screen == "title" and front.title_art.texture == preload("res://assets/ui/title_screen.png") and front.title_touch.text.is_empty() and not front.library_view.visible, "The RINNER title has a whole-screen touch target without a visible Start button")
	check(front.title_music.playing and front.title_music.stream.loop, "Title music starts and loops on a normal launch")
	var sky_layers := front.title_material.get_shader_parameter("nebula_columns") as TextureLayered
	check(sky_layers != null and sky_layers.get_layered_type() == TextureLayered.LAYERED_TYPE_2D_ARRAY and sky_layers.get_layers() == 3, "The title material receives all three nebula depths as individual texture layers")
	check(front.tracks.size() == discovered.size() and front.back_button.is_inside_tree(), "The dial loads every discovered song with a route back")
	check(song_index(front, "Electric Dreams") >= 0 and song_index(front, "The Descent Loop") >= 0 and song_index(front, "夜明けごっこ") >= 0, "All three song folders appear without a fixed song list")
	for song in front.tracks:
		for chart: Dictionary in song.charts:
			check(str(chart.error).is_empty() and str(chart.path).begins_with("res://Songs/"), "Chart and audio load from Songs: " + str(chart.name))
	for dimensions in [Vector2(320, 568), Vector2(360, 800), Vector2(390, 844), Vector2(540, 960), Vector2(768, 1024), Vector2(1100, 900), Vector2(960, 540)]:
		front.size = dimensions
		await process_frame
		var bounds := Rect2(Vector2.ZERO, dimensions).grow(0.1)
		check(bounds.encloses(front.stage.get_global_rect()) and bounds.encloses(front.title_art.get_global_rect()) and bounds.encloses(front.dial.get_global_rect()), "The song dial fits %dx%d" % [dimensions.x, dimensions.y])
		var cover_rect := front.cover.get_global_rect()
		check(cover_rect.position.is_equal_approx(Vector2.ZERO) and cover_rect.size.is_equal_approx(dimensions), "Song art fills %dx%d" % [dimensions.x, dimensions.y])
		var sky_rect := front.title_art.get_global_rect()
		check(sky_rect.position.is_equal_approx(Vector2.ZERO) and sky_rect.size.is_equal_approx(dimensions), "Title sky fills %dx%d" % [dimensions.x, dimensions.y])
		check(front.back_button.size.y * front.stage.scale.y >= 44.0, "Navigation remains touchable at %dx%d" % [dimensions.x, dimensions.y])
		var song_area := front.song_info.get_global_rect()
		var record_area := front.best_record.get_global_rect()
		check(bounds.encloses(song_area) and bounds.encloses(record_area) and record_area.position.x - song_area.end.x >= 30.0 * front.stage.scale.x, "The song and record columns retain their gutter at %dx%d" % [dimensions.x, dimensions.y])
		var bpm := front.bpm_value
		var digit_width := bpm.get_theme_font("font").get_string_size("155", HORIZONTAL_ALIGNMENT_LEFT, -1, bpm.get_theme_font_size("font_size")).x
		check(bpm.size.x >= digit_width, "All three tempo digits fit after resizing to %dx%d" % [dimensions.x, dimensions.y])
	front.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	await process_frame
	await touch(front.title_touch, Vector2(8, 8))
	await create_timer(0.42).timeout
	await process_frame
	check(front.screen == "songs" and front.library_view.visible and not front.title_touch.visible and front.dial.selected >= 0, "A touch away from the logo opens the song selection without also launching gameplay")
	check(not front.title_music.playing, "Leaving the title stops its music")
	var first: Dictionary = front.tracks[front.selected_track]
	check(front.song_preview.audio_path.is_empty(), "Entering song select waits silently on the initial song")
	await create_timer(0.55).timeout
	check(front.song_preview.audio_path == first.audio_path and front.song_preview.clock.player.playing, "The initial song starts after dwelling on the dial")
	var original_title_box := front.song_title_label.get_global_rect()
	var original_meta_origin := front.song_meta_label.global_position
	front._set_title_text(front.song_title_label, "The Descent Loop")
	await process_frame
	await process_frame
	check(front.song_title_label.get_global_rect() == original_title_box and front.song_meta_label.global_position == original_meta_origin, "A smaller one-line title keeps the slash and metadata at their original height")
	front._set_title_text(front.song_title_label, "해가 지는 게 아쉬웠는데")
	await process_frame
	await process_frame
	check(front.song_title_label.get_visible_line_count() == 2 and front.song_title_label.text.split("\n")[-1] == "아쉬웠는데", "Both lines of the long Korean name are visible inside the song column")
	front._set_title_text(front.song_title_label, str(first.title))
	check(front.bpm_value.text == str(roundi(first.bpm)) and front.song_meta_label.text.begins_with("BPM") and front.song_meta_label.text.contains(":"), "The dial's info shows a whole BPM and a minutes:seconds duration")
	check(front.cover.texture != null and front.cover.texture.resource_path == first.cover_path, "Opening the dial loads the initial selection's background")
	front.records_directory = OS.get_temp_dir().path_join("rinner-record-test-%d" % Time.get_ticks_usec())
	front._show_song_details(front.selected_track)
	var record_labels := PackedStringArray()
	for label: Label in front.best_record.find_children("*", "Label", true, false):
		if label.is_visible_in_tree():
			record_labels.append(label.text)
	check(record_labels == PackedStringArray(["BEST RECORD", "RANK", "—", "SCORE", "—", "ACCURACY", "—"]), "The record shows rank, score and accuracy in order, including empty values")
	var record_path: String = first.charts[front.selected_chart].path
	var record_chart: Dictionary = TouchChart.read(record_path).chart
	var perfect := RhythmSession.new(record_chart)
	perfect.auto_play(99999.0)
	var missed := RhythmSession.new(record_chart)
	missed.advance(99999.0)
	for run: RhythmSession in [missed, perfect, missed]:
		front.BestRecords.save_run(record_path, run, front.records_directory)
	front._show_song_details(front.selected_track)
	check(front.record_score.text == str(perfect.score) and front.record_accuracy.text == "100.0%" and front.record_rank.text == "S", "A higher score replaces a saved result and survives a lower-scoring replay")
	await process_frame
	for value: Label in [front.record_rank, front.record_score, front.record_accuracy]:
		check(value.horizontal_alignment == HORIZONTAL_ALIGNMENT_RIGHT and is_equal_approx(value.get_global_rect().end.x, front.best_record.get_global_rect().end.x), "Record values end at the right edge of the panel")
	for filename in DirAccess.get_files_at(front.records_directory):
		DirAccess.remove_absolute(front.records_directory.path_join(filename))
	DirAccess.remove_absolute(front.records_directory)
	var visible_bars := 0
	for index in front.tracks.size():
		if front.dial.bar_rect(index).has_area():
			visible_bars += 1
	check(visible_bars > 1 and visible_bars <= 5, "Up to five songs occupy the dial")
	await touch(front.dial, front.dial.bar_rect(1).get_center())
	await create_timer(0.45).timeout
	check(app.current_view == front and front.selected_track == 1 and front.dial.selected == 1 and front.song_title_label.text.replace("\n", " ") == front.tracks[1].title, "Tapping a neighbor selects it and updates the title without launching")
	check(front.cover.texture != null and front.cover.texture.resource_path == front.tracks[1].cover_path, "Settling on another song updates its background")
	check(front.song_preview.audio_path.is_empty(), "Song art can settle before the preview is audible")
	await key(KEY_DOWN)
	check(front.song_preview.audio_path.is_empty(), "A neighboring song passed during scrolling stays silent")
	await key(KEY_UP)
	check(front.song_preview.audio_path.is_empty(), "Returning to the same song starts a fresh dwell")
	await create_timer(0.35).timeout
	check(front.song_preview.audio_path == front.tracks[1].audio_path, "Dwelling starts only the final selection")
	await drag_song_bar(front, [-13, 11, 0], true)
	await drag_song_bar(front, [-15, -30, -45, -60, -75], false)
	check(app.current_view == front and front.selected_track > 1 and front.screen == "songs", "Dragging a song bar rotates the dial without launching on release")
	app._notification(Node.NOTIFICATION_WM_GO_BACK_REQUEST)
	check(front.song_preview.audio_path.is_empty(), "Leaving song select cancels its music immediately")
	await create_timer(0.60).timeout
	check(front.screen == "title" and front.song_preview.audio_path.is_empty(), "Android Back cancels the pending preview and returns to the title")
	await key(KEY_ENTER)
	await select_song(front, "The Descent Loop")
	check(app.current_view is PlayerView, "Tapping the selected bar opens a real player")
	var player := app.current_view as PlayerView
	if player == null:
		app.queue_free()
		await process_frame
		quit(1)
		return
	check(player.chart.title == "The Descent Loop" and player.state == "playing" and player.clock.running and not player.menu.visible, "The selected song immediately plays without another Start screen")
	check(player.show_song_select and player.song_select_button.visible, "The pause menu provides a route back to song selection")
	player._pause()
	player.size = Vector2(320, 568)
	player._show_settings()
	await process_frame
	await process_frame
	var pause_card := player.menu_surface.find_children("*", "PanelContainer", true, false)[0] as Control
	var pause_bounds := Rect2(Vector2.ZERO, player.size).grow(0.1)
	check(pause_bounds.encloses(player.menu_scroller.get_global_rect()) and (pause_bounds.encloses(pause_card.get_global_rect()) or player.menu_scroller.get_v_scroll_bar().max_value > player.menu_scroller.get_v_scroll_bar().page), "The expanded pause menu fits or scrolls within a small phone")
	player.menu_scroller.ensure_control_visible(player.song_select_button)
	await process_frame
	await touch(player.song_select_button, player.song_select_button.size * 0.5)
	await process_frame
	await process_frame
	check(app.current_view is FrontMenu and not is_instance_valid(player), "Returning to song selection frees the player and its audio")
	front = app.current_view as FrontMenu
	check(front.screen == "songs" and not front.title_music.playing and not front._switching and front.tracks.size() == discovered.size() and front.selected_track == song_index(front, "The Descent Loop"), "Returning from play restores the current song on the reloaded dial")
	check(front.song_preview.audio_path.is_empty(), "Returning from play also waits before starting the restored song")
	await create_timer(0.55).timeout
	check(front.song_preview.audio_path == bundled.audio_path and front.song_preview.clock.player.playing, "The restored song plays after the dwell")
	await key(KEY_ESCAPE)
	check(front.screen == "title" and front.title_music.playing, "Escape returns to the title and restarts its music")
	await key(KEY_ENTER)
	check(front.screen == "songs" and app.current_view is FrontMenu, "Enter opens song selection without consuming the same key as a play action")
	await select_song(front, "Electric Dreams")
	player = app.current_view as PlayerView
	if player == null:
		quit(1)
		return
	check(player.chart.title == "Electric Dreams" and player.state == "playing" and player.clock.running and not player.menu.visible, "The selected Electric Dreams bar starts that song")
	# Decode the actual MP3, play its last three seconds, and auto-judge the real
	# authored chart. This also exercises the natural outro-to-result transition.
	player.auto_mode = true
	player._start()
	var note_count := player.session.notes.size()
	var seek_time := maxf(0.0, player.stream.get_length() - 3.0)
	player.clock.start(player.stream, seek_time)
	player._last_time = seek_time
	var limit := Time.get_ticks_msec() + 7000
	while player.state == "playing" and Time.get_ticks_msec() < limit:
		await process_frame
	check(player.state == "finished" and player.session.counts.PERFECT == note_count and player.session.score == note_count * 1000 and player.session.counts.MISS == 0, "Electric Dreams decodes, judges all authored notes, and plays through its outro to results")
	check(player.menu_results.visible and player.song_select_button.visible, "Results retain the song selection route")
	player.size = Vector2(320, 568)
	player._show_settings()
	await process_frame
	await process_frame
	var result_card := player.menu_surface.find_children("*", "PanelContainer", true, false)[0] as Control
	var result_bounds := Rect2(Vector2.ZERO, player.size).grow(0.1)
	check(result_bounds.encloses(player.menu_scroller.get_global_rect()) and (result_bounds.encloses(result_card.get_global_rect()) or player.menu_scroller.get_v_scroll_bar().max_value > player.menu_scroller.get_v_scroll_bar().page), "The expanded result menu fits or scrolls within a small phone")
	player.menu_scroller.ensure_control_visible(player.song_select_button)
	await process_frame
	await touch(player.song_select_button, player.song_select_button.size * 0.5)
	await process_frame
	await process_frame
	front = app.current_view as FrontMenu
	check(front != null and front.tracks.size() == discovered.size() and front.screen == "songs", "Results return to the complete discovered song selection")
	if front != null:
		var next := (front.selected_track + 1) % front.tracks.size()
		await key(KEY_DOWN)
		check(front.selected_track == next and app.current_view == front, "A down-arrow moves the dial without starting the song")
		await key(KEY_UP)
		await key(KEY_ENTER)
		check(app.current_view is PlayerView and app.current_view.chart.title == "Electric Dreams", "Keyboard confirmation starts the selected song")
	app._show_front(true)
	await process_frame
	await process_frame
	front = app.current_view as FrontMenu
	var yoake := song_index(front, "夜明けごっこ")
	front.dial.select_index(yoake, false)
	var song := front.tracks[yoake]
	var standard: Dictionary = song.charts[0]
	var hard: Dictionary = song.charts[1]
	check(standard.name == "夜明けごっこ" and hard.name == "夜明けごっこ(hard)" and front.selected_chart == 0, "The default chart is initially selected before the alternate chart")
	for index in front.tracks.size():
		check(front.dial.diamond_rect(index).has_area() == front.dial.bar_rect(index).has_area(), "Each visible song has a difficulty target, and off-screen songs have none")
	for dimensions in [Vector2(320, 568), Vector2(390, 844), Vector2(960, 540)]:
		front.size = dimensions
		await process_frame
		check(not front.song_title_label.get_global_rect().intersects(front.best_record.get_global_rect()) and not front.song_meta_label.get_global_rect().intersects(front.best_record.get_global_rect()), "Song information and best records have separate reading areas at %dx%d" % [dimensions.x, dimensions.y])
		var badge := front.dial.diamond_rect(yoake)
		check(badge.has_area() and not front.dial.bar_rect(yoake).intersects(badge) and Rect2(Vector2.ZERO, front.dial.size).encloses(badge), "The difficulty target fits beside the playable song bar at %dx%d" % [dimensions.x, dimensions.y])
	front.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	await process_frame
	await touch(front.dial, front.dial.diamond_rect(yoake).get_center())
	await touch(front.dial, front.dial.diamond_rect(yoake).get_center())
	check(front.song_preview.audio_path.is_empty(), "Changing difficulty cannot bypass the initial dwell")
	await create_timer(0.55).timeout
	var playing_excerpt := front.song_preview.clock.player.get_stream_playback()
	# A difficulty may end its chart early while still sharing the same recording.
	var original_preview_end: float = hard.preview_end_seconds
	hard.preview_end_seconds = hard.preview_start_seconds + 5.0
	await touch(front.dial, front.dial.diamond_rect(yoake).get_center())
	check(app.current_view == front and front.screen == "songs" and front.selected_track == yoake and front.selected_chart == 1, "Touching the difficulty diamond selects the hard chart without launching")
	check(front.song_preview.clock.player.get_stream_playback() == playing_excerpt, "Switching difficulty on the same recording continues the current excerpt")
	hard.preview_end_seconds = original_preview_end
	await key(KEY_DOWN)
	await key(KEY_UP)
	check(front.selected_track == yoake and front.selected_chart == 1, "Returning to a song on the dial restores its chosen chart")
	await touch(front.dial, front.dial.bar_rect(yoake).get_center())
	await process_frame
	player = app.current_view as PlayerView
	check(player != null and player.initial_path == hard.path and player.session.notes.size() == int(hard.notes) and player.clock.running, "Touching the song name starts the chosen hard chart and its audio directly")
	app._show_front(true)
	await process_frame
	await process_frame
	front = app.current_view as FrontMenu
	check(front.selected_track == yoake and front.selected_chart == 1, "Returning from gameplay restores both the song and its last played chart")
	await key(KEY_LEFT)
	check(front.selected_track == yoake and front.selected_chart == 0, "Left selects the first chart without moving to another song")
	await key(KEY_RIGHT)
	check(front.selected_track == yoake and front.selected_chart == 1, "Right selects the alternate chart without launching")
	await key(KEY_LEFT)
	await key(KEY_ENTER)
	player = app.current_view as PlayerView
	check(player != null and player.initial_path == standard.path and player.session.notes.size() == int(standard.notes) and standard.notes != hard.notes and player.clock.running, "Keyboard confirmation starts the exact chart selected with the arrow keys")
	app.queue_free()
	await process_frame
	var invalid := FrontMenu.new()
	invalid.theme = AppStyle.make_theme()
	invalid.initial_chart = "res://missing-song-for-test.json"
	root.add_child(invalid)
	invalid.size = Vector2(540, 960)
	invalid.show_library(false)
	check(invalid.song_preview.audio_path.is_empty(), "An unavailable song produces no preview")
	check(not invalid.best_record.is_visible_in_tree(), "An unavailable song has no record panel")
	var launches: Array[String] = []
	invalid.play_requested.connect(func(path: String) -> void: launches.append(path))
	await touch(invalid.dial, invalid.dial.diamond_rect(0).get_center())
	check(invalid.selected_chart == -1 and launches.is_empty(), "Tapping the diamond on an unavailable song leaves it unplayable")
	await touch(invalid.dial, invalid.dial.bar_rect(0).get_center())
	check(not str(invalid.tracks[0].error).is_empty() and launches.is_empty() and not invalid.song_meta_label.text.is_empty(), "An unavailable song shows an explanation and tapping it cannot start play")
	invalid.queue_free()
	await process_frame
	var empty := FrontMenu.new()
	empty.theme = AppStyle.make_theme()
	empty.songs_root = "user://tests/no-such-song-library"
	root.add_child(empty)
	empty.size = Vector2(540, 960)
	empty.show_library(false)
	await key(KEY_DOWN)
	await key(KEY_ENTER)
	check(not empty.best_record.is_visible_in_tree(), "An empty library shows no song record panel")
	check(empty.tracks.is_empty() and empty.dial.selected == -1 and empty.screen == "songs", "An empty song library remains usable without an invalid selection or division by zero")
	empty.queue_free()
	await process_frame
	await create_timer(0.15).timeout
	print("Front flow: %d checks, %d failures" % [checks, failures.size()])
	quit(0 if failures.is_empty() else 1)
