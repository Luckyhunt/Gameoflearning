# ============================================================
# BackgroundParallax.gd  —  Theme-Aware Pixel-Art Parallax
# ============================================================
# Renders crisp 320x180 pixel-art sky gradients, drifting clouds,
# and multi-layer mountain silhouettes tinted per active biome
# (GREEN, ICE, LAVA) with texture caching for instant switching.
# ============================================================

extends ParallaxBackground
class_name BackgroundParallax

const TEX_W: int = 320
const TEX_H: int = 180

var _layers: Array[ParallaxLayer] = []
var _art_director: ArtDirector = null
var _tex_cache: Dictionary = {}  # theme_int -> Array[Texture2D]

func _ready() -> void:
	_art_director = get_node_or_null("/root/ArtDirector")
	if not _art_director:
		_art_director = ArtDirector.new()
		_art_director.name = "ArtDirector"
		get_tree().root.call_deferred("add_child", _art_director)

	_create_parallax_layers()
	_apply_theme()
	if _art_director and not _art_director.theme_changed.is_connected(_on_theme_changed):
		_art_director.theme_changed.connect(_on_theme_changed)

func _create_parallax_layers() -> void:
	for layer in _layers:
		if is_instance_valid(layer):
			layer.queue_free()
	_layers.clear()

	var scales := [Vector2(0.03, 0.01), Vector2(0.10, 0.03), Vector2(0.22, 0.08)]
	for i in range(3):
		var p_layer := ParallaxLayer.new()
		p_layer.motion_scale = scales[i]
		p_layer.motion_mirroring = Vector2(1280, 0)
		add_child(p_layer)
		_layers.append(p_layer)

		var tex_rect := TextureRect.new()
		tex_rect.name = "BackgroundTexture"
		tex_rect.size = Vector2(1280, 720)
		tex_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tex_rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		p_layer.add_child(tex_rect)

func _get_theme_textures(theme: int) -> Array:
	if _tex_cache.has(theme):
		return _tex_cache[theme]
	var arr: Array = [
		_generate_layer_texture(0),
		_generate_layer_texture(1),
		_generate_layer_texture(2)
	]
	_tex_cache[theme] = arr
	return arr

func _generate_layer_texture(layer_index: int) -> Texture2D:
	var image := Image.create(TEX_W, TEX_H, false, Image.FORMAT_RGBA8)
	var top_sky := _art_director.get_color("sky_top") if _art_director else Color(0.11, 0.23, 0.46)
	var mid_sky := _art_director.get_color("sky_mid") if _art_director else Color(0.24, 0.47, 0.72)
	var horizon := _art_director.get_color("sky_horizon") if _art_director else Color(0.56, 0.76, 0.88)
	var mtn_far := _art_director.get_color("mtn_far") if _art_director else Color(0.17, 0.29, 0.42, 0.88)
	var mtn_near := _art_director.get_color("mtn_near") if _art_director else Color(0.11, 0.22, 0.26, 0.94)
	var theme: int = _art_director.get_current_theme() if _art_director else 0

	if layer_index == 0:
		for y in range(TEX_H):
			var t := float(y) / float(TEX_H)
			var c: Color = top_sky.lerp(mid_sky, t / 0.55) if t < 0.55 else mid_sky.lerp(horizon, (t - 0.55) / 0.45)
			for x in range(TEX_W):
				image.set_pixel(x, y, c)

		var cloud_light := Color(0.96, 0.98, 1.0, 0.72)
		var cloud_shade := Color(0.68, 0.80, 0.92, 0.55)
		if theme == ArtDirector.LevelTheme.LAVA:
			cloud_light = Color(0.88, 0.46, 0.28, 0.48)
			cloud_shade = Color(0.32, 0.14, 0.14, 0.55)
		elif theme == ArtDirector.LevelTheme.ICE:
			cloud_light = Color(0.82, 0.96, 1.0, 0.65)
			cloud_shade = Color(0.45, 0.72, 0.90, 0.50)

		var cloud_pts: Array[Vector2i] = [
			Vector2i(36, 28), Vector2i(102, 40), Vector2i(172, 24),
			Vector2i(238, 36), Vector2i(292, 26)
		]
		for pt in cloud_pts:
			_draw_cloud(image, pt.x, pt.y, 16, 6, cloud_light, cloud_shade)

		# Subtle stars / embers in upper sky for Ice & Lava
		if theme == ArtDirector.LevelTheme.ICE or theme == ArtDirector.LevelTheme.LAVA:
			var star_col := Color(0.85, 0.95, 1.0, 0.75) if theme == ArtDirector.LevelTheme.ICE else Color(1.0, 0.72, 0.26, 0.75)
			for i in range(28):
				var sx := (i * 53 + 17) % TEX_W
				var sy := (i * 29 + 7) % 72
				image.set_pixel(sx, sy, star_col)

	elif layer_index == 1:
		image.fill(Color(0, 0, 0, 0))
		_draw_mountain_silhouette(image, 134, mtn_far, 0.028, 18.0, 0.072, 9.0, theme == ArtDirector.LevelTheme.ICE)

	elif layer_index == 2:
		image.fill(Color(0, 0, 0, 0))
		_draw_mountain_silhouette(image, 152, mtn_near, 0.045, 13.0, 0.11, 6.0, false)

	return ImageTexture.create_from_image(image)

func _draw_cloud(image: Image, cx: int, cy: int, w: int, h: int, col_light: Color, col_shade: Color) -> void:
	for dy in range(-h, h + 1):
		for dx in range(-w, w + 1):
			var dist_sq: float = (float(dx) / float(w)) ** 2.0 + (float(dy) / float(h)) ** 2.0
			if dist_sq <= 1.0:
				var px := posmod(cx + dx, TEX_W)
				var py := cy + dy
				if py >= 0 and py < TEX_H:
					var c: Color = col_shade if dy > int(h * 0.2) else col_light
					image.set_pixel(px, py, c)

func _draw_mountain_silhouette(image: Image, base_y: int, mtn_color: Color, freq1: float, amp1: float, freq2: float, amp2: float, snow_caps: bool) -> void:
	var snow_col := Color(0.84, 0.95, 1.0, 0.92)
	for x in range(TEX_W):
		# Periodic across TEX_W so horizontal mirroring is 100% seamless
		var phase := (float(x) / float(TEX_W)) * TAU
		var h: float = sin(phase * 2.0) * amp1 + sin(phase * 5.0 + 0.8) * amp2 + cos(phase * 9.0) * 3.5
		var top_y: int = clampi(int(base_y - 24 + h), 0, TEX_H - 1)
		for y in range(top_y, TEX_H):
			if snow_caps and y - top_y < 4 and h < -6.0:
				image.set_pixel(x, y, snow_col)
			else:
				image.set_pixel(x, y, mtn_color)

func _apply_theme() -> void:
	var theme: int = _art_director.get_current_theme() if _art_director else 0
	var textures := _get_theme_textures(theme)
	for i in range(mini(_layers.size(), textures.size())):
		var tex_rect := _layers[i].get_node_or_null("BackgroundTexture") as TextureRect
		if tex_rect:
			tex_rect.texture = textures[i] as Texture2D

func _on_theme_changed(_theme: ArtDirector.LevelTheme) -> void:
	_apply_theme()

func set_background_scroll(offset: Vector2) -> void:
	scroll_offset = offset
