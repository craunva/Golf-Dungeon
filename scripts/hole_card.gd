class_name HoleCard
extends PanelContainer
## The hole at a glance (Casey, 2026-12-20: no text over the flag): hole
## number, par and strokes as a small scorecard row, the hearts, what clears
## the hole, and a few status lines (whose turn, the timer, the result).
## Desktop shows it top left; VR shows it on the off-hand wrist (WristCard).
## It is drawn as a scorecard on paper or vellum (2026-12-24, UIStyle).
## main.gd `hud_info()` fills it.

## Colours of the clear line by kind, on paper.
const CLEAR_COLORS := {
	"sealed": Color("#5b3488"),   # the purple rune seal
	"open": Color("#1f7a45"),
	"either": Color("#a4550f"),
	"hole_out": Color("#6a5a3f"),
	"boss": Color("#9c2f22"),
}

var _stats: HBoxContainer
var _hearts: Label
var _clear: Label
var _lines: Label
var _info := {}


func _init() -> void:
	name = "HoleCard"
	var box := UIBox.make(UIBox.Kind.PAPER, Vector2(14, 10), "card")
	box.content_margin_bottom = 14
	add_theme_stylebox_override("panel", box)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	# Wide enough that the clear line wraps to two lines at most.
	custom_minimum_size = Vector2(300, 0)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 3)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(col)
	_stats = HBoxContainer.new()
	_stats.add_theme_constant_override("separation", 0)
	col.add_child(_stats)
	_hearts = _label(27, UIStyle.RED)
	col.add_child(_hearts)
	_clear = _label(17, CLEAR_COLORS.either, true)
	col.add_child(_clear)
	_lines = _label(16, UIStyle.INK, true)
	col.add_child(_lines)


func _label(size: int, color: Color, wrap := false) -> Label:
	var l := UIStyle.label("", size, color, wrap)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


## info: {hole: "3" or "", hole_sub: "of 9" or "", par: int (-1 none),
## strokes: int, hearts: String, clear: String, clear_kind: String,
## lines: Array of String}. Missing keys are left out of the card.
func show_info(info: Dictionary) -> void:
	if info == _info:
		return
	_info = info.duplicate(true)
	for c in _stats.get_children():
		_stats.remove_child(c)
		c.queue_free()
	if String(info.get("hole", "")) != "":
		_stat("HOLE", String(info.hole), String(info.get("hole_sub", "")))
	if int(info.get("par", -1)) >= 0:
		_stat("PAR", str(info.par))
	_stat("STROKES", str(int(info.get("strokes", 0))))
	_hearts.text = String(info.get("hearts", ""))
	_hearts.visible = not _hearts.text.is_empty()
	_clear.text = String(info.get("clear", ""))
	_clear.visible = not _clear.text.is_empty()
	_clear.add_theme_color_override("font_color", CLEAR_COLORS.get(String(info.get("clear_kind", "")), UIStyle.INK))
	var lines: Array = info.get("lines", [])
	_lines.text = "\n".join(PackedStringArray(lines))
	_lines.visible = not _lines.text.is_empty()
	# A wrapped label is as tall as its text is at the width it has now, and
	# one that was hidden has none yet: the first "Enemy phase!" wrapped at
	# every letter and the card ran down most of the screen until the line
	# went (found 2026-12-28). So give them the card's width first.
	var panel := get_theme_stylebox("panel")
	var inner := maxf(size.x, custom_minimum_size.x) - (panel.get_minimum_size().x if panel else 0.0)
	for l: Label in [_clear, _lines]:
		l.size.x = inner
	# Shrink to the new text (wrapped labels settle a frame later).
	reset_size()
	reset_size.call_deferred()


## One column of the scorecard: the green strip with its name, the number
## under it.
func _stat(title: String, value: String, sub := "") -> void:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 0)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var strip := UIStyle.title(title, 14, UIStyle.TEXT)
	strip.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	strip.add_theme_stylebox_override("normal", UIStyle.cell(UIStyle.HEADER, Vector2(8, 1)))
	strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(strip)
	var under := PanelContainer.new()
	under.add_theme_stylebox_override("panel", UIStyle.cell(Color(1, 1, 1, 0.25), Vector2(8, 0)))
	under.size_flags_vertical = Control.SIZE_EXPAND_FILL
	under.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 5)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var big := UIStyle.title(value, 36, UIStyle.INK)
	big.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(big)
	if sub != "":
		var small := _label(14, UIStyle.INK_MUTED)
		small.text = sub
		small.size_flags_vertical = Control.SIZE_SHRINK_END
		row.add_child(small)
	under.add_child(row)
	box.add_child(under)
	_stats.add_child(box)


## Everything on the card as one string (tests, and the capture checks).
func plain_text() -> String:
	var parts: Array[String] = []
	if String(_info.get("hole", "")) != "":
		parts.append(("Hole %s %s" % [_info.hole, _info.get("hole_sub", "")]).strip_edges())
	if int(_info.get("par", -1)) >= 0:
		parts.append("Par %d" % _info.par)
	parts.append("Strokes %d" % int(_info.get("strokes", 0)))
	var text := "  ".join(parts)
	for key in ["hearts", "clear"]:
		if String(_info.get(key, "")) != "":
			text += "\n" + String(_info[key])
	for l in _info.get("lines", []):
		text += "\n" + String(l)
	return text
