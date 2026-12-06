# ============================================================
# CameraController.gd  —  Smooth Action Follow Camera
# ============================================================
# Smoothly follows the player at a crisp integer 2.0x pixel-art zoom
# with level-bound clamping, horizontal look-ahead, and damped shake.
# ============================================================

extends Camera2D
class_name CameraController

@export var follow_speed: float = 8.0
@export var zoom_level: float = 2.0
@export var look_ahead_amount: float = 48.0
@export var sensitivity: float = 1.0
@export var enable_smoothing: bool = true

var target: Node2D = null
var _bounds: Rect2 = Rect2()
var _shake_intensity: float = 0.0
var _shake_duration: float = 0.0
var _shake_timer: float = 0.0
var _current_look_ahead: float = 0.0
var _rng := RandomNumberGenerator.new()

func _ready() -> void:
	top_level = false
	_rng.randomize()
	position_smoothing_enabled = enable_smoothing
	position_smoothing_speed = follow_speed * clampf(sensitivity, 0.4, 2.5)
	offset = Vector2.ZERO
	zoom = Vector2(zoom_level, zoom_level)

func _process(delta: float) -> void:
	# Subtle velocity-based horizontal look-ahead
	var desired_ahead: float = 0.0
	if target and "velocity" in target:
		var vx: float = float(target.get("velocity").x)
		if absf(vx) > 20.0:
			desired_ahead = signf(vx) * look_ahead_amount * clampf(sensitivity, 0.25, 2.0)
	_current_look_ahead = lerpf(_current_look_ahead, desired_ahead, clampf(delta * 4.5, 0.0, 1.0))

	# Damped screen shake
	var shake_offset := Vector2.ZERO
	if _shake_timer > 0.0 and _shake_duration > 0.0:
		_shake_timer = maxf(0.0, _shake_timer - delta)
		var falloff: float = _shake_timer / _shake_duration
		var mag: float = _shake_intensity * falloff
		shake_offset = Vector2(
			_rng.randf_range(-mag, mag),
			_rng.randf_range(-mag, mag)
		)

	offset = Vector2(_current_look_ahead, -8.0) + shake_offset

func set_target(new_target: Node2D) -> void:
	target = new_target

func reset_camera_to_target() -> void:
	_current_look_ahead = 0.0
	_shake_timer = 0.0
	offset = Vector2(0.0, -8.0)
	if target:
		global_position = target.global_position
	reset_smoothing()

func set_level_bounds(bounds: Rect2) -> void:
	_bounds = bounds
	if bounds.size.x > 0 and bounds.size.y > 0:
		limit_left = int(bounds.position.x)
		limit_top = int(bounds.position.y)
		limit_right = int(bounds.position.x + bounds.size.x)
		limit_bottom = int(bounds.position.y + bounds.size.y)
		limit_smoothed = true

func fit_to_container(_level_width: int, _level_height: int, _tile_size: int = 32) -> void:
	zoom = Vector2(zoom_level, zoom_level)

func set_camera_sensitivity(sens: float) -> void:
	sensitivity = clampf(sens, 0.4, 2.5)
	position_smoothing_speed = follow_speed * sensitivity

func set_zoom_level(z: float) -> void:
	zoom_level = clampf(z, 1.5, 3.0)
	zoom = Vector2(zoom_level, zoom_level)

func trigger_shake(intensity: float, duration: float) -> void:
	if intensity <= 0.0 or duration <= 0.0:
		return
	if intensity >= _shake_intensity or _shake_timer <= 0.0:
		_shake_intensity = intensity
		_shake_duration = duration
		_shake_timer = duration

func get_visible_world_rect() -> Rect2:
	var vp_size := get_viewport_rect().size
	var cam_size := vp_size / zoom
	var cam_pos := get_screen_center_position() - cam_size / 2.0
	return Rect2(cam_pos, cam_size)
