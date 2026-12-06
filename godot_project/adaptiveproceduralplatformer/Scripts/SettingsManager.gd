## ============================================================
## SettingsManager.gd — Persistent Game Settings & Progress
## ============================================================
## Persists Audio, Graphics, Camera, UI, Minimap, and Control
## bindings to user://settings.json and session progress to
## user://progress.json. Applies changes live across all systems.
## ============================================================

extends Node

signal settings_applied

const SETTINGS_PATH := "user://settings.json"
const PROGRESS_PATH := "user://progress.json"

const RESOLUTIONS: Array[Vector2i] = [
	Vector2i(1280, 720),
	Vector2i(1600, 900),
	Vector2i(1920, 1080),
	Vector2i(2560, 1440)
]

const DEFAULT_KEYBINDS: Dictionary = {
	"move_left": KEY_A,
	"move_right": KEY_D,
	"jump": KEY_SPACE,
	"restart": KEY_R,
	"pause": KEY_ESCAPE
}

var settings: Dictionary = {
	"master_volume": 0.85,
	"music_volume": 0.75,
	"sfx_volume": 0.90,
	"muted": false,
	"fullscreen": false,
	"resolution_index": 0,
	"vsync": true,
	"graphics_quality": 2,      # 0=Low, 1=Medium, 2=High
	"camera_sensitivity": 1.0,
	"ui_scale": 1.0,
	"minimap_visible": true,
	"minimap_zoom": 1.0,
	"keybinds": DEFAULT_KEYBINDS.duplicate()
}

var progress: Dictionary = {
	"has_save": false,
	"level_number": 1,
	"best_level": 1,
	"difficulty": "BEGINNER",
	"total_clears": 0
}

var resume_requested: bool = false

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	load_settings()
	load_progress()
	apply_all()

func load_settings() -> void:
	if not FileAccess.file_exists(SETTINGS_PATH):
		return
	var f := FileAccess.open(SETTINGS_PATH, FileAccess.READ)
	if f == null:
		return
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	if parsed is Dictionary:
		var d: Dictionary = parsed as Dictionary
		for key in settings.keys():
			if d.has(key):
				if key == "keybinds" and d[key] is Dictionary:
					var kb: Dictionary = DEFAULT_KEYBINDS.duplicate()
					for act in (d[key] as Dictionary).keys():
						kb[act] = int((d[key] as Dictionary)[act])
					settings["keybinds"] = kb
				else:
					settings[key] = d[key]

func save_settings() -> void:
	var f := FileAccess.open(SETTINGS_PATH, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(settings, "\t"))
		f.close()

func load_progress() -> void:
	if not FileAccess.file_exists(PROGRESS_PATH):
		return
	var f := FileAccess.open(PROGRESS_PATH, FileAccess.READ)
	if f == null:
		return
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	if parsed is Dictionary:
		for key in progress.keys():
			if (parsed as Dictionary).has(key):
				progress[key] = (parsed as Dictionary)[key]

func save_progress(level_num: int, difficulty_str: String) -> void:
	progress["has_save"] = true
	progress["level_number"] = maxi(level_num, 1)
	progress["best_level"] = maxi(int(progress.get("best_level", 1)), level_num)
	progress["difficulty"] = difficulty_str
	progress["total_clears"] = int(progress.get("total_clears", 0)) + 1
	var f := FileAccess.open(PROGRESS_PATH, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(progress, "\t"))
		f.close()

func reset_progress() -> void:
	progress["has_save"] = false
	progress["level_number"] = 1
	var f := FileAccess.open(PROGRESS_PATH, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(progress, "\t"))
		f.close()

func has_saved_progress() -> bool:
	return bool(progress.get("has_save", false)) and int(progress.get("level_number", 1)) > 1

func apply_all() -> void:
	# 1. Audio
	if has_node("/root/AudioManager"):
		var audio := get_node("/root/AudioManager")
		audio.call("set_master_volume", float(settings.get("master_volume", 0.85)))
		audio.call("set_music_volume", float(settings.get("music_volume", 0.75)))
		audio.call("set_sfx_volume", float(settings.get("sfx_volume", 0.90)))
		audio.call("set_muted", bool(settings.get("muted", false)))

	# 2. Display / Graphics (skip window resize in headless mode)
	if DisplayServer.get_name() != "headless":
		var is_fs := bool(settings.get("fullscreen", false))
		if is_fs:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
		else:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
			var res_idx := clampi(int(settings.get("resolution_index", 0)), 0, RESOLUTIONS.size() - 1)
			var target_size := RESOLUTIONS[res_idx]
			if DisplayServer.window_get_size() != target_size:
				DisplayServer.window_set_size(target_size)
				var screen_size := DisplayServer.screen_get_size()
				if screen_size.x >= target_size.x and screen_size.y >= target_size.y:
					DisplayServer.window_set_position((screen_size - target_size) / 2)

		var vsync_on := bool(settings.get("vsync", true))
		DisplayServer.window_set_vsync_mode(
			DisplayServer.VSYNC_ENABLED if vsync_on else DisplayServer.VSYNC_DISABLED
		)

	# 3. UI scale
	var ui_s := clampf(float(settings.get("ui_scale", 1.0)), 0.85, 1.25)
	if get_tree() and get_tree().root:
		get_tree().root.content_scale_factor = ui_s

	# 4. Visual quality
	var vm := get_node_or_null("/root/VisualManager")
	if vm and vm.has_method("set_graphics_quality"):
		vm.call("set_graphics_quality", int(settings.get("graphics_quality", 2)))

	# 5. Input bindings
	_apply_keybinds()

	# 6. Live Camera sensitivity
	var players := get_tree().get_nodes_in_group("player")
	for p in players:
		if is_instance_valid(p):
			var cam := p.get_node_or_null("Camera2D")
			if cam and cam.has_method("set_camera_sensitivity"):
				cam.call("set_camera_sensitivity", float(settings.get("camera_sensitivity", 1.0)))

	emit_signal("settings_applied")

func _apply_keybinds() -> void:
	var kb: Dictionary = settings.get("keybinds", DEFAULT_KEYBINDS) as Dictionary
	for action in DEFAULT_KEYBINDS.keys():
		if not InputMap.has_action(action):
			InputMap.add_action(action)
		var keycode: int = int(kb.get(action, DEFAULT_KEYBINDS[action]))
		# Replace primary key event while keeping secondary arrow keys if present
		var preserved: Array[InputEvent] = []
		for ev in InputMap.action_get_events(action):
			if ev is InputEventKey:
				var k := ev as InputEventKey
				if k.physical_keycode in [KEY_LEFT, KEY_RIGHT, KEY_UP, KEY_DOWN] or k.keycode in [KEY_LEFT, KEY_RIGHT, KEY_UP, KEY_DOWN]:
					preserved.append(ev)
		InputMap.action_erase_events(action)
		var primary := InputEventKey.new()
		primary.physical_keycode = keycode as Key
		primary.keycode = keycode as Key
		InputMap.action_add_event(action, primary)
		for p_ev in preserved:
			InputMap.action_add_event(action, p_ev)

func set_keybind(action: String, keycode: int) -> void:
	var kb: Dictionary = settings.get("keybinds", DEFAULT_KEYBINDS.duplicate()) as Dictionary
	kb[action] = keycode
	settings["keybinds"] = kb
	apply_all()
	save_settings()

func reset_keybinds() -> void:
	settings["keybinds"] = DEFAULT_KEYBINDS.duplicate()
	apply_all()
	save_settings()

func get_keybind_name(action: String) -> String:
	var kb: Dictionary = settings.get("keybinds", DEFAULT_KEYBINDS) as Dictionary
	var code: int = int(kb.get(action, DEFAULT_KEYBINDS.get(action, KEY_NONE)))
	return OS.get_keycode_string(code as Key)
