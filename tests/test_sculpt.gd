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
	await _test_build_and_roll()
	print("\n%s (%d failure%s)" % ["PASS" if failures == 0 else "FAIL", failures, "" if failures == 1 else "s"])
	quit(1 if failures else 0)


func _check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		failures += 1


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
	_check(HoleEdit.suggest_par(ed.hole) == -1, "no suggested par on sculpted holes (planner can't read them yet)")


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
	main.take_putt(Vector3.FORWARD, 2.9)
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
	main.take_putt(Vector3(1, 0, -0.3).normalized(), 1.5)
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
	main.take_putt(Vector3.FORWARD, 1.5)
	for i in 400:
		await physics_frame
		if main.ball.at_rest:
			break
	_check(main.ball.global_position.z > -1.0 and main.ball.global_position.y > -0.1, "the tee's rail beside the lane keeps the ball on (z %.2f)" % main.ball.global_position.z)
	_check(bounced and bx < 0.5 - Sculpt.RAIL_THICKNESS and main.ball.global_position.y > -0.1, "the thin rail bounces the ball back onto the lane (x %.2f)" % bx)
	main.queue_free()
	await process_frame
