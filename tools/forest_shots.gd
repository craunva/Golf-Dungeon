extends SceneTree
## Pictures of a forest chapter's front nine (The Longest Night) as a run
## plays it: from behind each tee at eye height, from the cup looking back,
## from high above and beside the walk to it, with draw calls, primitives and each forest entry's
## triangles printed.
##   godot --path . -s res://tools/forest_shots.gd -- --seed=21 --out=<path prefix> [--chapter=bonus_longest_night] [--holes=9] [--from=1]
## --from=10 --holes=17 pictures holes 10 to 17 only (the first hole is still built first).
## Needs a window (not --headless).

var cam: Camera3D
var report: Array[String] = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var out := "user://forest_"
	var run_seed := 21
	var chapter_id := "bonus_longest_night"
	var count := 9
	var first := 1
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.trim_prefix("--out=")
		elif a.begins_with("--seed="):
			run_seed = int(a.trim_prefix("--seed="))
		elif a.begins_with("--chapter="):
			chapter_id = a.trim_prefix("--chapter=")
		elif a.begins_with("--holes="):
			count = int(a.trim_prefix("--holes="))
		elif a.begins_with("--from="):
			first = int(a.trim_prefix("--from="))
	var def := ChapterDef.load_file("res://chapters/%s.json" % chapter_id)
	var t0 := Time.get_ticks_msec()
	var d := RunDirector.begin(self, "normal", [{"id": 1, "name": "You"}], null, run_seed, RunState.LENGTH, def)
	await d.start()
	var game: Node = await _game()
	report.append("first hole ready after %d ms" % (Time.get_ticks_msec() - t0))
	var layout: ChapterLayout = game.chapter
	await _wait(1.0)
	await _shot(out + "desktop1.png", "hole 1, desktop view")
	cam = Camera3D.new()
	cam.far = 300
	game.add_child(cam)
	for i in count:
		if i > 0:
			var t1 := Time.get_ticks_msec()
			d.state.index = i
			await d._go_to(i)
			report.append("hole %d ready after %d ms" % [i + 1, Time.get_ticks_msec() - t1])
			# The game switches holes a moment after the run does: wait for it.
			var t2 := Time.get_ticks_msec()
			while int(game.get("hole_index")) != i and Time.get_ticks_msec() - t2 < 8000:
				await process_frame
			await _wait(0.6)
		if i < first - 1:
			continue    # holes are placed in order: go through the earlier ones without pictures
		cam.make_current()
		var h: HoleData = layout.hole(i)
		cam.global_position = h.tee + Vector3(0, 1.7, 0) - h.tee_direction() * 3.0
		cam.look_at(h.cup + Vector3(0, 0.5, 0))
		await _wait(1.0)
		await _shot(out + "tee%d.png" % (i + 1), "hole %d from behind the tee" % (i + 1))
		var back := (h.tee - h.cup)
		back.y = 0
		cam.global_position = h.cup + Vector3(0, 1.7, 0) - back.normalized() * 2.5
		cam.look_at(h.tee + Vector3(0, 0.5, 0))
		await _wait(0.4)
		await _shot(out + "cup%d.png" % (i + 1), "hole %d from the cup, looking back" % (i + 1))
		cam.global_position = (h.tee + h.cup) * 0.5 + Vector3(16, 30, 26)
		cam.look_at((h.tee + h.cup) * 0.5)
		await _wait(0.4)
		await _shot(out + "high%d.png" % (i + 1), "high over hole %d" % (i + 1))
		var walk := layout.walk_points(i)
		if i > 0 and walk.size() > 1:
			var mid: Vector3 = walk[walk.size() / 2]
			var along: Vector3 = (h.tee - layout.hole(i - 1).cup).normalized()
			cam.global_position = mid - along * 6.0 + Vector3.UP.cross(along) * 4.0 + Vector3(0, 3.0, 0)
			cam.look_at(mid)
			await _wait(0.4)
			await _shot(out + "walk%d.png" % (i + 1), "the walk to hole %d" % (i + 1))
			for k in 4:   # and as the walker sees it, on and back
				var at: Vector3 = walk[(walk.size() - 1) * (k + 1) / 5]
				cam.global_position = at + Vector3(0, 1.6, 0)
				cam.look_at((h.tee if k < 1 else walk[0]) + Vector3(0.01, 0.6, 0.01))
				await _wait(0.4)
				await _shot(out + "walk%d_%d.png" % [i + 1, k], "on the walk to hole %d" % (i + 1))
		if i >= ChapterStage.GLIMPSE_FROM:
			cam.global_position = h.tee + Vector3(0, 1.7, 0)
			cam.look_at(ChapterStage.glimpse_spot(layout, i) + Vector3(0, 6, 0))
			await _wait(0.4)
			await _shot(out + "village%d.png" % (i + 1), "hole %d, looking north to the village" % (i + 1))
	for e in layout.scenery:
		var b: Dictionary = layout.scenery_built.get(e.id, {})
		if b.has("tris"):
			report.append("%s: %d triangles, %d glow, %d animals, %d ground cells, %d ridge cells" % [e.id, int(b.tris), int(b.glow_tris),
					(b.get("boards", []) as Array).size(), ForestPlan.cells_of(e).size(), ForestPlan.raised_of(e).size()])
	for r in report:
		print(r)
	RunDirector.stop(self)
	quit(0)


func _game() -> Node:
	while true:
		await process_frame
		var g := current_scene
		if g and g.get("combat") != null and g.combat.rules != null and g.combat.rules.phase == CombatRules.PHASE_PLAYER:
			return g
	return null


func _wait(seconds: float) -> void:
	var t := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t < seconds * 1000.0:
		await process_frame


func _shot(path: String, what: String) -> void:
	await RenderingServer.frame_post_draw
	var draws := RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)
	var prims := RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)
	var img := root.get_texture().get_image()
	img.save_png(path)
	report.append("%s: %d draws, %d primitives (%s)" % [path.get_file(), draws, prims, what])
