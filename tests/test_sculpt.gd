extends SceneTree
## The sculpt layer: small 0.25 m floor squares, how they join tiles and each
## other, their thin rails, saving, and the ball rolling over them.
##   godot --headless --fixed-fps 90 --path . -s res://tests/test_sculpt.gd

var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_test_joins()
	_test_path_and_save()
	_test_slopes()
	_test_planner()
	_test_brushes()
	_test_dressing()
	_test_seams()
	_test_free_smooth()
	_test_shapes()
	_test_half_squares()
	_test_sliver()
	await _test_build_and_roll()
	await _test_hump_roll()
	await _test_half_square_roll()
	await _test_bridge()
	print("\n%s (%d failure%s)" % ["PASS" if failures == 0 else "FAIL", failures, "" if failures == 1 else "s"])
	quit(1 if failures else 0)


func _check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		failures += 1


## A round-edge sliver with a nearly straight corner, 200 m out (Serpent's
## Back in a chapter run, 2026-12-10): Geometry2D alone gives no triangles,
## which left an empty mesh surface and broke the build's merge.
func _test_sliver() -> void:
	var poly := PackedVector2Array([Vector2(42.0037, -210.9739), Vector2(42.0, -210.9703), Vector2(42.0, -211.0), Vector2(42.02968, -211.0)])
	var tri := Sculpt._triangulate(poly)
	_check(tri.size() >= 3 and tri.size() % 3 == 0, "a near-degenerate clipped square still gets triangles (%d indices)" % tri.size())
	var sq := Sculpt._triangulate(PackedVector2Array([Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)]))
	_check(sq.size() == 6, "a plain square is two triangles")


func _socket(h: HoleData, cell: Vector2i, d: String) -> Dictionary:
	for s in HoleLayout.new(h).sockets:
		if s.cell.x == cell.x and s.cell.z == cell.y and s.d == d:
			return s
	return {}


## Fine squares in a rectangle (fine coordinates, inclusive).
func _rect(x0: int, z0: int, x1: int, z1: int) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for z in range(z0, z1 + 1):
		for x in range(x0, x1 + 1):
			out.append(Vector2i(x, z))
	return out


func _test_joins() -> void:
	_check(Sculpt.fine_of(Vector2(-1.0, 0.99)) == Vector2i(-4, 3) and Sculpt.cell_of_fine(Vector2i(-4, 3)) == Vector2i(0, 0) and Sculpt.cell_of_fine(Vector2i(4, 0)) == Vector2i(1, 0), "fine grid lines up with the tile cells")
	var ed := HoleEdit.new()
	ed.place_tile("plaza", 1, 0, 0)
	# Fill the 8 squares beyond the plaza's east edge, then a 2-square lane on.
	_check(ed.paint_squares(_rect(12, -4, 12, 3), 0.0), "paints squares")
	_check(not ed.paint_squares(_rect(12, -4, 12, 3), 0.0), "painting the same again changes nothing")
	ed.paint_squares(_rect(13, -1, 20, 0), 0.0)
	var layout := HoleLayout.new(ed.hole)
	_check(ed.edge_railed(1, 0, "e") == false, "a tile side filled by squares at its height joins them (no rail)")
	var sc := Sculpt.new(ed.hole)
	_check(sc.edge_kind(Vector2i(12, 0), "w", layout) == "tile", "the square joins the tile floor")
	_check(sc.edge_kind(Vector2i(13, 0), "w", layout) == "square", "squares join each other")
	_check(sc.edge_kind(Vector2i(14, 0), "s", layout) == "open" and sc.edge_kind(Vector2i(20, 0), "e", layout) == "open", "squares have no rails by default (outside edges are drops)")
	_check(sc.rails(layout).is_empty(), "so nothing is built")
	_check(ed.rail_outline(_rect(13, -1, 20, 0)) == 18, "rail the lane's outline by hand")
	sc = Sculpt.new(ed.hole)
	layout = HoleLayout.new(ed.hole)
	_check(sc.edge_kind(Vector2i(14, 0), "s", layout) == "rail" and sc.edge_kind(Vector2i(13, 0), "w", layout) == "square", "placed rails, joins untouched")
	var rails := sc.rails(layout)
	var long := 0
	for r in rails:
		if (r.a as Vector3).distance_to(r.b) > 1.9:
			long += 1
	_check(long == 2, "the lane's side rails merge into long runs (%d rails)" % rails.size())
	ed.paint_squares(_rect(16, -1, 16, 0), 0.25)
	sc = Sculpt.new(ed.hole)
	_check(sc.edge_kind(Vector2i(15, 0), "e", HoleLayout.new(ed.hole)) == "open", "a step between squares has no rail by default")
	ed.undo()
	_check(ed.erase_squares(_rect(12, 0, 12, 0)), "erase a square beside the tile")
	var sock := _socket(ed.hole, Vector2i(1, 0), "e")
	_check(not sock.wall and sock.get("gaps", []) == [Vector2i(4, 5)], "the tile keeps a rail only across the gap (%s)" % [sock.get("gaps")])
	ed.erase_squares(_rect(12, -4, 12, 3))
	_check(ed.edge_railed(1, 0, "e") == true, "with no squares left the whole rail is back")
	ed.undo()
	ed.undo()
	_check(ed.edge_railed(1, 0, "e") == false and _socket(ed.hole, Vector2i(1, 0), "e").get("gaps", []).is_empty(), "undo")
	# Rails by hand on squares.
	_check(ed.toggle_fine_edge(Vector2i(20, 0), "e") and ed.fine_edge_railed(Vector2i(20, 0), "e") == false, "a placed rail toggles off")
	_check(HoleLayout.new(ed.hole).open_drop_edges().is_empty(), "(open square edges are not tile drop edges)")
	_check(ed.toggle_fine_edge(Vector2i(20, 0), "e") and ed.fine_edge_railed(Vector2i(20, 0), "e") == true, "and back on")
	_check(not ed.set_fine_rail(Vector2i(20, 0), "e", true), "placing a rail that is there changes nothing")
	_check(ed.set_fine_rail(Vector2i(15, 0), "e", true) and ed.fine_edge_railed(Vector2i(16, 0), "w") == true, "a rail between two joined squares (seen from both)")
	_check(Sculpt.new(ed.hole).edge_kind(Vector2i(16, 0), "w", HoleLayout.new(ed.hole)) == "rail", "it splits the join")
	_check(ed.set_fine_rail(Vector2i(16, 0), "w", false) and ed.fine_edge_railed(Vector2i(15, 0), "e") == false, "removed from the other side")
	# Strokes group into one undo step.
	var before := ed.hole.sculpt.size()
	ed.begin_stroke()
	ed.paint_squares(_rect(30, 0, 30, 0), 0.0)
	ed.paint_squares(_rect(31, 0, 31, 0), 0.0)
	ed.end_stroke()
	ed.undo()
	_check(ed.hole.sculpt.size() == before, "one trigger stroke is one undo step")
	_check(HoleEdit.suggest_par(ed.hole) >= 2, "suggested par works on holes with small floor")


## The tee and cup joined only by a narrow lane of squares.
func _lane_hole() -> HoleData:
	var ed := HoleEdit.new(HoleData.new())
	ed.hole.id = "lane"
	ed.hole.par = 3
	ed.place_tile("tee", 0, 0, 0)
	ed.place_tile("room_cup", 0, 0, -2)
	# A 1 m lane through cell -1: the tee and cup keep rails either side of
	# it; the lane gets a rail on its east side by hand, its west side is open.
	ed.paint_squares(_rect(-2, -12, 1, -5), 0.0)
	for z in range(-12, -4):
		ed.set_fine_rail(Vector2i(1, z), "e", true)
	return ed.hole


func _test_path_and_save() -> void:
	var h := _lane_hole()
	var report := HoleValidator.check(h)
	_check(report.ok, "a lane of squares joins the tee to the cup %s" % [report.errors])
	_check(HoleLayout.new(h).open_drop_edges().is_empty() and report.warnings.is_empty(), "no open drops where the lane leaves the tee and meets the cup %s" % [report.warnings])
	var tee_n := _socket(h, Vector2i(0, 0), "n")
	_check(tee_n.get("gaps", []) == [Vector2i(0, 2), Vector2i(6, 8)], "the tee keeps rails beside the lane (%s)" % [tee_n.get("gaps")])
	var bare := h.duplicate_hole()
	bare.sculpt.clear()
	_check(not HoleValidator.check(bare).ok, "without the squares there is no path")
	var back := HoleData.from_json(h.to_json())
	_check(back.sculpt.size() == h.sculpt.size() and back.to_dict() == h.to_dict(), "squares round trip through JSON")
	var bad := h.to_dict()
	bad.sculpt = [{"x": 0, "z": 0, "h": [0, 0, 0]}, {"x": 1, "z": 0, "h": [0, 0, 0, 999]}, {"x": 2, "z": 0, "h": [0, 0, 0, 0]}, {"x": 2, "z": 0, "h": [0, 0, 0, 0]}]
	var loaded := HoleData.from_dict(bad)
	_check(loaded.sculpt.size() == 1 and loaded.load_warnings.size() == 3, "bad squares are skipped with warnings")
	_check(HoleData.from_dict({"format": HoleData.FORMAT, "version": 2, "tiles": []}) != null, "version 2 files still load")


func _test_build_and_roll() -> void:
	var h := _lane_hole()
	var main: Node = load("res://main.tscn").instantiate()
	main.hole_data = h
	root.add_child(main)
	for i in 10:
		await physics_frame
	var space: PhysicsDirectSpaceState3D = main.get_world_3d().direct_space_state
	var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(-0.1, 1, -2.0), Vector3(-0.1, -1, -2.0), HoleBuilder.FLOOR_LAYER))
	_check(not hit.is_empty() and absf(hit.position.y) < 0.002, "the lane is solid floor at height 0")
	var miss := space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(0.7, 1, -2.0), Vector3(0.7, -1, -2.0), HoleBuilder.FLOOR_LAYER))
	_check(miss.is_empty(), "no floor beside the lane")
	# Straight up the lane from the tee into the cup.
	main.ball.place(h.tee + Vector3(-0.1, 0, 0))
	for i in 4:
		await physics_frame
	main.take_putt(Vector3.FORWARD, BallPhysics.speed_for_distance(3.60))
	var max_y := 0.0
	for i in 600:
		await physics_frame
		max_y = maxf(max_y, main.ball.global_position.y)
		if main.is_holed or main.ball.at_rest:
			break
	_check(main.ball.global_position.z < -1.5, "the ball rolls from the tee onto the squares and along (z %.2f)" % main.ball.global_position.z)
	_check(max_y < GolfBall.RADIUS + 0.004, "no hop at the tile/square seam (%.4f m)" % (max_y - GolfBall.RADIUS))
	# Into the lane's side rail at an angle: it bounces back in, not off.
	main.ball.place(Vector3(-0.1, 0, -1.8))
	for i in 4:
		await physics_frame
	main.strokes = 0
	main.take_putt(Vector3(1, 0, -0.3).normalized(), BallPhysics.speed_for_distance(1.13))
	var bounced := false
	for i in 400:
		await physics_frame
		if main.ball.linear_velocity.x < -0.1:
			bounced = true
		if main.ball.at_rest:
			break
	var bx: float = main.ball.global_position.x
	# Off the side of the tee beside the lane: the tee rail stops it.
	main.ball.place(Vector3(0.75, 0, -0.5))
	for i in 4:
		await physics_frame
	main.take_putt(Vector3.FORWARD, BallPhysics.speed_for_distance(1.13))
	for i in 400:
		await physics_frame
		if main.ball.at_rest:
			break
	_check(main.ball.global_position.z > -1.0 and main.ball.global_position.y > -0.1, "the tee's rail beside the lane keeps the ball on (z %.2f)" % main.ball.global_position.z)
	_check(bounced and bx < 0.5 - Sculpt.RAIL_THICKNESS and main.ball.global_position.y > -0.1, "the thin rail bounces the ball back onto the lane (x %.2f)" % bx)
	main.queue_free()
	await process_frame


## A pad of small floor 4 m square centred on the origin's cell (0, -2).
func _pad() -> HoleEdit:
	var ed := HoleEdit.new()
	ed.paint_squares(_rect(-8, -24, 7, -9), 0.0)
	return ed


func _corner_h(ed: HoleEdit, v: Vector2i) -> Array:
	var out := []
	var sc := Sculpt.new(ed.hole)
	for c in [v, v - Vector2i(1, 0), v - Vector2i(0, 1), v - Vector2i(1, 1)]:
		if sc.has(c):
			var cs := Sculpt.corners(c)
			for k in 4:
				if cs[k].distance_to(Vector2(v) * Sculpt.Q) < 1e-4:
					out.append(float(sc.heights(c)[k]))
	return out


func _test_slopes() -> void:
	var ed := _pad()
	var v := Vector2i(0, -16)                    # the point at (0, -4 m)
	var region := ed.slope_region(v, 1.0, Vector2(0.1, -3.9))
	_check(region.size() > 40, "a 1 m pull reaches the squares around the point (%d corners)" % region.size())
	var changes := []
	for item in region:
		changes.append([item[0], item[1], 0.3 * float(item[2])])
	ed.set_corner_heights(changes)
	var top := _corner_h(ed, v)
	_check(top.size() == 4 and top.min() > 0.299, "the pulled point rises 0.3 m in all four squares around it")
	var half := _corner_h(ed, v + Vector2i(2, 0))   # 0.5 m away: half way down the cosine
	_check(half.size() == 4 and absf(half[0] - 0.15) < 0.01 and half.max() - half.min() < 1e-5, "0.5 m out it is half as high, the same in every square (%s)" % [half])
	var edge := _corner_h(ed, v + Vector2i(4, 0))
	_check(edge.max() < 1e-5, "at the radius it does not move")
	var sc := Sculpt.new(ed.hole)
	var layout := HoleLayout.new(ed.hole)
	var broken := 0
	for c in sc.index:
		for d in ["e", "s"]:
			if sc.has(c + TileCatalog.DIR_VEC[d]) and sc.edge_kind(c, d, layout) != "square":
				broken += 1
	_check(broken == 0, "every square still joins its neighbours (smooth hill, no steps)")
	_check(sc.floor_meshes(-1.0, null, null).size() == 1, "and builds as one floor piece")
	_check(ed.steepest_slope() > 10.0 and ed.steepest_slope() < 30.0, "steepest slope %.1f degrees" % ed.steepest_slope())
	# Radius 0: just the one point.
	var ed2 := _pad()
	var r0 := ed2.slope_region(v, 0.0, Vector2(0.1, -3.9))
	_check(r0.size() == 4, "radius 0 moves only the point (4 corners)")
	# A raised block beside the floor is left alone by a pull on the floor.
	var ed3 := _pad()
	ed3.paint_squares(_rect(0, -16, 1, -15), 0.5)
	var r3 := ed3.slope_region(Vector2i(0, -16), 1.0, Vector2(-0.1, -4.1))
	var touched := {}
	for item in r3:
		touched[item[0]] = true
	_check(not touched.has(ed3.square_index(Vector2i(0, -16))), "a pull on the floor leaves a raised block beside it alone")


## Real physics on a pulled hill: a ball dropped on its side rolls off it.
func _test_hump_roll() -> void:
	var ed := _pad()
	ed.hole.add_tile("tee", 0, 0, 0)
	ed.hole.add_tile("room_cup", 0, 0, -4)
	var region := ed.slope_region(Vector2i(0, -16), 1.5, Vector2(0.1, -3.9))
	var changes := []
	for item in region:
		changes.append([item[0], item[1], 0.25 * float(item[2])])
	ed.set_corner_heights(changes)
	var main: Node = load("res://main.tscn").instantiate()
	main.hole_data = ed.hole
	root.add_child(main)
	for i in 10:
		await physics_frame
	var space: PhysicsDirectSpaceState3D = main.get_world_3d().direct_space_state
	var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(0.01, 2, -3.99), Vector3(0.01, -2, -3.99), HoleBuilder.FLOOR_LAYER))
	_check(not hit.is_empty() and absf(hit.position.y - 0.25) < 0.02, "the hill top is at 0.25 m (%.3f)" % (hit.position.y if not hit.is_empty() else -1.0))
	var side := Vector3(0.5, 0, -4.0)
	var fh := space.intersect_ray(PhysicsRayQueryParameters3D.create(side + Vector3(0, 2, 0), side - Vector3(0, 2, 0), HoleBuilder.FLOOR_LAYER))
	main.ball.place(fh.position)
	for i in 3:
		await physics_frame
	main.ball.putt(Vector3.RIGHT, 0.01)
	# Track how far it gets: on the slicker felt (2026-12-06) it can roll
	# right off the test pad, which puts it back where it started.
	var far := 0.0
	for i in 300:
		await physics_frame
		far = maxf(far, main.ball.global_position.x)
		if main.ball.at_rest:
			break
	_check(far > 1.2, "a ball dropped on its side rolls off the hill (x %.2f)" % far)
	main.queue_free()
	await process_frame


func _circle(centre: Vector2, r: float, n := 32) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in n:
		var a := TAU * i / n
		out.append(centre + Vector2(cos(a), sin(a)) * r)
	return out


## Freehand shapes: tidy outline, fill (flat and draped), pull flat or dome.
func _test_shapes() -> void:
	_check(HoleEdit.tidy_shape(PackedVector2Array([Vector2.ZERO, Vector2(0.01, 0), Vector2(0.02, 0.01)])).is_empty(), "a scribble too small is not a shape")
	var circle := _circle(Vector2(0, -4), 1.0)
	_check(HoleEdit.tidy_shape(circle).size() == 32, "a drawn circle is kept")
	_check(HoleEdit.shape_distance(circle, Vector2(0, -4)) < -0.99 and absf(HoleEdit.shape_distance(circle, Vector2(1.5, -4)) - 0.5) < 0.02, "distance to the outline, negative inside")
	# Fill an empty spot: about pi r^2 / Q^2 = 50 squares.
	var ed := HoleEdit.new()
	var n := ed.fill_shape(circle, 0.25)
	_check(n >= 44 and n <= 56, "filling a 1 m circle makes about 50 small squares (%d)" % n)
	_check(not ed.fill_shape(circle, 0.25), "filling again adds nothing")
	var round_edge := 0
	for q in ed.hole.sculpt:
		if is_equal_approx(float(q.h[0]), 0.25):
			round_edge += 1
	_check(round_edge == n, "flat at the fill height")
	# Draped fill: next to a pulled hill, new squares take the hill's corner heights.
	var ed2 := _pad()
	var hill := []
	for item in ed2.slope_region(Vector2i(0, -16), 1.0, Vector2(0.1, -3.9)):
		hill.append([item[0], item[1], 0.3 * float(item[2])])
	ed2.set_corner_heights(hill)
	ed2.erase_squares(_rect(2, -16, 2, -16))
	_check(ed2.fill_shape(_circle(Sculpt.centre(Vector2i(2, -16)), 0.1, 8), 0.0, true) == 1, "draped fill puts back the one missing square")
	var sc := Sculpt.new(ed2.hole)
	_check(sc.edge_kind(Vector2i(2, -16), "w", HoleLayout.new(ed2.hole)) == "square" and sc.edge_kind(Vector2i(2, -16), "e", HoleLayout.new(ed2.hole)) == "square", "and it joins the slope on both sides")
	# Pull a flat-topped shape: inside all rise, the skirt falls away over the radius.
	var ed3 := _pad()
	var region := ed3.shape_region(_circle(Vector2(0, -4), 0.8), 0.5, false)
	var ch := []
	for item in region:
		ch.append([item[0], item[1], 0.2 * float(item[2])])
	ed3.set_corner_heights(ch)
	var mid := _corner_h(ed3, Vector2i(0, -16))
	var near_edge := _corner_h(ed3, Vector2i(2, -16))     # 0.5 m from centre, inside
	var outside := _corner_h(ed3, Vector2i(6, -16))       # 1.5 m from centre: past the skirt
	_check(mid.min() > 0.199 and near_edge.min() > 0.199, "a flat top: everything inside rises 0.2 m")
	_check(outside.max() < 1e-5, "beyond the skirt nothing moves")
	var skirt := _corner_h(ed3, Vector2i(4, -16))         # 1.0 m: 0.2 m past the outline
	_check(skirt[0] > 0.01 and skirt[0] < 0.19, "the skirt slopes down in between (%.3f)" % skirt[0])
	# Dome: highest in the middle, nothing at the outline.
	var ed4 := _pad()
	var dregion := ed4.shape_region(_circle(Vector2(0, -4), 1.0), 0.5, true)
	var dch := []
	for item in dregion:
		dch.append([item[0], item[1], 0.3 * float(item[2])])
	ed4.set_corner_heights(dch)
	var top: float = _corner_h(ed4, Vector2i(0, -16))[0]
	var side: float = _corner_h(ed4, Vector2i(2, -16))[0]
	var rim: float = _corner_h(ed4, Vector2i(4, -16))[0]
	_check(top > 0.28 and side > 0.1 and side < top and rim < 0.01, "a dome peaks in the middle and meets the floor at the outline (%.2f, %.2f, %.2f)" % [top, side, rim])


## Half squares: freehand fills cut their edge squares along the diagonal.
func _test_half_squares() -> void:
	var ed := HoleEdit.new()
	var circle := _circle(Vector2(0, -4), 1.0)
	ed.fill_shape(circle, 0.0)
	var halves := 0
	for q in ed.hole.sculpt:
		if q.has("cut"):
			halves += 1
	_check(halves >= 8, "a filled circle has half squares round its edge (%d)" % halves)
	# Every half square's cut corner is the one outside the circle.
	var ok := true
	var sc := Sculpt.new(ed.hole)
	for c in sc.index:
		var k := sc.cut_corner(c)
		if k >= 0:
			ok = ok and not Geometry2D.is_point_in_polygon(Sculpt.corners(c)[k], circle)
	_check(ok, "each cuts off the corner that sticks out")
	# Edges: a half square has its diagonal, not the two sides at the cut.
	var h := HoleData.new()
	h.add_square(0, 0, [0, 0, 0, 0], "ne")
	h.add_square(1, 0, [0, 0, 0, 0])
	h.add_square(0, 1, [0, 0, 0, 0])
	var s2 := Sculpt.new(h)
	var lay := HoleLayout.new(h)
	_check(not s2.has_edge(Vector2i(0, 0), "n") and not s2.has_edge(Vector2i(0, 0), "e") and s2.has_edge(Vector2i(0, 0), "x"), "cut ne: no north or east side, a diagonal instead")
	_check(s2.edge_kind(Vector2i(1, 0), "w", lay) == "open", "the square east of the cut does not join across the missing side")
	_check(s2.edge_kind(Vector2i(0, 0), "s", lay) == "square", "the half square joins through its whole sides")
	var ed2 := HoleEdit.new(h)
	_check(ed2.nearest_fine_edge(Vector2(0.24, 0.01)).d == "x", "pointing at the cut picks the diagonal")
	_check(ed2.set_fine_rail(Vector2i(0, 0), "x", true) and Sculpt.new(ed2.hole).rails(HoleLayout.new(ed2.hole)).size() == 1, "a rail can go along the diagonal")
	var back := HoleData.from_json(ed2.hole.to_json())
	_check(str(back.sculpt[0].get("cut", "")) == "ne" and back.is_sculpt_railed(0, 0, "x"), "cuts and diagonal rails round trip")
	_check(s2.floor_meshes(-1.0, null, null).size() == 2, "builds (the square beyond the cut is its own piece)")
	ed2.paint_squares([Vector2i(0, 0)], 0.0)
	_check(not ed2.hole.sculpt[0].has("cut"), "painting over a half square makes it whole")


## Real physics: the diagonal edge of a half square is a real edge (no floor
## past it), and the ball rolls over a filled circle with no hop at the cuts.
func _test_half_square_roll() -> void:
	var ed := HoleEdit.new(HoleData.new())
	ed.place_tile("tee", 0, 0, 0)
	ed.place_tile("room_cup", 0, 0, -4)
	ed.fill_shape(_circle(Vector2(0, -4), 1.0), 0.0)
	ed.paint_squares(_rect(-1, -12, 0, -5), 0.0)
	var main: Node = load("res://main.tscn").instantiate()
	main.hole_data = ed.hole
	root.add_child(main)
	for i in 10:
		await physics_frame
	var space: PhysicsDirectSpaceState3D = main.get_world_3d().direct_space_state
	# A cut square on the circle's edge: floor on its inner half only.
	var sc := Sculpt.new(ed.hole)
	var cut_c := Vector2i.ZERO
	for c in sc.index:
		if sc.cut_corner(c) >= 0:
			cut_c = c
			break
	var k := sc.cut_corner(cut_c)
	var cs := Sculpt.corners(cut_c)
	var near_cut := cs[k].lerp(Sculpt.centre(cut_c), 0.3)
	var near_far := cs[(k + 2) % 4].lerp(Sculpt.centre(cut_c), 0.3)
	var hit_cut := space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(near_cut.x, 1, near_cut.y), Vector3(near_cut.x, -1, near_cut.y), HoleBuilder.FLOOR_LAYER))
	var hit_far := space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(near_far.x, 1, near_far.y), Vector3(near_far.x, -1, near_far.y), HoleBuilder.FLOOR_LAYER))
	_check(hit_cut.is_empty() and not hit_far.is_empty(), "a half square has floor on its inner side only")
	main.ball.place(Vector3(-0.2, 0, -3.0))
	for i in 3:
		await physics_frame
	# 1.5 m keeps it inside the circle (a longer roll reaches its rim).
	main.take_putt(Vector3(0.3, 0, -1).normalized(), BallPhysics.speed_for_distance(1.5))
	var max_y := 0.0
	for i in 400:
		await physics_frame
		max_y = maxf(max_y, main.ball.global_position.y)
		if main.ball.at_rest or main.is_holed or main.ball.global_position.y < -0.1:
			break
	_check(max_y < GolfBall.RADIUS + 0.004, "no hop rolling across the circle (%.4f m)" % (max_y - GolfBall.RADIUS))
	main.queue_free()
	await process_frame


## A bridge: tee and cup raised 0.5 m (tiles at height 1), joined only by a
## 1 m deck of small floor, with a ground lane crossing underneath.
func _bridge_hole() -> HoleEdit:
	var ed := HoleEdit.new(HoleData.new())
	ed.hole.id = "bridge"
	ed.hole.par = 3
	ed.place_tile("tee", 0, 1, 0)
	ed.place_tile("room_cup", 0, 1, -3)
	ed.paint_squares(_rect(-12, -14, 12, -11), 0.0)          # ground lane crossing east-west
	ed.paint_squares(_rect(-2, -20, 1, -5), 0.5, 1)           # the bridge deck
	return ed


func _test_bridge() -> void:
	var ed := _bridge_hole()
	var decks := 0
	for q in ed.hole.sculpt:
		if int(q.get("layer", 0)) == 1:
			decks += 1
	_check(decks == 64, "the bridge is 64 deck squares over the lane")
	var report := HoleValidator.check(ed.hole)
	_check(report.ok, "the bridge is the path from the tee to the cup %s" % [report.errors])
	_check(not ed.paint_squares(_rect(-1, -12, -1, -12), 0.25), "floor painted too close under the bridge is refused")
	_check(not ed.paint_squares(_rect(5, -12, 5, -12), 0.5, 1) == false, "a deck with room under it paints (beside the bridge)")
	ed.undo()
	_check(not ed.paint_squares(_rect(5, -12, 5, -12), 0.3, 1), "a deck too low over the lane is refused")
	var layout := HoleLayout.new(ed.hole)
	_check(is_equal_approx(layout.floor_at(Vector2(0.1, -3.0)), 0.5), "floor_at takes the top (the deck)")
	var back := HoleData.from_json(ed.hole.to_json())
	_check(back.to_dict() == ed.hole.to_dict(), "layers round trip through JSON")
	ed.set_fine_rail(Vector2i(1, -10), "e", true, 1)
	_check(ed.fine_edge_railed(Vector2i(1, -10), "e", 1) == true and ed.fine_edge_railed(Vector2i(1, -10), "e", 0) == null, "rails are per layer")
	_check(ed.erase_squares(_rect(1, -12, 1, -12), 1) and ed.square_index(Vector2i(1, -12), 0) >= 0, "erasing the deck leaves the lane under it")
	ed.undo()
	ed.undo()
	var main: Node = load("res://main.tscn").instantiate()
	main.hole_data = ed.hole
	root.add_child(main)
	for i in 10:
		await physics_frame
	var space: PhysicsDirectSpaceState3D = main.get_world_3d().direct_space_state
	var top := HoleBuilder.floor_below(space, 0.1, -3.0, 2.0, 0.6)
	var under := HoleBuilder.floor_below(space, 0.1, -3.0, 2.0, 0.0)
	_check(is_equal_approx(snappedf(top, 0.001), 0.5) and absf(under) < 0.002, "looking down finds the deck from above it and the lane from under it (%.3f, %.3f)" % [top, under])
	# Across the bridge from the tee.
	main.ball.place(main.hole.tee)
	for i in 3:
		await physics_frame
	main.take_putt(Vector3.FORWARD, BallPhysics.speed_for_distance(5.89))
	var min_y := 10.0
	for i in 700:
		await physics_frame
		if main.ball.global_position.z < -1.2 and main.ball.global_position.z > -4.8:
			min_y = minf(min_y, main.ball.global_position.y)
		if main.ball.at_rest or main.is_holed:
			break
	_check(min_y > 0.45, "a putt from the tee rolls over the bridge without dropping (lowest %.2f)" % min_y)
	_check(main.ball.global_position.z < -5.0 or main.is_holed, "and reaches the cup end (z %.2f)" % main.ball.global_position.z)
	# Along the lane, under the bridge.
	main.ball.place(Vector3(-2.5, 0, -3.0))
	for i in 3:
		await physics_frame
	main.is_holed = false
	main.ball.putt(Vector3.RIGHT, BallPhysics.speed_for_distance(3.81))
	var max_y := 0.0
	for i in 500:
		await physics_frame
		max_y = maxf(max_y, main.ball.global_position.y)
		if main.ball.at_rest or main.ball.global_position.x > 1.5:
			break
	_check(main.ball.global_position.x > 1.0 and max_y < 0.1, "a putt along the lane passes under the bridge (x %.2f)" % main.ball.global_position.x)
	main.queue_free()
	await process_frame


## The planner on small floor: a railed lane is planned, an open 0.5 m lane
## is too risky to plan, the floor and clearance follow the squares.
func _test_planner() -> void:
	var h := _lane_hole()   # 1 m lane, rail on its east side only
	var p := HolePlanner.new(h)
	_check(is_equal_approx(p.floor_y(Vector2(0.0, -2.0)), 0.0) and is_nan(p.floor_y(Vector2(0.8, -2.0))), "planner floor follows the squares")
	_check(p.clearance(Vector2(0.0, -2.0)) > HolePlanner.PLAN_MARGIN, "the lane's middle is clear")
	_check(p.clearance(Vector2(-0.45, -2.0)) < HolePlanner.MARGIN, "near its open west edge is not (a drop)")
	_check(p.clearance(Vector2(0.42, -2.0)) < p.clearance(Vector2(0.2, -2.0)), "its rail takes room on the east side")
	var shots := p.tee_shots()
	_check(shots >= 1 and shots <= 3, "the planner putts down the lane to the cup (%d)" % shots)
	# A 0.5 m lane with no rails: every spot is too close to a drop.
	var ed := HoleEdit.new(HoleData.new())
	ed.place_tile("tee", 0, 0, 0)
	ed.place_tile("room_cup", 0, 0, -2)
	ed.paint_squares(_rect(-1, -12, 0, -5), 0.0)
	_check(HoleValidator.check(ed.hole).ok, "(the narrow lane joins tee and cup)")
	var narrow := HolePlanner.new(ed.hole)
	_check(narrow.clearance(Vector2(0.0, -2.0)) < HolePlanner.PLAN_MARGIN, "an open 0.5 m lane is too narrow to plan safely")
	# With rails both sides it is fine.
	for z in range(-12, -4):
		ed.set_fine_rail(Vector2i(-1, z), "w", true)
		ed.set_fine_rail(Vector2i(0, z), "e", true)
	var railed := HolePlanner.new(ed.hole)
	_check(railed.clearance(Vector2(0.0, -2.0)) > HolePlanner.PLAN_MARGIN and railed.tee_shots() >= 1, "railed, it plans (%d putts)" % railed.tee_shots())
	# A hill makes the putt a slope shot but still plannable.
	var hilly := HoleEdit.new(HoleData.new())
	hilly.paint_squares(_rect(-8, -24, 7, -9), 0.0)
	hilly.hole.add_tile("tee", 0, 0, -1)
	hilly.hole.add_tile("room_cup", 0, 0, -3)
	hilly.hole.refresh()
	_check(HoleValidator.check(hilly.hole).ok, "(pad joins tee and cup) %s" % [HoleValidator.check(hilly.hole).errors])
	var flat_shots := HolePlanner.new(hilly.hole).tee_shots()
	_check(flat_shots >= 1, "a pad of small floor is planned (%d)" % flat_shots)


## Smooth and Flatten brushes.
func _test_brushes() -> void:
	# Flatten lines up a ledge: two pads a little off (0.48 vs 0.5) join once
	# the low one is flattened to the high one's height.
	var ed := HoleEdit.new(HoleData.new())
	ed.paint_squares(_rect(0, 0, 3, 3), 0.5)
	ed.paint_squares(_rect(4, 0, 7, 3), 0.48)
	var sc := Sculpt.new(ed.hole)
	_check(sc.edge_kind(Vector2i(3, 1), "e", HoleLayout.new(ed.hole)) == "open", "(two pads 2 cm apart do not join)")
	var vm := ed.vertex_map(Vector2(1.5, 0.5), 0.0)
	_check(vm.size() >= 1, "vertex map finds points under the brush")
	for x in [1.1, 1.3, 1.5, 1.7, 1.9]:
		ed.flatten_step(Vector2(x, 0.5), 0.5, 0.5)
	sc = Sculpt.new(ed.hole)
	_check(sc.edge_kind(Vector2i(3, 1), "e", HoleLayout.new(ed.hole)) == "square", "flattening the low pad to 0.5 m joins the ledge")
	var all_flat := true
	for q in ed.hole.sculpt:
		for v in q.h:
			all_flat = all_flat and (is_equal_approx(float(v), 0.5) or is_equal_approx(float(v), 0.48))
	_check(all_flat, "flatten only sets the target height")
	# Smooth: a spike gets lower and its slope gentler.
	var sm := _pad()
	var spike := []
	for item in sm.slope_region(Vector2i(0, -16), 0.0, Vector2(0.1, -3.9)):
		spike.append([item[0], item[1], 0.3])
	sm.set_corner_heights(spike)
	var steep0 := sm.steepest_slope()
	for k in 10:
		sm.smooth_step(Vector2(0.0, -4.0), 1.0, 0.5)
	var top: float = _corner_h(sm, Vector2i(0, -16))[0]
	_check(top < 0.2 and sm.steepest_slope() < steep0 * 0.7, "smoothing lowers a spike and eases its slope (top %.2f, %.0f -> %.0f deg)" % [top, steep0, sm.steepest_slope()])
	var joined := true
	var sc2 := Sculpt.new(sm.hole)
	var lay := HoleLayout.new(sm.hole)
	for c in sc2.index:
		for d in ["e", "s"]:
			if sc2.has(c + TileCatalog.DIR_VEC[d]) and sc2.edge_kind(c, d, lay) != "square":
				joined = false
	_check(joined, "smoothing keeps every square joined (no steps)")


## Visual dressing: stone trim on open edges, posts under bridges over
## open space but never in a lane under them.
func _test_dressing() -> void:
	var ed := HoleEdit.new(HoleData.new())
	ed.paint_squares(_rect(0, 0, 3, 3), 0.0)
	var sc := Sculpt.new(ed.hole)
	var trim := sc.trim_mesh(StandardMaterial3D.new())
	_check(trim != null and trim.mesh.get_faces().size() == 16 * 2 * 6, "trim runs round the 16 open edges of a 4x4 patch (%d verts)" % (trim.mesh.get_faces().size() if trim else 0))
	trim.free()
	var b := _bridge_hole()
	var layout := HoleLayout.new(b.hole)
	var deck := Sculpt.new(b.hole, 1)
	var sup := deck.support_mesh(layout, -0.35, StandardMaterial3D.new())
	_check(sup != null, "a bridge over open space gets posts under it")
	var in_lane := false
	if sup:
		for v in sup.mesh.get_faces():
			if v.z > -3.5 and v.z < -2.5:
				in_lane = true
		sup.free()
	_check(not in_lane, "but none in the lane that runs under it")
	_check(Sculpt.new(b.hole, 0).support_mesh(layout, -0.35, null) == null, "ground floor gets no posts")
	# A "bridge" object (Blender timber, 2026-12-21) holds up the deck it stands
	# under instead: no posts there, and it builds as a mesh with no collision.
	var lo := Vector2(INF, INF)
	var hi := -lo
	for c in deck.index:
		lo = lo.min(Sculpt.centre(c))
		hi = hi.max(Sculpt.centre(c))
	var mid := (lo + hi) / 2
	var bi := b.place_object("bridge", mid, 0.0, false)
	b.hole.objects[bi].params.length = hi.y - lo.y + 1.0
	b.hole.objects[bi].params.width = hi.x - lo.x + 1.0
	_check(Sculpt.new(b.hole, 1).support_mesh(layout, -0.35, StandardMaterial3D.new()) == null, "a bridge object under the deck takes the place of its posts")
	var node := Node3D.new()
	root.add_child(node)
	HoleBuilder.build(b.hole, node, null, {"merge": false})
	var timber := node.find_children("Bridge", "MeshInstance3D", true, false)
	var tris := 0
	for m in timber:
		tris += (m as MeshInstance3D).mesh.get_faces().size() / 3
	_check(tris > 1000, "it builds the timber bridge model (%d triangles)" % tris)
	var size := (timber[0] as MeshInstance3D).get_aabb().size if not timber.is_empty() else Vector3.ZERO
	_check(absf(size.z - (hi.y - lo.y + 1.0)) < 0.6 and size.x > (hi.x - lo.x + 1.0), "stretched to the deck's length, its railing outside the deck's width (%s)" % size)
	node.free()


## No seams where small floor meets the floor around it (Casey, 2026-12-12):
## no stone trim and no stone wall face along an edge the floor carries on
## across (they stood a hair proud as light lines), and a curved patch gets
## a smooth felt overlay whose stripes follow the smooth surface (UV2).
func _test_seams() -> void:
	var ed := HoleEdit.new(HoleData.new())
	ed.place_tile("plaza", 0, 0, 0)
	ed.paint_squares(_rect(4, -2, 7, 1), 0.0)   # just east of the tile, same height
	var sc := Sculpt.new(ed.hole)
	var lay := HoleLayout.new(ed.hole)
	var trim := sc.trim_mesh(StandardMaterial3D.new(), {}, lay)
	_check(trim != null and trim.mesh.get_faces().size() == 12 * 2 * 6, "no trim along the 4 edges joined to the tile, trim on the other 12 (%d verts)" % (trim.mesh.get_faces().size() if trim else 0))
	if trim:
		trim.free()
	var plain: ArrayMesh = sc.floor_meshes(-0.5, null, null)[0]
	var joined: ArrayMesh = sc.floor_meshes(-0.5, null, null, {}, lay)[0]
	var top_plain := (plain.surface_get_arrays(0)[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
	var top_joined := (joined.surface_get_arrays(0)[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
	_check(top_joined == top_plain + 4 * 6, "the 4 wall faces against the tile go in the felt surface (%d -> %d verts)" % [top_plain, top_joined])
	# A round bump on its own: the overlay is smooth and carries the smooth height.
	var bump := HoleEdit.new(HoleData.new())
	bump.paint_squares(_rect(0, 0, 7, 7), 0.0)
	for sq in bump.hole.sculpt:
		var hs := []
		for k in [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)]:
			var p: Vector2 = Vector2(sq.x, sq.z) + k - Vector2(4, 4)
			hs.append(snappedf(maxf(0.0, 0.12 - 0.008 * p.length_squared()), 0.001))
		sq.h = hs
	var ov := Sculpt.new(bump.hole).felt_overlay(Color.GREEN)
	var uv2 = ov.mesh.surface_get_arrays(0)[Mesh.ARRAY_TEX_UV2] if ov else null
	var smooth := 0
	if uv2 != null:
		for u in uv2 as PackedVector2Array:
			if u.x > 0.5:
				smooth += 1
	_check(smooth > 0, "a curved patch gets the smooth overlay, its stripe heights in UV2 (%d verts)" % smooth)
	if ov:
		ov.free()


## The freer Smooth brush: melts steps, keeps tile joins, rounds outlines.
func _test_free_smooth() -> void:
	# A 25 cm step between two pads melts into a slope and the pads join.
	var ed := HoleEdit.new(HoleData.new())
	ed.paint_squares(_rect(0, 0, 3, 3), 0.25)
	ed.paint_squares(_rect(4, 0, 7, 3), 0.0)
	for k in 12:
		for z in [0.25, 0.5, 0.75]:
			ed.smooth_step(Vector2(1.0, z), 0.6, 0.5, 0, true)
	var sc := Sculpt.new(ed.hole)
	var lay := HoleLayout.new(ed.hole)
	_check(sc.edge_kind(Vector2i(3, 1), "e", lay) == "square", "smoothing across a step welds it: the pads now join")
	_check(ed.steepest_slope() < 45.0, "and the cliff became a slope (%.0f deg)" % ed.steepest_slope())
	# Edges against tile floor stay at the tile's height.
	var t := HoleEdit.new(HoleData.new())
	t.place_tile("plaza", 0, 0, 0)
	t.paint_squares(_rect(4, -4, 7, 3), 0.0)
	t.paint_squares(_rect(6, -1, 7, 0), 0.25)
	for k in 8:
		t.smooth_step(Vector2(1.25, 0.0), 0.75, 0.5, 0, true)
	var st := Sculpt.new(t.hole)
	_check(st.edge_kind(Vector2i(4, 0), "w", HoleLayout.new(t.hole)) == "tile", "squares beside a tile stay joined to it")
	# Round edges: a 4x4 block gets its corners cut.
	var r := HoleEdit.new(HoleData.new())
	r.paint_squares(_rect(0, 0, 3, 3), 0.0)
	for p in [Vector2(0.1, 0.1), Vector2(0.9, 0.1), Vector2(0.1, 0.9), Vector2(0.9, 0.9)]:
		r.smooth_edges_step(p, 0.3)
	var cuts := 0
	for q in r.hole.sculpt:
		if q.has("cut"):
			cuts += 1
	_check(cuts == 4, "round edges cuts the four corners of a block (%d)" % cuts)
	var sr := Sculpt.new(r.hole)
	_check(sr.cut_corner(Vector2i(0, 0)) == Sculpt.NW and sr.cut_corner(Vector2i(3, 3)) == Sculpt.SE, "each on its outer corner")
	# A notch in an L gets a half square filling it.
	var l := HoleEdit.new(HoleData.new())
	l.paint_squares(_rect(0, 0, 1, 0), 0.0)
	l.paint_squares(_rect(0, 1, 0, 1), 0.0)
	# Empty (1, 1) has floor west (0, 1) and north (1, 0).
	l.smooth_edges_step(Vector2(0.375, 0.375), 0.3)
	var sl := Sculpt.new(l.hole)
	_check(sl.has(Vector2i(1, 1)) and sl.cut_corner(Vector2i(1, 1)) == Sculpt.SE, "a notch gets a half square facing away from its neighbours")
	_check(sl.edge_kind(Vector2i(1, 1), "w", HoleLayout.new(l.hole)) == "square" and sl.edge_kind(Vector2i(1, 1), "n", HoleLayout.new(l.hole)) == "square", "joined to both neighbours")
