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
	check_orbit_settings(editor)
	var readout := editor.player_preview.timing_readout
	check(readout.visible and readout.value_label.text == "SLOW +40ms" and readout._fade == null, "The game editor holds a sample of the real detailed judgment")
	editor.size_sliders.demo_grid_size.value = 300
	editor.size_spins.play_grid_size.value = 180
	check(editor.player_preview.demo_pad.size == Vector2(300, 300) and editor.player_preview.input_pad.size == Vector2(180, 180), "Slider and numeric input independently resize the real preview grids")
	check(editor.size_spins.demo_grid_size.value == 300 and editor.size_sliders.play_grid_size.value == 180 and editor.unsaved, "Both input styles stay synchronized and mark the edit as unsaved")
	editor.size_spins.orbit_range_percent.value = 78
	editor.size_sliders.orbit_offset_y.value = -32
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
	old_file.store_line("song_title_size = 31")
	old_file.close()
	var migrated := GuiLayout.read(old_path)
	check(not FileAccess.get_file_as_string(old_path).contains("song_shade_percent") and migrated.song_shade_percent == 30,
			"Existing layouts use a 30% song cover shade without migration")
	check(migrated.song_achievement_seconds == 3.0 and migrated.song_best_record_seconds == 2.0
			and migrated.song_record_fade_seconds == 0.5, "Older layouts start with the six-second record cycle")
	check(migrated.song_sweep_seconds == 1.92, "Older layouts use the original three-second hold's glint speed")
	check(migrated.orbit_range_percent == 50 and migrated.orbit_offset_y == 0, "Legacy layouts keep the default orbit range and center")
	check(is_equal_approx(migrated.song_title_size_pt, 23.3) and is_equal_approx(migrated.dial_title_size_pt, 13.5), "Legacy pixel sizes convert to tenths of a point while nameplates receive their own default")
	check(not FileAccess.get_file_as_string(old_path).contains("dial_title_zoom_percent") and migrated.dial_title_zoom_percent == 8, "Layouts saved before the zoom setting retain the 8% center enlargement")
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
	check(saved.orbit_range_percent == 78 and saved.orbit_offset_y == -32, "Save persists the orbit range and vertical offset")
	check(saved.timing_scale_percent == 140 and saved.timing_offset_x == 45 and saved.timing_offset_y == 170, "Save persists the detailed judgment size and position")
	var player := PlayerView.new()
	player.gui_layout_path = layout_path
	player.theme = AppStyle.make_theme()
	root.add_child(player)
	player.size = Vector2(540, 960)
	player.note_sounds.set_volume_percent(0.0, false)
	await process_frame
	check(player.demo_pad.size == editor.player_preview.demo_pad.size and player.input_pad.size == editor.player_preview.input_pad.size, "A real game loads exactly the saved preview geometry")
	check(player.decor.orbit_material.get_shader_parameter("range_percent") == 78.0
			and player.decor.orbit.get_rect().get_center().y == StageDecor.ORBIT_CENTER.y - 32, "Gameplay renders the saved orbit settings")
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
	editor.size_spins.orbit_range_percent.value = 0
	editor.size_sliders.orbit_offset_y.value = 52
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
	check(player.decor.orbit_material.get_shader_parameter("range_percent") == 0.0
			and player.decor.orbit.get_rect().get_center().y == StageDecor.ORBIT_CENTER.y + 52, "Returning to the game reloads the zero range and positive orbit offset")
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
	check(editor.size_spins.orbit_range_percent.value == 50 and editor.size_sliders.orbit_offset_y.value == 0
			and editor.player_preview.decor.orbit_material.get_shader_parameter("range_percent") == 50.0
			and editor.player_preview.decor.orbit.get_rect().get_center().y == 403.0, "Reset restores the default orbit in both the controls and preview")
	check(editor.layout.timing_scale_percent == 100 and editor.layout.timing_offset_x == 0 and editor.layout.timing_offset_y == 0, "Reset restores the default readout size and position")
	check(GuiLayout.read(layout_path).play_grid_size == 320, "Reset does not overwrite the saved layout immediately")
	pick(editor.screen_select, GuiEditor.Screen.SONG_SELECT)
	editor.song_sections.current_tab = 1
	editor.size_spins.dial_title_zoom_percent.value = 30
	editor._save()
	var reopened := GuiEditor.new()
	reopened.layout_path = layout_path
	root.add_child(reopened)
	await process_frame
	check(reopened.layout.demo_grid_size == 260 and reopened.layout.play_grid_size == 260 and not reopened.unsaved, "Reopening the editor restores the latest saved values")
	check(reopened.layout.dial_title_zoom_percent == 30 and reopened.size_sliders.dial_title_zoom_percent.value == 30 and reopened.size_spins.dial_title_zoom_percent.value == 30, "Reopening restores the saved 30% enlargement in both controls")
	var invalid := GuiLayout.new()
	invalid.demo_grid_size = NAN
	invalid.play_grid_size = 9999
	check(invalid.demo_grid_size == 260 and invalid.play_grid_size == 320, "Invalid and out-of-range resource values stay within usable limits")
	invalid.play_grid_size = -20
	check(invalid.play_grid_size == 180, "A negative size cannot create an unusable touch target")
	invalid.orbit_range_percent = NAN
	invalid.orbit_offset_y = INF
	check(invalid.orbit_range_percent == 50 and invalid.orbit_offset_y == 0, "Non-finite orbit values use the defaults")
	invalid.orbit_range_percent = -1
	invalid.orbit_offset_y = -161
	check(invalid.orbit_range_percent == 0 and invalid.orbit_offset_y == -160, "Orbit settings clamp to their lower limits")
	invalid.orbit_range_percent = 101
	invalid.orbit_offset_y = 161
	check(invalid.orbit_range_percent == 100 and invalid.orbit_offset_y == 160, "Orbit settings clamp to their upper limits")
	invalid.dial_title_zoom_percent = -1
	check(invalid.dial_title_zoom_percent == 0, "A negative resource zoom clamps to 0%")
	invalid.dial_title_zoom_percent = 31
	check(invalid.dial_title_zoom_percent == 30, "A resource zoom above the range clamps to 30%")
	reopened.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	await check_song_settings(reopened)
	await check_palette(reopened)
	check_repeat_settings(reopened)
	await check_pause_editing(reopened)
	await check_result_editing(reopened)
	editor.queue_free()
	reopened.queue_free()
	await process_frame
	DirAccess.remove_absolute(ProjectSettings.globalize_path(layout_path))
	await create_timer(0.15).timeout
	print("GUI editor: %d checks, %d failures" % [checks, failures.size()])
	quit(0 if failures.is_empty() else 1)


func check_orbit_settings(editor: GuiEditor) -> void:
	var decor := editor.player_preview.decor
	var cue_rect := decor.diamonds.get_rect()
	var demo_rect := editor.player_preview.demo_pad.get_rect()
	check(not editor.size_sliders.demo_grid_size.scrollable and not editor.size_sliders.orbit_range_percent.scrollable
			and not editor.size_sliders.orbit_offset_y.scrollable, "Scrolling to the orbit settings cannot change game sliders along the way")
	for control: Range in [editor.size_spins.orbit_range_percent, editor.size_sliders.orbit_range_percent]:
		check(control.min_value == 0 and control.max_value == 100 and control.step == 1 and control.value == 50, "Orbit range controls start at 50% and support 0–100%")
	for control: Range in [editor.size_spins.orbit_offset_y, editor.size_sliders.orbit_offset_y]:
		check(control.min_value == -160 and control.max_value == 160 and control.step == 1 and control.value == 0, "Orbit offset controls start at zero and support ±160 px")
	editor.size_sliders.orbit_range_percent.value = 100
	check(editor.unsaved and editor.size_spins.orbit_range_percent.value == 100 and decor.orbit_material.get_shader_parameter("range_percent") == 100.0,
			"Dragging the range slider updates the numeric field and orbit shader immediately")
	editor.size_spins.orbit_range_percent.value = 50
	editor.size_spins.orbit_offset_y.value = -160
	check(editor.unsaved and editor.size_sliders.orbit_offset_y.value == -160 and decor.orbit.get_rect().get_center().y == StageDecor.ORBIT_CENTER.y - 160,
			"Entering a negative orbit offset updates the slider and moves the preview up")
	check(decor.diamonds.get_rect() == cue_rect and editor.player_preview.demo_pad.get_rect() == demo_rect, "Moving the orbit leaves the transition cue and demo grid in place")
	editor.size_sliders.orbit_offset_y.value = 0
	check(not editor.unsaved, "Returning both orbit controls to the saved values clears the pending edit")


func mouse_event_at(point: Vector2, held: bool, motion := false, shift := false, ctrl := false) -> void:
	var event: InputEventMouse
	if motion:
		event = InputEventMouseMotion.new()
	else:
		var button := InputEventMouseButton.new()
		button.button_index = MOUSE_BUTTON_LEFT
		button.pressed = held
		event = button
	event.position = point
	event.shift_pressed = shift
	event.ctrl_pressed = ctrl
	event.global_position = point
	event.button_mask = MOUSE_BUTTON_MASK_LEFT if held else 0
	root.push_input(event, true)
	await process_frame


func check_pause_editing(editor: GuiEditor) -> void:
	pick(editor.screen_select, GuiEditor.Screen.PAUSE)
	await process_frame
	var canvas := editor.pause_canvas
	var sheet := editor.player_preview.pause_sheet
	check(canvas.is_visible_in_tree() and sheet.is_visible_in_tree() and not editor.player_preview.clock.running,
			"The pause editor displays the actual paused sheet over a silent preview")
	var old_grid := editor.layout.demo_grid_size
	var deltas := [Vector2(-23, -27), Vector2(-32, 21), Vector2(18, -21), Vector2(21, 16)]
	var i := 0
	for part: StringName in GuiLayout.PAUSE_PARTS:
		var start := canvas.get_global_transform_with_canvas() * canvas.part_bounds(part).get_center()
		var bounds_before := sheet.part_rect(part)
		await mouse_event_at(start, true)
		check(canvas.selected == part and editor.pause_details.visible and sheet.is_visible_in_tree(),
				"Clicking %s selects that element for editing" % part)
		var end := start + Vector2(deltas[i])
		await mouse_event_at(end, true, true)
		await mouse_event_at(end, false)
		var dropped := canvas.get_global_transform_with_canvas() * canvas.part_bounds(part).get_center()
		check(dropped.distance_to(end) < 1.5 and not editor.layout.pause_offset(part).is_zero_approx(),
				"Dragging %s follows the cursor through both preview transforms" % part)
		editor.pause_scale_slider.value = 123 + i * 11
		check(sheet.part_rect(part).size.is_equal_approx(bounds_before.size * ((123.0 + i * 11) / 100.0)),
				"The size slider scales only the chosen %s" % part)
		i += 1
	editor._save()
	var saved := GuiLayout.read(editor.layout_path)
	check(not editor.unsaved, "Saving all four edited pause elements clears the pending changes")
	for part: StringName in GuiLayout.PAUSE_PARTS:
		check(saved.pause_offset(part) == editor.layout.pause_offset(part) and saved.pause_scale(part) == editor.layout.pause_scale(part),
				"Saved pause layout round-trips the offset and scale of %s" % part)
	pick(editor.size_select, 3)
	await process_frame
	var selected := canvas.selected
	var after_resize := canvas.get_global_transform_with_canvas() * canvas.part_bounds(selected).get_center()
	await mouse_event_at(after_resize, true)
	await mouse_event_at(after_resize, false)
	check(canvas.selected == selected and not editor.unsaved, "Changing aspect ratio preserves picking and creates no edits")
	editor.pause_reset.pressed.emit()
	check(editor.layout.pause_offset(selected).is_zero_approx() and editor.layout.pause_scale(selected) == 100
			and editor.layout.pause_scale(&"restart_icon") == saved.pause_scale(&"restart_icon"),
			"Resetting one element keeps the other pause adjustments")
	editor.reset_button.pressed.emit()
	check(editor.layout.demo_grid_size == old_grid and editor.layout.pause_scale(&"restart_icon") == 100,
			"Pause screen reset restores the four elements independently of other screens")
	pick(editor.screen_select, GuiEditor.Screen.GAME)
	check(not sheet.is_visible_in_tree() and not canvas.is_visible_in_tree(), "Leaving pause removes the overlay and editor picking")


func check_result_editing(editor: GuiEditor) -> void:
	pick(editor.screen_select, GuiEditor.Screen.RESULT)
	pick(editor.size_select, 0)
	await process_frame
	var canvas := editor.result_canvas
	var screen := editor.result_preview
	var inspector := editor.result_settings
	var to_window := canvas.get_global_transform_with_canvas()
	for part in screen.PART_NAMES:
		var point := to_window * canvas.part_bounds(part).get_center()
		await mouse_event_at(point, true)
		await mouse_event_at(point, false)
		check(canvas.selected == part and inspector.details.visible, "Result preview picks " + str(part))
		if canvas.selected == part:
			var bounds := screen.part_rect(part)
			inspector.size_spin.value += 2.0
			var axis := Vector2.AXIS_Y if part == &"stats_rule" else Vector2.AXIS_X
			check(screen.part_rect(part).size[axis] > bounds.size[axis], "Inspector resizes result " + str(part))
			inspector.reset.pressed.emit()
	await check_result_multiselect(editor)
	var acc := screen.part_rect(&"accuracy")
	var combo := screen.part_rect(&"combo")
	var point := to_window * canvas.part_bounds(&"accuracy").get_center()
	var end := point + Vector2(24, 6)
	await mouse_event_at(point, true)
	await mouse_event_at(end, true, true, true)
	await mouse_event_at(end + Vector2(0, 32), true, true, true)
	await mouse_event_at(end, false)
	var offset: Vector2 = editor.layout.result_offsets[&"accuracy"]
	check(offset.x > 1 and offset.y == 0 and screen.accuracy_label.text.ends_with("%") and screen.part_rect(&"combo") == combo,
			"Shift locks the accuracy and percent sign together on the first drag axis")
	var arrow := InputEventKey.new()
	arrow.keycode = KEY_DOWN
	arrow.pressed = true
	root.push_input(arrow, true)
	arrow.pressed = false
	root.push_input(arrow, true)
	check(screen.part_rect(&"accuracy").position.is_equal_approx(acc.position + offset + Vector2.DOWN),
			"An arrow moves the selected result by one design pixel")
	pick(inspector.parts, screen.PART_NAMES.keys().find(&"rank") + 1)
	inspector.size_spin.value = 180
	var grade_rect := screen.part_rect(&"rank")
	inspector.reflection.button_pressed = false
	check(screen.part_rect(&"rank") == grade_rect and screen.rank_art.material.get_shader_parameter("show_reflection") == false
			and screen.rank_art.material.get_shader_parameter("reserve_reflection_space") == true,
			"Switching off the reflection keeps the main letter in the same frame")
	editor._save()
	var saved := GuiLayout.read(editor.layout_path)
	check(not editor.unsaved and saved.result_sizes[&"rank"] == 180
			and saved.result_offsets[&"accuracy"] == offset + Vector2.DOWN and not saved.result_rank_reflection,
			"Saved result sizes, movement and reflection survive a fresh load")
	var entry := inspector.size_spin.get_line_edit()
	entry.grab_focus()
	entry.text = "175"
	entry.text_changed.emit(entry.text)
	var save_key := InputEventKey.new()
	save_key.keycode = KEY_S
	save_key.ctrl_pressed = true
	save_key.pressed = true
	root.push_input(save_key, true)
	save_key.pressed = false
	root.push_input(save_key, true)
	saved = GuiLayout.read(editor.layout_path)
	check(saved.result_sizes[&"rank"] == 175 and not editor.unsaved, "Ctrl+S commits the pending result size without Enter")
	entry.release_focus()
	var game := PlayerView.new()
	game.gui_layout_path = editor.layout_path
	game.save_best_record = false
	root.add_child(game)
	game.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	game._start()
	game._finish()
	await process_frame
	check(game.result_screen.part_size(&"rank") == 175 and not game.result_screen.rank_art.material.get_shader_parameter("show_reflection"),
			"The gameplay finish screen reads the editor's saved layout")
	var game_result := game.result_screen
	saved.result_offsets[&"restart_text"] = Vector2(195, -108)
	game.apply_gui_layout(saved)
	var moved_caption := game_result.part_rect(&"restart_text").get_center()
	check(game_result._action_at(moved_caption) == game_result.restart_button
			and game_result._action_at(game_result.restart_button.position + game_result.restart_button.icon_center_in_target()) == game_result.restart_button,
			"Moving the restart caption preserves the visible icon and the caption as separate hit targets")
	game.queue_free()
	pick(editor.size_select, 3)
	await process_frame
	point = to_window * canvas.part_bounds(&"rank").get_center()
	await mouse_event_at(point, true)
	await mouse_event_at(point, false)
	check(canvas.selected == &"rank" and not editor.unsaved, "Landscape result preview uses the same editable geometry")
	var other_setting := editor.layout.song_title_size_pt
	editor.reset_button.pressed.emit()
	check(editor.layout.result_offsets.is_empty() and editor.layout.result_sizes.is_empty() and editor.layout.result_rank_reflection
			and editor.layout.song_title_size_pt == other_setting, "Result reset restores only this screen")


func result_key(code: Key, shift := false, ctrl := false) -> void:
	for pressed in [true, false]:
		var event := InputEventKey.new()
		event.keycode = code
		event.pressed = pressed
		event.shift_pressed = shift
		event.ctrl_pressed = ctrl
		root.push_input(event, true)
		await process_frame


func check_result_multiselect(editor: GuiEditor) -> void:
	var canvas := editor.result_canvas
	var screen := editor.result_preview
	var inspector := editor.result_settings
	var to_window := canvas.get_global_transform_with_canvas()
	var start_bounds := canvas.part_bounds(&"restart_icon").merge(canvas.part_bounds(&"select_icon")).grow(10)
	var start := to_window * start_bounds.end
	var finish := to_window * start_bounds.position
	var left := to_window * canvas.part_bounds(&"restart_icon").get_center()
	var right := to_window * canvas.part_bounds(&"select_icon").get_center()
	var original := screen.part_rect(&"restart_icon").get_center()
	var gap := screen.part_rect(&"select_icon").get_center() - original
	editor._save()
	for part: StringName in [&"restart_icon", &"stats_rule"]:
		pick(inspector.parts, screen.PART_NAMES.keys().find(part) + 1)
		var entry := inspector.size_spin.get_line_edit()
		var prior := inspector.size_spin.value
		entry.grab_focus()
		entry.text = str(int(prior + 12))
		entry.text_changed.emit(entry.text)
		await result_key(KEY_ESCAPE)
		check(inspector.size_spin.value == prior and screen.part_size(part) == prior and not editor.unsaved,
				"Escape discards the unfinished size edit on " + str(part))
	var badge := screen.PART_NAMES.keys().find(&"achievement") + 1
	pick(inspector.parts, badge)
	inspector.size_spin.value += 1.0
	await result_key(KEY_RIGHT)
	editor._save()
	var bounds := screen.part_rect(&"achievement")
	pick(editor.result_variant, RhythmSession.Achievement.NONE)
	check(canvas.selected_parts.is_empty() and inspector.parts.is_item_disabled(badge)
			and not screen.part_rect(&"achievement").has_area() and not editor.unsaved,
			"Ordinary results remove the hidden achievement from picking without editing its saved layout")
	pick(editor.result_variant, RhythmSession.Achievement.ALL_PERFECT)
	check(not inspector.parts.is_item_disabled(badge) and screen.achievement_label.text == "ALL PERFECT"
			and screen.part_rect(&"achievement").is_equal_approx(bounds) and not editor.unsaved,
			"All Perfect restores the editable achievement at its saved position and size")
	pick(editor.result_variant, RhythmSession.Achievement.FULL_COMBO)
	check(screen.achievement_label.text == "FULL COMBO" and screen.part_rect(&"achievement").is_equal_approx(bounds)
			and not editor.unsaved, "Switching preview awards preserves placement without dirtying the layout")
	pick(inspector.parts, badge)
	inspector.reset.pressed.emit()
	editor._save()
	await mouse_event_at(start, true)
	await mouse_event_at(finish, true, true)
	await mouse_event_at(finish, false)
	check(canvas.selected_parts.size() == 2 and canvas.selected_parts.has(&"restart_icon")
			and canvas.selected_parts.has(&"select_icon") and not inspector.size_row.visible and not editor.unsaved,
			"Dragging up and left across both result icons selects them without their captions")
	await mouse_event_at(left, true, false, false, true)
	await mouse_event_at(left, false)
	check(canvas.selected_parts == [&"select_icon"] and inspector.size_row.visible,
			"Ctrl-click removes just one element and restores individual size controls")
	await mouse_event_at(left, true, false, false, true)
	await mouse_event_at(left, false)
	await mouse_event_at(right, true)
	await mouse_event_at(right + Vector2(300, 15), true, true)
	check(is_equal_approx(screen.part_rect(&"select_icon").end.x, screen.PORTRAIT.x)
			and (screen.part_rect(&"select_icon").get_center() - screen.part_rect(&"restart_icon").get_center()).is_equal_approx(gap),
			"Moving a group to the edge preserves spacing instead of stacking selected items")
	await result_key(KEY_ESCAPE)
	await mouse_event_at(right, false)
	check(editor.layout.result_offsets.is_empty(), "Escape restores the whole group during a drag")
	await mouse_event_at(left, true)
	await mouse_event_at(left + Vector2(2, -18), true, true, true)
	await mouse_event_at(left + Vector2(2, -18), false)
	await result_key(KEY_RIGHT, true)
	var delta := screen.part_rect(&"restart_icon").get_center() - original
	check(delta.x == 10 and delta.y < 0 and editor.layout.result_offsets.size() == 2
			and screen.part_rect(&"select_icon").get_center().is_equal_approx(original + gap + delta),
			"Shift-drag constrains both icons and Shift-arrow nudges them by ten pixels")
	editor._save()
	var saved := GuiLayout.read(editor.layout_path)
	check(saved.result_offsets == editor.layout.result_offsets and not editor.unsaved, "A group move saves every member")
	inspector.reset.pressed.emit()
	check(editor.layout.result_offsets.is_empty(), "Reset restores all selected elements")
	await result_key(KEY_A, false, true)
	check(canvas.selected_parts.size() == screen.PART_NAMES.size(), "Select all includes the result separators")
	await mouse_event_at(start, true)
	await mouse_event_at(start, false)
	check(canvas.selected_parts.is_empty() and not inspector.details.visible, "Clicking empty space clears the group")
	var rank := screen.part_rect(&"rank").get_center()
	var award := screen.part_rect(&"achievement").get_center()
	pick(editor.result_variant, RhythmSession.Achievement.NONE)
	var center := to_window * canvas.part_bounds(&"rank").get_center()
	await mouse_event_at(center, true)
	await mouse_event_at(center, false)
	await result_key(KEY_A, false, true)
	check(canvas.selected_parts.size() == screen.PART_NAMES.size() and not canvas.part_bounds(&"achievement").has_area(),
			"Select all includes the hidden award without putting a box over empty space")
	await mouse_event_at(center, true)
	await mouse_event_at(center + Vector2(0, 27), true, true)
	await mouse_event_at(center + Vector2(0, 27), false)
	pick(editor.result_variant, RhythmSession.Achievement.ALL_PERFECT)
	var movement := screen.part_rect(&"rank").get_center() - rank
	check(movement.y > 0 and (screen.part_rect(&"achievement").get_center() - award).is_equal_approx(movement),
			"Moving the entire ordinary layout preserves the gap between the rank and a later achievement")
	pick(editor.result_variant, RhythmSession.Achievement.NONE)
	var moved_left := to_window * canvas.part_bounds(&"restart_icon").get_center()
	await mouse_event_at(moved_left, true, false, false, true)
	await mouse_event_at(moved_left, false)
	check(not canvas.selected_parts.has(&"achievement"), "A partial selection never includes an invisible award")
	await result_key(KEY_A, false, true)
	inspector.reset.pressed.emit()
	check(editor.layout.result_offsets.is_empty(), "Resetting the entire ordinary layout also restores the award")
	await result_key(KEY_ESCAPE)
	pick(editor.result_variant, RhythmSession.Achievement.FULL_COMBO)


func check_nameplates(menu: FrontMenu, points: float, tracking: float, weight: int, zoom_percent: int = 8) -> void:
	var tag := TextServerManager.get_primary_interface().name_to_tag("wght")
	var matched := 0
	for row in menu.dial._labels.size():
		var label: Label = menu.dial._labels[row]
		if not label.visible:
			continue
		var slot := menu.dial._first_slot() + row
		var zoom := 1.0 + zoom_percent / 100.0 * menu.dial._focus_weight(slot - menu.dial._phase)
		var font := label.get_theme_font("font") as FontVariation
		var size_px := label.get_theme_font_size("font_size") * label.scale.y
		if is_equal_approx(size_px, points * GuiLayout.PIXELS_PER_POINT * zoom) and is_equal_approx(font.spacing_glyph * label.scale.x, tracking * zoom) and font.variation_opentype[tag] == weight:
			matched += 1
	check(matched == mini(menu.dial.MAX_VISIBLE, menu.tracks.size()) and matched > 0, "Nameplates use %.1f pt, tracking %.1f px and weight %d with %d%% center enlargement at phase %.3f" % [points, tracking, weight, zoom_percent, menu.dial._phase])


func check_dial_preview(editor: GuiEditor, zoom_percent: int) -> void:
	var menu := editor.title_preview
	var dial := menu.dial
	var start_phase := dial._phase
	var next := posmod(dial.selected + 1, menu.tracks.size())
	var was_dirty := editor.unsaved
	var arrivals: Array[int] = []
	var on_settled := func(index: int) -> void: arrivals.append(index)
	dial.settled.connect(on_settled)
	check_nameplates(menu, 13.5, 1.0, 325, zoom_percent)
	editor.dial_preview_button.pressed.emit()
	var snap := dial._snap
	check(snap != null and dial.selected == next, "Preview starts the real dial's next-song animation at %d%%" % zoom_percent)
	if snap != null:
		snap.custom_step(0.045)
		check(dial._phase > start_phase and dial._phase < start_phase + 1.0 and arrivals.is_empty(), "The dial travels between the two songs before settling")
		check_nameplates(menu, 13.5, 1.0, 325, zoom_percent)
		snap.custom_step(0.5)
	await create_timer(0.24).timeout
	check(arrivals == [next] and dial._snap == null and is_equal_approx(dial._phase, next), "One button press settles once and holds on the next song")
	check(editor.preview_song.selected == next and menu.selected_track == next and menu._preview_dwell.is_stopped() and editor.unsaved == was_dirty, "Preview updates the selected song without playing audio or editing the layout")
	check_nameplates(menu, 13.5, 1.0, 325, zoom_percent)
	dial.settled.disconnect(on_settled)


func check_song_rank(editor: GuiEditor) -> void:
	var menu := editor.title_preview
	await process_frame
	var center := menu.rank_art.get_global_rect().get_center()
	var point := editor.preview_frame.get_global_transform_with_canvas() * center
	await mouse_event_at(point, true)
	await mouse_event_at(point, false)
	check(editor.rank_settings.is_visible_in_tree(), "Clicking the miniature rank opens its inspector")
	var position := menu.record_accuracy.global_position
	var original_size := menu.rank_art.size
	for choice in editor.rank_choices.get_buttons():
		await mouse_event_at(choice.get_global_rect().get_center(), true)
		await mouse_event_at(choice.get_global_rect().get_center(), false)
		check(choice.button_pressed and menu.record_rank == choice.accessibility_name.left(1) and not editor.unsaved,
				"Previewing %s selects its grade without editing records or settings" % choice.accessibility_name)
	editor.size_sliders.song_rank_scale_percent.value = 150
	await process_frame
	check(menu.rank_art.size.is_equal_approx(original_size * 1.5) and menu.rank_art.get_global_rect().get_center().distance_to(center) < 1.0
			and menu.record_accuracy.global_position == position, "The rank grows around its center without moving the accuracy")
	editor.size_spins.song_rank_scale_percent.value = 125
	editor._save()
	check(GuiLayout.read(layout_path).song_rank_scale_percent == 125 and not editor.unsaved, "Saving persists the song rank size")
	editor.reset_button.pressed.emit()
	check(menu.rank_art.size == original_size and editor.layout.dial_title_zoom_percent == 30, "Rank reset restores only the rank size")
	editor._save()
	editor.song_sections.current_tab = 0


func check_record_settings(editor: GuiEditor) -> void:
	var menu := editor.title_preview
	var heading := menu.record_heading
	var grade := menu.record_rank
	var point := editor.preview_frame.get_global_transform_with_canvas() * heading.get_global_rect().get_center()
	await mouse_event_at(point, true)
	await mouse_event_at(point, false)
	check(editor.record_settings.is_visible_in_tree() and heading.achievement == RhythmSession.Achievement.FULL_COMBO
			and heading.neon.visible and not editor.unsaved, "Clicking BEST RECORD starts a full-combo preview without editing the layout")
	var sweep: SpinBox = editor.size_spins.song_sweep_seconds
	var slider: HSlider = editor.size_sliders.song_sweep_seconds
	for control: Range in [sweep, slider]:
		check(control.is_visible_in_tree() and control.min_value == 0.1 and control.max_value == 10.0
				and control.step == 0.01 and is_equal_approx(control.value, 1.92), "Sweep controls support hundredths of a second")
	slider.value = 0.96
	check(is_equal_approx(sweep.value, 0.96) and editor.unsaved
			and is_equal_approx(heading.neon.material.get_shader_parameter("sweep_rate"), 2.0),
			"Halving the duration doubles the full-combo sweep speed")
	sweep.value = 1.92
	pick(editor.record_variant, 1)
	check(heading.achievement == RhythmSession.Achievement.ALL_PERFECT and menu.record_accuracy.text == "100.0%"
			and not editor.unsaved, "All-perfect preview uses its own sample without dirtying the layout")
	editor.size_sliders.song_achievement_seconds.value = 1.2
	editor.size_spins.song_best_record_seconds.value = 0.8
	editor.size_sliders.song_record_fade_seconds.value = 0
	check(is_equal_approx(slider.value, 1.92) and editor.sweep_hint.text.contains("1.2"),
			"A short hold shows the fitted sweep duration without overwriting the requested time")
	sweep.value = 0.73
	check(is_equal_approx(slider.value, 0.73) and not editor.sweep_hint.text.contains("1.2"),
			"Typing a shorter sweep updates the slider and clears the fitted-time hint")
	check(is_equal_approx(editor.size_spins.song_achievement_seconds.value, 1.2)
			and is_equal_approx(editor.size_sliders.song_best_record_seconds.value, 0.8)
			and editor.unsaved, "Both hold times update independently in tenths")
	heading._process(1.21)
	check(not heading.neon.visible and heading.self_modulate.a == 1.0, "Zero fade switches immediately to BEST RECORD")
	heading._process(0.8)
	check(heading.neon.visible and heading.self_modulate.a == 0.0, "Zero fade switches back at the next period")
	editor.size_spins.song_record_fade_seconds.value = 0.7
	editor._save()
	var saved := GuiLayout.read(layout_path)
	check(saved.song_record_fade_seconds == 0.7 and saved.song_best_record_seconds == 0.8
			and saved.song_achievement_seconds == 1.2 and saved.song_sweep_seconds == 0.73,
			"All four record times survive reopening the layout")
	heading._process(1.7)
	check(heading.self_modulate.a > 0.0 and heading.self_modulate.a < 1.0, "The preview uses the edited transition time")
	editor.reset_button.pressed.emit()
	check(heading.neon.visible and editor.layout.song_best_record_seconds == 2.0 and editor.layout.song_achievement_seconds == 3.0
			and editor.layout.song_record_fade_seconds == 0.5 and editor.layout.song_sweep_seconds == 1.92
			and editor.layout.dial_title_zoom_percent == 30, "Resetting the record tab restores only its durations and restarts the preview")
	editor._save()
	editor.song_sections.current_tab = 0
	check(menu.record_rank == grade and not heading.neon.visible and not editor.unsaved,
			"Leaving the record tab restores the selected rank and stops the sample animation")


func check_level_size(editor: GuiEditor) -> void:
	var dial := editor.title_preview.dial
	var bounds := dial.diamond_rect(dial.selected)
	var point := editor.preview_frame.get_global_transform_with_canvas() * dial.get_global_transform_with_canvas() * bounds.get_center()
	await mouse_event_at(point, true)
	await mouse_event_at(point, false)
	check(editor.level_settings.is_visible_in_tree() and not editor.unsaved, "Clicking a difficulty diamond opens the number size inspector")
	for button in editor.level_choices.get_buttons():
		await mouse_event_at(button.get_global_rect().get_center(), true)
		await mouse_event_at(button.get_global_rect().get_center(), false)
		check(button.button_pressed and dial.preview_level == button.text.to_int() and not editor.unsaved,
				"Previewing %s leaves the layout unchanged" % button.text)
	var slider: HSlider = editor.size_sliders.dial_level_scale_percent
	var field: SpinBox = editor.size_spins.dial_level_scale_percent
	slider.value = 125
	check(is_equal_approx(dial._level_scale, 1.25) and field.value == 125 and dial.diamond_rect(dial.selected) == bounds
			and editor.unsaved, "The slider scales the numbers without moving or resizing the diamond")
	field.value = 80
	editor._save()
	check(GuiLayout.read(layout_path).dial_level_scale_percent == 80 and slider.value == 80 and not editor.unsaved, "Saving persists the typed difficulty size")
	editor.reset_button.pressed.emit()
	check(slider.value == 100 and dial._level_scale == 1.0 and editor.layout.dial_title_zoom_percent == 30, "Reset restores only the difficulty size")
	editor._save()
	editor.song_sections.current_tab = 0
	check(dial.preview_level == 0 and not editor.unsaved, "Leaving the inspector restores real chart levels")


func check_cover_shade(menu: FrontMenu, percent: int) -> void:
	for layer: TextureRect in [menu.cover, menu.previous_cover]:
		check(is_equal_approx(layer.material.get_shader_parameter("shade_strength"), percent / 100.0),
				"Both sides of a cover transition use the same %d%% shade" % percent)


func check_song_settings(editor: GuiEditor) -> void:
	pick(editor.screen_select, GuiEditor.Screen.SONG_SELECT)
	var menu := editor.title_preview
	var title := menu.song_title_label
	check(menu.visible and menu.screen == "songs" and editor.song_settings.visible and not editor.tempo_row.visible, "The song editor shows the game library and its own inspector")
	check(editor.preview_song.item_count == menu.tracks.size() and editor.preview_song.item_count > 0, "The preview selector contains the real songs")
	var short_index := 0
	for i in range(menu.tracks.size()):
		if str(menu.tracks[i].title).length() < str(menu.tracks[short_index].title).length():
			short_index = i
	pick(editor.preview_song, short_index)
	check(menu.selected_track == short_index and title.text == menu.tracks[short_index].title and not editor.unsaved, "Choosing a preview song changes the title without editing the layout")
	check(not menu.song_preview_enabled and menu._preview_dwell.is_stopped(), "Browsing the editor library leaves preview audio idle")
	await check_song_rank(editor)
	await check_record_settings(editor)
	await check_level_size(editor)
	check(not editor.dial_preview_button.is_visible_in_tree(), "Dial playback belongs to the nameplate tab")
	editor.song_sections.current_tab = 1
	var zoom_field: SpinBox = editor.size_spins.dial_title_zoom_percent
	var zoom_slider: HSlider = editor.size_sliders.dial_title_zoom_percent
	for control: Range in [zoom_field, zoom_slider]:
		check(control.is_visible_in_tree() and control.min_value == 0 and control.max_value == 30 and control.step == 1, "Both enlargement controls use one-percent steps from 0 to 30")
	check(editor.dial_preview_button.is_visible_in_tree() and not editor.dial_preview_button.disabled, "The nameplate tab offers an enabled preview for a multi-song library")
	pick(editor.preview_song, menu.tracks.size() - 1)
	await check_dial_preview(editor, 30)
	zoom_slider.value = 0
	check(zoom_field.value == 0 and editor.unsaved and not editor.save_button.disabled, "Zero zoom synchronizes the numeric input and marks the edit as unsaved")
	await check_dial_preview(editor, 0)
	zoom_field.value = 30
	check(zoom_slider.value == 30 and not editor.unsaved, "Returning to the saved zoom clears the pending edit")
	editor.reset_button.pressed.emit()
	check(zoom_field.value == 8 and zoom_slider.value == 8 and editor.unsaved and GuiLayout.read(layout_path).dial_title_zoom_percent == 30, "Reset previews 8% while the saved resource retains 30%")
	await check_dial_preview(editor, 8)
	editor.save_button.pressed.emit()
	pick(editor.preview_song, short_index)
	editor.song_sections.current_tab = 0
	var shade_slider: HSlider = editor.size_sliders.song_shade_percent
	var shade_field: SpinBox = editor.size_spins.song_shade_percent
	for control: Range in [shade_slider, shade_field]:
		check(control.is_visible_in_tree() and control.min_value == 0 and control.max_value == 100 and control.step == 1
				and control.value == 30, "Song info offers a 0–100% cover shade in one-percent steps, initially 30%")
	shade_slider.value = 0
	check(shade_field.value == 0 and editor.unsaved, "Removing the shade updates the numeric field")
	check_cover_shade(menu, 0)
	shade_field.value = 100
	check(shade_slider.value == 100, "Typing the maximum shade updates the slider")
	check_cover_shade(menu, 100)
	shade_field.value = 30
	check(not editor.unsaved, "Returning the shade to its saved value clears the pending edit")
	var bpm_position := menu.song_metadata.position
	var header_stroke: Variant = menu.library_header.material.get_shader_parameter("stroke_scale")
	var tag := TextServerManager.get_primary_interface().name_to_tag("wght")
	for key in ["song_title_size_pt", "dial_title_size_pt", "song_title_spacing", "dial_title_spacing"]:
		check(is_equal_approx(editor.size_spins[key].step, 0.1) and is_equal_approx(editor.size_sliders[key].step, 0.1), "The field and slider both support tenths for " + key)
	var size_input: LineEdit = editor.size_spins.song_title_size_pt.get_line_edit()
	size_input.grab_focus()
	size_input.select_all()
	for digit in "23.4":
		var key := InputEventKey.new()
		key.keycode = OS.find_keycode_from_string(digit)
		key.unicode = digit.unicode_at(0)
		for pressed in [true, false]:
			key.pressed = pressed
			Input.parse_input_event(key)
			await process_frame
	check(size_input.text == "23.4" and not editor.save_button.disabled, "Typing a decimal point size enables Save before pressing Enter")
	editor.save_button.pressed.emit()
	check(is_equal_approx(GuiLayout.read(layout_path).song_title_size_pt, 23.4) and not editor.unsaved, "A single save commits a freshly typed fractional title size")
	size_input.select_all()
	size_input.insert_text_at_caret("23.5")
	var cancel := InputEventKey.new()
	cancel.keycode = KEY_ESCAPE
	for pressed in [true, false]:
		cancel.pressed = pressed
		Input.parse_input_event(cancel)
		await process_frame
	check(not editor.unsaved and is_equal_approx(editor.layout.song_title_size_pt, 23.4), "Cancelling a typed number restores the saved status immediately")
	size_input.release_focus()
	editor.reset_button.pressed.emit()
	editor.save_button.pressed.emit()
	editor.size_sliders.song_title_weight.value = 730
	shade_slider.value = 37
	editor.size_spins.song_title_size_pt.value = 26.9
	var size_at_26_9 := title.get_theme_font_size("font_size") * title.scale.y
	editor.size_sliders.song_title_size_pt.value = 27.0
	var size_at_27 := title.get_theme_font_size("font_size") * title.scale.y
	check(is_equal_approx(size_at_27 - size_at_26_9, 0.1 * 4.0 / 3.0), "A tenth-point step changes the rendered information title size")
	editor.size_sliders.song_title_spacing.value = 1.2
	var width_before: float = title.get_theme_font("font").get_string_size("Electric Dreams", HORIZONTAL_ALIGNMENT_LEFT, -1, title.get_theme_font_size("font_size")).x * title.scale.x
	editor.size_sliders.song_title_spacing.value = 1.3
	editor.size_spins.song_rule_thickness_percent.value = 310
	var face := title.get_theme_font("font") as FontVariation
	var fallback := face.fallbacks[0] as FontVariation
	var fitted_size := title.get_theme_font_size("font_size")
	var width_after := face.get_string_size("Electric Dreams", HORIZONTAL_ALIGNMENT_LEFT, -1, fitted_size).x * title.scale.x
	check(width_after > width_before + 1.0 and width_after < width_before + 1.6, "A tenth-pixel step changes the shaped width of a fourteen-character title")
	check(face.variation_opentype[tag] == 730 and fallback.variation_opentype[tag] == 730 and is_equal_approx(face.spacing_glyph * title.scale.x, 1.3) and is_equal_approx(fallback.spacing_glyph * title.scale.x, 1.3), "Latin and CJK titles both preview the selected weight and fractional spacing")
	check(fitted_size * title.scale.y >= 33 and fitted_size * title.scale.y <= 36.001 and editor.size_spins.song_title_weight.value == 730 and editor.size_sliders.song_rule_thickness_percent.value == 310, "Numeric and slider edits stay synchronized and update the fitted title size")
	check_nameplates(menu, 13.5, 1.0, 325)
	editor.song_sections.current_tab = 1
	check(editor.size_spins.dial_title_size_pt.is_visible_in_tree() and not editor.size_spins.song_title_size_pt.is_visible_in_tree(), "The nameplate tab exposes only its typography controls")
	editor.size_spins.dial_title_weight.value = 650
	editor.size_spins.dial_title_size_pt.value = 16.2
	editor.size_sliders.dial_title_spacing.value = 0.7
	check_nameplates(menu, 16.2, 0.7, 650)
	editor.size_sliders.dial_title_size_pt.value = 16.3
	editor.size_spins.dial_title_spacing.value = 0.8
	check_nameplates(menu, 16.3, 0.8, 650)
	editor.size_sliders.dial_title_zoom_percent.value = 21
	check_nameplates(menu, 16.3, 0.8, 650, 21)
	check(is_equal_approx(title.get_theme_font_size("font_size") * title.scale.y, size_at_27) and is_equal_approx(editor.layout.song_title_spacing, 1.3) and editor.layout.song_title_weight == 730, "Nameplate edits leave the information title size, tracking and weight intact")
	pick(editor.preview_song, (short_index + 1) % menu.tracks.size())
	check_cover_shade(menu, 37)
	check_nameplates(menu, 16.3, 0.8, 650, 21)
	face = title.get_theme_font("font") as FontVariation
	check(is_equal_approx(face.spacing_glyph * title.scale.x, 1.3) and face.variation_opentype[tag] == 730, "Switching songs keeps the shared information title settings")
	pick(editor.preview_song, short_index)
	check(is_equal_approx(menu.song_rule.material.get_shader_parameter("stroke_scale"), 3.1) and menu.song_metadata.position == bpm_position, "Changing the divider thickness keeps the metadata aligned")
	check(menu.library_header.material.get_shader_parameter("stroke_scale") == header_stroke, "Song divider thickness leaves the top header rule independent")
	pick(editor.screen_select, GuiEditor.Screen.TITLE)
	pick(editor.screen_select, GuiEditor.Screen.SONG_SELECT)
	check(menu.selected_track == short_index and editor.unsaved and is_equal_approx(GuiLayout.read(layout_path).song_title_size_pt, 20.3), "Changing editor pages preserves the pending settings and preview song")
	editor.save_button.pressed.emit()
	var game := FrontMenu.new()
	game.gui_layout_path = layout_path
	game.title_music_enabled = false
	game.start_in_library = true
	game.song_preview_enabled = false
	root.add_child(game)
	game.dial.select_index(short_index, false)
	check_cover_shade(game, 37)
	var game_face := game.song_title_label.get_theme_font("font") as FontVariation
	check(game_face.variation_opentype[tag] == 730 and is_equal_approx(game_face.spacing_glyph * game.song_title_label.scale.x, 1.3) and game.song_title_label.get_theme_font_size("font_size") == fitted_size and is_equal_approx(game.song_rule.material.get_shader_parameter("stroke_scale"), 3.1), "A newly opened game reads all four saved song settings")
	check_nameplates(game, 16.3, 0.8, 650, 21)
	editor.reset_button.pressed.emit()
	check_nameplates(menu, 13.5, 1.0, 325)
	check_cover_shade(menu, 37)
	check(editor.layout.song_title_weight == 730 and is_equal_approx(editor.layout.song_title_size_pt, 27.0), "Resetting nameplates preserves the saved information title style")
	editor.song_sections.current_tab = 0
	editor.reset_button.pressed.emit()
	check_cover_shade(menu, 30)
	check(shade_slider.value == 30 and shade_field.value == 30 and GuiLayout.read(layout_path).song_shade_percent == 37,
			"Resetting song info restores the preview shade but waits for Save to change the game")
	check(editor.layout.song_title_weight == 280 and is_equal_approx(editor.layout.song_title_size_pt, 20.3) and editor.layout.song_title_spacing == 1 and editor.layout.song_rule_thickness_percent == 100, "The song page restores the information title and divider defaults")
	check_nameplates(menu, 13.5, 1.0, 325)
	check(is_equal_approx(GuiLayout.read(layout_path).song_title_size_pt, 27.0) and is_equal_approx(GuiLayout.read(layout_path).dial_title_size_pt, 16.3) and editor.unsaved, "Restoring both groups of defaults waits for Save")
	editor.save_button.pressed.emit()
	game._reload_layout()
	check_cover_shade(game, 30)
	check_nameplates(game, 13.5, 1.0, 325)
	check(game.song_title_label.get_theme_font_size("font_size") == title.get_theme_font_size("font_size") and is_equal_approx(game.song_rule.material.get_shader_parameter("stroke_scale"), 1.0), "Reloading the layout refreshes the currently selected song")
	game.queue_free()
	pick(editor.screen_select, GuiEditor.Screen.GAME)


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
