extends SceneTree
## Building holes for a chapter (2026-12-15): unsaved changes are asked about,
## a hole gets its number, the map swaps numbers and opens a hole for editing,
## the terrace edge shows what reaches past it, the land follows the hole, and
## a hole is played with its course round it.
##   godot --headless --fixed-fps 90 --path . -s res://tests/test_builder_chapter.gd
## Works on copies: the real chapter and hole files are never written (checked).

const WorkshopBase := preload("res://scripts/editor/workshop_base.gd")
const ChapterMap := preload("res://scripts/editor/chapter_map.gd")
const REAL := "res://chapters/chapter_1.json"
const DIR := "user://test_builder_chapters"
const MINE := DIR + "/holes/mine.json"
var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		failures += 1


func _run() -> void:
	var real := FileAccess.get_file_as_string(REAL)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(DIR + "/holes"))
	var f := FileAccess.open(DIR + "/chapter_1.json", FileAccess.WRITE)
	f.store_string(real)
	f.close()
	ChapterDef.DIR = DIR
	WorkshopBase.AUTOSAVE = "user://test_bc_autosave.json"
	WorkshopBase.AUTOSAVE_PATH = "user://test_bc_autosave_path.txt"
	WorkshopBase.force_vr = false
	await _test_guard()
	await _test_slot_terrace_land()
	await _test_play_with_course()
	await _test_map()
	_check(FileAccess.get_file_as_string(REAL) == real, "the real chapter file is untouched")
	for p in [MINE, DIR + "/chapter_1.json", WorkshopBase.AUTOSAVE, WorkshopBase.AUTOSAVE_PATH]:
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(p))
	print("\n%s (%d failure%s)" % ["PASS" if failures == 0 else "FAIL", failures, "" if failures == 1 else "s"])
	quit(1 if failures else 0)


func _open(edit: HoleEdit) -> Node:
	WorkshopBase.session = edit
	var ws: Node = load("res://workshop.tscn").instantiate()
	root.add_child(ws)
	current_scene = ws
	for i in 3:
		await process_frame
	return ws


func _close(n: Node) -> void:
	current_scene = null
	n.queue_free()
	WorkshopBase.session = null
	WorkshopBase.course_wanted = false
	await process_frame


func _wait(cond: Callable, seconds := 20.0) -> bool:
	var end := Time.get_ticks_msec() + int(seconds * 1000)
	while Time.get_ticks_msec() < end and not cond.call():
		await process_frame
	return cond.call()


## Press a button by its text. Palette presses are deferred, so wait for them.
func _press(box: Node, text: String) -> bool:
	for b in box.find_children("*", "Button", true, false):
		if (b as Button).text == text and not b.is_queued_for_deletion():
			(b as Button).pressed.emit()
			await process_frame
			await process_frame
			return true
	return false


func _test_guard() -> void:
	var ed := HoleEdit.new(HoleEdit.blank())
	ed.path = MINE
	var ws := await _open(ed)
	ws.new_blank()
	_check(ws.edit != ed, "New replaces a hole with nothing unsaved straight away")
	ws.set_hole(ed.hole, MINE)
	var cur: HoleEdit = ws.edit
	cur.set_par(5)
	ws.new_blank()
	_check(ws.edit == cur and (ws._pages["Ask"] as Control).visible, "New asks first when there are unsaved changes")
	await _press(ws._ask_row, "Stay here")
	_check(ws.edit == cur and cur.dirty and (ws._pages["Hole"] as Control).visible, "Stay here keeps the hole as it was")
	ws.new_blank()
	await _press(ws._ask_row, "Save, then go on")
	var saved := HoleData.load_json(MINE)
	_check(ws.edit != cur and saved != null and saved.par == 5, "Save, then go on writes it and then starts the new hole")
	ws.edit.set_par(6)
	cur = ws.edit
	ws.guard_unsaved(ws.open_hole.bind(MINE, false))
	await _press(ws._ask_row, "Throw the changes away")
	_check(ws.edit != cur and ws.edit.path == MINE and ws.edit.hole.par == 5, "Throw away opens the other hole without saving")
	# Closing the game and coming back must not forget that work is unsaved.
	ws.edit.set_par(3)
	ws._autosave()
	await _close(ws)
	ws = await _open(null)
	_check(ws.edit.path == MINE and ws.edit.hole.par == 3 and ws.edit.dirty, "unsaved work reloaded next time still counts as unsaved")
	await _close(ws)


func _test_slot_terrace_land() -> void:
	var ws := await _open(HoleEdit.new(HoleData.load_json(MINE)))
	ws.edit.path = MINE
	ws.refresh_slot()
	_check(ws.slot_info.is_empty() and ws.terrace_line == null and not ws.show_course(true), "a hole in no chapter has no number, terrace or course")
	var def := ChapterDef.load_file(DIR + "/chapter_1.json")
	var before := def.holes.duplicate()
	var kept: Array = def.arrangement.entries.map(func(e): return [e.offset, e.rot])
	var raw: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(def.path))
	_check(ws.use_in_slot(def, 1), "Use as hole 11")
	var again := ChapterDef.load_file(def.path)
	var same := true
	for k in 9:
		if k != 1:
			same = same and again.holes[k] == before[k] and [again.arrangement.entries[k].offset, again.arrangement.entries[k].rot] == kept[k]
	_check(again.holes[1] == MINE and same and ws.hole_number() == 11, "it has slot 11 in the file; the other eight holes are as they were")
	var raw2: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(def.path))
	var others_ok := raw.keys() == raw2.keys()
	for key in raw:
		if key != "holes" and key != "arrangement":
			others_ok = others_ok and raw[key] == raw2[key]
	_check(others_ok, "nothing else in the chapter file changed")
	_check(ws.terrace_line != null and ws.cells_past == 0, "its terrace is drawn and the small hole fits (%d past)" % ws.cells_past)
	# Taking a number another slot has: the two swap.
	again.assign_hole(4, MINE)
	_check(again.holes[4] == MINE and again.holes[1] == before[4] and not again.holes.has(""), "taking hole 14's number gives 14's hole the old one")
	again.assign_hole(1, MINE)
	ws.refresh_slot()
	# The land follows the hole.
	_check(ws.show_course(true) and ws.course_view != null, "the course shows round it")
	var old_land: Dictionary = ws.course_view.last_built
	ws.edit.set_par(4)
	await create_timer(0.8).timeout
	_check(ws.course_view.last_built == old_land and ws.course_view._task < 0, "a change that moves no green leaves the land alone")
	for z in range(1, 16):
		ws.edit.place_tile("plaza", 1, 0, z)
	await process_frame
	await process_frame
	_check(ws.cells_past > 0 and ws.status_label.text.contains("past its terrace"), "a long lane past the edge is counted and said (%d)" % ws.cells_past)
	var p: Array = ws._course_pads()
	var ok: bool = await _wait(func(): return hash(ws.course_view.last_built) != hash(old_land) and ws.course_view._task < 0)
	_check(ok and ws.course_view.pads == p, "the land is made again for the longer hole")
	# Leaving while it is being made again must be safe.
	ws.edit.place_tile("plaza", 2, 0, 1)
	ws._course_update()
	_check(ws.course_view._task >= 0, "(land under way when the builder closes)")
	ws.edit.undo()
	await _close(ws)


func _test_play_with_course() -> void:
	var ed := HoleEdit.new(HoleData.load_json(MINE))
	ed.path = MINE
	var ws := await _open(ed)
	var plain: String = ed.hole.enclosure
	ws.show_course(true)
	var game: Node = ws.play()
	await process_frame
	_check(game.has_node("Course") and game.scenery == null, "Play with Course on has the course instead of a backdrop room")
	var tee: Vector3 = game.hole.tee
	var local: Vector3 = (game.get_node("Course") as Node3D).to_local(game.to_global(tee))
	_check(Course.ground_at(game.get_node("Course").last_built, local.x, local.z) < local.y, "the land is under the tee, not over it")
	_check(game.ball.global_position.distance_to(tee) < 0.1 and game.ball.out_of_bounds_y < tee.y, "ball on the tee, with a kill height under the green")
	var solid := 0
	for holder in game.get_node("Course").get_children():
		if holder.name != Course.BUILT:
			solid += holder.find_children("*", "CollisionObject3D", true, false).filter(func(c): return c.collision_layer != 0).size()
	_check(solid == 0, "the other eight holes are only there to look at")
	_check(ed.hole.enclosure == plain, "playing does not change the hole itself")
	game.back_to_menu()
	var ok := await _wait(func(): return current_scene != null and current_scene.get("edit") != null)
	for i in 3:
		await process_frame
	_check(ok and current_scene.course_view != null, "back in the builder the course is still on")
	await _close(current_scene)


func _test_map() -> void:
	ChapterMap.force_vr = false
	ChapterMap.session = {}
	ChapterMap.start_at = {"id": "chapter_1", "slot": 1}
	var cm: Node = load("res://chapter_map.tscn").instantiate()
	root.add_child(cm)
	current_scene = cm
	await process_frame
	_check(cm.selected == 1 and cm.paths[1] == MINE, "from the builder the map opens on that hole")
	var was: Array = cm.paths.duplicate()
	var arr_was: String = str(cm.arr.to_array())
	cm.swap_hole(1)
	_check(cm.paths[2] == MINE and cm.paths[1] == was[2] and cm.selected == 2 and cm.holes[2].hole_name == HoleData.load_json(MINE).hole_name, "Play it later trades numbers with hole 12")
	cm.undo()
	_check(cm.paths == was and str(cm.arr.to_array()) == arr_was, "undo puts both the order and the places back")
	cm.redo()
	var left := []
	cm.guard_unsaved(func(): left.append(1))
	_check(left.is_empty() and cm._ask.visible and not cm._main_col.visible, "leaving an unsaved layout asks first")
	await _press(cm._ask, "Stay here")
	_check(left.is_empty() and cm._main_col.visible and cm.dirty, "Stay here goes back to the buttons")
	cm.guard_unsaved(func(): left.append(1))
	await _press(cm._ask, "Save, then go on")
	_check(left.size() == 1 and ChapterDef.load_file(DIR + "/chapter_1.json").holes[2] == MINE, "Save, then go on writes the new order")
	var past: Dictionary = cm.past_terrace()
	# Holes running past their terrace are named (hole 18's victory lane runs
	# down past the boss field to the pier).
	var named := past.keys().all(func(k): return int(past[k]) > 0 and cm._problems.text.contains("Hole %d reaches" % (int(k) + 10)))
	_check(named, "holes reaching past their terrace are reported (%s)" % past)
	cm.select_hole(2)
	cm.edit_hole()
	var ok := await _wait(func(): return current_scene != null and current_scene.get("edit") != null)
	for i in 3:
		await process_frame
	_check(ok and current_scene.edit.path == MINE and current_scene.hole_number() == 12 and current_scene.course_view != null,
			"Edit this hole opens it in the builder as hole 12 with the course round it")
	await _close(current_scene)
