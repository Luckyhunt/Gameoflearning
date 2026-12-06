## Main.gd
## ─────────────────────────────────────────────────────────────────
## Scene bootstrap — wires session/UI modules to LevelController.
## ─────────────────────────────────────────────────────────────────

extends Node

var bridge: EngineBridge = null
var layer: TileMapLayer = null
var hud_node: Node = null

var _level_controller: Node = null   # LevelController
var _game_mgr: Node = null           # GameManager
var _analytics: Node = null          # Analytics

var _pause_overlay: CanvasLayer = null
var _fade_rect: ColorRect = null

func _ready() -> void:
	get_tree().debug_collisions_hint = false
	get_tree().debug_paths_hint = false
	get_tree().debug_navigation_hint = false
	print("=".repeat(44))
	print("[APLG] Adaptive Platform Generation Framework")
	print("=".repeat(44))

	bridge = $EngineBridge as EngineBridge
	layer = $TileMapLayer as TileMapLayer

	if bridge == null:
		push_error("[Main] EngineBridge node not found!")
		return
	if layer == null:
		push_error("[Main] TileMapLayer node not found!")
		return

	_level_controller = _load_module("res://Scripts/LevelController.gd")
	_game_mgr = _load_module("res://Scripts/GameManager.gd")
	_analytics = _load_module("res://Scripts/Analytics.gd")

	var bg_script: Resource = load("res://Scripts/BackgroundParallax.gd")
	if bg_script:
		var bg_parallax := ParallaxBackground.new()
		bg_parallax.set_script(bg_script)
		add_child(bg_parallax)
		move_child(bg_parallax, 0)

	(_analytics as Node).set("bridge", bridge)

	var hud_res: Resource = load("res://Scenes/HUD.tscn")
	if hud_res:
		hud_node = (hud_res as PackedScene).instantiate()
		add_child(hud_node)
		hud_node.set("bridge", bridge)

	_fade_rect = ColorRect.new()
	_fade_rect.color = Color(0, 0, 0, 0)
	_fade_rect.z_index = 100
	_fade_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fade_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	var fade_canvas := CanvasLayer.new()
	fade_canvas.layer = 99
	var fade_root := Control.new()
	fade_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	fade_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	fade_root.add_child(_fade_rect)
	fade_canvas.add_child(fade_root)
	add_child(fade_canvas)

	_game_mgr.set("hud_node", hud_node)
	_game_mgr.set("fade_rect", _fade_rect)
	_pause_overlay = (_game_mgr as Node).call("build_pause_overlay") as CanvasLayer
	add_child(_pause_overlay)

	(_game_mgr as Node).request_next_level.connect(_start_new_level)
	(_game_mgr as Node).request_restart.connect(_restart_level)
	(_game_mgr as Node).request_pause_toggle.connect(_on_pause_toggled)

	(_level_controller as Node).call("setup", bridge, layer, _game_mgr)
	(_level_controller as Node).player_died.connect(_on_player_died)
	(_level_controller as Node).level_complete.connect(_on_level_complete)
	(_level_controller as Node).checkpoint_reached.connect(_on_checkpoint_reached)
	(_level_controller as Node).level_ready.connect(_on_level_ready)
	(_level_controller as Node).biome_changed.connect(_on_biome_changed)

	# Reset biome progression if starting fresh at level 1
	if int(_game_mgr.get("level_number")) <= 1:
		var vm := get_node_or_null("/root/VisualManager")
		if vm and vm.has_method("reset_progression"):
			vm.call("reset_progression")

	_start_new_level()
	if has_node("/root/AudioManager"):
		get_node("/root/AudioManager").play_music()

func _unhandled_input(event: InputEvent) -> void:
	if _game_mgr and _game_mgr.has_method("has_open_settings") and bool(_game_mgr.call("has_open_settings")):
		return
	if event is InputEventKey and event.pressed and not event.echo:
		var kev := event as InputEventKey
		if kev.keycode == KEY_ESCAPE or event.is_action_pressed("pause"):
			if _game_mgr:
				(_game_mgr as Node).call("toggle_pause")
		elif kev.keycode == KEY_R or event.is_action_pressed("restart"):
			if _game_mgr:
				(_game_mgr as Node).call("restart_level")
		elif kev.keycode == KEY_N:
			if _game_mgr:
				var is_p = _game_mgr.get("is_paused")
				if is_p != null and is_p == true:
					(_game_mgr as Node).call("toggle_pause")
				var lvl = int(_game_mgr.get("level_number"))
				_game_mgr.set("level_number", lvl + 1)
				_start_new_level()
		elif kev.keycode == KEY_M:
			if hud_node and hud_node.has_method("toggle_minimap"):
				hud_node.call("toggle_minimap")
		elif kev.keycode == KEY_TAB:
			if hud_node and hud_node.has_method("toggle_expanded_map"):
				hud_node.call("toggle_expanded_map")
		elif kev.keycode == KEY_BRACKETRIGHT or kev.keycode == KEY_EQUAL:
			if hud_node and hud_node.has_method("adjust_minimap_zoom"):
				hud_node.call("adjust_minimap_zoom", 0.5)
		elif kev.keycode == KEY_BRACKETLEFT or kev.keycode == KEY_MINUS:
			if hud_node and hud_node.has_method("adjust_minimap_zoom"):
				hud_node.call("adjust_minimap_zoom", -0.5)

func _process(_delta: float) -> void:
	(_level_controller as Node).call("process_frame")
	_update_hud()
	_update_parallax()

func _update_parallax() -> void:
	if _level_controller == null:
		return
	var pnode: Node = _level_controller.get("player_node") as Node
	if pnode and is_instance_valid(pnode):
		var pos: Vector2 = pnode.get("global_position") as Vector2
		var visual_mgr := get_node_or_null("/root/VisualManager")
		if visual_mgr and visual_mgr.has_method("set_background_scroll"):
			visual_mgr.call("set_background_scroll", pos * -1.0)

func _start_new_level() -> void:
	var level_num: int = int(_game_mgr.get("level_number"))
	if not (_level_controller as Node).call("generate_level", level_num):
		return

func _restart_level() -> void:
	if _game_mgr:
		_game_mgr.set("is_game_over", false)
		_game_mgr.set("_is_transitioning", false)
		_game_mgr.set("session_lives", 3)
	if hud_node and hud_node.has_method("hide_game_over"):
		hud_node.hide_game_over()
	(_level_controller as Node).call("restart_level", 3)
	_update_hud()

func _on_level_ready(_level_num: int, _width: int, _height: int, _lives: int = 3) -> void:
	(_game_mgr as Node).call("reset_for_new_level")
	if hud_node and hud_node.has_method("setup_minimap") and _level_controller:
		var ld: Dictionary = _level_controller.get("current_level_data") as Dictionary
		var pnode: Node2D = _level_controller.get("player_node") as Node2D
		var cam: CameraController = pnode.get_node_or_null("Camera2D") as CameraController if pnode else null
		var renderer: Node = _level_controller.get("_renderer") as Node
		var biome_grid: Array = renderer.get("tile_biome_grid") as Array if renderer else []
		hud_node.call("setup_minimap", ld, pnode, cam, biome_grid)

func _on_biome_changed(label: String, is_mixed: bool, changed: bool) -> void:
	if hud_node and hud_node.has_method("set_biome_info"):
		hud_node.call("set_biome_info", label, is_mixed, changed)

func _update_hud() -> void:
	if hud_node == null:
		return
	var snapshot: Dictionary = (_level_controller as Node).call("get_hud_snapshot") as Dictionary
	if snapshot.is_empty():
		return
	hud_node.set("level_number", snapshot.get("level_number", 1))
	hud_node.set("elapsed_time", snapshot.get("elapsed_time", 0.0))
	if snapshot.has("enemies_remaining"):
		hud_node.set("enemies_remaining", snapshot.get("enemies_remaining", 0))
	if hud_node.has_method("set_progress"):
		hud_node.call("set_progress", snapshot.get("progress", 0.0))
	var pnode = _level_controller.get("player_node") if _level_controller else null
	if pnode and is_instance_valid(pnode):
		if pnode.has_method("get_lives"):
			hud_node.set("lives", int(pnode.call("get_lives")))
		if pnode.has_method("get_deaths"):
			hud_node.set("deaths", int(pnode.call("get_deaths")))
		if hud_node.has_method("set_invincible_status") and pnode.has_method("is_invincible"):
			hud_node.call("set_invincible_status", bool(pnode.call("is_invincible")))

func _on_player_died(_death_type: String) -> void:
	if hud_node and hud_node.has_method("flash_death"):
		hud_node.flash_death()
	var pnode = _level_controller.get("player_node") if _level_controller else null
	var rem_lives: int = 0
	if pnode and is_instance_valid(pnode) and pnode.has_method("get_lives"):
		rem_lives = int(pnode.call("get_lives"))
	if _game_mgr:
		(_game_mgr as Node).call("on_player_died", rem_lives)

func _on_level_complete(stats: Dictionary) -> void:
	var lvl: int = int(_game_mgr.get("level_number")) if _game_mgr else 1
	(_analytics as Node).call("report_level_complete", stats, lvl)
	(_game_mgr as Node).call("on_level_complete")

func _on_checkpoint_reached() -> void:
	if hud_node and hud_node.has_method("flash_checkpoint"):
		hud_node.flash_checkpoint()

func _on_pause_toggled() -> void:
	if _pause_overlay:
		_pause_overlay.visible = bool(_game_mgr.get("is_paused"))

func _load_module(path: String) -> Node:
	var res: Resource = load(path)
	if res == null:
		push_error("[Main] Module not found: " + path)
		return Node.new()
	var node := Node.new()
	node.set_script(res)
	node.name = path.get_file().get_basename()
	add_child(node)
	return node
