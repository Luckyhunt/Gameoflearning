# ============================================================
# ParticleSystem.gd  —  Cached, Pooled Particle Effects System
# ============================================================
# Generates and caches tiny pixel textures once at startup and
# pools CPUParticles2D nodes for dust, jumps, landings, coins,
# checkpoints, hazards, and deaths.
# ============================================================

extends Node2D
class_name ParticleSystem

enum ParticleType {
	DUST,
	LANDING,
	JUMP,
	COIN,
	CHECKPOINT,
	HAZARD,
	DEATH,
	POWERUP
}

var _art_director: ArtDirector = null
var _particle_pools: Dictionary = {}
var _tex_cache: Dictionary = {}
var _quality: int = 2  # 0=Low, 1=Medium, 2=High

func _ready() -> void:
	_art_director = get_node_or_null("/root/ArtDirector")
	if not _art_director:
		_art_director = ArtDirector.new()
		_art_director.name = "ArtDirector"
		get_tree().root.call_deferred("add_child", _art_director)

	_build_cached_textures()
	_initialize_pools()

func set_quality(q: int) -> void:
	_quality = clampi(q, 0, 2)

func _build_cached_textures() -> void:
	_tex_cache["dust"] = _create_circle_texture(8, 3.0)
	_tex_cache["coin"] = _create_circle_texture(8, 3.5)
	_tex_cache["star"] = _create_diamond_texture(8)
	_tex_cache["spark"] = _create_square_texture(4)
	_tex_cache["explosion"] = _create_circle_texture(10, 4.5)

func _initialize_pools() -> void:
	for particle_type in ParticleType.values():
		_particle_pools[particle_type] = []

func spawn_dust(pos: Vector2) -> void:
	spawn_particles(ParticleType.DUST, pos, 1)

func spawn_landing(pos: Vector2) -> void:
	spawn_particles(ParticleType.LANDING, pos, 1)

func spawn_jump(pos: Vector2) -> void:
	spawn_particles(ParticleType.JUMP, pos, 1)

func spawn_coin(pos: Vector2) -> void:
	spawn_particles(ParticleType.COIN, pos, 1)

func spawn_checkpoint(pos: Vector2) -> void:
	spawn_particles(ParticleType.CHECKPOINT, pos, 1)

func spawn_hazard(pos: Vector2) -> void:
	spawn_particles(ParticleType.HAZARD, pos, 1)

func spawn_death(pos: Vector2) -> void:
	spawn_particles(ParticleType.DEATH, pos, 1)

func spawn_powerup(pos: Vector2) -> void:
	spawn_particles(ParticleType.POWERUP, pos, 1)

func spawn_particles(type: ParticleType, pos: Vector2, count: int = 1) -> void:
	if _quality <= 0:
		return
	var spawns: int = 1 if _quality == 1 else maxi(count, 1)
	for _i in range(spawns):
		var particle := _get_particle(type)
		if particle:
			_apply_theme_color(particle, type)
			_setup_particle(particle, type, pos)
			if particle.get_parent() != self:
				add_child(particle)

func _get_particle(type: ParticleType) -> CPUParticles2D:
	var pool: Array = _particle_pools[type]
	if pool.size() > 0:
		var particle: CPUParticles2D = pool.pop_back()
		if is_instance_valid(particle):
			return particle

	var particle := CPUParticles2D.new()
	_configure_particle(particle, type)
	return particle

func _apply_theme_color(particle: CPUParticles2D, type: ParticleType) -> void:
	if not _art_director:
		return
	match type:
		ParticleType.DUST:
			var c := _art_director.get_color("primary")
			c.a = 0.65
			particle.color = c
		ParticleType.LANDING:
			var c := _art_director.get_color("secondary")
			c.a = 0.8
			particle.color = c
		ParticleType.JUMP:
			var c := _art_director.get_color("primary")
			c.a = 0.55
			particle.color = c
		ParticleType.COIN:
			particle.color = _art_director.get_coin_color()
		ParticleType.CHECKPOINT, ParticleType.POWERUP:
			particle.color = _art_director.get_color("accent")
		ParticleType.HAZARD, ParticleType.DEATH:
			particle.color = _art_director.get_hazard_color()

func _configure_particle(particle: CPUParticles2D, type: ParticleType) -> void:
	particle.emitting = false
	particle.one_shot = true
	particle.explosiveness = 0.85
	match type:
		ParticleType.DUST:
			particle.amount = 8
			particle.lifetime = 0.45
			particle.texture = _tex_cache["dust"]
			particle.emission_shape = CPUParticles2D.EMISSION_SHAPE_SPHERE
			particle.emission_sphere_radius = 6.0
			particle.direction = Vector2(0, -1)
			particle.spread = 50.0
			particle.initial_velocity_min = 18.0
			particle.initial_velocity_max = 38.0
			particle.gravity = Vector2(0, 60)
		ParticleType.LANDING:
			particle.amount = 10
			particle.lifetime = 0.42
			particle.texture = _tex_cache["dust"]
			particle.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
			particle.emission_rect_extents = Vector2(8, 2)
			particle.direction = Vector2(0, -1)
			particle.spread = 75.0
			particle.initial_velocity_min = 24.0
			particle.initial_velocity_max = 52.0
			particle.gravity = Vector2(0, 90)
		ParticleType.JUMP:
			particle.amount = 8
			particle.lifetime = 0.35
			particle.texture = _tex_cache["dust"]
			particle.emission_shape = CPUParticles2D.EMISSION_SHAPE_SPHERE
			particle.emission_sphere_radius = 5.0
			particle.direction = Vector2(0, 1)
			particle.spread = 40.0
			particle.initial_velocity_min = 20.0
			particle.initial_velocity_max = 42.0
			particle.gravity = Vector2(0, 40)
		ParticleType.COIN:
			particle.amount = 12
			particle.lifetime = 0.55
			particle.texture = _tex_cache["star"]
			particle.emission_shape = CPUParticles2D.EMISSION_SHAPE_SPHERE
			particle.emission_sphere_radius = 8.0
			particle.direction = Vector2(0, -1)
			particle.spread = 180.0
			particle.initial_velocity_min = 40.0
			particle.initial_velocity_max = 85.0
			particle.gravity = Vector2(0, 40)
		ParticleType.CHECKPOINT, ParticleType.POWERUP:
			particle.amount = 16
			particle.lifetime = 0.75
			particle.texture = _tex_cache["star"]
			particle.emission_shape = CPUParticles2D.EMISSION_SHAPE_SPHERE
			particle.emission_sphere_radius = 12.0
			particle.direction = Vector2(0, -1)
			particle.spread = 180.0
			particle.initial_velocity_min = 35.0
			particle.initial_velocity_max = 90.0
			particle.gravity = Vector2(0, -15)
		ParticleType.HAZARD:
			particle.amount = 14
			particle.lifetime = 0.5
			particle.texture = _tex_cache["spark"]
			particle.emission_shape = CPUParticles2D.EMISSION_SHAPE_SPHERE
			particle.emission_sphere_radius = 10.0
			particle.direction = Vector2(0, -1)
			particle.spread = 180.0
			particle.initial_velocity_min = 50.0
			particle.initial_velocity_max = 105.0
			particle.gravity = Vector2(0, 120)
		ParticleType.DEATH:
			particle.amount = 20
			particle.lifetime = 0.7
			particle.texture = _tex_cache["explosion"]
			particle.emission_shape = CPUParticles2D.EMISSION_SHAPE_SPHERE
			particle.emission_sphere_radius = 14.0
			particle.direction = Vector2(0, -1)
			particle.spread = 180.0
			particle.initial_velocity_min = 65.0
			particle.initial_velocity_max = 135.0
			particle.gravity = Vector2(0, 90)

func _setup_particle(particle: CPUParticles2D, type: ParticleType, pos: Vector2) -> void:
	particle.global_position = pos
	particle.one_shot = true
	particle.restart()
	particle.emitting = true

	var tree := get_tree()
	if tree == null:
		return
	var timer := tree.create_timer(particle.lifetime + 0.1)
	timer.timeout.connect(func() -> void:
		if is_instance_valid(self) and is_instance_valid(particle):
			if particle.get_parent() == self:
				remove_child(particle)
			_particle_pools[type].append(particle)
	, CONNECT_ONE_SHOT)

func _create_circle_texture(sz: int, radius: float) -> Texture2D:
	var img := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
	img.fill(Color.TRANSPARENT)
	var center := Vector2(sz / 2.0, sz / 2.0)
	for y in range(sz):
		for x in range(sz):
			var d := center.distance_to(Vector2(x + 0.5, y + 0.5))
			if d < radius:
				img.set_pixel(x, y, Color(1, 1, 1, 1.0 - d / radius))
	return ImageTexture.create_from_image(img)

func _create_diamond_texture(sz: int) -> Texture2D:
	var img := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
	img.fill(Color.TRANSPARENT)
	var c := sz / 2.0
	for y in range(sz):
		for x in range(sz):
			var d := absf(x + 0.5 - c) + absf(y + 0.5 - c)
			if d <= c:
				img.set_pixel(x, y, Color(1, 1, 1, 1.0 - d / c))
	return ImageTexture.create_from_image(img)

func _create_square_texture(sz: int) -> Texture2D:
	var img := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
	img.fill(Color.WHITE)
	return ImageTexture.create_from_image(img)
