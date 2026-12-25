extends RefCounted
class_name UIThemeHelper
# ============================================================
# UIThemeHelper.gd — Medieval Fantasy UI Pack Helper
# ============================================================
# Shared styling & icon extraction backed by:
#   Assets/ui/medieval/icons1.png (8x8 grid of medieval icons)
#   Assets/ui/medieval/mainmenuicons.png
# Ensures consistent antique-gold / dark-slate medieval framing
# across Main Menu, Normal Mode HUD, Dungeon Mode HUD, Pause,
# and Settings panels.
# ============================================================

const ICONS1_PATH := "res://Assets/ui/medieval/icons1.png"

static var _icons1_tex: Texture2D = null

static func get_icon_from_sheet(col: int, row: int) -> AtlasTexture:
	if _icons1_tex == null:
		if ResourceLoader.exists(ICONS1_PATH):
			_icons1_tex = load(ICONS1_PATH) as Texture2D
		else:
			var im := Image.load_from_file(ProjectSettings.globalize_path(ICONS1_PATH))
			if im:
				_icons1_tex = ImageTexture.create_from_image(im)
	if _icons1_tex == null:
		return null
	var cw := _icons1_tex.get_width() / 8.0
	var ch := _icons1_tex.get_height() / 8.0
	var atlas := AtlasTexture.new()
	atlas.atlas = _icons1_tex
	atlas.region = Rect2(col * cw, row * ch, cw, ch)
	return atlas

# Convenient named icons from icons1.png (8x8)
static func icon_settings() -> AtlasTexture: return get_icon_from_sheet(2, 0)
static func icon_play() -> AtlasTexture:     return get_icon_from_sheet(0, 0)
static func icon_close() -> AtlasTexture:    return get_icon_from_sheet(1, 0)
static func icon_pause() -> AtlasTexture:    return get_icon_from_sheet(6, 0)
static func icon_sword() -> AtlasTexture:    return get_icon_from_sheet(0, 2)
static func icon_shield() -> AtlasTexture:   return get_icon_from_sheet(3, 2)
static func icon_map() -> AtlasTexture:      return get_icon_from_sheet(2, 4)
static func icon_compass() -> AtlasTexture:  return get_icon_from_sheet(0, 4)
static func icon_fire() -> AtlasTexture:     return get_icon_from_sheet(0, 7)
static func icon_ice() -> AtlasTexture:      return get_icon_from_sheet(1, 7)
static func icon_nature() -> AtlasTexture:   return get_icon_from_sheet(4, 7)
static func icon_dungeon() -> AtlasTexture:  return get_icon_from_sheet(7, 5)
static func icon_potion_red() -> AtlasTexture: return get_icon_from_sheet(0, 1)

static func make_panel_style(border_color: Color = Color(0.79, 0.61, 0.29, 0.98),
							 bg_color: Color = Color(0.10, 0.07, 0.05, 0.96)) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg_color
	sb.border_width_left = 3
	sb.border_width_top = 3
	sb.border_width_right = 3
	sb.border_width_bottom = 3
	sb.border_color = border_color
	sb.corner_radius_top_left = 4
	sb.corner_radius_top_right = 4
	sb.corner_radius_bottom_left = 4
	sb.corner_radius_bottom_right = 4
	sb.content_margin_left = 10
	sb.content_margin_right = 10
	sb.content_margin_top = 8
	sb.content_margin_bottom = 8
	sb.shadow_color = Color(0.02, 0.01, 0.0, 0.65)
	sb.shadow_size = 6
	return sb

static func make_button_style(pressed: bool = false, hover: bool = false) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	if pressed:
		sb.bg_color = Color(0.30, 0.20, 0.11, 0.99)
		sb.border_color = Color(1.0, 0.86, 0.44, 1.0)
	elif hover:
		sb.bg_color = Color(0.24, 0.16, 0.10, 0.98)
		sb.border_color = Color(0.96, 0.78, 0.34, 1.0)
	else:
		sb.bg_color = Color(0.16, 0.11, 0.08, 0.96)
		sb.border_color = Color(0.72, 0.54, 0.25, 0.96)
	sb.border_width_left = 2
	sb.border_width_top = 2
	sb.border_width_right = 2
	sb.border_width_bottom = 2
	sb.corner_radius_top_left = 3
	sb.corner_radius_top_right = 3
	sb.corner_radius_bottom_left = 3
	sb.corner_radius_bottom_right = 3
	sb.content_margin_left = 8
	sb.content_margin_right = 8
	sb.content_margin_top = 4
	sb.content_margin_bottom = 4
	return sb

static func style_small_button(btn: Button, tooltip_text: String = "") -> void:
	btn.focus_mode = Control.FOCUS_NONE
	btn.add_theme_stylebox_override("normal", make_button_style(false, false))
	btn.add_theme_stylebox_override("hover", make_button_style(false, true))
	btn.add_theme_stylebox_override("pressed", make_button_style(true, false))
	btn.add_theme_color_override("font_color", Color(0.98, 0.90, 0.68))
	btn.add_theme_color_override("font_hover_color", Color(1.0, 0.98, 0.86))
	if not tooltip_text.is_empty():
		btn.tooltip_text = tooltip_text

static func make_icon_rect(tex: Texture2D, sz: Vector2 = Vector2(16, 16)) -> TextureRect:
	var tr := TextureRect.new()
	tr.texture = tex
	tr.custom_minimum_size = sz
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	tr.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	return tr
