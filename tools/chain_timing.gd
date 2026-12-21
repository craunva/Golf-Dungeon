## Lays out a chapter's nine random holes as a run does, for many run seeds,
## and reports each hole's generate and place times and any that can't be
## placed. `godot --headless -s res://tools/chain_timing.gd -- [--chapter=chapter_1] [--n=24] [--from=1]`
extends SceneTree

func _initialize() -> void:
	var chap := "chapter_1"
	var n := 24
	var from := 1
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--chapter="): chap = a.substr(10)
		if a.begins_with("--n="): n = int(a.substr(4))
		if a.begins_with("--from="): from = int(a.substr(7))
	var def := ChapterDef.load_file("res://chapters/%s.json" % chap)
	var fails := 0
	var worst := 0
	for run_seed in range(from, from + n):
		var st := RunState.new()
		st.setup_chapter(def, "solo", [], run_seed)
		var layout := ChapterLayout.new()
		layout.mound_groups = MoundPlan.chain_groups(9)
		layout.theme = def.theme if "theme" in def else layout.theme
		var opts := st.gen_options()
		var line := "seed %d:" % run_seed
		for i in 9:
			var t0 := Time.get_ticks_msec()
			var h := RunState.make_hole(run_seed, i, st.difficulty_for(i), st.progress_for(i), st.length, opts)
			var t1 := Time.get_ticks_msec()
			var copy := layout.copy()
			var got: Variant = copy.plan_next(h) if h else null
			var t2 := Time.get_ticks_msec()
			line += " %d:%d+%d" % [i + 1, t1 - t0, t2 - t1]
			worst = maxi(worst, t2 - t0)
			if got == null:
				line += " FAILED (%s)" % ("no hole" if h == null else "not placed")
				fails += 1
				break
			layout.add(got)
			if i == 4 or i == 8:
				line += " [plan %d KB]" % (var_to_bytes(layout.to_dict()).size() / 1024)
		print(line)
	print("%s: %d of %d seeds failed, slowest hole %d ms" % [chap, fails, n, worst])
	quit()
