extends Node3D
## Window chrome: transparency, always-on-top, drag, system tray, click-through.

const DRAG_THRESHOLD_PX := 6.0
## Windows flickers if passthrough polygons are pushed too often.
const PASSTHROUGH_INTERVAL_SEC := 0.35
const PASSTHROUGH_MOVE_EPS_PX := 6.0

enum MenuId {
	SHOW_HIDE = 1,
	ALWAYS_ON_TOP = 2,
	CLICK_THROUGH = 3,
	GREET = 4,
	CHAT = 5,
	LLM_SETTINGS = 6,
	QUIT = 99,
}

enum PassthroughMode {
	NONE, ## unset / unknown
	FULL_CAPTURE, ## empty polygon → whole window receives mouse
	REGION, ## custom polygon
}

var _dragging := false
var _press_screen := Vector2i.ZERO
var _press_window := Vector2i.ZERO
var _moved_enough := false
var _window_visible := true
var _always_on_top := true
## Off by default: safer on Windows transparent windows; enable from tray.
var _click_through := false
var _passthrough_accum := 0.0
var _ui_blocking := false
var _passthrough_mode: PassthroughMode = PassthroughMode.NONE
var _last_region := PackedVector2Array()
var _hidden_window_pos := Vector2i.ZERO

var _tray: StatusIndicator
var _tray_menu: PopupMenu

@onready var _pet: Node3D = $Pet
@onready var _chat: CanvasLayer = $ChatOverlay
@onready var _llm_settings: CanvasLayer = $LLMSettingsPanel


func _ready() -> void:
	get_tree().auto_accept_quit = false
	get_viewport().transparent_bg = true
	DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_TRANSPARENT, true)
	DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_ALWAYS_ON_TOP, _always_on_top)
	DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_BORDERLESS, true)

	DisplayServer.window_set_position(_default_window_position())

	_chat.ui_blocking_changed.connect(_on_ui_blocking_changed)
	_llm_settings.ui_blocking_changed.connect(_on_ui_blocking_changed)

	_setup_tray()
	# Start with full capture; region mode only when click-through is enabled.
	_set_full_capture()


func _process(delta: float) -> void:
	if not _window_visible or not _click_through or _dragging or _ui_blocking:
		return
	_passthrough_accum += delta
	if _passthrough_accum < PASSTHROUGH_INTERVAL_SEC:
		return
	_passthrough_accum = 0.0
	_apply_passthrough(false)


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		_hide_to_tray()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		if _llm_settings.is_open():
			_llm_settings.close_panel()
			return
		if _chat.is_composer_open():
			_chat.close_composer()
			return
		_hide_to_tray()
		return

	if _ui_blocking:
		return

	if event is InputEventMouseButton:
		_handle_mouse_button(event)
	elif event is InputEventMouseMotion:
		if _dragging:
			_handle_mouse_drag(event)
		elif _window_visible:
			_pet.note_pointer_activity()


func _on_ui_blocking_changed(_blocking: bool) -> void:
	_ui_blocking = _llm_settings.is_open() or _chat.is_composer_open()
	if _ui_blocking:
		# Always push empty polygon to OS — do not early-out on cached mode.
		_passthrough_mode = PassthroughMode.NONE
		_set_full_capture()
	else:
		_apply_passthrough(true)


func _setup_tray() -> void:
	_tray_menu = PopupMenu.new()
	_tray_menu.name = "TrayMenu"
	# Native tray menus are more reliable than embedding PopupMenu in a transparent 3D window.
	_tray_menu.prefer_native_menu = true
	add_child(_tray_menu)
	_tray_menu.add_item("显示 / 隐藏", MenuId.SHOW_HIDE)
	_tray_menu.add_check_item("窗口置顶", MenuId.ALWAYS_ON_TOP)
	_tray_menu.set_item_checked(_tray_menu.get_item_index(MenuId.ALWAYS_ON_TOP), _always_on_top)
	_tray_menu.add_check_item("点击穿透（仅角色可点）", MenuId.CLICK_THROUGH)
	_tray_menu.set_item_checked(_tray_menu.get_item_index(MenuId.CLICK_THROUGH), _click_through)
	_tray_menu.add_separator()
	_tray_menu.add_item("打个招呼", MenuId.GREET)
	_tray_menu.add_item("对话…", MenuId.CHAT)
	_tray_menu.add_item("LLM 设置…", MenuId.LLM_SETTINGS)
	_tray_menu.add_separator()
	_tray_menu.add_item("退出", MenuId.QUIT)
	_tray_menu.id_pressed.connect(_on_tray_menu_id_pressed)

	_tray = StatusIndicator.new()
	_tray.name = "StatusIndicator"
	_tray.tooltip = "Desktop Pet — 右键打开菜单"
	_tray.visible = true
	var icon: Texture2D = load("res://assets/tray_icon.png") as Texture2D
	if icon:
		_tray.icon = icon
	else:
		push_warning("Tray icon missing: res://assets/tray_icon.png")
	add_child(_tray)
	# Assign after both nodes are in the tree (deferred is safer on Windows).
	call_deferred("_bind_tray_menu")


func _bind_tray_menu() -> void:
	if _tray == null or _tray_menu == null:
		return
	_tray.menu = _tray.get_path_to(_tray_menu)


func _on_tray_menu_id_pressed(id: int) -> void:
	match id:
		MenuId.SHOW_HIDE:
			if _window_visible:
				_hide_to_tray()
			else:
				_show_from_tray()
		MenuId.ALWAYS_ON_TOP:
			_always_on_top = not _always_on_top
			DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_ALWAYS_ON_TOP, _always_on_top)
			var idx := _tray_menu.get_item_index(MenuId.ALWAYS_ON_TOP)
			_tray_menu.set_item_checked(idx, _always_on_top)
		MenuId.CLICK_THROUGH:
			_click_through = not _click_through
			var ct_idx := _tray_menu.get_item_index(MenuId.CLICK_THROUGH)
			_tray_menu.set_item_checked(ct_idx, _click_through)
			_apply_passthrough(true)
		MenuId.GREET:
			if not _window_visible:
				_show_from_tray()
			_set_full_capture()
			_pet.react_to_click()
			# Restore region after the click animation settles.
			get_tree().create_timer(1.2).timeout.connect(func() -> void: _apply_passthrough(true))
		MenuId.CHAT:
			if not _window_visible:
				_show_from_tray()
			if _llm_settings.is_open():
				_llm_settings.close_panel()
			_chat.open_composer()
		MenuId.LLM_SETTINGS:
			if not _window_visible:
				_show_from_tray()
			if _chat.is_composer_open():
				_chat.close_composer()
			_llm_settings.open_panel()
		MenuId.QUIT:
			get_tree().quit()


func _hide_to_tray() -> void:
	if _llm_settings.is_open():
		_llm_settings.close_panel()
	if _chat.is_composer_open():
		_chat.close_composer()
	if not _window_visible:
		return
	_window_visible = false
	_set_full_capture()
	# Do NOT call Window.hide() — on Windows that often breaks StatusIndicator native menus.
	_hidden_window_pos = DisplayServer.window_get_position()
	DisplayServer.window_set_position(Vector2i(-10000, -10000))


func _default_window_position() -> Vector2i:
	## Bottom-right corner of the current screen's usable area.
	var screen := DisplayServer.screen_get_usable_rect(DisplayServer.window_get_current_screen())
	var size := DisplayServer.window_get_size()
	return Vector2i(
		screen.position.x + screen.size.x - size.x - 24,
		screen.position.y + screen.size.y - size.y - 48
	)


func _show_from_tray() -> void:
	_window_visible = true
	var screen := DisplayServer.screen_get_usable_rect(DisplayServer.window_get_current_screen())
	var size := DisplayServer.window_get_size()
	var pos := _hidden_window_pos
	if pos.x < -5000 or pos.y < -5000:
		pos = _default_window_position()
	pos.x = clampi(pos.x, screen.position.x, screen.position.x + maxi(screen.size.x - size.x, 0))
	pos.y = clampi(pos.y, screen.position.y, screen.position.y + maxi(screen.size.y - size.y, 0))
	DisplayServer.window_set_position(pos)
	get_window().show()
	DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_ALWAYS_ON_TOP, _always_on_top)
	DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_TRANSPARENT, true)
	_apply_passthrough(true)


func _handle_mouse_button(event: InputEventMouseButton) -> void:
	if event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
		_hide_to_tray()
		return

	if event.button_index != MOUSE_BUTTON_LEFT:
		return

	if event.pressed:
		_dragging = true
		_moved_enough = false
		_press_screen = DisplayServer.mouse_get_position()
		_press_window = DisplayServer.window_get_position()
		_pet.note_pointer_activity()
		# Full window capture while dragging so we don't lose the gesture mid-drag.
		_set_full_capture()
	else:
		if _dragging and not _moved_enough:
			_pet.react_to_click()
		_dragging = false
		_apply_passthrough(true)


func _handle_mouse_drag(_event: InputEventMouseMotion) -> void:
	var mouse := DisplayServer.mouse_get_position()
	var delta := Vector2(mouse - _press_screen)
	if not _moved_enough and delta.length() >= DRAG_THRESHOLD_PX:
		_moved_enough = true
	if _moved_enough:
		DisplayServer.window_set_position(_press_window + Vector2i(delta))


func _apply_passthrough(force: bool) -> void:
	if not _window_visible or not _click_through or _dragging or _ui_blocking:
		_set_full_capture()
		return

	# Stable screen-space capsule around the pet — avoids mesh AABB jitter from idle/look.
	var poly: PackedVector2Array = _pet.get_stable_clickable_polygon()
	if poly.size() < 3:
		_set_full_capture()
		return

	if not force and _passthrough_mode == PassthroughMode.REGION and _region_similar(poly, _last_region):
		return

	_last_region = poly
	_passthrough_mode = PassthroughMode.REGION
	DisplayServer.window_set_mouse_passthrough(poly)


func _set_full_capture() -> void:
	if _passthrough_mode == PassthroughMode.FULL_CAPTURE:
		return
	_passthrough_mode = PassthroughMode.FULL_CAPTURE
	_last_region = PackedVector2Array()
	# Empty region disables passthrough — entire window receives mouse again.
	DisplayServer.window_set_mouse_passthrough(PackedVector2Array())


func _region_similar(a: PackedVector2Array, b: PackedVector2Array) -> bool:
	if a.size() != b.size() or a.is_empty():
		return false
	for i in a.size():
		if a[i].distance_to(b[i]) > PASSTHROUGH_MOVE_EPS_PX:
			return false
	return true
