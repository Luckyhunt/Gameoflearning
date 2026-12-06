## Minimap.gd  —  Cached Biome-Aware Tactical Minimap
## ============================================================
## Renders level terrain into a cached ImageTexture (1x per level)
## colored by actual tile biome (GREEN / ICE / LAVA / MIXED).
## Draws dynamic player marker, facing tick, enemy radar blips,
## exit/spawn markers, and camera frustum box with clipping.
## Supports zoom (1.0x / 1.5x / 2.0x), toggle, and expanded view.
## ============================================================

extends Control
class_name Minimap

var level_width: int = 38
var level_height: int = 21
var tile_size: int = 32

var zoom_factor: float = 1.0
var is_expanded_view: bool = false

var _tiles_grid: Array = []
var _biome_grid: Array = []
var _exit_tile: Vector2i = Vector2i.ZERO
var _spawn_tile: Vector2i = Vector2i.ZERO
var _terrain_tex: ImageTexture = null

var _player_ref: Node2D = null
var _camera_ref: CameraController = null

var _pulse_timer: float = 0.0
var _redraw_accum: float = 0.0
const REDRAW_INTERVAL: float = 0.05  # 20 Hz dynamic marker refresh

func _ready() -> void:
	clip_contents = true
	custom_minimum_size = Vector2(204, 108)
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST

func setup_level(ld: Dictionary, player: Node2D, camera: CameraController = null, biome_grid: Array = []) -> void:
	level_width = maxi(1, int(ld.get("width", 38)))
	level_height = maxi(1, int(ld.get("height", 21)))
	_tiles_grid = ld.get("tiles", []) as Array
	_biome_grid = biome_grid
	_spawn_tile = Vector2i(int(ld.get("spawn_x", 2)), int(ld.get("spawn_y", 15)))
	_exit_tile = Vector2i(int(ld.get("exit_x", level_width - 4)), int(ld.get("exit_y", 10)))

	_player_ref = player
	_camera_ref = camera
	_bake_terrain_texture()
	queue_redraw()

func set_zoom_factor(z: float) -> void:
	zoom_factor = clampf(z, 1.0, 2.5)
	queue_redraw()

func adjust_zoom(delta_z: float) -> float:
	set_zoom_factor(zoom_factor + delta_z)
	return zoom_factor

func _bake_terrain_texture() -> void:
	var img := Image.create(level_width, level_height, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.03, 0.05, 0.08, 0.0))

	if _tiles_grid.is_empty():
		_terrain_tex = ImageTexture.create_from_image(img)
		return

	for y in range(mini(_tiles_grid.size(), level_height)):
		var row := _tiles_grid[y] as Array
		var brow: Array = _biome_grid[y] as Array if y < _biome_grid.size() else []
		for x in range(mini(row.size(), level_width)):
			var t := int(row[x])
			var b := int(brow[x]) if x < brow.size() else 0
			if t == 1:
				match b:
					1: img.set_pixel(x, y, Color(0.28, 0.48, 0.68, 0.92)) # ICE wall
					2: img.set_pixel(x, y, Color(0.46, 0.22, 0.18, 0.92)) # LAVA wall
					_: img.set_pixel(x, y, Color(0.24, 0.34, 0.26, 0.92)) # GREEN wall
			elif t == 2:
				match b:
					1: img.set_pixel(x, y, Color(0.45, 0.90, 1.0, 0.98))  # ICE platform
					2: img.set_pixel(x, y, Color(1.0, 0.62, 0.20, 0.98))  # LAVA platform
					_: img.set_pixel(x, y, Color(0.38, 0.88, 0.42, 0.98)) # GREEN platform
			elif t == 3:
				img.set_pixel(x, y, Color(1.0, 0.20, 0.14, 1.0))          # HAZARD
			elif t == 12:
				img.set_pixel(x, y, Color(0.35, 1.0, 0.55, 1.0))          # BOUNCE
			elif t == 13:
				img.set_pixel(x, y, Color(0.68, 0.96, 1.0, 1.0))          # ICE BLOCK

	_terrain_tex = ImageTexture.create_from_image(img)

func _process(delta: float) -> void:
	if not visible:
		return
	_pulse_timer += delta * 4.0
	_redraw_accum += delta
	if _redraw_accum >= REDRAW_INTERVAL:
		_redraw_accum = 0.0
		queue_redraw()

func _draw() -> void:
	var w := size.x
	var h := size.y
	if w <= 2.0 or h <= 2.0:
		return

	draw_rect(Rect2(0, 0, w, h), Color(0.04, 0.06, 0.10, 0.93), true)
	draw_rect(Rect2(1, 1, w - 2, h - 2), Color(0.30, 0.46, 0.66, 0.95), false, 2.0)

	if level_width <= 0 or level_height <= 0:
		return

	var pad := 6.0
	var draw_w := w - pad * 2.0
	var draw_h := h - pad * 2.0
	var base_scale := minf(draw_w / float(level_width), draw_h / float(level_height))
	var active_zoom := 1.0 if is_expanded_view else zoom_factor
	var tile_px := base_scale * active_zoom

	var map_px_w := float(level_width) * tile_px
	var map_px_h := float(level_height) * tile_px

	var offset_x := pad + (draw_w - map_px_w) * 0.5
	var offset_y := pad + (draw_h - map_px_h) * 0.5

	# When zoomed in, center view on player and clamp inside minimap frame
	if active_zoom > 1.01 and _player_ref and is_instance_valid(_player_ref):
		var p_tile_x := _player_ref.global_position.x / float(tile_size)
		var p_tile_y := _player_ref.global_position.y / float(tile_size)
		offset_x = pad + draw_w * 0.5 - p_tile_x * tile_px
		offset_y = pad + draw_h * 0.5 - p_tile_y * tile_px
		if map_px_w > draw_w:
			offset_x = clampf(offset_x, pad + draw_w - map_px_w, pad)
		else:
			offset_x = pad + (draw_w - map_px_w) * 0.5
		if map_px_h > draw_h:
			offset_y = clampf(offset_y, pad + draw_h - map_px_h, pad)
		else:
			offset_y = pad + (draw_h - map_px_h) * 0.5

	if _terrain_tex:
		draw_texture_rect(_terrain_tex, Rect2(offset_x, offset_y, map_px_w, map_px_h), false)

	var pulse := (sin(_pulse_timer * 1.5) + 1.0) * 0.5

	# Spawn / Exit Markers
	if _spawn_tile.x >= 0 and _spawn_tile.y >= 0:
		var sp := Vector2(offset_x + (_spawn_tile.x + 0.5) * tile_px, offset_y + (_spawn_tile.y + 0.5) * tile_px)
		draw_circle(sp, maxf(tile_px * 0.45, 2.2), Color(0.45, 0.78, 1.0, 0.65))

	if _exit_tile.x >= 0 and _exit_tile.y >= 0:
		var ep := Vector2(offset_x + (_exit_tile.x + 0.5) * tile_px, offset_y + (_exit_tile.y + 0.5) * tile_px)
		draw_circle(ep, maxf(tile_px * 0.65, 3.0), Color(1.0, 0.86, 0.28, 0.7 + 0.25 * pulse))

	# Live Enemy Blips (differentiate Green vs Purple slimes)
	var enemies := get_tree().get_nodes_in_group("enemies")
	for e in enemies:
		if is_instance_valid(e) and e is Node2D:
			var e_pos: Vector2 = (e as Node2D).global_position
			var ex := offset_x + (e_pos.x / float(tile_size)) * tile_px
			var ey := offset_y + (e_pos.y / float(tile_size)) * tile_px
			var is_purple := ("enemy_type" in e and int(e.get("enemy_type")) == 1)
			var e_col := Color(0.95, 0.25, 0.85, 0.90) if is_purple else Color(1.0, 0.30, 0.28, 0.90)
			draw_circle(Vector2(ex, ey), maxf(tile_px * 0.65, 3.0), e_col)
			draw_circle(Vector2(ex, ey), maxf(tile_px * 0.28, 1.3), Color(1.0, 0.95, 0.95))

	# Live Player Blip + Facing Tick
	if _player_ref and is_instance_valid(_player_ref):
		var p_world := _player_ref.global_position
		var px := offset_x + (p_world.x / float(tile_size)) * tile_px
		var py := offset_y + (p_world.y / float(tile_size)) * tile_px
		var p_pos := Vector2(px, py)
		var p_col := Color(0.22, 1.0, 0.45, 0.88 + pulse * 0.12)
		draw_circle(p_pos, maxf(tile_px * 0.80, 3.8), p_col)
		draw_circle(p_pos, maxf(tile_px * 0.38, 1.8), Color.WHITE)

		var spr := _player_ref.get_node_or_null("Sprite2D") as Sprite2D
		var facing := -1.0 if (spr and spr.flip_h) else 1.0
		var tip := p_pos + Vector2(facing * maxf(tile_px * 1.15, 5.5), 0.0)
		draw_line(p_pos, tip, Color.WHITE, 1.5)

	# Camera Viewport Box
	if _camera_ref and is_instance_valid(_camera_ref):
		var cam_rect := _camera_ref.get_visible_world_rect()
		var vx := offset_x + (cam_rect.position.x / float(tile_size)) * tile_px
		var vy := offset_y + (cam_rect.position.y / float(tile_size)) * tile_px
		var vw := (cam_rect.size.x / float(tile_size)) * tile_px
		var vh := (cam_rect.size.y / float(tile_size)) * tile_px
		draw_rect(Rect2(vx, vy, vw, vh), Color(1.0, 1.0, 1.0, 0.38), false, 1.0)
