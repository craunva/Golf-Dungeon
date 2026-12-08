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
## Desktop: the whole builder with mouse and keyboard (see the Desktop section
## at the end and DESK_HELP, shown in the builder with H).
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


# --- Desktop ---------------------------------------------------------------------------
# The whole builder with mouse and keyboard (Casey, 2026-12-08: everything the
# VR builder does must work on a PC). The camera orbits a point over the
# bench; zooming scales the model about the mouse like the VR hands do, so
# every tool's reach and handle size behave as in VR. The mouse finds the
# real floor under it (tiles, slopes, every small floor layer), except tile
# and small floor painting, which work on the brush's own height plane like
# the VR tip held in the air.

const DESK_PITCH := 0.8            # starting look-down angle (rad)
const DESK_PITCH_MIN := 0.12
const DESK_PITCH_MAX := 1.52
const DESK_DISTANCE := 1.4         # camera to the orbit point (m)
const DESK_ORBIT_SPEED := 0.006    # rad per pixel
const DESK_PAN_SPEED := 0.5        # m/s on the bench with WASD / arrows
const DESK_MAX_SCALE := 0.5        # wheel zoom stops at 1:2
const DESK_CLICK_PX := 5.0         # a right press that moves less is a click
const DESK_LIFT_STEP := 0.05       # free height step (hole m) for R / F
const DESK_PULL_PER_PX := 0.01     # Slope / Shape pull: hole m per pixel dragged up
const DESK_FIT := 0.9              # the opening view fits the hole in this many metres
const RAY_TOP := 8.0               # hole heights the floor ray searches (m)
const RAY_BOTTOM := -4.0
const RAY_STEP := 0.05
const DESK_TOOL_KEYS := {KEY_1: "paint", KEY_2: "erase", KEY_3: "edges", KEY_4: "ball", KEY_5: "select",
		KEY_6: "slope", KEY_7: "shape", KEY_8: "smooth", KEY_9: "flatten", KEY_0: "wall",
		KEY_MINUS: "raise", KEY_EQUAL: "ramp"}
## VR words in status lines, said the desktop way.
const DESK_WORDS := [["Pull the trigger", "Click"], ["pull the trigger", "click"],
		["Grip or B stops", "Right click or Esc stops"], ["Trigger inside it and lift", "Click inside it and drag up"]]
const DESK_HELP := """Mouse
  Left click / drag: use the tool
  Right click: pick up a tile, object or the selection,
    then click to put it down (Esc puts it back)
  Right drag: orbit    Middle drag or Shift + right drag: pan
  Wheel: zoom    Shift + wheel: turn / brush size    Ctrl + wheel: height
Keys
  1-9, 0, -, =: tools (Paint ... Ramp)    Tab: next tool
  Q / E: turn, or brush size for brush tools
  R / F: height (free height for objects)
  W A S D / arrows: pan    Home: reset the view
  Ctrl+Z / Ctrl+Y: undo / redo    Ctrl+S: save
  Ctrl+C / Ctrl+V: copy / paste the selection    M: mirror
  Delete: the selection, or the object under the mouse
  P: play    Esc: cancel (twice: main menu)    H: this help"""

var desk_focus := Vector3.ZERO      # the point the camera orbits (world)
var desk_pitch := DESK_PITCH
var desk_lift := 0.0                # free height objects go above the floor (hole m)
var _desk_mouse := Vector2(-1, -1)
var _desk_last_point := Vector3.INF
var _desk_right := {}               # right button held: {start, mode: "" / "orbit" / "pan"}
var _desk_pan_y := 0.0
var _desk_esc_time := -100000
var _help_panel: Control
var _desk_status: Label


func _build_desktop() -> void:
	desk_camera = Camera3D.new()
	desk_camera.name = "DeskCamera"
	desk_camera.fov = 50
	desk_camera.near = 0.01
	add_child(desk_camera)
	desk_focus = bench.position + Vector3(0, TABLE_HEIGHT, 0)
	_fit_view()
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
	for k in DESK_TOOL_KEYS:
		var t: String = DESK_TOOL_KEYS[k]
		if _tool_buttons.has(t):
			(_tool_buttons[t] as Button).tooltip_text = "%s (key %s)" % [t.capitalize(), OS.get_keycode_string(k)]
	# Help behind H, like the game's HUD (Casey 2026-12-01: minimal HUD).
	var hint := UIStyle.label("H  controls", 15, UIStyle.GOLD)
	hint.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	hint.offset_left = -130
	hint.offset_top = 14
	hint.offset_right = -16
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer_ui.add_child(hint)
	_help_panel = UIStyle.frame(0.94)
	_help_panel.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_help_panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_help_panel.offset_top = 44
	_help_panel.offset_right = -16
	_help_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_help_panel.add_child(UIStyle.label(DESK_HELP, 15))
	_help_panel.visible = false
	layer_ui.add_child(_help_panel)
	# The bench's status line as a screen line (the 3D one turns away when orbiting).
	status_label.visible = false
	_desk_status = UIStyle.label("", 17)
	_desk_status.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_desk_status.offset_left = PALETTE_SIZE.x + 32
	_desk_status.offset_top = -64
	_desk_status.offset_bottom = -10
	_desk_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_desk_status.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	_desk_status.add_theme_constant_override("outline_size", 6)
	_desk_status.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	_desk_status.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer_ui.add_child(_desk_status)
	# Palette buttons never take the keyboard (arrows, Space and Tab would
	# drive the palette instead of the shortcuts). Not by releasing focus on
	# click: losing focus mid-click cancels the press, so no button worked.
	for b in _ui.find_children("*", "BaseButton", true, false):
		(b as BaseButton).focus_mode = Control.FOCUS_NONE
	get_tree().node_added.connect(_desk_no_focus)


func _desk_no_focus(n: Node) -> void:
	if n is BaseButton and _ui.is_ancestor_of(n):
		(n as BaseButton).focus_mode = Control.FOCUS_NONE


func _place_desk_camera() -> void:
	var off := Basis(Vector3.UP, _desk_yaw) * Basis(Vector3.RIGHT, -desk_pitch) * Vector3(0, 0, DESK_DISTANCE)
	desk_camera.position = desk_focus + off
	desk_camera.look_at(desk_focus, Vector3.UP)
	# Put the orbit point in the middle of the part the palette leaves free.
	var view := get_viewport().get_visible_rect().size
	if view.x > 0 and view.y > 0:
		var half_w := DESK_DISTANCE * tan(deg_to_rad(desk_camera.fov) / 2) * view.x / view.y
		desk_camera.h_offset = -clampf((PALETTE_SIZE.x + 32.0) / view.x, 0.0, 0.6) * half_w


## Zoom the centred hole up to fill the view (the VR bench caps it at 1:20).
func _fit_view() -> void:
	var lo := Vector2(INF, INF)
	var hi := -lo
	for t in edit.hole.tiles:
		for c in HoleEdit.footprint(t.t, t.x, t.z, t.r):
			lo = lo.min(Vector2(c))
			hi = hi.max(Vector2(c))
	if lo.x == INF:
		return
	var span := maxf(hi.x - lo.x, hi.y - lo.y) + 1.0
	var s := table_scale()
	_scale_about(desk_focus, clampf(DESK_FIT / (span * TileCatalog.CELL), MIN_SCALE, DESK_MAX_SCALE) / s)


func reset_view() -> void:
	_centre_table()
	_fit_view()
	_desk_yaw = 0.0
	desk_pitch = DESK_PITCH
	_place_desk_camera()
	_refresh_ui()


func toggle_help() -> void:
	if _help_panel:
		_help_panel.visible = not _help_panel.visible


func _set_status(text: String) -> void:
	if not is_vr:
		for pair in DESK_WORDS:
			text = text.replace(pair[0], pair[1])
	super(text)


## Height keys: free height for objects on desktop (VR uses the hand's height).
func raise(steps: int) -> void:
	if not is_vr and _lift_applies():
		desk_lift = clampf(desk_lift + steps * DESK_LIFT_STEP, 0.0, 3.0)
		_set_status("Free height: %s m above the floor." % snappedf(desk_lift, 0.01))
		return
	super(steps)


func _lift_applies() -> bool:
	if not free_height:
		return false
	if not _carried.is_empty():
		return _carried.kind == "object"
	return tool == "paint" and is_object_brush()


func _naming() -> bool:
	return _pages.has("Name") and (_pages["Name"] as Control).visible


## Where the mouse points, in hole space, or null. With `surface` it is
## always the floor under the mouse; otherwise tile and small floor painting
## use the brush's height plane and a carried tile its own height.
func desk_point(screen: Vector2, surface := false) -> Variant:
	if desk_camera == null or screen.x < 0:
		return null
	var o := desk_camera.project_ray_origin(screen)
	var a := content.to_local(o)
	var d := (content.to_local(o + desk_camera.project_ray_normal(screen)) - a).normalized()
	var plane := NAN
	if not surface:
		if not _carried.is_empty() and _carried.kind == "tile":
			plane = int(_carried.layer) * TileCatalog.STEP
		elif _carried.is_empty() and tool == "paint" and not is_object_brush():
			plane = fine_height() if is_fine_brush() or is_small_brush() else layer * TileCatalog.STEP
	var p: Variant = null
	if is_nan(plane):
		p = ray_floor(a, d)
	if p == null:
		p = _ray_plane(a, d, layer * TileCatalog.STEP if is_nan(plane) else plane)
	if p != null and not surface and _lift_applies():
		p = (p as Vector3) + Vector3(0, desk_lift, 0)
	return p


static func _ray_plane(a: Vector3, d: Vector3, y: float) -> Variant:
	if absf(d.y) < 1e-4:
		return null
	var t := (y - a.y) / d.y
	return a + d * t if t > 0 else null


## The first floor (tile floor or small floor on any layer) a hole-space ray
## meets, or null. Marches down the ray and refines the crossing; a ray that
## comes in through the side of raised floor stops at its edge, one passing
## under a bridge deck goes on to the floor below.
func ray_floor(a: Vector3, d: Vector3) -> Variant:
	if d.y > -0.01:
		return null
	var scs := edit.get_layers()
	var lay := edit.get_layout()
	var t0 := maxf(0.0, (RAY_TOP - a.y) / d.y)
	var t1 := (RAY_BOTTOM - a.y) / d.y
	if t1 <= t0:
		return null
	var n := clampi(int((t1 - t0) / RAY_STEP) + 1, 1, 4000)
	var step := (t1 - t0) / n
	var prev_t := t0
	var prev := _floors_at(a + d * t0, scs, lay)
	for i in range(1, n + 1):
		var t := t0 + step * i
		var q := a + d * t
		var cur := _floors_at(q, scs, lay)
		for k in cur.size():
			var h: float = cur[k]
			if is_nan(h) or q.y > h:
				continue
			var ph: float = prev[k]
			if is_nan(ph):
				if h - q.y < 0.6:
					return Vector3(q.x, h, q.z)
				continue
			if (a + d * prev_t).y >= ph:
				# Crossed this floor between the two samples: halve down to it.
				var lo := prev_t
				var hi := t
				for _j in 14:
					var mid := (lo + hi) * 0.5
					var m := a + d * mid
					var mh := _floor_k(k, Vector2(m.x, m.z), scs, lay)
					if is_nan(mh) or m.y > mh:
						lo = mid
					else:
						hi = mid
				var e := a + d * hi
				var eh := _floor_k(k, Vector2(e.x, e.z), scs, lay)
				return Vector3(e.x, h if is_nan(eh) else eh, e.z)
		prev = cur
		prev_t = t
	return null


func _floors_at(q: Vector3, scs: Array[Sculpt], lay: HoleLayout) -> Array:
	var xz := Vector2(q.x, q.z)
	var out := [_floor_k(0, xz, scs, lay)]
	for k in scs.size():
		out.append(scs[k].height_at(xz))
	return out


## Floor k at a point: 0 = the tile floor, k = small floor layer k - 1.
func _floor_k(k: int, xz: Vector2, scs: Array[Sculpt], lay: HoleLayout) -> float:
	if k > 0:
		return scs[k - 1].height_at(xz)
	var t := lay.tile_at_point(xz)
	return HoleLayout.floor_height(edit.hole.tiles[t], xz) if t >= 0 else NAN


func _process(delta: float) -> void:
	if is_vr or desk_camera == null:
		return
	_desk_keys_pan(delta)
	_place_desk_camera()
	if _desk_status and _desk_status.text != status_label.text:
		_desk_status.text = status_label.text
	if _desk_pan or _desk_right.get("mode", "") == "orbit":
		return
	if _desk_mouse.x < 0 or _ui.get_global_rect().has_point(_desk_mouse):
		show_cursor(Vector3.ZERO, false)
		return
	var p: Variant = desk_point(_desk_mouse)
	if p == null:
		show_cursor(Vector3.ZERO, false)
		return
	_desk_last_point = p
	# Tools that keep working while the button is held still.
	if _desk_tool_down and _carried.is_empty() and tool in ["raise", "smooth", "ball"]:
		tool_at(p, false)
	show_cursor(content.to_global(p))


func _desk_keys_pan(delta: float) -> void:
	if _naming() or Input.is_key_pressed(KEY_CTRL):
		return
	var v := Vector2.ZERO
	if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
		v.y -= 1
	if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
		v.y += 1
	if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
		v.x -= 1
	if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
		v.x += 1
	if v != Vector2.ZERO:
		desk_pan_by(v.normalized() * DESK_PAN_SPEED * delta)


## Slide the view across the bench (x right, y forward-negative, metres):
## the model moves the other way.
func desk_pan_by(v: Vector2) -> void:
	table.position -= Basis(Vector3.UP, _desk_yaw) * Vector3(v.x, 0, v.y)


func desk_orbit(rel: Vector2) -> void:
	_desk_yaw -= rel.x * DESK_ORBIT_SPEED
	desk_pitch = clampf(desk_pitch + rel.y * DESK_ORBIT_SPEED, DESK_PITCH_MIN, DESK_PITCH_MAX)
	_place_desk_camera()


## Wheel zoom about the floor under the mouse.
func desk_zoom(screen: Vector2, k: float) -> void:
	var p: Variant = desk_point(screen, true)
	var pivot: Vector3 = content.to_global(p) if p != null else desk_focus
	var s := table_scale()
	_scale_about(pivot, clampf(s * k, MIN_SCALE, DESK_MAX_SCALE) / s)
	_refresh_ui()


func _unhandled_input(event: InputEvent) -> void:
	if is_vr:
		return
	if event is InputEventKey and event.pressed:
		if _naming():
			_desk_type(event)
			return
		if event.echo and not event.keycode in [KEY_Q, KEY_E, KEY_R, KEY_F, KEY_PAGEUP, KEY_PAGEDOWN, KEY_BRACKETLEFT, KEY_BRACKETRIGHT]:
			return
		_desk_key(event)
	elif event is InputEventMouseButton:
		_desk_mouse = event.position
		_desk_button(event)
	elif event is InputEventMouseMotion:
		_desk_mouse = event.position
		_desk_motion(event)


func _desk_key(e: InputEventKey) -> void:
	var k := e.keycode
	if e.ctrl_pressed or e.meta_pressed:
		match k:
			KEY_Z:
				if e.shift_pressed:
					do_redo()
				else:
					do_undo()
			KEY_Y:
				do_redo()
			KEY_S:
				save_hole()
			KEY_C:
				copy_selection()
			KEY_V:
				paste_clipboard()
		return
	if DESK_TOOL_KEYS.has(k):
		cancel_carry()
		set_tool(DESK_TOOL_KEYS[k])
		return
	match k:
		KEY_TAB:
			next_tool()
		KEY_Q, KEY_BRACKETLEFT:
			turn(1)
		KEY_E, KEY_BRACKETRIGHT:
			turn(-1)
		KEY_R, KEY_PAGEUP:
			raise(1)
		KEY_F, KEY_PAGEDOWN:
			raise(-1)
		KEY_M:
			mirror()
		KEY_DELETE, KEY_BACKSPACE:
			desk_delete()
		KEY_HOME:
			reset_view()
		KEY_H, KEY_F1:
			toggle_help()
		KEY_P:
			play_button.call_deferred()
		KEY_ESCAPE:
			desk_escape()


## Typing on the naming page with the real keyboard.
func _desk_type(e: InputEventKey) -> void:
	get_viewport().set_input_as_handled()
	match e.keycode:
		KEY_BACKSPACE:
			type_back()
		KEY_ENTER, KEY_KP_ENTER:
			finish_rename()
		KEY_ESCAPE:
			cancel_naming()
		_:
			var ch := char(e.unicode) if e.unicode > 0 else ""
			var ok := ch.length() == 1 and (ch in " '-" or ch.is_valid_int() or ch.to_upper() != ch.to_lower())
			if ok and _typed.length() < 40:
				_typed += ch
				_name_edit.text = _typed + "_"


## Esc: put back what is carried, else drop the selection or help, else (pressed
## twice) go back to the main menu.
func desk_escape() -> void:
	if not _carried.is_empty():
		cancel_carry()
		_set_status("Put back.")
		return
	if _pipe_pending >= 0:
		_pipe_pending = -1
		_set_status("Pipe left without an exit; place it again to set one.")
		return
	if has_selection:
		clear_selection()
		_refresh_ui()
		return
	if _help_panel and _help_panel.visible:
		toggle_help()
		return
	var now := Time.get_ticks_msec()
	if now - _desk_esc_time < 1500:
		exit_to_menu()
		return
	_desk_esc_time = now
	_set_status("Press Esc again to go back to the main menu.")


## Delete key: the selection, else the object under the mouse (curved walls
## and round edges too with the Wall tool).
func desk_delete() -> bool:
	if has_selection:
		var ok := delete_selection()
		_refresh_ui()
		return ok
	var p: Variant = desk_point(_desk_mouse, true)
	if p == null:
		return false
	var xz := Vector2((p as Vector3).x, (p as Vector3).z)
	var o := edit.object_near(xz, wall_reach(), true) if tool == "wall" else edit.object_near(xz, maxf(0.35, 0.03 / table_scale()))
	if o < 0:
		return false
	var ok := edit.remove_object(o)
	_refresh_ui()
	return ok


func _desk_button(e: InputEventMouseButton) -> void:
	match e.button_index:
		MOUSE_BUTTON_LEFT:
			if e.pressed:
				if not _carried.is_empty():
					if _carried.kind == "stamp":
						var sp: Variant = desk_point(e.position, true)
						if sp != null:
							stamp_at(sp)
					else:
						_desk_drop(e.position)
					return
				var p: Variant = desk_point(e.position)
				if p == null:
					return
				_desk_last_point = p
				_desk_tool_down = true
				begin_stroke()
				tool_at(p, true)
			elif _desk_tool_down:
				_desk_tool_up(e.position)
		MOUSE_BUTTON_RIGHT:
			if e.pressed:
				_desk_right = {"start": e.position, "mode": "pan" if e.shift_pressed else ""}
				if e.shift_pressed:
					_desk_begin_pan(e.position)
			elif not _desk_right.is_empty():
				var mode: String = _desk_right.mode
				_desk_right = {}
				if mode == "pan":
					_desk_end_pan()
				elif mode == "":
					desk_right_click(e.position)
		MOUSE_BUTTON_MIDDLE:
			if e.pressed:
				_desk_begin_pan(e.position)
			else:
				_desk_end_pan()
		MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN, MOUSE_BUTTON_WHEEL_LEFT, MOUSE_BUTTON_WHEEL_RIGHT:
			if not e.pressed:
				return
			var up := e.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_RIGHT]
			if e.shift_pressed or e.button_index in [MOUSE_BUTTON_WHEEL_LEFT, MOUSE_BUTTON_WHEEL_RIGHT]:
				turn(-1 if up else 1)
			elif e.ctrl_pressed:
				raise(1 if up else -1)
			else:
				desk_zoom(e.position, 1.1 if up else 1 / 1.1)


## Left button let go: end the stroke the way the VR trigger release does.
func _desk_tool_up(screen: Vector2) -> void:
	_desk_tool_down = false
	var got: Variant = desk_point(screen)
	var p: Vector3 = got if got != null else _desk_last_point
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
		ramp_release(p)
	if tool == "ball" and p != Vector3.INF:
		ball_release(p)
	brush_release()
	end_stroke()


## Right click (no drag): pick up what is under the mouse, or put down /
## stop what is carried.
func desk_right_click(screen: Vector2) -> bool:
	if not _carried.is_empty():
		if _carried.kind == "stamp":
			cancel_carry()
			_set_status("Stopped stamping.")
			return true
		return _desk_drop(screen)
	var p: Variant = desk_point(screen, true)
	if p == null:
		return false
	if not pick_up(content.to_global(p), "mouse"):
		return false
	_set_status("Carrying: click to put it down. Q / E turn, R / F height, Esc puts it back.")
	_refresh_ui()
	return true


func _desk_drop(screen: Vector2) -> bool:
	var p: Variant = desk_point(screen)
	if p == null:
		cancel_carry()
		return false
	var kind: String = _carried.kind
	var ok := drop_at(content.to_global(p))
	if not ok and kind in ["tile", "group"]:
		_set_status("No room there: it went back where it was.")
	_refresh_ui()
	return ok


func _desk_begin_pan(screen: Vector2) -> void:
	var p: Variant = desk_point(screen, true)
	var w: Vector3 = content.to_global(p) if p != null else desk_focus
	_desk_pan = true
	_desk_pan_y = w.y
	grab_world(w)


func _desk_end_pan() -> void:
	if _desk_pan:
		_desk_pan = false
		release_world(Vector3.ZERO)


func _desk_motion(e: InputEventMouseMotion) -> void:
	# A release the palette swallowed still ends the stroke.
	if _desk_tool_down and e.button_mask & MOUSE_BUTTON_MASK_LEFT == 0:
		_desk_tool_up(e.position)
	if not _desk_right.is_empty():
		if e.button_mask & MOUSE_BUTTON_MASK_RIGHT == 0:
			if _desk_right.mode == "pan":
				_desk_end_pan()
			_desk_right = {}
		elif _desk_right.mode == "" and e.position.distance_to(_desk_right.start) > DESK_CLICK_PX:
			_desk_right.mode = "orbit"
		if _desk_right.get("mode", "") == "orbit":
			desk_orbit(e.relative)
			return
	if _desk_pan:
		var o := desk_camera.project_ray_origin(e.position)
		var d := desk_camera.project_ray_normal(e.position)
		if absf(d.y) > 1e-3 and (_desk_pan_y - o.y) / d.y > 0:
			drag_world(o + d * ((_desk_pan_y - o.y) / d.y))
		return
	if not _desk_tool_down or not _carried.is_empty():
		return
	if tool in ["slope", "shape"] and not _drawing:
		# Drag the mouse up to raise the grabbed point, down to lower it.
		if not _slope.is_empty():
			_slope.mouse_y = float(_slope.get("mouse_y", 0.0)) - e.relative.y * DESK_PULL_PER_PX
			slope_pull(float(_slope.start_y) + float(_slope.mouse_y))
		return
	var p: Variant = desk_point(e.position)
	if p == null:
		return
	_desk_last_point = p
	if tool in ["raise", "smooth"]:
		return   # every frame in _process instead
	if tool in ["edges", "ball", "select", "shape", "flatten", "wall", "ramp"] or (tool in ["paint", "erase"] and not is_object_brush()):
		tool_at(p, false)
