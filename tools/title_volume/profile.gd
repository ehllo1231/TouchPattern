extends SceneTree

# Run with --disable-vsync --max-fps 0 --script res://tools/title_volume/profile.gd.
var viewport := SubViewport.new()
var presses := 0


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	root.size = Vector2i(160, 160)
	viewport.size = Vector2i(1080, 1920)
	viewport.size_2d_override = Vector2i(540, 960)
	viewport.size_2d_override_stretch = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(viewport)
	RenderingServer.viewport_set_measure_render_time(viewport.get_viewport_rid(), true)
	var app := preload("res://scenes/app.tscn").instantiate()
	viewport.add_child(app)
	app.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var menu := app.current_view as FrontMenu
	if menu._sky_intro:
		menu._sky_intro.kill()
	menu.title_material.set_shader_parameter("sky_reveal", 1.0)
	print("GPU ", RenderingServer.get_video_adapter_name(), " / ", RenderingServer.get_current_rendering_method())
	for level in range(3, -1, -1):
		menu.title_material.set_shader_parameter("sky_quality", level)
		await measure(["Low", "Medium", "High", "Ultra"][level])
	app._play_song(TouchChart.SAMPLE)
	await process_frame
	var player := app.current_view as PlayerView
	player.input_pad.cell_input.connect(func(_cell: int, _event: InputEvent) -> void: presses += 1)
	await measure("gameplay", player)
	var valid := presses == 32 and player.state == "playing"
	player.clock.stop()
	player.note_sounds.stop()
	viewport.queue_free()
	await process_frame
	# Allow the audio mixer to retire the outgoing chart and title playback.
	await create_timer(0.45).timeout
	if not valid:
		push_error("Expected all 32 touch presses to reach a playing chart, got %d" % presses)
		quit(1)
		return
	quit()


func measure(label: String, player: PlayerView = null) -> void:
	for frame in 40:
		await RenderingServer.frame_post_draw
	var frames: Array[float] = []
	var gpu: Array[float] = []
	var touch_to_frame: Array[float] = []
	var last := Time.get_ticks_usec()
	for frame in 192:
		var sent := 0
		if player and frame % 6 == 0:
			var tap := InputEventScreenTouch.new()
			tap.index = 0
			tap.position = player.input_pad.get_global_transform_with_canvas() * player.input_pad.cell_rect(frame % 4).get_center()
			tap.pressed = true
			sent = Time.get_ticks_usec()
			viewport.push_input(tap, true)
			tap.pressed = false
			viewport.push_input(tap, true)
		await RenderingServer.frame_post_draw
		var now := Time.get_ticks_usec()
		frames.append((now - last) * 0.001)
		if sent:
			touch_to_frame.append((now - sent) * 0.001)
		gpu.append(RenderingServer.viewport_get_measured_render_time_gpu(viewport.get_viewport_rid()))
		last = now
	frames.sort()
	gpu.sort()
	touch_to_frame.sort()
	print(label, " wall p50/p95 ms ", frames[95], " / ", frames[182], " GPU p50/p95 ms ", gpu[95], " / ", gpu[182])
	if player:
		print("Touch dispatch to frame_post_draw p50/p95 ms ", touch_to_frame[15], " / ", touch_to_frame[30], " delivered ", presses)
