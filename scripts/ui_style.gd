class_name UIStyle
extends RefCounted
## Shared look for menus, on desktop and on VR panels: the cozy crypt palette
## (indigo panel, gold border and title, warm grey text).

const BG := Color("#1E1B2E")
const GOLD := Color("#D4AF37")
const MUTED := Color("#8C8478")
const TEXT := Color(0.85, 0.83, 0.8)


## A rounded panel with the gold border. `alpha` < 1 lets the world show through.
static func frame(alpha := 0.88) -> PanelContainer:
	var panel := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = Color(BG, alpha)
	style.border_color = GOLD
	style.set_border_width_all(2)
	style.set_corner_radius_all(10)
	style.set_content_margin_all(18)
	panel.add_theme_stylebox_override("panel", style)
	return panel


static func label(text: String, size: int, color := TEXT, wrap := false) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	if wrap:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l


static func button(text: String, size := 20, height := 44) -> Button:
	var b := Button.new()
	b.text = text
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.add_theme_font_size_override("font_size", size)
	b.custom_minimum_size = Vector2(0, height)
	# Clear hover and focus, so the VR pointer's target is obvious.
	b.add_theme_stylebox_override("normal", _box(Color(1, 1, 1, 0.06), Color(0, 0, 0, 0)))
	b.add_theme_stylebox_override("hover", _box(Color(GOLD, 0.22), GOLD))
	b.add_theme_stylebox_override("focus", _box(Color(0, 0, 0, 0), Color(GOLD, 0.6)))
	b.add_theme_stylebox_override("pressed", _box(Color(GOLD, 0.4), GOLD))
	b.add_theme_stylebox_override("disabled", _box(Color(1, 1, 1, 0.02), Color(0, 0, 0, 0)))
	b.add_theme_color_override("font_hover_color", Color.WHITE)
	b.add_theme_color_override("font_focus_color", Color.WHITE)
	b.add_theme_color_override("font_disabled_color", MUTED.darkened(0.3))
	return b


static func _box(bg: Color, border: Color) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(2 if border.a > 0 else 0)
	sb.set_corner_radius_all(6)
	sb.content_margin_left = 10
	sb.content_margin_right = 10
	sb.content_margin_top = 4
	sb.content_margin_bottom = 4
	return sb
