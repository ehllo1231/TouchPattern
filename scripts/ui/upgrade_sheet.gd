extends Control

signal dismissed(tap_position: Vector2, key: Key)

const Store = preload("res://scripts/store/rinner_store.gd")
const DESIGN := Vector2(540, 960)

var store: Store
var total: int
var canvas := Control.new()
var primary: Button
var restore: Button
var close: Button
var heading: Label
var detail: Label
var status: Label
var _opened_at := 0
var _fade: Tween
var _contacts := {}
var _tap := Vector2.INF
var _key := KEY_NONE
var _action_at_press := ""


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_force_pass_scroll_events = false
	var veil := ColorRect.new()
	veil.mouse_filter = Control.MOUSE_FILTER_IGNORE
	veil.material = ShaderMaterial.new()
	veil.material.shader = preload("res://scripts/ui/upgrade_veil.gdshader")
	add_child(veil)
	veil.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	canvas.size = DESIGN
	canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	canvas.draw.connect(_art)
	add_child(canvas)
	resized.connect(_fit)
	_fit()
	close = _button("", 420, 140, 80, 80, dismiss)
	close.accessibility_name = "닫기"
	close.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	close.focus_entered.connect(close.queue_redraw)
	close.focus_exited.connect(close.queue_redraw)
	close.draw.connect(func() -> void:
		var ink := AppStyle.MINT if close.has_focus() else Color("e0e6ff")
		for s in [-1.0, 1.0]:
			close.draw_line(Vector2(40, 40) - Vector2(10, s * 10),
				Vector2(40, 40) + Vector2(10, s * 10), ink, 2.0, true)
	)
	var brand := _line("", 294, 48, 29)
	brand.text = "RINNER"
	brand.label_settings = AppStyle.neon_label_settings(AppStyle.display_font(360, 10),
			29, Color("f2f4ff"), Color("a392ff"))
	heading = _line("", 348, 44, 25, 530)
	detail = _line("", 422, 40, 21)
	_line("앞으로 추가되는 정규곡도 포함돼요.", 461, 36, 19, 380)
	_line("한 번 구매로 영구 이용  ·  뮤직팩 별도 판매", 502, 34, 19, 435, Color("d0d7ef"))
	primary = _button("", 83, 598, 374, 74, _confirm)
	primary.button_down.connect(func() -> void: _action_at_press = primary.text)
	primary.gui_input.connect(_track_confirmation)
	primary.add_theme_font_override("font", AppStyle.game_font(600))
	primary.add_theme_font_size_override("font_size", 22)
	for state in ["normal", "hover", "pressed", "disabled"]:
		var shade := Color("183337") if state != "pressed" else Color("286062")
		if state == "disabled":
			shade = Color("1d2236")
		var box := AppStyle.box(shade, 5, Color("6de5dc") if state != "disabled" else Color("555c78"))
		box.shadow_color = Color(0.25, 0.95, 0.90, 0.09)
		box.shadow_size = 12
		primary.add_theme_stylebox_override(state, box)
	primary.add_theme_stylebox_override("focus", AppStyle.box(Color.TRANSPARENT, 5, Color("defffb")))
	primary.add_theme_color_override("font_color", Color("a1fff4"))
	primary.add_theme_color_override("font_disabled_color", Color("c2c7df"))
	restore = _button("구매 복원", 150, 684, 240, 72, _restore)
	status = _line("", 541, 48, 19, 450, Color("caeaff"))
	store.changed.connect(_sync)
	hide()


func _fit() -> void:
	canvas.scale = Vector2.ONE * minf(size.x / DESIGN.x, size.y / DESIGN.y)
	canvas.position = (size - DESIGN * canvas.scale) * 0.5


func _track_confirmation(event: InputEvent) -> void:
	if event is InputEventScreenTouch or event is InputEventMouseButton:
		_tap = primary.get_global_transform_with_canvas() * event.position
		_key = KEY_NONE
	elif event is InputEventKey:
		_key = event.physical_keycode if event.physical_keycode else event.keycode
		_tap = Vector2.INF


func _input(event: InputEvent) -> void:
	if not visible or not event is InputEventScreenTouch:
		return
	if event.pressed and not event.canceled:
		_contacts[event.index] = true
	else:
		_contacts.erase(event.index)
	# Two fingers on different controls must never launch the purchase flow.
	# Cancel the first press and still let BaseButton receive the releases.
	if _contacts.size() > 1 or event.canceled:
		for button in [primary, restore, close]:
			button.disabled = true
		_action_at_press = ""
		close.disabled = false
		_sync()
		if event.pressed:
			get_viewport().set_input_as_handled()


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		_contacts.clear()
		_action_at_press = ""


func _line(value: String, y: int, height: int, pixels: int, weight := 425, ink := Color("edf0ff")) -> Label:
	var label := AppStyle.label(value, pixels, ink)
	label.add_theme_font_override("font", AppStyle.game_font(weight))
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.position = Vector2(0, y)
	label.size = Vector2(DESIGN.x, height)
	canvas.add_child(label)
	return label


func _button(value: String, x: int, y: int, w: int, h: int, action: Callable) -> Button:
	var button := AppStyle.button(value, action)
	button.position = Vector2(x, y)
	button.size = Vector2(w, h)
	button.focus_mode = Control.FOCUS_ALL
	button.add_theme_font_override("font", AppStyle.game_font(420))
	button.add_theme_font_size_override("font_size", 19)
	for state in ["normal", "hover", "pressed", "disabled"]:
		button.add_theme_stylebox_override(state, StyleBoxEmpty.new())
	canvas.add_child(button)
	return button


func _art() -> void:
	var center := Vector2(270, 250)
	for side in [-1, 1]:
		var color := Color("bba1ff") if side < 0 else Color("68ebe1")
		for i in 120:
			var at := center + Vector2(side * (63 + i), 0)
			canvas.draw_line(at, at + Vector2(side, 0), Color(color, 0.74 * (1.0 - i / 120.0)), 1.0)
		for radius in [35, 44]:
			var x := Vector2(side * radius, 0)
			var y := Vector2(0, radius)
			canvas.draw_polyline(PackedVector2Array([center - y, center + x, center + y]),
					Color(color, 0.84 if radius == 35 else 0.32), 1.3, true)
	var ink := Color("e3f9ff")
	if store.full:
		canvas.draw_polyline(PackedVector2Array([center + Vector2(-13, 0), center + Vector2(-4, 9),
				center + Vector2(14, -9)]), ink, 3, true)
	else:
		canvas.draw_arc(center + Vector2(0, -5), 8, PI, TAU, 32, ink, 2.5, true)
		canvas.draw_rect(Rect2(center + Vector2(-11, -4), Vector2(22, 15)), ink, false, 2.5, true)
		canvas.draw_circle(center + Vector2(0, 3.5), 2.2, ink, true, -1, true)


func open() -> void:
	_opened_at = Time.get_ticks_msec()
	_tap = Vector2.INF
	_key = KEY_NONE
	store.clear_feedback()
	show()
	_sync()
	close.grab_focus(false)
	if _fade:
		_fade.kill()
	modulate.a = 0.0
	_fade = create_tween()
	_fade.tween_property(self, "modulate:a", 1.0, 0.15)


func dismiss(from_primary := false) -> void:
	if visible:
		_contacts.clear()
		_action_at_press = ""
		primary.disabled = true
		restore.disabled = true
		hide()
		dismissed.emit(_tap if from_primary else Vector2.INF, _key if from_primary else KEY_NONE)


func _confirm() -> void:
	if not visible or Time.get_ticks_msec() - _opened_at < 300 or _action_at_press != primary.text:
		return
	if store.full:
		dismiss(true)
	elif store.price.is_empty():
		store.refresh()
	else:
		store.purchase()


func _restore() -> void:
	if visible and Time.get_ticks_msec() - _opened_at >= 300:
		store.refresh(true)


func _sync() -> void:
	if not visible:
		return
	canvas.queue_redraw()
	heading.text = "정식판이 열렸어요" if store.full else "정식판 업그레이드"
	detail.text = "정규곡 %d곡  ·  모든 난이도" % total
	status.text = store.message
	if store.preview and status.text.is_empty():
		status.text = "테스트용  ·  실제 청구 없이 종료 시 초기화"
	primary.disabled = not store.full and (store.busy or store.pending)
	restore.visible = not store.full
	restore.disabled = store.busy
	if store.full:
		primary.text = "곡 선택으로"
		primary.grab_focus(false)
	elif store.busy:
		primary.text = "확인 중…"
	elif store.pending:
		primary.text = "결제 대기 중"
	elif store.price.is_empty():
		primary.text = "다시 연결"
	else:
		primary.text = ("테스트 구매" if store.preview else "정식판 구매") + "   ·   " + store.price
