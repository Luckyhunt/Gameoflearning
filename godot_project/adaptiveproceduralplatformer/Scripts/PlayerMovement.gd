# ============================================================
# PlayerMovement.gd  —  Responsive Movement & Physics Component
# ============================================================
# Handles: Gravity, Smooth Acceleration/Deceleration, Variable Jump,
# Coyote Time, Jump Buffering, Ice Friction, Bounce Pads, Hazards,
# and Slide-Collision Enemy Stomp / Side-Damage Detection.
# ============================================================

extends Node
class_name PlayerMovement

signal state_changed(new_state: PlayerEnums.MovementState)
signal ground_state_changed(new_state: PlayerEnums.GroundState)
signal jump_attempted()
signal jump_landed()

@export var move_speed: float = 180.0
@export var jump_velocity: float = -420.0
@export var gravity: float = 800.0
@export var bounce_velocity: float = -600.0
@export var ground_accel: float = 1800.0
@export var ground_decel: float = 2100.0
@export var air_accel: float = 1350.0
@export var air_decel: float = 750.0
@export var ice_friction: float = 0.93
@export var max_fall_speed: float = 680.0

@export var coyote_frames: int = 8
@export var jump_buffer_frames: int = 10

var _character: CharacterBody2D
var _tile_service: TileService

var _coyote_count: int = 0
var _jump_buffer_count: int = 0
var _current_state: PlayerEnums.MovementState = PlayerEnums.MovementState.IDLE
var _ground_state: PlayerEnums.GroundState = PlayerEnums.GroundState.AIR
var _was_in_air: bool = false
var _was_jump_key_down: bool = false
var _pre_slide_vy: float = 0.0
var _side_damage_cooldown: float = 0.0
var _hazard_cooldown: float = 0.0
var _level_bottom_y: float = 840.0
var _knockback_timer: float = 0.0

var _jumps_attempted: int = 0
var _jumps_landed: int = 0

func setup(character: CharacterBody2D, tile_service: TileService) -> void:
	_character = character
	_tile_service = tile_service

func set_level_bottom_y(bottom_y: float) -> void:
	_level_bottom_y = bottom_y

func apply_knockback(from_world_pos: Vector2, force_x: float = 160.0, force_y: float = -200.0) -> void:
	if _character == null:
		return
	var dir_x: float = signf(_character.global_position.x - from_world_pos.x)
	if dir_x == 0.0:
		dir_x = -1.0
	_character.velocity = Vector2(dir_x * force_x, force_y)
	_knockback_timer = 0.16

func update(delta: float) -> void:
	if _character == null:
		return
	if _knockback_timer > 0.0:
		_knockback_timer -= delta
	if _hazard_cooldown > 0.0:
		_hazard_cooldown -= delta

	_apply_gravity(delta)
	_handle_horizontal_movement(delta)
	_handle_jump_buffer()
	_execute_jump()

	_pre_slide_vy = _character.velocity.y
	_character.move_and_slide()

	_check_enemy_contacts(delta)
	_detect_floor_type()
	_check_fall_death()

func _apply_gravity(delta: float) -> void:
	if not _character.is_on_floor():
		_character.velocity.y = minf(_character.velocity.y + gravity * delta, max_fall_speed)
		_coyote_count -= 1
		_was_in_air = true
	else:
		if _was_in_air:
			_jumps_landed += 1
			emit_signal("jump_landed")
		_was_in_air = false
		_coyote_count = coyote_frames

func _handle_horizontal_movement(delta: float) -> void:
	var dir := Input.get_axis("move_left", "move_right")
	if dir == 0.0:
		dir = Input.get_axis("ui_left", "ui_right")

	if dir != 0.0:
		var sprite: Sprite2D = _character.get_node_or_null("Sprite2D") as Sprite2D
		if sprite != null:
			sprite.flip_h = (dir < 0.0)

	if _knockback_timer <= 0.0:
		var target_vx := dir * move_speed
		if _ground_state == PlayerEnums.GroundState.ICE and _character.is_on_floor():
			_character.velocity.x = lerpf(_character.velocity.x, target_vx, 1.0 - ice_friction)
		elif _character.is_on_floor():
			var rate := ground_accel if absf(target_vx) > 0.1 else ground_decel
			_character.velocity.x = move_toward(_character.velocity.x, target_vx, rate * delta)
		else:
			var rate := air_accel if absf(target_vx) > 0.1 else air_decel
			_character.velocity.x = move_toward(_character.velocity.x, target_vx, rate * delta)

	_update_movement_state(dir)

func _handle_jump_buffer() -> void:
	var is_jump_key_down := (
		(InputMap.has_action("jump") and Input.is_action_pressed("jump")) or
		(InputMap.has_action("move_up") and Input.is_action_pressed("move_up")) or
		Input.is_action_pressed("ui_accept") or
		Input.is_action_pressed("ui_up") or
		Input.is_key_pressed(KEY_W) or
		Input.is_key_pressed(KEY_UP) or
		Input.is_key_pressed(KEY_SPACE)
	)

	var jump_just_pressed := is_jump_key_down and not _was_jump_key_down
	var jump_just_released := (not is_jump_key_down) and _was_jump_key_down
	_was_jump_key_down = is_jump_key_down

	if jump_just_pressed:
		_jump_buffer_count = jump_buffer_frames

	# Variable jump height: release early for controlled short hops
	if jump_just_released and _character.velocity.y < -140.0:
		_character.velocity.y *= 0.56

	if _jump_buffer_count > 0:
		_jump_buffer_count -= 1

func _execute_jump() -> void:
	if _jump_buffer_count > 0 and _coyote_count > 0:
		_character.velocity.y = jump_velocity
		_coyote_count = 0
		_jump_buffer_count = 0
		_jumps_attempted += 1
		emit_signal("jump_attempted")
		_set_state(PlayerEnums.MovementState.JUMP)

func _check_enemy_contacts(delta: float) -> void:
	if _side_damage_cooldown > 0.0:
		_side_damage_cooldown -= delta

	for i in _character.get_slide_collision_count():
		var col := _character.get_slide_collision(i)
		var collider := col.get_collider()
		if collider == null or not collider.is_in_group("enemies"):
			continue

		var normal := col.get_normal()

		if normal.y < -0.45 and _pre_slide_vy > 20.0:
			if collider.has_method("stomp_kill"):
				collider.call("stomp_kill", _character)
				if _character.has_method("on_enemy_stomped"):
					_character.call("on_enemy_stomped", collider.global_position)
				break
		else:
			if _side_damage_cooldown > 0.0:
				continue
			if _character.has_method("is_invincible") and _character.call("is_invincible"):
				continue
			if _character.has_method("on_enemy_contact"):
				_character.call("on_enemy_contact", collider.global_position)
				_side_damage_cooldown = 0.6
				break

func _detect_floor_type() -> void:
	var old_ground_state := _ground_state

	if _character.is_on_floor() and _tile_service != null:
		# Feet are at global_position.y + 14; sample 4px below feet (+18)
		var foot_tile := _tile_service.world_to_tile(_character.global_position + Vector2(0, 18))

		if _tile_service.is_hazard(foot_tile):
			_ground_state = PlayerEnums.GroundState.GROUND
			if _hazard_cooldown <= 0.0 and not (_character.has_method("is_invincible") and _character.call("is_invincible")):
				_hazard_cooldown = 0.7
				if _character.has_method("on_hazard_contact"):
					_character.call("on_hazard_contact")
		elif _tile_service.is_ice(foot_tile):
			_ground_state = PlayerEnums.GroundState.ICE
		elif _tile_service.is_bounce(foot_tile):
			_ground_state = PlayerEnums.GroundState.BOUNCE
			_character.velocity.y = bounce_velocity
		else:
			_ground_state = PlayerEnums.GroundState.GROUND
	else:
		_ground_state = PlayerEnums.GroundState.AIR

	if old_ground_state != _ground_state:
		emit_signal("ground_state_changed", _ground_state)

func _check_fall_death() -> void:
	if _character.global_position.y > _level_bottom_y:
		emit_signal("state_changed", PlayerEnums.MovementState.DEAD)

func _update_movement_state(dir: float) -> void:
	var new_state := PlayerEnums.MovementState.IDLE

	if not _character.is_on_floor():
		new_state = PlayerEnums.MovementState.JUMP if _character.velocity.y < 0.0 else PlayerEnums.MovementState.FALL
	elif absf(dir) > 0.01:
		new_state = PlayerEnums.MovementState.RUN

	if new_state != _current_state:
		_current_state = new_state
		emit_signal("state_changed", _current_state)

func _set_state(state: PlayerEnums.MovementState) -> void:
	_current_state = state
	emit_signal("state_changed", _current_state)

func get_state() -> PlayerEnums.MovementState:
	return _current_state

func get_ground_state() -> PlayerEnums.GroundState:
	return _ground_state

func get_jumps_attempted() -> int:
	return _jumps_attempted

func get_jumps_landed() -> int:
	return _jumps_landed

func reset_stats() -> void:
	_jumps_attempted = 0
	_jumps_landed = 0
	_was_in_air = false
	_coyote_count = 0
	_jump_buffer_count = 0
	_knockback_timer = 0.0

func stop() -> void:
	_character.velocity = Vector2.ZERO
	_knockback_timer = 0.0
