class_name UIStyle
extends RefCounted
## Shared look for menus and cards, on desktop and on VR panels (Casey,
## 2026-12-24: lightly viking, medium mini-golf): panels are a mown green
## inside timber rails (`frame`), buttons are painted boards (`button`),
## scores are on a paper scorecard (`paper`, HoleCard, RunScoreboard), titles
## in the game's own carved lettering (assets/ui/golfhalla.ttf, made by
## tools/make_font.py) with a golf flag (`heading`). UIBox draws the boxes.
##
## Text on the green and on boards is TEXT, GOLD or MUTED; on paper INK,
## INK_MUTED or RED.

##
## Two looks until Casey picks one: "oak" (carved oak, knotwork, iron and
## vellum: Casey asked for a heavily viking option that is not cartoony) and
## "green" (the first one, above). Options in the hall switches; a menu takes
## the look when it is built.

const LOOKS := {"oak": "Carved oak", "green": "Golf green"}
const COLORS := {
	"green": {
		"BG": Color("#122219"), "GOLD": Color("#f4c653"), "MUTED": Color("#b4bd9c"), "TEXT": Color("#f3ead3"),
		"INK": Color("#2c2219"), "INK_MUTED": Color("#77684d"), "RED": Color("#c8412f"), "GREEN": Color("#2f6b45"),
		"UNDER_PAR": Color("#2f6b45"), "WELL": Color("#0f2219"), "WELL_LIT": Color("#1f4433"), "EDGE": Color("#7a5034"),
		"CAP": Color("#efe4c8"), "CAP_EDGE": Color("#a08a60"), "CAP_TEXT": Color("#2c2219"),
	},
	"oak": {
		"BG": Color("#17100b"), "GOLD": Color("#d8b26c"), "MUTED": Color("#ab9b82"), "TEXT": Color("#ebe1ce"),
		"INK": Color("#1f130a"), "INK_MUTED": Color("#6d573b"), "RED": Color("#8e2b1d"), "GREEN": Color("#3f2b1c"),
		"UNDER_PAR": Color("#40603a"), "WELL": Color("#100b08"), "WELL_LIT": Color("#2b1e14"), "EDGE": Color("#6b5233"),
		"CAP": Color("#120c08"), "CAP_EDGE": Color("#9c7b47"), "CAP_TEXT": Color("#e3cfa4"),
	},
}

static var settings_path := "user://settings.cfg"
static var look := _saved_look():
	set(v):
		look = v if LOOKS.has(v) else "oak"
		_take_colors()
static var BG: Color
static var GOLD: Color
static var MUTED: Color
static var TEXT: Color
static var INK: Color
static var INK_MUTED: Color
static var RED: Color
## Table headers on a scorecard, and its good news.
static var GREEN: Color
static var UNDER_PAR: Color
## The dark ground of pickers, with the pointer on it, and their edge.
static var WELL: Color
static var WELL_LIT: Color
static var EDGE: Color
## Key caps (KeyList).
static var CAP: Color
static var CAP_EDGE: Color
static var CAP_TEXT: Color

const FONT_PATHS := {"green": "res://assets/ui/golfhalla.ttf", "oak": "res://assets/ui/golfhalla_cut.ttf"}
const OAK_PATH := "res://assets/ui/oak.png"

static var _fonts := {}
static var _theme: Theme
static var _oak: Texture2D


static func _static_init() -> void:
	_take_colors()


static func _saved_look() -> String:
	var cfg := ConfigFile.new()
	var v := String(cfg.get_value("ui", "look", "oak")) if cfg.load(settings_path) == OK else "oak"
	return v if LOOKS.has(v) else "oak"


static func _take_colors() -> void:
	var c: Dictionary = COLORS[look]
	BG = c.BG
	GOLD = c.GOLD
	MUTED = c.MUTED
	TEXT = c.TEXT
	INK = c.INK
	INK_MUTED = c.INK_MUTED
	RED = c.RED
	GREEN = c.GREEN
	UNDER_PAR = c.UNDER_PAR
	WELL = c.WELL
	WELL_LIT = c.WELL_LIT
	EDGE = c.EDGE
	CAP = c.CAP
	CAP_EDGE = c.CAP_EDGE
	CAP_TEXT = c.CAP_TEXT
	_theme = null


static func next_look() -> void:
	look = "green" if look == "oak" else "oak"
	var cfg := ConfigFile.new()
	cfg.load(settings_path)   # keep any other saved settings
	cfg.set_value("ui", "look", look)
	cfg.save(settings_path)


static func oak_sheet() -> Texture2D:
	if _oak == null:
		_oak = load(OAK_PATH)
	return _oak


## The carved lettering. Signs it has no letter for come from Godot's font.
static func title_font() -> Font:
	if not _fonts.has(look):
		var f: FontFile = (load(FONT_PATHS[look]) as FontFile).duplicate()
		f.fallbacks = [ThemeDB.fallback_font]
		_fonts[look] = f
	return _fonts[look]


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
	t.set_stylebox("hover", "PopupMenu", _flat(GREEN))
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


## A panel: a mown green in timber rails. `alpha` < 1 lets a little of the
## world through.
static func frame(alpha := 0.95) -> PanelContainer:
	var panel := PanelContainer.new()
	var box := UIBox.make(UIBox.Kind.FELT, Vector2(26, 28) if look == "oak" else Vector2(22, 22), "frame")
	box.alpha = clampf(alpha + 0.04, 0.0, 1.0)
	panel.add_theme_stylebox_override("panel", box)
	panel.theme = theme()
	return panel


## A sheet of scorecard paper: use INK, INK_MUTED and RED on it.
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


## A menu's title: in oak with a cast knotwork serpent running to the edge, in
## green behind a golf flag.
static func heading(text: String, size := 30) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var l := title(text, size)
	l.name = "Title"
	if look == "oak":
		row.add_theme_constant_override("separation", 16)
		l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.85))
		l.add_theme_constant_override("shadow_offset_x", 1)
		l.add_theme_constant_override("shadow_offset_y", 2)
		row.add_child(l)
		row.add_child(UIKnot.new())
	else:
		row.add_theme_constant_override("separation", 6)
		row.add_child(UIFlag.new(size * 1.15))
		l.add_theme_color_override("font_outline_color", UIBox.INK)
		l.add_theme_constant_override("outline_size", 5)
		row.add_child(l)
	return row


## A painted board. `primary` ones (start, play) are flag red.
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
			im.set_pixel(x, y, UIBox.INK if d > (0.95 if look == "oak" else 0.87) else Color(shade, shade * 0.98, shade * 0.92))
	im.resize(N, N, Image.INTERPOLATE_LANCZOS)
	return ImageTexture.create_from_image(im)
