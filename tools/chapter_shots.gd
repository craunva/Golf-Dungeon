extends SceneTree
## Renders a connected run (a chapter: the run's holes in one space) to PNGs
## for checking by eye: an overview of where all 9 holes and walkways go,
## hole 1 from the tee, the walk to hole 2 (eye height, as a VR player would
## see it), hole 2's tee after the walk, and a high view over hole 1, the
## walkway and hole 2 as the game builds them.
##   godot --path . -s res://tools/chapter_shots.gd -- --desktop --seed=21 --out=<path prefix>
## Needs a window (not --headless).


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var out := "user://chapter_"
	var run_seed := 21
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.trim_prefix("--out=")
		elif a.begins_with("--seed="):
			run_seed = int(a.trim_prefix("--seed="))
	await _overview(run_seed, out + "overview.png")
	RunDirector.next_delay = 0.5
	var d := RunDirector.begin(self, "normal", [{"id": 1, "name": "You"}], null, run_seed, 9)
	await d.start()
	var game: Node = await _game()
	await _wait(1.0)
	await _shot(out + "hole1.png")
	var cp: CombatPlay = game.combat
	while not cp.rules.is_finished():
		await process_frame
		if cp.referee.rules.can_shoot(1):
			cp.referee.shot_done(1, cp.referee.rules.round, game.hole.cup, true)
	while game.hole_index == 0:
		await process_frame
	var pts: Array = game.chapter.walk_points(1)
	# The desktop player starts the hole walking from the cup: walk a little.
	await _wait(0.6)
	for i in 70:
		game.player.step_walk(Vector2(0, 0.6), false, 1.0 / 60.0)
		await process_frame
	await _wait(0.3)
	await _shot(out + "walk.png")
	game.player.end_walk()
	await _wait(1.0)
	await _shot(out + "hole2.png")
	# High over the hole just left, the walkway and this hole.
	var lo := Vector3(INF, INF, INF)
	var hi := -lo
	for k in game.stage.built_indices():
		var h: HoleData = game.chapter.hole(k)
		for p in [h.tee, h.cup] + pts:
			lo = lo.min(p)
			hi = hi.max(p)
	var cam := Camera3D.new()
	game.add_child(cam)
	var mid := (lo + hi) * 0.5
	var span := maxf(hi.x - lo.x, hi.z - lo.z) + 10.0
	cam.global_position = mid + Vector3(0, span * 0.75, span * 0.55)
	cam.look_at(mid)
	cam.make_current()
	await _wait(0.5)
	await _shot(out + "stage.png")
	RunDirector.stop(self)
	quit(0)


## Every hole of the chapter built at once (the game never does that), seen from above.
func _overview(run_seed: int, path: String) -> void:
	var run := RunState.new()
	run.setup("normal", [{"id": 1, "name": "You"}], run_seed)
	var layout := ChapterLayout.new()
	var world := Node3D.new()
	root.add_child(world)
	var theme := HoleTheme.get_theme("dungeon")
	for i in run.length:
		var h := RunState.make_hole(run_seed, i, run.difficulty_for(i), run.progress_for(i), run.length)
		var w := layout.place_next(h)
		HoleBuilder.build(w, world, theme)
		if i > 0:
			world.add_child(ChapterStage.build_walkway(layout.connector_to(i), theme))
	theme.build_environment(world, layout.hole(0))
	var env := world.get_node("Environment") as WorldEnvironment
	env.environment.fog_enabled = false
	var lo := Vector2(INF, INF)
	var hi := -lo
	for p in layout.placements:
		for c in p.cells:
			lo = lo.min(Vector2(c) * TileCatalog.CELL)
			hi = hi.max(Vector2(c) * TileCatalog.CELL)
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = maxf(hi.x - lo.x, (hi.y - lo.y) * 16.0 / 9.0) + 8.0
	world.add_child(cam)
	var mid := (lo + hi) * 0.5
	cam.global_position = Vector3(mid.x, 60, mid.y)
	cam.rotation_degrees = Vector3(-90, 0, 0)
	cam.far = 200
	cam.make_current()
	await _wait(1.0)
	await _shot(path)
	world.queue_free()
	await process_frame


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


func _shot(path: String) -> void:
	await RenderingServer.frame_post_draw
	var err := root.get_texture().get_image().save_png(ProjectSettings.globalize_path(path))
	print("saved %s (%s)" % [path, error_string(err)])
