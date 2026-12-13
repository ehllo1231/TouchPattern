extends VBoxContainer

const EditCanvas = preload("res://scripts/ui/result_edit_canvas.gd")
var canvas: EditCanvas
var parts := OptionButton.new()
var details := VBoxContainer.new()
var size_row := HBoxContainer.new()
var size_caption := AppStyle.label("", 16)
var size_spin := SpinBox.new()
var reflection := CheckButton.new()
var coordinates := AppStyle.label("", 14, AppStyle.MUTED)
var reset: Button
signal pending_edit


func _ready() -> void:
	add_theme_constant_override("separation", 12)
	add_child(AppStyle.label("편집할 요소", 16))
	parts.add_item("요소 선택")
	parts.set_item_disabled(0, true)
	for part: StringName in canvas.ResultScreen.PART_NAMES:
		parts.add_item(canvas.ResultScreen.PART_NAMES[part])
		parts.set_item_metadata(parts.item_count - 1, part)
	parts.custom_minimum_size.y = 42
	parts.accessibility_name = "편집할 리절트 요소"
	parts.item_selected.connect(func(index: int) -> void:
		canvas.select(parts.get_item_metadata(index))
		canvas.grab_focus()
	)
	add_child(parts)
	var hint := AppStyle.label("빈 곳을 드래그해 여러 요소를 선택하세요.\nCtrl+클릭으로 하나씩 더하거나 빼세요.\nShift를 누른 채 끌면 축이 고정됩니다.\n방향키로 1px씩 옮길 수 있습니다.", 13, AppStyle.MUTED)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(hint)
	add_child(details)
	details.add_theme_constant_override("separation", 12)
	details.add_child(size_row)
	size_caption.size_flags_horizontal = SIZE_EXPAND_FILL
	size_caption.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	size_row.add_child(size_caption)
	size_spin.suffix = "px"
	size_spin.step = 1
	size_spin.custom_minimum_size = Vector2(112, 40)
	size_spin.value_changed.connect(canvas.resize_selected)
	size_spin.get_line_edit().text_changed.connect(func(_draft: String): pending_edit.emit())
	size_row.add_child(size_spin)
	details.add_child(coordinates)
	reflection.text = "랭크 반사 효과"
	reflection.toggled.connect(func(enabled: bool) -> void:
		canvas.layout.result_rank_reflection = enabled
		canvas.refresh()
	)
	details.add_child(reflection)
	reset = AppStyle.button("선택한 요소 기본값", canvas.reset_selected)
	details.add_child(reset)
	canvas.selection_changed.connect(sync)
	canvas.edited.connect(sync)
	details.hide()


func sync() -> void:
	var part := canvas.selected
	var count := canvas.selected_parts.size()
	var names := canvas.ResultScreen.PART_NAMES.keys()
	var badge := names.find(&"achievement") + 1
	parts.set_item_disabled(badge, not canvas.screen.part_rect(&"achievement").has_area())
	parts.set_item_text(0, "%d개 요소 선택" % count if count > 1 else "요소 선택")
	parts.select(names.find(part) + 1 if count == 1 else 0)
	details.visible = count > 0
	if not details.visible:
		return
	size_row.visible = count == 1
	reflection.visible = count == 1 and part == &"rank"
	reset.disabled = true
	for item in canvas.selected_parts:
		if canvas.layout.result_offsets.has(item) or canvas.layout.result_sizes.has(item) or (item == &"rank" and not canvas.layout.result_rank_reflection):
			reset.disabled = false
			break
	if count > 1:
		coordinates.text = "Ctrl+A 전체 선택   ·   Esc 선택 해제"
		if parts.is_item_disabled(badge) and canvas.selected_parts.has(&"achievement"):
			coordinates.text = "숨은 달성 문구도 함께 이동합니다."
		return
	var base := canvas.screen.default_part_size(part)
	# Changing a SpinBox range can itself change the value and emit a signal.
	size_spin.set_block_signals(true)
	size_spin.min_value = ceilf(base * 0.5)
	size_spin.max_value = canvas.screen.maximum_part_size(part)
	size_spin.value = canvas.screen.part_size(part)
	size_spin.set_block_signals(false)
	match part:
		&"rank": size_caption.text = "랭크 크기"
		&"restart_icon", &"select_icon": size_caption.text = "아이콘 너비"
		&"stats_rule", &"judgments_rule": size_caption.text = "구분선 길이"
		_: size_caption.text = "글자 크기"
	size_spin.accessibility_name = size_caption.text
	reflection.set_pressed_no_signal(canvas.layout.result_rank_reflection)
	var offset: Vector2 = canvas.layout.result_offsets.get(part, Vector2.ZERO)
	coordinates.text = "기본 위치에서   X %+.0f   Y %+.0f" % [offset.x, offset.y]
