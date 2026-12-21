## LevelRenderer.gd
## ─────────────────────────────────────────────────────────────────
## Owns the TileMapLayer and decorative prop TileMapLayer.
## Builds a 2x nearest-neighbor pixel-art TileSet exclusively from
## Brackeys world_tileset.png supporting GREEN, ICE, and LAVA biomes
## with full 32x32 solid platforms, ground/wall variations,
## environmental props, and mixed-biome rendering after Level 50.
## ─────────────────────────────────────────────────────────────────

extends Node

const TILE_SIZE: int = 32

# Biome row indices inside our generated unified atlas
const BIOME_GREEN: int = 0
const BIOME_ICE: int   = 1
const BIOME_LAVA: int  = 2

# Column indices inside each biome row
const COL_SOLID_TOP: int   = 0
const COL_SOLID_BODYA: int = 1
const COL_SOLID_BODYB: int = 2
const COL_PLAT_SINGLE: int = 3
const COL_PLAT_LEFT: int   = 4
const COL_PLAT_MID: int    = 5
const COL_PLAT_RIGHT: int  = 6
const COL_HAZARD: int      = 7
const COL_PROP_BUSH: int   = 8
const COL_PROP_ALT: int    = 9
const COL_PROP_MUSH: int   = 10
const COL_PROP_CRATE: int  = 11
const COL_PROP_SIGN: int   = 12
const COL_PROP_ACCENT: int = 13

# Special row (row 3)
const ROW_SPECIAL: int = 3
const COL_SPEC_BOUNCE: int = 0
const COL_SPEC_ICE: int    = 1
const COL_SPEC_SECRET: int = 2

var layer: TileMapLayer = null
var _decor_layer: TileMapLayer = null

var level_width:  int = 38
var level_height: int = 21

var tile_grid: Array = []
var tile_biome_grid: Array = []          # 2D Array[int] (0=GREEN, 1=ICE, 2=LAVA)
var live_coin_tiles: Array = []
var live_checkpoint_tiles: Dictionary = {}
var exit_tile_pos: Vector2i   = Vector2i(-1, -1)
var exit_world_pos: Vector2   = Vector2.ZERO
var spawn_world_pos: Vector2  = Vector2.ZERO

var _active_biomes: Array[int] = [BIOME_GREEN]
var _is_mixed_biome: bool = false

# ─────────────────────────────────────────────────────────────────
func set_biome_config(biomes: Array, is_mixed: bool) -> void:
	_active_biomes.clear()
	for b in biomes:
		_active_biomes.append(clampi(int(b), 0, 2))
	if _active_biomes.is_empty():
		_active_biomes.append(BIOME_GREEN)
	_is_mixed_biome = is_mixed

func _ensure_decor_layer() -> void:
	if layer == null:
		return
	if _decor_layer == null or not is_instance_valid(_decor_layer):
		_decor_layer = TileMapLayer.new()
		_decor_layer.name = "DecorPropLayer"
		_decor_layer.z_index = -1
		_decor_layer.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		_decor_layer.tile_set = layer.tile_set
		layer.get_parent().add_child(_decor_layer)
		layer.get_parent().move_child(_decor_layer, layer.get_index())

# ─────────────────────────────────────────────────────────────────
func render(ld: Dictionary) -> void:
	assert(layer != null, "LevelRenderer: layer not set")
	layer.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	layer.clear()
	_ensure_decor_layer()
	if _decor_layer:
		_decor_layer.tile_set = layer.tile_set
		_decor_layer.clear()

	level_width  = int(ld.get("width",  38))
	level_height = int(ld.get("height", 21))
	var tiles_2d: Array = ld.get("tiles", []) as Array

	tile_grid = tiles_2d
	live_coin_tiles.clear()
	live_checkpoint_tiles.clear()

	# Build per-tile biome assignment (single biome for <=50, spatial zones/clusters for >50)
	_build_biome_grid(ld)

	for y in range(level_height):
		var row: Array = tile_grid[y] as Array
		var brow: Array = tile_biome_grid[y] as Array
		for x in range(level_width):
			var tt: int = int(row[x]) if x < row.size() else 0
			if tt == 0 or tt == 4 or tt == 5 or tt == 6 or tt == 7 or tt == 8:
				continue

			var biome: int = int(brow[x]) if x < brow.size() else _active_biomes[0]

			if tt == 2 or tt == 14:
				# 3-slice solid platform with matching left/mid/right caps (no one-way pass-through)
				var has_left: bool = (x > 0 and (int(row[x - 1]) == 2 or int(row[x - 1]) == 14))
				var has_right: bool = (x < level_width - 1 and (int(row[x + 1]) == 2 or int(row[x + 1]) == 14))
				var col_idx: int = COL_PLAT_MID
				if not has_left and not has_right:
					col_idx = COL_PLAT_SINGLE
				elif not has_left:
					col_idx = COL_PLAT_LEFT
				elif not has_right:
					col_idx = COL_PLAT_RIGHT
				layer.set_cell(Vector2i(x, y), 0, Vector2i(col_idx, biome))

			elif tt == 1:
				# Solid terrain: exposed top uses biome surface cap; interior uses dirt/rock variation
				var tile_above: int = int((tile_grid[y - 1] as Array)[x]) if y > 0 else 1
				var is_top_exposed: bool = (y > 0 and tile_above != 1)
				var col_idx: int = COL_SOLID_TOP if is_top_exposed else (COL_SOLID_BODYA if ((x + y) % 3 != 0) else COL_SOLID_BODYB)
				layer.set_cell(Vector2i(x, y), 0, Vector2i(col_idx, biome))

			elif tt == 3:
				layer.set_cell(Vector2i(x, y), 0, Vector2i(COL_HAZARD, biome))
			elif tt == 12:
				layer.set_cell(Vector2i(x, y), 0, Vector2i(COL_SPEC_BOUNCE, ROW_SPECIAL))
			elif tt == 13:
				layer.set_cell(Vector2i(x, y), 0, Vector2i(COL_SPEC_ICE, ROW_SPECIAL))
			elif tt == 9:
				layer.set_cell(Vector2i(x, y), 0, Vector2i(COL_SPEC_SECRET, ROW_SPECIAL))

	# Render environmental props on ground and platforms (non-colliding background decor)
	_render_environmental_props(ld)

	var sx: int = int(ld.get("spawn_x", 1))
	var sy: int = int(ld.get("spawn_y", 1))
	spawn_world_pos = Vector2(sx * TILE_SIZE + TILE_SIZE / 2.0, sy * TILE_SIZE + TILE_SIZE / 2.0)

	var ex: int = int(ld.get("exit_x", 0))
	var ey: int = int(ld.get("exit_y", 0))
	exit_tile_pos  = Vector2i(ex, ey)
	exit_world_pos = Vector2(ex * TILE_SIZE + TILE_SIZE / 2.0, ey * TILE_SIZE + TILE_SIZE / 2.0)

	_print_stats(ld)

# ─────────────────────────────────────────────────────────────────
func _build_biome_grid(ld: Dictionary) -> void:
	tile_biome_grid.clear()
	var default_biome: int = _active_biomes[0]

	for y in range(level_height):
		var brow: Array = []
		brow.resize(level_width)
		if not _is_mixed_biome or _active_biomes.size() <= 1:
			brow.fill(default_biome)
		else:
			for x in range(level_width):
				# Smooth horizontal + vertical spatial zoning across active biomes
				var zone_idx: int = (x / 10 + (1 if y < 10 else 0)) % _active_biomes.size()
				brow[x] = _active_biomes[zone_idx]
		tile_biome_grid.append(brow)

	# Ensure each multi-tile platform has a uniform biome for clean 3-slice caps
	if _is_mixed_biome and _active_biomes.size() > 1:
		var platforms: Array = ld.get("platforms", []) as Array
		for i in range(platforms.size()):
			var p: Dictionary = platforms[i] as Dictionary
			var px: int = int(p.get("x", 0))
			var py: int = int(p.get("y", 0))
			var plen: int = int(p.get("length", 1))
			var p_biome: int = _active_biomes[(i + py / 5) % _active_biomes.size()]
			if py >= 0 and py < level_height:
				var brow: Array = tile_biome_grid[py] as Array
				for c in range(plen):
					var tx: int = px + c
					if tx >= 0 and tx < level_width:
						brow[tx] = p_biome

# ─────────────────────────────────────────────────────────────────
func _render_environmental_props(ld: Dictionary) -> void:
	if _decor_layer == null:
		return

	var sx: int = int(ld.get("spawn_x", 2))
	var sy: int = int(ld.get("spawn_y", 15))
	var ex: int = int(ld.get("exit_x", 34))
	var ey: int = int(ld.get("exit_y", 10))
	var seed_val: int = int((ld.get("stats", {}) as Dictionary).get("seed", 42))
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_val + 9173

	var prop_cols: Array[int] = [COL_PROP_BUSH, COL_PROP_ALT, COL_PROP_MUSH, COL_PROP_CRATE, COL_PROP_SIGN, COL_PROP_ACCENT]

	# Decorate exposed ground baseline (row height - 2 -> standable row height - 3)
	var ground_decor_y: int = level_height - 3
	if ground_decor_y >= 2:
		for x in range(2, level_width - 2):
			if abs(x - sx) <= 1 or abs(x - ex) <= 1:
				continue
			if get_tile_type(Vector2i(x, ground_decor_y)) != 0:
				continue
			if get_tile_type(Vector2i(x, ground_decor_y + 1)) != 1:
				continue
			if rng.randf() < 0.28:
				var b: int = get_tile_biome(Vector2i(x, ground_decor_y + 1))
				var col_idx: int = prop_cols[rng.randi_range(0, prop_cols.size() - 1)]
				_decor_layer.set_cell(Vector2i(x, ground_decor_y), 0, Vector2i(col_idx, b))

	# Decorate select platforms (away from center enemy spawn if possible, light density)
	var platforms: Array = ld.get("platforms", []) as Array
	for p_raw in platforms:
		var p: Dictionary = p_raw as Dictionary
		var px: int = int(p.get("x", 0))
		var py: int = int(p.get("y", 0))
		var plen: int = int(p.get("length", 1))
		if plen < 3 or py <= 2:
			continue
		if rng.randf() < 0.45:
			var dx: int = px + (0 if rng.randf() < 0.5 else plen - 1)
			var dy: int = py - 1
			if (abs(dx - sx) <= 1 and abs(dy - sy) <= 1) or (abs(dx - ex) <= 1 and abs(dy - ey) <= 1):
				continue
			if get_tile_type(Vector2i(dx, dy)) == 0:
				var b: int = get_tile_biome(Vector2i(dx, py))
				var p_choices: Array[int] = [COL_PROP_BUSH, COL_PROP_MUSH, COL_PROP_ALT]
				var col_idx: int = p_choices[rng.randi_range(0, p_choices.size() - 1)]
				_decor_layer.set_cell(Vector2i(dx, dy), 0, Vector2i(col_idx, b))

# ─────────────────────────────────────────────────────────────────
func collect_coin(tile_pos: Vector2i) -> void:
	var idx: int = live_coin_tiles.find(tile_pos)
	if idx != -1:
		live_coin_tiles.remove_at(idx)
		layer.erase_cell(tile_pos)

func consume_checkpoint(tile_pos: Vector2i) -> void:
	live_checkpoint_tiles.erase(tile_pos)

func get_tile_type(tile_pos: Vector2i) -> int:
	if tile_pos.y < 0 or tile_pos.y >= tile_grid.size():
		return 0
	var row: Array = tile_grid[tile_pos.y] as Array
	if tile_pos.x < 0 or tile_pos.x >= row.size():
		return 0
	return int(row[tile_pos.x])

func get_tile_biome(tile_pos: Vector2i) -> int:
	if tile_pos.y < 0 or tile_pos.y >= tile_biome_grid.size():
		return _active_biomes[0] if not _active_biomes.is_empty() else BIOME_GREEN
	var row: Array = tile_biome_grid[tile_pos.y] as Array
	if tile_pos.x < 0 or tile_pos.x >= row.size():
		return _active_biomes[0] if not _active_biomes.is_empty() else BIOME_GREEN
	return int(row[tile_pos.x])

func build_tile_lookup() -> Dictionary:
	var lookup: Dictionary = {}
	for y in range(tile_grid.size()):
		var row: Array = tile_grid[y] as Array
		for x in range(row.size()):
			lookup[Vector2i(x, y)] = int(row[x])
	return lookup

# ─────────────────────────────────────────────────────────────────
func build_tileset() -> TileSet:
	var ts := TileSet.new()
	ts.tile_size = Vector2i(TILE_SIZE, TILE_SIZE)
	ts.add_physics_layer(0)

	var src := TileSetAtlasSource.new()
	src.texture = _build_unified_atlas_texture()
	src.texture_region_size = Vector2i(TILE_SIZE, TILE_SIZE)
	ts.add_source(src, 0)

	var full_poly := PackedVector2Array([
		Vector2(-16, -16),
		Vector2(16, -16),
		Vector2(16, 16),
		Vector2(-16, 16),
	])
	var hazard_poly := PackedVector2Array([
		Vector2(-14, -6),
		Vector2(14, -6),
		Vector2(14, 16),
		Vector2(-14, 16),
	])

	# Create biome rows (0=GREEN, 1=ICE, 2=LAVA)
	for b in range(3):
		for col in [COL_SOLID_TOP, COL_SOLID_BODYA, COL_SOLID_BODYB]:
			var c := Vector2i(col, b)
			src.create_tile(c)
			var td := src.get_tile_data(c, 0)
			if td:
				td.add_collision_polygon(0)
				td.set_collision_polygon_points(0, 0, full_poly)

		for col in [COL_PLAT_SINGLE, COL_PLAT_LEFT, COL_PLAT_MID, COL_PLAT_RIGHT]:
			var c := Vector2i(col, b)
			src.create_tile(c)
			var td := src.get_tile_data(c, 0)
			if td:
				td.add_collision_polygon(0)
				td.set_collision_polygon_points(0, 0, full_poly)
				td.set_collision_polygon_one_way(0, 0, false)

		var hc := Vector2i(COL_HAZARD, b)
		src.create_tile(hc)
		var htd := src.get_tile_data(hc, 0)
		if htd:
			htd.add_collision_polygon(0)
			htd.set_collision_polygon_points(0, 0, hazard_poly)

		# Props (no collision)
		for col in [COL_PROP_BUSH, COL_PROP_ALT, COL_PROP_MUSH, COL_PROP_CRATE, COL_PROP_SIGN, COL_PROP_ACCENT]:
			src.create_tile(Vector2i(col, b))

	# Special tiles (row 3)
	for col in [COL_SPEC_BOUNCE, COL_SPEC_ICE, COL_SPEC_SECRET]:
		var c := Vector2i(col, ROW_SPECIAL)
		src.create_tile(c)
		var td := src.get_tile_data(c, 0)
		if td:
			td.add_collision_polygon(0)
			td.set_collision_polygon_points(0, 0, full_poly)

	return ts

# ─────────────────────────────────────────────────────────────────
func _build_unified_atlas_texture() -> ImageTexture:
	const COLS := 14
	const ROWS := 4
	var atlas := Image.create(COLS * TILE_SIZE, ROWS * TILE_SIZE, false, Image.FORMAT_RGBA8)
	atlas.fill(Color.TRANSPARENT)

	var world_img: Image = null
	if ResourceLoader.exists("res://Assets/sprites/world_tileset.png"):
		var wt := load("res://Assets/sprites/world_tileset.png") as Texture2D
		if wt:
			world_img = wt.get_image()

	# Observed 16x16 biome tile mappings in world_tileset.png:
	# - GREEN: (0,0) grass top, (0,1) smooth dirt, (1,1) cobble dirt
	# - ICE:   (7,0) snow-capped cyan ice top, (6,1) smooth frost slate, (8,1) cobble slate
	# - LAVA:  (4,0) molten gold volcanic top, (4,1) volcanic rock, (5,1) volcanic cobble
	var biome_specs: Array = [
		{ # 0: GREEN
			"top": Vector2i(0, 0), "body_a": Vector2i(0, 1), "body_b": Vector2i(1, 1),
			"bush": Vector2i(1, 5), "alt": Vector2i(1, 6), "mush": Vector2i(7, 5),
			"crate": Vector2i(7, 3), "sign": Vector2i(8, 3), "accent": Vector2i(9, 3),
			"spike_col": Color(0.76, 0.84, 0.88), "spike_tip": Color(0.95, 0.98, 1.0),
			"spike_base": Color(0.28, 0.42, 0.24)
		},
		{ # 1: ICE
			"top": Vector2i(7, 0), "body_a": Vector2i(6, 1), "body_b": Vector2i(8, 1),
			"bush": Vector2i(6, 6), "alt": Vector2i(6, 2), "mush": Vector2i(7, 8),
			"crate": Vector2i(8, 0), "sign": Vector2i(0, 8), "accent": Vector2i(6, 0),
			"spike_col": Color(0.45, 0.88, 1.0), "spike_tip": Color(0.92, 0.99, 1.0),
			"spike_base": Color(0.20, 0.48, 0.68)
		},
		{ # 2: LAVA
			"top": Vector2i(4, 0), "body_a": Vector2i(4, 1), "body_b": Vector2i(5, 1),
			"bush": Vector2i(5, 6), "alt": Vector2i(1, 11), "mush": Vector2i(7, 6),
			"crate": Vector2i(4, 8), "sign": Vector2i(1, 7), "accent": Vector2i(5, 0),
			"spike_col": Color(1.0, 0.48, 0.14), "spike_tip": Color(1.0, 0.92, 0.38),
			"spike_base": Color(0.48, 0.14, 0.08)
		}
	]

	for b in range(3):
		var sp: Dictionary = biome_specs[b] as Dictionary
		if world_img:
			var top_cell: Vector2i = sp["top"] as Vector2i
			_blit_16_to_32(atlas, world_img, top_cell, Vector2i(COL_SOLID_TOP, b))
			_blit_16_to_32(atlas, world_img, sp["body_a"] as Vector2i, Vector2i(COL_SOLID_BODYA, b))
			_blit_16_to_32(atlas, world_img, sp["body_b"] as Vector2i, Vector2i(COL_SOLID_BODYB, b))
			_blit_16_to_32(atlas, world_img, sp["bush"] as Vector2i, Vector2i(COL_PROP_BUSH, b))
			_blit_16_to_32(atlas, world_img, sp["alt"] as Vector2i, Vector2i(COL_PROP_ALT, b))
			_blit_16_to_32(atlas, world_img, sp["mush"] as Vector2i, Vector2i(COL_PROP_MUSH, b))
			_blit_16_to_32(atlas, world_img, sp["crate"] as Vector2i, Vector2i(COL_PROP_CRATE, b))
			_blit_16_to_32(atlas, world_img, sp["sign"] as Vector2i, Vector2i(COL_PROP_SIGN, b))
			_blit_16_to_32(atlas, world_img, sp["accent"] as Vector2i, Vector2i(COL_PROP_ACCENT, b))

			# Full 32x32 seamless 3-slice platform tiles extracted directly from world_tileset.png
			_blit_full_platform_slices(atlas, world_img, top_cell, b)

		_draw_pixel_spikes(atlas, Vector2i(COL_HAZARD, b), sp["spike_col"], sp["spike_tip"], sp["spike_base"])

	# Special tiles in Row 3
	_draw_special_tile(atlas, Vector2i(COL_SPEC_BOUNCE, ROW_SPECIAL), Color(0.24, 0.82, 0.42), Color(0.95, 0.98, 0.35))
	_draw_special_tile(atlas, Vector2i(COL_SPEC_ICE, ROW_SPECIAL), Color(0.50, 0.88, 1.0), Color(0.92, 0.99, 1.0))
	if world_img:
		_blit_16_to_32(atlas, world_img, Vector2i(8, 0), Vector2i(COL_SPEC_SECRET, ROW_SPECIAL))

	return ImageTexture.create_from_image(atlas)

func _blit_16_to_32(dst: Image, src: Image, src_cell: Vector2i, dst_cell: Vector2i) -> void:
	_blit_rect_2x(dst, src, Rect2i(src_cell.x * 16, src_cell.y * 16, 16, 16), dst_cell)

func _blit_full_platform_slices(dst: Image, src: Image, src_cell: Vector2i, biome_row: int) -> void:
	# Extracts a full 16x16 block from world_tileset.png and builds 4 seamless 32x32
	# full-height slices: SINGLE (borders on both sides), LEFT (border left, seamless right),
	# MID (seamless both sides), RIGHT (seamless left, border right).
	var bx: int = src_cell.x * 16
	var by: int = src_cell.y * 16

	# Single tile: full original 16x16
	_blit_16_to_32(dst, src, src_cell, Vector2i(COL_PLAT_SINGLE, biome_row))

	for sy in range(16):
		for sx in range(16):
			# Map inner columns [2..13] seamlessly across joins instead of repeating the dark 1px side outline
			var src_left_x: int = sx if sx < 14 else (2 + ((sx - 2) % 12))
			var src_mid_x: int = 2 + (sx % 12)
			var src_right_x: int = sx if sx >= 2 else (2 + ((sx + 10) % 12))

			_set_2x_pixel(dst, COL_PLAT_LEFT,  biome_row, sx, sy, src.get_pixel(bx + src_left_x,  by + sy))
			_set_2x_pixel(dst, COL_PLAT_MID,   biome_row, sx, sy, src.get_pixel(bx + src_mid_x,   by + sy))
			_set_2x_pixel(dst, COL_PLAT_RIGHT, biome_row, sx, sy, src.get_pixel(bx + src_right_x, by + sy))

func _set_2x_pixel(dst: Image, dst_col: int, dst_row: int, sx: int, sy: int, c: Color) -> void:
	var dx0: int = dst_col * TILE_SIZE + sx * 2
	var dy0: int = dst_row * TILE_SIZE + sy * 2
	dst.set_pixel(dx0,     dy0,     c)
	dst.set_pixel(dx0 + 1, dy0,     c)
	dst.set_pixel(dx0,     dy0 + 1, c)
	dst.set_pixel(dx0 + 1, dy0 + 1, c)

func _blit_rect_2x(dst: Image, src: Image, src_rect: Rect2i, dst_cell: Vector2i) -> void:
	var dx0: int = dst_cell.x * TILE_SIZE
	var dy0: int = dst_cell.y * TILE_SIZE
	for sy in range(16):
		for sx in range(16):
			var px: int = src_rect.position.x + sx
			var py: int = src_rect.position.y + sy
			if px < 0 or py < 0 or px >= src.get_width() or py >= src.get_height():
				continue
			var c: Color = src.get_pixel(px, py)
			dst.set_pixel(dx0 + sx * 2,     dy0 + sy * 2,     c)
			dst.set_pixel(dx0 + sx * 2 + 1, dy0 + sy * 2,     c)
			dst.set_pixel(dx0 + sx * 2,     dy0 + sy * 2 + 1, c)
			dst.set_pixel(dx0 + sx * 2 + 1, dy0 + sy * 2 + 1, c)

func _draw_pixel_spikes(dst: Image, dst_cell: Vector2i, body_col: Color, tip_col: Color, base_col: Color) -> void:
	var dx0: int = dst_cell.x * TILE_SIZE
	var dy0: int = dst_cell.y * TILE_SIZE
	# Draw 4 crisp pixel spikes (8px wide each, 2x pixel blocks)
	for s in range(4):
		var sx_base: int = s * 8
		for y in range(12, 32):
			var progress: float = float(31 - y) / 19.0
			var half_w: int = int(round((1.0 - progress) * 3.5))
			for x in range(sx_base + 4 - half_w, sx_base + 4 + half_w + 1):
				if x >= 0 and x < TILE_SIZE:
					var c := tip_col if y < 17 else (base_col if y > 26 else body_col)
					dst.set_pixel(dx0 + x, dy0 + y, c)
	for y in range(28, 32):
		for x in range(TILE_SIZE):
			dst.set_pixel(dx0 + x, dy0 + y, base_col.darkened(0.25))

func _draw_special_tile(dst: Image, dst_cell: Vector2i, main_col: Color, hi_col: Color) -> void:
	var dx0: int = dst_cell.x * TILE_SIZE
	var dy0: int = dst_cell.y * TILE_SIZE
	for y in range(TILE_SIZE):
		for x in range(TILE_SIZE):
			var border: bool = (x < 2 or y < 2 or x >= TILE_SIZE - 2 or y >= TILE_SIZE - 2)
			var c: Color = main_col.darkened(0.35) if border else (hi_col if y < 6 else main_col)
			dst.set_pixel(dx0 + x, dy0 + y, c)

# ─────────────────────────────────────────────────────────────────
func _print_stats(ld: Dictionary) -> void:
	var stats: Dictionary = ld.get("stats", {}) as Dictionary
	if stats.is_empty():
		return
	var gen_name: String = str(stats.get("generator", "PLE"))
	print("[LevelRenderer] Seed:%d Jumps:%d DiffScore:%.2f Valid:%s Gen:%s" % [
		int(stats.get("seed", 0)),
		int(stats.get("jump_count", 0)),
		float(stats.get("difficulty_score", 0.0)),
		"YES" if bool(stats.get("valid", ld.get("valid", false))) else "NO",
		gen_name
	])

func get_level_dimensions() -> Array:
	return [level_width, level_height]
