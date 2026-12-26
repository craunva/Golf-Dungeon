extends SceneTree
## Curved walls, round floor edges, the Raise brush and the Ramp tool:
##   godot --headless --fixed-fps 90 --path . -s res://tests/test_curve_wall.gd
## The curve through the points, turning a drawn stroke into handles, edits
## (add, move, insert, remove a point, turn, mirror, undo, save), that the
## wall follows the floor up a slope, that the ball bounces off it like a
## rail and rides round a curve without snagging, that the planner goes
## round it, and the Wall tool on the VR bench.

var failures := 0
const Workshop := preload("res://scripts/editor/workshop.gd")
const WorkshopBase := preload("res://scripts/editor/workshop_base.gd")


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_test_spline()
	_test_stroke()
	_test_edits()
	_test_planner()
	await _test_follows_floor()
	await _test_bounce()
	await _test_ride()
	await _test_lip()
	await _test_bench()
	_test_bank_shape()
	await _test_bank_ride()
	await _test_bank_cut()
	_test_round_fill()
	await _test_round_edge_physics()
	_test_round_planner()
	_test_mirror_round_floor()
	await _test_fine_paste()
	_test_raise()
	_test_ramp()
	await _test_raise_bench()
	print("\n%s (%d failure%s)" % ["PASS" if failures == 0 else "FAIL", failures, "" if failures == 1 else "s"])
	quit(1 if failures else 0)


func _check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		failures += 1


func _frames(n: int) -> void:
	for i in n:
		await physics_frame


## A 3 x 3 plaza room (6 m square, centre at the origin).
func _room() -> HoleData:
	var h := HoleData.new()
	for x in range(-1, 2):
		for z in range(-1, 2):
			h.add_tile("plaza", x, 0, z)
	return h


func _wall(h: HoleData, pts: Array, closed := false, extra := {}) -> Dictionary:
	var p := {"points": pts, "closed": closed, "offset": [0.0, 0.0]}
	p.merge(extra, true)
	h.add_object(CurveWall.TYPE, 0, 0, 0, 0, p)
	return h.objects[h.objects.size() - 1]


func _arc_points(c: Vector2, r: float, a0: float, a1: float, n: int) -> Array:
	var out := []
	for i in n + 1:
		var a := lerpf(a0, a1, float(i) / n)
		out.append([c.x + cos(a) * r, c.y + sin(a) * r])
	return out


func _test_spline() -> void:
	var pts := PackedVector2Array([Vector2(0, 0), Vector2(1, 0.5), Vector2(2, 0), Vector2(3, 1)])
	var s := CurveWall.spline(pts, false, 0.04)
	var through := true
	for p in pts:
		var best := INF
		for q in s:
			best = minf(best, q.distance_to(p))
		through = through and best < 0.005
	_check(through, "the curve passes through every handle")
	var gap := 0.0
	for i in s.size() - 1:
		gap = maxf(gap, s[i].distance_to(s[i + 1]))
	_check(gap <= 0.05, "facets are short (longest %.3f m)" % gap)
	var loop := CurveWall.spline(pts, true, 0.04)
	_check(loop[0].distance_to(loop[loop.size() - 1]) < 1e-4 and loop.size() > s.size(), "a loop closes on itself")


func _test_stroke() -> void:
	var circle := PackedVector2Array()
	for i in 121:
		var a := TAU * i / 120.0
		circle.append(Vector2(cos(a), sin(a)) * 1.5 + Vector2(0.01 * sin(i * 7.0), 0))
	var made := CurveWall.from_stroke(circle)
	_check(not made.is_empty() and made.closed, "a stroke that ends where it started becomes a loop")
	_check(made.points.size() >= 8 and made.points.size() <= 40, "a dense circle stroke turns into a handful of handles (%d)" % made.points.size())
	var line := PackedVector2Array()
	for i in 50:
		line.append(Vector2(i * 0.05, 0))
	var ml := CurveWall.from_stroke(line)
	_check(not ml.closed and ml.points.size() == 2, "a straight stroke becomes a two-handle wall (%d)" % ml.points.size())
	_check(CurveWall.from_stroke(PackedVector2Array([Vector2.ZERO, Vector2(0.1, 0)])).is_empty(), "a tiny stroke is refused")


func _test_edits() -> void:
	var ed := HoleEdit.new(_room())
	var pts := PackedVector2Array([Vector2(-1, 1), Vector2(0, 0), Vector2(1, 1)])
	var undo0 := ed._undo.size()
	var i := ed.add_curve_wall(pts, false)
	var o: Dictionary = ed.hole.objects[i]
	var cp := CurveWall.control_points(o)
	_check(i >= 0 and cp.size() == 3 and cp[1].distance_to(Vector2.ZERO) < 0.002, "add_curve_wall keeps the handles where they were drawn")
	_check(ed._undo.size() == undo0 + 1, "adding a wall is one undo step")
	_check(ed.object_near(Vector2(0.5, 0.25), 0.1) == i, "a wall is picked by its line, not its middle")
	_check(ed.set_curve_point(i, 1, Vector2(0, -0.5)) and CurveWall.control_points(ed.hole.objects[i])[1].distance_to(Vector2(0, -0.5)) < 0.002, "a handle moves")
	var k := ed.insert_curve_point(i, Vector2(0.5, 0.2))
	_check(k == 2 and (ed.hole.objects[i].params.points as Array).size() == 4, "a handle is added between the nearest two")
	_check(ed.remove_curve_point(i, k) and (ed.hole.objects[i].params.points as Array).size() == 3, "a handle is removed")
	_check(ed.set_object_param(i, "height", 0.3) and is_equal_approx(CurveWall.height_of(ed.hole.objects[i]), 0.3), "height is a setting")
	# Save and load keep it.
	var back := HoleData.from_dict(JSON.parse_string(JSON.stringify(ed.hole.to_dict())))
	var bo: Dictionary = back.objects[i]
	var bcp := CurveWall.control_points(bo)
	_check(CurveWall.is_wall(bo) and bcp.size() == 3 and bcp[1].distance_to(Vector2(0, -0.5)) < 0.002, "a curved wall survives saving and loading")
	# Turning and mirroring a clip turn its handles.
	var clip := {"tiles": [], "edges": [], "squares": [], "square_rails": [], "objects": [{"o": ed.hole.objects[i].duplicate(true), "xz": Vector2.ZERO}]}
	var turned: Dictionary = HoleEdit.rotate_clip(clip, 1).objects[0].o
	var tp: Array = turned.params.points
	var v0 := TileCatalog.rotate_point(Vector2(-1, 1) - CurveWall.centre(ed.hole.objects[i]), 90)
	_check(Vector2(float(tp[0][0]), float(tp[0][1])).distance_to(v0) < 0.002, "turning a selection turns the wall's handles")
	var mirrored: Dictionary = HoleEdit.mirror_clip(clip).objects[0].o
	var mp: Array = mirrored.params.points
	var op: Array = ed.hole.objects[i].params.points
	_check(is_equal_approx(float(mp[0][0]), -float(op[0][0])) and is_equal_approx(float(mp[0][1]), float(op[0][1])), "mirroring flips the handles")
	# Carrying turns it with the stick (its handles turn, the middle moves).
	var before := CurveWall.control_points(ed.hole.objects[i])
	ed.move_object(i, CurveWall.centre(ed.hole.objects[i]) + Vector2(2, 0), 90, false)
	var after := CurveWall.control_points(ed.hole.objects[i])
	_check(absf(after[0].distance_to(after[2]) - before[0].distance_to(before[2])) < 0.003, "moving and turning a wall keeps its shape")
	ed.undo()
	_check(CurveWall.control_points(ed.hole.objects[i])[0].distance_to(before[0]) < 0.003, "undo puts it back")
	# A file with junk in it does not break anything.
	var junk := {"type": CurveWall.TYPE, "x": 0, "y": 0, "z": 0, "r": 0, "params": {"points": [["a", 2], [1e9, 0], 5, [0, 0]]}}
	_check(CurveWall.control_points(junk).size() == 2 and CurveWall.samples(junk).size() < 2000, "bad handles in a file are skipped or pulled in")


func _test_planner() -> void:
	var h := _room()
	_wall(h, [[-3.0, 0.0], [3.0, 0.0]], false, {"thickness": 0.08})
	var pl := HolePlanner.new(h)
	_check(pl._object_room(Vector2(0.5, 0.0), Vector2i(0, 0)) < 0.0, "the planner sees the wall as solid")
	_check(pl._object_room(Vector2(0.5, 0.5), Vector2i(0, 0)) > 0.4, "and leaves room beside it")


## World of its own with the hole built in it.
func _build(h: HoleData) -> Node3D:
	var world := Node3D.new()
	root.add_child(world)
	HoleBuilder.build(h, world)
	await _frames(3)
	return world


func _ray_down(world: Node3D, x: float, z: float, mask := 0xFFFFFFFF) -> Dictionary:
	var q := PhysicsRayQueryParameters3D.create(Vector3(x, 5, z), Vector3(x, -5, z), mask)
	return world.get_world_3d().direct_space_state.intersect_ray(q)


func _test_follows_floor() -> void:
	# A wall drawn up the ramp tile: its top stays the same height above the
	# floor all the way.
	var h := HoleData.new()
	h.add_tile("ramp", 0, 0, 0, 0)
	var r0 := Vector2(0.6, 0.9)
	var r1 := Vector2(0.6, -2.9)
	_wall(h, [[r0.x, r0.y], [r1.x, r1.y]], false, {"height": 0.15})
	var world: Node3D = await _build(h)
	var lay := HoleLayout.new(h)
	var worst := 0.0
	var lift := 0.0
	for i in 9:
		var p := r0.lerp(r1, i / 8.0)
		var hit := _ray_down(world, p.x, p.y)
		var fl := lay.floor_at(p)
		if hit.is_empty() or is_nan(fl):
			worst = INF
			continue
		worst = maxf(worst, absf(hit.position.y - fl - 0.15))
		lift = maxf(lift, fl)
	_check(worst < 0.01 and lift > 0.3, "the wall's top follows the floor up the ramp (worst %.3f m off, climbs %.2f m)" % [worst, lift])
	world.queue_free()


func _ball(world: Node3D, at: Vector3) -> GolfBall:
	var b := GolfBall.new()
	b.out_of_bounds_y = -5.0
	world.add_child(b)
	b.place(at)
	await _frames(5)
	return b


func _test_bounce() -> void:
	var h := _room()
	_wall(h, [[-1.5, -1.0], [1.5, -1.0]])
	var world: Node3D = await _build(h)
	var b: GolfBall = await _ball(world, Vector3(0, 0, 0.0))
	b.putt(Vector3.FORWARD, 2.5)
	var hit_speed := 0.0
	var back := 0.0
	var prev_z := 0.5
	for i in 180:
		await physics_frame
		var v := b.linear_velocity
		if v.z < -0.05:
			hit_speed = -v.z
		elif v.z > 0.05 and back == 0.0:
			back = v.z
			break
		prev_z = b.global_position.z
	var ratio := back / maxf(hit_speed, 0.001)
	print("bounce: in %.2f m/s, out %.2f m/s (%.0f%%)" % [hit_speed, back, ratio * 100])
	_check(ratio > 0.5 and ratio < 0.8, "the ball comes back off a curved wall like a rail (%.0f%%, rails %.0f%%)" % [ratio * 100, BallPhysics.WALL_BOUNCE * 100])
	world.queue_free()


func _floor_gap(world: Node3D, p: Vector3) -> float:
	var hit := _ray_down(world, p.x, p.z, HoleBuilder.FLOOR_LAYER)
	return INF if hit.is_empty() else p.y - hit.position.y - GolfBall.RADIUS


func _test_ride() -> void:
	# A quarter circle of radius 1.5 m drawn with 7 handles, centre (1.5, 1.0):
	# from (0, 1) heading north it turns the ball east.
	var h := _room()
	var c := Vector2(1.5, 1.0)
	var r := 1.5
	var th := 0.08
	_wall(h, _arc_points(c, r, PI, PI * 1.5, 6), false, {"thickness": th})
	var world: Node3D = await _build(h)
	var face := r - th / 2
	for speed in [1.5, 3.0]:
		var b: GolfBall = await _ball(world, Vector3(c.x - face + GolfBall.RADIUS + 0.003, 0, 1.4))
		b.putt(Vector3.FORWARD, speed)
		var hop := 0.0
		var on_arc := 0
		var worst_drop := 0.0
		var prev: float = speed
		for i in 300:
			await physics_frame
			var p := b.global_position
			var s := b.linear_velocity.length()
			var rel := Vector2(p.x - c.x, p.z - c.y)
			if rel.x < 0.0 and rel.y < 0.0:
				on_arc += 1
				worst_drop = maxf(worst_drop, prev - s)
				hop = maxf(hop, _floor_gap(world, p))
			prev = s
			if p.x > c.x + 0.2 or b.at_rest:
				break
		var v := b.linear_velocity
		var heading := rad_to_deg(Vector3.RIGHT.angle_to(Vector3(v.x, 0, v.z)))
		print("ride %.1f m/s: %d frames on the curve, worst drop %.3f m/s, hop %.1f mm, leaves %.0f deg off east" % [speed, on_arc, worst_drop, hop * 1000, heading])
		_check(on_arc > 10 and hop < 0.004 and worst_drop < 0.15 * speed and heading < 25.0,
				"at %.1f m/s the ball rides round the curved wall and leaves heading east" % speed)
		b.queue_free()
	world.queue_free()


## A ball that comes down behind a wall, on the lip of floor left there, never
## stays: no putt would get it out (Casey, 2026-12-26, hole 12 of the forge).
func _test_lip() -> void:
	var h := HoleData.load_json("res://holes/forge/c5_12_bellows_row.json")
	var world: Node3D = await _build(h)
	var lay := HoleLayout.new(h)
	var layers := Sculpt.all(h)
	var balls: Array[GolfBall] = []
	var fell := [0]
	for o in h.objects:
		if not CurveWall.is_wall(o):
			continue
		var s := CurveWall.samples(o)
		for i in range(0, s.size(), 7):
			var t := (s[mini(i + 1, s.size() - 1)] - s[maxi(i - 1, 0)]).normalized()
			for side: Vector2 in [Vector2(-t.y, t.x), Vector2(t.y, -t.x)]:
				if not is_nan(CurveWall.floor_near(lay, layers, s[i] + side * 0.16, 0.0)):
					continue   # floor to play on
				var p := s[i] + side * (CurveWall.thickness_of(o) / 2.0 + 0.024)
				var b := GolfBall.new()
				b.out_of_bounds_y = -0.5
				world.add_child(b)
				b.place(Vector3(p.x, 0.1, p.y))
				b.fell_out.connect(func() -> void: fell[0] += 1, CONNECT_ONE_SHOT)
				b.set_meta("to", Vector3(-side.x, 0, -side.y))
				balls.append(b)
	await _frames(4)
	for b in balls:
		b.putt(b.get_meta("to"), 0.1)
	for i in 300:
		await physics_frame
		if fell[0] == balls.size():
			break
	_check(balls.size() > 50 and fell[0] == balls.size(), "no ball stays behind a wall (%d of %d dropped off)" % [fell[0], balls.size()])
	world.queue_free()


func _test_bench() -> void:
	WorkshopBase.AUTOSAVE = "user://test_curve_wall_autosave.json"
	WorkshopBase.AUTOSAVE_PATH = "user://test_curve_wall_autosave_path.txt"
	WorkshopBase.force_vr = true
	var h := HoleEdit.new().hole
	WorkshopBase.session = HoleEdit.new(h)
	var ws: Node = load("res://workshop.tscn").instantiate()
	root.add_child(ws)
	current_scene = ws
	await _frames(2)
	ws.pointer.global_transform = Transform3D(Basis.looking_at(Vector3.UP, Vector3.BACK), Vector3(0, 1.2, 0))
	var edit: HoleEdit = ws.edit
	var r: XRController3D = ws.right
	ws.left.global_transform = Transform3D(Basis.IDENTITY, Vector3(-3, 0.3, 2))
	ws.set_tool("wall")
	var on_model := func(p: Vector3) -> Vector3: return ws.content.to_global(p) + Vector3(0, 0.01, 0)
	var put := func(world: Vector3) -> void: r.global_transform = Transform3D(Basis.IDENTITY, world - Workshop.TIP_OFFSET)
	var n0 := edit.hole.objects.size()
	var undo0 := edit._undo.size()
	# Draw an S across the straight north of the tee.
	for i in 21:
		var z := lerpf(-1.0, -3.0, i / 20.0)
		put.call(on_model.call(Vector3(0.4 * sin(i / 20.0 * TAU), 0, z)))
		ws.fake_input[r.name] = {"trigger": 1.0}
		await _frames(2)
	ws.fake_input[r.name] = {}
	await _frames(3)
	_check(edit.hole.objects.size() == n0 + 1 and CurveWall.is_wall(edit.hole.objects[n0]), "a trigger drag with the Wall tool draws a curved wall")
	_check(edit._undo.size() == undo0 + 1, "one undo step")
	var o: Dictionary = edit.hole.objects[n0]
	var cp := CurveWall.control_points(o)
	_check(cp.size() >= 3 and ws.wall_index == n0, "it gets handles (%d) and becomes the current wall" % cp.size())
	_check(ws._wall_row.visible and ws._wall_label.text.begins_with("Wall:"), "the wall's settings show on the palette")
	_check(ws.wall_handles != null and ws.wall_handles.visible and ws.wall_handles.mesh != null, "its handles show on the model")
	# Drag the first handle 0.5 m east.
	var undo1 := edit._undo.size()
	put.call(on_model.call(Vector3(cp[0].x, 0, cp[0].y)))
	ws.fake_input[r.name] = {"trigger": 1.0}
	await _frames(2)
	put.call(on_model.call(Vector3(cp[0].x + 0.5, 0, cp[0].y)))
	await _frames(2)
	ws.fake_input[r.name] = {}
	await _frames(2)
	var moved := CurveWall.control_points(edit.hole.objects[n0])[0]
	_check(moved.distance_to(cp[0] + Vector2(0.5, 0)) < 0.02 and edit._undo.size() == undo1 + 1, "dragging a handle reshapes the wall in one undo step")
	var h0 := CurveWall.height_of(edit.hole.objects[n0])
	ws.adjust_wall("height", 0.05)
	_check(is_equal_approx(CurveWall.height_of(edit.hole.objects[n0]), h0 + 0.05), "Higher raises it")
	ws.adjust_wall("thickness", 0.02)
	_check(is_equal_approx(CurveWall.thickness_of(edit.hole.objects[n0]), CurveWall.DEFAULT_THICKNESS + 0.02), "Thicker thickens it")
	ws.adjust_wall("loop")
	_check(CurveWall.is_closed(edit.hole.objects[n0]), "Loop joins its ends")
	# Bank: flat -> banked inwards -> the other side -> flat.
	var auto := CurveWall.auto_bank_side(edit.hole.objects[n0])
	ws.adjust_wall("bank")
	var o_b: Dictionary = edit.hole.objects[n0]
	_check(CurveWall.bank_side(o_b) == auto and ws._wall_label.text.begins_with("Banked:") and ws._wall_bank_button.text == "Flip", "Bank banks the wall towards the middle of its turn")
	var bh := CurveWall.bank_height_of(o_b)
	ws.adjust_wall("height", 0.05)
	_check(is_equal_approx(CurveWall.bank_height_of(edit.hole.objects[n0]), bh + 0.05) and CurveWall.height_of(edit.hole.objects[n0]) >= bh + 0.05 + CurveWall.BANK_LIP - 1e-4,
			"on a banked wall Higher raises the bank and the wall stays above it")
	await _frames(2)
	ws._show_page("Tiles")
	await _frames(1)
	var need_b: Vector2 = ws._ui.get_combined_minimum_size()
	_check(need_b.x <= Workshop.PALETTE_SIZE.x and need_b.y <= Workshop.PALETTE_SIZE.y, "the palette still fits with the banked wall row (needs %s)" % need_b)
	ws.adjust_wall("bank")
	_check(CurveWall.bank_side(edit.hole.objects[n0]) == -auto, "pressed again it banks the other side")
	ws.adjust_wall("bank")
	_check(CurveWall.bank_side(edit.hole.objects[n0]) == 0 and ws._wall_label.text.begins_with("Wall:"), "and once more it is a flat wall again")
	# Every page with the wall row showing still fits the panel.
	ws._show_page("Tiles")
	await _frames(1)
	var need: Vector2 = ws._ui.get_combined_minimum_size()
	_check(need.x <= Workshop.PALETTE_SIZE.x and need.y <= Workshop.PALETTE_SIZE.y, "the palette still fits with the wall row (needs %s)" % need)
	ws.adjust_wall("delete")
	_check(edit.hole.objects.size() == n0 and ws.wall_index == -1, "Delete removes the wall")
	ws.queue_free()
	WorkshopBase.force_vr = false
	WorkshopBase.session = null


# --- Banked curves -------------------------------------------------------------

## A quarter circle of radius r round c (from west of c to north of c), so a
## ball rolling north along its inside turns east. Banked towards c.
func _bank_hole(c: Vector2, r: float, extra := {}) -> HoleData:
	var h := _room()
	var p := {"bank": 0}
	p.merge(extra, true)
	var o := _wall(h, _arc_points(c, r, PI, PI * 1.5, 8), false, p)
	if int(extra.get("bank", 0)) == 0:
		o.params.bank = CurveWall.auto_bank_side(o)
	return h


func _test_bank_shape() -> void:
	var c := Vector2(2.0, 1.5)
	var h := _bank_hole(c, 2.4)
	var o: Dictionary = h.objects[0]
	# Drawn from west to north, the arc turns right (clockwise seen from
	# above): the middle of the turn is c, on the wall's right.
	var s := CurveWall.samples(o, 0.1)
	var mid := s[s.size() / 2]
	var t := (s[s.size() / 2 + 1] - s[s.size() / 2 - 1]).normalized()
	var towards := Vector2(-t.y, t.x) * CurveWall.bank_side(o)
	_check(towards.dot(c - mid) > 0.0, "a turn banks towards its middle (side %d)" % CurveWall.bank_side(o))
	_check(CurveWall.height_of(o) >= CurveWall.BANK_HEIGHT + CurveWall.BANK_LIP - 1e-4, "the wall stands above the bank (%.2f m)" % CurveWall.height_of(o))
	# A tight turn narrows the bank instead of folding it.
	var w := CurveWall._bank_widths(CurveWall.spline(PackedVector2Array([Vector2(0, 0), Vector2(0.3, -0.3), Vector2(0, -0.6)]), false, 0.04), false, -1, 0.6, 0.04)
	var narrowest := 1.0
	for x in w:
		narrowest = minf(narrowest, x)
	_check(narrowest < 0.4, "a bank on the inside of a tight turn gets narrower (%.2f m)" % narrowest)


func _test_bank_ride() -> void:
	var c := Vector2(1.5, 1.2)
	var r := 1.6
	var h := _bank_hole(c, r)
	var world: Node3D = await _build(h)
	var o: Dictionary = h.objects[0]
	var face := r - CurveWall.thickness_of(o) / 2.0
	var w := CurveWall.bank_width_of(o)
	var hb := CurveWall.bank_height_of(o)
	# Profile in the middle of the turn (45 degrees round): low at the foot,
	# high at the wall.
	var dir := Vector2(-1, -1).normalized()
	var foot := c + dir * (face - w + 0.02)
	var top := c + dir * (face - 0.02)
	var hf := _ray_down(world, foot.x, foot.y)
	var ht := _ray_down(world, top.x, top.y)
	var fy: float = hf.position.y if not hf.is_empty() else INF
	var ty: float = ht.position.y if not ht.is_empty() else -INF
	print("bank: foot %.3f m, near the wall %.3f m (bank %.2f m)" % [fy, ty, hb])
	_check(fy < 0.01 and ty > hb * 0.6, "the bank rises from the floor to the wall")
	for speed in [1.5, 3.0, 4.5]:
		# Rolling north, a little in from the bank's foot.
		var start := Vector3(c.x - (face - w) + 0.15, 0, c.y + 0.6)
		var b: GolfBall = await _ball(world, start)
		b.putt(Vector3.FORWARD, speed)
		var climb := 0.0
		var hop := 0.0
		var escaped := false
		var prev_y := b.global_position.y
		for i in 400:
			await physics_frame
			var p := b.global_position
			climb = maxf(climb, p.y - start.y)
			var rel := Vector2(p.x - c.x, p.z - c.y)
			if rel.length() > face + 0.05:
				escaped = true
			if p.y > CurveWall.height_of(o) + 0.1:
				escaped = true
			var under := _ray_down(world, p.x, p.z)
			if not under.is_empty():
				hop = maxf(hop, p.y - under.position.y - GolfBall.RADIUS)
			prev_y = p.y
			if p.x > c.x + 0.2 or b.at_rest:
				break
		var v := b.linear_velocity
		var heading := rad_to_deg(Vector3.RIGHT.angle_to(Vector3(v.x, 0, v.z)))
		var got_round := b.global_position.x > c.x + 0.2
		print("  (flat roll-out %.1f m)" % BallPhysics.roll_distance(speed))
		print("bank ride %.1f m/s: climbs %.0f mm, hop %.1f mm, round %s, leaves %.0f deg off east, %.2f m/s" % [speed, climb * 1000, hop * 1000, got_round, heading, v.length()])
		if speed >= 3.0:
			_check(got_round and not escaped and climb > 0.02 and heading < 40.0 and hop < 0.01,
					"at %.1f m/s the ball rides up the bank and round the turn" % speed)
		else:
			_check(not escaped and hop < 0.01, "at %.1f m/s the ball stays on the bank without hopping" % speed)
		b.queue_free()
	world.queue_free()


# --- Round floor edges ---------------------------------------------------------

## Floor and rails behind a banked U-turn whose ends meet the side rails are
## left out (Casey, 2026-12-17: the Longship's bend still showed the room's
## corners and rails behind it); a flat wall, or a banked one standing free
## in a room, cuts nothing.
func _test_bank_cut() -> void:
	var pts := [[-2.75, 1.0]]
	pts.append_array(_arc_points(Vector2(0, -0.2), 2.75, PI, TAU, 12))
	pts.append([2.75, 1.0])
	var h := _room()
	var o := _wall(h, pts, false, {"bank": 0})
	var flat := HoleBuilder.bank_cuts(h)
	o.params.bank = CurveWall.auto_bank_side(o)
	var banks := HoleBuilder.bank_cuts(h)
	_check(flat.is_empty() and banks.size() == 1, "a banked turn has floor behind it, a flat wall none")
	_check(HoleBuilder.bank_cuts(_bank_hole(Vector2(1.5, 1.2), 1.6)).is_empty(), "a banked turn standing free in a room cuts nothing")
	var world := await _build(h)
	var floor_at := func(x: float, z: float) -> bool: return not _ray_down(world, x, z, HoleBuilder.FLOOR_LAYER).is_empty()
	_check(not floor_at.call(-2.75, -2.75) and not floor_at.call(2.75, -2.75), "no floor in the corners behind the turn")
	var kept := []
	for p in [Vector2(0, -1.5), Vector2(-2.0, -0.6), Vector2(-2.75, 2.5), Vector2(0, 2.5)]:
		if floor_at.call(p.x, p.y):
			kept.append(p)
	_check(kept.size() == 4, "floor kept inside the turn and in front of it (%s)" % [kept])
	_check(HoleBuilder.rail_behind_bank(Vector2i(0, -1), Vector2(-1, -2.9), Vector2(1, -2.9), 0, banks)
			and HoleBuilder.rail_behind_bank(Vector2i(-1, 0), Vector2(-2.9, -1), Vector2(-2.9, 1), 0, banks),
			"the back rail and the side rails beside the run-in are left out")
	_check(not HoleBuilder.rail_behind_bank(Vector2i(-1, 1), Vector2(-2.9, 1), Vector2(-2.9, 3), 0, banks)
			and not HoleBuilder.rail_behind_bank(Vector2i(0, 1), Vector2(-1, 2.9), Vector2(1, 2.9), 0, banks), "rails in front of the turn stay")
	world.queue_free()
	# The pieces whose bend ends against the rails half way down a lane: the
	# outline turns in there, and the ball fell through the whole floor (2026-12-24).
	for piece in ["bobsled_bend", "hairpin"]:
		var d: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://setpieces/neutral/%s.json" % piece))
		var ph := HoleData.from_dict(d.hole)
		var pw := await _build(ph)
		var bare := []
		for t in ph.tiles:
			var c := Vector2(t.x, t.z) * TileCatalog.CELL
			if _ray_down(pw, c.x + 0.1, c.y + 0.1, HoleBuilder.FLOOR_LAYER).is_empty():
				bare.append(c)
		_check(bare.is_empty(), "%s has its floor (none at %s)" % [piece, bare])
		pw.queue_free()

func _circle(c: Vector2, r: float, n := 48) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in n:
		var a := TAU * i / n
		out.append(c + Vector2(cos(a), sin(a)) * r)
	return out


## Blank hole (tee, straight, cup) plus a round pad of small floor east of it.
func _pad(h_m: float, r := 1.0) -> HoleEdit:
	var ed := HoleEdit.new()
	var undo0 := ed._undo.size()
	var n := ed.fill_shape(_circle(Vector2(5, -1), r), h_m, false, 0, true)
	_check(n > 0 and ed._undo.size() == undo0 + 1, "a round fill is one undo step (%d squares)" % n)
	return ed


func _test_round_fill() -> void:
	var ed := _pad(0.1)
	var edges := 0
	for o in ed.hole.objects:
		if CurveWall.is_edge(o):
			edges += 1
	_check(edges == 1 and ed.last_fill_note == "", "Fill with round edges adds one round edge along the outline")
	var sc := Sculpt.new(ed.hole, 0)
	var c := Vector2(5, -1)
	var inside := 0
	var outside := 0
	var clipped_spots := 0
	for i in 64:
		var dir := Vector2.from_angle(TAU * i / 64)
		if not is_nan(sc.height_at(c + dir * 0.96)):
			inside += 1
		var out_p := c + dir * 1.04
		if sc.has(Sculpt.fine_of(out_p)):
			clipped_spots += 1
			if is_nan(sc.height_at(out_p)):
				outside += 1
	_check(inside == 64, "floor reaches the curve all the way round (%d of 64 spots at 0.96 m)" % inside)
	_check(clipped_spots > 10 and outside == clipped_spots, "just past the curve there is no floor even inside a square (%d of %d)" % [outside, clipped_spots])
	var o := ed.hole.objects[ed.hole.objects.size() - 1]
	_check(ed.object_near(c + Vector2(1, 0), 0.2) != ed.hole.objects.size() - 1 and ed.object_near(c + Vector2(1, 0), 0.2, true) == ed.hole.objects.size() - 1,
		"erasing and carrying skip round edges; the Wall tool finds them")
	# Moving a handle moves the cut.
	var k0 := CurveWall.control_points(o)
	var east := 0
	for k in k0.size():
		if k0[k].x > k0[east].x:
			east = k
	ed.set_curve_point(ed.hole.objects.size() - 1, east, k0[east] - Vector2(0.3, 0))
	var sc2 := Sculpt.new(ed.hole, 0)
	_check(is_nan(sc2.height_at(c + Vector2(0.9, 0))) and not is_nan(sc2.height_at(c + Vector2(0.6, 0))), "pulling a handle in cuts the floor back with it")
	# The stepped fallback: a round fill over existing floor would cut it.
	var n := ed.fill_shape(_circle(Vector2(5.5, -1), 1.0), 0.1, false, 0, true)
	_check(n > 0 and ed.last_fill_note != "", "a round fill over existing floor falls back to stepped edges and says why")
	var back := HoleData.from_dict(JSON.parse_string(JSON.stringify(ed.hole.to_dict())))
	_check(Sculpt.new(back, 0).is_clipped(Sculpt.fine_of(c + Vector2(0, 0.99))), "round edges survive saving and loading")


func _test_round_edge_physics() -> void:
	var ed := _pad(0.3, 1.2)
	var world: Node3D = await _build(ed.hole)
	var c := Vector2(5, -1)
	# The floor's top follows the curve: hit at 1.15 m, miss (lower) at 1.25 m.
	var good := 0
	for i in 16:
		var dir := Vector2.from_angle(TAU * i / 16 + 0.1)
		var a := _ray_down(world, c.x + dir.x * 1.15, c.y + dir.y * 1.15, HoleBuilder.FLOOR_LAYER)
		var b := _ray_down(world, c.x + dir.x * 1.25, c.y + dir.y * 1.25, HoleBuilder.FLOOR_LAYER)
		if not a.is_empty() and absf(a.position.y - 0.3) < 0.01 and (b.is_empty() or b.position.y < 0.2):
			good += 1
	_check(good == 16, "the built floor ends on the curve (%d of 16 directions)" % good)
	# Roll a ball off the pad at an angle: it rolls smoothly over the cut
	# squares and leaves the floor at the curve, not at a square's side.
	var dir := Vector2.from_angle(0.6)
	var b: GolfBall = await _ball(world, Vector3(c.x, 0.32, c.y))
	b.putt(Vector3(dir.x, 0, dir.y), 1.6)
	var left_at := -1.0
	var hop := 0.0
	for i in 240:
		await physics_frame
		var p := b.global_position
		var r := Vector2(p.x, p.z).distance_to(c)
		if p.y < 0.3 + GolfBall.RADIUS - 0.01 and left_at < 0.0:
			left_at = r
			break
		if r > 0.4 and r < 1.1:   # past the first bounce from being set down
			hop = maxf(hop, p.y - (0.3 + GolfBall.RADIUS))
	print("round pad: left the floor %.3f m out, worst hop %.1f mm" % [left_at, hop * 1000])
	_check(left_at > 1.15 and left_at < 1.32 and hop < 0.003, "the ball rolls over the cut squares and drops off at the curve")
	world.queue_free()


## Mirroring a selection of round-edged small floor in place, after the
## edit's square lookup was used (the builder's cursor uses it all the time):
## it used to look the copy up in the stale lookup and stop on an error.
func _test_mirror_round_floor() -> void:
	var ed := _room_edit()
	ed.fill_shape(_circle(Vector2(0.2, -0.4), 0.7), 0.3, false, 0, true)
	var before := {}
	for q in ed.hole.sculpt:
		before[Vector2i(q.x, q.z)] = true
	var edge0 := CurveWall.control_points(ed.hole.objects.filter(func(o): return CurveWall.is_edge(o))[0])
	ed.square_index(Vector2i(0, 0))   # builds the lookup
	var sel := ed.select_box(Vector2i(0, -1), Vector2i(0, 0))
	var n0 := ed.hole.sculpt.size()
	_check(ed.mirror_selection(sel), "round floor mirrors in place")
	# The selection spans cell x 0 (x -1..1 m), so x -> -x.
	var same := ed.hole.sculpt.size() == n0
	for q in ed.hole.sculpt:
		if not before.has(Vector2i(-int(q.x) - 1, int(q.z))):
			same = false
	var edges := ed.hole.objects.filter(func(o): return CurveWall.is_edge(o))
	var edge1 := CurveWall.control_points(edges[0]) if edges.size() == 1 else PackedVector2Array()
	var flipped := edge1.size() == edge0.size()
	for i in edge1.size():
		flipped = flipped and edge1[i].distance_to(Vector2(-edge0[i].x, edge0[i].y)) < 0.01
	_check(same, "every square lands flipped, none lost or doubled (%d -> %d)" % [n0, ed.hole.sculpt.size()])
	_check(flipped, "the round edge flips with them")
	_check(ed.undo() and ed.hole.sculpt.size() == n0, "one undo puts it back")


## A copy with no tiles in it goes down on the 0.25 m small floor grid
## (Casey, 2026-12-09: draw half a shape, copy, mirror and put it right next
## to the other half). Half an oval on open ground west of the room with its
## flat side at x = -5.25 m, which is not on the 2 m grid, mirrored and
## stamped against itself.
func _test_fine_paste() -> void:
	WorkshopBase.AUTOSAVE = "user://test_curve_wall_autosave.json"
	WorkshopBase.AUTOSAVE_PATH = "user://test_curve_wall_autosave_path.txt"
	WorkshopBase.force_vr = true
	var ed := _room_edit()
	var half := PackedVector2Array()
	for i in 25:
		var a := -PI / 2 + PI * i / 24.0
		half.append(Vector2(-5.25 - cos(a) * 0.75, -0.5 + sin(a) * 0.6))
	ed.fill_shape(half, 0.2, false, 0, true)
	var orig := {}
	for q in ed.hole.sculpt:
		orig[Vector2i(q.x, q.z)] = true
	var n0 := ed.hole.sculpt.size()
	WorkshopBase.session = ed
	var ws: Node = load("res://workshop.tscn").instantiate()
	root.add_child(ws)
	current_scene = ws
	await _frames(2)
	ws.set_selection(Vector2i(-3, -1), Vector2i(-3, 0))
	_check(ws.copy_selection() and ws.mirror(), "a small floor half is copied and mirrored")
	# Mirrored about its anchor cell's middle (x = -6 m), the copy spans
	# x -0.75..0.05 from there; it belongs at -5.25..-4.45, so 4.5 m east of
	# the origin (18 squares), and 2 m north (the anchor cell is z -1).
	var at := Vector3((-18 + 0.25) * Sculpt.Q, 0, (-8 + 0.25) * Sculpt.Q)
	ws.show_cursor(ws.content.to_global(at))
	_check(ws.ghost.visible and ws.ghost.position.distance_to(Vector3(-4.5, 0, -2.0)) < 1e-4, "the ghost follows on the 0.25 m grid (%s)" % ws.ghost.position)
	_check(ws.stamp_at(at), "it stamps down off the 2 m grid")
	var paired := ed.hole.sculpt.size() == n0 * 2
	for c in orig:
		var mate := Vector2i(-c.x - 43, c.y)   # mirrored about x = -5.25 m (fine line -21)
		paired = paired and ed.square_index(mate) >= 0
	_check(paired, "every square of the half has its mirror image right against it (%d -> %d squares)" % [n0, ed.hole.sculpt.size()])
	var edges := ed.hole.objects.filter(func(o): return CurveWall.is_edge(o))
	var flush := edges.size() == 2
	if flush:
		var a0 := CurveWall.control_points(edges[0])
		var a1 := CurveWall.control_points(edges[1])
		for i in a0.size():
			flush = flush and a1[i].distance_to(Vector2(-10.5 - a0[i].x, a0[i].y)) < 0.01
	_check(flush, "the round edge comes down mirrored on the same line")
	# The two halves' edges cross each other's squares near the ends of the
	# seam: those squares keep what lies inside either edge, so the floor
	# runs across the seam right to its ends (they used to be cut to slivers).
	var sc: Sculpt = ed.get_layers()[0]
	var gaps := 0
	for z in [-1.0, -0.8, -0.5, -0.2, 0.0]:
		for x in [-5.3, -5.2]:
			if is_nan(sc.height_at(Vector2(x, z))):
				gaps += 1
	_check(gaps == 0, "the floor runs across the seam right to its ends (%d gaps)" % gaps)
	# A copy with a tile in it still snaps to whole cells.
	ws.cancel_carry()
	ws.set_selection(Vector2i(0, 0), Vector2i(0, 0))
	ws.copy_selection()
	ws.show_cursor(ws.content.to_global(Vector3(-5.3, 0, -0.6)))
	_check(ws.ghost.position.distance_to(Vector3(-6.0, 0, 0.0)) < 1e-4, "a copy with tiles still snaps to the 2 m grid (%s)" % ws.ghost.position)
	ws.queue_free()
	WorkshopBase.force_vr = false
	WorkshopBase.session = null


func _test_round_planner() -> void:
	var ed := _pad(0.0, 1.2)
	var pl := HolePlanner.new(ed.hole)
	var c := Vector2(5, -1)
	var near_edge := false
	for e in pl._sculpt_edges.get(Vector2i(roundi(c.x / 2), roundi(c.y / 2)), []):
		if e.kind == "drop" and (e.a as Vector2).distance_to(c) > 1.1 and (e.a as Vector2).distance_to(c) < 1.25:
			near_edge = true
	_check(near_edge, "the planner sees the round edge as a drop along the curve")


# --- Raise brush and ramp ----------------------------------------------------------

## A 3 x 3 plaza room (flat tile floor at 0) in a HoleEdit.
func _room_edit() -> HoleEdit:
	var h := _room()
	h.add_tile("tee", 0, 0, 2)
	return HoleEdit.new(h)


func _test_raise() -> void:
	var ed := _room_edit()
	ed.begin_stroke()
	for i in 20:
		ed.raise_step(Vector2(0.5, 0.5), 1.0, 0.01)
	ed.end_stroke()
	var sc := Sculpt.new(ed.hole, 0)
	var top := sc.height_at(Vector2(0.5, 0.5))
	var rim := sc.height_at(Vector2(1.45, 0.5))
	_check(ed.hole.sculpt.size() > 40, "brushing a tile lays small floor over it (%d squares)" % ed.hole.sculpt.size())
	_check(absf(top - 0.2) < 0.02 and rim < 0.01, "the middle rises most, the rim of the brush stays on the floor (%.3f, %.3f)" % [top, rim])
	_check(ed._undo.size() == 1, "one undo step per stroke")
	ed.begin_stroke()
	for i in 60:
		ed.raise_step(Vector2(0.5, 0.5), 1.0, -0.01)
	ed.end_stroke()
	sc = Sculpt.new(ed.hole, 0)
	_check(absf(sc.height_at(Vector2(0.5, 0.5))) < 1e-4, "lowering stops at the tile floor (small floor never digs into a tile)")
	# Off the tiles the brush only shapes small floor that is there.
	var ed2 := _room_edit()
	_check(not ed2.raise_step(Vector2(20, 20), 1.0, 0.05), "nothing to raise off the floor")


func _test_ramp() -> void:
	var ed := _room_edit()
	# A plateau 0.4 m up in the north of the room, then a ramp up to it.
	var block: Array[Vector2i] = []
	for x in range(-8, 8):
		for z in range(-12, -8):
			block.append(Vector2i(x, z))
	ed.paint_squares(block, 0.4)
	_check(ed.ramp(Vector2(0, 1.0), Vector2(0, -2.0), 0.0, 0.4, 1.0), "the ramp is laid")
	var sc := Sculpt.new(ed.hole, 0)
	var mid := sc.height_at(Vector2(0, -0.5))
	var even := true
	for i in 7:
		var z := lerpf(0.9, -1.9, i / 6.0)
		var want := lerpf(0.0, 0.4, (1.0 - z) / 3.0)
		even = even and absf(sc.height_at(Vector2(0.1, z)) - want) < 0.02
	_check(even and absf(mid - 0.2) < 0.02, "the floor climbs evenly from one end to the other (%.3f halfway)" % mid)
	_check(is_nan(sc.height_at(Vector2(1.2, -0.5))) or sc.height_at(Vector2(1.2, -0.5)) < 0.01, "only the strip is sloped")
	var lay := HoleLayout.new(ed.hole)
	_check(HoleValidator.check(ed.hole, false).ok and lay.floor_at(Vector2(0, -2.1)) > 0.39, "the top meets the plateau")


func _test_raise_bench() -> void:
	WorkshopBase.force_vr = true
	WorkshopBase.session = _room_edit()
	var ws: Node = load("res://workshop.tscn").instantiate()
	root.add_child(ws)
	current_scene = ws
	await _frames(2)
	ws.pointer.global_transform = Transform3D(Basis.looking_at(Vector3.UP, Vector3.BACK), Vector3(0, 1.2, 0))
	ws.left.global_transform = Transform3D(Basis.IDENTITY, Vector3(-3, 0.3, 2))
	var r: XRController3D = ws.right
	ws.set_tool("raise")
	_check(ws._raise_row.visible, "the Raise / Lower row shows with the Raise tool")
	r.global_transform = Transform3D(Basis.IDENTITY, ws.content.to_global(Vector3(0, 0, 0)) + Vector3(0, 0.01, 0) - Workshop.TIP_OFFSET)
	ws.fake_input[r.name] = {"trigger": 1.0}
	for i in 40:
		await process_frame
	ws.fake_input[r.name] = {}
	await _frames(2)
	var h: float = ws.edit.get_layout().floor_at(Vector2(0, 0))
	_check(h > 0.005, "holding the trigger with the Raise tool raises the floor (%.3f m)" % h)
	_check(ws.edit._undo.size() == 1, "one undo step")
	ws.queue_free()
	WorkshopBase.force_vr = false
	WorkshopBase.session = null
