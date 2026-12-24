class_name UIFlag
extends Control
## The little golf flag beside a menu's title: a pole in a cup and a red
## pennant, drawn.

func _init(height := 34.0) -> void:
	custom_minimum_size = Vector2(height * 0.72, height)
	size_flags_vertical = Control.SIZE_SHRINK_CENTER
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _draw() -> void:
	var h := size.y
	var x := h * 0.16
	draw_set_transform(Vector2(x + h * 0.02, h * 0.94), 0.0, Vector2(1.0, 0.36))
	draw_circle(Vector2.ZERO, h * 0.17, UIBox.INK, true, -1.0, true)
	draw_set_transform(Vector2.ZERO)
	draw_line(Vector2(x, h * 0.03), Vector2(x + h * 0.02, h * 0.94), UIBox.INK, h * 0.12, true)
	draw_line(Vector2(x, h * 0.05), Vector2(x + h * 0.02, h * 0.93), Color("#f1e6cd"), h * 0.06, true)
	var pennant := PackedVector2Array([Vector2(x + h * 0.03, h * 0.07), Vector2(h * 0.45, h * 0.13), Vector2(h * 0.7, h * 0.27), Vector2(h * 0.42, h * 0.38), Vector2(x + h * 0.04, h * 0.46)])
	draw_colored_polygon(pennant, UIStyle.RED)
	draw_colored_polygon(PackedVector2Array([pennant[4], pennant[3], pennant[2], Vector2(h * 0.42, h * 0.27), Vector2(x + h * 0.035, h * 0.33)]), UIStyle.RED.darkened(0.22))
	pennant.append(pennant[0])
	draw_polyline(pennant, UIBox.INK, 1.4, true)
