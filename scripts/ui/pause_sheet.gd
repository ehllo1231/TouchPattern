extends Control

const ActionButton = preload("res://scripts/ui/pause_action.gd")
const PANEL_SHADER = preload("res://scripts/ui/pause_glass.gdshader")
const PANEL_WIDTH := 394.0
const PANEL_SHADOW_MARGIN := 32.0
const COMPACT_HEIGHT := 560.0
const TALL_HEIGHT := 622.0
# Centers as fractions of the panel, independent of the full-screen game behind it.
const HEADING_Y := 0.105
const SONG_Y := 0.174
const RESUME_Y := 0.395
const SECONDARY_Y := 0.684
const SETTINGS_Y := 0.897
const RESUME_TARGET := Vector2(170, 181)
const SECONDARY_TARGET := Vector2(110, 124)
const SETTINGS_TARGET := Vector2(76, 76)
const FOCUS_SECTOR_SLOPE := 1.43 # tan(55 degrees) from the pressed direction

var actions := Control.new()
var settings_view := Control.new()
var options_scroller := ScrollContainer.new()
var resume_button := ActionButton.new()
var restart_button := ActionButton.new()
var select_button := ActionButton.new()
var settings_button := ActionButton.new()
var back_button := Button.new()
var title_label := AppStyle.label("", 23, Color("cbd0e0"))
var _heading := AppStyle.label("PAUSED", 24, Color("f6f6fd"))
var _settings_heading := AppStyle.label("소리 · 타이밍 설정", 26, Color("eeeaf3"))
var _panel := ColorRect.new()
var _panel_material := ShaderMaterial.new()
var _available := Vector2(540, 960)
var _contacts: Dictionary[int, bool] = {}
var _layout: GuiLayout
var _part_bounds: Dictionary[StringName, Rect2] = {}
var _part_targets: Dictionary[StringName, Rect2] = {}


func _init() -> void:
	name = "PauseSheet"
	mouse_filter = Control.MOUSE_FILTER_STOP
	_panel.name = "NavyPanel"
	_panel_material.shader = PANEL_SHADER
	_panel_material.set_shader_parameter("shadow_margin", PANEL_SHADOW_MARGIN)
	_panel.material = _panel_material
	_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_panel)
	add_child(actions)
	add_child(settings_view)
	actions.mouse_filter = Control.MOUSE_FILTER_IGNORE
	settings_view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	settings_view.hide()
	actions.visibility_changed.connect(_on_actions_visibility_changed)
	settings_view.visibility_changed.connect(func(): back_button.disabled = not settings_view.is_visible_in_tree())

	var heading_face := AppStyle.game_font(305, 14)
	heading_face.variation_transform = Transform2D.IDENTITY.scaled(Vector2(1.10, 1.0))
	_heading.label_settings = AppStyle.neon_label_settings(
		heading_face, 24, Color("f8f7ff"), Color(0.75, 0.64, 1.0, 0.40))
	_heading.oversampling_with_scale = CanvasItem.OVERSAMPLING_WITH_SCALE_ENABLED
	title_label.add_theme_font_override("font", AppStyle.game_font(365, 2))
	title_label.oversampling_with_scale = CanvasItem.OVERSAMPLING_WITH_SCALE_ENABLED
	title_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	title_label.max_lines_visible = 2
	title_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	for label in [_heading, title_label]:
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		actions.add_child(label)
	title_label.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	for button in [resume_button, restart_button, select_button, settings_button]:
		actions.add_child(button)
	resume_button.configure("resume")
	restart_button.configure("restart")
	select_button.configure("select")
	settings_button.configure("settings")

	_settings_heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_settings_heading.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	settings_view.add_child(_settings_heading)
	options_scroller.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	options_scroller.follow_focus = true
	settings_view.add_child(options_scroller)
	back_button.text = "돌아가기"
	back_button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	back_button.add_theme_font_size_override("font_size", 19)
	for state in ["normal", "hover", "pressed", "focus"]:
		var border := Color("777380") if state != "normal" else Color("45434d")
		back_button.add_theme_stylebox_override(state, AppStyle.box(Color(0.12, 0.12, 0.15, 0.5), 4, border))
	settings_view.add_child(back_button)


func _input(event: InputEvent) -> void:
	if not event is InputEventScreenTouch or not actions.is_visible_in_tree():
		return
	if event.pressed and not event.canceled:
		_contacts[event.index] = true
	else:
		_contacts.erase(event.index)
	# A second finger can produce a mouse-up for the first button. Cancel the
	# ambiguous gesture before the GUI sees it, and wait for both fingers to lift.
	if _contacts.size() > 1:
		_set_actions_disabled(true)
	if resume_button.disabled:
		get_viewport().set_input_as_handled()
		if _contacts.is_empty():
			_set_actions_disabled(false)


func _on_actions_visibility_changed() -> void:
	_contacts.clear()
	# Hiding a pressed Godot button releases its mouse capture. Disable the
	# actions before their visibility propagates so that release cannot select one.
	_set_actions_disabled(not actions.is_visible_in_tree())


func _set_actions_disabled(blocked: bool) -> void:
	for button in [resume_button, restart_button, select_button, settings_button]:
		button.disabled = blocked


func present(song_title: String, has_select: bool) -> void:
	title_label.text = song_title
	select_button.visible = has_select
	show_options(false)


func _stock_focus_neighbors() -> void:
	var right := select_button if select_button.visible else restart_button
	for button in [resume_button, restart_button, select_button, settings_button]:
		for side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
			button.set_focus_neighbor(side, NodePath())
	resume_button.focus_neighbor_bottom = resume_button.get_path_to(restart_button)
	resume_button.focus_neighbor_left = resume_button.focus_neighbor_bottom
	resume_button.focus_neighbor_right = resume_button.get_path_to(right)
	for button in [restart_button, select_button]:
		button.focus_neighbor_top = button.get_path_to(resume_button)
		button.focus_neighbor_bottom = button.get_path_to(settings_button)
	restart_button.focus_neighbor_right = restart_button.get_path_to(right)
	select_button.focus_neighbor_left = select_button.get_path_to(restart_button)
	settings_button.focus_neighbor_left = settings_button.get_path_to(restart_button)
	settings_button.focus_neighbor_top = settings_button.focus_neighbor_left
	settings_button.focus_neighbor_right = settings_button.get_path_to(right)


func _update_focus_neighbors(moved_icons: bool) -> void:
	if not moved_icons:
		_stock_focus_neighbors()
		return
	# Local panel coordinates share the screen axes. An action's visible focus mark
	# follows its icon, even when the caption or original Button rectangle is elsewhere.
	var centers := {
		resume_button: resume_button.position + resume_button.icon_center_in_target(),
		settings_button: settings_button.position + settings_button.icon_center_in_target(),
		restart_button: part_rect(&"restart_icon").get_center()
	}
	if select_button.visible:
		centers[select_button] = part_rect(&"select_icon").get_center()
	for button: ActionButton in centers:
		for side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
			var direction: Vector2 = [Vector2.LEFT, Vector2.UP, Vector2.RIGHT, Vector2.DOWN][side]
			var nearest := button
			var best_score := INF
			var nearest_in_sector := false
			for other: ActionButton in centers:
				var delta: Vector2 = centers[other] - centers[button]
				var forward := delta.dot(direction)
				var sideways := absf(delta.cross(direction))
				# A few pixels of staggering do not make a whole row a vertical neighbor.
				if forward <= maxf(2.0, sideways * 0.12):
					continue
				var in_sector := sideways <= forward * FOCUS_SECTOR_SLOPE
				# Search nearby icons in the key's sector before considering more oblique ones.
				# A distant perfectly centered control must not win over the intervening row.
				var score := delta.length() + sideways * 0.5
				if (in_sector and not nearest_in_sector) or (in_sector == nearest_in_sector and score < best_score):
					nearest_in_sector = in_sector
					best_score = score
					nearest = other
			# Point at self at an outer edge so Godot cannot use the old Button rect to wrap.
			button.set_focus_neighbor(side, button.get_path_to(nearest))


func show_options(open: bool) -> void:
	actions.visible = not open
	settings_view.visible = open
	options_scroller.scroll_vertical = 0
	fit(_available)


func fit(available: Vector2) -> void:
	_available = available
	var wide := clampf((available.x - 540.0) / 420.0, 0.0, 1.0)
	scale = Vector2.ONE * lerpf(1.0, 1.20, wide)
	if settings_view.visible:
		size = Vector2(lerpf(454.0, 576.0, wide), 752.0)
	else:
		var height := clampf(available.y * 0.64 / scale.y, COMPACT_HEIGHT, TALL_HEIGHT)
		size = Vector2(lerpf(PANEL_WIDTH, PANEL_WIDTH + 24.0, wide), height)
	position = (Vector2(540, 960) - size * scale) * 0.5
	_layout_contents()


func _layout_contents() -> void:
	var middle := size.x * 0.5
	_panel.position = -Vector2.ONE * PANEL_SHADOW_MARGIN
	_panel.size = size + Vector2.ONE * PANEL_SHADOW_MARGIN * 2.0
	_panel_material.set_shader_parameter("panel_size", size)
	actions.size = size
	settings_view.size = size
	_place(_heading, 20, size.y * HEADING_Y - 23, size.x - 40, 46)
	# Leave a second line below the song without moving the heading or the primary ring.
	var line_height := title_label.get_line_height()
	_place(title_label, 24, size.y * SONG_Y - line_height * 0.5, size.x - 48, line_height * 2 + 6)
	_place_action(resume_button, Vector2(middle, size.y * RESUME_Y), RESUME_TARGET)
	var split := size.x * 0.183 if select_button.visible else 0.0
	_place_action(restart_button, Vector2(middle - split, size.y * SECONDARY_Y), SECONDARY_TARGET)
	_place_action(select_button, Vector2(middle + split, size.y * SECONDARY_Y), SECONDARY_TARGET)
	_place_action(settings_button, Vector2(middle, size.y * SETTINGS_Y), SETTINGS_TARGET)
	_layout_parts()
	_place(_settings_heading, 22, 26, size.x - 44, 62)
	_place(options_scroller, 25, 106, size.x - 50, size.y - 228)
	_place(back_button, middle - 78, size.y - 98, 156, 75)


func _place_action(button: ActionButton, center: Vector2, target: Vector2) -> void:
	button.size = target
	button.position = center - button.icon_center_in_target()


func apply_gui_layout(layout: GuiLayout) -> void:
	_layout = layout
	if restart_button.size.x > 0.0:
		_layout_parts()


func _part_button(part: StringName) -> ActionButton:
	return restart_button if part.begins_with("restart") else select_button


func _base_part_rect(part: StringName) -> Rect2:
	var button := _part_button(part)
	var bounds := button.base_part_rect(part.ends_with("text"), _layout.pause_scale(part) / 100.0)
	return Rect2(button.position + bounds.position, bounds.size)


func part_rect(part: StringName) -> Rect2:
	return _part_bounds.get(part, Rect2())


func clamp_part_offset(part: StringName, requested: Vector2) -> Vector2:
	return _clamp_offset(_base_part_rect(part), requested)


func _clamp_offset(base: Rect2, requested: Vector2) -> Vector2:
	var inset := Vector2(5, 5)
	return requested.clamp(inset - base.position, size - inset - base.end)


func _layout_parts() -> void:
	if _layout == null:
		_stock_focus_neighbors()
		return
	var customized := false
	var moved_icons := false
	for part in GuiLayout.PAUSE_PARTS:
		var button := _part_button(part)
		var is_text := part.ends_with("text")
		var factor := _layout.pause_scale(part) / 100.0
		var bounds := _base_part_rect(part)
		var offset := _clamp_offset(bounds, _layout.pause_offset(part))
		bounds.position += offset
		_part_bounds[part] = bounds
		button.set_part_layout(is_text, factor, offset)
		if not is_text and button.visible and not offset.is_zero_approx():
			moved_icons = true
		customized = customized or not offset.is_zero_approx() or not is_equal_approx(factor, 1.0)
		# Split the original button's padding between its symbol and caption.
		var target := button.get_rect()
		var split := target.size.y * 0.60
		if is_text:
			target.position.y += split
			target.size.y -= split
		else:
			target.size.y = split
		target.position += offset
		_part_targets[part] = target.merge(bounds.grow(5.0))
	for button in [resume_button, restart_button, select_button, settings_button]:
		button.hit_owner = _action_at if customized else Callable()
	_update_focus_neighbors(moved_icons)


# Use visible ink first when the padded touch targets of two repositioned parts overlap.
func _action_at(point: Vector2) -> ActionButton:
	# The central play mark and the little gear remain operable if a dragged part covers them.
	for fixed: ActionButton in [settings_button, resume_button]:
		var center := fixed.position + fixed.icon_center_in_target()
		if point.distance_squared_to(center) <= 12.0 * 12.0:
			return fixed
	var nearest: ActionButton
	var distance := INF
	for part in GuiLayout.PAUSE_PARTS:
		var button := _part_button(part)
		if not button.visible or not _part_targets[part].has_point(point):
			continue
		var bounds := part_rect(part)
		var separation := point.distance_squared_to(point.clamp(bounds.position, bounds.end))
		if separation <= distance:
			nearest = button
			distance = separation
	if distance == 0.0:
		return nearest
	for button in [settings_button, resume_button]:
		if button.get_rect().has_point(point):
			return button
	return nearest


func _place(control: Control, x: float, y: float, width: float, height: float) -> void:
	control.position = Vector2(x, y)
	control.size = Vector2(width, height)
