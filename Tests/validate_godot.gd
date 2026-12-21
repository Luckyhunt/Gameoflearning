extends SceneTree

var failures: Array[String] = []

func _assert(cond: bool, msg: String) -> void:
	if not cond:
		failures.append(msg)
		printerr("[FAIL] ", msg)
	else:
		print("[PASS] ", msg)

func _initialize() -> void:
	call_deferred("_run_tests")

func _run_tests() -> void:
	await process_frame
	print("=== APLG Godot Integration Test Suite ===")

	# 1. ArtDirector 5-level performance biome switching + post-50 mixed mode
	var art_script := load("res://Scripts/ArtDirector.gd") as GDScript
	var art: Object = art_script.new()
	var b1: Dictionary = art.configure_for_level(1, 0.9)
	_assert(b1["label"] == "GREEN" and not b1["is_mixed"], "Level 1 starts in GREEN single biome")
	var b5: Dictionary = art.configure_for_level(5, 0.9)
	_assert(b5["label"] == "GREEN", "Level 5 remains in GREEN biome before 5-level clear")
	var b6_high: Dictionary = art.configure_for_level(6, 0.85)
	_assert(b6_high["label"] == "LAVA" and b6_high["changed"], "Level 6 switches to LAVA on high performance")

	art.reset_progression()
	art.configure_for_level(5, 0.40)
	var b6_low: Dictionary = art.configure_for_level(6, 0.40)
	_assert(b6_low["label"] == "ICE" and b6_low["changed"], "Level 6 switches to ICE on lower/steady performance")

	var b51: Dictionary = art.configure_for_level(51, 0.65)
	_assert(b51["is_mixed"] == true and (b51["biomes"] as Array).size() >= 2, "Level 51+ enables mixed-biome mode: " + str(b51["label"]))
	var b56: Dictionary = art.configure_for_level(56, 0.80)
	_assert(b56["is_mixed"] == true, "Level 56 remains in mixed-biome mode: " + str(b56["label"]))
	art.free()

	# 2. PygamePlatformGenerator across difficulties
	for diff in ["BEGINNER", "MODERATE", "ADVANCED", "EXPERT"]:
		var ld: Dictionary = PygamePlatformGenerator.generate_level(6, 12345, diff)
		_assert(int(ld.get("width", 0)) == 38 and int(ld.get("height", 0)) == 21, "Generated 38x21 level for " + diff)
		_assert((ld.get("platforms", []) as Array).size() >= 8, "Generated multi-tier platforms for " + diff)

	# 3. LevelRenderer unified TileSet & mixed-biome rendering
	var host := Node2D.new()
	root.add_child(host)
	var tlayer := TileMapLayer.new()
	host.add_child(tlayer)
	var lr: Node = (load("res://Scripts/LevelRenderer.gd") as GDScript).new()
	host.add_child(lr)
	lr.set("layer", tlayer)
	var ts: TileSet = lr.call("build_tileset") as TileSet
	tlayer.tile_set = ts
	_assert(ts != null and ts.tile_size == Vector2i(32, 32), "LevelRenderer built 32x32 unified TileSet")

	var sample_ld := PygamePlatformGenerator.generate_level(52, 777, "ADVANCED")
	lr.call("set_biome_config", [0, 1, 2], true)
	lr.call("render", sample_ld)
	_assert(tlayer.get_used_cells().size() > 50, "LevelRenderer populated TileMapLayer cells in mixed mode")
	var decor := host.get_node_or_null("DecorPropLayer") as TileMapLayer
	_assert(decor != null, "LevelRenderer created DecorPropLayer for environmental props")

	# 4. Player.tscn & CameraController
	var pscene := load("res://Scenes/Player.tscn") as PackedScene
	var player := pscene.instantiate() as CharacterBody2D
	host.add_child(player)
	await process_frame
	var cs := player.get_node("CollisionShape2D") as CollisionShape2D
	var spr := player.get_node("Sprite2D") as Sprite2D
	var cam := player.get_node("Camera2D") as CameraController
	_assert(spr.scale == Vector2(1.5, 1.5), "Player sprite scaled 1.5x to match 32px tiles")
	_assert((cs.shape as RectangleShape2D).size == Vector2(18, 28), "Player collider sized 18x28 matching sprite bounds")
	_assert(cam.zoom == Vector2(2.0, 2.0), "CameraController uses crisp 2.0x integer pixel zoom")
	cam.trigger_shake(3.0, 0.1)
	cam.set_camera_sensitivity(1.5)
	_assert(is_equal_approx(cam.sensitivity, 1.5), "CameraController sensitivity updates cleanly")

	# 5. Minimap baked texture & zoom
	var mm := Minimap.new()
	host.add_child(mm)
	await process_frame
	mm.setup_level(sample_ld, player, cam, lr.get("tile_biome_grid") as Array)
	_assert(mm._terrain_tex != null, "Minimap baked static terrain into cached ImageTexture")
	_assert(is_equal_approx(mm.adjust_zoom(0.5), 1.5), "Minimap zoom adjusts cleanly to 1.5x")

	# 6. AudioManager buses
	var am := root.get_node_or_null("AudioManager")
	_assert(am != null, "AudioManager autoload active")
	_assert(AudioServer.get_bus_index("Music") >= 0 and AudioServer.get_bus_index("SFX") >= 0 and AudioServer.get_bus_index("UI") >= 0, "AudioServer buses (Music, SFX, UI) configured")

	# 7. SettingsManager persistence round-trip
	var sm := root.get_node_or_null("SettingsManager")
	_assert(sm != null, "SettingsManager autoload active")
	if sm:
		sm.settings["camera_sensitivity"] = 1.3
		sm.settings["ui_scale"] = 1.0
		sm.save_settings()
		sm.settings["camera_sensitivity"] = 0.5
		sm.load_settings()
		_assert(is_equal_approx(float(sm.settings["camera_sensitivity"]), 1.3), "SettingsManager persisted & reloaded settings.json")

	# 8. HUD + Game Over Panel + SettingsPanel + GameManager Pause Overlay
	var hud := (load("res://Scenes/HUD.tscn") as PackedScene).instantiate()
	host.add_child(hud)
	await process_frame
	hud.set("deaths", 4)
	hud.set("elapsed_time", 75.0)
	hud.call("set_biome_info", "GREEN + LAVA", true, true)
	hud.call("show_game_over")
	var dv := hud.get_node_or_null("GameOverPanel/VBox/HBoxStats/VBoxStatsLeft/LblDeathsValue") as Label
	_assert(dv != null and dv.text == "4", "HUD GameOverPanel updates LblDeathsValue accurately")

	var sp: CanvasLayer = (load("res://Scripts/SettingsPanel.gd") as GDScript).new()
	host.add_child(sp)
	await process_frame
	_assert(sp._tab_containers.size() == 3, "SettingsPanel constructed Audio, Graphics, and Controls tabs")
	sp.queue_free()

	var gm: Node = (load("res://Scripts/GameManager.gd") as GDScript).new()
	host.add_child(gm)
	await process_frame
	var pause_ov: CanvasLayer = gm.call("build_pause_overlay") as CanvasLayer
	host.add_child(pause_ov)
	_assert(pause_ov != null, "GameManager built responsive Pause overlay")

	# 9. Verify FULL SOLID Platform Collision (no one-way pass-through anywhere)
	var atlas_src := ts.get_source(0) as TileSetAtlasSource
	var all_solid := true
	for b in range(3):
		for col in [4, 5, 6, 3]: # single, left, mid, right platform tiles
			var td := atlas_src.get_tile_data(Vector2i(col, b), 0)
			if td == null or td.is_collision_polygon_one_way(0, 0):
				all_solid = false
	_assert(all_solid, "All biome platform tiles have one_way = false (full solid collision)")

	var mp := AnimatableBody2D.new()
	mp.set_script(load("res://Scripts/MovingPlatform.gd"))
	host.add_child(mp)
	await process_frame
	var mp_cs := mp.get_node_or_null("CollisionShape2D") as CollisionShape2D
	_assert(mp_cs != null and not mp_cs.one_way_collision, "MovingPlatform collision shape has one_way_collision = false")

	# Live physics test: flat full-32x32 platform row at y=5 (world y=160..192), cols 3..7 (world x=96..256)
	var phys_layer := TileMapLayer.new()
	phys_layer.tile_set = ts
	host.add_child(phys_layer)
	for px in range(3, 8):
		phys_layer.set_cell(Vector2i(px, 5), 0, Vector2i(5, 0))
	await physics_frame
	await physics_frame

	# 9a) Upward jump into underside of full 32x32 platform (y=192) must collide & NOT pass through
	var test_body := CharacterBody2D.new()
	var test_cs := CollisionShape2D.new()
	var test_rect := RectangleShape2D.new()
	test_rect.size = Vector2(18, 28)
	test_cs.shape = test_rect
	test_body.add_child(test_cs)
	test_body.collision_layer = 1
	test_body.collision_mask = 1
	host.add_child(test_body)
	test_body.global_position = Vector2(176, 212) # directly underneath y=192
	var hit_ceiling := false
	for _step in range(12):
		test_body.velocity = Vector2(0, -420)
		test_body.move_and_slide()
		if test_body.is_on_ceiling():
			hit_ceiling = true
		await physics_frame
	_assert(hit_ceiling and test_body.global_position.y >= 192.0, "Jumping upward into full 32x32 platform underside collides solidly at y>=192 without pass-through")

	# 9b) Verify full 32x32 platform collision spans y=160..192 (check lower half at y=184)
	var full_tile_ok := true
	for b in range(3):
		for col in [3, 4, 5, 6]:
			var td_p := atlas_src.get_tile_data(Vector2i(col, b), 0)
			var pts := td_p.get_collision_polygon_points(0, 0)
			if pts.size() != 4 or not pts[2].is_equal_approx(Vector2(16, 16)):
				full_tile_ok = false
	_assert(full_tile_ok, "All platform tiles have full 32x32 collision polygons (-16,-16 to 16,16)")

	# 9b) Falling onto top of platform must land on top (y <= 160)
	test_body.global_position = Vector2(176, 120)
	var landed_top := false
	for _step in range(25):
		test_body.velocity = Vector2(0, 300)
		test_body.move_and_slide()
		if test_body.is_on_floor():
			landed_top = true
			break
		await physics_frame
	_assert(landed_top and test_body.global_position.y <= 150.0, "Falling onto platform lands cleanly on top surface")

	# 9c) Horizontal movement into side of platform must be blocked
	test_body.global_position = Vector2(80, 166) # left of col 3 (x=96)
	var hit_side := false
	for _step in range(15):
		test_body.velocity = Vector2(180, 0)
		test_body.move_and_slide()
		if test_body.is_on_wall():
			hit_side = true
			break
		await physics_frame
	_assert(hit_side and test_body.global_position.x <= 96.0, "Moving horizontally into platform side is blocked solidly")

	# 10. Verify Complete Enemy Respawn after 3-Life Exhaustion / Complete Level Restart
	GameManager.current_difficulty = "ADVANCED"
	var main_scene := (load("res://Scenes/Main.tscn") as PackedScene).instantiate()
	root.add_child(main_scene)
	await process_frame
	await process_frame

	var lc := main_scene.get("_level_controller") as Node
	var m_gm := main_scene.get("_game_mgr") as Node
	var spawner := lc.get("_spawner") as Node
	var m_player := lc.get("player_node") as Node

	var orig_enemies: Array = spawner.call("get_active_enemies") as Array
	var orig_count := orig_enemies.size()
	var specs: Array = spawner.get("_initial_enemy_specs") as Array
	_assert(orig_count >= 3 and specs.size() == orig_count, "Main scene spawned initial enemy population (%d)" % orig_count)

	var orig_positions: Array[Vector2] = []
	var orig_types: Array[int] = []
	for s in specs:
		orig_positions.append(s["pos"] as Vector2)
		orig_types.append(int(s["type"]))

	# Kill 2 enemies
	(orig_enemies[0] as Node).call("kill")
	(orig_enemies[1] as Node).call("kill")
	await process_frame
	_assert(int(spawner.call("get_active_enemy_count")) == orig_count - 2, "Killed 2 enemies; active count dropped by 2")

	# Individual death (life 3 -> 2): killed enemies MUST remain dead
	m_player.call("on_enemy_contact", Vector2.ZERO)
	await process_frame
	_assert(int(m_player.call("get_lives")) == 2, "Individual death decremented lives from 3 to 2")
	_assert(int(spawner.call("get_active_enemy_count")) == orig_count - 2, "Individual death preserved killed-enemy state")

	# Exhaust remaining 2 lives (2 -> 1 -> 0 -> Game Over)
	var ph := m_player.get_node("PlayerHealth")
	ph.set("_invincible", false)
	m_player.call("on_enemy_contact", Vector2.ZERO)
	await process_frame
	ph.set("_invincible", false)
	m_player.call("on_enemy_contact", Vector2.ZERO)
	await process_frame
	_assert(int(m_player.call("get_lives")) == 0 and bool(m_gm.get("is_game_over")), "Exhausting all 3 lives triggered Game Over")

	# Complete level restart -> ALL original enemies must respawn at exact original positions & types
	main_scene.call("_restart_level")
	var respawned: Array = spawner.call("get_active_enemies") as Array
	_assert(respawned.size() == orig_count, "Complete restart restored 100%% of original enemies (%d == %d)" % [respawned.size(), orig_count])
	_assert(int(m_player.call("get_lives")) == 3 and not bool(m_gm.get("is_game_over")), "Complete restart restored 3 lives and cleared Game Over")

	var all_matched := (respawned.size() == orig_count)
	if all_matched:
		for i in range(orig_count):
			var re := respawned[i] as Node2D
			if not re.global_position.is_equal_approx(orig_positions[i]) or int(re.get("enemy_type")) != orig_types[i] or not bool(re.get("_alive")):
				all_matched = false
	_assert(all_matched, "Every respawned enemy matches original spawn position, type, and alive state")

	# Repeat kill + restart to verify consistency
	await process_frame
	(respawned[0] as Node).call("kill")
	await process_frame
	main_scene.call("_restart_level")
	await process_frame
	_assert(int(spawner.call("get_active_enemy_count")) == orig_count, "Repeated restart consistently restored all %d enemies" % orig_count)

	# 11. Verify C++20 DungeonAbstraction GDExtension + DungeonPreview.tscn
	var dungeon_scene := (load("res://Scenes/DungeonPreview.tscn") as PackedScene).instantiate()
	root.add_child(dungeon_scene)
	await process_frame
	var ddata: Dictionary = dungeon_scene.call("generate_and_render", 424242) as Dictionary
	_assert(bool(ddata.get("valid", false)), "C++ EngineBridge.generate_dungeon_layout() succeeded")
	var d_rooms: Array = ddata.get("rooms", []) as Array
	var d_edges: Array = ddata.get("edges", []) as Array
	_assert(d_rooms.size() >= 2 and d_edges.size() == d_rooms.size() - 1,
		"DungeonPreview generated connected rooms (%d rooms, %d MST edges)" % [d_rooms.size(), d_edges.size()])
	var d_layer := dungeon_scene.get_node_or_null("TileMapLayer") as TileMapLayer
	_assert(d_layer != null and d_layer.get_used_cells().size() > 50,
		"DungeonPreview TileMapLayer rendered dungeon walls & doorways")
	dungeon_scene.queue_free()

	# 12. Verify Playable Dungeon Mode (Option A)
	var dm_scene := (load("res://Scenes/DungeonMode.tscn") as PackedScene).instantiate()
	root.add_child(dm_scene)
	await process_frame
	await process_frame
	var dm_player := dm_scene.get("player_node") as Node
	var dm_door := dm_scene.get("door_node") as Node
	var dm_enemies: Array = dm_scene.get("_active_enemies") as Array
	_assert(dm_player != null and dm_door != null, "DungeonMode spawned playable Knight and Exit AncientDoor")
	_assert(dm_enemies.size() > 0, "DungeonMode spawned combat room enemies (%d)" % dm_enemies.size())
	var dm_init_count := dm_enemies.size()
	(dm_enemies[0] as Node).call("kill")
	await process_frame
	dm_scene.call("restart_floor")
	await process_frame
	_assert((dm_scene.get("_active_enemies") as Array).size() == dm_init_count,
		"DungeonMode floor restart restored all %d enemies" % dm_init_count)
	dm_scene.queue_free()

	GameManager.current_difficulty = "BEGINNER"
	main_scene.queue_free()
	host.queue_free()
	await process_frame

	if failures.is_empty():
		print("=== ALL GODOT INTEGRATION CHECKS PASSED ===")
		quit(0)
	else:
		printerr("=== FAILURES: ", failures.size(), " ===")
		quit(1)
