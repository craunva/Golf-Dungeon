## Makes and places a chapter's holes as a run does, for many run seeds, and
## reports each hole's generate and place times and any that can't be made or
## placed. `godot --headless --path . -s res://tools/chain_timing.gd -- [--chapter=chapter_1|run] [--n=24] [--from=1] [--holes=9] [--golfers=1]`
## "run" is the plain 9-hole run of the menu.
extends SceneTree

func _initialize() -> void:
	var chap := "chapter_1"
	var n := 24
	var from := 1
	var count := 9
	var golfers := 1
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--chapter="): chap = a.substr(10)
		if a.begins_with("--n="): n = int(a.substr(4))
		if a.begins_with("--from="): from = int(a.substr(7))
		if a.begins_with("--holes="): count = int(a.substr(8))
		if a.begins_with("--golfers="): golfers = int(a.substr(10))
	var def := ChapterDef.load_file("res://chapters/%s.json" % chap) if chap != "run" else null
	var entries: Array = []
	for k in golfers:
		entries.append({"id": k + 1, "name": "P%d" % (k + 1)})
	var fails := 0
	var worst := 0
	for run_seed in range(from, from + n):
		var st := RunState.new()
		if def:
			st.setup_chapter(def, "normal", entries, run_seed)
		else:
			st.setup("normal", entries, run_seed)
		var layout := RunDirector.layout_for(def, st.length) if def else ChapterLayout.new()
		var opts := st.gen_options()
		var line := "seed %d:" % run_seed
		for i in mini(count, st.length):
			var t0 := Time.get_ticks_msec()
			var h := RunState.make_polished(st.polished_path(i), run_seed, i, st.difficulty_for(i), st.progress_for(i), st.length, opts) if st.is_polished(i) \
					else RunState.make_hole(run_seed, i, st.difficulty_for(i), st.progress_for(i), st.length, opts)
			var t1 := Time.get_ticks_msec()
			var got: Variant = layout.copy().plan_next(h) if h else null
			var t2 := Time.get_ticks_msec()
			line += " %d:%d+%d" % [i + 1, t1 - t0, t2 - t1]
			worst = maxi(worst, t2 - t0)
			if got == null:
				line += " FAILED (%s)" % ("no hole" if h == null else "not placed")
				fails += 1
				if h == null:
					break
				got = layout.copy().plan_next(h, true)   # go on as a run does at last
			layout.add(got)
			for e in layout.scenery:
				if e.kind == "mound" and int(e.holes[-1]) == i:
					if (e.door as Dictionary).is_empty():
						line += " NO DOOR (%s)" % e.id
					if int(e.holes[0]) > 0 and not (e.entrance as Dictionary).get("open", false):
						line += " NO WAY IN (%s)" % e.id
		print(line)
	print("%s: %d of %d seeds failed, slowest hole %d ms" % [chap, fails, n, worst])
	quit()
