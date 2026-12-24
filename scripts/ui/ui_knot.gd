class_name UIKnot
extends Control
## The cast bronze plait beside a menu's title in the oak look, running to the
## panel's edge and ending in a serpent's head (oak.png).

const H := 22.0
const TURN := 30.0   # units in one turn of the plait
const LONG := 300.0  # the whole strip in the picture; its first 240 repeat


func _init() -> void:
	custom_minimum_size = Vector2(40, H)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_SHRINK_CENTER
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _draw() -> void:
	UIBox._begin()
	var x := size.x
	var from := LONG
	while x > 0.0:
		var w := minf(from, x)
		if x > 26.0:
			w = minf(w, x - 26.0)   # the last bit apart: it rises out of the wood
		var c := Color(1, 1, 1, 0) if x <= 26.0 else Color.WHITE
		UIBox._piece(Rect2(x - w, (size.y - H) * 0.5, w, H), Rect2(1024.0 + (from - w) * 2.0, 480, w * 2.0, H * 2.0), c, Color.WHITE)
		x -= w
		from -= w
		if from <= 0.5:
			from = TURN * 8.0
	UIBox._flush(get_canvas_item(), UIStyle.oak_sheet())
