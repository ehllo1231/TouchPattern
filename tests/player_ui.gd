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


func send_touch(control: Control, point: Vector2, index: int, pressed: bool) -> void:
	var event := InputEventScreenTouch.new()
	event.index = index
	event.pressed = pressed
	event.position = control.get_global_transform_with_canvas() * point
	Input.parse_input_event(event)
	await process_frame


func touch_at(control: Control, point: Vector2, index: int = 0) -> void:
	await send_touch(control, point, index, true)
	await send_touch(control, point, index, false)


func result_touch(button: Button, index: int, down: bool) -> void:
	var touch := InputEventScreenTouch.new()
	touch.position = button.get_global_rect().get_center()
	touch.index = index
	touch.pressed = down
	# Dispatch the native event without also synthesizing a mouse click.
	root.push_input(touch, true)
	await process_frame


func check_result_touch_recovery() -> void:
	var results := preload("res://scripts/ui/result_screen.gd").new()
	root.add_child(results)
	results.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var session := RhythmSession.new(TouchChart.read(TouchChart.SAMPLE).chart)
	results.present("Touch test", 2, "", session, GuiLayout.new())
	var actions: Array[String] = []
	results.restart_requested.connect(func(): actions.append("Restart"))
	results.select_requested.connect(func(): actions.append("Select"))
	for first: Button in [results.select_button, results.restart_button]:
		var other: Button = results.restart_button if first == results.select_button else results.select_button
		for first_to_lift: int in [0, 1]:
			await result_touch(first, 0, true)
			await result_touch(other, 1, true)
			await result_touch(first if first_to_lift == 0 else other, first_to_lift, false)
			await result_touch(other if first_to_lift == 0 else first, 1 - first_to_lift, false)
			check(actions.is_empty(), "Overlapping result contacts commit neither action, first release %d" % first_to_lift)
			await result_touch(first, 0, true)
			await result_touch(first, 0, false)
			check(actions == [first.accessibility_name],
					"The first fresh tap on %s works when its previous touch lifted %s" % [
						first.accessibility_name, "first" if first_to_lift == 0 else "last"])
			actions.clear()
	results.queue_free()
	await process_frame


func check_achievements() -> void:
	var results := preload("res://scripts/ui/result_screen.gd").new()
	root.add_child(results)
	results.size = Vector2(540, 960)
	var chart: Dictionary = TouchChart.read(TouchChart.SAMPLE).chart
	var session := RhythmSession.new(chart)
	var layout := GuiLayout.new()
	check(session.achievement() == RhythmSession.Achievement.NONE, "An untouched chart has no achievement at 100% accuracy")
	var first: Dictionary = session.notes[0]
	session.hit(first.cell, first.time + 0.12)
	check(session.achievement() == RhythmSession.Achievement.NONE, "A partial streak is not a full combo")
	session.auto_play(INF)
	results.present("First Echo", 1, "", session, layout)
	check(session.counts.OK == 1 and results.achievement_label.text == "FULL COMBO"
			and results.achievement_label.is_visible_in_tree(), "Even an OK retains the cyan full combo")
	var bounds := results.part_rect(&"achievement")
	check(bounds.position.y >= results.part_rect(&"rank").end.y and bounds.end.y <= results.part_rect(&"score_heading").position.y,
			"The achievement sits between the rank and score")
	var full_color := results.achievement_label.label_settings.font_color
	session = RhythmSession.new(chart)
	session.auto_play(INF)
	results.present("First Echo", 1, "", session, layout)
	var perfect_color := results.achievement_label.label_settings.font_color
	check(results.achievement_label.text == "ALL PERFECT" and full_color.b > full_color.r and perfect_color.r > perfect_color.b,
			"All perfect replaces full combo with a single gold label")
	# A wrong tap during the final response counts even if every scored note was perfect.
	session.hit(first.cell, session.notes.back().time)
	results.present("First Echo", 1, "", session, layout)
	check(session.counts.MISS == 1 and session.counts.PERFECT == session.notes.size()
			and not results.achievement_label.is_visible_in_tree() and not results.part_rect(&"achievement").has_area(),
			"A stray miss clears the previous achievement and its editor bounds")
	results.queue_free()
	await process_frame


func check_result_parts() -> void:
	var results := preload("res://scripts/ui/result_screen.gd").new()
	root.add_child(results)
	results.size = Vector2(540, 960)
	var layout := GuiLayout.new()
	results.present("Edited result", 2, "", RhythmSession.new(TouchChart.read(TouchChart.SAMPLE).chart), layout)
	var original := {}
	for part in results.PART_NAMES:
		original[part] = results.part_rect(part)
	layout.result_sizes = {&"restart_icon": 46.0, &"select_icon": 22.0, &"stats_rule": 64.0, &"judgments_rule": 320.0}
	layout.result_offsets = {&"restart_icon": Vector2(206, -90), &"select_icon": Vector2(-206, -90),
			&"stats_rule": Vector2(6, -8), &"judgments_rule": Vector2(24, 6)}
	results.apply_gui_layout(layout)
	for part: StringName in [&"stats_rule", &"judgments_rule"]:
		var rect := results.part_rect(part)
		var length := rect.size.y if part == &"stats_rule" else rect.size.x
		check(is_equal_approx(length, layout.result_sizes[part])
				and rect.get_center().is_equal_approx(original[part].get_center() + layout.result_offsets[part]),
				"Divider length and offset use its visible axis: " + str(part))
	var actions: Array[String] = []
	results.restart_requested.connect(func(): actions.append("Restart"))
	results.select_requested.connect(func(): actions.append("Select"))
	for part: StringName in [&"restart_icon", &"select_icon", &"restart_text", &"select_text"]:
		var rect := results.part_rect(part)
		if part.ends_with("_icon"):
			await touch_at(results, original[part].get_center())
			check(actions.is_empty() and absf(rect.size.x - layout.result_sizes[part]) < 1.0,
					"Resized icon leaves no stale hit target: " + str(part))
		else:
			check(rect == original[part], "Editing an icon leaves its caption in place: " + str(part))
		await touch_at(results, rect.get_center())
		for down in [true, false]:
			var click := InputEventMouseButton.new()
			click.position = rect.get_center()
			click.button_index = MOUSE_BUTTON_LEFT
			click.pressed = down
			root.push_input(click, true)
			await process_frame
		var action := "Restart" if part.begins_with("restart") else "Select"
		check(actions == [action, action], "Touch and mouse follow the edited result part: " + str(part))
		actions.clear()
	layout.result_sizes[&"judgments_rule"] = 900
	results.apply_gui_layout(layout)
	check(results.part_rect(&"judgments_rule").size.x == 540.0, "A long horizontal divider stays within the board")
	layout.result_offsets = {&"restart_icon": Vector2(111, 53), &"restart_text": Vector2(111, 53),
			&"select_icon": Vector2(-123, -47), &"select_text": Vector2(-123, -47)}
	results.apply_gui_layout(layout)
	results.restart_button.grab_focus()
	await key(KEY_UP)
	check(results.select_button.has_focus(), "Up reaches Select above Restart after a group move")
	await key(KEY_DOWN)
	check(results.restart_button.has_focus(), "Down reaches Restart below Select")
	layout.result_offsets[&"select_text"] = Vector2(200, 200)
	results.apply_gui_layout(layout)
	check(results.part_rect(&"select_text").end.y <= results.PORTRAIT.y - 12.0,
			"Result captions keep space for the focus underline at the lower edge")
	results.apply_gui_layout(GuiLayout.new())
	for part in layout.result_sizes:
		check(results.part_rect(part) == original[part], "Reset restores the stock bounds of " + str(part))
	results.queue_free()
	await process_frame


func key(code: Key) -> void:
	for down in [true, false]:
		var event := InputEventKey.new()
		event.keycode = code
		event.physical_keycode = code
		event.pressed = down
		root.push_input(event, true)
		await process_frame


func check_repositioned_pause_focus(player: PlayerView) -> void:
	var sheet := player.pause_sheet
	var original := player.gui_layout
	var edited := original.duplicate() as GuiLayout
	var left := sheet.part_rect(&"restart_icon").get_center()
	var right := sheet.part_rect(&"select_icon").get_center()
	# A real edited layout left a three-pixel height difference between the swapped icons.
	edited.set_pause_offset(&"restart_icon", Vector2(177, -32))
	edited.set_pause_offset(&"select_icon", Vector2(-184, -35))
	player.apply_gui_layout(edited)
	sheet.resume_button.grab_focus(true)
	await key(KEY_RIGHT)
	check(sheet.restart_button.has_focus(), "Right from Resume finds the Restart icon moved to the right")
	await key(KEY_LEFT)
	check(sheet.select_button.has_focus(), "Left finds the Select icon moved to the left")
	await key(KEY_RIGHT)
	check(sheet.restart_button.has_focus(), "Right moves back toward the visible Restart icon")
	sheet.resume_button.grab_focus(true)
	await key(KEY_DOWN)
	check(sheet.restart_button.has_focus() or sheet.select_button.has_focus(), "Down from Resume stops on the nearby edited row before settings")
	await key(KEY_DOWN)
	check(sheet.settings_button.has_focus(), "A second Down reaches the gear after the edited row")
	await key(KEY_UP)
	check(sheet.restart_button.has_focus() or sheet.select_button.has_focus(), "Up from the gear stops on the nearby edited row before Resume")
	await key(KEY_UP)
	check(sheet.resume_button.has_focus(), "A second Up reaches Resume after the edited row")
	edited.set_pause_offset(&"restart_icon", Vector2(0, -90))
	edited.set_pause_offset(&"select_icon", left - right + Vector2(0, 60))
	player.apply_gui_layout(edited)
	sheet.restart_button.grab_focus(true)
	await key(KEY_DOWN)
	check(sheet.select_button.has_focus(), "Down follows a vertical pair of edited icons")
	await key(KEY_UP)
	check(sheet.restart_button.has_focus(), "Up retraces the vertical arrangement")
	var gear := sheet.settings_button.position + sheet.settings_button.icon_center_in_target()
	edited.set_pause_offset(&"restart_icon", gear - left)
	edited.set_pause_offset(&"select_icon", gear - right)
	player.apply_gui_layout(edited)
	sheet.resume_button.grab_focus(true)
	for button in [sheet.restart_button, sheet.select_button, sheet.settings_button, sheet.resume_button]:
		await key(KEY_TAB)
		check(button.has_focus(), "Tab reaches %s despite coincident icon centers" % button.accessibility_name)
	await touch_at(sheet, gear)
	check(sheet.settings_view.is_visible_in_tree(), "The central gear hit opens settings even when edited icons overlap it")
	await key(KEY_ESCAPE)
	sheet.present("Preview", false)
	sheet.resume_button.grab_focus(true)
	await key(KEY_TAB)
	await key(KEY_TAB)
	check(sheet.settings_button.has_focus(), "A hidden Select is skipped in an edited layout")
	player.apply_gui_layout(original)
	sheet.present(TouchChart.playback_title(player.session.chart), true)
	sheet.resume_button.grab_focus(true)
	await key(KEY_LEFT)
	check(sheet.restart_button.has_focus(), "Reset restores the original left neighbor")
	sheet.resume_button.grab_focus(true)


func escape_while_holding(button: Button) -> void:
	var point := button.get_global_transform_with_canvas() * (button.size * 0.5)
	var mouse := InputEventMouseButton.new()
	mouse.position = point
	mouse.global_position = point
	mouse.button_index = MOUSE_BUTTON_LEFT
	mouse.pressed = true
	root.push_input(mouse, true)
	await process_frame
	check(button.get_draw_mode() in [BaseButton.DRAW_PRESSED, BaseButton.DRAW_HOVER_PRESSED],
			"Mouse down reaches %s before Escape" % (button.accessibility_name if button.text.is_empty() else button.text))
	var escape := InputEventKey.new()
	escape.keycode = KEY_ESCAPE
	escape.pressed = true
	root.push_input(escape, true)
	escape.pressed = false
	root.push_input(escape, true)
	await process_frame
	mouse.pressed = false
	root.push_input(mouse, true)
	await process_frame


func check_overlapping_pause_touches(player: PlayerView) -> void:
	var targets := [player.pause_sheet.restart_button, player.pause_sheet.settings_button]
	var session := player.session
	var time := player.clock.seconds()
	for first_up: int in [1, 0]:
		for index in targets.size():
			var button: Button = targets[index]
			await send_touch(button, button.size * 0.5, index, true)
		for index: int in [first_up, 1 - first_up]:
			var button: Button = targets[index]
			await send_touch(button, button.size * 0.5, index, false)
			check(player.state == "paused" and player.pause_sheet.actions.is_visible_in_tree()
					and player.session == session and player.clock.seconds() == time,
					"Overlapping Restart and settings touches keep the same paused session when finger %d lifts (first release %d)" % [index, first_up])
	var restart := player.pause_sheet.restart_button
	var outside := Vector2(-18, restart.size.y * 0.5)
	await send_touch(restart, restart.size * 0.5, 0, true)
	var drag := InputEventScreenDrag.new()
	drag.position = restart.get_global_transform_with_canvas() * outside
	drag.relative = restart.get_global_transform_with_canvas().basis_xform(outside - restart.size * 0.5)
	Input.parse_input_event(drag)
	await process_frame
	await send_touch(restart, outside, 0, false)
	check(player.state == "paused" and player.session == session, "Sliding a single finger off Restart cancels the action")


func check_direct_launch() -> void:
	var app: Control = load("res://scenes/app.tscn").instantiate()
	app.skip_frontend = true
	root.add_child(app)
	app.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	await process_frame
	var player := app.current_view as PlayerView
	var args := OS.get_cmdline_user_args()
	var chart_option := args.find("--chart")
	var expected := TouchChart.SAMPLE
	if chart_option >= 0 and chart_option + 1 < args.size():
		expected = args[chart_option + 1]
	check(player != null and player.chart_path == expected, "Direct launch opens the requested chart")
	if player != null:
		player._start()
		player.session.auto_play(INF)
		# Use a unique key so a regression cannot overwrite a player's record.
		var record_key := "user://tests/direct-pause-%d.json" % OS.get_process_id()
		player.chart_path = record_key
		player._finish()
		var records := preload("res://scripts/core/best_records.gd")
		check(records.read_record(record_key).is_empty(), "Finishing a directly launched chart leaves the best records untouched")
		var record_file := records.DIRECTORY.path_join(record_key.sha256_text() + ".cfg")
		if FileAccess.file_exists(record_file):
			DirAccess.remove_absolute(record_file)
		player.chart_path = expected
		player._start()
		player.title_label.text = "Previous session"
		await touch_at(player.hud.pause_button, player.hud.pause_button.size * 0.5)
		check(player.pause_sheet.title_label.text == TouchChart.playback_title(player.session.chart),
				"The first pause displays the active session title independently of the summary")
		var select := player.pause_sheet.select_button
		check(select.is_visible_in_tree(), "Direct chart launches also offer Select")
		await touch_at(select, select.size * 0.5)
		await process_frame
		var library := app.current_view as FrontMenu
		check(library != null and library.screen == "songs", "Select returns from a directly launched chart to the library")
	app.queue_free()
	await process_frame


func check_smooth_progress() -> void:
	var hud := GameHUD.new()
	hud.size = Vector2(540, 160)
	root.add_child(hud)
	var tip := Vector2i(hud.progress.get_global_rect().get_center())
	var previous := 0.0
	# Sample inside one pixel, 0.22 to 0.35 px past halfway on a four-minute song.
	for frame in range(8, 14):
		var ratio := 0.5 + frame / (240.0 * 60.0)
		hud.progress.ratio = ratio
		check(is_equal_approx(hud.progress.ratio, ratio), "Progress preserves fractional song time")
		if DisplayServer.get_name() != "headless":
			await RenderingServer.frame_post_draw
			var light := root.get_texture().get_image().get_pixelv(tip).get_luminance()
			check(light > previous, "The fill brightens the next pixel on each frame")
			previous = light
	hud.queue_free()
	await process_frame


func check_stage_decoration() -> void:
	if DisplayServer.get_name() == "headless":
		return
	var viewport := SubViewport.new()
	viewport.size = Vector2i(540, 960)
	viewport.transparent_bg = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(viewport)
	var decor := StageDecor.new()
	viewport.add_child(decor)
	var layout := GuiLayout.new()
	decor.configure(layout, Vector2(497, 582))
	await RenderingServer.frame_post_draw
	var image := viewport.get_texture().get_image()
	check(image.get_region(Rect2i(0, 150, 540, 80)).is_invisible()
			and image.get_region(Rect2i(0, 576, 540, 80)).is_invisible(), "Default arcs leave the top and bottom fully transparent")
	check(not image.get_region(Rect2i(25, 330, 30, 40)).is_invisible()
			and not image.get_region(Rect2i(485, 330, 30, 40)).is_invisible(), "Both side arcs are visible beyond their markers")
	layout.orbit_range_percent = 0
	decor.configure(layout, Vector2(497, 582))
	# A non-integral scale exposes bright overlaps between short line segments.
	decor.scale = Vector2.ONE * (390.0 / 540.0)
	await RenderingServer.frame_post_draw
	image = viewport.get_texture().get_image()
	check(image.get_region(Rect2i(0, 110, 390, 170)).is_invisible()
			and image.get_pixel(23, 291).a > 0.5 and image.get_pixel(366, 291).a > 0.5, "Zero range keeps the two side diamonds alone")
	for left in [true, false]:
		var previous := 0.0
		var smooth := true
		for offset in range(135, 36, -1):
			var x := 194 - offset if left else 195 + offset
			var coverage := 0.0
			for y in range(654, 658):
				coverage += image.get_pixel(x, y).a
			if coverage < previous - 0.01:
				smooth = false
			previous = coverage
		check(smooth and previous > 0.5, "Each lower line fades continuously at phone width")
	viewport.queue_free()
	await process_frame


func _run() -> void:
	check(TouchChart.playback_title({"title": "Evening Light", "audio": "music/take01.mp3"}) == "Evening Light",
			"An authored title takes precedence over the audio filename")
	check(TouchChart.playback_title({"title": TouchChart.DEFAULT_TITLE, "audio": "music/Evening Light.mp3"}) == "Evening Light",
			"A chart editor placeholder resolves to the audio title during playback")
	root.size = Vector2i(540, 960)
	await check_smooth_progress()
	await check_stage_decoration()
	var player := PlayerView.new()
	player.show_song_select = true
	# Exercise the default geometry independently of the locally saved GUI layout.
	player.gui_layout_path = "user://tests/default-layout-%d.tres" % OS.get_process_id()
	player.theme = AppStyle.make_theme()
	root.add_child(player)
	player.size = Vector2(540, 960)
	await process_frame
	check(player.menu.visible and not player.input_pad.interactive, "Ready menu blocks gameplay input")
	check(player.demo_pad.size == player.input_pad.size and player.demo_pad.cell_rect(0).size == player.input_pad.cell_rect(0).size, "Both grids share exactly the same geometry")
	check(player.progress.size.y <= 6.0, "Progress remains a thin track after layout")
	check(not player.demo_pad.show_keys and not player.input_pad.show_keys, "Gameplay grids have no permanent key or number labels")
	var card := player.menu_surface.find_children("*", "PanelContainer", true, false)[0] as Control
	for dimensions in [Vector2(320, 568), Vector2(360, 800), Vector2(390, 844), Vector2(540, 960), Vector2(768, 1024), Vector2(1100, 900), Vector2(960, 540)]:
		player.size = dimensions
		player._show_settings()
		await process_frame
		await process_frame
		var bounds := Rect2(Vector2.ZERO, dimensions).grow(0.1)
		var menu_bounds := player.menu_scroller.get_global_rect()
		var card_bounds := card.get_global_rect()
		check(bounds.encloses(player.stage.get_global_rect()) and bounds.encloses(menu_bounds) and player.menu_scroller.clip_contents, "Stage and scrollable menu stay within %dx%d" % [dimensions.x, dimensions.y])
		check(card_bounds.position.x >= menu_bounds.position.x and card_bounds.end.x <= menu_bounds.end.x and menu_bounds.encloses(player.start_button.get_global_rect()), "Expanded settings fit horizontally and keep Start visible at %dx%d" % [dimensions.x, dimensions.y])
		check(player.input_pad.cell_rect(0).size.x * player.stage.scale.x >= 44.0, "Touch targets stay at least 44 pixels at %dx%d" % [dimensions.x, dimensions.y])
		check(player.start_button.size.y * player.menu_surface.scale.y >= 42.0 and player.hud.pause_button.size.y * player.stage.scale.y >= 42.0, "Menu and pause targets stay touchable at %dx%d" % [dimensions.x, dimensions.y])
		player.settings_panel.hide()
	player.size = Vector2(540, 960)
	await process_frame
	# Use actual touch dispatch, including Godot's emulated mouse for buttons.
	await touch_at(player.start_button, player.start_button.size * 0.5)
	check(player.state == "playing" and not player.menu.visible, "Touch starts gameplay from the menu")
	if player.state != "playing":
		player._start()
	player.set_process(false)
	player.clock.pause()
	player.offset_ms = 0.0
	var first := float(player.session.notes[0].time)
	player.clock._paused_seconds = first - RhythmSession.WINDOW
	player._set_phase("demo")
	player._press(0)
	check(player.session.counts.OK == 1, "The UI preserves the early hit window before the response boundary")
	player._start()
	player.clock.pause()
	player.clock._paused_seconds = float(player.session.notes[0].time)
	player._set_phase("response")
	await touch_at(player.input_pad, player.input_pad.cell_rect(0).get_center())
	check(player.session.counts.PERFECT == 1 and player.session.counts.MISS == 0 and player.session.score == 1000, "A raw touch plus its emulated mouse judges exactly once")
	check(player.input_pad.feedback.kinds[0] == "PERFECT", "A judgment appears inside its originating tile")
	player.transition_warning.show_at(0.6, 1.5, GameGrid.VIOLET)
	await touch_at(player.hud.pause_button, player.hud.pause_button.size * 0.5)
	check(player.hud.is_visible_in_tree() and player.transition_warning.is_visible_in_tree()
			and player.input_pad.feedback.kinds[0] == "PERFECT", "Pausing preserves the gameplay HUD, warning and judgment behind the sheet")
	var paused_score := player.session.score
	var paused_time := player.clock.seconds()
	await touch_at(player.input_pad, player.input_pad.cell_rect(3).end - Vector2(8, 8), 1)
	player._press(1)
	check(player.menu.visible and not player.input_pad.interactive and player.session.score == paused_score and player.clock.seconds() == paused_time, "Pause blocks touches and keys without moving the song clock")
	var sheet := player.pause_sheet
	await check_repositioned_pause_focus(player)
	await check_overlapping_pause_touches(player)
	var paused_session := player.session
	for action: Button in [sheet.resume_button, sheet.restart_button, sheet.select_button, sheet.settings_button]:
		await escape_while_holding(action)
		check(player.state == "playing" and not player.menu.visible and player.session == paused_session and player.clock.seconds() >= paused_time,
				"Escape resumes the same song while %s is held" % action.accessibility_name)
		player._pause()
	await touch_at(sheet.settings_button, sheet.settings_button.size * 0.5)
	check(sheet.settings_view.is_visible_in_tree() and player.state == "paused", "A fresh single touch opens settings after both fingers have lifted")
	await escape_while_holding(sheet.back_button)
	check(sheet.actions.is_visible_in_tree() and player.state == "paused", "Escape returns to the paused actions while settings Back is held")
	await touch_at(sheet.resume_button, sheet.resume_button.size * 0.5)
	check(not player.menu.visible and player.input_pad.interactive and player.clock.running, "Resume restores touch input and the song clock together")
	player.clock.pause()
	player._set_phase("demo")
	player.demo_pad._process(0.16)
	player.input_pad._process(0.16)
	check(player.demo_pad._activation == 1.0 and player.input_pad._activation == 0.0, "Demo activates only the purple grid")
	player._set_phase("response")
	player.demo_pad._process(0.16)
	player.input_pad._process(0.16)
	check(player.demo_pad._activation == 0.0 and player.input_pad._activation == 1.0, "Response activates only the teal grid")
	player.input_pad.clear()
	for cell in range(4):
		player._judged(["PERFECT", "GOOD", "OK", "MISS"][cell], cell, 0.0)
	check(player.input_pad.feedback.kinds == ["PERFECT", "GOOD", "OK", "MISS"] and player.input_pad._glow[0] > player.input_pad._glow[1] and player.input_pad._glow[1] > player.input_pad._glow[2], "Simultaneous judgments have independent cells, colors, and intensities")
	player._judged("MISS", 0, 0.0)
	check(player.input_pad.feedback.kinds[0] == "MISS" and player.input_pad.feedback.ages[0] == 0.0, "A new judgment replaces an old effect on the same cell")
	player.input_pad.feedback._process(0.5)
	check(player.input_pad.feedback.kinds == ["", "", "", ""], "Judgments clear in under half a second")
	await touch_at(player.hud.pause_button, player.hud.pause_button.size * 0.5)
	await touch_at(sheet.restart_button, sheet.restart_button.size * 0.5)
	check(player.state == "playing" and player.clock.running and player.session.score == 0 and not player.menu.visible, "Restart on the pause sheet starts a fresh playthrough")
	player._finish()
	var results := player.result_screen
	check(results.is_visible_in_tree() and not player.menu.visible and not player.stage.visible and player.progress.value == 100.0 and results.count_labels.MISS.text == "0", "The full-screen result replaces the stage and shows the session's MISS count")
	check(not results.restart_button.has_focus(true), "Arriving from a touch leaves the result buttons visually idle")
	await key(KEY_RIGHT)
	check(results.select_button.has_focus(), "The result's second action can be selected with the arrow keys")
	await send_touch(results.restart_button, results.restart_button.size * 0.5, 0, true)
	await send_touch(results.select_button, results.select_button.size * 0.5, 1, true)
	await send_touch(results.restart_button, results.restart_button.size * 0.5, 0, false)
	await send_touch(results.select_button, results.select_button.size * 0.5, 1, false)
	check(player.state == "finished" and results.is_visible_in_tree(), "Overlapping Restart and Select touches leave the result open")
	await touch_at(results.restart_button, results.restart_button.size * 0.5)
	check(player.state == "playing" and player.session.score == 0 and player.stage.visible and not results.visible and player.input_pad.feedback.kinds == ["", "", "", ""], "Tapping Restart on the result restores the stage and clears the run")
	await key(KEY_U)
	player._finish()
	check(results.restart_button.has_focus() and not results.restart_button.has_focus(true), "Keyboard play enters results with no visible Restart marks")
	await key(KEY_RIGHT)
	check(results.select_button.has_focus(true), "Navigating after entry reveals the chosen result action")
	await key(KEY_LEFT)
	check(results.restart_button.has_focus(true), "Returning to Restart by hand reveals its focus")
	await key(KEY_ENTER)
	check(player.state == "playing" and not results.visible, "The keyboard still restarts the song")
	player._finish()
	check(not results.restart_button.has_focus(true), "Reentering results clears the previous visible selection")
	await key(KEY_ENTER)
	check(player.state == "playing", "Enter works directly on the visually idle entry screen")
	player.queue_free()
	await process_frame
	await check_result_touch_recovery()
	await check_achievements()
	await check_result_parts()
	await check_direct_launch()
	await create_timer(0.15).timeout
	print("Player UI: %d checks, %d failures" % [checks, failures.size()])
	quit(0 if failures.is_empty() else 1)
