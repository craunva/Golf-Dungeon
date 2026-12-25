class_name MenuBackdrop
extends Control
## Behind a menu that has no 3D scene (the lobby on the desktop): the hall's
## own board wall by firelight.

func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		queue_redraw()


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color("#0d0906"))
	var y := 0.0
	while y < size.y:
		var x := 0.0
		while x < size.x:
			draw_texture_rect_region(UIStyle.oak_sheet(), Rect2(x, y, 800, 800), Rect2(112, 112, 800, 800), Color(0.62, 0.55, 0.5))
			x += 800.0
		y += 800.0
	# Firelight on the middle, dark at the edges.
	var c := size * Vector2(0.5, 0.62)
	var ring := PackedVector2Array()
	var r := size.length() * 0.62
	for i in 33:
		ring.append(c + Vector2.from_angle(TAU * i / 32.0) * r)
	var dark := Color(0.02, 0.012, 0.008, 0.94)
	for i in 32:
		draw_polygon(PackedVector2Array([c, ring[i], ring[i + 1]]), PackedColorArray([Color(0.5, 0.24, 0.07, 0.2), dark, dark]))
