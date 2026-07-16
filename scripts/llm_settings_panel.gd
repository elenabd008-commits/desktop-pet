extends CanvasLayer
## LLM settings overlay (OpenAI-compatible endpoint).

signal closed
signal ui_blocking_changed(blocking: bool)

@onready var _dim: ColorRect = $Dim
@onready var _panel: PanelContainer = $Center/Panel
@onready var _enabled: CheckButton = $Center/Panel/Margin/VBox/Enabled
@onready var _base_url: LineEdit = $Center/Panel/Margin/VBox/BaseURL
@onready var _api_key: LineEdit = $Center/Panel/Margin/VBox/ApiKey
@onready var _model: LineEdit = $Center/Panel/Margin/VBox/Model
@onready var _temperature: SpinBox = $Center/Panel/Margin/VBox/TempRow/Temperature
@onready var _max_tokens: SpinBox = $Center/Panel/Margin/VBox/TokenRow/MaxTokens
@onready var _system_prompt: TextEdit = $Center/Panel/Margin/VBox/SystemPrompt
@onready var _status: Label = $Center/Panel/Margin/VBox/Status
@onready var _btn_test: Button = $Center/Panel/Margin/VBox/Actions/Test
@onready var _btn_save: Button = $Center/Panel/Margin/VBox/Actions/Save
@onready var _btn_close: Button = $Center/Panel/Margin/VBox/Actions/Close
@onready var _btn_ollama: Button = $Center/Panel/Margin/VBox/PresetRow/PresetOllama
@onready var _btn_lm: Button = $Center/Panel/Margin/VBox/PresetRow/PresetLMStudio
@onready var _btn_openai: Button = $Center/Panel/Margin/VBox/PresetRow/PresetOpenAI


func _ready() -> void:
	visible = false
	layer = 20
	add_to_group("llm_settings_panel")
	_style_widgets()
	_wire_buttons()
	PetLLM.reply_received.connect(_on_reply)
	PetLLM.request_failed.connect(_on_fail)


func _wire_buttons() -> void:
	# Connect in code so presses work even if scene connections were lost.
	_btn_test.pressed.connect(_on_test)
	_btn_save.pressed.connect(_on_save)
	_btn_close.pressed.connect(_on_close)
	_btn_ollama.pressed.connect(_on_preset_ollama)
	_btn_lm.pressed.connect(_on_preset_lmstudio)
	_btn_openai.pressed.connect(_on_preset_openai)
	_dim.gui_input.connect(_on_dim_gui_input)


func _on_dim_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		# Only close when clicking the dim itself, not when a child ate the event.
		close_panel()


func open_panel() -> void:
	PetLLM.reload_config()
	_load_into_form()
	visible = true
	# Windows layered windows ignore clicks on low-alpha pixels — force opaque modal.
	_dim.color = Color(0.14, 0.18, 0.17, 1.0)
	ui_blocking_changed.emit(true)
	# Guarantee OS hit-testing for the whole client area.
	DisplayServer.window_set_mouse_passthrough(PackedVector2Array())
	_base_url.grab_focus()


func close_panel() -> void:
	if not visible:
		return
	visible = false
	_dim.color = Color(0.12, 0.16, 0.15, 0.35)
	ui_blocking_changed.emit(false)
	closed.emit()


func is_open() -> bool:
	return visible


func _style_widgets() -> void:
	var panel_sb := StyleBoxFlat.new()
	panel_sb.bg_color = Color(0.96, 0.97, 0.95, 1.0)
	panel_sb.corner_radius_top_left = 12
	panel_sb.corner_radius_top_right = 12
	panel_sb.corner_radius_bottom_left = 12
	panel_sb.corner_radius_bottom_right = 12
	panel_sb.content_margin_left = 4
	panel_sb.content_margin_right = 4
	panel_sb.content_margin_top = 4
	panel_sb.content_margin_bottom = 4
	panel_sb.border_width_left = 1
	panel_sb.border_width_top = 1
	panel_sb.border_width_right = 1
	panel_sb.border_width_bottom = 1
	panel_sb.border_color = Color(0.35, 0.55, 0.52, 1.0)
	_panel.add_theme_stylebox_override("panel", panel_sb)

	var btn_sb := _make_button_style(Color(0.32, 0.55, 0.5, 1.0))
	var btn_hover := _make_button_style(Color(0.28, 0.48, 0.44, 1.0))
	var btn_pressed := _make_button_style(Color(0.22, 0.4, 0.37, 1.0))
	for btn in [_btn_test, _btn_save, _btn_close, _btn_ollama, _btn_lm, _btn_openai]:
		btn.add_theme_stylebox_override("normal", btn_sb)
		btn.add_theme_stylebox_override("hover", btn_hover)
		btn.add_theme_stylebox_override("pressed", btn_pressed)
		btn.add_theme_color_override("font_color", Color(0.98, 0.99, 0.97, 1.0))
		btn.add_theme_color_override("font_hover_color", Color(1, 1, 1, 1))
		btn.add_theme_color_override("font_pressed_color", Color(1, 1, 1, 1))
		btn.mouse_filter = Control.MOUSE_FILTER_STOP

	_apply_text_colors()


func _apply_text_colors() -> void:
	## Labels default to the theme's white font — unreadable on the light panel.
	const DARK := Color(0.14, 0.19, 0.18, 1.0)
	const MUTED := Color(0.38, 0.44, 0.42, 1.0)

	var vbox: VBoxContainer = $Center/Panel/Margin/VBox
	for label: Label in _find_all_labels(vbox):
		if label == _status:
			continue
		label.add_theme_color_override("font_color", DARK)
	($Center/Panel/Margin/VBox/Hint as Label).add_theme_color_override("font_color", MUTED)

	_enabled.add_theme_color_override("font_color", DARK)
	_enabled.add_theme_color_override("font_pressed_color", DARK)
	_enabled.add_theme_color_override("font_hover_color", DARK)
	_enabled.add_theme_color_override("font_hover_pressed_color", DARK)
	_enabled.add_theme_color_override("font_focus_color", DARK)

	# Inputs: light field with dark text so they match the panel.
	var field_sb := StyleBoxFlat.new()
	field_sb.bg_color = Color(1, 1, 1, 1)
	field_sb.border_width_left = 1
	field_sb.border_width_top = 1
	field_sb.border_width_right = 1
	field_sb.border_width_bottom = 1
	field_sb.border_color = Color(0.72, 0.78, 0.76, 1.0)
	field_sb.corner_radius_top_left = 6
	field_sb.corner_radius_top_right = 6
	field_sb.corner_radius_bottom_left = 6
	field_sb.corner_radius_bottom_right = 6
	field_sb.content_margin_left = 8
	field_sb.content_margin_right = 8
	field_sb.content_margin_top = 6
	field_sb.content_margin_bottom = 6

	for line: LineEdit in [_base_url, _api_key, _model]:
		line.add_theme_stylebox_override("normal", field_sb)
		line.add_theme_stylebox_override("focus", field_sb)
		line.add_theme_color_override("font_color", DARK)
		line.add_theme_color_override("caret_color", DARK)
		line.add_theme_color_override("font_placeholder_color", MUTED)

	_system_prompt.add_theme_stylebox_override("normal", field_sb)
	_system_prompt.add_theme_stylebox_override("focus", field_sb)
	_system_prompt.add_theme_color_override("font_color", DARK)
	_system_prompt.add_theme_color_override("caret_color", DARK)

	for spin: SpinBox in [_temperature, _max_tokens]:
		var line := spin.get_line_edit()
		line.add_theme_color_override("font_color", DARK)
		line.add_theme_color_override("caret_color", DARK)
		line.add_theme_stylebox_override("normal", field_sb)
		line.add_theme_stylebox_override("focus", field_sb)


func _find_all_labels(root: Node) -> Array[Label]:
	var out: Array[Label] = []
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is Label:
			out.append(n)
		for c in n.get_children():
			stack.append(c)
	return out


func _make_button_style(bg: Color) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.corner_radius_top_left = 8
	sb.corner_radius_top_right = 8
	sb.corner_radius_bottom_left = 8
	sb.corner_radius_bottom_right = 8
	sb.content_margin_left = 10
	sb.content_margin_right = 10
	sb.content_margin_top = 8
	sb.content_margin_bottom = 8
	return sb


func _config_path_display() -> String:
	return ProjectSettings.globalize_path(LLMConfig.CONFIG_PATH)


func _load_into_form() -> void:
	var c := PetLLM.config
	_enabled.button_pressed = c.enabled
	_base_url.text = c.base_url
	_api_key.text = c.api_key
	_api_key.secret = true
	_model.text = c.model
	_temperature.value = c.temperature
	_max_tokens.value = c.max_tokens
	_system_prompt.text = c.system_prompt
	_status.text = "配置文件：%s" % _config_path_display()


func _apply_form_to_config() -> void:
	var c := PetLLM.config
	c.enabled = _enabled.button_pressed
	c.base_url = _base_url.text.strip_edges()
	c.api_key = _api_key.text.strip_edges()
	c.model = _model.text.strip_edges()
	c.temperature = float(_temperature.value)
	c.max_tokens = int(_max_tokens.value)
	c.system_prompt = _system_prompt.text.strip_edges()
	c.normalize()


func _on_preset_ollama() -> void:
	PetLLM.config.apply_preset("ollama")
	_load_into_form()
	_status.text = "已填入 Ollama 预设（需本机 ollama serve）"


func _on_preset_lmstudio() -> void:
	PetLLM.config.apply_preset("lmstudio")
	_load_into_form()
	_status.text = "已填入 LM Studio 预设（需开启 Local Server）"


func _on_preset_openai() -> void:
	PetLLM.config.apply_preset("openai")
	_load_into_form()
	_status.text = "已填入 OpenAI 预设（需填写 API Key）"


func _on_save() -> void:
	_apply_form_to_config()
	var err := PetLLM.save_config()
	if err == OK:
		_status.text = "已保存到\n%s" % _config_path_display()
	else:
		_status.text = "保存失败（错误码 %s）\n%s" % [err, _config_path_display()]


func _on_test() -> void:
	_apply_form_to_config()
	# Persist current form so a successful test isn't lost if user forgets Save.
	PetLLM.save_config()
	_status.text = "测试中…（%s）" % PetLLM.config.model
	PetLLM.test_connection()


func _process(_delta: float) -> void:
	if not visible or not PetLLM.is_busy():
		return
	var waited := int(PetLLM.busy_seconds())
	if waited >= 3:
		_status.text = "测试中… %d 秒（首次加载大模型可能要 1-2 分钟）" % waited


func _on_reply(text: String) -> void:
	if not visible:
		return
	_status.text = "连通成功：%s" % text.left(80)


func _on_fail(message: String) -> void:
	if not visible:
		return
	_status.text = message


func _on_close() -> void:
	close_panel()


func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		close_panel()
		get_viewport().set_input_as_handled()
