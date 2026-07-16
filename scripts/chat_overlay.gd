extends CanvasLayer
## Chat input + speech bubble over the pet.

signal ui_blocking_changed(blocking: bool)

const BUBBLE_SHOW_SEC := 8.0

@onready var _root: Control = $Root
@onready var _bubble: PanelContainer = $Root/Bubble
@onready var _bubble_label: Label = $Root/Bubble/Margin/Label
@onready var _input_row: HBoxContainer = $Root/InputRow
@onready var _line: LineEdit = $Root/InputRow/Line
@onready var _send: Button = $Root/InputRow/Send

var _hide_bubble_at := 0.0
var _composer_open := false


func _ready() -> void:
	layer = 10
	_composer_open = false
	_input_row.visible = false
	_bubble.visible = false
	_style_widgets()
	PetLLM.reply_received.connect(_on_reply)
	PetLLM.request_failed.connect(_on_fail)
	_send.pressed.connect(_submit)
	_line.text_submitted.connect(func(_t: String) -> void: _submit())


func _process(_delta: float) -> void:
	if not _bubble.visible:
		return
	# Keep the waiting bubble alive while a request is in flight (cold model
	# loads can take over a minute) and show elapsed time.
	if PetLLM.is_busy():
		_hide_bubble_at = Time.get_ticks_msec() * 0.001 + BUBBLE_SHOW_SEC
		var waited := int(PetLLM.busy_seconds())
		if waited >= 3:
			_bubble_label.text = "思考中… %d 秒" % waited
		return
	if Time.get_ticks_msec() * 0.001 >= _hide_bubble_at:
		_bubble.visible = false


func open_composer() -> void:
	_composer_open = true
	_input_row.visible = true
	ui_blocking_changed.emit(true)
	DisplayServer.window_set_mouse_passthrough(PackedVector2Array())
	_line.grab_focus()
	if not PetLLM.is_ready_to_chat():
		show_bubble("先在托盘打开「LLM 设置」配置接口")


func close_composer() -> void:
	_composer_open = false
	_input_row.visible = false
	_line.release_focus()
	ui_blocking_changed.emit(false)


func is_composer_open() -> bool:
	return _composer_open


func show_bubble(text: String) -> void:
	var t := text.strip_edges()
	if t.is_empty():
		return
	_bubble_label.text = t
	_bubble.visible = true
	_hide_bubble_at = Time.get_ticks_msec() * 0.001 + BUBBLE_SHOW_SEC


func _style_widgets() -> void:
	const DARK := Color(0.14, 0.19, 0.18, 1.0)
	const MUTED := Color(0.42, 0.48, 0.46, 1.0)

	var bubble_sb := StyleBoxFlat.new()
	bubble_sb.bg_color = Color(0.98, 0.99, 0.97, 1.0)
	bubble_sb.corner_radius_top_left = 14
	bubble_sb.corner_radius_top_right = 14
	bubble_sb.corner_radius_bottom_left = 14
	bubble_sb.corner_radius_bottom_right = 4
	bubble_sb.content_margin_left = 12
	bubble_sb.content_margin_right = 12
	bubble_sb.content_margin_top = 10
	bubble_sb.content_margin_bottom = 10
	bubble_sb.border_width_left = 1
	bubble_sb.border_width_top = 1
	bubble_sb.border_width_right = 1
	bubble_sb.border_width_bottom = 1
	bubble_sb.border_color = Color(0.32, 0.55, 0.5, 1.0)
	_bubble.add_theme_stylebox_override("panel", bubble_sb)
	_bubble_label.add_theme_color_override("font_color", DARK)
	_bubble_label.add_theme_font_size_override("font_size", 15)

	var input_sb := StyleBoxFlat.new()
	input_sb.bg_color = Color(1, 1, 1, 1)
	input_sb.corner_radius_top_left = 10
	input_sb.corner_radius_top_right = 10
	input_sb.corner_radius_bottom_left = 10
	input_sb.corner_radius_bottom_right = 10
	input_sb.content_margin_left = 10
	input_sb.content_margin_right = 10
	input_sb.content_margin_top = 8
	input_sb.content_margin_bottom = 8
	input_sb.border_width_left = 1
	input_sb.border_width_top = 1
	input_sb.border_width_right = 1
	input_sb.border_width_bottom = 1
	input_sb.border_color = Color(0.72, 0.78, 0.76, 1.0)
	_line.add_theme_stylebox_override("normal", input_sb)
	_line.add_theme_stylebox_override("focus", input_sb)
	# Theme default font is white — invisible on the light field.
	_line.add_theme_color_override("font_color", DARK)
	_line.add_theme_color_override("caret_color", DARK)
	_line.add_theme_color_override("font_placeholder_color", MUTED)

	var send_sb := StyleBoxFlat.new()
	send_sb.bg_color = Color(0.32, 0.55, 0.5, 1.0)
	send_sb.corner_radius_top_left = 8
	send_sb.corner_radius_top_right = 8
	send_sb.corner_radius_bottom_left = 8
	send_sb.corner_radius_bottom_right = 8
	send_sb.content_margin_left = 12
	send_sb.content_margin_right = 12
	send_sb.content_margin_top = 8
	send_sb.content_margin_bottom = 8
	_send.add_theme_stylebox_override("normal", send_sb)
	_send.add_theme_color_override("font_color", Color(1, 1, 1, 1))
	_send.mouse_filter = Control.MOUSE_FILTER_STOP
	_line.mouse_filter = Control.MOUSE_FILTER_STOP
	_input_row.mouse_filter = Control.MOUSE_FILTER_STOP



func _submit() -> void:
	var text := _line.text.strip_edges()
	if text.is_empty():
		return
	_line.clear()
	show_bubble("…")
	if not PetLLM.chat(text):
		return


func _on_reply(text: String) -> void:
	# Settings panel owns test replies while it is visible.
	var settings := get_tree().get_first_node_in_group("llm_settings_panel")
	if settings and settings.visible and not _composer_open:
		return
	show_bubble(text)


func _on_fail(message: String) -> void:
	var settings := get_tree().get_first_node_in_group("llm_settings_panel")
	if settings and settings.visible and not _composer_open:
		return
	show_bubble(message)


func _unhandled_input(event: InputEvent) -> void:
	if not _composer_open:
		return
	if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		close_composer()
		get_viewport().set_input_as_handled()
