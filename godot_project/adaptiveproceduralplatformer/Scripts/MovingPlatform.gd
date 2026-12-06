extends AnimatableBody2D
# ============================================================
# MovingPlatform.gd
# Smooth horizontal oscillation using AnimatableBody2D with
# sync_to_physics so riders move cleanly without jitter.
# ============================================================

@export var move_range: float = 64.0   # px
@export var move_speed: float = 60.0   # px/sec

var _start_pos: Vector2
var _dir: float = 1.0

func _ready() -> void:
	sync_to_physics = true
	collision_layer = 1
	collision_mask = 0
	_start_pos = global_position
	_ensure_collision()

func _ensure_collision() -> void:
	if has_node("CollisionShape2D"):
		return
	var cs := CollisionShape2D.new()
	cs.name = "CollisionShape2D"
	var rect := RectangleShape2D.new()
	rect.size = Vector2(48, 16)
	cs.shape = rect
	cs.one_way_collision = false
	add_child(cs)

func _physics_process(delta: float) -> void:
	var next_x := global_position.x + _dir * move_speed * delta
	if next_x > _start_pos.x + move_range:
		next_x = _start_pos.x + move_range
		_dir = -1.0
	elif next_x < _start_pos.x - move_range:
		next_x = _start_pos.x - move_range
		_dir = 1.0
	global_position.x = next_x
