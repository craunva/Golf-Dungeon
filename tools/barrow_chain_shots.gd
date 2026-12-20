extends SceneTree
## Renders chapter 1's random half as barrows (MoundPlan.chain_groups) to PNGs
## for checking by eye, with draw calls per view: inside each mound, each
## outdoor hole, the open entrances of mounds 2 and 3 from outside, and a
## high view over the whole chain.
##   godot --path . -s res://tools/barrow_chain_shots.gd -- --seed=21 --out=<path prefix> [--chapter=chapter_1]
## Needs a window (not --headless).

var report: Array[String] = []
var cam: Camera3D


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var out := "user://chain_"
	var run_seed := 21
	var chapter_id := "chapter_1"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.trim_prefix("--out=")
		elif a.begins_with("--seed="):
			run_seed = int(a.trim_prefix("--seed="))
		elif a.begins_with("--chapter="):
			chapter_id = a.trim_prefix("--chapter=")
	var def := ChapterDef.load_file("res://chapters/%s.json" % chapter_id)
	var t0 := Time.get_ticks_msec()
	var d := RunDirector.begin(self, "normal", [{"id": 1, "name": "You"}], null, run_seed, RunState.LENGTH, def)
	await d.start()
	var game: Node = await _game()
	report.append("first hole ready after %d ms" % (Time.get_ticks_msec() - t0))
	var layout: ChapterLayout = game.chapter
	await _wait(1.0)
	await _shot(out + "tee1.png", "hole 1, desktop view")
	cam = Camera3D.new()
	cam.far = 300
	game.add_child(cam)
	for i in 9:
		if i > 0:
			# As the run goes on: it makes the holes and scenery needed, then
			# switches the hole in place.
			d.state.index = i
			await d._go_to(i)
			await _wait(0.6)
		cam.make_current()
		var h: HoleData = layout.hole(i)
		var m := _mound_of(layout, i)
		if not m.is_empty() and int(m.holes[0]) == i:
			report.append("%s rank %d theme %s, room %d cells" % [m.id, int(m.get("rank", 0)), m.theme, m.room.size()])
			var mid := Vector3.ZERO
			for c in m.room:
				mid += Vector3(c.x * 2.0, 0, c.y * 2.0)
			mid /= m.room.size()
			mid.y = float(m.floor_y) + 1.0
			var far_c: Vector2i = m.room[0]
			for c in m.room:
				if Vector2(c.x * 2.0 - mid.x, c.y * 2.0 - mid.z).length() > Vector2(far_c.x * 2.0 - mid.x, far_c.y * 2.0 - mid.z).length():
					far_c = c
			cam.global_position = Vector3(far_c.x * 2.0, float(m.floor_y) + 1.7, far_c.y * 2.0)
			cam.look_at(mid)
			await _wait(1.2)
			await _shot(out + "%s_inside.png" % m.id, "inside %s" % m.id)
			var ent: Dictionary = m.entrance
			if bool(ent.get("open", false)):
				var ec: Vector2i = ent.cell
				var ed: Vector2i = ent.dir
				# From the passage looking in, then from outside at the mouth.
				cam.global_position = Vector3(ec.x * 2.0 + ed.x * 3.0, float(m.ground_y) + 1.2, ec.y * 2.0 + ed.y * 3.0)
				cam.look_at(Vector3(ec.x * 2.0 - ed.x * 4.0, float(m.floor_y) + 1.2, ec.y * 2.0 - ed.y * 4.0))
				await _wait(0.6)
				await _shot(out + "%s_walk_in.png" % m.id, "walking into %s" % m.id)
		elif m.is_empty():
			cam.global_position = h.tee + Vector3(0, 1.7, 0) - h.tee_direction() * 3.0
			cam.look_at(h.cup + Vector3(0, 0.5, 0))
			await _wait(1.2)
			await _shot(out + "hole%d.png" % (i + 1), "outdoor hole %d" % (i + 1))
			var nxt := _mound_of(layout, i + 1)
			if not nxt.is_empty() and bool(nxt.entrance.get("open", false)):
				var ec: Vector2i = nxt.entrance.cell
				var ed: Vector2i = nxt.entrance.dir
				var mouth := Vector3(ec.x * 2.0, float(nxt.ground_y), ec.y * 2.0) + Vector3(ed.x, 0, ed.y) * 6.0
				cam.global_position = mouth + Vector3(ed.x, 0, ed.y) * 7.0 + Vector3(ed.y, 0, -ed.x) * 3.0 + Vector3(0, 1.7, 0)
				cam.look_at(mouth + Vector3(0, 0.6, 0))
				await _wait(1.0)
				await _shot(out + "%s_entrance.png" % nxt.id, "the way into %s from outside" % nxt.id)
				# High over this outdoor hole and the barrows either side.
				var hi := (h.cup + mouth) * 0.5
				cam.global_position = hi + Vector3(20, 26, 28)
				cam.look_at(hi)
				await _wait(0.6)
				await _shot(out + "high%d.png" % (i + 1), "high over outdoor hole %d" % (i + 1))
	for r in report:
		print(r)
	RunDirector.stop(self)
	quit(0)


func _mound_of(layout: ChapterLayout, i: int) -> Dictionary:
	for e in layout.scenery:
		if e.kind == "mound" and (e.holes as Array).has(i):
			return e
	return {}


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
	var err := root.get_texture().get_image().save_png(ProjectSettings.globalize_path(path))
	report.append("%s: %d draws, %dk primitives -> %s (%s)" % [what, draws, prims / 1000, path, error_string(err)])
