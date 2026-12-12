extends VBoxContainer

const EditCanvas = preload("res://scripts/ui/result_edit_canvas.gd")
var canvas: EditCanvas
var parts := OptionButton.new()
var details := VBoxContainer.new()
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
	var hint := AppStyle.label("미리보기에서 요소를 선택하고 드래그하세요. Shift로 가로·세로를 고정하고 방향키로 1px씩 옮길 수 있습니다.", 13, AppStyle.MUTED)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(hint)
	add_child(details)
	details.add_theme_constant_override("separation", 12)
	var row := HBoxContainer.new()
	details.add_child(row)
	size_caption.size_flags_horizontal = SIZE_EXPAND_FILL
	size_caption.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(size_caption)
	size_spin.suffix = "px"
	size_spin.step = 1
	size_spin.custom_minimum_size = Vector2(112, 40)
	size_spin.value_changed.connect(canvas.resize_selected)
	size_spin.get_line_edit().text_changed.connect(func(_draft: String): pending_edit.emit())
	row.add_child(size_spin)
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
	details.visible = not part.is_empty()
	parts.select(canvas.ResultScreen.PART_NAMES.keys().find(part) + 1)
	if not details.visible:
		return
	var base := canvas.screen.default_part_size(part)
	# Changing a SpinBox range can itself change the value and emit a signal.
	size_spin.set_block_signals(true)
	size_spin.min_value = ceilf(base * 0.5)
	size_spin.max_value = base * 2.0
	size_spin.value = canvas.screen.part_size(part)
	size_spin.set_block_signals(false)
	size_caption.text = "랭크 크기" if part == &"rank" else "글자 크기"
	size_spin.accessibility_name = size_caption.text
	reflection.visible = part == &"rank"
	reflection.set_pressed_no_signal(canvas.layout.result_rank_reflection)
	var offset: Vector2 = canvas.layout.result_offsets.get(part, Vector2.ZERO)
	coordinates.text = "기본 위치에서   X %+.0f   Y %+.0f" % [offset.x, offset.y]
	reset.disabled = offset.is_zero_approx() and is_equal_approx(size_spin.value, base) and (not reflection.visible or reflection.button_pressed)
