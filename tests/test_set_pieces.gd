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
	_test_tags()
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
		out.append(SetPiece.load_file("res://setpieces/neutral/%s.json" % f))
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


## Tags and folders (2026-12-03): saved and loaded, version 1 files get
## defaults, the generator only uses a piece inside its difficulty range and
## theme, combat pieces wait for enemies, and Try in generator lays the piece
## into holes across its range.
func _test_tags() -> void:
	OS.set_environment("GOLF_TEST_NO_LIBRARY", "1")
	SetPiece.user_dir = TMP_DIR
	DirAccess.make_dir_recursive_absolute(TMP_DIR)
	var sp := piece("Tagged", [["chicane", 0, 0], ["split", 0, -1]])
	sp.difficulty = Vector2i(2, 4)
	sp.combat = true
	sp.theme = "neutral"
	_check(sp.save() == OK and sp.path.contains("/neutral/"), "a neutral piece saves in the neutral folder")
	var back := SetPiece.load_file(sp.path)
	_check(back.difficulty == Vector2i(2, 4) and back.combat and back.theme == "neutral" and back.size_class() == "small", "tags come back (difficulty, combat, theme, size)")
	back.theme = "dungeon"
	var old := back.path
	back.save()
	_check(back.path.contains("/dungeon/") and not FileAccess.file_exists(old), "switching to Dungeon moves the file")
	DirAccess.remove_absolute(back.path)
	var v1 := TMP_DIR + "/old_piece.json"
	var f := FileAccess.open(v1, FileAccess.WRITE)
	f.store_string(JSON.stringify({"format": SetPiece.FORMAT, "version": 1, "name": "Old", "random_ok": true, "hole": piece("Old", [["plaza", 0, 0]]).hole.to_dict()}))
	f.close()
	var old_sp := SetPiece.load_file(v1)
	_check(old_sp != null and old_sp.difficulty == Vector2i(1, 5) and not old_sp.combat, "a version 1 piece loads with difficulty 1-5")
	DirAccess.remove_absolute(v1)
	# The generator's tag filter (library pool): fake the library with set_pool.
	var mid := piece("Mid", [["chicane", 0, 0], ["split", 0, -1]])
	mid.difficulty = Vector2i(3, 3)
	var other := piece("Other theme", [["camber", 0, 0], ["crown", 0, -1]])
	other.theme = "lava"
	var fight := piece("Fight", [["plaza", 0, 0], ["plaza", 0, -1]], [["slime", 0, 0]])
	fight.combat = true
	HoleGenerator.set_pool([mid, other, fight])
	var names := func(d: int, prog: float) -> Array:
		return HoleGenerator._Walk.new(d, 1, null, prog).pool.map(func(pc): return pc.name)
	_check(names.call(3, 0.5).has("Mid") and not names.call(2, 0.5).has("Mid"), "a piece tagged difficulty 3 is only used at difficulty 3")
	_check(not names.call(3, 0.5).has("Other theme"), "a piece from another theme's folder stays out of dungeon holes")
	_check(names.call(3, 0.5).has("Fight") and not names.call(1, 0.0).has("Fight"), "a combat piece waits until enemies are about")
	HoleGenerator.set_pool([])
	var tries := HoleGenerator.try_piece(mid, 2, 7)
	_check(tries.size() == 2 and tries.all(func(t): return t.hole != null and t.difficulty == 3 and (t.hole.get_meta("generator").pieces as Array).has("Mid")),
			"Try in generator lays the piece into random holes at its difficulty")
	var none := HoleGenerator.try_piece(piece("Tee", [["tee", 0, 0]]), 1, 7)
	_check(none[0].hole == null, "and reports none for a piece the generator can't use")
	SetPiece.user_dir = "user://setpieces"
	HoleGenerator.set_pool(null)

