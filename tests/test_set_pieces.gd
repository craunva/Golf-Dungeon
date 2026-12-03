extends SceneTree
## Casey's set pieces in the random generator (2026-12-03): the library's
## "Random: yes" pieces are laid into random holes through their open tile
## sides, turned and raised to fit; cup pieces can end a hole.
##   godot --headless --fixed-fps 90 --path . -s res://tests/test_set_pieces.gd

var failures := 0
const TMP_DIR := "user://test_setpieces_gen"


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_test_prepare()
	_test_check()
	_test_generate()
	_test_library()
	HoleGenerator.set_pool(null)
	print("\n%s (%d failure%s)" % ["PASS" if failures == 0 else "FAIL", failures, "" if failures == 1 else "s"])
	quit(1 if failures else 0)


func _check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		failures += 1


static func piece(name: String, tiles: Array, objects := []) -> SetPiece:
	var sp := SetPiece.new()
	sp.name = name
	sp.random_ok = true
	sp.hole = HoleData.new()
	sp.hole.id = HoleData._new_id()
	for t in tiles:
		sp.hole.add_tile(t[0], t[1], 0, t[2], t[3] if t.size() > 3 else 0)
	for o in objects:
		sp.hole.add_object(o[0], o[1], 0, o[2], 0, {})
	sp.hole.refresh()
	return sp


func _samples() -> Array:
	var out := []
	for f in ["sample_crypt_chicane", "sample_funnel_gate", "sample_bowl_hall", "sample_bowl_cup"]:
		out.append(SetPiece.load_file("res://setpieces/%s.json" % f))
	return out


func _test_prepare() -> void:
	var lane := HoleGenerator.prepare_piece(piece("Lane", [["chicane", 0, 0], ["split", 0, -1]]))
	_check(not lane.is_empty() and not lane.cup and (lane.rots[0].ports as Array).size() == 2, "a two-tile lane has two ports, in and out")
	var p0: Array = lane.rots[0].ports
	_check(p0.any(func(q): return q.d == "s" and q.cell == Vector2i(0, 0)) and p0.any(func(q): return q.d == "n" and q.cell == Vector2i(0, -1)), "its ports face out of its ends")
	var p1: Array = lane.rots[1].ports
	_check(p1.all(func(q): return q.d in ["e", "w"]), "turned 90 degrees its ports face east and west")
	var room := HoleGenerator.prepare_piece(piece("Room", [["plaza", 0, 0], ["plaza", 1, 0], ["plaza", 0, -1], ["plaza", 1, -1]]))
	_check((room.rots[0].ports as Array).size() == 8, "a 2x2 room has a port on every outside side (%d)" % (room.rots[0].ports as Array).size())
	var cupped := HoleGenerator.prepare_piece(piece("Cup", [["plaza", 0, 0], ["room_cup", 0, -1]]))
	_check(not cupped.is_empty() and cupped.cup, "a piece with a cup is a cup piece")
	var obj_cup := HoleGenerator.prepare_piece(piece("Cup obj", [["plaza", 0, 0], ["plaza", 0, -1]], [["cup", 0, -1]]))
	_check(not obj_cup.is_empty() and obj_cup.cup, "a cup object makes it a cup piece too")
	_check(HoleGenerator.prepare_piece(piece("Tee", [["tee", 0, 0], ["straight", 0, -1]])).is_empty(), "a piece with the tee is left out")
	_check(HoleGenerator.prepare_piece(piece("End", [["dead_end", 0, 0]])).is_empty(), "a dead end (one way in, no cup) is left out")


func _test_check() -> void:
	for sp in _samples():
		_check(sp != null and sp.random_ok and HoleGenerator.piece_check(sp) == "", "sample piece %s ships switched in and the generator can use it" % (sp.name if sp else "?"))
	_check(HoleGenerator.piece_check(piece("Tee", [["tee", 0, 0]])).contains("tee"), "piece_check says a tee can't go in a piece")
	_check(HoleGenerator.piece_check(piece("End", [["dead_end", 0, 0]])).contains("way in and out"), "and that a piece needs a way in and out")
	# Two gaps in a row with no kickers: nothing can get through.
	var shut := piece("Shut", [["plaza", 0, 0]], [])
	shut.hole.add_object("block", 0, 0, 0, 0, {"size": [1.8, 0.12, 1.8]})
	_check(HoleGenerator.piece_check(shut).contains("planner"), "and when the planner can't get through it")


func _test_generate() -> void:
	HoleGenerator.set_pool(_samples())
	_check(HoleGenerator.piece_pool().size() == 4, "the pool holds the four sample pieces")
	# A full pool (POOL_FULL of each kind) so pieces get their full weight:
	# the samples twice over under other names.
	var full := []
	for k in 2:
		for sp in _samples():
			sp.name += " %d" % k
			full.append(sp)
	for k in 2:
		full.append(piece("Cup Room %d" % k, [["plaza", 0, 0], ["room_cup", 0, -1], ["plaza", 1, 0], ["plaza", 1, -1]]))
	HoleGenerator.set_pool(full)
	var with := 0
	var cup_end := 0
	var bad := []
	for seed in 10:
		var h := HoleGenerator.generate(2 + seed % 2, 500 + seed)
		if h == null:
			bad.append("seed %d: none" % seed)
			continue
		var m: Dictionary = h.get_meta("generator")
		var names: Array = m.get("pieces", [])
		if not names.is_empty():
			with += 1
		if names.any(func(n): return n.begins_with("Bowl Cup") or n.begins_with("Cup Room")):
			cup_end += 1
			var cups := h.tiles.filter(func(t): return TileCatalog.get_def(t.t).get("feature", "") == "cup").size()
			if cups != 1:
				bad.append("seed %d: %d cups" % [seed, cups])
		if not HoleValidator.check(h).ok:
			bad.append("seed %d: invalid" % seed)
		for n in names:
			var want: String = {"Crypt Chicane": "chicane", "Funnel Gate": "funnel", "Bowl Hall": "crumble", "Bowl Cup": "room_cup", "Cup Room": "room_cup"}[n.left(-2)]
			if not h.tiles.any(func(t): return t.t == want):
				bad.append("seed %d: %s missing its %s" % [seed, n, want])
		var back := HoleData.from_json(h.to_json())
		if back.to_json() != h.to_json():
			bad.append("seed %d: JSON round trip" % seed)
	_check(with >= 3, "set pieces show up in random holes (%d of 10)" % with)
	_check(cup_end >= 1, "a cup piece ends some holes (%d of 10)" % cup_end)
	_check(bad.is_empty(), "every one is a valid hole with its pieces whole %s" % [bad])
	HoleGenerator.set_pool([])
	var none := 0
	for seed in 4:
		var h := HoleGenerator.generate(3, 500 + seed)
		none += (h.get_meta("generator").get("pieces", []) as Array).size()
	_check(none == 0, "an empty pool gives no pieces")


## The library: a piece saved with Random: yes joins the pool, switched off
## it leaves (the workshop calls reload_pieces after each change).
func _test_library() -> void:
	OS.set_environment("GOLF_TEST_NO_LIBRARY", "")   # this test is about the library
	SetPiece.user_dir = TMP_DIR
	DirAccess.make_dir_recursive_absolute(TMP_DIR)
	for f in DirAccess.get_files_at(TMP_DIR):
		DirAccess.remove_absolute(TMP_DIR + "/" + f)
	HoleGenerator.set_pool(null)
	var mine := piece("Test Lane Piece", [["camber", 0, 0], ["crown", 0, -1]])
	mine.random_ok = false
	mine.save()
	HoleGenerator.reload_pieces()
	var names := HoleGenerator.piece_pool().map(func(pc): return pc.name)
	_check(not "Test Lane Piece" in names and "Crypt Chicane" in names, "a piece not marked Random stays out; shipped samples are in")
	mine.random_ok = true
	mine.save()
	HoleGenerator.reload_pieces()
	names = HoleGenerator.piece_pool().map(func(pc): return pc.name)
	_check("Test Lane Piece" in names, "marked Random it joins the pool")
	DirAccess.remove_absolute(mine.path)
	SetPiece.user_dir = "user://setpieces"
	HoleGenerator.reload_pieces()
