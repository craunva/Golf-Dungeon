class_name MenuBackdrop
extends Control
## Behind a menu that has no 3D scene (the lobby on the desktop): Golfhalla on
## its hill at dusk with the last green in front, in flat cut-out shapes; in
## the oak look the hall's own board wall by firelight.

func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		queue_redraw()


func _hill(base: float, rise: float, waves: float, shift: float, c: Color) -> void:
	var pts := PackedVector2Array()
	for i in 41:
		var t := i / 40.0
		pts.append(Vector2(t * size.x, size.y * (base - rise * (0.5 + 0.5 * sin(t * waves + shift)) - rise * 0.25 * sin(t * waves * 2.7 + shift * 2.0))))
	draw_polyline(pts, c.lightened(0.12), 3.0, true)
	pts.append(size)
	pts.append(Vector2(0, size.y))
	draw_colored_polygon(pts, c)


func _shape(at: Vector2, u: float, pts: Array, c: Color) -> void:
	var out := PackedVector2Array()
	for i in range(0, pts.size(), 2):
		out.append(at + Vector2(pts[i], -pts[i + 1]) * u)
	draw_colored_polygon(out, c)


func _draw() -> void:
	if UIStyle.look == "oak":
		_draw_wall()
		return
	var sky := PackedVector2Array([Vector2.ZERO, Vector2(size.x, 0), size, Vector2(0, size.y)])
	draw_polygon(sky, PackedColorArray([Color("#1c2340"), Color("#262a4c"), Color("#d98a5b"), Color("#b8645a")]))
	draw_circle(Vector2(size.x * 0.86, size.y * 0.5), size.y * 0.075, Color("#f7d9a0"), true, -1.0, true)
	_hill(0.66, 0.14, 7.0, 1.0, Color("#5b4a63"))
	_hill(0.76, 0.12, 5.0, 3.9, Color("#3c3f55"))
	# The hall: long roof, crossed gables, a lit door.
	var u := size.y * 0.012
	var at := Vector2(size.x * 0.13, size.y * 0.72)
	_shape(at, u, [-13, -3, -13, 4, 13, 4, 13, -3], Color("#2b2230"))
	_shape(at, u, [-15.5, 3, -12, 13, -10, 11.6, 10, 11.6, 12, 13, 15.5, 3], Color("#1f1926"))
	for x in [-11.2, 11.2]:
		draw_line(at + Vector2(x - 2.2, -10.5) * u, at + Vector2(x + 1.4, -15.5) * u, Color("#1f1926"), u * 0.8, true)
		draw_line(at + Vector2(x + 2.2, -10.5) * u, at + Vector2(x - 1.4, -15.5) * u, Color("#1f1926"), u * 0.8, true)
	_shape(at, u, [-1.8, -3, -1.8, 2, 0, 3.4, 1.8, 2, 1.8, -3], Color("#f4b04f"))
	for x in [-8.0, -5.0, 5.0, 8.0]:
		_shape(at, u, [x - 0.6, 0, x - 0.6, 1.6, x + 0.6, 1.6, x + 0.6, 0], Color("#e08f3f"))
	_hill(0.92, 0.13, 4.2, 5.4, Color("#2f6b45"))
	# The last green: a cup, its flag and a ball that nearly made it.
	var cup := Vector2(size.x * 0.88, size.y * 0.89)
	draw_set_transform(cup, 0.0, Vector2(1.0, 0.34))
	draw_circle(Vector2.ZERO, u * 11.0, Color("#3f8656"), true, -1.0, true)
	draw_circle(Vector2.ZERO, u * 2.0, Color("#14100e"), true, -1.0, true)
	draw_set_transform(Vector2.ZERO)
	draw_line(cup, cup + Vector2(0, -26) * u, Color("#efe4c8"), u * 0.6, true)
	_shape(cup, u, [0.3, 25.5, 5, 24.8, 10.5, 22.2, 5, 20.2, 0.3, 18.8], UIStyle.RED)
	draw_circle(cup + Vector2(-5.5, 0.6) * u, u * 1.1, Color("#f7f2e4"), true, -1.0, true)


func _draw_wall() -> void:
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
