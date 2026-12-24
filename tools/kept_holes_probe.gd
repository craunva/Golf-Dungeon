extends SceneTree
## What keeping a chapter's nine random holes standing costs (ChapterStage,
## StageView): plays the random half as a run does and, on every hole, looks
## in 8 directions at eye height from the tee, the middle and the cup, counting
## draw calls and triangles; saves a few pictures of the views that change.
##   godot --path . -s res://tools/kept_holes_probe.gd -- --desktop [--quest] [--window] [--chapter=chapter_1] [--seed=42] [--holes=9] [--out=<path prefix>]
## --window keeps only the holes near the party (as before 2026-12-23).
## Needs a window. --out adds the pictures.

var out := ""
var cam: Camera3D


func _initialize() -> void:
	_run.call_deferred()
	create_timer(80.0).timeout.connect(func():
		print("gave up after 80 s")
		quit(1))


func _run() -> void:
	var run_seed := 42
	var chapter_id := "chapter_1"
	var count := 9
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.trim_prefix("--out=")
		elif a.begins_with("--seed="):
			run_seed = int(a.trim_prefix("--seed="))
		elif a.begins_with("--chapter="):
			chapter_id = a.trim_prefix("--chapter=")
		elif a.begins_with("--holes="):
			count = int(a.trim_prefix("--holes="))
		elif a == "--window":
			ChapterStage.keep_all = false
		elif a == "--quest":
			ProjectSettings.set_setting(HoleTheme.SHADOW_SPLITS_SETTING, 2)
			ProjectSettings.set_setting(StageView.FAR_SETTING, float(ProjectSettings.get_setting(StageView.FAR_SETTING + ".android", 20.0)))
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	var lines: Array[String] = []
	var def := ChapterDef.load_file("res://chapters/%s.json" % chapter_id)
	var d := RunDirector.begin(self, "normal", [{"id": 1, "name": "You"}], null, run_seed, 9, def)
	d.start()
	var game: Node = await _game()
	# Let the whole random half be made, so every hole after the first is the full case.
	var t0 := Time.get_ticks_msec()
	while d.chapter.size() < mini(def.random_holes, d.state.length) and Time.get_ticks_msec() - t0 < 40000:
		await process_frame
	lines.append("random half made after %d ms" % (Time.get_ticks_msec() - t0))
	cam = Camera3D.new()
	cam.far = 300
	game.add_child(cam)
	for i in count:
		var hitch := 0.0
		if i > 0:
			d.state.index = i
			var t := Time.get_ticks_usec()
			await d._go_to(i)
			hitch = (Time.get_ticks_usec() - t) / 1000.0
		var stage: ChapterStage = game.stage
		var worst := 0.0
		# What the pause between holes builds.
		while ChapterStage.keep_all:
			var t := Time.get_ticks_usec()
			if not stage._build_ahead():
				break
			worst = maxf(worst, (Time.get_ticks_usec() - t) / 1000.0)
		stage.drop_behind()
		var ground := d.chapter.scenery.filter(func(e): return e.kind == "surface").map(func(e): return [e.id, int(e.get("rev", 0)), d.chapter.scenery_fresh(e), stage.scenery_nodes.has(e.id)])
		var h: HoleData = d.chapter.hole(i)
		var max_draws := 0
		var max_tris := 0
		var sum_draws := 0
		var n := 0
		var worst_view := ""
		cam.make_current()
		for spot in [["tee", h.tee], ["mid", (h.tee + h.cup) * 0.5], ["cup", h.cup]]:
			for k in 8:
				cam.global_position = (spot[1] as Vector3) + Vector3(0, 1.6, 0)
				cam.rotation = Vector3(-0.15, TAU * k / 8.0, 0)
				stage.look()
				for f in 3:
					await process_frame
				var draws := RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)
				var tris := RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)
				if draws > max_draws:
					max_draws = draws
					worst_view = "%s %d" % [spot[0], k * 45]
				max_tris = maxi(max_tris, tris)
				sum_draws += draws
				n += 1
		var shown := stage.built.keys().filter(func(q): return (stage.built[q].holder as Node3D).visible)
		lines.append("hole %d: draws mean %d worst %d (%s), triangles worst %dk, built %s, last shown %s, ground %s joined %s, switch %.0f ms, slowest job %.0f ms, %d nodes, %.0f MB" % [
				i + 1, sum_draws / n, max_draws, worst_view, max_tris / 1000, stage.built_indices(), shown, ground, stage._land_joined(), hitch, worst,
				int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)), Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0])
		if out != "":
			var back := (h.tee - h.cup) * Vector3(1, 0, 1)
			cam.global_position = h.cup + Vector3(0, 1.7, 0) - back.normalized() * 1.5
			cam.look_at(h.tee + Vector3(0, 0.4, 0))
			await _shot("hole%d_back.png" % (i + 1))
			if i > 0:
				var p: HoleData = d.chapter.hole(i - 1)
				cam.global_position = p.cup + Vector3(1.6, 1.5, 1.6)
				cam.look_at(p.cup)
				await _shot("hole%d_finished.png" % i)
			if not stage._view._mound_of.has(i):
				var mid := (h.tee + h.cup) * 0.5
				cam.global_position = mid + Vector3(26, 24, 30)
				cam.look_at(mid)
				await _shot("hole%d_high.png" % (i + 1))
	for l in lines:
		print(l)
	RunDirector.stop(self)
	quit(0)


func _shot(name: String) -> void:
	for f in 12:
		await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(ProjectSettings.globalize_path(out + name))


func _game() -> Node:
	while true:
		await process_frame
		var g := current_scene
		if g and g.get("combat") != null and g.combat.rules != null and g.combat.rules.phase == CombatRules.PHASE_PLAYER:
			return g
	return null
