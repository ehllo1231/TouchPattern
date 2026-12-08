extends SceneTree

var checks := 0
var failures: Array[String] = []
var layout_path := "user://tests/gui_layout_%d.tres" % OS.get_process_id()


func _initialize() -> void:
	_run.call_deferred()


func check(condition: bool, description: String) -> void:
	checks += 1
	if not condition:
		failures.append(description)
		push_error("FAIL: " + description)


func _run() -> void:
	root.size = Vector2i(1180, 900)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(layout_path.get_base_dir()))
	var editor := GuiEditor.new()
	editor.layout_path = layout_path
	root.add_child(editor)
	editor.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	await process_frame
	await process_frame
	check(editor.player_preview.preview_mode and editor.player_preview.chart.is_empty() and not editor.player_preview.clock.running and not editor.player_preview.input_pad.interactive, "Preview uses the real player UI without starting a song or accepting gameplay input")
	check(not editor.unsaved and editor.save_button.disabled, "A fresh layout starts at the saved defaults")
	var readout := editor.player_preview.timing_readout
	check(readout.visible and readout.value_label.text == "SLOW +40ms" and readout._fade == null, "The game editor holds a sample of the real detailed judgment")
	editor.size_sliders.demo_grid_size.value = 300
	editor.size_spins.play_grid_size.value = 180
	check(editor.player_preview.demo_pad.size == Vector2(300, 300) and editor.player_preview.input_pad.size == Vector2(180, 180), "Slider and numeric input independently resize the real preview grids")
	check(editor.size_spins.demo_grid_size.value == 300 and editor.size_sliders.play_grid_size.value == 180 and editor.unsaved, "Both input styles stay synchronized and mark the edit as unsaved")
	var graph := editor.fade_graph
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	press.position = graph._position(Vector2(0.5, 0.5))
	graph._gui_input(press)
	var drag := InputEventMouseMotion.new()
	drag.position = graph._position(Vector2(0.5, 0))
	graph._gui_input(drag)
	press.pressed = false
	graph._gui_input(press)
	var delayed_fade := PackedVector2Array([Vector2.ZERO, Vector2(0.5, 0), Vector2.ONE])
	check(editor.layout.fade_points() == delayed_fade, "Dragging the midpoint sets a one-beat hold")
	var legacy := GuiLayout.new()
	legacy.diamond_fade_beats = 0.75
	check(legacy.fade_points()[2] == Vector2(0.375, 1), "Legacy fade duration maps to the full-brightness beat")
	var old_path := "user://tests/legacy_glow_%d.tres" % OS.get_process_id()
	ResourceSaver.save(GuiLayout.new(), old_path)
	var old_file := FileAccess.open(old_path, FileAccess.READ_WRITE)
	old_file.seek_end()
	old_file.store_line("demo_glow_max_ms = 375.0")
	old_file.store_line("demo_glow_gap_percent = 85.0")
	old_file.close()
	var migrated := GuiLayout.read(old_path)
	check(migrated.demo_glow_quarter_ms == 375 and migrated.demo_glow_eighth_ms == 200 and migrated.demo_glow_sixteenth_ms == 120, "Legacy layouts keep their long-gap time and receive independent faster-note defaults")
	check(is_equal_approx(migrated.demo_glow_seconds(0.99999), 0.2) and is_equal_approx(migrated.demo_glow_seconds(0.49999), 0.12), "Gaps just below either boundary use the shorter subdivision")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(old_path))
	editor.size_sliders.diamond_distance.value = 100
	var cue := editor.player_preview.decor.diamond_material
	for beat: float in [0.0, 0.5, 1.0, 1.5, 1.9]:
		editor.preview_beat = 2 + beat
		editor._process(0)
		check(is_equal_approx(cue.get_shader_parameter("opacity"), maxf(0, beat - 1)), "Preview follows the delayed fade at beat %s" % beat)
	check(cue.get_shader_parameter("distance_px") == 100.0, "Diamond distance immediately reaches the renderer")
	editor.preview_beat = 3.75
	editor._process(0.125)
	check(is_zero_approx(cue.get_shader_parameter("arrival_age")), "Preview arrives on the next phase at the selected BPM")
	var default_center := readout.position + readout.size * 0.5
	editor.size_sliders.timing_scale_percent.value = 140
	editor.size_spins.timing_offset_x.value = 45
	editor.size_sliders.timing_offset_y.value = 170
	var readout_center := readout.position + readout.size * readout.scale * 0.5
	check(readout.scale.is_equal_approx(Vector2.ONE * 1.4) and readout_center.is_equal_approx(default_center + Vector2(45, 170)), "The editor scales the readout around its center and moves it in both directions")
	check(editor.size_spins.timing_scale_percent.value == 140 and editor.size_sliders.timing_offset_x.value == 45 and editor.size_spins.timing_offset_y.value == 170, "The detailed judgment sliders and fields stay synchronized")
	check(not FileAccess.file_exists(layout_path), "Live preview leaves the saved layout untouched until Save")
	editor.save_button.pressed.emit()
	var saved := GuiLayout.read(layout_path)
	check(saved.demo_grid_size == 300 and saved.play_grid_size == 180 and not editor.unsaved, "Save persists both grid sizes and clears the unsaved state")
	check(saved.timing_scale_percent == 140 and saved.timing_offset_x == 45 and saved.timing_offset_y == 170, "Save persists the detailed judgment size and position")
	var player := PlayerView.new()
	player.gui_layout_path = layout_path
	player.theme = AppStyle.make_theme()
	root.add_child(player)
	player.size = Vector2(540, 960)
	player.note_sounds.set_volume_percent(0.0, false)
	await process_frame
	check(player.demo_pad.size == editor.player_preview.demo_pad.size and player.input_pad.size == editor.player_preview.input_pad.size, "A real game loads exactly the saved preview geometry")
	check(player.gui_layout.fade_points() == delayed_fade and player.gui_layout.diamond_distance == 100.0, "Gameplay loads the saved diamond settings")
	var cue_chart := {"bpm": 120, "offset_seconds": 0.2, "bpm_changes": [{"beat": 4, "bpm": 60}], "phrases": [
		{"show_beat": 14, "response_beat": 18, "length_beats": 4, "notes": []},
		{"show_beat": 3.5, "response_beat": 7.5, "length_beats": 4, "notes": [{"beat": 1, "cell": 0}, {"beat": 3, "cell": 1}]}
	]}
	player.session = RhythmSession.new(cue_chart)
	var material := player.decor.diamond_material
	player._update_phase(TouchChart.beat_to_seconds(cue_chart, 3.5))
	check(material.get_shader_parameter("arrival_age") < 0 and material.get_shader_parameter("flight_progress") < 0, "No cue at the first demo")
	for beat in [7.5, 14.0, 18.0]:
		player._update_phase(TouchChart.beat_to_seconds(cue_chart, beat - 1))
		check(is_equal_approx(material.get_shader_parameter("flight_progress"), 0.5), "Incoming outlines follow chart beats even during rests")
		player._update_phase(TouchChart.beat_to_seconds(cue_chart, beat))
		check(is_zero_approx(material.get_shader_parameter("arrival_age")), "Both directions converge exactly at the new section")
	player._update_phase(TouchChart.beat_to_seconds(cue_chart, 21.0))
	check(material.get_shader_parameter("flight_progress") < 0, "Final play has no outgoing cue")
	player.session = RhythmSession.new(cue_chart, 3.5, 1)
	player._update_phase(TouchChart.beat_to_seconds(cue_chart, 12.5))
	check(material.get_shader_parameter("flight_progress") < 0 and material.get_shader_parameter("arrival_age") < 0, "Isolated play clears the cue on completion")
	var short_cue := RhythmSession.new({"phrases": [{"show_beat": 0, "response_beat": 1, "length_beats": 1, "notes": []}]})
	check(short_cue.diamond_cue_at(-0.1).x < 0 and is_equal_approx(short_cue.diamond_cue_at(0.5).x, 0.5), "A one-beat demo fits the whole approach before play")
	check(not player.timing_readout.visible, "A real game starts without the editor's example readout")
	player.detailed_judgment = true
	player._judged("GOOD", 0, 62.0)
	check(player.timing_readout.visible and player.timing_readout.value_label.text == "SLOW +62ms" and player.timing_readout.position == readout.position and player.timing_readout.scale == readout.scale, "A real judgment displays using the same layout as the editor")
	var saved_position := player.timing_readout.position
	player.hide()
	editor.size_spins.demo_grid_size.value = 180
	editor.size_sliders.play_grid_size.value = 300
	editor.size_spins.timing_offset_y.value = 180
	await process_frame
	editor.size_spins.play_grid_size.get_line_edit().grab_focus()
	await process_frame
	editor.size_spins.play_grid_size.get_line_edit().text = "320"
	check(player.demo_pad.size.x == 300 and player.input_pad.size.x == 180 and player.timing_readout.position == saved_position, "Unsaved editor changes do not alter a running game")
	# Send the actual keyboard shortcut; preview children must not consume it.
	for pressed in [true, false]:
		var shortcut := InputEventKey.new()
		shortcut.keycode = KEY_S
		shortcut.ctrl_pressed = true
		shortcut.pressed = pressed
		Input.parse_input_event(shortcut)
		await process_frame
	check(not editor.unsaved and GuiLayout.read(layout_path).play_grid_size == 320, "Ctrl+S saves while the preview is present")
	player._notification(MainLoop.NOTIFICATION_APPLICATION_FOCUS_IN)
	check(player.demo_pad.size.x == 180 and player.input_pad.size.x == 320, "Returning to the game reloads a saved layout without restarting")
	check(player.timing_readout.position == readout.position and player.gui_layout.timing_offset_y == 180, "Returning to the game reloads the readout position")
	editor.screen_select.select(2)
	editor.screen_select.item_selected.emit(2)
	var warning := editor.player_preview.transition_warning
	check(not editor.is_processing() and not warning.visible and not editor.preview_play_button.disabled, "Opening the transition screen waits for Play")
	check(not readout.visible, "The example readout is hidden in the transition editor")
	editor.size_sliders.warning_size.value = 64
	editor.size_spins.warning_flicker_beats.value = 0.5
	editor.size_spins.warning_flicker_percent.value = 50
	editor.size_spins.warning_gap_beats.value = 0
	editor.preview_bpm.value = 60
	check(editor.unsaved and warning.size.x == 64 and not editor.is_processing() and not warning.visible, "Editing the glyph or tempo does not start a preview")
	editor.preview_play_button.pressed.emit()
	check(editor.is_processing() and editor.preview_play_button.disabled and warning.visible and is_equal_approx(warning.self_modulate.a, 0.5), "Play starts a single preview using the edited depth")
	editor._process(0.07)
	var strike := warning.self_modulate.a
	var tile := editor.player_preview.demo_pad._tiles[0].material as ShaderMaterial
	editor._process(0.13)
	var dip := warning.self_modulate.a
	check(strike < 1.0 and dip < strike and warning.visible, "The initial neon strike briefly dips while the tube remains visible")
	check(tile.get_shader_parameter("warning_light") == warning.self_modulate, "The preview tile tracks the neon dip at the edited flicker strength")
	editor._process(0.10)
	var recovery := warning.self_modulate.a
	editor._process(0.20)
	check(warning.self_modulate.is_equal_approx(TransitionWarning.ORANGE), "At the preview BPM the orange warning locks at the configured half beat")
	editor.size_sliders.warning_size.value = 63
	check(warning.size.x == 63 and editor.preview_beat == 0.5, "Live edits preserve the current playhead")
	editor.size_sliders.warning_size.value = 64
	editor._process(1.00)
	check(warning.self_modulate.is_equal_approx(TransitionWarning.ORANGE), "Shutdown starts at the steady warning brightness")
	editor._process(0.20)
	check(is_equal_approx(warning.self_modulate.a, recovery), "Shutdown retraces the ignition recovery")
	editor._process(0.10)
	check(warning.visible and is_equal_approx(warning.self_modulate.a, dip), "Shutdown reaches the ignition dip at the mirrored beat")
	editor.size_sliders.warning_flicker_percent.value = 100
	editor._process(0.0)
	check(warning.visible and is_zero_approx(warning.self_modulate.a), "Full flicker strength also reaches zero during the mirrored dip")
	editor.size_sliders.warning_flicker_percent.value = 50
	editor._process(0.13)
	check(is_equal_approx(warning.self_modulate.a, strike), "The final flash mirrors the first ignition strike")
	editor._process(0.06)
	check(warning.visible and dip < warning.self_modulate.a and warning.self_modulate.a < strike, "The last flash weakens before the gap")
	editor._process(0.02)
	check(not warning.visible and editor.player_preview.demo_pad.emphasis and editor.player_preview.demo_pad.accent == GameGrid.CORAL, "Two preview beats end on the actual short demonstration")
	editor._process(1.25)
	await process_frame
	await process_frame
	check(not editor.is_processing() and not editor.preview_play_button.disabled and not warning.visible and editor.preview_beat == 3.0, "Playback stops on the final demo even when the frame passes the end")
	editor.preview_play_button.pressed.emit()
	check(editor.is_processing() and editor.preview_beat == 0.0 and warning.visible, "A second press starts again from the first warning beat")
	editor.direction_select.select(1)
	editor.direction_select.item_selected.emit(1)
	check(not editor.is_processing() and not warning.visible and not editor.preview_play_button.disabled, "Changing direction during playback returns to ready")
	check(tile.get_shader_parameter("warning_light") == Color.TRANSPARENT, "Changing preview direction clears the old reflection immediately")
	editor.size_sliders.warning_gap_beats.value = 0.75
	editor.preview_play_button.pressed.emit()
	editor._process(0.60)
	check(warning.self_modulate.is_equal_approx(GameGrid.VIOLET) and editor.player_preview.demo_pad.accent == GameGrid.CORAL, "Reverse preview shows a violet warning during the short pattern's response")
	editor._process(0.65)
	check(not warning.visible and editor.player_preview.input_pad.emphasis, "The preview enters the edited gap while the response is still active")
	editor._save()
	player._notification(MainLoop.NOTIFICATION_APPLICATION_FOCUS_IN)
	check(player.transition_warning.size.x == 64 and player.transition_warning.flicker_beats == 0.5 and player.transition_warning.flicker_depth == 0.5, "Saved editor animation settings also reach a running game")
	check(player.transition_warning.gap_beats == 0.75, "The running game reloads the saved warning gap")
	editor.size_sliders.warning_flicker_beats.value = 0
	editor._process(3.0)
	editor.preview_play_button.pressed.emit()
	check(warning.visible and warning.self_modulate.is_equal_approx(GameGrid.VIOLET), "Zero flicker length leaves a steady warning from onset on replay")
	editor._process(1.24)
	check(warning.visible and warning.self_modulate.is_equal_approx(GameGrid.VIOLET), "Zero flicker length keeps the light steady until the gap")
	editor._process(0.02)
	check(not warning.visible, "The gap also applies with flicker disabled")
	editor.size_sliders.warning_gap_beats.value = TransitionWarning.LEAD_BEATS
	editor._process(3.0)
	editor.preview_play_button.pressed.emit()
	check(not warning.visible and editor.player_preview.input_pad.emphasis, "A two-beat gap leaves the whole warning window dark")
	editor._process(3.0)
	editor.reset_button.pressed.emit()
	check(warning.size.x == 48.0 and editor.layout.play_grid_size == 320 and not editor.is_processing(), "Reset restores the transition settings without starting playback")
	check(editor.size_spins.warning_gap_beats.value == 1.0 and editor.size_spins.warning_flicker_beats.value == 0.4, "Reset restores the one-beat gap and 0.4-beat flickers")
	editor.preview_play_button.pressed.emit()
	editor.screen_select.select(0)
	editor.screen_select.item_selected.emit(0)
	check(editor.is_processing() and not warning.visible and editor.player_preview.demo_pad.accent == GameGrid.VIOLET, "Leaving the transition screen mid-playback restores the ordinary grid preview")
	player.show()
	for dimensions in [Vector2(320, 568), Vector2(360, 800), Vector2(390, 844), Vector2(540, 960), Vector2(768, 1024), Vector2(1100, 900), Vector2(960, 540)]:
		player.size = dimensions
		await process_frame
		var bounds := Rect2(Vector2.ZERO, dimensions).grow(0.1)
		check(bounds.encloses(player.demo_pad.get_global_rect()) and bounds.encloses(player.input_pad.get_global_rect()), "Custom grids fit %dx%d" % [dimensions.x, dimensions.y])
		check(player.input_pad.cell_rect(0).size.x * player.stage.scale.x >= 44.0, "Custom gameplay touch targets fit %dx%d" % [dimensions.x, dimensions.y])
	# At the maximum demo size, detailed feedback must still fit below the HUD.
	var maximum := GuiLayout.new()
	maximum.demo_grid_size = 320
	maximum.play_grid_size = 180
	maximum.warning_size = 64
	player.apply_gui_layout(maximum)
	var warning_rect := player.transition_warning.get_rect()
	check(warning_rect.position.y > player.hud.progress.get_rect().end.y and warning_rect.end.y < player.demo_pad.position.y, "The largest warning and demo grid fit between the HUD and the tiles")
	check(player.timing_readout.position.y >= player.hud.progress.get_rect().end.y and player.timing_readout.get_rect().end.y <= player.demo_pad.position.y, "Detailed timing stays between the HUD and the largest demo grid")
	check(not player.demo_pad.get_rect().intersects(player.input_pad.get_rect()), "Independent grid sizes leave the two grids separate")
	maximum.timing_scale_percent = GuiLayout.MAX_TIMING_SCALE
	maximum.timing_offset_x = 35
	player.apply_gui_layout(maximum)
	var custom_position := player.timing_readout.position
	player.transition_warning.show()
	var shifted := Rect2(player.timing_readout.position, player.timing_readout.size * player.timing_readout.scale)
	check(not shifted.intersects(warning_rect), "A custom readout moves aside if it would cover the warning")
	player.transition_warning.hide()
	check(player.timing_readout.position == custom_position and player.timing_readout.scale.is_equal_approx(Vector2.ONE * 1.6), "Clearing the warning restores the saved readout geometry")
	maximum.timing_offset_x = GuiLayout.MAX_TIMING_OFFSET_X
	maximum.timing_offset_y = GuiLayout.MAX_TIMING_OFFSET_Y
	player.apply_gui_layout(maximum)
	var at_edge := Rect2(player.timing_readout.position, player.timing_readout.size * player.timing_readout.scale)
	check(Rect2(Vector2.ZERO, PlayerView.DESIGN_SIZE).encloses(at_edge), "The readout fits within the game at the largest size and offsets")
	player.apply_gui_layout(saved)
	root.size = Vector2i(540, 960)
	player.size = Vector2(540, 960)
	await process_frame
	player._start()
	player.set_process(false)
	player.clock.pause()
	player.offset_ms = 0.0
	var note: Dictionary = player.session.notes[0]
	player.clock._paused_seconds = float(note.time)
	var point := player.input_pad.get_global_transform_with_canvas() * player.input_pad.cell_rect(int(note.cell)).get_center()
	for pressed in [true, false]:
		var touch := InputEventScreenTouch.new()
		touch.position = point
		touch.pressed = pressed
		Input.parse_input_event(touch)
		await process_frame
	check(player.session.counts.PERFECT == 1 and player.session.counts.MISS == 0, "A resized grid maps a real touch to exactly one correct judgment")
	player.queue_free()
	await process_frame
	root.size = Vector2i(1180, 900)
	await process_frame
	editor.screen_select.select(1)
	editor.screen_select.item_selected.emit(1)
	check(editor.title_preview.visible and not editor.player_preview.visible and not editor.game_settings.visible, "The start screen selector shows the real title and hides game controls")
	for pressed in [true, false]:
		var space := InputEventKey.new()
		space.keycode = KEY_SPACE
		space.pressed = pressed
		Input.parse_input_event(space)
		await process_frame
	check(editor.title_preview.screen == "title" and editor.player_preview.state == "ready", "Preview keyboard input cannot navigate the title or start gameplay")
	for index in range(GuiEditor.PREVIEW_SIZES.size()):
		editor.size_select.select(index)
		editor.size_select.item_selected.emit(index)
		await process_frame
		check(editor.preview_viewport.size == GuiEditor.PREVIEW_SIZES[index] and Rect2(Vector2.ZERO, editor.preview_area.size).grow(0.1).encloses(editor.preview_frame.get_rect()), "Preview preserves the chosen resolution and fits preset %d" % index)
	editor.size_sliders.title_glow_percent.value = 145
	editor.size_spins.title_frame_percent.value = 60
	editor.size_sliders.title_marker_percent.value = 180
	editor.size_spins.title_tile_outline_percent.value = 160
	editor.size_spins.title_nebula_percent.value = 125
	editor.size_sliders.title_stars_percent.value = 65
	editor.size_spins.title_star_core_percent.value = 72
	editor.size_sliders.title_star_halo_percent.value = 156
	editor.size_sliders.title_breath_percent.value = 12
	editor.size_spins.title_reveal_seconds.value = 0
	editor.sky_quality.select(1)
	editor.sky_quality.item_selected.emit(1)
	editor.size_sliders.title_bloom_percent.value = 45
	var neon := editor.title_preview.title_material
	check(neon.get_shader_parameter("sky_quality") == 1 and is_equal_approx(neon.get_shader_parameter("bloom_strength"), 0.45), "Sky quality and optical bloom update the live material")
	check(is_equal_approx(neon.get_shader_parameter("nebula_brightness"), 1.25) and is_equal_approx(neon.get_shader_parameter("star_brightness"), 0.65) and is_equal_approx(neon.get_shader_parameter("breath_depth"), 0.12), "The editor independently previews the gas, stars and breathing amplitude")
	check(is_equal_approx(neon.get_shader_parameter("star_core_scale"), 0.72) and is_equal_approx(neon.get_shader_parameter("star_halo_scale"), 1.56), "Star core and halo sizes preview independently")
	editor.title_preview.replay_sky_intro()
	check(is_equal_approx(neon.get_shader_parameter("sky_reveal"), 1.0), "Zero intro time reveals the full title sky immediately")
	check(is_equal_approx(neon.get_shader_parameter("tile_outline_scale"), 1.6) and editor.size_sliders.title_tile_outline_percent.value == 160, "Tile outline controls update the title preview")
	check(is_equal_approx(neon.get_shader_parameter("glow_scale"), 1.45) and is_equal_approx(neon.get_shader_parameter("frame_scale"), 0.6) and is_equal_approx(neon.get_shader_parameter("marker_scale"), 1.8), "Title controls update each neon parameter live")
	editor._save()
	var menu := FrontMenu.new()
	menu.gui_layout_path = layout_path
	menu.title_music_enabled = false
	root.add_child(menu)
	check(menu.title_material.get_shader_parameter("sky_quality") == 1 and is_equal_approx(menu.title_material.get_shader_parameter("bloom_strength"), 0.45), "The title loads saved quality and bloom")
	check(is_equal_approx(menu.title_material.get_shader_parameter("star_core_scale"), 0.72) and is_equal_approx(menu.title_material.get_shader_parameter("star_halo_scale"), 1.56), "The title loads both saved stellar radii")
	check(is_equal_approx(menu.title_material.get_shader_parameter("star_brightness"), 0.65) and is_equal_approx(menu.title_material.get_shader_parameter("sky_reveal"), 1.0), "The game loads the saved sky style and intro duration")
	check(is_equal_approx(menu.title_material.get_shader_parameter("marker_scale"), 1.8), "Game menu loads the saved title style")
	check(is_equal_approx(menu.title_material.get_shader_parameter("tile_outline_scale"), 1.6), "Game loads the saved tile outline width")
	menu.queue_free()
	editor.reset_button.pressed.emit()
	check(is_equal_approx(neon.get_shader_parameter("star_core_scale"), 1.0) and is_equal_approx(neon.get_shader_parameter("star_halo_scale"), 1.0), "Title reset restores both stellar radii")
	check(editor.sky_quality.selected == 3 and is_equal_approx(neon.get_shader_parameter("bloom_strength"), 1.0), "Title reset restores Ultra and the default bloom exposure")
	editor.title_preview.replay_sky_intro()
	check(is_zero_approx(neon.get_shader_parameter("sky_reveal")) and is_equal_approx(neon.get_shader_parameter("nebula_brightness"), 1.0), "The restored sky starts dark and fades to default brightness")
	check(editor.layout.title_glow_percent == 100 and editor.layout.title_frame_percent == 100 and editor.layout.title_marker_percent == 100 and editor.layout.title_tile_outline_percent == 100 and editor.layout.play_grid_size == 320, "Title reset only restores the title style")
	editor.screen_select.select(0)
	editor.screen_select.item_selected.emit(0)
	editor.reset_button.pressed.emit()
	check(editor.layout.fade_points() == GuiLayout.new().fade_points(), "Reset restores the three default graph points")
	check(editor.layout.demo_grid_size == 260 and editor.layout.play_grid_size == 260 and editor.unsaved, "Reset restores defaults in the preview and waits for Save")
	check(editor.layout.timing_scale_percent == 100 and editor.layout.timing_offset_x == 0 and editor.layout.timing_offset_y == 0, "Reset restores the default readout size and position")
	check(GuiLayout.read(layout_path).play_grid_size == 320, "Reset does not overwrite the saved layout immediately")
	editor._save()
	var reopened := GuiEditor.new()
	reopened.layout_path = layout_path
	root.add_child(reopened)
	await process_frame
	check(reopened.layout.demo_grid_size == 260 and reopened.layout.play_grid_size == 260 and not reopened.unsaved, "Reopening the editor restores the latest saved values")
	var invalid := GuiLayout.new()
	invalid.demo_grid_size = NAN
	invalid.play_grid_size = 9999
	check(invalid.demo_grid_size == 260 and invalid.play_grid_size == 320, "Invalid and out-of-range resource values stay within usable limits")
	invalid.play_grid_size = -20
	check(invalid.play_grid_size == 180, "A negative size cannot create an unusable touch target")
	reopened.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	await check_palette(reopened)
	check_repeat_settings(reopened)
	editor.queue_free()
	reopened.queue_free()
	await process_frame
	DirAccess.remove_absolute(ProjectSettings.globalize_path(layout_path))
	await create_timer(0.15).timeout
	print("GUI editor: %d checks, %d failures" % [checks, failures.size()])
	quit(0 if failures.is_empty() else 1)


func check_palette(editor: GuiEditor) -> void:
	var pad := editor.player_preview.demo_pad
	var defaults := [GameGrid.VIOLET, GameGrid.CORAL, Color("#d9698b")]
	var chosen := [Color("#928ef0"), Color("#e98754"), Color("#de7594")]
	for index in range(3):
		editor.beat_select.select(index)
		editor.beat_select.item_selected.emit(index)
		check(editor.color_button.color == defaults[index] and pad.accent == defaults[index] and not editor.unsaved, "Selecting each beat previews its default without an edit")
	var material := pad._tiles[1].material as ShaderMaterial
	await process_frame
	for pressed in [true, false]:
		var click := InputEventMouseButton.new()
		click.position = editor.color_button.get_global_rect().get_center()
		click.button_index = MOUSE_BUTTON_LEFT
		click.pressed = pressed
		Input.parse_input_event(click)
		await process_frame
	check(editor.color_button.get_popup().visible and not editor.color_button.edit_alpha, "Clicking the swatch opens the opaque color palette")
	editor.color_button.get_popup().hide()
	for index in range(3):
		editor.beat_select.select(index)
		editor.beat_select.item_selected.emit(index)
		var picker := editor.color_button.get_picker()
		picker.color = chosen[index]
		picker.color_changed.emit(picker.color)
		check(editor.unsaved and editor.color_hex.text == "#" + picker.color.to_html(false).to_upper() and material.get_shader_parameter("hit_color") == chosen[index], "Each palette edit recolors the held note and its hex readout")
	await create_timer(0.2).timeout
	check(material.get_shader_parameter("flash") > 0.9 and editor.player_preview.hud.accent.is_equal_approx(chosen[2]), "The note stays lit while fine-tuning its color")
	check(GuiLayout.read(layout_path).one_beat_color == defaults[2], "Unsaved palette edits remain in the preview")
	editor.save_button.pressed.emit()
	var saved := GuiLayout.read(layout_path)
	for i in range(3):
		check(saved.demo_color(editor.beat_select.get_item_id(i)).is_equal_approx(chosen[i]), "Each beat saves separately")
	editor.screen_select.select(2)
	editor.screen_select.item_selected.emit(2)
	editor.size_spins.warning_gap_beats.value = 0.25
	editor.size_spins.warning_flicker_beats.value = 0
	editor.preview_bpm.value = 60
	for i in GuiEditor.TRANSITIONS.size():
		var direction: Vector2i = GuiEditor.TRANSITIONS[i]
		editor.direction_select.select(i)
		editor.direction_select.item_selected.emit(i)
		editor.preview_play_button.pressed.emit()
		check(editor.player_preview.transition_warning.visible and editor.player_preview.transition_warning.self_modulate.is_equal_approx(saved.demo_color(direction.y)), "Transition %s uses the edited destination color" % direction)
		check(pad.emphasis == (direction.x == 1) and pad.accent.is_equal_approx(saved.demo_color(direction.x)), "Transition %s starts in the correct source phase and color" % direction)
		if direction.x == 1:
			check(material.get_shader_parameter("warning_light") == editor.player_preview.transition_warning.self_modulate and material.get_shader_parameter("flash") == 0.0, "The idle upper tile receives the warning light during the one-beat preview for %s" % direction)
			if DisplayServer.get_name() != "headless":
				await check_rendered_reflection(editor)
		var initial_phase := "시범" if direction.x == 1 else "플레이"
		check(editor.preview_beat_label.text == "%s · 다음 시범까지 2박" % initial_phase, "Transition %s previews the full two-beat lead" % direction)
		editor._process(1.0)
		check(editor.preview_beat_label.text == "플레이 · 다음 시범까지 1박" and editor.player_preview.transition_warning.visible, "The warning continues into the final play beat for %s" % direction)
		check(material.get_shader_parameter("warning_light") == editor.player_preview.transition_warning.self_modulate, "The preview reflects the warning during play for %s" % direction)
		editor._process(0.875)
		check(not editor.player_preview.transition_warning.visible and editor.player_preview.input_pad.emphasis, "Transition %s preserves the gap during play" % direction)
		editor._process(1.5)
		check(not editor.is_processing() and pad.emphasis and pad.accent.is_equal_approx(saved.demo_color(direction.y)), "Transition %s ends on the destination demo" % direction)
	editor.reset_button.pressed.emit()
	check(editor.layout.one_beat_color.is_equal_approx(chosen[2]), "Resetting transition settings preserves the palette")
	editor.screen_select.select(0)
	editor.screen_select.item_selected.emit(0)
	editor.reset_button.pressed.emit()
	check(pad.accent == defaults[2] and editor.layout.two_beat_color == defaults[1] and editor.layout.four_beat_color == defaults[0] and editor.unsaved, "Reset restores all three default colors in the game preview")


func pick(option: OptionButton, index: int) -> void:
	option.select(index)
	option.item_selected.emit(index)


func check_repeat_settings(editor: GuiEditor) -> void:
	editor._save()
	var lights := editor.player_preview.repeat_indicators
	check(editor.repeat_mode_select.selected == HORIZONTAL, "Horizontal repeats are the default")
	check(editor.layout.repeat_absorb_enabled and editor.repeat_count_select.selected == 2 and editor.repeat_effect_settings.visible, "The default presents the star absorption controls")
	check(editor.repeat_length_select.get_selected_id() == 3, "The initial example is a three-hit group")
	check_repeat_motion(editor)
	pick(editor.repeat_count_select, 0)
	var alternate := [[1, 0, 1, 0], [1, 1, 0, 0]]
	for mode in [HORIZONTAL, VERTICAL]:
		pick(editor.repeat_mode_select, mode)
		for cell in 4:
			var direction := editor.repeat_direction_selects[cell]
			var choices := ["왼쪽", "오른쪽"] if mode == HORIZONTAL else ["위", "아래"]
			check(direction.item_count == 2 and direction.get_item_text(0) == choices[0] and direction.get_item_text(1) == choices[1], "Each tile offers only directions along the selected axis")
			check(direction.selected != alternate[mode][cell], "Each tile initially extinguishes from the outside")
			var slots := lights.capacities[cell]
			var before := lights.slot_center(cell, slots, 0)
			pick(direction, alternate[mode][cell])
			check(lights.slot_center(cell, slots, 0) != before, "Changing a tile direction immediately mirrors the held repeat preview")
	for mode in 2:
		pick(editor.repeat_count_select, mode)
		for hits in range(1, 5):
			pick(editor.repeat_length_select, hits - 1)
			check(editor.repeat_step_select.item_count == hits, "The held example offers exactly the authored hit count")
			for step in hits:
				pick(editor.repeat_step_select, step)
				var expected := hits - step - mode
				check(lights.remaining_counts.count(expected) == 4 and lights.capacities.count(hits - mode) == 4, "Stars use the selected count and capacity for %d hits, step %d, mode %d" % [hits, step, mode])
				check(editor.cue_beat_label.text == "%d타 · 별 %d개" % [step + 1, expected], "The step caption matches the live preview")
	pick(editor.repeat_length_select, 0)
	check(editor.repeat_step_select.selected == 0 and lights.capacities.count(0) == 4, "Switching from the fourth hit to a single hit clamps the example to its first hit")
	pick(editor.repeat_count_select, 0)
	check(lights.remaining_counts.count(1) == 4 and lights.slot_center(1, 1, 0).y == editor.player_preview.demo_pad.cell_rect(1).get_center().y, "Inclusive singles have one centered star")
	pick(editor.repeat_count_select, 1)
	pick(editor.repeat_mode_select, HORIZONTAL)
	for cell in 4:
		check(editor.repeat_direction_selects[cell].selected == alternate[HORIZONTAL][cell], "Switching back recalls each horizontal choice")
	check(GuiLayout.read(layout_path).repeat_right_first_tiles == 0b1010 and editor.unsaved, "Unsaved repeat edits remain in the GUI preview")
	editor.save_button.pressed.emit()
	var stored := GuiLayout.read(layout_path)
	check(not editor.unsaved and not stored.repeat_absorb_enabled and not stored.repeat_include_current and stored.repeat_orientation == HORIZONTAL and stored.repeat_right_first_tiles == 0b0101 and stored.repeat_bottom_first_tiles == 0b0011, "Save/apply persists the counting rule, axis and independent direction sets")
	pick(editor.phase_select, 1)
	check(lights.capacities.count(0) == 4, "Switching back to the player-input phase clears the repeat example")
	pick(editor.screen_select, 2)
	editor.reset_button.pressed.emit()
	check(not editor.layout.repeat_include_current and editor.layout.repeat_right_first_tiles == 0b0101 and editor.layout.repeat_bottom_first_tiles == 0b0011, "Transition reset preserves repeat settings")
	pick(editor.screen_select, 0)
	editor.reset_button.pressed.emit()
	check(editor.layout.repeat_absorb_enabled and editor.repeat_count_select.selected == 2 and editor.layout.repeat_orientation == HORIZONTAL and editor.layout.repeat_right_first_tiles == 0b1010 and editor.layout.repeat_bottom_first_tiles == 0b1100, "Game-screen reset restores absorption and both outer-first layouts")


func check_repeat_motion(editor: GuiEditor) -> void:
	var lights := editor.player_preview.repeat_indicators
	editor.preview_bpm.value = 120.0
	pick(editor.phase_select, GuiEditor.REPEAT_PREVIEW_PHASE)
	check(editor.repeat_transport.visible and editor.repeat_playing and lights.capacities[1] == 3 and lights.remaining_counts[1] == 2 and lights.travel_progress[1] == 0.0, "Entering the repeat demo starts the actual first flight alongside two anchored stars")
	editor.repeat_speed.value = 0.37
	editor._process(0.10)
	check(is_equal_approx(editor.repeat_time, 0.037) and lights.travel_progress[1] > 0.0, "Fractional playback speed advances the real animation clock precisely")
	editor.repeat_play_button.pressed.emit()
	editor._process(1.0)
	check(not editor.repeat_playing and is_equal_approx(editor.repeat_time, 0.037), "Pausing holds the same instant")
	pick(editor.repeat_interval_select, 1)
	editor.repeat_scrub.value = 125
	check(not editor.repeat_playing and editor.repeat_step_select.selected == 1 and lights.remaining_counts[1] == 1 and lights.travel_progress[1] == 0.0, "Scrubbing to a fast group's second onset shows its new flight")
	editor.repeat_scrub.value = 40
	var original_progress: float = lights.travel_progress[1]
	check(not editor.unsaved, "Playing, seeking, pace and subdivision do not edit the game layout")
	var original_scale := editor.preview_frame.scale
	editor.repeat_zoom.button_pressed = true
	var pad := editor.player_preview.demo_pad
	var star_bounds := Rect2(Vector2.ZERO, pad.size).grow(pad.cell_rect(0).size.x * 0.28)
	var shown := editor.preview_frame.get_transform() * (pad.get_global_transform_with_canvas() * star_bounds)
	check(editor.preview_frame.scale.x > original_scale.x and Rect2(Vector2.ZERO, editor.preview_area.size).encloses(shown) and not editor.unsaved, "Tile zoom fits the pad and outer star halos without editing the game layout")
	var initial_size := pad.size.x
	editor.size_spins.demo_grid_size.value = GuiLayout.MAX_GRID_SIZE
	star_bounds = Rect2(Vector2.ZERO, pad.size).grow(pad.cell_rect(0).size.x * 0.28)
	shown = editor.preview_frame.get_transform() * (pad.get_global_transform_with_canvas() * star_bounds)
	check(Rect2(Vector2.ZERO, editor.preview_area.size).encloses(shown), "Changing the live grid size keeps the outer stars inside the zoomed view")
	editor.size_spins.demo_grid_size.value = initial_size
	pick(editor.phase_select, 0)
	check(not editor.repeat_zoom.button_pressed and editor.preview_frame.scale.is_equal_approx(original_scale), "Leaving the repeat sample restores the full device frame")
	pick(editor.phase_select, GuiEditor.REPEAT_PREVIEW_PHASE)
	editor.repeat_scrub.value = 40
	editor.size_spins.repeat_travel_ms.value = 40
	editor.size_sliders.repeat_trail_percent.value = 64
	editor.size_spins.repeat_rim_percent.value = 82
	check(editor.unsaved and not editor.repeat_playing and is_equal_approx(editor.repeat_time, 0.04) and lights.travel_progress[1] > original_progress, "Editing a frozen frame immediately renders the new travel timing")
	editor._save()
	var stored := GuiLayout.read(layout_path)
	check(stored.repeat_absorb_enabled and stored.repeat_travel_ms == 40 and stored.repeat_trail_percent == 64 and stored.repeat_rim_percent == 82, "Save applies the motion settings independently of preview speed")
	for speed: float in [0.05, 1.0, 4.0]:
		editor.repeat_speed.value = speed
		editor.repeat_restart_button.pressed.emit()
		var cycle := editor.repeat_scrub.max_value / 1000.0
		editor._process((cycle + 0.02) / speed)
		check(is_equal_approx(editor.repeat_time, 0.02) and lights.remaining_counts[1] == 2, "The preview loops from the first hit at %s×" % speed)
	pick(editor.repeat_step_select, 2)
	check(not editor.repeat_playing and is_equal_approx(editor.repeat_time, 0.25) and lights.remaining_counts[1] == 0 and lights.travel_progress[1] == 0.0, "Choosing the last hit freezes the final star at departure")
	pick(editor.repeat_count_select, 0)
	check(not editor.repeat_effect_settings.visible, "Static counting modes hide settings that only affect absorption")
	pick(editor.screen_select, 2)
	pick(editor.direction_select, 4)
	editor.preview_play_button.pressed.emit()
	check(lights.capacities.count(0) == 4, "Opening a one-beat transition after the repeat demo clears the earlier example's star tracks")
	pick(editor.screen_select, 0)


func check_rendered_reflection(editor: GuiEditor) -> void:
	var pad := editor.player_preview.demo_pad
	var light := editor.player_preview.transition_warning.self_modulate
	var viewport := editor.preview_viewport
	var points: Array[Vector2i] = []
	for cell in range(2):
		var rect := pad.cell_rect(cell)
		var point := rect.position + rect.size * Vector2(0.82 if cell == 0 else 0.18, 0.05)
		points.append(Vector2i(pad.get_global_transform_with_canvas() * point))
	# Compare the same pixel with and without the lamp's contribution at each note brightness.
	editor.set_process(false)
	pad.visuals_paused = true
	var reflected: Array[float] = []
	for strength: float in [1.0, 0.25, 0.0]:
		pad.flash(0, false, strength)
		pad.set_warning_reflection(light)
		await RenderingServer.frame_post_draw
		var lit := viewport.get_texture().get_image()
		pad.set_warning_reflection(Color.TRANSPARENT)
		await RenderingServer.frame_post_draw
		var dark := viewport.get_texture().get_image()
		reflected.append(lit.get_pixelv(points[0]).get_luminance() - dark.get_pixelv(points[0]).get_luminance())
		check(lit.get_pixelv(points[1]) != dark.get_pixelv(points[1]), "The neighboring idle tile keeps its reflection at note strength %s" % strength)
	check(reflected[0] == 0.0 and reflected[0] < reflected[1] and reflected[1] < reflected[2], "The note completely covers the reflection at its peak and reveals it as it fades")
	pad.set_warning_reflection(light)
	pad.visuals_paused = false
	editor.set_process(true)
