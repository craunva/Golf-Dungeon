extends SceneTree
## Renders the combat slice to PNGs for checking by eye: the HUD at the tee,
## the marked zones, close-ups of both cutouts, the enemy phase hitting a
## ball, a cutout tipping over, and a fallen golfer's cairn and revive ring.
##   godot --path . -s res://tools/combat_shots.gd -- --desktop --out=<path prefix>
## Needs a window (not --headless).

var cam: Camera3D


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var out := "user://combat_"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.trim_prefix("--out=")
	CombatReferee.enemy_phase_time = 2.5
	var h := HoleData.load_json("res://holes/crypt_sampler.json")
	var main: Node = load("res://main.tscn").instantiate()
	for e in CombatRules.place_enemies(h, 5, [CombatRules.SLIME, CombatRules.CASTER]):
		h.objects.append(CombatRules.enemy_object(e))
	main.hole_data = h
	h.save_json(ProjectSettings.globalize_path(out + "hole.json") if out.begins_with("user://") else out + "hole.json")
	root.add_child(main)
	current_scene = main
	await _wait(1.0)
	var cp: CombatPlay = main.combat
	await _shot(out + "hud.png")

	cam = Camera3D.new()
	cam.fov = 55
	main.add_child(cam)
	var slime_id: int = cp.rules.enemies[0].id
	var caster_id: int = cp.rules.enemies[1].id
	var slime: Vector3 = cp.rules.enemy(slime_id).pos
	var caster: Vector3 = cp.rules.enemy(caster_id).pos
	var sf: Vector3 = cp.cutouts[slime_id].facing()
	var cf: Vector3 = cp.cutouts[caster_id].facing()
	_look(slime + Vector3(-3.2, 2.6, 3.2), slime)
	await _wait(0.5)
	await _shot(out + "zones.png")
	_look(slime + sf * 1.2 + sf.cross(Vector3.UP) * 0.3 + Vector3(0, 0.45, 0), slime + Vector3(0, 0.25, 0))
	await _wait(0.6)
	await _shot(out + "slime.png")
	_look(caster + cf * 1.3 + cf.cross(Vector3.UP) * 0.3 + Vector3(0, 0.5, 0), caster + Vector3(0, 0.3, 0))
	await _wait(0.6)
	await _shot(out + "caster.png")

	# Enemy phase: the ball crawls to a stop inside the slime's zone.
	var spot := slime + sf * 0.7
	main.ball.place(spot)
	main.take_putt(Vector3.FORWARD, 0.05)
	_look(slime + Vector3(-2.0, 1.6, 2.4), spot)
	await _until(func(): return cp.rules.phase == CombatRules.PHASE_ENEMY)
	await _wait(0.25)
	await _shot(out + "enemy_phase.png")
	await _until(func(): return cp.rules.phase == CombatRules.PHASE_PLAYER)

	# Knock the caster over.
	var planner := HolePlanner.new(h)
	var from := caster
	for d in [cf, Vector3(-1, 0, 0), Vector3(0, 0, 1), Vector3(1, 0, 0), Vector3(0, 0, -1)]:
		var p: Vector3 = caster + d * 1.1
		if planner.clear(Vector2(p.x, p.z)) and absf(planner.floor_y(Vector2(p.x, p.z)) - caster.y) < 0.01:
			from = p
			break
	main.ball.place(from)
	await _wait(0.2)
	var side := (caster - from).cross(Vector3.UP).normalized()
	_look(caster + side * 1.4 + (from - caster) * 0.5 + Vector3(0, 0.6, 0), caster + Vector3(0, 0.2, 0))
	main.take_putt(caster - from, 2.0)
	await _until(func(): return cp.cutouts[caster_id].knocked)
	await _wait(0.2)
	await _shot(out + "knock.png")

	# A fallen friend's cairn with the white revive ring, and their ghost ball.
	var at := h.tee + Vector3(0.5, 0, -1.5)   # near the lane's side rail: the ring stops at it
	var c := CombatPlay.make_cairn("Bob", at, cp.zone_reach(at, CombatRules.REVIVE_RADIUS), main.get_world_3d().direct_space_state)
	main.add_child(c)
	c.global_position = at
	var g := NetPlay.make_ghost("Ann", NetPlay.COLORS[1], 0.95)
	main.add_child(g)
	g.global_position = at + Vector3(-0.3, GolfBall.RADIUS, 0.2)
	_look(at + Vector3(-1.6, 1.4, 1.6), at)
	await _wait(0.5)
	await _shot(out + "cairn.png")
	quit(0)


func _look(from: Vector3, at: Vector3) -> void:
	cam.current = true
	cam.global_position = from
	cam.look_at(at)


func _until(cond: Callable, seconds := 10.0) -> void:
	var t0 := Time.get_ticks_msec()
	while not cond.call() and Time.get_ticks_msec() - t0 < seconds * 1000:
		await create_timer(0.02).timeout
	print("waited %.2f s (%s)" % [(Time.get_ticks_msec() - t0) / 1000.0, cond.call()])


func _wait(seconds: float) -> void:
	await create_timer(seconds).timeout


func _shot(path: String) -> void:
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	var p := ProjectSettings.globalize_path(path) if path.begins_with("user://") or path.begins_with("res://") else path
	print("saved %s (%s)" % [path, error_string(img.save_png(p))])
