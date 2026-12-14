extends SceneTree
## Puts a chapter's handcrafted holes on the terraces of its course
## (ChapterArrangement.fit_to_course) and prints the walk problems.
##   godot --headless --path . -s res://tools/fit_course.gd -- [--chapter=chapter_1] [--save]
## Without --save it only reports. Casey can then fine-tune in the chapter map.

func _init() -> void:
	var id := "chapter_1"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--chapter="):
			id = a.get_slice("=", 1)
	var def := ChapterDef.load_file("res://chapters/%s.json" % id)
	if def == null or def.course == "":
		print("fit_course: no chapter %s with a course" % id)
		quit(1)
		return
	var plan := Course.plan_of(Course.path_for(def.course))
	var holes := def.load_holes()
	var arr := ChapterArrangement.fit_to_course(holes, plan, def.arrangement)
	var result := arr.plan(holes, 10)
	for k in arr.entries.size():
		print("hole %d: offset %s rot %d" % [10 + k, arr.entries[k].offset, arr.entries[k].rot])
	for p in result.problems:
		print("problem: ", p.text)
	if "--save" in OS.get_cmdline_user_args():
		print("save: ", error_string(def.save_arrangement(arr)))
	quit(0)
