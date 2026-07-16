extends Node3D
## Pet behaviour: character loading, idle/react/sleep animations, cursor look-at.
##
## Drop-in characters (first match wins):
##   assets/character/character.tscn  — any scene with an AnimationPlayer
##   assets/character/pet.glb / .gltf — glTF with animations
## Falls back to the built-in placeholder + tween bounce.

const CHARACTER_CANDIDATES := [
	"res://assets/character/character.tscn",
	"res://assets/character/pet.glb",
	"res://assets/character/pet.gltf",
]

const SLEEP_AFTER_SEC := 25.0
const LOOK_YAW_DEG := 26.0
const LOOK_PITCH_DEG := 9.0
const LOOK_SMOOTH := 6.0
const PASSTHROUGH_PAD_PX := 28.0

## Logical clip -> candidate names used by common packs (KayKit, Mixamo, custom).
const IDLE_ALIASES: Array[String] = ["idle", "Idle", "Unarmed_Idle", "2H_Melee_Idle"]
const REACT_ALIASES: Array[String] = ["react", "React", "Cheer", "Interact", "Jump_Full_Short", "jump", "Jump"]
const SLEEP_ENTER_ALIASES: Array[String] = ["Sit_Floor_Down", "Lie_Down"]
const SLEEP_LOOP_ALIASES: Array[String] = ["sleep", "Sleep", "Sit_Floor_Idle", "Lie_Idle"]
const SLEEP_EXIT_ALIASES: Array[String] = ["Sit_Floor_StandUp", "Lie_StandUp"]

enum Mood { AWAKE, SLEEPY }

@onready var _visual: Node3D = $Visual
@onready var _placeholder: Node3D = $Visual/Placeholder
@onready var _builtin_anim: AnimationPlayer = $AnimationPlayer
@onready var _mount: Node3D = $Visual/CharacterMount

var _busy := false
var _character_anim: AnimationPlayer
var _mood: Mood = Mood.AWAKE
var _idle_seconds := 0.0
var _look_yaw := 0.0
var _look_pitch := 0.0
var _base_visual_y := 0.0


func _ready() -> void:
	_base_visual_y = _visual.position.y
	_load_character()
	_play_idle()


func _process(delta: float) -> void:
	if _busy:
		return

	_idle_seconds += delta
	if _mood == Mood.AWAKE and _idle_seconds >= SLEEP_AFTER_SEC:
		_enter_sleep()

	_update_look(delta)


## Public API used by main.gd -------------------------------------------------

func react_to_click() -> void:
	if _busy:
		_idle_seconds = 0.0
		return
	_busy = true
	if _mood == Mood.SLEEPY:
		await _exit_sleep()
	_idle_seconds = 0.0
	await _play_react()
	_busy = false
	_play_idle()


func note_pointer_activity() -> void:
	## Called when the cursor moves over the pet (hover / drag start).
	_idle_seconds = 0.0
	if _mood == Mood.SLEEPY and not _busy:
		_busy = true
		await _exit_sleep()
		_busy = false
		_play_idle()


func get_stable_clickable_polygon() -> PackedVector2Array:
	## Screen-space hull around a fixed capsule at the pet root. Intentionally
	## ignores per-frame mesh AABB jitter so the Windows mouse-passthrough
	## region stays stable (frequent updates cause window flicker).
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return PackedVector2Array()

	var origin := global_position
	var samples: Array[Vector3] = [
		origin + Vector3(-0.55, 0.05, 0.0),
		origin + Vector3(0.55, 0.05, 0.0),
		origin + Vector3(-0.55, 1.55, 0.0),
		origin + Vector3(0.55, 1.55, 0.0),
		origin + Vector3(0.0, 0.05, 0.35),
		origin + Vector3(0.0, 1.55, 0.35),
		origin + Vector3(0.0, 0.8, -0.35),
	]

	var points := PackedVector2Array()
	for p in samples:
		if camera.is_position_behind(p):
			continue
		points.append(camera.unproject_position(p))

	if points.size() < 3:
		var center := get_viewport().get_visible_rect().size * Vector2(0.5, 0.58)
		return PackedVector2Array([
			center + Vector2(-90, -160),
			center + Vector2(90, -160),
			center + Vector2(110, 20),
			center + Vector2(0, 80),
			center + Vector2(-110, 20),
		])

	return _pad_polygon(_convex_hull_2d(points), PASSTHROUGH_PAD_PX)


## Character loading ----------------------------------------------------------

func _load_character() -> void:
	for path in CHARACTER_CANDIDATES:
		if not ResourceLoader.exists(path):
			continue
		var packed: Resource = load(path)
		if packed == null or not (packed is PackedScene):
			push_warning("Cannot load character: %s" % path)
			continue

		var instance: Node = (packed as PackedScene).instantiate()
		_mount.add_child(instance)
		_placeholder.visible = false
		_character_anim = _find_animation_player(instance)
		_make_loopable(IDLE_ALIASES)
		_make_loopable(SLEEP_LOOP_ALIASES)
		print("Loaded character: ", path)
		return

	print("No character found; using placeholder (see assets/character/README.md)")


func _find_animation_player(root: Node) -> AnimationPlayer:
	if root is AnimationPlayer:
		return root
	for child in root.get_children():
		var found := _find_animation_player(child)
		if found:
			return found
	return null


func _make_loopable(aliases: Array[String]) -> void:
	## glTF imports default to one-shot; idle/sleep loops must be set at runtime.
	if _character_anim == null:
		return
	var clip := _resolve_alias(_character_anim, aliases)
	if clip == "":
		return
	var anim := _character_anim.get_animation(clip)
	if anim:
		anim.loop_mode = Animation.LOOP_LINEAR


## Animation ------------------------------------------------------------------

func _active_anim() -> AnimationPlayer:
	return _character_anim if _character_anim else _builtin_anim


func _resolve_alias(player: AnimationPlayer, aliases: Array[String]) -> String:
	if player == null:
		return ""
	for alias in aliases:
		if player.has_animation(alias):
			return alias
		for anim_name in player.get_animation_list():
			var s := String(anim_name)
			if s.ends_with("/" + alias) or s.get_file() == alias:
				return s
	return ""


func _play_alias(aliases: Array[String], blend := 0.3) -> String:
	var player := _active_anim()
	var clip := _resolve_alias(player, aliases)
	if clip != "":
		player.play(clip, blend)
	return clip


func _play_idle() -> void:
	if _play_alias(IDLE_ALIASES) == "" and _builtin_anim.has_animation("idle"):
		_builtin_anim.play("idle")


func _play_react() -> void:
	var player := _active_anim()
	var clip := _resolve_alias(player, REACT_ALIASES)
	if clip != "":
		player.play(clip, 0.2)
		await player.animation_finished
	elif _builtin_anim.has_animation("react"):
		_builtin_anim.play("react")
		await _builtin_anim.animation_finished
	else:
		await _fallback_bounce()


func _fallback_bounce() -> void:
	var tween := create_tween()
	tween.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tween.tween_property(_visual, "position:y", _base_visual_y + 0.35, 0.18)
	tween.tween_property(_visual, "position:y", _base_visual_y, 0.28)
	await tween.finished


## Sleep ----------------------------------------------------------------------

func _enter_sleep() -> void:
	_mood = Mood.SLEEPY
	var player := _active_anim()
	var enter := _resolve_alias(player, SLEEP_ENTER_ALIASES)
	if enter != "":
		_busy = true
		player.play(enter, 0.3)
		await player.animation_finished
		_busy = false
		if _mood != Mood.SLEEPY:
			return
	if _play_alias(SLEEP_LOOP_ALIASES) == "":
		# No sleep clips (e.g. placeholder): slow the idle loop instead.
		_active_anim().speed_scale = 0.35


func _exit_sleep() -> void:
	_mood = Mood.AWAKE
	var player := _active_anim()
	player.speed_scale = 1.0
	var exit := _resolve_alias(player, SLEEP_EXIT_ALIASES)
	if exit != "":
		player.play(exit, 0.2)
		await player.animation_finished


## Cursor look-at -------------------------------------------------------------

func _update_look(delta: float) -> void:
	# Track the OS cursor (not viewport mouse) so it works during click-through.
	var win_pos := Vector2(DisplayServer.window_get_position())
	var win_size := Vector2(DisplayServer.window_get_size())
	var mouse := Vector2(DisplayServer.mouse_get_position()) - win_pos
	var center := win_size * 0.5
	var offset := (mouse - center) / Vector2(maxf(center.x, 1.0), maxf(center.y, 1.0))
	offset = offset.clamp(Vector2(-1, -1), Vector2(1, 1))

	var target_yaw := 0.0
	var target_pitch := 0.0
	if _mood == Mood.AWAKE:
		target_yaw = -offset.x * LOOK_YAW_DEG
		target_pitch = offset.y * LOOK_PITCH_DEG
	else:
		target_yaw = sin(Time.get_ticks_msec() * 0.0012) * 4.0
		target_pitch = 6.0

	var t := 1.0 - exp(-LOOK_SMOOTH * delta)
	_look_yaw = lerpf(_look_yaw, target_yaw, t)
	_look_pitch = lerpf(_look_pitch, target_pitch, t)
	# Rotate the Pet root, not Visual — AnimationPlayer owns Visual's transform.
	rotation_degrees = Vector3(_look_pitch, _look_yaw, 0.0)


## Geometry helpers -----------------------------------------------------------

func _convex_hull_2d(points: PackedVector2Array) -> PackedVector2Array:
	## Monotone chain, returns CCW hull.
	var pts: Array[Vector2] = []
	for p in points:
		pts.append(p)
	pts.sort_custom(func(a: Vector2, b: Vector2) -> bool:
		return a.x < b.x or (is_equal_approx(a.x, b.x) and a.y < b.y)
	)

	var unique: Array[Vector2] = []
	for p in pts:
		if unique.is_empty() or unique.back().distance_squared_to(p) > 0.25:
			unique.append(p)
	if unique.size() < 3:
		return PackedVector2Array(unique)

	var lower: Array[Vector2] = []
	for p in unique:
		while lower.size() >= 2 and _cross(lower[lower.size() - 2], lower[lower.size() - 1], p) <= 0.0:
			lower.pop_back()
		lower.append(p)

	var upper: Array[Vector2] = []
	for i in range(unique.size() - 1, -1, -1):
		var p: Vector2 = unique[i]
		while upper.size() >= 2 and _cross(upper[upper.size() - 2], upper[upper.size() - 1], p) <= 0.0:
			upper.pop_back()
		upper.append(p)

	lower.pop_back()
	upper.pop_back()
	var hull := PackedVector2Array()
	for p in lower:
		hull.append(p)
	for p in upper:
		hull.append(p)
	return hull


func _cross(o: Vector2, a: Vector2, b: Vector2) -> float:
	return (a.x - o.x) * (b.y - o.y) - (a.y - o.y) * (b.x - o.x)


func _pad_polygon(poly: PackedVector2Array, pad: float) -> PackedVector2Array:
	if poly.size() < 3 or pad <= 0.0:
		return poly
	var centroid := Vector2.ZERO
	for p in poly:
		centroid += p
	centroid /= float(poly.size())
	var out := PackedVector2Array()
	for p in poly:
		var dir := p - centroid
		out.append(p if dir.length_squared() < 0.001 else p + dir.normalized() * pad)
	return out
