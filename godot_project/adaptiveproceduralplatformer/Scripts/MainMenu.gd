# ============================================================
# MainMenu.gd  —  Polished Pixel-Art Game Entrance Scene
# ============================================================
# Features:
# - Continue (if saved progress exists) & New Game
# - Difficulty Selector (Beginner, Moderate, Advanced, Expert)
# - Functional Settings Modal (Audio, Graphics, Controls)
# - Credits & Exit
# - Crisp 320x180 pixel-art sky & animated Knight/Slime vignette
# ============================================================

extends Control
class_name MainMenu

const UIThemeHelper = preload("res://Scripts/UIThemeHelper.gd")

const GameManagerScript = preload("res://Scripts/GameManager.gd")
const SettingsPanelScript = preload("res://Scripts/SettingsPanel.gd")

signal play_pressed
signal difficulty_pressed
signal settings_pressed
signal statistics_pressed
signal credits_pressed
signal quit_pressed

@onready var btn_play: Button = $CenterContainer/VBoxContainer/BtnPlay
@onready var btn_difficulty: Button = $CenterContainer/VBoxContainer/BtnDifficulty
@onready var btn_settings: Button = $CenterContainer/VBoxContainer/BtnSettings
@onready var btn_statistics: Button = $CenterContainer/VBoxContainer/BtnStatistics
@onready var btn_credits: Button = $CenterContainer/VBoxContainer/BtnCredits
@onready var btn_quit: Button = $CenterContainer/VBoxContainer/BtnQuit

@onready var title_label: Label = $TitleContainer/TitleLabel
@onready var background_panel: Panel = $Background

var _btn_continue: Button = null
var _btn_dungeon: Button = null
var _buttons: Array[Button] = []
var _current_button_index: int = 0

var _difficulties: Array[String] = ["BEGINNER", "MODERATE", "ADVANCED", "EXPERT"]
var _difficulty_idx: int = 0
var _info_popup_layer: CanvasLayer = null
var _info_label: Label = null
var _settings_modal: Node = null

var _knight_spr: Sprite2D = null
var _coin_spr: Sprite2D = null
var _slime_spr: Sprite2D = null
var _knight_timer: float = 0.0
var _knight_frame: int = 0
var _coin_timer: float = 0.0
var _coin_frame: int = 0
var _slime_timer: float = 0.0
var _slime_frame: int = 0

func _ready() -> void:
	var sm := get_node_or_null("/root/SettingsManager")
	var vbox := $CenterContainer/VBoxContainer as VBoxContainer
	if sm and sm.has_method("has_saved_progress") and sm.call("has_saved_progress"):
		_btn_continue = Button.new()
		_btn_continue.name = "BtnContinue"
		_btn_continue.custom_minimum_size = Vector2(360, 44)
		vbox.add_child(_btn_continue)
		vbox.move_child(_btn_continue, 0)
		var saved_lvl: int = int(sm.progress.get("level_number", 1))
		_btn_continue.text = "CONTINUE (LVL %d)" % saved_lvl
		var saved_diff: String = str(sm.progress.get("difficulty", "BEGINNER")).to_upper()
		var idx := _difficulties.find(saved_diff)
		if idx >= 0:
			_difficulty_idx = idx
			GameManagerScript.current_difficulty = saved_diff

	_btn_dungeon = Button.new()
	_btn_dungeon.name = "BtnDungeonMode"
	_btn_dungeon.text = "DUNGEON MODE"
	_btn_dungeon.custom_minimum_size = Vector2(360, 44)
	vbox.add_child(_btn_dungeon)
	vbox.move_child(_btn_dungeon, btn_play.get_index() + 1)

	_buttons = []
	if _btn_continue:
		_buttons.append(_btn_continue)
	_buttons.append_array([btn_play, _btn_dungeon, btn_difficulty, btn_settings, btn_statistics, btn_credits, btn_quit])

	_create_info_popup()
	_setup_game_entrance_visuals()

	if has_node("/root/AudioManager"):
		var audio := get_node("/root/AudioManager")
		audio.hook_buttons(self)
		audio.play_music()

	for i in range(_buttons.size()):
		var b: Button = _buttons[i]
		if not b.mouse_entered.is_connected(_on_button_hovered.bind(i)):
			b.mouse_entered.connect(_on_button_hovered.bind(i))
		if not b.pressed.is_connected(_on_button_pressed.bind(i)):
			b.pressed.connect(_on_button_pressed.bind(i))

	_animate_title_in()
	_animate_buttons_in()
	_animate_background()

func _process(delta: float) -> void:
	if _knight_spr:
		_knight_timer += delta
		if _knight_timer >= 0.15:
			_knight_timer = 0.0
			_knight_frame = (_knight_frame + 1) % 4
			_knight_spr.frame = _knight_frame

	if _coin_spr:
		_coin_timer += delta
		if _coin_timer >= 0.08:
			_coin_timer = 0.0
			_coin_frame = (_coin_frame + 1) % 12
			_coin_spr.frame = _coin_frame

	if _slime_spr:
		_slime_timer += delta
		if _slime_timer >= 0.15:
			_slime_timer = 0.0
			_slime_frame = (_slime_frame + 1) % 4
			_slime_spr.frame = _slime_frame

func _setup_game_entrance_visuals() -> void:
	var font_bold := load("res://Assets/fonts/PixelOperator8-Bold.ttf") as Font
	var font_reg := load("res://Assets/fonts/PixelOperator8.ttf") as Font

	# Fast 320x180 pixel-art sky gradient + clouds + mountain ridge
	var sky_rect := TextureRect.new()
	sky_rect.name = "SkyBackground"
	sky_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	sky_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	sky_rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST

	const SW := 320
	const SH := 180
	var sky_img := Image.create(SW, SH, false, Image.FORMAT_RGBA8)
	var top_sky := Color(0.11, 0.22, 0.45, 1.0)
	var mid_sky := Color(0.24, 0.46, 0.72, 1.0)
	var horizon := Color(0.56, 0.74, 0.88, 1.0)

	for y in range(SH):
		var t := float(y) / float(SH)
		var c: Color = top_sky.lerp(mid_sky, t / 0.6) if t < 0.6 else mid_sky.lerp(horizon, (t - 0.6) / 0.4)
		for x in range(SW):
			sky_img.set_pixel(x, y, c)

	var cloud_pts: Array[Vector2i] = [
		Vector2i(32, 26), Vector2i(82, 38), Vector2i(142, 22),
		Vector2i(200, 34), Vector2i(256, 26), Vector2i(300, 38)
	]
	for pt in cloud_pts:
		for dy in range(-5, 6):
			for dx in range(-14, 15):
				if (float(dx) / 14.0) ** 2.0 + (float(dy) / 5.0) ** 2.0 <= 1.0:
					var px: int = pt.x + dx
					var py: int = pt.y + dy
					if px >= 0 and px < SW and py >= 0 and py < SH:
						var col: Color = Color(0.70, 0.82, 0.92, 0.65) if dy > 1 else Color(0.96, 0.98, 1.0, 0.78)
						sky_img.set_pixel(px, py, col)

	var mtn_col := Color(0.16, 0.26, 0.42, 0.92)
	for x in range(SW):
		var h: float = sin(x * 0.032) * 20.0 + sin(x * 0.08) * 10.0 + cos(x * 0.2) * 4.0
		var top_y: int = clampi(int(108.0 + h), 0, SH - 1)
		for y in range(top_y, SH):
			sky_img.set_pixel(x, y, mtn_col)

	sky_rect.texture = ImageTexture.create_from_image(sky_img)
	add_child(sky_rect)
	move_child(sky_rect, 0)

	if background_panel:
		background_panel.visible = false

	var ambient_particles := CPUParticles2D.new()
	ambient_particles.name = "AmbientMotes"
	ambient_particles.position = Vector2(640, 720)
	ambient_particles.amount = 24
	ambient_particles.lifetime = 6.0
	ambient_particles.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
	ambient_particles.emission_rect_extents = Vector2(640, 20)
	ambient_particles.direction = Vector2(0, -1)
	ambient_particles.spread = 24.0
	ambient_particles.gravity = Vector2(0, -8)
	ambient_particles.initial_velocity_min = 25.0
	ambient_particles.initial_velocity_max = 55.0
	ambient_particles.scale_amount_min = 2.0
	ambient_particles.scale_amount_max = 4.0
	ambient_particles.color = Color(0.45, 0.85, 1.0, 0.45)
	add_child(ambient_particles)
	move_child(ambient_particles, 1)

	if title_label and font_bold:
		title_label.add_theme_font_override("font", font_bold)
		title_label.add_theme_font_size_override("font_size", 28)
		title_label.modulate = Color(1.0, 0.88, 0.38)
		title_label.text = "ADAPTIVE PLATFORMER"

		var tc := title_label.get_parent()
		if tc and not tc.has_node("SubtitleLabel"):
			var sub := Label.new()
			sub.name = "SubtitleLabel"
			sub.add_theme_font_override("font", font_reg)
			sub.add_theme_font_size_override("font_size", 11)
			sub.modulate = Color(0.40, 0.88, 1.0, 0.95)
			sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			tc.add_child(sub)
			sub.position = Vector2(0, 52)

	var tex_normal := load("res://Assets/sprites/btn_stone_normal.png") as Texture2D
	var tex_hover := load("res://Assets/sprites/btn_stone_hover.png") as Texture2D
	var tex_pressed := load("res://Assets/sprites/btn_stone_pressed.png") as Texture2D

	var btn_normal: StyleBox
	var btn_hover: StyleBox
	var btn_pressed: StyleBox

	if tex_normal and tex_hover:
		var s_norm := StyleBoxTexture.new()
		s_norm.texture = tex_normal
		s_norm.texture_margin_left = 6.0
		s_norm.texture_margin_right = 6.0
		s_norm.texture_margin_top = 6.0
		s_norm.texture_margin_bottom = 6.0
		s_norm.content_margin_left = 24.0
		s_norm.content_margin_right = 24.0
		s_norm.content_margin_top = 10.0
		s_norm.content_margin_bottom = 10.0
		btn_normal = s_norm

		var s_hov := StyleBoxTexture.new()
		s_hov.texture = tex_hover
		s_hov.texture_margin_left = 6.0
		s_hov.texture_margin_right = 6.0
		s_hov.texture_margin_top = 6.0
		s_hov.texture_margin_bottom = 6.0
		s_hov.content_margin_left = 24.0
		s_hov.content_margin_right = 24.0
		s_hov.content_margin_top = 10.0
		s_hov.content_margin_bottom = 10.0
		btn_hover = s_hov

		var s_press := StyleBoxTexture.new()
		s_press.texture = tex_pressed if tex_pressed else tex_hover
		s_press.texture_margin_left = 6.0
		s_press.texture_margin_right = 6.0
		s_press.texture_margin_top = 6.0
		s_press.texture_margin_bottom = 6.0
		s_press.content_margin_left = 24.0
		s_press.content_margin_right = 24.0
		s_press.content_margin_top = 11.0
		s_press.content_margin_bottom = 9.0
		btn_pressed = s_press
	else:
		var fb := StyleBoxFlat.new()
		fb.bg_color = Color(0.12, 0.16, 0.24, 0.95)
		fb.border_width_left = 2
		fb.border_width_top = 2
		fb.border_width_right = 2
		fb.border_width_bottom = 2
		fb.border_color = Color(0.35, 0.45, 0.60, 1.0)
		btn_normal = fb
		btn_hover = fb
		btn_pressed = fb

	btn_play.text = "NEW GAME"
	btn_difficulty.text = "DIFFICULTY: " + _difficulties[_difficulty_idx]
	btn_settings.text = "SETTINGS"
	btn_statistics.text = "CONTROLS"
	btn_credits.text = "CREDITS"
	btn_quit.text = "EXIT"

	for btn in _buttons:
		if btn:
			btn.add_theme_stylebox_override("normal", UIThemeHelper.make_button_style(false, false))
			btn.add_theme_stylebox_override("hover", UIThemeHelper.make_button_style(false, true))
			btn.add_theme_stylebox_override("pressed", UIThemeHelper.make_button_style(true, false))
			btn.add_theme_stylebox_override("focus", UIThemeHelper.make_button_style(false, true))
			btn.add_theme_color_override("font_color", Color(0.96, 0.89, 0.68))
			btn.add_theme_color_override("font_hover_color", Color(1.0, 0.96, 0.45))
			btn.add_theme_color_override("font_pressed_color", Color(0.84, 0.72, 0.42))
			btn.add_theme_color_override("font_focus_color", Color(1.0, 0.96, 0.45))
			btn.icon_alignment = HORIZONTAL_ALIGNMENT_LEFT
			btn.expand_icon = true
			if font_bold:
				btn.add_theme_font_override("font", font_bold)
				btn.add_theme_font_size_override("font_size", 10)
	if _btn_continue: _btn_continue.icon = UIThemeHelper.icon_play()
	if btn_play: btn_play.icon = UIThemeHelper.icon_sword()
	if _btn_dungeon: _btn_dungeon.icon = UIThemeHelper.icon_dungeon()
	if btn_difficulty: btn_difficulty.icon = UIThemeHelper.icon_shield()
	if btn_settings: btn_settings.icon = UIThemeHelper.icon_settings()
	if btn_statistics: btn_statistics.icon = UIThemeHelper.icon_compass()
	if btn_credits: btn_credits.icon = UIThemeHelper.icon_map()
	if btn_quit: btn_quit.icon = UIThemeHelper.icon_close()

	# Hero Stage Vignette
	var stage := Control.new()
	stage.name = "HeroStage"
	stage.position = Vector2(260, 470)
	add_child(stage)

	var plat_tex := load("res://Assets/sprites/platforms.png") as Texture2D
	if plat_tex:
		var plat_spr := Sprite2D.new()
		plat_spr.texture = plat_tex
		plat_spr.region_enabled = true
		plat_spr.region_rect = Rect2(16, 0, 32, 16)
		plat_spr.scale = Vector2(4.0, 4.0)
		plat_spr.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		stage.add_child(plat_spr)

	var slime_tex := load("res://Assets/sprites/slime_green.png") as Texture2D
	if slime_tex:
		_slime_spr = Sprite2D.new()
		_slime_spr.name = "SlimeHeroStage"
		_slime_spr.texture = slime_tex
		_slime_spr.hframes = 4
		_slime_spr.vframes = 3
		_slime_spr.frame = 0
		_slime_spr.scale = Vector2(2.6, 2.6)
		_slime_spr.position = Vector2(36, -42)
		_slime_spr.flip_h = true
		_slime_spr.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		stage.add_child(_slime_spr)

	var knight_tex := load("res://Assets/sprites/knight.png") as Texture2D
	if knight_tex:
		_knight_spr = Sprite2D.new()
		_knight_spr.name = "KnightHero"
		_knight_spr.texture = knight_tex
		_knight_spr.hframes = 8
		_knight_spr.vframes = 8
		_knight_spr.frame = 0
		_knight_spr.scale = Vector2(3.2, 3.2)
		_knight_spr.position = Vector2(-28, -50)
		_knight_spr.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		stage.add_child(_knight_spr)

		var tw := create_tween().set_loops()
		tw.tween_property(_knight_spr, "position:y", -53.0, 0.9).set_trans(Tween.TRANS_SINE)
		tw.tween_property(_knight_spr, "position:y", -50.0, 0.9).set_trans(Tween.TRANS_SINE)

	var coin_tex := load("res://Assets/sprites/coin.png") as Texture2D
	if coin_tex:
		_coin_spr = Sprite2D.new()
		_coin_spr.name = "CoinHero"
		_coin_spr.texture = coin_tex
		_coin_spr.hframes = 12
		_coin_spr.frame = 0
		_coin_spr.scale = Vector2(2.6, 2.6)
		_coin_spr.position = Vector2(-28, -114)
		_coin_spr.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		stage.add_child(_coin_spr)
		var ctw := create_tween().set_loops()
		ctw.tween_property(_coin_spr, "position:y", -120.0, 0.7).set_trans(Tween.TRANS_SINE)
		ctw.tween_property(_coin_spr, "position:y", -114.0, 0.7).set_trans(Tween.TRANS_SINE)

	if font_reg:
		var prompt := Label.new()
		prompt.name = "StartPrompt"
		prompt.text = "[ PRESS SPACE OR ENTER TO START ]"
		prompt.add_theme_font_override("font", font_reg)
		prompt.add_theme_font_size_override("font_size", 10)
		prompt.modulate = Color(0.85, 0.9, 1.0, 0.85)
		prompt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		prompt.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
		prompt.offset_top = -48
		prompt.offset_bottom = -18
		add_child(prompt)
		var ptw := create_tween().set_loops()
		ptw.tween_property(prompt, "modulate:a", 0.35, 0.7)
		ptw.tween_property(prompt, "modulate:a", 1.0, 0.7)

func _create_info_popup() -> void:
	_info_popup_layer = CanvasLayer.new()
	_info_popup_layer.layer = 70
	_info_popup_layer.visible = false
	add_child(_info_popup_layer)

	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_info_popup_layer.add_child(root)

	var backdrop := ColorRect.new()
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	backdrop.color = Color(0.02, 0.03, 0.06, 0.72)
	root.add_child(backdrop)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(center)

	var popup := Panel.new()
	popup.custom_minimum_size = Vector2(480, 290)
	var pop_style := StyleBoxFlat.new()
	pop_style.bg_color = Color(0.06, 0.08, 0.14, 0.98)
	pop_style.border_width_left = 3
	pop_style.border_width_top = 3
	pop_style.border_width_right = 3
	pop_style.border_width_bottom = 3
	pop_style.border_color = Color(0.35, 0.75, 0.95, 0.95)
	pop_style.shadow_size = 8
	popup.add_theme_stylebox_override("panel", pop_style)
	center.add_child(popup)

	var vbox := VBoxContainer.new()
	vbox.set_anchors_preset(Control.PRESET_FULL_RECT)
	vbox.offset_left = 24
	vbox.offset_top = 24
	vbox.offset_right = -24
	vbox.offset_bottom = -24
	vbox.add_theme_constant_override("separation", 16)
	popup.add_child(vbox)

	_info_label = Label.new()
	_info_label.autowrap_mode = TextServer.AUTOWRAP_WORD
	_info_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_info_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var font_reg := load("res://Assets/fonts/PixelOperator8.ttf") as Font
	if font_reg:
		_info_label.add_theme_font_override("font", font_reg)
		_info_label.add_theme_font_size_override("font_size", 9)
	vbox.add_child(_info_label)

	var close_btn := Button.new()
	close_btn.text = "CLOSE"
	close_btn.custom_minimum_size = Vector2(140, 36)
	close_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	if font_reg:
		close_btn.add_theme_font_override("font", font_reg)
		close_btn.add_theme_font_size_override("font_size", 9)
	close_btn.pressed.connect(func() -> void: _info_popup_layer.visible = false)
	vbox.add_child(close_btn)

func _input(event: InputEvent) -> void:
	if not visible:
		return
	if _settings_modal != null and is_instance_valid(_settings_modal):
		return
	if _info_popup_layer and _info_popup_layer.visible:
		if event.is_action_pressed("ui_cancel") or event.is_action_pressed("ui_accept"):
			_info_popup_layer.visible = false
		return

	if event.is_action_pressed("ui_down"):
		_navigate_to_button(_current_button_index + 1)
	elif event.is_action_pressed("ui_up"):
		_navigate_to_button(_current_button_index - 1)
	elif event.is_action_pressed("ui_accept"):
		if _current_button_index >= 0 and _current_button_index < _buttons.size():
			_buttons[_current_button_index].pressed.emit()

func _navigate_to_button(index: int) -> void:
	index = wrapi(index, 0, _buttons.size())
	_current_button_index = index
	for i in range(_buttons.size()):
		if i == index:
			_buttons[i].grab_focus()
		else:
			_buttons[i].release_focus()

func _on_button_hovered(index: int) -> void:
	_current_button_index = index
	_animate_button_hover(_buttons[index])

func _on_button_pressed(index: int) -> void:
	if index < 0 or index >= _buttons.size():
		return
	var btn := _buttons[index]
	_animate_button_press(btn)
	var sm := get_node_or_null("/root/SettingsManager")

	if btn == _btn_continue:
		if sm:
			sm.set("resume_requested", true)
		GameManagerScript.current_difficulty = _difficulties[_difficulty_idx]
		emit_signal("play_pressed")
		get_tree().change_scene_to_file("res://Scenes/Main.tscn")
	elif btn == _btn_dungeon:
		emit_signal("play_pressed")
		get_tree().change_scene_to_file("res://Scenes/DungeonMode.tscn")
	elif btn == btn_play:
		if sm:
			sm.set("resume_requested", false)
			sm.call("reset_progress")
		GameManagerScript.current_difficulty = _difficulties[_difficulty_idx]
		emit_signal("play_pressed")
		get_tree().change_scene_to_file("res://Scenes/Main.tscn")
	elif btn == btn_difficulty:
		_difficulty_idx = (_difficulty_idx + 1) % _difficulties.size()
		var selected_diff := _difficulties[_difficulty_idx]
		btn_difficulty.text = "DIFFICULTY: " + selected_diff
		GameManagerScript.current_difficulty = selected_diff
		emit_signal("difficulty_pressed")
	elif btn == btn_settings:
		_open_settings(SettingsPanelScript.Tab.AUDIO)
		emit_signal("settings_pressed")
	elif btn == btn_statistics:
		_open_settings(SettingsPanelScript.Tab.CONTROLS)
		emit_signal("statistics_pressed")
	elif btn == btn_credits:
		_show_info("ADAPTIVE PLATFORMER — CREDITS\n\n• Core C++20 Engine & GDExtension Bridge\n• Procedural Reachability & DDA Analytics\n• Artwork: Brackeys 2D Platformer Asset Pack\n• Music: 'Time for Adventure' by Brackeys\n• Powered by Godot 4.7 & C++ GDExtension")
		emit_signal("credits_pressed")
	elif btn == btn_quit:
		emit_signal("quit_pressed")
		get_tree().quit()

func _open_settings(initial_tab: int) -> void:
	if _settings_modal != null and is_instance_valid(_settings_modal):
		return
	var sp := SettingsPanelScript.new()
	add_child(sp)
	sp.show_tab(initial_tab)
	sp.closed.connect(func() -> void: _settings_modal = null)
	_settings_modal = sp

func _show_info(text: String) -> void:
	if _info_label and _info_popup_layer:
		_info_label.text = text
		_info_popup_layer.visible = true

func _animate_title_in() -> void:
	if title_label:
		title_label.modulate.a = 0.0
		var tween := create_tween()
		tween.tween_property(title_label, "modulate:a", 1.0, 0.7)

func _animate_buttons_in() -> void:
	for i in range(_buttons.size()):
		var button: Button = _buttons[i]
		button.modulate.a = 0.0
		var tween := create_tween()
		tween.tween_interval(0.06 + i * 0.06)
		tween.tween_property(button, "modulate:a", 1.0, 0.35)

func _animate_background() -> void:
	if background_panel:
		background_panel.modulate.a = 0.0

func _animate_button_hover(button: Button) -> void:
	var tween := create_tween()
	tween.tween_property(button, "scale", Vector2(1.04, 1.04), 0.12).set_ease(Tween.EASE_OUT)

func _animate_button_press(button: Button) -> void:
	var tween := create_tween()
	tween.tween_property(button, "scale", Vector2(0.96, 0.96), 0.08).set_ease(Tween.EASE_IN)
	tween.tween_property(button, "scale", Vector2(1.0, 1.0), 0.08).set_ease(Tween.EASE_OUT)
