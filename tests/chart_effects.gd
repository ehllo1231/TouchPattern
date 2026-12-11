extends SceneTree

var failures := 0
var checks := 0

func _initialize() -> void:
	run.call_deferred()

func check(value: bool, message: String) -> void:
	checks += 1
	if not value:
		failures += 1
		push_error(message)

func run() -> void:
	root.size = Vector2i(1100, 900)
	var maker := ChartMaker.new()
	maker.theme = AppStyle.make_theme()
	root.add_child(maker)
	maker.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	await process_frame
	check(not maker.chart.has("effects") and not maker.effects.visible, "An existing chart opens on the ordinary note tab")
	maker.tabs.current_tab = 1
	var panel := maker.effects
	await process_frame
	for beat in [12, 24]:
		var click_text := InputEventMouseButton.new()
		click_text.button_index = MOUSE_BUTTON_LEFT
		click_text.pressed = true
		click_text.position = Vector2(panel.track._x(beat + 1.5), 18)
		panel.track._gui_input(click_text)
		check(panel.track.cursor == beat, "Clicking the timestamp seeks to its labeled beat")
		click_text.position.y = 34
		panel.track._gui_input(click_text)
		check(panel.track.cursor == beat + 1.5, "The grid below the same timestamp allows fractional seeks")
	panel.seek_requested.emit(8.0)
	panel._add()
	panel.end.value = 16
	panel.rate.value = 0.5
	check(maker.chart.effects[0] == {"type":"snow", "start_beat":8.0, "end_beat":16.0, "rate":0.5} and maker.dirty, "Edit sparse snow at the cursor")
	check(panel.detail_fields.wind_y.value == 142 and panel.detail_fields.brightness_min.value == 38, "Existing snow uses its original downward speed and opacity")
	panel.detail_fields.brightness_min.value = 90
	check(panel.detail_fields.brightness_max.value == 90 and is_equal_approx(panel.samples.brightness_max.get_shader_parameter("brightness"), 0.9), "Crossing the brightness endpoints updates both the field and its swatch")
	panel.detail_fields.size_max.value = 1.4
	check(is_equal_approx(panel.samples.size_min.get_shader_parameter("radius"), 1.2) and is_equal_approx(panel.samples.size_max.get_shader_parameter("radius"), 1.4), "Both size swatches follow their own radius")
	panel.detail_fields.size_max.value = 0.5
	check(panel.detail_fields.size_min.value == 0.5, "Size endpoints may coincide without reversing the range")
	panel.detail_fields.size_max.value = 6
	panel.detail_fields.wind_x.value = -120
	panel.detail_fields.wind_y.value = -80
	panel.rate.value = 150
	panel.track.edge_moved.emit(0, "start_beat", 6.0)
	check(maker.chart.effects[0].start_beat == 6 and maker.chart.effects[0].rate == 150, "Dragging the edge and entering heavy snow updates the chart")
	panel.restore.pressed.emit()
	check(panel.rate.value == 7.5, "Restore the mockup density")
	var transport := maker.preview_transport_button
	panel.set_cursor(9.5)
	await process_frame
	var button_position := transport.global_position
	panel.set_cursor(100.0)
	await process_frame
	check(transport.global_position == button_position, "Wider beat numbers leave the transport at the same pointer position")
	panel.track.seek_requested.emit(8.0)
	transport.pressed.emit()
	check(is_equal_approx(maker.clock._origin_seconds, TouchChart.beat_to_seconds(maker.chart, 8)) and maker._preview_continuous, "The effects transport starts continuous playback from its cursor")
	var session := maker._preview_session
	panel.rate.value = 100
	check(maker.clock.running and maker.playtest.snow.sections[0].rate == 100.0, "Density changes reach the playing game without restarting")
	maker.tabs.current_tab = 0
	maker.tabs.current_tab = 1
	check(maker.clock.running and session == maker._preview_session, "Tab changes preserve playback")
	transport.pressed.emit()
	maker.tabs.current_tab = 0
	maker.tabs.current_tab = 1
	check(not maker.clock.running and maker.playtest.session == session, "Switching tabs while paused keeps the same playtest session")
	panel.track.seek_requested.emit(12.0)
	check(not maker.clock.running and panel.track.cursor == 12.0, "Scrubbing while paused previews the requested beat")
	transport.pressed.emit()
	check(maker.clock.running and is_equal_approx(maker.clock._origin_seconds, TouchChart.beat_to_seconds(maker.chart, 12)), "The same transport plays from the new cursor after a paused seek")
	transport.pressed.emit()
	var song_end := maxf(TouchChart.end_beat(maker.chart), panel.audio_end)
	panel.track.seek_requested.emit(song_end - 0.1)
	transport.pressed.emit()
	await create_timer(0.5).timeout
	check(not maker.clock.running and is_equal_approx(panel.track.cursor, song_end), "The effects cursor holds the song end on natural completion")
	transport.pressed.emit()
	check(maker.clock.running and is_zero_approx(maker.clock._origin_seconds), "Pressing play at the song end replays from the beginning")
	transport.pressed.emit()
	var path := "user://snow-test-%d.json" % OS.get_process_id()
	maker._save_to(path)
	var saved := TouchChart.read(path)
	check(saved.error == "" and saved.chart.effects == maker.chart.effects, "Snow survives chart serialization")
	var player := PlayerView.new()
	player.initial_path = path
	root.add_child(player)
	player._start()
	player._advance_gameplay(TouchChart.beat_to_seconds(player.chart, 12))
	check(player.snow.sections.size() == 1 and player.snow.sections[0].layer.visible, "A normal player renders snow from the saved chart")
	var material: ShaderMaterial = player.snow.sections[0].layer.material
	check(material.get_shader_parameter("wind") == Vector2(-120, -80) and material.get_shader_parameter("radii") == Vector2(0.5, 6), "The saved chart supplies custom wind and both radii to the game")
	player._pause()
	check(player.state == "paused" and player.snow.sections[0].layer.visible, "Pause holds the current snow scene")
	player.queue_free()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	panel._remove()
	check(not maker.chart.has("effects") and maker.playtest.snow.sections.is_empty(), "Deleting the last region clears the frozen preview")
	for invalid in [null, [{}], [{"type":"snow","start_beat":3,"end_beat":2,"rate":1}], [{"type":"snow","start_beat":0,"end_beat":2,"rate":0}]]:
		check(not TouchChart.validate_effects(invalid).is_empty(), "Reject malformed effect")
	var malformed := {"type":"snow", "rate":1.0, "start_beat":0, "end_beat":1}
	for change in [{"wind_y":"slow"}, {"size_min":6}, {"brightness_max":-1}, {"wind_x":INF}]:
		check(not TouchChart.validate_effects([malformed.merged(change)]).is_empty(), "Invalid snow settings are rejected")
	check(TouchChart.validate_effects([malformed.merged({"size_min":0.1, "size_max":0.1})]).is_empty(), "The smallest supported radius round-trips")
	maker.queue_free()
	await process_frame

	var viewport := SubViewport.new()
	viewport.size = Vector2i(540, 960)
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(viewport)
	var snow := preload("res://scripts/ui/chart_snow.gd").new()
	viewport.add_child(snow)
	var chart := {"bpm":120, "offset_seconds":0.25, "bpm_changes":[{"beat":4,"bpm":60}],
		"effects":[{"type":"snow","start_beat":2,"end_beat":8,"rate":100}]}
	snow.configure(chart)
	var section: Dictionary = snow.sections[0]
	check(section.start == 1.25 and section.end == 6.25, "Tempo map and offset set start and end in song seconds")
	snow.show_at(5.25)
	check(section.layer.material.get_shader_parameter("last_slot") == 400, "Four elapsed seconds produce 400 emission slots across a tempo change")
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		var active := viewport.get_texture().get_image()
		snow.show_at(7.25)
		await RenderingServer.frame_post_draw
		var tail := viewport.get_texture().get_image()
		snow.show_at(16)
		await RenderingServer.frame_post_draw
		var empty := viewport.get_texture().get_image()
		check(active.get_data() != empty.get_data() and tail.get_data() != empty.get_data(), "Snow renders during emission and while the last flakes fall")
		check(tail.get_region(Rect2i(0,0,540,80)).get_data() == empty.get_region(Rect2i(0,0,540,80)).get_data(), "No new flakes enter after the end beat")
		snow.show_at(5.25)
		await RenderingServer.frame_post_draw
		check(active.get_data() == viewport.get_texture().get_image().get_data(), "Seeking reconstructs the same visible flakes")
		var effect: Dictionary = chart.effects[0]
		effect.merge({"wind_y":-142, "size_min":8, "size_max":8, "brightness_min":100, "brightness_max":100}, true)
		snow.configure(chart)
		snow.show_at(2.25)
		await RenderingServer.frame_post_draw
		var upward := viewport.get_texture().get_image()
		var brightest := 0.0
		for y in range(800, 960, 2):
			for x in range(0, 90, 2):
				brightest = maxf(brightest, upward.get_pixel(x, y).get_luminance())
		check(brightest > 0.85, "At 100% the snow can reach a bright cool white on screen")
		var bottom := Rect2i(0, 760, 540, 200)
		var top := Rect2i(0, 0, 540, 200)
		check(upward.get_region(bottom).get_data() != empty.get_region(bottom).get_data() and upward.get_region(top).get_data() == empty.get_region(top).get_data(), "Upward wind emits at the bottom edge")
		effect.wind_y = 0
		effect.wind_x = -200
		snow.configure(chart)
		snow.show_at(2.25)
		await RenderingServer.frame_post_draw
		var sideways := viewport.get_texture().get_image()
		var right := Rect2i(300, 0, 240, 960)
		var left := Rect2i(0, 0, 200, 960)
		check(sideways.get_region(right).get_data() != empty.get_region(right).get_data() and sideways.get_region(left).get_data() == empty.get_region(left).get_data(), "Leftward wind emits from the right edge")
		effect.brightness_min = 0
		effect.brightness_max = 0
		snow.configure(chart)
		snow.show_at(2.25)
		await RenderingServer.frame_post_draw
		check(viewport.get_texture().get_image().get_data() == empty.get_data(), "Zero brightness makes every flake transparent")
		var swatch := ColorRect.new()
		swatch.size = Vector2(36, 36)
		var sample := ShaderMaterial.new()
		sample.shader = preload("res://scripts/ui/snow_swatch.gdshader")
		swatch.material = sample
		viewport.add_child(swatch)
		var readings: Array[float] = []
		for step in range(11):
			sample.set_shader_parameter("brightness", step / 10.0)
			await RenderingServer.frame_post_draw
			readings.append(viewport.get_texture().get_image().get_pixel(18, 18).get_luminance())
		for step in range(1, 10):
			check(absf(readings[step] - lerpf(readings.front(), readings.back(), step / 10.0)) < 0.01, "Rendered snow brightness is linear at %d%%" % (step * 10))
	viewport.queue_free()
	await process_frame
	print("Chart effects: %d checks, %d failures" % [checks, failures])
	quit(1 if failures else 0)
