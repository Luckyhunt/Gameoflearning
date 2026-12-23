extends CharacterBody2D
class_name FourArmedSkeleton
# ============================================================
# FourArmedSkeleton.gd — Normal Mode Elite 4-Armed Skeleton
# ============================================================
# Uses crisp chunky pixel-art sheet (skeleton_four_armed.png,
# 40x40 frames, 4x6 grid) matching Knight & Slime art style.
#
# Territorial Behavior:
#   - Normal Mode zone/container-wide awareness (territory_rect)
#   - Pursues player across platforms INSIDE its territory_rect
#   - Jumps toward elevated platforms when player is above
#   - NEVER chases outside territory_rect (zero Dungeon coupling)
#   - Returns to guard anchor when player exits territory_rect
# ============================================================

signal enemy_killed(enemy_ref: Node)

const GRAVITY: float = 800.0
const PLAYER_HALF_HEIGHT: float = 14.0

enum State {
	GUARD = 0,
	DETECT = 1,
	PURSUE = 2,
	TELEGRAPH = 3,
	DUAL_SLASH = 4,
	SPEAR_THRUST = 5,
	BLOCK = 6,
	RECOVER = 7,
	HURT = 8,
	DEAD = 9
}

var territory_rect: Rect2 = Rect2(0, 0, 1280, 720)
var guard_pos: Vector2 = Vector2.ZERO
@export var stomps_to_kill: int = 2
var max_hp: int = 2
var hp: int = 2
var move_speed: float = 76.0
var state: State = State.GUARD

var _alive: bool = true
var _dir: float = 1.0
var _state_timer: float = 0.0
var _attack_cooldown: float = 0.0
var _stomp_cooldown: float = 0.0
var _hit_applied: bool = false

var _sprite: Sprite2D = null
var _attack_area: Area2D = null
var _attack_shape: CollisionShape2D = null

var _anims: Dictionary = {}
var _cur_anim: String = "idle"
var _anim_frame: int = 0
var _anim_timer: float = 0.0

func _ready() -> void:
	add_to_group("enemies")
	_setup_visuals()
	_setup_collision()
	_load_animations()
	_play_anim("idle")

func setup_elite(p_territory: Rect2, p_guard_pos: Vector2) -> void:
	territory_rect = p_territory
	guard_pos = p_guard_pos
	global_position = p_guard_pos
	hp = max_hp

func _setup_visuals() -> void:
	_sprite = Sprite2D.new()
	_sprite.name = "Sprite2D"
	_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	# Bulky elite warlord scale matching chunky Knight/Slime art style
	_sprite.scale = Vector2(0.90, 0.90)
	_sprite.position = Vector2(0, -16.5)
	add_child(_sprite)

func _setup_collision() -> void:
	collision_layer = 2
	collision_mask = 1

	var cs := CollisionShape2D.new()
	var box := RectangleShape2D.new()
	box.size = Vector2(22, 26)
	cs.shape = box
	cs.position = Vector2(0, -13.0)
	cs.debug_color = Color(0, 0, 0, 0)
	add_child(cs)

	# Horizontal-only weapon hitbox — enabled ONLY during active frame (_anim_frame == 2)
	_attack_area = Area2D.new()
	_attack_area.collision_layer = 0
	_attack_area.collision_mask = 1
	_attack_shape = CollisionShape2D.new()
	var abox := RectangleShape2D.new()
	abox.size = Vector2(28, 12)
	_attack_shape.shape = abox
	_attack_shape.position = Vector2(20, -12.0)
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
	var path := "res://Assets/sprites/enemies/pixel/skeleton_four_armed.png"
	var tex := _load_tex(path)
	if tex and _sprite:
		_sprite.texture = tex
		_sprite.hframes = 4
		_sprite.vframes = 6
	# 4x6 rows: 0=idle, 1=walk, 2=attack, 3=block, 4=hurt, 5=dead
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

func is_player_in_territory(player: Node2D) -> bool:
	if player == null or not is_instance_valid(player):
		return false
	return territory_rect.has_point(player.global_position)

func _get_player() -> Node2D:
	var list := get_tree().get_nodes_in_group("player")
	return list[0] as Node2D if not list.is_empty() else null

func _physics_process(delta: float) -> void:
	if not _alive:
		_advance_anim(delta, false)
		return

	if not is_on_floor():
		velocity.y += GRAVITY * delta
	elif velocity.y > 0.0:
		velocity.y = 0.0

	if _attack_cooldown > 0.0:
		_attack_cooldown -= delta
	if _stomp_cooldown > 0.0:
		_stomp_cooldown -= delta

	var player := _get_player()
	var in_territory := is_player_in_territory(player)

	# Horizontal-only hitbox active strictly on strike frame (_anim_frame == 2)
	var active_attack := ((state == State.DUAL_SLASH or state == State.SPEAR_THRUST) and _anim_frame == 2)
	if _attack_shape:
		_attack_shape.disabled = not active_attack
		_attack_shape.position = Vector2(_dir * (20.0 if state == State.SPEAR_THRUST else 16.0), -9.0)

	match state:
		State.GUARD:
			if in_territory:
				state = State.DETECT
				_state_timer = 0.22
				_play_anim("idle")
			else:
				var dx_g := guard_pos.x - global_position.x
				if absf(dx_g) > 12.0:
					_dir = 1.0 if dx_g > 0.0 else -1.0
					velocity.x = _dir * 42.0
					_play_anim("walk")
				else:
					velocity.x = 0.0
					_play_anim("idle")

		State.DETECT:
			velocity.x = 0.0
			_state_timer -= delta
			if not in_territory:
				state = State.GUARD
			elif _state_timer <= 0.0:
				state = State.PURSUE

		State.PURSUE:
			if not in_territory:
				state = State.GUARD
			else:
				var dx := player.global_position.x - global_position.x
				var dy := absf((player.global_position.y + PLAYER_HALF_HEIGHT) - global_position.y)
				_dir = 1.0 if dx >= 0.0 else -1.0
				var dist := absf(dx)
				# Horizontal-only attack eligibility — NEVER jump or swing vertically at players above
				if dist <= 36.0 and dy <= 16.0 and _attack_cooldown <= 0.0:
					state = State.TELEGRAPH
					_state_timer = 0.38
					_hit_applied = false
					velocity.x = 0.0
					_play_anim("block")
				else:
					velocity.x = _dir * move_speed
					_play_anim("run")

		State.TELEGRAPH:
			velocity.x = 0.0
			_state_timer -= delta
			if _sprite:
				_sprite.modulate = Color(1.25, 0.90, 0.90, 1.0)
			if _state_timer <= 0.0:
				if _sprite:
					_sprite.modulate = Color(1.0, 1.0, 1.0, 1.0)
				state = State.SPEAR_THRUST if (player and absf(player.global_position.x - global_position.x) > 40.0) else State.DUAL_SLASH
				_state_timer = 0.32
				_play_anim("attack")

		State.DUAL_SLASH, State.SPEAR_THRUST:
			velocity.x = _dir * (44.0 if state == State.SPEAR_THRUST else 22.0)
			_state_timer -= delta
			if not _hit_applied and _attack_area:
				for b in _attack_area.get_overlapping_bodies():
					if b.is_in_group("player") and b.has_method("on_enemy_contact"):
						b.call("on_enemy_contact", global_position)
						_hit_applied = true
						break
			if _state_timer <= 0.0:
				state = State.RECOVER
				_state_timer = 0.65
				_attack_cooldown = 0.60
				_play_anim("idle")

		State.RECOVER:
			velocity.x = 0.0
			_state_timer -= delta
			if _state_timer <= 0.0:
				state = State.PURSUE if in_territory else State.GUARD

		State.HURT:
			velocity.x = move_toward(velocity.x, 0.0, 260.0 * delta)
			_state_timer -= delta
			if _state_timer <= 0.0:
				state = State.PURSUE if in_territory else State.GUARD

	move_and_slide()

	# Enforce territory boundary — never chases outside its zone
	global_position.x = clampf(global_position.x, territory_rect.position.x + 18.0, territory_rect.end.x - 18.0)

	if _sprite:
		_sprite.flip_h = (_dir < 0.0)
	_advance_anim(delta, state != State.DUAL_SLASH and state != State.SPEAR_THRUST)

func _advance_anim(delta: float, loop_anim: bool) -> void:
	if not _anims.has(_cur_anim) or _sprite == null:
		return
	var info: Dictionary = _anims[_cur_anim] as Dictionary
	_anim_timer += delta
	if _anim_timer >= 1.0 / maxf(1.0, float(info["fps"])):
		_anim_timer = 0.0
		var frames := int(info["frames"])
		var row := int(info["row"])
		_anim_frame = ((_anim_frame + 1) % frames) if loop_anim else mini(_anim_frame + 1, frames - 1)
		_sprite.frame = row * 4 + _anim_frame

func stomp_kill(player: Node2D) -> void:
	if not _alive or _stomp_cooldown > 0.0:
		return
	_stomp_cooldown = 0.25
	if "velocity" in player:
		player.velocity.y = -380.0
	hp -= 1
	if hp <= 0:
		_die()
	else:
		state = State.HURT
		_state_timer = 0.22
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
	tw.tween_property(self, "modulate:a", 0.0, 0.25)
	tw.tween_callback(Callable(self, "queue_free"))
