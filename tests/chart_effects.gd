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
	panel.seek_requested.emit(8.0)
	panel._add()
	panel.end.value = 16
	panel.rate.value = 0.5
	check(maker.chart.effects[0] == {"type":"snow", "start_beat":8.0, "end_beat":16.0, "rate":0.5} and maker.dirty, "Edit sparse snow at the cursor")
	panel.rate.value = 150
	panel.track.edge_moved.emit(0, "start_beat", 6.0)
	check(maker.chart.effects[0].start_beat == 6 and maker.chart.effects[0].rate == 150, "Dragging the edge and entering heavy snow updates the chart")
	panel.restore.pressed.emit()
	check(panel.rate.value == 7.5, "Restore the mockup density")
	panel.listen_requested.emit()
	var session := maker._preview_session
	panel.rate.value = 100
	check(maker.clock.running and maker.playtest.snow.sections[0].rate == 100.0, "Density changes reach the playing game without restarting")
	maker.tabs.current_tab = 0
	maker.tabs.current_tab = 1
	check(maker.clock.running and session == maker._preview_session, "Tab changes preserve playback")
	panel.stop_requested.emit()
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
	player._pause()
	check(player.state == "paused" and player.snow.sections[0].layer.visible, "Pause holds the current snow scene")
	player.queue_free()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	panel._remove()
	check(not maker.chart.has("effects") and maker.playtest.snow.sections.is_empty(), "Deleting the last region clears the frozen preview")
	for invalid in [null, [{}], [{"type":"snow","start_beat":3,"end_beat":2,"rate":1}], [{"type":"snow","start_beat":0,"end_beat":2,"rate":0}]]:
		check(not TouchChart.validate_effects(invalid).is_empty(), "Reject malformed effect")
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
	viewport.queue_free()
	await process_frame
	print("Chart effects: %d checks, %d failures" % [checks, failures])
	quit(1 if failures else 0)
