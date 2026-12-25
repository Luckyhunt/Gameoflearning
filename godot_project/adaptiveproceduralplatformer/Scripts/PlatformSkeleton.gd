extends CharacterBody2D
class_name PlatformSkeleton
# ============================================================
# PlatformSkeleton.gd — Normal Mode Platform-Bound Skeletons
# ============================================================
# Uses official user-provided pixel-art assets:
#   - FIGHTER: Skeleton_5-Sheet-BlackOutline.png + Sword
#   - GUARD:   Skeleton_7-Sheet-BlackOutline.png + Shield & Pike
#   - ROGUE:   Skeleton_6-Sheet-BlackOutline.png + Dagger
#
# Sprite sheet layout (192x256, 6x8 grid, 32x32 px/frame):
#   Row 4 (4 frames): Idle Left   | Row 5 (6 frames): Walk Left
#   Row 6 (4 frames): Idle Right  | Row 7 (6 frames): Walk Right
#
# Weapon sheet layout (1280x40, 32x1 grid, 40x40 px/frame):
#   Frames 16..23: Left           | Frames 24..31: Right
#
# CRITICAL AI RULE:
#   NONE of these skeletons chase the player across platforms!
#   Only the SkeletonMage actively moves toward the player.
#   Standard skeletons strictly patrol their assigned platform
#   and perform HORIZONTAL-ONLY attacks when the player lands
#   directly on the same platform within horizontal reach.
# ============================================================

signal enemy_killed(enemy_ref: Node)

const TILE_SIZE: float = 32.0
const GRAVITY: float = 800.0
const PLAYER_HALF_HEIGHT: float = 14.0
const EDGE_MARGIN: float = 12.0

enum WeaponVariant {
	FIGHTER = 0, # Skeleton_5 + Sword
	GUARD = 1,   # Skeleton_7 + Shield & Pike
	ROGUE = 2    # Skeleton_6 + Dagger
}

enum State {
	PATROL = 0,
	TELEGRAPH = 1,
	ATTACK = 2,
	BLOCK = 3,
	RECOVER = 4,
	HURT = 5,
	DEAD = 6
}

@export var stomps_to_kill: int = 1
var weapon: WeaponVariant = WeaponVariant.FIGHTER
var state: State = State.PATROL
var platform_id: int = -1
var platform_min_x: float = -99999.0
var platform_max_x: float = 99999.0
var platform_top_y: float = 0.0
var max_hp: int = 1
var hp: int = 1

var patrol_speed: float = 38.0
var attack_range: float = 34.0
var telegraph_duration: float = 0.38
var attack_duration: float = 0.36
var recover_duration: float = 0.65

var _dir: float = 1.0
var _alive: bool = true
var _state_timer: float = 0.0
var _attack_cooldown: float = 0.0
var _stomp_cooldown: float = 0.0
var _hit_applied_this_swing: bool = false

var _sprite: Sprite2D = null
var _weapon_sprite: Sprite2D = null
var _offhand_sprite: Sprite2D = null
var _attack_area: Area2D = null
var _attack_shape: CollisionShape2D = null
var _tile_lookup: Dictionary = {}

var _anim_frame: int = 0
var _anim_timer: float = 0.0
var _weapon_frame: int = 0

const SKELETON_SHEET := {
	WeaponVariant.FIGHTER: "res://Assets/sprites/enemies/skeletons_v2/Skeleton_5-Sheet-BlackOutline.png",
	WeaponVariant.GUARD:   "res://Assets/sprites/enemies/skeletons_v2/Skeleton_7-Sheet-BlackOutline.png",
	WeaponVariant.ROGUE:   "res://Assets/sprites/enemies/skeletons_v2/Skeleton_6-Sheet-BlackOutline.png",
}

const WEAPON_SHEET := {
	WeaponVariant.FIGHTER: "res://Assets/sprites/enemies/weapons_v2/Sword-Sheet-BlackOutline.png",
	WeaponVariant.GUARD:   "res://Assets/sprites/enemies/weapons_v2/Pike-Sheet-BlackOutline.png",
	WeaponVariant.ROGUE:   "res://Assets/sprites/enemies/weapons_v2/LeftDagger-Sheet-BlackOutline.png",
}

func _ready() -> void:
	add_to_group("enemies")
	_setup_visuals()
	_setup_collision()
	_load_textures()

func setup_skeleton(p_weapon: int, p_plat_id: int, min_x: float, max_x: float, top_y: float, tile_lookup: Dictionary = {}) -> void:
	weapon = clampi(p_weapon, 0, 2) as WeaponVariant
	platform_id = p_plat_id
	platform_min_x = min_x
	platform_max_x = max_x
	platform_top_y = top_y
	_tile_lookup = tile_lookup

	match weapon:
		WeaponVariant.FIGHTER:
			max_hp = stomps_to_kill
			patrol_speed = 38.0
			attack_range = 34.0
			telegraph_duration = 0.36
			recover_duration = 0.60
		WeaponVariant.GUARD:
			max_hp = stomps_to_kill
			patrol_speed = 28.0
			attack_range = 42.0
			telegraph_duration = 0.44
			recover_duration = 0.72
		WeaponVariant.ROGUE:
			max_hp = stomps_to_kill
			patrol_speed = 46.0
			attack_range = 28.0
			telegraph_duration = 0.32
			recover_duration = 0.56
	hp = max_hp
	if _sprite:
		_load_textures()

func _load_tex(res_path: String) -> Texture2D:
	if ResourceLoader.exists(res_path):
		var t := load(res_path) as Texture2D
		if t:
			return t
	var im := Image.load_from_file(ProjectSettings.globalize_path(res_path))
	return ImageTexture.create_from_image(im) if im else null

func _setup_visuals() -> void:
	_sprite = Sprite2D.new()
	_sprite.name = "Sprite2D"
	_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_sprite.hframes = 6
	_sprite.vframes = 8
	_sprite.scale = Vector2(1.05, 1.05)
	_sprite.position = Vector2(0, -15.5)
	add_child(_sprite)

	_weapon_sprite = Sprite2D.new()
	_weapon_sprite.name = "WeaponSprite"
	_weapon_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_weapon_sprite.hframes = 32
	_weapon_sprite.vframes = 1
	_weapon_sprite.scale = Vector2(0.85, 0.85)
	_weapon_sprite.position = Vector2(11, -11)
	add_child(_weapon_sprite)

	_offhand_sprite = Sprite2D.new()
	_offhand_sprite.name = "OffhandSprite"
	_offhand_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_offhand_sprite.hframes = 32
	_offhand_sprite.vframes = 1
	_offhand_sprite.scale = Vector2(0.78, 0.78)
	_offhand_sprite.position = Vector2(-8, -10)
	_offhand_sprite.visible = false
	add_child(_offhand_sprite)

func _load_textures() -> void:
	var stex := _load_tex(str(SKELETON_SHEET.get(weapon, SKELETON_SHEET[WeaponVariant.FIGHTER])))
	if stex and _sprite:
		_sprite.texture = stex
		_sprite.hframes = 6
		_sprite.vframes = 8
		_sprite.frame = 6 * 6 # Right idle frame 0

	var wtex := _load_tex(str(WEAPON_SHEET.get(weapon, WEAPON_SHEET[WeaponVariant.FIGHTER])))
	if wtex and _weapon_sprite:
		_weapon_sprite.texture = wtex
		_weapon_sprite.hframes = 32
		_weapon_sprite.vframes = 1
		_weapon_sprite.frame = 24

	if _offhand_sprite:
		if weapon == WeaponVariant.GUARD:
			var sh_tex := _load_tex("res://Assets/sprites/enemies/weapons_v2/Shield-Sheet-BlackOutline.png")
			if sh_tex:
				_offhand_sprite.texture = sh_tex
				_offhand_sprite.visible = true
				_offhand_sprite.frame = 24
		else:
			_offhand_sprite.visible = false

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

	# Horizontal-only weapon hitbox — enabled ONLY on active attack frame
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

func is_player_on_my_platform(player: Node2D) -> bool:
	if player == null or not is_instance_valid(player) or not (player is CharacterBody2D):
		return false
	var cb := player as CharacterBody2D
	if not cb.is_on_floor():
		return false
	var feet_y := cb.global_position.y + PLAYER_HALF_HEIGHT
	if absf(feet_y - platform_top_y) > 18.0:
		return false
	if cb.global_position.x < platform_min_x - 8.0 or cb.global_position.x > platform_max_x + 8.0:
		return false
	return true

func _get_player() -> Node2D:
	var list := get_tree().get_nodes_in_group("player")
	return list[0] as Node2D if not list.is_empty() else null

func _physics_process(delta: float) -> void:
	if not _alive:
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

	# Horizontal-only weapon hitbox strictly during middle active strike window
	var hitbox_active := (state == State.ATTACK and _state_timer > 0.08 and _state_timer < attack_duration - 0.08)
	if _attack_shape:
		_attack_shape.disabled = not hitbox_active
		_attack_shape.position = Vector2(_dir * (attack_range * 0.50), -11.0)
		var abox := _attack_shape.shape as RectangleShape2D
		if abox:
			abox.size = Vector2(maxf(16.0, attack_range * 0.72), 12.0)

	match state:
		State.PATROL:
			# NEVER chases — only attacks horizontally if player lands in immediate reach
			if player_on_platform:
				var dx := player.global_position.x - global_position.x
				var dy := absf((player.global_position.y + PLAYER_HALF_HEIGHT) - global_position.y)
				if absf(dx) <= attack_range and dy <= 14.0 and _attack_cooldown <= 0.0:
					_dir = 1.0 if dx >= 0.0 else -1.0
					if weapon == WeaponVariant.GUARD and randf() < 0.35:
						state = State.BLOCK
						_state_timer = 0.45
					else:
						state = State.TELEGRAPH
						_state_timer = telegraph_duration
						_hit_applied_this_swing = false
					velocity.x = 0.0
				else:
					_do_patrol()
			else:
				_do_patrol()

		State.TELEGRAPH:
			velocity.x = 0.0
			_state_timer -= delta
			if _sprite:
				_sprite.modulate = Color(1.26, 0.90, 0.85, 1.0)
			if _state_timer <= 0.0:
				if _sprite:
					_sprite.modulate = Color(1.0, 1.0, 1.0, 1.0)
				state = State.ATTACK
				_state_timer = attack_duration

		State.ATTACK:
			velocity.x = 0.0
			_state_timer -= delta
			if hitbox_active and not _hit_applied_this_swing and _attack_area:
				for b in _attack_area.get_overlapping_bodies():
					if b.is_in_group("player") and b.has_method("on_enemy_contact"):
						b.call("on_enemy_contact", global_position)
						_hit_applied_this_swing = true
						break
			if _state_timer <= 0.0:
				state = State.RECOVER
				_state_timer = recover_duration
				_attack_cooldown = 0.65

		State.BLOCK:
			velocity.x = 0.0
			_state_timer -= delta
			if _state_timer <= 0.0:
				state = State.PATROL

		State.RECOVER:
			velocity.x = 0.0
			_state_timer -= delta
			if _state_timer <= 0.0:
				state = State.PATROL

		State.HURT:
			velocity.x = move_toward(velocity.x, 0.0, 260.0 * delta)
			_state_timer -= delta
			if _state_timer <= 0.0:
				state = State.PATROL

	move_and_slide()

	# Strict platform boundary clamp — NEVER falls or leaves platform
	var safe_min := platform_min_x + EDGE_MARGIN
	var safe_max := platform_max_x - EDGE_MARGIN
	if safe_min < safe_max:
		global_position.x = clampf(global_position.x, safe_min, safe_max)
	else:
		global_position.x = clampf(global_position.x, platform_min_x, platform_max_x)

	_update_visual_frames(delta)

func _do_patrol() -> void:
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
	var check_x := global_position.x + dir_x * 16.0
	var tile_ahead := Vector2i(int(check_x / TILE_SIZE), int((global_position.y - 10.0) / TILE_SIZE))
	var tile_foot := Vector2i(int(check_x / TILE_SIZE), int((global_position.y + 6.0) / TILE_SIZE))
	return _tile_lookup.get(tile_ahead, 0) != 1 and _tile_lookup.get(tile_foot, 0) != 0

func _update_visual_frames(delta: float) -> void:
	_anim_timer += delta
	var walking := absf(velocity.x) > 4.0
	var frame_dur := 0.11 if walking else 0.18
	if _anim_timer >= frame_dur:
		_anim_timer = 0.0
		_anim_frame = (_anim_frame + 1) % (6 if walking else 4)
		_weapon_frame = (_weapon_frame + 1) % 8

	# Skeleton sheet: Left idle=4, Left walk=5, Right idle=6, Right walk=7
	var row := (7 if walking else 6) if _dir >= 0.0 else (5 if walking else 4)
	if _sprite:
		_sprite.frame = row * 6 + (_anim_frame % (6 if walking else 4))

	# Weapon sheet: Left frames=16..23, Right frames=24..31
	var wbase := 24 if _dir >= 0.0 else 16
	if _weapon_sprite:
		var thrust := 0.0
		if state == State.ATTACK:
			thrust = 8.0 * _dir
		elif state == State.TELEGRAPH:
			thrust = -4.0 * _dir
		_weapon_sprite.position = Vector2(_dir * 11.0 + thrust, -11.0)
		_weapon_sprite.frame = wbase + (_weapon_frame if state == State.ATTACK else 0)

	if _offhand_sprite and _offhand_sprite.visible:
		var block_shift := 5.0 * _dir if state == State.BLOCK else 0.0
		_offhand_sprite.position = Vector2(_dir * 6.0 + block_shift, -11.0)
		_offhand_sprite.frame = wbase

func stomp_kill(player: Node2D) -> void:
	if not _alive or _stomp_cooldown > 0.0:
		return
	_stomp_cooldown = 0.25
	if "velocity" in player:
		player.velocity.y = -380.0
	if state == State.BLOCK and weapon == WeaponVariant.GUARD:
		state = State.RECOVER
		_state_timer = 0.45
		return
	hp -= 1
	if hp <= 0:
		_die()
	else:
		state = State.HURT
		_state_timer = 0.25

func kill() -> void:
	if _alive:
		_die()

func _die() -> void:
	_alive = false
	state = State.DEAD
	if _attack_shape:
		_attack_shape.disabled = true
	if has_node("/root/AudioManager"):
		get_node("/root/AudioManager").play_sound("power_up")
	emit_signal("enemy_killed", self)
	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(self, "scale:y", 0.15, 0.18)
	tw.tween_property(self, "modulate:a", 0.0, 0.22)
	tw.chain().tween_callback(Callable(self, "queue_free"))
