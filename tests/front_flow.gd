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


func key(code: int, settle_seconds: float = 0.42) -> void:
	for pressed in [true, false]:
		var event := InputEventKey.new()
		event.physical_keycode = code
		event.keycode = code
		event.pressed = pressed
		Input.parse_input_event(event)
		await process_frame
	if settle_seconds > 0.0:
		await create_timer(settle_seconds).timeout
	await process_frame


func tap_pause_select(app: Control, point: Vector2) -> FrontMenu:
	var player := app.current_view as PlayerView
	await touch(player.hud.pause_button, player.hud.pause_button.size * 0.5)
	await touch(player, point)
	await process_frame
	return app.current_view as FrontMenu


func check_repeated_select_tap(app: Control) -> void:
	# At 540×960 the Select label and a neighboring song occupy this same spot.
	var point := Vector2(350, 657)
	var chart_path: String = app.current_view.chart_path
	var front := await tap_pause_select(app, point)
	check(front != null, "Tapping the Select label opens the library")
	if front == null:
		return
	var restored := front.selected_track
	await create_timer(0.10).timeout
	await touch(front, point + Vector2(2, 1))
	check(app.current_view == front and front.selected_track == restored, "A rapid second tap on the old Select label keeps the restored song")
	await touch(front, point)
	check(app.current_view == front and front.selected_track != restored, "The next tap on the same song works after the repeated tap is consumed")

	app._play_song(chart_path)
	front = await tap_pause_select(app, point)
	await touch(front.dial, front.dial.bar_rect(front.selected_track).get_center())
	check(app.current_view is PlayerView, "A deliberate tap elsewhere on the dial can play the restored song immediately")
	if not app.current_view is PlayerView:
		return
	front = await tap_pause_select(app, point)
	var down := InputEventScreenTouch.new()
	down.pressed = true
	down.position = point
	Input.parse_input_event(down)
	await process_frame
	var drag := InputEventScreenDrag.new()
	drag.relative = Vector2(0, -70)
	drag.position = point + drag.relative
	Input.parse_input_event(drag)
	await process_frame
	var up := InputEventScreenTouch.new()
	up.position = drag.position
	Input.parse_input_event(up)
	await process_frame
	check(app.current_view == front and front.selected_track != restored, "A drag starting on the old Select label can turn the dial immediately")


func song_index(front: FrontMenu, title: String) -> int:
	for index in range(front.tracks.size()):
		if front.tracks[index].title == title:
			return index
	return -1


func finish_for_return(app: Control, path: String) -> PlayerView:
	app._play_song(path)
	var player := app.current_view as PlayerView
	player.save_best_record = false
	player._finish()
	await process_frame
	return player


func check_result_handoff(app: Control, path: String) -> void:
	for part in [&"select_icon", &"select_text"]:
		var player := await finish_for_return(app, path)
		var results := player.result_screen
		var point := results.board_transform() * results.part_rect(part).get_center()
		await touch(player, point)
		await process_frame
		var front := app.current_view as FrontMenu
		check(front != null, "The result Select icon and caption both open the library")
		if front == null:
			return
		var original := front.selected_track
		await create_timer(0.095).timeout
		await touch(front, point)
		check(app.current_view == front and front.selected_track == original, "A repeated tap at the old result control preserves the restored choice")
	for confirmation: Key in [KEY_ENTER, KEY_SPACE]:
		var player := await finish_for_return(app, path)
		player.result_screen.select_button.grab_focus(true)
		await key(confirmation, 0.1)
		var front := app.current_view as FrontMenu
		check(front != null, "Result Select accepts Enter and Space")
		if front == null:
			return
		await key(confirmation, 0.0)
		check(app.current_view == front, "An immediate repeat of the same confirmation leaves the library open")
		if app.current_view == front:
			await key(confirmation, 0.0)
			check(app.current_view is PlayerView and app.current_view.state == "playing", "A subsequent fresh confirmation starts the song exactly once")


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


func nameplate_for(front: FrontMenu, song: int) -> Label:
	var row := posmod(song - front.dial._first_slot(), front.tracks.size())
	if row < front.dial._labels.size():
		var label := front.dial._labels[row]
		if label.visible and label.text == front.tracks[song].title:
			return label
	return null


func nameplate_geometry(label: Label) -> Vector3:
	return Vector3(label.get_theme_font_size("font_size") * label.scale.y, label.scale.x, label.size.x)


func check_nameplate_zoom(front: FrontMenu, song: int, regular: Vector3, face: Font, zoom: float) -> void:
	var label := nameplate_for(front, song)
	var expected := Vector3(regular.x * zoom, regular.y * zoom, regular.z)
	check(label != null and label.get_theme_font("font") == face and nameplate_geometry(label).is_equal_approx(expected),
			"%s scales by %.4f at dial phase %.3f with its original font and layout width" % [front.tracks[song].title, zoom, front.dial._phase])


func drag_song_bar(front: FrontMenu, offsets: Array[int], stays_on_song: bool) -> void:
	var dial := front.dial
	var transform := dial.get_global_transform_with_canvas()
	var starting_song := dial.selected
	var next_song := posmod(starting_song + 1, front.tracks.size())
	var incoming := nameplate_for(front, next_song)
	check(incoming != null, "The incoming nameplate is visible before the drag")
	if incoming == null:
		return
	var regular := nameplate_geometry(incoming)
	var face := incoming.get_theme_font("font")
	var start_phase := dial._phase
	var extra_scale := front._layout.dial_title_zoom_percent / 100.0
	check_nameplate_zoom(front, starting_song, regular, face, 1.0 + extra_scale)
	var metadata_origin := front.bpm_unit.global_position
	var center := dial.bar_rect(starting_song).get_center()
	var playback := front.song_preview.clock.player.get_stream_playback()
	var press := InputEventScreenTouch.new()
	press.position = transform * center
	press.pressed = true
	Input.parse_input_event(press)
	await process_frame
	var last_offset := 0
	var previous_distance := 1.0
	var previous_scale := incoming.scale.x
	for offset in offsets:
		var drag := InputEventScreenDrag.new()
		drag.position = transform * (center + Vector2(0, offset))
		drag.relative = transform.basis_xform(Vector2(0, offset - last_offset))
		last_offset = offset
		Input.parse_input_event(drag)
		await process_frame
		var travel := dial._phase - start_phase
		check_nameplate_zoom(front, next_song, regular, face, 1.0 + extra_scale * dial._focus_weight(1.0 - travel))
		check_nameplate_zoom(front, starting_song, regular, face, 1.0 + extra_scale * dial._focus_weight(travel))
		if stays_on_song:
			check(playback != null and front.song_preview.clock.player.get_stream_playback() == playback, "Small drags within a song keep its current preview playing")
		else:
			var distance := absf(1.0 - travel)
			var moving := nameplate_for(front, next_song)
			if moving != null:
				if extra_scale > 0.0:
					check((previous_distance - distance) * (moving.scale.x - previous_scale) > 0.0,
							"The incoming title grows on approach and shrinks on reversal at offset %d" % offset)
				else:
					check(is_equal_approx(moving.scale.x, previous_scale), "Zero enlargement keeps a moving nameplate at its original scale")
				previous_scale = moving.scale.x
			previous_distance = distance
	if not stays_on_song:
		check(front.song_preview.audio_path.is_empty(), "Dragging to another song silences the previous preview before release")
		check(front.selected_track == next_song and front.song_title_label.text.replace("\n", " ") == front.tracks[next_song].title, "The song info follows the highlighted row while the drag is held")
		check(front.bpm_value.text == str(roundi(front.tracks[next_song].bpm)) and front.bpm_unit.global_position == metadata_origin, "The held selection updates the tempo on its fixed baseline")
		await create_timer(0.75).timeout
		check(front.cover.texture.resource_path == front.tracks[next_song].cover_path and front.previous_cover.texture == null,
				"Pausing mid-drag shows the highlighted song's cover without waiting for release")
		check(front.song_preview.audio_path.is_empty(), "Holding a new cover does not start its audio preview")
	var release := InputEventScreenTouch.new()
	release.position = transform * (center + Vector2(0, last_offset))
	Input.parse_input_event(release)
	Input.flush_buffered_events()
	if not stays_on_song:
		var snap := dial._snap
		check(snap != null, "Releasing between rows starts a snap")
		if snap != null:
			var distance_before := absf(start_phase + 1.0 - dial._phase)
			snap.custom_step(0.045)
			var remaining := absf(start_phase + 1.0 - dial._phase)
			check(remaining > 0.0 and remaining < distance_before, "The snap advances toward the incoming row")
			check_nameplate_zoom(front, next_song, regular, face, 1.0 + extra_scale * dial._focus_weight(remaining))
			snap.custom_step(0.5)
	var centered := starting_song if stays_on_song else next_song
	var adjacent := next_song if stays_on_song else starting_song
	check_nameplate_zoom(front, centered, regular, face, 1.0 + extra_scale)
	check_nameplate_zoom(front, adjacent, regular, face, 1.0)
	var centered_label := nameplate_for(front, centered)
	var arrival := nameplate_geometry(centered_label) if centered_label != null else Vector3.ZERO
	var dwell := create_timer(0.75 if stays_on_song else 0.45)
	var held_size := true
	while dwell.time_left > 0.0:
		await process_frame
		held_size = held_size and centered_label != null and nameplate_geometry(centered_label).is_equal_approx(arrival)
	check(held_size, "The centered title holds its arrival size on every frame of the dwell")
	if stays_on_song:
		check(front.song_preview.clock.player.get_stream_playback() == playback, "Releasing a small drag does not restart the excerpt after the dwell")


func start_game(selection_path: String) -> Control:
	var app: Control = load("res://scenes/app.tscn").instantiate()
	app.selection_path = selection_path
	root.add_child(app)
	app.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	return app


func check_recent_selection() -> void:
	var path := "user://test-selection-%d-%d.cfg" % [OS.get_process_id(), Time.get_ticks_usec()]
	var app := start_game(path)
	var front := app.current_view as FrontMenu
	check(not FileAccess.file_exists(path), "Opening only the title does not change the saved song")
	front.show_library(false)
	front.dial.select_index(song_index(front, "MAL-F"), false)
	front.dial.step_chart(1)
	await create_timer(0.35).timeout
	var saved := ConfigFile.new()
	check(saved.load(path) == OK and saved.get_value("selection", "difficulty", "") == "normal",
			"Browsing saves a selection without launching a chart or quitting")
	front.dial.step_chart(1)
	app._notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	check(saved.load(path) == OK and saved.get_value("selection", "difficulty", "") == "hard",
			"Suspending immediately after a tap saves the new difficulty")
	front.dial.select_index(song_index(front, "Keep Me Jumping"))
	app.free()

	app = start_game(path)
	front = app.current_view as FrontMenu
	check(front.screen == "title", "Restoring the dial keeps the title screen")
	front.show_library(false)
	check(front.selected_track == song_index(front, "Keep Me Jumping") and front.difficulty_label.text == "Normal",
			"Closing during the snap restores the last highlighted song and its playable fallback")
	front.dial.select_index(song_index(front, "MAL-F"), false)
	check(front.difficulty_label.text == "Hard", "The previous global tier survives restarting on a fallback")
	front.dial.select_index(song_index(front, "夜明けごっこ"), false)
	front.dial.step_chart(-1)
	app.free()

	app = start_game(path)
	front = app.current_view as FrontMenu
	var last_title_playback: WeakRef = weakref(front.title_music.get_stream_playback())
	front.show_library(false)
	check(front.selected_track == song_index(front, "夜明けごっこ") and front.difficulty_label.text == "Normal",
			"An immediate exit restores the latest Unicode song and tier together")
	app.free()
	DirAccess.remove_absolute(path)
	# A frame that includes song loading can exhaust a SceneTree timer before
	# the audio mixer releases the stopped title stream.
	var deadline := Time.get_ticks_msec() + 500
	while last_title_playback.get_ref() != null and Time.get_ticks_msec() < deadline:
		await process_frame


func check_record_heading(front: FrontMenu, path: String, chart: Dictionary) -> void:
	var heading := front.record_heading
	check(not heading.is_processing() and not heading.neon.visible, "Unplayed charts leave BEST RECORD steady")
	check(front.BestRecords.achievement_for({"accuracy": 100.0}) == RhythmSession.Achievement.NONE,
			"An old record without a clear flag cannot earn an achievement from rounded accuracy")
	var run := RhythmSession.new(chart)
	var note: Dictionary = run.notes[0]
	run.hit(note.cell, note.time + 0.07)
	run.auto_play(99999.0)
	front.BestRecords.save_run(path, run, front.records_directory)
	front._show_song_details(front.selected_track)
	check(heading.achievement == RhythmSession.Achievement.FULL_COMBO and heading.neon.visible
			and not heading.neon.material.get_shader_parameter("perfect"), "A saved full combo shows the cyan lettering immediately")
	var defaults := GuiLayout.new()
	heading.apply_layout(defaults)
	var light := heading.neon.material as ShaderMaterial
	check(is_equal_approx(light.get_shader_parameter("sweep_rate"), 1.0), "Default speed matches the original three-second hold")
	for hold in [3.0, 5.0, 10.0]:
		defaults.song_achievement_seconds = hold
		heading.apply_layout(defaults)
		heading._process(0.79)
		var sweep_age: float = light.get_shader_parameter("age") * light.get_shader_parameter("sweep_rate")
		check(is_equal_approx(sweep_age, 0.79), "The glint reaches center at 0.79 seconds during a %s second hold" % hold)
	defaults.song_achievement_seconds = 1.0
	defaults.song_sweep_seconds = 3.84
	heading.apply_layout(defaults)
	heading._process(0.95)
	check(light.get_shader_parameter("age") * light.get_shader_parameter("sweep_rate") >= 1.75
			and heading.neon.visible, "A short hold fits the sweep before the caption fades")
	defaults.song_achievement_seconds = 5.0
	heading.apply_layout(defaults)
	heading._process(1.58)
	check(is_equal_approx(light.get_shader_parameter("age") * light.get_shader_parameter("sweep_rate"), 0.79),
			"Restoring a longer hold recovers the requested half-speed sweep")
	defaults = GuiLayout.new()
	heading.apply_layout(defaults)
	var score_rect := front.record_score.get_global_rect()
	heading._process(2.99)
	check(heading.neon.visible and heading.self_modulate.a == 0.0, "The achievement holds for three seconds")
	heading._process(0.37)
	check(heading.self_modulate.a > 0.0 and heading.self_modulate.a < 1.0, "BEST RECORD fades in after the achievement")
	heading._process(0.15)
	check(not heading.neon.visible and heading.self_modulate.a == 1.0, "The first half-second fade completes")
	heading._process(1.98)
	check(not heading.neon.visible and heading.self_modulate.a == 1.0, "BEST RECORD holds for two seconds")
	heading._process(0.12)
	check(heading.self_modulate.a > 0.0 and heading.self_modulate.a < 1.0, "The return fade uses the same duration")
	heading._process(0.4)
	check(heading.neon.visible and heading.self_modulate.a == 0.0 and front.record_score.get_global_rect() == score_rect,
			"Six seconds wrap to the achievement without moving the score")
	defaults.song_achievement_seconds = 0.1
	defaults.song_record_fade_seconds = 0.0
	heading.apply_layout(defaults)
	front.show_title(false)
	front.show_library()
	front._transition.custom_step(0.26)
	check(heading.neon.is_visible_in_tree() and not heading.can_process(),
			"The library entrance fade does not consume a short achievement hold")
	front._transition.custom_step(0.1)
	check(heading.can_process() and heading.is_processing() and heading.neon.visible,
			"The achievement clock starts when the library is fully visible")
	heading._process(0.11)
	check(not heading.neon.visible and heading.self_modulate.a == 1.0,
			"A zero fade switches directly after the short hold")
	var returning := FrontMenu.new()
	returning.initial_chart = path
	returning.records_directory = front.records_directory
	returning.title_music_enabled = false
	returning.song_preview_enabled = false
	returning.start_in_library = true
	root.add_child(returning)
	returning.record_heading.apply_layout(defaults)
	returning.record_heading._process(0.13)
	check(returning.record_heading.neon.is_visible_in_tree(),
			"A slow frame while rebuilding song select after play cannot skip the first heading")
	returning.free()
	heading.apply_layout(front._layout)


func _run() -> void:
	root.size = Vector2i(540, 960)
	var bundled := SongLibrary.track("res://Songs/Neon Nights/Neon Nights (easy).json")
	check(str(bundled.error).is_empty() and bundled.title == "Neon Nights", "The real bundled song and authored chart load on a fresh install")
	check(OS.get_user_data_dir().replace("\\", "/").ends_with("/TouchPattern"), "Renaming RINNER preserves the existing charts and preferences directory")
	var discovered := SongLibrary.tracks()
	var app := start_game("")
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
	for index in front.tracks.size():
		var charts: Array = front.tracks[index].charts
		if charts.any(func(chart: Dictionary) -> bool: return chart.get("difficulty") == "easy" and chart.error.is_empty()):
			check(charts[front.dial.chart_index(index)].difficulty == "easy", "A fresh dial starts on Easy for " + str(front.tracks[index].title))
	check(song_index(front, "Electric Dreams") >= 0 and song_index(front, "Neon Nights") >= 0 and song_index(front, "夜明けごっこ") >= 0, "All three song folders appear without a fixed song list")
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
	var original_meta_origin := front.duration_label.global_position
	front._set_title_text(front.song_title_label, "Neon Nights")
	await process_frame
	await process_frame
	check(front.song_title_label.get_global_rect() == original_title_box and front.duration_label.global_position == original_meta_origin, "A one-line title keeps the title box and metadata in position")
	var long_title := "해가 지는 게 아쉬웠는데 다시 돌아오는 길"
	front._set_title_text(front.song_title_label, long_title)
	await process_frame
	await process_frame
	check(front.song_title_label.get_visible_line_count() == 2 and front.song_title_label.text.replace("\n", " ") == long_title and front.duration_label.global_position == original_meta_origin, "A wrapped title fits above the metadata without moving it")
	front._set_title_text(front.song_title_label, str(first.title))
	check(front.bpm_value.text == str(roundi(first.bpm)) and front.bpm_unit.text == "BPM" and front.meta_dot.text == "·" and front.duration_label.text.contains(":"), "The dial's info shows a whole BPM and a minutes:seconds duration")
	check(front.cover.texture != null and front.cover.texture.resource_path == first.cover_path, "Opening the dial loads the initial selection's background")
	front.records_directory = OS.get_temp_dir().path_join("rinner-record-test-%d" % Time.get_ticks_usec())
	front._show_song_details(front.selected_track)
	await process_frame
	var empty_score_y := front.record_score.global_position.y
	var record_labels := PackedStringArray()
	for label: Label in front.best_record.find_children("*", "Label", true, false):
		if label.is_visible_in_tree():
			record_labels.append(label.text)
	check(record_labels == PackedStringArray(["BEST RECORD", "—", "—", "—"]) and not front.rank_art.is_visible_in_tree(), "An unplayed chart shows the heading and three empty values without a rank")
	var empty_rank_font := front.empty_rank.get_theme_font("font") as FontVariation
	check(empty_rank_font.base_font == preload("res://assets/fonts/Geist.ttf") and empty_rank_font.variation_transform == Transform2D.IDENTITY, "The empty rank dash uses the original upright face")
	var record_path: String = first.charts[front.selected_chart].path
	var record_chart: Dictionary = TouchChart.read(record_path).chart
	check_record_heading(front, record_path, record_chart)
	var perfect := RhythmSession.new(record_chart)
	perfect.auto_play(99999.0)
	var missed := RhythmSession.new(record_chart)
	missed.advance(99999.0)
	for run: RhythmSession in [missed, perfect, missed]:
		front.BestRecords.save_run(record_path, run, front.records_directory)
	front._show_song_details(front.selected_track)
	check(front.record_heading.achievement == RhythmSession.Achievement.ALL_PERFECT
			and front.record_heading.neon.visible and front.record_heading.neon.material.get_shader_parameter("perfect"),
			"An all-perfect high score starts with the gold heading")
	check(front.record_score.text.replace(",", "") == str(perfect.score) and front.record_score.text.contains(",") and front.record_accuracy.text == "100.0%" and front.record_rank == "S", "A higher score replaces a saved result and survives a lower-scoring replay")
	var grade_material := front.rank_art.material as ShaderMaterial
	check(front.rank_art.is_visible_in_tree() and not front.empty_rank.visible and front.rank_art.texture == preload("res://assets/ui/result_grades.svg"), "An earned rank replaces the dash with the result artwork")
	check(grade_material.shader == preload("res://scripts/ui/result_grade.gdshader") and grade_material.get_shader_parameter("select_glow") == true
			and grade_material.get_shader_parameter("show_reflection") == false, "Song select adds a neon glow to the result lettering without a floor reflection")
	await process_frame
	check(is_equal_approx(front.record_score.global_position.y, empty_score_y), "Swapping the dash for rank art keeps the score on the same line")
	for value: Label in [front.record_score, front.record_accuracy]:
		check(value.horizontal_alignment == HORIZONTAL_ALIGNMENT_RIGHT and is_equal_approx(value.get_global_rect().end.x, front.best_record.get_global_rect().end.x), "Record values end at the right edge of the panel")
	check(is_equal_approx(front.rank_slot.global_position.x, front.record_values.global_position.x)
			and front.rank_art.get_global_rect().get_center().distance_to(front.rank_slot.get_global_rect().get_center()) < 1.0
			and front.rank_art.get_global_rect().end.x < front.record_accuracy.get_global_rect().end.x - front.record_accuracy.get_minimum_size().x,
			"The scaled rank stays centered in its slot on the left and clears the accuracy text")
	front.record_score.text = "111,111"
	var six_digit_width := front.record_score.get_minimum_size().x
	for score in ["180,600", "888,888"]:
		front.record_score.text = score
		check(is_equal_approx(front.record_score.get_minimum_size().x, six_digit_width), "Six-digit scores retain the same width beside the rank: " + score)
	front._show_song_details(front.selected_track)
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
	check(not front.record_heading.is_processing() and front.record_heading.self_modulate.a == 1.0
			and not front.record_heading.neon.visible, "Switching to an unplayed chart cancels the previous animation")
	check(front.cover.texture != null and front.cover.texture.resource_path == front.tracks[1].cover_path, "Settling on another song updates its background")
	check(front.song_preview.audio_path.is_empty(), "Song art can settle before the preview is audible")
	await key(KEY_DOWN)
	check(front.song_preview.audio_path.is_empty(), "A neighboring song passed during scrolling stays silent")
	await key(KEY_UP)
	check(front.song_preview.audio_path.is_empty(), "Returning to the same song starts a fresh dwell")
	await create_timer(0.35).timeout
	check(front.song_preview.audio_path == front.tracks[1].audio_path, "Dwelling starts only the final selection")
	await drag_song_bar(front, [-13, 11, 0], true)
	await drag_song_bar(front, [-15, -30, -45, -60, -75, -45], false)
	check(app.current_view == front and front.selected_track > 1 and front.screen == "songs", "Dragging a song bar rotates the dial without launching on release")
	app._notification(Node.NOTIFICATION_WM_GO_BACK_REQUEST)
	check(front.song_preview.audio_path.is_empty(), "Leaving song select cancels its music immediately")
	await create_timer(0.60).timeout
	check(front.screen == "title" and front.song_preview.audio_path.is_empty(), "Android Back cancels the pending preview and returns to the title")
	await key(KEY_ENTER)
	await select_song(front, "Neon Nights")
	check(app.current_view is PlayerView, "Tapping the selected bar opens a real player")
	var player := app.current_view as PlayerView
	if player == null:
		app.queue_free()
		await process_frame
		quit(1)
		return
	check(player.chart.title == "Neon Nights" and player.state == "playing" and player.clock.running and not player.menu.visible, "The selected song immediately plays without another Start screen")
	player.size = Vector2(320, 568)
	await process_frame
	await touch(player.hud.pause_button, player.hud.pause_button.size * 0.5)
	var sheet := player.pause_sheet
	check(sheet.actions.is_visible_in_tree() and sheet.title_label.text == player.chart.title and sheet.select_button.is_visible_in_tree(), "Pausing identifies the current song and offers song selection")
	await touch(sheet.settings_button, sheet.settings_button.size * 0.5)
	await process_frame
	var pause_bounds := Rect2(Vector2.ZERO, player.size).grow(0.1)
	check(sheet.settings_view.is_visible_in_tree() and pause_bounds.encloses(sheet.options_scroller.get_global_rect()) and pause_bounds.encloses(sheet.back_button.get_global_rect()), "A small phone keeps pause settings and the route back on screen")
	await touch(sheet.back_button, sheet.back_button.size * 0.5)
	await process_frame
	check(sheet.actions.is_visible_in_tree() and player.state == "paused", "Leaving settings returns to the paused actions")
	await touch(sheet.select_button, sheet.select_button.size * 0.5)
	await process_frame
	await process_frame
	check(app.current_view is FrontMenu and not is_instance_valid(player), "Returning to song selection frees the player and its audio")
	front = app.current_view as FrontMenu
	check(front.screen == "songs" and not front.title_music.playing and not front._switching and front.tracks.size() == discovered.size() and front.selected_track == song_index(front, "Neon Nights"), "Returning from play restores the current song on the reloaded dial")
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
	var results := player.result_screen
	check(results.is_visible_in_tree() and results.select_button.is_visible_in_tree(), "Results retain the song selection route")
	check(results.song_label.text == "Electric Dreams" and results.score_label.text.replace(",", "") == str(player.session.score)
			and results.accuracy_label.text == "100.0%" and results.combo_label.text.replace(",", "") == str(note_count)
			and results.count_labels.PERFECT.text.replace(",", "") == str(note_count), "The result labels show the completed song and actual run")
	player.size = Vector2(320, 568)
	await process_frame
	await process_frame
	var result_bounds := Rect2(Vector2.ZERO, player.size).grow(0.1)
	check(results.get_rect().size.is_equal_approx(player.size) and result_bounds.encloses(results.restart_button.get_global_rect()) and result_bounds.encloses(results.select_button.get_global_rect()), "The full-screen result and its two actions fit a small phone")
	await touch(results.select_button, results.select_button.size * 0.5)
	await process_frame
	await process_frame
	front = app.current_view as FrontMenu
	check(front != null and front.tracks.size() == discovered.size() and front.screen == "songs" and front.selected_track == song_index(front, "Electric Dreams"), "Results return to the played song on the complete song selection")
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
	var hard_index: int = song.charts.find_custom(func(entry: Dictionary) -> bool: return entry.difficulty == "hard")
	var hard: Dictionary = song.charts[hard_index]
	check(standard.name == "夜明けごっこ" and hard_index >= 0 and front.difficulty_label.text == "Easy", "Easy is initially selected even when the folder's default chart is Normal")
	for index in front.tracks.size():
		check(front.dial.diamond_rect(index).has_area() == front.dial.bar_rect(index).has_area(), "Each visible song has a difficulty target, and off-screen songs have none")
	for dimensions in [Vector2(320, 568), Vector2(390, 844), Vector2(960, 540)]:
		front.size = dimensions
		await process_frame
		check(not front.song_title_label.get_global_rect().intersects(front.best_record.get_global_rect()) and not front.song_metadata.get_global_rect().intersects(front.best_record.get_global_rect()), "Song information and best records have separate reading areas at %dx%d" % [dimensions.x, dimensions.y])
		var badge := front.dial.diamond_rect(yoake)
		check(badge.has_area() and not front.dial.bar_rect(yoake).intersects(badge) and Rect2(Vector2.ZERO, front.dial.size).encloses(badge), "The difficulty target fits beside the playable song bar at %dx%d" % [dimensions.x, dimensions.y])
	front.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	await process_frame
	for tier in ["Normal", "Hard", "Easy", "Normal"]:
		await touch(front.dial, front.dial.diamond_rect(yoake).get_center())
		check(front.difficulty_label.text == tier, "The diamond cycles by difficulty to " + tier)
	check(front.song_preview.audio_path.is_empty(), "Changing difficulty cannot bypass the initial dwell")
	await create_timer(0.55).timeout
	var playing_excerpt := front.song_preview.clock.player.get_stream_playback()
	# A difficulty may end its chart early while still sharing the same recording.
	var original_preview_end: float = hard.preview_end_seconds
	hard.preview_end_seconds = hard.preview_start_seconds + 5.0
	await touch(front.dial, front.dial.diamond_rect(yoake).get_center())
	check(app.current_view == front and front.screen == "songs" and front.selected_track == yoake and front.selected_chart == hard_index, "Touching the difficulty diamond selects the hard chart without launching")
	check(front.song_preview.clock.player.get_stream_playback() == playing_excerpt, "Switching difficulty on the same recording continues the current excerpt")
	hard.preview_end_seconds = original_preview_end
	await key(KEY_DOWN)
	await key(KEY_UP)
	check(front.selected_track == yoake and front.selected_chart == hard_index, "Returning to a song on the dial restores its chosen chart")
	await touch(front.dial, front.dial.bar_rect(yoake).get_center())
	await process_frame
	player = app.current_view as PlayerView
	check(player != null and player.initial_path == hard.path and player.session.notes.size() == int(hard.notes) and player.clock.running, "Touching the song name starts the chosen hard chart and its audio directly")
	await key(KEY_ESCAPE)
	sheet = player.pause_sheet
	check(player.state == "paused" and sheet.resume_button.has_focus(), "Escape opens pause with Resume ready for the keyboard")
	await key(KEY_ENTER)
	check(player.state == "playing" and player.clock.running, "Enter immediately resumes the song after Escape")
	await key(KEY_ESCAPE)
	for action in [sheet.restart_button, sheet.select_button, sheet.settings_button, sheet.resume_button]:
		await key(KEY_TAB)
		check(action.has_focus(), "Tab reaches each pause action and cycles back to Resume")
	await key(KEY_DOWN)
	check(sheet.restart_button.has_focus(), "Down reaches Restart from Resume")
	await key(KEY_RIGHT)
	check(sheet.select_button.has_focus(), "Right moves from Restart to Select")
	await key(KEY_DOWN)
	check(sheet.settings_button.has_focus(), "Down moves from Select to settings")
	await key(KEY_ENTER)
	check(sheet.settings_view.is_visible_in_tree(), "Enter opens settings from the focused gear")
	await key(KEY_ESCAPE)
	check(sheet.actions.is_visible_in_tree() and sheet.settings_button.has_focus(true) and player.state == "paused", "Escape visibly focuses the gear while the song stays paused")
	await key(KEY_RIGHT)
	check(sheet.select_button.has_focus(), "Right moves from the gear to Select")
	await key(KEY_ENTER)
	await process_frame
	await process_frame
	front = app.current_view as FrontMenu
	check(front != null and front.selected_track == yoake and front.selected_chart == hard_index, "Keyboard Select restores both the song and its last played chart")
	if front == null:
		app.queue_free()
		await process_frame
		quit(1)
		return
	await key(KEY_LEFT)
	check(front.selected_track == yoake and front.selected_chart == 0, "Left selects the first chart without moving to another song")
	await key(KEY_RIGHT)
	check(front.selected_track == yoake and front.selected_chart == hard_index, "Right selects the alternate chart without launching")
	await select_song(front, "Keep Me Jumping")
	player = app.current_view as PlayerView
	check(player.chart.difficulty == "normal", "A song without Hard starts its displayed Normal chart")
	await key(KEY_ESCAPE)
	await touch(player.pause_sheet.select_button, player.pause_sheet.select_button.size * 0.5)
	await process_frame
	await process_frame
	front = app.current_view as FrontMenu
	check(front.selected_track == song_index(front, "Keep Me Jumping") and front.difficulty_label.text == "Normal"
			and front.dial.chart_index(yoake) == hard_index, "Playing a fallback preserves the preferred Hard tier on other songs")
	front.dial.select_index(yoake, false)
	await key(KEY_LEFT)
	await key(KEY_ENTER)
	player = app.current_view as PlayerView
	check(player != null and player.initial_path == standard.path and player.session.notes.size() == int(standard.notes) and standard.notes != hard.notes and player.clock.running, "Keyboard confirmation starts the exact chart selected with the arrow keys")
	await check_repeated_select_tap(app)
	await check_result_handoff(app, hard.path)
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
	check(not str(invalid.tracks[0].error).is_empty() and launches.is_empty() and invalid.song_status.is_visible_in_tree() and not invalid.song_status.text.is_empty(), "An unavailable song shows an explanation and tapping it cannot start play")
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
	await check_recent_selection()
	print("Front flow: %d checks, %d failures" % [checks, failures.size()])
	quit(0 if failures.is_empty() else 1)
