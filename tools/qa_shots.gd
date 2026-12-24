extends SceneTree
## Quality-check pictures of a chapter as it is really played (a connected
## run, so the run's own sky, fog, lights and scenery), without the HUD: for
## each hole the view behind the tee and the view back from the cup, both at
## standing eye height, and one from the side a little above.
##   godot --path . -s res://tools/qa_shots.gd -- --out=<path prefix>
##       [--chapter=chapter_1] [--seed=21] [--random=9] [--holes=10-18] [--size=1280x720]
## `--random=0` leaves the random holes out, so the handcrafted half (then
## holes 1 to 9 of the run, still shot as 10 to 18) is there in seconds.
## Needs a window (not --headless).

var cam: Camera3D
var report: Array[String] = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var out := "user://qa_"
	var run_seed := 21
	var id := "chapter_1"
	var random := -1
	var lo := 1
	var hi := 18
	root.size = Vector2i(1280, 720)
	for a in OS.get_cmdline_user_args():
		var v := a.get_slice("=", 1)
		match a.get_slice("=", 0):
			"--out": out = v
			"--seed": run_seed = int(v)
			"--chapter": id = v
			"--random": random = int(v)
			"--size": root.size = Vector2i(int(v.get_slice("x", 0)), int(v.get_slice("x", 1)))
			"--holes":
				lo = int(v.get_slice("-", 0))
				hi = int(v.get_slice("-", v.get_slice_count("-") - 1))
	var def := ChapterDef.load_file("res://chapters/%s.json" % id)
	var shift := 0
	if random >= 0:
		shift = def.random_holes - random
		def.random_holes = random
	var d := RunDirector.begin(self, "normal", [{"id": 1, "name": "You"}], null, run_seed, RunState.LENGTH, def)
	await d.start()
	var game: Node = await _game()
	cam = Camera3D.new()
	cam.far = 4000
	cam.fov = 70
	game.add_child(cam)
	for i in range(0, mini(hi - shift, d.state.length)):
		if i > 0:
			d.state.index = i
			await d._go_to(i)
		if i + shift + 1 < lo:
			continue
		cam.make_current()
		for n in game.find_children("*", "CanvasLayer", true, false):
			(n as CanvasLayer).hide()
		if game.player is Node3D:
			(game.player as Node3D).hide()
		var h: HoleData = game.chapter.hole(i)
		var n := "%s%02d_" % [out, i + shift + 1]
		var f: Vector3 = h.tee_direction()
		await _shot(n + "tee.png", h.tee - f * 1.6 + Vector3(0, 1.65, 0), h.tee + f * 6.0 + Vector3(0, 0.2, 0), 1.6)
		var back := (h.tee - h.cup) * Vector3(1, 0, 1)
		back = back.normalized() if back.length() > 0.1 else -f
		await _shot(n + "cup.png", h.cup - back * 2.2 + Vector3(0, 1.65, 0), h.cup + back * 5.0 + Vector3(0, 0.3, 0), 0.4)
		var mid := (h.tee + h.cup) * 0.5
		var side := back.cross(Vector3.UP)
		var reach := maxf(5.0, h.tee.distance_to(h.cup) * 0.75)
		await _shot(n + "side.png", mid + side * reach + Vector3(0, 2.4, 0), mid + Vector3(0, 0.2, 0), 0.4)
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


func _shot(path: String, from: Vector3, at: Vector3, settle: float) -> void:
	cam.global_position = from
	cam.look_at(at)
	var t := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t < settle * 1000.0:
		await process_frame
	await RenderingServer.frame_post_draw
	var draws := RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)
	var prims := RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)
	root.get_texture().get_image().save_png(ProjectSettings.globalize_path(path))
	report.append("%s: %d draws, %dk primitives" % [path.get_file(), draws, prims / 1000])
