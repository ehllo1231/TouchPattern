extends SceneTree

var checks := 0
var failures: Array[String] = []
var fixture := "user://tests/song_library_%d" % OS.get_process_id()


func _initialize() -> void:
	_run.call_deferred()


func check(condition: bool, description: String) -> void:
	checks += 1
	if not condition:
		failures.append(description)
		push_error("FAIL: " + description)


func write(path: String, content: String) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(content)
	file.close()


func add_chart(folder: String, filename: String, missing_audio: bool = false, bpm: float = 112.0, level: Variant = null, difficulty: String = "") -> String:
	var chart: Dictionary = TouchChart.read(TouchChart.SAMPLE).chart
	chart.title = "Same title"
	chart.audio = "missing.mp3" if missing_audio else ProjectSettings.globalize_path("res://assets/audio/first_echo.wav")
	chart.bpm = bpm
	if level != null:
		chart.difficulty_level = level
	if not difficulty.is_empty():
		chart.difficulty = difficulty
	var path := fixture.path_join(folder).path_join(filename)
	write(path, JSON.stringify(chart))
	return path


func find_song(songs: Array[Dictionary], name: String) -> Dictionary:
	for song in songs:
		if song.directory.get_file() == name:
			return song
	return {}


func check_renamed_charts() -> void:
	for previous: String in SongLibrary.RENAMED_CHARTS:
		# Separate former names that now resolve to the same chart.
		var records := fixture.path_join("old_records").path_join(previous.sha256_text())
		var path := SongLibrary.restored_chart_path(previous)
		var title := path.get_base_dir().get_file()
		var entry := SongLibrary.track(path)
		check(entry.error.is_empty() and entry.title == title and entry.audio_path == path.get_base_dir().path_join(title + ".mp3"),
				"The renamed chart and its MP3 load under the same title: " + path)
		check(SongLibrary.restored_chart_path(ProjectSettings.globalize_path(previous)) == ProjectSettings.globalize_path(path),
				"The chart maker can reopen the previous absolute path: " + path)
		var old_record := records.path_join(previous.sha256_text() + ".cfg")
		write(old_record, "[play]\nrecord={\"score\":12345}\n")
		check(FrontMenu.BestRecords.read_record(path, records).get("score") == 12345,
				"An existing score follows its renamed difficulty: " + path)
		write(records.path_join(path.sha256_text() + ".cfg"), "[play]\nrecord={\"score\":23456}\n")
		check(FrontMenu.BestRecords.read_record(path, records).get("score") == 23456,
				"A newer score takes precedence over the previous record: " + path)
	remove_tree(fixture.path_join("old_records"))


func tap_dial(dial: Control, local_point: Vector2) -> void:
	var point := dial.get_global_transform_with_canvas() * local_point
	for pressed in [true, false]:
		var event := InputEventScreenTouch.new()
		event.position = point
		event.pressed = pressed
		root.push_input(event, true)
		await process_frame


func press_key(code: Key) -> void:
	for pressed in [true, false]:
		var event := InputEventKey.new()
		event.keycode = code
		event.physical_keycode = code
		event.pressed = pressed
		root.push_input(event, true)
		await process_frame


func check_difficulty_fade(front: FrontMenu, song: int) -> void:
	var dial := front.dial
	var star_rect := dial._starlight.get_rect()
	dial.select_chart(song, 1)
	dial._color_change.custom_step(0.30)
	var halfway := dial._starlight.color
	check(halfway.is_equal_approx(GameGrid.TEAL.lerp(GameGrid.VIOLET, 0.5)), "The difficulty fade reaches its midpoint at 300 ms")
	check(front.library_header.color.is_equal_approx(halfway) and front.song_rule.color.is_equal_approx(halfway), "The header and title rule follow the dial through the fade")
	check(dial._starlight.get_rect() == star_rect, "Changing difficulty leaves the star's position and size fixed at mid-fade")
	for panel in dial._panels:
		var tint: Color = panel.material.get_shader_parameter("accent_color")
		check(tint.is_equal_approx(halfway), "The panel and star use the same intermediate hue")
	dial.select_chart(song, 0)
	check(dial._starlight.color.is_equal_approx(halfway), "Reversing a difficulty fade continues from the visible hue")
	dial._color_change.custom_step(0.60)
	check(dial._starlight.color.is_equal_approx(GameGrid.TEAL) and dial._starlight.get_rect() == star_rect, "The star reaches teal in 600 ms with its original bounds")
	check(front.library_header.color.is_equal_approx(GameGrid.TEAL) and front.song_rule.color.is_equal_approx(GameGrid.TEAL), "Reversing the fade returns the header and title rule to teal")


func check_shared_difficulty() -> void:
	var dial := preload("res://scripts/ui/song_dial.gd").new()
	root.add_child(dial)
	dial.size = Vector2(525, 350)
	var easy := {"difficulty": "easy", "difficulty_level": 2}
	var normal := {"difficulty": "normal", "difficulty_level": 5}
	var hard := {"difficulty": "hard", "difficulty_level": 8}
	var tracks := [
		{"charts": [easy, hard, normal]},
		{"charts": [easy, normal, {"difficulty": "hard", "error": "missing audio"}]},
		{"charts": [easy]},
		{"charts": [easy, {"difficulty": "ex-hard"}, hard]},
		{"charts": [easy, {"difficulty": "normal", "difficulty_level": 6}, hard]},
		{"charts": [{"error": "broken"}]},
		{"charts": [{}, {}]},
	]
	dial.set_titles(["Main", "Limited", "Single", "Gap", "Offscreen", "Broken", "Legacy"], tracks)
	check(not dial.diamond_rect(4).has_area(), "The offscreen song starts outside the five visible slots")
	dial.step_chart(1)
	check(dial.chart_index(0) == 2 and dial.chart_index(1) == 1 and dial.chart_index(4) == 1,
			"Normal is selected immediately across different file orders and levels, even offscreen")
	check(dial.chart_index(2) == 0 and dial.chart_index(3) == 1,
			"A missing tier falls back to the hardest playable chart, including a gap below Ex-hard")
	check(dial.chart_index(5) == -1 and dial.chart_index(6) == 0, "Unavailable and untiered songs keep their selections")
	check(dial._diamond_color(1) == GameGrid.TEAL, "A new number starts in the previous color")
	dial._diamond_change.custom_step(0.30)
	var middle := GameGrid.TEAL.lerp(GameGrid.VIOLET, 0.5)
	check(dial._diamond_color(1).is_equal_approx(middle) and dial._diamond_color(2) == GameGrid.TEAL
			and dial._diamond_color(3).is_equal_approx(GameGrid.TEAL.lerp(AppStyle.RED, 0.5)),
			"Every diamond interpolates toward its own playable tier at 300 ms")
	dial.step_chart(-1)
	check(dial.chart_index(1) == 0 and dial._diamond_color(1).is_equal_approx(middle),
			"Reversing changes the neighbor's level without jumping its color")
	dial._diamond_change.custom_step(0.60)
	check(dial._diamond_color(1) == GameGrid.TEAL, "The reversed fade completes in 600 ms")
	dial.step_chart(-1)
	dial.select_index(2)
	dial.step_chart(1)
	dial._diamond_change.custom_step(0.60)
	check(dial.chart_index(1) == 1 and dial._diamond_color(1) == GameGrid.VIOLET,
			"A broken Hard chart cannot displace the highest playable Normal")
	check(dial.chart_index(4) == 2 and dial._diamond_color(4) == GuiLayout.TWO_BEAT_LIGHT,
			"Moving to and tapping a single-chart song does not override Hard on other songs")
	dial.queue_free()


func header_top_center(front: FrontMenu) -> Vector2:
	var bounds := front.library_header.get_global_rect()
	return Vector2(bounds.get_center().x, bounds.position.y)


func check_rendered_header(front: FrontMenu) -> void:
	# Start small while the title still hides the library, then resize while visible.
	var saved_mode := root.content_scale_mode
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
	var paper := ColorRect.new()
	paper.size = Vector2(320, 56)
	front.add_child(paper)
	front.move_child(paper, front.stage.get_index())
	front.size = Vector2(320, 568)
	front.show_library(false)
	await RenderingServer.frame_post_draw
	var region := Rect2i(100, 0, 120, 52)
	var first := root.get_texture().get_image().get_region(region)
	check(first.get_pixel(60, 30).get_luminance() > 0.99, "The white cover stays white between the two lines")
	front.size = Vector2(540, 960)
	await RenderingServer.frame_post_draw
	front.size = Vector2(320, 568)
	await RenderingServer.frame_post_draw
	var resized := root.get_texture().get_image().get_region(region)
	check(first.get_data() == resized.get_data(), "First entry and resizing to the same small screen render identical lettering")
	paper.free()
	root.content_scale_mode = saved_mode


func check_cover_header(front: FrontMenu, shared_index: int, default_index: int) -> void:
	# The two covers leave different amounts of space above the fitted image.
	front.size = Vector2(360, 820)
	front.dial.select_index(default_index, false)
	check(header_top_center(front).is_equal_approx(Vector2(180, 0)), "The heading stays at the top of a tall phone above the fitted default cover")
	front.dial.select_index(shared_index, false)
	front._cover_fade.custom_step(0.11)
	var opacity := front.cover.modulate.a
	check(opacity > 0.0 and opacity < 1.0 and header_top_center(front).is_equal_approx(Vector2(180, 0)),
			"Only the artwork fades when two covers have different aspect ratios")
	front._cover_fade.custom_step(0.22)
	check(header_top_center(front).is_equal_approx(Vector2(180, 0)), "Settling on a shorter cover cannot lower the heading")
	front.dial.select_chart(shared_index, 1, false)
	check(header_top_center(front).is_equal_approx(Vector2(180, 0)), "Difficulty changes preserve the heading position")
	var brand := front.library_header.get_child(0) as Label
	var caption := front.library_header.get_child(1) as Label
	# Treat each test size as physical pixels even in the 64 x 64 headless window.
	var saved_mode := root.content_scale_mode
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
	for screen_size in [Vector2(1080, 2340), Vector2(1440, 3120), Vector2(390, 844), Vector2(320, 568), Vector2(540, 960)]:
		front.size = screen_size
		var heading := front.library_header.get_global_rect()
		var back := front.back_button.get_global_rect()
		check(header_top_center(front).is_equal_approx(Vector2(screen_size.x * 0.5, 0))
				and heading.end.x < screen_size.x and back.end.x < heading.position.x
				and absf(heading.get_center().y - back.get_center().y) < back.size.y * 0.1,
				"The logo and back arrow share the top row on %s" % screen_size)
		var brand_font := brand.get_theme_font("font", brand.theme_type_variation) as FontVariation
		var caption_font := caption.get_theme_font("font", caption.theme_type_variation) as FontVariation
		check(brand.scale.is_equal_approx(caption.scale)
				and brand.get_theme_font_size("font_size", brand.theme_type_variation) == 17
				and caption.get_theme_font_size("font_size", caption.theme_type_variation) == 9
				and brand_font.spacing_glyph == 11 and caption_font.spacing_glyph == 5,
				"RINNER and SONG SELECT scale together with their original sizes and tracking on %s" % screen_size)
	check(brand.scale.is_equal_approx(Vector2.ONE), "The default window retains the original lettering scale")
	root.content_scale_mode = saved_mode
	# A 1440x3120 Android window with canvas_items stretch has a 540x1170 viewport.
	front.size = Vector2(540, 1170)
	var pixel_scale := 1440.0 / 540.0
	front._position_library_header(150, pixel_scale)
	var header_y := header_top_center(front).y
	check(is_equal_approx((header_y + FrontMenu.HEADER_TOP_PADDING) * pixel_scale, 150.0)
			and is_equal_approx(front.back_button.get_global_rect().position.y, header_y + 6.0),
			"A 150 px camera inset moves the first line and back arrow by only the uncovered gap")
	front._position_library_header(40, pixel_scale)
	check(is_zero_approx(header_top_center(front).y), "A small camera cutout fits in the original padding")
	front.size = Vector2(820, 360)
	check(header_top_center(front).is_equal_approx(Vector2(410, 0)), "Resizing to landscape keeps the heading centered between the side margins")
	front.size = Vector2(540, 960)


func remove_tree(directory: String) -> void:
	for file in DirAccess.get_files_at(directory):
		DirAccess.remove_absolute(directory.path_join(file))
	for folder in DirAccess.get_directories_at(directory):
		remove_tree(directory.path_join(folder))
	DirAccess.remove_absolute(directory)


func _run() -> void:
	check_shared_difficulty()
	check(SongLibrary.tracks(fixture).is_empty(), "A missing Songs folder produces an empty list")
	check_renamed_charts()
	var standard_path := add_chart("Shared", "Shared.json")
	var hard_path := add_chart("Shared", "Shared(hard).json", false, 113.125, 7)
	add_chart("Other", "Other.JSON")
	add_chart("Mixed", "Mixed(hard).json", false, 95.0)
	add_chart("Mixed", "Mixed(master).json", false, 120.0)
	write(fixture.path_join("Mixed/Mixed.json"), "{ broken JSON")
	add_chart("Broken", "Broken.json", true)
	write(fixture.path_join("Bad JSON/Bad JSON.json"), "[]")
	add_chart("Nested/深い", "深い.json")
	add_chart(".hidden", "hidden.json")
	write(fixture.path_join("Audio only/music.mp3"), "not a chart")
	write(fixture.path_join("Shared/readme.txt"), "not a chart")
	var shared_cover := fixture.path_join("Shared/cover.png")
	var photo := Image.create_empty(12, 20, false, Image.FORMAT_RGB8)
	photo.fill(Color.TEAL)
	check(photo.save_png(shared_cover) == OK, "A song can have one cover file alongside its charts")
	var paths := SongLibrary.chart_paths(fixture)
	check(paths.size() == 9 and paths.has(standard_path) and paths.has(hard_path), "Discovery finds all JSON charts including uppercase extensions and nested Unicode folders")
	var songs := SongLibrary.tracks(fixture)
	check(songs.size() == 6 and find_song(songs, "Audio only").is_empty() and find_song(songs, ".hidden").is_empty(), "One entry is created per chart folder, ignoring audio-only and hidden folders")
	var shared := find_song(songs, "Shared")
	check(shared.title == "Shared" and shared.charts.size() == 2, "Two charts in one folder create one song even when the chart titles are identical")
	check(shared.cover_path == shared_cover and shared.charts[1].cover_path == shared_cover and SongLibrary.load_cover(shared.cover_path).get_size() == Vector2(12, 20), "The song and its alternate charts share the on-disk portrait cover")
	check(find_song(songs, "Other").cover_path == SongLibrary.DEFAULT_COVER and SongLibrary.load_cover(fixture.path_join("missing.png")).get_size() == Vector2(1080, 1920), "Songs without artwork use the shared portrait RINNER logo")
	check(shared.charts[0].path == standard_path and shared.charts[1].path == hard_path, "The folder-named default chart sorts before a difficulty variant")
	check(not shared.charts[0].has("difficulty_level") and shared.charts[1].get("difficulty_level") == 7, "A saved numeric level belongs to its chart and missing levels stay unset")
	check(shared.charts[0].name != shared.charts[1].name and is_equal_approx(float(shared.charts[1].bpm), 113.125), "Distinct filenames and each chart's own precise BPM are preserved")
	check(not find_song(songs, "Other").is_empty(), "Another folder remains another song even when its chart title is the same")
	check(not str(find_song(songs, "Broken").error).is_empty() and not str(find_song(songs, "Bad JSON").error).is_empty(), "Missing audio and malformed chart data become unavailable entries instead of crashing discovery")
	var mixed := find_song(songs, "Mixed")
	check(str(mixed.error).is_empty() and not str(mixed.charts[0].error).is_empty() and str(mixed.charts[1].error).is_empty(), "A valid alternate chart keeps a song selectable when its default chart is broken")
	add_chart("Added later", "Added later.json")
	check(SongLibrary.tracks(fixture).size() == songs.size() + 1, "A new song appears on the next scan without code or registry edits")
	remove_tree(fixture.path_join("Added later"))
	check(SongLibrary.tracks(fixture).size() == songs.size(), "Removing a song is reflected by the next scan")
	var fixture_levels := [4, 0, -2, 1.5, "7"]
	for i in fixture_levels.size():
		add_chart("Five", "Five(%d).json" % i, false, 112, fixture_levels[i])
	# The authored tiers deliberately differ from the alphabetical filename order.
	var authored_ids := ["ex-hard", "hard", "easy", "normal"]
	var authored_levels := [12345678, 1234, 9, 10]
	for i in authored_ids.size():
		add_chart("Authored", "Chart%d.json" % i, false, 112, authored_levels[i], authored_ids[i])
	var front := FrontMenu.new()
	front.theme = AppStyle.make_theme()
	front.songs_root = fixture
	front.records_directory = fixture.path_join("records")
	root.add_child(front)
	if DisplayServer.get_name() != "headless":
		await check_rendered_header(front)
	front.size = Vector2(540, 960)
	front.show_library(false)
	var mixed_index := -1
	var five_index := -1
	var single_index := -1
	var shared_index := -1
	var authored_index := -1
	for candidate in front.tracks.size():
		match front.tracks[candidate].directory.get_file():
			"Mixed": mixed_index = candidate
			"Five": five_index = candidate
			"Other": single_index = candidate
			"Shared": shared_index = candidate
			"Authored": authored_index = candidate
	check_cover_header(front, shared_index, single_index)
	var launched: Array[String] = []
	front.play_requested.connect(func(path: String) -> void: launched.append(path))
	var five_charts: Array = front.tracks[five_index].charts
	for entry: Dictionary in five_charts.slice(1):
		check(not entry.has("difficulty_level"), "Invalid chart level stays unset for " + str(entry.name))
	var first_path: String = five_charts[0].path
	var record := RhythmSession.new(TouchChart.read(first_path).chart)
	record.auto_play(99999.0)
	front.BestRecords.save_run(first_path, record, front.records_directory)
	front.dial.select_index(five_index, false)
	await process_frame
	check(not front.difficulty_label.visible, "A legacy chart keeps its existing metadata row")
	var bpm_origin := front.bpm_unit.global_position
	var dot_origin := front.meta_dot.global_position
	var duration_origin := front.duration_label.global_position
	check(front.bpm_value.text == "112", "The five-chart fixture displays a three-digit tempo")
	check_difficulty_fade(front, five_index)
	var badge := front.dial.diamond_rect(five_index)
	check(front.dial.get_tooltip(badge.get_center()).is_empty(), "Hovering the difficulty diamond has no popup text")
	for expected in [1, 2, 3, 4, 0]:
		await tap_dial(front.dial, badge.get_center())
		check(front.selected_chart == expected and launched.is_empty(), "Tapping the same diamond cycles to chart %d without starting play" % expected)
		check(front.dial.diamond_rect(five_index) == badge, "The difficulty target stays fixed on chart %d" % expected)
		var expected_score := str(record.score) if expected == 0 else "—"
		check(front.record_score.text.replace(",", "") == expected_score, "Chart %d shows its own best record" % expected)
	await press_key(KEY_LEFT)
	check(front.selected_chart == 4 and launched.is_empty(), "Left wraps from the first of five charts to the last")
	await press_key(KEY_RIGHT)
	check(front.selected_chart == 0 and launched.is_empty(), "Right wraps from the last of five charts to the first")
	front.dial.select_index(single_index, false)
	await tap_dial(front.dial, front.dial.diamond_rect(single_index).get_center())
	check(front.selected_track == single_index and front.selected_chart == 0 and launched.is_empty(), "A single-chart song keeps its difficulty when its diamond is tapped")
	front.dial.select_index(mixed_index, false)
	await process_frame
	check(front.bpm_value.text == "95" and front.bpm_unit.global_position == bpm_origin and front.meta_dot.global_position == dot_origin and front.duration_label.global_position == duration_origin, "A two-digit tempo keeps BPM, the separator and the duration in place")
	check(front.selected_chart == 1, "A playable alternate is selected when the first chart is broken")
	front.dial.select_index(five_index, false)
	await tap_dial(front.dial, front.dial.diamond_rect(mixed_index).get_center())
	check(front.selected_track == mixed_index and front.selected_chart == 2 and front.bpm_value.text == "120" and launched.is_empty(), "A neighboring diamond focuses its song and advances its difficulty once")
	await create_timer(0.25).timeout
	await tap_dial(front.dial, front.dial.diamond_rect(mixed_index).get_center())
	check(front.selected_chart == 1 and launched.is_empty(), "Cycling past the final playable chart skips the unavailable default")
	await tap_dial(front.dial, front.dial.bar_rect(mixed_index).get_center())
	check(launched.size() == 1 and launched[0] == str(mixed.charts[1].path), "The song bar starts the exact playable alternate when its default is unavailable")
	front.dial.select_index(authored_index, false)
	var expected_colors := [AppStyle.RED, GuiLayout.TWO_BEAT_LIGHT, GameGrid.TEAL, GameGrid.VIOLET]
	var expected_names := ["Ex-hard", "Hard", "Easy", "Normal"]
	for i in authored_ids.size():
		front.dial.select_chart(authored_index, i, false)
		var chart: Dictionary = front.tracks[authored_index].charts[i]
		check(chart.difficulty == authored_ids[i] and chart.difficulty_level == authored_levels[i], "Discovery reads the saved tier and level from each chart")
		check(front.long_level_label.visible == (i < 2), "Only levels too wide for a badge gain a separate readout")
		if i < 2:
			check(front.long_level_label.text == "Lv. %d" % authored_levels[i], "Distinct long levels remain identifiable in full")
		check(front.difficulty_label.visible and front.difficulty_label.text == expected_names[i], "Song details show the selected chart's difficulty name")
		check(front.library_header.color == expected_colors[i] and front.difficulty_label.get_theme_color("font_color") == expected_colors[i], "The selected chart's saved tier sets its hue regardless of filename order")
		check(front.dial.accessibility_name.contains("레벨 %s" % chart.difficulty_level), "The focused diamond exposes the selected chart's level")
	front.queue_free()
	await process_frame
	remove_tree(fixture)
	print("Song library: %d checks, %d failures" % [checks, failures.size()])
	quit(0 if failures.is_empty() else 1)
