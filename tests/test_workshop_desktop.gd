extends SceneTree
## The hole workshop on desktop: mouse picking on the real floor, orbit, zoom,
## carrying, keys, the held Raise brush, drawing and reshaping a curved wall,
## copy and stamp, typing a name. Driven with synthetic mouse and key events.
##   godot --headless --fixed-fps 90 --path . -s res://tests/test_workshop_desktop.gd

var failures := 0
const WorkshopBase := preload("res://scripts/editor/workshop_base.gd")
var ws: Node


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	WorkshopBase.AUTOSAVE = "user://test_desktop_ws_autosave.json"
	WorkshopBase.AUTOSAVE_PATH = "user://test_desktop_ws_autosave_path.txt"
	WorkshopBase.force_vr = false
	WorkshopBase.session = _room_edit()
	ws = load("res://workshop.tscn").instantiate()
	root.add_child(ws)
	current_scene = ws
	await _frames(3)
	_check(not ws.is_vr and ws.desk_camera != null, "the workshop opens in desktop mode")
	await _test_palette_click()
	_test_picking()
	await _test_orbit_zoom()
	await _test_carry_and_keys()
	await _test_raise_held()
	await _test_wall()
	await _test_copy_stamp()
	_test_naming()
	ws.queue_free()
	WorkshopBase.session = null
	print("\n%s (%d failure%s)" % ["PASS" if failures == 0 else "FAIL", failures, "" if failures == 1 else "s"])
	quit(1 if failures else 0)


func _check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		failures += 1


func _frames(n: int) -> void:
	for i in n:
		await process_frame


## A 3 x 3 plaza room with the tee south of it and a 0.4 m plateau of small
## floor in its north-west corner.
func _room_edit() -> HoleEdit:
	var h := HoleData.new()
	for x in range(-1, 2):
		for z in range(-1, 2):
			h.add_tile("plaza", x, 0, z, 0)
	h.add_tile("tee", 0, 0, 2)
	var ed := HoleEdit.new(h)
	var block: Array[Vector2i] = []
	for x in range(-12, -6):
		for z in range(-12, -6):
			block.append(Vector2i(x, z))
	ed.paint_squares(block, 0.4)
	ed._undo.clear()
	return ed


## Screen position of a hole-space point.
func _screen(p: Vector3) -> Vector2:
	return ws.desk_camera.unproject_position(ws.content.to_global(p))


func _press(button: int, at: Vector2, down: bool, shift := false) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = button
	e.position = at
	e.pressed = down
	e.shift_pressed = shift
	ws._unhandled_input(e)


func _move(to: Vector2, mask: int, rel := Vector2.ZERO) -> void:
	var e := InputEventMouseMotion.new()
	e.position = to
	e.relative = rel if rel != Vector2.ZERO else to - ws._desk_mouse
	e.button_mask = mask
	ws._unhandled_input(e)


func _key(k: int, ctrl := false, unicode := 0) -> void:
	var e := InputEventKey.new()
	e.keycode = k
	e.pressed = true
	e.ctrl_pressed = ctrl
	e.unicode = unicode
	ws._unhandled_input(e)


## Palette buttons, also ones built later, never take keyboard focus. The
## first desktop version dropped focus as soon as a button got it, which
## cancelled every click on the palette (Casey: "make the menu clickable").
## (A real click cannot be pushed through a headless window: its mouse
## coordinates come out scaled; tools/desk_builder_shots.gd-style windowed
## runs clicked fine.)
func _test_palette_click() -> void:
	ws._show_page("Open")
	await _frames(2)
	var all: Array = ws._ui.find_children("*", "BaseButton", true, false)
	var focusable := all.filter(func(b): return (b as BaseButton).focus_mode != Control.FOCUS_NONE)
	_check(all.size() > 20 and focusable.is_empty(), "palette buttons never take the keyboard (%d of %d could)" % [focusable.size(), all.size()])
	_check(not get_root().gui_focus_changed.get_connections().any(func(c): return c.callable.get_object() == ws),
			"nothing drops focus in the middle of a click")
	var folded: int = ws._open_list.get_child_count()
	(ws._open_list.get_child(folded - 1) as Button).pressed.emit()
	await _frames(3)
	_check(ws._open_list.get_child_count() > folded, "a section of the Open page folds out when pressed")
	ws._show_page("Tiles")
	_check(ws._undo_button.disabled == not ws.edit.can_undo() and ws._save_button.is_visible_in_tree(), "Undo, Save and Play are there on every page")


func _test_picking() -> void:
	for p in [Vector3(1.0, 0.0, 0.5), Vector3(-2.3, 0.4, -2.3)]:
		var got: Variant = ws.desk_point(_screen(p), true)
		_check(got != null and (got as Vector3).distance_to(p) < 0.03,
				"the mouse finds the floor under it at %s (got %s)" % [p, got])
	# The plateau's near edge seen from the camera: a flat plane at height 0
	# would land well behind it.
	var top := Vector3(-1.6, 0.4, -1.6)
	var flat: Variant = ws._ray_plane(ws.content.to_local(ws.desk_camera.project_ray_origin(_screen(top))),
			(ws.content.to_local(ws.desk_camera.project_ray_origin(_screen(top)) + ws.desk_camera.project_ray_normal(_screen(top)))
			- ws.content.to_local(ws.desk_camera.project_ray_origin(_screen(top)))).normalized(), 0.0)
	_check(flat != null and (flat as Vector3).distance_to(top) > 0.2, "(a flat plane would miss raised floor by %.2f m)" % (flat as Vector3).distance_to(top))


func _test_orbit_zoom() -> void:
	var edit: HoleEdit = ws.edit
	var yaw0: float = ws._desk_yaw
	var at := _screen(Vector3(0, 0, 0))
	_press(MOUSE_BUTTON_RIGHT, at, true)
	for i in 5:
		_move(at + Vector2(12 * (i + 1), 4 * (i + 1)), MOUSE_BUTTON_MASK_RIGHT)
	_press(MOUSE_BUTTON_RIGHT, at + Vector2(60, 20), false)
	_check(absf(ws._desk_yaw - yaw0) > 0.2 and ws.carrying().is_empty() and edit._undo.is_empty(),
			"right drag orbits the camera and changes nothing")
	await _frames(1)
	# Wheel zoom keeps the floor under the mouse where it was.
	var p := Vector3(1.5, 0, 1.0)
	var s := _screen(p)
	var scale0: float = ws.table_scale()
	_press(MOUSE_BUTTON_WHEEL_UP, s, true)
	_press(MOUSE_BUTTON_WHEEL_UP, s, true)
	var after: Variant = ws.desk_point(s, true)
	_check(ws.table_scale() > scale0 * 1.15 and after != null and (after as Vector3).distance_to(p) < 0.05,
			"the wheel zooms in about the mouse (1:%d -> 1:%d)" % [roundi(1 / scale0), roundi(1 / ws.table_scale())])
	# Middle drag pans: the point grabbed stays under the mouse.
	var g := _screen(Vector3(0, 0, 0))
	_press(MOUSE_BUTTON_MIDDLE, g, true)
	_move(g + Vector2(40, 25), MOUSE_BUTTON_MASK_MIDDLE)
	_press(MOUSE_BUTTON_MIDDLE, g + Vector2(40, 25), false)
	var moved: Variant = ws.desk_point(g + Vector2(40, 25), true)
	_check(moved != null and (moved as Vector3).distance_to(Vector3.ZERO) < 0.05, "middle drag slides the model with the mouse")
	ws.reset_view()
	_check(absf(ws._desk_yaw) < 1e-6 and absf(ws.table_scale() - scale0) < 1e-6, "Home resets the view")


func _test_carry_and_keys() -> void:
	var edit: HoleEdit = ws.edit
	_key(KEY_1)
	ws.set_brush("plaza")
	# Paint a tile east of the room, then carry it further east.
	var east := Vector3(4.0, 0, 0)
	_press(MOUSE_BUTTON_LEFT, _screen(east), true)
	_press(MOUSE_BUTTON_LEFT, _screen(east), false)
	_check(edit.tile_at(Vector2i(2, 0)) >= 0, "a left click paints a tile on the grid")
	_press(MOUSE_BUTTON_RIGHT, _screen(east), true)
	_press(MOUSE_BUTTON_RIGHT, _screen(east), false)
	_check(ws.carrying().get("kind", "") == "tile", "a right click picks the tile up")
	_key(KEY_Q)
	_press(MOUSE_BUTTON_LEFT, _screen(Vector3(6.0, 0, 0)), true)
	_press(MOUSE_BUTTON_LEFT, _screen(Vector3(6.0, 0, 0)), false)
	_check(ws.carrying().is_empty() and edit.tile_at(Vector2i(3, 0)) >= 0 and edit.tile_at(Vector2i(2, 0)) < 0,
			"a left click puts it down where the mouse is")
	_key(KEY_Z, true)
	_key(KEY_Z, true)
	_check(edit.tile_at(Vector2i(2, 0)) < 0 and edit.tile_at(Vector2i(3, 0)) < 0, "Ctrl+Z undoes the move and the paint")
	_key(KEY_6)
	_check(ws.tool == "slope", "number keys pick tools (6 = Slope)")
	var r0: float = ws.slope_radius
	_key(KEY_E)
	_check(ws.slope_radius > r0, "E makes the brush bigger")
	_key(KEY_ESCAPE)
	_check(String(ws._status.text).contains("Esc again"), "one Esc with nothing to cancel asks before leaving")
	ws.copy_selection()   # nothing selected: no-op
	await _frames(1)


func _test_raise_held() -> void:
	var edit: HoleEdit = ws.edit
	var undo0 := edit._undo.size()
	_key(KEY_MINUS)
	_check(ws.tool == "raise", "- picks the Raise tool")
	var at := _screen(Vector3(0.5, 0, 0.5))
	_move(at, 0)
	_press(MOUSE_BUTTON_LEFT, at, true)
	await _frames(30)
	_press(MOUSE_BUTTON_LEFT, at, false)
	var h: float = edit.get_layout().floor_at(Vector2(0.5, 0.5))
	_check(h > 0.01, "holding the button still with Raise keeps raising (%.3f m)" % h)
	_check(edit._undo.size() == undo0 + 1, "one undo step")
	_key(KEY_Z, true)


func _test_wall() -> void:
	var edit: HoleEdit = ws.edit
	_key(KEY_0)
	_check(ws.tool == "wall", "0 picks the Wall tool")
	var n0 := edit.hole.objects.size()
	_press(MOUSE_BUTTON_LEFT, _screen(Vector3(-1.5, 0, 1.5)), true)
	for i in 21:
		var t := i / 20.0
		_move(_screen(Vector3(lerpf(-1.5, 1.5, t), 0, 1.5 - 0.8 * sin(t * PI))), MOUSE_BUTTON_MASK_LEFT)
	_press(MOUSE_BUTTON_LEFT, _screen(Vector3(1.5, 0, 1.5)), false)
	_check(edit.hole.objects.size() == n0 + 1 and CurveWall.is_curve(edit.hole.objects[n0]), "dragging with the Wall tool draws a curved wall")
	if edit.hole.objects.size() <= n0:
		return
	# Drag its first handle somewhere else.
	var w: Dictionary = edit.hole.objects[n0]
	var c := CurveWall.centre(w)
	var pts: Array = w.params.points
	var h0 := Vector2(float(pts[0][0]), float(pts[0][1])) + c
	var from := _screen(Vector3(h0.x, 0, h0.y))
	var to := Vector3(h0.x - 0.6, 0, h0.y + 0.4)
	_press(MOUSE_BUTTON_LEFT, from, true)
	_move(_screen(to), MOUSE_BUTTON_MASK_LEFT)
	_press(MOUSE_BUTTON_LEFT, _screen(to), false)
	var w2: Dictionary = edit.hole.objects[n0]
	var p2: Array = w2.params.points
	var h1 := Vector2(float(p2[0][0]), float(p2[0][1])) + CurveWall.centre(w2)
	_check(h1.distance_to(Vector2(to.x, to.z)) < 0.05 and p2.size() == pts.size(), "dragging a handle reshapes the wall")
	# Delete under the mouse removes it.
	_move(_screen(Vector3(0, 0, 0.7)), 0)
	await _frames(1)
	ws._desk_mouse = _screen(Vector3(lerpf(-1.5, 1.5, 0.5), 0, 0.7))
	_key(KEY_DELETE)
	_check(edit.hole.objects.size() == n0, "Delete removes the wall under the mouse")


func _test_copy_stamp() -> void:
	var edit: HoleEdit = ws.edit
	_key(KEY_5)
	var a := _screen(Vector3(-2, 0, -2))
	var b := _screen(Vector3(0, 0, -2))
	_press(MOUSE_BUTTON_LEFT, a, true)
	_move(b, MOUSE_BUTTON_MASK_LEFT)
	_press(MOUSE_BUTTON_LEFT, b, false)
	_check(ws.has_selection, "dragging with Select marks a box")
	_key(KEY_C, true)
	_check(ws.carrying().get("kind", "") == "stamp", "Ctrl+C picks up a copy to stamp")
	_check(String(ws._status.text).begins_with("Click"), "the status line says Click, not trigger: \"%s\"" % ws._status.text)
	var tiles0 := edit.hole.tiles.size()
	_press(MOUSE_BUTTON_LEFT, _screen(Vector3(-2, 0, -8)), true)
	_press(MOUSE_BUTTON_LEFT, _screen(Vector3(-2, 0, -8)), false)
	_check(edit.hole.tiles.size() == tiles0 + 2, "a left click stamps the copy (%d -> %d tiles)" % [tiles0, edit.hole.tiles.size()])
	_key(KEY_ESCAPE)
	_check(ws.carrying().is_empty(), "Esc stops stamping")
	await _frames(1)


func _test_naming() -> void:
	ws.start_rename()
	ws._typed = ""
	_key(KEY_A, false, "A".unicode_at(0))
	_key(KEY_B, false, "b".unicode_at(0))
	_key(KEY_SPACE, false, 32)
	_key(KEY_2, false, "2".unicode_at(0))
	_key(KEY_ENTER)
	_check(ws.edit.hole.hole_name == "Ab 2", "the real keyboard types the name (\"%s\")" % ws.edit.hole.hole_name)
	_check(ws.tool == "select", "typing a name does not trigger shortcuts")
