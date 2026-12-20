extends SceneTree
## Bonus chapters and the sea look (2026-12-20, "The Drowned Hall"):
##   godot --headless --path . -s res://tests/test_bonus_chapter.gd
## A chapter file with "bonus": true is open from the start, listed after the
## campaign's chapters and named "Bonus: <title>"; the "deep" theme keeps the
## dungeon's roles and gives water colours to the environment and the
## scenery moods; PaletteMesher's wash tints faces; a seabed course builds
## with its ground under a placed green and no far land.

var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_test_chapters()
	_test_theme()
	_test_wash()
	_test_seabed()
	print("\n%s (%d failure%s)" % ["PASS" if failures == 0 else "FAIL", failures, "" if failures == 1 else "s"])
	quit(1 if failures else 0)


func _check(ok: bool, what: String) -> void:
	print(("  ok   " if ok else "  FAIL ") + what)
	if not ok:
		failures += 1


func _test_chapters() -> void:
	var dir := "user://test_bonus_chapters"
	DirAccess.make_dir_recursive_absolute(dir)
	for f in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir + "/" + f)
	# File names sort the bonus first; it must still come last.
	var files := {"a_bonus.json": {"id": "a_bonus", "title": "Under the Sea", "bonus": true},
			"chapter_1.json": {"id": "chapter_1", "title": "One"}, "chapter_2.json": {"id": "chapter_2", "title": "Two"}}
	for f in files:
		var fa := FileAccess.open(dir + "/" + f, FileAccess.WRITE)
		fa.store_string(JSON.stringify(files[f]))
		fa.close()
	var old_dir := ChapterDef.DIR
	var old_progress := ChapterDef.progress_path
	ChapterDef.DIR = dir
	ChapterDef.progress_path = dir + "/progress.cfg"
	var list := ChapterDef.all()
	_check(list.map(func(c): return c.id) == ["chapter_1", "chapter_2", "a_bonus"], "bonus chapters come after the campaign's")
	_check(list[2].bonus and not list[0].bonus, "the bonus key is read")
	_check(not ChapterDef.is_unlocked(list, 1), "chapter 2 is locked until chapter 1 is cleared")
	_check(ChapterDef.is_unlocked(list, 2), "a bonus chapter is open from the start")
	_check(list[2].label(3) == "Bonus: Under the Sea", "named Bonus, not by number")
	_check(list[2].practice_label(3, "back9").begins_with("Bonus: Under the Sea back nine"), "its practice runs are named the same way")
	_check(list[2].subset(0).bonus, "a test play of it is still a bonus chapter")
	_check(ChapterDef.from_dict({"id": "x"}).bonus == false, "chapters are not bonus by default")
	ChapterDef.DIR = old_dir
	ChapterDef.progress_path = old_progress
	var real := ChapterDef.load_file("res://chapters/bonus_drowned_hall.json")
	_check(real != null and real.bonus and real.theme == "deep" and real.course == "aegir_reef", "The Drowned Hall loads: bonus, deep theme, sea floor course")
	if real:
		_check(real.load_holes().all(func(h): return h != null), "its nine handcrafted holes load and pass the check")
		_check(real.generator.name == "sea_currents", "its random holes use the sea currents profile")


func _test_theme() -> void:
	var deep := HoleTheme.get_theme("deep")
	var dun := HoleTheme.get_theme("dungeon")
	_check(deep.id == "deep" and deep.palette.felt != dun.palette.felt, "the deep theme has its own felt")
	var missing := dun.palette.keys().filter(func(k): return not deep.palette.has(k))
	_check(missing.is_empty(), "every dungeon palette role is in the deep theme: %s" % [missing])
	_check(dun.mood("outdoor").is_empty() and dun.mood("inside").is_empty(), "the dungeon leaves the mound moods alone")
	_check(deep.mood("outdoor").has("fog_color") and deep.mood("inside").has("ambient_color"), "the deep theme gives sea moods")
	var h := HoleData.new()
	h.enclosure = "open_sky"
	var n := Node3D.new()
	deep.build_environment(n, h)
	var e := (n.get_node("Environment") as WorldEnvironment).environment
	var sm := e.sky.sky_material as ProceduralSkyMaterial
	_check(e.fog_enabled and e.fog_depth_end <= 200.0, "under water the murk closes in (%.0f m)" % e.fog_depth_end)
	_check(sm.sky_horizon_color.is_equal_approx(e.fog_light_color), "the water's horizon is the murk's colour (no seam)")
	n.free()
	var n2 := Node3D.new()
	dun.build_environment(n2, h)
	var e2 := (n2.get_node("Environment") as WorldEnvironment).environment
	_check(is_equal_approx(e2.fog_depth_end, 1900.0), "the dusk valley keeps its far haze")
	n2.free()


func _test_wash() -> void:
	var m := PaletteMesher.new(1)
	m.wash = Color(0.5, 1.0, 1.0)
	m.face([Vector3.ZERO, Vector3(1, 0, 0), Vector3(1, 0, 1)], Vector3.UP, "stone", 1)
	var a := m.main_st.commit_to_arrays()
	var col: PackedColorArray = a[Mesh.ARRAY_COLOR]
	_check(col.size() == 3 and absf(col[0].r - col[0].g * 0.5) < 0.01, "wash tints every face it draws")


func _test_seabed() -> void:
	var pad := {"cells": [Vector2i(0, 0), Vector2i(1, 0)], "y": 2.0, "low": {}, "cuts": []}
	var plan := {"area": Rect2(-30, -30, 60, 60), "north_z": -30.0, "top_y": 3.0, "shore_z": 90.0, "shore_y": 2.0,
			"valley_x": 0.0, "half_width": 40.0, "side_rise": 0.1, "seed": 3, "stream": PackedVector2Array(),
			"style": "seabed", "shapes": [{"kind": "terrace", "pos": Vector3(1, 2, 0), "yaw": 0.0, "size": Vector2(8, 8),
				"height": 0.0, "hole": 10, "note": "", "dressing": "kelp_ring,anchor", "room": Vector2.ZERO,
				"room_offset": Vector2.ZERO, "open_sides": "", "door": "", "ruins": "", "name": "T"}]}
	var b := Course.build(plan, {"pads": [pad]})
	_check(int(b.tris) > 1000 and int(b.tris) < 40000, "a small sea floor builds (%d triangles)" % int(b.tris))
	_check(Course.ground_at(b, 1.0, 0.0) <= 2.0 - 0.02, "its ground stays under a placed green")
	var far := 0.0
	for p: Vector3 in (b.main as Array)[Mesh.ARRAY_VERTEX]:
		far = maxf(far, Vector2(p.x, p.z).length())
	_check(far < 400.0, "no far land or mountains under the sea: nothing past %.0f m" % far)
