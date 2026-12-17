extends SceneTree
## The chapter map (2026-12-10): lay a chapter's handcrafted holes out as one
## course.
##   godot --headless --fixed-fps 90 --path . -s res://tests/test_chapter_map.gd
## Desktop: chapter 1 opens with nine holes, picking by ray, carrying a hole
## two cells, turning about its middle, raising, undo / redo, the red problem
## when two holes overlap, saving (to a copy of the chapter file), play from a
## hole starts a connected run of the rest that comes back to the map. VR:
## the right hand's ray and trigger carry a hole, the stick turns it.

const ChapterMap := preload("res://scripts/editor/chapter_map.gd")
var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		failures += 1


func _run() -> void:
	await _test_desktop()
	await _test_vr()
	print("\n%s (%d failure%s)" % ["PASS" if failures == 0 else "FAIL", failures, "" if failures == 1 else "s"])
	quit(1 if failures else 0)


## A ray straight down onto the middle of hole k (world space).
func _down_ray(cm: Node, k: int) -> Array:
	var e: Dictionary = cm.plan.holes[k]
	var c: Vector2i = cm._middle_cell(k)
	var p: Vector3 = cm.content.to_global(Vector3(c.x * TileCatalog.CELL, float(e.high), c.y * TileCatalog.CELL))
	return [p + Vector3(0.0001, 5.0, 0), Vector3.DOWN]


func _test_desktop() -> void:
	ChapterMap.session = {}
	var cm: Node = load("res://chapter_map.tscn").instantiate()
	root.add_child(cm)
	await process_frame
	_check(cm.holes.size() == 9 and cm.arr.entries.size() == 9 and cm._holders.size() == 9, "chapter 1 opens with its nine holes")
	_check(cm.plan.problems.is_empty(), "as saved (or chained) no hole overlaps and every walk is found")
	var r := _down_ray(cm, 3)
	var hit: Dictionary = cm.pick(r[0], r[1])
	_check(not hit.is_empty() and hit.hole == 3, "a ray onto hole 13 picks it")
	var before: Vector3i = cm.arr.entries[3].offset
	cm.begin_drag(r[0], r[1])
	cm.drag_to(r[0] + Vector3(4.0, 0, 0), r[1])
	cm.end_drag()
	_check(cm.selected == 3 and cm.arr.entries[3].offset == before + Vector3i(2, 0, 0), "carrying it 4 m east moves it two cells")
	var mid: Vector2i = cm._middle_cell(3)
	var turned := (int(cm.arr.entries[3].rot) + 1) % 4
	cm.turn_selected(1)
	_check(int(cm.arr.entries[3].rot) == turned and cm.plan.holes[3].cells.has(mid), "Turn left turns it a quarter and it stays over its middle cell")
	cm.raise_selected(2)
	_check((cm.arr.entries[3].offset as Vector3i).y == before.y + 2, "Raise twice lifts it 1 m")
	var w: Dictionary = cm.plan.holes[3].walk
	_check(w.is_empty() or int(w.level_to) == int(cm.plan.holes[3].tee_level), "its walkway ends at its raised tee")
	cm.undo()
	_check((cm.arr.entries[3].offset as Vector3i).y == before.y and int(cm.arr.entries[3].rot) == turned, "undo takes the raise back")
	cm.redo()
	_check((cm.arr.entries[3].offset as Vector3i).y == before.y + 2, "redo puts it back")
	_check(cm.dirty and cm._save_button.text.contains("*"), "unsaved changes show on Save")
	# Two holes in one place: a problem, both outlined red.
	cm.move_hole(5, cm.arr.entries[6].offset - cm.arr.entries[5].offset + Vector3i(0, 0, 0))
	cm.arr.entries[5].rot = cm.arr.entries[6].rot
	cm._replan()
	var bad: Dictionary = cm.problem_holes()
	_check(bad.has(5) and bad.has(6) and cm._problems.text.contains("15 and 16"), "hole 15 put on hole 16 is listed as a problem, numbered as played")
	cm.undo()
	# Save to a copy of the chapter file.
	var tmp := "user://test_chapter_map.json"
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	f.store_string(FileAccess.get_file_as_string(cm.def.path))
	f.close()
	cm.def.path = tmp
	cm.save()
	var again := ChapterDef.load_file(tmp)
	_check(not cm.dirty and again.arrangement != null and again.arrangement.entries[3].offset == cm.arr.entries[3].offset
			and int(again.arrangement.entries[3].rot) == turned, "Save writes the arrangement into the chapter file")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(tmp))
	# Play from hole 16: a connected run of 16-18 in this layout, back here after.
	var old_delay := RunDirector.next_delay
	var kept: Vector3i = cm.arr.entries[3].offset
	var d: RunDirector = cm.play_from(6)
	_check(d.state.length == 3 and d.return_scene == ChapterMap.SCENE and d.chapter.arranged.size() == 3
			and ChapterMap.session.get("chapter", -1) == 0, "Play from hole 16 starts a three-hole connected run that returns to the map")
	var ok := await _wait(func(): return d.chapter.size() >= 2, 20.0)
	_check(ok and d.chapter.placements[1].offset - d.chapter.placements[0].offset == cm.arr.entries[7].offset - cm.arr.entries[6].offset,
			"the run places hole 17 where the map put it relative to 16")
	RunDirector.stop(self)
	RunDirector.next_delay = old_delay
	await process_frame
	if is_instance_valid(current_scene) and current_scene != cm:
		current_scene.queue_free()
	if is_instance_valid(cm):
		cm.queue_free()
	await process_frame
	# Coming back keeps the unsaved layout.
	var back: Node = load("res://chapter_map.tscn").instantiate()
	root.add_child(back)
	await process_frame
	_check(back.selected == 3 and back.arr.entries[3].offset == kept,
			"back from the test play the map is as it was left (selected %d)" % back.selected)
	back.queue_free()
	ChapterMap.session = {}
	await process_frame


func _test_vr() -> void:
	ChapterMap.force_vr = true
	var cm: Node = load("res://chapter_map.tscn").instantiate()
	root.add_child(cm)
	await process_frame
	_check(cm.is_vr and cm.palette != null and cm.table.scale.x < 0.1, "VR: the map floats as a table model with the palette on the wrist")
	var r := _down_ray(cm, 2)
	cm.pointer.global_transform = Transform3D(Basis.looking_at(r[1], Vector3.FORWARD), r[0])
	var before: Vector3i = cm.arr.entries[2].offset
	cm.fake_input = {"RightHand": {"trigger": 1.0}}
	for i in 2:
		await physics_frame
	var step: float = TileCatalog.CELL * cm.table.scale.x
	cm.pointer.global_position = r[0] + Vector3(0, 0, step * 3)
	await physics_frame
	cm.fake_input = {"RightHand": {"trigger": 0.0}}
	await physics_frame
	_check(cm.selected == 2 and cm.arr.entries[2].offset == before + Vector3i(0, 0, 3), "VR: the trigger carries hole 12 three cells")
	# Relative to the saved turn, so moving holes on the map doesn't break it.
	var rot_before := int(cm.arr.entries[2].rot)
	cm.fake_input = {"RightHand": {"stick": Vector2(1, 0)}}
	await physics_frame
	cm.fake_input = {}
	await physics_frame
	_check(int(cm.arr.entries[2].rot) == (rot_before + 3) % 4, "VR: stick right turns it a quarter clockwise (%d to %d)" % [rot_before, int(cm.arr.entries[2].rot)])
	# The whole panel is on the wrist (VR can't scroll it), also with a long
	# problem list (2026-12-15: the bottom buttons were cut off).
	var lines: Array = []
	for i in 12:
		lines.append("• Holes %d and %d are in each other's way and more words to wrap the line" % [i, i + 1])
	cm._problems.text = "\n".join(lines)
	cm._set_status("A status line that is long enough to need two whole lines on the wrist panel")
	for i in 3:
		await process_frame
	var need: Vector2 = cm._ui.get_combined_minimum_size()
	_check(need.x <= ChapterMap.PANEL_SIZE.x and need.y <= ChapterMap.PANEL_SIZE.y, "VR: every button stays on the panel with twelve problems (needs %s)" % need)
	# Hole numbers and notes were scaled away with the table model.
	var seen := func() -> bool:
		var all: Array = cm._labels + cm.course_node.find_children("*", "Label3D", true, false)
		return all.size() > 9 and all.all(func(l): return l.pixel_size * l.global_basis.get_scale().x > 0.0004 and l.pixel_size * l.global_basis.get_scale().x < 0.0012)
	var first: bool = seen.call()
	cm.table.scale *= 3.0
	for i in 2:
		await process_frame
	_check(first and seen.call(), "VR: hole numbers and notes keep a readable size at any zoom")
	var ray_p: int = (cm.pointer._ray.material_override as Material).render_priority
	var dot_p: int = (cm.pointer._dot.material_override as Material).render_priority
	var panel_p: int = (cm.palette.mesh.material_override as Material).render_priority
	_check(panel_p > 5 and ray_p > panel_p and dot_p > panel_p, "VR: the panel covers the builder's guides, the pointer shows over the panel")
	ChapterMap.force_vr = false
	cm.queue_free()
	ChapterMap.session = {}
	await process_frame


func _wait(cond: Callable, seconds := 15.0) -> bool:
	var end := Time.get_ticks_msec() + int(seconds * 1000)
	while Time.get_ticks_msec() < end:
		if cond.call():
			return true
		await process_frame
	return cond.call()
