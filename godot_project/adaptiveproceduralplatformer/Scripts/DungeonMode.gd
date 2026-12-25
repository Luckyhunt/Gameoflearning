## DungeonMode.gd
## ─────────────────────────────────────────────────────────────────
## Playable Dungeon Mode (Option A) powered by the C++20
## DungeonAbstraction (optimized swayam branch port).
##
## Features:
## - Connected multi-room dungeon with full solid 32x32 tiles & doors
## - Climbable staggered interior platforms inside every room
## - Playable Knight spawned in the Start room, Ancient Door in Exit room
## - Patrol slimes spawned in Combat rooms (full respawn on restart)
## - Theme-aware biome palette (GREEN -> ICE -> LAVA -> MIXED)
## - Overview Camera toggle (F) to inspect the entire generated dungeon
## - Minimap, Pause (ESC), Restart (R), New Floor (G), Main Menu
## ─────────────────────────────────────────────────────────────────

extends Node2D

const TILE_SIZE: int = 32
const UIThemeHelper = preload("res://Scripts/UIThemeHelper.gd")
const SettingsPanelScript = preload("res://Scripts/SettingsPanel.gd")
const LevelRendererScript = preload("res://Scripts/LevelRenderer.gd")
const AncientDoorScript = preload("res://Scripts/AncientDoor.gd")
const EnemyScript = preload("res://Scripts/Enemy.gd")
const PlayerScene = preload("res://Scenes/Player.tscn")
const BackgroundParallaxScript = preload("res://Scripts/BackgroundParallax.gd")

@export var num_rooms: int = 16
@export var min_size: int = 15
@export var max_size: int = 30
@export var min_main_width: int = 20
@export var min_main_height: int = 18
@export var radius: float = 160.0
@export var loop_edge_ratio: float = 0.2

var bridge: EngineBridge = null
var tile_layer: TileMapLayer = null
var overview_cam: Camera2D = null
var player_node: CharacterBody2D = null
var door_node: Area2D = null
var _renderer: Node = null
var _minimap: Minimap = null
var _minimap_panel: PanelContainer = null
var _lbl_minimap_zoom: Label = null
var _expanded_map_layer: CanvasLayer = null
var _expanded_minimap: Minimap = null
var _pause_layer: CanvasLayer = null
var _is_paused: bool = false
var _settings_modal: Node = null
var _bg_parallax: ParallaxBackground = null
var _hud_layer: CanvasLayer = null
var _lbl_info: Label = null
var _lbl_stats: Label = null

var _dungeon_floor: int = 1
var _last_dungeon: Dictionary = {}
var _spawn_world: Vector2 = Vector2.ZERO
var _overview_active: bool = false
var _active_enemies: Array[Node] = []
var _initial_enemy_specs: Array[Dictionary] = []

func _ready() -> void:
	bridge = get_node_or_null("EngineBridge") as EngineBridge
	tile_layer = get_node_or_null("TileMapLayer") as TileMapLayer
	overview_cam = get_node_or_null("OverviewCamera") as Camera2D

	if bridge == null:
		bridge = EngineBridge.new()
		bridge.name = "EngineBridge"
		add_child(bridge)
	if tile_layer == null:
		tile_layer = TileMapLayer.new()
		tile_layer.name = "TileMapLayer"
		tile_layer.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		add_child(tile_layer)
	if overview_cam == null:
		overview_cam = Camera2D.new()
		overview_cam.name = "OverviewCamera"
		add_child(overview_cam)

	var bg := ParallaxBackground.new()
	bg.set_script(BackgroundParallaxScript)
	add_child(bg)
	move_child(bg, 0)
	_bg_parallax = bg

	_renderer = Node.new()
	_renderer.set_script(LevelRendererScript)
	_renderer.name = "LevelRenderer"
	add_child(_renderer)
	_renderer.set("layer", tile_layer)
	tile_layer.tile_set = _renderer.call("build_tileset") as TileSet

	_build_hud()
	_build_pause_menu()
	process_mode = Node.PROCESS_MODE_ALWAYS
	_generate_floor(_dungeon_floor)
	if has_node("/root/AudioManager"):
		get_node("/root/AudioManager").play_music()

func _generate_floor(floor_num: int, override_seed: int = 0) -> Dictionary:
	_clear_entities()

	var params := {
		"num_rooms": num_rooms,
		"min_size": min_size,
		"max_size": max_size,
		"min_main_width": min_main_width,
		"min_main_height": min_main_height,
		"radius": radius,
		"min_shared_edge": 12.0,
		"slide_step": 2.0,
		"loop_edge_ratio": loop_edge_ratio,
		"integer_snap_packing": true,
		"generate_interior_platforms": true,
		"padding": 2,
		"door_width": 6,
		"corridor_width": 4,
	}
	if override_seed > 0:
		params["seed"] = override_seed

	_last_dungeon = bridge.generate_dungeon_layout(params) as Dictionary
	if not bool(_last_dungeon.get("valid", false)):
		push_warning("[DungeonMode] Generation failed: %s" % str(_last_dungeon.get("reason", "unknown")))
		return _last_dungeon

	# Cycle biome across GREEN / ICE / LAVA (and mixed after floor 5)
	var biome_idx: int = (floor_num - 1) % 3
	var is_mixed: bool = floor_num > 5
	var biomes: Array = [0, 1, 2] if is_mixed else [biome_idx]
	var biome_label: String = "GREEN + ICE + LAVA" if is_mixed else (["GREEN", "ICE", "LAVA"][biome_idx])
	_renderer.call("set_biome_config", biomes, is_mixed)
	_renderer.call("render", _last_dungeon)

	# Spawn Knight grounded flush on top of the Start room floor (collider height=28 -> half=14)
	_spawn_world = Vector2(
		(float(_last_dungeon.get("spawn_x", 2)) + 0.5) * TILE_SIZE,
		(float(_last_dungeon.get("spawn_y", 2)) + 2.0) * TILE_SIZE - 14.0
	)
	_spawn_or_reset_player()
	_spawn_exit_door()
	_spawn_enemies(_last_dungeon)
	_configure_cameras()
	_refresh_minimap()
	_update_hud(biome_label)

	var stats: Dictionary = _last_dungeon.get("stats", {}) as Dictionary
	print("[DungeonMode] Floor %d ready: %dx%d (%d rooms, %d edges, %d loops, %d enemies, %.2f ms)" % [
		floor_num,
		int(_last_dungeon.get("width", 0)),
		int(_last_dungeon.get("height", 0)),
		int(stats.get("room_count", 0)),
		int(stats.get("edge_count", 0)),
		int(stats.get("loop_edge_count", 0)),
		_active_enemies.size(),
		float(stats.get("total_ms", 0.0)),
	])
	return _last_dungeon

func _spawn_or_reset_player() -> void:
	if player_node == null or not is_instance_valid(player_node):
		player_node = PlayerScene.instantiate() as CharacterBody2D
		player_node.name = "Player"
		add_child(player_node)
		player_node.add_to_group("player")
		player_node.connect("player_died", _on_player_died)
		player_node.connect("level_complete", _on_floor_complete)
		# ESC pause/resume is handled exclusively by DungeonMode._unhandled_input
		# to avoid double-toggling with PlayerRefactored._unhandled_input on the same frame.

	player_node.call("setup", _spawn_world, 3)
	player_node.call("set_tile_lookup", _renderer.call("build_tile_lookup"))
	player_node.velocity = Vector2.ZERO

	var bounds := Rect2(
		0, 0,
		float(_last_dungeon.get("width", 64)) * TILE_SIZE,
		float(_last_dungeon.get("height", 64)) * TILE_SIZE
	)
	player_node.call("set_camera_bounds", bounds)

func _spawn_exit_door() -> void:
	if door_node and is_instance_valid(door_node):
		door_node.queue_free()
	door_node = Area2D.new()
	door_node.set_script(AncientDoorScript)
	door_node.global_position = Vector2(
		(float(_last_dungeon.get("exit_x", 10)) + 0.5) * TILE_SIZE,
		(float(_last_dungeon.get("exit_y", 10)) + 1.0) * TILE_SIZE
	)
	add_child(door_node)

func _clear_entities() -> void:
	for e in _active_enemies:
		if is_instance_valid(e):
			if e.get_parent():
				e.get_parent().remove_child(e)
			e.queue_free()
	_active_enemies.clear()
	_initial_enemy_specs.clear()

func _spawn_enemies(data: Dictionary) -> void:
	var plats: Array = data.get("platforms", []) as Array
	var tiles: Array = data.get("tiles", []) as Array
	var lookup := {}
	for y in range(tiles.size()):
		var row: Array = tiles[y] as Array
		for x in range(row.size()):
			lookup[Vector2i(x, y)] = int(row[x])

	var max_enemies := 10
	var spawned := 0
	for p_raw in plats:
		if spawned >= max_enemies:
			break
		var p: Dictionary = p_raw as Dictionary
		if bool(p.get("is_start", false)):
			continue
		var plen: int = int(p.get("length", 0))
		if plen < 4:
			continue
		var px: int = int(p.get("x", 0))
		var py: int = int(p.get("y", 0))
		var pos := Vector2((px + plen * 0.5) * TILE_SIZE, py * TILE_SIZE - 0.5)
		var spec := {
			"type": 1 if (spawned % 3 == 2) else 0,
			"pos": pos,
			"min_x": px * TILE_SIZE + 10.0,
			"max_x": (px + plen) * TILE_SIZE - 10.0,
			"tile_lookup": lookup
		}
		_initial_enemy_specs.append(spec)
		_instantiate_enemy(spec)
		spawned += 1

func _instantiate_enemy(spec: Dictionary) -> void:
	var e := CharacterBody2D.new()
	e.set_script(EnemyScript)
	e.global_position = spec["pos"] as Vector2
	e.call("setup", int(spec["type"]), float(spec["min_x"]), float(spec["max_x"]), spec["tile_lookup"] as Dictionary)
	e.connect("enemy_killed", func(ref: Node) -> void: _active_enemies.erase(ref))
	add_child(e)
	_active_enemies.append(e)

func restart_floor() -> void:
	for e in _active_enemies:
		if is_instance_valid(e):
			if e.get_parent():
				e.get_parent().remove_child(e)
			e.queue_free()
	_active_enemies.clear()
	for spec in _initial_enemy_specs:
		_instantiate_enemy(spec)
	if player_node:
		player_node.call("reset_level_stats", 3)
		player_node.global_position = _spawn_world
		player_node.velocity = Vector2.ZERO
	_overview_active = false
	_apply_camera_mode()

func _configure_cameras() -> void:
	if overview_cam == null:
		return
	var w_px: float = maxf(1.0, float(_last_dungeon.get("width", 1)) * TILE_SIZE)
	var h_px: float = maxf(1.0, float(_last_dungeon.get("height", 1)) * TILE_SIZE)
	var vp: Vector2 = get_viewport_rect().size
	if vp.x <= 1.0 or vp.y <= 1.0:
		vp = Vector2(1280.0, 720.0)
	var z: float = minf((vp.x * 0.90) / w_px, (vp.y * 0.90) / h_px)
	overview_cam.position = Vector2(w_px * 0.5, h_px * 0.5)
	overview_cam.zoom = Vector2(z, z)
	_apply_camera_mode()

func _apply_camera_mode() -> void:
	if _bg_parallax:
		_bg_parallax.visible = not _overview_active
	if _overview_active and overview_cam:
		overview_cam.make_current()
	elif player_node:
		var pcam := player_node.get_node_or_null("Camera2D") as Camera2D
		if pcam:
			pcam.make_current()

func _on_player_died(_death_type: Variant) -> void:
	if player_node and int(player_node.call("get_lives")) <= 0:
		restart_floor()

func _on_floor_complete(_stats: Dictionary) -> void:
	_dungeon_floor += 1
	_generate_floor(_dungeon_floor)

func _refresh_minimap() -> void:
	if player_node:
		var pcam := player_node.get_node_or_null("Camera2D") as CameraController
		var bgrid := _renderer.get("tile_biome_grid") as Array
		if _minimap:
			_minimap.setup_level(_last_dungeon, player_node, pcam, bgrid)
		if _expanded_minimap:
			_expanded_minimap.setup_level(_last_dungeon, player_node, pcam, bgrid)

func toggle_minimap() -> void:
	if _minimap == null:
		return
	_minimap.visible = !_minimap.visible
	if _minimap_panel:
		_minimap_panel.offset_bottom = 178.0 if _minimap.visible else 50.0
	var sm := get_node_or_null("/root/SettingsManager")
	if sm:
		sm.settings["minimap_visible"] = _minimap.visible
		sm.save_settings()

func adjust_minimap_zoom(delta_z: float) -> void:
	if _minimap == null:
		return
	var z := _minimap.adjust_zoom(delta_z)
	if _lbl_minimap_zoom:
		_lbl_minimap_zoom.text = "MAP %.1fx" % z
	var sm := get_node_or_null("/root/SettingsManager")
	if sm:
		sm.settings["minimap_zoom"] = z
		sm.save_settings()

func toggle_expanded_map() -> void:
	if _expanded_map_layer == null:
		return
	_expanded_map_layer.visible = !_expanded_map_layer.visible
	if _expanded_map_layer.visible:
		_refresh_minimap()

func _build_hud() -> void:
	var font_bold := load("res://Assets/fonts/PixelOperator8-Bold.ttf") as Font
	var font_reg := load("res://Assets/fonts/PixelOperator8.ttf") as Font

	_hud_layer = CanvasLayer.new()
	_hud_layer.layer = 30
	add_child(_hud_layer)

	var pstyle := UIThemeHelper.make_panel_style()

	var pleft := PanelContainer.new()
	pleft.position = Vector2(14, 14)
	pleft.add_theme_stylebox_override("panel", pstyle)
	_hud_layer.add_child(pleft)

	var left_row := HBoxContainer.new()
	left_row.add_theme_constant_override("separation", 10)
	pleft.add_child(left_row)

	var dicon := UIThemeHelper.make_icon_rect(UIThemeHelper.icon_dungeon(), Vector2(28, 28))
	if dicon.texture:
		left_row.add_child(dicon)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 4)
	left_row.add_child(vbox)

	_lbl_info = Label.new()
	_lbl_info.modulate = Color(1.0, 0.88, 0.38)
	if font_bold:
		_lbl_info.add_theme_font_override("font", font_bold)
		_lbl_info.add_theme_font_size_override("font_size", 10)
	vbox.add_child(_lbl_info)

	_lbl_stats = Label.new()
	_lbl_stats.modulate = Color(0.84, 0.90, 0.98)
	if font_reg:
		_lbl_stats.add_theme_font_override("font", font_reg)
		_lbl_stats.add_theme_font_size_override("font_size", 8)
	vbox.add_child(_lbl_stats)

	var hint := Label.new()
	hint.text = "F Overview | M Min | Tab Max | +/- Zoom | G New | R Restart | ESC Menu"
	hint.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	hint.offset_left = 14
	hint.offset_top = -28
	hint.offset_right = 900
	hint.offset_bottom = -8
	hint.modulate = Color(0.92, 0.88, 0.78, 0.85)
	if font_reg:
		hint.add_theme_font_override("font", font_reg)
		hint.add_theme_font_size_override("font_size", 8)
	_hud_layer.add_child(hint)

	# Medieval top-right minimap card with Zoom (-/+), Minimize (_), Maximize ([])
	_minimap_panel = PanelContainer.new()
	_minimap_panel.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_minimap_panel.offset_left = -246
	_minimap_panel.offset_top = 14
	_minimap_panel.offset_right = -14
	_minimap_panel.offset_bottom = 178
	_minimap_panel.add_theme_stylebox_override("panel", pstyle)
	_hud_layer.add_child(_minimap_panel)

	var mvbox := VBoxContainer.new()
	mvbox.add_theme_constant_override("separation", 5)
	_minimap_panel.add_child(mvbox)

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 3)
	mvbox.add_child(header)

	var micon := UIThemeHelper.make_icon_rect(UIThemeHelper.icon_map(), Vector2(14, 14))
	if micon.texture:
		header.add_child(micon)

	_lbl_minimap_zoom = Label.new()
	_lbl_minimap_zoom.text = "MAP 1.0x"
	_lbl_minimap_zoom.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_lbl_minimap_zoom.modulate = Color(0.98, 0.88, 0.56)
	if font_reg:
		_lbl_minimap_zoom.add_theme_font_override("font", font_reg)
		_lbl_minimap_zoom.add_theme_font_size_override("font_size", 7)
	header.add_child(_lbl_minimap_zoom)

	for pair in [["-", -0.5], ["+", 0.5]]:
		var zb := Button.new()
		zb.text = pair[0]
		zb.custom_minimum_size = Vector2(20, 18)
		UIThemeHelper.style_small_button(zb, "Zoom Map")
		var dz: float = pair[1]
		zb.pressed.connect(func() -> void: adjust_minimap_zoom(dz))
		header.add_child(zb)

	var min_btn := Button.new()
	min_btn.text = "_"
	min_btn.custom_minimum_size = Vector2(20, 18)
	UIThemeHelper.style_small_button(min_btn, "Minimize / Restore Map (M)")
	min_btn.pressed.connect(toggle_minimap)
	header.add_child(min_btn)

	var max_btn := Button.new()
	max_btn.text = "[]"
	max_btn.custom_minimum_size = Vector2(22, 18)
	UIThemeHelper.style_small_button(max_btn, "Maximize Map (Tab)")
	max_btn.pressed.connect(toggle_expanded_map)
	header.add_child(max_btn)

	_minimap = Minimap.new()
	_minimap.custom_minimum_size = Vector2(206, 120)
	mvbox.add_child(_minimap)

	# Expanded / Maximized Full Tactical Map Overlay (Tab)
	_expanded_map_layer = CanvasLayer.new()
	_expanded_map_layer.layer = 40
	_expanded_map_layer.visible = false
	add_child(_expanded_map_layer)

	var dim := ColorRect.new()
	dim.color = Color(0.02, 0.02, 0.05, 0.72)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_expanded_map_layer.add_child(dim)

	var card := PanelContainer.new()
	card.set_anchors_preset(Control.PRESET_CENTER)
	card.offset_left = -410
	card.offset_top = -255
	card.offset_right = 410
	card.offset_bottom = 255
	card.add_theme_stylebox_override("panel", pstyle)
	_expanded_map_layer.add_child(card)

	var evbox := VBoxContainer.new()
	evbox.add_theme_constant_override("separation", 8)
	card.add_child(evbox)

	var ehdr := HBoxContainer.new()
	evbox.add_child(ehdr)
	var etitle := Label.new()
	etitle.text = "DUNGEON TACTICAL MAP"
	etitle.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	etitle.modulate = Color(1.0, 0.88, 0.42)
	if font_bold:
		etitle.add_theme_font_override("font", font_bold)
		etitle.add_theme_font_size_override("font_size", 11)
	ehdr.add_child(etitle)
	var eclose := Button.new()
	eclose.text = "CLOSE (TAB)"
	UIThemeHelper.style_small_button(eclose, "Close Map")
	eclose.pressed.connect(toggle_expanded_map)
	ehdr.add_child(eclose)

	_expanded_minimap = Minimap.new()
	_expanded_minimap.is_expanded_view = true
	_expanded_minimap.custom_minimum_size = Vector2(780, 440)
	_expanded_minimap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_expanded_minimap.size_flags_vertical = Control.SIZE_EXPAND_FILL
	evbox.add_child(_expanded_minimap)

func _update_hud(biome_label: String) -> void:
	var stats: Dictionary = _last_dungeon.get("stats", {}) as Dictionary
	if _lbl_info:
		_lbl_info.text = "DUNGEON FLOOR %d  [%s]" % [_dungeon_floor, biome_label]
	if _lbl_stats:
		var lives := int(player_node.call("get_lives")) if player_node else 3
		_lbl_stats.text = "ROOMS: %d  |  LOOPS: %d  |  ENEMIES: %d  |  LIVES: %d" % [
			int(stats.get("room_count", 0)),
			int(stats.get("loop_edge_count", 0)),
			_active_enemies.size(),
			lives
		]

func _process(_delta: float) -> void:
	if _lbl_stats and not _last_dungeon.is_empty():
		var stats: Dictionary = _last_dungeon.get("stats", {}) as Dictionary
		var lives := int(player_node.call("get_lives")) if player_node else 3
		_lbl_stats.text = "ROOMS: %d  |  LOOPS: %d  |  ENEMIES: %d  |  LIVES: %d" % [
			int(stats.get("room_count", 0)),
			int(stats.get("loop_edge_count", 0)),
			_active_enemies.size(),
			lives
		]

func toggle_pause() -> void:
	if _settings_modal and is_instance_valid(_settings_modal):
		return
	if _expanded_map_layer and _expanded_map_layer.visible:
		toggle_expanded_map()
		return
	_is_paused = !_is_paused
	get_tree().paused = _is_paused
	if _pause_layer:
		_pause_layer.visible = _is_paused
	if has_node("/root/AudioManager"):
		var audio := get_node("/root/AudioManager")
		if _is_paused:
			audio.pause_music()
		else:
			audio.resume_music()

func _build_pause_menu() -> void:
	var font_bold := load("res://Assets/fonts/PixelOperator8-Bold.ttf") as Font
	var font_reg := load("res://Assets/fonts/PixelOperator8.ttf") as Font

	_pause_layer = CanvasLayer.new()
	_pause_layer.layer = 70
	_pause_layer.visible = false
	_pause_layer.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(_pause_layer)

	var dim := ColorRect.new()
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0.03, 0.02, 0.01, 0.72)
	_pause_layer.add_child(dim)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_pause_layer.add_child(center)

	var panel := Panel.new()
	panel.custom_minimum_size = Vector2(360, 368)
	panel.add_theme_stylebox_override("panel", UIThemeHelper.make_panel_style())
	center.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.set_anchors_preset(Control.PRESET_FULL_RECT)
	vbox.offset_left = 22
	vbox.offset_top = 20
	vbox.offset_right = -22
	vbox.offset_bottom = -20
	vbox.add_theme_constant_override("separation", 9)
	panel.add_child(vbox)

	var title := Label.new()
	title.text = "PAUSED"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.modulate = Color(1.0, 0.86, 0.42)
	if font_bold:
		title.add_theme_font_override("font", font_bold)
		title.add_theme_font_size_override("font_size", 15)
	vbox.add_child(title)

	var add_btn := func(txt: String, icon_tex: Texture2D, cb: Callable) -> void:
		var b := Button.new()
		b.text = txt
		b.icon = icon_tex
		b.icon_alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.expand_icon = true
		b.custom_minimum_size = Vector2(0, 38)
		b.add_theme_stylebox_override("normal", UIThemeHelper.make_button_style(false, false))
		b.add_theme_stylebox_override("hover", UIThemeHelper.make_button_style(false, true))
		b.add_theme_stylebox_override("pressed", UIThemeHelper.make_button_style(true, false))
		b.add_theme_stylebox_override("focus", UIThemeHelper.make_button_style(false, true))
		b.add_theme_color_override("font_color", Color(0.97, 0.90, 0.72))
		b.add_theme_color_override("font_hover_color", Color(1.0, 0.98, 0.86))
		if font_reg:
			b.add_theme_font_override("font", font_reg)
			b.add_theme_font_size_override("font_size", 9)
		b.pressed.connect(cb)
		vbox.add_child(b)

	add_btn.call("RESUME  (ESC)", UIThemeHelper.icon_play(), toggle_pause)
	add_btn.call("RESTART FLOOR  (R)", UIThemeHelper.icon_sword(), func() -> void:
		if _is_paused: toggle_pause()
		restart_floor()
	)
	add_btn.call("NEW DUNGEON  (G)", UIThemeHelper.icon_dungeon(), func() -> void:
		if _is_paused: toggle_pause()
		_generate_floor(_dungeon_floor)
	)
	add_btn.call("SETTINGS", UIThemeHelper.icon_settings(), func() -> void:
		if _settings_modal and is_instance_valid(_settings_modal): return
		var sp := SettingsPanelScript.new()
		get_tree().root.add_child(sp)
		sp.closed.connect(func() -> void: _settings_modal = null)
		_settings_modal = sp
	)
	add_btn.call("MAIN MENU", UIThemeHelper.icon_map(), func() -> void:
		_is_paused = false
		get_tree().paused = false
		get_tree().change_scene_to_file("res://Scenes/MainMenu.tscn")
	)
	add_btn.call("EXIT GAME", UIThemeHelper.icon_close(), func() -> void:
		get_tree().paused = false
		get_tree().quit()
	)

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		var kev := event as InputEventKey
		if kev.keycode == KEY_ESCAPE:
			toggle_pause()
			return
		if _is_paused:
			return
		if kev.keycode == KEY_F:
			_overview_active = !_overview_active
			_apply_camera_mode()
		elif kev.keycode == KEY_M:
			toggle_minimap()
		elif kev.keycode == KEY_TAB:
			toggle_expanded_map()
		elif kev.keycode == KEY_EQUAL or kev.keycode == KEY_BRACKETRIGHT:
			adjust_minimap_zoom(0.5)
		elif kev.keycode == KEY_MINUS or kev.keycode == KEY_BRACKETLEFT:
			adjust_minimap_zoom(-0.5)
		elif kev.keycode == KEY_G:
			_generate_floor(_dungeon_floor)
		elif kev.keycode == KEY_R:
			restart_floor()
