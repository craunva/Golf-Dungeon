extends SceneTree
## Renders a solo 9-hole run to PNGs for checking by eye: the menu's run row,
## the HUD on hole 1, the countdown after it, and the end-of-run scoreboard
## (played as a 3-hole run on generated holes, holing out by moving the ball).
##   godot --path . -s res://tools/run_shots.gd -- --desktop --out=<path prefix>
## With --chapter it plays chapter 1 (18 holes) instead and also saves hole
## 10, the first handcrafted hole, and the 18-hole card.
## Needs a window (not --headless).


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var out := "user://run_"
	var chapter: ChapterDef = null
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.trim_prefix("--out=")
		if a == "--chapter":
			chapter = ChapterDef.all()[0]
			ChapterDef.progress_path = "user://run_shots_progress.cfg"   # never mark the player's chapter
	var menu: Node = load("res://menu.tscn").instantiate()
	root.add_child(menu)
	current_scene = menu
	await _wait(1.0)
	await _shot(out + "menu.png")
	RunDirector.next_delay = 30.0
	var d := RunDirector.begin(self, "normal", [{"id": 1, "name": "You"}], null, 21, 3, chapter)
	await d.start()
	var count := d.state.length
	for i in count:
		var game: Node = await _game()
		await _wait(1.0)
		if i == 0:
			await _shot(out + "hole1.png")
		if i == 9 and chapter:
			await _wait(1.0)
			await _shot(out + "hole10.png")
		var cp: CombatPlay = game.combat
		# Finish the hole by reports: birdie, par, bogey; a heart lost on hole 2.
		cp.referee.rules.player(1).hearts -= 1 if i == 1 else 0
		var target: int = game.hole.par - 1 + i % 3
		var n := 0
		while not cp.rules.is_finished():
			await process_frame
			if cp.referee.rules.can_shoot(1):
				n += 1
				cp.referee.shot_done(1, cp.referee.rules.round, game.hole.cup if n >= target else game.hole.tee, n >= target)
		game.ball.place(game.hole.cup + Vector3(0.3, 0, 0.3))
		await _wait(0.5)
		if i == 0:
			await _shot(out + "between.png")
		if i < count - 1:
			d.next_hole()
			# A connected run switches holes in the same scene; otherwise a new scene comes.
			while current_scene == null or (current_scene == game and game.hole_index == i):
				await process_frame
			if current_scene == game and game.player.has_method("end_walk"):
				game.player.end_walk()
	await _wait(0.5)
	await _shot(out + "scoreboard.png")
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


func _shot(path: String) -> void:
	await RenderingServer.frame_post_draw
	var err := root.get_texture().get_image().save_png(ProjectSettings.globalize_path(path))
	print("saved %s (%s)" % [path, error_string(err)])
