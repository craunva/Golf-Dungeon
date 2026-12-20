class_name HoleCard
extends PanelContainer
## The hole at a glance (Casey, 2026-12-20: no text over the flag): hole
## number, par and strokes as a small scorecard row, the hearts, what clears
## the hole, and a few status lines (whose turn, the timer, the result).
## Desktop shows it top left; VR shows it on the off-hand wrist (WristCard).
## main.gd `hud_info()` fills it.

## Colours of the clear line by kind.
const CLEAR_COLORS := {
	"sealed": Color("#B58CFF"),   # the purple rune seal
	"open": Color("#8FE3A0"),
	"either": Color("#F0B45A"),
	"hole_out": Color("#B9B2A6"),
	"boss": UIStyle.GOLD,
}
const HEART_COLOR := Color(1.0, 0.45, 0.42)

var _stats: HBoxContainer
var _hearts: Label
var _clear: Label
var _lines: Label
var _info := {}


func _init() -> void:
	name = "HoleCard"
	var style := StyleBoxFlat.new()
	style.bg_color = Color(UIStyle.BG, 0.72)
	style.border_color = Color(UIStyle.GOLD, 0.7)
	style.set_border_width_all(1)
	style.set_corner_radius_all(10)
	style.content_margin_left = 16
	style.content_margin_right = 16
	style.content_margin_top = 8
	style.content_margin_bottom = 10
	add_theme_stylebox_override("panel", style)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	# Wide enough that the clear line wraps to two lines at most.
	custom_minimum_size = Vector2(330, 0)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 4)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(col)
	_stats = HBoxContainer.new()
	_stats.add_theme_constant_override("separation", 22)
	col.add_child(_stats)
	_hearts = _label(24, HEART_COLOR)
	col.add_child(_hearts)
	_clear = _label(17, CLEAR_COLORS.either, true)
	col.add_child(_clear)
	_lines = _label(17, UIStyle.TEXT, true)
	col.add_child(_lines)


func _label(size: int, color: Color, wrap := false) -> Label:
	var l := UIStyle.label("", size, color, wrap)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	l.add_theme_constant_override("outline_size", 4)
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
	_clear.add_theme_color_override("font_color", CLEAR_COLORS.get(String(info.get("clear_kind", "")), UIStyle.TEXT))
	var lines: Array = info.get("lines", [])
	_lines.text = "\n".join(PackedStringArray(lines))
	_lines.visible = not _lines.text.is_empty()
	# Shrink to the new text (wrapped labels settle a frame later).
	reset_size()
	reset_size.call_deferred()


func _stat(title: String, value: String, sub := "") -> void:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", -6)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(_label(12, UIStyle.MUTED))
	(box.get_child(0) as Label).text = title
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 5)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var big := _label(34, Color.WHITE)
	big.text = value
	row.add_child(big)
	if sub != "":
		var small := _label(14, UIStyle.MUTED)
		small.text = sub
		small.size_flags_vertical = Control.SIZE_SHRINK_END
		row.add_child(small)
	box.add_child(row)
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
