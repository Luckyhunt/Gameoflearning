extends CharacterBody2D
class_name SkeletonMage
# ============================================================
# SkeletonMage.gd — Normal Mode Elite Skeleton Mage
# ============================================================
# Uses official user-provided pixel-art assets:
#   - Body:   Skeleton_8-Sheet-BlackOutline.png (192x256, 6x8)
#   - Weapon: Book-Sheet-BlackOutline.png (1280x40, 32x1 floating spellbook)
#
# CRITICAL AI RULE:
#   The SkeletonMage is the ONLY skeleton that actively moves
#   toward the player!
#   - Detects player inside its Normal Mode territory_rect
#   - Approaches horizontally (stays grounded, respects edges)
#   - Casts HORIZONTAL-ONLY magic bolts with clear telegraph
#   - Returns to guard position when player leaves territory_rect
#   - Vulnerable to stomp-kill + player bounce rebound
# ============================================================

signal enemy_killed(enemy_ref: Node)

const GRAVITY: float = 800.0
const PLAYER_HALF_HEIGHT: float = 14.0

enum State {
	GUARD = 0,
	APPROACH = 1,
	TELEGRAPH = 2,
	CAST = 3,
	RECOVER = 4,
	HURT = 5,
	DEAD = 6
}

@export var stomps_to_kill: int = 2
var territory_rect: Rect2 = Rect2(0, 0, 1280, 720)
var guard_pos: Vector2 = Vector2.ZERO
var max_hp: int = 2
var hp: int = 2
var move_speed: float = 64.0
var preferred_range: float = 96.0
var state: State = State.GUARD

var _alive: bool = true
var _dir: float = 1.0
var _state_timer: float = 0.0
var _cast_cooldown: float = 0.0
var _stomp_cooldown: float = 0.0
var _anim_frame: int = 0
var _anim_timer: float = 0.0
var _book_frame: int = 0

var _sprite: Sprite2D = null
var _book_sprite: Sprite2D = null

func _ready() -> void:
	add_to_group("enemies")
	_setup_visuals()
	_setup_collision()
	_load_textures()

func setup_mage(p_territory: Rect2, p_guard_pos: Vector2) -> void:
	territory_rect = p_territory
	guard_pos = p_guard_pos
	global_position = p_guard_pos
	max_hp = stomps_to_kill
	hp = max_hp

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
	_sprite.scale = Vector2(1.12, 1.12)
	_sprite.position = Vector2(0, -16.5)
	add_child(_sprite)

	_book_sprite = Sprite2D.new()
	_book_sprite.name = "SpellbookSprite"
	_book_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_book_sprite.hframes = 32
	_book_sprite.vframes = 1
	_book_sprite.scale = Vector2(0.82, 0.82)
	_book_sprite.position = Vector2(12, -16)
	add_child(_book_sprite)

func _load_textures() -> void:
	var stex := _load_tex("res://Assets/sprites/enemies/skeletons_v2/Skeleton_8-Sheet-BlackOutline.png")
	if stex and _sprite:
		_sprite.texture = stex
		_sprite.hframes = 6
		_sprite.vframes = 8
		_sprite.frame = 6 * 6

	var btex := _load_tex("res://Assets/sprites/enemies/weapons_v2/Book-Sheet-BlackOutline.png")
	if btex and _book_sprite:
		_book_sprite.texture = btex
		_book_sprite.hframes = 32
		_book_sprite.vframes = 1
		_book_sprite.frame = 24

func _setup_collision() -> void:
	collision_layer = 2
	collision_mask = 1
	var cs := CollisionShape2D.new()
	cs.name = "CollisionShape2D"
	var box := RectangleShape2D.new()
	box.size = Vector2(20, 24)
	cs.shape = box
	cs.position = Vector2(0, -12.0)
	cs.debug_color = Color(0, 0, 0, 0)
	add_child(cs)

func is_player_in_territory(player: Node2D) -> bool:
	if player == null or not is_instance_valid(player):
		return false
	return territory_rect.has_point(player.global_position)

func _get_player() -> Node2D:
	var list := get_tree().get_nodes_in_group("player")
	return list[0] as Node2D if not list.is_empty() else null

func _physics_process(delta: float) -> void:
	if not _alive:
		return

	if not is_on_floor():
		velocity.y += GRAVITY * delta
	elif velocity.y > 0.0:
		velocity.y = 0.0

	if _cast_cooldown > 0.0:
		_cast_cooldown -= delta
	if _stomp_cooldown > 0.0:
		_stomp_cooldown -= delta

	var player := _get_player()
	var in_territory := is_player_in_territory(player)

	match state:
		State.GUARD:
			if in_territory:
				state = State.APPROACH
			else:
				var dx_g := guard_pos.x - global_position.x
				if absf(dx_g) > 10.0:
					_dir = 1.0 if dx_g > 0.0 else -1.0
					velocity.x = _dir * 38.0
				else:
					velocity.x = 0.0

		State.APPROACH:
			if not in_territory:
				state = State.GUARD
			else:
				var dx := player.global_position.x - global_position.x
				var dy := absf((player.global_position.y + PLAYER_HALF_HEIGHT) - global_position.y)
				_dir = 1.0 if dx >= 0.0 else -1.0
				var dist := absf(dx)
				# ONLY moves toward player — casts HORIZONTAL bolt when aligned
				if dist <= preferred_range + 28.0 and dy <= 20.0 and _cast_cooldown <= 0.0:
					state = State.TELEGRAPH
					_state_timer = 0.48
					velocity.x = 0.0
				elif dist > preferred_range - 12.0:
					velocity.x = _dir * move_speed
				else:
					velocity.x = 0.0

		State.TELEGRAPH:
			velocity.x = 0.0
			_state_timer -= delta
			if _sprite:
				_sprite.modulate = Color(1.32, 0.85, 0.90, 1.0)
			if _state_timer <= 0.0:
				if _sprite:
					_sprite.modulate = Color(1.0, 1.0, 1.0, 1.0)
				_spawn_horizontal_bolt()
				state = State.CAST
				_state_timer = 0.25

		State.CAST:
			velocity.x = 0.0
			_state_timer -= delta
			if _state_timer <= 0.0:
				state = State.RECOVER
				_state_timer = 0.72
				_cast_cooldown = 1.5

		State.RECOVER:
			velocity.x = 0.0
			_state_timer -= delta
			if _state_timer <= 0.0:
				state = State.APPROACH if in_territory else State.GUARD

		State.HURT:
			velocity.x = move_toward(velocity.x, 0.0, 260.0 * delta)
			_state_timer -= delta
			if _state_timer <= 0.0:
				state = State.APPROACH if in_territory else State.GUARD

	move_and_slide()
	global_position.x = clampf(global_position.x, territory_rect.position.x + 16.0, territory_rect.end.x - 16.0)
	_update_visual_frames(delta)

func _spawn_horizontal_bolt() -> void:
	var bolt := Area2D.new()
	bolt.name = "MageBolt"
	bolt.collision_layer = 0
	bolt.collision_mask = 1
	bolt.global_position = global_position + Vector2(_dir * 16.0, -12.0)

	var shape := CollisionShape2D.new()
	var c := CircleShape2D.new()
	c.radius = 5.0
	shape.shape = c
	bolt.add_child(shape)

	var orb := ColorRect.new()
	orb.color = Color(1.0, 0.35, 0.45, 0.95)
	orb.size = Vector2(10, 8)
	orb.position = Vector2(-5, -4)
	bolt.add_child(orb)

	var dir_x := _dir
	var life := 1.4
	bolt.body_entered.connect(func(body: Node2D) -> void:
		if body.is_in_group("player") and body.has_method("on_enemy_contact"):
			body.call("on_enemy_contact", bolt.global_position)
		bolt.queue_free()
	)
	get_parent().add_child(bolt)

	# Tween strictly horizontally (NO vertical tracking)
	var tw := bolt.create_tween()
	tw.tween_property(bolt, "position:x", bolt.position.x + dir_x * 210.0, life)
	tw.tween_callback(bolt.queue_free)

func _update_visual_frames(delta: float) -> void:
	_anim_timer += delta
	var walking := absf(velocity.x) > 4.0
	if _anim_timer >= (0.11 if walking else 0.16):
		_anim_timer = 0.0
		_anim_frame = (_anim_frame + 1) % (6 if walking else 4)
		_book_frame = (_book_frame + 1) % 8

	var row := (7 if walking else 6) if _dir >= 0.0 else (5 if walking else 4)
	if _sprite:
		_sprite.frame = row * 6 + (_anim_frame % (6 if walking else 4))
	if _book_sprite:
		var bbase := 24 if _dir >= 0.0 else 16
		var lift := -4.0 if (state == State.TELEGRAPH or state == State.CAST) else 0.0
		_book_sprite.position = Vector2(_dir * 13.0, -15.0 + lift + sin(_anim_timer * 6.0) * 1.5)
		_book_sprite.frame = bbase + _book_frame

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
		_state_timer = 0.24

func kill() -> void:
	if _alive:
		_die()

func _die() -> void:
	_alive = false
	state = State.DEAD
	if has_node("/root/AudioManager"):
		get_node("/root/AudioManager").play_sound("power_up")
	emit_signal("enemy_killed", self)
	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(self, "scale:y", 0.15, 0.18)
	tw.tween_property(self, "modulate:a", 0.0, 0.22)
	tw.chain().tween_callback(Callable(self, "queue_free"))
