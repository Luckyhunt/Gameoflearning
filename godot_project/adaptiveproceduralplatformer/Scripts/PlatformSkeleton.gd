extends CharacterBody2D
class_name PlatformSkeleton
# ============================================================
# PlatformSkeleton.gd — Normal Mode Platform-Aware Skeleton
# ============================================================
# Variants: SWORD, SHIELD, SPEAR (using assests/ sprite sheets)
#
# CRITICAL DETECTION RULE:
#   Proximity alone NEVER triggers chasing!
#   The skeleton enters CHASE / ATTACK ONLY when the player:
#     1. Is grounded (player.is_on_floor() == true)
#     2. Stands on THIS skeleton's assigned platform surface
#        (|feet_y - platform_top_y| <= 16 px)
#     3. Is within [platform_min_x - 8, platform_max_x + 8]
#
# When the player jumps off or lands on another platform,
# the skeleton immediately returns to safe platform PATROL.
# Used EXCLUSIVELY in Normal Mode (Dungeon Mode untouched).
# ============================================================

signal enemy_killed(enemy_ref: Node)

const TILE_SIZE: float = 32.0
const GRAVITY: float = 800.0
const PLAYER_HALF_HEIGHT: float = 14.0
const EDGE_MARGIN: float = 10.0

enum WeaponVariant {
	SWORD = 0,
	SHIELD = 1,
	SPEAR = 2
}

enum State {
	PATROL = 0,
	DETECT = 1,
	CHASE = 2,
	TELEGRAPH = 3,
	ATTACK = 4,
	BLOCK = 5,
	RECOVER = 6,
	HURT = 7,
	DEAD = 8
}

var weapon: WeaponVariant = WeaponVariant.SWORD
var state: State = State.PATROL
var platform_id: int = -1
var platform_min_x: float = -99999.0
var platform_max_x: float = 99999.0
var platform_top_y: float = 0.0
@export var stomps_to_kill: int = 1
var max_hp: int = 1
var hp: int = 1

var patrol_speed: float = 38.0
var chase_speed: float = 72.0
var attack_range: float = 28.0
var telegraph_duration: float = 0.40
var attack_duration: float = 0.36
var recover_duration: float = 0.65

var _dir: float = 1.0
var _alive: bool = true
var _state_timer: float = 0.0
var _attack_cooldown: float = 0.0
var _stomp_cooldown: float = 0.0
var _hit_applied_this_swing: bool = false

var _sprite: Sprite2D = null
var _attack_area: Area2D = null
var _attack_shape: CollisionShape2D = null
var _tile_lookup: Dictionary = {}
var _anims: Dictionary = {}   # anim_name -> {tex: Texture2D, frames: int, fps: float}
var _cur_anim: String = "idle"
var _anim_frame: int = 0
var _anim_timer: float = 0.0

func _ready() -> void:
	add_to_group("enemies")
	_setup_visuals()
	_setup_collision()
	_load_animations()
	_play_anim("walk")

func setup_skeleton(p_weapon: int, p_plat_id: int, min_x: float, max_x: float, top_y: float, tile_lookup: Dictionary = {}) -> void:
	weapon = clampi(p_weapon, 0, 2) as WeaponVariant
	platform_id = p_plat_id
	platform_min_x = min_x
	platform_max_x = max_x
	platform_top_y = top_y
	_tile_lookup = tile_lookup

	match weapon:
		WeaponVariant.SWORD:
			max_hp = stomps_to_kill
			patrol_speed = 38.0
			chase_speed = 76.0
			attack_range = 28.0
			telegraph_duration = 0.36
			recover_duration = 0.60
		WeaponVariant.SHIELD:
			max_hp = maxi(1, stomps_to_kill)
			patrol_speed = 30.0
			chase_speed = 56.0
			attack_range = 24.0
			telegraph_duration = 0.42
			recover_duration = 0.72
		WeaponVariant.SPEAR:
			max_hp = stomps_to_kill
			patrol_speed = 34.0
			chase_speed = 62.0
			attack_range = 38.0
			telegraph_duration = 0.48
			recover_duration = 0.75
	hp = max_hp
	if _sprite:
		_load_animations()
		_play_anim("walk")

func _setup_visuals() -> void:
	_sprite = Sprite2D.new()
	_sprite.name = "Sprite2D"
	_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	# Bulky chunky scale matching the Knight's in-game presence
	_sprite.scale = Vector2(1.05, 1.05)
	_sprite.position = Vector2(0, -15.5)
	add_child(_sprite)

func _setup_collision() -> void:
	collision_layer = 2
	collision_mask = 1

	var cs := CollisionShape2D.new()
	cs.name = "CollisionShape2D"
	var box := RectangleShape2D.new()
	box.size = Vector2(18, 22)
	cs.shape = box
	cs.position = Vector2(0, -11.0)
	cs.debug_color = Color(0, 0, 0, 0)
	add_child(cs)

	# Horizontal-only weapon hitbox — enabled ONLY on active attack frame (frame 2)
	_attack_area = Area2D.new()
	_attack_area.name = "WeaponHitbox"
	_attack_area.collision_layer = 0
	_attack_area.collision_mask = 1
	_attack_shape = CollisionShape2D.new()
	var abox := RectangleShape2D.new()
	abox.size = Vector2(22, 12)
	_attack_shape.shape = abox
	_attack_shape.position = Vector2(16, -11.0)
	_attack_shape.disabled = true
	_attack_shape.debug_color = Color(0, 0, 0, 0)
	_attack_area.add_child(_attack_shape)
	add_child(_attack_area)

func _load_tex(res_path: String) -> Texture2D:
	if ResourceLoader.exists(res_path):
		var t := load(res_path) as Texture2D
		if t:
			return t
	var abs_path := ProjectSettings.globalize_path(res_path)
	var im := Image.load_from_file(abs_path)
	if im:
		return ImageTexture.create_from_image(im)
	return null

func _load_animations() -> void:
	_anims.clear()
	var path := "res://Assets/sprites/enemies/pixel/skeleton_sword.png"
	if weapon == WeaponVariant.SHIELD:
		path = "res://Assets/sprites/enemies/pixel/skeleton_shield.png"
	elif weapon == WeaponVariant.SPEAR:
		path = "res://Assets/sprites/enemies/pixel/skeleton_spear.png"

	var tex := _load_tex(path)
	if tex and _sprite:
		_sprite.texture = tex
		_sprite.hframes = 4
		_sprite.vframes = 6
		_sprite.modulate = Color(1.0, 1.0, 1.0, 1.0)

	# 4x6 sprite sheet rows: 0=idle, 1=walk, 2=attack, 3=block, 4=hurt, 5=dead
	_anims = {
		"idle":   {"row": 0, "frames": 4, "fps": 6.0},
		"walk":   {"row": 1, "frames": 4, "fps": 8.0},
		"run":    {"row": 1, "frames": 4, "fps": 12.0},
		"attack": {"row": 2, "frames": 4, "fps": 11.0},
		"block":  {"row": 3, "frames": 4, "fps": 5.0},
		"hurt":   {"row": 4, "frames": 4, "fps": 10.0},
		"dead":   {"row": 5, "frames": 4, "fps": 8.0},
	}

func _play_anim(anim_name: String) -> void:
	if _cur_anim == anim_name:
		return
	if not _anims.has(anim_name):
		return
	_cur_anim = anim_name
	_anim_frame = 0
	_anim_timer = 0.0
	if _sprite:
		var info: Dictionary = _anims[anim_name] as Dictionary
		_sprite.frame = int(info["row"]) * 4

func is_player_on_my_platform(player: Node2D) -> bool:
	if player == null or not is_instance_valid(player):
		return false
	if not (player is CharacterBody2D):
		return false
	var cb := player as CharacterBody2D
	# 1. Player MUST be grounded (never airborne jumping above/beside/across)
	if not cb.is_on_floor():
		return false
	# 2. Player feet Y must match THIS platform's top surface
	var feet_y := cb.global_position.y + PLAYER_HALF_HEIGHT
	if absf(feet_y - platform_top_y) > 18.0:
		return false
	# 3. Player X must lie strictly inside this assigned platform span
	if cb.global_position.x < platform_min_x - 8.0 or cb.global_position.x > platform_max_x + 8.0:
		return false
	return true

func _get_player() -> Node2D:
	var list := get_tree().get_nodes_in_group("player")
	if list.is_empty():
		return null
	return list[0] as Node2D

func _physics_process(delta: float) -> void:
	if not _alive:
		_advance_anim(delta, false)
		return

	if not is_on_floor():
		velocity.y += GRAVITY * delta
	else:
		velocity.y = 0.0

	if _attack_cooldown > 0.0:
		_attack_cooldown -= delta
	if _stomp_cooldown > 0.0:
		_stomp_cooldown -= delta

	var player := _get_player()
	var player_on_platform := is_player_on_my_platform(player)

	# Horizontal-only weapon hitbox: enabled ONLY during active strike frame (_anim_frame == 2)
	var hitbox_active := (state == State.ATTACK and _anim_frame == 2)
	if _attack_shape:
		_attack_shape.disabled = not hitbox_active
		_attack_shape.position = Vector2(_dir * (attack_range * 0.45), -8.5)
		var abox := _attack_shape.shape as RectangleShape2D
		if abox:
			abox.size = Vector2(maxf(14.0, attack_range * 0.65), 10.0)

	match state:
		State.PATROL:
			if player_on_platform:
				state = State.DETECT
				_state_timer = 0.18
				_dir = 1.0 if player.global_position.x >= global_position.x else -1.0
				_play_anim("idle")
			else:
				_do_patrol(delta)

		State.DETECT:
			velocity.x = 0.0
			_play_anim("idle")
			_state_timer -= delta
			if not player_on_platform:
				state = State.PATROL
			elif _state_timer <= 0.0:
				state = State.CHASE

		State.CHASE:
			if not player_on_platform:
				state = State.PATROL
				_play_anim("walk")
			else:
				var dx := player.global_position.x - global_position.x
				var dy := absf((player.global_position.y + PLAYER_HALF_HEIGHT) - global_position.y)
				_dir = 1.0 if dx >= 0.0 else -1.0
				# Horizontal-only attack eligibility: never attack player jumping above
				if absf(dx) <= attack_range and dy <= 14.0 and _attack_cooldown <= 0.0:
					if weapon == WeaponVariant.SHIELD and randf() < 0.35:
						state = State.BLOCK
						_state_timer = 0.45
						_play_anim("block")
					else:
						state = State.TELEGRAPH
						_state_timer = telegraph_duration
						_hit_applied_this_swing = false
						_play_anim("idle")
					velocity.x = 0.0
				elif weapon == WeaponVariant.SPEAR and absf(dx) < 30.0:
					# Spear skeleton maintains spacing rather than hugging
					velocity.x = -_dir * patrol_speed
					_play_anim("walk")
				else:
					velocity.x = _dir * chase_speed
					_play_anim("run")

		State.TELEGRAPH:
			velocity.x = 0.0
			_state_timer -= delta
			if _sprite:
				_sprite.modulate = Color(1.28, 0.92, 0.85, 1.0)
			if _state_timer <= 0.0:
				if _sprite:
					_sprite.modulate = Color(1.0, 1.0, 1.0, 1.0)
				state = State.ATTACK
				_state_timer = attack_duration
				_play_anim("attack")

		State.ATTACK:
			velocity.x = 0.0
			_state_timer -= delta
			if not _hit_applied_this_swing and _attack_area:
				for b in _attack_area.get_overlapping_bodies():
					if b.is_in_group("player") and b.has_method("on_enemy_contact"):
						b.call("on_enemy_contact", global_position)
						_hit_applied_this_swing = true
						break
			if _state_timer <= 0.0:
				state = State.RECOVER
				_state_timer = recover_duration
				_attack_cooldown = 0.55
				_play_anim("idle")

		State.BLOCK:
			velocity.x = 0.0
			_state_timer -= delta
			_play_anim("block")
			if _state_timer <= 0.0:
				state = State.TELEGRAPH if player_on_platform else State.PATROL
				_state_timer = 0.25

		State.RECOVER:
			velocity.x = 0.0
			_state_timer -= delta
			_play_anim("idle")
			if _state_timer <= 0.0:
				state = State.CHASE if player_on_platform else State.PATROL

		State.HURT:
			velocity.x = move_toward(velocity.x, 0.0, 260.0 * delta)
			_state_timer -= delta
			if _state_timer <= 0.0:
				state = State.CHASE if player_on_platform else State.PATROL

	move_and_slide()

	# Strictly clamp inside assigned platform edges so skeleton NEVER falls off
	var safe_min := platform_min_x + EDGE_MARGIN
	var safe_max := platform_max_x - EDGE_MARGIN
	if safe_min < safe_max:
		global_position.x = clampf(global_position.x, safe_min, safe_max)
	else:
		global_position.x = clampf(global_position.x, platform_min_x, platform_max_x)

	if _sprite:
		_sprite.flip_h = (_dir < 0.0)
	_advance_anim(delta, state != State.ATTACK)

func _do_patrol(_delta: float) -> void:
	_play_anim("walk")
	var safe_min := platform_min_x + EDGE_MARGIN
	var safe_max := platform_max_x - EDGE_MARGIN
	if global_position.x <= safe_min:
		_dir = 1.0
	elif global_position.x >= safe_max:
		_dir = -1.0
	elif not _can_move_ahead(_dir):
		_dir *= -1.0
	velocity.x = _dir * patrol_speed

func _can_move_ahead(dir_x: float) -> bool:
	if _tile_lookup.is_empty():
		return true
	var check_x := global_position.x + dir_x * 18.0
	var tile_ahead := Vector2i(int(check_x / TILE_SIZE), int((global_position.y - 10.0) / TILE_SIZE))
	var tile_foot := Vector2i(int(check_x / TILE_SIZE), int((global_position.y + 6.0) / TILE_SIZE))
	if _tile_lookup.get(tile_ahead, 0) == 1:
		return false
	if _tile_lookup.get(tile_foot, 0) == 0:
		return false
	return true

func _advance_anim(delta: float, loop_anim: bool) -> void:
	if not _anims.has(_cur_anim) or _sprite == null:
		return
	var info: Dictionary = _anims[_cur_anim] as Dictionary
	var fps: float = float(info["fps"])
	var frames: int = int(info["frames"])
	var row: int = int(info["row"])
	_anim_timer += delta
	if _anim_timer >= 1.0 / maxf(1.0, fps):
		_anim_timer = 0.0
		if loop_anim:
			_anim_frame = (_anim_frame + 1) % frames
		else:
			_anim_frame = mini(_anim_frame + 1, frames - 1)
		_sprite.frame = row * 4 + _anim_frame

func stomp_kill(player: Node2D) -> void:
	if not _alive or _stomp_cooldown > 0.0:
		return
	_stomp_cooldown = 0.25
	if "velocity" in player:
		player.velocity.y = -380.0
	if state == State.BLOCK and weapon == WeaponVariant.SHIELD:
		state = State.RECOVER
		_state_timer = 0.45
		return
	hp -= 1
	if hp <= 0:
		_die()
	else:
		state = State.HURT
		_state_timer = 0.25
		_play_anim("hurt")

func kill() -> void:
	if _alive:
		_die()

func _die() -> void:
	_alive = false
	state = State.DEAD
	if _attack_shape:
		_attack_shape.disabled = true
	_play_anim("dead")
	if has_node("/root/AudioManager"):
		get_node("/root/AudioManager").play_sound("power_up")
	emit_signal("enemy_killed", self)
	var tw := create_tween()
	tw.tween_interval(0.55)
	tw.tween_property(self, "modulate:a", 0.0, 0.22)
	tw.tween_callback(Callable(self, "queue_free"))
