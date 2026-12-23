# ============================================================
# ArtDirector.gd  —  Art Direction, Biome & Palette Management
# ============================================================
# Manages biome themes (GREEN, ICE, LAVA), mixed-biome combinations
# after Level 50, and performance-based 5-level progression.
# ============================================================

extends Node
class_name ArtDirector

enum LevelTheme {
	FOREST,       # GREEN biome
	ICE,          # ICE biome
	LAVA,         # LAVA biome
	CASTLE,
	FACTORY,
	CAVE,
	RUINS,
	UNDERGROUND
}

enum BiomeId {
	GREEN = 0,
	ICE = 1,
	LAVA = 2
}

signal theme_changed(theme: LevelTheme)
signal biome_config_changed(active_biomes: Array, is_mixed: bool, label: String)

var _theme_palettes: Dictionary = {
	LevelTheme.FOREST: {
		"primary": Color(0.24, 0.72, 0.36),
		"secondary": Color(0.42, 0.86, 0.52),
		"accent": Color(0.95, 0.78, 0.22),
		"background": Color(0.08, 0.14, 0.12),
		"sky_top": Color(0.11, 0.23, 0.46),
		"sky_mid": Color(0.24, 0.47, 0.72),
		"sky_horizon": Color(0.56, 0.76, 0.88),
		"mtn_far": Color(0.17, 0.29, 0.42, 0.88),
		"mtn_near": Color(0.11, 0.22, 0.26, 0.94),
		"platform": Color(0.30, 0.56, 0.30),
		"platform_dark": Color(0.20, 0.38, 0.20),
		"platform_light": Color(0.42, 0.72, 0.42),
		"hazard": Color(0.85, 0.28, 0.20),
		"coin": Color(0.96, 0.80, 0.16),
		"particle": Color(0.55, 0.90, 0.62)
	},
	LevelTheme.ICE: {
		"primary": Color(0.38, 0.78, 0.96),
		"secondary": Color(0.68, 0.92, 1.0),
		"accent": Color(0.45, 0.88, 1.0),
		"background": Color(0.06, 0.10, 0.18),
		"sky_top": Color(0.07, 0.13, 0.28),
		"sky_mid": Color(0.16, 0.32, 0.56),
		"sky_horizon": Color(0.52, 0.76, 0.92),
		"mtn_far": Color(0.20, 0.34, 0.54, 0.88),
		"mtn_near": Color(0.14, 0.26, 0.44, 0.94),
		"platform": Color(0.48, 0.76, 0.92),
		"platform_dark": Color(0.30, 0.52, 0.70),
		"platform_light": Color(0.72, 0.92, 1.0),
		"hazard": Color(0.30, 0.60, 0.95),
		"coin": Color(0.96, 0.80, 0.16),
		"particle": Color(0.82, 0.95, 1.0)
	},
	LevelTheme.LAVA: {
		"primary": Color(0.96, 0.36, 0.18),
		"secondary": Color(1.0, 0.62, 0.24),
		"accent": Color(1.0, 0.82, 0.24),
		"background": Color(0.13, 0.04, 0.03),
		"sky_top": Color(0.12, 0.04, 0.08),
		"sky_mid": Color(0.32, 0.10, 0.10),
		"sky_horizon": Color(0.76, 0.30, 0.12),
		"mtn_far": Color(0.24, 0.10, 0.12, 0.90),
		"mtn_near": Color(0.16, 0.06, 0.07, 0.96),
		"platform": Color(0.68, 0.32, 0.20),
		"platform_dark": Color(0.42, 0.18, 0.14),
		"platform_light": Color(0.92, 0.52, 0.24),
		"hazard": Color(1.0, 0.28, 0.08),
		"coin": Color(0.98, 0.82, 0.20),
		"particle": Color(1.0, 0.56, 0.22)
	},
	LevelTheme.CASTLE: {
		"primary": Color(0.55, 0.50, 0.68),
		"secondary": Color(0.72, 0.68, 0.85),
		"accent": Color(0.88, 0.84, 0.96),
		"background": Color(0.08, 0.07, 0.12),
		"sky_top": Color(0.08, 0.08, 0.18),
		"sky_mid": Color(0.18, 0.16, 0.30),
		"sky_horizon": Color(0.38, 0.34, 0.52),
		"mtn_far": Color(0.16, 0.14, 0.24, 0.88),
		"mtn_near": Color(0.10, 0.09, 0.17, 0.94),
		"platform": Color(0.42, 0.38, 0.48),
		"platform_dark": Color(0.28, 0.24, 0.34),
		"platform_light": Color(0.56, 0.52, 0.64),
		"hazard": Color(0.72, 0.28, 0.46),
		"coin": Color(0.95, 0.78, 0.16),
		"particle": Color(0.78, 0.72, 0.94)
	}
}

var _current_theme: LevelTheme = LevelTheme.FOREST
var _active_biomes: Array[int] = [BiomeId.GREEN]
var _is_mixed_biome: bool = false
var _biome_label: String = "GREEN"
var _last_block_index: int = 0
var _last_single_biome: int = BiomeId.GREEN

func _ready() -> void:
	set_theme(LevelTheme.FOREST)

func set_theme(theme: LevelTheme) -> void:
	_current_theme = theme
	emit_signal("theme_changed", theme)

func get_current_theme() -> LevelTheme:
	return _current_theme

func get_active_biomes() -> Array[int]:
	return _active_biomes

func is_mixed_biome() -> bool:
	return _is_mixed_biome

func get_biome_label() -> String:
	return _biome_label

static func biome_name(b: int) -> String:
	match b:
		BiomeId.GREEN: return "GREEN"
		BiomeId.ICE: return "ICE"
		BiomeId.LAVA: return "LAVA"
		_: return "GREEN"

func configure_for_level(level_num: int, performance_score: float) -> Dictionary:
	var prev_label := _biome_label
	var block_index: int = (maxi(level_num, 1) - 1) / 5
	var perf := clampf(performance_score, 0.0, 1.0)

	if level_num > 50:
		# Post-level 50: mixture of multiple biome tile themes
		_is_mixed_biome = true
		var mix_idx: int = ((level_num - 51) / 5) % 4
		# Performance influences which mix variant is favored
		if perf >= 0.72 and (level_num % 2 == 1):
			mix_idx = 3 # Tri-biome convergence for high performers
		elif perf >= 0.55 and mix_idx == 1:
			mix_idx = 2 # Ice + Lava challenge
		match mix_idx:
			0:
				_active_biomes = [BiomeId.GREEN, BiomeId.LAVA]
				_biome_label = "GREEN + LAVA"
				_current_theme = LevelTheme.LAVA if perf >= 0.55 else LevelTheme.FOREST
			1:
				_active_biomes = [BiomeId.GREEN, BiomeId.ICE]
				_biome_label = "GREEN + ICE"
				_current_theme = LevelTheme.ICE
			2:
				_active_biomes = [BiomeId.ICE, BiomeId.LAVA]
				_biome_label = "ICE + LAVA"
				_current_theme = LevelTheme.LAVA
			_:
				_active_biomes = [BiomeId.GREEN, BiomeId.ICE, BiomeId.LAVA]
				_biome_label = "GREEN + ICE + LAVA"
				_current_theme = LevelTheme.LAVA
	else:
		_is_mixed_biome = false
		if level_num <= 5:
			_last_single_biome = BiomeId.GREEN
			_last_block_index = 0
		elif block_index != _last_block_index:
			_last_block_index = block_index
			# Guarantee all 3 biomes (GREEN, ICE, LAVA) appear every 15-level cycle
			# while letting performance choose the order of ICE vs LAVA.
			var cycle_slot: int = block_index % 3
			if cycle_slot == 0:
				_last_single_biome = BiomeId.GREEN
			elif cycle_slot == 1:
				_last_single_biome = BiomeId.LAVA if perf >= 0.58 else BiomeId.ICE
			else:
				# Pick whichever of ICE / LAVA wasn't played in slot 1
				_last_single_biome = BiomeId.ICE if _last_single_biome == BiomeId.LAVA else BiomeId.LAVA

		_active_biomes = [_last_single_biome]
		_biome_label = biome_name(_last_single_biome)
		match _last_single_biome:
			BiomeId.GREEN: _current_theme = LevelTheme.FOREST
			BiomeId.ICE: _current_theme = LevelTheme.ICE
			BiomeId.LAVA: _current_theme = LevelTheme.LAVA

	var changed := (prev_label != _biome_label)
	emit_signal("theme_changed", _current_theme)
	emit_signal("biome_config_changed", _active_biomes, _is_mixed_biome, _biome_label)
	return {
		"biomes": _active_biomes.duplicate(),
		"is_mixed": _is_mixed_biome,
		"label": _biome_label,
		"changed": changed
	}

func reset_progression() -> void:
	_last_block_index = 0
	_last_single_biome = BiomeId.GREEN
	_active_biomes = [BiomeId.GREEN]
	_is_mixed_biome = false
	_biome_label = "GREEN"
	set_theme(LevelTheme.FOREST)

func get_color(color_name: String) -> Color:
	var palette: Dictionary = _theme_palettes.get(_current_theme, _theme_palettes[LevelTheme.FOREST])
	if palette.has(color_name):
		return palette[color_name]
	return Color.WHITE

func get_palette() -> Dictionary:
	return _theme_palettes.get(_current_theme, _theme_palettes[LevelTheme.FOREST])

func get_theme_name() -> String:
	return _biome_label

func get_platform_color(variant: int = 0) -> Color:
	match variant:
		0: return get_color("platform")
		1: return get_color("platform_dark")
		2: return get_color("platform_light")
		_: return get_color("platform")

func get_hazard_color() -> Color:
	return get_color("hazard")

func get_coin_color() -> Color:
	return get_color("coin")

func get_particle_color() -> Color:
	return get_color("particle")

func get_background_color() -> Color:
	return get_color("background")

func get_ui_accent_color() -> Color:
	return get_color("primary")
