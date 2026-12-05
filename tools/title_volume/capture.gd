extends SceneTree

# Equivalent production menu, rendered at full portrait resolution even on a
# smaller desktop monitor. Pass a destination directory after --.
func _initialize() -> void:
	capture.call_deferred()


func capture() -> void:
	var paths := OS.get_cmdline_user_args()
	if paths.size() != 1 or DisplayServer.get_name() == "headless":
		push_error("Run with a graphics driver and pass an output directory after --.")
		quit(1)
		return
	if DirAccess.make_dir_recursive_absolute(paths[0]) != OK:
		quit(1)
		return
	var viewport := SubViewport.new()
	viewport.size = Vector2i(1080, 1920)
	viewport.size_2d_override = Vector2i(540, 960)
	viewport.size_2d_override_stretch = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(viewport)
	var menu := FrontMenu.new()
	menu.title_music_enabled = false
	viewport.add_child(menu)
	menu.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	if menu._sky_intro:
		menu._sky_intro.kill()
	menu.title_material.set_shader_parameter("sky_quality", 3)
	menu.title_material.set_shader_parameter("sky_reveal", 1.0)
	Engine.time_scale = 0.0
	# Passes share the same star positions, camera, exposure and material.
	for sample in [["gas", 1, 1.0], ["stars", 2, 1.0], ["before-bloom", 3, 0.0], ["after-bloom", 3, 1.0], ["final", 0, 1.0]]:
		menu.title_material.set_shader_parameter("sky_pass", sample[1])
		menu.title_material.set_shader_parameter("bloom_strength", sample[2])
		await RenderingServer.frame_post_draw
		var path := paths[0].path_join(str(sample[0]) + ".png")
		if viewport.get_texture().get_image().save_png(path) != OK:
			push_error("Could not save " + path)
			quit(1)
			return
	Engine.time_scale = 1.0
	viewport.queue_free()
	await process_frame
	quit()
