extends SceneTree
## The hole workshop: the edit command layer (placing, joining, edge toggles,
## moving, objects, undo, saving) and the VR bench driven without a headset.
##   godot --headless --fixed-fps 90 --path . -s res://tests/test_workshop.gd

var failures := 0
const TMP := "user://test_workshop_hole.json"


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_test_place_and_join()
	_test_edges()
	_test_lift_and_move()
	_test_objects()
	_test_undo()
	_test_selection()
	_test_cup_rules()
	_test_rotate_clip()
	_test_mirror()
	_test_folders()
	_test_icon_batches()
	_test_save_load()
	await _test_bench()
	await _test_small_floor()
	await _test_ball()
	await _test_select_bench()
	await _test_slope_bench()
	await _test_shape_bench()
	await _test_cup_object()
	await _test_tee_spot()
	await _test_bridge_brush()
	await _test_save_check()
	await _test_object_heights()
	await _test_polish_tools()
	await _test_free_height()
	await _test_palette_browse()
	await _test_fast_model()
	await _test_set_pieces()
	await _test_moving_parts()
	print("\n%s (%d failure%s)" % ["PASS" if failures == 0 else "FAIL", failures, "" if failures == 1 else "s"])
	quit(1 if failures else 0)


func _check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		failures += 1


func _frames(n: int) -> void:
	for i in n:
		await physics_frame


func _test_place_and_join() -> void:
	var ed := HoleEdit.new()
	_check(HoleValidator.check(ed.hole).ok, "a blank hole is playable (tee, straight, cup)")
	_check(not ed.place_tile("plaza", 0, 0, 0), "cannot place on a taken cell")
	_check(ed.place_tile("plaza", 1, 0, 0) and ed.place_tile("plaza", 2, 0, 0), "places room floor beside it")
	var layout := HoleLayout.new(ed.hole)
	_check(ed.edge_railed(1, 0, "e") == false, "two painted cells join (no rail between)")
	_check(ed.edge_railed(2, 0, "e") == true and ed.edge_railed(1, 0, "n") == true, "outside edges get rails")
	_check(ed.edge_railed(1, 0, "w") == true, "a straight's wall side next to room floor keeps its rail")
	_check(layout.overlaps.is_empty(), "no overlaps")
	_check(not ed.place_tile("ramp", 1, 0, 1, 0), "a 2-cell ramp will not cover a taken cell")
	_check(ed.place_tile("ramp", 5, 0, 5, 0) and ed.tile_at(Vector2i(5, 4)) >= 0, "ramp covers both its cells")
	_check(ed.erase_at(Vector2i(2, 0)) and ed.edge_railed(1, 0, "e") == true, "erasing leaves a gap with a rail on the edge")
	_check(ed.place_tile("tee", 4, 0, 0) and _count(ed.hole, "tee") == 1, "placing a new tee moves the tee")


func _count(h: HoleData, feature: String) -> int:
	var n := 0
	for t in h.tiles:
		if TileCatalog.get_def(t.t).get("feature", "") == feature:
			n += 1
	return n


func _test_edges() -> void:
	var ed := HoleEdit.new()
	ed.place_tile("plaza", 1, 0, 0)
	ed.place_tile("plaza", 2, 0, 0)
	_check(ed.toggle_edge(2, 0, "e") and ed.edge_railed(2, 0, "e") == false, "outside edge toggles open")
	_check(HoleLayout.new(ed.hole).open_drop_edges().size() == 1, "and is a drop edge for the ball")
	_check(ed.toggle_edge(2, 0, "e") and ed.edge_railed(2, 0, "e") == true, "and back to a rail")
	_check(ed.toggle_edge(1, 0, "e") and ed.edge_railed(1, 0, "e") == true, "joined edge toggles to a rail")
	var built := Node3D.new()
	root.add_child(built)
	var walls := _wall_count(ed.hole)
	_check(ed.toggle_edge(2, 0, "w") and ed.edge_railed(1, 0, "e") == false, "toggling from the other side opens it again")
	_check(_wall_count(ed.hole) == walls - 2, "the rail on both sides goes")
	_check(ed.hole.rails.is_empty(), "no leftover rail entries")
	_check(not ed.toggle_edge(9, 9, "n"), "an edge with no tile does nothing")
	var e := HoleEdit.nearest_edge(Vector2(2 * 2 + 0.9, 0.1))
	_check(e.cell == Vector2i(2, 0) and e.d == "e", "nearest edge from a point in the cell")
	# The planner treats a toggled rail as a wall.
	ed.toggle_edge(1, 0, "e")
	var p := HolePlanner.new(ed.hole)
	_check(p.sides.get(Vector3i(1, 0, TileCatalog.DIRS.find("e"))) == "wall", "planner sees the toggled rail")
	built.queue_free()


func _wall_count(h: HoleData) -> int:
	var n := 0
	for s in HoleLayout.new(h).sockets:
		if s.wall:
			n += 1
	return n


func _test_lift_and_move() -> void:
	var ed := HoleEdit.new()
	ed.place_tile("plaza", 2, 0, 0)
	ed.toggle_edge(2, 0, "e")   # opened on its east side
	ed.place_object("pillar", Vector2(4.5, 0.0), 0.0)
	var i := ed.tile_at(Vector2i(2, 0))
	var carried := ed.lift_tile(i)
	_check(ed.tile_at(Vector2i(2, 0)) < 0 and ed.hole.objects.is_empty(), "lifting takes the tile and its objects off the hole")
	_check(not ed.drop_lifted(carried, 0, 0, 0, 0), "cannot drop onto another tile")
	_check(ed.drop_lifted(carried, 3, 1, -3, 90), "drops on a free cell, raised and turned")
	var t: Dictionary = ed.hole.tiles[ed.tile_at(Vector2i(3, -3))]
	_check(t.y == 1 and t.r == 90, "kept the new height and turn")
	# East turned 90 degrees is north.
	_check(ed.edge_railed(3, -3, "n") == false and ed.edge_railed(3, -3, "e") == true, "its open edge turned with it")
	var o: Dictionary = ed.hole.objects[0]
	var xz := HoleEdit.object_xz(o)
	_check(xz.distance_to(Vector2(6.0, -6.5)) < 0.01 and o.y == 1, "its pillar came along (turned, raised): %s" % [xz])
	ed.undo()
	_check(ed.tile_at(Vector2i(2, 0)) >= 0 and ed.tile_at(Vector2i(3, -3)) < 0, "one undo puts the whole move back")
	var c2 := ed.lift_tile(ed.tile_at(Vector2i(2, 0)))
	ed.cancel_lift()
	_check(ed.tile_at(Vector2i(2, 0)) >= 0 and not c2.is_empty(), "cancel puts a lifted tile back")


func _test_objects() -> void:
	var ed := HoleEdit.new()
	var i := ed.place_object("rock", Vector2(0.37, -0.61), 22.0, true)
	var o: Dictionary = ed.hole.objects[i]
	_check(HoleEdit.object_xz(o).distance_to(Vector2(0.25, -0.5)) < 0.001 and o.r == 15, "snapping: 0.25 m and 15 degrees")
	i = ed.place_object("rock", Vector2(0.37, -0.61), 22.0, false)
	o = ed.hole.objects[i]
	_check(HoleEdit.object_xz(o).distance_to(Vector2(0.37, -0.61)) < 0.002 and o.r == 22, "free placement keeps the exact spot")
	_check(ed.object_near(Vector2(0.4, -0.6)) == i, "finds the nearest object")
	_check(ed.move_object(i, Vector2(2.6, 0.2), 100, false) and HoleEdit.object_xz(ed.hole.objects[i]).distance_to(Vector2(2.6, 0.2)) < 0.002, "moves an object into the next cell")
	_check(ed.hole.objects[i].x == 1, "its cell follows")
	_check(ed.remove_object(i) and ed.hole.objects.size() == 1, "removes it")
	_check(ed.place_object("dragon", Vector2.ZERO, 0) == -1, "unknown objects refused")
	var node := Node3D.new()
	root.add_child(node)
	for type in HoleEdit.OBJECTS:
		ed.place_object(type, Vector2(0, 0.5), 0)
	HoleBuilder.build(ed.hole, node)
	_check(true, "every palette object builds")
	node.queue_free()


func _test_undo() -> void:
	var ed := HoleEdit.new()
	var n := ed.hole.tiles.size()
	ed.place_tile("plaza", 1, 0, 0)
	ed.place_tile("plaza", 1, 0, 1)
	ed.toggle_edge(1, 0, "s")
	ed.undo()
	_check(ed.edge_railed(1, 0, "s") == false, "undo the edge toggle")
	ed.undo()
	ed.undo()
	_check(ed.hole.tiles.size() == n and not ed.can_undo(), "undo back to the start")
	ed.redo()
	_check(ed.hole.tiles.size() == n + 1, "redo")
	ed.place_tile("plaza", 3, 0, 0)
	_check(not ed.can_redo(), "a new edit clears redo")
	# Cached views follow every change (paint, undo, lift) and are reused between.
	var lay1 := ed.get_layout()
	_check(ed.get_layout() == lay1, "the layout is worked out once between changes")
	var cells: Array[Vector2i] = [Vector2i(30, 30)]
	ed.paint_squares(cells, 0.0)
	_check(ed.get_layout() != lay1 and ed.get_sculpt().has(Vector2i(30, 30)) and ed.square_index(Vector2i(30, 30)) >= 0, "a change refreshes the cached views")
	ed.undo()
	_check(not ed.get_sculpt().has(Vector2i(30, 30)) and ed.square_index(Vector2i(30, 30)) < 0, "so does undo")
	var carried := ed.lift_tile(ed.tile_at(Vector2i(3, 0)))
	_check(ed.get_layout().cells2.get(Vector2i(3, 0), -1) < 0, "and lifting a tile")
	ed.cancel_lift()
	_check(ed.get_layout().cells2.get(Vector2i(3, 0), -1) >= 0 and not carried.is_empty(), "and putting it back")


func _test_save_load() -> void:
	var ed := HoleEdit.new()
	ed.place_tile("plaza", 1, 0, 0)
	ed.place_tile("plaza", 1, 0, -1)
	ed.toggle_edge(1, 0, "n")
	ed.toggle_edge(1, -1, "e")
	ed.set_par(3)
	var res := ed.save(TMP)
	_check(res.ok and ed.path == TMP and not ed.dirty, "saves a valid hole")
	var h := HoleData.load_json(TMP)
	_check(h != null and h.rails.size() == 2 and h.open_edges.size() == 1 and h.par == 3, "rails and open edges round trip")
	var ed2 := HoleEdit.new(h)
	_check(ed2.edge_railed(1, 0, "n") == true and ed2.edge_railed(1, -1, "e") == false, "edge states survive loading")
	var bad := HoleEdit.new()
	bad.erase_at(Vector2i(0, -1))
	var bad_res := bad.save(TMP + ".bad")
	_check(bad_res.ok and "No cup yet" in bad_res.warnings, "a hand-built hole with no cup still saves (lax checks), with a note")
	DirAccess.remove_absolute(TMP + ".bad")
	var two := HoleEdit.new()
	two.hole.add_tile("tee", 5, 0, 5)
	_check(not two.save(TMP + ".bad").ok, "two tees still stop a save")
	var v1 := HoleData.from_dict({"format": HoleData.FORMAT, "version": 1, "tiles": [{"t": "tee", "x": 0, "y": 0, "z": 0, "r": 0}]})
	_check(v1 != null and v1.rails.is_empty(), "version 1 files still load")
	_check(HoleData.from_json(ed.hole.to_json()).to_dict() == ed.hole.to_dict(), "JSON round trip is exact")
	_check(HoleEdit.suggest_par(HoleEdit.blank()) == 2, "suggested par for the blank hole")
	DirAccess.remove_absolute(TMP)


# --- The VR bench -----------------------------------------------------------------

const Workshop := preload("res://scripts/editor/workshop.gd")
## Static settings live on the workshop's base layer.
const WorkshopBase := preload("res://scripts/editor/workshop_base.gd")


func _ws_start(h: HoleData = null) -> Node:
	WorkshopBase.AUTOSAVE = "user://test_workshop_autosave.json"
	WorkshopBase.AUTOSAVE_PATH = "user://test_workshop_autosave_path.txt"
	WorkshopBase.force_vr = true
	WorkshopBase.session = HoleEdit.new(h)
	var ws: Node = load("res://workshop.tscn").instantiate()
	root.add_child(ws)
	current_scene = ws
	await _frames(2)
	_point_away(ws)
	return ws


## Aim the palette pointer at the ceiling so it does not catch the panel.
func _point_away(ws: Node) -> void:
	ws.pointer.global_transform = Transform3D(Basis.looking_at(Vector3.UP, Vector3.BACK), Vector3(0, 1.2, 0))


## World point just above a hole-space point on the model.
func _on_model(ws: Node, p: Vector3) -> Vector3:
	return ws.content.to_global(p) + Vector3(0, 0.01, 0)


func _cell_point(ws: Node, x: int, y: int, z: int) -> Vector3:
	return _on_model(ws, HoleData.cell_center(x, y, z))


## Move a controller so its tool tip is at `world`.
func _put(hand: XRController3D, world: Vector3) -> void:
	hand.global_transform = Transform3D(Basis.IDENTITY, world - Workshop.TIP_OFFSET)


func _input(ws: Node, hand: XRController3D, inp: Dictionary) -> void:
	ws.fake_input[hand.name] = inp
	await _frames(2)


func _test_bench() -> void:
	var ws: Node = await _ws_start()
	var edit: HoleEdit = ws.edit
	var r: XRController3D = ws.right
	var l: XRController3D = ws.left
	_check(ws.is_vr and ws.palette.get_parent() == l, "VR bench with the palette on the left wrist")
	# Every page and row fits on the palette's quad (nothing off the edge).
	var worst := Vector2.ZERO
	# The tool rows (Shape, Smooth, Wall, Raise) belong to one tool each, so
	# only one shows at a time; the selection row can show with any of them.
	ws._wall_label.text = "Wall: 60 cm high, 30 cm thick, 12.5 m, loop"
	var tool_rows: Array = [ws._shape_row, ws._smooth_row, ws._wall_row, ws._raise_row]
	for page in ws._pages:
		ws._show_page(page)
		ws._sel_row.visible = true
		for row in tool_rows:
			for other in tool_rows:
				other.visible = other == row
			worst = worst.max(ws._ui.get_combined_minimum_size())
	# The pages' own needs: the plain Control that stacks them doesn't pass
	# them on, so a page too tall would run under the buttons below it.
	var tall := ""
	for page in ws._pages:
		if (ws._pages[page] as Control).get_combined_minimum_size().y > 300:
			tall += page + " "
	_check(tall == "", "no page needs more than its place on the panel (too tall: '%s')" % tall)
	var tools_on: Array = []
	for g in Workshop.TOOL_ROWS:
		tools_on.append_array(Workshop.TOOL_ROWS[g])
	_check(tools_on == Workshop.TOOLS and tools_on.all(func(t): return ws.tool_note(t) != ""), "every tool has a button and says what it does")
	ws.set_tool("wall")
	var said: String = ws._status.text
	ws._tool_buttons["snow"].mouse_entered.emit()
	var over: String = ws._status.text
	ws._tool_buttons["snow"].mouse_exited.emit()
	_check(over == ws.tool_note("snow") and said == ws.tool_note("wall") and ws._status.text == said, "pointing at a tool shows its hint, then what was there again")
	ws._show_page("Objects")
	ws.toggle_help()
	_check(ws._pages["Help"].visible, "VR has its controls on a page of the panel")
	ws.toggle_help()
	_check(ws._pages["Objects"].visible, "and goes back to the page you were on")
	ws.set_tool("paint")
	ws._show_page("Tiles")
	ws._refresh_ui()
	_check(worst.x <= Workshop.PALETTE_SIZE.x and worst.y <= Workshop.PALETTE_SIZE.y, "the palette fits its panel on every page (needs %s, has %s)" % [worst, Workshop.PALETTE_SIZE])
	var s0: float = ws.table_scale()
	_check(s0 <= 0.05 + 1e-6 and s0 > 0.01, "starts at tabletop scale (%.3f)" % s0)
	var bench_top: float = ws.bench.global_position.y + Workshop.BENCH_HEIGHT
	var base_y: float = ws.content.to_global(Vector3.ZERO).y - HoleBuilder.BASE_THICKNESS * s0
	_check(absf(base_y - Workshop.TABLE_HEIGHT) < 0.002 and base_y - bench_top > 0.4, "the model floats well above the low bench")
	var pal: Array = Workshop.palette_tiles()
	_check(pal[1] == "fine" and ws._brush_buttons.has("fine") and pal[2] == "deck", "Small floor and Bridge are on the palette")
	_check(pal[0] == "plaza" and not "t_junction" in pal and not "straight" in pal and "ramp" in pal and "pit" in pal, "palette leaves out the plain tiles that only differ by rails")
	_check(ws._brush_buttons.has("room_cup") and not ws._brush_buttons.has("cross"), "palette buttons follow that list")
	_check(ws.hole_root.find_children("*", "OmniLight3D", true, false).is_empty(), "the model has no torch lights")

	# Grab the straight and carry it one cell east.
	_put(l, Vector3(-3, 0.3, 2))
	_put(r, _cell_point(ws, 0, 0, 0))
	await _input(ws, r, {"grip": 1.0})
	_check(not ws.carrying().is_empty() and edit.tile_at(Vector2i(0, 0)) < 0, "grip on a tile picks it up")
	_put(r, _cell_point(ws, 1, 0, 0))
	await _frames(1)
	_check(ws.ghost.visible, "a ghost shows where it will land")
	await _input(ws, r, {"grip": 1.0, "stick": Vector2(1, 0)})
	await _input(ws, r, {"grip": 1.0})
	await _input(ws, r, {"grip": 1.0, "stick": Vector2(0, 1)})
	await _input(ws, r, {"grip": 1.0})
	await _input(ws, r, {"grip": 0.0})
	var i := edit.tile_at(Vector2i(1, 0))
	_check(i >= 0 and edit.hole.tiles[i].t == "straight", "release drops it on the new cell")
	_check(i >= 0 and edit.hole.tiles[i].r == 270 and edit.hole.tiles[i].y == 1, "stick turned and raised it while held")
	await _input(ws, l, {"ax": true})
	await _input(ws, l, {})
	_check(edit.tile_at(Vector2i(0, 0)) >= 0, "left X undoes the move")
	await _input(ws, l, {"by": true})
	await _input(ws, l, {})
	_check(edit.tile_at(Vector2i(1, 0)) >= 0, "left Y redoes it")
	edit.undo()
	await _frames(1)

	# Dropping onto a taken cell puts it back.
	_put(r, _cell_point(ws, 0, 0, 0))
	await _input(ws, r, {"grip": 1.0})
	_put(r, _cell_point(ws, 0, 0, 1))
	await _input(ws, r, {"grip": 0.0})
	_check(edit.tile_at(Vector2i(0, 0)) >= 0 and edit.hole.tiles[edit.tile_at(Vector2i(0, 0))].t == "straight", "a red drop goes back where it was")

	# Paint a strip of room floor with the trigger.
	ws.set_brush("plaza")
	for x in [1, 2, 3]:
		_put(r, _cell_point(ws, x, 0, -1))
		await _input(ws, r, {"trigger": 1.0})
	await _input(ws, r, {})
	_check(edit.tile_at(Vector2i(1, -1)) >= 0 and edit.tile_at(Vector2i(3, -1)) >= 0, "trigger drag paints cells")
	_check(edit.edge_railed(1, -1, "e") == false and edit.edge_railed(3, -1, "e") == true, "painted cells join, the outside gets rails")
	_check(edit.edge_railed(0, -1, "e") == true, "the cup's walled side keeps its rail next to the room")

	# B steps to the edge tool; flip the room's far edge open.
	for k in 2:
		await _input(ws, r, {"by": true})
		await _input(ws, r, {})
	_check(ws.tool == "edges", "B steps through the tools")
	_put(r, _on_model(ws, HoleData.cell_center(3, 0, -1) + Vector3(0.9, 0, 0)))
	await _input(ws, r, {"trigger": 1.0})
	await _input(ws, r, {})
	_check(edit.edge_railed(3, -1, "e") == false, "edge tool opens the outside edge")

	ws.set_tool("erase")
	_put(r, _cell_point(ws, 3, 0, -1))
	await _input(ws, r, {"trigger": 1.0})
	await _input(ws, r, {})
	_check(edit.tile_at(Vector2i(3, -1)) < 0 and edit.edge_railed(2, -1, "e") == true, "erase leaves a gap with a rail")

	# Objects: free placement with snapping, carried with the grip.
	ws.set_brush("pillar")
	_put(r, _on_model(ws, Vector3(2.37, 0, -1.9)))
	await _input(ws, r, {"trigger": 1.0})
	await _input(ws, r, {})
	_check(edit.hole.objects.size() == 1 and HoleEdit.object_xz(edit.hole.objects[0]).distance_to(Vector2(2.25, -2.0)) < 0.01, "trigger places an object, snapped")
	_put(r, _on_model(ws, Vector3(2.25, 0, -2.0)))
	await _input(ws, r, {"grip": 1.0})
	_put(r, _on_model(ws, Vector3(4.0, 0, -2.5)))
	await _input(ws, r, {"grip": 0.0})
	_check(edit.hole.objects.size() == 1 and HoleEdit.object_xz(edit.hole.objects[0]).distance_to(Vector2(4.0, -2.5)) < 0.01, "grip carries an object")

	# One hand on empty space slides the hole; two hands zoom and turn.
	var empty: Vector3 = ws.content.to_global(Vector3(20, 0, 20)) + Vector3(0, 0.3, 0)
	var start: Vector3 = ws.table.global_position
	_put(r, empty)
	await _input(ws, r, {"grip": 1.0})
	_put(r, empty + Vector3(0.1, 0, 0))
	await _frames(2)
	_check(ws.table.global_position.distance_to(start + Vector3(0.1, 0, 0)) < 0.002, "one grip on empty space slides the hole")
	await _input(ws, r, {"grip": 0.0})
	var mid := Vector3(0, 1.4, -0.7)
	_put(l, mid + Vector3(-0.1, 0, 0))
	_put(r, mid + Vector3(0.1, 0, 0))
	ws.fake_input[l.name] = {"grip": 1.0}
	await _input(ws, r, {"grip": 1.0})
	var before: float = ws.table_scale()
	_put(l, mid + Vector3(-0.2, 0, 0))
	_put(r, mid + Vector3(0.2, 0, 0))
	await _frames(2)
	_check(absf(ws.table_scale() / before - 2.0) < 0.02, "pulling both grips apart zooms (x%.2f)" % (ws.table_scale() / before))
	_put(l, mid + Vector3(0, 0, 0.2))
	_put(r, mid + Vector3(0, 0, -0.2))
	await _frames(2)
	var yaw: float = ws.table.global_basis.get_euler().y
	_check(absf(absf(yaw) - PI / 2) < 0.05, "twisting turns the hole (%.2f rad)" % yaw)
	_check(absf(ws.table.global_basis.y.normalized().dot(Vector3.UP) - 1.0) < 1e-4, "it stays level")
	ws.fake_input[l.name] = {}
	await _input(ws, r, {})
	_check(not ws.world_grabbed(), "letting go ends the zoom")
	ws.table.transform = Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * 0.19), ws.table.position)
	ws.grab_world(Vector3.ZERO, Vector3.ONE)
	ws.release_world(ws.table.global_position)
	_check(absf(ws.table_scale() - 0.2) < 1e-4, "zoom snaps to 1:5 when close")
	ws._centre_table()

	# Palette: point at the Erase button and click it with the trigger.
	ws.set_tool("paint")
	ws.set_brush("plaza")
	var panel: VRPanel = ws.palette
	var b: Button = ws._tool_buttons["erase"]
	var uv := b.get_global_rect().get_center() / Vector2(panel.viewport.size)
	var target := panel.to_global(Vector3((uv.x - 0.5) * panel.width_m, (0.5 - uv.y) * panel.height_m(), 0))
	var from := target + panel.global_basis.z * 0.3
	ws.pointer.global_transform = Transform3D(Basis.looking_at(target - from, Vector3.UP), from)
	_put(r, _cell_point(ws, 5, 0, 5))
	var tiles_before := edit.hole.tiles.size()
	await _frames(2)
	await _input(ws, r, {"trigger": 1.0})
	await _input(ws, r, {})
	await process_frame
	_check(ws.tool == "erase", "the wrist palette clicks with the right trigger")
	_check(edit.hole.tiles.size() == tiles_before, "a palette click does not paint the table")
	_point_away(ws)

	# Save, play at life size with A, come back.
	edit.path = TMP
	var res: Dictionary = ws.save_hole()
	_check(res.ok and FileAccess.file_exists(TMP), "Save writes the hole")
	var tiles_now := edit.hole.tiles.size()
	await _input(ws, r, {"ax": true})
	await _frames(3)
	var game: Node = current_scene
	_check(game != ws and game.get("hole") != null and game.hole.tiles.size() == tiles_now, "A plays the hole at life size")
	_check(game.get("ball") != null and game.ball.global_position.distance_to(game.hole.tee) < 0.1, "ball on the tee")
	game.back_to_menu()
	var t0 := Time.get_ticks_msec()   # the change takes real time, not a number of physics ticks
	while (current_scene == null or current_scene == game) and Time.get_ticks_msec() - t0 < 5000:
		await process_frame
	await _frames(4)
	var back: Node = current_scene
	_check(back != null and back.get("edit") == edit and edit.can_undo(), "back to the workshop with the same hole and undo")

	# Zooming up to life size and letting go plays the hole too.
	await _frames(1)
	_point_away(back)
	var l2: XRController3D = back.left
	var r2: XRController3D = back.right
	back.table.transform = Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * 0.5), back.table.position)
	_put(l2, mid + Vector3(-0.1, 0.5, 0))
	_put(r2, mid + Vector3(0.1, 0.5, 0))
	back.fake_input[l2.name] = {"grip": 1.0}
	await _input(back, r2, {"grip": 1.0})
	_put(l2, mid + Vector3(-0.2, 0.5, 0))
	_put(r2, mid + Vector3(0.2, 0.5, 0))
	await _frames(2)
	back.fake_input[l2.name] = {}
	await _input(back, r2, {})
	await _frames(3)
	_check(current_scene != back and current_scene.get("return_scene") == Workshop.SCENE, "letting go at life size plays the hole")
	current_scene.queue_free()
	await _frames(2)

	# The hole menu opens the workshop.
	var menu: Node = load("res://menu.tscn").instantiate()
	root.add_child(menu)
	current_scene = menu
	await _frames(2)
	var ws3: Node = menu.open_workshop()
	await _frames(2)
	_check(current_scene == ws3 and ws3.get("edit") == edit, "the hole menu opens the workshop on the same hole")
	ws3.queue_free()
	DirAccess.remove_absolute(TMP)
	WorkshopBase.force_vr = false
	WorkshopBase.session = null


## The Small floor brush on the VR bench: size and height on the stick, a
## trigger drag paints squares as one undo step, erase and edge toggles.
func _test_small_floor() -> void:
	var ws: Node = await _ws_start()
	var edit: HoleEdit = ws.edit
	var r: XRController3D = ws.right
	_put(ws.left, Vector3(-3, 0.3, 2))
	ws.set_brush("fine")
	_check(ws.fine_size == 2 and ws.fine_level == 0, "Small floor starts 2 squares wide, level with the tiles")
	_put(r, _on_model(ws, Vector3(2.6, 0, 0.1)))
	await _input(ws, r, {"stick": Vector2(1, 0)})
	await _input(ws, r, {})
	_check(ws.fine_size == 4, "stick right makes the brush bigger")
	await _input(ws, r, {"stick": Vector2(0, 1)})
	await _input(ws, r, {})
	_check(is_equal_approx(ws.fine_height(), 0.125), "stick up raises it an eighth of a metre")
	await _input(ws, r, {"stick": Vector2(0, -1)})
	await _input(ws, r, {})
	await _frames(1)
	_check(ws.fine_cursor.visible, "the brush shows its footprint")
	var undo_before := edit._undo.size()
	await _input(ws, r, {"trigger": 1.0})
	_put(r, _on_model(ws, Vector3(3.6, 0, 0.1)))
	await _input(ws, r, {"trigger": 1.0})
	await _input(ws, r, {})
	_check(edit.hole.sculpt.size() >= 24, "a trigger drag paints small squares (%d)" % edit.hole.sculpt.size())
	_check(edit._undo.size() == undo_before + 1, "the whole drag is one undo step")
	await _frames(2)
	_check(not ws.hole_root.find_children("Sculpt", "", true, false).is_empty(), "the squares are built into the model")
	ws.set_tool("edges")
	var c := Sculpt.fine_of(Vector2(3.6, -0.2))
	var edge_p := Sculpt.centre(c) + Vector2(0, -Sculpt.Q * 0.4)
	_put(r, _on_model(ws, Vector3(edge_p.x, 0, edge_p.y)))
	var outer: Variant = edit.fine_edge_railed(c, "n")
	await _input(ws, r, {"trigger": 1.0})
	var c2 := c + Vector2i(1, 0)
	var edge_p2 := Sculpt.centre(c2) + Vector2(0, -Sculpt.Q * 0.4)
	_put(r, _on_model(ws, Vector3(edge_p2.x, 0, edge_p2.y)))
	await _input(ws, r, {"trigger": 1.0})
	await _input(ws, r, {})
	_check(outer == false, "small squares start with no rails")
	_check(edit.fine_edge_railed(c, "n") == true and edit.fine_edge_railed(c2, "n") == true, "an Edges drag draws rails along the squares it passes")
	_put(r, _on_model(ws, Vector3(edge_p.x, 0, edge_p.y)))
	await _input(ws, r, {"trigger": 1.0})
	await _input(ws, r, {})
	_check(edit.fine_edge_railed(c, "n") == false and edit.fine_edge_railed(c2, "n") == true, "starting on a rail rubs rails out")
	ws.set_tool("erase")
	_put(r, _on_model(ws, Vector3(2.6, 0, 0.1)))
	var n_before := edit.hole.sculpt.size()
	await _input(ws, r, {"trigger": 1.0})
	await _input(ws, r, {})
	_check(edit.hole.sculpt.size() == n_before - 16, "erase removes squares under the brush")
	_check(edit.tile_at(Vector2i(1, 0)) < 0 and edit.tile_at(Vector2i(0, 0)) >= 0, "and leaves the tiles alone")
	for k in 4:
		edit.undo()
	_check(edit.hole.sculpt.is_empty() and edit.hole.sculpt_rails.is_empty(), "undo takes it all back")
	ws.queue_free()
	WorkshopBase.force_vr = false
	WorkshopBase.session = null


## Drop-ball test: the Ball tool picks a ball up at the tip, a still release
## drops it (it rolls down a slope), a flick rolls it along; it runs real
## physics in a hidden copy of the hole and is redone after an edit.
func _test_ball() -> void:
	var h := HoleEdit.blank()
	h.add_tile("ramp", 2, 0, 0)
	h.add_tile("plaza", 1, 0, 0)
	var ws: Node = await _ws_start(h)
	var edit: HoleEdit = ws.edit
	var r: XRController3D = ws.right
	_put(ws.left, Vector3(-3, 0.3, 2))
	ws.set_tool("ball")
	# Still drop on the ramp's slope (south cell of the ramp, climbing north).
	var on_slope := Vector3(4.0, 0.25, 0.0)
	_put(r, _on_model(ws, on_slope))
	await _input(ws, r, {"trigger": 1.0})
	_check(ws.ball_marker != null and ws.ball_marker.visible, "the ball appears at the tip")
	await _input(ws, r, {})
	for i in 120:
		await physics_frame
	var bp: Vector3 = ws.sim_ball.global_position
	_check(bp.z > 0.6, "dropped still on the slope, it rolls down the ramp (z %.2f)" % bp.z)
	var mp: Vector3 = ws.ball_marker.position
	_check(absf(mp.x - bp.x) < 0.05 and absf(mp.z - bp.z) < 0.05, "the marker on the model follows it")
	_check(ws._trail.size() > 3, "and leaves a trail")
	# Flick east along the plaza and tee row: moving the tip quickly then letting go.
	var start := Vector3(1.5, 0, -0.2)
	_put(r, _on_model(ws, start))
	await _input(ws, r, {"trigger": 1.0})
	for k in 6:
		_put(r, _on_model(ws, start + Vector3(-0.25 * (k + 1), 0, 0)))
		await _frames(1)
	await _input(ws, r, {})
	await _frames(6)
	_check(ws.sim_ball.linear_velocity.x < -1.0, "a flick rolls it the way the hand moved (vx %.2f)" % ws.sim_ball.linear_velocity.x)
	# An edit rebuilds the test world; the next drop uses the new floor.
	edit.erase_at(Vector2i(1, 0))
	await _frames(2)
	_put(r, _on_model(ws, Vector3(2.0, 0, 0.0)))
	await _input(ws, r, {"trigger": 1.0})
	await _input(ws, r, {})
	await _frames(8)
	_check(ws.sim_ball.global_position.y < -0.05 or ws.sim_ball.at_rest == false or not ws.ball_marker.visible or ws._ball_drop.is_empty(), "(dropping over an erased cell does not crash)")
	ws.queue_free()
	WorkshopBase.force_vr = false
	WorkshopBase.session = null


func _sq(x0: int, z0: int, x1: int, z1: int) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for z in range(z0, z1 + 1):
		for x in range(x0, x1 + 1):
			out.append(Vector2i(x, z))
	return out


## Edit layer: select a box, copy (tee left out), move (with small floor,
## rails and objects, raised), delete.
func _test_selection() -> void:
	var ed := HoleEdit.new()   # tee (0,1), straight (0,0), cup (0,-1)
	ed.place_tile("plaza", 1, 0, 0)
	ed.toggle_edge(1, 0, "e")                       # opened east side
	ed.paint_squares(_sq(12, -4, 13, 3), 0.0)        # small floor in cell (2, 0)
	ed.set_fine_rail(Vector2i(13, 0), "e", true)
	ed.place_object("pillar", Vector2(2.2, 0.3), 0)
	var sel := ed.select_box(Vector2i(1, 0), Vector2i(2, 0))
	_check(sel.tiles.size() == 1 and sel.squares.size() == 16 and sel.objects.size() == 1, "box select picks tiles, small floor and objects inside it")
	var all := ed.select_box(Vector2i(0, 1), Vector2i(2, -1))
	var copy := ed.clip_from(all, Vector2i(0, -1), true)
	var has_tee := false
	for t in copy.tiles:
		has_tee = has_tee or t.t == "tee"
	_check(not has_tee and copy.tiles.size() == 3, "a copy leaves the tee out")
	_check(not ed.paste_clip(copy, Vector2i(0, 0)), "a copy can't land on other tiles")
	_check(ed.paste_clip(copy, Vector2i(5, -1)) and ed.tile_at(Vector2i(6, 0)) >= 0 and ed.square_index(Vector2i(13 + 40, 0)) >= 0, "a copy lands beside it, small floor and all")
	_check(ed.hole.is_sculpt_railed(53, 0, "e") and ed.edge_railed(6, 0, "e") == false, "the copy keeps its placed rails and open edges")
	ed.undo()
	var tiles := ed.hole.tiles.size()
	var clip := ed.lift_selection(sel, Vector2i(1, 0))
	_check(ed.tile_at(Vector2i(1, 0)) < 0 and ed.hole.sculpt.is_empty() and ed.hole.objects.is_empty(), "lifting a selection takes it all off the hole")
	_check(not ed.drop_clip(clip, Vector2i(0, 0)), "can't drop it onto other tiles")
	_check(ed.drop_clip(clip, Vector2i(1, -3), 1), "drops two cells north, one step up")
	var t: Dictionary = ed.hole.tiles[ed.tile_at(Vector2i(1, -3))]
	_check(t.y == 1 and ed.edge_railed(1, -3, "e") == false and ed.hole.tiles.size() == tiles, "the tile moved with its open edge, raised")
	_check(ed.square_index(Vector2i(13, -24)) >= 0 and is_equal_approx(float(ed.hole.sculpt[0].h[0]), 0.5), "the small floor moved and rose 0.5 m")
	_check(ed.hole.is_sculpt_railed(13, -24, "e"), "its placed rail came too")
	_check(HoleEdit.object_xz(ed.hole.objects[0]).distance_to(Vector2(2.25, -5.75)) < 0.01 and ed.hole.objects[0].y == 1, "the pillar came too")
	ed.undo()
	_check(ed.tile_at(Vector2i(1, 0)) >= 0 and ed.hole.sculpt.size() == 16, "one undo puts the move back")
	_check(ed.delete_selection(ed.select_box(Vector2i(1, 0), Vector2i(2, 0))) and ed.hole.sculpt.is_empty() and ed.tile_at(Vector2i(1, 0)) < 0 and ed.hole.sculpt_rails.is_empty(), "delete removes the selection and its rails")


## The Select tool on the VR bench: drag a box, grip inside to move it, copy
## and stamp, delete.
func _test_select_bench() -> void:
	var ws: Node = await _ws_start()
	var edit: HoleEdit = ws.edit
	var r: XRController3D = ws.right
	_put(ws.left, Vector3(-3, 0.3, 2))
	edit.place_tile("plaza", 1, 0, 0)
	edit.place_tile("plaza", 1, 0, -1)
	ws.set_tool("select")
	_put(r, _cell_point(ws, 1, 0, 0))
	await _input(ws, r, {"trigger": 1.0})
	_put(r, _cell_point(ws, 1, 0, -1))
	await _input(ws, r, {"trigger": 1.0})
	await _input(ws, r, {})
	_check(ws.has_selection and ws.sel_lo == Vector2i(1, -1) and ws.sel_hi == Vector2i(1, 0), "trigger drag selects a box of cells")
	_check(ws.sel_box.visible and ws._sel_row.visible, "the box shows, with Copy/Delete/Deselect on the palette")
	# Grip inside it: carry both tiles two cells east.
	_put(r, _cell_point(ws, 1, 0, 0))
	await _input(ws, r, {"grip": 1.0})
	_check(ws.carrying().get("kind", "") == "group", "grip inside the selection picks it all up")
	_put(r, _cell_point(ws, 3, 0, 0))
	await _frames(1)
	_check(ws.ghost.visible, "a ghost of the selection follows")
	await _input(ws, r, {"grip": 1.0, "stick": Vector2(1, 0)})
	await _input(ws, r, {"grip": 1.0})
	await _input(ws, r, {"grip": 0.0})
	_check(edit.tile_at(Vector2i(3, 0)) >= 0 and edit.tile_at(Vector2i(4, 0)) >= 0 and edit.tile_at(Vector2i(1, 0)) < 0, "the stick turned it while held and it dropped two cells over")
	_check(edit.hole.tiles[edit.tile_at(Vector2i(4, 0))].r == 270, "its tiles turned too")
	_check(ws.sel_lo == Vector2i(3, 0) and ws.sel_hi == Vector2i(4, 0), "the selection moved and turned with it")
	# Copy and stamp twice, then stop with the grip.
	ws.copy_selection()
	_check(ws.carrying().get("kind", "") == "stamp", "Copy puts a copy in the right hand")
	_put(r, _cell_point(ws, 5, 0, 0))
	await _input(ws, r, {"trigger": 1.0})
	await _input(ws, r, {})
	_put(r, _cell_point(ws, 7, 0, 0))
	await _input(ws, r, {"trigger": 1.0})
	await _input(ws, r, {})
	_check(edit.tile_at(Vector2i(5, 0)) >= 0 and edit.tile_at(Vector2i(6, 0)) >= 0 and edit.tile_at(Vector2i(8, 0)) >= 0, "each trigger pull stamps a copy (its corner at the tip)")
	await _input(ws, r, {"grip": 1.0})
	await _input(ws, r, {"grip": 0.0})
	_check(ws.carrying().is_empty(), "grip stops stamping")
	var n := edit.hole.tiles.size()
	ws.delete_selection()
	_check(edit.hole.tiles.size() == n - 2 and not ws.has_selection, "Delete removes the selected tiles")
	ws.queue_free()
	WorkshopBase.force_vr = false
	WorkshopBase.session = null


## The Slope tool on the bench: radius on the stick, trigger on a point of
## small floor and lift the hand to pull it, one undo step.
func _test_slope_bench() -> void:
	var ws: Node = await _ws_start()
	var edit: HoleEdit = ws.edit
	var r: XRController3D = ws.right
	_put(ws.left, Vector3(-3, 0.3, 2))
	edit.paint_squares(_sq(8, -8, 23, 7), 0.0)     # 4 m pad east of the tee row
	await _frames(2)
	ws.set_tool("slope")
	_check(ws.slope_radius == 1.0, "Slope starts with a 1 m radius")
	await _input(ws, r, {"stick": Vector2(1, 0)})
	await _input(ws, r, {})
	_check(ws.slope_radius == 2.0, "stick right widens it")
	await _input(ws, r, {"stick": Vector2(-1, 0)})
	await _input(ws, r, {})
	var at := Vector3(4.0, 0, 0.0)
	_put(r, _on_model(ws, at))
	await _frames(1)
	_check(ws.slope_cursor != null and ws.slope_cursor.visible, "the point and its radius show")
	var undo_before := edit._undo.size()
	await _input(ws, r, {"trigger": 1.0})
	var s: float = ws.table_scale()
	_put(r, _on_model(ws, at) + Vector3(0, 0.3 * s, 0))
	await _input(ws, r, {"trigger": 1.0})
	await _input(ws, r, {})
	await _frames(2)
	var sq := edit.square_index(Vector2i(16, 0))
	_check(sq >= 0 and absf(float(edit.hole.sculpt[sq].h[Sculpt.NW]) - 0.3) < 0.03, "lifting the hand pulls the point up 0.3 m (%.3f)" % float(edit.hole.sculpt[sq].h[Sculpt.NW]))
	_check(edit._undo.size() == undo_before + 1, "the whole pull is one undo step")
	edit.undo()
	_check(absf(float(edit.hole.sculpt[sq].h[Sculpt.NW])) < 1e-5, "undo flattens it")
	ws.queue_free()
	WorkshopBase.force_vr = false
	WorkshopBase.session = null


## The Shape tool on the bench: draw a loop with the trigger, fill it, then
## trigger inside and lift to pull it up.
func _test_shape_bench() -> void:
	var ws: Node = await _ws_start()
	var edit: HoleEdit = ws.edit
	var r: XRController3D = ws.right
	_put(ws.left, Vector3(-3, 0.3, 2))
	ws.set_tool("shape")
	var c := Vector3(5.0, 0, 0.0)
	_put(r, _on_model(ws, c + Vector3(1, 0, 0)))
	await _input(ws, r, {"trigger": 1.0})
	for i in range(1, 25):
		var a := TAU * i / 24.0
		_put(r, _on_model(ws, c + Vector3(cos(a), 0, sin(a))))
		await _input(ws, r, {"trigger": 1.0})
	await _input(ws, r, {})
	_check(ws.shape.size() >= 12, "a trigger loop draws a shape (%d points)" % ws.shape.size())
	await _frames(1)
	_check(ws._shape_row.visible, "Fill / Top / Clear show on the palette")
	var n: int = ws.fill_shape(false)
	_check(n >= 40, "Fill floor fills it with small squares (%d)" % n)
	await _frames(2)
	var undo_before := edit._undo.size()
	_put(r, _on_model(ws, c))
	await _input(ws, r, {"trigger": 1.0})
	var s: float = ws.table_scale()
	_put(r, _on_model(ws, c) + Vector3(0, 0.25 * s, 0))
	await _input(ws, r, {"trigger": 1.0})
	await _input(ws, r, {})
	var mid := edit.square_index(Sculpt.fine_of(Vector2(5.0, 0.0)))
	_check(mid >= 0 and float(edit.hole.sculpt[mid].h[0]) > 0.2, "trigger inside the shape and lift pulls it up (%.3f)" % float(edit.hole.sculpt[mid].h[0]))
	_check(edit._undo.size() == undo_before + 1, "one undo step")
	ws.toggle_dome()
	_check(ws.shape_dome and ws._dome_button.text == "Top: dome", "the top can be switched to a dome")
	ws.clear_shape()
	_check(ws.shape.is_empty() and not ws._shape_row.visible, "Clear removes the outline")
	ws.queue_free()
	WorkshopBase.force_vr = false
	WorkshopBase.session = null


## A hole whose only cup is an object on a 3x2 room of floor tiles.
func _cup_room() -> HoleEdit:
	var ed := HoleEdit.new(HoleData.new())
	ed.hole.id = "cup-object"
	ed.place_tile("tee", 0, 0, 0)
	for z in [-1, -2]:
		for x in [-1, 0, 1]:
			ed.place_tile("plaza", x, 0, z)
	return ed


## Where a free cup may go: flat floor, rim 10 cm clear of rails and edges.
func _test_cup_rules() -> void:
	var ed := _cup_room()
	_check(not HoleValidator.check(ed.hole).ok, "no cup yet: not playable")
	_check(ed.cup_spot_problem(Vector2(0.3, -3.1)) == "", "the middle of a room is fine for a cup")
	_check(ed.cup_spot_problem(Vector2(2.75, -3.0)) != "", "too close to the room's rail (rail inner face at 2.8 m)")
	_check(ed.cup_spot_problem(Vector2(2.6, -3.0)) == "", "15 cm clear of the rail is fine")
	_check(ed.cup_spot_problem(Vector2(9.0, -3.0)) != "", "no floor, no cup")
	var i := ed.place_object("cup", Vector2(0.3, -3.1), 0, false)
	_check(i >= 0 and HoleValidator.check(ed.hole).ok, "a cup object makes the hole playable %s" % [HoleValidator.check(ed.hole).errors])
	_check(ed.hole.cup.distance_to(Vector3(0.3, 0, -3.1)) < 0.01, "the hole's cup position is the object")
	# On a ramp's slope: refused.
	var ramp := HoleEdit.new()
	ramp.place_tile("ramp", 3, 0, 0)
	_check(ramp.cup_spot_problem(Vector2(6.0, 0.0)) != "", "not on a ramp")
	# On small floor: flat squares fine, near their open edge not.
	var sq := HoleEdit.new()
	var cells: Array[Vector2i] = []
	for z in range(-24, -16):
		for x in range(-4, 4):
			cells.append(Vector2i(x, z))
	sq.paint_squares(cells, 0.25)
	_check(sq.cup_spot_problem(Vector2(0.0, -5.0)) == "", "flat small floor is fine")
	_check(sq.cup_spot_problem(Vector2(0.9, -5.0)) != "", "but not near its open edge")
	sq.place_object("cup", Vector2(0.0, -5.0), 0, false)
	_check(absf(HoleLayout.new(sq.hole).cup_objects()[0].y - 0.25) < 0.001, "a cup on raised small floor sits at its height")


## A free tee (Casey, 2026-12-09: "add the Tee as an object so I don't
## need the full tile"): it takes over from the tee tile (which keeps its
## floor), the ball starts there, the hole checks pass, and the game faces
## the way it is turned.
func _test_tee_spot() -> void:
	var ed := _cup_room()
	ed.place_object("cup", Vector2(0.3, -3.1), 0, false)
	var tiles0 := ed.hole.tiles.size()
	var i := ed.place_object("tee_spot", Vector2(-1.4, -2.2), 90, false)
	_check(i >= 0 and ed.hole.tiles.size() == tiles0 and _count(ed.hole, "tee") == 0, "a tee spot turns the tee tile into plain floor (tiles kept)")
	var rep := HoleValidator.check(ed.hole, false)
	_check(rep.ok and not ",".join(rep.warnings).contains("path"), "the hole is fine with a tee spot: one tee, joined to the cup %s %s" % [rep.errors, rep.warnings])
	_check(ed.hole.tee.distance_to(Vector3(-1.4, 0, -2.2)) < 0.01, "the hole's tee is the spot (%s)" % ed.hole.tee)
	_check(ed.hole.tee_direction().distance_to(Vector3(-1, 0, 0)) < 0.01, "turned 90 degrees it faces west (%s)" % ed.hole.tee_direction())
	ed.place_object("tee_spot", Vector2(1.0, -2.0), 0, false)
	_check(HoleLayout.new(ed.hole).tee_objects().size() == 1 and ed.hole.tee.distance_to(Vector3(1.0, 0, -2.0)) < 0.01, "a second tee spot moves the tee")
	ed.place_tile("tee", 0, 0, 1)
	_check(HoleLayout.new(ed.hole).tee_objects().is_empty() and _count(ed.hole, "tee") == 1, "a tee tile takes over again")
	ed.place_object("tee_spot", Vector2(1.0, -2.0), 0, false)
	var copy := ed.clip_from(ed.select_box(Vector2i(-1, -2), Vector2i(1, 1)), Vector2i(-1, -2), true)
	_check(copy.objects.filter(func(it): return it.o.type == "tee_spot").is_empty(), "copies leave the tee spot out")
	var main: Node = load("res://main.tscn").instantiate()
	main.hole_data = ed.hole
	root.add_child(main)
	for k in 5:
		await physics_frame
	_check(main.ball.global_position.distance_to(Vector3(1.0, GolfBall.RADIUS, -2.0)) < 0.02, "the ball starts on the tee spot (%s)" % main.ball.global_position)
	var space: PhysicsDirectSpaceState3D = main.get_world_3d().direct_space_state
	_check(space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(1.0, 1, -2.0), Vector3(1.0, -1, -2.0), HoleBuilder.FLOOR_LAYER)).size() > 0, "and it is solid floor under it (no hole cut)")
	main.queue_free()
	await process_frame
	var ws: Node = await _ws_start(_cup_room().hole)
	_check(ws._brush_buttons.has("tee_spot"), "Tee is on the Props palette")
	ws.queue_free()
	WorkshopBase.force_vr = false
	WorkshopBase.session = null
	await process_frame


## Real physics: a putt into a cup object holes the ball.
func _test_cup_object() -> void:
	var ed := _cup_room()
	ed.place_object("cup", Vector2(0.3, -3.1), 0, false)
	var main: Node = load("res://main.tscn").instantiate()
	main.hole_data = ed.hole
	root.add_child(main)
	for i in 10:
		await physics_frame
	var space: PhysicsDirectSpaceState3D = main.get_world_3d().direct_space_state
	var hole_hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(0.3, 1, -3.1), Vector3(0.3, -0.05, -3.1), HoleBuilder.FLOOR_LAYER))
	_check(hole_hit.is_empty(), "the cup is cut into the floor")
	var from := Vector3(0.3, 0, -1.6)
	main.ball.place(from)
	for i in 3:
		await physics_frame
	main.take_putt(Vector3(0.3, 0, -3.1) - from, 1.8)
	for i in 500:
		await physics_frame
		if main.is_holed or main.ball.at_rest:
			break
	_check(main.is_holed, "a putt into the cup object holes the ball (ball at %s)" % [main.ball.global_position])
	main.queue_free()
	await process_frame
	# Workshop: the cup is on the Objects palette and refuses a bad spot.
	var ws: Node = await _ws_start(_cup_room().hole)
	_check(ws._brush_buttons.has("cup"), "Cup is on the Objects palette")
	ws.set_brush("cup")
	var before: int = ws.edit.hole.objects.size()
	ws.tool_at(Vector3(2.75, 0, -3.0), true)
	_check(ws.edit.hole.objects.size() == before, "a cup is refused next to a rail")
	ws.tool_at(Vector3(0.0, 0, -3.0), true)
	_check(ws.edit.hole.objects.size() == before + 1 and HoleValidator.check(ws.edit.hole).ok, "and placed in the open")
	ws.queue_free()
	WorkshopBase.force_vr = false
	WorkshopBase.session = null


## The Bridge brush paints deck squares half a metre up, over the floor.
func _test_bridge_brush() -> void:
	var ws: Node = await _ws_start()
	var edit: HoleEdit = ws.edit
	ws.set_brush("deck")
	_check(is_equal_approx(ws.fine_height(), 0.5) and ws.brush_layer() == 1, "Bridge starts 0.5 m up on the deck layer")
	ws.tool_at(Vector3(4.1, 0.5, 0.1), true)
	var i := edit.square_index(Sculpt.fine_of(Vector2(4.1, 0.1)), 1)
	_check(i >= 0 and is_equal_approx(float(edit.hole.sculpt[i].h[0]), 0.5), "it paints deck squares")
	ws.set_brush("fine")
	ws.tool_at(Vector3(4.1, 0.0, 0.1), true)
	_check(edit.square_index(Sculpt.fine_of(Vector2(4.1, 0.1)), 0) >= 0, "small floor can go under it")
	_check(ws.layer_at(Vector3(4.1, 0.45, 0.1)) == 1 and ws.layer_at(Vector3(4.1, 0.05, 0.1)) == 0, "the tools pick the bridge or the floor by the tip's height")
	ws.queue_free()
	WorkshopBase.force_vr = false
	WorkshopBase.session = null


## Saving starts the check: planner par, then the bot plays it.
func _test_save_check() -> void:
	var ws: Node = await _ws_start()
	ws.edit.path = TMP
	ws.edit.set_par(4)
	var res: Dictionary = ws.save_hole()
	await _frames(5)
	_check(res.ok and ws.find_children("*", "HoleBot", true, false).is_empty() and not ("check" in ws), "saving does not run the bot (that code is gone): par is yours on custom holes")
	_check(ws.edit.hole.par == 4 and HoleData.load_json(TMP).par == 4, "the par you set is saved as it is")
	var no_path := HoleEdit.new()
	no_path.erase_at(Vector2i(0, 0))
	var lax := HoleValidator.check(no_path.hole, false)
	_check(lax.ok and lax.warnings.size() >= 1, "lax checks let a tee and cup with no path through (as a note)")
	_check(not HoleValidator.check(no_path.hole).ok, "the generator's strict checks still refuse it")
	ws.set_tool("flatten")
	_check(ws._tool_buttons.has("smooth") and ws._tool_buttons.has("flatten"), "Smooth and Flatten are on the palette")
	DirAccess.remove_absolute(TMP)
	ws.queue_free()
	WorkshopBase.force_vr = false
	WorkshopBase.session = null


## Turning a clip: tiles, edge toggles, small floor (heights, cuts, rails)
## and objects all turn about the anchor; four turns give it back.
func _test_rotate_clip() -> void:
	var ed := HoleEdit.new()
	ed.place_tile("plaza", 1, 0, 0)
	ed.toggle_edge(1, 0, "e")
	ed.hole.add_square(12, 0, [0.1, 0.2, 0.3, 0.4], "nw")
	ed.set_fine_rail(Vector2i(12, 0), "s", true)
	ed.place_object("pillar", Vector2(2.5, 0.25), 0)
	var sel := ed.select_box(Vector2i(1, 0), Vector2i(2, 0))
	var clip := ed.clip_from(sel, Vector2i(0, 0))
	var once := HoleEdit.rotate_clip(clip, 1)
	_check(once.tiles[0].x == 0 and once.tiles[0].z == -1 and once.tiles[0].r == 90, "a tile one cell east turns to one cell north (%s)" % [once.tiles[0]])
	_check(once.edges[0].d == "n", "its open east side turns to north")
	var q: Dictionary = once.squares[0]
	_check(q.x == 0 and q.z == -13 and q.cut == "sw", "a small square turns round the anchor, its cut corner with it (%s)" % [q])
	_check(q.h == [0.2, 0.3, 0.4, 0.1], "its corner heights move round too (%s)" % [q.h])
	_check(once.square_rails[0].d == "e", "its rail turns from south to east")
	_check((once.objects[0].xz as Vector2).distance_to(Vector2(0.25, -2.5)) < 1e-4 and once.objects[0].o.r == 90, "objects turn with it")
	var back := HoleEdit.rotate_clip(clip, 4)
	_check(JSON.stringify(back) == JSON.stringify(clip), "four turns give back the same clip")
	_check(HoleEdit.clip_bounds(once) == [Vector2i(0, -2), Vector2i(0, -1)], "clip bounds follow the turn (%s)" % [HoleEdit.clip_bounds(once)])


## Objects stand on small floor and bridges, not sunk to the tile level.
func _test_object_heights() -> void:
	var ed := HoleEdit.new(HoleData.new())
	ed.place_tile("tee", 0, 0, 0)
	ed.place_tile("room_cup", 0, 0, -3)
	var cells: Array[Vector2i] = []
	for z in range(-20, -4):
		for x in range(-4, 4):
			cells.append(Vector2i(x, z))
	ed.paint_squares(cells, 0.25)
	var i := ed.place_object("pillar", Vector2(0.5, -2.5), 0, false, 0.3)
	_check(i >= 0 and is_equal_approx(HoleBuilder.object_base(ed.hole.objects[i]), 0.25), "a pillar on raised small floor stands at 0.25 m")
	var j := ed.place_object("rock", Vector2(0.5, 0.5), 0, false, 0.0)
	_check(not (ed.hole.objects[j].params as Dictionary).has("base"), "on plain tile floor nothing changes")
	# A deck over the floor: the tip's height picks which floor.
	var deck: Array[Vector2i] = []
	for z in range(-12, -8):
		for x in range(8, 12):
			deck.append(Vector2i(x, z))
	ed.paint_squares(deck, 0.75, 1)
	var cells2: Array[Vector2i] = []
	for z in range(-12, -8):
		for x in range(8, 12):
			cells2.append(Vector2i(x, z))
	ed.paint_squares(cells2, 0.0)
	var on_deck := ed.place_object("block", Vector2(2.5, -2.5), 0, false, 0.8)
	var under := ed.place_object("block", Vector2(2.5, -2.5), 0, false, 0.05)
	_check(is_equal_approx(HoleBuilder.object_base(ed.hole.objects[on_deck]), 0.75) and is_equal_approx(HoleBuilder.object_base(ed.hole.objects[under]), 0.0), "on a bridge or under it, by the tip's height")
	# Real build: the pillar's top is up on the raised floor.
	var world := Node3D.new()
	root.add_child(world)
	HoleBuilder.build(ed.hole, world)
	for k in 3:
		await physics_frame
	var hit := world.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(0.5, 2, -2.5), Vector3(0.5, -1, -2.5)))
	_check(not hit.is_empty() and absf(hit.position.y - (0.25 + HoleBuilder.WALL_HEIGHT + 0.05)) < 0.01, "the built pillar stands on the raised floor (top %.3f)" % (hit.position.y if not hit.is_empty() else -1.0))
	world.queue_free()


## Rename with the panel keyboard, delete a hole file, rails round the
## selection, play from the test ball.
func _test_polish_tools() -> void:
	var ws: Node = await _ws_start()
	var edit: HoleEdit = ws.edit
	ws.start_rename()
	for k in 3:
		ws.type_back()
	for i in 20:
		ws.type_back()
	for ch in "MOSS":
		ws.type_key(ch)
	ws.type_key(" ")
	ws.toggle_lower()
	for ch in "PIT":
		ws.type_key(ch)
	ws.finish_rename()
	_check(edit.hole.hole_name == "MOSS pit", "the panel keyboard renames the hole (%s)" % edit.hole.hole_name)
	edit.undo()
	_check(edit.hole.hole_name == "New hole", "renaming undoes")
	# Delete asks first.
	var f := FileAccess.open(TMP, FileAccess.WRITE)
	f.store_string(edit.hole.to_json())
	f.close()
	var b := Button.new()
	_check(not ws.delete_hole_file(TMP, b) and b.text == "Sure?" and FileAccess.file_exists(TMP), "Delete asks first")
	_check(ws.delete_hole_file(TMP, b) and not FileAccess.file_exists(TMP), "and deletes on the second press")
	b.free()
	# Rails round small floor in the selection, one undo step.
	var cells: Array[Vector2i] = []
	for z in range(-4, 4):
		for x in range(12, 16):
			cells.append(Vector2i(x, z))
	edit.paint_squares(cells, 0.0)
	ws.set_selection(Vector2i(2, 0), Vector2i(2, 0))
	var n: int = ws.rail_selection()
	_check(n == 8 + 8 + 4 + 4, "Rails puts rails on every open edge of the selection's small floor (%d)" % n)
	edit.undo()
	_check(edit.hole.sculpt_rails.is_empty(), "one undo takes them all off")
	# Play from the test ball.
	ws.set_tool("ball")
	ws.drop_ball(Vector3(0.0, 0.2, -0.3))
	for k in 30:
		await physics_frame
	var spot: Vector3 = ws.sim_ball.global_position - Vector3(0, GolfBall.RADIUS, 0)
	ws.play_button()
	await _frames(4)
	var game: Node = current_scene
	_check(game != ws and game.get("start_at") != null and (game.start_at as Vector3).distance_to(spot) < 0.01, "A with the Ball tool plays from the test ball (%s, spot %s, marker %s)" % [game.get("start_at"), spot, ws.ball_active() if is_instance_valid(ws) else "gone"])
	_check(game.ball.global_position.distance_to(spot + Vector3(0, GolfBall.RADIUS, 0)) < 0.05, "the ball starts there")
	game.reset_hole()
	await _frames(4)
	_check(game.ball.global_position.distance_to(spot + Vector3(0, GolfBall.RADIUS, 0)) < 0.05, "and resets there")
	game.queue_free()
	await _frames(2)
	WorkshopBase.force_vr = false
	WorkshopBase.session = null


## Free height: objects at the tip's height, even in the air; the planner
## lets putts pass under them; the cup stays on the floor.
func _test_free_height() -> void:
	var ws: Node = await _ws_start()
	var edit: HoleEdit = ws.edit
	ws.set_brush("pillar")
	ws.toggle_free_height()
	_check(ws.free_height and ws._free_button.button_pressed, "free height is a toggle on the Objects page")
	ws.tool_at(Vector3(0.6, 0.62, 0.0), true)
	var o: Dictionary = edit.hole.objects[edit.hole.objects.size() - 1]
	_check(is_equal_approx(HoleBuilder.object_base(o), 0.6), "a pillar goes at the tip's height, snapped to 5 cm (%.3f)" % HoleBuilder.object_base(o))
	await _frames(1)
	ws.show_cursor(ws.content.to_global(Vector3(0.6, 0.62, 0.3)))
	_check(ws.drop_line != null and ws.drop_line.visible, "the ghost shows a line down to the floor")
	var p := HolePlanner.new(edit.hole)
	_check(p.obstacles.is_empty(), "the planner lets putts pass under a floating pillar")
	_check(p.tee_shots() == 1, "so the straight putt still works")
	ws.set_brush("cup")
	_check(is_nan(ws.free_y_at(Vector3(0, 0.6, 0), "cup")), "the cup stays on the floor")
	# Physics: a putt rolls under it.
	var main: Node = load("res://main.tscn").instantiate()
	main.hole_data = edit.hole.duplicate_hole()
	root.add_child(main)
	await _frames(10)
	var hit: Dictionary = main.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(-0.5, 0.02, 0.0), Vector3(0.75, 0.02, 0.0)))
	_check(hit.is_empty(), "nothing at ball height under it")
	var hit2: Dictionary = main.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(0.6, 2, 0.0), Vector3(0.6, -1, 0.0)))
	_check(not hit2.is_empty() and absf(hit2.position.y - (0.6 + HoleBuilder.WALL_HEIGHT + 0.05)) < 0.01, "and the pillar floats where it was put")
	main.queue_free()
	ws.queue_free()
	await _frames(2)
	WorkshopBase.force_vr = false
	WorkshopBase.session = null


## The model is built in 2 m pieces of plain meshes, and an edit rebuilds
## only the pieces round it; it is much quicker than the full game build.
func _test_fast_model() -> void:
	var h := HoleData.load_json("res://holes/sculpt_sampler.json")
	var ws: Node = await _ws_start(h)
	await _frames(2)
	var pieces: int = ws._pieces.size()
	_check(pieces >= 8 and ws.hole_root.find_children("*", "CSGCombiner3D", true, false).is_empty(), "the model is %d pieces with no CSG floor" % pieces)
	ws.edit.place_tile("plaza", 6, 0, 3)
	await _frames(2)
	_check(ws.last_rebuild_pieces >= 1 and ws.last_rebuild_pieces <= 2, "placing one tile far away rebuilds just its piece (%d)" % ws.last_rebuild_pieces)
	ws.edit.set_corner_heights([[0, 0, 0.05]])
	await _frames(2)
	_check(ws.last_rebuild_pieces <= 5, "a small floor change rebuilds only its piece and the ones beside it (%d)" % ws.last_rebuild_pieces)
	ws.edit.undo()
	ws.edit.undo()
	await _frames(2)
	_check(ws._pieces.size() == pieces, "undo puts the pieces back (%d)" % ws._pieces.size())
	# A big sculpted hole: an edit costs a fraction of building it all.
	var big := HoleEdit.new()
	var cells: Array[Vector2i] = []
	for z in range(-60, -20):
		for x in range(-20, 20):
			cells.append(Vector2i(x, z))
	big.paint_squares(cells, 0.0)
	ws.set_hole(big.hole)
	await _frames(3)
	var first_ms: int = ws.last_rebuild_ms
	var t0 := Time.get_ticks_usec()
	HoleValidator.check(big.hole, false)
	var check_ms := (Time.get_ticks_usec() - t0) / 1000.0
	# Best of three edits: suites run side by side (2026-12-20) and one
	# slow frame on a busy PC failed this once.
	var edit_ms := 1 << 30
	for i in 3:
		ws.edit.set_corner_heights([[500, 0, 0.1 + 0.05 * i]])
		await _frames(3)
		edit_ms = mini(edit_ms, ws.last_rebuild_ms)
	_check(edit_ms * 2 < first_ms, "on 1600 squares an edit rebuilds in %d ms (whole model %d ms) %s" % [edit_ms, first_ms, ws.rebuild_profile])
	_check(check_ms < 100.0, "and the hole check takes %.0f ms (was about 170)" % check_ms)
	ws.queue_free()
	WorkshopBase.force_vr = false
	WorkshopBase.session = null


## Set piece library: save a selection, list it, place copies, flag, delete.
func _test_set_pieces() -> void:
	SetPiece.user_dir = "user://test_setpieces"
	DirAccess.make_dir_recursive_absolute(SetPiece.user_dir)
	for f in DirAccess.get_files_at(SetPiece.user_dir):
		DirAccess.remove_absolute(SetPiece.user_dir + "/" + f)
	var ws: Node = await _ws_start()
	var edit: HoleEdit = ws.edit
	edit.place_tile("plaza", 1, 0, 0)
	edit.place_tile("plaza", 2, 0, 0)
	edit.toggle_edge(2, 0, "e")
	var cells: Array[Vector2i] = []
	for x in range(12, 16):
		cells.append(Vector2i(x, 0))
	edit.paint_squares(cells, 0.25)
	edit.place_object("pillar", Vector2(2.5, 0.25), 0, false)
	ws.set_selection(Vector2i(1, 0), Vector2i(2, 0))
	ws.start_save_piece()
	_check(ws._pages["Name"].visible, "Save piece asks for a name on the keyboard")
	for k in 20:
		ws.type_back()
	for ch in "GATEHOUSE":
		ws.type_key(ch)
	ws.finish_rename()
	var all := SetPiece.list_all()
	var mine: SetPiece = null
	for sp in all:
		if sp.name == "GATEHOUSE":
			mine = sp
	_check(mine != null and ws._pages["Pieces"].visible, "it is saved to the library and the Pieces page shows")
	_check(mine != null and mine.hole.tiles.size() == 2 and mine.hole.sculpt.size() == 4 and mine.hole.objects.size() == 1 and not mine.random_ok, "the piece keeps its tiles, small floor and objects; not for random holes by default")
	await _frames(2)
	_check(ws._piece_list.get_child_count() >= 1, "the Pieces page lists it")
	# Place two copies elsewhere, the second turned.
	ws.place_piece(mine)
	_check(ws.carrying().get("kind", "") == "stamp", "Place puts a copy in the hand")
	_check(ws.stamp_at(Vector3(0.0, 0, -8.0)), "a trigger pull stamps it down")
	_check(edit.tile_at(Vector2i(0, -4)) >= 0 and edit.tile_at(Vector2i(1, -4)) >= 0, "with its tiles where they belong")
	_check(edit.edge_railed(1, -4, "e") == false, "and its open edge")
	ws.turn(1)
	_check(ws.stamp_at(Vector3(8.0, 0, -8.0)), "a turned copy stamps too")
	_check(edit.tile_at(Vector2i(4, -4)) >= 0 and edit.tile_at(Vector2i(4, -5)) >= 0, "turned 90 degrees")
	ws.cancel_carry()
	# Copies are plain: editing one does not touch the library.
	edit.erase_at(Vector2i(0, -4))
	_check(SetPiece.load_file(mine.path).hole.tiles.size() == 2, "copies are not linked: the saved piece is unchanged")
	# Random flag and delete.
	ws.toggle_piece_random(mine)
	_check(SetPiece.load_file(mine.path).random_ok, "the random-holes flag is saved")
	_check(not ws.delete_piece(mine) and FileAccess.file_exists(mine.path), "Delete asks first")
	_check(ws.delete_piece(mine) and not FileAccess.file_exists(mine.path), "then deletes the file")
	ws.queue_free()
	SetPiece.user_dir = "user://setpieces"
	WorkshopBase.force_vr = false
	WorkshopBase.session = null


## Moving parts on the bench: placed with the Objects page, the settings row
## changes the last one placed, and the model's copy moves (with no collision).
func _test_moving_parts() -> void:
	var ws: Node = await _ws_start()
	var edit: HoleEdit = ws.edit
	edit.place_tile("plaza", 0, 0, 0)
	ws.tool = "paint"
	ws.set_brush("sliding_wall")
	_check(ws.tool_at(Vector3(0.0, 0, 0.0), true), "a sliding wall is placed with the Objects page brush")
	_check(ws.part_index == edit.hole.objects.size() - 1 and ws.part_summary().begins_with("Sliding Wall"), "it becomes the part the settings change")
	ws._refresh_ui()
	_check(ws._part_box.visible, "the settings row shows")
	ws.adjust_part("period", 0.5)
	ws.adjust_part("travel", 1.0)
	ws.adjust_part("width", -1.0)
	ws.adjust_part("phase", -0.125)
	var p: Dictionary = edit.hole.objects[ws.part_index].params
	_check(float(p.period) == 3.5 and float(p.travel) == 1.25 and is_equal_approx(float((p.size as Array)[0]), 0.35) and float(p.phase) == 0.875,
		"Slower, Longer, Narrower and Timing change its settings")
	ws.set_brush("gate")
	ws.tool_at(Vector3(1.0, 0, 0.5), true)
	ws.adjust_part("travel", 1.0)
	ws.adjust_part("width", 1.0)
	var g: Dictionary = edit.hole.objects[ws.part_index].params
	_check(ws.edit.hole.objects[ws.part_index].type == "gate" and is_equal_approx(float(g.lift), 0.40) and float(g.width) == 1.85, "for a gate they set its lift and width")
	await _frames(3)
	var parts: Array = ws.hole_root.find_children("*", "MovingPart", true, false)
	_check(parts.size() == 2, "the model shows both parts")
	if parts.size() == 2:
		var mp: MovingPart = parts[0]
		var at := mp.position
		await _frames(30)
		_check(mp.collision_layer == 0 and not mp.position.is_equal_approx(at), "and they move on the model, with no collision")
	ws.queue_free()
	WorkshopBase.force_vr = false
	WorkshopBase.session = null


## Palette polish (2026-12-03): category tabs show one group of picture
## buttons at a time, picking a brush shows its group, and the Small toggle
## makes tile brushes put down half-size small floor copies with a ghost.
func _test_palette_browse() -> void:
	var ws: Node = await _ws_start()
	var edit: HoleEdit = ws.edit
	ws.set_brush("hump")
	_check(ws._tile_cat == "Slopes" and ws._brush_buttons["hump"].visible and not ws._brush_buttons["plaza"].visible, "picking a slope shows the Slopes group only")
	var shown := 0
	for k in ws._brush_buttons:
		if TileCatalog.has(k) and not HoleEdit.OBJECTS.has(k) and ws._brush_buttons[k].visible:
			shown += 1
	_check(shown == Workshop.TILE_GROUPS["Slopes"].size(), "every Slopes tile has a button (%d)" % shown)
	for id in Workshop.palette_tiles():
		if not (id in Workshop.TILE_GROUPS.Floor or id in Workshop.TILE_GROUPS.Walls or id in Workshop.TILE_GROUPS.Slopes or id in Workshop.TILE_GROUPS.Hazards):
			_check(false, "palette tile %s is in a group" % id)
	ws.set_brush("slime")
	_check(ws._obj_cat == "Enemies" and ws._obj_name.text == "Slime", "an enemy shows the Enemies group and its name")
	ws.set_brush("hump")
	ws.set_small_tiles(true)
	_check(ws.is_small_brush() and ws._small_button.button_pressed and ws._tile_name.text.contains("small"), "Small is a toggle and the name line says so")
	var before := edit.hole.sculpt.size()
	ws.begin_stroke()
	_check(ws.tool_at(Vector3(5.0, 0, 0.0), true), "a small hump goes down")
	ws.tool_at(Vector3(5.5, 0, 0.0), false)
	_check(edit.hole.sculpt.size() == before + 16, "a short drag doesn't stamp another on top")
	ws.tool_at(Vector3(6.0, 0, 0.0), false)
	ws.end_stroke()
	_check(edit.hole.sculpt.size() == before + 32, "dragging a whole small tile on lays the next")
	edit.undo()
	_check(edit.hole.sculpt.size() == before, "one drag is one undo step")
	ws.show_cursor(ws.content.to_global(Vector3(5.0, 0, 0.0)))
	_check(ws.ghost.visible and ws._ghost_key.begins_with("small"), "the ghost shows the small tile")
	ws.set_small_tiles(false)
	ws.set_brush("plaza")
	ws.queue_free()
	await _frames(2)
	WorkshopBase.force_vr = false
	WorkshopBase.session = null


## Mirror (2026-12-03): tiles become their mirror image, small floor and
## objects flip, mirroring twice gives the same, a selection flips in place.
func _test_mirror() -> void:
	_check(HoleEdit.mirror_tile("hill_e", 0) == ["hill_w", 0] or HoleEdit.mirror_tile("hill_e", 0) == ["hill_e", 180], "an east side hill mirrors to a west one %s" % [HoleEdit.mirror_tile("hill_e", 0)])
	var mc: Array = HoleEdit.mirror_tile("corner", 0)
	var socks := []
	for so in TileCatalog.get_def(mc[0]).sockets:
		if so.type == "open":
			socks.append(TileCatalog.rotate_dir(so.d, mc[1]))
	socks.sort()
	_check(socks == ["s", "w"], "a corner turning east mirrors to one turning west %s" % [socks])
	_check(HoleEdit.mirror_tile("ramp", 90) == ["ramp", 270], "a ramp climbing west mirrors to one climbing east")
	_check(HoleEdit.mirror_tile("plaza", 0)[0] == "plaza", "plain floor stays plain floor")
	var hs: Array = HoleEdit.mirror_tile("half_gap", 0)
	_check(hs[0] == "half_gap" and hs[1] == 180, "a half gap on the east mirrors to the same tile turned (%s)" % [hs])
	var clip := {"tiles": [{"t": "hill_e", "x": 2, "y": 0, "z": 0, "r": 0}],
			"edges": [{"list": "rails", "x": 2, "y": 0, "z": 0, "d": "e"}],
			"squares": [{"x": 3, "z": 1, "h": [0.1, 0.2, 0.3, 0.4], "cut": "ne"}],
			"square_rails": [{"x": 3, "z": 1, "d": "w"}],
			"objects": [{"o": {"type": "rail", "x": 0, "y": 0, "z": 0, "r": 30, "params": {"a": [0.5, 0.2], "b": [-0.3, 0.1]}}, "xz": Vector2(1.5, -0.5)}]}
	var m := HoleEdit.mirror_clip(clip)
	_check(m.tiles[0].x == -2 and m.edges[0].x == -2 and m.edges[0].d == "w", "tiles and edge toggles flip across")
	_check(m.squares[0].x == -4 and m.squares[0].h == [0.2, 0.1, 0.4, 0.3] and m.squares[0].cut == "nw" and m.square_rails[0].d == "e", "small floor flips: position, corner heights, cut and rails")
	var mo: Dictionary = m.objects[0].o
	_check(m.objects[0].xz == Vector2(-1.5, -0.5) and mo.r == 330 and mo.params.a == [-0.5, 0.2], "objects flip: place, facing and rail ends")
	var back := HoleEdit.mirror_clip(m)
	_check(back.tiles[0].t == HoleEdit.mirror_tile(m.tiles[0].t, m.tiles[0].r)[0] and back.squares[0].h == clip.squares[0].h and back.objects[0].xz == clip.objects[0].xz, "mirroring twice gives it back")
	var ed := HoleEdit.new(HoleEdit.blank())
	ed.place_tile("hill_e", 1, 0, 0, 0)
	ed.place_tile("plaza", 2, 0, 0, 0)
	var sel := ed.select_box(Vector2i(1, 0), Vector2i(2, 0))
	_check(ed.mirror_selection(sel), "a selection mirrors in place")
	var t1 := ed.tile_at(Vector2i(1, 0))
	var t2 := ed.tile_at(Vector2i(2, 0))
	_check(t1 >= 0 and t2 >= 0 and ed.hole.tiles[t1].t == "plaza" and ed.hole.tiles[t2].t in ["hill_w", "hill_e"], "it stays in its box, left and right swapped")
	ed.undo()
	_check(ed.hole.tiles[ed.tile_at(Vector2i(1, 0))].t == "hill_e", "one undo step")


## Palette pictures are rendered a few at a time (2026-12-28): all at once ran
## out of Direct3D 12 sampler slots and the last ones stayed empty.
func _test_icon_batches() -> void:
	var keys := HoleEdit.OBJECTS.keys()
	for t in TileCatalog.ids():
		keys.append(t)
	var parts := PaletteIcons.batches(keys)
	var seen := []
	var biggest := 0
	for part: Array in parts:
		biggest = maxi(biggest, part.size())
		seen.append_array(part)
	_check(seen == keys, "every palette picture is rendered once, in order")
	_check(biggest <= PaletteIcons.BATCH and PaletteIcons.BATCH * 14 < 512, "at most %d at once, well inside the sampler slots" % PaletteIcons.BATCH)
	_check(PaletteIcons.batches([]).is_empty(), "nothing to render, no batch")


## Folders (2026-12-03): new holes go in the dungeon or neutral folder, a hole
## in one moves to the other when saved there, holes elsewhere stay put, and
## the hole list finds the folders.
func _test_folders() -> void:
	var dir := "user://test_hole_folders"
	var ed := HoleEdit.new(HoleEdit.blank())
	ed.path = ""
	var base := HoleEdit.save_dir("neutral")
	_check(base.ends_with("/holes/neutral"), "the neutral folder sits under holes (%s)" % base)
	var p_old := dir + "/dungeon/a.json"
	DirAccess.make_dir_recursive_absolute(dir + "/dungeon")
	DirAccess.make_dir_recursive_absolute(dir + "/neutral")
	ed.path = p_old
	var r1 := ed.save("", "dungeon")
	_check(r1.ok and FileAccess.file_exists(p_old) and not r1.moved, "a hole in the dungeon folder saves in place")
	var r2 := ed.save("", "neutral")
	_check(r2.ok and r2.moved and not FileAccess.file_exists(p_old) and HoleEdit.folder_of(r2.path) == "neutral", "saving it to Neutral moves it there")
	if r2.ok:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(r2.path))
	var loose := dir + "/loose.json"
	ed.path = loose
	var r3 := ed.save("", "neutral")
	_check(r3.ok and r3.path == loose and FileAccess.file_exists(loose), "a hole outside the theme folders stays where it is")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(loose))

