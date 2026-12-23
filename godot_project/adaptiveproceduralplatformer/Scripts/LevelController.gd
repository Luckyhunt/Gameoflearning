## LevelController.gd
## ─────────────────────────────────────────────────────────────────
## Owns one level's lifecycle: generation, rendering, entities,
## player spawn, and gameplay overlap checks (exit, coins,
## checkpoints, hazards).
##
## Main.gd wires session/UI modules and forwards high-level requests.
## ─────────────────────────────────────────────────────────────────

extends Node

# Reference to PlayerEnums for tile type constants
const PlayerEnums = preload("res://Scripts/PlayerEnums.gd")

signal player_died(death_type: String)
signal level_complete(stats: Dictionary)
signal checkpoint_reached
signal level_ready(level_num: int, width: int, height: int)
signal biome_changed(label: String, is_mixed: bool, changed: bool)

const TILE_SIZE: int = 32

var bridge: EngineBridge = null
var layer: TileMapLayer = null

var player_node: Node = null
var current_level_data: Dictionary = {}

var _renderer: Node = null   # LevelRenderer
var _spawner: Node = null    # EntitySpawner
var _game_mgr: Node = null   # GameManager reference for pause/game-over gating
var _visual_manager: Node = null  # VisualManager for theme and particles
var _level_complete_triggered: bool = false
var _perf_history: Array[float] = []
var _last_block_perf: float = 0.55

# ─────────────────────────────────────────────────────────────────
func setup(p_bridge: EngineBridge, p_layer: TileMapLayer, p_game_mgr: Node) -> void:
	bridge = p_bridge
	layer = p_layer
	_game_mgr = p_game_mgr

	_renderer = _load_module("res://Scripts/LevelRenderer.gd")
	_spawner = _load_module("res://Scripts/NormalModeSpawner.gd")
	(_renderer as Node).set("layer", layer)

	layer.tile_set = (_renderer as Node).call("build_tileset") as TileSet
	
	# Wire spawner enemy elimination signals
	if _spawner:
		_spawner.connect("all_enemies_defeated", Callable(self, "_on_all_enemies_defeated"))
		_spawner.connect("enemy_killed", Callable(self, "_on_spawner_enemy_killed"))
	
	# Initialize visual manager
	_visual_manager = get_node_or_null("/root/VisualManager")
	if not _visual_manager:
		_visual_manager = preload("res://Scenes/VisualManager.tscn").instantiate()
		_visual_manager.name = "VisualManager"
		get_tree().root.call_deferred("add_child", _visual_manager)
	
	# Connect visual manager signals
	_visual_manager.connect("visual_ready", _on_visual_ready)

func record_level_performance(stats: Dictionary) -> void:
	# Compute normalized performance score [0.0..1.0] for 5-level biome selection
	var deaths: int = int(stats.get("deaths", 0))
	var time_sec: float = float(stats.get("time_sec", 30.0))
	var jump_acc: float = clampf(float(stats.get("jump_accuracy", 0.7)), 0.0, 1.0)
	var time_score: float = clampf(1.0 - (time_sec - 12.0) / 75.0, 0.1, 1.0)
	var death_penalty: float = clampf(float(deaths) * 0.22, 0.0, 0.75)
	var local_perf: float = clampf(0.45 * time_score + 0.35 * jump_acc + 0.20 * (1.0 - death_penalty), 0.0, 1.0)
	if bridge and is_instance_valid(bridge) and bridge.has_method("get_skill_score"):
		local_perf = lerpf(local_perf, float(bridge.get_skill_score()), 0.45)
	_perf_history.append(local_perf)
	if _perf_history.size() > 5:
		_perf_history.remove_at(0)
	var total: float = 0.0
	for p in _perf_history:
		total += p
	_last_block_perf = total / float(maxi(_perf_history.size(), 1))

# ─────────────────────────────────────────────────────────────────
func generate_level(level_num: int) -> bool:
	_level_complete_triggered = false
	(_spawner as Node).call("clear_all")

	var diff_str := "MODERATE"
	if _game_mgr and "current_difficulty" in _game_mgr and str(_game_mgr.get("current_difficulty")) != "":
		diff_str = str(_game_mgr.get("current_difficulty")).to_upper()

	var ld: Dictionary = PygamePlatformGenerator.generate_level(level_num, 0, diff_str)

	if int(ld.get("width", 0)) <= 0:
		push_error("[LevelController] Level generation returned empty level!")
		return false

	# Select biome theme (changes every 5 levels cleared based on performance; mixed after level 50)
	var biome_info: Dictionary = {"biomes": [0], "is_mixed": false, "label": "GREEN", "changed": false}
	if _visual_manager and _visual_manager.has_method("select_theme_for_level"):
		var perf_for_biome: float = _last_block_perf
		if _perf_history.is_empty() and bridge and is_instance_valid(bridge) and bridge.has_method("get_skill_score"):
			perf_for_biome = float(bridge.get_skill_score())
		biome_info = _visual_manager.call("select_theme_for_level", level_num, perf_for_biome) as Dictionary
	if _renderer and _renderer.has_method("set_biome_config"):
		_renderer.call("set_biome_config", biome_info.get("biomes", [0]), bool(biome_info.get("is_mixed", false)))

	current_level_data = ld
	(_renderer as Node).call("render", ld)
	(_spawner as Node).call("spawn_all", ld)

	emit_signal("biome_changed", str(biome_info.get("label", "GREEN")), bool(biome_info.get("is_mixed", false)), bool(biome_info.get("changed", false)))

	var spawn_pos: Vector2 = _renderer.get("spawn_world_pos") as Vector2
	_spawn_or_reposition_player(spawn_pos)

	emit_signal(
		"level_ready",
		level_num,
		int(ld.get("width", 0)),
		int(ld.get("height", 0))
	)

	print("[LevelController] Level %d generated — %dx%d with %d enemies" % [
		level_num,
		int(ld.get("width", 0)),
		int(ld.get("height", 0)),
		_spawner.call("get_active_enemy_count") if _spawner else 0
	])
	return true

func _on_all_enemies_defeated() -> void:
	if _level_complete_triggered:
		return
	_level_complete_triggered = true
	print("[LevelController] ALL ENEMIES DEFEATED! Advancing sequentially to next level...")
	if player_node and is_instance_valid(player_node):
		player_node.call("on_all_enemies_cleared")

func restart_level(lives: int = 3) -> void:
	_level_complete_triggered = false
	if _spawner:
		if _spawner.has_method("respawn_original_enemies"):
			_spawner.call("respawn_original_enemies")
		if _spawner.has_method("respawn_platforms") and not current_level_data.is_empty():
			_spawner.call("respawn_platforms", current_level_data)
	if player_node == null:
		return
	var spawn_pos: Vector2 = _renderer.get("spawn_world_pos") as Vector2
	player_node.call("reset_level_stats", lives)
	player_node.set("global_position", spawn_pos)
	player_node.set("velocity", Vector2.ZERO)
	var cam := player_node.get_node_or_null("Camera2D")
	if cam and cam.has_method("reset_camera_to_target"):
		cam.call("reset_camera_to_target")

# ─────────────────────────────────────────────────────────────────
func process_frame() -> void:
	if _game_mgr == null or player_node == null:
		return
	var is_p = _game_mgr.get("is_paused")
	var is_go = _game_mgr.get("is_game_over")
	if (is_p != null and is_p == true) or (is_go != null and is_go == true):
		return

func get_hud_snapshot() -> Dictionary:
	if player_node == null or _game_mgr == null:
		return {}
	var enemy_count: int = 0
	if _spawner and is_instance_valid(_spawner) and _spawner.has_method("get_active_enemy_count"):
		enemy_count = int(_spawner.call("get_active_enemy_count"))
	
	return {
		"level_number": int(_game_mgr.get("level_number")),
		"elapsed_time": float(player_node.call("get_timer")),
		"enemies_remaining": enemy_count,
		"progress": 0.0,
	}

# ─────────────────────────────────────────────────────────────────
func _spawn_or_reposition_player(spawn_pos: Vector2, lives: int = 3) -> void:
	if player_node == null:
		var pscene_res: Resource = load("res://Scenes/Player.tscn")
		if pscene_res:
			player_node = (pscene_res as PackedScene).instantiate()
		else:
			var pscript_res: Resource = load("res://Scripts/Player.gd")
			if pscript_res == null:
				push_error("[LevelController] Player script not found")
				return
			var cb := CharacterBody2D.new()
			cb.set_script(pscript_res)
			player_node = cb

		add_child(player_node)
		player_node.add_to_group("player")

		player_node.connect("player_died", _on_player_died)
		player_node.connect("level_complete", _on_level_complete)
		player_node.connect("request_restart", Callable(_game_mgr, "restart_level"))
		player_node.connect("request_pause", Callable(_game_mgr, "toggle_pause"))
		player_node.connect("coin_collected", _on_coin_collected)
		player_node.connect("checkpoint_reached", _on_checkpoint_reached)

	player_node.call("setup", spawn_pos, lives)
	player_node.call("set_tile_lookup", (_renderer as Node).call("build_tile_lookup"))
	
	# Set camera bounds based on actual level dimensions
	var level_width: int = int(_renderer.get("level_width"))
	var level_height: int = int(_renderer.get("level_height"))
	if level_width <= 0: level_width = 38
	if level_height <= 0: level_height = 21
	var bounds := Rect2(0, 0, level_width * TILE_SIZE, level_height * TILE_SIZE)
	player_node.call("set_camera_bounds", bounds)

# ─────────────────────────────────────────────────────────────────
func _tile_of_player() -> Vector2i:
	var pos: Vector2 = player_node.get("global_position") as Vector2
	return Vector2i(int(pos.x / TILE_SIZE), int(pos.y / TILE_SIZE))

func _check_coin_overlaps() -> void:
	var pt := _tile_of_player()
	var coins: Array = _renderer.get("live_coin_tiles") as Array
	if coins.find(pt) != -1:
		(_renderer as Node).call("collect_coin", pt)
		player_node.call("on_coin_collected", pt)
		# Spawn coin particles
		if _visual_manager:
			var player_pos := player_node.get("global_position") as Vector2
			_visual_manager.call("spawn_coin", player_pos)

func _check_checkpoint_overlaps() -> void:
	var pt := _tile_of_player()
	var cps: Dictionary = _renderer.get("live_checkpoint_tiles") as Dictionary
	if cps.has(pt):
		var wp: Vector2 = cps[pt] as Vector2
		player_node.call("on_checkpoint_hit", pt, wp)
		(_renderer as Node).call("consume_checkpoint", pt)
		# Spawn checkpoint particles
		if _visual_manager:
			var player_pos := player_node.get("global_position") as Vector2
			_visual_manager.call("spawn_checkpoint", player_pos)
		emit_signal("checkpoint_reached")

func _check_hazard_overlaps() -> void:
	pass

# ─────────────────────────────────────────────────────────────────
func _on_spawner_enemy_killed(remaining_count: int) -> void:
	print("[LevelController] Enemy eliminated. Remaining: %d" % remaining_count)
	if remaining_count <= 0:
		_on_all_enemies_defeated()

func _on_player_died(death_type: String) -> void:
	emit_signal("player_died", death_type)

func _on_level_complete(stats: Dictionary) -> void:
	record_level_performance(stats)
	emit_signal("level_complete", stats)

func _on_visual_ready() -> void:
	# Visual system is ready, can now apply themes
	pass

func _on_coin_collected(_tile_pos: Vector2i) -> void:
	pass

func _on_checkpoint_reached(_tile_pos: Vector2i) -> void:
	pass

# ─────────────────────────────────────────────────────────────────
func _load_module(path: String) -> Node:
	var res: Resource = load(path)
	if res == null:
		push_error("[LevelController] Module not found: " + path)
		return Node.new()
	var node := Node.new()
	node.set_script(res)
	node.name = path.get_file().get_basename()
	add_child(node)
	return node
