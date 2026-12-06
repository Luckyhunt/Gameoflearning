## ============================================================
## AudioManager.gd — Global Audio & Bus Management System
## ============================================================
## Handles:
## - Dedicated Godot Audio Buses: Master, Music, SFX, UI
## - Background Music (BGM) with loop, pause, and clean shutdown
## - Polyphonic Sound Effects (SFX) pooling + anti-overlap throttle
## - UI button hover & click binding
## ============================================================

extends Node

var master_volume: float = 1.0
var music_volume: float = 0.8
var sfx_volume: float = 0.9
var is_muted: bool = false

var _music_player: AudioStreamPlayer
var _ui_player: AudioStreamPlayer
var _sfx_pool: Array[AudioStreamPlayer] = []
const SFX_POOL_SIZE: int = 12

var _sounds: Dictionary = {}
var _music_stream: AudioStream = null
var _last_play_msec: Dictionary = {}

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_setup_audio_buses()

	_music_player = AudioStreamPlayer.new()
	_music_player.name = "MusicPlayer"
	_music_player.bus = "Music"
	add_child(_music_player)

	_ui_player = AudioStreamPlayer.new()
	_ui_player.name = "UISFXPlayer"
	_ui_player.bus = "UI"
	add_child(_ui_player)

	for i in range(SFX_POOL_SIZE):
		var player := AudioStreamPlayer.new()
		player.name = "SFXPlayer_%d" % i
		player.bus = "SFX"
		add_child(player)
		_sfx_pool.append(player)

	_load_sound("jump", "res://Assets/sounds/jump.wav")
	_load_sound("coin", "res://Assets/sounds/coin.wav")
	_load_sound("hurt", "res://Assets/sounds/hurt.wav")
	_load_sound("explosion", "res://Assets/sounds/explosion.wav")
	_load_sound("power_up", "res://Assets/sounds/power_up.wav")
	_load_sound("tap", "res://Assets/sounds/tap.wav")

	var music_path := "res://Assets/music/time_for_adventure.mp3"
	if ResourceLoader.exists(music_path):
		_music_stream = load(music_path)
		if _music_stream is AudioStreamMP3:
			(_music_stream as AudioStreamMP3).loop = true

	_apply_bus_volumes()

func _exit_tree() -> void:
	if _music_player:
		_music_player.stop()
		_music_player.stream = null
	if _ui_player:
		_ui_player.stop()
		_ui_player.stream = null
	for p in _sfx_pool:
		if is_instance_valid(p):
			p.stop()
			p.stream = null
	_sounds.clear()
	_music_stream = null

func _setup_audio_buses() -> void:
	for bus_name in ["Music", "SFX", "UI"]:
		if AudioServer.get_bus_index(bus_name) == -1:
			var idx := AudioServer.bus_count
			AudioServer.add_bus(idx)
			AudioServer.set_bus_name(idx, bus_name)
			AudioServer.set_bus_send(idx, "Master")

func _apply_bus_volumes() -> void:
	var master_idx := AudioServer.get_bus_index("Master")
	var music_idx := AudioServer.get_bus_index("Music")
	var sfx_idx := AudioServer.get_bus_index("SFX")
	var ui_idx := AudioServer.get_bus_index("UI")

	if master_idx >= 0:
		AudioServer.set_bus_mute(master_idx, is_muted or master_volume <= 0.001)
		AudioServer.set_bus_volume_db(master_idx, linear_to_db(maxf(master_volume, 0.0001)))
	if music_idx >= 0:
		AudioServer.set_bus_mute(music_idx, music_volume <= 0.001)
		AudioServer.set_bus_volume_db(music_idx, linear_to_db(maxf(music_volume, 0.0001)) - 4.0)
	if sfx_idx >= 0:
		AudioServer.set_bus_mute(sfx_idx, sfx_volume <= 0.001)
		AudioServer.set_bus_volume_db(sfx_idx, linear_to_db(maxf(sfx_volume, 0.0001)))
	if ui_idx >= 0:
		AudioServer.set_bus_mute(ui_idx, sfx_volume <= 0.001)
		AudioServer.set_bus_volume_db(ui_idx, linear_to_db(maxf(sfx_volume, 0.0001)))

func _load_sound(key: String, path: String) -> void:
	if ResourceLoader.exists(path):
		var stream: AudioStream = load(path)
		if stream:
			_sounds[key] = stream
	else:
		push_warning("[AudioManager] Sound file not found: " + path)

func play_sound(key: String, pitch_scale: float = 1.0, volume_offset_db: float = 0.0) -> void:
	if is_muted or master_volume <= 0.001 or sfx_volume <= 0.001:
		return
	if not _sounds.has(key):
		return

	# Prevent rapid overlapping spam of identical SFX within 45ms
	var now_msec := Time.get_ticks_msec()
	var prev_msec: int = int(_last_play_msec.get(key, -1000))
	if now_msec - prev_msec < 45:
		return
	_last_play_msec[key] = now_msec

	var stream: AudioStream = _sounds[key]
	if key == "tap" and _ui_player:
		_ui_player.stream = stream
		_ui_player.pitch_scale = pitch_scale
		_ui_player.volume_db = clampf(volume_offset_db, -40.0, 0.0)
		_ui_player.play()
		return

	var player: AudioStreamPlayer = _get_available_sfx_player()
	if player:
		player.stream = stream
		player.pitch_scale = pitch_scale
		player.volume_db = clampf(volume_offset_db, -40.0, 0.0)
		player.play()

func play_music(_loop: bool = true, _volume_offset_db: float = -4.0) -> void:
	if _music_stream == null or _music_player == null:
		return
	if _music_player.stream != _music_stream:
		_music_player.stream = _music_stream
	_apply_bus_volumes()
	if not _music_player.playing:
		_music_player.play()

func stop_music() -> void:
	if _music_player:
		_music_player.stop()

func pause_music() -> void:
	if _music_player:
		_music_player.stream_paused = true

func resume_music() -> void:
	if _music_player:
		_music_player.stream_paused = false

func toggle_mute() -> bool:
	is_muted = !is_muted
	_apply_bus_volumes()
	return is_muted

func set_muted(m: bool) -> void:
	is_muted = m
	_apply_bus_volumes()

func set_master_volume(vol: float) -> void:
	master_volume = clampf(vol, 0.0, 1.0)
	_apply_bus_volumes()

func set_music_volume(vol: float) -> void:
	music_volume = clampf(vol, 0.0, 1.0)
	_apply_bus_volumes()

func set_sfx_volume(vol: float) -> void:
	sfx_volume = clampf(vol, 0.0, 1.0)
	_apply_bus_volumes()

func _get_available_sfx_player() -> AudioStreamPlayer:
	for p in _sfx_pool:
		if not p.playing:
			return p
	return _sfx_pool[0] if _sfx_pool.size() > 0 else null

func hook_buttons(root: Node) -> void:
	if root is Button:
		_bind_button(root as Button)
	for child in root.get_children():
		hook_buttons(child)

func _bind_button(btn: Button) -> void:
	if not btn.is_connected("mouse_entered", Callable(self, "_on_btn_hover")):
		btn.mouse_entered.connect(_on_btn_hover)
	if not btn.is_connected("pressed", Callable(self, "_on_btn_pressed")):
		btn.pressed.connect(_on_btn_pressed)

func _on_btn_hover() -> void:
	play_sound("tap", 1.18, -6.0)

func _on_btn_pressed() -> void:
	play_sound("tap", 1.0, -2.0)
