## HUD.gd
## ============================================================
## Adaptive Procedural Platformer — Overhauled Pixel-Art HUD
## ============================================================
## - Top-left: Knight Avatar, Level, Difficulty, Biome Theme, Objective, Status
## - Top-right: Tactical Minimap (with Zoom/Toggle/Expand) + Lives + Deaths + Time
## - Top-center: Contextual Biome Shift / Event Notification Toast
## - Bottom-left: Subtle Controls Hint
## - Expanded Full-Map Overlay (Tab) & Fixed Game Over Panel
## (No stamina or currency/resources per project scope.)
## ============================================================

extends CanvasLayer

const UIThemeHelper = preload("res://Scripts/UIThemeHelper.gd")

var bridge: EngineBridge = null

var level_number: int = 1
var elapsed_time: float = 0.0
var deaths: int = 0
var lives: int = 3
var progress: float = 0.0
var enemies_remaining: int = 0

var _checkpoint_flash: float = 0.0
var _current_biome_label: String = "GREEN"
var _is_mixed_biome: bool = false
var _is_invincible: bool = false
var _visual_manager: Node = null

@onready var lbl_level: Label = $PanelLeft/VBox/LblLevel
@onready var lbl_difficulty: Label = $PanelLeft/VBox/LblDifficulty
@onready var lbl_theme: Label = $PanelLeft/VBox/LblTheme
@onready var lbl_objective: Label = $PanelLeft/VBox/HBoxObjective/LblObjective

@onready var hbox_lives: Node = get_node_or_null("PanelRight/VBox/HBoxLives")
@onready var hbox_deaths: Node = get_node_or_null("PanelRight/VBox/HBoxDeaths")
@onready var lbl_lives: Label = get_node_or_null("PanelRight/VBox/HBoxLives/LblLives") as Label
@onready var lbl_deaths: Label = get_node_or_null("PanelRight/VBox/HBoxDeaths/LblDeaths") as Label
@onready var lbl_timer: Label = $PanelRight/VBox/HBoxTime/LblTimer

@onready var _checkpoint_lbl: Label = $CheckpointFlash
@onready var _game_over_panel: Panel = $GameOverPanel

var minimap_node: Minimap = null
var _minimap_controls_row: HBoxContainer = null
var _lbl_minimap_zoom: Label = null
var _lbl_status_badge: Label = null
var _toast_panel: PanelContainer = null
var _toast_label: Label = null
var _toast_tween: Tween = null
var _controls_hint: Label = null

var _expanded_map_layer: CanvasLayer = null
var _expanded_minimap: Minimap = null
var _last_ld: Dictionary = {}
var _last_player: Node2D = null
var _last_camera: CameraController = null
var _last_biome_grid: Array = []

func _ready() -> void:
	if _game_over_panel:
		_game_over_panel.visible = false
	if hbox_lives:
		(hbox_lives as Control).visible = true
	if hbox_deaths:
		(hbox_deaths as Control).visible = true

	# Hide unused template panels (no currency/stamina)
	for hidden_path in ["PanelRight/VBox/HBoxCoins", "PanelMiniStats", "PanelProgress", "PanelSkill"]:
		var n := get_node_or_null(hidden_path) as Control
		if n:
			n.visible = false

	_visual_manager = get_node_or_null("/root/VisualManager")
	if _visual_manager and not _visual_manager.theme_changed.is_connected(_on_theme_changed):
		_visual_manager.theme_changed.connect(_on_theme_changed)

	if _checkpoint_lbl:
		_checkpoint_lbl.modulate.a = 0.0

	_apply_pixel_game_aesthetic()
	_build_toast_banner()
	_build_controls_hint()
	_build_expanded_map_overlay()

	var sm := get_node_or_null("/root/SettingsManager")
	if sm and sm.has_signal("settings_applied"):
		sm.connect("settings_applied", _sync_settings)
	_sync_settings()

func _sync_settings() -> void:
	var sm := get_node_or_null("/root/SettingsManager")
	if sm == null:
		return
	var s: Dictionary = sm.get("settings") as Dictionary
	if minimap_node:
		minimap_node.visible = bool(s.get("minimap_visible", true))
		minimap_node.set_zoom_factor(float(s.get("minimap_zoom", 1.0)))
		_update_minimap_zoom_label()
	_update_controls_hint_text()

func setup_minimap(ld: Dictionary, player: Node2D, camera: CameraController = null, biome_grid: Array = []) -> void:
	_last_ld = ld
	_last_player = player
	_last_camera = camera
	_last_biome_grid = biome_grid
	if minimap_node == null:
		_create_minimap()
	if minimap_node:
		minimap_node.setup_level(ld, player, camera, biome_grid)
	if _expanded_minimap:
		_expanded_minimap.setup_level(ld, player, camera, biome_grid)

func toggle_minimap() -> void:
	if minimap_node == null:
		return
	minimap_node.visible = !minimap_node.visible
	var pright := get_node_or_null("PanelRight") as Control
	var pright_vbox := get_node_or_null("PanelRight/VBox") as VBoxContainer
	if pright:
		pright.custom_minimum_size.y = 0.0
		pright.offset_bottom = 224.0 if minimap_node.visible else 108.0
		pright.size.y = 210.0 if minimap_node.visible else 94.0
	if pright_vbox:
		pright_vbox.offset_bottom = 200.0 if minimap_node.visible else 86.0
		pright_vbox.size.y = 190.0 if minimap_node.visible else 76.0
	var sm := get_node_or_null("/root/SettingsManager")
	if sm:
		sm.settings["minimap_visible"] = minimap_node.visible
		sm.save_settings()
	show_notification("MINIMAP: %s" % ("VISIBLE" if minimap_node.visible else "MINIMIZED"), Color(0.98, 0.88, 0.52), 1.2)

func adjust_minimap_zoom(delta_z: float) -> void:
	if minimap_node == null:
		return
	var z := minimap_node.adjust_zoom(delta_z)
	_update_minimap_zoom_label()
	var sm := get_node_or_null("/root/SettingsManager")
	if sm:
		sm.settings["minimap_zoom"] = z
		sm.save_settings()

func toggle_expanded_map() -> void:
	if _expanded_map_layer == null:
		return
	_expanded_map_layer.visible = !_expanded_map_layer.visible
	if _expanded_map_layer.visible and _expanded_minimap and not _last_ld.is_empty():
		_expanded_minimap.setup_level(_last_ld, _last_player, _last_camera, _last_biome_grid)

func _update_minimap_zoom_label() -> void:
	if _lbl_minimap_zoom and minimap_node:
		_lbl_minimap_zoom.text = "RADAR %.1fx" % minimap_node.zoom_factor

func _create_minimap() -> void:
	var pright := get_node_or_null("PanelRight") as Control
	var pright_vbox := get_node_or_null("PanelRight/VBox") as VBoxContainer
	if pright and pright_vbox and minimap_node == null:
		var font_reg := load("res://Assets/fonts/PixelOperator8.ttf") as Font

		_minimap_controls_row = HBoxContainer.new()
		_minimap_controls_row.name = "MinimapHeader"
		_minimap_controls_row.add_theme_constant_override("separation", 3)

		var micon := UIThemeHelper.make_icon_rect(UIThemeHelper.icon_map(), Vector2(14, 14))
		if micon.texture:
			_minimap_controls_row.add_child(micon)

		_lbl_minimap_zoom = Label.new()
		_lbl_minimap_zoom.text = "RADAR 1.0x"
		_lbl_minimap_zoom.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_lbl_minimap_zoom.modulate = Color(0.65, 0.85, 1.0)
		if font_reg:
			_lbl_minimap_zoom.add_theme_font_override("font", font_reg)
			_lbl_minimap_zoom.add_theme_font_size_override("font_size", 7)
		_minimap_controls_row.add_child(_lbl_minimap_zoom)

		for pair in [["-", -0.5], ["+", 0.5]]:
			var zb := Button.new()
			zb.text = pair[0]
			zb.custom_minimum_size = Vector2(20, 18)
			UIThemeHelper.style_small_button(zb, "Zoom Minimap")
			var dz: float = pair[1]
			zb.pressed.connect(func() -> void: adjust_minimap_zoom(dz))
			_minimap_controls_row.add_child(zb)

		var min_btn := Button.new()
		min_btn.text = "_"
		min_btn.custom_minimum_size = Vector2(20, 18)
		UIThemeHelper.style_small_button(min_btn, "Minimize / Restore Map (M)")
		min_btn.pressed.connect(toggle_minimap)
		_minimap_controls_row.add_child(min_btn)

		var max_btn := Button.new()
		max_btn.text = "[]"
		max_btn.custom_minimum_size = Vector2(22, 18)
		UIThemeHelper.style_small_button(max_btn, "Maximize Map (Tab)")
		max_btn.pressed.connect(toggle_expanded_map)
		_minimap_controls_row.add_child(max_btn)

		pright_vbox.add_child(_minimap_controls_row)
		pright_vbox.move_child(_minimap_controls_row, 0)

		minimap_node = Minimap.new()
		minimap_node.name = "RadarMinimap"
		minimap_node.custom_minimum_size = Vector2(204, 108)
		pright_vbox.add_child(minimap_node)
		pright_vbox.move_child(minimap_node, 1)

		pright.set_anchors_preset(Control.PRESET_TOP_RIGHT)
		pright.offset_left = -244.0
		pright.offset_top = 14.0
		pright.offset_right = -14.0
		pright.offset_bottom = 224.0
		pright_vbox.offset_left = 12.0
		pright_vbox.offset_top = 10.0
		pright_vbox.offset_right = 218.0
		pright_vbox.offset_bottom = 200.0

func _apply_pixel_game_aesthetic() -> void:
	_create_minimap()

	var font_bold := load("res://Assets/fonts/PixelOperator8-Bold.ttf") as Font
	var font_reg := load("res://Assets/fonts/PixelOperator8.ttf") as Font

	var pixel_style := UIThemeHelper.make_panel_style()
	pixel_style.shadow_size = 4
	pixel_style.content_margin_left = 12.0
	pixel_style.content_margin_top = 10.0
	pixel_style.content_margin_right = 12.0
	pixel_style.content_margin_bottom = 10.0

	var pleft := get_node_or_null("PanelLeft") as Panel
	if pleft:
		pleft.add_theme_stylebox_override("panel", pixel_style)
		pleft.offset_left = 14.0
		pleft.offset_top = 14.0
		pleft.offset_right = 286.0
		pleft.offset_bottom = 148.0
		var pvbox := pleft.get_node_or_null("VBox") as VBoxContainer
		if pvbox:
			pvbox.offset_left = 12.0
			pvbox.offset_top = 10.0
			pvbox.offset_right = 260.0
			pvbox.offset_bottom = 126.0

	var pright := get_node_or_null("PanelRight") as Panel
	if pright:
		pright.add_theme_stylebox_override("panel", pixel_style)

	if font_bold and font_reg:
		for lbl in [lbl_level, lbl_difficulty, lbl_theme, lbl_objective]:
			if lbl:
				lbl.add_theme_font_override("font", font_bold if lbl == lbl_level or lbl == lbl_difficulty else font_reg)
				lbl.add_theme_font_size_override("font_size", 11 if lbl == lbl_level else 8)
		for lbl in [lbl_lives, lbl_deaths, lbl_timer]:
			if lbl:
				lbl.add_theme_font_override("font", font_bold if lbl == lbl_lives or lbl == lbl_deaths else font_reg)
				lbl.add_theme_font_size_override("font_size", 9)
		var obj_lbl := get_node_or_null("PanelLeft/VBox/HBoxObjective/LblObjectiveLabel") as Label
		if obj_lbl:
			obj_lbl.text = "TARGET:"
			obj_lbl.add_theme_font_override("font", font_reg)
			obj_lbl.add_theme_font_size_override("font_size", 8)
		for p_lbl in ["PanelRight/VBox/HBoxLives/LblLivesLabel", "PanelRight/VBox/HBoxDeaths/LblDeathsLabel", "PanelRight/VBox/HBoxTime/LblTimeLabel"]:
			var node := get_node_or_null(p_lbl) as Label
			if node:
				node.add_theme_font_override("font", font_reg)
				node.add_theme_font_size_override("font_size", 8)

	var panel_left_vbox := get_node_or_null("PanelLeft/VBox") as VBoxContainer
	if panel_left_vbox and not panel_left_vbox.has_node("HBoxKnightHeader") and lbl_level and lbl_difficulty:
		var knight_tex := load("res://Assets/sprites/knight.png") as Texture2D
		if knight_tex:
			var hbox_hdr := HBoxContainer.new()
			hbox_hdr.name = "HBoxKnightHeader"
			hbox_hdr.add_theme_constant_override("separation", 10)

			var avatar := TextureRect.new()
			avatar.name = "KnightAvatar"
			var atlas := AtlasTexture.new()
			atlas.atlas = knight_tex
			atlas.region = Rect2(0, 0, 32, 32)
			avatar.texture = atlas
			avatar.custom_minimum_size = Vector2(30, 30)
			avatar.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			avatar.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
			hbox_hdr.add_child(avatar)

			var sub_vbox := VBoxContainer.new()
			sub_vbox.add_theme_constant_override("separation", 3)
			panel_left_vbox.remove_child(lbl_level)
			panel_left_vbox.remove_child(lbl_difficulty)
			sub_vbox.add_child(lbl_level)
			sub_vbox.add_child(lbl_difficulty)
			hbox_hdr.add_child(sub_vbox)

			panel_left_vbox.add_child(hbox_hdr)
			panel_left_vbox.move_child(hbox_hdr, 0)

		_lbl_status_badge = Label.new()
		_lbl_status_badge.name = "LblStatusBadge"
		_lbl_status_badge.text = ""
		_lbl_status_badge.visible = false
		_lbl_status_badge.modulate = Color(0.45, 0.95, 1.0)
		if font_bold:
			_lbl_status_badge.add_theme_font_override("font", font_bold)
			_lbl_status_badge.add_theme_font_size_override("font_size", 8)
		panel_left_vbox.add_child(_lbl_status_badge)

func _build_toast_banner() -> void:
	var font_bold := load("res://Assets/fonts/PixelOperator8-Bold.ttf") as Font
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_TOP_WIDE)
	center.offset_top = 16
	center.offset_bottom = 64
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)

	_toast_panel = PanelContainer.new()
	_toast_panel.visible = false
	_toast_panel.modulate.a = 0.0
	_toast_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var ts := StyleBoxFlat.new()
	ts.bg_color = Color(0.05, 0.08, 0.14, 0.94)
	ts.border_width_left = 2
	ts.border_width_top = 2
	ts.border_width_right = 2
	ts.border_width_bottom = 2
	ts.border_color = Color(1.0, 0.82, 0.30, 0.95)
	ts.content_margin_left = 18
	ts.content_margin_right = 18
	ts.content_margin_top = 8
	ts.content_margin_bottom = 8
	_toast_panel.add_theme_stylebox_override("panel", ts)
	center.add_child(_toast_panel)

	_toast_label = Label.new()
	_toast_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	if font_bold:
		_toast_label.add_theme_font_override("font", font_bold)
		_toast_label.add_theme_font_size_override("font_size", 10)
	_toast_panel.add_child(_toast_label)

func _build_controls_hint() -> void:
	var font_reg := load("res://Assets/fonts/PixelOperator8.ttf") as Font
	_controls_hint = Label.new()
	_controls_hint.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	_controls_hint.offset_left = 14
	_controls_hint.offset_top = -28
	_controls_hint.offset_right = 700
	_controls_hint.offset_bottom = -8
	_controls_hint.modulate = Color(0.85, 0.92, 1.0, 0.68)
	if font_reg:
		_controls_hint.add_theme_font_override("font", font_reg)
		_controls_hint.add_theme_font_size_override("font_size", 7)
	add_child(_controls_hint)
	_update_controls_hint_text()

func _update_controls_hint_text() -> void:
	if _controls_hint == null:
		return
	var sm := get_node_or_null("/root/SettingsManager")
	var l := str(sm.call("get_keybind_name", "move_left")) if sm else "A"
	var r := str(sm.call("get_keybind_name", "move_right")) if sm else "D"
	var j := str(sm.call("get_keybind_name", "jump")) if sm else "Space"
	_controls_hint.text = "%s/%s Move  |  %s Jump (Stomp Slimes!)  |  M Map  |  Tab Full Map  |  Esc Pause" % [l, r, j]

func _build_expanded_map_overlay() -> void:
	var font_bold := load("res://Assets/fonts/PixelOperator8-Bold.ttf") as Font
	var font_reg := load("res://Assets/fonts/PixelOperator8.ttf") as Font

	_expanded_map_layer = CanvasLayer.new()
	_expanded_map_layer.layer = 45
	_expanded_map_layer.visible = false
	add_child(_expanded_map_layer)

	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_expanded_map_layer.add_child(root)

	var dim := ColorRect.new()
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0.02, 0.03, 0.06, 0.78)
	root.add_child(dim)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(center)

	var frame := Panel.new()
	frame.custom_minimum_size = Vector2(760, 470)
	var ps := StyleBoxFlat.new()
	ps.bg_color = Color(0.05, 0.07, 0.12, 0.97)
	ps.border_width_left = 3
	ps.border_width_top = 3
	ps.border_width_right = 3
	ps.border_width_bottom = 3
	ps.border_color = Color(0.38, 0.72, 0.96, 0.95)
	frame.add_theme_stylebox_override("panel", ps)
	center.add_child(frame)

	var vbox := VBoxContainer.new()
	vbox.set_anchors_preset(Control.PRESET_FULL_RECT)
	vbox.offset_left = 18
	vbox.offset_top = 14
	vbox.offset_right = -18
	vbox.offset_bottom = -14
	vbox.add_theme_constant_override("separation", 10)
	frame.add_child(vbox)

	var hdr := Label.new()
	hdr.text = "TACTICAL LEVEL MAP  (TAB TO CLOSE)"
	hdr.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hdr.modulate = Color(1.0, 0.88, 0.38)
	if font_bold:
		hdr.add_theme_font_override("font", font_bold)
		hdr.add_theme_font_size_override("font_size", 11)
	vbox.add_child(hdr)

	_expanded_minimap = Minimap.new()
	_expanded_minimap.is_expanded_view = true
	_expanded_minimap.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_expanded_minimap.custom_minimum_size = Vector2(720, 380)
	vbox.add_child(_expanded_minimap)

	var legend := Label.new()
	legend.text = "GREEN DOT: Knight   |   RED/PURPLE: Slimes   |   GOLD: Exit   |   RED BLOCKS: Hazards"
	legend.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	legend.modulate = Color(0.80, 0.88, 0.96)
	if font_reg:
		legend.add_theme_font_override("font", font_reg)
		legend.add_theme_font_size_override("font_size", 8)
	vbox.add_child(legend)

func show_notification(msg: String, color: Color = Color(1.0, 0.88, 0.38), hold_sec: float = 2.4) -> void:
	if _toast_panel == null or _toast_label == null:
		return
	if _toast_tween and _toast_tween.is_valid():
		_toast_tween.kill()
	_toast_label.text = msg
	_toast_label.modulate = color
	_toast_panel.visible = true
	_toast_panel.modulate.a = 0.0
	_toast_tween = create_tween()
	_toast_tween.tween_property(_toast_panel, "modulate:a", 1.0, 0.2)
	_toast_tween.tween_interval(hold_sec)
	_toast_tween.tween_property(_toast_panel, "modulate:a", 0.0, 0.35)
	_toast_tween.tween_callback(func() -> void: _toast_panel.visible = false)

func set_biome_info(label: String, is_mixed: bool, changed: bool) -> void:
	_current_biome_label = label.to_upper()
	_is_mixed_biome = is_mixed
	if changed:
		if is_mixed:
			show_notification("MIXED BIOMES ACTIVE: %s" % _current_biome_label, Color(1.0, 0.82, 0.30), 2.8)
		else:
			show_notification("BIOME SHIFT: %s REALM" % _current_biome_label, Color(0.45, 0.92, 1.0), 2.6)

func set_invincible_status(active: bool) -> void:
	_is_invincible = active
	if _lbl_status_badge:
		_lbl_status_badge.visible = active
		_lbl_status_badge.text = "[ INVULNERABLE ]" if active else ""

func _on_theme_changed(_theme: int) -> void:
	if _visual_manager and lbl_difficulty:
		var accent_color: Color = _visual_manager.call("get_ui_accent_color")
		lbl_difficulty.modulate = accent_color

func _process(delta: float) -> void:
	_refresh()
	if _checkpoint_flash > 0.0:
		_checkpoint_flash -= delta
		if _checkpoint_lbl:
			_checkpoint_lbl.modulate.a = clampf(_checkpoint_flash * 2.0, 0.0, 1.0)

func _refresh() -> void:
	if lbl_level == null:
		return

	lbl_level.text = "LEVEL %d" % level_number
	if _is_mixed_biome:
		lbl_theme.text = "MIXED: %s" % _current_biome_label
		lbl_theme.modulate = Color(1.0, 0.84, 0.35)
	else:
		var rem_to_shift := 5 - ((level_number - 1) % 5)
		lbl_theme.text = "BIOME: %s (SHIFT %d)" % [_current_biome_label, rem_to_shift]
		match _current_biome_label:
			"ICE": lbl_theme.modulate = Color(0.55, 0.90, 1.0)
			"LAVA": lbl_theme.modulate = Color(1.0, 0.56, 0.28)
			_: lbl_theme.modulate = Color(0.55, 0.95, 0.58)

	if enemies_remaining > 0:
		lbl_objective.text = "SLIMES LEFT: %d" % enemies_remaining
		lbl_objective.modulate = Color(1.0, 0.45, 0.35)
	else:
		lbl_objective.text = "CLEARED!"
		lbl_objective.modulate = Color(0.4, 1.0, 0.5)

	var diff_str := "BEGINNER"
	var gm_script := load("res://Scripts/GameManager.gd")
	if gm_script and "current_difficulty" in gm_script and str(gm_script.get("current_difficulty")) != "":
		diff_str = str(gm_script.get("current_difficulty")).to_upper()
	elif bridge:
		var d_lvl: int = bridge.get_difficulty_level()
		match d_lvl:
			0, 1: diff_str = "BEGINNER"
			2: diff_str = "MODERATE"
			3: diff_str = "ADVANCED"
			_: diff_str = "EXPERT"
	lbl_difficulty.text = "[ %s ]" % diff_str

	if lbl_lives:
		var hearts := ""
		for i in range(clampi(lives, 0, 5)):
			hearts += "♥ "
		lbl_lives.text = hearts.strip_edges() if not hearts.is_empty() else "0"
		lbl_lives.modulate = Color(1.0, 0.32, 0.36)

	if lbl_deaths:
		lbl_deaths.text = str(deaths)

	var total_sec := int(elapsed_time)
	lbl_timer.text = "%02d:%02d" % [total_sec / 60, total_sec % 60]

func set_combo(_value: int) -> void:
	pass

func set_progress(value: float) -> void:
	progress = clampf(value, 0.0, 1.0)

func set_theme(theme_name: String) -> void:
	_current_biome_label = theme_name.to_upper()

func flash_death() -> void:
	var pright := get_node_or_null("PanelRight")
	if pright:
		var tween := create_tween()
		tween.tween_property(pright, "modulate", Color(1.5, 0.4, 0.4), 0.08)
		tween.tween_property(pright, "modulate", Color.WHITE, 0.25)

func flash_checkpoint() -> void:
	_checkpoint_flash = 1.0

func show_game_over() -> void:
	if _game_over_panel == null:
		return

	var font_bold := load("res://Assets/fonts/PixelOperator8-Bold.ttf") as Font
	var font_reg := load("res://Assets/fonts/PixelOperator8.ttf") as Font

	# Match actual HUD.tscn hierarchy: GameOverPanel/VBox/HBoxStats/...
	var lbl_dv := _game_over_panel.get_node_or_null("VBox/HBoxStats/VBoxStatsLeft/LblDeathsValue") as Label
	if lbl_dv:
		lbl_dv.text = str(deaths)
		if font_bold:
			lbl_dv.add_theme_font_override("font", font_bold)
			lbl_dv.add_theme_font_size_override("font_size", 20)

	var lbl_dl := _game_over_panel.get_node_or_null("VBox/HBoxStats/VBoxStatsLeft/LblDeathsLabel") as Label
	if lbl_dl and font_reg:
		lbl_dl.add_theme_font_override("font", font_reg)
		lbl_dl.add_theme_font_size_override("font_size", 9)

	# Reuse VBoxStatsRight (previously Coins) to show TIME & LEVEL cleanly (no currency!)
	var stats_right := _game_over_panel.get_node_or_null("VBox/HBoxStats/VBoxStatsRight") as Control
	if stats_right:
		stats_right.visible = true
		var lbl_rl := stats_right.get_node_or_null("LblCoinsLabel") as Label
		var lbl_rv := stats_right.get_node_or_null("LblCoinsValue") as Label
		if lbl_rl:
			lbl_rl.text = "LVL %d  TIME" % level_number
			if font_reg:
				lbl_rl.add_theme_font_override("font", font_reg)
				lbl_rl.add_theme_font_size_override("font_size", 9)
		if lbl_rv:
			var total_sec := int(elapsed_time)
			lbl_rv.text = "%02d:%02d" % [total_sec / 60, total_sec % 60]
			if font_bold:
				lbl_rv.add_theme_font_override("font", font_bold)
				lbl_rv.add_theme_font_size_override("font_size", 20)

	var lbl_go := _game_over_panel.get_node_or_null("VBox/LblGameOver") as Label
	if lbl_go and font_bold:
		lbl_go.add_theme_font_override("font", font_bold)
		lbl_go.add_theme_font_size_override("font_size", 28)

	var lbl_hint := _game_over_panel.get_node_or_null("VBox/LblHint") as Label
	if lbl_hint:
		lbl_hint.text = "Press R to retry or choose below"
		if font_reg:
			lbl_hint.add_theme_font_override("font", font_reg)
			lbl_hint.add_theme_font_size_override("font_size", 9)

	var vbox := _game_over_panel.get_node_or_null("VBox") as VBoxContainer
	if vbox and not vbox.has_node("BtnRetry"):
		var btn_normal := StyleBoxFlat.new()
		btn_normal.bg_color = Color(0.09, 0.12, 0.20, 0.95)
		btn_normal.border_width_left = 2
		btn_normal.border_width_top = 2
		btn_normal.border_width_right = 2
		btn_normal.border_width_bottom = 2
		btn_normal.border_color = Color(0.26, 0.38, 0.56, 0.9)
		btn_normal.content_margin_top = 8.0
		btn_normal.content_margin_bottom = 8.0

		var btn_hover := StyleBoxFlat.new()
		btn_hover.bg_color = Color(0.14, 0.20, 0.32, 1.0)
		btn_hover.border_width_left = 2
		btn_hover.border_width_top = 2
		btn_hover.border_width_right = 2
		btn_hover.border_width_bottom = 2
		btn_hover.border_color = Color(0.45, 0.88, 1.0, 1.0)
		btn_hover.content_margin_top = 8.0
		btn_hover.content_margin_bottom = 8.0

		var btn := Button.new()
		btn.name = "BtnRetry"
		btn.text = "RESTART  (R)"
		btn.custom_minimum_size = Vector2(220, 42)
		btn.add_theme_stylebox_override("normal", btn_normal)
		btn.add_theme_stylebox_override("hover", btn_hover)
		btn.add_theme_stylebox_override("pressed", btn_hover)
		btn.add_theme_stylebox_override("focus", btn_hover)
		if font_bold:
			btn.add_theme_font_override("font", font_bold)
			btn.add_theme_font_size_override("font_size", 10)
		btn.pressed.connect(func() -> void:
			var main := get_parent()
			if main and main.has_method("_restart_level"):
				main.call("_restart_level")
		)
		vbox.add_child(btn)

		var btn_menu := Button.new()
		btn_menu.name = "BtnMainMenu"
		btn_menu.text = "MAIN MENU"
		btn_menu.custom_minimum_size = Vector2(220, 42)
		btn_menu.add_theme_stylebox_override("normal", btn_normal)
		btn_menu.add_theme_stylebox_override("hover", btn_hover)
		btn_menu.add_theme_stylebox_override("pressed", btn_hover)
		btn_menu.add_theme_stylebox_override("focus", btn_hover)
		if font_bold:
			btn_menu.add_theme_font_override("font", font_bold)
			btn_menu.add_theme_font_size_override("font_size", 10)
		btn_menu.pressed.connect(func() -> void:
			get_tree().change_scene_to_file("res://Scenes/MainMenu.tscn")
		)
		vbox.add_child(btn_menu)

		if has_node("/root/AudioManager"):
			get_node("/root/AudioManager").hook_buttons(btn)
			get_node("/root/AudioManager").hook_buttons(btn_menu)

	_game_over_panel.visible = true

func hide_game_over() -> void:
	if _game_over_panel:
		_game_over_panel.visible = false
