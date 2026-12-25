extends Node
## NormalModeSpawner.gd
## ─────────────────────────────────────────────────────────────────
## EXCLUSIVELY for Normal Mode (Main.tscn / LevelController.gd).
## Does NOT touch DungeonMode.gd, Enemy.gd, or EntitySpawner.gd.
##
## Spawns:
##   - 5 Slime color variants (NormalSlime.gd — unaware cyclic patrol)
##   - 3 Platform-Aware Skeleton variants (Sword, Shield, Spear)
##   - 1 Elite Four-Armed Skeleton (rare, zone-restricted pursuit)
##
## Snapshots _initial_enemy_specs so Game Over / Restart restores
## 100% of the original enemy roster at their exact spawn positions.
## ─────────────────────────────────────────────────────────────────

const TILE_SIZE: int = 32

signal enemy_killed(remaining_count: int)
signal all_enemies_defeated

const SlimeScript = preload("res://Scripts/NormalSlime.gd")
const SkeletonScript = preload("res://Scripts/PlatformSkeleton.gd")
const MageScript = preload("res://Scripts/SkeletonMage.gd")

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
	var c := 0
	for e in _active_enemies:
		if is_instance_valid(e):
			c += 1
	return c

func get_active_enemies() -> Array[Node]:
	var out: Array[Node] = []
	for e in _active_enemies:
		if is_instance_valid(e):
			out.append(e)
	return out

func get_initial_enemy_count() -> int:
	return _initial_enemy_specs.size()

func respawn_original_enemies() -> void:
	clear_enemies()
	for spec in _initial_enemy_specs:
		_instantiate_from_spec(spec)
	print("[NormalModeSpawner] Respawned all %d original enemies on level restart" % _active_enemies.size())

func respawn_platforms(ld: Dictionary) -> void:
	clear_platforms()
	_spawn_platforms(ld)

func _instantiate_from_spec(spec: Dictionary) -> void:
	var kind: String = str(spec.get("kind", "slime"))
	var node: CharacterBody2D = CharacterBody2D.new()
	if kind == "skeleton":
		node.set_script(SkeletonScript)
		node.global_position = spec["pos"] as Vector2
		node.call(
			"setup_skeleton",
			int(spec["variant"]),
			int(spec["plat_id"]),
			float(spec["min_x"]),
			float(spec["max_x"]),
			float(spec["top_y"]),
			spec["tile_lookup"] as Dictionary
		)
	elif kind == "mage":
		node.set_script(MageScript)
		node.call(
			"setup_mage",
			spec["territory"] as Rect2,
			spec["pos"] as Vector2
		)
	else:
		node.set_script(SlimeScript)
		node.global_position = spec["pos"] as Vector2
		node.call(
			"setup_slime",
			int(spec["variant"]),
			int(spec["plat_id"]),
			float(spec["min_x"]),
			float(spec["max_x"]),
			float(spec["top_y"]),
			spec["tile_lookup"] as Dictionary
		)
	node.connect("enemy_killed", Callable(self, "_on_enemy_killed"))
	get_parent().add_child(node)
	_active_enemies.append(node)

func _spawn_enemies(ld: Dictionary) -> void:
	_initial_enemy_specs.clear()

	var platforms: Array = ld.get("platforms", []) as Array
	var level_w_px: float = float(ld.get("width", 38)) * TILE_SIZE
	var level_h_px: float = float(ld.get("height", 21)) * TILE_SIZE
	var spawn_x: int = int(ld.get("spawn_x", 2))
	var spawn_y: int = int(ld.get("spawn_y", 16))
	var spawn_world := Vector2(spawn_x * TILE_SIZE, spawn_y * TILE_SIZE)

	var tiles_2d: Array = ld.get("tiles", []) as Array
	var tile_lookup: Dictionary = {}
	for y in range(tiles_2d.size()):
		var row: Array = tiles_2d[y] as Array
		for x in range(row.size()):
			tile_lookup[Vector2i(x, y)] = int(row[x])

	var diff_str := "MODERATE"
	if not GameManager.current_difficulty.is_empty():
		diff_str = GameManager.current_difficulty.to_upper()

	var quota := 4
	match diff_str:
		"BEGINNER": quota = 3
		"MODERATE": quota = 4
		"ADVANCED": quota = 5
		"EXPERT": quota = 6

	var viable: Array[Dictionary] = []
	for idx in range(platforms.size()):
		var p: Dictionary = platforms[idx] as Dictionary
		var px: int = int(p.get("x", 0))
		var py: int = int(p.get("y", 0))
		var plen: int = int(p.get("length", 1))
		if bool(p.get("is_start", false)) or plen < 3:
			continue
		var center := Vector2((px + plen * 0.5) * TILE_SIZE, py * TILE_SIZE)
		if center.distance_to(spawn_world) >= 180.0 and absf(center.x - spawn_world.x) >= 96.0:
			var entry := p.duplicate()
			entry["_plat_id"] = idx
			viable.append(entry)

	if viable.is_empty():
		for idx in range(platforms.size()):
			var p: Dictionary = platforms[idx] as Dictionary
			if not bool(p.get("is_start", false)):
				var entry := p.duplicate()
				entry["_plat_id"] = idx
				viable.append(entry)

	viable.shuffle()
	var to_spawn := mini(quota, viable.size())
	if to_spawn < 1 and not platforms.is_empty():
		var fallback: Dictionary = (platforms.back() as Dictionary).duplicate()
		fallback["_plat_id"] = platforms.size() - 1
		viable = [fallback]
		to_spawn = 1

	for i in range(to_spawn):
		var plat: Dictionary = viable[i]
		var px: int = int(plat.get("x", 0))
		var py: int = int(plat.get("y", 0))
		var plen: int = int(plat.get("length", 1))
		var plat_id: int = int(plat.get("_plat_id", i))

		var world_x := (px + plen * 0.5) * TILE_SIZE
		var world_y := py * TILE_SIZE - 0.5
		var min_px := px * TILE_SIZE + 10.0
		var max_px := (px + plen) * TILE_SIZE - 10.0
		var top_y := float(py) * TILE_SIZE

		var spec: Dictionary
		# Balanced Normal Mode mix: slimes, platform-bound skeletons (Fighter/Guard/Rogue),
		# and 1 rare SkeletonMage (the ONLY skeleton that approaches the player)
		if i == to_spawn - 1 and (diff_str == "ADVANCED" or diff_str == "EXPERT" or plen >= 4):
			var terr_left := maxf(TILE_SIZE, world_x - 220.0)
			var terr_right := minf(level_w_px - TILE_SIZE, world_x + 220.0)
			spec = {
				"kind": "mage",
				"pos": Vector2(world_x, world_y),
				"territory": Rect2(terr_left, 0.0, terr_right - terr_left, level_h_px),
			}
		elif i % 2 == 1 and plen >= 3:
			var weapon_variant := (i / 2) % 3 # 0=Fighter(Sword), 1=Guard(Shield+Pike), 2=Rogue(Dagger)
			spec = {
				"kind": "skeleton",
				"variant": weapon_variant,
				"plat_id": plat_id,
				"pos": Vector2(world_x, world_y),
				"min_x": min_px,
				"max_x": max_px,
				"top_y": top_y,
				"tile_lookup": tile_lookup
			}
		else:
			var slime_variant := i % 5 # 0=Green, 1=Blue, 2=Red, 3=Purple, 4=Golden
			spec = {
				"kind": "slime",
				"variant": slime_variant,
				"plat_id": plat_id,
				"pos": Vector2(world_x, world_y),
				"min_x": min_px,
				"max_x": max_px,
				"top_y": top_y,
				"tile_lookup": tile_lookup
			}

		_initial_enemy_specs.append(spec)
		_instantiate_from_spec(spec)

	print("[NormalModeSpawner] Spawned %d enemies (Difficulty: %s)" % [_active_enemies.size(), diff_str])

func _on_enemy_killed(enemy_node: Node) -> void:
	if _active_enemies.has(enemy_node):
		_active_enemies.erase(enemy_node)
	var remaining := get_active_enemy_count()
	emit_signal("enemy_killed", remaining)
	if remaining <= 0:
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
		var wtex_path := "res://Assets/sprites/world_tileset.png"
		if ResourceLoader.exists(wtex_path):
			spr.texture = load(wtex_path) as Texture2D
			spr.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
			spr.region_enabled = true
			spr.region_rect = Rect2(0, 0, 16, 16)
			spr.scale = Vector2(2.0, 2.0)
		node.add_child(spr)
		get_parent().add_child(node)
		_active_platforms.append(node)
