extends CharacterBody2D
class_name NormalSlime
# ============================================================
# NormalSlime.gd — Normal Mode Slime Variants (5 Colors)
# ============================================================
# Preserves exact existing Enemy.gd cyclic patrol behavior:
#   - NO player detection
#   - NO chasing
#   - NO proximity reaction
#   - Stays strictly within assigned platform boundaries
# Used EXCLUSIVELY in Normal Mode (Dungeon Mode remains untouched).
# ============================================================

signal enemy_killed(enemy_ref: Node)

const TILE_SIZE: float = 32.0
const GRAVITY: float = 800.0
const DAMAGE_INTERVAL: float = 0.8

enum SlimeVariant {
	GREEN = 0,
	BLUE = 1,
	RED = 2,
	PURPLE = 3,
	GOLDEN = 4
}

var variant: SlimeVariant = SlimeVariant.GREEN
var patrol_speed: float = 36.0
var platform_id: int = -1
var platform_min_x: float = -99999.0
var platform_max_x: float = 99999.0
var platform_top_y: float = 0.0

var _dir: float = 1.0
var _alive: bool = true
var _sprite: Sprite2D = null
var _anim_timer: float = 0.0
var _anim_frame: int = 0
var _tile_lookup: Dictionary = {}
var _overlapping_players: Array = []
var _damage_cooldown: float = 0.0

const TEXTURE_MAP := {
	SlimeVariant.GREEN: "res://Assets/sprites/slime_green.png",
	SlimeVariant.BLUE: "res://Assets/sprites/enemies/slimes/slime_blue.png",
	SlimeVariant.RED: "res://Assets/sprites/enemies/slimes/slime_red.png",
	SlimeVariant.PURPLE: "res://Assets/sprites/slime_purple.png",
	SlimeVariant.GOLDEN: "res://Assets/sprites/enemies/slimes/slime_golden.png",
}

const SPEED_MAP := {
	SlimeVariant.GREEN: 36.0,
	SlimeVariant.BLUE: 56.0,
	SlimeVariant.RED: 44.0,
	SlimeVariant.PURPLE: 50.0,
	SlimeVariant.GOLDEN: 64.0,
}

func _ready() -> void:
	add_to_group("enemies")
	_setup_visuals()
	_setup_collision()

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

func setup_slime(p_variant: int, p_plat_id: int, min_x: float, max_x: float, top_y: float, tile_lookup: Dictionary = {}) -> void:
	variant = clampi(p_variant, 0, 4) as SlimeVariant
	platform_id = p_plat_id
	platform_min_x = min_x
	platform_max_x = max_x
	platform_top_y = top_y
	_tile_lookup = tile_lookup
	patrol_speed = float(SPEED_MAP.get(variant, 36.0))
	if _sprite:
		var tp: String = str(TEXTURE_MAP.get(variant, TEXTURE_MAP[SlimeVariant.GREEN]))
		var tex := _load_tex(tp)
		if tex:
			_sprite.texture = tex

func _setup_visuals() -> void:
	_sprite = Sprite2D.new()
	_sprite.name = "Sprite2D"
	var tp: String = str(TEXTURE_MAP.get(variant, TEXTURE_MAP[SlimeVariant.GREEN]))
	var tex := _load_tex(tp)
	if tex:
		_sprite.texture = tex
	_sprite.hframes = 4
	_sprite.vframes = 3
	_sprite.frame = 0
	_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_sprite.scale = Vector2(1.35, 1.35)
	_sprite.position = Vector2(0, -16.2)
	add_child(_sprite)

func _setup_collision() -> void:
	collision_layer = 2
	collision_mask = 1

	var cs := CollisionShape2D.new()
	cs.name = "CollisionShape2D"
	var box := RectangleShape2D.new()
	box.size = Vector2(20, 18)
	cs.shape = box
	cs.position = Vector2(0, -9)
	cs.debug_color = Color(0, 0, 0, 0)
	add_child(cs)

	var side_area := Area2D.new()
	side_area.name = "SideDamageArea"
	side_area.collision_layer = 0
	side_area.collision_mask = 1
	var scs := CollisionShape2D.new()
	var sbox := RectangleShape2D.new()
	sbox.size = Vector2(22, 12)
	scs.shape = sbox
	scs.position = Vector2(0, -7)
	scs.debug_color = Color(0, 0, 0, 0)
	side_area.add_child(scs)
	add_child(side_area)
	side_area.body_entered.connect(_on_side_body_entered)
	side_area.body_exited.connect(_on_side_body_exited)

func _physics_process(delta: float) -> void:
	if not _alive:
		return

	if not is_on_floor():
		velocity.y += GRAVITY * delta
	else:
		velocity.y = 0.0

	# Strict cyclic platform patrol — unaware of player proximity
	var cur_x := global_position.x
	if cur_x <= platform_min_x:
		global_position.x = platform_min_x
		_dir = 1.0
	elif cur_x >= platform_max_x:
		global_position.x = platform_max_x
		_dir = -1.0
	elif not _can_move_ahead(_dir):
		_dir *= -1.0

	velocity.x = _dir * patrol_speed
	move_and_slide()

	if platform_min_x > -90000.0 and platform_max_x < 90000.0:
		global_position.x = clampf(global_position.x, platform_min_x, platform_max_x)

	_update_animation(delta)

	if _damage_cooldown > 0.0:
		_damage_cooldown -= delta
	if not _overlapping_players.is_empty() and _damage_cooldown <= 0.0:
		for p in _overlapping_players:
			if is_instance_valid(p) and p.is_in_group("player"):
				if p.has_method("is_invincible") and p.call("is_invincible"):
					continue
				if p.has_method("on_enemy_contact"):
					p.call("on_enemy_contact", global_position)
					_damage_cooldown = DAMAGE_INTERVAL
					break

func _can_move_ahead(dir_x: float) -> bool:
	if _tile_lookup.is_empty():
		return true
	var check_x := global_position.x + dir_x * 16.0
	var foot_y := global_position.y + 6.0
	var wall_y := global_position.y - 8.0
	var tile_ahead := Vector2i(int(check_x / TILE_SIZE), int(wall_y / TILE_SIZE))
	var tile_foot := Vector2i(int(check_x / TILE_SIZE), int(foot_y / TILE_SIZE))
	if _tile_lookup.get(tile_ahead, 0) == 1:
		return false
	if _tile_lookup.get(tile_foot, 0) == 0:
		return false
	return true

func _update_animation(delta: float) -> void:
	if not _sprite:
		return
	_sprite.flip_h = (_dir > 0.0)
	_anim_timer += delta
	if _anim_timer >= 0.16:
		_anim_timer = 0.0
		_anim_frame = (_anim_frame + 1) % 4
		_sprite.frame = _anim_frame

func _on_side_body_entered(body: Node2D) -> void:
	if not _alive:
		return
	if body.is_in_group("player"):
		if "velocity" in body and float(body.get("velocity").y) > 20.0 and body.global_position.y < global_position.y - 6.0:
			return
		if not _overlapping_players.has(body):
			_overlapping_players.append(body)

func _on_side_body_exited(body: Node2D) -> void:
	_overlapping_players.erase(body)

func stomp_kill(player: Node2D) -> void:
	if not _alive:
		return
	_alive = false
	_overlapping_players.clear()
	if "velocity" in player:
		player.velocity.y = -380.0
	if has_node("/root/AudioManager"):
		get_node("/root/AudioManager").play_sound("power_up")
	if _sprite:
		var tw := create_tween()
		tw.set_parallel(true)
		tw.tween_property(_sprite, "scale:y", 0.1, 0.1)
		tw.tween_property(_sprite, "scale:x", 1.4, 0.1)
		tw.tween_property(_sprite, "modulate:a", 0.0, 0.18)
		tw.chain().tween_callback(Callable(self, "_finish_kill"))
	else:
		_finish_kill()

func kill() -> void:
	if not _alive:
		return
	_alive = false
	_finish_kill()

func _finish_kill() -> void:
	emit_signal("enemy_killed", self)
	queue_free()
