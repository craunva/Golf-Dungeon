extends "res://scripts/editor/workshop_palette.gd"
## The hole workshop (builder phase 1): the hole stands on a stone bench as a
## tabletop model and is built with the Quest controllers.
##
## VR controls (right hand = tool hand, left hand = palette on the wrist):
##   Grip on a tile or object: pick it up; it follows the hand on the grid
##     (green ghost = fits, red = taken). Release to drop; a red drop puts it
##     back where it was. While holding: stick left/right turns 90 degrees,
##     stick up/down raises or lowers it one height step (0.5 m).
##   Grip on empty space: slide the hole. Both grips: pull apart to zoom, push
##     together to shrink, twist to turn. Zoom snaps softly at 1:20, 1:5 and
##     1:1; letting go at life size (or pressing A) plays the hole from the tee.
##   Trigger (with the tool picked on the palette): Paint drops the palette
##     tile into every free cell the tip passes (cells next to each other join
##     on their own, outside edges get rails); a palette object is placed at
##     the tip (snapped to 0.25 m / 15 degrees unless Snap is off). Erase
##     removes what is under the tip. Edges flips the nearest edge between a
##     rail and open.
##   Right stick (not holding anything): turns / raises the paint ghost.
##   Ball: trigger picks up a test ball, release drops or flicks it.
##   Select: trigger-drag a box; grip inside it moves it; Copy stamps copies.
##   Slope: trigger on small floor and lift/lower the hand to pull a point;
##     stick left/right sets the radius.
##   Shape: trigger-drag draws a freehand outline; trigger inside it and lift
##     to pull it up (flat top with a smooth skirt, or a dome); Fill buttons
##     floor it with small squares.
##   B: next tool.  A: play at life size.  Left X: undo.  Left Y: redo.
##   Point at the palette with the right hand and pull the trigger to click.
## Desktop (for checking without a headset): left click/drag = tool, right
## drag on a tile = carry it, Q/E turn, PgUp/PgDn height, wheel zoom, middle
## drag pans, Ctrl+Z / Ctrl+Y, P play, Esc back to the menu.
##
## The hole being edited survives a trip to life size and back (static
## `session`), and every change is autosaved to user:// so a crash loses
## nothing. Everything marked GUESS was set without a headset on.
##
## This file is layer 5 of 5 (VR and desktop input) and the scene script;
## the rest is in workshop_base / _ball / _tools / _palette.gd.

# --- VR --------------------------------------------------------------------------------

func _build_vr() -> void:
	if _xr_available():
		get_viewport().use_xr = true
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	origin = XROrigin3D.new()
	origin.name = "XROrigin"
	add_child(origin)
	camera = XRCamera3D.new()
	camera.near = 0.02
	camera.position = Vector3(0, 1.6, 0)
	origin.add_child(camera)
	left = _make_hand("left_hand", "LeftHand")
	right = _make_hand("right_hand", "RightHand")
	pointer = VRPointer.new()
	pointer.name = "Pointer"
	pointer.tracker = "right_hand"
	pointer.show_idle_ray = false
	origin.add_child(pointer)
	pointer.set_physics_process(false)   # fed from _physics_process with the same input
	palette = VRPanel.create(PALETTE_SIZE, PALETTE_WIDTH)
	palette.name = "Palette"
	palette.position = PALETTE_OFFSET
	palette.rotation_degrees = Vector3(PALETTE_TILT_DEG, 0, 0)
	left.add_child(palette)
	palette.set_ui(_ui)


func _make_hand(tracker: String, node_name: String) -> XRController3D:
	var c := XRController3D.new()
	c.name = node_name
	c.tracker = tracker
	c.pose = "grip"
	origin.add_child(c)
	var tip := MeshInstance3D.new()
	tip.name = "Tip"
	var sm := SphereMesh.new()
	sm.radius = 0.008
	sm.height = 0.016
	tip.mesh = sm
	tip.position = TIP_OFFSET
	tip.material_override = _flat_material(Color("#D4AF37"))
	c.add_child(tip)
	_hands[node_name] = {"grip": false, "trigger": false, "ax": false, "by": false,
			"stick_x": true, "stick_y": true, "mode": ""}
	return c


func tip_of(hand: XRController3D) -> Vector3:
	return hand.get_node("Tip").global_position


func _read(hand: XRController3D) -> Dictionary:
	if fake_input.has(hand.name):
		var f: Dictionary = fake_input[hand.name]
		return {"grip": f.get("grip", 0.0), "trigger": f.get("trigger", 0.0), "stick": f.get("stick", Vector2.ZERO),
				"ax": f.get("ax", false), "by": f.get("by", false)}
	return {"grip": hand.get_float("grip"), "trigger": hand.get_float("trigger"),
			"stick": hand.get_vector2("primary"), "ax": hand.is_button_pressed("ax_button"),
			"by": hand.is_button_pressed("by_button")}


func _physics_process(delta: float) -> void:
	if is_vr:
		vr_step(delta)
	ball_step(delta)



## One VR update from both controllers' input. Tests call this through the
## physics loop with `fake_input` set.
func vr_step(delta: float) -> void:
	var li := _read(left)
	var ri := _read(right)
	var ls: Dictionary = _hands[left.name]
	var rs: Dictionary = _hands[right.name]

	# Palette pointer on the right hand. A trigger pull that starts on the
	# panel belongs to the panel until it is let go; one that starts over the
	# table belongs to the tool.
	var trig_down: bool = ri.trigger > TRIGGER_PRESS and not rs.trigger
	var trig_up: bool = ri.trigger < TRIGGER_RELEASE and rs.trigger
	if trig_down:
		_trigger_on_panel = pointer.hovered != null
	var on_panel := _trigger_on_panel if rs.trigger or trig_down else pointer.hovered != null
	pointer.step(ri.trigger if (on_panel or not rs.trigger) else 0.0, ri.stick if pointer.hovered else Vector2.ZERO, delta)

	_grip_step(left, li, ls, right, rs)
	_grip_step(right, ri, rs, left, ls)
	if not _two_hand.is_empty():
		var a := tip_of(left) if _two_hand.get("hand_a", "") == left.name else tip_of(right)
		var b = null
		if _two_hand.b != null:
			b = tip_of(right) if _two_hand.get("hand_a", "") == left.name else tip_of(left)
		drag_world(a, b)

	# Tool on the right trigger, over the table.
	if trig_down:
		rs.trigger = true
		if not _trigger_on_panel and not _carried.is_empty() and _carried.kind == "stamp":
			stamp_at(hole_point(tip_of(right)))
		elif not _trigger_on_panel and _carried.is_empty():
			begin_stroke()
			tool_at(hole_point(tip_of(right)), true)
	elif trig_up:
		rs.trigger = false
		if tool == "ball" and not _trigger_on_panel:
			ball_release(hole_point(tip_of(right)))
		if tool in ["slope", "shape"]:
			if _drawing:
				shape_finish()
			else:
				slope_release()
				_autosave()
		if tool == "wall":
			wall_release()
		if tool == "ramp" and not _trigger_on_panel:
			ramp_release(hole_point(tip_of(right)))
		brush_release()
		_selecting = false
		_trigger_on_panel = false
		end_stroke()
	elif rs.trigger and not _trigger_on_panel and _carried.is_empty() and (tool in ["edges", "ball", "select", "slope", "shape", "smooth", "flatten", "wall", "raise", "ramp"] or (tool in ["paint", "erase"] and not is_object_brush())):
		tool_at(hole_point(tip_of(right)), false)

	# Right stick: turn / raise the carried piece or the brush (not while
	# pointing at the palette, where it scrolls).
	if pointer.hovered == null:
		var st: Vector2 = ri.stick
		if absf(st.x) > STICK_FLICK and rs.stick_x:
			rs.stick_x = false
			turn(-1 if st.x > 0 else 1)
		elif absf(st.x) < STICK_REST:
			rs.stick_x = true
		if absf(st.y) > STICK_FLICK and rs.stick_y:
			rs.stick_y = false
			raise(1 if st.y > 0 else -1)
		elif absf(st.y) < STICK_REST:
			rs.stick_y = true

	# Buttons (edge-triggered).
	if ri.ax and not rs.ax:
		play_button.call_deferred()
	if ri.by and not rs.by:
		if not _carried.is_empty() and _carried.kind == "stamp":
			cancel_carry()
		else:
			next_tool()
	if li.ax and not ls.ax:
		do_undo()
	if li.by and not ls.by:
		do_redo()
	rs.ax = ri.ax
	rs.by = ri.by
	ls.ax = li.ax
	ls.by = li.by

	var carry_hand: XRController3D = null
	if not _carried.is_empty():
		carry_hand = left if _carried.hand == left.name else right
	if carry_hand:
		show_cursor(tip_of(carry_hand))
	else:
		show_cursor(tip_of(right), pointer.hovered == null and _two_hand.is_empty())


func _grip_step(hand: XRController3D, inp: Dictionary, st: Dictionary, other: XRController3D, ost: Dictionary) -> void:
	var down: bool = inp.grip > GRIP_PRESS and not st.grip
	var up: bool = inp.grip < GRIP_RELEASE and st.grip
	if down:
		st.grip = true
		if ost.grip and ost.mode == "pan":
			# Second hand joins a pan: zoom and turn with both.
			ost.mode = "zoom"
			st.mode = "zoom"
			grab_world(tip_of(other), tip_of(hand))
			_two_hand.hand_a = other.name
		elif not _carried.is_empty() and _carried.kind == "stamp":
			cancel_carry()   # grip ends stamping copies
			st.mode = ""
		elif ost.grip and ost.mode == "carry":
			st.mode = ""   # other hand is carrying: ignore this grip
		elif pick_up(tip_of(hand), hand.name):
			st.mode = "carry"
			hand.trigger_haptic_pulse("haptic", 0.0, 0.4, 0.04, 0.0)
		else:
			st.mode = "pan"
			grab_world(tip_of(hand))
			_two_hand.hand_a = hand.name
	elif up:
		st.grip = false
		match st.mode:
			"carry":
				if not drop_at(tip_of(hand)):
					hand.trigger_haptic_pulse("haptic", 0.0, 0.8, 0.12, 0.0)
			"pan":
				release_world(tip_of(hand))
			"zoom":
				var life := release_world((tip_of(hand) + tip_of(other)) * 0.5)
				ost.mode = "pan" if ost.grip else ""
				if ost.grip:
					grab_world(tip_of(other))
					_two_hand.hand_a = other.name
				if life:
					play.call_deferred()
		st.mode = ""
		_refresh_ui()


# --- Desktop -------------------------------------------------------------------------

func _build_desktop() -> void:
	desk_camera = Camera3D.new()
	desk_camera.fov = 50
	add_child(desk_camera)
	_place_desk_camera()
	var layer_ui := CanvasLayer.new()
	add_child(layer_ui)
	_ui.anchor_top = 0.0
	_ui.anchor_bottom = 1.0
	_ui.offset_left = 16
	_ui.offset_top = 16
	_ui.offset_bottom = -16
	_ui.custom_minimum_size = Vector2(PALETTE_SIZE.x, 0)
	layer_ui.add_child(_ui)


func _place_desk_camera() -> void:
	var target := bench.position + Vector3(0, TABLE_HEIGHT, 0)
	desk_camera.position = target + Basis(Vector3.UP, _desk_yaw) * Vector3(-0.35, 0.95, 1.0)
	desk_camera.look_at(target + Vector3(-0.25, 0, 0), Vector3.UP)


## Where the mouse points on the plane of the current height step (world), or null.
func _mouse_world(screen: Vector2) -> Variant:
	var from := desk_camera.project_ray_origin(screen)
	var dir := desk_camera.project_ray_normal(screen)
	var plane_y := content.to_global(Vector3(0, layer * TileCatalog.STEP, 0)).y
	if absf(dir.y) < 1e-4:
		return null
	var t := (plane_y - from.y) / dir.y
	return from + dir * t if t > 0 else null


func _unhandled_input(event: InputEvent) -> void:
	if is_vr:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_Q:
				turn(1)
			KEY_E:
				turn(-1)
			KEY_PAGEUP:
				raise(1)
			KEY_PAGEDOWN:
				raise(-1)
			KEY_P:
				play_button.call_deferred()
			KEY_ESCAPE:
				exit_to_menu()
			KEY_Z:
				if event.ctrl_pressed:
					do_undo()
			KEY_Y:
				if event.ctrl_pressed:
					do_redo()
			KEY_S:
				if event.ctrl_pressed:
					save_hole()
	elif event is InputEventMouseButton:
		var w: Variant = _mouse_world(event.position)
		match event.button_index:
			MOUSE_BUTTON_LEFT:
				_desk_tool_down = event.pressed
				if event.pressed and w != null:
					begin_stroke()
					tool_at(hole_point(w), true)
				elif not event.pressed:
					_selecting = false
					if tool in ["slope", "shape"]:
						if _drawing:
							shape_finish()
						else:
							slope_release()
							_autosave()
					if tool == "wall":
						wall_release()
					if tool == "ramp":
						ramp_release(hole_point(w) if w != null else Vector3.INF)
					if tool == "ball" and w != null:
						ball_release(hole_point(w))
					brush_release()
					end_stroke()
			MOUSE_BUTTON_RIGHT:
				if w == null:
					return
				# Carry: pick from just above the floor so the reach test passes.
				var lift: Vector3 = w + Vector3(0, 0.01, 0)
				if event.pressed:
					pick_up(lift, "mouse")
				elif not _carried.is_empty():
					drop_at(lift)
			MOUSE_BUTTON_MIDDLE:
				_desk_pan = event.pressed
				if event.pressed and w != null:
					grab_world(w)
				else:
					release_world(Vector3.ZERO)
			MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN:
				if event.pressed:
					var pivot: Vector3 = w if w != null else table.global_position
					var k := 1.1 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1 / 1.1
					var s := table_scale()
					_scale_about(pivot, clampf(s * k, MIN_SCALE, 0.25) / s)
					_refresh_ui()
	elif event is InputEventMouseMotion:
		var w: Variant = _mouse_world(event.position)
		if w == null:
			show_cursor(Vector3.ZERO, false)
			return
		if _desk_pan:
			drag_world(w)
		elif _desk_tool_down and tool == "shape" and _drawing:
			tool_at(hole_point(w), false)
		elif _desk_tool_down and tool in ["slope", "shape"]:
			# Desktop: drag the mouse up to raise the point (1 cm per pixel).
			if not _slope.is_empty():
				_slope.mouse_y = float(_slope.get("mouse_y", 0.0)) - event.relative.y * 0.01
				slope_pull(float(_slope.start_y) + float(_slope.mouse_y))
			return
		elif _desk_tool_down and (tool in ["edges", "ball", "select", "smooth", "flatten", "wall", "raise", "ramp"] or (tool in ["paint", "erase"] and not is_object_brush())):
			tool_at(hole_point(w), false)
		show_cursor(w + Vector3(0, 0.01, 0))
