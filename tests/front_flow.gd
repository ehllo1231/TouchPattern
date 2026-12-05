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
	front.track_scroller.ensure_control_visible(front.track_buttons[index])
	await process_frame
	await process_frame
	await touch(front.track_buttons[index], front.track_buttons[index].size * 0.5)
	await create_timer(0.42).timeout
	await process_frame


func swipe_songs(front: FrontMenu) -> void:
	# The headless display reports a touchscreen only in emulation mode.
	# Android provides this capability natively; keep the app setting intact.
	var previous_emulation := Input.emulate_touch_from_mouse
	Input.emulate_touch_from_mouse = true
	var transform := front.track_scroller.get_global_transform_with_canvas()
	var start := transform * Vector2(220, 450)
	var press := InputEventScreenTouch.new()
	press.position = start
	press.pressed = true
	Input.parse_input_event(press)
	await process_frame
	for step in range(1, 7):
		var drag := InputEventScreenDrag.new()
		drag.position = transform * Vector2(220, 450 - step * 40)
		drag.relative = transform.basis_xform(Vector2(0, -40))
		drag.velocity = drag.relative * 30.0
		Input.parse_input_event(drag)
		await process_frame
	var release := InputEventScreenTouch.new()
	release.position = transform * Vector2(220, 210)
	release.pressed = false
	Input.parse_input_event(release)
	await create_timer(0.45).timeout
	Input.emulate_touch_from_mouse = previous_emulation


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
	check(front.track_titles.size() == discovered.size() and front.library_view.find_children("*", "Button", true, false).size() == discovered.size() + 1, "Song selection contains every discovered song and a back control")
	check(song_index(front, "Electric Dreams") >= 0 and song_index(front, "The Descent Loop") >= 0 and song_index(front, "夜明けごっこ") >= 0, "All three song folders appear without a fixed song list")
	for song in front.tracks:
		for chart: Dictionary in song.charts:
			check(str(chart.error).is_empty() and str(chart.path).begins_with("res://Songs/"), "Chart and audio load from Songs: " + str(chart.name))
	for dimensions in [Vector2(320, 568), Vector2(360, 800), Vector2(390, 844), Vector2(540, 960), Vector2(768, 1024), Vector2(1100, 900), Vector2(960, 540)]:
		front.size = dimensions
		await process_frame
		var bounds := Rect2(Vector2.ZERO, dimensions).grow(0.1)
		check(bounds.encloses(front.stage.get_global_rect()) and bounds.encloses(front.title_art.get_global_rect()) and bounds.encloses(front.track_scroller.get_global_rect()) and bounds.encloses(front.chart_scroller.get_global_rect()), "Title and scrollable lists fit %dx%d" % [dimensions.x, dimensions.y])
		var sky_rect := front.title_art.get_global_rect()
		check(sky_rect.position.is_equal_approx(Vector2.ZERO) and sky_rect.size.is_equal_approx(dimensions), "Title sky fills %dx%d" % [dimensions.x, dimensions.y])
		check(front.back_button.size.y * front.stage.scale.y >= 44.0, "Navigation remains touchable at %dx%d" % [dimensions.x, dimensions.y])
	front.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	await process_frame
	await touch(front.title_touch, Vector2(8, 8))
	await create_timer(0.42).timeout
	await process_frame
	check(front.screen == "songs" and front.library_view.visible and not front.title_touch.visible and not front.track_buttons[0].disabled, "A touch away from the logo opens the song selection without also launching gameplay")
	check(not front.title_music.playing, "Leaving the title stops its music")
	check(front.track_scroller.get_v_scroll_bar().max_value > front.track_scroller.get_v_scroll_bar().page, "The growing song list scrolls instead of extending beyond the screen")
	await swipe_songs(front)
	check(app.current_view == front and front.track_scroller.scroll_vertical > 0 and front.screen == "songs", "A finger swipe scrolls the list without accidentally launching the touched song (scroll=%d, touchscreen=%s)" % [front.track_scroller.scroll_vertical, DisplayServer.is_touchscreen_available()])
	await select_song(front, "The Descent Loop")
	check(app.current_view is PlayerView, "Touching the first song opens a real player")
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
	check(front.screen == "songs" and not front.title_music.playing and not front._switching and front.track_buttons.size() == discovered.size(), "Returning reloads every discovered song rather than reopening the title")
	await key(KEY_ESCAPE)
	check(front.screen == "title" and front.title_music.playing, "Escape returns to the title and restarts its music")
	await key(KEY_ENTER)
	check(front.screen == "songs" and app.current_view is FrontMenu, "Enter opens song selection without consuming the same key as a play action")
	await select_song(front, "Electric Dreams")
	player = app.current_view as PlayerView
	if player == null:
		quit(1)
		return
	check(player.chart.title == "Electric Dreams" and player.state == "playing" and player.clock.running and not player.menu.visible, "The second card starts Electric Dreams instead of replaying the first song")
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
	check(front != null and front.track_buttons.size() == discovered.size() and front.screen == "songs", "Results return to the complete discovered song selection")
	if front != null:
		front.track_buttons[song_index(front, "Electric Dreams")].grab_focus()
		await process_frame
		await key(KEY_ENTER)
		check(app.current_view is PlayerView and app.current_view.chart.title == "Electric Dreams", "Keyboard activation of the second card launches the second song")
	app._show_front(true)
	await process_frame
	await process_frame
	front = app.current_view as FrontMenu
	await select_song(front, "夜明けごっこ")
	check(app.current_view == front and front.screen == "charts" and front.chart_view.visible and not front.library_view.visible and front.chart_buttons.size() == 2, "Touching the song with two charts opens a chart picker without starting gameplay")
	var song: Dictionary = front.tracks[front.active_track]
	check(song.charts[0].name == "夜明けごっこ" and song.charts[1].name == "夜明けごっこ(hard)", "The default chart appears first and both file names distinguish the choices")
	for dimensions in [Vector2(320, 568), Vector2(390, 844), Vector2(960, 540)]:
		front.size = dimensions
		await process_frame
		check(Rect2(Vector2.ZERO, dimensions).grow(0.1).encloses(front.chart_scroller.get_global_rect()), "Chart selection fits %dx%d" % [dimensions.x, dimensions.y])
	front.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	await process_frame
	await touch(front.chart_back_button, front.chart_back_button.size * 0.5)
	await create_timer(0.42).timeout
	check(front.screen == "songs" and front.track_scroller.scroll_vertical > 0, "The chart picker's back button returns to the song list and retains its scroll position")
	await select_song(front, "夜明けごっこ")
	await key(KEY_ESCAPE)
	check(front.screen == "songs", "Escape returns from charts to songs")
	await select_song(front, "夜明けごっこ")
	app._notification(Node.NOTIFICATION_WM_GO_BACK_REQUEST)
	await create_timer(0.42).timeout
	check(front.screen == "songs", "Android Back returns from charts to songs")
	await select_song(front, "夜明けごっこ")
	var standard: Dictionary = front.tracks[front.active_track].charts[0]
	await touch(front.chart_buttons[0], front.chart_buttons[0].size * 0.5)
	await process_frame
	player = app.current_view as PlayerView
	check(player != null and player.initial_path == standard.path and player.session.notes.size() == int(standard.notes) and player.clock.running, "Touching the default chart starts its exact file, note data, and audio")
	app._show_front(true)
	await process_frame
	await process_frame
	front = app.current_view as FrontMenu
	await select_song(front, "夜明けごっこ")
	var hard: Dictionary = front.tracks[front.active_track].charts[1]
	await key(KEY_DOWN)
	check(front.selected_chart == 1 and front.chart_buttons[1].has_focus(), "Keyboard navigation selects the other chart")
	await key(KEY_ENTER)
	player = app.current_view as PlayerView
	check(player != null and player.initial_path == hard.path and player.session.notes.size() == int(hard.notes) and hard.notes != standard.notes and player.clock.running, "Keyboard confirmation starts the hard chart instead of the default chart")
	app.queue_free()
	await process_frame
	var invalid := FrontMenu.new()
	invalid.theme = AppStyle.make_theme()
	invalid.initial_chart = "res://missing-song-for-test.json"
	root.add_child(invalid)
	invalid.size = Vector2(540, 960)
	invalid.show_library(false)
	check(not str(invalid.tracks[0].error).is_empty() and invalid.track_buttons[0].disabled, "A missing song shows an error instead of silently launching a different track")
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
	check(empty.tracks.is_empty() and empty.track_buttons.is_empty() and empty.screen == "songs", "An empty song library remains usable without an invalid selection or division by zero")
	empty.queue_free()
	await process_frame
	await create_timer(0.15).timeout
	print("Front flow: %d checks, %d failures" % [checks, failures.size()])
	quit(0 if failures.is_empty() else 1)
