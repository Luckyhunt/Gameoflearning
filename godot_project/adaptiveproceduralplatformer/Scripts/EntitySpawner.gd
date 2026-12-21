## EntitySpawner.gd
## ─────────────────────────────────────────────────────────────────
## Spawns and manages enemy entities and moving platforms.
## Preserves the exact initial enemy roster per level so complete
## level restarts (Game Over / R) restore 100% of original enemies.
## ─────────────────────────────────────────────────────────────────

extends Node

const TILE_SIZE: int = 32

signal enemy_killed(remaining_count: int)
signal all_enemies_defeated

var _active_enemies: Array[Node] = []
var _active_platforms: Array[Node] = []
var _initial_enemy_specs: Array[Dictionary] = []

func spawn_all(ld: Dictionary) -> void:
	clear_all()
	_spawn_enemies(ld)
	_spawn_platforms(ld)

func clear_enemies() -> void:
	for e in _active_enemies:
		if is_instance_valid(e):
			if e.get_parent():
				e.get_parent().remove_child(e)
			e.queue_free()
	_active_enemies.clear()

func clear_platforms() -> void:
	for p in _active_platforms:
		if is_instance_valid(p):
			if p.get_parent():
				p.get_parent().remove_child(p)
			p.queue_free()
	_active_platforms.clear()

func clear_all() -> void:
	clear_enemies()
	clear_platforms()

func get_active_enemy_count() -> int:
	var count := 0
	for e in _active_enemies:
		if is_instance_valid(e):
			count += 1
	return count

func get_active_enemies() -> Array[Node]:
	var valid_list: Array[Node] = []
	for e in _active_enemies:
		if is_instance_valid(e):
			valid_list.append(e)
	return valid_list

func get_initial_enemy_count() -> int:
	return _initial_enemy_specs.size()

func respawn_original_enemies() -> void:
	clear_enemies()
	var enemy_script: Resource = load("res://Scripts/Enemy.gd")
	if enemy_script == null:
		push_error("[EntitySpawner] Enemy.gd not found!")
		return
	for spec in _initial_enemy_specs:
		_instantiate_enemy_from_spec(enemy_script, spec)
	print("[EntitySpawner] Respawned all %d original enemies on level restart" % _active_enemies.size())

func respawn_platforms(ld: Dictionary) -> void:
	clear_platforms()
	_spawn_platforms(ld)

func _instantiate_enemy_from_spec(enemy_script: Resource, spec: Dictionary) -> void:
	var enemy_node := CharacterBody2D.new()
	enemy_node.set_script(enemy_script)
	enemy_node.global_position = spec["pos"] as Vector2
	enemy_node.call(
		"setup",
		int(spec["type"]),
		float(spec["min_x"]),
		float(spec["max_x"]),
		spec["tile_lookup"] as Dictionary
	)
	enemy_node.connect("enemy_killed", Callable(self, "_on_enemy_killed"))
	get_parent().add_child(enemy_node)
	_active_enemies.append(enemy_node)

func _spawn_enemies(ld: Dictionary) -> void:
	_initial_enemy_specs.clear()

	var enemy_script: Resource = load("res://Scripts/Enemy.gd")
	if enemy_script == null:
		push_error("[EntitySpawner] Enemy.gd not found!")
		return

	var platforms: Array = ld.get("platforms", []) as Array
	var spawn_x: int = int(ld.get("spawn_x", 2))
	var spawn_y: int = int(ld.get("spawn_y", 16))
	var spawn_world := Vector2(spawn_x * TILE_SIZE, spawn_y * TILE_SIZE)

	# Determine difficulty
	var diff_str := "MODERATE"
	if not GameManager.current_difficulty.is_empty():
		diff_str = GameManager.current_difficulty.to_upper()
	elif ld.has("stats"):
		var stats: Dictionary = ld.get("stats") as Dictionary
		var diff_score: float = float(stats.get("difficulty_score", 0.4))
		if diff_score < 0.4: diff_str = "BEGINNER"
		elif diff_score < 0.65: diff_str = "MODERATE"
		elif diff_score < 0.85: diff_str = "ADVANCED"
		else: diff_str = "EXPERT"

	var quota: int = 3
	var purple_ratio: float = 0.33
	if diff_str == "BEGINNER":
		quota = 2
		purple_ratio = 0.0
	elif diff_str == "MODERATE":
		quota = 3
		purple_ratio = 0.34
	elif diff_str == "ADVANCED":
		quota = 4
		purple_ratio = 0.50
	elif diff_str == "EXPERT":
		quota = 5
		purple_ratio = 0.70

	var viable_platforms: Array = []
	for p_raw in platforms:
		var p: Dictionary = p_raw as Dictionary
		var px: int = int(p.get("x", 0))
		var py: int = int(p.get("y", 0))
		var plen: int = int(p.get("length", 1))
		var is_start: bool = bool(p.get("is_start", false))

		if is_start or plen < 2:
			continue

		var center_world := Vector2((px + plen / 2.0) * TILE_SIZE, py * TILE_SIZE)
		var dx := absf(center_world.x - spawn_world.x)
		if center_world.distance_to(spawn_world) >= 200.0 and dx >= 80.0:
			viable_platforms.append(p)

	if viable_platforms.is_empty():
		for p_raw in platforms:
			var p: Dictionary = p_raw as Dictionary
			if not bool(p.get("is_start", false)):
				viable_platforms.append(p)

	viable_platforms.shuffle()

	var to_spawn: int = mini(quota, viable_platforms.size())
	if to_spawn < 1 and not platforms.is_empty():
		to_spawn = 1
		viable_platforms = [platforms.back()]

	var tiles_2d: Array = ld.get("tiles", []) as Array
	var tile_lookup: Dictionary = {}
	for y in range(tiles_2d.size()):
		var row: Array = tiles_2d[y] as Array
		for x in range(row.size()):
			tile_lookup[Vector2i(x, y)] = int(row[x])

	var purple_count: int = int(round(to_spawn * purple_ratio))

	for i in range(to_spawn):
		var plat: Dictionary = viable_platforms[i] as Dictionary
		var px: int = int(plat.get("x", 0))
		var py: int = int(plat.get("y", 0))
		var plen: int = int(plat.get("length", 1))

		var world_x := (px + plen / 2.0) * TILE_SIZE
		var world_y := py * TILE_SIZE - 0.5
		var min_patrol_x: float = px * TILE_SIZE + 10.0
		var max_patrol_x: float = (px + plen) * TILE_SIZE - 10.0
		var etype: int = 1 if i < purple_count else 0

		var spec := {
			"type": etype,
			"pos": Vector2(world_x, world_y),
			"min_x": min_patrol_x,
			"max_x": max_patrol_x,
			"tile_lookup": tile_lookup
		}
		_initial_enemy_specs.append(spec)
		_instantiate_enemy_from_spec(enemy_script, spec)

	print("[EntitySpawner] Spawned %d platform-bounded enemies (Difficulty: %s)" % [_active_enemies.size(), diff_str])

func _on_enemy_killed(enemy_node: Node) -> void:
	if _active_enemies.has(enemy_node):
		_active_enemies.erase(enemy_node)
	var remaining := get_active_enemy_count()
	emit_signal("enemy_killed", remaining)
	print("[EntitySpawner] Enemy killed! %d remaining" % remaining)

	if remaining <= 0:
		print("[EntitySpawner] All enemies defeated! Emitting all_enemies_defeated")
		emit_signal("all_enemies_defeated")

func _spawn_platforms(ld: Dictionary) -> void:
	var moving: Array = ld.get("moving_platforms", []) as Array
	if moving.is_empty():
		return

	var plat_script: Resource = load("res://Scripts/MovingPlatform.gd")
	if plat_script == null:
		return

	for raw in moving:
		var pd: Dictionary = raw as Dictionary
		var node := AnimatableBody2D.new()
		node.set_script(plat_script)
		node.global_position = Vector2(
			int(pd.get("x", 0)) * TILE_SIZE + TILE_SIZE / 2.0,
			int(pd.get("y", 0)) * TILE_SIZE + TILE_SIZE / 2.0
		)
		var spr := Sprite2D.new()
		spr.name = "Sprite2D"
		var wtex_path: String = "res://Assets/sprites/world_tileset.png"
		if ResourceLoader.exists(wtex_path):
			spr.texture = load(wtex_path) as Texture2D
			spr.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
			spr.region_enabled = true
			spr.region_rect = Rect2(0, 0, 16, 16)
			spr.scale = Vector2(2.0, 2.0)
		node.add_child(spr)

		get_parent().add_child(node)
		_active_platforms.append(node)
