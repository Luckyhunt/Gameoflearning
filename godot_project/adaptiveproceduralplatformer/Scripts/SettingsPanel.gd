## ============================================================
## SettingsPanel.gd — Functional Audio / Graphics / Controls UI
## ============================================================
## Reusable modal overlay for MainMenu and PauseMenu.
## Connects every slider, toggle, dropdown, and keybind button
## directly to SettingsManager and AudioManager.
## ============================================================

extends CanvasLayer
class_name SettingsPanel

signal closed

enum Tab { AUDIO, GRAPHICS, CONTROLS }

var _active_tab: int = Tab.AUDIO
var _tab_buttons: Array[Button] = []
var _tab_containers: Array[Control] = []
var _waiting_for_action: String = ""
var _key_buttons: Dictionary = {}

var _panel: Panel = null
var _lbl_status: Label = null

func _ready() -> void:
	layer = 90
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build_ui()
	_sync_from_settings()
	show_tab(Tab.AUDIO)

func show_tab(tab_idx: int) -> void:
	_active_tab = clampi(tab_idx, 0, 2)
	for i in range(_tab_containers.size()):
		_tab_containers[i].visible = (i == _active_tab)
	for i in range(_tab_buttons.size()):
		_tab_buttons[i].modulate = Color(1.0, 0.90, 0.35) if i == _active_tab else Color(0.75, 0.82, 0.92)

func _build_ui() -> void:
	var font_bold := load("res://Assets/fonts/PixelOperator8-Bold.ttf") as Font
	var font_reg := load("res://Assets/fonts/PixelOperator8.ttf") as Font

	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(root)

	var backdrop := ColorRect.new()
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	backdrop.color = Color(0.02, 0.03, 0.06, 0.78)
	root.add_child(backdrop)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(center)

	_panel = Panel.new()
	_panel.custom_minimum_size = Vector2(620, 460)
	var p_style := StyleBoxFlat.new()
	p_style.bg_color = Color(0.06, 0.08, 0.14, 0.98)
	p_style.border_width_left = 3
	p_style.border_width_top = 3
	p_style.border_width_right = 3
	p_style.border_width_bottom = 3
	p_style.border_color = Color(0.35, 0.62, 0.86, 0.95)
	p_style.shadow_color = Color(0, 0, 0, 0.75)
	p_style.shadow_size = 10
	_panel.add_theme_stylebox_override("panel", p_style)
	center.add_child(_panel)

	var vbox := VBoxContainer.new()
	vbox.set_anchors_preset(Control.PRESET_FULL_RECT)
	vbox.offset_left = 24
	vbox.offset_top = 20
	vbox.offset_right = -24
	vbox.offset_bottom = -20
	vbox.add_theme_constant_override("separation", 12)
	_panel.add_child(vbox)

	# Title
	var title := Label.new()
	title.text = "SETTINGS"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.modulate = Color(1.0, 0.88, 0.38)
	if font_bold:
		title.add_theme_font_override("font", font_bold)
		title.add_theme_font_size_override("font_size", 16)
	vbox.add_child(title)

	# Tab Bar
	var tab_bar := HBoxContainer.new()
	tab_bar.alignment = BoxContainer.ALIGNMENT_CENTER
	tab_bar.add_theme_constant_override("separation", 10)
	vbox.add_child(tab_bar)

	for i in range(3):
		var names := ["AUDIO", "GRAPHICS", "CONTROLS"]
		var tb := _make_button(names[i], font_bold, 9, Vector2(140, 34))
		var idx := i
		tb.pressed.connect(func() -> void: show_tab(idx))
		tab_bar.add_child(tb)
		_tab_buttons.append(tb)

	var sep := ColorRect.new()
	sep.color = Color(0.28, 0.42, 0.62, 0.8)
	sep.custom_minimum_size = Vector2(0, 2)
	vbox.add_child(sep)

	# Tab Content Host
	var content_host := Control.new()
	content_host.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(content_host)

	var audio_tab := _build_audio_tab(font_reg, font_bold)
	var graphics_tab := _build_graphics_tab(font_reg, font_bold)
	var controls_tab := _build_controls_tab(font_reg, font_bold)
	for t in [audio_tab, graphics_tab, controls_tab]:
		t.set_anchors_preset(Control.PRESET_FULL_RECT)
		content_host.add_child(t)
		_tab_containers.append(t)

	# Footer status & Close button
	_lbl_status = Label.new()
	_lbl_status.text = "Changes are saved automatically."
	_lbl_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_lbl_status.modulate = Color(0.68, 0.78, 0.90)
	if font_reg:
		_lbl_status.add_theme_font_override("font", font_reg)
		_lbl_status.add_theme_font_size_override("font_size", 8)
	vbox.add_child(_lbl_status)

	var footer := HBoxContainer.new()
	footer.alignment = BoxContainer.ALIGNMENT_CENTER
	footer.add_theme_constant_override("separation", 16)
	vbox.add_child(footer)

	var btn_close := _make_button("SAVE & BACK  (ESC)", font_bold, 9, Vector2(210, 38))
	btn_close.pressed.connect(_close)
	footer.add_child(btn_close)

	if has_node("/root/AudioManager"):
		get_node("/root/AudioManager").hook_buttons(self)

func _build_audio_tab(font_reg: Font, font_bold: Font) -> VBoxContainer:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 14)

	var sm := get_node_or_null("/root/SettingsManager")
	var s: Dictionary = sm.get("settings") if sm else {}

	box.add_child(_make_slider_row("MASTER VOLUME", 0.0, 1.0, 0.05, float(s.get("master_volume", 0.85)), font_reg, font_bold,
		func(val: float) -> void:
			if sm:
				sm.settings["master_volume"] = val
				sm.apply_all()
				sm.save_settings()
	, true))

	box.add_child(_make_slider_row("MUSIC VOLUME", 0.0, 1.0, 0.05, float(s.get("music_volume", 0.75)), font_reg, font_bold,
		func(val: float) -> void:
			if sm:
				sm.settings["music_volume"] = val
				sm.apply_all()
				sm.save_settings()
	, false))

	box.add_child(_make_slider_row("SFX & UI VOLUME", 0.0, 1.0, 0.05, float(s.get("sfx_volume", 0.90)), font_reg, font_bold,
		func(val: float) -> void:
			if sm:
				sm.settings["sfx_volume"] = val
				sm.apply_all()
				sm.save_settings()
				if has_node("/root/AudioManager"):
					get_node("/root/AudioManager").play_sound("tap", 1.05, -2.0)
	, true))

	box.add_child(_make_toggle_row("MUTE ALL AUDIO", bool(s.get("muted", false)), font_reg, font_bold,
		func(pressed: bool) -> void:
			if sm:
				sm.settings["muted"] = pressed
				sm.apply_all()
				sm.save_settings()
	))

	return box

func _build_graphics_tab(font_reg: Font, font_bold: Font) -> VBoxContainer:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 11)

	var sm := get_node_or_null("/root/SettingsManager")
	var s: Dictionary = sm.get("settings") if sm else {}

	box.add_child(_make_toggle_row("FULLSCREEN MODE", bool(s.get("fullscreen", false)), font_reg, font_bold,
		func(pressed: bool) -> void:
			if sm:
				sm.settings["fullscreen"] = pressed
				sm.apply_all()
				sm.save_settings()
	))

	# Resolution Selector
	var res_row := HBoxContainer.new()
	res_row.add_theme_constant_override("separation", 12)
	var res_lbl := Label.new()
	res_lbl.text = "WINDOW RESOLUTION"
	res_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if font_reg:
		res_lbl.add_theme_font_override("font", font_reg)
		res_lbl.add_theme_font_size_override("font_size", 8)
	res_row.add_child(res_lbl)

	var res_opt := OptionButton.new()
	res_opt.custom_minimum_size = Vector2(210, 32)
	for r_label in ["1280 x 720", "1600 x 900", "1920 x 1080", "2560 x 1440"]:
		res_opt.add_item(r_label)
	res_opt.selected = clampi(int(s.get("resolution_index", 0)), 0, 3)
	if font_bold:
		res_opt.add_theme_font_override("font", font_bold)
		res_opt.add_theme_font_size_override("font_size", 8)
	res_opt.item_selected.connect(func(idx: int) -> void:
		if sm:
			sm.settings["resolution_index"] = idx
			sm.apply_all()
			sm.save_settings()
	)
	res_row.add_child(res_opt)
	box.add_child(res_row)

	box.add_child(_make_toggle_row("VSYNC", bool(s.get("vsync", true)), font_reg, font_bold,
		func(pressed: bool) -> void:
			if sm:
				sm.settings["vsync"] = pressed
				sm.apply_all()
				sm.save_settings()
	))

	# Graphics Quality
	var q_row := HBoxContainer.new()
	q_row.add_theme_constant_override("separation", 12)
	var q_lbl := Label.new()
	q_lbl.text = "GRAPHICS QUALITY"
	q_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if font_reg:
		q_lbl.add_theme_font_override("font", font_reg)
		q_lbl.add_theme_font_size_override("font_size", 8)
	q_row.add_child(q_lbl)

	var q_opt := OptionButton.new()
	q_opt.custom_minimum_size = Vector2(210, 32)
	for q_name in ["LOW (FAST)", "MEDIUM", "HIGH (FULL FX)"]:
		q_opt.add_item(q_name)
	q_opt.selected = clampi(int(s.get("graphics_quality", 2)), 0, 2)
	if font_bold:
		q_opt.add_theme_font_override("font", font_bold)
		q_opt.add_theme_font_size_override("font_size", 8)
	q_opt.item_selected.connect(func(idx: int) -> void:
		if sm:
			sm.settings["graphics_quality"] = idx
			sm.apply_all()
			sm.save_settings()
	)
	q_row.add_child(q_opt)
	box.add_child(q_row)

	box.add_child(_make_slider_row("CAMERA SENSITIVITY", 0.5, 2.0, 0.1, float(s.get("camera_sensitivity", 1.0)), font_reg, font_bold,
		func(val: float) -> void:
			if sm:
				sm.settings["camera_sensitivity"] = val
				sm.apply_all()
				sm.save_settings()
	, false, "%.1fx"))

	box.add_child(_make_slider_row("UI SCALE", 0.85, 1.25, 0.05, float(s.get("ui_scale", 1.0)), font_reg, font_bold,
		func(val: float) -> void:
			if sm:
				sm.settings["ui_scale"] = val
				sm.apply_all()
				sm.save_settings()
	, false))

	return box

func _build_controls_tab(font_reg: Font, font_bold: Font) -> VBoxContainer:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)

	var sm := get_node_or_null("/root/SettingsManager")
	var actions := [
		["move_left", "MOVE LEFT"],
		["move_right", "MOVE RIGHT"],
		["jump", "JUMP"],
		["restart", "RESTART LEVEL"],
		["pause", "PAUSE MENU"]
	]

	for item in actions:
		var action: String = item[0]
		var label_text: String = item[1]
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 12)

		var lbl := Label.new()
		lbl.text = label_text
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		if font_reg:
			lbl.add_theme_font_override("font", font_reg)
			lbl.add_theme_font_size_override("font_size", 8)
		row.add_child(lbl)

		var key_name: String = sm.call("get_keybind_name", action) if sm else "KEY"
		var btn := _make_button(key_name, font_bold, 8, Vector2(180, 32))
		btn.pressed.connect(func() -> void:
			_waiting_for_action = action
			btn.text = "PRESS A KEY..."
			if _lbl_status:
				_lbl_status.text = "Press any key for %s (ESC to cancel)" % label_text
		)
		_key_buttons[action] = btn
		row.add_child(btn)
		box.add_child(row)

	var info := Label.new()
	info.text = "HUD & MAP:  M = Toggle Minimap  |  Tab = Full Map  |  [ / ] = Zoom"
	info.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	info.modulate = Color(0.55, 0.85, 1.0)
	if font_reg:
		info.add_theme_font_override("font", font_reg)
		info.add_theme_font_size_override("font_size", 8)
	box.add_child(info)

	var reset_btn := _make_button("RESET DEFAULT CONTROLS", font_bold, 8, Vector2(230, 32))
	reset_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	reset_btn.pressed.connect(func() -> void:
		if sm:
			sm.call("reset_keybinds")
			_refresh_keybind_labels()
			if _lbl_status:
				_lbl_status.text = "Controls restored to defaults."
	)
	box.add_child(reset_btn)

	return box

func _refresh_keybind_labels() -> void:
	var sm := get_node_or_null("/root/SettingsManager")
	if sm == null:
		return
	for action in _key_buttons.keys():
		var btn := _key_buttons[action] as Button
		if btn:
			btn.text = str(sm.call("get_keybind_name", action))

func _sync_from_settings() -> void:
	_refresh_keybind_labels()

func _make_slider_row(title: String, min_v: float, max_v: float, step_v: float, initial: float, font_reg: Font, font_bold: Font, on_changed: Callable, play_preview: bool = false, fmt: String = "") -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)

	var lbl := Label.new()
	lbl.text = title
	lbl.custom_minimum_size = Vector2(200, 0)
	if font_reg:
		lbl.add_theme_font_override("font", font_reg)
		lbl.add_theme_font_size_override("font_size", 8)
	row.add_child(lbl)

	var slider := HSlider.new()
	slider.min_value = min_v
	slider.max_value = max_v
	slider.step = step_v
	slider.value = initial
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(slider)

	var val_lbl := Label.new()
	val_lbl.custom_minimum_size = Vector2(64, 0)
	val_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	val_lbl.modulate = Color(0.45, 0.90, 1.0)
	if font_bold:
		val_lbl.add_theme_font_override("font", font_bold)
		val_lbl.add_theme_font_size_override("font_size", 9)
	val_lbl.text = (fmt % initial) if not fmt.is_empty() else ("%d%%" % int(round(initial * 100.0)))
	row.add_child(val_lbl)

	slider.value_changed.connect(func(v: float) -> void:
		val_lbl.text = (fmt % v) if not fmt.is_empty() else ("%d%%" % int(round(v * 100.0)))
		on_changed.call(v)
		if play_preview and _lbl_status:
			_lbl_status.text = "%s updated." % title
	)
	return row

func _make_toggle_row(title: String, initial: bool, font_reg: Font, font_bold: Font, on_toggled: Callable) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)

	var lbl := Label.new()
	lbl.text = title
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if font_reg:
		lbl.add_theme_font_override("font", font_reg)
		lbl.add_theme_font_size_override("font_size", 8)
	row.add_child(lbl)

	var btn := _make_button("ON" if initial else "OFF", font_bold, 8, Vector2(110, 32))
	btn.toggle_mode = true
	btn.button_pressed = initial
	btn.modulate = Color(0.45, 1.0, 0.55) if initial else Color(0.85, 0.60, 0.60)
	btn.toggled.connect(func(pressed: bool) -> void:
		btn.text = "ON" if pressed else "OFF"
		btn.modulate = Color(0.45, 1.0, 0.55) if pressed else Color(0.85, 0.60, 0.60)
		on_toggled.call(pressed)
	)
	row.add_child(btn)
	return row

func _make_button(label_text: String, font_bold: Font, font_sz: int, min_sz: Vector2) -> Button:
	var b := Button.new()
	b.text = label_text
	b.custom_minimum_size = min_sz
	var norm := StyleBoxFlat.new()
	norm.bg_color = Color(0.10, 0.14, 0.22, 0.96)
	norm.border_width_left = 2
	norm.border_width_top = 2
	norm.border_width_right = 2
	norm.border_width_bottom = 2
	norm.border_color = Color(0.28, 0.42, 0.62, 0.9)
	var hov := norm.duplicate() as StyleBoxFlat
	hov.bg_color = Color(0.16, 0.24, 0.36, 1.0)
	hov.border_color = Color(0.45, 0.88, 1.0, 1.0)
	b.add_theme_stylebox_override("normal", norm)
	b.add_theme_stylebox_override("hover", hov)
	b.add_theme_stylebox_override("pressed", hov)
	b.add_theme_stylebox_override("focus", hov)
	if font_bold:
		b.add_theme_font_override("font", font_bold)
		b.add_theme_font_size_override("font_size", font_sz)
	return b

func _input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		var kev := event as InputEventKey
		if not _waiting_for_action.is_empty():
			get_viewport().set_input_as_handled()
			if kev.keycode == KEY_ESCAPE:
				_waiting_for_action = ""
				_refresh_keybind_labels()
				if _lbl_status:
					_lbl_status.text = "Keybind cancelled."
				return
			var sm := get_node_or_null("/root/SettingsManager")
			if sm:
				sm.call("set_keybind", _waiting_for_action, int(kev.keycode))
			if _lbl_status:
				_lbl_status.text = "Bound %s to %s." % [_waiting_for_action.to_upper(), OS.get_keycode_string(kev.keycode)]
			_waiting_for_action = ""
			_refresh_keybind_labels()
			return

		if kev.keycode == KEY_ESCAPE:
			get_viewport().set_input_as_handled()
			_close()

func _close() -> void:
	emit_signal("closed")
	queue_free()
