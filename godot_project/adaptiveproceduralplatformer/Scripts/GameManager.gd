## GameManager.gd
## ─────────────────────────────────────────────────────────────────
## Owns: lives, pause menu, game-over state, sequential level
## transitions, and session progress persistence.
## ─────────────────────────────────────────────────────────────────

extends Node
class_name GameManager

const UIThemeHelper = preload("res://Scripts/UIThemeHelper.gd")

const SettingsPanelScript = preload("res://Scripts/SettingsPanel.gd")

signal request_next_level
signal request_restart
signal request_pause_toggle

static var current_difficulty: String = "BEGINNER"

var session_lives: int = 3
var level_number: int = 1
var is_paused: bool = false
var is_game_over: bool = false
var _is_transitioning: bool = false
var _settings_modal: Node = null

var hud_node: Node = null
var fade_rect: ColorRect = null

func _ready() -> void:
	var sm := get_node_or_null("/root/SettingsManager")
	if sm and bool(sm.get("resume_requested")):
		level_number = maxi(1, int(sm.progress.get("level_number", 1)))
		var saved_diff := str(sm.progress.get("difficulty", current_difficulty)).to_upper()
		if not saved_diff.is_empty():
			current_difficulty = saved_diff
		sm.set("resume_requested", false)
	else:
		level_number = 1

func has_open_settings() -> bool:
	return _settings_modal != null and is_instance_valid(_settings_modal)

func on_player_died(_remaining_lives: int = 3) -> void:
	session_lives = _remaining_lives
	if session_lives <= 0:
		_trigger_game_over()

func _trigger_game_over() -> void:
	is_game_over = true
	if hud_node and hud_node.has_method("show_game_over"):
		hud_node.show_game_over()

func on_level_complete() -> void:
	if _is_transitioning or is_game_over:
		return
	_is_transitioning = true
	is_game_over = false
	level_number += 1
	var sm := get_node_or_null("/root/SettingsManager")
	if sm and sm.has_method("save_progress"):
		sm.call("save_progress", level_number, current_difficulty)
	_do_fade_transition()

func restart_level() -> void:
	is_game_over = false
	_is_transitioning = false
	if is_paused:
		toggle_pause()
	emit_signal("request_restart")

func toggle_pause() -> void:
	if is_game_over:
		return
	if has_open_settings():
		return
	is_paused = !is_paused
	get_tree().paused = is_paused
	if has_node("/root/AudioManager"):
		var audio := get_node("/root/AudioManager")
		if is_paused:
			audio.pause_music()
		else:
			audio.resume_music()
	emit_signal("request_pause_toggle")

func reset_for_new_level(_lives: int = 3) -> void:
	is_game_over = false
	session_lives = _lives
	if hud_node and hud_node.has_method("hide_game_over"):
		hud_node.hide_game_over()

func _do_fade_transition() -> void:
	var completed_level := level_number - 1

	if fade_rect:
		var tw := create_tween()
		var cleared_overlay := _build_level_cleared_overlay(completed_level)
		if hud_node:
			hud_node.add_child(cleared_overlay)

		tw.tween_interval(1.35)
		tw.tween_property(fade_rect, "color:a", 1.0, 0.22)
		tw.tween_callback(func() -> void:
			if is_instance_valid(cleared_overlay):
				cleared_overlay.queue_free()
			emit_signal("request_next_level")
		)
		tw.tween_interval(0.08)
		tw.tween_property(fade_rect, "color:a", 0.0, 0.26)
		tw.tween_callback(func() -> void:
			_is_transitioning = false
		)
	else:
		emit_signal("request_next_level")
		_is_transitioning = false

func _build_level_cleared_overlay(completed_level: int) -> CanvasLayer:
	var font_bold := load("res://Assets/fonts/PixelOperator8-Bold.ttf") as Font
	var font_reg := load("res://Assets/fonts/PixelOperator8.ttf") as Font

	var canvas := CanvasLayer.new()
	canvas.layer = 60

	var screen_root := Control.new()
	screen_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	screen_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	canvas.add_child(screen_root)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	screen_root.add_child(center)

	var bg := ColorRect.new()
	bg.color = Color(0.04, 0.06, 0.10, 0.90)
	bg.custom_minimum_size = Vector2(360, 175)
	center.add_child(bg)

	var border := Panel.new()
	var border_style := StyleBoxFlat.new()
	border_style.bg_color = Color(0, 0, 0, 0)
	border_style.border_color = Color(0.38, 0.82, 0.38, 1.0)
	border_style.border_width_left = 3
	border_style.border_width_top = 3
	border_style.border_width_right = 3
	border_style.border_width_bottom = 3
	border.add_theme_stylebox_override("panel", border_style)
	border.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.add_child(border)

	var vbox := VBoxContainer.new()
	vbox.set_anchors_preset(Control.PRESET_FULL_RECT)
	vbox.offset_left = 20
	vbox.offset_top = 20
	vbox.offset_right = -20
	vbox.offset_bottom = -20
	vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	vbox.add_theme_constant_override("separation", 10)
	bg.add_child(vbox)

	var lbl_lvl := Label.new()
	lbl_lvl.text = "LEVEL %d" % completed_level
	lbl_lvl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl_lvl.modulate = Color(0.75, 0.92, 1.0)
	if font_bold:
		lbl_lvl.add_theme_font_override("font", font_bold)
		lbl_lvl.add_theme_font_size_override("font_size", 13)
	vbox.add_child(lbl_lvl)

	var sep1 := ColorRect.new()
	sep1.color = Color(0.38, 0.82, 0.38, 0.8)
	sep1.custom_minimum_size = Vector2(0, 2)
	vbox.add_child(sep1)

	var lbl_cleared := Label.new()
	lbl_cleared.text = "CLEARED!"
	lbl_cleared.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl_cleared.modulate = Color(0.3, 1.0, 0.42)
	if font_bold:
		lbl_cleared.add_theme_font_override("font", font_bold)
		lbl_cleared.add_theme_font_size_override("font_size", 26)
	vbox.add_child(lbl_cleared)

	var sep2 := ColorRect.new()
	sep2.color = Color(0.38, 0.82, 0.38, 0.4)
	sep2.custom_minimum_size = Vector2(0, 2)
	vbox.add_child(sep2)

	var lbl_next := Label.new()
	if completed_level == 50:
		lbl_next.text = "MIXED BIOMES UNLOCKED!"
		lbl_next.modulate = Color(1.0, 0.82, 0.30)
	elif completed_level % 5 == 0:
		lbl_next.text = "EVALUATING BIOME SHIFT..."
		lbl_next.modulate = Color(0.45, 0.90, 1.0)
	else:
		lbl_next.text = "NEXT LEVEL..."
		lbl_next.modulate = Color(0.85, 0.85, 0.85, 0.9)
	lbl_next.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	if font_reg:
		lbl_next.add_theme_font_override("font", font_reg)
		lbl_next.add_theme_font_size_override("font_size", 9)
	vbox.add_child(lbl_next)

	bg.modulate.a = 0.0
	bg.scale = Vector2(0.85, 0.85)
	bg.pivot_offset = Vector2(180, 88)
	var anim := bg.create_tween()
	anim.set_parallel(true)
	anim.tween_property(bg, "modulate:a", 1.0, 0.22)
	anim.tween_property(bg, "scale", Vector2(1.0, 1.0), 0.18)

	return canvas

# ─────────────────────────────────────────────────────────────────
# Responsive Centered Pause Overlay
# ─────────────────────────────────────────────────────────────────
func build_pause_overlay() -> CanvasLayer:
	var canvas := CanvasLayer.new()
	canvas.layer = 50
	canvas.process_mode = Node.PROCESS_MODE_ALWAYS
	canvas.visible = false

	var font_bold := load("res://Assets/fonts/PixelOperator8-Bold.ttf") as Font
	var font_reg := load("res://Assets/fonts/PixelOperator8.ttf") as Font

	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	canvas.add_child(root)

	var dim := ColorRect.new()
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0.02, 0.03, 0.06, 0.68)
	root.add_child(dim)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(center)

	var panel_style := UIThemeHelper.make_panel_style()

	var panel := Panel.new()
	panel.custom_minimum_size = Vector2(360, 320)
	panel.add_theme_stylebox_override("panel", panel_style)
	center.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.set_anchors_preset(Control.PRESET_FULL_RECT)
	vbox.offset_left = 22
	vbox.offset_top = 20
	vbox.offset_right = -22
	vbox.offset_bottom = -20
	vbox.add_theme_constant_override("separation", 10)
	panel.add_child(vbox)

	var title := Label.new()
	title.text = "PAUSED"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	if font_bold:
		title.add_theme_font_override("font", font_bold)
		title.add_theme_font_size_override("font_size", 15)
	title.modulate = Color(1.0, 0.88, 0.38)
	vbox.add_child(title)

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

	var style_btn := func(b: Button, text: String, icon_tex: Texture2D) -> void:
		b.text = text
		b.icon = icon_tex
		b.icon_alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.expand_icon = true
		b.add_theme_stylebox_override("normal", UIThemeHelper.make_button_style(false, false))
		b.add_theme_stylebox_override("hover", UIThemeHelper.make_button_style(false, true))
		b.add_theme_stylebox_override("pressed", UIThemeHelper.make_button_style(true, false))
		b.add_theme_stylebox_override("focus", UIThemeHelper.make_button_style(false, true))
		b.add_theme_color_override("font_color", Color(0.97, 0.90, 0.72))
		b.add_theme_color_override("font_hover_color", Color(1.0, 0.98, 0.86))
		if font_reg:
			b.add_theme_font_override("font", font_reg)
			b.add_theme_font_size_override("font_size", 9)
		b.custom_minimum_size = Vector2(0, 40)

	var resume_btn := Button.new()
	style_btn.call(resume_btn, "RESUME  (ESC)", UIThemeHelper.icon_play())
	resume_btn.pressed.connect(toggle_pause)
	vbox.add_child(resume_btn)

	var restart_btn := Button.new()
	style_btn.call(restart_btn, "RESTART LEVEL  (R)", UIThemeHelper.icon_sword())
	restart_btn.pressed.connect(restart_level)
	vbox.add_child(restart_btn)

	var settings_btn := Button.new()
	style_btn.call(settings_btn, "SETTINGS", UIThemeHelper.icon_settings())
	settings_btn.pressed.connect(func() -> void:
		if has_open_settings():
			return
		var sp := SettingsPanelScript.new()
		get_tree().root.add_child(sp)
		sp.closed.connect(func() -> void: _settings_modal = null)
		_settings_modal = sp
	)
	vbox.add_child(settings_btn)

	var menu_btn := Button.new()
	style_btn.call(menu_btn, "MAIN MENU", UIThemeHelper.icon_map())
	menu_btn.pressed.connect(func() -> void:
		if is_paused:
			is_paused = false
			get_tree().paused = false
		if has_node("/root/AudioManager"):
			get_node("/root/AudioManager").resume_music()
		get_tree().change_scene_to_file("res://Scenes/MainMenu.tscn")
	)
	vbox.add_child(menu_btn)

	var exit_btn := Button.new()
	style_btn.call(exit_btn, "EXIT GAME", UIThemeHelper.icon_close())
	exit_btn.pressed.connect(func() -> void:
		get_tree().paused = false
		get_tree().quit()
	)
	vbox.add_child(exit_btn)

	if has_node("/root/AudioManager"):
		get_node("/root/AudioManager").hook_buttons(canvas)

	return canvas
