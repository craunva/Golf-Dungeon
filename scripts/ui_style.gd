class_name UIStyle
extends RefCounted
## Shared look for menus and cards, on desktop and on VR panels: carved oak
## (Casey's pick, 2026-12-24, over a brighter mini-golf green one). Panels are
## boards in a knotwork frame with iron corners (`frame`), buttons are planed
## boards (`button`), scores are on vellum (`paper`, HoleCard, RunScoreboard),
## titles in the game's own carved lettering (tools/make_font.py) with a
## bronze serpent (`heading`). UIBox draws the boxes.
##
## Text on panels and boards is TEXT, GOLD or MUTED; on paper INK, INK_MUTED
## or RED.

const BG := Color("#17100b")
const GOLD := Color("#d8b26c")
const MUTED := Color("#ab9b82")
const TEXT := Color("#ebe1ce")
const INK := Color("#1f130a")
const INK_MUTED := Color("#6d573b")
const RED := Color("#8e2b1d")
## Table headers on a scorecard, and its good news.
const HEADER := Color("#3f2b1c")
const UNDER_PAR := Color("#40603a")
## The dark ground of pickers, with the pointer on it, and their edge.
const WELL := Color("#100b08")
const WELL_LIT := Color("#2b1e14")
const EDGE := Color("#6b5233")
## Key caps (KeyList).
const CAP := Color("#120c08")
const CAP_EDGE := Color("#9c7b47")
const CAP_TEXT := Color("#e3cfa4")

const FONT_PATH := "res://assets/ui/golfhalla_cut.ttf"
const OAK_PATH := "res://assets/ui/oak.png"

static var _font: Font
static var _theme: Theme
static var _oak: Texture2D


static func oak_sheet() -> Texture2D:
	if _oak == null:
		_oak = load(OAK_PATH)
	return _oak


## The carved lettering. Signs it has no letter for come from Godot's font.
static func title_font() -> Font:
	if _font == null:
		var f: FontFile = (load(FONT_PATH) as FontFile).duplicate()
		f.fallbacks = [ThemeDB.fallback_font]
		_font = f
	return _font


## Everything inside a frame takes its fields, sliders, lists and scroll bars
## from this.
static func theme() -> Theme:
	if _theme:
		return _theme
	var t := Theme.new()
	var field := UIBox.make(UIBox.Kind.GROOVE, Vector2(10, 5))
	var lit := UIBox.make(UIBox.Kind.GROOVE, Vector2(10, 5), "", "normal", true)
	t.set_stylebox("normal", "LineEdit", field)
	t.set_stylebox("read_only", "LineEdit", field)
	t.set_stylebox("focus", "LineEdit", lit)
	t.set_color("font_color", "LineEdit", TEXT)
	t.set_color("font_uneditable_color", "LineEdit", MUTED)
	t.set_color("font_placeholder_color", "LineEdit", Color(MUTED, 0.6))
	t.set_color("caret_color", "LineEdit", GOLD)
	for state in ["normal", "hover", "pressed", "focus"]:
		t.set_stylebox(state, "OptionButton", _plank("pick", state))
	for state in ["font_color", "font_hover_color", "font_focus_color", "font_hover_pressed_color"]:
		t.set_color(state, "OptionButton", TEXT)
	t.set_color("font_pressed_color", "OptionButton", INK)
	var menu := StyleBoxFlat.new()
	menu.bg_color = BG
	menu.border_color = EDGE
	menu.set_border_width_all(4)
	menu.set_content_margin_all(8)
	t.set_stylebox("panel", "PopupMenu", menu)
	t.set_stylebox("hover", "PopupMenu", _flat(HEADER))
	t.set_color("font_color", "PopupMenu", TEXT)
	t.set_color("font_hover_color", "PopupMenu", Color.WHITE)
	t.set_stylebox("panel", "TooltipPanel", _paper_flat())
	t.set_color("font_color", "TooltipLabel", INK)
	# A slider is a golf ball in a groove.
	var track := UIBox.make(UIBox.Kind.GROOVE, Vector2(0, 4))
	t.set_stylebox("slider", "HSlider", track)
	var filled := _flat(GOLD.darkened(0.15))
	filled.content_margin_top = 4
	filled.content_margin_bottom = 4
	t.set_stylebox("grabber_area", "HSlider", filled)
	t.set_stylebox("grabber_area_highlight", "HSlider", filled)
	var ball := _ball()
	for icon in ["grabber", "grabber_highlight", "grabber_disabled"]:
		t.set_icon(icon, "HSlider", ball)
	t.set_stylebox("background", "ProgressBar", UIBox.make(UIBox.Kind.GROOVE, Vector2(4, 4)))
	t.set_stylebox("fill", "ProgressBar", _flat(GOLD))
	for bar in ["VScrollBar", "HScrollBar"]:
		var groove := _flat(Color(0, 0, 0, 0.3))
		groove.set_content_margin_all(4)
		t.set_stylebox("scroll", bar, groove)
		t.set_stylebox("grabber", bar, _flat(EDGE.lightened(0.12)))
		t.set_stylebox("grabber_highlight", bar, _flat(EDGE.lightened(0.35)))
		t.set_stylebox("grabber_pressed", bar, _flat(GOLD))
	_theme = t
	return t


## A panel: oak boards in a carved frame. `alpha` < 1 lets a little of the
## world through.
static func frame(alpha := 0.95) -> PanelContainer:
	var panel := PanelContainer.new()
	var box := UIBox.make(UIBox.Kind.PANEL, Vector2(26, 28), "frame")
	box.alpha = clampf(alpha + 0.04, 0.0, 1.0)
	panel.add_theme_stylebox_override("panel", box)
	panel.theme = theme()
	return panel


## A sheet of vellum, the scorecard: use INK, INK_MUTED and RED on it.
static func paper(margin := Vector2(16, 12), alpha := 1.0) -> PanelContainer:
	var panel := PanelContainer.new()
	var box := UIBox.make(UIBox.Kind.PAPER, margin, "paper")
	box.alpha = alpha
	panel.add_theme_stylebox_override("panel", box)
	panel.theme = theme()
	return panel


static func label(text: String, size: int, color := TEXT, wrap := false) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	if wrap:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l


## A label in the carved lettering: titles, section names, big numbers.
static func title(text: String, size: int, color := GOLD) -> Label:
	var l := label(text, size, color)
	l.add_theme_font_override("font", title_font())
	return l


## A menu's title, with a cast knotwork serpent running to the edge.
static func heading(text: String, size := 30) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var l := title(text, size)
	l.name = "Title"
	row.add_theme_constant_override("separation", 16)
	l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.85))
	l.add_theme_constant_override("shadow_offset_x", 1)
	l.add_theme_constant_override("shadow_offset_y", 2)
	row.add_child(l)
	row.add_child(UIKnot.new())
	return row


## A planed board. `primary` ones (start, play) are stained red.
static func button(text: String, size := 20, height := 44, primary := false) -> Button:
	var b := Button.new()
	b.text = text
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.add_theme_font_size_override("font_size", size)
	b.custom_minimum_size = Vector2(0, height)
	# Clear hover and focus, so the VR pointer's target is obvious.
	for state in ["normal", "hover", "pressed", "disabled", "focus"]:
		b.add_theme_stylebox_override(state, _plank(text, state, primary))
	b.add_theme_stylebox_override("hover_pressed", _plank(text, "pressed", primary))
	b.add_theme_color_override("font_color", TEXT)
	b.add_theme_color_override("font_hover_color", Color.WHITE)
	b.add_theme_color_override("font_focus_color", Color.WHITE)
	b.add_theme_color_override("font_pressed_color", INK)
	b.add_theme_color_override("font_hover_pressed_color", INK)
	b.add_theme_color_override("font_disabled_color", Color(MUTED, 0.55))
	return b


static func _plank(seed_with: String, state: String, primary := false) -> StyleBox:
	if state == "focus":
		var ring := StyleBoxFlat.new()
		ring.draw_center = false
		ring.border_color = GOLD
		ring.set_border_width_all(2)
		ring.set_corner_radius_all(3)
		return ring
	var look := state
	if primary and state in ["normal", "hover"]:
		look = "red" if state == "normal" else "red_hover"
	return UIBox.make(UIBox.Kind.PLANK, Vector2(10, 3), seed_with, look, state == "hover")


## A box of the scorecard's table: inked lines round it.
static func cell(bg: Color, margin := Vector2(6, 2)) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = Color("#5c4c33")
	sb.border_width_left = 1
	sb.border_width_top = 1
	sb.border_width_right = 1
	sb.border_width_bottom = 1
	sb.expand_margin_right = 1   # neighbours share a line
	sb.expand_margin_bottom = 1
	sb.content_margin_left = margin.x
	sb.content_margin_right = margin.x
	sb.content_margin_top = margin.y
	sb.content_margin_bottom = margin.y
	return sb


static func _flat(bg: Color) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.set_corner_radius_all(2)
	return sb


static func _paper_flat() -> StyleBoxFlat:
	var sb := _flat(UIBox.PAPER)
	sb.border_color = Color("#8d7a55")
	sb.set_border_width_all(1)
	sb.set_content_margin_all(7)
	return sb


## The slider's golf ball: dimpled, lit from the top left.
static func _ball() -> ImageTexture:
	const N := 20
	const SUB := 4
	var im := Image.create(N * SUB, N * SUB, false, Image.FORMAT_RGBA8)
	var c := N * SUB / 2.0
	for y in N * SUB:
		for x in N * SUB:
			var p := Vector2(x + 0.5 - c, y + 0.5 - c) / (c - 2.0)
			var d := p.length()
			if d > 1.0:
				continue
			var shade := 1.0 - 0.32 * clampf((p.x + p.y) * 0.5 + 0.35, 0.0, 1.0)
			var row := roundf(p.y * 3.2)
			var cell := Vector2(p.x * 3.2 - (0.5 if int(row) % 2 else 0.0), p.y * 3.2)
			if cell.distance_to(Vector2(roundf(cell.x), row)) < 0.27:
				shade -= 0.17
			im.set_pixel(x, y, UIBox.INK if d > (0.95) else Color(shade, shade * 0.98, shade * 0.92))
	im.resize(N, N, Image.INTERPOLATE_LANCZOS)
	return ImageTexture.create_from_image(im)
