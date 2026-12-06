# ============================================================
# VisualManager.gd  —  Visual System Integration Manager
# ============================================================
# Coordinates ArtDirector, BackgroundParallax, ParticleSystem,
# ambient biome weather particles, and theme transitions.
# ============================================================

extends Node
class_name VisualManager

var _art_director: ArtDirector = null
var _tile_visual_generator: TileVisualGenerator = null
var _visual_tile_renderer: VisualTileRenderer = null
var _background_parallax: BackgroundParallax = null
var _particle_system: ParticleSystem = null
var _ambient_layer: CanvasLayer = null
var _ambient_particles: CPUParticles2D = null

var _game_manager: Node = null
var _current_theme: ArtDirector.LevelTheme = ArtDirector.LevelTheme.FOREST
var _graphics_quality: int = 2  # 0=Low, 1=Medium, 2=High

signal theme_changed(theme: ArtDirector.LevelTheme)
signal biome_changed(biomes: Array, is_mixed: bool, label: String)
signal visual_ready()

func _ready() -> void:
	_initialize_visual_systems()
	_connect_to_game_manager()
	set_theme(ArtDirector.LevelTheme.FOREST)
	emit_signal("visual_ready")

func _initialize_visual_systems() -> void:
	_art_director = get_node_or_null("/root/ArtDirector")
	if not _art_director:
		_art_director = ArtDirector.new()
		_art_director.name = "ArtDirector"
		get_tree().root.call_deferred("add_child", _art_director)

	_tile_visual_generator = TileVisualGenerator.new()
	_tile_visual_generator.set_art_director(_art_director)
	add_child(_tile_visual_generator)

	_visual_tile_renderer = VisualTileRenderer.new()
	add_child(_visual_tile_renderer)

	_background_parallax = BackgroundParallax.new()
	add_child(_background_parallax)

	_particle_system = ParticleSystem.new()
	add_child(_particle_system)

	_setup_ambient_weather()

	_art_director.theme_changed.connect(_on_theme_changed)
	_art_director.biome_config_changed.connect(_on_biome_config_changed)

func _setup_ambient_weather() -> void:
	_ambient_layer = CanvasLayer.new()
	_ambient_layer.layer = 1
	add_child(_ambient_layer)

	_ambient_particles = CPUParticles2D.new()
	_ambient_particles.name = "AmbientBiomeParticles"
	_ambient_particles.position = Vector2(640, 360)
	_ambient_particles.amount = 24
	_ambient_particles.lifetime = 5.5
	_ambient_particles.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
	_ambient_particles.emission_rect_extents = Vector2(640, 360)
	_ambient_particles.direction = Vector2(-0.2, 1.0)
	_ambient_particles.spread = 25.0
	_ambient_particles.gravity = Vector2(0, 6)
	_ambient_particles.initial_velocity_min = 12.0
	_ambient_particles.initial_velocity_max = 28.0
	_ambient_particles.scale_amount_min = 2.0
	_ambient_particles.scale_amount_max = 3.5
	_ambient_particles.color = Color(0.65, 0.95, 0.70, 0.35)
	_ambient_layer.add_child(_ambient_particles)

func _connect_to_game_manager() -> void:
	_game_manager = get_node_or_null("/root/GameManager")
	if not _game_manager:
		_game_manager = get_tree().get_first_node_in_group("game_manager")

func set_graphics_quality(quality: int) -> void:
	_graphics_quality = clampi(quality, 0, 2)
	if _ambient_particles:
		match _graphics_quality:
			0:
				_ambient_particles.emitting = false
				_ambient_particles.visible = false
			1:
				_ambient_particles.emitting = true
				_ambient_particles.visible = true
				_ambient_particles.amount = 12
			2:
				_ambient_particles.emitting = true
				_ambient_particles.visible = true
				_ambient_particles.amount = 26
	if _particle_system and _particle_system.has_method("set_quality"):
		_particle_system.set_quality(_graphics_quality)

func set_theme(theme: ArtDirector.LevelTheme) -> void:
	_current_theme = theme
	if _art_director:
		_art_director.set_theme(theme)
	emit_signal("theme_changed", theme)

func get_current_theme() -> ArtDirector.LevelTheme:
	return _current_theme

func get_theme_name() -> String:
	if _art_director:
		return _art_director.get_biome_label()
	return "GREEN"

func get_active_biomes() -> Array[int]:
	if _art_director:
		return _art_director.get_active_biomes()
	return [ArtDirector.BiomeId.GREEN]

func is_mixed_biome() -> bool:
	return _art_director != null and _art_director.is_mixed_biome()

func select_theme_for_level(level_number: int, performance_score: float = 0.5) -> Dictionary:
	if _art_director:
		return _art_director.configure_for_level(level_number, performance_score)
	return {"biomes": [0], "is_mixed": false, "label": "GREEN", "changed": false}

func reset_progression() -> void:
	if _art_director:
		_art_director.reset_progression()

func _on_theme_changed(theme: ArtDirector.LevelTheme) -> void:
	_current_theme = theme
	_update_ambient_weather_for_theme(theme)
	emit_signal("theme_changed", theme)

func _on_biome_config_changed(biomes: Array, is_mixed: bool, label: String) -> void:
	emit_signal("biome_changed", biomes, is_mixed, label)

func _update_ambient_weather_for_theme(theme: ArtDirector.LevelTheme) -> void:
	if _ambient_particles == null:
		return
	match theme:
		ArtDirector.LevelTheme.ICE:
			_ambient_particles.direction = Vector2(-0.3, 1.0)
			_ambient_particles.gravity = Vector2(-4, 14)
			_ambient_particles.initial_velocity_min = 24.0
			_ambient_particles.initial_velocity_max = 52.0
			_ambient_particles.color = Color(0.86, 0.96, 1.0, 0.55)
		ArtDirector.LevelTheme.LAVA:
			_ambient_particles.direction = Vector2(0.1, -1.0)
			_ambient_particles.gravity = Vector2(4, -18)
			_ambient_particles.initial_velocity_min = 22.0
			_ambient_particles.initial_velocity_max = 48.0
			_ambient_particles.color = Color(1.0, 0.58, 0.18, 0.58)
		_:
			_ambient_particles.direction = Vector2(-0.2, 0.6)
			_ambient_particles.gravity = Vector2(2, 4)
			_ambient_particles.initial_velocity_min = 10.0
			_ambient_particles.initial_velocity_max = 22.0
			_ambient_particles.color = Color(0.65, 0.95, 0.72, 0.35)

func set_ambient_enabled(enabled: bool) -> void:
	if _ambient_layer:
		_ambient_layer.visible = enabled

# Particle effect integration
func spawn_dust(pos: Vector2) -> void:
	if _particle_system:
		_particle_system.spawn_particles(ParticleSystem.ParticleType.DUST, pos, 1)

func spawn_landing(pos: Vector2) -> void:
	if _particle_system:
		_particle_system.spawn_particles(ParticleSystem.ParticleType.LANDING, pos, 1)

func spawn_jump(pos: Vector2) -> void:
	if _particle_system:
		_particle_system.spawn_particles(ParticleSystem.ParticleType.JUMP, pos, 1)

func spawn_coin(pos: Vector2) -> void:
	if _particle_system:
		_particle_system.spawn_particles(ParticleSystem.ParticleType.COIN, pos, 1)

func spawn_checkpoint(pos: Vector2) -> void:
	if _particle_system:
		_particle_system.spawn_particles(ParticleSystem.ParticleType.CHECKPOINT, pos, 1)

func spawn_hazard(pos: Vector2) -> void:
	if _particle_system:
		_particle_system.spawn_particles(ParticleSystem.ParticleType.HAZARD, pos, 1)

func spawn_death(pos: Vector2) -> void:
	if _particle_system:
		_particle_system.spawn_particles(ParticleSystem.ParticleType.DEATH, pos, 1)

func spawn_powerup(pos: Vector2) -> void:
	if _particle_system:
		_particle_system.spawn_particles(ParticleSystem.ParticleType.POWERUP, pos, 1)

func set_tile_map(tile_map: TileMap) -> void:
	if _visual_tile_renderer:
		_visual_tile_renderer.set_tile_map(tile_map)

func set_background_scroll(offset: Vector2) -> void:
	if _background_parallax:
		_background_parallax.set_background_scroll(offset)

func get_color(color_name: String) -> Color:
	return _art_director.get_color(color_name)

func get_palette() -> Dictionary:
	return _art_director.get_palette()

func get_platform_color(variant: int = 0) -> Color:
	return _art_director.get_platform_color(variant)

func get_hazard_color() -> Color:
	return _art_director.get_hazard_color()

func get_coin_color() -> Color:
	return _art_director.get_coin_color()

func get_background_color() -> Color:
	return _art_director.get_background_color()

func get_ui_accent_color() -> Color:
	return _art_director.get_ui_accent_color()

func cycle_theme() -> void:
	var themes = [ArtDirector.LevelTheme.FOREST, ArtDirector.LevelTheme.ICE, ArtDirector.LevelTheme.LAVA]
	var current_index := themes.find(_current_theme)
	var next_index := (current_index + 1) % themes.size()
	set_theme(themes[next_index])
