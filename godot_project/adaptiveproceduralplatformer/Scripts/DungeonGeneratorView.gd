## DungeonGeneratorView.gd
## ─────────────────────────────────────────────────────────────────
## Renders the optimized C++20 DungeonAbstraction (swayam port)
## onto a Godot TileMapLayer using the existing LevelRenderer tileset,
## auto-fits the camera to display the whole dungeon, and draws debug
## overlays for room roles, MST/loop links, and shared edges.
## ─────────────────────────────────────────────────────────────────

extends Node2D
class_name DungeonGeneratorView

const TILE_SIZE: int = 32
const LevelRendererScript = preload("res://Scripts/LevelRenderer.gd")

@export var num_rooms: int = 20
@export var min_size: int = 15
@export var max_size: int = 35
@export var min_main_width: int = 25
@export var min_main_height: int = 25
@export var radius: float = 200.0
@export var min_shared_edge: float = 16.0
@export var slide_step: float = 2.0
@export var loop_edge_ratio: float = 0.15
@export var generate_interior_platforms: bool = true
@export var padding: int = 2
@export var door_width: int = 6
@export var corridor_width: int = 4
@export var dungeon_seed: int = 0
@export var show_debug_overlay: bool = true

var bridge: EngineBridge = null
var tile_layer: TileMapLayer = null
var _renderer: Node = null
var _last_dungeon: Dictionary = {}

func _ready() -> void:
	bridge = get_node_or_null("EngineBridge") as EngineBridge
	tile_layer = get_node_or_null("TileMapLayer") as TileMapLayer

	if bridge == null:
		bridge = EngineBridge.new()
		bridge.name = "EngineBridge"
		add_child(bridge)
	if tile_layer == null:
		tile_layer = TileMapLayer.new()
		tile_layer.name = "TileMapLayer"
		tile_layer.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		add_child(tile_layer)

	_renderer = Node.new()
	_renderer.set_script(LevelRendererScript)
	_renderer.name = "LevelRenderer"
	add_child(_renderer)
	_renderer.set("layer", tile_layer)
	tile_layer.tile_set = _renderer.call("build_tileset") as TileSet

	generate_and_render()

func generate_and_render(override_seed: int = -1) -> Dictionary:
	if bridge == null:
		return {}

	var params := {
		"num_rooms": num_rooms,
		"min_size": min_size,
		"max_size": max_size,
		"min_main_width": min_main_width,
		"min_main_height": min_main_height,
		"radius": radius,
		"min_shared_edge": min_shared_edge,
		"slide_step": slide_step,
		"loop_edge_ratio": loop_edge_ratio,
		"integer_snap_packing": true,
		"generate_interior_platforms": generate_interior_platforms,
		"padding": padding,
		"door_width": door_width,
		"corridor_width": corridor_width,
	}
	if override_seed >= 0:
		params["seed"] = override_seed
	elif dungeon_seed > 0:
		params["seed"] = dungeon_seed

	_last_dungeon = bridge.generate_dungeon_layout(params) as Dictionary
	if not bool(_last_dungeon.get("valid", false)):
		push_warning("[DungeonGeneratorView] Dungeon generation failed: %s" % str(_last_dungeon.get("reason", "unknown")))
		return _last_dungeon

	_render_tiles(_last_dungeon)
	_fit_camera_to_dungeon(_last_dungeon)
	queue_redraw()
	var stats: Dictionary = _last_dungeon.get("stats", {}) as Dictionary
	print("[DungeonGeneratorView] Generated %dx%d dungeon (%d rooms, %d edges, %d loops, %d platforms, %.2f ms, seed=%d)" % [
		int(_last_dungeon.get("width", 0)),
		int(_last_dungeon.get("height", 0)),
		int(stats.get("room_count", 0)),
		int(stats.get("edge_count", 0)),
		int(stats.get("loop_edge_count", 0)),
		int(stats.get("platform_count", 0)),
		float(stats.get("total_ms", 0.0)),
		int(_last_dungeon.get("seed", 0)),
	])
	return _last_dungeon

func _fit_camera_to_dungeon(data: Dictionary) -> void:
	var cam := get_node_or_null("Camera2D") as Camera2D
	if cam == null:
		return
	var w_px: float = maxf(1.0, float(data.get("width", 1)) * TILE_SIZE)
	var h_px: float = maxf(1.0, float(data.get("height", 1)) * TILE_SIZE)
	var vp: Vector2 = get_viewport_rect().size
	if vp.x <= 1.0 or vp.y <= 1.0:
		vp = Vector2(1280.0, 720.0)
	var z: float = minf((vp.x * 0.92) / w_px, (vp.y * 0.92) / h_px)
	cam.position = Vector2(w_px * 0.5, h_px * 0.5)
	cam.zoom = Vector2(z, z)
	cam.make_current()

func _render_tiles(data: Dictionary) -> void:
	if tile_layer == null:
		return
	tile_layer.clear()

	var tiles: Array = data.get("tiles", []) as Array
	var h: int = tiles.size()
	for y in range(h):
		var row: Array = tiles[y] as Array
		var w: int = row.size()
		for x in range(w):
			var t: int = int(row[x])
			if t == 1:
				var above_solid: bool = (y > 0 and int((tiles[y - 1] as Array)[x]) == 1)
				var col_idx: int = 1 if above_solid else 0
				if above_solid and ((x + y) % 3 == 0):
					col_idx = 2
				tile_layer.set_cell(Vector2i(x, y), 0, Vector2i(col_idx, 0))
			elif t == 2:
				var has_left: bool = (x > 0 and int(row[x - 1]) == 2)
				var has_right: bool = (x < w - 1 and int(row[x + 1]) == 2)
				var col_idx: int = 5
				if not has_left and not has_right:
					col_idx = 3
				elif not has_left:
					col_idx = 4
				elif not has_right:
					col_idx = 6
				tile_layer.set_cell(Vector2i(x, y), 0, Vector2i(col_idx, 0))

func get_last_dungeon() -> Dictionary:
	return _last_dungeon

func _draw() -> void:
	if not show_debug_overlay or _last_dungeon.is_empty():
		return

	var min_x: float = float(_last_dungeon.get("min_x", 0))
	var min_y: float = float(_last_dungeon.get("min_y", 0))
	var edges: Array = _last_dungeon.get("edges", []) as Array
	var rooms: Array = _last_dungeon.get("rooms", []) as Array

	var centers := {}
	for r_raw in rooms:
		var r: Dictionary = r_raw as Dictionary
		var id: int = int(r.get("id", 0))
		var rx: float = (float(r.get("x", 0.0)) - min_x) * TILE_SIZE
		var ry: float = (float(r.get("y", 0.0)) - min_y) * TILE_SIZE
		var rw: float = float(r.get("width", 0)) * TILE_SIZE
		var rh: float = float(r.get("height", 0)) * TILE_SIZE
		var cx: float = (float(r.get("center_x", 0.0)) - min_x) * TILE_SIZE
		var cy: float = (float(r.get("center_y", 0.0)) - min_y) * TILE_SIZE
		centers[id] = Vector2(cx, cy)

		var role: String = str(r.get("role", "Combat"))
		var tint := Color(0.2, 0.55, 0.95, 0.14)
		if role == "Start":
			tint = Color(0.2, 0.95, 0.45, 0.22)
		elif role == "Exit":
			tint = Color(0.95, 0.28, 0.28, 0.22)
		elif role == "Treasure":
			tint = Color(1.0, 0.84, 0.22, 0.20)
		draw_rect(Rect2(rx, ry, rw, rh), tint, true)

	for e_raw in edges:
		var e: Dictionary = e_raw as Dictionary
		var u: int = int(e.get("u", -1))
		var v: int = int(e.get("v", -1))
		var is_loop: bool = bool(e.get("is_loop", false))
		if centers.has(u) and centers.has(v):
			var link_col := Color(0.25, 0.95, 1.0, 0.72) if is_loop else Color(0.45, 0.56, 1.0, 0.65)
			draw_line(centers[u] as Vector2, centers[v] as Vector2, link_col, 4.0)
		if bool(e.get("has_shared_edge", false)):
			var s1 := Vector2((float(e.get("shared_x1", 0.0)) - min_x) * TILE_SIZE,
							  (float(e.get("shared_y1", 0.0)) - min_y) * TILE_SIZE)
			var s2 := Vector2((float(e.get("shared_x2", 0.0)) - min_x) * TILE_SIZE,
							  (float(e.get("shared_y2", 0.0)) - min_y) * TILE_SIZE)
			draw_line(s1, s2, Color(1.0, 0.83, 0.23, 0.95), 7.0)

	var sx: float = (float(_last_dungeon.get("spawn_x", 0)) + 0.5) * TILE_SIZE
	var sy: float = (float(_last_dungeon.get("spawn_y", 0)) + 0.5) * TILE_SIZE
	var ex: float = (float(_last_dungeon.get("exit_x", 0)) + 0.5) * TILE_SIZE
	var ey: float = (float(_last_dungeon.get("exit_y", 0)) + 0.5) * TILE_SIZE
	draw_circle(Vector2(sx, sy), 20.0, Color(0.25, 1.0, 0.45, 0.95))
	draw_circle(Vector2(ex, ey), 20.0, Color(1.0, 0.35, 0.35, 0.95))

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		var kev := event as InputEventKey
		if kev.keycode == KEY_G:
			generate_and_render(0)
		elif kev.keycode == KEY_F:
			if not _last_dungeon.is_empty():
				_fit_camera_to_dungeon(_last_dungeon)
	elif event is InputEventMouseButton and event.pressed:
		var cam := get_node_or_null("Camera2D") as Camera2D
		if cam:
			if event.button_index == MOUSE_BUTTON_WHEEL_UP:
				cam.zoom *= 1.15
			elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
				cam.zoom *= 0.87
